import 'package:flutter_test/flutter_test.dart';
import 'package:planora/features/expense_tracker/domain/expense_models.dart';
import 'package:planora/features/plan_hub/domain/trip_models.dart';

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
      final netSum =
          summary.balances.fold<int>(0, (sum, b) => sum + b.netMinor);
      expect(netSum, 0);
    });

    test(
        'Personal vs Group Budget follows Per Person & Total Group rules using planned groupSize (not joined memberIds)',
        () {
      // Image 2 Row 1: Per Person, RM1,000, 2 travellers -> Personal RM1,000, Group RM2,000
      final perPersonTrip = Trip(
        id: 't1',
        title: 'KL',
        destination: const TripDestination(city: 'Kuala Lumpur', country: 'Malaysia'),
        groupSize: 2,
        budgetType: 'PER_PERSON',
        budgetCurrency: 'MYR',
        userBudgetMinor: 100000,
        status: TripStatus.upcoming,
        createdBy: 'uid-zx',
        createdWithAI: true,
        memberIds: const ['uid-zx'], // Only 1 joined member, but 2 planned travellers!
        members: const {},
        ledgerConfig: const TripLedgerConfig(
          baseCurrency: 'MYR',
          settlementCurrency: 'MYR',
          budgetMinor: 100000,
        ),
        stopCount: 0,
        totalSpentMinor: 0,
        updatedAt: DateTime(2026, 12, 20),
      );
      final pp = perPersonTrip.resolveBudgetBreakdown();
      expect(pp.travellerCount, 2);
      expect(pp.personalBudgetMinor, 100000);
      expect(pp.groupBudgetMinor, 200000);

      // Image 2 Row 2: Total Group, RM1,000, 2 travellers -> Personal RM500, Group RM1,000
      final totalGroupTrip = perPersonTrip.copyWith(budgetType: 'TOTAL_GROUP');
      final tg = totalGroupTrip.resolveBudgetBreakdown();
      expect(tg.personalBudgetMinor, 50000);
      expect(tg.groupBudgetMinor, 100000);

      // Multi-currency conversion: USD 100 per person x 2 travellers at 4.50 MYR/USD
      final fxTrip = perPersonTrip.copyWith(
        budgetCurrency: 'USD',
        userBudgetMinor: 10000,
      );
      final fx = fxTrip.resolveBudgetBreakdown(fxRateToSettlement: 4.50);
      expect(fx.personalBudgetMinor, 45000);
      expect(fx.groupBudgetMinor, 90000);
    });

    test(
        'Image 3 complete scenario: Zhao Xin, Tay Zhao Xin, Group Spending & Settlement math',
        () {
      const uidZx = 'uid-zhao-xin';
      const uidTzx = 'uid-tay-zhao-xin';
      const personalBudget = 100000; // RM1,000
      const groupBudget = 200000; // RM2,000

      final expenses = [
        // Equal: RM100 (50 / 50), paid by Zhao Xin
        ExpenseItem(
          id: 'e-eq',
          title: 'Dinner',
          category: 'Food',
          amountMinor: 10000,
          currency: 'MYR',
          baseAmountMinor: 10000,
          settlementCurrency: 'MYR',
          fxRateUsed: 1.0,
          paidBy: uidZx,
          splitMode: ExpenseSplitMode.equal,
          participants: const [uidZx, uidTzx],
          shares: const {uidZx: 5000, uidTzx: 5000},
          visibility: ExpenseVisibility.group,
          spentAt: DateTime(2026, 12, 21),
          createdBy: uidZx,
        ),
        // Manual: RM80 (30 / 50), paid by Tay Zhao Xin
        ExpenseItem(
          id: 'e-man',
          title: 'Tickets',
          category: 'Tickets',
          amountMinor: 8000,
          currency: 'MYR',
          baseAmountMinor: 8000,
          settlementCurrency: 'MYR',
          fxRateUsed: 1.0,
          paidBy: uidTzx,
          splitMode: ExpenseSplitMode.exact,
          participants: const [uidZx, uidTzx],
          shares: const {uidZx: 3000, uidTzx: 5000},
          visibility: ExpenseVisibility.group,
          spentAt: DateTime(2026, 12, 21),
          createdBy: uidTzx,
        ),
        // Personal Zhao Xin: RM20
        ExpenseItem(
          id: 'e-p-zx',
          title: 'Coffee',
          category: 'Food',
          amountMinor: 2000,
          currency: 'MYR',
          baseAmountMinor: 2000,
          settlementCurrency: 'MYR',
          fxRateUsed: 1.0,
          paidBy: uidZx,
          splitMode: ExpenseSplitMode.personal,
          participants: const [uidZx],
          shares: const {uidZx: 2000},
          visibility: ExpenseVisibility.private,
          spentAt: DateTime(2026, 12, 21),
          createdBy: uidZx,
        ),
        // Personal Tay Zhao Xin: RM15
        ExpenseItem(
          id: 'e-p-tzx',
          title: 'Souvenir',
          category: 'Shopping',
          amountMinor: 1500,
          currency: 'MYR',
          baseAmountMinor: 1500,
          settlementCurrency: 'MYR',
          fxRateUsed: 1.0,
          paidBy: uidTzx,
          splitMode: ExpenseSplitMode.personal,
          participants: const [uidTzx],
          shares: const {uidTzx: 1500},
          visibility: ExpenseVisibility.private,
          spentAt: DateTime(2026, 12, 21),
          createdBy: uidTzx,
        ),
      ];

      final zxSpend = expenses.fold<int>(
        0,
        (s, e) => s + e.incurredMinorForUser(uidZx, 'MYR'),
      );
      final tzxSpend = expenses.fold<int>(
        0,
        (s, e) => s + e.incurredMinorForUser(uidTzx, 'MYR'),
      );
      final groupSpend = expenses
          .where((e) => !e.isPersonal)
          .fold<int>(0, (s, e) => s + e.settledMinorFor('MYR'));

      expect(zxSpend, 10000); // RM100
      expect(personalBudget - zxSpend, 90000); // RM900
      expect(ExpenseMath.formatBudgetUsagePercent(zxSpend, personalBudget), '10%');

      expect(tzxSpend, 11500); // RM115
      expect(personalBudget - tzxSpend, 88500); // RM885
      expect(ExpenseMath.formatBudgetUsagePercent(tzxSpend, personalBudget), '11.5%');

      expect(groupSpend, 18000); // RM180 (Personal excluded)
      expect(groupBudget - groupSpend, 182000); // RM1,820
      expect(ExpenseMath.formatBudgetUsagePercent(groupSpend, groupBudget), '9%');

      // Group settlement strictly excludes Personal expenses and sums to 0
      final settlement = ExpenseMath.computeMinimumCashFlow(
        expenses,
        targetSettlementCurrency: 'MYR',
      );
      expect(settlement.totalGroupSpentMinor, 18000);
      final zxBal = settlement.balances.firstWhere((b) => b.uid == uidZx);
      final tzxBal = settlement.balances.firstWhere((b) => b.uid == uidTzx);
      expect(zxBal.paidMinor, 10000);
      expect(zxBal.owedMinor, 8000);
      expect(zxBal.netMinor, 2000);
      expect(tzxBal.paidMinor, 8000);
      expect(tzxBal.owedMinor, 10000);
      expect(tzxBal.netMinor, -2000);
      expect(zxBal.netMinor + tzxBal.netMinor, 0);
      expect(settlement.transfers.length, 1);
      expect(settlement.transfers.first.fromUid, uidTzx);
      expect(settlement.transfers.first.toUid, uidZx);
      expect(settlement.transfers.first.amountMinor, 2000);
    });

    test('computeDailyBudget matches exact table & handles Upcoming, In Progress, Completed, Flexible, Over Budget & zero edge cases', () {
      // Exact requirement table:
      // Personal Budget RM1,500 (150000), 5 days (Dec 20..Dec 24), Completed 2 days -> today = Dec 22 (3 days left)
      // My Spending RM750, Remaining RM750 -> Original RM300/day, Remaining/day RM250/day
      final inProgress = ExpenseMath.computeDailyBudget(
        personalBudgetMinor: 150000,
        myRemainingBudgetMinor: 75000,
        totalTripDays: 5,
        isFlexible: false,
        startDate: DateTime(2026, 12, 20),
        endDate: DateTime(2026, 12, 24),
        now: DateTime(2026, 12, 22),
      );
      expect(inProgress.hasDailyBudget, isTrue);
      expect(inProgress.originalDailyBudgetMinor, 30000);
      expect(inProgress.showRemainingPerDay, isTrue);
      expect(inProgress.remainingTripDays, 3);
      expect(inProgress.remainingPerDayMinor, 25000);
      expect(inProgress.isOverBudget, isFalse);

      // Upcoming trip uses full trip days (5 days)
      final upcoming = ExpenseMath.computeDailyBudget(
        personalBudgetMinor: 150000,
        myRemainingBudgetMinor: 150000,
        totalTripDays: 5,
        isFlexible: false,
        startDate: DateTime(2026, 12, 20),
        endDate: DateTime(2026, 12, 24),
        now: DateTime(2026, 12, 10),
      );
      expect(upcoming.showRemainingPerDay, isTrue);
      expect(upcoming.remainingTripDays, 5);
      expect(upcoming.remainingPerDayMinor, 30000);

      // Completed trip hides Remaining Budget per Day
      final completed = ExpenseMath.computeDailyBudget(
        personalBudgetMinor: 150000,
        myRemainingBudgetMinor: 40000,
        totalTripDays: 5,
        isFlexible: false,
        startDate: DateTime(2026, 12, 20),
        endDate: DateTime(2026, 12, 24),
        now: DateTime(2026, 12, 26),
      );
      expect(completed.hasDailyBudget, isTrue);
      expect(completed.originalDailyBudgetMinor, 30000);
      expect(completed.showRemainingPerDay, isFalse);
      expect(completed.isCompleted, isTrue);

      // Flexible Dates shows Original Daily Budget only
      final flexible = ExpenseMath.computeDailyBudget(
        personalBudgetMinor: 150000,
        myRemainingBudgetMinor: 100000,
        totalTripDays: 5,
        isFlexible: true,
      );
      expect(flexible.hasDailyBudget, isTrue);
      expect(flexible.originalDailyBudgetMinor, 30000);
      expect(flexible.showRemainingPerDay, isFalse);
      expect(flexible.isFlexible, isTrue);

      // Over Budget flags warning with exact overage
      final over = ExpenseMath.computeDailyBudget(
        personalBudgetMinor: 100000,
        myRemainingBudgetMinor: -25000,
        totalTripDays: 5,
        isFlexible: false,
        startDate: DateTime(2026, 12, 20),
        endDate: DateTime(2026, 12, 24),
        now: DateTime(2026, 12, 21),
      );
      expect(over.isOverBudget, isTrue);
      expect(over.overBudgetMinor, 25000);

      // Edge cases: 0 budget or 0 days never divide by zero
      final zeroBudget = ExpenseMath.computeDailyBudget(
        personalBudgetMinor: 0,
        myRemainingBudgetMinor: 0,
        totalTripDays: 5,
        isFlexible: false,
      );
      expect(zeroBudget.hasDailyBudget, isFalse);
      final zeroDays = ExpenseMath.computeDailyBudget(
        personalBudgetMinor: 100000,
        myRemainingBudgetMinor: 100000,
        totalTripDays: 0,
        isFlexible: false,
      );
      expect(zeroDays.hasDailyBudget, isFalse);
    });

    test('computeTripBudgetBreakdown flags fxConversionMissing when FX rate is unavailable', () {
      final missing = ExpenseMath.computeTripBudgetBreakdown(
        enteredBudgetMinor: 100000,
        enteredCurrency: 'USD',
        settlementCurrency: 'MYR',
        isPerPerson: true,
        travellerCount: 2,
        fxRateToSettlement: null,
      );
      expect(missing.fxConversionMissing, isTrue);
      expect(missing.personalBudgetMinor, 0);
      expect(missing.groupBudgetMinor, 0);
    });

    test(
        'Dynamic Group Budget equals sum of individual member budgets across independent edits (Image 13)',
        () {
      const uidOwner = 'uid-owner';
      const uidMemberA = 'uid-member-a';
      Trip buildTrip({Map<String, int> memberBudgets = const {}}) => Trip(
            id: 't-dyn',
            title: 'Kuala Lumpur',
            destination: const TripDestination(
              city: 'Kuala Lumpur',
              country: 'Malaysia',
            ),
            groupSize: 2,
            budgetType: 'PER_PERSON',
            budgetCurrency: 'MYR',
            userBudgetMinor: 150000, // RM1,500 per person
            status: TripStatus.upcoming,
            createdBy: uidOwner,
            createdWithAI: true,
            memberIds: const [uidOwner, uidMemberA],
            members: const {},
            ledgerConfig: TripLedgerConfig(
              baseCurrency: 'MYR',
              settlementCurrency: 'MYR',
              budgetMinor: 150000,
              memberBudgetsMinor: memberBudgets,
            ),
            stopCount: 0,
            totalSpentMinor: 0,
            updatedAt: DateTime(2026, 12, 20),
          );

      // Step 1: Initial RM1,500 + RM1,500 = RM3,000
      final t1 = buildTrip();
      expect(t1.resolveBudgetBreakdown(currentUid: uidOwner).personalBudgetMinor, 150000);
      expect(t1.resolveBudgetBreakdown(currentUid: uidMemberA).personalBudgetMinor, 150000);
      expect(t1.resolveBudgetBreakdown(currentUid: uidOwner).groupBudgetMinor, 300000);

      // Step 2: Member A edits own budget to RM2,000 -> Owner stays RM1,500, Group becomes RM3,500
      final t2 = buildTrip(memberBudgets: {uidMemberA: 200000});
      expect(t2.resolveBudgetBreakdown(currentUid: uidOwner).personalBudgetMinor, 150000);
      expect(t2.resolveBudgetBreakdown(currentUid: uidMemberA).personalBudgetMinor, 200000);
      expect(t2.resolveBudgetBreakdown(currentUid: uidOwner).groupBudgetMinor, 350000);

      // Step 3: Owner edits own budget to RM1,000 -> Member A stays RM2,000, Group becomes RM3,000
      final t3 = buildTrip(memberBudgets: {uidOwner: 100000, uidMemberA: 200000});
      expect(t3.resolveBudgetBreakdown(currentUid: uidOwner).personalBudgetMinor, 100000);
      expect(t3.resolveBudgetBreakdown(currentUid: uidMemberA).personalBudgetMinor, 200000);
      expect(t3.resolveBudgetBreakdown(currentUid: uidOwner).groupBudgetMinor, 300000);

      // Step 4: Member A edits own budget to RM1,200 -> Owner stays RM1,000, Group becomes RM2,200
      final t4 = buildTrip(memberBudgets: {uidOwner: 100000, uidMemberA: 120000});
      expect(t4.resolveBudgetBreakdown(currentUid: uidOwner).personalBudgetMinor, 100000);
      expect(t4.resolveBudgetBreakdown(currentUid: uidMemberA).personalBudgetMinor, 120000);
      expect(t4.resolveBudgetBreakdown(currentUid: uidOwner).groupBudgetMinor, 220000);
    });

    test(
        'ExpenseMath.redistributeGroupBudget scales member budgets proportionally, splits equally from 0, and preserves exact cent totals',
        () {
      // Section 2.3 exact example: Owner RM1,000 + Member A RM2,000 = RM3,000 -> New RM4,500
      final scaled = ExpenseMath.redistributeGroupBudget(
        newGroupBudgetMinor: 450000,
        currentMemberBudgetsMinor: const {
          'uid-owner': 100000,
          'uid-member-a': 200000,
        },
      );
      expect(scaled.memberBudgetsMinor['uid-owner'], 150000);
      expect(scaled.memberBudgetsMinor['uid-member-a'], 300000);
      expect(scaled.groupBudgetMinor, 450000);

      // Zero-budget group splits equally
      final fromZero = ExpenseMath.redistributeGroupBudget(
        newGroupBudgetMinor: 300000,
        currentMemberBudgetsMinor: const {'u1': 0, 'u2': 0, 'u3': 0},
      );
      expect(fromZero.memberBudgetsMinor, {'u1': 100000, 'u2': 100000, 'u3': 100000});
      expect(fromZero.groupBudgetMinor, 300000);

      // Indivisible cents sum strictly to newGroupBudgetMinor (no rounding loss)
      final oddCents = ExpenseMath.redistributeGroupBudget(
        newGroupBudgetMinor: 1000,
        currentMemberBudgetsMinor: const {'u1': 100, 'u2': 100, 'u3': 100},
      );
      final sum =
          oddCents.memberBudgetsMinor.values.fold<int>(0, (s, v) => s + v);
      expect(sum, 1000);
      expect(oddCents.groupBudgetMinor, 1000);
    });

    test(
        'ExpenseMath.computeReferenceVsActual enforces strict category, currency, unit & dynamic-price comparison rules',
        () {
      ExpenseItem makeLinked({
        required String id,
        required String title,
        required String category,
        required int amountMinor,
        String currency = 'SGD',
        String activityId = 'stop-1',
        String activityName = 'Place',
        String? activityCategory,
        ReferencePriceSnapshot? snapshot,
        List<String> participants = const ['u1', 'u2'],
        ExpenseSplitMode splitMode = ExpenseSplitMode.equal,
        ExpenseVisibility visibility = ExpenseVisibility.group,
      }) {
        return ExpenseItem(
          id: id,
          title: title,
          category: category,
          amountMinor: amountMinor,
          currency: currency,
          baseAmountMinor: amountMinor,
          settlementCurrency: 'SGD',
          fxRateUsed: 1.0,
          paidBy: 'u1',
          splitMode: splitMode,
          participants: participants,
          shares: ExpenseMath.computeEqualShares(amountMinor, participants),
          visibility: visibility,
          spentAt: DateTime(2026, 12, 22),
          createdBy: 'u1',
          activityId: activityId,
          activityName: activityName,
          activityCategory: activityCategory,
          referencePriceSnapshot: snapshot,
        );
      }

      // 1. FIXED ticket below reference (Green)
      final museumBelow = makeLinked(
        id: 'e1',
        title: 'National Museum Ticket',
        category: 'Tickets',
        amountMinor: 1500, // SGD 15 (ref SGD 20 -> 5 below)
        activityId: 's-museum',
        activityName: 'National Museum',
        activityCategory: 'Tickets',
        snapshot: const ReferencePriceSnapshot(
          pricingType: 'FIXED',
          minAmount: 20,
          currency: 'SGD',
          unit: 'adult',
          verificationStatus: 'VERIFIED',
        ),
      );

      // 2. FIXED ticket above reference (Orange)
      final museumAbove = makeLinked(
        id: 'e2',
        title: 'National Museum Guided Ticket',
        category: 'Tickets',
        amountMinor: 2800, // SGD 28 (ref SGD 20 -> +8 above)
        activityId: 's-museum',
        activityName: 'National Museum',
        activityCategory: 'Tickets',
        snapshot: const ReferencePriceSnapshot(
          pricingType: 'FIXED',
          minAmount: 20,
          currency: 'SGD',
          unit: 'adult',
          verificationStatus: 'VERIFIED',
        ),
      );

      // 3. Souvenir bought at the same museum MUST be excluded from ticket price comparison!
      final museumSouvenir = makeLinked(
        id: 'e3',
        title: 'Museum Souvenir Magnet',
        category: 'Shopping',
        amountMinor: 1200,
        activityId: 's-museum',
        activityName: 'National Museum',
        activityCategory: 'Tickets',
        snapshot: const ReferencePriceSnapshot(
          pricingType: 'FIXED',
          minAmount: 20,
          currency: 'SGD',
          unit: 'adult',
          verificationStatus: 'VERIFIED',
        ),
      );

      // 4. DATE_DEPENDENT / FROM price -> neutral "Date-dependent" (NEVER flagged overspent!)
      final ussDynamic = makeLinked(
        id: 'e4',
        title: 'Universal Studios Singapore',
        category: 'Tickets',
        amountMinor: 9200, // SGD 92 vs From SGD 76
        activityId: 's-uss',
        activityName: 'Universal Studios Singapore',
        activityCategory: 'Tickets',
        snapshot: const ReferencePriceSnapshot(
          pricingType: 'FROM',
          minAmount: 76,
          currency: 'SGD',
          unit: 'adult',
          dateDependent: true,
          verificationStatus: 'DATE_DEPENDENT_ESTIMATE',
        ),
      );

      // 5. RANGE within range (Green)
      final hawkerRange = makeLinked(
        id: 'e5',
        title: 'Tian Tian Chicken Rice',
        category: 'Food',
        amountMinor: 750, // SGD 7.50 within SGD 5–10
        activityId: 's-food',
        activityName: 'Tian Tian Chicken Rice',
        activityCategory: 'Food',
        snapshot: const ReferencePriceSnapshot(
          pricingType: 'RANGE',
          minAmount: 5,
          maxAmount: 10,
          currency: 'SGD',
          unit: 'person',
          verificationStatus: 'VERIFIED',
        ),
      );

      // 6. Unlinked expense -> excluded from Reference vs. Actual
      final unlinked = ExpenseItem(
        id: 'e6',
        title: 'Airport Grab',
        category: 'Transport',
        amountMinor: 2500,
        currency: 'SGD',
        baseAmountMinor: 2500,
        fxRateUsed: 1.0,
        paidBy: 'u1',
        splitMode: ExpenseSplitMode.personal,
        participants: const ['u1'],
        shares: const {'u1': 2500},
        visibility: ExpenseVisibility.private,
        spentAt: DateTime(2026, 12, 22),
        createdBy: 'u1',
      );

      final myComparisons = ExpenseMath.computeReferenceVsActual(
        scopedEntries: [
          (item: museumBelow, amountMinor: 1500),
          (item: museumAbove, amountMinor: 2800),
          (item: museumSouvenir, amountMinor: 1200),
          (item: ussDynamic, amountMinor: 9200),
          (item: hawkerRange, amountMinor: 750),
          (item: unlinked, amountMinor: 2500),
        ],
        settlementCurrency: 'SGD',
        isSharedScope: false,
      );

      // Souvenir & unlinked excluded -> exactly 4 comparable rows
      expect(myComparisons.length, 4);
      expect(myComparisons[0].status, ReferenceActualStatus.withinOrBelow);
      expect(myComparisons[0].statusLabel, contains('below ref'));
      expect(myComparisons[1].status, ReferenceActualStatus.aboveReference);
      expect(myComparisons[1].statusLabel, contains('above ref'));
      expect(myComparisons[2].status, ReferenceActualStatus.dateDependent);
      expect(myComparisons[2].statusLabel, 'Date-dependent');
      expect(myComparisons[3].status, ReferenceActualStatus.withinOrBelow);
      expect(myComparisons[3].statusLabel, 'Within range');

      // Shared Spending scales per-adult reference by participants.length (2 * SGD 20 = SGD 40)
      final sharedComparisons = ExpenseMath.computeReferenceVsActual(
        scopedEntries: [
          (item: museumBelow, amountMinor: 4000), // 2 adults * SGD 20 -> Matched!
        ],
        settlementCurrency: 'SGD',
        isSharedScope: true,
      );
      expect(sharedComparisons.length, 1);
      expect(sharedComparisons.first.quantity, 2);
      expect(sharedComparisons.first.status, ReferenceActualStatus.withinOrBelow);
      expect(sharedComparisons.first.statusLabel, 'Matched reference');

      // Foreign reference currency converted cleanly via explicit FX rate (MYR -> SGD at 0.30)
      final fxConverted = ExpenseMath.computeReferenceVsActual(
        scopedEntries: [
          (
            item: makeLinked(
              id: 'e7',
              title: 'KL Tower',
              category: 'Tickets',
              amountMinor: 2500, // SGD 25 actual vs MYR 100 * 0.30 = SGD 30 ref
              activityCategory: 'Tickets',
              snapshot: const ReferencePriceSnapshot(
                pricingType: 'FIXED',
                minAmount: 100,
                currency: 'MYR',
                unit: 'adult',
                verificationStatus: 'VERIFIED',
              ),
            ),
            amountMinor: 2500,
          ),
        ],
        settlementCurrency: 'SGD',
        isSharedScope: false,
        rateForCurrency: (cur) => cur == 'MYR' ? 0.30 : null,
      );
      expect(fxConverted.length, 1);
      expect(fxConverted.first.referenceMinMinor, 3000);
      expect(fxConverted.first.status, ReferenceActualStatus.withinOrBelow);

      // Missing FX rate safely skips foreign reference instead of miscomparing currencies
      final missingFx = ExpenseMath.computeReferenceVsActual(
        scopedEntries: [
          (
            item: makeLinked(
              id: 'e8',
              title: 'KL Tower',
              category: 'Tickets',
              amountMinor: 2500,
              activityCategory: 'Tickets',
              snapshot: const ReferencePriceSnapshot(
                pricingType: 'FIXED',
                minAmount: 100,
                currency: 'MYR',
                unit: 'adult',
                verificationStatus: 'VERIFIED',
              ),
            ),
            amountMinor: 2500,
          ),
        ],
        settlementCurrency: 'SGD',
        isSharedScope: false,
        rateForCurrency: (_) => null,
      );
      expect(missingFx, isEmpty);
    });

    test('Legacy Pre-Trip expense records map cleanly to Other without losing amounts or splits', () {
      expect(kExpenseCategories, isNot(contains('Pre-Trip')));
      expect(kExpenseCategories, hasLength(7));

      final legacy = ExpenseItem.fromMap('exp-legacy-1', {
        'title': 'Travel Insurance',
        'category': 'Pre-Trip',
        'amountMinor': 6500,
        'currency': 'MYR',
        'baseAmountMinor': 6500,
        'settlementCurrency': 'MYR',
        'fxRateUsed': 1.0,
        'paidBy': 'u1',
        'splitMode': 'equal',
        'participants': ['u1', 'u2'],
        'shares': {'u1': 3250, 'u2': 3250},
        'visibility': 'group',
        'spentAt': '2026-12-01T00:00:00.000Z',
        'isPreTrip': true,
        'createdBy': 'u1',
      });

      expect(legacy.category, 'Other');
      expect(legacy.amountMinor, 6500);
      expect(legacy.baseAmountMinor, 6500);
      expect(legacy.shares, {'u1': 3250, 'u2': 3250});
      expect(legacy.title, 'Travel Insurance');

      final serialized = legacy.toMap();
      expect(serialized['category'], 'Other');
      expect(serialized.containsKey('isPreTrip'), isFalse);
    });
  });
}
