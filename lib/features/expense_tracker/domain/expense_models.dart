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
        ExpenseSplitMode.exact => 'Exact',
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
    required this.fxRateUsed,
    required this.paidBy,
    required this.splitMode,
    required this.participants,
    required this.shares,
    required this.visibility,
    required this.spentAt,
    this.receiptUrl,
    required this.createdBy,
  });

  final String id;
  final String title;
  final String category;
  final int amountMinor;
  final String currency;
  final int baseAmountMinor;
  final double fxRateUsed;
  final String paidBy;
  final ExpenseSplitMode splitMode;
  final List<String> participants;
  final Map<String, int> shares; // uid -> integer minor units in base currency
  final ExpenseVisibility visibility;
  final DateTime spentAt;
  final String? receiptUrl;
  final String createdBy;

  bool get isPrivate => visibility == ExpenseVisibility.private;

  ExpenseItem copyWith({
    String? title,
    String? category,
    int? amountMinor,
    String? currency,
    int? baseAmountMinor,
    double? fxRateUsed,
    String? paidBy,
    ExpenseSplitMode? splitMode,
    List<String>? participants,
    Map<String, int>? shares,
    ExpenseVisibility? visibility,
    DateTime? spentAt,
    String? receiptUrl,
  }) {
    return ExpenseItem(
      id: id,
      title: title ?? this.title,
      category: category ?? this.category,
      amountMinor: amountMinor ?? this.amountMinor,
      currency: currency ?? this.currency,
      baseAmountMinor: baseAmountMinor ?? this.baseAmountMinor,
      fxRateUsed: fxRateUsed ?? this.fxRateUsed,
      paidBy: paidBy ?? this.paidBy,
      splitMode: splitMode ?? this.splitMode,
      participants: participants ?? this.participants,
      shares: shares ?? this.shares,
      visibility: visibility ?? this.visibility,
      spentAt: spentAt ?? this.spentAt,
      receiptUrl: receiptUrl ?? this.receiptUrl,
      createdBy: createdBy,
    );
  }

  factory ExpenseItem.fromMap(String id, Map<String, dynamic> map) {
    final rawShares = map['shares'] as Map<String, dynamic>? ?? const {};
    final parsedShares = <String, int>{};
    rawShares.forEach((k, v) {
      parsedShares[k] = (v as num?)?.toInt() ?? 0;
    });

    final rawSpent = map['spentAt'];
    final spentAt = rawSpent is Timestamp
        ? rawSpent.toDate()
        : (rawSpent is String
            ? DateTime.tryParse(rawSpent) ?? DateTime.now()
            : DateTime.now());

    return ExpenseItem(
      id: id,
      title: (map['title'] as String?) ?? 'Expense',
      category: (map['category'] as String?) ?? 'Other',
      amountMinor: (map['amountMinor'] as num?)?.toInt() ?? 0,
      currency: (map['currency'] as String?) ?? 'SGD',
      baseAmountMinor: (map['baseAmountMinor'] as num?)?.toInt() ?? 0,
      fxRateUsed: (map['fxRateUsed'] as num?)?.toDouble() ?? 1.0,
      paidBy: (map['paidBy'] as String?) ?? '',
      splitMode: ExpenseSplitMode.fromString(map['splitMode'] as String?),
      participants: List<String>.from(map['participants'] ?? const <String>[]),
      shares: parsedShares,
      visibility: ExpenseVisibility.fromString(map['visibility'] as String?),
      spentAt: spentAt,
      receiptUrl: map['receiptUrl'] as String?,
      createdBy: (map['createdBy'] as String?) ?? '',
    );
  }

  Map<String, dynamic> toMap() => {
        'title': title,
        'category': category,
        'amountMinor': amountMinor,
        'currency': currency,
        'baseAmountMinor': baseAmountMinor,
        'fxRateUsed': fxRateUsed,
        'paidBy': paidBy,
        'splitMode': splitMode.name,
        'participants': participants,
        'shares': shares,
        'visibility': visibility.name,
        'spentAt': Timestamp.fromDate(spentAt),
        'receiptUrl': receiptUrl,
        'createdBy': createdBy,
      };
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

/// Pure integer minor-unit financial utilities (zero floating-point drift).
abstract final class ExpenseMath {
  static String formatMinor(int minor, String currency) {
    final absVal = minor.abs() / 100.0;
    final sign = minor < 0 ? '-' : '';
    return '$sign$currency ${absVal.toStringAsFixed(2)}';
  }

  static String formatCompactMinor(int minor, String currency) {
    final val = minor / 100.0;
    return '$currency ${val.toStringAsFixed(val == val.roundToDouble() ? 0 : 2)}';
  }

  /// Formats integer minor units using the proper currency symbol (e.g. `¥415.00`,
  /// `₩164,886`, `RM 450.00`, `S$120.00`) instead of a hardcoded `$`.
  static String formatSymbolMinor(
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
    return '$sign$spaced$formatted';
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
  static GroupSettlementSummary computeMinimumCashFlow(
    List<ExpenseItem> expenses,
  ) {
    final paidByUid = <String, int>{};
    final owedByUid = <String, int>{};
    final uids = <String>{};
    int totalGroupMinor = 0;

    for (final exp in expenses) {
      if (exp.isPrivate) continue;
      if (exp.baseAmountMinor <= 0) continue;
      totalGroupMinor += exp.baseAmountMinor;
      uids.add(exp.paidBy);
      paidByUid[exp.paidBy] = (paidByUid[exp.paidBy] ?? 0) + exp.baseAmountMinor;

      exp.shares.forEach((uid, share) {
        uids.add(uid);
        owedByUid[uid] = (owedByUid[uid] ?? 0) + share;
      });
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
}

class _MutableLedgerNode {
  _MutableLedgerNode(this.uid, this.amount);
  final String uid;
  int amount;
}
