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

class _ScriptedAskAiRepository implements AskAiRepository {
  final List<Map<String, dynamic>> sentRequests = [];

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
    sentRequests.add({
      'prompt': prompt,
      'travelTaste': travelTaste,
      'structuredSelection': structuredSelection,
    });

    final destAction = structuredSelection?['destinationAction'] as String?;

    // 1. Continue without preferences -> General Destination Recommendations
    if (destAction == 'CONTINUE_WITHOUT_PREFERENCES') {
      return AiTurnResult(
        planningState: planningState,
        message: AiChatMessage(
          id: 'ai-general-dest-${sentRequests.length}',
          role: 'assistant',
          text: 'Here are popular global destinations to inspire your next trip.',
          createdAt: DateTime.now(),
          uiAction: 'DESTINATION_RECOMMENDATIONS',
          intent: 'DESTINATION_RECOMMENDATION',
          responseType: 'DESTINATION_RECOMMENDATIONS',
          preferencesStatus: 'NOT_SET',
          provider: 'gemini-2.5-flash',
          destinationRecommendations: const [
            AiDestinationRecommendation(
              city: 'Kyoto',
              country: 'Japan',
              countryCode: 'JP',
              destinationCurrency: 'JPY',
              lat: 35.0116,
              lng: 135.7681,
              interestTags: ['Culture', 'Food'],
              highlights: ['Historic shrines', 'Traditional alleys'],
              whyRecommended: 'A popular destination blending heritage and cuisine.',
              popularAttractions: ['Fushimi Inari Taisha', 'Gion'],
              bestTimeToVisit: 'Spring or Autumn',
            ),
          ],
        ),
      );
    }

    // 2. Personalized Recommendation -> Check if preferences are actually set!
    if (destAction == 'RECOMMEND' ||
        prompt.toLowerCase().contains('recommend destinations')) {
      final hasTaste = travelTaste != null &&
          (travelTaste.companions.isNotEmpty || travelTaste.interests.isNotEmpty);
      if (!hasTaste) {
        return AiTurnResult(
          planningState: planningState,
          message: AiChatMessage(
            id: 'ai-pref-setup-${sentRequests.length}',
            role: 'assistant',
            text:
                "I noticed you haven't set your travel preferences yet. Let's personalize your recommendations based on what you enjoy!",
            createdAt: DateTime.now(),
            uiAction: 'TRAVEL_PREFERENCES_SETUP',
            intent: 'PERSONALIZED_RECOMMENDATION',
            responseType: 'TRAVEL_PREFERENCES_SETUP',
            preferencesStatus: 'NOT_SET',
            pendingRequestPrompt: prompt,
            provider: 'preferences-validator',
          ),
        );
      }

      return AiTurnResult(
        planningState: planningState,
        message: AiChatMessage(
          id: 'ai-personalized-dest-${sentRequests.length}',
          role: 'assistant',
          text:
              'Here are personalized destinations matched to your updated Travel Preferences (${travelTaste.interests.join(', ')}).',
          createdAt: DateTime.now(),
          uiAction: 'DESTINATION_RECOMMENDATIONS',
          intent: 'PERSONALIZED_RECOMMENDATION',
          responseType: 'DESTINATION_RECOMMENDATIONS',
          preferencesStatus: 'COMPLETED',
          provider: 'gemini-2.5-flash',
          destinationRecommendations: const [
            AiDestinationRecommendation(
              city: 'George Town',
              country: 'Malaysia',
              countryCode: 'MY',
              destinationCurrency: 'MYR',
              lat: 5.4141,
              lng: 100.3288,
              interestTags: ['Food', 'Culture'],
              highlights: ['UNESCO heritage streets', 'Famous hawker stalls'],
              whyRecommended: 'Matches your saved food and heritage interests.',
              popularAttractions: ['Armenian Street', 'Khoo Kongsi'],
              bestTimeToVisit: 'December-March',
            ),
          ],
        ),
      );
    }

    // 3. Direct Attraction List ("Malaysia must visit places")
    if (prompt.toLowerCase().contains('must visit')) {
      return AiTurnResult(
        planningState: planningState,
        message: AiChatMessage(
          id: 'ai-attractions-${sentRequests.length}',
          role: 'assistant',
          text: 'Here are top must-visit places across Malaysia.',
          createdAt: DateTime.now(),
          uiAction: 'NONE',
          intent: 'ATTRACTION_RECOMMENDATION',
          responseType: 'ATTRACTION_LIST',
          provider: 'gemini-2.5-flash',
          attractions: const [
            AiAttractionItem(
              name: 'Petronas Twin Towers',
              location: 'Kuala Lumpur',
              description: 'Iconic twin skyscrapers with a skybridge and city skyline views.',
              category: 'Landmark',
              sourceUrl: 'https://www.malaysia.travel/explore',
              sourceName: 'Tourism Malaysia',
              verified: true,
            ),
            AiAttractionItem(
              name: 'George Town Heritage Zone',
              location: 'Penang',
              description: 'UNESCO-listed streets renowned for street art and hawker dishes.',
              category: 'Culture',
              sourceUrl: 'https://www.malaysia.travel/explore',
              sourceName: 'Tourism Malaysia',
              verified: true,
            ),
          ],
        ),
      );
    }

    // 4. Direct Place-Based Pricing Inquiry ("How much is Universal Studios Singapore?")
    if (prompt.toLowerCase().contains('universal studios')) {
      return AiTurnResult(
        planningState: planningState,
        message: AiChatMessage(
          id: 'ai-price-${sentRequests.length}',
          role: 'assistant',
          text:
              'Here is the latest verified pricing for Universal Studios Singapore: From SGD 83 / adult (Source: Resorts World Sentosa).',
          createdAt: DateTime.now(),
          uiAction: 'NONE',
          intent: 'PLACE_PRICE_INQUIRY',
          responseType: 'PLACE_PRICING',
          provider: 'deepseek-pricing',
          pricingCards: [
            AiPricingCardItem(
              placeName: 'Universal Studios Singapore',
              city: 'Singapore',
              country: 'Singapore',
              pricing: PlacePricing(
                type: 'FROM',
                minAmount: 83,
                currency: 'SGD',
                unit: 'adult',
                description: 'From SGD 83 / adult',
                sourceName: 'Resorts World Sentosa',
                sourceUrl:
                    'https://www.rwsentosa.com/en/attractions/universal-studios-singapore/tickets',
                checkedAt: '2026-12-21T00:00:00Z',
                verificationStatus: 'VERIFIED',
              ),
            ),
          ],
        ),
      );
    }

    return AiTurnResult(
      planningState: planningState,
      message: AiChatMessage(
        id: 'ai-reply-${sentRequests.length}',
        role: 'assistant',
        text: 'Happy to help with your travel question!',
        createdAt: DateTime.now(),
        provider: 'gemini-2.5-flash',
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
  }) async =>
      null;
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('Ask AI Intelligence & Travel Preferences Setup UI', () {
    testWidgets(
      'shows Travel Preferences Setup card when unset, supports Continue without preferences, and auto-resumes after setting preferences',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final aiRepo = _ScriptedAskAiRepository();
        final profileRepo = FakeProfileRepository();

        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(
              askAiRepo: aiRepo,
              profileRepo: profileRepo,
            ),
            child: const PlanoraApp(),
          ),
        );
        await tester.pumpAndSettle();

        // Open Ask AI tab -> click Recommend Destinations with unset preferences
        await tester.tap(find.text('ASK AI'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('empty-recommend-destinations-btn')),
        );
        await tester.pumpAndSettle();

        // Must show exact Travel Preferences Setup prompt + both action buttons
        expect(
          find.textContaining(
            "I noticed you haven't set your travel preferences yet.",
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('travel-preferences-setup-card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('setup-travel-preferences-btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('continue-without-preferences-btn')),
          findsOneWidget,
        );

        // Tap "Continue without preferences" -> renders general Destination Recommendations
        await tester.tap(
          find.byKey(const ValueKey('continue-without-preferences-btn')),
        );
        await tester.pumpAndSettle();

        expect(
          aiRepo.sentRequests.last['structuredSelection']?['destinationAction'],
          'CONTINUE_WITHOUT_PREFERENCES',
        );
        expect(find.text('Kyoto'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'renders structured Attraction List and Place-Based Pricing Cards for direct discovery and price queries',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final aiRepo = _ScriptedAskAiRepository();

        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(askAiRepo: aiRepo),
            child: const PlanoraApp(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('ASK AI'));
        await tester.pumpAndSettle();

        // 1. Direct Attraction Query: "Malaysia must visit places"
        await tester.enterText(
          find.byKey(const ValueKey('ask-ai-message-input')),
          'Malaysia must visit places',
        );
        await tester.tap(find.byKey(const ValueKey('ask-ai-send-btn')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('ai-attraction-list')),
          findsOneWidget,
        );
        expect(find.text('Petronas Twin Towers'), findsOneWidget);
        expect(find.text('Kuala Lumpur'), findsOneWidget);
        expect(find.text('George Town Heritage Zone'), findsOneWidget);
        expect(find.text('Penang'), findsOneWidget);
        expect(find.text('Tourism Malaysia'), findsWidgets);

        // 2. Direct Place Price Query: "How much is Universal Studios Singapore?"
        await tester.enterText(
          find.byKey(const ValueKey('ask-ai-message-input')),
          'How much is Universal Studios Singapore?',
        );
        await tester.tap(find.byKey(const ValueKey('ask-ai-send-btn')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('ai-pricing-inquiry-cards')),
          findsOneWidget,
        );
        expect(find.text('Universal Studios Singapore'), findsOneWidget);
        expect(find.textContaining('SGD 83'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'tapping Set Travel Preferences opens 6-step wizard, saves preferences, returns to Ask AI, and automatically resumes original recommendation request',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final aiRepo = _ScriptedAskAiRepository();
        final profileRepo = FakeProfileRepository();

        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(
              askAiRepo: aiRepo,
              profileRepo: profileRepo,
            ),
            child: const PlanoraApp(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('ASK AI'));
        await tester.pumpAndSettle();

        // Trigger personalized recommendations with empty Travel Preferences
        await tester.tap(
          find.byKey(const ValueKey('empty-recommend-destinations-btn')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('setup-travel-preferences-btn')),
          findsOneWidget,
        );

        // Tap "Set Travel Preferences" -> opens 6-step wizard
        await tester.tap(
          find.byKey(const ValueKey('setup-travel-preferences-btn')),
        );
        await tester.pumpAndSettle();

        // Step 1: select Solo -> Continue
        await tester.tap(find.text('Solo'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('taste-next-btn')));
        await tester.pumpAndSettle();

        // Step 2: select Local Food -> Continue through remaining steps to Review
        await tester.tap(find.text('Local Food'));
        await tester.pumpAndSettle();
        for (int i = 0; i < 4; i++) {
          await tester.tap(find.byKey(const ValueKey('taste-next-btn')));
          await tester.pumpAndSettle();
        }

        // Save Travel Preferences -> pops back to Ask AI and auto-resumes!
        await tester.tap(find.byKey(const ValueKey('taste-save-btn')));
        await tester.pumpAndSettle();

        // Verify original recommendation prompt was auto-resumed with newly saved preferences
        expect(aiRepo.sentRequests.length, 2);
        expect(
          aiRepo.sentRequests.last['prompt'],
          'Recommend destinations based on my travel preferences',
        );
        final resumedTaste = aiRepo.sentRequests.last['travelTaste'] as TravelTaste?;
        expect(resumedTaste?.companions, contains('Solo'));
        expect(resumedTaste?.interests, contains('Local Food'));
        expect(find.text('George Town'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
