import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planora/core/widgets/error_shake.dart';
import 'package:planora/app/app_providers.dart';
import 'package:planora/features/ask_ai/data/phase4_tools_repository.dart';
import 'package:planora/features/ask_ai/presentation/widgets/phase4_ai_modals.dart';
import 'package:planora/features/expense_tracker/presentation/widgets/log_expense_modal.dart';
import 'package:planora/features/itinerary/presentation/widgets/itinerary_sheets.dart';
import 'package:planora/features/plan_hub/domain/trip_models.dart';
import 'package:planora/features/plan_hub/presentation/new_trip_screen.dart';
import 'package:planora/features/plan_hub/presentation/widgets/edit_trip_budget_dialog.dart';
import 'package:planora/features/plan_hub/presentation/widgets/edit_trip_title_dialog.dart';
import 'package:planora/features/profile/presentation/edit_profile_screen.dart';

import 'helpers/test_fakes.dart';

class _ConfigurableParseLinkRepo extends FakePhase4ToolsRepository {
  Object? nextParseError;
  int parseCalls = 0;

  @override
  Future<ParseLinkResult> parseLink({
    String? url,
    String? rawText,
    String? destinationCity,
    String? destinationCountry,
    double? destinationLat,
    double? destinationLng,
    int maxDays = 5,
  }) async {
    parseCalls++;
    final err = nextParseError;
    if (err != null) throw err;
    return super.parseLink(
      url: url,
      rawText: rawText,
      destinationCity: destinationCity,
      destinationCountry: destinationCountry,
      destinationLat: destinationLat,
      destinationLng: destinationLng,
      maxDays: maxDays,
    );
  }
}

double _shakeDx(WidgetTester tester, Key shakeKey) {
  final transformFinder = find.descendant(
    of: find.byKey(shakeKey),
    matching: find.byType(Transform),
  );
  final transform = tester.widget<Transform>(transformFinder.first);
  return transform.transform.storage[12];
}

int _shakeTrigger(WidgetTester tester, Key shakeKey) {
  return tester.widget<ErrorShake>(find.byKey(shakeKey)).trigger;
}

Trip _buildValidationTrip() {
  return Trip(
    id: 'trip-shake-test',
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
        name: 'Tay Zhao Xin',
        initials: 'TZ',
        role: 'editor',
      ),
    },
    ledgerConfig: const TripLedgerConfig(
      baseCurrency: 'MYR',
      settlementCurrency: 'MYR',
      budgetMinor: 500000,
    ),
    totalSpentMinor: 0,
    status: TripStatus.active,
    stopCount: 1,
    updatedAt: DateTime(2026, 12, 20),
  );
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('Global Error State Shake — Validated Inputs', () {
    testWidgets(
      'Parse Travel Link: shakes URL on blank/invalid URL, shakes Error Container on AI extraction failure, and does NOT shake on network/server error',
      (WidgetTester tester) async {
        final parseRepo = _ConfigurableParseLinkRepo();

        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(phase4Repo: parseRepo),
            child: MaterialApp(
              home: Scaffold(
                body: Builder(
                  builder: (ctx) => ElevatedButton(
                    onPressed: () => showParseLinkDialog(ctx),
                    child: const Text('Open Parse'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open Parse'));
        await tester.pumpAndSettle();

        const urlShakeKey = ValueKey('parse-link-url-shake');
        const errShakeKey = ValueKey('parse-link-error-shake');

        // 1. Blank URL + Extract -> shakes URL input, never calls backend.
        await tester.tap(find.byKey(const ValueKey('parse-link-extract-btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 45));
        expect(_shakeTrigger(tester, urlShakeKey), 1);
        expect(_shakeDx(tester, urlShakeKey).abs(), greaterThan(0.5));
        expect(parseRepo.parseCalls, 0);
        await tester.pumpAndSettle();

        // 2. Invalid URL (missing 'h': ttp://...) -> shakes URL input, does NOT call backend.
        await tester.enterText(
          find.byKey(const ValueKey('parse-link-url-input')),
          'ttp://xhslink.com/o/59utKMbWKFy',
        );
        await tester.pump();
        // Typing itself must NEVER trigger a shake.
        expect(_shakeTrigger(tester, urlShakeKey), 1);

        await tester.tap(find.byKey(const ValueKey('parse-link-extract-btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 45));
        expect(_shakeTrigger(tester, urlShakeKey), 2);
        expect(_shakeDx(tester, urlShakeKey).abs(), greaterThan(0.5));
        expect(find.textContaining('http:// or https://'), findsOneWidget);
        expect(parseRepo.parseCalls, 0);
        await tester.pumpAndSettle();

        // 3. Valid URL + AI extraction failure -> shakes Error Container (NOT URL input), keeps Retry.
        parseRepo.nextParseError = Exception(
          'Could not extract readable itinerary text from this link.',
        );
        await tester.enterText(
          find.byKey(const ValueKey('parse-link-url-input')),
          'https://xhslink.com/o/59utKMbWKFy',
        );
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('parse-link-extract-btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 45));
        expect(parseRepo.parseCalls, 1);
        expect(_shakeTrigger(tester, urlShakeKey), 2); // unchanged
        expect(_shakeTrigger(tester, errShakeKey), 1); // error card shook!
        expect(_shakeDx(tester, errShakeKey).abs(), greaterThan(0.5));
        expect(find.text('Retry'), findsOneWidget);
        await tester.pumpAndSettle();

        // 4. Valid URL + Network/Server error -> shows error WITHOUT shaking URL or Error Container.
        parseRepo.nextParseError = Exception('SocketException: Network unavailable');
        await tester.tap(find.text('Retry'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 45));
        expect(parseRepo.parseCalls, 2);
        expect(_shakeTrigger(tester, urlShakeKey), 2);
        expect(_shakeTrigger(tester, errShakeKey), 1); // unchanged on network error
        expect(_shakeDx(tester, errShakeKey), 0.0);
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'Edit Profile: empty Display Name on Save shakes Display Name input, shows red error, and auto-clears on valid input',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(),
            child: const MaterialApp(home: EditProfileScreen()),
          ),
        );
        await tester.pumpAndSettle();

        const nameShakeKey = ValueKey('edit-profile-name-shake');
        final nameInput = find.byKey(const ValueKey('edit-profile-name-input'));

        // Clear Display Name -> Save is enabled because value changed from baseline.
        await tester.enterText(nameInput, '   ');
        await tester.pump();
        expect(_shakeTrigger(tester, nameShakeKey), 0);

        // Tap Save -> shakes Display Name input & shows exact error.
        await tester.tap(find.byKey(const ValueKey('edit-profile-save-btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 45));
        expect(_shakeTrigger(tester, nameShakeKey), 1);
        expect(_shakeDx(tester, nameShakeKey).abs(), greaterThan(0.5));
        expect(find.text('Display name cannot be empty.'), findsOneWidget);
        await tester.pumpAndSettle();

        // Typing a valid name automatically clears error state without shaking.
        await tester.enterText(nameInput, 'Maya Lin Updated');
        await tester.pump();
        expect(_shakeTrigger(tester, nameShakeKey), 1);
        expect(find.text('Display name cannot be empty.'), findsNothing);
      },
    );

    testWidgets(
      'Edit Trip Budget & Edit Trip Title dialogs shake their input ONLY on validation failure',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(800, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final trip = _buildValidationTrip();

        // 1. Edit Trip Budget (warm up authStateProvider so the sheet sees the signed-in UID).
        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(
              tripRepo: FakeTripRepository(initialTrips: [trip]),
            ),
            child: MaterialApp(
              home: Consumer(
                builder: (context, ref, _) {
                  final uid = ref.watch(authStateProvider).value?.uid;
                  return Scaffold(
                    body: uid == null
                        ? const SizedBox.shrink()
                        : EditTripBudgetDialog(
                            trip: trip,
                            currentSpentMinor: 0,
                            entryMode: EditBudgetEntryMode.myBudget,
                          ),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        const budgetShakeKey = ValueKey('edit-trip-budget-shake');
        await tester.enterText(
          find.byKey(const ValueKey('edit-trip-budget-input')),
          '',
        );
        await tester.pump();
        expect(_shakeTrigger(tester, budgetShakeKey), 0);

        await tester.ensureVisible(
          find.byKey(const ValueKey('edit-trip-budget-save')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('edit-trip-budget-save')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 45));
        expect(_shakeTrigger(tester, budgetShakeKey), 1);
        expect(_shakeDx(tester, budgetShakeKey).abs(), greaterThan(0.5));
        expect(find.text('Please enter a budget amount.'), findsOneWidget);
        await tester.pumpAndSettle();

        // 2. Edit Trip Title dialog
        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(
              tripRepo: FakeTripRepository(initialTrips: [trip]),
            ),
            child: MaterialApp(
              home: Scaffold(
                body: Builder(
                  builder: (ctx) => ElevatedButton(
                    onPressed: () => showEditTripTitleDialog(ctx, trip),
                    child: const Text('Rename'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Rename'));
        await tester.pumpAndSettle();

        const titleShakeKey = ValueKey('edit-trip-title-shake');
        await tester.enterText(
          find.byKey(const ValueKey('edit-trip-title-input')),
          'A',
        );
        await tester.pump();
        expect(_shakeTrigger(tester, titleShakeKey), 0);

        await tester.tap(find.text('Save'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 45));
        expect(_shakeTrigger(tester, titleShakeKey), 1);
        expect(_shakeDx(tester, titleShakeKey).abs(), greaterThan(0.5));
        expect(find.text('Please enter at least 2 characters.'), findsOneWidget);
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'Log Expense shakes Expense Amount on Save with RM 0 and shakes Manual Split input on invalid Done while keeping Confirm disabled',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(800, 960);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final trip = _buildValidationTrip();
        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(
              tripRepo: FakeTripRepository(initialTrips: [trip]),
            ),
            child: MaterialApp(
              home: Scaffold(
                body: LogExpenseModal(trip: trip, currentUid: kTestUid),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        const amountShakeKey = ValueKey('log-expense-amount-shake');
        expect(_shakeTrigger(tester, amountShakeKey), 0);

        // Save Expense with RM 0 -> shakes Expense Amount card once.
        await tester.tap(find.byKey(const ValueKey('save-expense-btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 45));
        expect(_shakeTrigger(tester, amountShakeKey), 1);
        expect(_shakeDx(tester, amountShakeKey).abs(), greaterThan(0.5));
        await tester.pumpAndSettle();

        // Enter RM 30, open Participants -> Manual -> enter mismatched 10 + Done -> shakes manual share box.
        await tester.tap(find.text('3'));
        await tester.pump();
        await tester.tap(find.text('0'));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('open-participants-btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Manual'));
        await tester.pumpAndSettle();

        const shareShakeKey = ValueKey('manual-share-shake-$kTestUid');
        await tester.enterText(
          find.byKey(const ValueKey('manual-share-$kTestUid')),
          '10',
        );
        await tester.pump();
        expect(_shakeTrigger(tester, shareShakeKey), 0); // typing never shakes

        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 45));
        expect(_shakeTrigger(tester, shareShakeKey), 1);
        expect(_shakeDx(tester, shareShakeKey).abs(), greaterThan(0.5));
        // Confirm button stays disabled when invalid!
        final confirmBtn = tester.widget<InkWell>(
          find.byKey(const ValueKey('confirm-participants-btn')),
        );
        expect(confirmBtn.onTap, isNull);
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'Excluded fields (Edit Activity Notes/Time & New Trip Destination Search) do NOT use ErrorShake',
      (WidgetTester tester) async {
        final trip = _buildValidationTrip();
        const stop = TripStop(
          id: 'stop-1',
          dayIndex: 1,
          orderRank: 1000,
          title: 'Georgetown Wine',
          category: 'Food',
          startTime: '19:00',
          endTime: '20:00',
          note: '',
          updatedBy: kTestUid,
          lat: 5.42,
          lng: 100.33,
        );

        // 1. Edit Activity Sheet (Notes, Time Picker, Clear Time) -> zero ErrorShake
        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(
              tripRepo: FakeTripRepository(initialTrips: [trip]),
            ),
            child: MaterialApp(
              home: Scaffold(
                body: Builder(
                  builder: (ctx) => ElevatedButton(
                    onPressed: () => showEditActivitySheet(
                      ctx,
                      trip: trip,
                      stop: stop,
                    ),
                    child: const Text('Edit Stop'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Edit Stop'));
        await tester.pumpAndSettle();
        expect(find.byType(ErrorShake), findsNothing);

        // 2. New Trip Destination Search -> zero ErrorShake
        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(),
            child: const MaterialApp(home: NewTripScreen()),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(ErrorShake), findsNothing);
      },
    );
  });
}
