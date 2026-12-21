import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planora/core/network/planora_api_client.dart';
import 'package:planora/core/utils/planora_image_picker.dart';
import 'package:planora/features/ask_ai/data/ask_ai_repository.dart';
import 'package:planora/features/ask_ai/data/phase4_tools_repository.dart';
import 'package:planora/features/auth/data/auth_repository.dart';
import 'package:planora/features/expense_tracker/domain/expense_models.dart';
import 'package:planora/features/expense_tracker/presentation/overall_spending_screen.dart';
import 'package:planora/features/plan_hub/domain/trip_models.dart';
import 'package:planora/main.dart';

import 'helpers/test_fakes.dart';

class _StubFallbackApiClient extends PlanoraApiClient {
  _StubFallbackApiClient() : super(baseUrl: 'http://test.local');

  final List<String> calledPaths = [];
  final List<Map<String, dynamic>> sentBodies = [];

  @override
  Future<Map<String, dynamic>> postJson(
    String path, {
    required Map<String, dynamic> body,
    CancelToken? cancelToken,
  }) async {
    calledPaths.add(path);
    sentBodies.add(body);
    if (path == '/api/v1/ai/vision-chat') {
      throw const ApiException(
        code: 'NOT_FOUND',
        message: 'Requested API endpoint does not exist.',
        statusCode: 404,
      );
    }
    if (path == '/api/v1/ai/translate-photo') {
      return {
        'ok': true,
        'data': {
          'sourceLanguage': 'English',
          'summary': 'This workshop email lists three pre-work steps.',
          'items': [
            {
              'original': 'Prepare a draft resume',
              'english': '准备一份简历草稿',
              'note': 'Bring along for group critique',
            },
          ],
          'culturalTip': '',
        },
        'meta': {'provider': 'gemini-2.5-flash'},
      };
    }
    throw StateError('Unexpected path: $path');
  }
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('1. Ask AI Image Analysis Endpoint Compatibility', () {
    test(
      'falls back cleanly to /api/v1/ai/translate-photo with requested language if a stale Render deployment returns 404 on /api/v1/ai/vision-chat',
      () async {
        final stubApi = _StubFallbackApiClient();
        final repo = LivePhase4ToolsRepository(stubApi);
        final img = PickedImageData(
          bytes: Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]),
          mimeType: 'image/jpeg',
          fileName: 'workshop.jpg',
        );

        final res = await repo.analyzeImageChat(
          img,
          prompt: 'Translate this photo to Mandarin',
        );

        expect(
          stubApi.calledPaths,
          ['/api/v1/ai/vision-chat', '/api/v1/ai/translate-photo'],
        );
        expect(
          stubApi.sentBodies.last['targetLanguage'],
          'Simplified Chinese (Mandarin)',
        );
        expect(res.reply, contains('准备一份简历草稿'));
      },
    );
  });

  group('2 & 3. Overall Spending Mobile Wrapping & Group Settlement Removal', () {
    testWidgets(
      'displays full multi-line place names in Top Spending and Reference vs. Actual without ellipsis truncation, and removes Group Settlement completely',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final expenseRepo = FakeExpenseRepository();

        final groupTrip = Trip(
          id: 'trip-penang-wrap',
          title: 'George Town',
          destination: const TripDestination(
            city: 'George Town',
            country: 'Malaysia',
            lat: 5.4141,
            lng: 100.3288,
          ),
          startDate: DateTime(2027, 1, 9),
          endDate: DateTime(2027, 1, 12),
          status: TripStatus.upcoming,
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
              initials: 'TX',
              role: 'editor',
            ),
          },
          ledgerConfig: const TripLedgerConfig(
            baseCurrency: 'MYR',
            settlementCurrency: 'MYR',
            budgetMinor: 100000,
            sharePersonalByDefault: false,
            memberBudgetsMinor: {kTestUid: 50000, kTestPartnerUid: 50000},
          ),
          stopCount: 2,
          totalSpentMinor: 6200,
          updatedAt: DateTime(2026, 12, 20),
          groupSize: 2,
        );
        final tripRepo = FakeTripRepository(initialTrips: [groupTrip]);

        final longFoodTitle = 'Penang Road Famous Teochew Chendul';
        final longMansionTitle = 'Cheong Fatt Tze – The Blue Mansion';

        await expenseRepo.addExpense(
          groupTrip.id,
          ExpenseItem(
            id: 'exp-chendul',
            title: longFoodTitle,
            category: 'Food',
            amountMinor: 1200,
            currency: 'MYR',
            baseAmountMinor: 1200,
            settlementCurrency: 'MYR',
            fxRateUsed: 1.0,
            paidBy: kTestUid,
            splitMode: ExpenseSplitMode.equal,
            participants: const [kTestUid, kTestPartnerUid],
            shares: const {kTestUid: 600, kTestPartnerUid: 600},
            visibility: ExpenseVisibility.group,
            spentAt: DateTime(2027, 1, 9),
            createdBy: kTestUid,
            activityId: 'stop-1',
            activityName: longFoodTitle,
            activityCategory: 'Food',
            referencePriceSnapshot: const ReferencePriceSnapshot(
              pricingType: 'RANGE',
              minAmount: 5.5,
              maxAmount: 6.5,
              currency: 'MYR',
              unit: 'adult',
              description: 'MYR 5.50–6.50 / adult',
              verificationStatus: 'VERIFIED',
            ),
          ),
        );

        await expenseRepo.addExpense(
          groupTrip.id,
          ExpenseItem(
            id: 'exp-mansion',
            title: longMansionTitle,
            category: 'Tickets',
            amountMinor: 5000,
            currency: 'MYR',
            baseAmountMinor: 5000,
            settlementCurrency: 'MYR',
            fxRateUsed: 1.0,
            paidBy: kTestPartnerUid,
            splitMode: ExpenseSplitMode.equal,
            participants: const [kTestUid, kTestPartnerUid],
            shares: const {kTestUid: 2500, kTestPartnerUid: 2500},
            visibility: ExpenseVisibility.group,
            spentAt: DateTime(2027, 1, 9),
            createdBy: kTestPartnerUid,
            activityId: 'stop-2',
            activityName: longMansionTitle,
            activityCategory: 'Tickets',
            referencePriceSnapshot: const ReferencePriceSnapshot(
              pricingType: 'FIXED',
              minAmount: 25,
              maxAmount: 25,
              currency: 'MYR',
              unit: 'adult',
              description: 'MYR 25 / adult',
              verificationStatus: 'VERIFIED',
            ),
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(
              tripRepo: tripRepo,
              expenseRepo: expenseRepo,
            ),
            child: MaterialApp(
              home: OverallSpendingScreen(tripId: groupTrip.id),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Check My Spending: full names present without ellipsis truncation
        final mansionWidgetsMy = tester
            .widgetList<Text>(find.text(longMansionTitle))
            .toList();
        expect(mansionWidgetsMy, isNotEmpty);
        for (final t in mansionWidgetsMy) {
          expect(t.maxLines, isNull);
          expect(t.overflow, isNot(TextOverflow.ellipsis));
        }
        expect(find.text(longFoodTitle), findsWidgets);

        // Switch to Shared Spending -> Group Settlement MUST be completely removed!
        await tester.tap(find.byKey(const ValueKey('scope-group-recorded')));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('overall-settlement-card')), findsNothing);
        expect(find.text('GROUP SETTLEMENT'), findsNothing);
        expect(find.textContaining('TRANSFERS'), findsNothing);
        expect(find.textContaining('pays'), findsNothing);
        expect(find.text(longMansionTitle), findsWidgets);
        expect(find.text(longFoodTitle), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('4. Ask AI Chat History Swipe-to-Delete with Confirmation', () {
    testWidgets(
      'hides delete icon by default, reveals red Delete on swipe left, confirms via "Delete this conversation?", and updates count',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final convRepo = FakeAiConversationRepository();
        await convRepo.saveConversation(
          kTestUid,
          AiConversation(
            id: 'conv-1',
            userId: kTestUid,
            title: 'Singapore Trip',
            planningState: const TravelPlanningState(destination: 'Singapore'),
            messages: [
              AiChatMessage(
                id: 'm1',
                role: 'user',
                text: 'Singapore Trip',
                createdAt: DateTime(2026, 12, 20),
              ),
            ],
            updatedAt: DateTime(2026, 12, 20, 10, 0),
          ),
        );
        await convRepo.saveConversation(
          kTestUid,
          AiConversation(
            id: 'conv-2',
            userId: kTestUid,
            title: 'Malaysia must visit places',
            planningState: const TravelPlanningState(),
            messages: [
              AiChatMessage(
                id: 'm2',
                role: 'user',
                text: 'Malaysia must visit places',
                createdAt: DateTime(2026, 12, 20),
              ),
            ],
            updatedAt: DateTime(2026, 12, 20, 9, 0),
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(aiConvRepo: convRepo),
            child: const PlanoraApp(),
          ),
        );
        await tester.pumpAndSettle();

        // Open Ask AI -> Conversation History Bottom Sheet
        await tester.tap(find.text('ASK AI'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Conversation history'));
        await tester.pumpAndSettle();

        expect(find.text('CONVERSATIONS (2)'), findsOneWidget);
        // Normal state: NO direct delete IconButton on cards
        expect(find.byTooltip('Delete conversation'), findsNothing);

        // Swipe left on "Singapore Trip" -> reveals red Delete WITHOUT auto-deleting
        await tester.drag(
          find.byKey(const ValueKey('swipeable-conv-conv-1')),
          const Offset(-140, 0),
        );
        await tester.pumpAndSettle();
        expect(find.text('CONVERSATIONS (2)'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('conv-swipe-delete-conv-1')),
          findsOneWidget,
        );

        // Tap Delete -> shows exact Confirmation Dialog
        await tester.tap(find.byKey(const ValueKey('conv-swipe-delete-conv-1')));
        await tester.pumpAndSettle();
        expect(find.text('Delete this conversation?'), findsOneWidget);

        // Cancel preserves conversation
        await tester.tap(find.byKey(const ValueKey('delete-conv-cancel-btn')));
        await tester.pumpAndSettle();
        expect(find.text('CONVERSATIONS (2)'), findsOneWidget);
        expect(find.text('Singapore Trip'), findsOneWidget);

        // Tap Delete again -> Confirm -> deletes conversation & updates count to (1)!
        await tester.tap(find.byKey(const ValueKey('conv-swipe-delete-conv-1')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('delete-conv-confirm-btn')));
        await tester.pumpAndSettle();

        expect(find.text('CONVERSATIONS (1)'), findsOneWidget);
        expect(find.text('Singapore Trip'), findsNothing);
        expect(find.text('Malaysia must visit places'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('5. Native Firebase Google Auth Flow (No Third-Party Verification)', () {
    testWidgets(
      'first-time Google user signs in directly without extra verification email and gets empty Travel Preferences; existing Google user keeps profile intact',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        const brandNewGoogleUser = AppUser(
          uid: 'google-new-uid-99',
          email: 'brandnew@gmail.com',
          displayName: 'Alex Tan',
          emailVerified: true,
        );
        final authRepo = FakeAuthRepository(signedIn: false)
          ..googleSignInUser = brandNewGoogleUser;
        final profileRepo = FakeProfileRepository();

        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(
              authRepo: authRepo,
              profileRepo: profileRepo,
            ),
            child: const PlanoraApp(),
          ),
        );
        await tester.pumpAndSettle();

        // Welcome -> Sign In -> Continue with Google
        await tester.tap(find.byKey(const ValueKey('welcome-login-btn')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Continue with Google'));
        await tester.tap(find.text('Continue with Google'));
        await tester.pumpAndSettle();

        // Trusted verified Google user enters Plan directly (no extra verification screen)
        expect(find.text('Verify your email'), findsNothing);
        expect(find.text('PLAN'), findsOneWidget);

        // New user profile auto-created with Travel Preferences unset (empty)
        final newProfile =
            await profileRepo.fetchLatestProfile(brandNewGoogleUser.uid);
        expect(newProfile, isNotNull);
        expect(newProfile!.displayName, 'Alex Tan');
        expect(newProfile.travelTaste.isEmpty, isTrue);

        // Existing Google user logs in without overwriting existing profile data
        await authRepo.signOut();
        await tester.pumpAndSettle();
        authRepo.googleSignInUser = kTestUser;

        await tester.tap(find.byKey(const ValueKey('welcome-login-btn')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Continue with Google'));
        await tester.tap(find.text('Continue with Google'));
        await tester.pumpAndSettle();

        expect(find.text('PLAN'), findsOneWidget);
        final existingProfile = await profileRepo.fetchLatestProfile(kTestUid);
        expect(existingProfile, isNotNull);
        expect(existingProfile!.homeCity, 'Kuala Lumpur, MY');
        expect(tester.takeException(), isNull);
      },
    );
  });
}
