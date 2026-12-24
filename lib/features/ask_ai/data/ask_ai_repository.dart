import 'dart:typed_data';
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

/// AI pre-selection suggestion derived from Profile Travel Preferences.
/// Always requires explicit user confirmation before committing to trip state.
class AiPrefillHint {
  const AiPrefillHint({
    this.source = 'NONE',
    this.reason = '',
    this.suggestedGroupSize,
    this.suggestedCompanionLabel,
    this.suggestedCompanionLabels = const [],
    this.suggestedInterests = const [],
    this.suggestedSurprises = const [],
    this.suggestedAvoidances = const [],
    this.suggestedSpecialNeeds = const [],
  });

  final String source; // 'PROFILE' | 'AI_CONTEXT' | 'NONE'
  final String reason;
  final int? suggestedGroupSize;
  final String? suggestedCompanionLabel;
  final List<String> suggestedCompanionLabels;
  final List<String> suggestedInterests;
  final List<String> suggestedSurprises;
  final List<String> suggestedAvoidances;
  final List<String> suggestedSpecialNeeds;

  bool get hasProfileSuggestions =>
      source == 'PROFILE' &&
      (suggestedGroupSize != null ||
          suggestedCompanionLabel != null ||
          suggestedCompanionLabels.isNotEmpty ||
          suggestedInterests.isNotEmpty ||
          suggestedSurprises.isNotEmpty ||
          suggestedAvoidances.isNotEmpty ||
          suggestedSpecialNeeds.isNotEmpty);

  factory AiPrefillHint.fromMap(Map<String, dynamic> map) {
    final labels = List<String>.from(
      map['suggestedCompanionLabels'] ?? const <String>[],
    );
    final single = map['suggestedCompanionLabel'] as String?;
    return AiPrefillHint(
      source: (map['source'] as String?) ?? 'NONE',
      reason: (map['reason'] as String?) ?? '',
      suggestedGroupSize: (map['suggestedGroupSize'] as num?)?.toInt(),
      suggestedCompanionLabel: single,
      suggestedCompanionLabels: labels.isNotEmpty
          ? labels
          : (single != null ? [single] : const []),
      suggestedInterests:
          List<String>.from(map['suggestedInterests'] ?? const <String>[]),
      suggestedSurprises:
          List<String>.from(map['suggestedSurprises'] ?? const <String>[]),
      suggestedAvoidances:
          List<String>.from(map['suggestedAvoidances'] ?? const <String>[]),
      suggestedSpecialNeeds:
          List<String>.from(map['suggestedSpecialNeeds'] ?? const <String>[]),
    );
  }

  Map<String, dynamic> toMap() => {
        'source': source,
        'reason': reason,
        if (suggestedGroupSize != null)
          'suggestedGroupSize': suggestedGroupSize,
        if (suggestedCompanionLabel != null)
          'suggestedCompanionLabel': suggestedCompanionLabel,
        'suggestedCompanionLabels': suggestedCompanionLabels,
        'suggestedInterests': suggestedInterests,
        'suggestedSurprises': suggestedSurprises,
        'suggestedAvoidances': suggestedAvoidances,
        'suggestedSpecialNeeds': suggestedSpecialNeeds,
      };
}

/// Grounded city recommendation card returned by Ask AI when recommending destinations.
class AiDestinationRecommendation {
  const AiDestinationRecommendation({
    required this.city,
    required this.country,
    this.countryCode = '',
    this.destinationCurrency = 'USD',
    this.lat = 0,
    this.lng = 0,
    this.imageUrl,
    this.interestTags = const [],
    this.highlights = const [],
    required this.whyRecommended,
    this.popularAttractions = const [],
    required this.bestTimeToVisit,
    this.estimatedBudgetRange,
  });

  final String city;
  final String country;
  final String countryCode;
  final String destinationCurrency;
  final double lat;
  final double lng;
  final String? imageUrl;
  final List<String> interestTags;
  final List<String> highlights;
  final String whyRecommended;
  final List<String> popularAttractions;
  final String bestTimeToVisit;
  final String? estimatedBudgetRange;

  String get fullLabel =>
      country.isEmpty || city.toLowerCase() == country.toLowerCase()
          ? city
          : '$city, $country';

  factory AiDestinationRecommendation.fromMap(Map<String, dynamic> map) {
    return AiDestinationRecommendation(
      city: (map['city'] as String?) ?? '',
      country: (map['country'] as String?) ?? '',
      countryCode: (map['countryCode'] as String?) ?? '',
      destinationCurrency: (map['destinationCurrency'] as String?) ?? 'USD',
      lat: (map['lat'] as num?)?.toDouble() ?? 0,
      lng: (map['lng'] as num?)?.toDouble() ?? 0,
      imageUrl: map['imageUrl'] as String?,
      interestTags: List<String>.from(map['interestTags'] ?? const <String>[]),
      highlights: List<String>.from(map['highlights'] ?? const <String>[]),
      whyRecommended: (map['whyRecommended'] as String?) ?? '',
      popularAttractions:
          List<String>.from(map['popularAttractions'] ?? const <String>[]),
      bestTimeToVisit: (map['bestTimeToVisit'] as String?) ?? '',
      estimatedBudgetRange: map['estimatedBudgetRange'] as String?,
    );
  }

  Map<String, dynamic> toMap() => {
        'city': city,
        'country': country,
        'countryCode': countryCode,
        'destinationCurrency': destinationCurrency,
        'lat': lat,
        'lng': lng,
        'imageUrl': imageUrl,
        'interestTags': interestTags,
        'highlights': highlights,
        'whyRecommended': whyRecommended,
        'popularAttractions': popularAttractions,
        'bestTimeToVisit': bestTimeToVisit,
        'estimatedBudgetRange': estimatedBudgetRange,
      };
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
    this.destinationCity,
    this.destinationCountry,
    this.destinationPlaceId,
    this.destinationLevel,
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
    this.adultsCount,
    this.childrenCount,
    this.budgetAmount,
    this.budgetCurrency,
    this.budgetCurrencySource = 'UNSET',
    this.budgetType,
    this.budgetIncludesAccommodation,
    this.budgetIncludesFlights,
    this.destinationCurrency,
    this.budgetInUSD,
    this.travelInterests = const [],
    this.additionalPreferences = const [],
    this.tripPreferences,
    this.tripPreferencesConfirmed = false,
    this.recommendedDestinations = const [],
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
  final String? destinationCity;
  final String? destinationCountry;
  final String? destinationPlaceId;
  final String? destinationLevel;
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
  final int? adultsCount;
  final int? childrenCount;
  final double? budgetAmount;
  final String? budgetCurrency;
  final String budgetCurrencySource;
  final String? budgetType; // 'PER_PERSON' | 'TOTAL_GROUP' | null
  final bool? budgetIncludesAccommodation;
  final bool? budgetIncludesFlights;
  final String? destinationCurrency;
  final double? budgetInUSD;
  final List<String> travelInterests;
  final List<String> additionalPreferences;
  final TravelTaste? tripPreferences;
  final bool tripPreferencesConfirmed;
  final List<String> recommendedDestinations;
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
    TravelTaste? tripPreferences,
    List<String>? recommendedDestinations,
  }) {
    return TravelPlanningState(
      conversationId: conversationId,
      userId: userId,
      linkedTripId: linkedTripId ?? this.linkedTripId,
      linkedTripTitle: linkedTripTitle ?? this.linkedTripTitle,
      existingStopTitles: existingStopTitles ?? this.existingStopTitles,
      destination: destination,
      destinationCity: destinationCity,
      destinationCountry: destinationCountry,
      destinationPlaceId: destinationPlaceId,
      destinationLevel: destinationLevel,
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
      adultsCount: adultsCount,
      childrenCount: childrenCount,
      budgetAmount: budgetAmount,
      budgetCurrency: budgetCurrency,
      budgetCurrencySource: budgetCurrencySource,
      budgetType: budgetType,
      budgetIncludesAccommodation: budgetIncludesAccommodation,
      budgetIncludesFlights: budgetIncludesFlights,
      destinationCurrency: destinationCurrency,
      budgetInUSD: budgetInUSD,
      travelInterests: travelInterests ?? this.travelInterests,
      additionalPreferences:
          additionalPreferences ?? this.additionalPreferences,
      tripPreferences: tripPreferences ?? this.tripPreferences,
      tripPreferencesConfirmed: tripPreferencesConfirmed,
      recommendedDestinations:
          recommendedDestinations ?? this.recommendedDestinations,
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
      destinationCity: map['destinationCity'] as String?,
      destinationCountry: map['destinationCountry'] as String?,
      destinationPlaceId: map['destinationPlaceId'] as String?,
      destinationLevel: map['destinationLevel'] as String?,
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
      adultsCount: (map['adultsCount'] as num?)?.toInt(),
      childrenCount: (map['childrenCount'] as num?)?.toInt(),
      budgetAmount: (map['budgetAmount'] as num?)?.toDouble(),
      budgetCurrency: map['budgetCurrency'] as String?,
      budgetCurrencySource: (map['budgetCurrencySource'] as String?) ?? 'UNSET',
      budgetType: map['budgetType'] as String?,
      budgetIncludesAccommodation: map['budgetIncludesAccommodation'] as bool?,
      budgetIncludesFlights: map['budgetIncludesFlights'] as bool?,
      destinationCurrency: map['destinationCurrency'] as String?,
      budgetInUSD: (map['budgetInUSD'] as num?)?.toDouble(),
      travelInterests: List<String>.from(map['travelInterests'] ?? const []),
      additionalPreferences:
          List<String>.from(map['additionalPreferences'] ?? const []),
      tripPreferences: map['tripPreferences'] is Map<String, dynamic>
          ? TravelTaste.fromMap(map['tripPreferences'] as Map<String, dynamic>)
          : null,
      tripPreferencesConfirmed:
          (map['tripPreferencesConfirmed'] as bool?) ?? false,
      recommendedDestinations:
          List<String>.from(map['recommendedDestinations'] ?? const []),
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
        if (destinationCity != null) 'destinationCity': destinationCity,
        if (destinationCountry != null)
          'destinationCountry': destinationCountry,
        if (destinationPlaceId != null)
          'destinationPlaceId': destinationPlaceId,
        if (destinationLevel != null) 'destinationLevel': destinationLevel,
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
        if (adultsCount != null) 'adultsCount': adultsCount,
        if (childrenCount != null) 'childrenCount': childrenCount,
        'budgetAmount': budgetAmount,
        'budgetCurrency': budgetCurrency,
        'budgetCurrencySource': budgetCurrencySource,
        'budgetType': budgetType,
        if (budgetIncludesAccommodation != null)
          'budgetIncludesAccommodation': budgetIncludesAccommodation,
        if (budgetIncludesFlights != null)
          'budgetIncludesFlights': budgetIncludesFlights,
        'destinationCurrency': destinationCurrency,
        'budgetInUSD': budgetInUSD,
        'travelInterests': travelInterests,
        'additionalPreferences': additionalPreferences,
        'tripPreferences': tripPreferences?.toMap(),
        'tripPreferencesConfirmed': tripPreferencesConfirmed,
        'recommendedDestinations': recommendedDestinations,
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
    this.estimatedCostMinUsd,
    this.estimatedCostMaxUsd,
    this.estimatedTransportCostUsd = 0,
    this.costScope = 'PER_PERSON',
    this.durationMin,
    this.openingHoursNote,
    this.requiresAdvanceBooking = false,
    this.imageUrl,
    this.pricing,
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
  final double? estimatedCostMinUsd;
  final double? estimatedCostMaxUsd;
  final double estimatedTransportCostUsd;
  final String costScope;
  final int? durationMin;
  final String? openingHoursNote;
  final bool requiresAdvanceBooking;
  final String? imageUrl;
  final PlacePricing? pricing;
  final TransitInfo? transitToNext;

  int? get effectiveDurationMin {
    if (durationMin != null && durationMin! >= 10) return durationMin;
    final s = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(startTime.trim());
    final e = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(endTime.trim());
    if (s == null || e == null) return null;
    final sm = int.parse(s.group(1)!) * 60 + int.parse(s.group(2)!);
    var em = int.parse(e.group(1)!) * 60 + int.parse(e.group(2)!);
    if (em <= sm) em += 24 * 60;
    final diff = em - sm;
    return (diff >= 10 && diff <= 720) ? diff : null;
  }

  factory AiStopDraft.fromMap(Map<String, dynamic> map) {
    final transit = map['transitToNext'] as Map<String, dynamic>?;
    final pricingMap = map['pricing'] as Map<String, dynamic>?;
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
      estimatedCostMinUsd: (map['estimatedCostMinUsd'] as num?)?.toDouble(),
      estimatedCostMaxUsd: (map['estimatedCostMaxUsd'] as num?)?.toDouble(),
      estimatedTransportCostUsd:
          (map['estimatedTransportCostUsd'] as num?)?.toDouble() ?? 0,
      costScope: (map['costScope'] as String?) ?? 'PER_PERSON',
      durationMin: (map['durationMin'] as num?)?.toInt(),
      openingHoursNote: (map['openingHoursNote'] as String?)?.trim(),
      requiresAdvanceBooking: (map['requiresAdvanceBooking'] as bool?) ?? false,
      imageUrl: map['imageUrl'] as String?,
      pricing: pricingMap != null ? PlacePricing.fromMap(pricingMap) : null,
      transitToNext: transit != null ? TransitInfo.fromMap(transit) : null,
    );
  }

  AiStopDraft copyWith({
    int? dayIndex,
    PlacePricing? pricing,
  }) {
    return AiStopDraft(
      dayIndex: dayIndex ?? this.dayIndex,
      title: title,
      category: category,
      startTime: startTime,
      endTime: endTime,
      note: note,
      address: address,
      lat: lat,
      lng: lng,
      estimatedCostMinor: estimatedCostMinor,
      estimatedCostUsd: estimatedCostUsd,
      estimatedCostMinUsd: estimatedCostMinUsd,
      estimatedCostMaxUsd: estimatedCostMaxUsd,
      estimatedTransportCostUsd: estimatedTransportCostUsd,
      costScope: costScope,
      durationMin: durationMin,
      openingHoursNote: openingHoursNote,
      requiresAdvanceBooking: requiresAdvanceBooking,
      imageUrl: imageUrl,
      pricing: pricing ?? this.pricing,
      transitToNext: transitToNext,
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
        if (estimatedCostMinUsd != null)
          'estimatedCostMinUsd': estimatedCostMinUsd,
        if (estimatedCostMaxUsd != null)
          'estimatedCostMaxUsd': estimatedCostMaxUsd,
        'estimatedTransportCostUsd': estimatedTransportCostUsd,
        'costScope': costScope,
        if (durationMin != null) 'durationMin': durationMin,
        if (openingHoursNote != null && openingHoursNote!.isNotEmpty)
          'openingHoursNote': openingHoursNote,
        'requiresAdvanceBooking': requiresAdvanceBooking,
        if (imageUrl != null) 'imageUrl': imageUrl,
        if (pricing != null) 'pricing': pricing!.toMap(),
        if (transitToNext != null) 'transitToNext': transitToNext!.toMap(),
      };
}

class AiBudgetCategoryBreakdown {
  const AiBudgetCategoryBreakdown({
    required this.key,
    required this.label,
    required this.minUserCurrencyMinor,
    required this.maxUserCurrencyMinor,
    this.itemCount = 0,
    this.pricedItemCount = 0,
    this.missingPriceCount = 0,
    this.isSharedCost = false,
    this.note,
  });

  final String key;
  final String label;
  final int minUserCurrencyMinor;
  final int maxUserCurrencyMinor;
  final int itemCount;
  final int pricedItemCount;
  final int missingPriceCount;
  final bool isSharedCost;
  final String? note;

  factory AiBudgetCategoryBreakdown.fromMap(Map<String, dynamic> map) {
    return AiBudgetCategoryBreakdown(
      key: (map['key'] as String?) ?? 'OTHERS',
      label: (map['label'] as String?) ?? 'Others',
      minUserCurrencyMinor:
          (map['minUserCurrencyMinor'] as num?)?.toInt() ?? 0,
      maxUserCurrencyMinor:
          (map['maxUserCurrencyMinor'] as num?)?.toInt() ?? 0,
      itemCount: (map['itemCount'] as num?)?.toInt() ?? 0,
      pricedItemCount: (map['pricedItemCount'] as num?)?.toInt() ?? 0,
      missingPriceCount: (map['missingPriceCount'] as num?)?.toInt() ?? 0,
      isSharedCost: (map['isSharedCost'] as bool?) ?? false,
      note: (map['note'] as String?)?.trim(),
    );
  }

  Map<String, dynamic> toMap() => {
        'key': key,
        'label': label,
        'minUserCurrencyMinor': minUserCurrencyMinor,
        'maxUserCurrencyMinor': maxUserCurrencyMinor,
        'itemCount': itemCount,
        'pricedItemCount': pricedItemCount,
        'missingPriceCount': missingPriceCount,
        'isSharedCost': isSharedCost,
        if (note != null && note!.isNotEmpty) 'note': note,
      };
}

class AiTransportSegment {
  const AiTransportSegment({
    required this.dayIndex,
    this.fromIndex = 0,
    this.toIndex = 1,
    required this.fromTitle,
    required this.toTitle,
    required this.mode,
    this.modeLabel = 'Walk',
    required this.distanceM,
    required this.durationMin,
    this.estimatedCostMinUserMinor,
    this.estimatedCostMaxUserMinor,
    this.costScope = 'FREE',
    this.pricingStatus = 'FREE',
    this.reason = '',
    this.sourceMethod = '',
    this.sourceUrl,
    this.fxBasis,
  });

  final int dayIndex;
  final int fromIndex;
  final int toIndex;
  final String fromTitle;
  final String toTitle;
  final String mode; // 'walk' | 'drive' | 'transit'
  final String modeLabel;
  final int distanceM;
  final int durationMin;
  final int? estimatedCostMinUserMinor;
  final int? estimatedCostMaxUserMinor;
  final String costScope; // 'FREE' | 'PER_PERSON' | 'PER_VEHICLE'
  final String pricingStatus; // 'FREE' | 'VERIFIED' | 'ESTIMATED' | 'UNAVAILABLE'
  final String reason;
  final String sourceMethod;
  final String? sourceUrl;
  final String? fxBasis;

  String get formattedDistance => distanceM >= 1000
      ? '${(distanceM / 1000).toStringAsFixed(1)} km'
      : '$distanceM m';

  factory AiTransportSegment.fromMap(Map<String, dynamic> map) {
    final mode = (map['mode'] as String?) ?? 'walk';
    return AiTransportSegment(
      dayIndex: (map['dayIndex'] as num?)?.toInt() ?? 1,
      fromIndex: (map['fromIndex'] as num?)?.toInt() ?? 0,
      toIndex: (map['toIndex'] as num?)?.toInt() ?? 1,
      fromTitle: (map['fromTitle'] as String?)?.trim() ?? 'Stop',
      toTitle: (map['toTitle'] as String?)?.trim() ?? 'Next stop',
      mode: mode,
      modeLabel: (map['modeLabel'] as String?)?.trim().isNotEmpty == true
          ? (map['modeLabel'] as String).trim()
          : (mode == 'drive'
              ? 'Ride-hailing / Taxi'
              : mode == 'transit'
                  ? 'Public Transit'
                  : 'Walk'),
      distanceM: (map['distanceM'] as num?)?.toInt() ?? 0,
      durationMin: (map['durationMin'] as num?)?.toInt() ?? 1,
      estimatedCostMinUserMinor:
          (map['estimatedCostMinUserMinor'] as num?)?.toInt(),
      estimatedCostMaxUserMinor:
          (map['estimatedCostMaxUserMinor'] as num?)?.toInt(),
      costScope: (map['costScope'] as String?)?.trim() ?? 'FREE',
      pricingStatus: (map['pricingStatus'] as String?)?.trim() ?? 'FREE',
      reason: (map['reason'] as String?)?.trim() ?? '',
      sourceMethod: (map['sourceMethod'] as String?)?.trim() ?? '',
      sourceUrl: (map['sourceUrl'] as String?)?.trim(),
      fxBasis: (map['fxBasis'] as String?)?.trim(),
    );
  }

  Map<String, dynamic> toMap() => {
        'dayIndex': dayIndex,
        'fromIndex': fromIndex,
        'toIndex': toIndex,
        'fromTitle': fromTitle,
        'toTitle': toTitle,
        'mode': mode,
        'modeLabel': modeLabel,
        'distanceM': distanceM,
        'durationMin': durationMin,
        if (estimatedCostMinUserMinor != null)
          'estimatedCostMinUserMinor': estimatedCostMinUserMinor,
        if (estimatedCostMaxUserMinor != null)
          'estimatedCostMaxUserMinor': estimatedCostMaxUserMinor,
        'costScope': costScope,
        'pricingStatus': pricingStatus,
        if (reason.isNotEmpty) 'reason': reason,
        if (sourceMethod.isNotEmpty) 'sourceMethod': sourceMethod,
        if (sourceUrl != null && sourceUrl!.isNotEmpty) 'sourceUrl': sourceUrl,
        if (fxBasis != null && fxBasis!.isNotEmpty) 'fxBasis': fxBasis,
      };
}

class AiBudgetSummary {
  const AiBudgetSummary({
    required this.userBudgetAmount,
    required this.userBudgetCurrency,
    required this.budgetType,
    required this.groupSize,
    this.adultsCount = 1,
    this.childrenCount = 0,
    required this.budgetInUSD,
    required this.destinationCurrency,
    required this.estimatedTotalUsd,
    required this.estimatedTotalDestinationMinor,
    required this.estimatedTotalUserCurrencyMinor,
    this.estimatedMinUserCurrencyMinor,
    this.estimatedMaxUserCurrencyMinor,
    required this.remainingUserCurrencyMinor,
    this.remainingMinUserCurrencyMinor,
    this.remainingMaxUserCurrencyMinor,
    this.budgetStatus = 'INCOMPLETE_ESTIMATE',
    this.budgetStatusReason = '',
    this.isPartialEstimate = false,
    this.missingPriceCount = 0,
    this.missingPriceItems = const [],
    this.planningAssumptions = const [],
    this.optimizationApplied = false,
    this.optimizationNote,
    this.categoryBreakdown = const [],
    this.transportSegments = const [],
    required this.exchangeRateProvider,
    required this.exchangeRateFetchedAt,
    required this.usdToDestinationRate,
    required this.baseToUsdRate,
  });

  final double userBudgetAmount;
  final String userBudgetCurrency;
  final String budgetType;
  final int groupSize;
  final int adultsCount;
  final int childrenCount;
  final double budgetInUSD;
  final String destinationCurrency;
  final double estimatedTotalUsd;
  final int estimatedTotalDestinationMinor;
  final int estimatedTotalUserCurrencyMinor;
  final int? estimatedMinUserCurrencyMinor;
  final int? estimatedMaxUserCurrencyMinor;
  final int remainingUserCurrencyMinor;
  final int? remainingMinUserCurrencyMinor;
  final int? remainingMaxUserCurrencyMinor;
  final String budgetStatus;
  final String budgetStatusReason;
  final bool isPartialEstimate;
  final int missingPriceCount;
  final List<String> missingPriceItems;
  final List<String> planningAssumptions;
  final bool optimizationApplied;
  final String? optimizationNote;
  final List<AiBudgetCategoryBreakdown> categoryBreakdown;
  final List<AiTransportSegment> transportSegments;
  final String exchangeRateProvider;
  final String exchangeRateFetchedAt;
  final double usdToDestinationRate;
  final double baseToUsdRate;

  int get effectiveMinUserMinor =>
      estimatedMinUserCurrencyMinor ?? estimatedTotalUserCurrencyMinor;
  int get effectiveMaxUserMinor =>
      estimatedMaxUserCurrencyMinor ?? estimatedTotalUserCurrencyMinor;
  int get effectiveRemainingMinMinor =>
      remainingMinUserCurrencyMinor ?? remainingUserCurrencyMinor;
  int get effectiveRemainingMaxMinor =>
      remainingMaxUserCurrencyMinor ?? remainingUserCurrencyMinor;

  static const Set<String> _zeroDecimalCurrencies = {
    'JPY',
    'KRW',
    'IDR',
    'VND',
  };

  String formatMinorAmount(int minor, {bool includeCode = true}) {
    final code = userBudgetCurrency.trim().toUpperCase();
    final isNeg = minor < 0;
    final absMajor = minor.abs() / 100.0;
    final zeroDec = _zeroDecimalCurrencies.contains(code);
    final numStr = zeroDec
        ? NumberFormat('#,##0').format(absMajor.round())
        : (absMajor == absMajor.roundToDouble()
            ? NumberFormat('#,##0').format(absMajor.round())
            : NumberFormat('#,##0.00').format(absMajor));
    final prefix = isNeg ? '-' : '';
    return includeCode ? '$prefix$code $numStr' : '$prefix$numStr';
  }

  String formatMinorRange(int minMinor, int maxMinor) {
    if ((maxMinor - minMinor).abs() < 50) {
      return formatMinorAmount(minMinor);
    }
    return '${formatMinorAmount(minMinor)}–${formatMinorAmount(maxMinor, includeCode: false)}';
  }

  String get formattedTotalBudget =>
      formatMinorAmount((userBudgetAmount * 100).round());

  String get formattedEstimatedExpenditure =>
      formatMinorRange(effectiveMinUserMinor, effectiveMaxUserMinor);

  String get formattedRemainingBudget {
    final lo = effectiveRemainingMinMinor;
    final hi = effectiveRemainingMaxMinor;
    if ((hi - lo).abs() < 50) {
      return formatMinorAmount(lo);
    }
    return '${formatMinorAmount(lo)} to ${formatMinorAmount(hi, includeCode: false)}';
  }

  factory AiBudgetSummary.fromMap(Map<String, dynamic> map) {
    final estTotal =
        (map['estimatedTotalUserCurrencyMinor'] as num?)?.toInt() ?? 0;
    final remTotal =
        (map['remainingUserCurrencyMinor'] as num?)?.toInt() ?? 0;
    final rawBreakdown = map['categoryBreakdown'] as List<dynamic>? ?? const [];
    final rawSegments = map['transportSegments'] as List<dynamic>? ?? const [];
    final gSize = (map['groupSize'] as num?)?.toInt() ?? 1;
    final kids = (map['childrenCount'] as num?)?.toInt() ?? 0;
    final adults = (map['adultsCount'] as num?)?.toInt() ??
        (gSize - kids).clamp(1, gSize);
    return AiBudgetSummary(
      userBudgetAmount: (map['userBudgetAmount'] as num?)?.toDouble() ?? 0,
      userBudgetCurrency: (map['userBudgetCurrency'] as String?) ?? 'USD',
      budgetType: (map['budgetType'] as String?) ?? 'PER_PERSON',
      groupSize: gSize,
      adultsCount: adults,
      childrenCount: kids,
      budgetInUSD: (map['budgetInUSD'] as num?)?.toDouble() ?? 0,
      destinationCurrency: (map['destinationCurrency'] as String?) ?? 'USD',
      estimatedTotalUsd: (map['estimatedTotalUsd'] as num?)?.toDouble() ?? 0,
      estimatedTotalDestinationMinor:
          (map['estimatedTotalDestinationMinor'] as num?)?.toInt() ?? 0,
      estimatedTotalUserCurrencyMinor: estTotal,
      estimatedMinUserCurrencyMinor:
          (map['estimatedMinUserCurrencyMinor'] as num?)?.toInt() ?? estTotal,
      estimatedMaxUserCurrencyMinor:
          (map['estimatedMaxUserCurrencyMinor'] as num?)?.toInt() ?? estTotal,
      remainingUserCurrencyMinor: remTotal,
      remainingMinUserCurrencyMinor:
          (map['remainingMinUserCurrencyMinor'] as num?)?.toInt() ?? remTotal,
      remainingMaxUserCurrencyMinor:
          (map['remainingMaxUserCurrencyMinor'] as num?)?.toInt() ?? remTotal,
      budgetStatus:
          (map['budgetStatus'] as String?) ?? 'INCOMPLETE_ESTIMATE',
      budgetStatusReason: (map['budgetStatusReason'] as String?) ?? '',
      isPartialEstimate: (map['isPartialEstimate'] as bool?) ?? false,
      missingPriceCount: (map['missingPriceCount'] as num?)?.toInt() ?? 0,
      missingPriceItems:
          List<String>.from(map['missingPriceItems'] ?? const <String>[]),
      planningAssumptions:
          List<String>.from(map['planningAssumptions'] ?? const <String>[]),
      optimizationApplied: (map['optimizationApplied'] as bool?) ?? false,
      optimizationNote: (map['optimizationNote'] as String?)?.trim(),
      categoryBreakdown: rawBreakdown
          .whereType<Map<String, dynamic>>()
          .map(AiBudgetCategoryBreakdown.fromMap)
          .toList(),
      transportSegments: rawSegments
          .whereType<Map<String, dynamic>>()
          .map(AiTransportSegment.fromMap)
          .toList(),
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
        'adultsCount': adultsCount,
        'childrenCount': childrenCount,
        'budgetInUSD': budgetInUSD,
        'destinationCurrency': destinationCurrency,
        'estimatedTotalUsd': estimatedTotalUsd,
        'estimatedTotalDestinationMinor': estimatedTotalDestinationMinor,
        'estimatedTotalUserCurrencyMinor': estimatedTotalUserCurrencyMinor,
        'estimatedMinUserCurrencyMinor': effectiveMinUserMinor,
        'estimatedMaxUserCurrencyMinor': effectiveMaxUserMinor,
        'remainingUserCurrencyMinor': remainingUserCurrencyMinor,
        'remainingMinUserCurrencyMinor': effectiveRemainingMinMinor,
        'remainingMaxUserCurrencyMinor': effectiveRemainingMaxMinor,
        'budgetStatus': budgetStatus,
        'budgetStatusReason': budgetStatusReason,
        'isPartialEstimate': isPartialEstimate,
        'missingPriceCount': missingPriceCount,
        'missingPriceItems': missingPriceItems,
        'planningAssumptions': planningAssumptions,
        'optimizationApplied': optimizationApplied,
        if (optimizationNote != null && optimizationNote!.isNotEmpty)
          'optimizationNote': optimizationNote,
        'categoryBreakdown':
            categoryBreakdown.map((c) => c.toMap()).toList(),
        if (transportSegments.isNotEmpty)
          'transportSegments':
              transportSegments.map((s) => s.toMap()).toList(),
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
    this.pacingNote,
    this.pricingStatus = 'COMPLETE',
    this.travelInterests = const [],
    this.travelPreferencesSummary = const [],
    this.confirmedExperiences = const [],
    this.confirmedAvoidances = const [],
    this.confirmedSpecialNeeds = const [],
    this.confirmedSurprises = const [],
    this.adultsCount,
    this.childrenCount,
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
  final String? pacingNote;

  /// 'PENDING' when decoupled async DeepSeek pricing lookup is still needed
  /// for uncached stops; 'COMPLETE' once all stops are hydrated.
  final String pricingStatus;
  final List<String> travelInterests;
  final List<String> travelPreferencesSummary;
  final List<String> confirmedExperiences;
  final List<String> confirmedAvoidances;
  final List<String> confirmedSpecialNeeds;
  final List<String> confirmedSurprises;
  final int? adultsCount;
  final int? childrenCount;
  final List<String> highlights;
  final List<AiStopDraft> stops;

  bool get isFlexible => travelDateMode == TravelDateMode.flexibleDuration;

  bool get hasPendingPricing =>
      pricingStatus == 'PENDING' && stops.any((s) => s.pricing == null);

  AiRouteCard copyWith({
    String? pricingStatus,
    AiBudgetSummary? budgetSummary,
    int? totalEstimatedBudgetMinor,
    List<AiStopDraft>? stops,
  }) {
    return AiRouteCard(
      title: title,
      city: city,
      country: country,
      countryCode: countryCode,
      travelDateMode: travelDateMode,
      startDate: startDate,
      endDate: endDate,
      tripDuration: tripDuration,
      preferredTravelPeriod: preferredTravelPeriod,
      days: days,
      currency: currency,
      totalEstimatedBudgetMinor:
          totalEstimatedBudgetMinor ?? this.totalEstimatedBudgetMinor,
      budgetSummary: budgetSummary ?? this.budgetSummary,
      weatherNotice: weatherNotice,
      dateFlexibilityNote: dateFlexibilityNote,
      pacingNote: pacingNote,
      pricingStatus: pricingStatus ?? this.pricingStatus,
      travelInterests: travelInterests,
      travelPreferencesSummary: travelPreferencesSummary,
      confirmedExperiences: confirmedExperiences,
      confirmedAvoidances: confirmedAvoidances,
      confirmedSpecialNeeds: confirmedSpecialNeeds,
      confirmedSurprises: confirmedSurprises,
      adultsCount: adultsCount,
      childrenCount: childrenCount,
      highlights: highlights,
      stops: stops ?? this.stops,
    );
  }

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
      pacingNote: map['pacingNote'] as String?,
      pricingStatus: (map['pricingStatus'] as String?) ?? 'COMPLETE',
      travelInterests:
          List<String>.from(map['travelInterests'] ?? const <String>[]),
      travelPreferencesSummary: List<String>.from(
        map['travelPreferencesSummary'] ?? const <String>[],
      ),
      confirmedExperiences: List<String>.from(
        map['confirmedExperiences'] ?? const <String>[],
      ),
      confirmedAvoidances: List<String>.from(
        map['confirmedAvoidances'] ?? const <String>[],
      ),
      confirmedSpecialNeeds: List<String>.from(
        map['confirmedSpecialNeeds'] ?? const <String>[],
      ),
      confirmedSurprises: List<String>.from(
        map['confirmedSurprises'] ?? const <String>[],
      ),
      adultsCount: (map['adultsCount'] as num?)?.toInt(),
      childrenCount: (map['childrenCount'] as num?)?.toInt(),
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
        if (pacingNote != null) 'pacingNote': pacingNote,
        'pricingStatus': pricingStatus,
        if (travelInterests.isNotEmpty) 'travelInterests': travelInterests,
        if (travelPreferencesSummary.isNotEmpty)
          'travelPreferencesSummary': travelPreferencesSummary,
        if (confirmedExperiences.isNotEmpty)
          'confirmedExperiences': confirmedExperiences,
        if (confirmedAvoidances.isNotEmpty)
          'confirmedAvoidances': confirmedAvoidances,
        if (confirmedSpecialNeeds.isNotEmpty)
          'confirmedSpecialNeeds': confirmedSpecialNeeds,
        if (confirmedSurprises.isNotEmpty)
          'confirmedSurprises': confirmedSurprises,
        if (adultsCount != null) 'adultsCount': adultsCount,
        if (childrenCount != null) 'childrenCount': childrenCount,
        'highlights': highlights,
        'stops': stops.map((s) => s.toMap()).toList(),
      };
}

class AiSourceLink {
  const AiSourceLink({
    required this.title,
    required this.url,
    this.siteName,
  });

  final String title;
  final String url;
  final String? siteName;

  factory AiSourceLink.fromMap(Map<String, dynamic> map) {
    return AiSourceLink(
      title: (map['title'] as String?)?.trim() ?? 'Official Source',
      url: (map['url'] as String?)?.trim() ?? '',
      siteName: (map['siteName'] as String?)?.trim(),
    );
  }

  Map<String, dynamic> toMap() => {
        'title': title,
        'url': url,
        if (siteName != null && siteName!.isNotEmpty) 'siteName': siteName,
      };
}

class AiAttractionItem {
  const AiAttractionItem({
    required this.name,
    required this.location,
    required this.description,
    this.category = 'Attraction',
    this.sourceUrl,
    this.sourceName,
    this.verified = false,
  });

  final String name;
  final String location;
  final String description;
  final String category;
  final String? sourceUrl;
  final String? sourceName;
  final bool verified;

  factory AiAttractionItem.fromMap(Map<String, dynamic> map) {
    return AiAttractionItem(
      name: (map['name'] as String?)?.trim() ?? 'Attraction',
      location: (map['location'] as String?)?.trim() ?? '',
      description: (map['description'] as String?)?.trim() ?? '',
      category: (map['category'] as String?)?.trim().isNotEmpty == true
          ? (map['category'] as String).trim()
          : 'Attraction',
      sourceUrl: (map['sourceUrl'] as String?)?.trim(),
      sourceName: (map['sourceName'] as String?)?.trim(),
      verified: (map['verified'] as bool?) ?? false,
    );
  }

  Map<String, dynamic> toMap() => {
        'name': name,
        'location': location,
        'description': description,
        'category': category,
        if (sourceUrl != null && sourceUrl!.isNotEmpty) 'sourceUrl': sourceUrl,
        if (sourceName != null && sourceName!.isNotEmpty)
          'sourceName': sourceName,
        'verified': verified,
      };
}

class AiPricingCardItem {
  const AiPricingCardItem({
    required this.placeName,
    this.city = '',
    this.country = '',
    required this.pricing,
  });

  final String placeName;
  final String city;
  final String country;
  final PlacePricing pricing;

  String get locationLabel {
    if (city.isNotEmpty && country.isNotEmpty) return '$city, $country';
    if (city.isNotEmpty) return city;
    return country;
  }

  factory AiPricingCardItem.fromMap(Map<String, dynamic> map) {
    final pricingMap = map['pricing'] as Map<String, dynamic>? ?? const {};
    return AiPricingCardItem(
      placeName: (map['placeName'] as String?)?.trim() ?? 'Place',
      city: (map['city'] as String?)?.trim() ?? '',
      country: (map['country'] as String?)?.trim() ?? '',
      pricing: PlacePricing.fromMap(pricingMap),
    );
  }

  Map<String, dynamic> toMap() => {
        'placeName': placeName,
        'city': city,
        'country': country,
        'pricing': pricing.toMap(),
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
    this.prefillHint,
    this.destinationRecommendations = const [],
    this.attractions = const [],
    this.pricingCards = const [],
    this.sources = const [],
    this.intent,
    this.responseType,
    this.preferencesStatus,
    this.pendingRequestPrompt,
    this.applyMode = 'NEW_TRIP',
    this.routeCard,
    this.provider,
    this.fallbackUsed = false,
    this.imageUrl,
    this.localImageBytes,
  });

  final String id;
  final String role; // 'user' | 'assistant'
  final String text;
  final DateTime createdAt;
  final List<String> suggestions;
  final String uiAction;
  final List<String> currencyOptions;
  final List<String> experienceOptions;
  final AiPrefillHint? prefillHint;
  final List<AiDestinationRecommendation> destinationRecommendations;
  final List<AiAttractionItem> attractions;
  final List<AiPricingCardItem> pricingCards;
  final List<AiSourceLink> sources;
  final String? intent;
  final String? responseType;
  final String? preferencesStatus;
  final String? pendingRequestPrompt;
  final String applyMode; // 'NEW_TRIP' | 'SCHEDULE' | 'CHECKLIST'
  final AiRouteCard? routeCard;
  final String? provider;
  final bool fallbackUsed;
  final String? imageUrl;
  final Uint8List? localImageBytes;

  bool get isUser => role == 'user';

  AiChatMessage copyWith({
    AiRouteCard? routeCard,
  }) {
    return AiChatMessage(
      id: id,
      role: role,
      text: text,
      createdAt: createdAt,
      suggestions: suggestions,
      uiAction: uiAction,
      currencyOptions: currencyOptions,
      experienceOptions: experienceOptions,
      prefillHint: prefillHint,
      destinationRecommendations: destinationRecommendations,
      attractions: attractions,
      pricingCards: pricingCards,
      sources: sources,
      intent: intent,
      responseType: responseType,
      preferencesStatus: preferencesStatus,
      pendingRequestPrompt: pendingRequestPrompt,
      applyMode: applyMode,
      routeCard: routeCard ?? this.routeCard,
      provider: provider,
      fallbackUsed: fallbackUsed,
      imageUrl: imageUrl,
      localImageBytes: localImageBytes,
    );
  }

  factory AiChatMessage.fromMap(Map<String, dynamic> map) {
    final rawCreated = map['createdAt'];
    final createdAt = rawCreated is Timestamp
        ? rawCreated.toDate()
        : (rawCreated is String
            ? DateTime.tryParse(rawCreated) ?? DateTime.now()
            : DateTime.now());
    final cardMap = map['routeCard'] as Map<String, dynamic>?;
    final prefillMap = map['prefillHint'] as Map<String, dynamic>?;
    final rawRecs =
        map['destinationRecommendations'] as List<dynamic>? ?? const [];
    final rawAttractions = map['attractions'] as List<dynamic>? ?? const [];
    final rawPricingCards = map['pricingCards'] as List<dynamic>? ?? const [];
    final rawSources = map['sources'] as List<dynamic>? ?? const [];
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
      prefillHint:
          prefillMap != null ? AiPrefillHint.fromMap(prefillMap) : null,
      destinationRecommendations: rawRecs
          .whereType<Map<String, dynamic>>()
          .map(AiDestinationRecommendation.fromMap)
          .toList(),
      attractions: rawAttractions
          .whereType<Map<String, dynamic>>()
          .map(AiAttractionItem.fromMap)
          .toList(),
      pricingCards: rawPricingCards
          .whereType<Map<String, dynamic>>()
          .map(AiPricingCardItem.fromMap)
          .toList(),
      sources: rawSources
          .whereType<Map<String, dynamic>>()
          .map(AiSourceLink.fromMap)
          .where((s) => s.url.isNotEmpty)
          .toList(),
      intent: map['intent'] as String?,
      responseType: map['responseType'] as String?,
      preferencesStatus: map['preferencesStatus'] as String?,
      pendingRequestPrompt: map['pendingRequestPrompt'] as String?,
      applyMode: (map['applyMode'] as String?) ?? 'NEW_TRIP',
      routeCard: cardMap != null ? AiRouteCard.fromMap(cardMap) : null,
      provider: map['provider'] as String?,
      fallbackUsed: (map['fallbackUsed'] as bool?) ?? false,
      imageUrl: map['imageUrl'] as String?,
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
        if (prefillHint != null) 'prefillHint': prefillHint!.toMap(),
        if (destinationRecommendations.isNotEmpty)
          'destinationRecommendations':
              destinationRecommendations.map((d) => d.toMap()).toList(),
        if (attractions.isNotEmpty)
          'attractions': attractions.map((a) => a.toMap()).toList(),
        if (pricingCards.isNotEmpty)
          'pricingCards': pricingCards.map((p) => p.toMap()).toList(),
        if (sources.isNotEmpty)
          'sources': sources.map((s) => s.toMap()).toList(),
        if (intent != null) 'intent': intent,
        if (responseType != null) 'responseType': responseType,
        if (preferencesStatus != null) 'preferencesStatus': preferencesStatus,
        if (pendingRequestPrompt != null)
          'pendingRequestPrompt': pendingRequestPrompt,
        if (applyMode != 'NEW_TRIP') 'applyMode': applyMode,
        if (routeCard != null) 'routeCard': routeCard!.toMap(),
        if (imageUrl != null && imageUrl!.isNotEmpty) 'imageUrl': imageUrl,
        'provider': provider,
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

abstract class AskAiRepository {
  Future<AiTurnResult> sendMessage({
    required String conversationId,
    required String prompt,
    required TravelPlanningState planningState,
    TravelTaste? travelTaste,
    List<AiChatMessage> history = const [],
    Map<String, dynamic>? structuredSelection,
    AiRouteCard? currentRouteCard,
    void Function(AiProgressUpdate update)? onProgress,
    CancelToken? cancelToken,
  });

  Future<Map<String, PlacePricing>> researchPlacePricing({
    required List<Map<String, dynamic>> places,
    CancelToken? cancelToken,
  });

  /// Progressive streaming variant of [researchPlacePricing] that yields chunks
  /// of verified place pricing as each batch resolves. Defaults to yielding the
  /// single batch result from [researchPlacePricing] so test fakes stay compatible.
  Stream<Map<String, PlacePricing>> researchPlacePricingStream({
    required List<Map<String, dynamic>> places,
    CancelToken? cancelToken,
  }) async* {
    if (places.isEmpty) return;
    final res = await researchPlacePricing(
      places: places,
      cancelToken: cancelToken,
    );
    if (res.isNotEmpty) {
      yield res;
    }
  }

  /// Calls backend `POST /api/v1/ai/recalculate-budget` to deterministically
  /// recompute Estimated Expenditure, Remaining Budget, Budget Status, and
  /// Category Breakdown after async pricing or partial activity selection.
  Future<AiBudgetSummary?> recalculateBudget({
    required List<AiStopDraft> stops,
    required AiBudgetSummary currentSummary,
    String pricingStatus = 'COMPLETE',
    bool? budgetIncludesAccommodation,
    bool? budgetIncludesFlights,
    CancelToken? cancelToken,
  }) async =>
      null;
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
    AiRouteCard? currentRouteCard,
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
      if (currentRouteCard != null)
        'currentRouteCard': {
          'title': currentRouteCard.title,
          'city': currentRouteCard.city,
          'country': currentRouteCard.country,
          'days': currentRouteCard.days,
          'currency': currentRouteCard.currency,
          'stops': currentRouteCard.stops
              .map(
                (s) => {
                  'dayIndex': s.dayIndex,
                  'title': s.title,
                  'category': s.category,
                  'startTime': s.startTime,
                  'endTime': s.endTime,
                  'note': s.note,
                  'estimatedCostUsd': s.estimatedCostUsd,
                },
              )
              .toList(),
        },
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
    final prefillMap = data['prefillHint'] as Map<String, dynamic>?;
    final rawRecs =
        data['destinationRecommendations'] as List<dynamic>? ?? const [];
    final rawAttractions = data['attractions'] as List<dynamic>? ?? const [];
    final rawPricingCards = data['pricingCards'] as List<dynamic>? ?? const [];
    final rawSources = data['sources'] as List<dynamic>? ?? const [];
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
      prefillHint:
          prefillMap != null ? AiPrefillHint.fromMap(prefillMap) : null,
      destinationRecommendations: rawRecs
          .whereType<Map<String, dynamic>>()
          .map(AiDestinationRecommendation.fromMap)
          .toList(),
      attractions: rawAttractions
          .whereType<Map<String, dynamic>>()
          .map(AiAttractionItem.fromMap)
          .toList(),
      pricingCards: rawPricingCards
          .whereType<Map<String, dynamic>>()
          .map(AiPricingCardItem.fromMap)
          .toList(),
      sources: rawSources
          .whereType<Map<String, dynamic>>()
          .map(AiSourceLink.fromMap)
          .where((s) => s.url.isNotEmpty)
          .toList(),
      intent: data['intent'] as String?,
      responseType: data['responseType'] as String?,
      preferencesStatus: data['preferencesStatus'] as String?,
      pendingRequestPrompt: data['pendingRequestPrompt'] as String?,
      routeCard: cardMap != null ? AiRouteCard.fromMap(cardMap) : null,
      provider: meta['provider'] as String?,
      fallbackUsed: (meta['fallbackUsed'] as bool?) ?? false,
    );

    return AiTurnResult(message: msg, planningState: updatedState);
  }

  /// Calls POST /api/v1/pricing/research to refresh verified DeepSeek Search/Fetch
  /// place pricing when stops are added, renamed, or trip dates change.
  @override
  Future<Map<String, PlacePricing>> researchPlacePricing({
    required List<Map<String, dynamic>> places,
    CancelToken? cancelToken,
  }) async {
    if (places.isEmpty) return const {};
    final json = await _api.postJson(
      '/api/v1/pricing/research',
      body: {'places': places},
      cancelToken: cancelToken,
    );
    final data = json['data'] as Map<String, dynamic>? ?? const {};
    final rawResults = data['results'] as List<dynamic>? ?? const [];
    final out = <String, PlacePricing>{};
    for (final entry in rawResults.whereType<Map<String, dynamic>>()) {
      final key = (entry['placeId'] as String?)?.trim().isNotEmpty == true
          ? (entry['placeId'] as String).trim()
          : (entry['placeName'] as String?)?.trim().toLowerCase() ?? '';
      final pMap = entry['pricing'] as Map<String, dynamic>?;
      if (key.isNotEmpty && pMap != null) {
        out[key] = PlacePricing.fromMap(pMap);
      }
    }
    return out;
  }

  /// Streams progressive verified pricing updates from
  /// `POST /api/v1/pricing/research/stream` (NDJSON), with automatic fallback
  /// to `POST /api/v1/pricing/research` if stream transport fails.
  @override
  Stream<Map<String, PlacePricing>> researchPlacePricingStream({
    required List<Map<String, dynamic>> places,
    CancelToken? cancelToken,
  }) async* {
    if (places.isEmpty) return;
    var receivedAny = false;
    try {
      await for (final event in _api.postNdjsonStream(
        '/api/v1/pricing/research/stream',
        body: {'places': places},
        cancelToken: cancelToken,
      )) {
        final type = event['type'] as String?;
        if (type == 'price_update') {
          final rawResults = event['results'] as List<dynamic>? ?? const [];
          final chunk = <String, PlacePricing>{};
          for (final entry in rawResults.whereType<Map<String, dynamic>>()) {
            final key = (entry['placeId'] as String?)?.trim().isNotEmpty == true
                ? (entry['placeId'] as String).trim()
                : (entry['placeName'] as String?)?.trim().toLowerCase() ?? '';
            final pMap = entry['pricing'] as Map<String, dynamic>?;
            if (key.isNotEmpty && pMap != null) {
              chunk[key] = PlacePricing.fromMap(pMap);
            }
          }
          if (chunk.isNotEmpty) {
            receivedAny = true;
            yield chunk;
          }
        } else if (type == 'error') {
          break;
        }
      }
    } on ApiException catch (e) {
      if (e.code == 'GENERATION_CANCELLED') rethrow;
      if (!receivedAny) {
        final fallback = await researchPlacePricing(
          places: places,
          cancelToken: cancelToken,
        );
        if (fallback.isNotEmpty) yield fallback;
      }
    } catch (_) {
      if (cancelToken?.isCancelled ?? false) return;
      if (!receivedAny) {
        final fallback = await researchPlacePricing(
          places: places,
          cancelToken: cancelToken,
        );
        if (fallback.isNotEmpty) yield fallback;
      }
    }
  }

  @override
  Future<AiBudgetSummary?> recalculateBudget({
    required List<AiStopDraft> stops,
    required AiBudgetSummary currentSummary,
    String pricingStatus = 'COMPLETE',
    bool? budgetIncludesAccommodation,
    bool? budgetIncludesFlights,
    CancelToken? cancelToken,
  }) async {
    try {
      final json = await _api.postJson(
        '/api/v1/ai/recalculate-budget',
        body: {
          'stops': stops.map((s) => s.toMap()).toList(),
          'userBudgetAmount': currentSummary.userBudgetAmount,
          'userBudgetCurrency': currentSummary.userBudgetCurrency,
          'destinationCurrency': currentSummary.destinationCurrency,
          'budgetType': currentSummary.budgetType,
          'groupSize': currentSummary.groupSize,
          'adultsCount': currentSummary.adultsCount,
          'childrenCount': currentSummary.childrenCount,
          'budgetIncludesAccommodation': ?budgetIncludesAccommodation,
          'budgetIncludesFlights': ?budgetIncludesFlights,
          'pricingStatus': pricingStatus,
          'optimizationApplied': currentSummary.optimizationApplied,
          'optimizationNote': ?currentSummary.optimizationNote,
        },
        cancelToken: cancelToken,
      );
      final data = json['data'] as Map<String, dynamic>? ?? const {};
      final summaryMap = data['budgetSummary'] as Map<String, dynamic>?;
      return summaryMap != null ? AiBudgetSummary.fromMap(summaryMap) : null;
    } catch (_) {
      return null;
    }
  }
}
