import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import '../../expense_tracker/domain/expense_models.dart';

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
    this.photoUrl,
  });

  final String uid;
  final String name;
  final String initials;
  final String role; // 'owner' | 'editor' | 'viewer'
  final String? photoUrl;

  factory TripMember.fromMap(String uid, Map<String, dynamic> map) {
    final rawPhoto = (map['photoUrl'] as String?)?.trim();
    return TripMember(
      uid: uid,
      name: (map['name'] as String?) ?? 'Traveler',
      initials: (map['initials'] as String?) ?? 'TR',
      role: (map['role'] as String?) ?? 'editor',
      photoUrl: (rawPhoto != null && rawPhoto.isNotEmpty) ? rawPhoto : null,
    );
  }

  Map<String, dynamic> toMap() => {
        'name': name,
        'initials': initials,
        'role': role,
        if (photoUrl != null && photoUrl!.trim().isNotEmpty)
          'photoUrl': photoUrl!.trim(),
      };
}

class TripLedgerConfig {
  const TripLedgerConfig({
    this.baseCurrency = 'SGD',
    String? settlementCurrency,
    this.budgetMinor = 0,
    this.sharePersonalByDefault = false,
    this.personalVisibilityByUid = const {},
    this.memberBudgetsMinor = const {},
    this.unjoinedSlotBudgetMinor,
  }) : settlementCurrency = settlementCurrency ?? baseCurrency;

  final String baseCurrency;
  final String settlementCurrency;
  final int budgetMinor;
  final bool sharePersonalByDefault;
  final Map<String, bool> personalVisibilityByUid;

  /// Individual budgets per member UID in `settlementCurrency` minor units.
  /// Group Budget dynamically equals the sum of all members' budgets +
  /// reserved shares for unjoined planned travellers.
  final Map<String, int> memberBudgetsMinor;

  /// Reserved per-traveller budget in `settlementCurrency` minor units for
  /// planned travellers who have not yet joined Planora.
  final int? unjoinedSlotBudgetMinor;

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
    Map<String, int>? memberBudgetsMinor,
    int? unjoinedSlotBudgetMinor,
    bool clearUnjoinedSlotBudget = false,
  }) {
    return TripLedgerConfig(
      baseCurrency: baseCurrency ?? this.baseCurrency,
      settlementCurrency: settlementCurrency ?? this.settlementCurrency,
      budgetMinor: budgetMinor ?? this.budgetMinor,
      sharePersonalByDefault:
          sharePersonalByDefault ?? this.sharePersonalByDefault,
      personalVisibilityByUid:
          personalVisibilityByUid ?? this.personalVisibilityByUid,
      memberBudgetsMinor: memberBudgetsMinor ?? this.memberBudgetsMinor,
      unjoinedSlotBudgetMinor: clearUnjoinedSlotBudget
          ? null
          : (unjoinedSlotBudgetMinor ?? this.unjoinedSlotBudgetMinor),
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
    final rawMemberBudgets =
        map['memberBudgetsMinor'] as Map<String, dynamic>? ?? const {};
    final parsedMemberBudgets = <String, int>{};
    rawMemberBudgets.forEach((k, v) {
      if (v is num) parsedMemberBudgets[k] = v.toInt().clamp(0, 100000000);
    });
    final rawUnjoined = map['unjoinedSlotBudgetMinor'];
    final parsedUnjoined =
        rawUnjoined is num ? rawUnjoined.toInt().clamp(0, 100000000) : null;
    final baseCur = (map['baseCurrency'] as String?) ?? 'SGD';
    return TripLedgerConfig(
      baseCurrency: baseCur,
      settlementCurrency: (map['settlementCurrency'] as String?) ?? baseCur,
      budgetMinor: (map['budgetMinor'] as num?)?.toInt() ?? 0,
      sharePersonalByDefault:
          (map['sharePersonalByDefault'] as bool?) ?? false,
      personalVisibilityByUid: parsedVis,
      memberBudgetsMinor: parsedMemberBudgets,
      unjoinedSlotBudgetMinor: parsedUnjoined,
    );
  }

  Map<String, dynamic> toMap() => {
        'baseCurrency': baseCurrency,
        'settlementCurrency': settlementCurrency,
        'budgetMinor': budgetMinor,
        'sharePersonalByDefault': sharePersonalByDefault,
        'personalVisibilityByUid': personalVisibilityByUid,
        if (memberBudgetsMinor.isNotEmpty)
          'memberBudgetsMinor': memberBudgetsMinor,
        if (unjoinedSlotBudgetMinor != null)
          'unjoinedSlotBudgetMinor': unjoinedSlotBudgetMinor,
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
    this.coverPhotoUrl,
    required this.status,
    required this.createdBy,
    required this.createdWithAI,
    this.aiSaveOperationId,
    this.travelPreferences,
    this.aiBudgetSummary,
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
  final String? coverPhotoUrl;
  final TripStatus status;
  final String createdBy;
  final bool createdWithAI;
  final String? aiSaveOperationId;
  final Map<String, List<String>>? travelPreferences;
  final Map<String, dynamic>? aiBudgetSummary;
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

  /// Resolves the canonical member role (`owner`, `editor`, `viewer`, or `none`)
  /// for [uid] based on `createdBy` and the live `members` map.
  String roleFor(String? uid) {
    if (uid == null || uid.isEmpty) return 'none';
    if (createdBy == uid) return 'owner';
    final raw = members[uid]?.role.trim().toLowerCase();
    if (raw == 'owner') return 'owner';
    if (raw == 'viewer') return 'viewer';
    if (raw == 'editor') return 'editor';
    return memberIds.contains(uid) ? 'editor' : 'none';
  }

  /// True only for the trip Owner (`createdBy == uid`).
  bool isOwner(String? uid) => uid != null && uid.isNotEmpty && createdBy == uid;

  /// True for Owners and Editors; strictly false for Viewers and non-members.
  bool canEdit(String? uid) {
    final role = roleFor(uid);
    return role == 'owner' || role == 'editor';
  }

  /// True for invited members whose live role is `viewer`.
  bool isViewer(String? uid) => roleFor(uid) == 'viewer';

  /// Planned number of travellers configured on this Trip Plan.
  /// Always uses `groupSize` when configured (never `memberIds.length`);
  /// falls back to `memberIds.length` only on legacy trips with `groupSize == null`.
  int get effectiveTravellerCount {
    if (groupSize != null && groupSize! >= 1) return groupSize!;
    return memberIds.length > 1 ? memberIds.length : 1;
  }

  /// True for a 1-person Solo Trip (hides group split & budget-type controls).
  bool get isSoloTrip => effectiveTravellerCount <= 1;

  /// True when the trip's budget was configured as Budget Per Person.
  bool get isPerPersonBudget =>
      (budgetType ?? '').trim().toUpperCase() == 'PER_PERSON';

  /// Authoritative currency of the saved budget amount prior to FX conversion.
  String get effectiveBudgetCurrency {
    final bc = budgetCurrency?.trim().toUpperCase();
    if (userBudgetMinor != null && bc != null && bc.isNotEmpty) {
      return bc;
    }
    return ledgerConfig.settlementCurrency.toUpperCase();
  }

  /// Authoritative entered budget in minor units prior to FX conversion.
  int get effectiveEnteredBudgetMinor {
    if (userBudgetMinor != null && userBudgetMinor! >= 0) {
      return userBudgetMinor!;
    }
    return ledgerConfig.budgetMinor < 0 ? 0 : ledgerConfig.budgetMinor;
  }

  /// Resolves Personal Budget (for [currentUid] when provided) and Group Budget
  /// in the trip's active Settlement Currency.
  ///
  /// When any member has set an individual budget (`ledgerConfig.memberBudgetsMinor`),
  /// Group Budget dynamically equals:
  /// `Sum(all joined members' individual budgets) + (unjoined planned travellers × reserved slot budget)`.
  TripBudgetBreakdown resolveBudgetBreakdown({
    double? fxRateToSettlement,
    String? currentUid,
  }) {
    final base = ExpenseMath.computeTripBudgetBreakdown(
      enteredBudgetMinor: effectiveEnteredBudgetMinor,
      enteredCurrency: effectiveBudgetCurrency,
      settlementCurrency: ledgerConfig.settlementCurrency,
      isPerPerson: isPerPersonBudget,
      travellerCount: effectiveTravellerCount,
      fxRateToSettlement: fxRateToSettlement,
    );
    if (base.fxConversionMissing) return base;

    final joinedUids = memberIds.isNotEmpty
        ? memberIds
        : (createdBy.isNotEmpty ? [createdBy] : const <String>[]);
    final defaultPerPerson = base.personalBudgetMinor;
    final slotBudget =
        ledgerConfig.unjoinedSlotBudgetMinor ?? defaultPerPerson;

    final resolvedMembers = <String, int>{};
    for (final uid in joinedUids) {
      resolvedMembers[uid] =
          ledgerConfig.memberBudgetsMinor[uid] ?? defaultPerPerson;
    }
    final unjoinedCount =
        (effectiveTravellerCount - resolvedMembers.length).clamp(0, 50);

    final hasCustom = ledgerConfig.memberBudgetsMinor.isNotEmpty ||
        ledgerConfig.unjoinedSlotBudgetMinor != null;

    final int groupMinor;
    final int personalMinor;
    if (hasCustom) {
      groupMinor = resolvedMembers.values.fold<int>(0, (s, v) => s + v) +
          (unjoinedCount * slotBudget);
      if (currentUid != null && resolvedMembers.containsKey(currentUid)) {
        personalMinor = resolvedMembers[currentUid]!;
      } else if (createdBy.isNotEmpty &&
          resolvedMembers.containsKey(createdBy)) {
        personalMinor = resolvedMembers[createdBy]!;
      } else {
        personalMinor = defaultPerPerson;
      }
    } else {
      groupMinor = base.groupBudgetMinor;
      personalMinor = base.personalBudgetMinor;
    }

    return TripBudgetBreakdown(
      personalBudgetMinor: personalMinor,
      groupBudgetMinor: groupMinor,
      enteredBudgetMinor: base.enteredBudgetMinor,
      settlementCurrency: base.settlementCurrency,
      travellerCount: base.travellerCount,
      isPerPerson: base.isPerPerson,
      fxConversionMissing: false,
      memberBudgetsMinor: resolvedMembers,
      unjoinedCount: unjoinedCount,
      unjoinedSlotBudgetMinor: slotBudget,
    );
  }

  int get totalDays {
    if (!isFlexible && startDate != null && endDate != null) {
      final diff = endDate!.difference(startDate!).inDays + 1;
      if (diff >= 1) return diff;
    }
    final dur = tripDuration ?? 1;
    return dur < 1 ? 1 : dur;
  }

  int get totalNights => totalDays > 1 ? totalDays - 1 : 0;

  static DateTime _dateOnly(DateTime dt) => DateTime(dt.year, dt.month, dt.day);

  /// Derives the real-time trip status from `startDate`, `endDate`, and `now`,
  /// while respecting `TripStatus.trashed`.
  TripStatus effectiveStatus([DateTime? now]) {
    if (status == TripStatus.trashed) return TripStatus.trashed;
    if (!isFlexible && startDate != null && endDate != null) {
      final today = _dateOnly(now ?? DateTime.now());
      final start = _dateOnly(startDate!);
      final end = _dateOnly(endDate!);
      if (today.isBefore(start)) return TripStatus.upcoming;
      if (today.isAfter(end)) return TripStatus.completed;
      return TripStatus.active;
    }
    return status == TripStatus.completed
        ? TripStatus.completed
        : TripStatus.upcoming;
  }

  /// 1-based current day number when the trip is In Progress, otherwise `null`.
  int? currentDayNumber([DateTime? now]) {
    if (effectiveStatus(now) != TripStatus.active || startDate == null) {
      return null;
    }
    final today = _dateOnly(now ?? DateTime.now());
    final start = _dateOnly(startDate!);
    final day = today.difference(start).inDays + 1;
    return day.clamp(1, totalDays);
  }

  /// Calendar days remaining until `startDate` for dated Upcoming trips.
  int? daysUntilStart([DateTime? now]) {
    if (effectiveStatus(now) != TripStatus.upcoming || startDate == null) {
      return null;
    }
    final today = _dateOnly(now ?? DateTime.now());
    final start = _dateOnly(startDate!);
    final diff = start.difference(today).inDays;
    return diff < 0 ? 0 : diff;
  }

  /// Progress bar fraction: `currentDay / totalDays` when In Progress, `0.0` when Upcoming.
  double progressFraction([DateTime? now]) {
    final currentDay = currentDayNumber(now);
    if (currentDay == null) return 0.0;
    final safeDays = totalDays < 1 ? 1 : totalDays;
    return (currentDay / safeDays).clamp(0.0, 1.0);
  }

  /// Selects the top hero card trip strictly by travel schedule:
  /// 1. In Progress trips (earliest start date first)
  /// 2. Earliest Upcoming trip (ascending start date; flexible trips only if no dated upcoming trips exist)
  /// 3. Never Completed or Trashed; never ordered by createdAt/updatedAt/last visited.
  static Trip? selectFeaturedHeroTrip(List<Trip> trips, {DateTime? now}) {
    final activeTrips = <Trip>[];
    final upcomingDated = <Trip>[];
    final upcomingFlexible = <Trip>[];

    for (final trip in trips) {
      final eff = trip.effectiveStatus(now);
      if (eff == TripStatus.trashed || eff == TripStatus.completed) continue;
      if (eff == TripStatus.active) {
        activeTrips.add(trip);
      } else if (eff == TripStatus.upcoming) {
        if (!trip.isFlexible && trip.startDate != null) {
          upcomingDated.add(trip);
        } else {
          upcomingFlexible.add(trip);
        }
      }
    }

    if (activeTrips.isNotEmpty) {
      activeTrips.sort((a, b) {
        final aStart = a.startDate ?? DateTime(9999);
        final bStart = b.startDate ?? DateTime(9999);
        final cmp = aStart.compareTo(bStart);
        if (cmp != 0) return cmp;
        return a.id.compareTo(b.id);
      });
      return activeTrips.first;
    }

    if (upcomingDated.isNotEmpty) {
      upcomingDated.sort((a, b) {
        final cmp = a.startDate!.compareTo(b.startDate!);
        if (cmp != 0) return cmp;
        return a.id.compareTo(b.id);
      });
      return upcomingDated.first;
    }

    if (upcomingFlexible.isNotEmpty) {
      upcomingFlexible.sort((a, b) => a.id.compareTo(b.id));
      return upcomingFlexible.first;
    }

    return null;
  }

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

  /// Concise date/day label for Version History summaries (e.g. `Dec 20` or `Day 2`).
  String shortDayLabel(int dayIndex) {
    if (dayIndex == 0) return 'Unscheduled';
    if (isFlexible || startDate == null) {
      return 'Day $dayIndex';
    }
    final date = startDate!.add(Duration(days: dayIndex - 1));
    return DateFormat('MMM d').format(date);
  }

  /// Calendar years spanned by this trip based strictly on its travel dates
  /// (never creation date). Returns empty for flexible trips without dates.
  Set<int> get travelYears {
    if (isFlexible || startDate == null) return const {};
    final startY = startDate!.year;
    final endY = (endDate ?? startDate!).year;
    final low = startY <= endY ? startY : endY;
    final high = startY <= endY ? endY : startY;
    return {for (int y = low; y <= high; y++) y};
  }

  static String _clampStr(String value, int maxLen, {String fallback = ''}) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return fallback;
    if (trimmed.length <= maxLen) return trimmed;
    return trimmed.substring(0, maxLen).trim();
  }

  static String? _normalizeBudgetType(String? raw) {
    if (raw == null) return null;
    final upper = raw.trim().toUpperCase().replaceAll(' ', '_');
    if (upper == 'PER_PERSON') return 'PER_PERSON';
    if (upper == 'TOTAL_GROUP' || upper == 'TOTAL') return 'TOTAL_GROUP';
    return null;
  }

  static String? _normalizeCurrencyOrNull(String? raw) {
    if (raw == null) return null;
    final cleaned = raw.trim().toUpperCase();
    if (cleaned.length >= 3 && cleaned.length <= 4) return cleaned;
    return null;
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
    String? coverPhotoUrl,
    bool clearCoverPhoto = false,
    TripStatus? status,
    bool? createdWithAI,
    String? aiSaveOperationId,
    Map<String, List<String>>? travelPreferences,
    Map<String, dynamic>? aiBudgetSummary,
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
      coverPhotoUrl:
          clearCoverPhoto ? null : (coverPhotoUrl ?? this.coverPhotoUrl),
      status: status ?? this.status,
      createdBy: createdBy,
      createdWithAI: createdWithAI ?? this.createdWithAI,
      aiSaveOperationId: aiSaveOperationId ?? this.aiSaveOperationId,
      travelPreferences: travelPreferences ?? this.travelPreferences,
      aiBudgetSummary: aiBudgetSummary ?? this.aiBudgetSummary,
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
      coverPhotoUrl: map['coverPhotoUrl'] as String?,
      status: TripStatus.fromString(map['status'] as String?),
      createdBy: (map['createdBy'] as String?) ?? '',
      createdWithAI: (map['createdWithAI'] as bool?) ?? false,
      aiSaveOperationId: (map['aiSaveOperationId'] as String?)?.trim(),
      travelPreferences: _parseTravelPreferencesMap(map['travelPreferences']),
      aiBudgetSummary: map['aiBudgetSummary'] is Map<String, dynamic>
          ? Map<String, dynamic>.from(
              map['aiBudgetSummary'] as Map<String, dynamic>,
            )
          : null,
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

  Map<String, dynamic> toMap() {
    final safeTitle = _clampStr(title, 140, fallback: 'Untitled Trip');
    final safeCity = _clampStr(destination.city, 80, fallback: 'Destination');
    final safeCountry = _clampStr(destination.country, 60);
    final safePeriod = preferredTravelPeriod != null
        ? _clampStr(preferredTravelPeriod!, 80)
        : null;
    final safeBudgetType = _normalizeBudgetType(budgetType);
    final safeBudgetCurrency = _normalizeCurrencyOrNull(budgetCurrency);
    final safeBaseCurrency =
        _normalizeCurrencyOrNull(ledgerConfig.baseCurrency) ?? 'SGD';
    final safeSettlementCurrency =
        _normalizeCurrencyOrNull(ledgerConfig.settlementCurrency) ??
            safeBaseCurrency;
    final safeLedger = ledgerConfig.copyWith(
      baseCurrency: safeBaseCurrency,
      settlementCurrency: safeSettlementCurrency,
      budgetMinor: ledgerConfig.budgetMinor < 0 ? 0 : ledgerConfig.budgetMinor,
    );
    final safeCover = coverPhotoUrl?.trim();
    final validCover =
        (safeCover != null && safeCover.isNotEmpty && safeCover.length <= 1500)
            ? safeCover
            : null;
    final safeDuration = totalDays.clamp(1, 30);

    final safeSaveOpId = aiSaveOperationId != null
        ? _clampStr(aiSaveOperationId!, 128)
        : null;
    final cleanTravelPrefs = _sanitizeTravelPreferencesMap(travelPreferences);

    return {
      'title': safeTitle,
      'destination': {
        'city': safeCity,
        'country': safeCountry,
        'lat': destination.lat.isFinite ? destination.lat : 0.0,
        'lng': destination.lng.isFinite ? destination.lng : 0.0,
      },
      'travelDateMode': isFlexible
          ? TravelDateMode.flexibleDuration.apiValue
          : TravelDateMode.specificDates.apiValue,
      'startDate': isFlexible || startDate == null
          ? null
          : DateFormat('yyyy-MM-dd').format(startDate!),
      'endDate': isFlexible || endDate == null
          ? null
          : DateFormat('yyyy-MM-dd').format(endDate!),
      'tripDuration': safeDuration,
      if (safePeriod != null && safePeriod.isNotEmpty)
        'preferredTravelPeriod': safePeriod,
      if (groupSize != null) 'groupSize': groupSize!.clamp(1, 50),
      'budgetType': ?safeBudgetType,
      'budgetCurrency': ?safeBudgetCurrency,
      if (userBudgetMinor != null && userBudgetMinor! >= 0)
        'userBudgetMinor': userBudgetMinor,
      'coverPhotoUrl': ?validCover,
      'status': status.name,
      'createdBy': createdBy,
      'createdWithAI': createdWithAI,
      if (safeSaveOpId != null && safeSaveOpId.isNotEmpty)
        'aiSaveOperationId': safeSaveOpId,
      'travelPreferences': ?cleanTravelPrefs,
      'aiBudgetSummary': ?aiBudgetSummary,
      'memberIds': memberIds,
      'members': members.map((k, v) => MapEntry(k, v.toMap())),
      'ledgerConfig': safeLedger.toMap(),
      'stopCount': stopCount.clamp(0, 500),
      'totalSpentMinor': totalSpentMinor < 0 ? 0 : totalSpentMinor,
      'updatedAt': Timestamp.fromDate(updatedAt),
    };
  }

  static Map<String, List<String>>? _parseTravelPreferencesMap(dynamic raw) {
    if (raw is! Map) return null;
    const allowed = [
      'interests',
      'experiences',
      'avoidances',
      'specialNeeds',
      'surprises',
    ];
    final out = <String, List<String>>{};
    for (final key in allowed) {
      final list = raw[key];
      if (list is List && list.isNotEmpty) {
        out[key] = list.map((e) => e.toString()).toList();
      }
    }
    return out.isEmpty ? null : out;
  }

  static Map<String, List<String>>? _sanitizeTravelPreferencesMap(
    Map<String, List<String>>? raw,
  ) {
    if (raw == null || raw.isEmpty) return null;
    const allowed = [
      'interests',
      'experiences',
      'avoidances',
      'specialNeeds',
      'surprises',
    ];
    final out = <String, List<String>>{};
    for (final key in allowed) {
      final list = raw[key];
      if (list != null && list.isNotEmpty) {
        out[key] = list
            .map((e) => _clampStr(e, 80))
            .where((e) => e.isNotEmpty)
            .take(15)
            .toList();
      }
    }
    return out.isEmpty ? null : out;
  }
}

class TransitInfo {
  const TransitInfo({
    required this.mode,
    this.modeLabel,
    required this.distanceM,
    required this.durationMin,
    this.reason,
    this.pricingStatus,
    this.estimatedCostMinUserMinor,
    this.estimatedCostMaxUserMinor,
    this.costScope,
    this.sourceMethod,
    this.sourceUrl,
  });

  final String mode; // 'walk' | 'drive' | 'transit'
  final String? modeLabel;
  final int distanceM;
  final int durationMin;
  final String? reason;
  final String? pricingStatus; // 'FREE' | 'VERIFIED' | 'ESTIMATED' | 'UNAVAILABLE'
  final int? estimatedCostMinUserMinor;
  final int? estimatedCostMaxUserMinor;
  final String? costScope; // 'FREE' | 'PER_PERSON' | 'PER_VEHICLE'
  final String? sourceMethod;
  final String? sourceUrl;

  String get effectiveModeLabel {
    if (modeLabel != null && modeLabel!.trim().isNotEmpty) {
      return modeLabel!.trim();
    }
    return switch (mode) {
      'drive' => 'Ride-hailing / Taxi',
      'transit' => 'Public Transit',
      _ => 'Walk',
    };
  }

  String get formattedDistance => distanceM >= 1000
      ? '${(distanceM / 1000).toStringAsFixed(1)} km'
      : '$distanceM m';

  String get formatted {
    final prefix = switch (mode) {
      'drive' => 'Drive',
      'transit' => 'Transit',
      _ => 'Walk',
    };
    return '$prefix $formattedDistance · $durationMin min';
  }

  factory TransitInfo.fromMap(Map<String, dynamic> map) {
    return TransitInfo(
      mode: (map['mode'] as String?) ?? 'walk',
      modeLabel: (map['modeLabel'] as String?)?.trim(),
      distanceM: (map['distanceM'] as num?)?.toInt() ?? 0,
      durationMin: (map['durationMin'] as num?)?.toInt() ?? 0,
      reason: (map['reason'] as String?)?.trim(),
      pricingStatus: (map['pricingStatus'] as String?)?.trim(),
      estimatedCostMinUserMinor:
          (map['estimatedCostMinUserMinor'] as num?)?.toInt(),
      estimatedCostMaxUserMinor:
          (map['estimatedCostMaxUserMinor'] as num?)?.toInt(),
      costScope: (map['costScope'] as String?)?.trim(),
      sourceMethod: (map['sourceMethod'] as String?)?.trim(),
      sourceUrl: (map['sourceUrl'] as String?)?.trim(),
    );
  }

  Map<String, dynamic> toMap() {
    String? clampOpt(String? raw, int maxLen) {
      final t = raw?.trim();
      if (t == null || t.isEmpty) return null;
      return t.length <= maxLen ? t : t.substring(0, maxLen).trim();
    }

    final safeMode =
        (mode == 'drive' || mode == 'transit' || mode == 'walk') ? mode : 'walk';
    final safeModeLabel = clampOpt(modeLabel, 60);
    final safeReason = clampOpt(reason, 300);
    final safePricingStatus = switch (pricingStatus?.trim().toUpperCase()) {
      'FREE' => 'FREE',
      'VERIFIED' => 'VERIFIED',
      'ESTIMATED' => 'ESTIMATED',
      'UNAVAILABLE' => 'UNAVAILABLE',
      _ => null,
    };
    final safeCostScope = switch (costScope?.trim().toUpperCase()) {
      'FREE' => 'FREE',
      'PER_PERSON' => 'PER_PERSON',
      'PER_VEHICLE' => 'PER_VEHICLE',
      _ => null,
    };
    final safeSourceMethod = clampOpt(sourceMethod, 200);
    final rawUrl = clampOpt(sourceUrl, 1500);
    final safeUrl = (rawUrl != null &&
            (rawUrl.startsWith('http://') || rawUrl.startsWith('https://')))
        ? rawUrl
        : null;

    return {
      'mode': safeMode,
      'modeLabel': ?safeModeLabel,
      'distanceM': distanceM < 0 ? 0 : distanceM,
      'durationMin': durationMin < 0 ? 0 : durationMin,
      'reason': ?safeReason,
      'pricingStatus': ?safePricingStatus,
      if (estimatedCostMinUserMinor != null && estimatedCostMinUserMinor! >= 0)
        'estimatedCostMinUserMinor': estimatedCostMinUserMinor,
      if (estimatedCostMaxUserMinor != null && estimatedCostMaxUserMinor! >= 0)
        'estimatedCostMaxUserMinor': estimatedCostMaxUserMinor,
      'costScope': ?safeCostScope,
      'sourceMethod': ?safeSourceMethod,
      'sourceUrl': ?safeUrl,
    };
  }
}

/// Unified Place-Based Pricing attached to AI route stops and Firestore TripStops.
/// All values come from real-time DeepSeek Search/Fetch evidence (never hardcoded or
/// fabricated). Legacy stops without `pricing` deserialize with `pricing == null`.
class PlacePricing {
  const PlacePricing({
    required this.type,
    this.minAmount,
    this.maxAmount,
    this.currency,
    this.unit,
    required this.description,
    this.childPriceText,
    this.sourceName,
    this.sourceUrl,
    this.sourceType = 'UNKNOWN',
    required this.checkedAt,
    this.applicableDate,
    this.dateDependent = false,
    required this.verificationStatus,
    this.evidenceText,
  });

  /// 'FREE' | 'FIXED' | 'FROM' | 'RANGE' | 'OPTIONAL' | 'UNKNOWN'
  final String type;
  final double? minAmount;
  final double? maxAmount;
  final String? currency;
  final String? unit;
  final String description;
  final String? childPriceText;
  final String? sourceName;
  final String? sourceUrl;
  final String sourceType;
  final String checkedAt;
  final String? applicableDate;
  final bool dateDependent;

  /// 'VERIFIED' | 'DATE_DEPENDENT_ESTIMATE' | 'UNAVAILABLE' | 'TEMPORARILY_UNAVAILABLE'
  final String verificationStatus;
  final String? evidenceText;

  bool get isFree => type == 'FREE' && verificationStatus == 'VERIFIED';
  bool get isOptional => type == 'OPTIONAL';
  bool get isTemporarilyUnavailable =>
      verificationStatus == 'TEMPORARILY_UNAVAILABLE';
  bool get isUnavailable =>
      type == 'UNKNOWN' ||
      verificationStatus == 'UNAVAILABLE' ||
      verificationStatus == 'TEMPORARILY_UNAVAILABLE';

  bool get hasValidSourceUrl {
    final u = sourceUrl?.trim() ?? '';
    return u.startsWith('https://') || u.startsWith('http://');
  }

  /// Concise UI badge text (e.g. "FREE", "From SGD 76 / adult", "SGD 5 / dish",
  /// "MYR 20–30 / person", "Optional spending", "Price temporarily unavailable").
  String get displayLabel {
    if (isTemporarilyUnavailable) return 'Price temporarily unavailable';
    if (type == 'UNKNOWN' || verificationStatus == 'UNAVAILABLE') {
      return 'Price unavailable';
    }
    if (type == 'FREE') return 'FREE';
    if (type == 'OPTIONAL') return 'Optional spending';

    final cur = (currency ?? '').trim().toUpperCase();
    final minVal = minAmount;
    if (cur.isEmpty || minVal == null || minVal <= 0) {
      return description.trim().isNotEmpty ? description.trim() : 'Price unavailable';
    }

    String fmtAmt(double v) =>
        v == v.roundToDouble() ? NumberFormat('#,##0').format(v.round()) : v.toStringAsFixed(2);
    final unitSuffix = (unit != null && unit!.trim().isNotEmpty)
        ? ' / ${unit!.trim()}'
        : '';

    final String base;
    if (type == 'FROM') {
      base = 'From $cur ${fmtAmt(minVal)}$unitSuffix';
    } else if (type == 'RANGE' && maxAmount != null && maxAmount! > minVal) {
      base = '$cur ${fmtAmt(minVal)}–${fmtAmt(maxAmount!)}$unitSuffix';
    } else {
      base = '$cur ${fmtAmt(minVal)}$unitSuffix';
    }

    if (dateDependent && verificationStatus == 'DATE_DEPENDENT_ESTIMATE') {
      return '$base · Prices vary by date';
    }
    return base;
  }

  String sourceActionLabel(String category) {
    final low = category.trim().toLowerCase();
    if (low.contains('food') || low.contains('dining') || low.contains('cafe')) {
      return 'View menu';
    }
    if (type == 'FIXED' || type == 'FROM' || type == 'RANGE') {
      return 'View tickets';
    }
    return 'Source';
  }

  /// Concise human-friendly pricing verification status label for Planned Costs UI.
  String get statusLabel {
    if (isTemporarilyUnavailable) return 'Temporarily unavailable';
    if (isUnavailable) return 'Unverified';
    if (isFree) return 'Free admission';
    if (isOptional) return 'Optional spending';
    if (dateDependent || verificationStatus == 'DATE_DEPENDENT_ESTIMATE') {
      return 'Date-dependent';
    }
    if (type == 'FROM') return 'Starting price';
    if (type == 'RANGE') return 'Estimated range';
    return 'Verified';
  }

  /// Creates an immutable ReferencePriceSnapshot stored alongside an actual ExpenseItem.
  ReferencePriceSnapshot toReferenceSnapshot() => ReferencePriceSnapshot(
        pricingType: type,
        minAmount: minAmount,
        maxAmount: maxAmount,
        currency: currency,
        unit: unit,
        ticketType: ReferencePriceSnapshot.inferTicketType(unit),
        sourceName: sourceName,
        sourceUrl: sourceUrl,
        checkedAt: checkedAt,
        applicableDate: applicableDate,
        dateDependent: dateDependent,
        verificationStatus: verificationStatus,
        description: description,
      );

  factory PlacePricing.fromMap(Map<String, dynamic> map) {
    return PlacePricing(
      type: (map['type'] as String?)?.trim().toUpperCase() ?? 'UNKNOWN',
      minAmount: (map['minAmount'] as num?)?.toDouble(),
      maxAmount: (map['maxAmount'] as num?)?.toDouble(),
      currency: (map['currency'] as String?)?.trim(),
      unit: (map['unit'] as String?)?.trim(),
      description: (map['description'] as String?)?.trim().isNotEmpty == true
          ? (map['description'] as String).trim()
          : 'Price unavailable',
      childPriceText: (map['childPriceText'] as String?)?.trim(),
      sourceName: (map['sourceName'] as String?)?.trim(),
      sourceUrl: (map['sourceUrl'] as String?)?.trim(),
      sourceType: (map['sourceType'] as String?)?.trim() ?? 'UNKNOWN',
      checkedAt: (map['checkedAt'] as String?)?.trim() ??
          DateTime.now().toUtc().toIso8601String(),
      applicableDate: (map['applicableDate'] as String?)?.trim(),
      dateDependent: (map['dateDependent'] as bool?) ?? false,
      verificationStatus:
          (map['verificationStatus'] as String?)?.trim().toUpperCase() ??
              'UNAVAILABLE',
      evidenceText: (map['evidenceText'] as String?)?.trim(),
    );
  }

  Map<String, dynamic> toMap() {
    String? clampNullable(String? raw, int maxLen) {
      final t = raw?.trim();
      if (t == null || t.isEmpty) return null;
      return t.length <= maxLen ? t : t.substring(0, maxLen).trim();
    }

    final safeUrl = clampNullable(sourceUrl, 1500);
    final validUrl = (safeUrl != null &&
            (safeUrl.startsWith('https://') || safeUrl.startsWith('http://')))
        ? safeUrl
        : null;

    return {
      'type': type,
      if (minAmount != null && minAmount!.isFinite && minAmount! >= 0)
        'minAmount': minAmount,
      if (maxAmount != null && maxAmount!.isFinite && maxAmount! >= 0)
        'maxAmount': maxAmount,
      if (clampNullable(currency, 4) != null)
        'currency': clampNullable(currency, 4)!.toUpperCase(),
      if (clampNullable(unit, 40) != null) 'unit': clampNullable(unit, 40),
      'description': clampNullable(description, 240) ?? 'Price unavailable',
      if (clampNullable(childPriceText, 120) != null)
        'childPriceText': clampNullable(childPriceText, 120),
      if (clampNullable(sourceName, 100) != null)
        'sourceName': clampNullable(sourceName, 100),
      'sourceUrl': ?validUrl,
      'sourceType': sourceType,
      'checkedAt': clampNullable(checkedAt, 40) ??
          DateTime.now().toUtc().toIso8601String(),
      if (clampNullable(applicableDate, 20) != null)
        'applicableDate': clampNullable(applicableDate, 20),
      'dateDependent': dateDependent,
      'verificationStatus': verificationStatus,
      if (clampNullable(evidenceText, 500) != null)
        'evidenceText': clampNullable(evidenceText, 500),
    };
  }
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
    this.imageUrl,
    this.pricing,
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
  final String? imageUrl;
  final PlacePricing? pricing;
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
    String? imageUrl,
    PlacePricing? pricing,
    bool clearPricing = false,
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
      imageUrl: imageUrl ?? this.imageUrl,
      pricing: clearPricing ? null : (pricing ?? this.pricing),
      transitToNext: transitToNext ?? this.transitToNext,
      updatedBy: updatedBy ?? this.updatedBy,
    );
  }

  factory TripStop.fromMap(String id, Map<String, dynamic> map) {
    final loc = map['location'] as Map<String, dynamic>?;
    final transit = map['transitToNext'] as Map<String, dynamic>?;
    final pricingMap = map['pricing'] as Map<String, dynamic>?;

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
      imageUrl: map['imageUrl'] as String?,
      pricing: pricingMap != null ? PlacePricing.fromMap(pricingMap) : null,
      transitToNext: transit != null ? TransitInfo.fromMap(transit) : null,
      updatedBy: (map['updatedBy'] as String?) ?? '',
    );
  }

  Map<String, dynamic> toMap() {
    String clamp(String raw, int maxLen, {String fallback = ''}) {
      final t = raw.trim();
      if (t.isEmpty) return fallback;
      return t.length <= maxLen ? t : t.substring(0, maxLen).trim();
    }

    final safeImg = imageUrl?.trim();
    final validImg = (safeImg != null &&
            safeImg.isNotEmpty &&
            safeImg.length <= 2000 &&
            (safeImg.startsWith('http://') || safeImg.startsWith('https://')))
        ? safeImg
        : null;
    final safeBadge = statusBadge != null ? clamp(statusBadge!, 24) : null;

    return {
      'dayIndex': dayIndex.clamp(0, 60),
      'orderRank': orderRank.isFinite ? orderRank : 1000.0,
      'title': clamp(title, 120, fallback: 'Stop'),
      'category': clamp(category, 40, fallback: 'Landmark'),
      'startTime': clamp(startTime, 20),
      'endTime': clamp(endTime, 20),
      'statusBadge': (safeBadge != null && safeBadge.isNotEmpty) ? safeBadge : null,
      'note': clamp(note, 1000),
      'location': {
        'address': clamp(address, 250),
        'lat': lat.isFinite ? lat : 0.0,
        'lng': lng.isFinite ? lng : 0.0,
      },
      'imageUrl': ?validImg,
      if (pricing != null) 'pricing': pricing!.toMap(),
      if (transitToNext != null) 'transitToNext': transitToNext!.toMap(),
      'updatedBy': clamp(updatedBy, 128),
    };
  }
}

/// Real saved version snapshot stored in Firestore `trips/{tripId}/versions/{versionId}`.
class TripVersionSnapshot {
  const TripVersionSnapshot({
    required this.id,
    required this.tripId,
    required this.label,
    required this.savedByUid,
    required this.savedByName,
    this.savedByInitials = '',
    this.savedByPhotoUrl,
    required this.createdAt,
    DateTime? updatedAt,
    DateTime? windowStartAt,
    required this.title,
    required this.travelDateMode,
    this.startDate,
    this.endDate,
    required this.tripDuration,
    this.coverPhotoUrl,
    required this.stops,
    this.changeFingerprint = '',
    this.latestAppliedFingerprint = '',
  })  : updatedAt = updatedAt ?? createdAt,
        windowStartAt = windowStartAt ?? createdAt;

  final String id;
  final String tripId;
  final String label;
  final String savedByUid;
  final String savedByName;
  final String savedByInitials;
  final String? savedByPhotoUrl;
  final DateTime createdAt;
  final DateTime updatedAt;
  /// Fixed timestamp of the first edit in this 5-minute merge window so
  /// continuous edits never slide the window infinitely into a single version.
  final DateTime windowStartAt;
  final String title;
  final TravelDateMode travelDateMode;
  final DateTime? startDate;
  final DateTime? endDate;
  final int tripDuration;
  final String? coverPhotoUrl;
  final List<TripStop> stops;
  final String changeFingerprint;
  final String latestAppliedFingerprint;

  /// Human-readable description of what changed (alias of `label`).
  String get summary => label;

  /// Whether this version represents an atomic milestone that should not be
  /// merged with subsequent edits inside the 5-minute auto-save window.
  bool get isMilestone {
    final lower = label.toLowerCase();
    return lower == 'created the trip' ||
        lower == 'restored a previous version' ||
        lower == 'saved before version restore';
  }

  String get initials {
    if (savedByInitials.trim().isNotEmpty) return savedByInitials.trim();
    final parts = savedByName.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return 'TR';
    if (parts.length == 1) {
      final w = parts.first;
      return w.substring(0, w.length >= 2 ? 2 : 1).toUpperCase();
    }
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  /// Deterministic content fingerprint used to avoid duplicate snapshots when
  /// nothing actually changed.
  static String computeFingerprint({
    required String title,
    required TravelDateMode travelDateMode,
    DateTime? startDate,
    DateTime? endDate,
    required int tripDuration,
    String? coverPhotoUrl,
    required List<TripStop> stops,
  }) {
    final sortedStops = [...stops]
      ..sort((a, b) {
        final d = a.dayIndex.compareTo(b.dayIndex);
        if (d != 0) return d;
        final r = a.orderRank.compareTo(b.orderRank);
        if (r != 0) return r;
        return a.id.compareTo(b.id);
      });
    final startStr = startDate == null ? '' : DateFormat('yyyy-MM-dd').format(startDate);
    final endStr = endDate == null ? '' : DateFormat('yyyy-MM-dd').format(endDate);
    final stopSig = sortedStops
        .map(
          (s) =>
              '${s.dayIndex}|${s.orderRank.toStringAsFixed(2)}|${s.title}|${s.category}|${s.startTime}|${s.endTime}|${s.note}|${s.address}|${s.lat.toStringAsFixed(4)}|${s.lng.toStringAsFixed(4)}|${s.imageUrl ?? ''}',
        )
        .join(';;');
    return '${title.trim()}#${travelDateMode.apiValue}#$startStr#$endStr#$tripDuration#${coverPhotoUrl ?? ''}#$stopSig';
  }

  /// Merges two concise edit summaries within the 5-minute auto-save window
  /// without ever nesting or duplicating phrases, and accumulates stop counts
  /// (e.g. "Added 1 stop" + "Added 1 stop" -> "Added 2 stops").
  static String mergeSummaries(String existing, String incoming) {
    final cleanExisting = existing.trim();
    final cleanIncoming = incoming.trim();
    if (cleanExisting.isEmpty) return cleanIncoming;
    if (cleanIncoming.isEmpty ||
        cleanExisting.toLowerCase() == cleanIncoming.toLowerCase()) {
      return cleanExisting;
    }
    final parts = cleanExisting
        .split(' · ')
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();

    // Aggregate repeated "Added N stop(s)" or "Deleted N stop(s)" entries cleanly
    final addRegex = RegExp(r'^Added (\d+) stops?$', caseSensitive: false);
    final delRegex = RegExp(r'^Deleted (\d+) stops?$', caseSensitive: false);

    final inAdd = addRegex.firstMatch(cleanIncoming);
    if (inAdd != null) {
      final inCount = int.tryParse(inAdd.group(1) ?? '1') ?? 1;
      for (int i = 0; i < parts.length; i++) {
        final exAdd = addRegex.firstMatch(parts[i]);
        if (exAdd != null) {
          final total = (int.tryParse(exAdd.group(1) ?? '1') ?? 1) + inCount;
          parts[i] = 'Added $total ${total == 1 ? 'stop' : 'stops'}';
          return parts.join(' · ');
        }
      }
    }

    final inDel = delRegex.firstMatch(cleanIncoming);
    if (inDel != null) {
      final inCount = int.tryParse(inDel.group(1) ?? '1') ?? 1;
      for (int i = 0; i < parts.length; i++) {
        final exDel = delRegex.firstMatch(parts[i]);
        if (exDel != null) {
          final total = (int.tryParse(exDel.group(1) ?? '1') ?? 1) + inCount;
          parts[i] = 'Deleted $total ${total == 1 ? 'stop' : 'stops'}';
          return parts.join(' · ');
        }
      }
    }

    if (parts.any((p) => p.toLowerCase() == cleanIncoming.toLowerCase())) {
      return parts.join(' · ');
    }
    parts.add(cleanIncoming);
    return parts.join(' · ');
  }

  /// Formats a clean English relative time label (`Just now`, `2 min ago`, etc.).
  static String formatRelativeTime(DateTime timestamp, {DateTime? now}) {
    final ref = now ?? DateTime.now();
    final diff = ref.difference(timestamp);
    if (diff.inSeconds < 60) return 'Just now';
    if (diff.inMinutes < 60) {
      final m = diff.inMinutes;
      return m == 1 ? '1 min ago' : '$m min ago';
    }
    if (diff.inHours < 24) {
      final h = diff.inHours;
      return h == 1 ? '1 hour ago' : '$h hours ago';
    }
    if (diff.inDays == 1) return 'Yesterday';
    if (diff.inDays < 7) return '${diff.inDays} days ago';
    return DateFormat('MMM d, yyyy').format(timestamp);
  }

  /// Builds a read-only [Trip] view combining this snapshot's plan data with
  /// the live trip's destination & non-versioned metadata for previewing.
  Trip toPreviewTrip(Trip baseTrip) {
    final flexible = travelDateMode == TravelDateMode.flexibleDuration ||
        startDate == null ||
        endDate == null;
    return baseTrip.copyWith(
      title: title,
      travelDateMode: travelDateMode,
      startDate: flexible ? null : startDate,
      endDate: flexible ? null : endDate,
      clearDates: flexible,
      tripDuration: tripDuration,
      coverPhotoUrl: coverPhotoUrl,
      clearCoverPhoto: coverPhotoUrl == null,
      stopCount: stops.length,
    );
  }

  factory TripVersionSnapshot.fromMap(
    String id,
    String tripId,
    Map<String, dynamic> map,
  ) {
    DateTime? parseNullableDate(dynamic raw) {
      if (raw == null) return null;
      if (raw is Timestamp) return raw.toDate();
      if (raw is String && raw.trim().isNotEmpty) {
        return DateTime.tryParse(raw);
      }
      return null;
    }

    final rawStops = map['stops'] as List<dynamic>? ?? const [];
    final parsedStops = <TripStop>[];
    for (int i = 0; i < rawStops.length; i++) {
      final item = rawStops[i];
      if (item is Map<String, dynamic>) {
        parsedStops.add(
          TripStop.fromMap((item['id'] as String?) ?? 'v-stop-$i', item),
        );
      }
    }

    final createdAt = parseNullableDate(map['createdAt']) ?? DateTime.now();
    final updatedAt = parseNullableDate(map['updatedAt']) ?? createdAt;
    final windowStartAt = parseNullableDate(map['windowStartAt']) ?? createdAt;
    final rawLabel = ((map['summary'] as String?) ??
            (map['label'] as String?) ??
            'Saved changes')
        .trim();
    // Sanitize any legacy nested "Before restoring ..." strings from older versions
    final cleanLabel = rawLabel.toLowerCase().startsWith('before restoring')
        ? 'Saved before version restore'
        : rawLabel;

    final title = (map['title'] as String?) ?? 'Untitled Trip';
    final dateMode = TravelDateMode.fromString(map['travelDateMode'] as String?);
    final startDate = parseNullableDate(map['startDate']);
    final endDate = parseNullableDate(map['endDate']);
    final tripDuration = (map['tripDuration'] as num?)?.toInt() ?? 1;
    final coverPhotoUrl = map['coverPhotoUrl'] as String?;

    final resolvedFingerprint = (map['changeFingerprint'] as String?) ??
        computeFingerprint(
          title: title,
          travelDateMode: dateMode,
          startDate: startDate,
          endDate: endDate,
          tripDuration: tripDuration,
          coverPhotoUrl: coverPhotoUrl,
          stops: parsedStops,
        );

    final rawSavedPhoto = (map['savedByPhotoUrl'] as String?)?.trim();
    return TripVersionSnapshot(
      id: id,
      tripId: tripId,
      label: cleanLabel,
      savedByUid: (map['savedByUid'] as String?) ?? '',
      savedByName: (map['savedByName'] as String?) ?? 'Traveler',
      savedByInitials: (map['savedByInitials'] as String?) ?? '',
      savedByPhotoUrl:
          (rawSavedPhoto != null && rawSavedPhoto.isNotEmpty)
              ? rawSavedPhoto
              : null,
      createdAt: createdAt,
      updatedAt: updatedAt,
      windowStartAt: windowStartAt,
      title: title,
      travelDateMode: dateMode,
      startDate: startDate,
      endDate: endDate,
      tripDuration: tripDuration,
      coverPhotoUrl: coverPhotoUrl,
      stops: parsedStops,
      changeFingerprint: resolvedFingerprint,
      latestAppliedFingerprint:
          (map['latestAppliedFingerprint'] as String?) ?? resolvedFingerprint,
    );
  }

  Map<String, dynamic> toMap() {
    final fp = changeFingerprint.isNotEmpty
        ? changeFingerprint
        : computeFingerprint(
            title: title,
            travelDateMode: travelDateMode,
            startDate: startDate,
            endDate: endDate,
            tripDuration: tripDuration,
            coverPhotoUrl: coverPhotoUrl,
            stops: stops,
          );
    return {
      'label': label,
      'summary': label,
      'savedByUid': savedByUid,
      'savedByName': savedByName,
      'savedByInitials': initials,
      if (savedByPhotoUrl != null && savedByPhotoUrl!.trim().isNotEmpty)
        'savedByPhotoUrl': savedByPhotoUrl!.trim(),
      'createdAt': Timestamp.fromDate(createdAt),
      'updatedAt': Timestamp.fromDate(updatedAt),
      'windowStartAt': Timestamp.fromDate(windowStartAt),
      'title': title,
      'travelDateMode': travelDateMode.apiValue,
      'startDate': startDate == null
          ? null
          : DateFormat('yyyy-MM-dd').format(startDate!),
      'endDate':
          endDate == null ? null : DateFormat('yyyy-MM-dd').format(endDate!),
      'tripDuration': tripDuration,
      'coverPhotoUrl': coverPhotoUrl,
      'changeFingerprint': fp,
      'latestAppliedFingerprint':
          latestAppliedFingerprint.isNotEmpty ? latestAppliedFingerprint : fp,
      'stops': stops
          .map((s) => {
                'id': s.id,
                ...s.toMap(),
              })
          .toList(),
    };
  }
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
