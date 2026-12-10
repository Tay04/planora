import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';

enum TravelDateMode {
  specificDates,
  flexibleDuration;

  String get apiValue => switch (this) {
        TravelDateMode.specificDates => 'SPECIFIC_DATES',
        TravelDateMode.flexibleDuration => 'FLEXIBLE_DURATION',
      };

  static TravelDateMode fromString(String? value) {
    if (value == 'FLEXIBLE_DURATION') return TravelDateMode.flexibleDuration;
    return TravelDateMode.specificDates;
  }
}

enum TripStatus {
  active,
  upcoming,
  completed,
  trashed;

  String get label => switch (this) {
        TripStatus.active => 'In Progress',
        TripStatus.upcoming => 'Upcoming',
        TripStatus.completed => 'Completed',
        TripStatus.trashed => 'Trashed',
      };

  static TripStatus fromString(String? value) {
    return TripStatus.values.firstWhere(
      (s) => s.name == value,
      orElse: () => TripStatus.upcoming,
    );
  }
}

class TripDestination {
  const TripDestination({
    required this.city,
    required this.country,
    this.lat = 0,
    this.lng = 0,
  });

  final String city;
  final String country;
  final double lat;
  final double lng;

  factory TripDestination.fromMap(Map<String, dynamic>? map) {
    if (map == null) {
      return const TripDestination(city: 'Unknown', country: '');
    }
    return TripDestination(
      city: (map['city'] as String?) ?? 'Unknown',
      country: (map['country'] as String?) ?? '',
      lat: (map['lat'] as num?)?.toDouble() ?? 0,
      lng: (map['lng'] as num?)?.toDouble() ?? 0,
    );
  }

  Map<String, dynamic> toMap() => {
        'city': city,
        'country': country,
        'lat': lat,
        'lng': lng,
      };
}

class TripMember {
  const TripMember({
    required this.uid,
    required this.name,
    required this.initials,
    required this.role,
  });

  final String uid;
  final String name;
  final String initials;
  final String role; // 'owner' | 'editor'

  factory TripMember.fromMap(String uid, Map<String, dynamic> map) {
    return TripMember(
      uid: uid,
      name: (map['name'] as String?) ?? 'Traveler',
      initials: (map['initials'] as String?) ?? 'TR',
      role: (map['role'] as String?) ?? 'editor',
    );
  }

  Map<String, dynamic> toMap() => {
        'name': name,
        'initials': initials,
        'role': role,
      };
}

class TripLedgerConfig {
  const TripLedgerConfig({
    this.baseCurrency = 'SGD',
    this.settlementCurrency = 'USD',
    this.budgetMinor = 0,
    this.sharePersonalByDefault = false,
    this.personalVisibilityByUid = const {},
  });

  final String baseCurrency;
  final String settlementCurrency;
  final int budgetMinor;
  final bool sharePersonalByDefault;
  final Map<String, bool> personalVisibilityByUid;

  /// Returns true if `uid` explicitly enabled sharing their personal spending
  /// with fellow trip members in Record Book Settings.
  bool isPersonalSharedFor(String uid) {
    if (personalVisibilityByUid.containsKey(uid)) {
      return personalVisibilityByUid[uid] == true;
    }
    return sharePersonalByDefault;
  }

  /// Set of member UIDs who have explicitly enabled sharing personal spending.
  Set<String> get sharedPersonalUids {
    return personalVisibilityByUid.entries
        .where((e) => e.value == true)
        .map((e) => e.key)
        .toSet();
  }

  TripLedgerConfig copyWith({
    String? baseCurrency,
    String? settlementCurrency,
    int? budgetMinor,
    bool? sharePersonalByDefault,
    Map<String, bool>? personalVisibilityByUid,
  }) {
    return TripLedgerConfig(
      baseCurrency: baseCurrency ?? this.baseCurrency,
      settlementCurrency: settlementCurrency ?? this.settlementCurrency,
      budgetMinor: budgetMinor ?? this.budgetMinor,
      sharePersonalByDefault:
          sharePersonalByDefault ?? this.sharePersonalByDefault,
      personalVisibilityByUid:
          personalVisibilityByUid ?? this.personalVisibilityByUid,
    );
  }

  factory TripLedgerConfig.fromMap(Map<String, dynamic>? map) {
    if (map == null) return const TripLedgerConfig();
    final rawVis =
        map['personalVisibilityByUid'] as Map<String, dynamic>? ?? const {};
    final parsedVis = <String, bool>{};
    rawVis.forEach((k, v) {
      if (v is bool) parsedVis[k] = v;
    });
    return TripLedgerConfig(
      baseCurrency: (map['baseCurrency'] as String?) ?? 'SGD',
      settlementCurrency: (map['settlementCurrency'] as String?) ?? 'USD',
      budgetMinor: (map['budgetMinor'] as num?)?.toInt() ?? 0,
      sharePersonalByDefault:
          (map['sharePersonalByDefault'] as bool?) ?? false,
      personalVisibilityByUid: parsedVis,
    );
  }

  Map<String, dynamic> toMap() => {
        'baseCurrency': baseCurrency,
        'settlementCurrency': settlementCurrency,
        'budgetMinor': budgetMinor,
        'sharePersonalByDefault': sharePersonalByDefault,
        'personalVisibilityByUid': personalVisibilityByUid,
      };
}

/// Maps 1-to-1 to Firestore `trips/{tripId}` document.
/// Supports both SPECIFIC_DATES (non-null startDate/endDate) and
/// FLEXIBLE_DURATION (startDate = null, endDate = null, tripDuration = 1..30).
class Trip {
  const Trip({
    required this.id,
    required this.title,
    required this.destination,
    this.travelDateMode = TravelDateMode.specificDates,
    this.startDate,
    this.endDate,
    this.tripDuration,
    this.preferredTravelPeriod,
    this.groupSize,
    this.budgetType,
    this.budgetCurrency,
    this.userBudgetMinor,
    required this.status,
    required this.createdBy,
    required this.createdWithAI,
    required this.memberIds,
    required this.members,
    required this.ledgerConfig,
    required this.stopCount,
    required this.totalSpentMinor,
    required this.updatedAt,
  });

  final String id;
  final String title;
  final TripDestination destination;
  final TravelDateMode travelDateMode;
  final DateTime? startDate;
  final DateTime? endDate;
  final int? tripDuration;
  final String? preferredTravelPeriod;
  final int? groupSize;
  final String? budgetType;
  final String? budgetCurrency;
  final int? userBudgetMinor;
  final TripStatus status;
  final String createdBy;
  final bool createdWithAI;
  final List<String> memberIds;
  final Map<String, TripMember> members;
  final TripLedgerConfig ledgerConfig;
  final int stopCount;
  final int totalSpentMinor;
  final DateTime updatedAt;

  bool get isFlexible =>
      travelDateMode == TravelDateMode.flexibleDuration ||
      startDate == null ||
      endDate == null;

  int get totalDays {
    if (!isFlexible && startDate != null && endDate != null) {
      final diff = endDate!.difference(startDate!).inDays + 1;
      if (diff >= 1) return diff;
    }
    final dur = tripDuration ?? 1;
    return dur < 1 ? 1 : dur;
  }

  int get totalNights => totalDays > 1 ? totalDays - 1 : 0;

  String get formattedDateRange {
    if (isFlexible) {
      final dayLabel = totalDays == 1 ? '1 Day' : '$totalDays Days';
      final period = preferredTravelPeriod?.trim();
      if (period != null && period.isNotEmpty) {
        return 'Flexible · $dayLabel · $period';
      }
      return 'Flexible · $dayLabel';
    }
    final fmt = DateFormat('MMM dd, yyyy');
    if (totalDays == 1) {
      return '${fmt.format(startDate!)} · 1 Day';
    }
    final shortFmt = DateFormat('MMM dd');
    return '${shortFmt.format(startDate!)} - ${fmt.format(endDate!)} · $totalDays Days, $totalNights Nights';
  }

  String dayTabLabel(int dayIndex) {
    if (dayIndex == 0) return 'Unscheduled';
    if (isFlexible || startDate == null) {
      return 'Day $dayIndex';
    }
    final date = startDate!.add(Duration(days: dayIndex - 1));
    return DateFormat('MMM dd E').format(date);
  }

  String dayHeadingLabel(int dayIndex) {
    if (dayIndex == 0) return 'Unscheduled Ideas';
    if (isFlexible || startDate == null) {
      return 'Day $dayIndex';
    }
    final date = startDate!.add(Duration(days: dayIndex - 1));
    return 'Day $dayIndex — ${DateFormat('d MMMM yyyy').format(date)}';
  }

  Trip copyWith({
    String? title,
    TripDestination? destination,
    TravelDateMode? travelDateMode,
    DateTime? startDate,
    DateTime? endDate,
    bool clearDates = false,
    int? tripDuration,
    String? preferredTravelPeriod,
    int? groupSize,
    String? budgetType,
    String? budgetCurrency,
    int? userBudgetMinor,
    TripStatus? status,
    bool? createdWithAI,
    List<String>? memberIds,
    Map<String, TripMember>? members,
    TripLedgerConfig? ledgerConfig,
    int? stopCount,
    int? totalSpentMinor,
    DateTime? updatedAt,
  }) {
    return Trip(
      id: id,
      title: title ?? this.title,
      destination: destination ?? this.destination,
      travelDateMode: travelDateMode ?? this.travelDateMode,
      startDate: clearDates ? null : (startDate ?? this.startDate),
      endDate: clearDates ? null : (endDate ?? this.endDate),
      tripDuration: tripDuration ?? this.tripDuration,
      preferredTravelPeriod:
          preferredTravelPeriod ?? this.preferredTravelPeriod,
      groupSize: groupSize ?? this.groupSize,
      budgetType: budgetType ?? this.budgetType,
      budgetCurrency: budgetCurrency ?? this.budgetCurrency,
      userBudgetMinor: userBudgetMinor ?? this.userBudgetMinor,
      status: status ?? this.status,
      createdBy: createdBy,
      createdWithAI: createdWithAI ?? this.createdWithAI,
      memberIds: memberIds ?? this.memberIds,
      members: members ?? this.members,
      ledgerConfig: ledgerConfig ?? this.ledgerConfig,
      stopCount: stopCount ?? this.stopCount,
      totalSpentMinor: totalSpentMinor ?? this.totalSpentMinor,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory Trip.fromMap(String id, Map<String, dynamic> map) {
    final rawMembers = map['members'] as Map<String, dynamic>? ?? {};
    final parsedMembers = <String, TripMember>{};
    rawMembers.forEach((uid, value) {
      if (value is Map<String, dynamic>) {
        parsedMembers[uid] = TripMember.fromMap(uid, value);
      }
    });

    DateTime? parseNullableDate(dynamic raw) {
      if (raw == null) return null;
      if (raw is Timestamp) return raw.toDate();
      if (raw is String && raw.trim().isNotEmpty) {
        return DateTime.tryParse(raw);
      }
      return null;
    }

    final parsedStart = parseNullableDate(map['startDate']);
    final parsedEnd = parseNullableDate(map['endDate']);
    final rawMode = map['travelDateMode'] as String?;
    final mode = rawMode != null
        ? TravelDateMode.fromString(rawMode)
        : (parsedStart == null || parsedEnd == null
            ? TravelDateMode.flexibleDuration
            : TravelDateMode.specificDates);

    final rawDuration = (map['tripDuration'] as num?)?.toInt();
    final effectiveDuration = rawDuration ??
        (parsedStart != null && parsedEnd != null
            ? (parsedEnd.difference(parsedStart).inDays + 1).clamp(1, 30)
            : 1);

    return Trip(
      id: id,
      title: (map['title'] as String?) ?? 'Untitled Trip',
      destination: TripDestination.fromMap(
        map['destination'] as Map<String, dynamic>?,
      ),
      travelDateMode: mode,
      startDate: mode == TravelDateMode.flexibleDuration ? null : parsedStart,
      endDate: mode == TravelDateMode.flexibleDuration ? null : parsedEnd,
      tripDuration: effectiveDuration,
      preferredTravelPeriod: map['preferredTravelPeriod'] as String?,
      groupSize: (map['groupSize'] as num?)?.toInt(),
      budgetType: map['budgetType'] as String?,
      budgetCurrency: map['budgetCurrency'] as String?,
      userBudgetMinor: (map['userBudgetMinor'] as num?)?.toInt(),
      status: TripStatus.fromString(map['status'] as String?),
      createdBy: (map['createdBy'] as String?) ?? '',
      createdWithAI: (map['createdWithAI'] as bool?) ?? false,
      memberIds: List<String>.from(map['memberIds'] ?? const <String>[]),
      members: parsedMembers,
      ledgerConfig: TripLedgerConfig.fromMap(
        map['ledgerConfig'] as Map<String, dynamic>?,
      ),
      stopCount: (map['stopCount'] as num?)?.toInt() ?? 0,
      totalSpentMinor: (map['totalSpentMinor'] as num?)?.toInt() ?? 0,
      updatedAt: parseNullableDate(map['updatedAt']) ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() => {
        'title': title,
        'destination': destination.toMap(),
        'travelDateMode': travelDateMode.apiValue,
        'startDate': isFlexible || startDate == null
            ? null
            : DateFormat('yyyy-MM-dd').format(startDate!),
        'endDate': isFlexible || endDate == null
            ? null
            : DateFormat('yyyy-MM-dd').format(endDate!),
        'tripDuration': totalDays,
        if (preferredTravelPeriod != null)
          'preferredTravelPeriod': preferredTravelPeriod,
        if (groupSize != null) 'groupSize': groupSize,
        if (budgetType != null) 'budgetType': budgetType,
        if (budgetCurrency != null) 'budgetCurrency': budgetCurrency,
        if (userBudgetMinor != null) 'userBudgetMinor': userBudgetMinor,
        'status': status.name,
        'createdBy': createdBy,
        'createdWithAI': createdWithAI,
        'memberIds': memberIds,
        'members': members.map((k, v) => MapEntry(k, v.toMap())),
        'ledgerConfig': ledgerConfig.toMap(),
        'stopCount': stopCount,
        'totalSpentMinor': totalSpentMinor,
        'updatedAt': Timestamp.fromDate(updatedAt),
      };
}

class TransitInfo {
  const TransitInfo({
    required this.mode,
    required this.distanceM,
    required this.durationMin,
  });

  final String mode; // 'walk' | 'drive' | 'transit'
  final int distanceM;
  final int durationMin;

  String get formatted {
    final prefix = switch (mode) {
      'drive' => 'Drive',
      'transit' => 'Transit',
      _ => 'Walk',
    };
    final dist = distanceM >= 1000
        ? '${(distanceM / 1000).toStringAsFixed(1)} km'
        : '$distanceM m';
    return '$prefix $dist · $durationMin min';
  }

  factory TransitInfo.fromMap(Map<String, dynamic> map) {
    return TransitInfo(
      mode: (map['mode'] as String?) ?? 'walk',
      distanceM: (map['distanceM'] as num?)?.toInt() ?? 0,
      durationMin: (map['durationMin'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toMap() => {
        'mode': mode,
        'distanceM': distanceM,
        'durationMin': durationMin,
      };
}

/// Maps 1-to-1 to Firestore `trips/{tripId}/stops/{stopId}` document.
class TripStop {
  const TripStop({
    required this.id,
    required this.dayIndex,
    required this.orderRank,
    required this.title,
    required this.category,
    required this.startTime,
    required this.endTime,
    this.statusBadge,
    required this.note,
    this.address = '',
    this.lat = 0,
    this.lng = 0,
    this.transitToNext,
    required this.updatedBy,
  });

  final String id;
  final int dayIndex; // 1..N for scheduled days, 0 for Unscheduled
  final double orderRank;
  final String title;
  final String category;
  final String startTime;
  final String endTime;
  final String? statusBadge; // 'BOOKED' | 'NEXT' | 'NOW' | null
  final String note;
  final String address;
  final double lat;
  final double lng;
  final TransitInfo? transitToNext;
  final String updatedBy;

  String get timeRange =>
      endTime.isEmpty ? startTime : '$startTime - $endTime';

  TripStop copyWith({
    int? dayIndex,
    double? orderRank,
    String? title,
    String? category,
    String? startTime,
    String? endTime,
    String? statusBadge,
    String? note,
    String? address,
    double? lat,
    double? lng,
    TransitInfo? transitToNext,
    String? updatedBy,
  }) {
    return TripStop(
      id: id,
      dayIndex: dayIndex ?? this.dayIndex,
      orderRank: orderRank ?? this.orderRank,
      title: title ?? this.title,
      category: category ?? this.category,
      startTime: startTime ?? this.startTime,
      endTime: endTime ?? this.endTime,
      statusBadge: statusBadge ?? this.statusBadge,
      note: note ?? this.note,
      address: address ?? this.address,
      lat: lat ?? this.lat,
      lng: lng ?? this.lng,
      transitToNext: transitToNext ?? this.transitToNext,
      updatedBy: updatedBy ?? this.updatedBy,
    );
  }

  factory TripStop.fromMap(String id, Map<String, dynamic> map) {
    final loc = map['location'] as Map<String, dynamic>?;
    final transit = map['transitToNext'] as Map<String, dynamic>?;

    final resolvedAddress =
        (loc?['address'] as String?) ?? (map['address'] as String?) ?? '';
    final resolvedLat =
        ((loc?['lat'] ?? map['lat']) as num?)?.toDouble() ?? 0;
    final resolvedLng =
        ((loc?['lng'] ?? loc?['lon'] ?? map['lng'] ?? map['lon']) as num?)
                ?.toDouble() ??
            0;

    return TripStop(
      id: id,
      dayIndex: (map['dayIndex'] as num?)?.toInt() ?? 1,
      orderRank: (map['orderRank'] as num?)?.toDouble() ?? 1000.0,
      title: (map['title'] as String?) ?? 'Untitled Stop',
      category: (map['category'] as String?) ?? 'Landmark',
      startTime: (map['startTime'] as String?) ?? '09:00',
      endTime: (map['endTime'] as String?) ?? '10:00',
      statusBadge: map['statusBadge'] as String?,
      note: (map['note'] as String?) ?? '',
      address: resolvedAddress,
      lat: resolvedLat,
      lng: resolvedLng,
      transitToNext: transit != null ? TransitInfo.fromMap(transit) : null,
      updatedBy: (map['updatedBy'] as String?) ?? '',
    );
  }

  Map<String, dynamic> toMap() => {
        'dayIndex': dayIndex,
        'orderRank': orderRank,
        'title': title,
        'category': category,
        'startTime': startTime,
        'endTime': endTime,
        'statusBadge': statusBadge,
        'note': note,
        'location': {
          'address': address,
          'lat': lat,
          'lng': lng,
        },
        if (transitToNext != null) 'transitToNext': transitToNext!.toMap(),
        'updatedBy': updatedBy,
      };
}

/// Maps to Firestore `saved_folders/{folderId}` document.
class SavedFolder {
  const SavedFolder({
    required this.id,
    required this.ownerId,
    required this.title,
    required this.spotCount,
    required this.city,
  });

  final String id;
  final String ownerId;
  final String title;
  final int spotCount;
  final String city;

  factory SavedFolder.fromMap(String id, Map<String, dynamic> map) {
    return SavedFolder(
      id: id,
      ownerId: (map['ownerId'] as String?) ?? '',
      title: (map['title'] as String?) ?? 'Saved Collection',
      spotCount: (map['spotCount'] as num?)?.toInt() ?? 0,
      city: (map['city'] as String?) ?? '',
    );
  }
}
