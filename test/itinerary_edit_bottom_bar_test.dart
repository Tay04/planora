import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planora/core/theme/planora_colors.dart';
import 'package:planora/features/itinerary/presentation/itinerary_edit_screen.dart';
import 'package:planora/features/plan_hub/domain/trip_models.dart';

import 'helpers/test_fakes.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets(
    'Edit Itinerary bottom Move to / Delete bar is flush to screen bottom covering Safe Area with zero scroll bleed-through and last stop stays fully reachable',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      tester.view.padding = const FakeViewPadding(top: 47, bottom: 34);
      addTearDown(tester.view.reset);

      final trip = Trip(
        id: 'trip-edit-bar',
        title: 'Penang Trip',
        destination: const TripDestination(city: 'George Town', country: 'Malaysia'),
        travelDateMode: TravelDateMode.specificDates,
        startDate: DateTime(2027, 1, 9),
        endDate: DateTime(2027, 1, 11),
        tripDuration: 3,
        groupSize: 2,
        budgetType: 'PER_PERSON',
        budgetCurrency: 'MYR',
        userBudgetMinor: 200000,
        createdBy: kTestUid,
        createdWithAI: true,
        memberIds: const [kTestUid],
        members: const {
          kTestUid: TripMember(
            uid: kTestUid,
            name: 'Xin',
            initials: 'XI',
            role: 'owner',
          ),
        },
        ledgerConfig: const TripLedgerConfig(
          baseCurrency: 'MYR',
          settlementCurrency: 'MYR',
          budgetMinor: 200000,
        ),
        totalSpentMinor: 0,
        status: TripStatus.upcoming,
        stopCount: 15,
        updatedAt: DateTime(2026, 12, 20),
      );

      final stops = List<TripStop>.generate(
        15,
        (i) => TripStop(
          id: 'stop-${i + 1}',
          dayIndex: (i ~/ 5) + 1,
          orderRank: (i % 5) + 1,
          title: 'Penang Spot ${i + 1}',
          category: 'Food',
          lat: 5.4141,
          lng: 100.3288,
          startTime: '09:00',
          endTime: '10:00',
          note: '',
          updatedBy: kTestUid,
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: createPlanoraTestOverrides(
            tripRepo: FakeTripRepository(initialTrips: [trip]),
          ),
          child: MaterialApp(
            home: ItineraryEditScreen(trip: trip, initialStops: stops),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Initially no batch bar when nothing is selected.
      final barFinder = find.byKey(
        const ValueKey('edit-mode-bottom-action-bar'),
      );
      expect(barFinder, findsNothing);

      // Select first stop -> opaque bottom action bar appears.
      await tester.tap(find.byKey(const ValueKey('edit-checkbox-stop-1')));
      await tester.pumpAndSettle();

      expect(barFinder, findsOneWidget);
      expect(find.byKey(const ValueKey('edit-mode-move-btn')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('edit-mode-delete-btn')),
        findsOneWidget,
      );

      // Verify opaque background color covers the entire bar including Safe Area.
      final barContainer = tester.widget<Container>(barFinder);
      final decoration = barContainer.decoration! as BoxDecoration;
      expect(decoration.color, PlanoraColors.surface);
      expect(decoration.color!.a, 1.0);

      final barRect = tester.getRect(barFinder);
      final scrollFinder = find.byKey(
        const ValueKey('edit-itinerary-scroll-view'),
      );
      final scrollRect = tester.getRect(scrollFinder);

      // Bar reaches physical bottom edge (844.0) with ZERO gap beneath it!
      expect(barRect.bottom, closeTo(844.0, 0.5));
      // Scroll viewport terminates cleanly at or above the top of the bottom bar (ZERO bleed-through)!
      expect(scrollRect.bottom, lessThanOrEqualTo(barRect.top + 0.5));
      // Buttons sit safely above the 34px bottom Safe Area home indicator.
      final moveBtnRect = tester.getRect(
        find.byKey(const ValueKey('edit-mode-move-btn')),
      );
      expect(moveBtnRect.bottom, lessThanOrEqualTo(844.0 - 34.0));

      // Scroll all the way to the bottom -> bar stays fixed and last item is fully visible above it.
      await tester.drag(scrollFinder, const Offset(0, -1800));
      await tester.pumpAndSettle();

      expect(tester.getRect(barFinder).top, closeTo(barRect.top, 0.5));
      expect(tester.getRect(barFinder).bottom, closeTo(844.0, 0.5));

      final lastStopFinder = find.byKey(const ValueKey('edit-row-stop-15'));
      expect(lastStopFinder, findsOneWidget);
      final lastStopRect = tester.getRect(lastStopFinder);
      expect(lastStopRect.bottom, lessThanOrEqualTo(barRect.top + 0.5));

      // Scroll back up -> bar still fixed with zero gap.
      await tester.drag(scrollFinder, const Offset(0, 600));
      await tester.pumpAndSettle();
      expect(tester.getRect(barFinder).top, closeTo(barRect.top, 0.5));
      expect(tester.getRect(barFinder).bottom, closeTo(844.0, 0.5));
      expect(tester.takeException(), isNull);
    },
  );
}
