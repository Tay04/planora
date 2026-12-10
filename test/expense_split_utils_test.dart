import 'package:flutter_test/flutter_test.dart';
import 'package:planora/features/expense_tracker/domain/expense_models.dart';

void main() {
  group('ExpenseMath integer minor-unit splitting & settlement', () {
    test('computeEqualShares distributes indivisible cents deterministically', () {
      final shares = ExpenseMath.computeEqualShares(
        1000,
        ['uid-maya', 'uid-leo', 'uid-sara'],
      );
      expect(shares, {
        'uid-maya': 334,
        'uid-leo': 333,
        'uid-sara': 333,
      });
      final total = shares.values.fold<int>(0, (sum, v) => sum + v);
      expect(total, 1000);
    });

    test('validateExactShares accepts exact sum and rejects mismatched or negative shares', () {
      expect(
        ExpenseMath.validateExactShares(5000, {'a': 3000, 'b': 2000}),
        isTrue,
      );
      expect(
        ExpenseMath.validateExactShares(5000, {'a': 3000, 'b': 1999}),
        isFalse,
      );
      expect(
        ExpenseMath.validateExactShares(5000, {'a': 6000, 'b': -1000}),
        isFalse,
      );
    });

    test('convertMinor converts foreign minor units accurately to base minor units', () {
      // MYR 100.00 (10000 minor) at 0.30 SGD/MYR -> SGD 30.00 (3000 minor)
      expect(ExpenseMath.convertMinor(10000, 0.30), 3000);
      // JPY 1500.00 (150000 minor) at 0.008815 SGD/JPY -> 1322 minor (SGD 13.22)
      expect(ExpenseMath.convertMinor(150000, 0.008815), 1322);
    });

    test('computeMinimumCashFlow minimizes transfers and excludes private expenses', () {
      final expenses = [
        ExpenseItem(
          id: 'e1',
          title: 'Hotel',
          category: 'Stay',
          amountMinor: 9000,
          currency: 'SGD',
          baseAmountMinor: 9000,
          fxRateUsed: 1.0,
          paidBy: 'uid-maya',
          splitMode: ExpenseSplitMode.equal,
          participants: const ['uid-maya', 'uid-leo', 'uid-sara'],
          shares: const {'uid-maya': 3000, 'uid-leo': 3000, 'uid-sara': 3000},
          visibility: ExpenseVisibility.group,
          spentAt: DateTime(2026, 9, 22),
          createdBy: 'uid-maya',
        ),
        ExpenseItem(
          id: 'e2',
          title: 'Lunch',
          category: 'Food',
          amountMinor: 3000,
          currency: 'SGD',
          baseAmountMinor: 3000,
          fxRateUsed: 1.0,
          paidBy: 'uid-leo',
          splitMode: ExpenseSplitMode.equal,
          participants: const ['uid-maya', 'uid-leo', 'uid-sara'],
          shares: const {'uid-maya': 1000, 'uid-leo': 1000, 'uid-sara': 1000},
          visibility: ExpenseVisibility.group,
          spentAt: DateTime(2026, 9, 22),
          createdBy: 'uid-leo',
        ),
        ExpenseItem(
          id: 'e3',
          title: 'Private Watch',
          category: 'Shopping',
          amountMinor: 50000,
          currency: 'SGD',
          baseAmountMinor: 50000,
          fxRateUsed: 1.0,
          paidBy: 'uid-sara',
          splitMode: ExpenseSplitMode.personal,
          participants: const ['uid-sara'],
          shares: const {'uid-sara': 50000},
          visibility: ExpenseVisibility.private,
          spentAt: DateTime(2026, 9, 22),
          createdBy: 'uid-sara',
        ),
      ];

      final summary = ExpenseMath.computeMinimumCashFlow(expenses);
      expect(summary.totalGroupSpentMinor, 12000);
      expect(summary.transfers.length, 2);
      expect(summary.transfers[0].fromUid, 'uid-sara');
      expect(summary.transfers[0].toUid, 'uid-maya');
      expect(summary.transfers[0].amountMinor, 4000);
      expect(summary.transfers[1].fromUid, 'uid-leo');
      expect(summary.transfers[1].toUid, 'uid-maya');
      expect(summary.transfers[1].amountMinor, 1000);
    });
  });
}
