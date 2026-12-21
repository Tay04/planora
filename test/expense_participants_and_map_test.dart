import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planora/core/theme/planora_colors.dart';
import 'package:planora/features/expense_tracker/domain/expense_models.dart';
import 'package:planora/features/expense_tracker/presentation/widgets/log_expense_modal.dart';
import 'package:planora/features/itinerary/presentation/trip_detail_screen.dart';
import 'package:planora/features/plan_hub/domain/trip_models.dart';

import 'helpers/test_fakes.dart';

const String _kThirdUid = 'test-user-uid-3';

Trip _buildThreeMemberTrip() {
  return Trip(
    id: 'trip-split-rules',
    title: 'George Town',
    destination: const TripDestination(
      city: 'George Town',
      country: 'Malaysia',
      lat: 5.4141,
      lng: 100.3288,
    ),
    travelDateMode: TravelDateMode.specificDates,
    startDate: DateTime(2027, 1, 9),
    endDate: DateTime(2027, 1, 12),
    tripDuration: 4,
    groupSize: 3,
    budgetType: 'PER_PERSON',
    budgetCurrency: 'MYR',
    userBudgetMinor: 250000,
    createdBy: kTestUid,
    createdWithAI: true,
    memberIds: const [kTestUid, kTestPartnerUid, _kThirdUid],
    members: const {
      kTestUid: TripMember(
        uid: kTestUid,
        name: 'TZX',
        initials: 'TZ',
        role: 'owner',
      ),
      kTestPartnerUid: TripMember(
        uid: kTestPartnerUid,
        name: 'Tay Zhao Xin',
        initials: 'TZ',
        role: 'editor',
      ),
      _kThirdUid: TripMember(
        uid: _kThirdUid,
        name: 'Ava Tan',
        initials: 'AT',
        role: 'editor',
      ),
    },
    ledgerConfig: const TripLedgerConfig(
      baseCurrency: 'MYR',
      settlementCurrency: 'MYR',
      budgetMinor: 750000,
    ),
    totalSpentMinor: 0,
    status: TripStatus.active,
    stopCount: 2,
    updatedAt: DateTime(2026, 12, 20),
  );
}

bool _isPayerActive(WidgetTester tester, String uid) {
  final payerInkWell = find.byKey(ValueKey('participant-payer-$uid'));
  final container = tester.widget<Container>(
    find.descendant(of: payerInkWell, matching: find.byType(Container)).first,
  );
  final decoration = container.decoration! as BoxDecoration;
  return decoration.color == PlanoraColors.ctaDark;
}

bool _isPayerEnabled(WidgetTester tester, String uid) {
  final inkWell = tester.widget<InkWell>(
    find.byKey(ValueKey('participant-payer-$uid')),
  );
  return inkWell.onTap != null;
}

bool _isConfirmEnabled(WidgetTester tester) {
  final inkWell = tester.widget<InkWell>(
    find.byKey(const ValueKey('confirm-participants-btn')),
  );
  return inkWell.onTap != null;
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('Expense Participants — Payer Auto-Switch & Split Validation', () {
    testWidgets(
      'Equal Split: unchecking Payer auto-switches to first checked member, disables unchecked Payer, clears Payer when 0 checked, enforces >= 2 participants & blocks invalid Firestore write',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(800, 960);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final trip = _buildThreeMemberTrip();
        final expenseRepo = FakeExpenseRepository();

        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(
              tripRepo: FakeTripRepository(initialTrips: [trip]),
              expenseRepo: expenseRepo,
            ),
            child: MaterialApp(
              home: Scaffold(
                body: LogExpenseModal(trip: trip, currentUid: kTestUid),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Enter RM 30
        await tester.tap(find.text('3'));
        await tester.pump();
        await tester.tap(find.text('0'));
        await tester.pump();

        // Open Participants
        await tester.tap(find.byKey(const ValueKey('open-participants-btn')));
        await tester.pumpAndSettle();

        // Initially all 3 checked, TZX is Payer, RM 10.00 each, Confirm enabled.
        expect(_isPayerActive(tester, kTestUid), isTrue);
        expect(_isPayerEnabled(tester, kTestUid), isTrue);
        expect(_isPayerActive(tester, kTestPartnerUid), isFalse);
        expect(_isPayerActive(tester, _kThirdUid), isFalse);
        expect(_isConfirmEnabled(tester), isTrue);
        expect(find.text('RM 10.00'), findsNWidgets(3));

        // 1. Uncheck current Payer (TZX) -> auto-switches to first checked (Tay Zhao Xin),
        // disables TZX Payer button, recalculates Equal Split (RM 15.00 x 2).
        await tester.tap(find.byKey(const ValueKey('participant-checkbox-$kTestUid')));
        await tester.pump();

        expect(_isPayerActive(tester, kTestUid), isFalse);
        expect(_isPayerEnabled(tester, kTestUid), isFalse);
        expect(_isPayerActive(tester, kTestPartnerUid), isTrue);
        expect(_isPayerActive(tester, _kThirdUid), isFalse);
        expect(find.text('RM 15.00'), findsNWidgets(2));
        expect(find.text('RM 0.00'), findsOneWidget);
        expect(_isConfirmEnabled(tester), isTrue);

        // Tapping disabled Payer button on unchecked member does NOT assign them as Payer.
        await tester.tap(
          find.byKey(const ValueKey('participant-payer-$kTestUid')),
          warnIfMissed: false,
        );
        await tester.pump();
        expect(_isPayerActive(tester, kTestUid), isFalse);
        expect(_isPayerActive(tester, kTestPartnerUid), isTrue);

        // Manual Payer switch between checked members works (only 1 Payer active).
        await tester.tap(find.byKey(const ValueKey('participant-payer-$_kThirdUid')));
        await tester.pump();
        expect(_isPayerActive(tester, _kThirdUid), isTrue);
        expect(_isPayerActive(tester, kTestPartnerUid), isFalse);

        // 2. Uncheck Ava Tan -> only 1 checked (Tay Zhao Xin):
        // Payer auto-switches to Tay Zhao Xin, Confirm DISABLED, friendly error shown,
        // and does NOT auto-switch to Personal Mode!
        await tester.tap(find.byKey(const ValueKey('participant-checkbox-$_kThirdUid')));
        await tester.pump();

        expect(_isPayerActive(tester, kTestPartnerUid), isTrue);
        expect(_isPayerActive(tester, _kThirdUid), isFalse);
        expect(_isPayerEnabled(tester, _kThirdUid), isFalse);
        expect(_isConfirmEnabled(tester), isFalse);
        expect(
          find.text('Select at least 2 participants to split the expense.'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Private expense'),
          findsNothing,
        );

        // 3. Uncheck last remaining member -> 0 checked -> Payer cleared completely!
        await tester.tap(
          find.byKey(const ValueKey('participant-checkbox-$kTestPartnerUid')),
        );
        await tester.pump();

        expect(_isPayerActive(tester, kTestUid), isFalse);
        expect(_isPayerActive(tester, kTestPartnerUid), isFalse);
        expect(_isPayerActive(tester, _kThirdUid), isFalse);
        expect(_isPayerEnabled(tester, kTestPartnerUid), isFalse);
        expect(_isConfirmEnabled(tester), isFalse);

        // 4. Even if user leaves Participants via '<' and taps Save Expense,
        // pre-save validation blocks Firestore write and re-opens Participants!
        await tester.tap(find.byIcon(LucideIcons.chevronLeft));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('save-expense-btn')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('save-expense-btn')));
        await tester.pumpAndSettle();

        final stored = await expenseRepo.watchExpenses(trip.id, kTestUid).first;
        expect(stored, isEmpty);
        expect(
          find.text('Select at least 2 participants to split the expense.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Manual Split & Personal Mode: enforces >= 2 participants, zeroes/disables unchecked share, auto-switches Payer, validates exact sum, and keeps Personal Mode unrestricted',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(800, 960);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final trip = _buildThreeMemberTrip();
        final expenseRepo = FakeExpenseRepository();

        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(
              tripRepo: FakeTripRepository(initialTrips: [trip]),
              expenseRepo: expenseRepo,
            ),
            child: MaterialApp(
              home: Scaffold(
                body: LogExpenseModal(trip: trip, currentUid: kTestUid),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Enter RM 30
        await tester.tap(find.text('3'));
        await tester.pump();
        await tester.tap(find.text('0'));
        await tester.pump();

        // Open Participants -> switch to Manual
        await tester.tap(find.byKey(const ValueKey('open-participants-btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Manual'));
        await tester.pumpAndSettle();

        // Fill TZX = 10, Tay = 20, Ava = 0 -> sum = 30 -> Confirm enabled
        await tester.enterText(
          find.byKey(const ValueKey('manual-share-$kTestUid')),
          '10',
        );
        await tester.enterText(
          find.byKey(const ValueKey('manual-share-$kTestPartnerUid')),
          '20',
        );
        await tester.pump();
        expect(_isConfirmEnabled(tester), isTrue);

        // Uncheck TZX (current Payer):
        // - Payer auto-switches to Tay Zhao Xin (first checked)
        // - TZX manual TextField disappears (disabled & zeroed)
        // - Remaining sum (20 != 30) disables Confirm with sum mismatch error!
        await tester.tap(find.byKey(const ValueKey('participant-checkbox-$kTestUid')));
        await tester.pump();
        expect(_isPayerActive(tester, kTestPartnerUid), isTrue);
        expect(_isPayerEnabled(tester, kTestUid), isFalse);
        expect(find.byKey(const ValueKey('manual-share-$kTestUid')), findsNothing);
        expect(_isConfirmEnabled(tester), isFalse);

        // Uncheck Ava Tan -> only 1 checked -> shows >= 2 participants error & Confirm disabled.
        await tester.tap(find.byKey(const ValueKey('participant-checkbox-$_kThirdUid')));
        await tester.pump();
        expect(
          find.text('Select at least 2 participants to split the expense.'),
          findsOneWidget,
        );
        expect(_isConfirmEnabled(tester), isFalse);

        // Re-check Ava Tan & enter 10 -> Tay (20) + Ava (10) = 30 -> Confirm ENABLED!
        await tester.tap(find.byKey(const ValueKey('participant-checkbox-$_kThirdUid')));
        await tester.pump();
        await tester.enterText(
          find.byKey(const ValueKey('manual-share-$_kThirdUid')),
          '10',
        );
        await tester.pump();
        expect(_isConfirmEnabled(tester), isTrue);

        // Switch to Personal Mode -> unrestricted (Confirm ENABLED) and saves as private.
        await tester.tap(find.text('Personal'));
        await tester.pumpAndSettle();
        expect(_isConfirmEnabled(tester), isTrue);

        await tester.tap(find.byKey(const ValueKey('confirm-participants-btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('save-expense-btn')));
        await tester.pumpAndSettle();

        final stored = await expenseRepo.watchExpenses(trip.id, kTestUid).first;
        expect(stored.length, 1);
        expect(stored.first.splitMode, ExpenseSplitMode.personal);
        expect(stored.first.visibility, ExpenseVisibility.private);
        expect(stored.first.participants, [kTestUid]);
      },
    );

    testWidgets(
      'Editing an existing expense enforces the same >= 2 participants and Payer auto-switch validation',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(800, 960);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final trip = _buildThreeMemberTrip();
        final existing = ExpenseItem(
          id: 'exp-edit-1',
          title: 'Dinner',
          category: 'Food',
          amountMinor: 3000,
          currency: 'MYR',
          baseAmountMinor: 3000,
          settlementCurrency: 'MYR',
          fxRateUsed: 1.0,
          paidBy: kTestUid,
          splitMode: ExpenseSplitMode.equal,
          participants: const [kTestUid, kTestPartnerUid],
          shares: const {kTestUid: 1500, kTestPartnerUid: 1500},
          visibility: ExpenseVisibility.group,
          spentAt: DateTime(2027, 1, 9),
          createdBy: kTestUid,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(
              tripRepo: FakeTripRepository(initialTrips: [trip]),
            ),
            child: MaterialApp(
              home: Scaffold(
                body: LogExpenseModal(
                  trip: trip,
                  currentUid: kTestUid,
                  existing: existing,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('open-participants-btn')));
        await tester.pumpAndSettle();
        expect(_isConfirmEnabled(tester), isTrue);

        // Unchecking TZX leaves only Tay Zhao Xin -> Payer auto-switches & Confirm disabled.
        await tester.tap(find.byKey(const ValueKey('participant-checkbox-$kTestUid')));
        await tester.pump();
        expect(_isPayerActive(tester, kTestPartnerUid), isTrue);
        expect(_isConfirmEnabled(tester), isFalse);
        expect(
          find.text('Select at least 2 participants to split the expense.'),
          findsOneWidget,
        );
      },
    );
  });

  group('Trip Map — Walk/Drive & Route Summary Removed, Core Map & Per-Leg Routing Intact', () {
    testWidgets(
      'removes Walk/Drive buttons and route summary pill from map while preserving FlutterMap, markers, polyline, recenter button, and per-leg transit info',
      (WidgetTester tester) async {
        final router = GoRouter(
          initialLocation: '/plan/trip-sg-2026',
          routes: [
            GoRoute(
              path: '/plan/:tripId',
              builder: (_, state) => TripDetailScreen(
                tripId: state.pathParameters['tripId']!,
              ),
            ),
          ],
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(),
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();

        // Walk / Drive buttons & Route Distance/Duration Summary pill are REMOVED.
        expect(find.byKey(const ValueKey('route-map-mode-sliding-tabs')), findsNothing);
        expect(find.text('Walk'), findsNothing);
        expect(find.text('Drive'), findsNothing);
        expect(find.textContaining('Walk ·'), findsNothing);
        expect(find.textContaining('Drive ·'), findsNothing);

        // Core Map, Markers, Route Polyline & Location Button are PRESERVED.
        expect(find.byType(FlutterMap), findsOneWidget);
        expect(find.byType(MarkerLayer), findsOneWidget);
        expect(find.byType(PolylineLayer), findsOneWidget);
        expect(find.byKey(const ValueKey('route-map-recenter-btn')), findsOneWidget);

        // Per-leg travel time/distance between activities in Day 1 view remains intact.
        await tester.tap(find.text('Sep 22 Tue'));
        await tester.pumpAndSettle();
        await tester.drag(
          find.byType(DraggableScrollableSheet),
          const Offset(0, -320),
        );
        await tester.pumpAndSettle();
        expect(find.text('1. Little India'), findsOneWidget);
        final transitBtn = find.byKey(const ValueKey('stop-transit-btn-stop-1'));
        expect(transitBtn, findsOneWidget);
        await tester.ensureVisible(transitBtn);
        await tester.pumpAndSettle();
        await tester.tap(transitBtn);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('leg-mode-walk')), findsOneWidget);
        expect(find.byKey(const ValueKey('leg-mode-drive')), findsOneWidget);
      },
    );
  });
}
