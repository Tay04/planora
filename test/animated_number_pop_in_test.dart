import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planora/core/utils/planora_image_picker.dart';
import 'package:planora/core/widgets/animated_number_pop_in.dart';
import 'package:planora/features/ask_ai/data/phase4_tools_repository.dart';
import 'package:planora/features/expense_tracker/presentation/expense_screen.dart';
import 'package:planora/features/expense_tracker/presentation/widgets/log_expense_modal.dart';
import 'package:planora/features/itinerary/presentation/plan_settings_screen.dart';
import 'package:planora/features/plan_hub/domain/trip_models.dart';

import 'helpers/test_fakes.dart';

final Uint8List _kFakeReceiptPng = Uint8List.fromList(<int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
  0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
]);

class _FailingReceiptRepo extends FakePhase4ToolsRepository {
  @override
  Future<ReceiptScanResult> scanReceipt(
    PickedImageData image, {
    required String defaultCurrency,
    String? receiptUrl,
  }) async {
    throw Exception('Receipt OCR failed');
  }
}

double _currentPopInScale(WidgetTester tester, Finder popInFinder) {
  final scaleFinder = find.descendant(
    of: popInFinder,
    matching: find.byType(ScaleTransition),
  );
  return tester.widget<ScaleTransition>(scaleFinder).scale.value;
}

double _currentPopInOpacity(WidgetTester tester, Finder popInFinder) {
  final fadeFinder = find.descendant(
    of: popInFinder,
    matching: find.byType(FadeTransition),
  );
  return tester.widget<FadeTransition>(fadeFinder).opacity.value;
}

Trip _buildMyrGroupTrip({String id = 'trip-gt-popin'}) {
  return Trip(
    id: id,
    title: 'George Town',
    destination: const TripDestination(city: 'George Town', country: 'Malaysia'),
    travelDateMode: TravelDateMode.specificDates,
    startDate: DateTime(2027, 1, 9),
    endDate: DateTime(2027, 1, 12),
    tripDuration: 4,
    groupSize: 2,
    budgetType: 'PER_PERSON',
    budgetCurrency: 'MYR',
    userBudgetMinor: 250000,
    createdBy: kTestUid,
    createdWithAI: true,
    memberIds: const [kTestUid, kTestPartnerUid],
    members: const {
      kTestUid: TripMember(
        uid: kTestUid,
        name: 'TZX',
        initials: 'TZ',
        role: 'owner',
      ),
      kTestPartnerUid: TripMember(
        uid: kTestPartnerUid,
        name: 'Leo Kim',
        initials: 'LK',
        role: 'editor',
      ),
    },
    ledgerConfig: const TripLedgerConfig(
      baseCurrency: 'MYR',
      settlementCurrency: 'MYR',
      budgetMinor: 500000,
      memberBudgetsMinor: {
        kTestUid: 250000,
        kTestPartnerUid: 250000,
      },
    ),
    totalSpentMinor: 0,
    status: TripStatus.active,
    stopCount: 0,
    updatedAt: DateTime(2026, 12, 20),
  );
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('AnimatedNumberPopIn — Unified Motion Tokens & Behavior', () {
    testWidgets(
      'starts settled on initial mount, animates Scale 0.8 -> ~1.08 -> 1.0 & Opacity 0 -> 1 over 380ms on trigger, and handles rapid updates cleanly',
      (WidgetTester tester) async {
        String value = '2';
        int token = 0;
        late StateSetter setHostState;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  setHostState = setState;
                  return Center(
                    child: AnimatedNumberPopIn(
                      key: const ValueKey('unit-pop-in'),
                      value: value,
                      triggerToken: token,
                    ),
                  );
                },
              ),
            ),
          ),
        );

        final finder = find.byKey(const ValueKey('unit-pop-in'));

        // Initial load MUST be settled (no initial replay).
        expect(_currentPopInScale(tester, finder), 1.0);
        expect(_currentPopInOpacity(tester, finder), 1.0);

        // Changing value WITHOUT incrementing triggerToken does NOT animate.
        setHostState(() => value = '3');
        await tester.pump();
        expect(_currentPopInScale(tester, finder), 1.0);
        expect(_currentPopInOpacity(tester, finder), 1.0);

        // Incrementing triggerToken fires exact 380ms pop-in (0.8 -> 1.08 -> 1.0).
        setHostState(() {
          value = '4';
          token++;
        });
        await tester.pump();
        expect(_currentPopInScale(tester, finder), closeTo(0.8, 0.02));
        expect(_currentPopInOpacity(tester, finder), closeTo(0.0, 0.02));

        // Near overshoot peak (~220ms of 380ms).
        await tester.pump(const Duration(milliseconds: 220));
        expect(_currentPopInScale(tester, finder), greaterThan(1.02));
        expect(_currentPopInOpacity(tester, finder), greaterThan(0.85));

        // Rapid consecutive update mid-flight restarts cleanly with latest text only.
        setHostState(() {
          value = '5';
          token++;
        });
        await tester.pump();
        expect(find.text('5'), findsOneWidget);
        expect(find.text('4'), findsNothing);
        expect(_currentPopInScale(tester, finder), closeTo(0.8, 0.02));

        // Settles cleanly at 380ms.
        await tester.pump(const Duration(milliseconds: 400));
        expect(_currentPopInScale(tester, finder), closeTo(1.0, 1e-4));
        expect(_currentPopInOpacity(tester, finder), closeTo(1.0, 1e-4));
      },
    );

    testWidgets(
      'respects system Reduce Motion by rendering static Text without ScaleTransition',
      (WidgetTester tester) async {
        String value = '1';
        int token = 0;
        late StateSetter setHostState;

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(800, 600),
              disableAnimations: true,
            ),
            child: MaterialApp(
              home: Scaffold(
                body: StatefulBuilder(
                  builder: (context, setState) {
                    setHostState = setState;
                    return AnimatedNumberPopIn(
                      key: const ValueKey('reduce-motion-pop-in'),
                      value: value,
                      triggerToken: token,
                    );
                  },
                ),
              ),
            ),
          ),
        );

        final finder = find.byKey(const ValueKey('reduce-motion-pop-in'));
        expect(
          find.descendant(of: finder, matching: find.byType(ScaleTransition)),
          findsNothing,
        );

        setHostState(() {
          value = '2';
          token++;
        });
        await tester.pump();
        expect(find.text('2'), findsOneWidget);
        expect(
          find.descendant(of: finder, matching: find.byType(ScaleTransition)),
          findsNothing,
        );
      },
    );
  });

  group('1. Plan Settings — Number of Travellers Pop-in', () {
    testWidgets(
      'animates ONLY the traveller count on +/- clicks, keeps buttons fixed, updates Solo/Group status, and never animates on initial load or min limit',
      (WidgetTester tester) async {
        final trip = _buildMyrGroupTrip();
        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(
              tripRepo: FakeTripRepository(initialTrips: [trip]),
            ),
            child: MaterialApp(
              home: PlanSettingsScreen(tripId: trip.id),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final countFinder =
            find.byKey(const ValueKey('plan-settings-travellers-count'));
        final incBtn =
            find.byKey(const ValueKey('plan-settings-travellers-inc'));
        final decBtn =
            find.byKey(const ValueKey('plan-settings-travellers-dec'));

        // Initial load: settled at 2, no pop-in animation.
        expect(find.descendant(of: countFinder, matching: find.text('2')), findsOneWidget);
        expect(find.text(' travellers (Group Trip)'), findsOneWidget);
        expect(_currentPopInScale(tester, countFinder), 1.0);

        // Scroll buttons into view first, then snapshot their exact screen positions.
        await tester.ensureVisible(incBtn);
        await tester.pumpAndSettle();
        final incPosBefore = tester.getTopLeft(incBtn);
        final decPosBefore = tester.getTopLeft(decBtn);

        // Tap + -> 2 -> 3 with Number Pop-in, buttons do NOT move.
        await tester.tap(incBtn);
        await tester.pump();
        expect(find.descendant(of: countFinder, matching: find.text('3')), findsOneWidget);
        expect(_currentPopInScale(tester, countFinder), closeTo(0.8, 0.03));

        await tester.pump(const Duration(milliseconds: 220));
        expect(_currentPopInScale(tester, countFinder), greaterThan(1.01));
        expect(tester.getTopLeft(incBtn), incPosBefore);
        expect(tester.getTopLeft(decBtn), decPosBefore);

        await tester.pumpAndSettle();
        expect(_currentPopInScale(tester, countFinder), closeTo(1.0, 1e-4));

        // Tap - twice: 3 -> 2 -> 1 (Solo Trip)
        await tester.tap(decBtn);
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tap(decBtn);
        await tester.pump();
        expect(find.descendant(of: countFinder, matching: find.text('1')), findsOneWidget);
        expect(find.text(' traveller (Solo Trip)'), findsOneWidget);
        await tester.pumpAndSettle();

        // At minimum (1), tapping disabled - does NOT trigger pop-in.
        await tester.tap(decBtn, warnIfMissed: false);
        await tester.pump();
        expect(_currentPopInScale(tester, countFinder), 1.0);
      },
    );
  });

  group('2. Log Expense — Scan Receipt Amount Pop-in', () {
    testWidgets(
      'triggers Number Pop-in ONLY on successful Scan Receipt (not manual keypad entry or scan failure) while keeping currency symbol static',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(800, 960);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        PlanoraImagePicker.debugPickImageOverride = () async => PickedImageData(
              bytes: _kFakeReceiptPng,
              mimeType: 'image/png',
              fileName: 'receipt.png',
            );
        addTearDown(() => PlanoraImagePicker.debugPickImageOverride = null);

        final trip = _buildMyrGroupTrip();
        final phase4Repo = FakePhase4ToolsRepository()
          ..nextScanReceiptOverride = const ReceiptScanResult(
            merchant: 'The Walking Hotpot',
            amountMinor: 4430,
            currency: 'MYR',
            category: 'Food',
            dateYmd: '2027-01-09',
            confidence: 'high',
          );

        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(
              tripRepo: FakeTripRepository(initialTrips: [trip]),
              phase4Repo: phase4Repo,
            ),
            child: MaterialApp(
              home: Scaffold(
                body: LogExpenseModal(trip: trip, currentUid: kTestUid),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final amountFinder =
            find.byKey(const ValueKey('log-expense-amount-number'));
        final currencyFinder =
            find.byKey(const ValueKey('log-expense-currency-symbol'));
        expect(currencyFinder, findsOneWidget);
        expect(_currentPopInScale(tester, amountFinder), 1.0);

        // Manual keypad typing MUST NOT trigger Number Pop-in.
        await tester.tap(find.text('5'));
        await tester.pump();
        expect(find.descendant(of: amountFinder, matching: find.text('5')), findsOneWidget);
        expect(_currentPopInScale(tester, amountFinder), 1.0);

        await tester.tap(find.text('AC'));
        await tester.pump();
        expect(find.descendant(of: amountFinder, matching: find.text('0')), findsOneWidget);
        expect(_currentPopInScale(tester, amountFinder), 1.0);

        // Scan Receipt succeeds (0 -> 44.30) -> triggers Number Pop-in ONLY on amount digits!
        await tester.tap(find.byKey(const ValueKey('log-expense-scan-receipt-btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('planora-photo-source-library')));
        await tester.pump();
        await tester.pump();

        expect(
          find.descendant(of: amountFinder, matching: find.text('44.30')),
          findsOneWidget,
        );
        expect(_currentPopInScale(tester, amountFinder), lessThan(0.95));

        await tester.pump(const Duration(milliseconds: 220));
        expect(_currentPopInScale(tester, amountFinder), greaterThan(1.01));

        await tester.pumpAndSettle();
        expect(_currentPopInScale(tester, amountFinder), closeTo(1.0, 1e-4));

        // Manual editing after Scan Receipt still works without triggering pop-in.
        await tester.tap(find.text('AC'));
        await tester.pump();
        expect(find.descendant(of: amountFinder, matching: find.text('0')), findsOneWidget);
        expect(_currentPopInScale(tester, amountFinder), 1.0);
      },
    );

    testWidgets(
      'failed Scan Receipt does NOT trigger Number Pop-in',
      (WidgetTester tester) async {
        PlanoraImagePicker.debugPickImageOverride = () async => PickedImageData(
              bytes: _kFakeReceiptPng,
              mimeType: 'image/png',
              fileName: 'broken.png',
            );
        addTearDown(() => PlanoraImagePicker.debugPickImageOverride = null);

        final trip = _buildMyrGroupTrip();
        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(
              tripRepo: FakeTripRepository(initialTrips: [trip]),
              phase4Repo: _FailingReceiptRepo(),
            ),
            child: MaterialApp(
              home: Scaffold(
                body: LogExpenseModal(trip: trip, currentUid: kTestUid),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final amountFinder =
            find.byKey(const ValueKey('log-expense-amount-number'));
        await tester.tap(find.byKey(const ValueKey('log-expense-scan-receipt-btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('planora-photo-source-library')));
        await tester.pump();
        await tester.pump();

        expect(find.descendant(of: amountFinder, matching: find.text('0')), findsOneWidget);
        expect(_currentPopInScale(tester, amountFinder), 1.0);
      },
    );
  });

  group('3. Expense — My Spending Pop-in after Save Expense', () {
    testWidgets(
      'triggers Number Pop-in with user actual share after successful Save Expense (Group Split), updates remaining/progress, and never animates on initial load or cancel',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(800, 960);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final trip = _buildMyrGroupTrip();
        final expenseRepo = FakeExpenseRepository();

        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(
              tripRepo: FakeTripRepository(initialTrips: [trip]),
              expenseRepo: expenseRepo,
            ),
            child: MaterialApp(
              home: Scaffold(
                body: ExpenseScreen(initialTripId: trip.id),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final spendingNumFinder =
            find.byKey(const ValueKey('my-spending-amount-number'));
        final currencyFinder =
            find.byKey(const ValueKey('my-spending-currency-symbol'));

        // Initial load: settled at RM 0.00 (no pop-in).
        expect(tester.widget<Text>(currencyFinder).data, 'RM ');
        expect(find.descendant(of: spendingNumFinder, matching: find.text('0.00')), findsOneWidget);
        expect(_currentPopInScale(tester, spendingNumFinder), 1.0);

        // Open Log Expense, enter RM 80.00 (default Equal 2-member split => user share = RM 40.00), tap Save Expense.
        await tester.tap(find.text('Log Expense').first);
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey('expense-note-input')),
          'Penang Char Kway Teow',
        );
        await tester.tap(find.text('8'));
        await tester.pump();
        await tester.tap(find.text('0'));
        await tester.pump();

        final saveBtn = find.byKey(const ValueKey('save-expense-btn'));
        await tester.ensureVisible(saveBtn);
        await tester.pumpAndSettle();
        await tester.tap(saveBtn);

        // Pump through LoadingButton Saved! delay (280ms) so modal pops and triggers pop-in.
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump();

        // My Spending MUST update to user's share ONLY (40.00, NOT 80.00!)
        // and MUST be actively running the Number Pop-in animation!
        expect(
          find.descendant(of: spendingNumFinder, matching: find.text('40.00')),
          findsOneWidget,
        );
        final activeScale = _currentPopInScale(tester, spendingNumFinder);
        expect(activeScale, isNot(1.0));

        await tester.pumpAndSettle();
        expect(_currentPopInScale(tester, spendingNumFinder), closeTo(1.0, 1e-4));
        // Remaining budget & percentage updated accurately (2500 - 40 = 2460, 1.6% used)
        expect(find.text('RM 2,460.00'), findsOneWidget);
        expect(find.text('1.6% used'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('my-spending-budget-progress')),
          findsOneWidget,
        );

        // Opening Log Expense and closing WITHOUT saving does NOT trigger pop-in.
        await tester.tap(find.text('Log Expense').first);
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Close'));
        await tester.pump();
        await tester.pump();
        expect(_currentPopInScale(tester, spendingNumFinder), 1.0);
      },
    );
  });
}
