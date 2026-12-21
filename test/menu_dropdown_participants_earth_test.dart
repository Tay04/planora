import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planora/core/theme/planora_assets.dart';
import 'package:planora/core/theme/planora_page_transitions.dart';
import 'package:planora/core/widgets/planora_menu_dropdown.dart';
import 'package:planora/features/expense_tracker/presentation/participants_screen.dart';
import 'package:planora/features/expense_tracker/presentation/widgets/log_expense_modal.dart';
import 'package:planora/features/plan_hub/domain/trip_models.dart';
import 'package:planora/main.dart';

import 'helpers/test_fakes.dart';

Trip _buildTrip({
  required String id,
  required String title,
  required String city,
  required String country,
  required DateTime start,
  required DateTime end,
}) {
  return Trip(
    id: id,
    title: title,
    destination: TripDestination(city: city, country: country),
    travelDateMode: TravelDateMode.specificDates,
    startDate: start,
    endDate: end,
    tripDuration: end.difference(start).inDays + 1,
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
        name: 'Xin',
        initials: 'XI',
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
    status: TripStatus.upcoming,
    stopCount: 2,
    updatedAt: DateTime(2026, 12, 1),
  );
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('1. Menu Dropdown Transition (Transitions.dev tokens)', () {
    test('exposes canonical Transitions.dev Menu Dropdown motion tokens', () {
      expect(
        PlanoraMenuDropdown.openDuration,
        const Duration(milliseconds: 250),
      );
      expect(
        PlanoraMenuDropdown.closeDuration,
        const Duration(milliseconds: 150),
      );
      expect(
        PlanoraMenuDropdown.motionCurve,
        const Cubic(0.22, 1.0, 0.36, 1.0),
      );
      expect(PlanoraMenuDropdown.openStartScale, 0.97);
      expect(PlanoraMenuDropdown.closeEndScale, 0.99);
    });

    testWidgets(
      'Profile Travel Stories Recap Year dropdown animates open/close & updates metrics, and COUNTRIES uses assets/icons/features/ic_earth.png',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final trip2026 = _buildTrip(
          id: 'trip-2026',
          title: 'Penang Trip',
          city: 'George Town',
          country: 'Malaysia',
          start: DateTime(2026, 6, 1),
          end: DateTime(2026, 6, 3),
        );
        final trip2027 = _buildTrip(
          id: 'trip-2027',
          title: 'Tokyo Trip',
          city: 'Tokyo',
          country: 'Japan',
          start: DateTime(2027, 1, 10),
          end: DateTime(2027, 1, 14),
        );
        final tripRepo = FakeTripRepository(
          initialTrips: [trip2026, trip2027],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(tripRepo: tripRepo),
            child: const PlanoraApp(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('PROFILE'));
        await tester.pumpAndSettle();

        // 3. Verify Earth Icon replacement on COUNTRIES matches Cities & Stories sizing.
        final countriesCard = find.byKey(
          const ValueKey('travel-stories-countries'),
        );
        final citiesCard = find.byKey(const ValueKey('travel-stories-cities'));
        final storiesCard = find.byKey(const ValueKey('travel-stories-count'));

        expect(
          find.descendant(
            of: countriesCard,
            matching: find.byIcon(LucideIcons.globe),
          ),
          findsNothing,
        );

        final earthImage = tester.widget<Image>(
          find.descendant(of: countriesCard, matching: find.byType(Image)),
        );
        final citiesImage = tester.widget<Image>(
          find.descendant(of: citiesCard, matching: find.byType(Image)),
        );
        final storiesImage = tester.widget<Image>(
          find.descendant(of: storiesCard, matching: find.byType(Image)),
        );

        expect(
          (earthImage.image as AssetImage).assetName,
          PlanoraAssets.icEarth,
        );
        expect(earthImage.width, citiesImage.width);
        expect(earthImage.height, citiesImage.height);
        expect(earthImage.width, storiesImage.width);
        expect(earthImage.fit, BoxFit.contain);

        // 1a. Verify Recap Year uses PlanoraMenuDropdown with animated overlay.
        final yearTrigger = find.byKey(
          const ValueKey('travel-stories-year-dropdown'),
        );
        expect(yearTrigger, findsOneWidget);
        expect(
          tester.widget<PlanoraMenuDropdown<int>>(yearTrigger),
          isA<PlanoraMenuDropdown<int>>(),
        );

        await tester.tap(yearTrigger);
        // Mid-animation check (120ms into 250ms open duration).
        await tester.pump(const Duration(milliseconds: 120));
        expect(
          find.byKey(const ValueKey('travel-stories-year-menu')),
          findsOneWidget,
        );
        await tester.pumpAndSettle();

        // Select 2027 RECAP -> menu animates closed and updates active year.
        await tester.tap(find.byKey(const ValueKey('travel-stories-year-2027')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('travel-stories-year-menu')),
          findsNothing,
        );
        expect(find.text('2027 RECAP'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Plan Settings Manage Members Editor/Viewer uses PlanoraMenuDropdown and saves permission changes cleanly',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final trip = _buildTrip(
          id: 'trip-gt-2027',
          title: 'George Town',
          city: 'George Town',
          country: 'Malaysia',
          start: DateTime(2027, 1, 9),
          end: DateTime(2027, 1, 12),
        );
        final tripRepo = FakeTripRepository(initialTrips: [trip]);

        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(tripRepo: tripRepo),
            child: const PlanoraApp(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('George Town').first);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('trip-detail-settings-btn')));
        await tester.pumpAndSettle();

        final roleTrigger = find.byKey(
          const ValueKey('member-role-dropdown-$kTestPartnerUid'),
        );
        await tester.ensureVisible(roleTrigger);
        await tester.pumpAndSettle();
        expect(
          tester.widget<PlanoraMenuDropdown<String>>(roleTrigger),
          isA<PlanoraMenuDropdown<String>>(),
        );

        await tester.tap(roleTrigger);
        await tester.pump(const Duration(milliseconds: 100));
        expect(
          find.byKey(const ValueKey('member-role-menu-$kTestPartnerUid')),
          findsOneWidget,
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Viewer').last);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('member-role-menu-$kTestPartnerUid')),
          findsNothing,
        );

        await tester.tap(find.byKey(const ValueKey('plan-settings-save-btn')));
        await tester.pumpAndSettle();

        final savedTrip = await tripRepo.watchTrip('trip-gt-2027').first;
        expect(savedTrip?.roleFor(kTestPartnerUid), 'viewer');
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('2. Independent Participants Screen with iOS Parallax Transition', () {
    testWidgets(
      'pushes standalone ParticipantsScreen (only Back + Participants header), discards edits on Back, commits on Confirm, and preserves Log Expense inputs',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final trip = _buildTrip(
          id: 'trip-exp-2027',
          title: 'George Town',
          city: 'George Town',
          country: 'Malaysia',
          start: DateTime(2027, 1, 9),
          end: DateTime(2027, 1, 12),
        );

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

        // Enter RM 40 and a note in Log Expense before opening Participants.
        await tester.tap(find.text('4'));
        await tester.pump();
        await tester.tap(find.text('0'));
        await tester.pump();
        await tester.enterText(find.byType(TextField).first, 'Char Koay Teow');
        await tester.pump();

        expect(find.text('Paid by Me · 2 split'), findsOneWidget);

        // Tap Paid by Me -> opens standalone ParticipantsScreen via PlanoraParallaxPageRoute.
        final openBtn = find.byKey(const ValueKey('open-participants-btn'));
        await tester.ensureVisible(openBtn);
        await tester.pumpAndSettle();
        await tester.tap(openBtn);
        // Frame 0 mounts route; +120ms advances 300ms PlanoraParallaxTransition mid-flight!
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
        expect(find.byType(PlanoraParallaxTransition), findsWidgets);
        await tester.pumpAndSettle();

        // Verify standalone ParticipantsScreen header: ONLY Back + Participants title.
        expect(find.byType(ParticipantsScreen), findsOneWidget);
        expect(
          find.byKey(const ValueKey('participants-back-btn')),
          findsOneWidget,
        );
        expect(find.text('Participants'), findsOneWidget);
        expect(find.text('Log Expense'), findsNothing);
        expect(find.text('Expenses'), findsNothing);
        expect(find.byIcon(LucideIcons.x), findsNothing);
        expect(
          find.byKey(const ValueKey('participants-total-summary-bar')),
          findsOneWidget,
        );

        // Make unconfirmed edits (switch to Personal & change state), then tap Back.
        await tester.tap(find.text('Personal'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Private expense'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('participants-back-btn')));
        await tester.pumpAndSettle();

        // Back discarded unconfirmed edits AND preserved amount + note!
        expect(find.byType(ParticipantsScreen), findsNothing);
        expect(find.text('Log Expense'), findsOneWidget);
        expect(find.text('Paid by Me · 2 split'), findsOneWidget);
        expect(find.text('Char Koay Teow'), findsOneWidget);
        expect(find.text('40'), findsOneWidget);

        // Re-open Participants, switch Payer to Tay Zhao Xin and tap Confirm.
        await tester.tap(find.byKey(const ValueKey('open-participants-btn')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('participant-payer-$kTestPartnerUid')),
        );
        await tester.pump();
        await tester.tap(
          find.byKey(const ValueKey('confirm-participants-btn')),
        );
        await tester.pumpAndSettle();

        // Confirmed change committed back to Log Expense while preserving all fields!
        expect(find.byType(ParticipantsScreen), findsNothing);
        expect(find.text('Paid by Tay · 2 split'), findsOneWidget);
        expect(find.text('Char Koay Teow'), findsOneWidget);
        expect(find.text('40'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
