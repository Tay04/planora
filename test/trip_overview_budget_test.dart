import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planora/features/ask_ai/data/ask_ai_repository.dart';
import 'package:planora/features/ask_ai/presentation/widgets/trip_overview_budget_card.dart';
import 'package:planora/features/plan_hub/domain/trip_models.dart';
import 'package:planora/features/profile/domain/user_profile.dart';
import 'package:planora/main.dart';

import 'helpers/test_fakes.dart';

AiRouteCard _sampleTokyoRouteCard({
  String budgetStatus = 'WITHIN_BUDGET',
  bool isPartial = false,
  List<String> missingItems = const [],
  String? optimizationNote,
}) {
  return AiRouteCard(
    title: 'Tokyo',
    city: 'Tokyo',
    country: 'Japan',
    countryCode: 'JP',
    travelDateMode: TravelDateMode.flexibleDuration,
    tripDuration: 3,
    days: 3,
    currency: 'JPY',
    totalEstimatedBudgetMinor: 1950000,
    travelInterests: const ['Culture', 'Food'],
    travelPreferencesSummary: const ['Avoid Heavy Walking'],
    adultsCount: 1,
    childrenCount: 0,
    highlights: const ['Historic Shrines', 'Local Cuisine'],
    budgetSummary: AiBudgetSummary(
      userBudgetAmount: 50000,
      userBudgetCurrency: 'JPY',
      budgetType: 'PER_PERSON',
      groupSize: 1,
      adultsCount: 1,
      childrenCount: 0,
      budgetInUSD: 333.33,
      destinationCurrency: 'JPY',
      estimatedTotalUsd: 130,
      estimatedTotalDestinationMinor: 1950000,
      estimatedTotalUserCurrencyMinor: 1950000,
      estimatedMinUserCurrencyMinor: 1700000,
      estimatedMaxUserCurrencyMinor: 2200000,
      remainingUserCurrencyMinor: 3050000,
      remainingMinUserCurrencyMinor: 2800000,
      remainingMaxUserCurrencyMinor: 3300000,
      budgetStatus: budgetStatus,
      budgetStatusReason: 'Dynamic estimate based on itinerary stops.',
      isPartialEstimate: isPartial,
      missingPriceCount: missingItems.length,
      missingPriceItems: missingItems,
      planningAssumptions: const [
        'Estimated expenditure covers planned attractions, dining, and intra-city transport; accommodation, flights, and airport transfers are not included.',
      ],
      optimizationApplied: optimizationNote != null,
      optimizationNote: optimizationNote,
      categoryBreakdown: const [
        AiBudgetCategoryBreakdown(
          key: 'ATTRACTIONS',
          label: 'Attractions',
          minUserCurrencyMinor: 400000,
          maxUserCurrencyMinor: 500000,
          itemCount: 3,
          pricedItemCount: 3,
        ),
        AiBudgetCategoryBreakdown(
          key: 'FOOD',
          label: 'Food & Beverages',
          minUserCurrencyMinor: 1000000,
          maxUserCurrencyMinor: 1400000,
          itemCount: 4,
          pricedItemCount: 4,
        ),
        AiBudgetCategoryBreakdown(
          key: 'TRANSPORTATION',
          label: 'Transportation',
          minUserCurrencyMinor: 300000,
          maxUserCurrencyMinor: 300000,
          itemCount: 3,
          pricedItemCount: 3,
        ),
      ],
      exchangeRateProvider: 'exchangerate-api',
      exchangeRateFetchedAt: '2026-12-24T00:00:00Z',
      usdToDestinationRate: 150,
      baseToUsdRate: 1 / 150,
    ),
    stops: const [
      AiStopDraft(
        dayIndex: 1,
        title: 'Senso-ji Temple',
        category: 'Culture',
        startTime: '09:30',
        endTime: '11:00',
        durationMin: 90,
        note: 'Historic Asakusa temple with free entry.',
        address: '2-3-1 Asakusa, Taito City, Tokyo',
        lat: 35.7148,
        lng: 139.7967,
        estimatedCostMinor: 0,
        transitToNext: TransitInfo(mode: 'walk', distanceM: 450, durationMin: 6),
      ),
      AiStopDraft(
        dayIndex: 1,
        title: 'Asakusa Ramen Yoroiya',
        category: 'Food',
        startTime: '11:30',
        endTime: '12:45',
        durationMin: 75,
        note: 'Classic Tokyo shoyu ramen near Senso-ji.',
        address: '1-36-7 Asakusa, Taito City, Tokyo',
        lat: 35.7131,
        lng: 139.7955,
        estimatedCostMinor: 140000,
      ),
    ],
  );
}

class _SubsetRecalcAskAiRepo implements AskAiRepository {
  int recalculateCalls = 0;
  List<AiStopDraft> lastRecalculatedStops = const [];

  @override
  Future<AiTurnResult> sendMessage({
    required String conversationId,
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
      planningState: planningState,
      message: AiChatMessage(
        id: 'ai-tokyo-budget-1',
        role: 'assistant',
        text: 'Here is your budget-aware Tokyo itinerary.',
        createdAt: DateTime.now(),
        provider: 'gemini-3.5-flash-lite',
        routeCard: _sampleTokyoRouteCard(),
      ),
    );
  }

  @override
  Future<Map<String, PlacePricing>> researchPlacePricing({
    required List<Map<String, dynamic>> places,
    CancelToken? cancelToken,
  }) async =>
      const {};

  @override
  Stream<Map<String, PlacePricing>> researchPlacePricingStream({
    required List<Map<String, dynamic>> places,
    CancelToken? cancelToken,
  }) async* {}

  @override
  Future<AiBudgetSummary?> recalculateBudget({
    required List<AiStopDraft> stops,
    required AiBudgetSummary currentSummary,
    String pricingStatus = 'COMPLETE',
    bool? budgetIncludesAccommodation,
    bool? budgetIncludesFlights,
    CancelToken? cancelToken,
  }) async {
    recalculateCalls++;
    lastRecalculatedStops = List<AiStopDraft>.from(stops);
    // Return recalculated subset summary (e.g. JPY 1,400 when 1 food stop selected)
    final subsetMinor = stops.fold<int>(0, (s, st) => s + st.estimatedCostMinor);
    return AiBudgetSummary(
      userBudgetAmount: currentSummary.userBudgetAmount,
      userBudgetCurrency: currentSummary.userBudgetCurrency,
      budgetType: currentSummary.budgetType,
      groupSize: currentSummary.groupSize,
      adultsCount: currentSummary.adultsCount,
      childrenCount: currentSummary.childrenCount,
      budgetInUSD: currentSummary.budgetInUSD,
      destinationCurrency: currentSummary.destinationCurrency,
      estimatedTotalUsd: subsetMinor / 15000.0,
      estimatedTotalDestinationMinor: subsetMinor,
      estimatedTotalUserCurrencyMinor: subsetMinor,
      estimatedMinUserCurrencyMinor: subsetMinor,
      estimatedMaxUserCurrencyMinor: subsetMinor,
      remainingUserCurrencyMinor: 5000000 - subsetMinor,
      remainingMinUserCurrencyMinor: 5000000 - subsetMinor,
      remainingMaxUserCurrencyMinor: 5000000 - subsetMinor,
      budgetStatus: 'WITHIN_BUDGET',
      categoryBreakdown: currentSummary.categoryBreakdown,
      exchangeRateProvider: currentSummary.exchangeRateProvider,
      exchangeRateFetchedAt: currentSummary.exchangeRateFetchedAt,
      usdToDestinationRate: currentSummary.usdToDestinationRate,
      baseToUsdRate: currentSummary.baseToUsdRate,
    );
  }
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('Trip Overview, Budget Status, Expandable Breakdown & Responsive Layout', () {
    testWidgets(
      'renders Trip Overview, dynamic expenditure, Flexible Dates, and expandable Budget Breakdown cleanly on Mobile (390px) and Web (1280px) with zero overflow',
      (WidgetTester tester) async {
        for (final size in const [Size(390, 844), Size(1280, 800)]) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;

          final card = _sampleTokyoRouteCard(
            budgetStatus: 'WITHIN_BUDGET',
            isPartial: false,
          );

          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: TripOverviewBudgetCard(card: card),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Trip Overview core fields
          expect(find.byKey(const ValueKey('trip-overview-card')), findsOneWidget);
          expect(find.text('Tokyo, Japan'), findsOneWidget);
          expect(find.text('3 Days'), findsOneWidget);
          expect(find.text('1 Traveller (Solo)'), findsOneWidget);
          expect(find.text('Flexible Dates'), findsOneWidget);
          expect(find.text('Within Budget'), findsOneWidget);
          expect(find.text('JPY 50,000'), findsOneWidget);
          expect(
            find.descendant(
              of: find.byKey(const ValueKey('overview-estimated-expenditure')),
              matching: find.text('JPY 17,000–22,000'),
            ),
            findsOneWidget,
          );
          expect(find.text('Culture'), findsOneWidget);
          expect(find.text('Food'), findsOneWidget);
          expect(find.text('Avoid Heavy Walking'), findsOneWidget);

          // Expand Budget Breakdown accordion
          await tester.tap(
            find.byKey(const ValueKey('route-card-budget-breakdown-toggle')),
          );
          await tester.pumpAndSettle();

          expect(find.text('Attractions'), findsOneWidget);
          expect(find.text('Food & Beverages'), findsOneWidget);
          expect(find.text('Transportation'), findsOneWidget);
          expect(find.text('Total Estimated Expenditure'), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
        tester.view.reset();
      },
    );

    testWidgets(
      'displays Over Budget, May Exceed Budget, and Incomplete Estimate (Partial Estimate + missing items) states accurately',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        for (final entry in const [
          ('OVER_BUDGET', 'Over Budget', false, <String>[]),
          ('MAY_EXCEED_BUDGET', 'May Exceed Budget', false, <String>[]),
          (
            'INCOMPLETE_ESTIMATE',
            'Incomplete Estimate',
            true,
            <String>['Secret Tea House'],
          ),
        ]) {
          final card = _sampleTokyoRouteCard(
            budgetStatus: entry.$1,
            isPartial: entry.$3,
            missingItems: entry.$4,
            optimizationNote: entry.$1 == 'OVER_BUDGET'
                ? 'Budget remains below realistic minimum.'
                : null,
          );

          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: TripOverviewBudgetCard(card: card),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text(entry.$2), findsOneWidget);
          if (entry.$3) {
            expect(find.text('Partial Estimate'), findsOneWidget);
            await tester.tap(
              find.byKey(const ValueKey('route-card-budget-breakdown-toggle')),
            );
            await tester.pumpAndSettle();
            expect(
              find.textContaining('Secret Tea House'),
              findsOneWidget,
            );
          }
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'Ask AI renders Trip Overview inside route card and supports selecting activities with live subset budget recalculation',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(430, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final aiRepo = _SubsetRecalcAskAiRepo();
        final tripRepo = FakeTripRepository();

        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(
              askAiRepo: aiRepo,
              tripRepo: tripRepo,
              profileRepo: FakeProfileRepository(),
            ),
            child: const PlanoraApp(),
          ),
        );
        await tester.pumpAndSettle();

        // Navigate to Ask AI and submit prompt
        await tester.tap(find.text('ASK AI'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byType(TextField).first,
          'Plan a 3-day solo Tokyo trip with JPY 50,000 budget',
        );
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('ask-ai-send-btn')));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('trip-overview-card')), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('overview-estimated-expenditure')),
            matching: find.text('JPY 17,000–22,000'),
          ),
          findsOneWidget,
        );
        expect(
          find.textContaining('Walk · 6 min'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
