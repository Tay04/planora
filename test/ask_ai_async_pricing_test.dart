import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planora/features/ask_ai/data/ask_ai_repository.dart';
import 'package:planora/features/plan_hub/domain/trip_models.dart';
import 'package:planora/features/profile/domain/user_profile.dart';
import 'package:planora/main.dart';

import 'helpers/test_fakes.dart';

class _AsyncPricingAskAiRepository implements AskAiRepository {
  _AsyncPricingAskAiRepository(this.pricingStreamController);

  final StreamController<Map<String, PlacePricing>> pricingStreamController;
  int pricingStreamRequests = 0;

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
      planningState: planningState.copyWith(
        travelInterests: const ['Culture', 'Food'],
      ),
      message: AiChatMessage(
        id: 'ai-decoupled-itinerary-1',
        role: 'assistant',
        text: 'Here is your 1-day Penang itinerary with verified places.',
        createdAt: DateTime.now(),
        provider: 'gemini-2.5-flash',
        routeCard: AiRouteCard(
          title: 'Penang Cultural Day',
          city: 'George Town',
          country: 'Malaysia',
          countryCode: 'MY',
          travelDateMode: TravelDateMode.flexibleDuration,
          tripDuration: 1,
          days: 1,
          currency: 'MYR',
          totalEstimatedBudgetMinor: 30000,
          pricingStatus: 'PENDING',
          highlights: const ['Heritage', 'Street food'],
          stops: [
            const AiStopDraft(
              dayIndex: 1,
              title: 'Penang Hill Funicular',
              category: 'Attraction',
              startTime: '09:00',
              endTime: '11:30',
              note: 'Scenic hill railway overlooking George Town.',
              address: 'Jalan Stesen Bukit Bendera, Penang',
              lat: 5.4085,
              lng: 100.2773,
              estimatedCostMinor: 0,
              pricing: null, // Uncached -> should show Checking price...
            ),
            const AiStopDraft(
              dayIndex: 1,
              title: 'Hidden Alley Murals',
              category: 'Culture',
              startTime: '13:00',
              endTime: '14:30',
              note: 'Local street art walk.',
              address: 'Armenian Street, George Town',
              lat: 5.4149,
              lng: 100.3374,
              estimatedCostMinor: 0,
              pricing: null, // Will remain unresolved -> Price unavailable
            ),
            AiStopDraft(
              dayIndex: 1,
              title: 'Kek Lok Si Temple',
              category: 'Culture',
              startTime: '15:00',
              endTime: '17:00',
              note: 'Iconic hillside temple.',
              address: 'Air Itam, Penang',
              lat: 5.3992,
              lng: 100.2737,
              estimatedCostMinor: 0,
              pricing: PlacePricing(
                type: 'FREE',
                minAmount: 0,
                description: 'FREE',
                sourceName: 'kekloksitemple.com',
                sourceUrl: 'https://kekloksitemple.com/visit',
                sourceType: 'OFFICIAL',
                checkedAt: DateTime.now().toUtc().toIso8601String(),
                verificationStatus: 'VERIFIED',
              ),
            ),
          ],
        ),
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
  }) {
    pricingStreamRequests++;
    return pricingStreamController.stream;
  }

  @override
  Future<AiBudgetSummary?> recalculateBudget({
    required List<AiStopDraft> stops,
    required AiBudgetSummary currentSummary,
    String pricingStatus = 'COMPLETE',
    bool? budgetIncludesAccommodation,
    bool? budgetIncludesFlights,
    CancelToken? cancelToken,
  }) async =>
      null;
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets(
    'renders itinerary immediately with Checking price..., updates verified prices progressively, and falls back to Price unavailable',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(430, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final streamCtrl = StreamController<Map<String, PlacePricing>>();
      addTearDown(() async {
        if (!streamCtrl.isClosed) await streamCtrl.close();
      });

      final aiRepo = _AsyncPricingAskAiRepository(streamCtrl);

      await tester.pumpWidget(
        ProviderScope(
          overrides: createPlanoraTestOverrides(
            askAiRepo: aiRepo,
            profileRepo: FakeProfileRepository(),
          ),
          child: const PlanoraApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Open Ask AI tab and send an itinerary prompt
      await tester.tap(find.text('ASK AI'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byType(TextField).first,
        'Plan a 1 day Penang trip',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('ask-ai-send-btn')));
      // Pump enough frames for StreamingText to finish while pricing stream stays pending
      for (int f = 0; f < 10; f++) {
        await tester.pump(const Duration(milliseconds: 120));
      }

      // 1. Itinerary stops render IMMEDIATELY while pricing stream is still open!
      expect(aiRepo.pricingStreamRequests, 1);
      expect(find.text('Penang Hill Funicular'), findsOneWidget);
      expect(find.text('Hidden Alley Murals'), findsOneWidget);
      expect(find.text('Kek Lok Si Temple'), findsOneWidget);

      // 2. Uncached stops show "Checking price..." while cached stop already shows FREE
      expect(find.text('Checking price...'), findsNWidgets(2));
      expect(find.text('FREE'), findsOneWidget);

      // 3. Stream delivers verified pricing for Stop 0 (Penang Hill Funicular)
      streamCtrl.add({
        'stop-0': PlacePricing(
          type: 'FROM',
          minAmount: 30,
          currency: 'MYR',
          unit: 'adult',
          description: 'From MYR 30 / adult',
          sourceName: 'penanghill.gov.my',
          sourceUrl: 'https://penanghill.gov.my/tickets',
          sourceType: 'OFFICIAL',
          checkedAt: DateTime.now().toUtc().toIso8601String(),
          verificationStatus: 'VERIFIED',
        ),
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Stop 0 now shows verified price + View tickets; Stop 1 is still checking;
      // and the AI reply text stays intact without replaying!
      expect(
        find.text('Here is your 1-day Penang itinerary with verified places.'),
        findsOneWidget,
      );
      expect(find.text('From MYR 30 / adult'), findsOneWidget);
      expect(find.text('View tickets'), findsOneWidget);
      expect(find.text('Checking price...'), findsOneWidget);

      // 4. Stream closes without a price for Stop 1 -> cleanly transitions to Price unavailable
      await streamCtrl.close();
      await tester.pumpAndSettle();

      expect(find.text('Checking price...'), findsNothing);
      expect(find.text('Price unavailable'), findsOneWidget);
      expect(find.text('From MYR 30 / adult'), findsOneWidget);
      expect(find.text('FREE'), findsOneWidget);
    },
  );
}
