import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dio/dio.dart';
import 'package:intl/intl.dart';
import '../../../core/network/planora_api_client.dart';
import '../../plan_hub/domain/trip_models.dart';
import '../../profile/domain/user_profile.dart';

const List<String> kTravelInterestCategories = [
  'Culture',
  'Food',
  'Adventure',
  'Nightlife',
  'Relaxation',
];

class AiProgressUpdate {
  const AiProgressUpdate({required this.status, required this.message});

  final String status;
  final String message;
}

/// Structured Travel Planning State synced with Express BFF & Firestore per conversation.
class TravelPlanningState {
  const TravelPlanningState({
    this.conversationId = '',
    this.userId = '',
    this.linkedTripId,
    this.linkedTripTitle,
    this.existingStopTitles = const [],
    this.destination,
    this.pendingCountryOnly,
    this.countryCode,
    this.destinationLat,
    this.destinationLng,
    this.travelDateMode,
    this.startDate,
    this.endDate,
    this.tripDuration,
    this.preferredTravelPeriod,
    this.pendingDurationConfirmation,
    this.groupSize,
    this.budgetAmount,
    this.budgetCurrency,
    this.budgetCurrencySource = 'UNSET',
    this.budgetType,
    this.destinationCurrency,
    this.budgetInUSD,
    this.travelInterests = const [],
    this.additionalPreferences = const [],
    this.missingFields = const [],
    this.currentQuestion,
    this.validationStatus = 'PENDING',
    this.generationStatus = 'IDLE',
  });

  final String conversationId;
  final String userId;
  final String? linkedTripId;
  final String? linkedTripTitle;
  final List<String> existingStopTitles;
  final String? destination;
  final String? pendingCountryOnly;
  final String? countryCode;
  final double? destinationLat;
  final double? destinationLng;
  final String? travelDateMode; // 'SPECIFIC_DATES' | 'FLEXIBLE_DURATION' | null
  final String? startDate; // YYYY-MM-DD | null
  final String? endDate; // YYYY-MM-DD | null
  final int? tripDuration; // 1..30 | null
  final String? preferredTravelPeriod;
  final int? pendingDurationConfirmation;
  final int? groupSize;
  final double? budgetAmount;
  final String? budgetCurrency;
  final String budgetCurrencySource;
  final String? budgetType; // 'PER_PERSON' | 'TOTAL_GROUP' | null
  final String? destinationCurrency;
  final double? budgetInUSD;
  final List<String> travelInterests;
  final List<String> additionalPreferences;
  final List<String> missingFields;
  final String? currentQuestion;
  final String validationStatus;
  final String generationStatus;

  factory TravelPlanningState.empty({
    String conversationId = '',
    String userId = '',
  }) =>
      TravelPlanningState(conversationId: conversationId, userId: userId);

  /// Pre-hydrates TravelPlanningState directly from an existing Trip Plan so Ask AI
  /// already knows destination, dates/duration, group size, budget, currency,
  /// interests, and existing stops without re-asking the user.
  factory TravelPlanningState.fromTrip(
    Trip trip, {
    required String conversationId,
    required String userId,
    List<TripStop> existingStops = const [],
    TravelTaste? travelTaste,
  }) {
    final destLabel = trip.destination.country.isNotEmpty &&
            !trip.destination.city
                .toLowerCase()
                .contains(trip.destination.country.toLowerCase())
        ? '${trip.destination.city}, ${trip.destination.country}'
        : trip.destination.city;
    final ymdFmt = DateFormat('yyyy-MM-dd');
    final isFlexible = trip.isFlexible;
    final budgetMinor = trip.userBudgetMinor ?? trip.ledgerConfig.budgetMinor;
    final budgetAmt = budgetMinor > 0 ? budgetMinor / 100.0 : 450.0;
    final budgetCur = trip.budgetCurrency ?? trip.ledgerConfig.baseCurrency;

    final mappedInterests = <String>[];
    for (final raw in travelTaste?.interests ?? const <String>[]) {
      final low = raw.toLowerCase();
      if (low.contains('food') || low.contains('eat') || low.contains('cafe')) {
        if (!mappedInterests.contains('Food')) mappedInterests.add('Food');
      } else if (low.contains('cultur') ||
          low.contains('heritag') ||
          low.contains('museum') ||
          low.contains('art')) {
        if (!mappedInterests.contains('Culture')) mappedInterests.add('Culture');
      } else if (low.contains('advent') ||
          low.contains('hike') ||
          low.contains('outdoor')) {
        if (!mappedInterests.contains('Adventure')) {
          mappedInterests.add('Adventure');
        }
      } else if (low.contains('night') || low.contains('bar')) {
        if (!mappedInterests.contains('Nightlife')) {
          mappedInterests.add('Nightlife');
        }
      } else if (low.contains('relax') ||
          low.contains('spa') ||
          low.contains('beach')) {
        if (!mappedInterests.contains('Relaxation')) {
          mappedInterests.add('Relaxation');
        }
      }
    }
    if (mappedInterests.isEmpty) {
      mappedInterests.addAll(const ['Culture', 'Food']);
    }

    return TravelPlanningState(
      conversationId: conversationId,
      userId: userId,
      linkedTripId: trip.id,
      linkedTripTitle: trip.title,
      existingStopTitles: existingStops.map((s) => s.title).toList(),
      destination: destLabel,
      destinationLat: trip.destination.lat != 0 ? trip.destination.lat : null,
      destinationLng: trip.destination.lng != 0 ? trip.destination.lng : null,
      travelDateMode: isFlexible ? 'FLEXIBLE_DURATION' : 'SPECIFIC_DATES',
      startDate: !isFlexible && trip.startDate != null
          ? ymdFmt.format(trip.startDate!)
          : null,
      endDate: !isFlexible && trip.endDate != null
          ? ymdFmt.format(trip.endDate!)
          : null,
      tripDuration: trip.totalDays.clamp(1, 30),
      preferredTravelPeriod: trip.preferredTravelPeriod,
      groupSize: trip.groupSize ??
          (trip.members.isNotEmpty ? trip.members.length : 1),
      budgetAmount: budgetAmt,
      budgetCurrency: budgetCur,
      budgetCurrencySource: 'USER_EXPLICIT',
      budgetType: trip.budgetType ?? 'TOTAL_GROUP',
      destinationCurrency: trip.ledgerConfig.baseCurrency,
      travelInterests: mappedInterests,
      missingFields: const [],
      validationStatus: 'VALID',
      generationStatus: 'IDLE',
    );
  }

  TravelPlanningState copyWith({
    String? linkedTripId,
    String? linkedTripTitle,
    List<String>? existingStopTitles,
    List<String>? travelInterests,
    List<String>? additionalPreferences,
  }) {
    return TravelPlanningState(
      conversationId: conversationId,
      userId: userId,
      linkedTripId: linkedTripId ?? this.linkedTripId,
      linkedTripTitle: linkedTripTitle ?? this.linkedTripTitle,
      existingStopTitles: existingStopTitles ?? this.existingStopTitles,
      destination: destination,
      pendingCountryOnly: pendingCountryOnly,
      countryCode: countryCode,
      destinationLat: destinationLat,
      destinationLng: destinationLng,
      travelDateMode: travelDateMode,
      startDate: startDate,
      endDate: endDate,
      tripDuration: tripDuration,
      preferredTravelPeriod: preferredTravelPeriod,
      pendingDurationConfirmation: pendingDurationConfirmation,
      groupSize: groupSize,
      budgetAmount: budgetAmount,
      budgetCurrency: budgetCurrency,
      budgetCurrencySource: budgetCurrencySource,
      budgetType: budgetType,
      destinationCurrency: destinationCurrency,
      budgetInUSD: budgetInUSD,
      travelInterests: travelInterests ?? this.travelInterests,
      additionalPreferences:
          additionalPreferences ?? this.additionalPreferences,
      missingFields: missingFields,
      currentQuestion: currentQuestion,
      validationStatus: validationStatus,
      generationStatus: generationStatus,
    );
  }

  factory TravelPlanningState.fromMap(Map<String, dynamic>? map) {
    if (map == null) return const TravelPlanningState();
    return TravelPlanningState(
      conversationId: (map['conversationId'] as String?) ?? '',
      userId: (map['userId'] as String?) ?? '',
      linkedTripId: map['linkedTripId'] as String?,
      linkedTripTitle: map['linkedTripTitle'] as String?,
      existingStopTitles:
          List<String>.from(map['existingStopTitles'] ?? const []),
      destination: map['destination'] as String?,
      pendingCountryOnly: map['pendingCountryOnly'] as String?,
      countryCode: map['countryCode'] as String?,
      destinationLat: (map['destinationLat'] as num?)?.toDouble(),
      destinationLng: (map['destinationLng'] as num?)?.toDouble(),
      travelDateMode: map['travelDateMode'] as String?,
      startDate: map['startDate'] as String?,
      endDate: map['endDate'] as String?,
      tripDuration: (map['tripDuration'] as num?)?.toInt(),
      preferredTravelPeriod: map['preferredTravelPeriod'] as String?,
      pendingDurationConfirmation:
          (map['pendingDurationConfirmation'] as num?)?.toInt(),
      groupSize: (map['groupSize'] as num?)?.toInt(),
      budgetAmount: (map['budgetAmount'] as num?)?.toDouble(),
      budgetCurrency: map['budgetCurrency'] as String?,
      budgetCurrencySource: (map['budgetCurrencySource'] as String?) ?? 'UNSET',
      budgetType: map['budgetType'] as String?,
      destinationCurrency: map['destinationCurrency'] as String?,
      budgetInUSD: (map['budgetInUSD'] as num?)?.toDouble(),
      travelInterests: List<String>.from(map['travelInterests'] ?? const []),
      additionalPreferences:
          List<String>.from(map['additionalPreferences'] ?? const []),
      missingFields: List<String>.from(map['missingFields'] ?? const []),
      currentQuestion: map['currentQuestion'] as String?,
      validationStatus: (map['validationStatus'] as String?) ?? 'PENDING',
      generationStatus: (map['generationStatus'] as String?) ?? 'IDLE',
    );
  }

  Map<String, dynamic> toMap() => {
        'conversationId': conversationId,
        'userId': userId,
        if (linkedTripId != null) 'linkedTripId': linkedTripId,
        if (linkedTripTitle != null) 'linkedTripTitle': linkedTripTitle,
        if (existingStopTitles.isNotEmpty)
          'existingStopTitles': existingStopTitles,
        'destination': destination,
        'pendingCountryOnly': pendingCountryOnly,
        'countryCode': countryCode,
        'destinationLat': destinationLat,
        'destinationLng': destinationLng,
        'travelDateMode': travelDateMode,
        'startDate': startDate,
        'endDate': endDate,
        'tripDuration': tripDuration,
        'preferredTravelPeriod': preferredTravelPeriod,
        'pendingDurationConfirmation': pendingDurationConfirmation,
        'groupSize': groupSize,
        'budgetAmount': budgetAmount,
        'budgetCurrency': budgetCurrency,
        'budgetCurrencySource': budgetCurrencySource,
        'budgetType': budgetType,
        'destinationCurrency': destinationCurrency,
        'budgetInUSD': budgetInUSD,
        'travelInterests': travelInterests,
        'additionalPreferences': additionalPreferences,
        'missingFields': missingFields,
        'currentQuestion': currentQuestion,
        'validationStatus': validationStatus,
        'generationStatus': generationStatus,
      };
}

class AiStopDraft {
  const AiStopDraft({
    required this.dayIndex,
    required this.title,
    required this.category,
    required this.startTime,
    required this.endTime,
    required this.note,
    required this.address,
    required this.lat,
    required this.lng,
    required this.estimatedCostMinor,
    this.estimatedCostUsd = 0,
    this.requiresAdvanceBooking = false,
    this.transitToNext,
  });

  final int dayIndex;
  final String title;
  final String category;
  final String startTime;
  final String endTime;
  final String note;
  final String address;
  final double lat;
  final double lng;
  final int estimatedCostMinor;
  final double estimatedCostUsd;
  final bool requiresAdvanceBooking;
  final TransitInfo? transitToNext;

  factory AiStopDraft.fromMap(Map<String, dynamic> map) {
    final transit = map['transitToNext'] as Map<String, dynamic>?;
    return AiStopDraft(
      dayIndex: (map['dayIndex'] as num?)?.toInt() ?? 1,
      title: (map['title'] as String?) ?? 'Stop',
      category: (map['category'] as String?) ?? 'Landmark',
      startTime: (map['startTime'] as String?) ?? '09:30',
      endTime: (map['endTime'] as String?) ?? '11:00',
      note: (map['note'] as String?) ?? '',
      address: (map['address'] as String?) ?? '',
      lat: (map['lat'] as num?)?.toDouble() ?? 0,
      lng: (map['lng'] as num?)?.toDouble() ?? 0,
      estimatedCostMinor: (map['estimatedCostMinor'] as num?)?.toInt() ?? 0,
      estimatedCostUsd: (map['estimatedCostUsd'] as num?)?.toDouble() ?? 0,
      requiresAdvanceBooking: (map['requiresAdvanceBooking'] as bool?) ?? false,
      transitToNext: transit != null ? TransitInfo.fromMap(transit) : null,
    );
  }

  Map<String, dynamic> toMap() => {
        'dayIndex': dayIndex,
        'title': title,
        'category': category,
        'startTime': startTime,
        'endTime': endTime,
        'note': note,
        'address': address,
        'lat': lat,
        'lng': lng,
        'estimatedCostMinor': estimatedCostMinor,
        'estimatedCostUsd': estimatedCostUsd,
        'requiresAdvanceBooking': requiresAdvanceBooking,
        if (transitToNext != null) 'transitToNext': transitToNext!.toMap(),
      };
}

class AiBudgetSummary {
  const AiBudgetSummary({
    required this.userBudgetAmount,
    required this.userBudgetCurrency,
    required this.budgetType,
    required this.groupSize,
    required this.budgetInUSD,
    required this.destinationCurrency,
    required this.estimatedTotalUsd,
    required this.estimatedTotalDestinationMinor,
    required this.estimatedTotalUserCurrencyMinor,
    required this.remainingUserCurrencyMinor,
    required this.exchangeRateProvider,
    required this.exchangeRateFetchedAt,
    required this.usdToDestinationRate,
    required this.baseToUsdRate,
  });

  final double userBudgetAmount;
  final String userBudgetCurrency;
  final String budgetType;
  final int groupSize;
  final double budgetInUSD;
  final String destinationCurrency;
  final double estimatedTotalUsd;
  final int estimatedTotalDestinationMinor;
  final int estimatedTotalUserCurrencyMinor;
  final int remainingUserCurrencyMinor;
  final String exchangeRateProvider;
  final String exchangeRateFetchedAt;
  final double usdToDestinationRate;
  final double baseToUsdRate;

  factory AiBudgetSummary.fromMap(Map<String, dynamic> map) {
    return AiBudgetSummary(
      userBudgetAmount: (map['userBudgetAmount'] as num?)?.toDouble() ?? 0,
      userBudgetCurrency: (map['userBudgetCurrency'] as String?) ?? 'USD',
      budgetType: (map['budgetType'] as String?) ?? 'PER_PERSON',
      groupSize: (map['groupSize'] as num?)?.toInt() ?? 1,
      budgetInUSD: (map['budgetInUSD'] as num?)?.toDouble() ?? 0,
      destinationCurrency: (map['destinationCurrency'] as String?) ?? 'USD',
      estimatedTotalUsd: (map['estimatedTotalUsd'] as num?)?.toDouble() ?? 0,
      estimatedTotalDestinationMinor:
          (map['estimatedTotalDestinationMinor'] as num?)?.toInt() ?? 0,
      estimatedTotalUserCurrencyMinor:
          (map['estimatedTotalUserCurrencyMinor'] as num?)?.toInt() ?? 0,
      remainingUserCurrencyMinor:
          (map['remainingUserCurrencyMinor'] as num?)?.toInt() ?? 0,
      exchangeRateProvider: (map['exchangeRateProvider'] as String?) ?? 'fx',
      exchangeRateFetchedAt: (map['exchangeRateFetchedAt'] as String?) ?? '',
      usdToDestinationRate:
          (map['usdToDestinationRate'] as num?)?.toDouble() ?? 1,
      baseToUsdRate: (map['baseToUsdRate'] as num?)?.toDouble() ?? 1,
    );
  }

  Map<String, dynamic> toMap() => {
        'userBudgetAmount': userBudgetAmount,
        'userBudgetCurrency': userBudgetCurrency,
        'budgetType': budgetType,
        'groupSize': groupSize,
        'budgetInUSD': budgetInUSD,
        'destinationCurrency': destinationCurrency,
        'estimatedTotalUsd': estimatedTotalUsd,
        'estimatedTotalDestinationMinor': estimatedTotalDestinationMinor,
        'estimatedTotalUserCurrencyMinor': estimatedTotalUserCurrencyMinor,
        'remainingUserCurrencyMinor': remainingUserCurrencyMinor,
        'exchangeRateProvider': exchangeRateProvider,
        'exchangeRateFetchedAt': exchangeRateFetchedAt,
        'usdToDestinationRate': usdToDestinationRate,
        'baseToUsdRate': baseToUsdRate,
      };
}

class AiRouteCard {
  const AiRouteCard({
    required this.title,
    required this.city,
    required this.country,
    required this.countryCode,
    required this.travelDateMode,
    this.startDate,
    this.endDate,
    required this.tripDuration,
    this.preferredTravelPeriod,
    required this.days,
    required this.currency,
    required this.totalEstimatedBudgetMinor,
    this.budgetSummary,
    this.weatherNotice,
    this.dateFlexibilityNote,
    required this.highlights,
    required this.stops,
  });

  final String title;
  final String city;
  final String country;
  final String countryCode;
  final TravelDateMode travelDateMode;
  final String? startDate;
  final String? endDate;
  final int tripDuration;
  final String? preferredTravelPeriod;
  final int days;
  final String currency;
  final int totalEstimatedBudgetMinor;
  final AiBudgetSummary? budgetSummary;
  final String? weatherNotice;
  final String? dateFlexibilityNote;
  final List<String> highlights;
  final List<AiStopDraft> stops;

  bool get isFlexible => travelDateMode == TravelDateMode.flexibleDuration;

  String get formattedBudget =>
      '$currency ${(totalEstimatedBudgetMinor / 100.0).toStringAsFixed(0)}';

  String get dateBadgeLabel {
    if (isFlexible) {
      return preferredTravelPeriod != null
          ? 'FLEXIBLE · $tripDuration ${tripDuration == 1 ? "DAY" : "DAYS"} · ${preferredTravelPeriod!.toUpperCase()}'
          : 'FLEXIBLE · $tripDuration ${tripDuration == 1 ? "DAY" : "DAYS"}';
    }
    if (startDate != null && endDate != null) {
      return '$startDate → $endDate ($tripDuration ${tripDuration == 1 ? "DAY" : "DAYS"})';
    }
    return '$tripDuration ${tripDuration == 1 ? "DAY" : "DAYS"}';
  }

  factory AiRouteCard.fromMap(Map<String, dynamic> map) {
    final rawStops = map['stops'] as List<dynamic>? ?? const [];
    final summaryMap = map['budgetSummary'] as Map<String, dynamic>?;
    final duration = (map['tripDuration'] as num?)?.toInt() ??
        (map['days'] as num?)?.toInt() ??
        1;
    return AiRouteCard(
      title: (map['title'] as String?) ?? 'AI Travel Plan',
      city: (map['city'] as String?) ?? 'Destination',
      country: (map['country'] as String?) ?? '',
      countryCode: (map['countryCode'] as String?) ?? '',
      travelDateMode:
          TravelDateMode.fromString(map['travelDateMode'] as String?),
      startDate: map['startDate'] as String?,
      endDate: map['endDate'] as String?,
      tripDuration: duration,
      preferredTravelPeriod: map['preferredTravelPeriod'] as String?,
      days: duration,
      currency: (map['currency'] as String?) ?? 'USD',
      totalEstimatedBudgetMinor:
          (map['totalEstimatedBudgetMinor'] as num?)?.toInt() ?? 0,
      budgetSummary:
          summaryMap != null ? AiBudgetSummary.fromMap(summaryMap) : null,
      weatherNotice: map['weatherNotice'] as String?,
      dateFlexibilityNote: map['dateFlexibilityNote'] as String?,
      highlights: List<String>.from(map['highlights'] ?? const <String>[]),
      stops: rawStops
          .whereType<Map<String, dynamic>>()
          .map(AiStopDraft.fromMap)
          .toList(),
    );
  }

  Map<String, dynamic> toMap() => {
        'title': title,
        'city': city,
        'country': country,
        'countryCode': countryCode,
        'travelDateMode': travelDateMode.apiValue,
        'startDate': startDate,
        'endDate': endDate,
        'tripDuration': tripDuration,
        'preferredTravelPeriod': preferredTravelPeriod,
        'days': days,
        'currency': currency,
        'totalEstimatedBudgetMinor': totalEstimatedBudgetMinor,
        if (budgetSummary != null) 'budgetSummary': budgetSummary!.toMap(),
        'weatherNotice': weatherNotice,
        'dateFlexibilityNote': dateFlexibilityNote,
        'highlights': highlights,
        'stops': stops.map((s) => s.toMap()).toList(),
      };
}

class AiChatMessage {
  const AiChatMessage({
    required this.id,
    required this.role,
    required this.text,
    required this.createdAt,
    this.suggestions = const [],
    this.uiAction = 'NONE',
    this.currencyOptions = const [],
    this.experienceOptions = const [],
    this.applyMode = 'NEW_TRIP',
    this.routeCard,
    this.provider,
    this.isMock = false,
    this.fallbackUsed = false,
  });

  final String id;
  final String role; // 'user' | 'assistant'
  final String text;
  final DateTime createdAt;
  final List<String> suggestions;
  final String uiAction;
  final List<String> currencyOptions;
  final List<String> experienceOptions;
  final String applyMode; // 'NEW_TRIP' | 'SCHEDULE' | 'CHECKLIST'
  final AiRouteCard? routeCard;
  final String? provider;
  final bool isMock;
  final bool fallbackUsed;

  bool get isUser => role == 'user';

  factory AiChatMessage.fromMap(Map<String, dynamic> map) {
    final rawCreated = map['createdAt'];
    final createdAt = rawCreated is Timestamp
        ? rawCreated.toDate()
        : (rawCreated is String
            ? DateTime.tryParse(rawCreated) ?? DateTime.now()
            : DateTime.now());
    final cardMap = map['routeCard'] as Map<String, dynamic>?;
    return AiChatMessage(
      id: (map['id'] as String?) ?? '',
      role: (map['role'] as String?) ?? 'assistant',
      text: (map['text'] as String?) ?? '',
      createdAt: createdAt,
      suggestions: List<String>.from(map['suggestions'] ?? const []),
      uiAction: (map['uiAction'] as String?) ?? 'NONE',
      currencyOptions: List<String>.from(map['currencyOptions'] ?? const []),
      experienceOptions:
          List<String>.from(map['experienceOptions'] ?? const []),
      applyMode: (map['applyMode'] as String?) ?? 'NEW_TRIP',
      routeCard: cardMap != null ? AiRouteCard.fromMap(cardMap) : null,
      provider: map['provider'] as String?,
      isMock: (map['isMock'] as bool?) ?? false,
      fallbackUsed: (map['fallbackUsed'] as bool?) ?? false,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'role': role,
        'text': text,
        'createdAt': createdAt.toIso8601String(),
        'suggestions': suggestions,
        'uiAction': uiAction,
        'currencyOptions': currencyOptions,
        if (experienceOptions.isNotEmpty)
          'experienceOptions': experienceOptions,
        if (applyMode != 'NEW_TRIP') 'applyMode': applyMode,
        if (routeCard != null) 'routeCard': routeCard!.toMap(),
        'provider': provider,
        'isMock': isMock,
        'fallbackUsed': fallbackUsed,
      };
}

/// User-isolated Ask AI conversation stored under `users/{uid}/ai_conversations/{id}`.
class AiConversation {
  const AiConversation({
    required this.id,
    required this.userId,
    required this.title,
    required this.planningState,
    required this.messages,
    required this.updatedAt,
  });

  final String id;
  final String userId;
  final String title;
  final TravelPlanningState planningState;
  final List<AiChatMessage> messages;
  final DateTime updatedAt;

  AiConversation copyWith({
    String? title,
    TravelPlanningState? planningState,
    List<AiChatMessage>? messages,
    DateTime? updatedAt,
  }) {
    return AiConversation(
      id: id,
      userId: userId,
      title: title ?? this.title,
      planningState: planningState ?? this.planningState,
      messages: messages ?? this.messages,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory AiConversation.fromMap(String id, Map<String, dynamic> map) {
    final rawUpdated = map['updatedAt'];
    final updatedAt = rawUpdated is Timestamp
        ? rawUpdated.toDate()
        : (rawUpdated is String
            ? DateTime.tryParse(rawUpdated) ?? DateTime.now()
            : DateTime.now());
    final rawMessages = map['messages'] as List<dynamic>? ?? const [];
    return AiConversation(
      id: id,
      userId: (map['userId'] as String?) ?? '',
      title: (map['title'] as String?) ?? 'Travel Conversation',
      planningState: TravelPlanningState.fromMap(
        map['planningState'] as Map<String, dynamic>?,
      ),
      messages: rawMessages
          .whereType<Map<String, dynamic>>()
          .map(AiChatMessage.fromMap)
          .toList(),
      updatedAt: updatedAt,
    );
  }

  Map<String, dynamic> toMap() => {
        'userId': userId,
        'title': title,
        'planningState': planningState.toMap(),
        'messages': messages.map((m) => m.toMap()).toList(),
        'updatedAt': Timestamp.fromDate(updatedAt),
      };
}

class AiTurnResult {
  const AiTurnResult({
    required this.message,
    required this.planningState,
  });

  final AiChatMessage message;
  final TravelPlanningState planningState;
}

/// Strictly UID-scoped persistence repository for Ask AI conversations.
abstract class AiConversationRepository {
  Stream<List<AiConversation>> watchConversations(String uid);
  Future<void> saveConversation(String uid, AiConversation conversation);
  Future<void> deleteConversation(String uid, String conversationId);
}

/// Live Cloud Firestore repository storing conversations strictly under
/// `users/{uid}/ai_conversations/{conversationId}` (new users always start empty!).
class FirestoreAiConversationRepository implements AiConversationRepository {
  FirestoreAiConversationRepository(this._firestore);

  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> _col(String uid) =>
      _firestore.collection('users').doc(uid).collection('ai_conversations');

  @override
  Stream<List<AiConversation>> watchConversations(String uid) {
    return _col(uid).snapshots().map((snap) {
      final list = snap.docs
          .map((d) => AiConversation.fromMap(d.id, d.data()))
          .toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return list;
    });
  }

  @override
  Future<void> saveConversation(String uid, AiConversation conversation) async {
    await _col(uid).doc(conversation.id).set(conversation.toMap());
  }

  @override
  Future<void> deleteConversation(String uid, String conversationId) async {
    await _col(uid).doc(conversationId).delete();
  }
}

/// Isolated in-memory conversation store used ONLY in explicit Offline Demo Mode.
/// Also starts completely empty (`[]`) — never pre-populates default conversations!
class OfflineDemoAiConversationRepository implements AiConversationRepository {
  final Map<String, List<AiConversation>> _byUser = {};
  final _controller = StreamController<String>.broadcast();

  List<AiConversation> _listFor(String uid) {
    final list = List<AiConversation>.from(_byUser[uid] ?? const []);
    list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  @override
  Stream<List<AiConversation>> watchConversations(String uid) {
    late final StreamController<List<AiConversation>> out;
    StreamSubscription<String>? sub;
    out = StreamController<List<AiConversation>>(
      onListen: () {
        out.add(_listFor(uid));
        sub = _controller.stream.listen((changedUid) {
          if (changedUid == uid && !out.isClosed) {
            out.add(_listFor(uid));
          }
        });
      },
      onCancel: () async {
        await sub?.cancel();
      },
    );
    return out.stream;
  }

  @override
  Future<void> saveConversation(String uid, AiConversation conversation) async {
    final list = _byUser.putIfAbsent(uid, () => []);
    final idx = list.indexWhere((c) => c.id == conversation.id);
    if (idx == -1) {
      list.insert(0, conversation);
    } else {
      list[idx] = conversation;
    }
    _controller.add(uid);
  }

  @override
  Future<void> deleteConversation(String uid, String conversationId) async {
    _byUser[uid]?.removeWhere((c) => c.id == conversationId);
    _controller.add(uid);
  }
}

abstract class AskAiRepository {
  Future<AiTurnResult> sendMessage({
    required String conversationId,
    required String prompt,
    required TravelPlanningState planningState,
    TravelTaste? travelTaste,
    List<AiChatMessage> history = const [],
    Map<String, dynamic>? structuredSelection,
    void Function(AiProgressUpdate update)? onProgress,
    CancelToken? cancelToken,
  });
}

/// Live Ask AI repository calling Express BFF `/api/v1/ai/chat/stream`
/// with real backend status progress events and Abort/CancelToken support.
class LiveAskAiRepository implements AskAiRepository {
  LiveAskAiRepository(this._api);

  final PlanoraApiClient _api;

  @override
  Future<AiTurnResult> sendMessage({
    required String conversationId,
    required String prompt,
    required TravelPlanningState planningState,
    TravelTaste? travelTaste,
    List<AiChatMessage> history = const [],
    Map<String, dynamic>? structuredSelection,
    void Function(AiProgressUpdate update)? onProgress,
    CancelToken? cancelToken,
  }) async {
    final payload = <String, dynamic>{
      'conversationId': conversationId,
      'prompt': prompt,
      'planningState': planningState.toMap(),
      if (travelTaste != null) 'travelTaste': travelTaste.toMap(),
      'history': history
          .take(8)
          .map((m) => {'role': m.role, 'text': m.text})
          .toList(),
      'structuredSelection': ?structuredSelection,
    };

    Map<String, dynamic>? finalResult;

    try {
      await for (final event in _api.postNdjsonStream(
        '/api/v1/ai/chat/stream',
        body: payload,
        cancelToken: cancelToken,
      )) {
        final type = event['type'] as String?;
        if (type == 'status') {
          onProgress?.call(
            AiProgressUpdate(
              status: (event['status'] as String?) ?? 'VALIDATING_INPUT',
              message:
                  (event['message'] as String?) ?? 'Understanding your request...',
            ),
          );
        } else if (type == 'result') {
          finalResult = event;
        } else if (type == 'error') {
          final err = event['error'] as Map<String, dynamic>? ?? const {};
          throw ApiException(
            code: (err['code'] as String?) ?? 'AI_ERROR',
            message: (err['message'] as String?) ??
                'AI request could not be completed.',
            retryable: (err['retryable'] as bool?) ?? true,
          );
        }
      }
    } on ApiException {
      rethrow;
    } catch (_) {
      // Fallback to standard JSON endpoint if browser stream transport fails
      finalResult = await _api.postJson(
        '/api/v1/ai/chat',
        body: payload,
        cancelToken: cancelToken,
      );
    }

    final json = finalResult ?? const <String, dynamic>{};
    final data = json['data'] as Map<String, dynamic>? ?? const {};
    final meta = json['meta'] as Map<String, dynamic>? ?? const {};
    final cardMap = data['routeCard'] as Map<String, dynamic>?;
    final updatedState = TravelPlanningState.fromMap(
      data['planningState'] as Map<String, dynamic>?,
    );

    final msg = AiChatMessage(
      id: 'ai-${DateTime.now().microsecondsSinceEpoch}',
      role: 'assistant',
      text: (data['reply'] as String?) ??
          'Please share a bit more detail about your trip.',
      createdAt: DateTime.now(),
      suggestions: List<String>.from(data['suggestions'] ?? const <String>[]),
      uiAction: (data['uiAction'] as String?) ?? 'NONE',
      currencyOptions:
          List<String>.from(data['currencyOptions'] ?? const <String>[]),
      routeCard: cardMap != null ? AiRouteCard.fromMap(cardMap) : null,
      provider: meta['provider'] as String?,
      isMock: (meta['isMock'] as bool?) ?? false,
      fallbackUsed: (meta['fallbackUsed'] as bool?) ?? false,
    );

    return AiTurnResult(message: msg, planningState: updatedState);
  }
}

/// Offline Demo Mode Ask AI repository implementing the exact same structured
/// TravelPlanningState collection & validation rules locally for Capstone defense.
class OfflineDemoAskAiRepository implements AskAiRepository {
  static const Map<String, ({String city, String country, String code, String currency, String currencyName, double lat, double lng})>
      _cities = {
    'tokyo': (city: 'Tokyo', country: 'Japan', code: 'JP', currency: 'JPY', currencyName: 'Japanese Yen', lat: 35.6762, lng: 139.6503),
    'kyoto': (city: 'Kyoto', country: 'Japan', code: 'JP', currency: 'JPY', currencyName: 'Japanese Yen', lat: 35.0116, lng: 135.7681),
    'osaka': (city: 'Osaka', country: 'Japan', code: 'JP', currency: 'JPY', currencyName: 'Japanese Yen', lat: 34.6937, lng: 135.5023),
    'seoul': (city: 'Seoul', country: 'South Korea', code: 'KR', currency: 'KRW', currencyName: 'South Korean Won', lat: 37.5665, lng: 126.9780),
    'bangkok': (city: 'Bangkok', country: 'Thailand', code: 'TH', currency: 'THB', currencyName: 'Thai Baht', lat: 13.7563, lng: 100.5018),
    'kuala lumpur': (city: 'Kuala Lumpur', country: 'Malaysia', code: 'MY', currency: 'MYR', currencyName: 'Malaysian Ringgit', lat: 3.1390, lng: 101.6869),
    'penang': (city: 'George Town, Penang', country: 'Malaysia', code: 'MY', currency: 'MYR', currencyName: 'Malaysian Ringgit', lat: 5.4149, lng: 100.3372),
    'singapore': (city: 'Singapore', country: 'Singapore', code: 'SG', currency: 'SGD', currencyName: 'Singapore Dollar', lat: 1.3521, lng: 103.8198),
    'paris': (city: 'Paris', country: 'France', code: 'FR', currency: 'EUR', currencyName: 'Euro', lat: 48.8566, lng: 2.3522),
    'london': (city: 'London', country: 'United Kingdom', code: 'GB', currency: 'GBP', currencyName: 'British Pound', lat: 51.5072, lng: -0.1276),
    'new york': (city: 'New York', country: 'United States', code: 'US', currency: 'USD', currencyName: 'US Dollar', lat: 40.7128, lng: -74.0060),
  };

  static const Map<String, ({String country, String code, String currency})>
      _countries = {
    'japan': (country: 'Japan', code: 'JP', currency: 'JPY'),
    'south korea': (country: 'South Korea', code: 'KR', currency: 'KRW'),
    'thailand': (country: 'Thailand', code: 'TH', currency: 'THB'),
    'malaysia': (country: 'Malaysia', code: 'MY', currency: 'MYR'),
    'france': (country: 'France', code: 'FR', currency: 'EUR'),
    'united kingdom': (country: 'United Kingdom', code: 'GB', currency: 'GBP'),
  };

  static const Map<String, double> _demoUsdRates = {
    'USD': 1.0,
    'MYR': 4.45,
    'SGD': 1.34,
    'JPY': 152.0,
    'KRW': 1380.0,
    'THB': 34.5,
    'EUR': 0.92,
    'GBP': 0.79,
    'AUD': 1.53,
  };

  @override
  Future<AiTurnResult> sendMessage({
    required String conversationId,
    required String prompt,
    required TravelPlanningState planningState,
    TravelTaste? travelTaste,
    List<AiChatMessage> history = const [],
    Map<String, dynamic>? structuredSelection,
    void Function(AiProgressUpdate update)? onProgress,
    CancelToken? cancelToken,
  }) async {
    onProgress?.call(
      const AiProgressUpdate(
        status: 'VALIDATING_INPUT',
        message: 'Understanding your request...',
      ),
    );
    if (cancelToken?.isCancelled == true) {
      throw const ApiException(
        code: 'GENERATION_CANCELLED',
        message: 'Generation cancelled.',
        retryable: true,
      );
    }

    final map = Map<String, dynamic>.from(planningState.toMap());
    final text = prompt.trim();
    final lower = text.toLowerCase();
    final prevQ = map['currentQuestion'] as String?;
    String? errorMsg;
    String? inferredNotice;
    bool mutated = false;

    // 0. Apply explicit UI selector submissions
    if (structuredSelection != null) {
      final mode = structuredSelection['travelDateMode'] as String?;
      if (mode == 'FLEXIBLE_DURATION') {
        map['travelDateMode'] = 'FLEXIBLE_DURATION';
        map['startDate'] = null;
        map['endDate'] = null;
        mutated = true;
      } else if (mode == 'SPECIFIC_DATES') {
        if (map['travelDateMode'] == 'FLEXIBLE_DURATION') {
          map['tripDuration'] = null;
        }
        map['travelDateMode'] = 'SPECIFIC_DATES';
        mutated = true;
      }
      final sDate = structuredSelection['startDate'] as String?;
      final eDate = structuredSelection['endDate'] as String?;
      if (sDate != null && eDate != null) {
        final sDt = DateTime.tryParse(sDate);
        final eDt = DateTime.tryParse(eDate);
        final today = DateTime.now();
        final todayFloor = DateTime(today.year, today.month, today.day);
        if (sDt == null || eDt == null || sDt.isBefore(todayFloor)) {
          errorMsg = 'Start date cannot be in the past. Please pick a valid date range.';
        } else if (eDt.isBefore(sDt)) {
          errorMsg = 'End date cannot be earlier than start date.';
        } else {
          final days = eDt.difference(sDt).inDays + 1;
          if (days < 1 || days > 30) {
            errorMsg = 'Please select a date range between 1 and 30 days.';
          } else {
            map['travelDateMode'] = 'SPECIFIC_DATES';
            map['startDate'] = sDate;
            map['endDate'] = eDate;
            map['tripDuration'] = days;
            mutated = true;
          }
        }
      }
      final dur = (structuredSelection['tripDuration'] as num?)?.toInt();
      if (dur != null && map['travelDateMode'] != 'SPECIFIC_DATES') {
        if (dur < 1 || dur > 30) {
          errorMsg = 'Please choose a trip duration between 1 and 30 days.';
        } else {
          map['travelDateMode'] = 'FLEXIBLE_DURATION';
          map['startDate'] = null;
          map['endDate'] = null;
          map['tripDuration'] = dur;
          mutated = true;
        }
      }
      final ints = structuredSelection['travelInterests'] as List<dynamic>?;
      if (ints != null && ints.isNotEmpty) {
        map['travelInterests'] = ints.cast<String>();
        mutated = true;
      }
      final bt = structuredSelection['budgetType'] as String?;
      if (bt != null) {
        map['budgetType'] = bt;
        mutated = true;
      }
      final bc = structuredSelection['budgetCurrency'] as String?;
      if (bc != null) {
        map['budgetCurrency'] = bc.toUpperCase();
        map['budgetCurrencySource'] = 'USER_EXPLICIT';
        mutated = true;
      }
    }

    // 1. Destination
    for (final entry in _cities.entries) {
      if (RegExp('\\b${RegExp.escape(entry.key)}\\b', caseSensitive: false)
          .hasMatch(lower)) {
        final info = entry.value;
        final full = info.city == info.country
            ? info.city
            : '${info.city}, ${info.country}';
        if (map['destination'] != full) mutated = true;
        map['destination'] = full;
        map['pendingCountryOnly'] = null;
        map['countryCode'] = info.code;
        map['destinationCurrency'] = info.currency;
        map['destinationLat'] = info.lat;
        map['destinationLng'] = info.lng;
        if (map['budgetCurrencySource'] == 'DESTINATION_INFERRED') {
          map['budgetCurrency'] = info.currency;
        }
        break;
      }
    }
    if (map['destination'] == null) {
      for (final entry in _countries.entries) {
        if (RegExp('\\b${RegExp.escape(entry.key)}\\b', caseSensitive: false)
            .hasMatch(lower)) {
          map['pendingCountryOnly'] = entry.value.country;
          map['countryCode'] = entry.value.code;
          map['destinationCurrency'] = entry.value.currency;
          mutated = true;
          break;
        }
      }
    }

    // 2. Date Mode & Flexible Duration / Specific Dates
    if (lower.contains('flexible')) {
      map['travelDateMode'] = 'FLEXIBLE_DURATION';
      map['startDate'] = null;
      map['endDate'] = null;
      mutated = true;
    } else if (lower.contains('specific date')) {
      map['travelDateMode'] = 'SPECIFIC_DATES';
      mutated = true;
    }

    final decimalDay = RegExp(r'-?\d+\.\d+\s*days?').firstMatch(lower);
    final badDay = RegExp(r'(?<!\d)(-\d+|0)\s*days?').firstMatch(lower);
    final twoWeeks = RegExp(r'\b(two|2)\s+weeks?\b').hasMatch(lower);
    final oneWeek = RegExp(r'\b(one|a|1)\s+week\b').hasMatch(lower);
    final dayMatch = RegExp(r'\b(\d+)\s*[-]?\s*days?\b').firstMatch(lower);

    if (errorMsg == null) {
      if (decimalDay != null) {
        errorMsg = 'Please enter a whole number of days between 1 and 30.';
      } else if (badDay != null) {
        errorMsg = 'Please choose a trip duration between 1 and 30 days.';
      } else if (twoWeeks) {
        map['travelDateMode'] = 'FLEXIBLE_DURATION';
        map['startDate'] = null;
        map['endDate'] = null;
        map['tripDuration'] = 14;
        mutated = true;
      } else if (oneWeek) {
        map['travelDateMode'] = 'FLEXIBLE_DURATION';
        map['startDate'] = null;
        map['endDate'] = null;
        map['tripDuration'] = 7;
        mutated = true;
      } else if (dayMatch != null) {
        final d = int.tryParse(dayMatch.group(1)!) ?? 0;
        if (d < 1 || d > 30) {
          errorMsg = 'Please choose a trip duration between 1 and 30 days.';
        } else {
          map['travelDateMode'] = 'FLEXIBLE_DURATION';
          map['startDate'] = null;
          map['endDate'] = null;
          map['tripDuration'] = d;
          mutated = true;
        }
      }
    }

    // 3. Group Size
    if (RegExp(r'\b(solo|just me|alone|by myself)\b').hasMatch(lower)) {
      map['groupSize'] = 1;
      mutated = true;
    } else if (RegExp(r'\b(boyfriend|girlfriend|partner|husband|wife|couple)\b')
        .hasMatch(lower)) {
      map['groupSize'] = 2;
      mutated = true;
    } else {
      final wf = RegExp(r'\b(?:me and|with)\s+(\d+|one|two|three|four|five)\s+friends?\b')
          .firstMatch(lower);
      final fam = RegExp(r'\b(?:family of|group of)\s+(\d+)\b').firstMatch(lower);
      final ppl = RegExp(r'\b(\d+)\s*(?:people|travell?ers?|persons?)\b')
          .firstMatch(lower);
      if (wf != null) {
        const wMap = {'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5};
        final extra = wMap[wf.group(1)] ?? int.tryParse(wf.group(1)!) ?? 1;
        map['groupSize'] = extra + 1;
        mutated = true;
      } else if (fam != null) {
        map['groupSize'] = int.tryParse(fam.group(1)!) ?? 2;
        mutated = true;
      } else if (ppl != null) {
        map['groupSize'] = int.tryParse(ppl.group(1)!) ?? 1;
        mutated = true;
      } else if (prevQ == 'groupSize' && RegExp(r'^\d+$').hasMatch(text)) {
        final n = int.parse(text);
        if (n >= 1) {
          map['groupSize'] = n;
          mutated = true;
        }
      }
    }

    // 4. Budget & Smart Currency
    if (lower.contains('per person') || lower.contains('each')) {
      map['budgetType'] = 'PER_PERSON';
      mutated = true;
    } else if (lower.contains('total') || lower.contains('altogether')) {
      map['budgetType'] = 'TOTAL_GROUP';
      mutated = true;
    }

    final negBudget =
        RegExp(r'(?:budget\s*(?:is|of)?\s*|rm|usd|sgd|jpy|\$)\s*-\d+')
            .firstMatch(lower);
    if (negBudget != null || (prevQ == 'budgetAmount' && text.startsWith('-'))) {
      errorMsg = 'Your budget must be a positive amount greater than 0.';
    } else {
      final prefixed = RegExp(
        r'\b(rm|myr|sgd|usd|jpy|krw|thb|eur|gbp|aud)\s*([0-9][0-9,]*(?:\.[0-9]+)?)(k)?\b',
        caseSensitive: false,
      ).firstMatch(text);
      final contextNum = RegExp(
        r'\b(?:budget\s*(?:is|of)?|spend)\s*([0-9][0-9,]*(?:\.[0-9]+)?)(k)?\b',
        caseSensitive: false,
      ).firstMatch(text);
      final bareNum = prevQ == 'budgetAmount'
          ? RegExp(r'^([0-9][0-9,]*(?:\.[0-9]+)?)(k)?$', caseSensitive: false)
              .firstMatch(text)
          : null;

      if (prefixed != null) {
        final rawCur = prefixed.group(1)!.toUpperCase();
        final cur = rawCur == 'RM' ? 'MYR' : rawCur;
        final val = double.parse(prefixed.group(2)!.replaceAll(',', '')) *
            (prefixed.group(3) != null ? 1000 : 1);
        map['budgetAmount'] = val;
        map['budgetCurrency'] = cur;
        map['budgetCurrencySource'] = 'USER_EXPLICIT';
        mutated = true;
      } else if (contextNum != null || bareNum != null) {
        final m = contextNum ?? bareNum!;
        final val = double.parse(m.group(1)!.replaceAll(',', '')) *
            (m.group(2) != null ? 1000 : 1);
        if (val <= 0) {
          errorMsg = 'Your budget must be greater than 0.';
        } else {
          map['budgetAmount'] = val;
          final destCur = map['destinationCurrency'] as String?;
          if (destCur != null) {
            map['budgetCurrency'] = destCur;
            map['budgetCurrencySource'] = 'DESTINATION_INFERRED';
            inferredNotice =
                "I'll use $destCur since you're travelling to ${map['destination']}.";
          }
          mutated = true;
        }
      }
    }
    if (map['groupSize'] == 1 && map['budgetAmount'] != null && map['budgetType'] == null) {
      map['budgetType'] = 'PER_PERSON';
    }

    // 5. Travel Interests (5 fixed categories)
    final interests = Set<String>.from((map['travelInterests'] as List?) ?? const []);
    final beforeInt = interests.length;
    if (RegExp(r'\b(culture|cultural|museum|temple|heritage|history)\b').hasMatch(lower)) {
      interests.add('Culture');
    }
    if (RegExp(r'\b(food|dining|restaurant|street food|hawker|cafe|coffee|culinary)\b').hasMatch(lower)) {
      interests.add('Food');
    }
    if (RegExp(r'\b(adventure|hiking|outdoor|nature|trek)\b').hasMatch(lower)) {
      interests.add('Adventure');
    }
    if (RegExp(r'\b(nightlife|bar|club|pub|night market)\b').hasMatch(lower)) {
      interests.add('Nightlife');
    }
    if (RegExp(r'\b(relax|relaxation|spa|beach|slow|chill|indoor|rain)\b').hasMatch(lower)) {
      interests.add('Relaxation');
    }
    if (interests.length > beforeInt) {
      map['travelInterests'] = interests.toList();
      mutated = true;
    }

    // Return validation error immediately
    if (errorMsg != null) {
      map['validationStatus'] = 'INVALID';
      map['generationStatus'] = 'INVALID_INPUT';
      final st = TravelPlanningState.fromMap(map);
      return AiTurnResult(
        planningState: st,
        message: AiChatMessage(
          id: 'demo-err-${DateTime.now().microsecondsSinceEpoch}',
          role: 'assistant',
          text: errorMsg,
          createdAt: DateTime.now(),
          uiAction: _uiActionFor(st.currentQuestion),
          provider: 'offline-demo',
          isMock: true,
        ),
      );
    }

    // Irrelevant reply check
    if (prevQ != null && !mutated && structuredSelection == null) {
      map['validationStatus'] = 'INVALID';
      map['generationStatus'] = 'INVALID_INPUT';
      final st = TravelPlanningState.fromMap(map);
      return AiTurnResult(
        planningState: st,
        message: AiChatMessage(
          id: 'demo-irr-${DateTime.now().microsecondsSinceEpoch}',
          role: 'assistant',
          text: _clarificationFor(prevQ, st),
          createdAt: DateTime.now(),
          uiAction: _uiActionFor(prevQ),
          provider: 'offline-demo',
          isMock: true,
        ),
      );
    }

    // Missing Information Detection
    final missing = <String>[];
    if (map['destination'] == null) {
      missing.add(map['pendingCountryOnly'] != null ? 'destinationCity' : 'destination');
    }
    if (map['travelDateMode'] == null) {
      missing.add('travelDateMode');
    } else if (map['travelDateMode'] == 'SPECIFIC_DATES' &&
        (map['startDate'] == null || map['endDate'] == null)) {
      missing.add('specificDates');
    } else if (map['travelDateMode'] == 'FLEXIBLE_DURATION' &&
        map['tripDuration'] == null) {
      missing.add('tripDuration');
    }
    if (map['groupSize'] == null) missing.add('groupSize');
    if (map['budgetAmount'] == null) {
      missing.add('budgetAmount');
    } else if (map['budgetCurrency'] == null) {
      missing.add('budgetCurrency');
    } else if (map['budgetType'] == null && ((map['groupSize'] as int?) ?? 1) > 1) {
      missing.add('budgetType');
    }
    if (((map['travelInterests'] as List?) ?? const []).isEmpty) {
      missing.add('travelInterests');
    }

    map['missingFields'] = missing;

    if (missing.isNotEmpty) {
      final nextQ = missing.first;
      map['currentQuestion'] = nextQ;
      map['validationStatus'] = 'PENDING';
      map['generationStatus'] = 'WAITING_FOR_USER';
      final st = TravelPlanningState.fromMap(map);
      final qText = _questionFor(nextQ, st);
      return AiTurnResult(
        planningState: st,
        message: AiChatMessage(
          id: 'demo-q-${DateTime.now().microsecondsSinceEpoch}',
          role: 'assistant',
          text: inferredNotice != null ? '$inferredNotice $qText' : qText,
          createdAt: DateTime.now(),
          uiAction: _uiActionFor(nextQ),
          provider: 'offline-demo',
          isMock: true,
        ),
      );
    }

    // All fields verified -> emit real local progress stages & build itinerary!
    onProgress?.call(
      const AiProgressUpdate(
        status: 'CONVERTING_CURRENCY',
        message: 'Converting your currency...',
      ),
    );
    onProgress?.call(
      const AiProgressUpdate(
        status: 'GENERATING_ITINERARY',
        message: 'Generating your personalized itinerary...',
      ),
    );

    final st = TravelPlanningState.fromMap({
      ...map,
      'currentQuestion': null,
      'validationStatus': 'VALID',
      'generationStatus': 'COMPLETED',
    });

    final dest = st.destination!;
    final city = dest.split(',').first.trim();
    final country = dest.contains(',') ? dest.split(',').last.trim() : '';
    final days = st.tripDuration ?? 3;
    final userCur = st.budgetCurrency ?? st.destinationCurrency ?? 'USD';
    final destCur = st.destinationCurrency ?? userCur;
    final usdToBase = _demoUsdRates[userCur] ?? 1.0;
    final usdToDest = _demoUsdRates[destCur] ?? 1.0;
    final baseToUsd = 1.0 / usdToBase;
    final budgetAmount = st.budgetAmount ?? 1000;
    final groupSize = st.groupSize ?? 1;
    final budgetType = st.budgetType ?? 'PER_PERSON';
    final totalBudgetBase =
        budgetType == 'PER_PERSON' ? budgetAmount * groupSize : budgetAmount;
    final totalBudgetUsd = totalBudgetBase * baseToUsd;

    final lat = st.destinationLat ?? 35.6762;
    final lng = st.destinationLng ?? 139.6503;

    final stops = <AiStopDraft>[];
    for (int d = 1; d <= days; d++) {
      final interestA = st.travelInterests[(d - 1) % st.travelInterests.length];
      final interestB = st.travelInterests[d % st.travelInterests.length];
      stops.add(
        AiStopDraft(
          dayIndex: d,
          title: '$city $interestA Discovery (Day $d)',
          category: interestA,
          startTime: '09:30',
          endTime: '11:30',
          note: 'Curated $interestA morning stop in $city sized for $groupSize traveller(s).',
          address: dest,
          lat: lat + (d * 0.004),
          lng: lng + (d * 0.003),
          estimatedCostUsd: 18,
          estimatedCostMinor: (18 * usdToDest * 100).round(),
          requiresAdvanceBooking: d == 1,
          transitToNext: const TransitInfo(mode: 'walk', distanceM: 650, durationMin: 8),
        ),
      );
      stops.add(
        AiStopDraft(
          dayIndex: d,
          title: '$city Local $interestB Experience (Day $d)',
          category: interestB,
          startTime: '13:00',
          endTime: '15:30',
          note: 'Afternoon $interestB highlight matched to your preferences.',
          address: dest,
          lat: lat + (d * 0.006),
          lng: lng - (d * 0.002),
          estimatedCostUsd: 24,
          estimatedCostMinor: (24 * usdToDest * 100).round(),
        ),
      );
    }

    final estUsd = stops.fold<double>(0, (s, x) => s + x.estimatedCostUsd) *
        (budgetType == 'TOTAL_GROUP' ? groupSize : 1);
    final estDestMinor = (estUsd * usdToDest * 100).round();
    final estUserMinor = (estUsd * usdToBase * 100).round();
    final remainingUserMinor = (budgetAmount * 100).round() - estUserMinor;

    final isFlexible = st.travelDateMode == 'FLEXIBLE_DURATION';
    final card = AiRouteCard(
      title: '$city $days-Day Personalized Itinerary',
      city: city,
      country: country,
      countryCode: st.countryCode ?? '',
      travelDateMode: isFlexible
          ? TravelDateMode.flexibleDuration
          : TravelDateMode.specificDates,
      startDate: isFlexible ? null : st.startDate,
      endDate: isFlexible ? null : st.endDate,
      tripDuration: days,
      preferredTravelPeriod: st.preferredTravelPeriod,
      days: days,
      currency: destCur,
      totalEstimatedBudgetMinor: estDestMinor,
      budgetSummary: AiBudgetSummary(
        userBudgetAmount: budgetAmount,
        userBudgetCurrency: userCur,
        budgetType: budgetType,
        groupSize: groupSize,
        budgetInUSD: double.parse(totalBudgetUsd.toStringAsFixed(2)),
        destinationCurrency: destCur,
        estimatedTotalUsd: estUsd,
        estimatedTotalDestinationMinor: estDestMinor,
        estimatedTotalUserCurrencyMinor: estUserMinor,
        remainingUserCurrencyMinor: remainingUserMinor,
        exchangeRateProvider: 'offline-demo-fx',
        exchangeRateFetchedAt: DateTime.now().toIso8601String(),
        usdToDestinationRate: usdToDest,
        baseToUsdRate: baseToUsd,
      ),
      weatherNotice: isFlexible
          ? null
          : 'Weather forecast is not yet available for dates outside the 7-day window.',
      dateFlexibilityNote: isFlexible
          ? 'Flexible itinerary: actual opening hours and weather depend on your final travel dates.'
          : null,
      highlights: [
        ...st.travelInterests.take(2),
        isFlexible ? 'Flexible Duration' : '$days Scheduled Days',
      ],
      stops: stops,
    );

    onProgress?.call(
      const AiProgressUpdate(
        status: 'COMPLETED',
        message: 'Your itinerary is ready!',
      ),
    );

    return AiTurnResult(
      planningState: st,
      message: AiChatMessage(
        id: 'demo-plan-${DateTime.now().microsecondsSinceEpoch}',
        role: 'assistant',
        text:
            '${inferredNotice != null ? "$inferredNotice " : ""}All your travel preferences are ready. Here is your personalized $days-day itinerary for $dest.',
        createdAt: DateTime.now(),
        routeCard: card,
        provider: 'offline-demo',
        isMock: true,
      ),
    );
  }

  String _uiActionFor(String? q) => switch (q) {
        'travelDateMode' => 'DATE_MODE_SELECTOR',
        'specificDates' => 'SPECIFIC_DATE_RANGE_PICKER',
        'tripDuration' => 'FLEXIBLE_DURATION_SELECTOR',
        'travelInterests' => 'TRAVEL_INTERESTS_SELECTOR',
        'budgetType' => 'BUDGET_TYPE_SELECTOR',
        'budgetCurrency' => 'CURRENCY_CONFIRM_SELECTOR',
        _ => 'NONE',
      };

  String _questionFor(String field, TravelPlanningState st) => switch (field) {
        'destination' =>
          'Which destination (city and country) would you like to visit?',
        'destinationCity' =>
          'Which city in ${st.pendingCountryOnly ?? "that country"} would you like to visit?',
        'travelDateMode' =>
          'Do you have specific travel dates, or would you prefer a flexible trip duration?',
        'specificDates' =>
          'Please pick your start and end dates (up to 30 days).',
        'tripDuration' =>
          'How many days would you like to spend in ${st.destination ?? "your destination"}? (1–30 days)',
        'groupSize' => 'How many people will be travelling, including yourself?',
        'budgetAmount' =>
          'What is your travel budget, and is it per person or a total group budget?',
        'budgetCurrency' =>
          'Which currency is your budget in (e.g., MYR, SGD, JPY, or USD)?',
        'budgetType' =>
          'Is your budget per person or a total budget for all ${st.groupSize} travellers?',
        'travelInterests' =>
          'What are your travel interests? Select one or more categories below.',
        _ => 'Could you share a bit more about your trip?',
      };

  String _clarificationFor(String field, TravelPlanningState st) => switch (field) {
        'groupSize' =>
          'Sorry, I need to know the number of travellers. Are you travelling solo or with other people?',
        'budgetAmount' =>
          'Please enter a positive budget amount (for example, "RM3,000 per person" or "100,000").',
        _ => _questionFor(field, st),
      };
}
