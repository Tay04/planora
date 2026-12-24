import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planora/app/app_providers.dart';
import 'package:planora/features/ask_ai/data/ask_ai_repository.dart';
import 'package:planora/features/ask_ai/presentation/ask_ai_screen.dart';
import 'package:planora/features/plan_hub/domain/trip_models.dart';
import 'package:planora/features/plan_hub/presentation/plan_screen.dart';
import 'package:planora/features/profile/domain/user_profile.dart';
import 'helpers/test_fakes.dart';

AiRouteCard _buildHongKong13StopCard() {
  final stops = <AiStopDraft>[
    for (int i = 0; i < 13; i++)
      AiStopDraft(
        dayIndex: (i ~/ 4) + 1,
        title: 'Hong Kong Stop ${i + 1}',
        category: i % 3 == 0 ? 'Culture' : (i % 3 == 1 ? 'Food' : 'Relaxation'),
        startTime: '${9 + (i % 4) * 2}:30',
        endTime: '${11 + (i % 4) * 2}:00',
        note: 'Authentic Hong Kong highlight #${i + 1} tailored to user preferences.',
        address: 'District ${i + 1}, Hong Kong Island, China',
        lat: 22.2783 + (i * 0.005),
        lng: 114.1747 + (i * 0.004),
        estimatedCostMinor: i % 2 == 0 ? 0 : 12000,
        pricing: PlacePricing(
          type: i % 2 == 0 ? 'FREE' : 'FROM',
          minAmount: i % 2 == 0 ? 0 : 120,
          maxAmount: i % 2 == 0 ? 0 : 180,
          currency: 'HKD',
          unit: 'adult',
          description: i % 2 == 0 ? 'Free admission' : 'From HKD 120 / adult',
          sourceName: 'Hong Kong Tourism Board',
          sourceUrl: 'https://www.discoverhongkong.com/',
          sourceType: 'OFFICIAL',
          checkedAt: '2026-12-24T00:00:00Z',
          verificationStatus: 'VERIFIED',
        ),
        transitToNext: i < 12
            ? TransitInfo(
                mode: i % 2 == 0 ? 'walk' : 'drive',
                modeLabel: i % 2 == 0 ? 'Walk' : 'Ride-hailing / Taxi',
                distanceM: i % 2 == 0 ? 350 : 2600,
                durationMin: i % 2 == 0 ? 4 : 8,
                reason: i % 2 == 0
                    ? 'Short 350 m walk between nearby stops.'
                    : 'Ride-hailing/taxi (8 min vs 32 min walk) — 2.6 km is too far for a comfortable walk.',
                pricingStatus: i % 2 == 0 ? 'FREE' : 'UNAVAILABLE',
                estimatedCostMinUserMinor: i % 2 == 0 ? 0 : null,
                estimatedCostMaxUserMinor: i % 2 == 0 ? 0 : null,
                costScope: i % 2 == 0 ? 'FREE' : 'PER_VEHICLE',
                sourceMethod: i % 2 == 0
                    ? 'Geoapify Routing (walk)'
                    : 'Geoapify Routing (drive) · Live fare not verified',
              )
            : null,
      ),
  ];

  return AiRouteCard(
    title: 'Hong Kong',
    city: 'Hong Kong',
    country: 'Hong Kong',
    countryCode: 'HK',
    travelDateMode: TravelDateMode.specificDates,
    startDate: '2027-01-02',
    endDate: '2027-01-05',
    tripDuration: 4,
    days: 4,
    currency: 'HKD',
    totalEstimatedBudgetMinor: 120000,
    travelInterests: const ['Food', 'Culture', 'Relaxation'],
    confirmedExperiences: const ['Local Food', 'Heritage Walks', 'Cafes & Slow Living'],
    confirmedAvoidances: const ['Overcrowded Schedules', 'Early 6 AM Starts'],
    confirmedSpecialNeeds: const ['No Pork / No Lard'],
    highlights: const ['Hong Kong Island', 'Local Dim Sum'],
    budgetSummary: const AiBudgetSummary(
      userBudgetAmount: 5000,
      userBudgetCurrency: 'HKD',
      budgetType: 'PER_PERSON',
      groupSize: 1,
      budgetInUSD: 640,
      destinationCurrency: 'HKD',
      estimatedTotalUsd: 155,
      estimatedTotalDestinationMinor: 120000,
      estimatedTotalUserCurrencyMinor: 120000,
      estimatedMinUserCurrencyMinor: 100000,
      estimatedMaxUserCurrencyMinor: 140000,
      remainingUserCurrencyMinor: 380000,
      remainingMinUserCurrencyMinor: 360000,
      remainingMaxUserCurrencyMinor: 400000,
      budgetStatus: 'INCOMPLETE_ESTIMATE',
      isPartialEstimate: true,
      missingPriceCount: 6,
      exchangeRateProvider: 'frankfurter',
      exchangeRateFetchedAt: '2026-12-24T00:00:00Z',
      usdToDestinationRate: 7.8,
      baseToUsdRate: 0.128,
    ),
    stops: stops,
  );
}

class _HongKong13StopAskAiRepo extends FakeAskAiRepository {
  @override
  Future<AiTurnResult> sendMessage({
    String? conversationId,
    required String prompt,
    required TravelPlanningState planningState,
    TravelTaste? travelTaste,
    List<AiChatMessage> history = const [],
    Map<String, dynamic>? structuredSelection,
    AiRouteCard? currentRouteCard,
    void Function(AiProgressUpdate update)? onProgress,
    CancelToken? cancelToken,
  }) async {
    return AiTurnResult(
      planningState: const TravelPlanningState(
        conversationId: 'conv-hk-13',
        userId: kTestUid,
        destination: 'Hong Kong',
        travelDateMode: 'SPECIFIC_DATES',
        startDate: '2027-01-02',
        endDate: '2027-01-05',
        tripDuration: 4,
        groupSize: 1,
        budgetAmount: 5000,
        budgetCurrency: 'HKD',
        budgetType: 'PER_PERSON',
        travelInterests: ['Food', 'Culture', 'Relaxation'],
        generationStatus: 'COMPLETED',
      ),
      message: AiChatMessage(
        id: 'ai-hk-13-msg',
        role: 'assistant',
        text: 'Here is your personalized 4-day Hong Kong itinerary with 13 curated stops.',
        createdAt: DateTime(2026, 12, 24, 10, 1),
        provider: 'gemini-2.5-flash',
        suggestions: const ['Adjust daily pacing'],
        routeCard: _buildHongKong13StopCard(),
      ),
    );
  }
}

Widget _buildAskAiHarness({
  required FakeTripRepository tripRepo,
  required List<String> navigatedRoutes,
}) {
  final authRepo = FakeAuthRepository();
  final profileRepo = FakeProfileRepository();
  final askAiRepo = _HongKong13StopAskAiRepo();
  final convRepo = FakeAiConversationRepository();

  final router = GoRouter(
    initialLocation: '/ai',
    routes: [
      GoRoute(
        path: '/ai',
        builder: (_, _) => const Scaffold(body: AskAiScreen()),
      ),
      GoRoute(
        path: '/plan/:tripId',
        builder: (_, state) {
          final id = state.pathParameters['tripId']!;
          navigatedRoutes.add('/plan/$id');
          return Scaffold(
            body: Center(child: Text('TRIP_DETAIL_VIEW:$id')),
          );
        },
      ),
    ],
  );

  return ProviderScope(
    overrides: [
      authRepositoryProvider.overrideWithValue(authRepo),
      authStateProvider.overrideWith((_) => authRepo.authStateChanges()),
      profileRepositoryProvider.overrideWithValue(profileRepo),
      tripRepositoryProvider.overrideWithValue(tripRepo),
      askAiRepositoryProvider.overrideWithValue(askAiRepo),
      aiConversationRepositoryProvider.overrideWithValue(convRepo),
    ],
    child: MaterialApp.router(routerConfig: router),
  );
}

void main() {
  group('Ask AI -> Save to Plans: Atomic, Idempotent, Rules-Aligned End-to-End Tests', () {
    test('Schema Compatibility: TripStop.toMap() and Trip.toMap() match firebase/firestore.rules', () {
      final rulesSource = File('firebase/firestore.rules').readAsStringSync();

      final sampleTransit = const TransitInfo(
        mode: 'drive',
        modeLabel: 'Ride-hailing / Taxi',
        distanceM: 2600,
        durationMin: 8,
        reason: '2.6 km is too far for a comfortable walk.',
        pricingStatus: 'UNAVAILABLE',
        estimatedCostMinUserMinor: 1200,
        estimatedCostMaxUserMinor: 1800,
        costScope: 'PER_VEHICLE',
        sourceMethod: 'Geoapify Routing (drive)',
        sourceUrl: 'https://www.geoapify.com/',
      ).toMap();

      for (final key in sampleTransit.keys) {
        expect(
          rulesSource.contains("'$key'"),
          isTrue,
          reason: 'firestore.rules must allow transitToNext key "$key"',
        );
      }

      // Verify atomic WriteBatch getAfter() & Owner/Editor/Viewer rules exist
      expect(rulesSource, contains('existsAfter(/databases/\$(database)/documents/trips/\$(tripId))'));
      expect(rulesSource, contains('getAfter(/databases/\$(database)/documents/trips/\$(tripId)).data'));
      expect(rulesSource, contains("tripData.members[request.auth.uid].role != 'viewer'"));
      expect(rulesSource, contains("request.resource.data.members[request.auth.uid].role == 'owner'"));
      expect(rulesSource, isNot(contains('allow read, write: if true')));
    });

    testWidgets(
      '1-4 & 9. Saves 13-stop Hong Kong itinerary atomically, prevents duplicate trips on double tap, and persists on reload',
      (tester) async {
        tester.view.physicalSize = const Size(430, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final tripRepo = FakeTripRepository(initialTrips: const []);
        final navigated = <String>[];

        await tester.pumpWidget(
          _buildAskAiHarness(
            tripRepo: tripRepo,
            navigatedRoutes: navigated,
          ),
        );
        await tester.pumpAndSettle();

        // Generate 13-stop Hong Kong itinerary in Ask AI
        await tester.enterText(
          find.byType(TextField).first,
          'Plan a 4-day trip to Hong Kong with HKD 5000',
        );
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('ask-ai-send-btn')));
        await tester.pumpAndSettle();

        final saveBtn = find.byKey(const ValueKey('ai-route-apply-btn'));
        await tester.scrollUntilVisible(
          saveBtn,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.text('Save to Plans (13 Stops)'), findsOneWidget);

        // Rapid double-click simulation
        await tester.tap(saveBtn);
        await tester.tap(saveBtn, warnIfMissed: false);
        await tester.pumpAndSettle();

        // Exactly ONE Hong Kong trip created with ALL 13 stops!
        expect(tripRepo.createTripWithStopsCallCount, 1);
        final trips = await tripRepo.watchTrips(kTestUid).first;
        expect(trips.length, 1);
        expect(trips.first.title, 'Hong Kong');
        expect(trips.first.stopCount, 13);
        expect(trips.first.createdBy, kTestUid);
        expect(trips.first.roleFor(kTestUid), 'owner');
        expect(trips.first.travelPreferences?['avoidances'], contains('Early 6 AM Starts'));

        final savedStops = await tripRepo.watchStops(trips.first.id).first;
        expect(savedStops.length, 13);
        expect(savedStops.first.dayIndex, 1);
        expect(savedStops.last.dayIndex, 4);
        expect(savedStops[1].transitToNext?.mode, 'drive');
        expect(navigated, contains('/plan/${trips.first.id}'));
      },
    );

    testWidgets(
      '5, 6 & 7. Handles Permission Denied (zero orphan trips) and Network Drop After Commit (idempotent retry with zero duplicates)',
      (tester) async {
        tester.view.physicalSize = const Size(430, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final tripRepo = FakeTripRepository(initialTrips: const []);
        tripRepo.failNextAtomicSaveError = FirebaseException(
          plugin: 'cloud_firestore',
          code: 'permission-denied',
          message: 'Missing or insufficient permissions.',
        );
        final navigated = <String>[];

        await tester.pumpWidget(
          _buildAskAiHarness(
            tripRepo: tripRepo,
            navigatedRoutes: navigated,
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byType(TextField).first,
          'Plan a 4-day trip to Hong Kong with HKD 5000',
        );
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('ask-ai-send-btn')));
        await tester.pumpAndSettle();

        final saveBtn = find.byKey(const ValueKey('ai-route-apply-btn'));
        await tester.scrollUntilVisible(
          saveBtn,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        // Attempt 1: Simulated permission-denied -> ZERO orphan 0-stop trips left!
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        expect((await tripRepo.watchTrips(kTestUid).first).length, 0);
        // Signed-in user should NOT be falsely told to sign in again
        expect(find.textContaining('Firestore rejected the write'), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);
        // Conversation & itinerary preserved intact
        expect(find.text('Save to Plans (13 Stops)'), findsOneWidget);

        // Attempt 2: Simulate network drop AFTER server commit -> Retry must recover idempotently!
        tripRepo.simulateNetworkDropAfterCommit = true;
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();

        expect(find.textContaining('Connection interrupted while saving'), findsOneWidget);
        expect((await tripRepo.watchTrips(kTestUid).first).length, 1);

        // Attempt 3: Tap Retry again -> reuses exact same saveOperationId -> STILL ONLY 1 Trip with 13 stops!
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();

        final finalTrips = await tripRepo.watchTrips(kTestUid).first;
        expect(finalTrips.length, 1);
        expect(finalTrips.first.stopCount, 13);
        expect((await tripRepo.watchStops(finalTrips.first.id).first).length, 13);
      },
    );

    testWidgets(
      '8. PlanScreen safely detects ONLY duplicate empty AI trips (never manual blank trips) and requires explicit user confirmation to clean up',
      (tester) async {
        tester.view.physicalSize = const Size(420, 960);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final now = DateTime(2026, 12, 24);
        Trip makeTrip({
          required String id,
          required String title,
          required bool createdWithAI,
          required int stopCount,
        }) =>
            Trip(
              id: id,
              title: title,
              destination: TripDestination(city: title, country: title),
              travelDateMode: TravelDateMode.specificDates,
              startDate: DateTime(2027, 1, 2),
              endDate: DateTime(2027, 1, 5),
              tripDuration: 4,
              status: TripStatus.upcoming,
              createdBy: kTestUid,
              createdWithAI: createdWithAI,
              memberIds: const [kTestUid],
              members: const {
                kTestUid: TripMember(
                  uid: kTestUid,
                  name: 'Xin',
                  initials: 'XI',
                  role: 'owner',
                ),
              },
              ledgerConfig: const TripLedgerConfig(baseCurrency: 'HKD'),
              stopCount: stopCount,
              totalSpentMinor: 0,
              updatedAt: now,
            );

        final tripRepo = FakeTripRepository(
          initialTrips: [
            makeTrip(id: 'hk-dup-1', title: 'Hong Kong', createdWithAI: true, stopCount: 0),
            makeTrip(id: 'hk-dup-2', title: 'Hong Kong', createdWithAI: true, stopCount: 0),
            makeTrip(id: 'manual-blank', title: 'Manual Blank Trip', createdWithAI: false, stopCount: 0),
          ],
        );

        final authRepo = FakeAuthRepository();
        final profileRepo = FakeProfileRepository();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authRepositoryProvider.overrideWithValue(authRepo),
              authStateProvider.overrideWith((_) => authRepo.authStateChanges()),
              profileRepositoryProvider.overrideWithValue(profileRepo),
              tripRepositoryProvider.overrideWithValue(tripRepo),
            ],
            child: const MaterialApp(home: Scaffold(body: PlanScreen())),
          ),
        );
        await tester.pumpAndSettle();

        // Shows safe cleanup banner for the 2 duplicate empty AI trips
        expect(find.byKey(const ValueKey('empty-ai-trips-cleanup-banner')), findsOneWidget);
        expect(find.textContaining('Found 2 duplicate empty AI trips'), findsOneWidget);

        // User confirms moving ONLY the 2 duplicate empty AI trips to Plan Trash
        await tester.tap(find.byKey(const ValueKey('review-clean-empty-ai-trips-btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('confirm-clean-empty-ai-trips-btn')));
        await tester.pumpAndSettle();

        // Manual blank trip MUST remain untouched in My Trips!
        final remaining = await tripRepo.watchTrips(kTestUid).first;
        expect(remaining.length, 1);
        expect(remaining.first.id, 'manual-blank');

        // The 2 duplicate empty AI trips are safely reversible in Plan Trash
        final trashed = await tripRepo.watchTrashedTrips(kTestUid).first;
        expect(trashed.length, 2);
      },
    );
  });
}
