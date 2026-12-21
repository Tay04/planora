import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planora/features/itinerary/presentation/itinerary_edit_screen.dart';
import 'package:planora/features/plan_hub/domain/trip_models.dart';

import 'helpers/test_fakes.dart';

Trip _buildTestTrip({String roleForCurrentUser = 'owner'}) {
  final isOwner = roleForCurrentUser == 'owner';
  final ownerUid = isOwner ? kTestUid : kTestPartnerUid;
  return Trip(
    id: 'trip-reorder-test',
    title: 'Singapore Quick Reorder',
    status: TripStatus.upcoming,
    destination: const TripDestination(
      city: 'Singapore',
      country: 'Singapore',
      lat: 1.3521,
      lng: 103.8198,
    ),
    startDate: DateTime(2026, 12, 20),
    endDate: DateTime(2026, 12, 21),
    tripDuration: 2,
    stopCount: 3,
    createdWithAI: true,
    createdBy: ownerUid,
    memberIds: isOwner ? const [kTestUid] : const [kTestPartnerUid, kTestUid],
    members: {
      ownerUid: TripMember(
        uid: ownerUid,
        name: isOwner ? 'Maya Lin' : 'Alex Tan',
        initials: isOwner ? 'ML' : 'AT',
        role: 'owner',
      ),
      if (!isOwner)
        kTestUid: TripMember(
          uid: kTestUid,
          name: 'Maya Lin',
          initials: 'ML',
          role: roleForCurrentUser,
        ),
    },
    ledgerConfig: const TripLedgerConfig(
      baseCurrency: 'SGD',
      settlementCurrency: 'MYR',
      budgetMinor: 200000,
    ),
    totalSpentMinor: 0,
    updatedAt: DateTime(2026, 12, 10),
  );
}

List<TripStop> _buildRichStops({int count = 3, int dayIndex = 1}) {
  return List.generate(count, (i) {
    final n = i + 1;
    return TripStop(
      id: 'stop-$dayIndex-$n',
      dayIndex: dayIndex,
      orderRank: n * 1000.0,
      title: 'Activity $n',
      category: i.isEven ? 'Sightseeing' : 'Food',
      startTime: '${(8 + i).toString().padLeft(2, '0')}:00',
      endTime: '${(9 + i).toString().padLeft(2, '0')}:30',
      note: 'Detailed note for Activity $n',
      address: '$n Marina Bay, Singapore',
      lat: 1.2800 + (i * 0.005),
      lng: 103.8500 + (i * 0.005),
      pricing: PlacePricing(
        type: 'FIXED',
        minAmount: 25.0 + i,
        maxAmount: 25.0 + i,
        currency: 'SGD',
        unit: 'adult',
        description: 'SGD ${25 + i} / adult',
        sourceName: 'Official Site',
        sourceUrl: 'https://example.com/place-$n',
        checkedAt: '2026-12-10T00:00:00Z',
        verificationStatus: 'VERIFIED',
      ),
      updatedBy: kTestUid,
    );
  });
}

Future<FakeTripRepository> _seedTripRepo(
  Trip trip,
  List<TripStop> stops,
) async {
  final repo = FakeTripRepository(initialTrips: [trip]);
  await repo.batchCommitItineraryEdits(
    tripId: trip.id,
    updatedStops: stops,
    deletedStopIds: const [],
  );
  return repo;
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('ItineraryEditScreen Immediate Drag & Drop (To-do Reorder)', () {
    testWidgets(
      'drag handle starts reorder immediately (0ms delay), renumbers live, saves only on Save, preserves all stop fields, and writes detailed Version History',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final trip = _buildTestTrip();
        final stops = _buildRichStops(count: 3, dayIndex: 1);
        final tripRepo = await _seedTripRepo(trip, stops);

        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(tripRepo: tripRepo),
            child: MaterialApp(
              home: ItineraryEditScreen(trip: trip, initialStops: stops),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Verify initial numbering & >= 44x44px hit target on the drag handle.
        expect(find.text('1. Activity 1'), findsOneWidget);
        expect(find.text('2. Activity 2'), findsOneWidget);
        expect(find.text('3. Activity 3'), findsOneWidget);

        final handle1 = find.byKey(const ValueKey('edit-drag-handle-stop-1-1'));
        final handleSize = tester.getSize(handle1);
        expect(handleSize.width, greaterThanOrEqualTo(44.0));
        expect(handleSize.height, greaterThanOrEqualTo(44.0));

        // 2. Immediate drag (0ms hold — NO long-press wait!) from handle 1 past item 3.
        final startPos = tester.getCenter(handle1);
        final row3Rect = tester.getRect(
          find.byKey(const ValueKey('edit-row-stop-1-3')),
        );
        final dragGesture = await tester.startGesture(startPos);
        await tester.pump();
        final totalDy = (row3Rect.bottom + 24) - startPos.dy;
        for (int step = 1; step <= 6; step++) {
          await dragGesture.moveTo(
            Offset(startPos.dx, startPos.dy + (totalDy * step / 6)),
          );
          await tester.pump(const Duration(milliseconds: 30));
        }
        await dragGesture.up();
        await tester.pumpAndSettle();

        // 3. Numbering updated immediately: Activity 2 -> #1, Activity 3 -> #2, Activity 1 -> #3.
        expect(find.text('1. Activity 2'), findsOneWidget);
        expect(find.text('2. Activity 3'), findsOneWidget);
        expect(find.text('3. Activity 1'), findsOneWidget);

        // 4. Repository MUST remain unchanged until Save is tapped!
        final beforeSaveStops = await tripRepo.watchStops(trip.id).first;
        expect(
          beforeSaveStops.map((s) => s.id).toList(),
          equals(['stop-1-1', 'stop-1-2', 'stop-1-3']),
        );

        // 5. Tap Save -> persists order, preserves all metadata/pricing, logs Version History.
        await tester.tap(find.byKey(const ValueKey('edit-mode-save-btn')));
        await tester.pumpAndSettle();

        final savedStops = await tripRepo.watchStops(trip.id).first;
        expect(
          savedStops.map((s) => s.id).toList(),
          equals(['stop-1-2', 'stop-1-3', 'stop-1-1']),
        );
        final movedStop = savedStops.firstWhere((s) => s.id == 'stop-1-1');
        expect(movedStop.startTime, '08:00');
        expect(movedStop.endTime, '09:30');
        expect(movedStop.address, '1 Marina Bay, Singapore');
        expect(movedStop.lat, closeTo(1.2800, 0.0001));
        expect(movedStop.lng, closeTo(103.8500, 0.0001));
        expect(movedStop.note, 'Detailed note for Activity 1');
        expect(movedStop.pricing?.description, 'SGD 25 / adult');

        final versions = await tripRepo.watchVersions(trip.id).first;
        expect(versions, isNotEmpty);
        expect(
          versions.first.summary,
          contains('Moved Activity 1 from position 1 to 3'),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'checkbox toggles selection without dragging, scrolling the list body never triggers reorder, and tapping handle without moving leaves order clean',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final trip = _buildTestTrip();
        final stops = _buildRichStops(count: 10, dayIndex: 1);
        final tripRepo = await _seedTripRepo(trip, stops);

        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(tripRepo: tripRepo),
            child: MaterialApp(
              home: ItineraryEditScreen(trip: trip, initialStops: stops),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Tapping Checkbox selects only — never reorders.
        await tester.tap(find.byKey(const ValueKey('edit-checkbox-stop-1-1')));
        await tester.pumpAndSettle();
        expect(find.text('1 selected'), findsOneWidget);
        expect(find.text('1. Activity 1'), findsOneWidget);

        // Uncheck so bottom bar collapses cleanly.
        await tester.tap(find.byKey(const ValueKey('edit-checkbox-stop-1-1')));
        await tester.pumpAndSettle();
        expect(find.text('Edit Itinerary'), findsOneWidget);

        // 2. Vertical drag on card body (outside drag handle) scrolls the CustomScrollView, NOT reorder.
        final scrollView =
            find.byKey(const ValueKey('edit-itinerary-scroll-view'));
        final scrollableBefore = tester.state<ScrollableState>(
          find.descendant(
            of: scrollView,
            matching: find.byType(Scrollable),
          ),
        );
        expect(scrollableBefore.position.pixels, closeTo(0.0, 0.1));

        await tester.drag(find.text('2. Activity 2'), const Offset(0, -180));
        await tester.pumpAndSettle();
        expect(scrollableBefore.position.pixels, greaterThan(60.0));

        // Scroll back to top and confirm Activity 1, 2, 3 order is untouched.
        scrollableBefore.position.jumpTo(0);
        await tester.pumpAndSettle();
        expect(find.text('1. Activity 1'), findsOneWidget);
        expect(find.text('2. Activity 2'), findsOneWidget);

        // 3. Quick tap-and-release on drag handle without dragging leaves everything clean.
        final handle1 = find.byKey(const ValueKey('edit-drag-handle-stop-1-1'));
        await tester.tap(handle1);
        await tester.pumpAndSettle();
        expect(find.text('1. Activity 1'), findsOneWidget);
        expect(find.text('2. Activity 2'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'enforces Viewer read-only permissions (disables drag handles & Save) and works cleanly under Reduce Motion',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        // 1. Viewer cannot drag or save.
        final viewerTrip = _buildTestTrip(roleForCurrentUser: 'viewer');
        final stops = _buildRichStops(count: 3, dayIndex: 1);
        final viewerRepo = await _seedTripRepo(viewerTrip, stops);

        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(tripRepo: viewerRepo),
            child: MaterialApp(
              home: ItineraryEditScreen(trip: viewerTrip, initialStops: stops),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final viewerHandle = find.byKey(
          const ValueKey('edit-drag-handle-stop-1-1'),
        );
        final listenerWidget =
            tester.widget<ReorderableDragStartListener>(viewerHandle);
        expect(listenerWidget.enabled, isFalse);

        final startPos = tester.getCenter(viewerHandle);
        final row3Center = tester.getCenter(
          find.byKey(const ValueKey('edit-row-stop-1-3')),
        );
        final dragGesture = await tester.startGesture(startPos);
        await dragGesture.moveTo(Offset(startPos.dx, row3Center.dy + 40));
        await tester.pump(const Duration(milliseconds: 220));
        await dragGesture.up();
        await tester.pumpAndSettle();

        // Order MUST remain unchanged for Viewer.
        expect(find.text('1. Activity 1'), findsOneWidget);
        expect(find.text('2. Activity 2'), findsOneWidget);
        expect(find.text('3. Activity 3'), findsOneWidget);

        // 2. Owner with Reduce Motion (disableAnimations: true) can still reorder immediately.
        final ownerTrip = _buildTestTrip(roleForCurrentUser: 'owner');
        final ownerRepo = await _seedTripRepo(ownerTrip, stops);

        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(tripRepo: ownerRepo),
            child: MaterialApp(
              home: MediaQuery(
                data: const MediaQueryData(disableAnimations: true),
                child: ItineraryEditScreen(trip: ownerTrip, initialStops: stops),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final ownerHandle = find.byKey(
          const ValueKey('edit-drag-handle-stop-1-1'),
        );
        final p1 = tester.getCenter(ownerHandle);
        final row3Rect2 = tester.getRect(
          find.byKey(const ValueKey('edit-row-stop-1-3')),
        );
        final g2 = await tester.startGesture(p1);
        await tester.pump();
        final totalDy2 = (row3Rect2.bottom + 24) - p1.dy;
        for (int step = 1; step <= 6; step++) {
          await g2.moveTo(
            Offset(p1.dx, p1.dy + (totalDy2 * step / 6)),
          );
          await tester.pump(const Duration(milliseconds: 25));
        }
        await g2.up();
        await tester.pumpAndSettle();

        expect(find.text('1. Activity 2'), findsOneWidget);
        expect(find.text('3. Activity 1'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
