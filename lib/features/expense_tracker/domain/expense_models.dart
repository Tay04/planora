import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';

const List<String> kExpenseCategories = [
  'Food',
  'Transport',
  'Stay',
  'Shopping',
  'Tickets',
  'Activities',
  'Pre-Trip',
  'Other',
];

const List<String> kExpenseCurrencies = [
  'SGD',
  'MYR',
  'JPY',
  'KRW',
  'THB',
  'USD',
  'EUR',
  'GBP',
  'AUD',
  'TWD',
  'CNY',
  'VND',
  'IDR',
];

const Map<String, String> kCurrencyNames = {
  'SGD': 'Singapore Dollar',
  'MYR': 'Malaysian Ringgit',
  'JPY': 'Japanese Yen',
  'KRW': 'South Korean Won',
  'THB': 'Thai Baht',
  'USD': 'US Dollar',
  'EUR': 'Euro',
  'GBP': 'British Pound',
  'AUD': 'Australian Dollar',
  'TWD': 'New Taiwan Dollar',
  'CNY': 'Chinese Yuan',
  'VND': 'Vietnamese Dong',
  'IDR': 'Indonesian Rupiah',
};

String currencySymbolFor(String code) {
  switch (code.toUpperCase()) {
    case 'SGD':
      return 'S\$';
    case 'MYR':
      return 'RM';
    case 'JPY':
    case 'CNY':
      return '¥';
    case 'KRW':
      return '₩';
    case 'THB':
      return '฿';
    case 'EUR':
      return '€';
    case 'GBP':
      return '£';
    case 'AUD':
      return 'A\$';
    case 'TWD':
      return 'NT\$';
    case 'VND':
      return '₫';
    case 'IDR':
      return 'Rp';
    case 'USD':
    default:
      return '\$';
  }
}

enum ExpenseSplitMode {
  equal,
  exact,
  personal;

  String get label => switch (this) {
        ExpenseSplitMode.equal => 'Equal',
        ExpenseSplitMode.exact => 'Manual',
        ExpenseSplitMode.personal => 'Personal',
      };

  static ExpenseSplitMode fromString(String? value) {
    return ExpenseSplitMode.values.firstWhere(
      (m) => m.name == value,
      orElse: () => ExpenseSplitMode.equal,
    );
  }
}

enum ExpenseVisibility {
  group,
  private;

  String get label => switch (this) {
        ExpenseVisibility.group => 'Group',
        ExpenseVisibility.private => 'Private',
      };

  static ExpenseVisibility fromString(String? value) {
    return value == 'private'
        ? ExpenseVisibility.private
        : ExpenseVisibility.group;
  }
}

/// Immutable snapshot of a TripStop's verified Place-Based Pricing saved at the
/// time an actual expense is logged, preventing future web price refreshes from
/// altering historical Reference vs. Actual comparisons.
class ReferencePriceSnapshot {
  const ReferencePriceSnapshot({
    required this.pricingType,
    this.minAmount,
    this.maxAmount,
    this.currency,
    this.unit,
    this.ticketType,
    this.sourceName,
    this.sourceUrl,
    this.checkedAt,
    this.applicableDate,
    this.dateDependent = false,
    this.verificationStatus = 'VERIFIED',
    this.description,
  });

  /// 'FREE' | 'FIXED' | 'FROM' | 'RANGE' | 'OPTIONAL' | 'UNKNOWN'
  final String pricingType;
  final double? minAmount;
  final double? maxAmount;
  final String? currency;
  final String? unit;
  final String? ticketType;
  final String? sourceName;
  final String? sourceUrl;
  final String? checkedAt;
  final String? applicableDate;
  final bool dateDependent;
  final String verificationStatus;
  final String? description;

  bool get isFree => pricingType == 'FREE';
  bool get isOptional => pricingType == 'OPTIONAL';
  bool get isUnavailable =>
      pricingType == 'UNKNOWN' ||
      verificationStatus == 'UNAVAILABLE' ||
      verificationStatus == 'TEMPORARILY_UNAVAILABLE';

  bool get isPerPersonUnit {
    final u = (unit ?? ticketType ?? '').trim().toLowerCase();
    if (u.isEmpty) {
      // Standard attraction/ticket prices without an explicit group/room unit are per person.
      return pricingType == 'FIXED' ||
          pricingType == 'FROM' ||
          pricingType == 'RANGE';
    }
    if (u.contains('group') ||
        u.contains('room') ||
        u.contains('night') ||
        u.contains('car') ||
        u.contains('vehicle') ||
        u.contains('table') ||
        u.contains('trip')) {
      return false;
    }
    return u.contains('adult') ||
        u.contains('child') ||
        u.contains('person') ||
        u.contains('pax') ||
        u.contains('ticket') ||
        u.contains('entry') ||
        u.contains('guest') ||
        u.contains('visitor') ||
        u.contains('dish') ||
        u.contains('meal') ||
        u.contains('bowl');
  }

  String get displayLabel {
    if (verificationStatus == 'TEMPORARILY_UNAVAILABLE') {
      return 'Price temporarily unavailable';
    }
    if (pricingType == 'UNKNOWN' || verificationStatus == 'UNAVAILABLE') {
      return 'Price unavailable';
    }
    if (pricingType == 'FREE') return 'FREE';
    if (pricingType == 'OPTIONAL') return 'Optional spending';

    final cur = (currency ?? '').trim().toUpperCase();
    final minVal = minAmount;
    if (cur.isEmpty || minVal == null || minVal <= 0) {
      return (description != null && description!.trim().isNotEmpty)
          ? description!.trim()
          : 'Price unavailable';
    }

    String fmtAmt(double v) => v == v.roundToDouble()
        ? NumberFormat('#,##0').format(v.round())
        : v.toStringAsFixed(2);
    final unitSuffix =
        (unit != null && unit!.trim().isNotEmpty) ? ' / ${unit!.trim()}' : '';

    final String base;
    if (pricingType == 'FROM') {
      base = 'From $cur ${fmtAmt(minVal)}$unitSuffix';
    } else if (pricingType == 'RANGE' && maxAmount != null && maxAmount! > minVal) {
      base = '$cur ${fmtAmt(minVal)}–${fmtAmt(maxAmount!)}$unitSuffix';
    } else {
      base = '$cur ${fmtAmt(minVal)}$unitSuffix';
    }
    return base;
  }

  static String? inferTicketType(String? unit) {
    final u = (unit ?? '').trim().toLowerCase();
    if (u.isEmpty) return null;
    if (u.contains('adult')) return 'adult';
    if (u.contains('child') || u.contains('kid')) return 'child';
    if (u.contains('senior')) return 'senior';
    if (u.contains('student')) return 'student';
    if (u.contains('ticket') || u.contains('entry') || u.contains('person')) {
      return 'standard';
    }
    return u.length <= 24 ? u : u.substring(0, 24);
  }

  factory ReferencePriceSnapshot.fromMap(Map<String, dynamic> map) {
    return ReferencePriceSnapshot(
      pricingType:
          (map['pricingType'] as String?)?.trim().toUpperCase() ?? 'UNKNOWN',
      minAmount: (map['minAmount'] as num?)?.toDouble(),
      maxAmount: (map['maxAmount'] as num?)?.toDouble(),
      currency: (map['currency'] as String?)?.trim(),
      unit: (map['unit'] as String?)?.trim(),
      ticketType: (map['ticketType'] as String?)?.trim(),
      sourceName: (map['sourceName'] as String?)?.trim(),
      sourceUrl: (map['sourceUrl'] as String?)?.trim(),
      checkedAt: (map['checkedAt'] as String?)?.trim(),
      applicableDate: (map['applicableDate'] as String?)?.trim(),
      dateDependent: (map['dateDependent'] as bool?) ?? false,
      verificationStatus:
          (map['verificationStatus'] as String?)?.trim().toUpperCase() ??
              'UNAVAILABLE',
      description: (map['description'] as String?)?.trim(),
    );
  }

  Map<String, dynamic> toMap() {
    String? clamp(String? raw, int maxLen) {
      final t = raw?.trim();
      if (t == null || t.isEmpty) return null;
      return t.length <= maxLen ? t : t.substring(0, maxLen).trim();
    }

    final safeUrl = clamp(sourceUrl, 1500);
    final validUrl = (safeUrl != null &&
            (safeUrl.startsWith('https://') || safeUrl.startsWith('http://')))
        ? safeUrl
        : null;
    final safeCur = clamp(currency, 4)?.toUpperCase();

    return {
      'pricingType': pricingType,
      if (minAmount != null && minAmount!.isFinite && minAmount! >= 0)
        'minAmount': minAmount,
      if (maxAmount != null && maxAmount!.isFinite && maxAmount! >= 0)
        'maxAmount': maxAmount,
      'currency': ?safeCur,
      if (clamp(unit, 40) != null) 'unit': clamp(unit, 40),
      if (clamp(ticketType, 40) != null) 'ticketType': clamp(ticketType, 40),
      if (clamp(sourceName, 100) != null) 'sourceName': clamp(sourceName, 100),
      'sourceUrl': ?validUrl,
      if (clamp(checkedAt, 40) != null) 'checkedAt': clamp(checkedAt, 40),
      if (clamp(applicableDate, 20) != null)
        'applicableDate': clamp(applicableDate, 20),
      'dateDependent': dateDependent,
      'verificationStatus': verificationStatus,
      if (clamp(description, 240) != null)
        'description': clamp(description, 240),
    };
  }
}

/// Maps 1-to-1 to Firestore `trips/{tripId}/expenses/{expenseId}` document.
/// All monetary values are stored in integer minor units (e.g., 4250 = 42.50)
/// to eliminate floating-point rounding drift.
class ExpenseItem {
  const ExpenseItem({
    required this.id,
    required this.title,
    required this.category,
    required this.amountMinor,
    required this.currency,
    required this.baseAmountMinor,
    this.settlementCurrency,
    required this.fxRateUsed,
    this.fxRateTimestamp,
    required this.paidBy,
    required this.splitMode,
    required this.participants,
    required this.shares,
    required this.visibility,
    required this.spentAt,
    this.receiptUrl,
    required this.createdBy,
    this.activityId,
    this.activityName,
    this.activityCategory,
    this.activityDate,
    this.actualPaymentDate,
    this.isPreTrip = false,
    this.referencePriceSnapshot,
  });

  final String id;
  final String title;
  final String category;
  final int amountMinor;
  final String currency;
  final int baseAmountMinor;
  final String? settlementCurrency;
  final double fxRateUsed;
  final String? fxRateTimestamp;
  final String paidBy;
  final ExpenseSplitMode splitMode;
  final List<String> participants;
  final Map<String, int> shares; // uid -> integer minor units in settlement currency
  final ExpenseVisibility visibility;
  final DateTime spentAt;
  final String? receiptUrl;
  final String createdBy;

  /// Optional linkage to a Trip Planning activity/stop. Preserved as immutable
  /// history even if the activity is later deleted or replaced.
  final String? activityId;
  final String? activityName;
  final String? activityCategory;

  /// Scheduled itinerary date (`YYYY-MM-DD`) of the linked activity, stored
  /// independently from the actual payment date (`actualPaymentDate` / `spentAt`).
  final String? activityDate;

  /// Actual payment date (defaults to `spentAt`). Kept independent of
  /// `activityDate` so pre-trip ticket/hotel bookings retain true payment dates.
  final DateTime? actualPaymentDate;

  /// True when paid before the trip starts or categorized as `Pre-Trip`.
  final bool isPreTrip;

  /// Immutable reference price snapshot captured at the time of logging.
  final ReferencePriceSnapshot? referencePriceSnapshot;

  bool get hasLinkedPlace =>
      (activityId != null && activityId!.trim().isNotEmpty) ||
      (activityName != null && activityName!.trim().isNotEmpty);

  DateTime get effectivePaymentDate => actualPaymentDate ?? spentAt;

  bool get isPrivate => visibility == ExpenseVisibility.private;

  /// True for personal expenses (either marked private or splitMode == personal).
  /// Personal expenses belong strictly to their creator and never count toward
  /// Group Spending or Group Settlement.
  bool get isPersonal => isPrivate || splitMode == ExpenseSplitMode.personal;

  /// Returns the amount in [targetSettlementCurrency] that [uid] actually
  /// incurred for this expense:
  /// - Personal: full settled amount if `createdBy == uid`, else 0.
  /// - Equal / Manual: `uid`'s assigned share in [targetSettlementCurrency].
  int incurredMinorForUser(
    String uid,
    String targetSettlementCurrency, {
    double? rateToTarget,
  }) {
    if (uid.isEmpty) return 0;
    if (isPersonal) {
      return createdBy == uid
          ? settledMinorFor(targetSettlementCurrency, rateToTarget: rateToTarget)
          : 0;
    }
    return settledShareFor(
      uid,
      targetSettlementCurrency,
      rateToTarget: rateToTarget,
    );
  }

  /// Resolves the settled amount in [targetSettlementCurrency] without ever
  /// double-converting:
  /// - If this expense was already settled into [targetSettlementCurrency], uses
  ///   stored `baseAmountMinor` directly.
  /// - If [currency] already equals [targetSettlementCurrency], uses `amountMinor`.
  /// - Otherwise converts from the original `amountMinor` using [rateToTarget] if available.
  int settledMinorFor(
    String targetSettlementCurrency, {
    double? rateToTarget,
  }) {
    final target = targetSettlementCurrency.toUpperCase();
    final orig = currency.toUpperCase();
    if (orig == target) return amountMinor;
    if (settlementCurrency != null &&
        settlementCurrency!.toUpperCase() == target) {
      return baseAmountMinor;
    }
    if (rateToTarget != null && rateToTarget > 0) {
      return ExpenseMath.convertMinor(amountMinor, rateToTarget);
    }
    return baseAmountMinor;
  }

  /// Resolves a member's share in [targetSettlementCurrency], proportionally
  /// scaled from the original settled share only when the trip's Settlement
  /// Currency changed after the expense was recorded.
  int settledShareFor(
    String uid,
    String targetSettlementCurrency, {
    double? rateToTarget,
  }) {
    final storedShare = shares[uid] ?? 0;
    if (storedShare <= 0) return 0;
    final target = targetSettlementCurrency.toUpperCase();
    if (settlementCurrency != null &&
        settlementCurrency!.toUpperCase() == target) {
      return storedShare;
    }
    if (settlementCurrency == null && currency.toUpperCase() == target) {
      return storedShare;
    }
    final targetTotal = settledMinorFor(
      targetSettlementCurrency,
      rateToTarget: rateToTarget,
    );
    if (baseAmountMinor <= 0) return 0;
    return ((storedShare / baseAmountMinor) * targetTotal).round();
  }

  ExpenseItem copyWith({
    String? id,
    String? title,
    String? category,
    int? amountMinor,
    String? currency,
    int? baseAmountMinor,
    String? settlementCurrency,
    double? fxRateUsed,
    String? fxRateTimestamp,
    String? paidBy,
    ExpenseSplitMode? splitMode,
    List<String>? participants,
    Map<String, int>? shares,
    ExpenseVisibility? visibility,
    DateTime? spentAt,
    String? receiptUrl,
    String? activityId,
    bool clearActivityLink = false,
    String? activityName,
    String? activityCategory,
    String? activityDate,
    DateTime? actualPaymentDate,
    bool? isPreTrip,
    ReferencePriceSnapshot? referencePriceSnapshot,
  }) {
    return ExpenseItem(
      id: id ?? this.id,
      title: title ?? this.title,
      category: category ?? this.category,
      amountMinor: amountMinor ?? this.amountMinor,
      currency: currency ?? this.currency,
      baseAmountMinor: baseAmountMinor ?? this.baseAmountMinor,
      settlementCurrency: settlementCurrency ?? this.settlementCurrency,
      fxRateUsed: fxRateUsed ?? this.fxRateUsed,
      fxRateTimestamp: fxRateTimestamp ?? this.fxRateTimestamp,
      paidBy: paidBy ?? this.paidBy,
      splitMode: splitMode ?? this.splitMode,
      participants: participants ?? this.participants,
      shares: shares ?? this.shares,
      visibility: visibility ?? this.visibility,
      spentAt: spentAt ?? this.spentAt,
      receiptUrl: receiptUrl ?? this.receiptUrl,
      createdBy: createdBy,
      activityId: clearActivityLink ? null : (activityId ?? this.activityId),
      activityName:
          clearActivityLink ? null : (activityName ?? this.activityName),
      activityCategory: clearActivityLink
          ? null
          : (activityCategory ?? this.activityCategory),
      activityDate:
          clearActivityLink ? null : (activityDate ?? this.activityDate),
      actualPaymentDate: actualPaymentDate ?? this.actualPaymentDate,
      isPreTrip: isPreTrip ?? this.isPreTrip,
      referencePriceSnapshot: clearActivityLink
          ? null
          : (referencePriceSnapshot ?? this.referencePriceSnapshot),
    );
  }

  factory ExpenseItem.fromMap(String id, Map<String, dynamic> map) {
    final rawShares = map['shares'] as Map<String, dynamic>? ?? const {};
    final parsedShares = <String, int>{};
    rawShares.forEach((k, v) {
      parsedShares[k] = (v as num?)?.toInt() ?? 0;
    });

    DateTime? parseOptDate(dynamic raw) {
      if (raw is Timestamp) return raw.toDate();
      if (raw is String) return DateTime.tryParse(raw);
      return null;
    }

    final spentAt = parseOptDate(map['spentAt']) ?? DateTime.now();
    final actualPaymentDate = parseOptDate(map['actualPaymentDate']);
    final rawSnapshot = map['referencePriceSnapshot'] as Map<String, dynamic>?;

    return ExpenseItem(
      id: id,
      title: (map['title'] as String?) ?? 'Expense',
      category: (map['category'] as String?) ?? 'Other',
      amountMinor: (map['amountMinor'] as num?)?.toInt() ?? 0,
      currency: (map['currency'] as String?) ?? 'SGD',
      baseAmountMinor: (map['baseAmountMinor'] as num?)?.toInt() ?? 0,
      settlementCurrency: map['settlementCurrency'] as String?,
      fxRateUsed: (map['fxRateUsed'] as num?)?.toDouble() ?? 1.0,
      fxRateTimestamp: map['fxRateTimestamp'] as String?,
      paidBy: (map['paidBy'] as String?) ?? '',
      splitMode: ExpenseSplitMode.fromString(map['splitMode'] as String?),
      participants: List<String>.from(map['participants'] ?? const <String>[]),
      shares: parsedShares,
      visibility: ExpenseVisibility.fromString(map['visibility'] as String?),
      spentAt: spentAt,
      receiptUrl: map['receiptUrl'] as String?,
      createdBy: (map['createdBy'] as String?) ?? '',
      activityId: (map['activityId'] as String?)?.trim(),
      activityName: (map['activityName'] as String?)?.trim(),
      activityCategory: (map['activityCategory'] as String?)?.trim(),
      activityDate: (map['activityDate'] as String?)?.trim(),
      actualPaymentDate: actualPaymentDate,
      isPreTrip: (map['isPreTrip'] as bool?) ?? false,
      referencePriceSnapshot: rawSnapshot != null
          ? ReferencePriceSnapshot.fromMap(rawSnapshot)
          : null,
    );
  }

  static String _clampRequired(String raw, int maxLen, String fallback) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return fallback;
    if (trimmed.length <= maxLen) return trimmed;
    return trimmed.substring(0, maxLen).trim();
  }

  static String? _clampOptional(String? raw, int maxLen) {
    final trimmed = raw?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    if (trimmed.length <= maxLen) return trimmed;
    return trimmed.substring(0, maxLen).trim();
  }

  Map<String, dynamic> toMap() {
    final safeCategory = _clampRequired(category, 30, 'Other');
    final safeTitle = _clampRequired(title, 120, safeCategory);
    final safeFxTs = _clampOptional(fxRateTimestamp, 40);
    final safeReceiptUrl = _clampOptional(receiptUrl, 1500);
    final safeActivityId = _clampOptional(activityId, 128);
    final safeActivityName = _clampOptional(activityName, 160);
    final safeActivityCategory = _clampOptional(activityCategory, 40);
    final safeActivityDate = _clampOptional(activityDate, 10);

    return {
      'title': safeTitle,
      'category': safeCategory,
      'amountMinor': amountMinor,
      'currency': _clampRequired(currency.toUpperCase(), 4, 'USD'),
      'baseAmountMinor': baseAmountMinor,
      if (settlementCurrency != null && settlementCurrency!.trim().isNotEmpty)
        'settlementCurrency':
            _clampRequired(settlementCurrency!.toUpperCase(), 4, 'USD'),
      'fxRateUsed': fxRateUsed,
      'fxRateTimestamp': ?safeFxTs,
      'paidBy': _clampRequired(paidBy, 128, createdBy),
      'splitMode': splitMode.name,
      'participants': participants,
      'shares': shares,
      'visibility': visibility.name,
      'spentAt': Timestamp.fromDate(spentAt),
      'receiptUrl': safeReceiptUrl,
      'createdBy': _clampRequired(createdBy, 128, paidBy),
      'activityId': ?safeActivityId,
      'activityName': ?safeActivityName,
      'activityCategory': ?safeActivityCategory,
      'activityDate': ?safeActivityDate,
      if (actualPaymentDate != null)
        'actualPaymentDate': Timestamp.fromDate(actualPaymentDate!),
      if (isPreTrip) 'isPreTrip': true,
      if (referencePriceSnapshot != null)
        'referencePriceSnapshot': referencePriceSnapshot!.toMap(),
    };
  }
}

class MemberBalance {
  const MemberBalance({
    required this.uid,
    required this.paidMinor,
    required this.owedMinor,
    required this.netMinor,
  });

  final String uid;
  final int paidMinor;
  final int owedMinor;
  final int netMinor;
}

class SettlementTransferItem {
  const SettlementTransferItem({
    required this.fromUid,
    required this.toUid,
    required this.amountMinor,
  });

  final String fromUid;
  final String toUid;
  final int amountMinor;
}

class GroupSettlementSummary {
  const GroupSettlementSummary({
    required this.totalGroupSpentMinor,
    required this.balances,
    required this.transfers,
  });

  final int totalGroupSpentMinor;
  final List<MemberBalance> balances;
  final List<SettlementTransferItem> transfers;
}

class TripBudgetBreakdown {
  const TripBudgetBreakdown({
    required this.personalBudgetMinor,
    required this.groupBudgetMinor,
    required this.enteredBudgetMinor,
    required this.settlementCurrency,
    required this.travellerCount,
    required this.isPerPerson,
    this.fxConversionMissing = false,
    this.memberBudgetsMinor = const {},
    this.unjoinedCount = 0,
    this.unjoinedSlotBudgetMinor = 0,
  });

  final int personalBudgetMinor;
  final int groupBudgetMinor;
  final int enteredBudgetMinor;
  final String settlementCurrency;
  final int travellerCount;
  final bool isPerPerson;
  final bool fxConversionMissing;
  final Map<String, int> memberBudgetsMinor;
  final int unjoinedCount;
  final int unjoinedSlotBudgetMinor;
}

class GroupBudgetRedistribution {
  const GroupBudgetRedistribution({
    required this.memberBudgetsMinor,
    required this.unjoinedSlotBudgetMinor,
    required this.totalGroupMinor,
  });

  final Map<String, int> memberBudgetsMinor;
  final int unjoinedSlotBudgetMinor;
  final int totalGroupMinor;

  int get groupBudgetMinor => totalGroupMinor;
}

class DailyBudgetMetrics {
  const DailyBudgetMetrics({
    required this.hasDailyBudget,
    required this.totalTripDays,
    required this.originalDailyBudgetMinor,
    required this.showRemainingPerDay,
    this.remainingTripDays,
    this.remainingPerDayMinor,
    this.isOverBudget = false,
    this.overBudgetMinor = 0,
    this.isFlexible = false,
    this.isCompleted = false,
  });

  final bool hasDailyBudget;
  final int totalTripDays;
  final int originalDailyBudgetMinor;
  final bool showRemainingPerDay;
  final int? remainingTripDays;
  final int? remainingPerDayMinor;
  final bool isOverBudget;
  final int overBudgetMinor;
  final bool isFlexible;
  final bool isCompleted;
}

/// Pure integer minor-unit financial utilities (zero floating-point drift).
abstract final class ExpenseMath {
  /// Formats a budget usage percentage cleanly (e.g., `10%`, `11.5%`, `9%`).
  static String formatBudgetUsagePercent(int spentMinor, int budgetMinor) {
    if (budgetMinor <= 0 || spentMinor <= 0) return '0%';
    final pct = (spentMinor / budgetMinor) * 100.0;
    final roundedOneDecimal = (pct * 10).round() / 10.0;
    if ((roundedOneDecimal - roundedOneDecimal.roundToDouble()).abs() < 0.001) {
      return '${roundedOneDecimal.round()}%';
    }
    return '${roundedOneDecimal.toStringAsFixed(1)}%';
  }

  /// Computes Original Daily Budget and Remaining Budget per Day for My Spending:
  /// - Original Daily Budget = Personal Budget ÷ Total Trip Days
  /// - Upcoming: uses full `totalTripDays`
  /// - In Progress: remaining days includes today (`end - today + 1`)
  /// - Completed: hides Remaining Budget per Day
  /// - Flexible Dates (no fixed start/end dates): shows Original Daily Budget only
  /// - Over budget: marks `isOverBudget = true` with exact `overBudgetMinor`
  static DailyBudgetMetrics computeDailyBudget({
    required int personalBudgetMinor,
    required int myRemainingBudgetMinor,
    required int totalTripDays,
    required bool isFlexible,
    DateTime? startDate,
    DateTime? endDate,
    DateTime? now,
  }) {
    if (totalTripDays <= 0 || personalBudgetMinor <= 0) {
      return DailyBudgetMetrics(
        hasDailyBudget: false,
        totalTripDays: totalTripDays < 0 ? 0 : totalTripDays,
        originalDailyBudgetMinor: 0,
        showRemainingPerDay: false,
        isFlexible: isFlexible,
      );
    }

    final originalDaily = (personalBudgetMinor / totalTripDays).round();
    final overBudget = myRemainingBudgetMinor < 0;
    final overMinor = overBudget ? myRemainingBudgetMinor.abs() : 0;

    if (isFlexible || startDate == null || endDate == null) {
      return DailyBudgetMetrics(
        hasDailyBudget: true,
        totalTripDays: totalTripDays,
        originalDailyBudgetMinor: originalDaily,
        showRemainingPerDay: false,
        isOverBudget: overBudget,
        overBudgetMinor: overMinor,
        isFlexible: true,
      );
    }

    DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);
    final today = dateOnly(now ?? DateTime.now());
    final start = dateOnly(startDate);
    final end = dateOnly(endDate);

    if (end.isBefore(start)) {
      return DailyBudgetMetrics(
        hasDailyBudget: true,
        totalTripDays: totalTripDays,
        originalDailyBudgetMinor: originalDaily,
        showRemainingPerDay: false,
        isOverBudget: overBudget,
        overBudgetMinor: overMinor,
      );
    }

    if (today.isAfter(end)) {
      // Trip completed: hide Remaining Budget per Day
      return DailyBudgetMetrics(
        hasDailyBudget: true,
        totalTripDays: totalTripDays,
        originalDailyBudgetMinor: originalDaily,
        showRemainingPerDay: false,
        remainingTripDays: 0,
        isOverBudget: overBudget,
        overBudgetMinor: overMinor,
        isCompleted: true,
      );
    }

    final int remainingDays;
    if (today.isBefore(start)) {
      remainingDays = totalTripDays;
    } else {
      remainingDays = (end.difference(today).inDays + 1).clamp(1, totalTripDays);
    }

    return DailyBudgetMetrics(
      hasDailyBudget: true,
      totalTripDays: totalTripDays,
      originalDailyBudgetMinor: originalDaily,
      showRemainingPerDay: true,
      remainingTripDays: remainingDays,
      remainingPerDayMinor:
          overBudget ? 0 : (myRemainingBudgetMinor / remainingDays).round(),
      isOverBudget: overBudget,
      overBudgetMinor: overMinor,
    );
  }

  /// Resolves Personal Budget and Group Budget in [settlementCurrency] from the
  /// trip's configured budget amount, currency, budget type, and planned
  /// traveller count (`groupSize`, never joined `memberIds.length`).
  ///
  /// - `PER_PERSON`: Personal = entered, Group = Personal × travellers
  /// - `TOTAL_GROUP`: Group = entered, Personal = round(Group ÷ travellers)
  static TripBudgetBreakdown computeTripBudgetBreakdown({
    required int enteredBudgetMinor,
    required String enteredCurrency,
    required String settlementCurrency,
    required bool isPerPerson,
    required int travellerCount,
    double? fxRateToSettlement,
  }) {
    final safeTravellers = travellerCount < 1 ? 1 : travellerCount;
    final safeEntered = enteredBudgetMinor < 0 ? 0 : enteredBudgetMinor;
    final fromCur = enteredCurrency.trim().toUpperCase();
    final toCur = settlementCurrency.trim().toUpperCase();

    var fxMissing = false;
    final int convertedMinor;
    if (safeEntered == 0 || fromCur == toCur || fromCur.isEmpty) {
      convertedMinor = safeEntered;
    } else if (fxRateToSettlement != null && fxRateToSettlement > 0) {
      convertedMinor = convertMinor(safeEntered, fxRateToSettlement);
    } else {
      fxMissing = true;
      convertedMinor = 0;
    }

    final int personalMinor;
    final int groupMinor;
    if (isPerPerson) {
      personalMinor = convertedMinor;
      groupMinor = convertedMinor * safeTravellers;
    } else {
      groupMinor = convertedMinor;
      personalMinor = (convertedMinor / safeTravellers).round();
    }

    return TripBudgetBreakdown(
      personalBudgetMinor: personalMinor,
      groupBudgetMinor: groupMinor,
      enteredBudgetMinor: convertedMinor,
      settlementCurrency: toCur,
      travellerCount: safeTravellers,
      isPerPerson: isPerPerson,
      fxConversionMissing: fxMissing,
    );
  }

  /// Proportionally redistributes [newGroupBudgetMinor] across all joined
  /// members and any unjoined planned traveller slots while preserving existing
  /// ratios (or splitting equally if the current group budget is 0).
  /// Guarantees `sum(memberBudgetsMinor) + unjoinedCount * unjoinedSlotBudgetMinor == newGroupBudgetMinor`.
  static GroupBudgetRedistribution redistributeGroupBudget({
    required int newGroupBudgetMinor,
    required Map<String, int> currentMemberBudgetsMinor,
    int unjoinedCount = 0,
    int currentUnjoinedSlotMinor = 0,
  }) {
    final target = newGroupBudgetMinor < 0 ? 0 : newGroupBudgetMinor;
    final memberUids = currentMemberBudgetsMinor.keys.toList();
    final safeUnjoined = unjoinedCount < 0 ? 0 : unjoinedCount;
    final totalSlots = memberUids.length + safeUnjoined;

    if (totalSlots == 0) {
      return GroupBudgetRedistribution(
        memberBudgetsMinor: const {},
        unjoinedSlotBudgetMinor: 0,
        totalGroupMinor: target,
      );
    }

    final currentTotal = currentMemberBudgetsMinor.values.fold<int>(
          0,
          (acc, v) => acc + (v < 0 ? 0 : v),
        ) +
        safeUnjoined * (currentUnjoinedSlotMinor < 0 ? 0 : currentUnjoinedSlotMinor);

    // 1. Compute unjoined per-slot share first so all unjoined slots stay equal
    int nextUnjoinedSlot = 0;
    if (safeUnjoined > 0) {
      if (currentTotal > 0) {
        final unjoinedPoolExact =
            (target * (safeUnjoined * currentUnjoinedSlotMinor)) / currentTotal;
        nextUnjoinedSlot = (unjoinedPoolExact / safeUnjoined).round();
      } else {
        nextUnjoinedSlot = target ~/ totalSlots;
      }
      if (nextUnjoinedSlot * safeUnjoined > target) {
        nextUnjoinedSlot = target ~/ safeUnjoined;
      }
    }

    final remainingForMembers = target - (nextUnjoinedSlot * safeUnjoined);
    if (memberUids.isEmpty) {
      return GroupBudgetRedistribution(
        memberBudgetsMinor: const {},
        unjoinedSlotBudgetMinor: nextUnjoinedSlot,
        totalGroupMinor: nextUnjoinedSlot * safeUnjoined,
      );
    }

    // 2. Distribute remainingForMembers across joined members using largest-remainder
    final memberWeightSum = memberUids.fold<int>(
      0,
      (acc, uid) => acc + ((currentMemberBudgetsMinor[uid] ?? 0) < 0 ? 0 : (currentMemberBudgetsMinor[uid] ?? 0)),
    );

    final rawExact = <String, double>{};
    final floored = <String, int>{};
    var floorSum = 0;
    for (final uid in memberUids) {
      final weight = currentMemberBudgetsMinor[uid] ?? 0;
      final exact = memberWeightSum > 0
          ? (remainingForMembers * (weight < 0 ? 0 : weight)) / memberWeightSum
          : remainingForMembers / memberUids.length;
      final fl = exact.floor();
      rawExact[uid] = exact;
      floored[uid] = fl;
      floorSum += fl;
    }

    var remainder = remainingForMembers - floorSum;
    final byFraction = List<String>.from(memberUids)
      ..sort((a, b) {
        final fa = (rawExact[a] ?? 0) - (floored[a] ?? 0);
        final fb = (rawExact[b] ?? 0) - (floored[b] ?? 0);
        final cmp = fb.compareTo(fa);
        return cmp != 0 ? cmp : a.compareTo(b);
      });
    var idx = 0;
    while (remainder > 0 && byFraction.isNotEmpty) {
      final uid = byFraction[idx % byFraction.length];
      floored[uid] = (floored[uid] ?? 0) + 1;
      remainder--;
      idx++;
    }

    return GroupBudgetRedistribution(
      memberBudgetsMinor: floored,
      unjoinedSlotBudgetMinor: nextUnjoinedSlot,
      totalGroupMinor: target,
    );
  }
  static String formatMinor(int minor, String currency) {
    final absVal = minor.abs() / 100.0;
    final sign = minor < 0 ? '-' : '';
    return '$sign$currency ${absVal.toStringAsFixed(2)}';
  }

  static String formatCompactMinor(int minor, String currency) {
    final val = minor / 100.0;
    return '$currency ${val.toStringAsFixed(val == val.roundToDouble() ? 0 : 2)}';
  }

  /// Splits formatted money into static currency prefix (including sign/space)
  /// and numeric part (e.g. `(prefix: 'RM ', number: '450.00')` or
  /// `(prefix: 'S$', number: '120.00')`) so animations can target only digits.
  static ({String prefix, String number}) formatSymbolMinorParts(
    int minor,
    String currency, {
    bool compact = false,
  }) {
    final absVal = minor.abs() / 100.0;
    final sign = minor < 0 ? '-' : '';
    final sym = currencySymbolFor(currency);
    final spaced = sym.length > 1 && !sym.endsWith('\$') ? '$sym ' : sym;
    final useZeroDecimals = compact && absVal == absVal.roundToDouble();
    final formatted = useZeroDecimals
        ? NumberFormat('#,##0').format(absVal.round())
        : (compact
            ? NumberFormat('#,##0').format(absVal.round())
            : NumberFormat('#,##0.00').format(absVal));
    return (prefix: '$sign$spaced', number: formatted);
  }

  /// Formats integer minor units using the proper currency symbol (e.g. `¥415.00`,
  /// `₩164,886`, `RM 450.00`, `S$120.00`) instead of a hardcoded `$`.
  static String formatSymbolMinor(
    int minor,
    String currency, {
    bool compact = false,
  }) {
    final parts = formatSymbolMinorParts(minor, currency, compact: compact);
    return '${parts.prefix}${parts.number}';
  }

  /// Converts an expense in original currency minor units to base currency minor units.
  static int convertMinor(int amountMinor, double fxRateToBase) {
    if (amountMinor <= 0 || fxRateToBase <= 0) return 0;
    return (amountMinor * fxRateToBase).round();
  }

  /// Splits `baseAmountMinor` equally across unique `participants`, distributing
  /// indivisible remainder cents deterministically so `sum(shares) == baseAmountMinor`.
  static Map<String, int> computeEqualShares(
    int baseAmountMinor,
    List<String> participants,
  ) {
    final unique = <String>[];
    for (final p in participants) {
      if (p.isNotEmpty && !unique.contains(p)) unique.add(p);
    }
    if (unique.isEmpty) return const {};

    final total = baseAmountMinor < 0 ? 0 : baseAmountMinor;
    final base = total ~/ unique.length;
    final rem = total % unique.length;

    final result = <String, int>{};
    for (int i = 0; i < unique.length; i++) {
      result[unique[i]] = base + (i < rem ? 1 : 0);
    }
    return result;
  }

  /// Validates that exact shares sum strictly to `baseAmountMinor`.
  static bool validateExactShares(
    int baseAmountMinor,
    Map<String, int> shares,
  ) {
    if (shares.isEmpty) return false;
    int sum = 0;
    for (final v in shares.values) {
      if (v < 0) return false;
      sum += v;
    }
    return sum == baseAmountMinor;
  }

  /// Minimum-Cash-Flow settlement algorithm in integer minor units.
  /// Strictly excludes `visibility == ExpenseVisibility.private` expenses!
  /// When [targetSettlementCurrency] is provided, converts each expense once
  /// into that unified settlement currency with zero cent-rounding drift.
  static GroupSettlementSummary computeMinimumCashFlow(
    List<ExpenseItem> expenses, {
    String? targetSettlementCurrency,
    double? Function(String fromCurrency)? rateForCurrency,
  }) {
    final paidByUid = <String, int>{};
    final owedByUid = <String, int>{};
    final uids = <String>{};
    int totalGroupMinor = 0;

    for (final exp in expenses) {
      if (exp.isPersonal) continue;
      final rate = rateForCurrency?.call(exp.currency);
      final settledTotal = targetSettlementCurrency != null
          ? exp.settledMinorFor(targetSettlementCurrency, rateToTarget: rate)
          : exp.baseAmountMinor;
      if (settledTotal <= 0) continue;
      totalGroupMinor += settledTotal;
      uids.add(exp.paidBy);
      paidByUid[exp.paidBy] = (paidByUid[exp.paidBy] ?? 0) + settledTotal;

      if (targetSettlementCurrency == null) {
        exp.shares.forEach((uid, share) {
          uids.add(uid);
          owedByUid[uid] = (owedByUid[uid] ?? 0) + share;
        });
      } else if (exp.splitMode == ExpenseSplitMode.equal &&
          exp.participants.isNotEmpty) {
        final equal = computeEqualShares(settledTotal, exp.participants);
        equal.forEach((uid, share) {
          uids.add(uid);
          owedByUid[uid] = (owedByUid[uid] ?? 0) + share;
        });
      } else if (exp.shares.isNotEmpty) {
        final shareEntries = exp.shares.entries.toList();
        var sumShares = 0;
        final scaled = <String, int>{};
        for (final entry in shareEntries) {
          final s = exp.settledShareFor(
            entry.key,
            targetSettlementCurrency,
            rateToTarget: rate,
          );
          scaled[entry.key] = s;
          sumShares += s;
        }
        final diff = settledTotal - sumShares;
        if (diff != 0 && shareEntries.isNotEmpty) {
          final adjustUid = shareEntries.first.key;
          scaled[adjustUid] = (scaled[adjustUid] ?? 0) + diff;
        }
        scaled.forEach((uid, share) {
          uids.add(uid);
          owedByUid[uid] = (owedByUid[uid] ?? 0) + share;
        });
      }
    }

    final sortedUids = uids.toList()..sort();
    final balances = sortedUids.map((uid) {
      final paid = paidByUid[uid] ?? 0;
      final owed = owedByUid[uid] ?? 0;
      return MemberBalance(
        uid: uid,
        paidMinor: paid,
        owedMinor: owed,
        netMinor: paid - owed,
      );
    }).toList();

    final debtors = balances
        .where((b) => b.netMinor < 0)
        .map((b) => _MutableLedgerNode(b.uid, -b.netMinor))
        .toList();
    final creditors = balances
        .where((b) => b.netMinor > 0)
        .map((b) => _MutableLedgerNode(b.uid, b.netMinor))
        .toList();

    final transfers = <SettlementTransferItem>[];

    while (debtors.isNotEmpty && creditors.isNotEmpty) {
      debtors.sort(
        (a, b) => b.amount != a.amount
            ? b.amount.compareTo(a.amount)
            : a.uid.compareTo(b.uid),
      );
      creditors.sort(
        (a, b) => b.amount != a.amount
            ? b.amount.compareTo(a.amount)
            : a.uid.compareTo(b.uid),
      );

      final d = debtors.first;
      final c = creditors.first;
      final settled = d.amount < c.amount ? d.amount : c.amount;
      if (settled > 0) {
        transfers.add(
          SettlementTransferItem(
            fromUid: d.uid,
            toUid: c.uid,
            amountMinor: settled,
          ),
        );
      }
      d.amount -= settled;
      c.amount -= settled;
      if (d.amount <= 0) debtors.removeAt(0);
      if (c.amount <= 0) creditors.removeAt(0);
    }

    return GroupSettlementSummary(
      totalGroupSpentMinor: totalGroupMinor,
      balances: balances,
      transfers: transfers,
    );
  }

  /// Aggregates base minor-unit spend by category for the Donut Chart.
  static Map<String, int> categoryTotalsMinor(List<ExpenseItem> expenses) {
    final map = <String, int>{};
    for (final exp in expenses) {
      map[exp.category] = (map[exp.category] ?? 0) + exp.baseAmountMinor;
    }
    return map;
  }

  /// Aggregates base minor-unit spend by calendar date (YYYY-MM-DD) for the Daily Bar Chart.
  static Map<String, int> dailyTotalsMinor(List<ExpenseItem> expenses) {
    final map = <String, int>{};
    for (final exp in expenses) {
      final key =
          '${exp.spentAt.year}-${exp.spentAt.month.toString().padLeft(2, '0')}-${exp.spentAt.day.toString().padLeft(2, '0')}';
      map[key] = (map[key] ?? 0) + exp.baseAmountMinor;
    }
    final sortedKeys = map.keys.toList()..sort();
    return {for (final k in sortedKeys) k: map[k]!};
  }

  /// Evaluates strict apples-to-apples Reference vs. Actual comparisons for linked
  /// expenses matching the active scope (`My Spending` or `Shared Spending`):
  /// - Excludes unlinked expenses and unverified / OPTIONAL / UNKNOWN prices.
  /// - Enforces category match (e.g., never compares souvenirs or meals against an
  ///   attraction's ticket price; allows `Pre-Trip` bookings for `Tickets`/`Activities`/`Stay`).
  /// - Converts foreign reference currencies into [settlementCurrency] using [rateForCurrency];
  ///   skips comparison if no FX rate is available.
  /// - Scales per-person/per-adult/per-ticket units accurately (`1` in My Spending,
  ///   `participants.length` in Shared Spending).
  /// - Flags `DATE_DEPENDENT_ESTIMATE` and `FROM` prices neutrally ("Date-dependent" /
  ///   "From price") instead of falsely labeling them overspent.
  static List<ReferenceActualComparison> computeReferenceVsActual({
    required List<({ExpenseItem item, int amountMinor})> scopedEntries,
    required String settlementCurrency,
    required bool isSharedScope,
    double? Function(String fromCurrency)? rateForCurrency,
  }) {
    final targetCur = settlementCurrency.trim().toUpperCase();
    final results = <ReferenceActualComparison>[];

    for (final entry in scopedEntries) {
      final exp = entry.item;
      final actualMinor = entry.amountMinor;
      if (actualMinor <= 0) continue;
      if (!exp.hasLinkedPlace) continue;

      final snap = exp.referencePriceSnapshot;
      if (snap == null || snap.isUnavailable || snap.isOptional) continue;

      // Strict condition check: same category (allowing Pre-Trip for Tickets/Activities/Stay)
      final expectedCat = exp.activityCategory?.trim();
      if (expectedCat != null && expectedCat.isNotEmpty) {
        final sameCategory = exp.category == expectedCat;
        final validPreTrip = exp.category == 'Pre-Trip' &&
            (expectedCat == 'Tickets' ||
                expectedCat == 'Activities' ||
                expectedCat == 'Stay');
        if (!sameCategory && !validPreTrip) continue;
      }

      // Free admission comparison applies only when category matches Tickets/Activities
      if (snap.isFree) {
        if (exp.category != 'Tickets' &&
            exp.category != 'Activities' &&
            exp.category != 'Pre-Trip') {
          continue;
        }
        results.add(
          ReferenceActualComparison(
            expense: exp,
            placeName: exp.activityName ?? exp.title,
            settlementCurrency: targetCur,
            actualMinor: actualMinor,
            referenceMinMinor: 0,
            referenceMaxMinor: 0,
            deltaMinor: actualMinor,
            quantity: 1,
            referenceLabel: 'FREE',
            status: ReferenceActualStatus.aboveReference,
            statusLabel: 'Free admission · Paid ${formatSymbolMinor(actualMinor, targetCur)}',
          ),
        );
        continue;
      }

      final refCur = (snap.currency ?? '').trim().toUpperCase();
      final minAmt = snap.minAmount;
      if (refCur.isEmpty || minAmt == null || minAmt <= 0) continue;

      double fxRate = 1.0;
      if (refCur != targetCur) {
        final lookedUp = rateForCurrency?.call(refCur);
        if (lookedUp == null || lookedUp <= 0) continue;
        fxRate = lookedUp;
      }

      final qty = (isSharedScope && snap.isPerPersonUnit)
          ? (exp.participants.isNotEmpty ? exp.participants.length : 1)
          : 1;

      final refMinMinor = convertMinor((minAmt * 100).round(), fxRate) * qty;
      final refMaxMinor = (snap.maxAmount != null && snap.maxAmount! > minAmt)
          ? convertMinor((snap.maxAmount! * 100).round(), fxRate) * qty
          : null;

      final qtySuffix = qty > 1 ? ' × $qty' : '';
      final refLabel = '${snap.displayLabel}$qtySuffix';

      // Dynamic or "From" pricing must NEVER be falsely judged as over-budget
      if (snap.dateDependent ||
          snap.verificationStatus == 'DATE_DEPENDENT_ESTIMATE') {
        results.add(
          ReferenceActualComparison(
            expense: exp,
            placeName: exp.activityName ?? exp.title,
            settlementCurrency: targetCur,
            actualMinor: actualMinor,
            referenceMinMinor: refMinMinor,
            referenceMaxMinor: refMaxMinor,
            deltaMinor: actualMinor - refMinMinor,
            quantity: qty,
            referenceLabel: refLabel,
            status: ReferenceActualStatus.dateDependent,
            statusLabel: 'Date-dependent',
          ),
        );
        continue;
      }

      if (snap.pricingType == 'FROM') {
        results.add(
          ReferenceActualComparison(
            expense: exp,
            placeName: exp.activityName ?? exp.title,
            settlementCurrency: targetCur,
            actualMinor: actualMinor,
            referenceMinMinor: refMinMinor,
            referenceMaxMinor: refMaxMinor,
            deltaMinor: actualMinor - refMinMinor,
            quantity: qty,
            referenceLabel: refLabel,
            status: ReferenceActualStatus.fromPrice,
            statusLabel: 'From price',
          ),
        );
        continue;
      }

      if (snap.pricingType == 'RANGE' && refMaxMinor != null) {
        if (actualMinor <= refMaxMinor) {
          final belowDelta = actualMinor < refMinMinor
              ? refMinMinor - actualMinor
              : 0;
          results.add(
            ReferenceActualComparison(
              expense: exp,
              placeName: exp.activityName ?? exp.title,
              settlementCurrency: targetCur,
              actualMinor: actualMinor,
              referenceMinMinor: refMinMinor,
              referenceMaxMinor: refMaxMinor,
              deltaMinor: belowDelta > 0 ? -belowDelta : 0,
              quantity: qty,
              referenceLabel: refLabel,
              status: ReferenceActualStatus.withinOrBelow,
              statusLabel: belowDelta > 0
                  ? '${formatSymbolMinor(belowDelta, targetCur)} below range'
                  : 'Within range',
            ),
          );
        } else {
          final over = actualMinor - refMaxMinor;
          results.add(
            ReferenceActualComparison(
              expense: exp,
              placeName: exp.activityName ?? exp.title,
              settlementCurrency: targetCur,
              actualMinor: actualMinor,
              referenceMinMinor: refMinMinor,
              referenceMaxMinor: refMaxMinor,
              deltaMinor: over,
              quantity: qty,
              referenceLabel: refLabel,
              status: ReferenceActualStatus.aboveReference,
              statusLabel: '+${formatSymbolMinor(over, targetCur)} above range',
            ),
          );
        }
        continue;
      }

      // FIXED reference price comparison
      final delta = actualMinor - refMinMinor;
      if (delta <= 0) {
        results.add(
          ReferenceActualComparison(
            expense: exp,
            placeName: exp.activityName ?? exp.title,
            settlementCurrency: targetCur,
            actualMinor: actualMinor,
            referenceMinMinor: refMinMinor,
            referenceMaxMinor: refMinMinor,
            deltaMinor: delta,
            quantity: qty,
            referenceLabel: refLabel,
            status: ReferenceActualStatus.withinOrBelow,
            statusLabel: delta == 0
                ? 'Matched reference'
                : '${formatSymbolMinor(delta.abs(), targetCur)} below ref',
          ),
        );
      } else {
        results.add(
          ReferenceActualComparison(
            expense: exp,
            placeName: exp.activityName ?? exp.title,
            settlementCurrency: targetCur,
            actualMinor: actualMinor,
            referenceMinMinor: refMinMinor,
            referenceMaxMinor: refMinMinor,
            deltaMinor: delta,
            quantity: qty,
            referenceLabel: refLabel,
            status: ReferenceActualStatus.aboveReference,
            statusLabel: '+${formatSymbolMinor(delta, targetCur)} above ref',
          ),
        );
      }
    }

    return results;
  }
}

enum ReferenceActualStatus {
  withinOrBelow,
  aboveReference,
  dateDependent,
  fromPrice,
}

class ReferenceActualComparison {
  const ReferenceActualComparison({
    required this.expense,
    required this.placeName,
    required this.settlementCurrency,
    required this.actualMinor,
    required this.referenceMinMinor,
    this.referenceMaxMinor,
    required this.deltaMinor,
    required this.quantity,
    required this.referenceLabel,
    required this.status,
    required this.statusLabel,
  });

  final ExpenseItem expense;
  final String placeName;
  final String settlementCurrency;
  final int actualMinor;
  final int referenceMinMinor;
  final int? referenceMaxMinor;
  final int deltaMinor;
  final int quantity;
  final String referenceLabel;
  final ReferenceActualStatus status;
  final String statusLabel;
}

class _MutableLedgerNode {
  _MutableLedgerNode(this.uid, this.amount);
  final String uid;
  int amount;
}
