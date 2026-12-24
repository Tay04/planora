import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:planora/app/app_providers.dart';
import 'package:planora/app/router.dart';
import 'package:planora/core/network/planora_api_client.dart';
import 'package:planora/core/utils/map_launcher.dart';
import 'package:planora/core/utils/planora_image_picker.dart';
import 'package:planora/core/widgets/loading_button.dart';
import 'package:planora/core/widgets/planora_button.dart';
import 'package:planora/core/widgets/planora_image_source_sheet.dart';
import 'package:planora/core/widgets/planora_segmented_bar.dart';
import 'package:planora/core/widgets/planora_user_avatar.dart';
import 'package:planora/features/ask_ai/data/ask_ai_repository.dart';
import 'package:planora/features/ask_ai/data/phase4_tools_repository.dart';
import 'package:planora/features/auth/data/auth_repository.dart';
import 'package:planora/features/expense_tracker/data/fx_invite_repository.dart';
import 'package:planora/features/expense_tracker/domain/expense_models.dart';
import 'package:planora/features/itinerary/presentation/itinerary_edit_screen.dart';
import 'package:planora/features/itinerary/presentation/widgets/itinerary_sheets.dart';
import 'package:planora/features/plan_hub/domain/trip_models.dart';
import 'package:planora/features/profile/domain/user_profile.dart';
import 'package:planora/main.dart';
import 'package:url_launcher/url_launcher.dart';

import 'helpers/test_fakes.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets(
      'WelcomeScreen -> AuthScreen & App Shell contain zero Offline Demo Mode entry points',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final authRepo = FakeAuthRepository(signedIn: false);
    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(authRepo: authRepo),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Unauthenticated user lands on WelcomeScreen first
    expect(find.textContaining('Every journey,'), findsOneWidget);
    expect(find.textContaining('made yours.'), findsOneWidget);
    expect(find.text('Get Started'), findsOneWidget);
    expect(find.text('I Already Have an Account'), findsOneWidget);
    expect(find.text('Continue in Offline Demo Mode'), findsNothing);

    // Tap "Get Started" -> opens AuthScreen directly in Create Account (Sign Up) mode
    await tester.tap(find.byKey(const ValueKey('welcome-get-started-btn')));
    await tester.pumpAndSettle();
    expect(find.text("Let's go\nexplore!"), findsOneWidget);
    expect(find.text('DISPLAY NAME'), findsOneWidget);
    expect(find.text('Create Account'), findsWidgets);

    // Tap Back -> returns to WelcomeScreen
    await tester.tap(find.byKey(const ValueKey('auth-back-to-welcome-btn')));
    await tester.pumpAndSettle();
    expect(find.text('Get Started'), findsOneWidget);

    // Tap "I Already Have an Account" -> opens AuthScreen in Sign In mode (zero Offline Demo Mode)
    await tester.tap(find.byKey(const ValueKey('welcome-login-btn')));
    await tester.pumpAndSettle();
    expect(find.text('Sign In'), findsWidgets);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Continue in Offline Demo Mode'), findsNothing);
    expect(find.text('OFFLINE DEMO & DEFENSE'), findsNothing);

    // Sign in via real auth path -> verify Desktop Sidebar & Profile have zero Demo Mode UI
    authRepo.emitUser(kTestUser);
    await tester.pumpAndSettle();

    expect(find.text('OFFLINE DEMO'), findsNothing);
    expect(find.text('Enable Demo Mode'), findsNothing);
    expect(find.text('OFFLINE DEMO MODE ACTIVE'), findsNothing);

    await tester.tap(find.text('Profile').first);
    await tester.pumpAndSettle();
    expect(find.text('Offline Demo Mode'), findsNothing);
    expect(find.text('Exit Demo Mode'), findsNothing);
    expect(find.text('Sign Out'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'WelcomeScreen renders cleanly on compact mobile viewport with navigation',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final authRepo = FakeAuthRepository(signedIn: false);
    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(authRepo: authRepo),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Every journey,'), findsOneWidget);
    expect(
      find.text(
        'Plan your perfect trip, manage your budget and explore together.',
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('welcome-get-started-btn')), findsOneWidget);
    expect(find.byKey(const ValueKey('welcome-login-btn')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('welcome-get-started-btn')));
    await tester.pumpAndSettle();
    expect(find.text("Let's go\nexplore!"), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('auth-back-to-welcome-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('welcome-get-started-btn')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Mobile compact flow: Plan Hub -> Create Trip -> Add Stop',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Lands on Plan Hub with 4-tab bar
    expect(find.text('PLAN'), findsOneWidget);
    expect(find.text('EXPENSE'), findsOneWidget);
    expect(find.text('ASK AI'), findsOneWidget);
    expect(find.text('PROFILE'), findsOneWidget);
    expect(find.text('Singapore Culinary & Heritage Walk'), findsWidgets);

    // Navigate to standalone New Trip Screen (/plan/new)
    await tester.tap(find.text('New Trip'));
    await tester.pumpAndSettle();
    expect(find.text('Where would you like to go?'), findsOneWidget);
    expect(find.textContaining('Places You Want to Visit'), findsNothing);

    // Search destination & select Penang, Malaysia
    await tester.enterText(
      find.byKey(const ValueKey('new-trip-destination-input')),
      'Penang',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('dest-result-cur-penang')));
    await tester.pumpAndSettle();

    // Progressive disclosure: Duration section + bottom actions appear
    expect(find.text('How long would you like to stay?'), findsOneWidget);
    expect(find.text('Plan with AI'), findsOneWidget);
    expect(find.text('Confirm & Create'), findsOneWidget);

    // Open Duration picker -> switch to Flexible Days -> step to 6 days -> Confirm
    await tester.tap(find.byKey(const ValueKey('new-trip-duration-field')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('flexible-days-toggle')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('flexible-days-plus')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('duration-confirm-btn')));
    await tester.pumpAndSettle();
    expect(find.text('6 days'), findsOneWidget);

    // Confirm & Create -> lands on TripDetailScreen for Penang (clean destination title!)
    await tester.tap(find.byKey(const ValueKey('confirm-create-trip-btn')));
    await tester.pumpAndSettle();

    expect(find.text('Penang'), findsWidgets);

    // Switch to Day 1 tab and add a stop via the new Place Search Bottom Sheet
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('day-tab-1')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('bottom-add-stop-btn')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('place-search-input')),
      'Armenian',
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('place-search-result-place-1')));
    await tester.pumpAndSettle();

    expect(find.text('1. Armenian Street'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Desktop Flutter Web flow: Full-Screen Map, Draggable Sheet & Itinerary Edit Mode',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Sidebar + Plan header visible
    expect(find.text('WORKSPACE'), findsOneWidget);
    expect(find.text('Plan'), findsWidgets);
    expect(find.text('Expense'), findsOneWidget);

    // Open Singapore trip detail
    await tester.tap(find.text('Singapore Culinary & Heritage Walk').first);
    await tester.pumpAndSettle();

    // Full-screen map with Recenter only (NO Route Map Workspace, Hide Map, Walk/Drive, Transit, or Open in Maps!)
    expect(find.text('ROUTE MAP WORKSPACE'), findsNothing);
    expect(find.text('Hide Map'), findsNothing);
    expect(find.text('Walk'), findsNothing);
    expect(find.text('Transit'), findsNothing);
    expect(find.text('Drive'), findsNothing);
    expect(find.byKey(const ValueKey('route-map-open-maps-btn')), findsNothing);
    expect(find.byKey(const ValueKey('route-map-recenter-btn')), findsOneWidget);
    expect(find.text('ITINERARY OVERVIEW'), findsOneWidget);

    // Switch to Day 1 (Sep 22 Tue) and verify stops + Edit Mode (replacing Reorder)
    await tester.tap(find.text('Sep 22 Tue'));
    await tester.pumpAndSettle();
    expect(find.text('1. Little India'), findsOneWidget);
    expect(find.text('BOOKED'), findsOneWidget);
    expect(find.text('Reorder'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('bottom-edit-itinerary-btn')));
    await tester.pumpAndSettle();
    expect(find.text('Edit Itinerary'), findsOneWidget);
    expect(find.byIcon(LucideIcons.arrowLeft), findsOneWidget);
    expect(find.byIcon(LucideIcons.x), findsNothing);
    expect(find.byKey(const ValueKey('edit-mode-save-btn')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Ask AI Empty State, Plan My Trip prefill, Flexible Duration collection & Save to Plans',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Ask AI').first);
    await tester.pumpAndSettle();

    // 1. Brand-new session must have ZERO conversations and NO default Singapore destination
    expect(find.text('No conversations yet'), findsOneWidget);
    expect(find.text('Where would you like to go?'), findsOneWidget);
    expect(find.text('Plan My Trip'), findsOneWidget);
    expect(find.textContaining('Singapore'), findsNothing);

    // 2. Tap "Plan My Trip" -> prefills text, moves cursor to end, does NOT auto-send or create conversation
    await tester.tap(find.text('Plan My Trip'));
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(
      find.byKey(const ValueKey('ask-ai-message-input')),
    );
    expect(field.controller!.text, 'Help me plan a trip. I want to visit ');
    expect(field.controller!.selection.baseOffset, field.controller!.text.length);
    expect(find.text('No conversations yet'), findsOneWidget);

    // 3. Complete destination & send -> creates first conversation and asks Date Mode
    await tester.enterText(
      find.byKey(const ValueKey('ask-ai-message-input')),
      'Help me plan a trip. I want to visit Tokyo',
    );
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();

    expect(find.text('No conversations yet'), findsNothing);
    expect(find.text('How long would you like to stay?'), findsOneWidget);
    expect(find.text('Flexible Days'), findsOneWidget);

    // 4. Toggle Flexible Days on the shared inline picker -> Confirm 5 days
    await tester.tap(find.byKey(const ValueKey('flexible-days-toggle')));
    await tester.pumpAndSettle();
    expect(find.text('5 days · 4 nights'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('duration-confirm-btn')));
    await tester.pumpAndSettle();

    // 5. Provide Group Size ("Me and 2 friends") & Budget ("RM3,000 per person")
    await tester.enterText(
      find.byKey(const ValueKey('ask-ai-message-input')),
      'Me and 2 friends, budget is RM3,000 per person',
    );
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();

    // 6. New user has empty Profile Travel Preferences -> nothing pre-selected -> user picks Food & Culture -> Confirm -> Generates Flexible Itinerary!
    expect(find.text('SELECT TRAVEL INTERESTS'), findsOneWidget);
    expect(find.text('2 SELECTED'), findsNothing);
    await tester.tap(find.text('Food').last);
    await tester.tap(find.text('Culture').last);
    await tester.pumpAndSettle();
    expect(find.text('2 SELECTED'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('confirm-interests-btn')),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.byKey(const ValueKey('confirm-interests-btn')));
    await tester.pumpAndSettle();

    expect(find.text('Tokyo 5-Day Personalized Itinerary'), findsOneWidget);
    expect(find.textContaining('FLEXIBLE · 5 DAYS'), findsOneWidget);
    expect(find.text('Save to Plans (10 Stops)'), findsOneWidget);

    // 7. Save Flexible Duration itinerary to Plans & verify TripDetailScreen uses clean simplified title "Tokyo"
    await tester.scrollUntilVisible(
      find.text('Save to Plans (10 Stops)'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('Save to Plans (10 Stops)'));
    await tester.pumpAndSettle();

    expect(find.text('Tokyo'), findsWidgets);
    expect(find.text('FLEXIBLE · 5 DAYS'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('day-tab-1')));
    await tester.pumpAndSettle();
    expect(find.text('FLEXIBLE DURATION · NO FIXED DATES'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Ask AI shows clear English error + Retry button on API failure (never returns mock data)',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    var attempts = 0;
    final flakyAi = FakeAskAiRepository(
      onSendMessage: ({
        required conversationId,
        required prompt,
        required planningState,
        travelTaste,
        structuredSelection,
        currentRouteCard,
      }) async {
        attempts++;
        if (attempts == 1) {
          throw const ApiException(
            code: 'AI_PROVIDERS_UNAVAILABLE',
            message:
                'AI itinerary providers are temporarily unavailable. Please retry in a moment.',
            retryable: true,
          );
        }
        return AiTurnResult(
          planningState: TravelPlanningState(
            conversationId: conversationId,
            userId: kTestUid,
            destination: 'Tokyo, Japan',
            generationStatus: 'WAITING_FOR_USER',
          ),
          message: AiChatMessage(
            id: 'ai-retry-ok',
            role: 'assistant',
            text:
                'Do you have specific travel dates, or would you prefer a flexible trip duration?',
            createdAt: DateTime.now(),
            uiAction: 'DATE_MODE_SELECTOR',
            provider: 'planning-engine',
          ),
        );
      },
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(askAiRepo: flakyAi),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Ask AI').first);
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('ask-ai-message-input')),
      'I want to visit Tokyo',
    );
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();

    // Displays clear English error + Retry CTA; zero fabricated itinerary
    expect(
      find.text(
        'AI itinerary providers are temporarily unavailable. Please retry in a moment.',
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('ask-ai-retry-btn')), findsOneWidget);
    expect(find.text('Save to Plans'), findsNothing);

    // Tap Retry -> succeeds without duplicating the user message
    await tester.tap(find.byKey(const ValueKey('ask-ai-retry-btn')));
    await tester.pumpAndSettle();

    expect(attempts, 2);
    expect(find.text('How long would you like to stay?'), findsOneWidget);
    expect(find.text('Flexible Days'), findsOneWidget);
    expect(find.byKey(const ValueKey('ask-ai-retry-btn')), findsNothing);
    expect(find.text('I want to visit Tokyo'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Phase 3 flow: Expense Dashboard, fl_chart analytics, 2-decimal Keypad Log & 24h Invite Link',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Expense').first);
    await tester.pumpAndSettle();

    // Verify Expense sticky header ("Expense"), Settings icon on top-right, no inline charts/overview
    expect(find.text('Expense'), findsWidgets);
    expect(find.text('Travel Expense'), findsNothing);
    expect(find.text('Invite'), findsNothing);
    expect(find.byKey(const ValueKey('expense-trip-selector')), findsOneWidget);
    expect(find.text('SPENDING OVERVIEW · SGD'), findsNothing);
    expect(find.text('CATEGORY BREAKDOWN'), findsNothing);
    expect(find.text('GROUP SETTLEMENT'), findsNothing);

    final settingsX = tester
        .getCenter(find.byKey(const ValueKey('expense-settings-btn')))
        .dx;
    final headerTitleX = tester.getCenter(find.text('Expense').last).dx;
    expect(settingsX > headerTitleX, isTrue);

    // Tap "My Spending" -> Overall Spending screen displays charts & removes Group Settlement
    await tester.tap(find.byKey(const ValueKey('my-spending-card')));
    await tester.pumpAndSettle();
    expect(find.text('Overall Spending'), findsOneWidget);
    expect(find.text('MY TOTAL SPENDING'), findsOneWidget);
    expect(find.text('Spending by Category'), findsOneWidget);
    expect(find.text('Daily Spending'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('scope-group-recorded')));
    await tester.pumpAndSettle();
    expect(find.text('TOTAL SHARED SPENDING'), findsOneWidget);
    expect(find.text('GROUP SETTLEMENT'), findsNothing);
    expect(find.text('Leo Kim pays Maya Lin'), findsNothing);

    // Return to Expense screen
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    // Verify Log Expense modal with custom 2-decimal keypad
    await tester.tap(find.text('Log Expense'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('keypad-2')));
    await tester.tap(find.byKey(const ValueKey('keypad-5')));
    await tester.tap(find.byKey(const ValueKey('keypad-.')));
    await tester.tap(find.byKey(const ValueKey('keypad-5')));
    await tester.tap(find.byKey(const ValueKey('keypad-0')));
    await tester.pumpAndSettle();
    expect(find.text('25.50'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'Kaya Toast Breakfast');
    await tester.tap(find.text('Save Expense'));
    await tester.pumpAndSettle();

    expect(find.text('Kaya Toast Breakfast'), findsOneWidget);

    // Verify 24-hour Invite Companions modal via Record Book Settings -> Invite Friends
    await tester.tap(find.byKey(const ValueKey('expense-settings-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-invite-friends-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Generate 24-Hour Invite Link'));
    await tester.pumpAndSettle();
    expect(find.text('ACTIVE · EXPIRES IN 24 HOURS'), findsOneWidget);
    expect(find.text('Copy Invite Link'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'TripDetailScreen handles degenerate 1.4x1.4 resize & narrow 300px viewport without RenderFlex overflow',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Singapore Culinary & Heritage Walk').first);
    await tester.pumpAndSettle();

    // Simulate transient Chrome/Windows degenerate 1.4x1.4px layout frame
    tester.view.physicalSize = const Size(1.4, 1.4);
    await tester.pump();
    expect(tester.takeException(), isNull);

    // Simulate ultra-narrow 300px phone viewport -> Top nav bar (Back | Title | Invite | Settings) fits cleanly with zero overflow
    tester.view.physicalSize = const Size(300, 700);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('trip-detail-back-btn')), findsOneWidget);
    expect(find.byKey(const ValueKey('trip-detail-invite-btn')), findsNothing);
    expect(find.byKey(const ValueKey('trip-detail-settings-btn')), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Restore desktop viewport
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('trip-detail-settings-btn')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'NewTripScreen Desktop Web: Specific Dates calendar range & Plan with AI handoff',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Open New Trip Screen
    await tester.tap(find.text('New Trip'));
    await tester.pumpAndSettle();
    expect(find.text('Where would you like to go?'), findsOneWidget);

    // Search "Japan" -> add Tokyo, Japan
    await tester.enterText(
      find.byKey(const ValueKey('new-trip-destination-input')),
      'Japan',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('dest-result-cur-tokyo')));
    await tester.pumpAndSettle();
    expect(find.text('Tokyo, Japan'), findsOneWidget);

    // Open Specific Dates calendar dialog -> pick Today + 3 days
    await tester.tap(find.byKey(const ValueKey('new-trip-duration-field')));
    await tester.pumpAndSettle();
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day);
    final end = start.add(const Duration(days: 3));
    await tester.tap(
      find.byKey(ValueKey('cal-${start.year}-${start.month}-${start.day}')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(ValueKey('cal-${end.year}-${end.month}-${end.day}')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Confirm · 4 days'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('duration-confirm-btn')));
    await tester.pumpAndSettle();

    // Tap "Plan with AI" -> routes to /ask-ai and starts conversation with Tokyo & dates
    await tester.tap(find.byKey(const ValueKey('plan-with-ai-btn')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Tokyo, Japan'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Plan & Expense Empty States (new user with 0 trips) & Error State separation',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // 1. Empty Trips State (0 trips)
    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(
          extra: [
            tripsStreamProvider
                .overrideWith((ref) => Stream.value(const <Trip>[])),
          ],
        ),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Plan Screen Empty State
    expect(
      find.text('No plans yet? Let Planora do the planning.'),
      findsOneWidget,
    );
    expect(
      find.text('Already have an itinerary? Let Planora help you refine it.'),
      findsOneWidget,
    );
    expect(find.text('Enter Destination & Create Trip'), findsOneWidget);

    // Tap CTA -> navigates to NewTripScreen (/plan/new)
    await tester.tap(find.text('Enter Destination & Create Trip'));
    await tester.pumpAndSettle();
    expect(find.text('Where would you like to go?'), findsOneWidget);

    // Back -> switch to Expense tab -> verify Expense Empty State
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Expense').first);
    await tester.pumpAndSettle();

    expect(find.text('Every great journey starts with a plan.'), findsOneWidget);
    expect(
      find.text(
        'Create your first trip to start managing your travel budget and tracking expenses.',
      ),
      findsOneWidget,
    );
    expect(find.text('Create My First Trip'), findsOneWidget);

    // Tap CTA -> navigates to NewTripScreen (/plan/new)
    await tester.tap(find.text('Create My First Trip'));
    await tester.pumpAndSettle();
    expect(find.text('Where would you like to go?'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Plan & Expense Error State is distinct from Empty State and offers Retry',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(
          extra: [
            tripsStreamProvider.overrideWith(
              (ref) => Stream<List<Trip>>.error(
                'Firestore query failed: index building',
              ),
            ),
          ],
        ),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Unable to load your trips'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(
      find.text('No plans yet? Let Planora do the planning.'),
      findsNothing,
    );

    await tester.tap(find.text('Expense').first);
    await tester.pumpAndSettle();
    expect(find.text('Unable to load your trips'), findsOneWidget);
    expect(find.text('Every great journey starts with a plan.'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Overview card order & currency symbol are accurate; PlanScreen has no Edit Title; AI assists existing trip without duplicating',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    // PlanScreen must NOT show "Edit trip title" buttons
    expect(find.byTooltip('Edit trip title'), findsNothing);

    // 1. Create a Penang trip via Confirm & Create (MYR currency, 0 stops, non-AI)
    await tester.tap(find.text('New Trip'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('new-trip-destination-input')),
      'Penang',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('dest-result-cur-penang')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('new-trip-duration-field')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('flexible-days-toggle')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('duration-confirm-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirm-create-trip-btn')));
    await tester.pumpAndSettle();

    // 2. Verify Overview order: 1. Created with Planora AI -> 2. Budget -> 3. Travel Expense
    final aiFinder = find.byKey(const ValueKey('overview-planora-ai-card'));
    final budgetFinder = find.byKey(const ValueKey('overview-budget-card'));
    final expenseFinder =
        find.byKey(const ValueKey('overview-travel-expense-card'));
    expect(aiFinder, findsOneWidget);
    expect(budgetFinder, findsOneWidget);
    expect(expenseFinder, findsOneWidget);

    final aiY = tester.getTopLeft(aiFinder).dy;
    final budgetY = tester.getTopLeft(budgetFinder).dy;
    final expenseY = tester.getTopLeft(expenseFinder).dy;
    expect(aiY < budgetY, isTrue);
    expect(budgetY < expenseY, isTrue);

    // Verify MYR uses "RM" symbol and blank manual trip defaults to RM 0 (zero preset 450)
    expect(find.text('Trip Budget (MYR)'), findsOneWidget);
    expect(find.text('RM 0.00 left'), findsOneWidget);
    expect(find.textContaining('450'), findsNothing);

    // 3. Verify Penang (1-person Solo Trip) opens Overall Spending in My Spending only (Shared Spending hidden)
    await tester.ensureVisible(expenseFinder);
    await tester.pumpAndSettle();
    await tester.tap(expenseFinder);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('my-spending-card')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('scope-group-recorded')), findsNothing);
    expect(find.text('MY TOTAL SPENDING'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    // 4. Open the Penang trip -> tap "Created with Planora AI" -> Trip-linked Ask AI flow
    await tester.tap(find.text('Plan').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Penang').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('overview-planora-ai-card')));
    await tester.pumpAndSettle();

    // Verify linked trip pill & pre-hydrated welcome message (zero re-asking!)
    expect(find.byKey(const ValueKey('ask-ai-linked-trip-pill')), findsOneWidget);
    expect(find.text('Recommend must-do activities for this trip'), findsOneWidget);

    // Tap recommendation chip -> shows 2-part search options confirmation card
    await tester.tap(find.text('Recommend must-do activities for this trip'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('trip-search-options-card')), findsOneWidget);

    // Select an experience & "Schedule into my itinerary" -> Confirm
    await tester.tap(find.byKey(const ValueKey('trip-exp-opt-0')));
    await tester.tap(find.byKey(const ValueKey('trip-action-opt-SCHEDULE')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('trip-search-confirm-btn')));
    await tester.pumpAndSettle();

    // Confirm applying stops directly to existing "Penang" trip (select all first!)
    final selectAllBtn = find.byKey(const ValueKey('ai-route-select-all-btn'));
    await tester.scrollUntilVisible(
      selectAllBtn,
      -200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.ensureVisible(selectAllBtn);
    await tester.pumpAndSettle();
    await tester.tap(selectAllBtn);
    await tester.pumpAndSettle();

    final applyBtn = find.byKey(const ValueKey('ai-route-apply-btn'));
    await tester.scrollUntilVisible(
      applyBtn,
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.ensureVisible(applyBtn);
    await tester.pumpAndSettle();
    expect(find.textContaining('Penang'), findsWidgets);
    await tester.tap(applyBtn);
    await tester.pumpAndSettle();

    // Added badge shown on applied stops & linked trip pill navigates to the SAME Penang trip
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('ai-route-stop-added-0')),
      -200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.byKey(const ValueKey('ai-route-stop-added-0')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ask-ai-linked-trip-pill')));
    await tester.pumpAndSettle();

    // Back on TripDetailScreen for the SAME Penang trip with 10 stops added
    expect(find.text('Penang'), findsWidgets);
    expect(find.text('Penang · 10 places'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Record Book Settings (Privacy Toggle & Invite Friends) & Overall Spending analytics screens',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('EXPENSE'));
    await tester.pumpAndSettle();

    // 1. Tap top-right Settings Icon -> Record Book Settings
    await tester.tap(find.byKey(const ValueKey('expense-settings-btn')));
    await tester.pumpAndSettle();
    expect(find.text('Record Book Settings'), findsOneWidget);
    expect(find.text('Recording Currency'), findsOneWidget);
    expect(find.text('Settlement Currency'), findsOneWidget);
    expect(find.text('Privacy Settings'), findsNothing);
    expect(find.text('Share Personal Spending with Members'), findsNothing);
    expect(find.text('Invite Friends'), findsOneWidget);

    // Tap Invite Friends -> opens 24-hour Invite Companions Bottom Sheet (no AlertDialog, no X close button)
    await tester.tap(find.byKey(const ValueKey('settings-invite-friends-btn')));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byKey(const ValueKey('invite-companions-sheet')), findsOneWidget);
    expect(find.byKey(const ValueKey('invite-companions-drag-handle')), findsOneWidget);
    expect(find.byIcon(LucideIcons.x), findsNothing);
    await tester.tap(find.text('Generate 24-Hour Invite Link'));
    await tester.pumpAndSettle();
    expect(find.text('ACTIVE · EXPIRES IN 24 HOURS'), findsOneWidget);
    expect(find.text('Copy Invite Link'), findsOneWidget);
    // Dismiss bottom sheet by swiping down
    await tester.drag(
      find.byKey(const ValueKey('invite-companions-drag-handle')),
      const Offset(0, 420),
    );
    await tester.pumpAndSettle();

    // Navigate back to Expense Screen
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    // 2. Tap "My Spending" card -> Overall Spending Screen
    await tester.tap(find.byKey(const ValueKey('my-spending-card')));
    await tester.pumpAndSettle();
    expect(find.text('Overall Spending'), findsOneWidget);
    expect(find.text('MY TOTAL SPENDING'), findsOneWidget);
    expect(find.text('Budget vs. Actual Spending'), findsOneWidget);
    expect(find.text('MY REMAINING BUDGET'), findsOneWidget);
    expect(find.text('Spending by Category'), findsOneWidget);
    expect(find.text('Daily Spending'), findsOneWidget);
    expect(find.text('Top Spending'), findsOneWidget);

    // Switch scope to Shared Spending and verify zero exceptions
    await tester.tap(find.byKey(const ValueKey('scope-group-recorded')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'ExpenseScreen rapid trip switching on Desktop Web (Dialog) & PlanScreen Create removal regression',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Verify "Create" button is removed from PlanScreen while "New Trip" remains
    expect(find.text('New Trip'), findsOneWidget);
    expect(find.text('Create'), findsNothing);

    // Navigate to Expense tab on Desktop Rail
    await tester.tap(find.text('Expense').first);
    await tester.pumpAndSettle();

    // Verify initial newest trip (Singapore) and its real expenses load
    expect(find.byKey(const ValueKey('expense-trip-selector')), findsOneWidget);
    expect(find.text('Singapore Culinary & Heritage Walk'), findsOneWidget);
    expect(find.text('Maxwell Hainanese Chicken Rice & Kopi'), findsOneWidget);

    Future<void> switchTrip(String tripId) async {
      await tester.tap(find.byKey(const ValueKey('expense-trip-selector')));
      await tester.pumpAndSettle();
      final itemFinder = find.byKey(ValueKey('trip-picker-item-$tripId'));
      expect(itemFinder, findsOneWidget);
      await tester.tap(itemFinder);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    await switchTrip('trip-kyoto-2026');
    expect(find.byKey(const ValueKey('expense-trip-selector')), findsOneWidget);
    expect(find.text('Kyoto Autumn Slow Escape'), findsOneWidget);
    expect(find.text('Maxwell Hainanese Chicken Rice & Kopi'), findsNothing);
    expect(find.text('Log your first expense'), findsOneWidget);

    await switchTrip('trip-klg-2026');
    expect(find.text('Klang Heritage Food Walk'), findsOneWidget);
    expect(find.text('Maxwell Hainanese Chicken Rice & Kopi'), findsNothing);

    await switchTrip('trip-sg-2026');
    expect(find.text('Singapore Culinary & Heritage Walk'), findsOneWidget);
    expect(find.text('Maxwell Hainanese Chicken Rice & Kopi'), findsOneWidget);

    await switchTrip('trip-kyoto-2026');
    expect(find.text('Kyoto Autumn Slow Escape'), findsOneWidget);
    expect(find.text('Maxwell Hainanese Chicken Rice & Kopi'), findsNothing);

    await switchTrip('trip-sg-2026');
    expect(find.text('Singapore Culinary & Heritage Walk'), findsOneWidget);
    expect(find.text('Maxwell Hainanese Chicken Rice & Kopi'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'ExpenseScreen rapid trip switching on Mobile (Bottom Sheet) without lifecycle assertions',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('New Trip'), findsOneWidget);
    expect(find.text('Create'), findsNothing);

    await tester.tap(find.text('EXPENSE'));
    await tester.pumpAndSettle();
    expect(find.text('Singapore Culinary & Heritage Walk'), findsOneWidget);

    for (final target in [
      ('trip-kyoto-2026', 'Kyoto Autumn Slow Escape', false),
      ('trip-klg-2026', 'Klang Heritage Food Walk', false),
      ('trip-sg-2026', 'Singapore Culinary & Heritage Walk', true),
    ]) {
      await tester.tap(find.byKey(const ValueKey('expense-trip-selector')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('trip-picker-item-${target.$1}')));
      await tester.pumpAndSettle();
      expect(find.text(target.$2), findsOneWidget);
      if (target.$3) {
        expect(find.text('Maxwell Hainanese Chicken Rice & Kopi'), findsOneWidget);
      } else {
        expect(find.text('Maxwell Hainanese Chicken Rice & Kopi'), findsNothing);
      }
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets(
      'Trip Budget: blank manual trip defaults to RM 0, tapping Trip Budget opens Edit Budget Dialog, validates, saves & syncs across Plan and Expense',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    // 1. Create a new blank trip WITHOUT AI (Penang, MYR)
    await tester.tap(find.text('New Trip'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('new-trip-destination-input')),
      'Penang',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('dest-result-cur-penang')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('new-trip-duration-field')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('flexible-days-toggle')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('duration-confirm-btn')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('confirm-create-trip-btn')));
    await tester.pumpAndSettle();

    // Verify blank MYR trip starts at RM 0 / RM 0.00 left (never RM 450)
    expect(find.text('Trip Budget (MYR)'), findsOneWidget);
    expect(find.text('RM 0.00 left'), findsOneWidget);
    expect(find.textContaining('450'), findsNothing);

    // 2. Tap "Trip Budget" card -> opens Edit Trip Budget Dialog (stays on Plan, not Expense)
    await tester.tap(find.byKey(const ValueKey('overview-budget-card')));
    await tester.pumpAndSettle();
    expect(find.text('Edit Trip Budget'), findsOneWidget);
    expect(find.byKey(const ValueKey('edit-trip-budget-input')), findsOneWidget);

    // 3. Validate empty & negative input, then test Cancel
    await tester.tap(find.byKey(const ValueKey('edit-trip-budget-save')));
    await tester.pumpAndSettle();
    expect(find.text('Please enter a budget amount.'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('edit-trip-budget-input')),
      '-250',
    );
    await tester.tap(find.byKey(const ValueKey('edit-trip-budget-save')));
    await tester.pumpAndSettle();
    expect(find.text('Budget amount cannot be negative.'), findsOneWidget);

    // Dismiss bottom sheet by swiping down (no Cancel button; unsaved edits must not apply)
    await tester.drag(
      find.byKey(const ValueKey('edit-budget-drag-handle')),
      const Offset(0, 420),
    );
    await tester.pumpAndSettle();
    expect(find.text('Edit Trip Budget'), findsNothing);
    expect(find.text('RM 0.00 left'), findsOneWidget);

    // 4. Re-open Edit Budget Dialog, enter 1500.50 & Save
    await tester.tap(find.byKey(const ValueKey('overview-budget-card')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('edit-trip-budget-input')),
      '1500.50',
    );
    await tester.tap(find.byKey(const ValueKey('edit-trip-budget-save')));
    await tester.pumpAndSettle();

    expect(find.text('RM 1,500.50 left'), findsOneWidget);

    // Let the floating toast dismiss cleanly before tapping below it
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();

    // 5. Open Expense -> Overall Spending and verify real-time sync + edit from Expense too
    await tester.ensureVisible(find.text('Open Expense Tracker'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open Expense Tracker'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('my-spending-card')));
    await tester.pumpAndSettle();
    expect(find.text('RM 1,500.50'), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('overall-edit-budget-tile')));
    await tester.pumpAndSettle();
    expect(find.text('Edit Trip Budget'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('edit-trip-budget-input')),
      '2000',
    );
    await tester.tap(find.byKey(const ValueKey('edit-trip-budget-save')));
    await tester.pumpAndSettle();
    expect(find.text('RM 2,000.00'), findsWidgets);

    // 6. Navigate back to Plan -> open Singapore trip (with S$175.50 spent)
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Plan').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Singapore Culinary & Heritage Walk').first);
    await tester.pumpAndSettle();

    // Expand draggable sheet from half -> full so overview cards are clear of the fixed bottom bar
    await tester.tap(find.byKey(const ValueKey('itinerary-sheet-drag-handle')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('overview-budget-card')));
    await tester.pumpAndSettle();
    expect(find.text('Edit Trip Budget'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('edit-trip-budget-input')),
      '1000',
    );
    await tester.tap(find.byKey(const ValueKey('edit-trip-budget-save')));
    await tester.pumpAndSettle();
    expect(find.text('S\$859.50 left'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Location Navigation: stop & route map buttons launch verified coordinates and display clear English error on launch failure',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.reset();
      MapLauncher.debugLaunchOverride = null;
      MapLauncher.debugCanLaunchOverride = null;
    });

    final launchedUris = <Uri>[];
    var shouldSucceed = true;
    MapLauncher.debugLaunchOverride = (
      Uri uri, {
      LaunchMode mode = LaunchMode.platformDefault,
      String? webOnlyWindowName,
    }) async {
      launchedUris.add(uri);
      return shouldSucceed;
    };

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Open Singapore trip -> Day 1 (Sep 22 Tue)
    await tester.tap(find.text('Singapore Culinary & Heritage Walk').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sep 22 Tue'));
    await tester.pumpAndSettle();

    // 1. Tap Navigation button on Little India (stop-1: 1.3066, 103.8518)
    await tester.tap(find.byKey(const ValueKey('stop-navigate-btn-stop-1')));
    await tester.pumpAndSettle();
    expect(launchedUris, isNotEmpty);
    expect(
      launchedUris.last.queryParameters['destination'],
      '1.306600,103.851800',
    );
    expect(launchedUris.last.queryParameters['travelmode'], 'walking');

    // 2. Verify Walk/Drive, Transit & Open in Maps are removed from map controls while Recenter remains
    expect(find.text('Walk'), findsNothing);
    expect(find.text('Drive'), findsNothing);
    expect(find.text('Transit'), findsNothing);
    expect(find.byKey(const ValueKey('route-map-open-maps-btn')), findsNothing);
    expect(find.byKey(const ValueKey('route-map-recenter-btn')), findsOneWidget);

    // 3. Simulate platform launch failure -> verify clear English SnackBar appears
    shouldSucceed = false;
    await tester.tap(find.byKey(const ValueKey('stop-navigate-btn-stop-1')));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Unable to open'),
      findsOneWidget,
    );
    expect(find.text('Open Maps'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Invite deep link preserves token across AuthScreen and auto-joins trip after sign-in',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final authRepo = FakeAuthRepository(signedIn: false);
    final container = ProviderContainer(
      overrides: createPlanoraTestOverrides(authRepo: authRepo),
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Simulate opening an invite deep link while signed out
    container.read(planoraRouterProvider).go('/invite/invite-token-2026');
    await tester.pumpAndSettle();

    // Redirected to AuthScreen with pending-invite banner visible
    expect(find.byKey(const ValueKey('auth-pending-invite-banner')), findsOneWidget);
    expect(
      find.textContaining('invited to join a collaborative trip'),
      findsOneWidget,
    );

    // Sign in -> automatically resumes /invite/invite-token-2026
    authRepo.emitUser(kTestUser);
    await tester.pumpAndSettle();

    expect(
      find.text('Joined "Singapore Culinary & Heritage Walk"'),
      findsOneWidget,
    );

    // Tap "Open Trip" -> lands directly on TripDetailScreen with empty GoRouter stack
    await tester.tap(find.text('Open Trip'));
    await tester.pumpAndSettle();
    expect(find.text('ITINERARY OVERVIEW'), findsOneWidget);

    // Tap top-left Back Button -> must safely return to Main Plan Screen showing the joined trip
    await tester.tap(find.byKey(const ValueKey('trip-detail-back-btn')));
    await tester.pumpAndSettle();
    expect(find.text('New Trip'), findsOneWidget);
    expect(find.text('Singapore Culinary & Heritage Walk'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Phase 4 flow: 6-step Travel Preferences wizard, Parse Link, Itinerary Judge & zero sample-demo vision buttons',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    // 1. 6-Step Travel Preferences Wizard from Profile
    await tester.tap(find.text('Profile').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('profile-travel-taste-card')));
    await tester.pumpAndSettle();

    expect(find.text('STEP 1 OF 6 · COMPANIONS'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('taste-opt-Partner / Couple')));
    await tester.pumpAndSettle();
    for (int s = 0; s < 4; s++) {
      await tester.tap(find.byKey(const ValueKey('taste-next-btn')));
      await tester.pumpAndSettle();
    }
    expect(find.text('STEP 5 OF 6 · SPECIAL NEEDS'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('taste-opt-Halal-Friendly')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('taste-next-btn')));
    await tester.pumpAndSettle();

    expect(find.text('AI PERSONALIZATION ACTIVE'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('taste-save-btn')));
    await tester.pumpAndSettle();

    expect(find.text('PARTNER / COUPLE'), findsWidgets);

    // 2. Verify Expense screen removes AI Log button & keeps Log Expense primary CTA
    await tester.tap(find.text('Expense').first);
    await tester.pumpAndSettle();
    expect(find.text('AI Log'), findsNothing);
    expect(find.text('Log Expense'), findsOneWidget);

    // 3. Ask AI -> Parse Travel Link / Notes opens as a draggable Bottom Sheet
    await tester.tap(find.text('Ask AI').first);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('ask-ai-parse-link-btn')));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byKey(const ValueKey('parse-link-bottom-sheet')), findsOneWidget);
    expect(find.byKey(const ValueKey('parse-link-drag-handle')), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('parse-link-url-input')),
      'https://example.com/singapore-3-day-itinerary',
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('parse-link-extract-btn')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('parse-link-extract-btn')));
    await tester.pumpAndSettle();
    expect(find.text('Add 3 Stops'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('parse-link-import-btn')));
    await tester.pumpAndSettle();

    // 4. Plan -> TripDetailScreen -> Overview keeps daily summary (Parse Link & Judge Route removed from Overview)
    await tester.tap(find.text('Plan').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Singapore Culinary & Heritage Walk').first);
    await tester.pumpAndSettle();

    expect(find.text('ITINERARY OVERVIEW'), findsOneWidget);
    expect(find.byKey(const ValueKey('trip-parse-link-btn')), findsNothing);
    expect(find.byKey(const ValueKey('trip-judge-route-btn')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Mobile Ask AI Conversations sheet scrolls cleanly with 8 conversations (zero bottom overflow)',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final seededConversations = List.generate(
      8,
      (i) => AiConversation(
        id: 'conv-$i',
        userId: kTestUid,
        title: 'Trip Conversation ${i + 1} — Destination Plan',
        planningState: TravelPlanningState.empty(
          conversationId: 'conv-$i',
          userId: kTestUid,
        ),
        messages: const [],
        updatedAt: DateTime(2026, 12, 10 - i),
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(
          aiConvRepo: FakeAiConversationRepository(
            initial: {kTestUid: seededConversations},
          ),
        ),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Switch to Ask AI tab
    await tester.tap(find.text('ASK AI'));
    await tester.pumpAndSettle();

    // Open mobile Conversations bottom sheet
    await tester.tap(find.byTooltip('Conversation history'));
    await tester.pumpAndSettle();

    // Header and first item visible with zero RenderFlex overflow
    expect(find.text('CONVERSATIONS (8)'), findsOneWidget);
    expect(find.text('Trip Conversation 1 — Destination Plan'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Scroll list inside sheet to verify 8th conversation is reachable
    await tester.scrollUntilVisible(
      find.text('Trip Conversation 8 — Destination Plan'),
      150,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    expect(find.text('Trip Conversation 8 — Destination Plan'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Ask AI Refine Preferences -> Profile navigation, Travellers card, Profile Interests prefill, Follow-up & Stop thumbnails',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final profileRepo = FakeProfileRepository();
    int turn = 0;
    int recommendCalls = 0;
    AiRouteCard? receivedRouteCardInFollowUp;
    TravelTaste? refreshedTasteAfterProfileSave;

    final customAi = FakeAskAiRepository(
      onSendMessage: ({
        required conversationId,
        required prompt,
        required planningState,
        travelTaste,
        structuredSelection,
        currentRouteCard,
      }) async {
        turn++;
        // Turn 1 & Turn 2 (after saving Profile -> Travel Preferences): Recommend Destinations
        if (structuredSelection?['destinationAction'] == 'RECOMMEND') {
          recommendCalls++;
          if (recommendCalls == 1) {
            return AiTurnResult(
              planningState: planningState.copyWith(
                recommendedDestinations: const ['Kyoto, Japan', 'Penang, Malaysia'],
              ),
              message: AiChatMessage(
                id: 'ai-rec-$turn',
                role: 'assistant',
                text: 'Here are personalized destination picks matching your travel preferences.',
                createdAt: DateTime.now(),
                uiAction: 'DESTINATION_RECOMMENDATIONS',
                destinationRecommendations: const [
                  AiDestinationRecommendation(
                    city: 'Kyoto',
                    country: 'Japan',
                    countryCode: 'JP',
                    destinationCurrency: 'JPY',
                    lat: 35.0116,
                    lng: 135.7681,
                    interestTags: ['Culture', 'Food'],
                    highlights: ['Historic temple alleys', 'Seasonal markets'],
                    whyRecommended:
                        'Matches your love for Heritage Walks and Local Food.',
                    popularAttractions: ['Fushimi Inari Taisha', 'Nishiki Market'],
                    bestTimeToVisit: 'March-May or October-November',
                    estimatedBudgetRange:
                        r'Approx. US$95-145 / person / day (est.)',
                  ),
                ],
              ),
            );
          }

          // Refreshed recommendations after user saved Profile -> Travel Preferences!
          refreshedTasteAfterProfileSave = travelTaste;
          return AiTurnResult(
            planningState: planningState,
            message: AiChatMessage(
              id: 'ai-rec-refreshed-$turn',
              role: 'assistant',
              text: 'Updated recommendations using your latest Profile Travel Preferences.',
              createdAt: DateTime.now(),
              uiAction: 'DESTINATION_RECOMMENDATIONS',
              destinationRecommendations: const [
                AiDestinationRecommendation(
                  city: 'Kanazawa',
                  country: 'Japan',
                  countryCode: 'JP',
                  destinationCurrency: 'JPY',
                  lat: 36.5613,
                  lng: 136.6562,
                  interestTags: ['Culture', 'Food'],
                  highlights: ['Kenroku-en Garden', 'Omicho Seafood Market'],
                  whyRecommended: 'Tailored to your updated Profile preferences.',
                  popularAttractions: ['Kenroku-en', 'Higashi Chaya'],
                  bestTimeToVisit: 'April-May or October-November',
                ),
              ],
            ),
          );
        }

        // Turn 3: User selected destination -> Group Size card
        if (structuredSelection?['selectedDestination'] != null) {
          return AiTurnResult(
            planningState: TravelPlanningState(
              conversationId: conversationId,
              userId: kTestUid,
              destination: 'Kanazawa, Japan',
              countryCode: 'JP',
              destinationCurrency: 'JPY',
              destinationLat: 36.5613,
              destinationLng: 136.6562,
              currentQuestion: 'groupSize',
              generationStatus: 'WAITING_FOR_USER',
            ),
            message: AiChatMessage(
              id: 'ai-group-$turn',
              role: 'assistant',
              text: 'How many people will be travelling?',
              createdAt: DateTime.now(),
              uiAction: 'GROUP_SIZE_SELECTOR',
              prefillHint: const AiPrefillHint(
                source: 'PROFILE',
                reason: 'Companion type from your Profile Travel Preferences.',
                suggestedCompanionLabel: 'Partner / Couple',
              ),
            ),
          );
        }

        // Turn 4: Confirmed Group Size -> Travel Interests with Profile prefill
        if (structuredSelection?['groupSize'] != null) {
          return AiTurnResult(
            planningState: TravelPlanningState(
              conversationId: conversationId,
              userId: kTestUid,
              destination: 'Kanazawa, Japan',
              countryCode: 'JP',
              destinationCurrency: 'JPY',
              groupSize: (structuredSelection?['groupSize'] as int?) ?? 2,
              currentQuestion: 'travelInterests',
              generationStatus: 'WAITING_FOR_USER',
            ),
            message: AiChatMessage(
              id: 'ai-interests-$turn',
              role: 'assistant',
              text: 'What are your travel interests?',
              createdAt: DateTime.now(),
              uiAction: 'TRAVEL_INTERESTS_SELECTOR',
              prefillHint: const AiPrefillHint(
                source: 'PROFILE',
                reason:
                    'Pre-selected from your Profile Travel Preferences (Local Food, Heritage Walks).',
                suggestedInterests: ['Food', 'Culture'],
                suggestedSpecialNeeds: ['Halal-Friendly'],
              ),
            ),
          );
        }

        // Turn 5: Confirmed Travel Interests -> Generated itinerary with 5+ stops/day & follow-up chips
        if (structuredSelection?['travelInterests'] != null) {
          final stops = List.generate(
            12,
            (i) => AiStopDraft(
              dayIndex: (i ~/ 6) + 1,
              title: 'Kanazawa Stop ${i + 1}',
              category: i.isEven ? 'Culture' : 'Food',
              startTime: '0${9 + (i % 6)}:00',
              endTime: '1${0 + (i % 6)}:00',
              note: 'Verified local highlight in Kanazawa.',
              address: 'Kanazawa, Japan',
              lat: 36.5613,
              lng: 136.6562,
              estimatedCostMinor: 120000,
              estimatedCostUsd: 8,
            ),
          );
          return AiTurnResult(
            planningState: TravelPlanningState(
              conversationId: conversationId,
              userId: kTestUid,
              destination: 'Kanazawa, Japan',
              countryCode: 'JP',
              destinationCurrency: 'JPY',
              travelDateMode: 'FLEXIBLE_DURATION',
              tripDuration: 2,
              groupSize: 2,
              budgetAmount: 5000,
              budgetCurrency: 'MYR',
              travelInterests: const ['Food', 'Culture'],
              generationStatus: 'COMPLETED',
            ),
            message: AiChatMessage(
              id: 'ai-plan-$turn',
              role: 'assistant',
              text: 'Your personalized 2-day itinerary for Kanazawa, Japan is ready.',
              createdAt: DateTime.now(),
              provider: 'gemini-2.5-flash',
              suggestions: const [
                'Adjust daily pacing',
                'Modify budget or interests',
              ],
              routeCard: AiRouteCard(
                title: 'Kanazawa Heritage & Food Journey',
                city: 'Kanazawa',
                country: 'Japan',
                countryCode: 'JP',
                travelDateMode: TravelDateMode.flexibleDuration,
                tripDuration: 2,
                days: 2,
                currency: 'JPY',
                totalEstimatedBudgetMinor: 1440000,
                highlights: const ['Culture', 'Food'],
                stops: stops,
              ),
            ),
          );
        }

        // Turn 6: Post-itinerary follow-up suggestion tap -> receives currentRouteCard & responds!
        receivedRouteCardInFollowUp = currentRouteCard;
        return AiTurnResult(
          planningState: planningState,
          message: AiChatMessage(
            id: 'ai-followup-$turn',
            role: 'assistant',
            text: 'Here is a calmer pacing option with longer cafe breaks between stops.',
            createdAt: DateTime.now(),
            provider: 'gemini-2.5-flash',
          ),
        );
      },
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(
          profileRepo: profileRepo,
          askAiRepo: customAi,
          aiConvRepo: FakeAiConversationRepository(),
        ),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Ask AI').first);
    await tester.pumpAndSettle();

    // 1. Tap "Recommend Destinations" on empty state -> renders Destination Recommendation Cards
    await tester.tap(find.byKey(const ValueKey('empty-recommend-destinations-btn')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('dest-rec-card-kyoto')), findsOneWidget);
    expect(find.byKey(const ValueKey('refine-preferences-btn')), findsOneWidget);

    // 2. Tap "Refine Preferences" -> navigates directly to Profile -> Travel Preferences!
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('refine-preferences-btn')),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.byKey(const ValueKey('refine-preferences-btn')));
    await tester.pumpAndSettle();

    expect(find.text('Travel Preferences'), findsOneWidget);
    expect(find.text('Friends'), findsOneWidget);
    expect(find.text('Multi-Gen Group'), findsNothing);

    // New users start with empty preferences -> select BOTH Friends & Solo on Step 1!
    await tester.tap(find.byKey(const ValueKey('taste-opt-Friends')));
    await tester.tap(find.byKey(const ValueKey('taste-opt-Solo')));
    await tester.pumpAndSettle();

    // Step 2: select Local Food & Heritage Walks -> then advance through remaining steps & Save!
    await tester.tap(find.byKey(const ValueKey('taste-next-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('taste-opt-Local Food')));
    await tester.tap(find.byKey(const ValueKey('taste-opt-Heritage Walks')));
    await tester.pumpAndSettle();
    for (int step = 0; step < 4; step++) {
      await tester.tap(find.byKey(const ValueKey('taste-next-btn')));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byKey(const ValueKey('taste-save-btn')));
    await tester.pumpAndSettle();

    expect(recommendCalls, 2);
    expect(refreshedTasteAfterProfileSave, isNotNull);
    expect(
      refreshedTasteAfterProfileSave!.companions,
      containsAll(['Friends', 'Solo']),
    );
    expect(find.byKey(const ValueKey('select-dest-kanazawa')), findsOneWidget);

    // 3. Select Kanazawa -> Travellers card syncs BOTH Friends & Solo from latest Profile + Dropdown + Validation!
    await tester.ensureVisible(
      find.byKey(const ValueKey('select-dest-kanazawa')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('select-dest-kanazawa')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(
      find.byKey(const ValueKey('group-size-confirm-btn')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Solo'), findsOneWidget);
    expect(find.text('Partner / Couple'), findsOneWidget);
    expect(find.text('Friends'), findsOneWidget);
    expect(find.text('Family with Kids'), findsOneWidget);
    expect(find.text('Solo & Friends'), findsNothing);
    expect(find.text('Multi-Gen Group'), findsNothing);
    // BOTH Friends & Solo are marked as coming from Profile!
    expect(
      find.byKey(const ValueKey('companion-profile-badge-Friends')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('companion-profile-badge-Solo')),
      findsOneWidget,
    );
    expect(find.text('AI PRE-SELECTED FROM YOUR PROFILE'), findsOneWidget);
    expect(find.text('1 Traveller'), findsOneWidget);

    // Initially Friends is selected with 1 Traveller (< 2) -> Confirm MUST be disabled!
    expect(
      tester
          .widget<PlanoraButton>(
            find.byKey(const ValueKey('group-size-confirm-btn')),
          )
          .onPressed,
      isNull,
    );

    // Tapping Solo (ALSO saved in Profile!) MUST keep "AI PRE-SELECTED FROM YOUR PROFILE" (NOT Customized!) and enable Confirm for 1 adult!
    await tester.tap(find.byKey(const ValueKey('companion-chip-Solo')));
    await tester.pumpAndSettle();
    expect(find.text('AI PRE-SELECTED FROM YOUR PROFILE'), findsOneWidget);
    expect(
      find.text('CUSTOMIZED FOR THIS TRIP · PROFILE UNCHANGED'),
      findsNothing,
    );
    expect(
      tester
          .widget<PlanoraButton>(
            find.byKey(const ValueKey('group-size-confirm-btn')),
          )
          .onPressed,
      isNotNull,
    );

    // Open Travellers dropdown -> shows Adults & Children with +/- controls
    await tester.tap(find.byKey(const ValueKey('travellers-dropdown-trigger')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('travellers-dropdown-panel')), findsOneWidget);
    expect(find.text('Adults'), findsOneWidget);
    expect(find.text('Children'), findsOneWidget);

    // Increase Adults to 2 while Solo -> Confirm MUST disable (Solo requires exactly 1 adult)
    await tester.tap(find.byKey(const ValueKey('travellers-adults-plus')));
    await tester.pumpAndSettle();
    expect(find.text('2 Travellers'), findsOneWidget);
    expect(
      tester
          .widget<PlanoraButton>(
            find.byKey(const ValueKey('group-size-confirm-btn')),
          )
          .onPressed,
      isNull,
    );

    // Switch to Family with Kids (NOT in Profile!) -> shows Customized banner, and with 0 children Confirm MUST stay disabled!
    await tester.tap(
      find.byKey(const ValueKey('companion-chip-Family with Kids')),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('CUSTOMIZED FOR THIS TRIP · PROFILE UNCHANGED'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<PlanoraButton>(
            find.byKey(const ValueKey('group-size-confirm-btn')),
          )
          .onPressed,
      isNull,
    );

    // Add 1 Child -> 2 Adults + 1 Child = 3 Travellers -> Family with Kids is now VALID -> Confirm ENABLED!
    await tester.ensureVisible(
      find.byKey(const ValueKey('travellers-children-plus')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('travellers-children-plus')));
    await tester.pumpAndSettle();
    expect(find.text('Confirm (3 travellers)'), findsOneWidget);
    expect(
      tester
          .widget<PlanoraButton>(
            find.byKey(const ValueKey('group-size-confirm-btn')),
          )
          .onPressed,
      isNotNull,
    );

    await tester.ensureVisible(
      find.byKey(const ValueKey('group-size-confirm-btn')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('group-size-confirm-btn')));
    await tester.pumpAndSettle();

    // 4. Travel Interests card pre-selected from Profile -> Confirm Interests
    await tester.ensureVisible(
      find.byKey(const ValueKey('confirm-interests-btn')),
    );
    await tester.pumpAndSettle();
    expect(find.text('SELECT TRAVEL INTERESTS'), findsOneWidget);
    expect(find.text('AI PRE-SELECTED FROM YOUR PROFILE'), findsWidgets);
    expect(find.textContaining('SELECTED'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('confirm-interests-btn')));
    await tester.pumpAndSettle();

    // 5. Generated Route Card shows stop thumbnails/placeholders + Show all stops button + working follow-up chips
    await tester.ensureVisible(
      find.byKey(const ValueKey('route-stop-thumb-1-Kanazawa Stop 1')),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('route-stop-thumb-1-Kanazawa Stop 1')),
      findsOneWidget,
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('route-card-toggle-stops-btn')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Show all 12 stops (+2 more)'), findsOneWidget);

    await tester.ensureVisible(find.text('Adjust daily pacing'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Adjust daily pacing'));
    await tester.pumpAndSettle();

    expect(receivedRouteCardInFollowUp, isNotNull);
    expect(receivedRouteCardInFollowUp!.title, 'Kanazawa Heritage & Food Journey');
    expect(
      find.text('Here is a calmer pacing option with longer cafe breaks between stops.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'PlanScreen renders 3-member AI PLAN trip card across narrow mobile, tablet & desktop viewports with zero RenderFlex overflow',
      (WidgetTester tester) async {
    final threeMemberAiTrip = Trip(
      id: 'trip-overflow-check',
      title: 'Guilin & Yangshuo Cultural Adventure Journey',
      destination: const TripDestination(
        city: 'Guilin',
        country: 'China',
        lat: 25.274,
        lng: 110.299,
      ),
      travelDateMode: TravelDateMode.specificDates,
      startDate: DateTime(2026, 12, 20),
      endDate: DateTime(2026, 12, 24),
      tripDuration: 5,
      createdBy: kTestUid,
      createdWithAI: true,
      memberIds: const [kTestUid, kTestPartnerUid, 'user-3'],
      members: const {
        kTestUid: TripMember(
          uid: kTestUid,
          name: 'Maya Lin',
          initials: 'ML',
          role: 'owner',
        ),
        kTestPartnerUid: TripMember(
          uid: kTestPartnerUid,
          name: 'Leo Kim',
          initials: 'LK',
          role: 'editor',
        ),
        'user-3': TripMember(
          uid: 'user-3',
          name: 'Ava Tan',
          initials: 'AT',
          role: 'editor',
        ),
      },
      ledgerConfig: const TripLedgerConfig(
        baseCurrency: 'MYR',
        budgetMinor: 500000,
      ),
      totalSpentMinor: 0,
      status: TripStatus.active,
      stopCount: 15,
      updatedAt: DateTime(2026, 12, 18),
    );

    final tripRepo = FakeTripRepository(initialTrips: [threeMemberAiTrip]);
    addTearDown(tester.view.reset);

    for (final size in const [
      Size(300, 720),
      Size(320, 720),
      Size(360, 780),
      Size(600, 900),
      Size(1024, 900),
      Size(1440, 900),
    ]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;

      await tester.pumpWidget(
        ProviderScope(
          overrides: createPlanoraTestOverrides(tripRepo: tripRepo),
          child: MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: const TextScaler.linear(1.25),
            ),
            child: const PlanoraApp(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('AI PLAN'), findsOneWidget);
      expect(find.text('ML'), findsOneWidget);
      expect(find.text('LK'), findsOneWidget);
      expect(find.text('AT'), findsOneWidget);
      expect(
        tester.takeException(),
        isNull,
        reason: 'Unexpected overflow/assertion at viewport $size',
      );
    }
  });

  testWidgets(
      'InviteCompanionsDialog reuses active 24h invite link per trip, regenerates only after 24h expiry, and InviteAcceptScreen shows friendly expired message',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    DateTime now = DateTime.now().toUtc();
    final inviteRepo = FakeInviteRepository(
      clock: () => now,
      onAcceptInvite: (token) async {
        if (token == 'expired-invite-token') {
          throw const ApiException(
            code: 'INVITE_EXPIRED',
            statusCode: 410,
            message:
                'This invitation link has expired. Please request a new link from the trip owner.',
          );
        }
        return const AcceptInviteResult(
          joined: true,
          alreadyMember: false,
          tripId: 'trip-sg-2026',
          tripTitle: 'Singapore Culinary & Heritage Walk',
        );
      },
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(inviteRepo: inviteRepo),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Open Singapore trip -> Plan Settings -> Manage Members -> Invite -> generate first 24h link (Bottom Sheet)
    await tester.tap(find.text('Singapore Culinary & Heritage Walk').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('trip-detail-settings-btn')));
    await tester.pumpAndSettle();
    final settingsInviteBtn = find.byKey(const ValueKey('plan-settings-invite-btn'));
    await tester.scrollUntilVisible(
      settingsInviteBtn,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(settingsInviteBtn);
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byKey(const ValueKey('invite-companions-sheet')), findsOneWidget);
    expect(find.byKey(const ValueKey('invite-companions-drag-handle')), findsOneWidget);
    expect(find.byIcon(LucideIcons.x), findsNothing);
    expect(find.text('Generate 24-Hour Invite Link'), findsOneWidget);
    await tester.tap(find.text('Generate 24-Hour Invite Link'));
    await tester.pumpAndSettle();

    expect(find.textContaining('test-invite-trip-sg-2026-1'), findsOneWidget);
    expect(find.text('Copy Invite Link'), findsOneWidget);

    // Swipe down to dismiss and re-open Invite Companions within 24h -> displays EXACT SAME link
    await tester.drag(
      find.byKey(const ValueKey('invite-companions-drag-handle')),
      const Offset(0, 420),
    );
    await tester.pumpAndSettle();
    await tester.tap(settingsInviteBtn);
    await tester.pumpAndSettle();

    expect(find.textContaining('test-invite-trip-sg-2026-1'), findsOneWidget);
    expect(find.text('Generate 24-Hour Invite Link'), findsNothing);

    // Swipe down to dismiss, verify another trip has its own independent invite
    await tester.drag(
      find.byKey(const ValueKey('invite-companions-drag-handle')),
      const Offset(0, 420),
    );
    await tester.pumpAndSettle();
    final kyotoInvite = await inviteRepo.createInvite('trip-kyoto-2026');
    expect(kyotoInvite.token, isNot('test-invite-trip-sg-2026-1'));
    expect(kyotoInvite.tripId, 'trip-kyoto-2026');

    // Advance past 24 hours -> reopening sheet detects expiry and allows generating a new link
    now = now.add(const Duration(hours: 25));
    await tester.tap(settingsInviteBtn);
    await tester.pumpAndSettle();
    expect(find.text('Generate 24-Hour Invite Link'), findsOneWidget);

    await tester.drag(
      find.byKey(const ValueKey('invite-companions-drag-handle')),
      const Offset(0, 420),
    );
    await tester.pumpAndSettle();

    // Visiting an expired invite link displays the exact friendly English message
    final container = ProviderScope.containerOf(
      tester.element(find.byType(PlanoraApp)),
    );
    container.read(planoraRouterProvider).go('/invite/expired-invite-token');
    await tester.pumpAndSettle();

    expect(
      find.text(
        'This invitation link has expired. Please request a new link from the trip owner.',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Redesigned Plan Screen: Top Bar order, Plan Settings & Version History, Edit Mode, Activity Edit Sheet & Swipe Actions',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Open Singapore trip
    await tester.tap(find.text('Singapore Culinary & Heritage Walk').first);
    await tester.pumpAndSettle();

    // 1. Verify Top Navigation Bar order: Back | Title | Settings (NO Invite, NO Edit Title pencil, NO Delete trash)
    final backX = tester
        .getTopLeft(find.byKey(const ValueKey('trip-detail-back-btn')))
        .dx;
    final settingsX = tester
        .getTopLeft(find.byKey(const ValueKey('trip-detail-settings-btn')))
        .dx;
    expect(backX < settingsX, isTrue);
    expect(find.byKey(const ValueKey('trip-detail-invite-btn')), findsNothing);
    expect(find.byTooltip('Invite companions'), findsNothing);
    expect(find.byTooltip('Edit trip title'), findsNothing);
    expect(find.byTooltip('Move trip to trash'), findsNothing);

    // 2. Verify Bottom Action Bar order: Add Stop | Edit | Ask AI (NO Reorder)
    final addX =
        tester.getTopLeft(find.byKey(const ValueKey('bottom-add-stop-btn'))).dx;
    final editX = tester
        .getTopLeft(find.byKey(const ValueKey('bottom-edit-itinerary-btn')))
        .dx;
    final aiX = tester
        .getTopLeft(find.byKey(const ValueKey('trip-detail-ask-ai-btn')))
        .dx;
    expect(addX < editX, isTrue);
    expect(editX < aiX, isTrue);
    expect(find.text('Reorder'), findsNothing);

    // 3. Open Plan Settings via gear icon -> verify all sections, save snapshot, edit title & Save Changes
    await tester.tap(find.byKey(const ValueKey('trip-detail-settings-btn')));
    await tester.pumpAndSettle();

    expect(find.text('Plan Settings'), findsOneWidget);
    expect(find.text('COVER PHOTO'), findsOneWidget);
    expect(find.byKey(const ValueKey('plan-settings-cover-btn')), findsOneWidget);
    expect(find.byKey(const ValueKey('plan-settings-cover-preview')), findsOneWidget);
    expect(find.text('Cover'), findsOneWidget);
    expect(find.text('Default destination cover'), findsNothing);
    expect(find.byKey(const ValueKey('plan-settings-version-history-row')), findsOneWidget);
    expect(find.textContaining('MANAGE MEMBERS'), findsOneWidget);
    expect(find.byKey(const ValueKey('plan-settings-delete-btn')), findsOneWidget);
    expect(find.byKey(const ValueKey('plan-settings-save-btn')), findsOneWidget);
    expect(find.text('Save Changes'), findsNothing);

    await tester.enterText(
      find.byKey(const ValueKey('plan-settings-title-input')),
      'Singapore Heritage & Food Escape',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('plan-settings-save-btn')));
    await tester.pumpAndSettle();
    expect(find.text('Singapore Heritage & Food Escape'), findsOneWidget);

    // 4. Expand sheet (half -> full), switch to Day 1 -> verify Activity Card has Edit pencil, NO Delete trash icon -> Edit Activity Sheet
    await tester.tap(find.byKey(const ValueKey('itinerary-sheet-drag-handle')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('day-tab-1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('stop-edit-btn-stop-1')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('stop-edit-btn-stop-1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('edit-activity-title-input')), findsOneWidget);
    expect(find.byKey(const ValueKey('edit-activity-notes-input')), findsOneWidget);
    expect(find.byKey(const ValueKey('edit-activity-time-chip')), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('edit-activity-title-input')),
      'Little India Heritage Arcade',
    );
    await tester.tap(find.byKey(const ValueKey('edit-activity-save-btn')));
    await tester.pumpAndSettle();
    expect(find.text('1. Little India Heritage Arcade'), findsOneWidget);

    // 5. Open Itinerary Edit Mode -> multi-select 2 stops -> shows "2 selected", Move to & Delete (NO Copy) -> Save
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('bottom-edit-itinerary-btn')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('edit-checkbox-stop-1')));
    await tester.tap(find.byKey(const ValueKey('edit-checkbox-stop-2')));
    await tester.pumpAndSettle();
    expect(find.text('2 selected'), findsOneWidget);
    expect(find.byKey(const ValueKey('edit-mode-move-btn')), findsOneWidget);
    expect(find.byKey(const ValueKey('edit-mode-delete-btn')), findsOneWidget);
    expect(find.text('Copy'), findsNothing);

    // Move both stops to Day 2 via Wheel Date Picker and Save
    await tester.tap(find.byKey(const ValueKey('edit-mode-move-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('move-day-wheel-picker')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('move-day-confirm-btn')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('edit-mode-save-btn')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'My Trips swipe-left Owner delete revokes invites & strips members; non-owner cannot swipe; Top Hero Card prioritizes In Progress -> earliest Upcoming -> empty state',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    final completedTrip = Trip(
      id: 'trip-completed',
      title: 'Old Completed Journey',
      destination: const TripDestination(city: 'London', country: 'UK'),
      startDate: today.subtract(const Duration(days: 10)),
      endDate: today.subtract(const Duration(days: 7)),
      tripDuration: 4,
      status: TripStatus.upcoming, // deliberately stale stored status -> effectiveStatus must compute Completed!
      createdBy: kTestUid,
      createdWithAI: false,
      memberIds: const [kTestUid],
      members: const {
        kTestUid: TripMember(uid: kTestUid, name: 'Maya Lin', initials: 'ML', role: 'owner'),
      },
      ledgerConfig: const TripLedgerConfig(baseCurrency: 'GBP', budgetMinor: 50000),
      stopCount: 3,
      totalSpentMinor: 0,
      updatedAt: now, // Most recently edited, yet MUST NOT win top hero card!
    );

    final laterUpcomingTrip = Trip(
      id: 'trip-upcoming-later',
      title: 'Kyoto Autumn Escape',
      destination: const TripDestination(city: 'Kyoto', country: 'Japan'),
      startDate: today.add(const Duration(days: 14)),
      endDate: today.add(const Duration(days: 18)),
      tripDuration: 5,
      status: TripStatus.upcoming,
      createdBy: 'other-owner-uid', // Current user is NOT owner!
      createdWithAI: false,
      memberIds: const ['other-owner-uid', kTestUid],
      members: const {
        'other-owner-uid': TripMember(uid: 'other-owner-uid', name: 'Alex', initials: 'AL', role: 'owner'),
        kTestUid: TripMember(uid: kTestUid, name: 'Maya Lin', initials: 'ML', role: 'editor'),
      },
      ledgerConfig: const TripLedgerConfig(baseCurrency: 'JPY', budgetMinor: 100000),
      stopCount: 4,
      totalSpentMinor: 0,
      updatedAt: now.subtract(const Duration(minutes: 1)),
    );

    final earliestUpcomingTrip = Trip(
      id: 'trip-upcoming-soon',
      title: 'Penang Food Weekend',
      destination: const TripDestination(city: 'Penang', country: 'Malaysia'),
      startDate: today.add(const Duration(days: 3)),
      endDate: today.add(const Duration(days: 5)),
      tripDuration: 3,
      status: TripStatus.upcoming,
      createdBy: kTestUid,
      createdWithAI: true,
      memberIds: const [kTestUid, 'friend-1'],
      members: const {
        kTestUid: TripMember(uid: kTestUid, name: 'Maya Lin', initials: 'ML', role: 'owner'),
        'friend-1': TripMember(uid: 'friend-1', name: 'Leo', initials: 'LE', role: 'editor'),
      },
      ledgerConfig: const TripLedgerConfig(baseCurrency: 'MYR', budgetMinor: 120000),
      stopCount: 6,
      totalSpentMinor: 0,
      updatedAt: now.subtract(const Duration(days: 5)), // Oldest updatedAt, yet earliest startDate!
    );

    final tripRepo = FakeTripRepository(
      initialTrips: [completedTrip, laterUpcomingTrip, earliestUpcomingTrip],
    );
    final inviteRepo = FakeInviteRepository();
    await inviteRepo.createInvite('trip-upcoming-soon');

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(
          tripRepo: tripRepo,
          inviteRepo: inviteRepo,
        ),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    // 1. Top Hero Card picks earliest Upcoming ("Starts in 3 days", 0% progress bar), NOT most-recently-updated Completed trip!
    expect(find.byKey(const ValueKey('plan-hero-trip-card')), findsOneWidget);
    expect(find.text('Starts in 3 days'), findsOneWidget);
    final progressBar = tester.widget<LinearProgressIndicator>(
      find.byKey(const ValueKey('plan-hero-progress-bar')),
    );
    expect(progressBar.value, 0.0);

    // 2. Non-owner card ("trip-upcoming-later") has NO swipe-delete action rendered
    expect(find.byKey(const ValueKey('trip-swipe-delete-trip-upcoming-later')), findsNothing);

    // 3. Owner swipes left on "trip-upcoming-soon" -> reveals ONLY red Delete (no Copy/Pin)
    await tester.ensureVisible(
      find.byKey(const ValueKey('swipeable-trip-trip-upcoming-soon')),
    );
    await tester.pumpAndSettle();
    await tester.drag(
      find.byKey(const ValueKey('swipeable-trip-trip-upcoming-soon')),
      const Offset(-120, 0),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('trip-swipe-delete-trip-upcoming-soon')), findsOneWidget);
    expect(find.text('Copy'), findsNothing);
    expect(find.text('Pin'), findsNothing);

    // Swiping alone did NOT delete the trip
    expect(find.text('Penang Food Weekend'), findsWidgets);

    // 4. Tap Delete -> verify exact confirmation dialog -> Confirm
    await tester.tap(find.byKey(const ValueKey('trip-swipe-delete-trip-upcoming-soon')));
    await tester.pumpAndSettle();
    expect(find.text('Move this trip to trash?'), findsOneWidget);
    expect(
      find.text(
        'All invited members will be removed from this trip. You can restore the trip from Plan Trash.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('trash-trip-confirm-btn')));
    await tester.pumpAndSettle();

    // Invite link was revoked, invited members stripped, trip moved to Plan Trash, and Hero Card updates to next earliest Upcoming ("Starts in 14 days")!
    expect(inviteRepo.revokedTripIds, contains('trip-upcoming-soon'));
    expect(find.text('Starts in 14 days'), findsOneWidget);
    final trashedTrips = await tripRepo.watchTrashedTrips(kTestUid).first;
    expect(trashedTrips.length, 1);
    expect(trashedTrips.first.id, 'trip-upcoming-soon');
    expect(trashedTrips.first.memberIds, [kTestUid]);

    // Restoring from Plan Trash does NOT restore removed invited members
    await tripRepo.restoreTripFromTrash('trip-upcoming-soon', ownerUid: kTestUid);
    final restored = await tripRepo.watchTrip('trip-upcoming-soon').first;
    expect(restored?.status, TripStatus.upcoming);
    expect(restored?.memberIds, [kTestUid]);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Automatic Version History (5-min merge, max 10 cap) & Read-Only Version Preview with Restore This Version',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final tripRepo = FakeTripRepository();
    final sgTrip = (await tripRepo.watchTrip('trip-sg-2026').first)!;
    final sgStops = await tripRepo.watchStops('trip-sg-2026').first;
    final baseTime = DateTime.now().subtract(const Duration(hours: 2));

    // Verify 5-minute merge window & max-10 cap directly on repository
    await tripRepo.recordAutoVersion(
      trip: sgTrip,
      stops: sgStops,
      summary: 'Created the trip',
      savedByUid: kTestUid,
      savedByName: 'Maya Lin',
      forceNew: true,
      now: baseTime,
    );
    await tripRepo.recordAutoVersion(
      trip: sgTrip.copyWith(title: 'Singapore v2'),
      stops: sgStops,
      summary: 'Changed the trip title',
      savedByUid: kTestUid,
      savedByName: 'Maya Lin',
      now: baseTime.add(const Duration(minutes: 6)),
    );
    // Within 5 minutes of previous non-milestone edit -> merges cleanly!
    await tripRepo.recordAutoVersion(
      trip: sgTrip.copyWith(
        title: 'Singapore v2',
        coverPhotoUrl: 'https://example.com/cover.jpg',
      ),
      stops: sgStops,
      summary: 'Updated the cover photo',
      savedByUid: kTestUid,
      savedByName: 'Maya Lin',
      now: baseTime.add(const Duration(minutes: 8)),
    );
    final versionsAfterMerge = await tripRepo.watchVersions('trip-sg-2026').first;
    expect(versionsAfterMerge.length, 2);
    expect(
      versionsAfterMerge.first.summary,
      'Changed the trip title · Updated the cover photo',
    );

    // Zero-diff write does NOT create duplicate version
    await tripRepo.recordAutoVersion(
      trip: sgTrip.copyWith(
        title: 'Singapore v2',
        coverPhotoUrl: 'https://example.com/cover.jpg',
      ),
      stops: sgStops,
      summary: 'No-op edit',
      savedByUid: kTestUid,
      savedByName: 'Maya Lin',
      now: baseTime.add(const Duration(minutes: 20)),
    );
    expect((await tripRepo.watchVersions('trip-sg-2026').first).length, 2);

    // Launch app -> Trip Detail -> Plan Settings -> Version History -> Version Preview -> Restore This Version
    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(tripRepo: tripRepo),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Singapore Culinary & Heritage Walk').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('trip-detail-settings-btn')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('plan-settings-version-history-row')));
    await tester.pumpAndSettle();

    expect(find.text('Version History'), findsOneWidget);
    expect(find.text('Created the trip'), findsOneWidget);
    expect(find.text('Maya Lin'), findsWidgets);

    // Tap the merged version to open Read-Only Version Preview
    await tester.tap(find.byKey(ValueKey('version-item-${versionsAfterMerge.first.id}')));
    await tester.pumpAndSettle();

    // Preview is strictly read-only: NO Add Stop, Edit, Invite, Ask AI; HAS Restore This Version
    expect(find.byKey(const ValueKey('version-preview-restore-btn')), findsOneWidget);
    expect(find.byKey(const ValueKey('bottom-add-stop-btn')), findsNothing);
    expect(find.byKey(const ValueKey('bottom-edit-itinerary-btn')), findsNothing);
    expect(find.byKey(const ValueKey('trip-detail-ask-ai-btn')), findsNothing);

    // Tap Restore This Version -> Confirm -> restores cleanly & records "Restored a previous version"
    await tester.tap(find.byKey(const ValueKey('version-preview-restore-btn')));
    await tester.pumpAndSettle();
    expect(find.text('Restore this version?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('confirm-restore-version-btn')));
    await tester.pumpAndSettle();

    final restoredTrip = await tripRepo.watchTrip('trip-sg-2026').first;
    expect(restoredTrip?.title, 'Singapore v2');
    final latestVersions = await tripRepo.watchVersions('trip-sg-2026').first;
    expect(latestVersions.first.summary, 'Restored a previous version');
    expect(
      latestVersions.any((v) => v.summary.startsWith('Before restoring')),
      isFalse,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Manage Members live role sync (Editor -> Viewer -> Editor), Viewer read-only enforcement & Owner-only Version Restore',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final tripRepo = FakeTripRepository();
    final sgTrip = (await tripRepo.watchTrip('trip-sg-2026').first)!;
    final sgStops = await tripRepo.watchStops('trip-sg-2026').first;
    await tripRepo.recordAutoVersion(
      trip: sgTrip,
      stops: sgStops,
      summary: 'Created the trip',
      savedByUid: kTestUid,
      savedByName: 'Maya Lin',
      forceNew: true,
    );

    // 1. Owner opens Plan Settings -> switches Leo Kim (kTestPartnerUid) from Editor -> Viewer -> Save
    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(tripRepo: tripRepo),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Singapore Culinary & Heritage Walk').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('trip-detail-settings-btn')));
    await tester.pumpAndSettle();

    final dropdownFinder =
        find.byKey(const ValueKey('member-role-dropdown-$kTestPartnerUid'));
    await tester.ensureVisible(dropdownFinder);
    await tester.pumpAndSettle();
    await tester.tap(dropdownFinder);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Viewer').last);
    await tester.pumpAndSettle();

    // Save button is now enabled and persists Viewer role to repository
    await tester.tap(find.byKey(const ValueKey('plan-settings-save-btn')));
    await tester.pumpAndSettle();

    final afterSaveTrip = await tripRepo.watchTrip('trip-sg-2026').first;
    expect(afterSaveTrip?.roleFor(kTestPartnerUid), 'viewer');

    // 2. Switch to Invited Member account (kTestPartnerUid) -> immediately in Read-Only VIEWER mode!
    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('partner-session-scope'),
        overrides: createPlanoraTestOverrides(
          tripRepo: tripRepo,
          extra: [
            authStateProvider.overrideWith(
              (ref) => Stream.value(
                const AppUser(
                  uid: kTestPartnerUid,
                  email: 'leo@planora.app',
                  displayName: 'Leo Kim',
                ),
              ),
            ),
          ],
        ),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Singapore Culinary & Heritage Walk').first);
    await tester.pumpAndSettle();

    // Viewer sees VIEWER tag, Ask AI (for Q&A), NO Add Stop, NO Edit, NO Invite, NO Parse Link
    expect(find.byKey(const ValueKey('trip-detail-viewer-badge')), findsOneWidget);
    expect(find.byKey(const ValueKey('trip-detail-ask-ai-btn')), findsOneWidget);
    expect(find.byKey(const ValueKey('bottom-add-stop-btn')), findsNothing);
    expect(find.byKey(const ValueKey('bottom-edit-itinerary-btn')), findsNothing);
    expect(find.byKey(const ValueKey('trip-detail-invite-btn')), findsNothing);
    expect(find.byKey(const ValueKey('trip-parse-link-btn')), findsNothing);

    // Day 1 stop cards hide Edit pencil & disable Swipe actions for Viewer
    await tester.tap(find.byKey(const ValueKey('itinerary-sheet-drag-handle')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('day-tab-1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('stop-edit-btn-stop-1')), findsNothing);
    expect(find.byKey(const ValueKey('stop-swipe-delete-stop-1')), findsNothing);

    // Viewer opens Plan Settings -> sees VIEWER badge, NO Save, NO Delete, CAN view Version History, NO Restore button!
    await tester.tap(find.byKey(const ValueKey('trip-detail-settings-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('plan-settings-save-btn')), findsNothing);
    expect(find.byKey(const ValueKey('plan-settings-delete-btn')), findsNothing);
    expect(
      find.byKey(const ValueKey('member-role-badge-$kTestPartnerUid')),
      findsOneWidget,
    );
    expect(find.text('VIEWER'), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('plan-settings-version-history-row')));
    await tester.pumpAndSettle();
    final versions = await tripRepo.watchVersions('trip-sg-2026').first;
    await tester.tap(find.byKey(ValueKey('version-item-${versions.first.id}')));
    await tester.pumpAndSettle();
    // Viewer cannot see Restore This Version
    expect(find.byKey(const ValueKey('version-preview-restore-btn')), findsNothing);

    // Pop back to TripDetailScreen (no relogin / no reload!)
    await tester.tap(find.byKey(const ValueKey('version-preview-back-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('version-history-back-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('plan-settings-back-btn')));
    await tester.pumpAndSettle();

    // 3. Owner switches Leo Kim back from Viewer -> Editor in real time -> UI updates instantly!
    await tripRepo.updateTripMemberRole(
      tripId: 'trip-sg-2026',
      memberUid: kTestPartnerUid,
      role: 'editor',
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('trip-detail-viewer-badge')), findsNothing);
    expect(find.byKey(const ValueKey('bottom-add-stop-btn')), findsOneWidget);
    expect(find.byKey(const ValueKey('bottom-edit-itinerary-btn')), findsOneWidget);
    expect(find.byKey(const ValueKey('stop-edit-btn-stop-1')), findsOneWidget);

    // Even as Editor, Restore This Version stays Owner-only!
    await expectLater(
      tripRepo.restoreVersionSnapshot(
        currentTrip: (await tripRepo.watchTrip('trip-sg-2026').first)!,
        currentStops: sgStops,
        version: versions.first,
        restoredByUid: kTestPartnerUid,
        restoredByName: 'Leo Kim',
      ),
      throwsStateError,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Version History 5-min merge preserves pre-merge original snapshot (old 18:00-20:00 time) and accumulates Added stop + Updated time',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final tripRepo = FakeTripRepository();
    final sgTrip = (await tripRepo.watchTrip('trip-sg-2026').first)!;
    // Set stop-1 to Jalan Rotan Food Court 18:00 - 20:00
    final origStop = TripStop(
      id: 'stop-1',
      dayIndex: 1,
      orderRank: 1000,
      title: 'Jalan Rotan Food Court',
      category: 'Food',
      startTime: '18:00',
      endTime: '20:00',
      note: 'Local hawker dinner.',
      address: 'KL',
      lat: 3.139,
      lng: 101.6869,
      updatedBy: kTestUid,
    );
    await tripRepo.updateStop('trip-sg-2026', origStop);
    final beforeStops = await tripRepo.watchStops('trip-sg-2026').first;
    final t0 = DateTime.now().subtract(const Duration(minutes: 3));

    // Edit 1 (t0): Add Petaling Street (passes beforeTrip/beforeStops!)
    final addedStop = await tripRepo.addStop(
      'trip-sg-2026',
      const TripStop(
        id: '',
        dayIndex: 1,
        orderRank: 3000,
        title: 'Petaling Street',
        category: 'Shopping',
        startTime: '21:00',
        endTime: '22:00',
        note: 'Night market.',
        address: 'Petaling St',
        lat: 3.144,
        lng: 101.697,
        updatedBy: kTestUid,
      ),
    );
    final afterAddStops = await tripRepo.watchStops('trip-sg-2026').first;
    await tripRepo.recordAutoVersion(
      trip: sgTrip.copyWith(stopCount: afterAddStops.length),
      stops: afterAddStops,
      beforeTrip: sgTrip,
      beforeStops: beforeStops,
      summary: 'Added 1 stop',
      savedByUid: kTestUid,
      savedByName: 'Zhao Xin',
      now: t0,
    );

    // Edit 2 (t0 + 1 min, inside 5-min window): Update Jalan Rotan Food Court time to 19:00 - 20:00
    final editedStop = origStop.copyWith(startTime: '19:00', endTime: '20:00');
    await tripRepo.updateStop('trip-sg-2026', editedStop);
    final afterTimeStops = await tripRepo.watchStops('trip-sg-2026').first;
    await tripRepo.recordAutoVersion(
      trip: sgTrip.copyWith(stopCount: afterTimeStops.length),
      stops: afterTimeStops,
      beforeTrip: sgTrip.copyWith(stopCount: afterAddStops.length),
      beforeStops: afterAddStops,
      summary: 'Updated the activity time of Jalan Rotan Food Court',
      savedByUid: kTestUid,
      savedByName: 'Zhao Xin',
      now: t0.add(const Duration(minutes: 1)),
    );

    // Both edits merged into ONE record with cumulative summary & preserved pre-merge snapshot (18:00 - 20:00, NO Petaling Street!)
    final versions = await tripRepo.watchVersions('trip-sg-2026').first;
    expect(versions.length, 1);
    expect(
      versions.first.summary,
      'Added 1 stop · Updated the activity time of Jalan Rotan Food Court',
    );
    expect(versions.first.stops.any((s) => s.title == 'Petaling Street'), isFalse);
    expect(
      versions.first.stops.firstWhere((s) => s.id == 'stop-1').timeRange,
      '18:00 - 20:00',
    );

    // Open Version History -> tap merged record -> Version Preview shows OLD time 18:00 - 20:00 (NOT 19:00 - 20:00!)
    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(tripRepo: tripRepo),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Singapore Culinary & Heritage Walk').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('trip-detail-settings-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('plan-settings-version-history-row')));
    await tester.pumpAndSettle();

    expect(
      find.text('Added 1 stop · Updated the activity time of Jalan Rotan Food Court'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(ValueKey('version-item-${versions.first.id}')));
    await tester.pumpAndSettle();

    expect(find.text('18:00 - 20:00'), findsOneWidget);
    expect(find.text('19:00 - 20:00'), findsNothing);
    expect(find.textContaining('Petaling Street'), findsNothing);

    // Owner restores -> live stops revert to 18:00 - 20:00 and Petaling Street is removed; members untouched!
    await tester.tap(find.byKey(const ValueKey('version-preview-restore-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirm-restore-version-btn')));
    await tester.pumpAndSettle();

    final restoredStops = await tripRepo.watchStops('trip-sg-2026').first;
    expect(restoredStops.any((s) => s.id == addedStop.id), isFalse);
    expect(
      restoredStops.firstWhere((s) => s.id == 'stop-1').timeRange,
      '18:00 - 20:00',
    );
    final restoredTrip = await tripRepo.watchTrip('trip-sg-2026').first;
    expect(restoredTrip?.memberIds, [kTestUid, kTestPartnerUid]);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Open Expense Tracker auto-binds exact Trip ID, Record Book Settings auto-saves ISO currencies without info icons, and Overall Spending hides top-right currency pill',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final tripRepo = FakeTripRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(tripRepo: tripRepo),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Open Kyoto trip (NOT the newest trip-sg-2026!)
    final kyotoFinder = find.text('Kyoto Autumn Slow Escape').first;
    await tester.ensureVisible(kyotoFinder);
    await tester.tap(kyotoFinder);
    await tester.pumpAndSettle();

    // Expand draggable sheet & scroll to "Open Expense Tracker" -> ExpenseScreen MUST bind to Kyoto trip!
    await tester.tap(find.byKey(const ValueKey('itinerary-sheet-drag-handle')));
    await tester.pumpAndSettle();
    final openTrackerBtn = find.byKey(const ValueKey('open-expense-tracker-btn'));
    await tester.dragUntilVisible(
      openTrackerBtn,
      find.byType(ListView).first,
      const Offset(0, -240),
    );
    await tester.pumpAndSettle();
    await tester.tap(openTrackerBtn);
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('expense-trip-selector')),
        matching: find.text('Kyoto Autumn Slow Escape'),
      ),
      findsOneWidget,
    );

    // Open Record Book Settings for Kyoto trip
    await tester.tap(find.byKey(const ValueKey('expense-settings-btn')));
    await tester.pumpAndSettle();

    // Simplified currency UI: full titles visible, ISO code only, NO info icons, NO full currency names
    expect(find.text('Recording Currency'), findsOneWidget);
    expect(find.text('Settlement Currency'), findsOneWidget);
    expect(find.byIcon(LucideIcons.info), findsNothing);
    expect(find.textContaining('Japanese Yen'), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('settings-recording-currency')),
        matching: find.text('JPY'),
      ),
      findsOneWidget,
    );

    // Auto-save: switch Recording Currency to CNY -> immediately persisted with no Save button
    await tester.tap(find.byKey(const ValueKey('settings-recording-currency')));
    await tester.pumpAndSettle();
    final cnyOption = find.byKey(const ValueKey('currency-option-CNY'));
    await tester.dragUntilVisible(
      cnyOption,
      find.byType(ListView).last,
      const Offset(0, -180),
    );
    await tester.pumpAndSettle();
    await tester.tap(cnyOption);
    await tester.pumpAndSettle();

    var updatedKyoto = await tripRepo.watchTrip('trip-kyoto-2026').first;
    expect(updatedKyoto?.ledgerConfig.baseCurrency, 'CNY');

    // Auto-save: switch Settlement Currency to MYR -> immediately persisted
    await tester.tap(find.byKey(const ValueKey('settings-settlement-currency')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('currency-option-MYR')));
    await tester.pumpAndSettle();

    updatedKyoto = await tripRepo.watchTrip('trip-kyoto-2026').first;
    expect(updatedKyoto?.ledgerConfig.settlementCurrency, 'MYR');

    // Return to ExpenseScreen -> verify trip selector reflects CNY -> MYR and open Overall Spending
    await tester.tap(find.byIcon(LucideIcons.chevronLeft).first);
    await tester.pumpAndSettle();
    expect(find.textContaining('CNY → MYR'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('my-spending-card')));
    await tester.pumpAndSettle();

    // Overall Spending AppBar MUST NOT show standalone currency tag in top-right actions
    expect(find.text('Overall Spending'), findsOneWidget);
    final appBarFinder = find.byType(AppBar);
    expect(
      find.descendant(of: appBarFinder, matching: find.text('MYR')),
      findsNothing,
    );
    expect(
      find.descendant(of: appBarFinder, matching: find.text('CNY')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Dual-currency Log Expense converts Recording (CNY) -> Settlement (MYR), enforces trip date bounds, and blocks save when FX unavailable',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final hangzhouTrip = Trip(
      id: 'trip-hz-2026',
      title: 'Hangzhou Heritage and Local Flavors',
      destination: const TripDestination(
        city: 'Hangzhou',
        country: 'China',
        lat: 30.2741,
        lng: 120.1551,
      ),
      travelDateMode: TravelDateMode.specificDates,
      startDate: DateTime(2026, 12, 20),
      endDate: DateTime(2026, 12, 24),
      tripDuration: 5,
      createdBy: kTestUid,
      createdWithAI: true,
      memberIds: const [kTestUid, kTestPartnerUid],
      members: const {
        kTestUid: TripMember(
          uid: kTestUid,
          name: 'Maya Lin',
          initials: 'ML',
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
        baseCurrency: 'CNY',
        settlementCurrency: 'MYR',
        budgetMinor: 50000,
      ),
      totalSpentMinor: 0,
      status: TripStatus.upcoming,
      stopCount: 0,
      updatedAt: DateTime(2026, 12, 18),
    );

    final tripRepo = FakeTripRepository(initialTrips: [hangzhouTrip]);
    final expenseRepo = FakeExpenseRepository();

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(
          tripRepo: tripRepo,
          expenseRepo: expenseRepo,
        ),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Navigate to Expense tab (uppercase on mobile bottom bar)
    await tester.tap(find.text('EXPENSE'));
    await tester.pumpAndSettle();

    // Open Log Expense modal
    await tester.tap(find.byKey(const ValueKey('mobile-log-expense-btn')));
    await tester.pumpAndSettle();

    // Default currency is Recording Currency (CNY)
    expect(find.text('Chinese Yuan (CNY)'), findsOneWidget);

    // Date pill clamps default date into trip window [Dec 20, Dec 24] (never out-of-range!)
    final dateBtnText = tester
        .widgetList<Text>(
          find.descendant(
            of: find.byKey(const ValueKey('expense-date-btn')),
            matching: find.byType(Text),
          ),
        )
        .map((t) => t.data ?? '')
        .join();
    expect(
      const ['Dec 20', 'Dec 21', 'Dec 22', 'Dec 23', 'Dec 24']
          .contains(dateBtnText),
      isTrue,
      reason: 'Default expense date "$dateBtnText" must be within Dec 20–24',
    );

    // Enter CNY 20 -> verify live FX preview to MYR and save
    await tester.tap(find.byKey(const ValueKey('keypad-2')));
    await tester.tap(find.byKey(const ValueKey('keypad-0')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('fx-preview-text')), findsOneWidget);
    expect(find.textContaining('MYR'), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('save-expense-btn')));
    await tester.pumpAndSettle();

    // Verify saved expense stores original CNY 20.00 + converted MYR settlement + timestamp
    final savedExpenses =
        await expenseRepo.watchExpenses('trip-hz-2026', kTestUid).first;
    expect(savedExpenses.length, 1);
    final saved = savedExpenses.first;
    expect(saved.currency, 'CNY');
    expect(saved.amountMinor, 2000);
    expect(saved.settlementCurrency, 'MYR');
    expect(saved.fxRateTimestamp, isNotNull);
    expect(saved.baseAmountMinor, greaterThan(0));
    expect(saved.baseAmountMinor, isNot(2000)); // Converted via FX, not 1:1!
    expect(
      !saved.spentAt.isBefore(DateTime(2026, 12, 20)) &&
          !saved.spentAt.isAfter(DateTime(2026, 12, 24, 23, 59, 59)),
      isTrue,
    );

    // Expense list row shows BOTH Settlement (MYR) on top and Recording (CNY 20.00) below
    expect(
      find.text(ExpenseMath.formatMinor(saved.baseAmountMinor, 'MYR')),
      findsOneWidget,
    );
    expect(find.text('CNY 20.00'), findsOneWidget);

    // Verify FX unavailable state blocks saving and shows Retry (no fake 1:1 rate!)
    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('fx-unavailable-scope'),
        overrides: createPlanoraTestOverrides(
          tripRepo: tripRepo,
          expenseRepo: expenseRepo,
          fxRepo: FakeFxRatesRepository(unavailable: true),
        ),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('EXPENSE'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mobile-log-expense-btn')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('fx-unavailable-banner')), findsOneWidget);
    expect(find.byKey(const ValueKey('fx-retry-btn')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('keypad-5')));
    await tester.tap(find.byKey(const ValueKey('save-expense-btn')));
    await tester.pumpAndSettle();
    // Still only the 1 previous expense — unavailable FX cannot save fake 1:1!
    final afterFailedFx =
        await expenseRepo.watchExpenses('trip-hz-2026', kTestUid).first;
    expect(afterFailedFx.length, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Budget permissions: all members edit own My Budget; Group Budget & Trip Overview are strictly Owner-only',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final tripRepo = FakeTripRepository();

    // 1. Editor (kTestPartnerUid) opens Plan Screen -> sees Trip Budget card, NO pencil icon, tapping does NOT open Edit Dialog
    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(
          tripRepo: tripRepo,
          extra: [
            authStateProvider.overrideWith(
              (ref) => Stream.value(
                const AppUser(
                  uid: kTestPartnerUid,
                  email: 'leo@planora.app',
                  displayName: 'Leo Kim',
                ),
              ),
            ),
          ],
        ),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Singapore Culinary & Heritage Walk').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('itinerary-sheet-drag-handle')));
    await tester.pumpAndSettle();

    final budgetCard = find.byKey(const ValueKey('overview-budget-card'));
    await tester.dragUntilVisible(
      budgetCard,
      find.byType(ListView).first,
      const Offset(0, -240),
    );
    await tester.pumpAndSettle();
    expect(budgetCard, findsOneWidget);
    expect(
      find.descendant(of: budgetCard, matching: find.byIcon(LucideIcons.pencil)),
      findsNothing,
    );
    await tester.tap(budgetCard);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('edit-trip-budget-sheet')), findsNothing);

    // Editor opens Expense -> My Spending -> Overall Spending -> CAN edit own My Budget (no Whole Group toggle!)
    final openTracker = find.byKey(const ValueKey('open-expense-tracker-btn'));
    await tester.dragUntilVisible(
      openTracker,
      find.byType(ListView).first,
      const Offset(0, -240),
    );
    await tester.pumpAndSettle();
    await tester.tap(openTracker);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('my-spending-card')));
    await tester.pumpAndSettle();

    final overallBudgetTile =
        find.byKey(const ValueKey('overall-edit-budget-tile'));
    await tester.ensureVisible(overallBudgetTile);
    expect(
      find.descendant(
        of: overallBudgetTile,
        matching: find.byIcon(LucideIcons.pencil),
      ),
      findsOneWidget,
    );
    await tester.tap(overallBudgetTile);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('edit-trip-budget-sheet')), findsOneWidget);
    expect(find.text('Edit My Budget'), findsOneWidget);
    // Editor CANNOT switch to Whole Group!
    expect(find.byKey(const ValueKey('budget-type-total-group')), findsNothing);

    await tester.enterText(
      find.byKey(const ValueKey('edit-trip-budget-input')),
      '2000',
    );
    await tester.tap(find.byKey(const ValueKey('edit-trip-budget-save')));
    await tester.pumpAndSettle();

    // Editor switches to Shared Spending -> GROUP BUDGET has NO pencil icon and tap does NOT open sheet!
    final sharedTab = find.byKey(const ValueKey('scope-group-recorded'));
    await tester.ensureVisible(sharedTab);
    await tester.pumpAndSettle();
    await tester.tap(sharedTab);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: overallBudgetTile,
        matching: find.byIcon(LucideIcons.pencil),
      ),
      findsNothing,
    );
    await tester.tap(overallBudgetTile);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('edit-trip-budget-sheet')), findsNothing);

    // Backend/Repo level guard rejects Editor group budget updates!
    await expectLater(
      tripRepo.updateTripBudget(
        'trip-sg-2026',
        99900,
        ownerUid: kTestPartnerUid,
      ),
      throwsStateError,
    );
    await expectLater(
      tripRepo.updateWholeGroupBudget(
        tripId: 'trip-sg-2026',
        ownerUid: kTestPartnerUid,
        newGroupBudgetMinor: 99900,
        memberBudgetsMinor: const {kTestUid: 50000, kTestPartnerUid: 49900},
        unjoinedSlotBudgetMinor: 0,
        budgetCurrency: 'SGD',
      ),
      throwsStateError,
    );

    // 2. Owner (kTestUid) sees pencil icon and CAN update budget
    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('owner-budget-scope'),
        overrides: createPlanoraTestOverrides(tripRepo: tripRepo),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Singapore Culinary & Heritage Walk').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('itinerary-sheet-drag-handle')));
    await tester.pumpAndSettle();

    await tester.dragUntilVisible(
      budgetCard,
      find.byType(ListView).first,
      const Offset(0, -240),
    );
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: budgetCard, matching: find.byIcon(LucideIcons.pencil)),
      findsOneWidget,
    );
    await tester.tap(budgetCard);
    await tester.pumpAndSettle();
    expect(find.text('Edit Trip Budget'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('edit-trip-budget-input')),
      '600',
    );
    await tester.tap(find.byKey(const ValueKey('edit-trip-budget-save')));
    await tester.pumpAndSettle();

    final updated = await tripRepo.watchTrip('trip-sg-2026').first;
    expect(updated?.ledgerConfig.budgetMinor, 60000);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Version History records detailed stop names/dates & distinct real actor identities (Editor never shown as Owner); Viewer hides Created with Planora AI card',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final tripRepo = FakeTripRepository();
    final profileRepo = FakeProfileRepository();

    // 1. Editor (Leo Kim, kTestPartnerUid) deletes Haji Lane on Sep 22
    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(
          tripRepo: tripRepo,
          profileRepo: profileRepo,
          extra: [
            authStateProvider.overrideWith(
              (ref) => Stream.value(
                const AppUser(
                  uid: kTestPartnerUid,
                  email: 'leo@planora.app',
                  displayName: 'Leo Kim',
                ),
              ),
            ),
          ],
        ),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Singapore Culinary & Heritage Walk').first);
    await tester.pumpAndSettle();
    // Editor sees Created with Planora AI card on Overview
    expect(find.byKey(const ValueKey('overview-planora-ai-card')), findsOneWidget);

    // Go to Edit Mode -> select Haji Lane -> Delete -> Save
    await tester.tap(find.byKey(const ValueKey('bottom-edit-itinerary-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('edit-checkbox-stop-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('edit-mode-delete-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('edit-mode-save-btn')));
    await tester.pumpAndSettle();

    // Verify Version History recorded Leo Kim (NOT Owner Maya Lin!) with stop name & date
    final versionsAfterEditor =
        await tripRepo.watchVersions('trip-sg-2026').first;
    expect(versionsAfterEditor.length, 1);
    expect(versionsAfterEditor.first.savedByUid, kTestPartnerUid);
    expect(versionsAfterEditor.first.savedByName, 'Leo Kim');
    expect(
      versionsAfterEditor.first.summary,
      'Deleted 1 stop: Haji Lane from Sep 22.',
    );

    // 2. Owner switches Leo Kim to Viewer -> Viewer opens Plan Overview -> Created with Planora AI card is HIDDEN!
    await tripRepo.updateTripMemberRole(
      tripId: 'trip-sg-2026',
      memberUid: kTestPartnerUid,
      role: 'viewer',
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('overview-planora-ai-card')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Full-screen Edit Profile (no Handle/Cancel, Geoapify Home City, Gender), full-screen Plan Trash multi-select, and Travel Stories dynamic year filter',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final trip2026 = Trip(
      id: 'trip-2026-only',
      title: 'Penang Food Trail',
      destination: const TripDestination(
        city: 'Penang',
        country: 'Malaysia',
        lat: 5.4149,
        lng: 100.3371,
      ),
      travelDateMode: TravelDateMode.specificDates,
      startDate: DateTime(2026, 6, 10),
      endDate: DateTime(2026, 6, 12),
      tripDuration: 3,
      createdBy: kTestUid,
      createdWithAI: false,
      memberIds: const [kTestUid],
      members: const {
        kTestUid: TripMember(
          uid: kTestUid,
          name: 'Maya Lin',
          initials: 'ML',
          role: 'owner',
        ),
      },
      ledgerConfig: const TripLedgerConfig(baseCurrency: 'MYR'),
      totalSpentMinor: 0,
      status: TripStatus.completed,
      stopCount: 4,
      updatedAt: DateTime(2026, 6, 12),
    );
    // Cross-year trip spanning Dec 29, 2026 -> Jan 3, 2027 (appears in BOTH 2026 & 2027 once each!)
    final tripCrossYear = Trip(
      id: 'trip-cross-26-27',
      title: 'Tokyo New Year Countdown',
      destination: const TripDestination(
        city: 'Tokyo',
        country: 'Japan',
        lat: 35.6762,
        lng: 139.6503,
      ),
      travelDateMode: TravelDateMode.specificDates,
      startDate: DateTime(2026, 12, 29),
      endDate: DateTime(2027, 1, 3),
      tripDuration: 6,
      createdBy: kTestUid,
      createdWithAI: true,
      memberIds: const [kTestUid],
      members: const {
        kTestUid: TripMember(
          uid: kTestUid,
          name: 'Maya Lin',
          initials: 'ML',
          role: 'owner',
        ),
      },
      ledgerConfig: const TripLedgerConfig(baseCurrency: 'JPY'),
      totalSpentMinor: 0,
      status: TripStatus.upcoming,
      stopCount: 8,
      updatedAt: DateTime(2026, 12, 18),
    );
    final trashed2028 = Trip(
      id: 'trip-trashed-2028',
      title: 'Langkawi 3-Day Trip',
      destination: const TripDestination(
        city: 'Langkawi',
        country: 'Malaysia',
        lat: 6.35,
        lng: 99.8,
      ),
      travelDateMode: TravelDateMode.specificDates,
      startDate: DateTime(2028, 3, 1),
      endDate: DateTime(2028, 3, 3),
      tripDuration: 3,
      createdBy: kTestUid,
      createdWithAI: false,
      memberIds: const [kTestUid],
      members: const {
        kTestUid: TripMember(
          uid: kTestUid,
          name: 'Maya Lin',
          initials: 'ML',
          role: 'owner',
        ),
      },
      ledgerConfig: const TripLedgerConfig(baseCurrency: 'MYR'),
      totalSpentMinor: 0,
      status: TripStatus.trashed,
      stopCount: 3,
      updatedAt: DateTime(2026, 12, 15),
    );

    final tripRepo = FakeTripRepository(
      initialTrips: [trip2026, tripCrossYear, trashed2028],
    );
    final profileRepo = FakeProfileRepository();

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(
          tripRepo: tripRepo,
          profileRepo: profileRepo,
        ),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Go to Profile tab
    await tester.tap(find.text('PROFILE'));
    await tester.pumpAndSettle();

    // 1. Travel Stories dynamic year filter: 2026 & 2027 (2028 trashed is excluded!)
    final yearDropdown =
        find.byKey(const ValueKey('travel-stories-year-dropdown'));
    expect(yearDropdown, findsOneWidget);
    // 2026 has 2 trips (Penang + cross-year Tokyo) -> 2 countries, 2 cities, 2 stories
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('travel-stories-count')),
        matching: find.text('2'),
      ),
      findsOneWidget,
    );

    // Switch dropdown to 2027 RECAP -> 1 trip (cross-year Tokyo only) -> 1 country, 1 city, 1 story
    await tester.tap(yearDropdown);
    await tester.pumpAndSettle();
    expect(find.text('2028 RECAP'), findsNothing);
    await tester.tap(find.text('2027 RECAP').last);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('travel-stories-count')),
        matching: find.text('1'),
      ),
      findsOneWidget,
    );

    // 2. Open full-screen Edit Profile -> NO Handle, NO Cancel, NO Bio; edit Name, Home City & Gender
    final editProfileRow = find.byKey(const ValueKey('profile-edit-row'));
    await tester.ensureVisible(editProfileRow);
    await tester.tap(editProfileRow);
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Edit Profile'), findsOneWidget);
    expect(find.text('Cancel'), findsNothing);
    expect(find.text('Handle'), findsNothing);

    await tester.enterText(
      find.byKey(const ValueKey('edit-profile-name-input')),
      'Zhao Xin',
    );
    await tester.tap(find.byKey(const ValueKey('edit-profile-gender-female')));
    await tester.pumpAndSettle();

    // Home City search sheet
    await tester.tap(find.byKey(const ValueKey('edit-profile-home-city-row')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('home-city-search-input')),
      'Penang',
    );
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-city-result-0')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('edit-profile-save-btn')));
    await tester.pumpAndSettle();

    final savedProfile = await profileRepo.fetchLatestProfile(kTestUid);
    expect(savedProfile?.displayName, 'Zhao Xin');
    expect(savedProfile?.gender, 'female');
    expect(savedProfile?.homeCity, 'Penang, Malaysia');

    // Wait for 'Profile updated' snackbar to clear, then open full-screen Plan Trash
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    final trashRow = find.byKey(const ValueKey('profile-plan-trash-row'));
    await tester.ensureVisible(trashRow);
    await tester.tap(trashRow);
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Plan Trash'), findsOneWidget);
    expect(find.text('Langkawi 3-Day Trip'), findsOneWidget);
    expect(find.text('3 places'), findsOneWidget);

    // Initially nothing selected -> Restore & Delete Permanently disabled
    final restoreBtn = tester.widget<LoadingButton>(
      find.byKey(const ValueKey('plan-trash-restore-btn')),
    );
    final deleteBtn = tester.widget<OutlinedButton>(
      find.byKey(const ValueKey('plan-trash-delete-btn')),
    );
    expect(restoreBtn.onPressed, isNull);
    expect(deleteBtn.onPressed, isNull);

    // Select All -> enables buttons; test Restore
    await tester.tap(find.byKey(const ValueKey('plan-trash-select-all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('plan-trash-restore-btn')));
    await tester.pumpAndSettle();

    expect(find.text('No trashed trips'), findsOneWidget);
    final activeAfterRestore = await tripRepo.watchTrips(kTestUid).first;
    expect(activeAfterRestore.any((t) => t.id == 'trip-trashed-2028'), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Manual Split uses Recording Currency (SGD 50.00) for input & validation, disables Confirm until sum matches, then converts shares cleanly to Settlement Currency (MYR)',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final sgToMyrTrip = Trip(
      id: 'trip-sg-myr',
      title: 'Singapore Weekend',
      destination: const TripDestination(
        city: 'Singapore',
        country: 'Singapore',
        lat: 1.3521,
        lng: 103.8198,
      ),
      travelDateMode: TravelDateMode.flexibleDuration,
      tripDuration: 3,
      createdBy: kTestUid,
      createdWithAI: false,
      memberIds: const [kTestUid, kTestPartnerUid],
      members: const {
        kTestUid: TripMember(
          uid: kTestUid,
          name: 'Maya Lin',
          initials: 'ML',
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
        baseCurrency: 'SGD',
        settlementCurrency: 'MYR',
        budgetMinor: 100000,
      ),
      totalSpentMinor: 0,
      status: TripStatus.upcoming,
      stopCount: 0,
      updatedAt: DateTime(2026, 12, 18),
    );

    final tripRepo = FakeTripRepository(initialTrips: [sgToMyrTrip]);
    final expenseRepo = FakeExpenseRepository();

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(
          tripRepo: tripRepo,
          expenseRepo: expenseRepo,
        ),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('EXPENSE'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('mobile-log-expense-btn')));
    await tester.pumpAndSettle();

    // Enter SGD 50
    await tester.tap(find.byKey(const ValueKey('keypad-5')));
    await tester.tap(find.byKey(const ValueKey('keypad-0')));
    await tester.pumpAndSettle();

    // Open Participants -> switch to Manual
    await tester.tap(find.byKey(const ValueKey('open-participants-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manual'));
    await tester.pumpAndSettle();

    // Must show Recording Currency symbol S$ (NOT RM!) and validate against SGD 50.00
    expect(find.text('Manual shares must sum to SGD 50.00.'), findsOneWidget);
    expect(find.text('S\$'), findsWidgets);

    // Invalid sum (30 + 10 = 40 != 50) keeps Confirm disabled
    await tester.enterText(
      find.byKey(const ValueKey('manual-share-$kTestUid')),
      '30',
    );
    await tester.enterText(
      find.byKey(const ValueKey('manual-share-$kTestPartnerUid')),
      '10',
    );
    await tester.pumpAndSettle();
    expect(find.text('Manual shares must sum to SGD 50.00.'), findsOneWidget);
    final disabledConfirm = tester.widget<InkWell>(
      find.byKey(const ValueKey('confirm-participants-btn')),
    );
    expect(disabledConfirm.onTap, isNull);

    // Valid sum (40 + 10 = 50) clears error and enables Confirm
    await tester.enterText(
      find.byKey(const ValueKey('manual-share-$kTestUid')),
      '40',
    );
    await tester.pumpAndSettle();
    expect(find.text('Manual shares must sum to SGD 50.00.'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('confirm-participants-btn')));
    await tester.pumpAndSettle();

    // Save expense -> verify converted shares in MYR sum strictly to baseAmountMinor!
    await tester.tap(find.byKey(const ValueKey('save-expense-btn')));
    await tester.pumpAndSettle();

    final savedList =
        await expenseRepo.watchExpenses('trip-sg-myr', kTestUid).first;
    expect(savedList.length, 1);
    final exp = savedList.first;
    expect(exp.currency, 'SGD');
    expect(exp.amountMinor, 5000);
    expect(exp.settlementCurrency, 'MYR');
    final sumSettledShares =
        exp.shares.values.fold<int>(0, (acc, v) => acc + v);
    expect(sumSettledShares, exp.baseAmountMinor);
    expect(exp.shares[kTestUid]!, greaterThan(exp.shares[kTestPartnerUid]!));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Sign In & Create Account are top-aligned right below Safe Area with identical header position',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(
          authRepo: FakeAuthRepository(signedIn: false),
        ),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Navigate from Welcome -> Sign In
    await tester.tap(find.byKey(const ValueKey('welcome-login-btn')));
    await tester.pumpAndSettle();

    final signInBackY =
        tester.getTopLeft(find.byKey(const ValueKey('auth-back-to-welcome-btn'))).dy;
    expect(signInBackY, lessThan(40));

    // Switch to Create Account -> top bar remains at exact same Y position!
    await tester.tap(find.text('Create Account').first);
    await tester.pumpAndSettle();

    final createBackY =
        tester.getTopLeft(find.byKey(const ValueKey('auth-back-to-welcome-btn'))).dy;
    expect(createBackY, equals(signInBackY));
    expect(tester.takeException(), isNull);
  });

  test(
      'Rolling Version History keeps newest 10 versions, evicts oldest on 11th/12th, respects fixed 5-min window & separates users',
      () async {
    final repo = FakeTripRepository();
    final created = await repo.createTrip(
      uid: kTestUid,
      ownerName: 'Maya Lin',
      ownerInitials: 'ML',
      title: 'Bangkok 7-Day Trip',
      destinationCity: 'Bangkok',
      destinationCountry: 'Thailand',
      travelDateMode: TravelDateMode.flexibleDuration,
      tripDuration: 7,
      baseCurrency: 'THB',
      budgetMinor: 3000000,
    );

    final baseTime = DateTime.now().add(const Duration(minutes: 10));
    // 1. Create 10 distinct versions (each 10 minutes apart -> never merged)
    for (int i = 1; i <= 10; i++) {
      final t = baseTime.add(Duration(minutes: i * 10));
      final updatedTrip = created.copyWith(title: 'Bangkok Plan v$i');
      await repo.recordAutoVersion(
        trip: updatedTrip,
        stops: const [],
        beforeTrip: created.copyWith(title: 'Bangkok Plan v${i - 1}'),
        beforeStops: const [],
        summary: 'Changed the trip title to "Bangkok Plan v$i".',
        savedByUid: kTestUid,
        savedByName: 'Maya Lin',
        savedByInitials: 'ML',
        now: t,
      );
    }

    var versions = await repo.watchVersions(created.id).first;
    expect(versions.length, 10);
    expect(versions.first.label, contains('v10'));
    expect(versions.last.label, contains('v1'));

    // 2. 11th & 12th versions MUST evict oldest (v1, v2) and appear at top!
    await repo.recordAutoVersion(
      trip: created.copyWith(title: 'Bangkok Plan v11'),
      stops: const [],
      beforeTrip: created.copyWith(title: 'Bangkok Plan v10'),
      beforeStops: const [],
      summary: 'Changed the trip title to "Bangkok Plan v11".',
      savedByUid: kTestUid,
      savedByName: 'Maya Lin',
      savedByInitials: 'ML',
      now: baseTime.add(const Duration(minutes: 110)),
    );
    await repo.recordAutoVersion(
      trip: created.copyWith(title: 'Bangkok Plan v12'),
      stops: const [],
      beforeTrip: created.copyWith(title: 'Bangkok Plan v11'),
      beforeStops: const [],
      summary: 'Changed the trip title to "Bangkok Plan v12".',
      savedByUid: kTestUid,
      savedByName: 'Maya Lin',
      savedByInitials: 'ML',
      now: baseTime.add(const Duration(minutes: 120)),
    );

    versions = await repo.watchVersions(created.id).first;
    expect(versions.length, 10);
    expect(versions.first.label, contains('v12'));
    expect(versions.last.label, contains('v3'));
    expect(versions.any((v) => v.label.contains('v1"')), isFalse);
    expect(versions.any((v) => v.label.contains('v2"')), isFalse);

    // 3. Fixed 5-minute window: edits at +2 min & +4 min merge, but edit at +6 min
    //    from windowStartAt MUST create a new version (never sliding infinitely!).
    await repo.recordAutoVersion(
      trip: created.copyWith(title: 'Bangkok Plan v12a'),
      stops: const [],
      beforeTrip: created.copyWith(title: 'Bangkok Plan v12'),
      beforeStops: const [],
      summary: 'Added 1 stop: Grand Palace to Day 1.',
      savedByUid: kTestUid,
      savedByName: 'Maya Lin',
      savedByInitials: 'ML',
      now: baseTime.add(const Duration(minutes: 122)),
    );
    await repo.recordAutoVersion(
      trip: created.copyWith(title: 'Bangkok Plan v12b'),
      stops: const [],
      beforeTrip: created.copyWith(title: 'Bangkok Plan v12a'),
      beforeStops: const [],
      summary: 'Added 1 stop: Wat Pho to Day 1.',
      savedByUid: kTestUid,
      savedByName: 'Maya Lin',
      savedByInitials: 'ML',
      now: baseTime.add(const Duration(minutes: 124)),
    );
    versions = await repo.watchVersions(created.id).first;
    expect(versions.length, 10);
    expect(versions.first.label, contains('Grand Palace'));
    expect(versions.first.label, contains('Wat Pho'));

    // +6 min from 120 (only +2 min from 124!) MUST start a new version
    await repo.recordAutoVersion(
      trip: created.copyWith(title: 'Bangkok Plan v13'),
      stops: const [],
      beforeTrip: created.copyWith(title: 'Bangkok Plan v12b'),
      beforeStops: const [],
      summary: 'Added 1 stop: Wat Arun to Day 2.',
      savedByUid: kTestUid,
      savedByName: 'Maya Lin',
      savedByInitials: 'ML',
      now: baseTime.add(const Duration(minutes: 126)),
    );
    versions = await repo.watchVersions(created.id).first;
    expect(versions.length, 10);
    expect(versions.first.label, 'Added 1 stop: Wat Arun to Day 2.');
    expect(versions[1].label, contains('Wat Pho'));

    // 4. Different user editing within 1 minute MUST NOT merge with previous user
    await repo.recordAutoVersion(
      trip: created.copyWith(title: 'Bangkok Plan v14'),
      stops: const [],
      beforeTrip: created.copyWith(title: 'Bangkok Plan v13'),
      beforeStops: const [],
      summary: 'Added 1 stop: IconSiam to Day 2.',
      savedByUid: kTestPartnerUid,
      savedByName: 'Leo Kim',
      savedByInitials: 'LK',
      now: baseTime.add(const Duration(minutes: 127)),
    );
    versions = await repo.watchVersions(created.id).first;
    expect(versions.length, 10);
    expect(versions.first.savedByUid, kTestPartnerUid);
    expect(versions.first.savedByName, 'Leo Kim');
    expect(versions[1].savedByUid, kTestUid);
  });

  testWidgets(
      'Ask AI activity selection checkboxes: default unchecked, preserve across Show all, Retry without duplicates, Viewer hidden',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final bangkokTrip = Trip(
      id: 'trip-bkk-7',
      title: 'Bangkok 7-Day Trip',
      destination: const TripDestination(
        city: 'Bangkok',
        country: 'Thailand',
        lat: 13.7563,
        lng: 100.5018,
      ),
      travelDateMode: TravelDateMode.flexibleDuration,
      tripDuration: 7,
      budgetCurrency: 'THB',
      userBudgetMinor: 3000000,
      status: TripStatus.upcoming,
      createdBy: kTestUid,
      createdWithAI: false,
      memberIds: const [kTestUid, kTestPartnerUid],
      members: const {
        kTestUid: TripMember(
          uid: kTestUid,
          name: 'Maya Lin',
          initials: 'ML',
          role: 'owner',
        ),
        kTestPartnerUid: TripMember(
          uid: kTestPartnerUid,
          name: 'Leo Kim',
          initials: 'LK',
          role: 'viewer',
        ),
      },
      ledgerConfig: const TripLedgerConfig(
        baseCurrency: 'THB',
        settlementCurrency: 'THB',
        budgetMinor: 3000000,
      ),
      stopCount: 0,
      totalSpentMinor: 0,
      updatedAt: DateTime(2026, 12, 19),
    );

    final tripRepo = FakeTripRepository(initialTrips: [bangkokTrip]);
    final stops35 = List.generate(
      35,
      (i) => AiStopDraft(
        dayIndex: (i ~/ 5) + 1,
        title: 'Bangkok Stop ${i + 1}',
        category: i.isEven ? 'Culture' : 'Food',
        startTime: '${(9 + (i % 5) * 2).toString().padLeft(2, '0')}:00',
        endTime: '${(10 + (i % 5) * 2).toString().padLeft(2, '0')}:30',
        estimatedCostMinor: 35000,
        note: 'Authentic highlight #${i + 1} in Bangkok.',
        address: 'Bangkok, Thailand',
        lat: 13.75 + i * 0.001,
        lng: 100.50 + i * 0.001,
      ),
    );

    final aiConvRepo = FakeAiConversationRepository(
      initial: {
        kTestUid: [
          AiConversation(
            id: 'conv-bkk-owner',
            userId: kTestUid,
            title: 'Bangkok 7-Day Trip',
            updatedAt: DateTime(2026, 12, 19, 9, 0),
            planningState: const TravelPlanningState(
              destination: 'Bangkok, Thailand',
              countryCode: 'TH',
              travelDateMode: 'FLEXIBLE_DURATION',
              tripDuration: 7,
              linkedTripId: 'trip-bkk-7',
              linkedTripTitle: 'Bangkok 7-Day Trip',
            ),
            messages: [
              AiChatMessage(
                id: 'msg-bkk-1',
                role: 'assistant',
                text: 'Here are 35 curated activities for your Bangkok 7-Day Trip.',
                createdAt: DateTime(2026, 12, 19, 9, 0),
                applyMode: 'SCHEDULE',
                routeCard: AiRouteCard(
                  title: 'Bangkok Cultural and Culinary Journey',
                  city: 'Bangkok',
                  country: 'Thailand',
                  countryCode: 'TH',
                  days: 7,
                  travelDateMode: TravelDateMode.flexibleDuration,
                  tripDuration: 7,
                  currency: 'THB',
                  totalEstimatedBudgetMinor: 1502200,
                  highlights: const ['STREET FOOD', 'HERITAGE'],
                  stops: stops35,
                ),
              ),
            ],
          ),
        ],
        kTestPartnerUid: [
          AiConversation(
            id: 'conv-bkk-viewer',
            userId: kTestPartnerUid,
            title: 'Bangkok 7-Day Trip',
            updatedAt: DateTime(2026, 12, 19, 9, 0),
            planningState: const TravelPlanningState(
              destination: 'Bangkok, Thailand',
              countryCode: 'TH',
              travelDateMode: 'FLEXIBLE_DURATION',
              tripDuration: 7,
              linkedTripId: 'trip-bkk-7',
              linkedTripTitle: 'Bangkok 7-Day Trip',
            ),
            messages: [
              AiChatMessage(
                id: 'msg-bkk-v1',
                role: 'assistant',
                text: 'Here are 35 curated activities for your Bangkok 7-Day Trip.',
                createdAt: DateTime(2026, 12, 19, 9, 0),
                applyMode: 'SCHEDULE',
                routeCard: AiRouteCard(
                  title: 'Bangkok Cultural and Culinary Journey',
                  city: 'Bangkok',
                  country: 'Thailand',
                  countryCode: 'TH',
                  days: 7,
                  travelDateMode: TravelDateMode.flexibleDuration,
                  tripDuration: 7,
                  currency: 'THB',
                  totalEstimatedBudgetMinor: 1502200,
                  highlights: const ['STREET FOOD', 'HERITAGE'],
                  stops: stops35,
                ),
              ),
            ],
          ),
        ],
      },
    );

    final authRepo = FakeAuthRepository(signedIn: true);

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(
          authRepo: authRepo,
          tripRepo: tripRepo,
          aiConvRepo: aiConvRepo,
        ),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Open Ask AI -> select Bangkok conversation
    await tester.tap(find.text('Ask AI').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bangkok 7-Day Trip').first);
    await tester.pumpAndSettle();

    // 1. Default: 0 of 35 selected, CTA disabled ("Add 0 Selected Activities")
    expect(find.text('0 of 35 selected'), findsOneWidget);
    final applyBtn = find.byKey(const ValueKey('ai-route-apply-btn'));
    await tester.scrollUntilVisible(
      applyBtn,
      250,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Add 0 Selected Activities'), findsOneWidget);
    expect(
      tester.widget<PlanoraButton>(applyBtn).onPressed,
      isNull,
    );

    // 2. Select 3 activities from first 10, expand Show all stops, select 2 more (indices 10 & 11)
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('ai-route-stop-checkbox-0')),
      -250,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.byKey(const ValueKey('ai-route-stop-checkbox-0')));
    await tester.tap(find.byKey(const ValueKey('ai-route-stop-checkbox-1')));
    await tester.tap(find.byKey(const ValueKey('ai-route-stop-checkbox-2')));
    await tester.pumpAndSettle();
    expect(find.text('3 of 35 selected'), findsOneWidget);

    // Toggle "Show all 35 stops" -> selection preserved!
    final toggleBtn = find.byKey(const ValueKey('route-card-toggle-stops-btn'));
    await tester.scrollUntilVisible(
      toggleBtn,
      250,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.ensureVisible(toggleBtn);
    await tester.pumpAndSettle();
    await tester.tap(toggleBtn);
    await tester.pumpAndSettle();
    expect(find.text('3 of 35 selected'), findsOneWidget);

    // Select 2 more stops beyond initial 10 (total 5)
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('ai-route-stop-checkbox-11')),
      250,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.byKey(const ValueKey('ai-route-stop-checkbox-10')));
    await tester.tap(find.byKey(const ValueKey('ai-route-stop-checkbox-11')));
    await tester.pumpAndSettle();

    // Collapse back to Show fewer stops -> still 5 selected!
    await tester.ensureVisible(toggleBtn);
    await tester.pumpAndSettle();
    await tester.tap(toggleBtn);
    await tester.pumpAndSettle();
    expect(find.text('Add 5 Selected Activities'), findsOneWidget);

    // 3. Simulate failure on first save -> error SnackBar with Retry, selection kept!
    tripRepo.failNextBatchAddError = Exception('permission-denied');
    await tester.scrollUntilVisible(
      applyBtn,
      250,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(applyBtn);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Firestore rejected the write'),
      findsOneWidget,
    );
    expect(find.text('Add 5 Selected Activities'), findsOneWidget);

    // 4. Tap Retry -> succeeds, ONLY the 5 selected stops added, Added badges shown, Version History updated!
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    final savedStops = await tripRepo.watchStops('trip-bkk-7').first;
    expect(savedStops.length, 5);
    expect(
      savedStops.map((s) => s.title).toSet(),
      equals({
        'Bangkok Stop 1',
        'Bangkok Stop 2',
        'Bangkok Stop 3',
        'Bangkok Stop 11',
        'Bangkok Stop 12',
      }),
    );
    final versions = await tripRepo.watchVersions('trip-bkk-7').first;
    expect(versions.isNotEmpty, isTrue);
    expect(versions.first.label, contains('Updated itinerary through Ask AI'));
    expect(versions.first.label, contains('Bangkok Stop 1'));

    // Added badges visible for added stops (indices 0, 1, 2)
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('ai-route-stop-added-0')),
      -250,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.byKey(const ValueKey('ai-route-stop-added-0')), findsOneWidget);
    expect(find.text('0 of 30 selected'), findsOneWidget);

    // 5. Switch to Viewer (Leo Kim) -> NO checkboxes, NO Select All, NO Add button, YES read-only banner!
    authRepo.emitUser(
      const AppUser(
        uid: kTestPartnerUid,
        email: 'leo@planora.app',
        displayName: 'Leo Kim',
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bangkok 7-Day Trip').first);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ai-route-stop-checkbox-0')), findsNothing);
    expect(find.byKey(const ValueKey('ai-route-select-all-btn')), findsNothing);
    expect(find.byKey(const ValueKey('ai-route-apply-btn')), findsNothing);
    expect(
      find.byKey(const ValueKey('ai-route-viewer-readonly-banner')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Edit Profile preserves form data on save failure and persists cleanly on retry',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final authRepo = FakeAuthRepository(signedIn: true);
    final profileRepo = FakeProfileRepository();
    final tripRepo = FakeTripRepository();

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(
          authRepo: authRepo,
          profileRepo: profileRepo,
          tripRepo: tripRepo,
        ),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Navigate to Profile -> Edit Profile
    await tester.tap(find.text('PROFILE'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit Profile'));
    await tester.pumpAndSettle();

    // Update display name and select Female
    await tester.enterText(
      find.byKey(const ValueKey('edit-profile-name-input')),
      'Zhao Xin',
    );
    await tester.tap(find.byKey(const ValueKey('edit-profile-gender-female')));
    await tester.pumpAndSettle();

    // Inject transient save failure -> error shown, entered values preserved!
    profileRepo.failNextUpdateError = Exception('permission-denied');
    await tester.tap(find.byKey(const ValueKey('edit-profile-save-btn')));
    await tester.pumpAndSettle();
    expect(find.textContaining('permission'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(
            find.byKey(const ValueKey('edit-profile-name-input')),
          )
          .controller!
          .text,
      'Zhao Xin',
    );

    // Tap Save again -> succeeds, updates Profile + Firebase Auth + trip members, returns to ProfileScreen!
    await tester.tap(find.byKey(const ValueKey('edit-profile-save-btn')));
    await tester.pumpAndSettle();

    final latest = await profileRepo.fetchLatestProfile(kTestUid);
    expect(latest?.displayName, 'Zhao Xin');
    expect(latest?.gender, 'female');
    expect(authRepo.currentUser?.displayName, 'Zhao Xin');
    final trips = await tripRepo.watchTrips(kTestUid).first;
    expect(
      trips.every((t) => t.members[kTestUid]?.name == 'Zhao Xin'),
      isTrue,
    );
    expect(find.text('Zhao Xin'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  test(
      'Sign In error code mapper returns exact English messages and preserves Email Enumeration Protection',
      () {
    expect(
      mapFirebaseAuthErrorCode('user-not-found'),
      'Account not found. Please create an account first.',
    );
    expect(
      mapFirebaseAuthErrorCode('wrong-password'),
      'Incorrect password. Please try again.',
    );
    expect(
      mapFirebaseAuthErrorCode('invalid-credential'),
      'Incorrect email or password. Please check and try again.',
    );
    expect(
      mapFirebaseAuthErrorCode('invalid-email'),
      'Please enter a valid email address.',
    );
    expect(
      mapFirebaseAuthErrorCode('email-not-verified'),
      'Please verify your email before signing in.',
    );
    expect(
      mapFirebaseAuthErrorCode('network-request-failed'),
      'Network error. Please check your connection and try again.',
    );
  });

  testWidgets(
      'Email Verification flow: Create Account signs out -> returns to Sign In with verification notice, blocks unverified login, supports Resend cooldown, then allows verified Sign In',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final authRepo = FakeAuthRepository(
      signedIn: false,
      requireEmailVerificationOnRegister: true,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(authRepo: authRepo),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Welcome -> Create Account
    await tester.tap(find.byKey(const ValueKey('welcome-get-started-btn')));
    await tester.pumpAndSettle();

    // Fill Display Name, Email, Password and submit
    final textFields = find.byType(TextField);
    await tester.enterText(textFields.at(0), 'New Traveler');
    await tester.enterText(textFields.at(1), 'new.traveler@example.com');
    await tester.enterText(textFields.at(2), 'secret123');
    await tester.tap(find.widgetWithText(PlanoraButton, 'Create Account'));
    await tester.pumpAndSettle();

    // Signed out, returned to Sign In tab, password cleared, shows verification notice & 60s cooldown
    expect(authRepo.currentUser, isNull);
    expect(
      find.textContaining(
        'A verification email has been sent to your email address. Please verify your email before signing in.',
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('auth-resend-verification-btn')),
      findsOneWidget,
    );
    expect(find.textContaining('Resend Verification Email (60s)'), findsOneWidget);

    // Wait out 60s cooldown -> tapping Resend WITHOUT entering password prompts for password (never stores plaintext password!)
    await tester.pump(const Duration(seconds: 61));
    await tester.pumpAndSettle();
    expect(find.text('Resend Verification Email'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('auth-resend-verification-btn')));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Please enter your password above to resend the verification email.',
      ),
      findsOneWidget,
    );
    expect(authRepo.resendCount, 0);

    // Enter password -> attempt Sign In before verifying email -> blocked!
    final signInFields = find.byType(TextField);
    await tester.enterText(signInFields.at(1), 'secret123');
    await tester.tap(find.widgetWithText(PlanoraButton, 'Sign In'));
    await tester.pumpAndSettle();
    expect(
      find.text('Please verify your email before signing in.'),
      findsOneWidget,
    );
    expect(authRepo.currentUser, isNull);

    // If Firebase rejects resend (e.g. too-many-requests), show error and NEVER show fake success or start cooldown!
    authRepo.nextResendFailure = const AuthFailure(
      'Too many verification email requests. Please wait a minute and check your inbox or spam/junk folder before trying again.',
      code: 'too-many-requests',
    );
    await tester.tap(find.byKey(const ValueKey('auth-resend-verification-btn')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Too many verification email requests'), findsOneWidget);
    expect(find.byKey(const ValueKey('auth-info-banner')), findsNothing);
    expect(find.text('Resend Verification Email'), findsOneWidget);

    // Successful Resend -> Firebase confirms -> shows confirmation banner & starts 60s cooldown!
    await tester.tap(find.byKey(const ValueKey('auth-resend-verification-btn')));
    await tester.pumpAndSettle();
    expect(authRepo.resendCount, 1);
    expect(find.byKey(const ValueKey('auth-info-banner')), findsOneWidget);
    expect(find.textContaining('Resend Verification Email (60s)'), findsOneWidget);

    // Mark email verified -> Sign In succeeds and enters Planora!
    authRepo.markEmailVerified('new.traveler@example.com', true);
    await tester.tap(find.widgetWithText(PlanoraButton, 'Sign In'));
    await tester.pumpAndSettle();
    expect(authRepo.currentUser, isNotNull);
    expect(find.text('Plan'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'New user starts with completely empty Travel Preferences ("No travel preferences set yet.") and static Language row without chevron',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    expect(TravelTaste.empty().isEmpty, isTrue);
    expect(TravelTaste.empty().companions, isEmpty);
    expect(TravelTaste.empty().interests, isEmpty);
    expect(TravelTaste.empty().surprises, isEmpty);
    expect(TravelTaste.empty().avoidances, isEmpty);
    expect(TravelTaste.empty().specialNeeds, isEmpty);

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('PROFILE'));
    await tester.pumpAndSettle();

    // Empty travel preferences copy shown, NO default chips (FRIENDS / LOCAL FOOD / HERITAGE / HIDDEN GEMS)
    expect(
      find.byKey(const ValueKey('profile-empty-preferences-text')),
      findsOneWidget,
    );
    expect(find.text('No travel preferences set yet.'), findsOneWidget);
    expect(find.text('FRIENDS'), findsNothing);
    expect(find.text('LOCAL FOOD'), findsNothing);
    expect(find.text('HERITAGE'), findsNothing);
    expect(find.text('HIDDEN GEMS'), findsNothing);

    // Language row displays Language + English with NO chevron icon and NO InkWell tap handler
    final langRow = find.byKey(const ValueKey('profile-language-row'));
    await tester.ensureVisible(langRow);
    await tester.pumpAndSettle();
    expect(find.descendant(of: langRow, matching: find.text('Language')), findsOneWidget);
    expect(find.descendant(of: langRow, matching: find.text('English')), findsOneWidget);
    expect(
      find.descendant(of: langRow, matching: find.byIcon(LucideIcons.chevronRight)),
      findsNothing,
    );
    expect(
      find.descendant(of: langRow, matching: find.byType(InkWell)),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  test(
      'Version History describeDayReorderChange accurately reports only changed positions (swap, single drag, multi-reorder, and no-op)',
      () {
    TripStop mk(String id, String title, double rank) => TripStop(
          id: id,
          dayIndex: 1,
          orderRank: rank,
          title: title,
          category: 'Landmark',
          startTime: '09:00',
          endTime: '10:00',
          note: '',
          updatedBy: kTestUid,
        );

    final s1 = mk('s1', 'Merdeka Square', 1000);
    final s2 = mk('s2', 'Central Market', 2000);
    final s3 = mk('s3', 'KL Tower', 3000);
    final s4 = mk('s4', 'Petaling Street', 4000);
    final s5 = mk('s5', 'Bank Negara', 5000);

    final original = [s1, s2, s3, s4, s5];

    // 1. No actual position change -> null (no version recorded!)
    expect(
      describeDayReorderChange(
        beforeDayStops: original,
        afterDayStops: [s1, s2, s3, s4, s5],
        dayLabel: 'Dec 21',
      ),
      isNull,
    );

    // 2. Swap position 4 and 5 ONLY -> NEVER says "Reordered 5 stops"!
    final swapped45 = [s1, s2, s3, s5, s4];
    expect(
      describeDayReorderChange(
        beforeDayStops: original,
        afterDayStops: swapped45,
        dayLabel: 'Dec 21',
      ),
      'Swapped Bank Negara and Petaling Street on Dec 21.',
    );

    // 3. Drag single stop from position 5 to position 2
    final dragged5to2 = [s1, s5, s2, s3, s4];
    expect(
      describeDayReorderChange(
        beforeDayStops: original,
        afterDayStops: dragged5to2,
        dayLabel: 'Dec 21',
      ),
      'Moved Bank Negara from position 5 to 2 on Dec 21.',
    );

    // 4. Independent multi-stop reorder (swap 1&2 AND swap 4&5 -> 4 changed, s3 unchanged!)
    final multiChanged = [s2, s1, s3, s5, s4];
    final multiSummary = describeDayReorderChange(
      beforeDayStops: original,
      afterDayStops: multiChanged,
      dayLabel: 'Dec 21',
    );
    expect(multiSummary, isNotNull);
    expect(multiSummary, startsWith('Reordered 4 stops on Dec 21:'));
    expect(multiSummary, contains('Bank Negara (5 → 4)'));
    expect(multiSummary, contains('Petaling Street (4 → 5)'));
    expect(multiSummary, isNot(contains('KL Tower')));
  });

  testWidgets(
      'TripDetailScreen removes Transit/Open in Maps, SegmentedBar, Parse Link, Judge Route, and Rain-Safe Swap button',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final tomorrow = DateTime.now().add(const Duration(days: 1));
    final rainTrip = Trip(
      id: 'trip-weather-cleanup',
      title: 'Kuala Lumpur',
      destination: const TripDestination(
        city: 'Kuala Lumpur',
        country: 'Malaysia',
        lat: 3.139,
        lng: 101.6869,
      ),
      travelDateMode: TravelDateMode.specificDates,
      startDate: DateTime(tomorrow.year, tomorrow.month, tomorrow.day),
      endDate: DateTime(tomorrow.year, tomorrow.month, tomorrow.day + 2),
      tripDuration: 3,
      createdBy: kTestUid,
      createdWithAI: true,
      memberIds: const [kTestUid],
      members: const {
        kTestUid: TripMember(
          uid: kTestUid,
          name: 'Maya Lin',
          initials: 'ML',
          role: 'owner',
        ),
      },
      ledgerConfig: const TripLedgerConfig(
        baseCurrency: 'MYR',
        settlementCurrency: 'MYR',
        budgetMinor: 100000,
      ),
      totalSpentMinor: 0,
      status: TripStatus.upcoming,
      stopCount: 1,
      updatedAt: DateTime.now(),
    );

    final tripRepo = FakeTripRepository(initialTrips: [rainTrip]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(
          tripRepo: tripRepo,
          geoRepo: FakeGeoWeatherRepository(hasRainRisk: true),
        ),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Open trip directly
    final container = ProviderScope.containerOf(
      tester.element(find.byType(PlanoraApp)),
    );
    final trip = rainTrip;
    container.read(planoraRouterProvider).go('/plan/${trip.id}');
    await tester.pumpAndSettle();

    // 1. Map controls: Recenter present; Walk/Drive toggle, route summary, Transit & Open in Maps REMOVED
    expect(find.byKey(const ValueKey('route-map-recenter-btn')), findsOneWidget);
    expect(find.byKey(const ValueKey('route-map-mode-sliding-tabs')), findsNothing);
    expect(find.text('Walk'), findsNothing);
    expect(find.text('Drive'), findsNothing);
    expect(find.text('Transit'), findsNothing);
    expect(find.text('Open in Maps'), findsNothing);
    expect(find.byKey(const ValueKey('route-map-open-maps-btn')), findsNothing);

    // 2. Itinerary Overview: Segmented Bar, Parse Link & Judge Route REMOVED
    expect(find.text('ITINERARY OVERVIEW'), findsOneWidget);
    expect(find.byType(PlanoraSegmentedBar), findsNothing);
    expect(find.text('Parse Link'), findsNothing);
    expect(find.text('Judge Route'), findsNothing);
    expect(find.byKey(const ValueKey('trip-parse-link-btn')), findsNothing);
    expect(find.byKey(const ValueKey('trip-judge-route-btn')), findsNothing);

    // 3. Day 1 Weather Alert: keeps alert, temp range & advice, REMOVES Ask AI for Rain-Safe Swap
    await tester.tap(find.text(trip.dayTabLabel(1)));
    await tester.pumpAndSettle();
    expect(find.text('WEATHER ALERT · OPEN-METEO'), findsOneWidget);
    expect(find.text('24°–31°C'), findsOneWidget);
    expect(
      find.text('100% rain likelihood between 13:00 and 21:00.'),
      findsOneWidget,
    );
    expect(find.text('Ask AI for Rain-Safe Swap'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Expense mobile trip selector shows full dates, days/nights & currency without overflow, and Participants hides Invite Members',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final sgTrip = Trip(
      id: 'trip-sg-mobile',
      title: 'Singapore',
      destination: const TripDestination(
        city: 'Singapore',
        country: 'Singapore',
        lat: 1.3521,
        lng: 103.8198,
      ),
      travelDateMode: TravelDateMode.specificDates,
      startDate: DateTime(2027, 1, 2),
      endDate: DateTime(2027, 1, 5),
      tripDuration: 4,
      createdBy: kTestUid,
      createdWithAI: true,
      memberIds: const [kTestUid, kTestPartnerUid],
      members: const {
        kTestUid: TripMember(
          uid: kTestUid,
          name: 'Maya Lin',
          initials: 'ML',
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
        baseCurrency: 'SGD',
        settlementCurrency: 'MYR',
        budgetMinor: 200000,
      ),
      totalSpentMinor: 0,
      status: TripStatus.upcoming,
      stopCount: 12,
      updatedAt: DateTime(2026, 12, 19),
    );
    final klTrip = Trip(
      id: 'trip-kl-mobile',
      title: 'Kuala Lumpur',
      destination: const TripDestination(
        city: 'Kuala Lumpur',
        country: 'Malaysia',
        lat: 3.139,
        lng: 101.6869,
      ),
      travelDateMode: TravelDateMode.specificDates,
      startDate: DateTime(2026, 12, 21),
      endDate: DateTime(2026, 12, 23),
      tripDuration: 3,
      createdBy: kTestUid,
      createdWithAI: true,
      memberIds: const [kTestUid, kTestPartnerUid],
      members: sgTrip.members,
      ledgerConfig: const TripLedgerConfig(
        baseCurrency: 'MYR',
        settlementCurrency: 'MYR',
        budgetMinor: 150000,
      ),
      totalSpentMinor: 0,
      status: TripStatus.upcoming,
      stopCount: 15,
      updatedAt: DateTime(2026, 12, 18),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(
          tripRepo: FakeTripRepository(initialTrips: [sgTrip, klTrip]),
        ),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('EXPENSE'));
    await tester.pumpAndSettle();

    final selector = find.byKey(const ValueKey('expense-trip-selector'));
    expect(selector, findsOneWidget);
    expect(find.descendant(of: selector, matching: find.text('Singapore')), findsOneWidget);
    expect(
      find.descendant(of: selector, matching: find.text('Jan 02 - Jan 05, 2027')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: selector, matching: find.textContaining('4 Days, 3 Nights')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: selector, matching: find.text('SGD → MYR')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: selector, matching: find.text('2 TRIPS')),
      findsOneWidget,
    );

    // Open Log Expense -> Participants: Invite Members button is REMOVED
    await tester.tap(find.byKey(const ValueKey('mobile-log-expense-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('open-participants-btn')));
    await tester.pumpAndSettle();

    expect(find.text('Participants'), findsOneWidget);
    expect(find.text('Invite Members'), findsNothing);
    expect(find.byKey(const ValueKey('participants-invite-btn')), findsNothing);
    expect(find.text('Equal'), findsOneWidget);
    expect(find.text('Manual'), findsOneWidget);
    expect(find.text('Personal'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Invite link redirects Owner & existing members directly to trip without Successfully Joined screen, and shows role-specific copy for first-time Editor/Viewer',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final tripRepo = FakeTripRepository();
    final trips = await tripRepo.watchTrips(kTestUid).first;
    final trip = trips.first;

    final inviteRepo = FakeInviteRepository(
      onAcceptInvite: (token) async {
        if (token == 'tok-owner') {
          return AcceptInviteResult(
            joined: false,
            alreadyMember: true,
            isOwner: true,
            role: 'owner',
            tripId: trip.id,
            tripTitle: trip.title,
          );
        }
        if (token == 'tok-member') {
          return AcceptInviteResult(
            joined: false,
            alreadyMember: true,
            isOwner: false,
            role: 'editor',
            tripId: trip.id,
            tripTitle: trip.title,
          );
        }
        if (token == 'tok-viewer') {
          return AcceptInviteResult(
            joined: true,
            alreadyMember: false,
            isOwner: false,
            role: 'viewer',
            tripId: trip.id,
            tripTitle: trip.title,
          );
        }
        return AcceptInviteResult(
          joined: true,
          alreadyMember: false,
          isOwner: false,
          role: 'editor',
          tripId: trip.id,
          tripTitle: trip.title,
        );
      },
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(
          tripRepo: tripRepo,
          inviteRepo: inviteRepo,
        ),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    final router = ProviderScope.containerOf(
      tester.element(find.byType(PlanoraApp)),
    ).read(planoraRouterProvider);

    // 1. Owner clicks own invite link -> redirects straight to trip with notice (NO Successfully Joined)
    router.go('/invite/tok-owner');
    await tester.pumpAndSettle();
    expect(find.text('Successfully joined'), findsNothing);
    expect(find.text('You already own this trip.'), findsOneWidget);
    expect(find.text('ITINERARY OVERVIEW'), findsOneWidget);

    // 2. Existing member clicks invite link -> redirects straight to trip with notice
    router.go('/invite/tok-member');
    await tester.pumpAndSettle();
    expect(find.text('Successfully joined'), findsNothing);
    expect(find.text('You are already a member of this trip.'), findsOneWidget);

    // 3. First-time Editor -> shows Successfully Joined with Editor description
    router.go('/invite/tok-editor');
    await tester.pumpAndSettle();
    expect(find.text('SUCCESSFULLY JOINED'), findsOneWidget);
    expect(
      find.text(
        'You can now edit the itinerary and collaborate with other members.',
      ),
      findsOneWidget,
    );

    // 4. First-time Viewer -> shows Successfully Joined with Viewer description
    router.go('/invite/tok-viewer');
    await tester.pumpAndSettle();
    expect(find.text('SUCCESSFULLY JOINED'), findsOneWidget);
    expect(
      find.text('You can now view the trip itinerary and details.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'PlanoraUserAvatar syncs updated Profile Photos live by UID across My Trips, Overview, Plan Settings, Log Expense, and Record Book Settings',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final profileRepo = FakeProfileRepository();
    const mayaPhoto = 'https://cdn.planora.test/maya-avatar.jpg';
    const leoPhoto = 'https://cdn.planora.test/leo-avatar.jpg';

    final mayaProfile = await profileRepo.fetchLatestProfile(kTestUid);
    await profileRepo.updateProfile(mayaProfile!.copyWith(photoUrl: mayaPhoto));
    final leoProfile = await profileRepo.fetchLatestProfile(kTestPartnerUid);
    await profileRepo.updateProfile(leoProfile!.copyWith(photoUrl: leoPhoto));

    // Trip members intentionally have photoUrl == null (stale snapshot) to verify live UID resolution!
    final trip = Trip(
      id: 'trip-avatar-sync',
      title: 'Singapore',
      destination: const TripDestination(
        city: 'Singapore',
        country: 'Singapore',
        lat: 1.3521,
        lng: 103.8198,
      ),
      travelDateMode: TravelDateMode.specificDates,
      startDate: DateTime(2027, 1, 2),
      endDate: DateTime(2027, 1, 5),
      tripDuration: 4,
      createdBy: kTestUid,
      createdWithAI: true,
      memberIds: const [kTestUid, kTestPartnerUid],
      members: const {
        kTestUid: TripMember(
          uid: kTestUid,
          name: 'Maya Lin',
          initials: 'ML',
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
        baseCurrency: 'SGD',
        settlementCurrency: 'MYR',
        budgetMinor: 200000,
      ),
      totalSpentMinor: 0,
      status: TripStatus.upcoming,
      stopCount: 5,
      updatedAt: DateTime(2026, 12, 19),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(
          tripRepo: FakeTripRepository(initialTrips: [trip]),
          profileRepo: profileRepo,
        ),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    final mayaImgKey = ValueKey('user-avatar-img-$kTestUid-$mayaPhoto');
    final leoImgKey = ValueKey('user-avatar-img-$kTestPartnerUid-$leoPhoto');

    // 1. My Trips card (PlanScreen) resolves BOTH Owner & Partner live photos
    expect(find.byType(PlanoraUserAvatar), findsWidgets);
    expect(find.byKey(mayaImgKey), findsWidgets);
    expect(find.byKey(leoImgKey), findsWidgets);

    final router = ProviderScope.containerOf(
      tester.element(find.byType(PlanoraApp)),
    ).read(planoraRouterProvider);

    // 2. Plan Overview (TripDetailScreen)
    router.go('/plan/${trip.id}');
    await tester.pumpAndSettle();
    expect(find.byKey(mayaImgKey), findsWidgets);
    expect(find.byKey(leoImgKey), findsWidgets);

    // 3. Plan Settings -> Manage Members
    router.push('/plan/${trip.id}/settings');
    await tester.pumpAndSettle();
    expect(find.byKey(mayaImgKey), findsWidgets);
    expect(find.byKey(leoImgKey), findsWidgets);

    // 4. Record Book Settings -> Members
    router.push('/expense/${trip.id}/settings');
    await tester.pumpAndSettle();
    expect(find.byKey(mayaImgKey), findsWidgets);
    expect(find.byKey(leoImgKey), findsWidgets);

    // 5. Expense -> Log Expense (Paid By pill + Participants list)
    router.go('/expense');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Log Expense'));
    await tester.pumpAndSettle();
    // Paid By pill shows Owner's live photo
    expect(find.byKey(mayaImgKey), findsWidgets);
    // Participants list shows both Owner & Partner live photos
    await tester.tap(find.byKey(const ValueKey('open-participants-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(mayaImgKey), findsWidgets);
    expect(find.byKey(leoImgKey), findsWidgets);

    // Drain any expected network-image exception from fake HTTPS test URLs cleanly
    tester.takeException();
  });

  testWidgets(
      'Expense syncs latest Trip Cover Photo in selector & picker, removes AI Log button, and shows Manual (2) instead of Exact (2)',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    const klCover = 'https://cdn.planora.test/kl-petronas-cover.jpg';
    final klTrip = Trip(
      id: 'trip-kl-cover',
      title: 'Kuala Lumpur',
      destination: const TripDestination(
        city: 'Kuala Lumpur',
        country: 'Malaysia',
        lat: 3.139,
        lng: 101.6869,
      ),
      travelDateMode: TravelDateMode.specificDates,
      startDate: DateTime(2026, 12, 21),
      endDate: DateTime(2026, 12, 23),
      tripDuration: 3,
      coverPhotoUrl: klCover,
      createdBy: kTestUid,
      createdWithAI: true,
      memberIds: const [kTestUid, kTestPartnerUid],
      members: const {
        kTestUid: TripMember(
          uid: kTestUid,
          name: 'Maya Lin',
          initials: 'ML',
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
        budgetMinor: 150000,
      ),
      totalSpentMinor: 0,
      status: TripStatus.upcoming,
      stopCount: 15,
      updatedAt: DateTime(2026, 12, 20),
    );
    final sgTrip = Trip(
      id: 'trip-sg-default',
      title: 'Singapore',
      destination: const TripDestination(
        city: 'Singapore',
        country: 'Singapore',
        lat: 1.3521,
        lng: 103.8198,
      ),
      travelDateMode: TravelDateMode.specificDates,
      startDate: DateTime(2027, 1, 2),
      endDate: DateTime(2027, 1, 5),
      tripDuration: 4,
      createdBy: kTestUid,
      createdWithAI: true,
      memberIds: const [kTestUid, kTestPartnerUid],
      members: klTrip.members,
      ledgerConfig: const TripLedgerConfig(
        baseCurrency: 'SGD',
        settlementCurrency: 'MYR',
        budgetMinor: 200000,
      ),
      totalSpentMinor: 0,
      status: TripStatus.upcoming,
      stopCount: 20,
      updatedAt: DateTime(2026, 12, 19),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(
          tripRepo: FakeTripRepository(initialTrips: [klTrip, sgTrip]),
        ),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('EXPENSE'));
    await tester.pumpAndSettle();

    // 1. Custom cover photo renders in Expense trip selector
    final coverKey = ValueKey('trip-cover-thumb-${klTrip.id}-$klCover');
    expect(find.byKey(coverKey), findsOneWidget);

    // 2. AI Log button is removed; full-width Log Expense CTA remains
    expect(find.text('AI Log'), findsNothing);
    expect(find.byKey(const ValueKey('mobile-ai-log-btn')), findsNothing);
    expect(find.byKey(const ValueKey('mobile-log-expense-btn')), findsOneWidget);

    // 3. Open Select Trip Plan modal -> custom cover photo also syncs inside picker!
    await tester.tap(find.byKey(const ValueKey('expense-trip-selector')));
    await tester.pumpAndSettle();
    expect(find.text('Select Trip Plan'), findsOneWidget);
    expect(find.byKey(coverKey), findsWidgets);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    // 4. Open Log Expense -> enter 25 -> switch to Manual split (12.50 + 12.50) -> Confirm -> shows "Paid by Me · Manual (2)"
    await tester.tap(find.byKey(const ValueKey('mobile-log-expense-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2'));
    await tester.tap(find.text('5'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('open-participants-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manual'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('manual-share-$kTestUid')),
      '12.50',
    );
    await tester.enterText(
      find.byKey(const ValueKey('manual-share-$kTestPartnerUid')),
      '12.50',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();

    expect(find.text('Paid by Me · Manual (2)'), findsOneWidget);
    expect(find.textContaining('Exact ('), findsNothing);
    tester.takeException();
  });

  testWidgets(
      'Ask AI: Translate header button removed; + attachment offers Photo Library / Take Photo, shows removable preview, never auto-fills a prompt or auto-sends, and sends image + user text together',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // Minimal valid 1x1 PNG bytes for Image.memory in widget tests
    final fakePng = Uint8List.fromList(const [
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
    final samplePhoto = PickedImageData(
      bytes: fakePng,
      mimeType: 'image/png',
      fileName: 'menu.png',
    );
    PlanoraImagePicker.debugCaptureImageOverride = () async => samplePhoto;
    PlanoraImagePicker.debugPickImageOverride = () async => samplePhoto;
    addTearDown(() {
      PlanoraImagePicker.debugCaptureImageOverride = null;
      PlanoraImagePicker.debugPickImageOverride = null;
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('ASK AI'));
    await tester.pumpAndSettle();

    // 1. Header Translate button is fully removed.
    expect(find.byKey(const ValueKey('ask-ai-photo-translate-btn')), findsNothing);
    expect(find.text('Translate'), findsNothing);

    // 2. + button -> unified sheet (Photo Library / Take Photo only, NO Cancel button)
    await tester.tap(find.byKey(const ValueKey('ask-ai-attach-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('planora-photo-source-library')), findsOneWidget);
    expect(find.byKey(const ValueKey('planora-photo-source-camera')), findsOneWidget);
    expect(find.byKey(const ValueKey('planora-photo-source-cancel')), findsNothing);
    expect(find.text('Cancel'), findsNothing);

    // Take Photo -> preview above message bar; input stays EMPTY (no auto-prefill!)
    await tester.tap(find.byKey(const ValueKey('planora-photo-source-camera')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ask-ai-attachment-preview')), findsOneWidget);
    final inputField = tester.widget<TextField>(
      find.byKey(const ValueKey('ask-ai-message-input')),
    );
    expect(inputField.controller?.text, isEmpty);
    // Image is NOT auto-sent
    expect(find.textContaining('Ramen with Seasoned Soft-Boiled Egg'), findsNothing);

    // User types own question and sends image + text together
    await tester.enterText(
      find.byKey(const ValueKey('ask-ai-message-input')),
      'Translate this menu into English.',
    );
    await tester.tap(find.byKey(const ValueKey('ask-ai-send-btn')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Ramen with Seasoned Soft-Boiled Egg'), findsOneWidget);

    // 3. Photo Library -> preview + X remove -> re-attach & send image-only
    await tester.tap(find.byKey(const ValueKey('ask-ai-attach-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('planora-photo-source-library')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ask-ai-attachment-preview')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('ask-ai-remove-attachment-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ask-ai-attachment-preview')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('ask-ai-attach-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('planora-photo-source-library')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ask-ai-send-btn')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Petronas Twin Towers'), findsWidgets);
    tester.takeException();
  });

  testWidgets(
      'Per-leg transport selector updates only the chosen stop leg to Drive in Firestore and blocks Viewer',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final tripRepo = FakeTripRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(tripRepo: tripRepo),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    final trips = await tripRepo.watchTrips(kTestUid).first;
    final trip = trips.first;
    final router = ProviderScope.containerOf(
      tester.element(find.byType(PlanoraApp)),
    ).read(planoraRouterProvider);

    router.go('/plan/${trip.id}');
    await tester.pumpAndSettle();

    // Switch to Day 1
    await tester.tap(find.text(trip.dayTabLabel(1)));
    await tester.pumpAndSettle();

    final stopsBefore = await tripRepo.watchStops(trip.id).first;
    final day1Stops = stopsBefore.where((s) => s.dayIndex == 1).toList();
    expect(day1Stops.length, greaterThanOrEqualTo(2));
    final firstStop = day1Stops.first;
    final secondStop = day1Stops[1];

    // Tap clickable transport pill on first stop -> scroll into view inside bottom sheet -> select Drive -> Confirm
    final transitBtn = find.byKey(ValueKey('stop-transit-btn-${firstStop.id}'));
    await tester.drag(find.byType(DraggableScrollableSheet), const Offset(0, -320));
    await tester.pumpAndSettle();
    await tester.ensureVisible(transitBtn);
    await tester.pumpAndSettle();
    await tester.tap(transitBtn);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('leg-transport-mode-sheet')), findsOneWidget);
    expect(find.byKey(const ValueKey('leg-mode-walk')), findsOneWidget);
    expect(find.byKey(const ValueKey('leg-mode-drive')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('leg-mode-drive')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('leg-mode-confirm-btn')));
    await tester.pumpAndSettle();

    final stopsAfter = await tripRepo.watchStops(trip.id).first;
    final updatedFirst = stopsAfter.firstWhere((s) => s.id == firstStop.id);
    final unchangedSecond = stopsAfter.firstWhere((s) => s.id == secondStop.id);
    expect(updatedFirst.transitToNext?.mode, 'drive');
    expect(unchangedSecond.transitToNext?.mode, secondStop.transitToNext?.mode);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Log Expense Receipt Scanner: Photo Library / Take Photo sheet -> immediate receipt preview -> AI auto-fill -> remove/re-attach -> receipt uploaded only on Save Expense',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final fakePng = Uint8List.fromList(const [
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
    PlanoraImagePicker.debugCaptureImageOverride = () async => PickedImageData(
          bytes: fakePng,
          mimeType: 'image/png',
          fileName: 'receipt.png',
        );
    PlanoraImagePicker.debugPickImageOverride =
        PlanoraImagePicker.debugCaptureImageOverride;
    addTearDown(() {
      PlanoraImagePicker.debugCaptureImageOverride = null;
      PlanoraImagePicker.debugPickImageOverride = null;
    });

    final trip = Trip(
      id: 'trip-receipt-test',
      title: 'Kuala Lumpur',
      destination: const TripDestination(
        city: 'Kuala Lumpur',
        country: 'Malaysia',
        lat: 3.139,
        lng: 101.6869,
      ),
      travelDateMode: TravelDateMode.specificDates,
      startDate: DateTime(2026, 12, 21),
      endDate: DateTime(2026, 12, 23),
      tripDuration: 3,
      createdBy: kTestUid,
      createdWithAI: true,
      memberIds: const [kTestUid, kTestPartnerUid],
      members: const {
        kTestUid: TripMember(
          uid: kTestUid,
          name: 'Maya Lin',
          initials: 'ML',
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
        budgetMinor: 150000,
      ),
      totalSpentMinor: 0,
      status: TripStatus.upcoming,
      stopCount: 5,
      updatedAt: DateTime(2026, 12, 20),
    );
    final expenseRepo = FakeExpenseRepository();

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(
          tripRepo: FakeTripRepository(initialTrips: [trip]),
          expenseRepo: expenseRepo,
        ),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('EXPENSE'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mobile-log-expense-btn')));
    await tester.pumpAndSettle();

    // Tap Receipt Scanner icon next to Add a note -> Photo Library / Take Photo sheet
    await tester.tap(find.byKey(const ValueKey('log-expense-scan-receipt-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('planora-photo-source-library')), findsOneWidget);
    expect(find.byKey(const ValueKey('planora-photo-source-camera')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('planora-photo-source-camera')));
    await tester.pumpAndSettle();

    // Receipt preview appears immediately on Log Expense; AI scan auto-fills the form
    expect(find.byKey(const ValueKey('log-expense-receipt-preview')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('log-expense-receipt-memory-img')),
      findsOneWidget,
    );
    expect(find.text('Receipt scanned · Review & tap Save'), findsOneWidget);

    // NEVER auto-saves the Expense
    final expensesBeforeSave =
        await expenseRepo.watchExpenses(trip.id, kTestUid).first;
    expect(expensesBeforeSave, isEmpty);

    // Merchant auto-filled into note; amount auto-filled; user can still edit
    final noteField = tester.widget<TextField>(
      find.byKey(const ValueKey('expense-note-input')),
    );
    expect(noteField.controller?.text, contains('Tiong Bahru Bakery'));
    expect(find.text('Save Expense'), findsOneWidget);

    // Remove receipt (X) keeps entered details intact
    await tester.tap(find.byKey(const ValueKey('log-expense-remove-receipt-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('log-expense-receipt-preview')), findsNothing);
    expect(noteField.controller?.text, contains('Tiong Bahru Bakery'));

    // Re-attach receipt and save: Receipt URL uploaded + stored only on Save Expense
    await tester.tap(find.byKey(const ValueKey('log-expense-scan-receipt-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('planora-photo-source-library')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('save-expense-btn')));
    await tester.pumpAndSettle();

    final saved = await expenseRepo.watchExpenses(trip.id, kTestUid).first;
    expect(saved.length, 1);
    expect(saved.first.receiptUrl, contains('planora/receipts/receipt.png'));
    tester.takeException();
  });

  testWidgets(
      'OverallSpendingScreen: Personal vs Group Budget (Per Person x groupSize), Group Spending disclaimer & strict personal privacy',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final klTrip = Trip(
      id: 'trip-kl-budget',
      title: 'Kuala Lumpur',
      destination: const TripDestination(city: 'Kuala Lumpur', country: 'Malaysia'),
      startDate: DateTime(2026, 12, 21),
      endDate: DateTime(2026, 12, 23),
      tripDuration: 3,
      groupSize: 2,
      budgetType: 'PER_PERSON',
      budgetCurrency: 'MYR',
      userBudgetMinor: 100000, // RM1,000 per person -> Personal RM1,000, Group RM2,000
      status: TripStatus.upcoming,
      createdBy: kTestUid,
      createdWithAI: true,
      memberIds: const [kTestUid, kTestPartnerUid],
      members: const {
        kTestUid: TripMember(
          uid: kTestUid,
          name: 'Zhao Xin',
          initials: 'ZX',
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
        budgetMinor: 100000,
      ),
      stopCount: 1,
      totalSpentMinor: 18000,
      updatedAt: DateTime(2026, 12, 20),
    );

    final expenseRepo = FakeExpenseRepository();
    await expenseRepo.addExpense(
      klTrip.id,
      ExpenseItem(
        id: 'eq-1',
        title: 'Shared Dinner',
        category: 'Food',
        amountMinor: 10000,
        currency: 'MYR',
        baseAmountMinor: 10000,
        settlementCurrency: 'MYR',
        fxRateUsed: 1.0,
        paidBy: kTestUid,
        splitMode: ExpenseSplitMode.equal,
        participants: const [kTestUid, kTestPartnerUid],
        shares: const {kTestUid: 5000, kTestPartnerUid: 5000},
        visibility: ExpenseVisibility.group,
        spentAt: DateTime(2026, 12, 21),
        createdBy: kTestUid,
      ),
    );
    await expenseRepo.addExpense(
      klTrip.id,
      ExpenseItem(
        id: 'man-1',
        title: 'Skybridge Tickets',
        category: 'Tickets',
        amountMinor: 8000,
        currency: 'MYR',
        baseAmountMinor: 8000,
        settlementCurrency: 'MYR',
        fxRateUsed: 1.0,
        paidBy: kTestPartnerUid,
        splitMode: ExpenseSplitMode.exact,
        participants: const [kTestUid, kTestPartnerUid],
        shares: const {kTestUid: 3000, kTestPartnerUid: 5000},
        visibility: ExpenseVisibility.group,
        spentAt: DateTime(2026, 12, 21),
        createdBy: kTestPartnerUid,
      ),
    );
    await expenseRepo.addExpense(
      klTrip.id,
      ExpenseItem(
        id: 'pers-owner',
        title: 'Owner Private Coffee',
        category: 'Food',
        amountMinor: 2000,
        currency: 'MYR',
        baseAmountMinor: 2000,
        settlementCurrency: 'MYR',
        fxRateUsed: 1.0,
        paidBy: kTestUid,
        splitMode: ExpenseSplitMode.personal,
        participants: const [kTestUid],
        shares: const {kTestUid: 2000},
        visibility: ExpenseVisibility.private,
        spentAt: DateTime(2026, 12, 21),
        createdBy: kTestUid,
      ),
    );
    await expenseRepo.addExpense(
      klTrip.id,
      ExpenseItem(
        id: 'pers-partner',
        title: 'Partner Secret Gift',
        category: 'Shopping',
        amountMinor: 1500,
        currency: 'MYR',
        baseAmountMinor: 1500,
        settlementCurrency: 'MYR',
        fxRateUsed: 1.0,
        paidBy: kTestPartnerUid,
        splitMode: ExpenseSplitMode.personal,
        participants: const [kTestPartnerUid],
        shares: const {kTestPartnerUid: 1500},
        visibility: ExpenseVisibility.private,
        spentAt: DateTime(2026, 12, 21),
        createdBy: kTestPartnerUid,
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(
          tripRepo: FakeTripRepository(initialTrips: [klTrip]),
          expenseRepo: expenseRepo,
        ),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('EXPENSE'));
    await tester.pumpAndSettle();

    // Partner's private personal expense MUST NOT be visible even to Trip Owner!
    expect(find.text('Partner Secret Gift'), findsNothing);
    expect(find.text('Owner Private Coffee'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('my-spending-card')));
    await tester.pumpAndSettle();

    // My Spending tab: My Budget RM1,000, Spent RM100 (Shared RM80 + Personal RM20), Remaining RM900, 10% used
    expect(find.text('My Spending'), findsOneWidget);
    expect(find.text('Shared Spending'), findsOneWidget);
    expect(find.text('MY TOTAL SPENDING'), findsOneWidget);
    expect(find.text('MY BUDGET'), findsOneWidget);
    expect(find.text('MY REMAINING BUDGET'), findsOneWidget);
    expect(find.text('SHARED EXPENSES'), findsOneWidget);
    expect(find.text('PERSONAL EXPENSES'), findsOneWidget);
    expect(find.text('DAILY BUDGET'), findsOneWidget);
    expect(find.text('RM 1,000.00'), findsOneWidget);
    expect(find.text('RM 100.00'), findsWidgets);
    expect(find.text('RM 900.00'), findsOneWidget);
    expect(find.text('RM 80.00'), findsWidgets);
    expect(find.text('RM 20.00'), findsWidgets);
    expect(find.text('10% used'), findsOneWidget);
    expect(find.byKey(const ValueKey('group-spending-shared-only-note')), findsNothing);

    // Switch to Shared Spending tab: Group Budget RM2,000, Spent RM180, Budget After Shared RM1,820, 9% used
    await tester.tap(find.byKey(const ValueKey('scope-group-recorded')));
    await tester.pumpAndSettle();
    expect(find.text('TOTAL SHARED SPENDING'), findsOneWidget);
    expect(find.text('GROUP BUDGET'), findsOneWidget);
    expect(find.text('BUDGET AFTER SHARED SPENDING'), findsOneWidget);
    expect(find.text('RM 2,000.00'), findsOneWidget);
    expect(find.text('RM 180.00'), findsWidgets);
    expect(find.text('RM 1,820.00'), findsOneWidget);
    expect(find.text('9% used'), findsOneWidget);
    expect(
      find.text('Includes shared expenses only. Personal expenses are private.'),
      findsOneWidget,
    );
    expect(find.text('Owner Private Coffee'), findsNothing);
    expect(find.text('Partner Secret Gift'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Edit Activity Bottom Sheet removes top-right Close (X) icon and keeps Drag Handle + full-width title + Save',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Singapore Culinary & Heritage Walk').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('itinerary-sheet-drag-handle')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('day-tab-1')));
    await tester.pumpAndSettle();

    // Open Edit Activity Bottom Sheet via the first stop's edit pencil button
    final editBtn = find.byIcon(LucideIcons.pencil).first;
    await tester.ensureVisible(editBtn);
    await tester.pumpAndSettle();
    await tester.tap(editBtn);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('edit-activity-title-input')), findsOneWidget);
    expect(find.byIcon(LucideIcons.x), findsNothing);
    expect(find.byTooltip('Close'), findsNothing);
    expect(find.text('Save'), findsOneWidget);
    expect(find.text('Clear time'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Edit Trip Budget Bottom Sheet: smart Per Person <-> Whole Group switching, zero Cancel/Spending clutter & Save persistence',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final trip = Trip(
      id: 'trip-budget-switch',
      title: 'Kuala Lumpur',
      destination: const TripDestination(city: 'Kuala Lumpur', country: 'Malaysia'),
      startDate: DateTime(2026, 12, 22),
      endDate: DateTime(2026, 12, 24),
      tripDuration: 3,
      groupSize: 2,
      budgetType: 'PER_PERSON',
      budgetCurrency: 'MYR',
      userBudgetMinor: 150000, // RM1,500 Per Person -> RM3,000 Group
      status: TripStatus.upcoming,
      createdBy: kTestUid,
      createdWithAI: true,
      memberIds: const [kTestUid],
      members: const {
        kTestUid: TripMember(
          uid: kTestUid,
          name: 'Zhao Xin',
          initials: 'ZX',
          role: 'owner',
        ),
      },
      ledgerConfig: const TripLedgerConfig(
        baseCurrency: 'MYR',
        settlementCurrency: 'MYR',
        budgetMinor: 150000,
      ),
      stopCount: 0,
      totalSpentMinor: 0,
      updatedAt: DateTime(2026, 12, 20),
    );
    final tripRepo = FakeTripRepository(initialTrips: [trip]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(tripRepo: tripRepo),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Kuala Lumpur').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('itinerary-sheet-drag-handle')));
    await tester.pumpAndSettle();

    final budgetCard = find.byKey(const ValueKey('overview-budget-card'));
    await tester.dragUntilVisible(
      budgetCard,
      find.byType(ListView).first,
      const Offset(0, -240),
    );
    await tester.pumpAndSettle();
    await tester.tap(budgetCard);
    await tester.pumpAndSettle();

    // Renders as Bottom Sheet (NOT AlertDialog), with Drag Handle, no Cancel, no Spending/Remaining clutter
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byKey(const ValueKey('edit-trip-budget-sheet')), findsOneWidget);
    expect(find.byKey(const ValueKey('edit-budget-drag-handle')), findsOneWidget);
    expect(find.text('Cancel'), findsNothing);
    expect(find.text('Shared Spending'), findsNothing);
    expect(find.text('Remaining Budget'), findsNothing);
    expect(find.text('2 travellers'), findsOneWidget);
    expect(find.text('Per Person'), findsOneWidget);
    expect(find.text('Whole Group'), findsOneWidget);

    // Opened from Trip Overview -> auto-selects Whole Group with RM 3,000 prefilled!
    final inputFinder = find.byKey(const ValueKey('edit-trip-budget-input'));
    expect(tester.widget<TextField>(inputFinder).controller?.text, '3000');
    expect(find.text('RM 1,500.00'), findsWidgets);
    expect(find.text('RM 3,000.00'), findsOneWidget);

    // Switch to Per Person -> input becomes 1500, Personal stays RM1,500, Group stays RM3,000
    await tester.tap(find.byKey(const ValueKey('budget-type-per-person')));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(inputFinder).controller?.text, '1500');
    expect(find.text('RM 1,500.00'), findsOneWidget);
    expect(find.text('RM 3,000.00'), findsOneWidget);

    // Switch back to Whole Group -> input returns to 3000 with zero drift
    await tester.tap(find.byKey(const ValueKey('budget-type-total-group')));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(inputFinder).controller?.text, '3000');

    // Manually edit Whole Group to 2000 -> Personal RM1,000, Group RM2,000
    await tester.enterText(inputFinder, '2000');
    await tester.pumpAndSettle();
    expect(find.text('RM 1,000.00'), findsWidgets);
    expect(find.text('RM 2,000.00'), findsOneWidget);

    // Save persists Whole Group RM2,000
    await tester.tap(find.byKey(const ValueKey('edit-trip-budget-save')));
    await tester.pumpAndSettle();

    final saved = await tripRepo.watchTrip(trip.id).first;
    expect(saved?.budgetType, 'TOTAL_GROUP');
    expect(saved?.userBudgetMinor, 200000);
    expect(saved?.ledgerConfig.budgetMinor, 200000);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Solo Trip hides Per Person/Whole Group, Shared Spending tab, Group filter & Equal/Manual split options',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final soloTrip = Trip(
      id: 'trip-solo-1',
      title: 'Kyoto Solo',
      destination: const TripDestination(city: 'Kyoto', country: 'Japan'),
      startDate: DateTime(2026, 12, 22),
      endDate: DateTime(2026, 12, 24),
      tripDuration: 3,
      groupSize: 1,
      budgetType: 'TOTAL_GROUP',
      budgetCurrency: 'MYR',
      userBudgetMinor: 120000,
      status: TripStatus.upcoming,
      createdBy: kTestUid,
      createdWithAI: true,
      memberIds: const [kTestUid],
      members: const {
        kTestUid: TripMember(
          uid: kTestUid,
          name: 'Zhao Xin',
          initials: 'ZX',
          role: 'owner',
        ),
      },
      ledgerConfig: const TripLedgerConfig(
        baseCurrency: 'MYR',
        settlementCurrency: 'MYR',
        budgetMinor: 120000,
      ),
      stopCount: 0,
      totalSpentMinor: 0,
      updatedAt: DateTime(2026, 12, 20),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(
          tripRepo: FakeTripRepository(initialTrips: [soloTrip]),
          expenseRepo: FakeExpenseRepository(),
        ),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    // 1. ExpenseScreen: toggle filters -> Group filter hidden; Log Expense -> Personal only (no Equal/Manual)
    await tester.tap(find.text('EXPENSE'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('toggle-expense-filters-btn')));
    await tester.pumpAndSettle();
    expect(find.text('Group'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('mobile-log-expense-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('solo-personal-badge')), findsOneWidget);
    expect(find.byKey(const ValueKey('open-participants-btn')), findsNothing);
    expect(find.text('Equal'), findsNothing);
    expect(find.text('Manual'), findsNothing);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    // 2. Overall Spending: Shared Spending tab hidden; Edit Trip Budget hides Per Person / Whole Group
    await tester.tap(find.byKey(const ValueKey('my-spending-card')));
    await tester.pumpAndSettle();
    expect(find.text('Shared Spending'), findsNothing);
    expect(find.byKey(const ValueKey('scope-group-recorded')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('overall-edit-budget-tile')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('edit-trip-budget-sheet')), findsOneWidget);
    expect(find.text('Per Person'), findsNothing);
    expect(find.text('Whole Group'), findsNothing);
    expect(find.text('Trip Budget'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'ExpenseScreen shows friendly error + Retry (never raw Firebase code or RM 0.00) on permission-denied failure',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    var failOnce = true;
    final tripRepo = FakeTripRepository();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...createPlanoraTestOverrides(tripRepo: tripRepo),
          tripExpensesProvider.overrideWith((ref, tripId) {
            if (failOnce) {
              return Stream<List<ExpenseItem>>.error(
                Exception('[cloud_firestore/permission-denied] Missing or insufficient permissions.'),
              );
            }
            return Stream.value(const <ExpenseItem>[]);
          }),
        ],
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('EXPENSE'));
    await tester.pumpAndSettle();

    // Must NOT display raw Firebase error or misleading SGD 0.00
    expect(find.textContaining('cloud_firestore/permission-denied'), findsNothing);
    expect(find.text('Unavailable'), findsOneWidget);
    expect(find.byKey(const ValueKey('expense-load-error-card')), findsOneWidget);
    expect(find.byKey(const ValueKey('expense-load-retry-btn')), findsOneWidget);

    // Retry succeeds cleanly
    failOnce = false;
    await tester.tap(find.byKey(const ValueKey('expense-load-retry-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('expense-load-error-card')), findsNothing);
    expect(find.text('Log your first expense'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Travel Preferences wizard renders all 13 custom travel_pre image assets & Animated Bottom Navigation Bar handles rapid taps smoothly',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    // 1. Verify Animated Bottom Navigation Bar sliding indicator & rapid tab switching across all 4 tabs
    expect(find.byKey(const ValueKey('bottom-nav-sliding-indicator')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('bottom-nav-tab-EXPENSE')));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byKey(const ValueKey('bottom-nav-tab-ASK AI')));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byKey(const ValueKey('bottom-nav-tab-PROFILE')));
    await tester.pumpAndSettle();

    // Verify sliding indicator positioned at index 3 (PROFILE)
    final indicator = tester.widget<AnimatedPositioned>(
      find.byKey(const ValueKey('bottom-nav-sliding-indicator')),
    );
    expect(indicator.left, greaterThan(200));

    // 2. Open Travel Preferences Wizard & verify all 13 custom travel_pre PNG assets load
    await tester.tap(find.byKey(const ValueKey('profile-travel-taste-card')));
    await tester.pumpAndSettle();

    void expectAssetInOption(String optionLabel, String expectedAsset) {
      final optionFinder = find.byKey(ValueKey('taste-opt-$optionLabel'));
      expect(optionFinder, findsOneWidget);
      final imgFinder = find.descendant(
        of: optionFinder,
        matching: find.byType(Image),
      );
      expect(imgFinder, findsOneWidget);
      final img = tester.widget<Image>(imgFinder);
      expect((img.image as AssetImage).assetName, expectedAsset);
    }

    // Step 1: Solo & Partner / Couple
    expectAssetInOption('Solo', 'assets/travel_pre/solo.png');
    expectAssetInOption('Partner / Couple', 'assets/travel_pre/partner_couple.png');

    // Step 2: Cafes & Slow Living
    await tester.tap(find.byKey(const ValueKey('taste-next-btn')));
    await tester.pumpAndSettle();
    expectAssetInOption(
      'Cafes & Slow Living',
      'assets/travel_pre/cafes_slow_living.png',
    );

    // Step 3: Off-Peak Sunrise Spots
    await tester.tap(find.byKey(const ValueKey('taste-next-btn')));
    await tester.pumpAndSettle();
    expectAssetInOption(
      'Off-Peak Sunrise Spots',
      'assets/travel_pre/off_peak_sunrise.png',
    );

    // Step 4: Early 6 AM Starts, Long Queue Traps, Heavy Walking (>15k steps)
    await tester.tap(find.byKey(const ValueKey('taste-next-btn')));
    await tester.pumpAndSettle();
    expectAssetInOption('Early 6 AM Starts', 'assets/travel_pre/early_starts.png');
    expectAssetInOption('Long Queue Traps', 'assets/travel_pre/long_queue.png');
    expectAssetInOption(
      'Heavy Walking (>15k steps)',
      'assets/travel_pre/heavy_walking.png',
    );

    // Step 5: All 6 Special Needs custom icons
    await tester.tap(find.byKey(const ValueKey('taste-next-btn')));
    await tester.pumpAndSettle();
    expectAssetInOption('Halal-Friendly', 'assets/travel_pre/halal_friendly.png');
    expectAssetInOption(
      'Vegetarian / Vegan',
      'assets/travel_pre/vegetarian_vegan.png',
    );
    expectAssetInOption(
      'No Pork / No Lard',
      'assets/travel_pre/no_pork_no_lard.png',
    );
    expectAssetInOption(
      'Wheelchair Accessible',
      'assets/travel_pre/wheelchair_accessible.png',
    );
    expectAssetInOption(
      'Stroller Friendly',
      'assets/travel_pre/troller_friendly.png',
    );
    expectAssetInOption(
      'Nut / Shellfish Allergy',
      'assets/travel_pre/nut_shellfish_allergy.png',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Mobile (390px) responsive layout: Upcoming Hero Card, Expense Record Tile (no category under amount) & Daily Budget full text',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final klTrip = Trip(
      id: 'trip-kl-mobile',
      title: 'Kuala Lumpur',
      destination: const TripDestination(city: 'Kuala Lumpur', country: 'Malaysia'),
      startDate: DateTime(2026, 12, 22),
      endDate: DateTime(2026, 12, 24),
      tripDuration: 3,
      groupSize: 2,
      budgetType: 'PER_PERSON',
      budgetCurrency: 'MYR',
      userBudgetMinor: 150000, // RM1,500 -> RM500.00 / day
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
          name: 'Leo',
          initials: 'LK',
          role: 'editor',
        ),
      },
      ledgerConfig: const TripLedgerConfig(
        baseCurrency: 'MYR',
        settlementCurrency: 'MYR',
        budgetMinor: 150000,
      ),
      stopCount: 15,
      totalSpentMinor: 6429,
      updatedAt: DateTime(2026, 12, 20),
    );
    final expenseRepo = FakeExpenseRepository();
    await expenseRepo.addExpense(
      klTrip.id,
      ExpenseItem(
        id: 'exp-mobile-1',
        title: 'Food',
        category: 'Food',
        amountMinor: 2000,
        currency: 'SGD',
        baseAmountMinor: 6429,
        settlementCurrency: 'MYR',
        fxRateUsed: 3.2145,
        paidBy: kTestUid,
        splitMode: ExpenseSplitMode.equal,
        participants: const [kTestUid, kTestPartnerUid],
        shares: const {kTestUid: 1000, kTestPartnerUid: 1000},
        visibility: ExpenseVisibility.group,
        spentAt: DateTime(2026, 12, 22, 3, 0),
        createdBy: kTestUid,
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(
          tripRepo: FakeTripRepository(initialTrips: [klTrip]),
          expenseRepo: expenseRepo,
        ),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    // 1. Plan Upcoming Hero Card shows FULL date range + "3 Days, 2 Nights" cleanly on 390px
    expect(find.byKey(const ValueKey('hero-trip-meta-line-1')), findsOneWidget);
    expect(find.text('15 places · Dec 22 - Dec 24, 2026'), findsOneWidget);
    expect(find.byKey(const ValueKey('hero-trip-meta-line-2')), findsOneWidget);
    expect(find.text('3 Days, 2 Nights'), findsOneWidget);

    // 2. Expense Record Tile on 390px: full payer + split + timestamp, BOTH currencies, single FOOD tag
    await tester.tap(find.byKey(const ValueKey('bottom-nav-tab-EXPENSE')));
    await tester.pumpAndSettle();
    expect(find.text('Paid by TZX · Equal (2)'), findsOneWidget);
    expect(find.text('Dec 22 · 03:00'), findsOneWidget);
    expect(find.text('MYR 64.29'), findsOneWidget);
    expect(find.text('SGD 20.00'), findsOneWidget);
    expect(find.text('FOOD'), findsOneWidget);

    // 3. Overall Spending Daily Budget Card on 390px: full "RM 500.00 / day" without truncation
    await tester.tap(find.byKey(const ValueKey('my-spending-card')));
    await tester.pumpAndSettle();
    final origDaily = find.byKey(const ValueKey('daily-budget-original-tile'));
    expect(origDaily, findsOneWidget);
    final origText = tester.widget<Text>(
      find.descendant(of: origDaily, matching: find.text('RM 500.00 / day')),
    );
    expect(origText.overflow, TextOverflow.visible);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Edit Budget entry-mode auto-selection (My Spending -> Per Person, Shared Spending -> Whole Group) & Owner proportional redistribution',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final trip = Trip(
      id: 'trip-redist',
      title: 'Penang',
      destination: const TripDestination(city: 'Penang', country: 'Malaysia'),
      startDate: DateTime(2026, 12, 22),
      endDate: DateTime(2026, 12, 24),
      tripDuration: 3,
      groupSize: 2,
      budgetType: 'TOTAL_GROUP',
      budgetCurrency: 'MYR',
      userBudgetMinor: 300000,
      status: TripStatus.upcoming,
      createdBy: kTestUid,
      createdWithAI: true,
      memberIds: const [kTestUid, kTestPartnerUid],
      members: const {
        kTestUid: TripMember(
          uid: kTestUid,
          name: 'Zhao Xin',
          initials: 'ZX',
          role: 'owner',
        ),
        kTestPartnerUid: TripMember(
          uid: kTestPartnerUid,
          name: 'Member A',
          initials: 'MA',
          role: 'editor',
        ),
      },
      ledgerConfig: const TripLedgerConfig(
        baseCurrency: 'MYR',
        settlementCurrency: 'MYR',
        budgetMinor: 300000,
        memberBudgetsMinor: {
          kTestUid: 100000, // RM1,000
          kTestPartnerUid: 200000, // RM2,000
        },
      ),
      stopCount: 0,
      totalSpentMinor: 0,
      updatedAt: DateTime(2026, 12, 20),
    );
    final tripRepo = FakeTripRepository(initialTrips: [trip]);
    final expenseRepo = FakeExpenseRepository();
    await expenseRepo.addExpense(
      trip.id,
      ExpenseItem(
        id: 'e-shared',
        title: 'Lunch',
        category: 'Food',
        amountMinor: 10000,
        currency: 'MYR',
        baseAmountMinor: 10000,
        settlementCurrency: 'MYR',
        fxRateUsed: 1.0,
        paidBy: kTestUid,
        splitMode: ExpenseSplitMode.equal,
        participants: const [kTestUid, kTestPartnerUid],
        shares: const {kTestUid: 5000, kTestPartnerUid: 5000},
        visibility: ExpenseVisibility.group,
        spentAt: DateTime(2026, 12, 22),
        createdBy: kTestUid,
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(
          tripRepo: tripRepo,
          expenseRepo: expenseRepo,
        ),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Expense').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('my-spending-card')));
    await tester.pumpAndSettle();

    // 1. Entry from My Spending -> auto-selects Per Person with Owner's RM 1,000
    await tester.tap(find.byKey(const ValueKey('overall-edit-budget-tile')));
    await tester.pumpAndSettle();
    final input = find.byKey(const ValueKey('edit-trip-budget-input'));
    expect(tester.widget<TextField>(input).controller?.text, '1000');
    Navigator.of(tester.element(find.byKey(const ValueKey('edit-trip-budget-sheet')))).pop();
    await tester.pumpAndSettle();

    // 2. Entry from Shared Spending -> auto-selects Whole Group with RM 3,000
    await tester.tap(find.byKey(const ValueKey('scope-group-recorded')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('overall-edit-budget-tile')));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(input).controller?.text, '3000');

    // 3. Owner changes Whole Group to 4500 -> live proportional preview (1000->1500, 2000->3000)
    await tester.enterText(input, '4500');
    await tester.pumpAndSettle();
    expect(
      find.text('RM 1,000.00 → RM 1,500.00'),
      findsOneWidget,
    );
    expect(
      find.text('RM 2,000.00 → RM 3,000.00'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('edit-trip-budget-save')));
    await tester.pumpAndSettle();

    final saved = await tripRepo.watchTrip(trip.id).first;
    expect(saved?.ledgerConfig.memberBudgetsMinor[kTestUid], 150000);
    expect(saved?.ledgerConfig.memberBudgetsMinor[kTestPartnerUid], 300000);
    expect(saved?.resolveBudgetBreakdown(currentUid: kTestUid).groupBudgetMinor, 450000);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Ask AI BUDGET_TYPE_SELECTOR renders ONLY ONE Per Person + Whole Group button set (zero duplicate suggestion chips)',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final aiConvRepo = FakeAiConversationRepository(
      initial: {
        kTestUid: [
          AiConversation(
            id: 'conv-dedup',
            userId: kTestUid,
            title: 'Kuala Lumpur Budget',
            updatedAt: DateTime(2026, 12, 20, 10, 0),
            planningState: const TravelPlanningState(
              destination: 'Kuala Lumpur, Malaysia',
              countryCode: 'MY',
              travelDateMode: 'FLEXIBLE_DURATION',
              tripDuration: 3,
              groupSize: 2,
              budgetAmount: 3000,
              budgetCurrency: 'MYR',
              currentQuestion: 'budgetType',
            ),
            messages: [
              AiChatMessage(
                id: 'msg-budget-type',
                role: 'assistant',
                text: 'Is your budget of MYR 3,000 per person or for the whole group (2 travellers)?',
                createdAt: DateTime(2026, 12, 20, 10, 0),
                uiAction: 'BUDGET_TYPE_SELECTOR',
                // Deliberately pass duplicate legacy suggestions to verify frontend deduplication!
                suggestions: const ['Per Person', 'Total Group', 'Whole Group', 'Total Group Budget'],
              ),
            ],
          ),
        ],
      },
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(aiConvRepo: aiConvRepo),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('bottom-nav-tab-ASK AI')));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(LucideIcons.history));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kuala Lumpur Budget').first);
    await tester.pumpAndSettle();

    // Exactly ONE "Per Person" and ONE "Whole Group" — ZERO duplicates, ZERO "Total Group" / "Total Group Budget"!
    expect(find.byKey(const ValueKey('ask-ai-budget-per-person-btn')), findsOneWidget);
    expect(find.byKey(const ValueKey('ask-ai-budget-whole-group-btn')), findsOneWidget);
    expect(find.text('Per Person'), findsOneWidget);
    expect(find.text('Whole Group'), findsOneWidget);
    expect(find.text('Total Group'), findsNothing);
    expect(find.text('Total Group Budget'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Place-Based Pricing flow: Ask AI removes whole-trip estimate & shows per-stop prices/sources, Save to Plans syncs to Trip Planning & Expense Planned Costs without deducting Actual Spending',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final ussPricing = PlacePricing(
      type: 'FROM',
      minAmount: 76,
      currency: 'SGD',
      unit: 'adult',
      description: 'From SGD 76 / adult · Prices vary by date',
      childPriceText: 'Child: From SGD 59',
      sourceName: 'Resorts World Sentosa',
      sourceUrl:
          'https://www.rwsentosa.com/en/attractions/universal-studios-singapore',
      sourceType: 'OFFICIAL',
      checkedAt: '2026-12-20T07:00:00Z',
      dateDependent: true,
      verificationStatus: 'DATE_DEPENDENT_ESTIMATE',
      evidenceText: 'One-Day Ticket Adult: From SGD 76.',
    );

    final templePricing = PlacePricing(
      type: 'FREE',
      minAmount: 0,
      maxAmount: 0,
      currency: 'SGD',
      unit: 'entry',
      description: 'Free admission',
      sourceName: 'Buddha Tooth Relic Temple',
      sourceUrl: 'https://www.btrts.org.sg/visitor-information',
      sourceType: 'OFFICIAL',
      checkedAt: '2026-12-20T07:00:00Z',
      dateDependent: false,
      verificationStatus: 'VERIFIED',
      evidenceText: 'Admission is free for all visitors.',
    );

    final tempUnavailablePricing = PlacePricing(
      type: 'UNKNOWN',
      description: 'Price temporarily unavailable',
      checkedAt: '2026-12-20T07:00:00Z',
      verificationStatus: 'TEMPORARILY_UNAVAILABLE',
    );

    final tripRepo = FakeTripRepository(initialTrips: const []);
    final expenseRepo = FakeExpenseRepository();
    final aiConvRepo = FakeAiConversationRepository(
      initial: {
        kTestUid: [
          AiConversation(
            id: 'conv-sg-pricing',
            userId: kTestUid,
            title: 'Singapore Live Prices',
            updatedAt: DateTime(2026, 12, 20, 12, 0),
            planningState: const TravelPlanningState(
              destination: 'Singapore, Singapore',
              countryCode: 'SG',
              travelDateMode: 'SPECIFIC_DATES',
              startDate: '2026-12-25',
              endDate: '2026-12-26',
              tripDuration: 2,
              groupSize: 2,
              budgetAmount: 800,
              budgetCurrency: 'SGD',
              budgetType: 'PER_PERSON',
              destinationCurrency: 'SGD',
              travelInterests: ['Culture', 'Adventure'],
            ),
            messages: [
              AiChatMessage(
                id: 'msg-sg-plan',
                role: 'assistant',
                text: 'Here is your Singapore plan with verified live place prices.',
                createdAt: DateTime(2026, 12, 20, 12, 0),
                routeCard: AiRouteCard(
                  title: 'Singapore',
                  city: 'Singapore',
                  country: 'Singapore',
                  countryCode: 'SG',
                  travelDateMode: TravelDateMode.specificDates,
                  startDate: '2026-12-25',
                  endDate: '2026-12-26',
                  tripDuration: 2,
                  days: 2,
                  currency: 'SGD',
                  totalEstimatedBudgetMinor: 15200,
                  budgetSummary: const AiBudgetSummary(
                    userBudgetAmount: 800,
                    userBudgetCurrency: 'SGD',
                    budgetType: 'PER_PERSON',
                    groupSize: 2,
                    budgetInUSD: 1185,
                    destinationCurrency: 'SGD',
                    estimatedTotalUsd: 112,
                    estimatedTotalDestinationMinor: 15200,
                    estimatedTotalUserCurrencyMinor: 15200,
                    remainingUserCurrencyMinor: 64800,
                    exchangeRateProvider: 'frankfurter',
                    exchangeRateFetchedAt: '2026-12-20T07:00:00Z',
                    usdToDestinationRate: 1.35,
                    baseToUsdRate: 0.74,
                  ),
                  highlights: const ['Culture', 'Adventure'],
                  stops: [
                    AiStopDraft(
                      dayIndex: 1,
                      title: 'Universal Studios Singapore',
                      category: 'Adventure',
                      startTime: '10:00',
                      endTime: '16:00',
                      note: 'Sentosa Island theme park.',
                      address: '8 Sentosa Gateway, Singapore',
                      lat: 1.254,
                      lng: 103.8238,
                      estimatedCostMinor: 7600,
                      pricing: ussPricing,
                    ),
                    AiStopDraft(
                      dayIndex: 1,
                      title: 'Buddha Tooth Relic Temple',
                      category: 'Culture',
                      startTime: '16:30',
                      endTime: '18:00',
                      note: 'Chinatown heritage temple.',
                      address: '288 South Bridge Rd, Singapore',
                      lat: 1.2815,
                      lng: 103.8442,
                      estimatedCostMinor: 0,
                      pricing: templePricing,
                    ),
                    AiStopDraft(
                      dayIndex: 2,
                      title: 'Local Hawker Stall',
                      category: 'Food',
                      startTime: '12:00',
                      endTime: '13:00',
                      note: 'Lunch stop.',
                      address: 'Maxwell Rd, Singapore',
                      lat: 1.2804,
                      lng: 103.8448,
                      estimatedCostMinor: 0,
                      pricing: tempUnavailablePricing,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      },
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(
          tripRepo: tripRepo,
          expenseRepo: expenseRepo,
          aiConvRepo: aiConvRepo,
        ),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    // 1. Open Ask AI conversation
    await tester.tap(find.byKey(const ValueKey('bottom-nav-tab-ASK AI')));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(LucideIcons.history));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Singapore Live Prices').first);
    await tester.pumpAndSettle();

    // Whole-trip EST. badge & Budget Estimate Summary Card MUST be removed!
    expect(find.textContaining('EST. SGD'), findsNothing);
    expect(find.textContaining('BUDGET ESTIMATE'), findsNothing);
    expect(find.text('ESTIMATE ONLY'), findsNothing);

    // Per-stop real pricing, child price, FREE label, temporary unavailability, and source links render!
    expect(find.text('From SGD 76 / adult · Prices vary by date'), findsOneWidget);
    expect(find.text('Child: From SGD 59'), findsOneWidget);
    expect(find.text('View tickets'), findsOneWidget);
    expect(find.text('FREE'), findsOneWidget);
    expect(find.text('Source'), findsOneWidget);
    expect(find.text('Price temporarily unavailable'), findsOneWidget);

    // 2. Tap Save to Plans -> persists full pricing data to TripStop!
    final saveBtn = find.byKey(const ValueKey('ai-route-apply-btn'));
    await tester.scrollUntilVisible(
      saveBtn,
      250,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.ensureVisible(saveBtn);
    await tester.pumpAndSettle();
    await tester.tap(saveBtn);
    await tester.pumpAndSettle();

    final savedTrips = await tripRepo.watchTrips(kTestUid).first;
    expect(savedTrips.length, 1);
    final savedStops = await tripRepo.watchStops(savedTrips.first.id).first;
    expect(savedStops.length, 3);
    expect(savedStops.first.pricing?.minAmount, 76);
    expect(
      savedStops.first.pricing?.sourceUrl,
      'https://www.rwsentosa.com/en/attractions/universal-studios-singapore',
    );
    expect(savedStops[1].pricing?.type, 'FREE');

    // 3. Trip Planning Day 1 shows stop Pricing Row + Log Expense prefilled with place/category/currency!
    await tester.tap(find.byKey(const ValueKey('itinerary-sheet-drag-handle')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('day-tab-1')));
    await tester.pumpAndSettle();

    expect(find.text('From SGD 76 / adult · Prices vary by date'), findsOneWidget);
    expect(find.text('FREE'), findsOneWidget);
    expect(find.text('Log Expense'), findsWidgets);

    final logBtn = find.text('Log Expense').first;
    await tester.ensureVisible(logBtn);
    await tester.pumpAndSettle();
    await tester.tap(logBtn);
    await tester.pumpAndSettle();

    // Log Expense Modal prefills place name, keeps amount at 0 for user input (never auto-deducts!)
    final noteCtrl = tester
        .widget<TextField>(find.byKey(const ValueKey('expense-note-input')))
        .controller;
    expect(noteCtrl?.text, 'Universal Studios Singapore');
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    // 4. Expense Module shows Transactions (default) & Planned Costs (3) tabs synced from Trip Planning,
    // while Actual Spending stays S$0.00!
    await tester.tap(find.byKey(const ValueKey('trip-detail-back-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('bottom-nav-tab-EXPENSE')));
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('my-spending-currency-symbol')))
          .data,
      'S\$',
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('my-spending-amount-number')),
        matching: find.text('0.00'),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('expense-tab-transactions')), findsOneWidget);
    expect(find.byKey(const ValueKey('expense-tab-planned-costs')), findsOneWidget);
    expect(find.text('Planned Costs (3)'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('expense-tab-planned-costs')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('expense-planned-costs-pane')), findsOneWidget);
    // Day 1 accordion starts collapsed by default
    expect(find.byKey(const ValueKey('planned-day-header-1')), findsOneWidget);
    expect(find.text('From SGD 76 / adult · Prices vary by date'), findsNothing);
    // Tap Day 1 header -> smoothly expands all Day 1 stops
    await tester.tap(find.byKey(const ValueKey('planned-day-header-1')));
    await tester.pumpAndSettle();
    expect(find.text('From SGD 76 / adult · Prices vary by date'), findsOneWidget);
    expect(find.text('FREE'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Expense Module Upgrade: Budget Card, Transactions/Planned Costs tabs, Smart Log Expense, Multi-Expense Place Link, Stop Deletion History Preservation, Reference vs Actual & Zero DeepSeek Calls',
      (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final trip = Trip(
      id: 'trip-upgrade-sg',
      title: 'Singapore Smart Expense Trip',
      destination: const TripDestination(
        city: 'Singapore',
        country: 'Singapore',
        lat: 1.3521,
        lng: 103.8198,
      ),
      travelDateMode: TravelDateMode.specificDates,
      startDate: DateTime(2026, 12, 22),
      endDate: DateTime(2026, 12, 24),
      tripDuration: 3,
      groupSize: 2,
      budgetType: 'PER_PERSON',
      budgetCurrency: 'SGD',
      userBudgetMinor: 100000, // S$1,000 per person
      status: TripStatus.upcoming,
      createdBy: kTestUid,
      createdWithAI: true,
      memberIds: const [kTestUid, kTestPartnerUid],
      members: const {
        kTestUid: TripMember(
          uid: kTestUid,
          name: 'Maya Lin',
          initials: 'ML',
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
        baseCurrency: 'SGD',
        settlementCurrency: 'SGD',
        budgetMinor: 100000,
      ),
      stopCount: 5,
      totalSpentMinor: 0,
      updatedAt: DateTime(2026, 12, 20),
    );

    final tripRepo = FakeTripRepository(initialTrips: [trip]);
    await tripRepo.batchAddStops(trip.id, [
      TripStop(
        id: 's-fixed',
        dayIndex: 1,
        orderRank: 1000,
        title: 'National Museum of Singapore',
        category: 'Culture',
        startTime: '10:00',
        endTime: '12:00',
        note: 'History gallery',
        pricing: PlacePricing(
          type: 'FIXED',
          minAmount: 20,
          currency: 'SGD',
          unit: 'adult',
          description: 'SGD 20 / adult',
          sourceName: 'National Museum',
          sourceUrl: 'https://www.nhb.gov.sg/nationalmuseum',
          checkedAt: '2026-12-20T00:00:00Z',
          verificationStatus: 'VERIFIED',
        ),
        updatedBy: kTestUid,
      ),
      TripStop(
        id: 's-free',
        dayIndex: 1,
        orderRank: 2000,
        title: 'Buddha Tooth Relic Temple',
        category: 'Culture',
        startTime: '13:00',
        endTime: '14:30',
        note: 'Free entry temple',
        pricing: PlacePricing(
          type: 'FREE',
          description: 'Free admission',
          sourceName: 'Visit Singapore',
          sourceUrl: 'https://www.visitsingapore.com/see-do-singapore/culture-heritage',
          checkedAt: '2026-12-20T00:00:00Z',
          verificationStatus: 'VERIFIED',
        ),
        updatedBy: kTestUid,
      ),
      TripStop(
        id: 's-optional',
        dayIndex: 1,
        orderRank: 3000,
        title: 'Orchard Road Walk',
        category: 'Shopping',
        startTime: '15:00',
        endTime: '17:00',
        note: 'Window shopping',
        pricing: PlacePricing(
          type: 'OPTIONAL',
          description: 'Optional spending',
          checkedAt: '2026-12-20T00:00:00Z',
          verificationStatus: 'VERIFIED',
        ),
        updatedBy: kTestUid,
      ),
      TripStop(
        id: 's-range',
        dayIndex: 2,
        orderRank: 1000,
        title: 'Tian Tian Chicken Rice',
        category: 'Food',
        startTime: '12:00',
        endTime: '13:00',
        note: 'Maxwell Food Centre',
        pricing: PlacePricing(
          type: 'RANGE',
          minAmount: 5,
          maxAmount: 10,
          currency: 'SGD',
          unit: 'person',
          description: 'SGD 5–10 / person',
          checkedAt: '2026-12-20T00:00:00Z',
          verificationStatus: 'VERIFIED',
        ),
        updatedBy: kTestUid,
      ),
      TripStop(
        id: 's-unknown',
        dayIndex: 2,
        orderRank: 2000,
        title: 'Local Hidden Alley',
        category: 'Landmark',
        startTime: '16:00',
        endTime: '17:00',
        note: 'Walkaround',
        pricing: PlacePricing(
          type: 'UNKNOWN',
          description: 'Price unavailable',
          checkedAt: '2026-12-20T00:00:00Z',
          verificationStatus: 'UNAVAILABLE',
        ),
        updatedBy: kTestUid,
      ),
    ]);

    final expenseRepo = FakeExpenseRepository();
    final askAiRepo = FakeAskAiRepository();

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(
          tripRepo: tripRepo,
          expenseRepo: expenseRepo,
          askAiRepo: askAiRepo,
        ),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    // 1. Navigate to Expense -> verify upgraded My Spending Card (Budget + Remaining + Progress)
    // and default Transactions tab with filters visible.
    await tester.tap(find.byKey(const ValueKey('bottom-nav-tab-EXPENSE')));
    await tester.pumpAndSettle();

    expect(find.text('My Spending'), findsOneWidget);
    expect(find.text('My Budget'), findsOneWidget);
    expect(find.text('Remaining Budget'), findsOneWidget);
    expect(find.byKey(const ValueKey('my-spending-budget-progress')), findsOneWidget);
    expect(find.text('View overall spending'), findsOneWidget);
    expect(find.byKey(const ValueKey('toggle-expense-filters-btn')), findsOneWidget);

    // 2. Switch to Planned Costs tab -> hides transaction filters & shows Expandable Day Sections
    // collapsed by default (only Day Headers with Day number, full date, activity count & chevron).
    await tester.tap(find.byKey(const ValueKey('expense-tab-planned-costs')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('toggle-expense-filters-btn')), findsNothing);
    expect(find.byKey(const ValueKey('expense-planned-costs-pane')), findsOneWidget);
    expect(find.byKey(const ValueKey('planned-day-header-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('planned-day-header-2')), findsOneWidget);
    expect(find.text('Day 1'), findsOneWidget);
    expect(find.text('22 December 2026'), findsOneWidget);
    expect(find.text('3 activities'), findsOneWidget);
    expect(find.text('Day 2'), findsOneWidget);
    expect(find.text('23 December 2026'), findsOneWidget);
    expect(find.text('2 activities'), findsOneWidget);
    // Collapsed by default: zero activity cards visible initially
    expect(find.text('SGD 20 / adult'), findsNothing);
    expect(find.text('SGD 5–10 / person'), findsNothing);

    // Expand Day 1 AND Day 2 simultaneously (independent accordion state)
    await tester.tap(find.byKey(const ValueKey('planned-day-header-1')));
    await tester.pumpAndSettle();
    expect(find.text('SGD 20 / adult'), findsOneWidget);
    expect(find.text('FREE'), findsOneWidget);
    expect(find.text('Optional spending'), findsOneWidget);
    expect(find.text('SGD 5–10 / person'), findsNothing); // Day 2 still collapsed

    await tester.ensureVisible(find.byKey(const ValueKey('planned-day-header-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('planned-day-header-2')));
    await tester.pumpAndSettle();
    // Both Day 1 and Day 2 are open at the same time!
    expect(find.text('SGD 20 / adult'), findsOneWidget);
    expect(find.text('SGD 5–10 / person'), findsOneWidget);
    expect(find.text('Price unavailable'), findsOneWidget);

    // Collapse Day 2 again while keeping Day 1 open
    await tester.ensureVisible(find.byKey(const ValueKey('planned-day-header-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('planned-day-header-2')));
    await tester.pumpAndSettle();
    expect(find.text('SGD 5–10 / person'), findsNothing);
    expect(find.text('SGD 20 / adult'), findsOneWidget);

    // Zero DeepSeek API calls triggered by opening Expense, switching tabs, or expanding/collapsing days!
    expect(askAiRepo.researchPricingCalls, 0);

    // 3. Smart Log Expense from National Museum -> prefills Name, Category, Reference banner, Amount = 0
    final stopsSaved = await tripRepo.watchStops(trip.id).first;
    final museumStop = stopsSaved.firstWhere((s) => s.title == 'National Museum of Singapore');
    final museumLogBtn = find.descendant(
      of: find.byKey(ValueKey('planned-cost-card-${museumStop.id}')),
      matching: find.text('Log Expense'),
    );
    await tester.ensureVisible(museumLogBtn);
    await tester.pumpAndSettle();
    await tester.tap(museumLogBtn);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('log-expense-reference-banner')), findsOneWidget);
    expect(find.textContaining('Reference: SGD 20 / adult'), findsOneWidget);
    final titleCtrl = tester
        .widget<TextField>(find.byKey(const ValueKey('expense-note-input')))
        .controller;
    expect(titleCtrl?.text, 'National Museum of Singapore');

    // Pre-Trip toggle & category are completely removed; enter actual amount 30
    // (Equal split of 2 -> My Share S$15 vs S$20 ref!)
    expect(find.byKey(const ValueKey('log-expense-pretrip-toggle')), findsNothing);
    expect(find.byKey(const ValueKey('expense-cat-Pre-Trip')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('keypad-3')));
    await tester.tap(find.byKey(const ValueKey('keypad-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('save-expense-btn')));
    await tester.pumpAndSettle();

    // Planned Costs now shows green "Expense logged · View" on National Museum!
    expect(find.text('Expense logged · View'), findsOneWidget);

    // Log a second expense (Food) at the same National Museum stop -> multi-expense per place!
    await tester.tap(museumLogBtn);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('expense-cat-Food')));
    await tester.tap(find.byKey(const ValueKey('keypad-1')));
    await tester.tap(find.byKey(const ValueKey('keypad-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('save-expense-btn')));
    await tester.pumpAndSettle();

    expect(find.text('View expenses (2)'), findsOneWidget);

    // Tap View expenses (2) -> opens Linked Place Expenses sheet showing both expenses!
    final viewExpBtn = find.text('View expenses (2)');
    await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, 250));
    await tester.pumpAndSettle();
    await tester.ensureVisible(viewExpBtn);
    await tester.pumpAndSettle();
    await tester.tap(viewExpBtn);
    await tester.pumpAndSettle();
    expect(
      find.byKey(ValueKey('linked-place-expenses-sheet-${museumStop.id}')),
      findsOneWidget,
    );
    expect(find.text('2 expenses logged'), findsOneWidget);
    expect(find.text('PRE-TRIP'), findsNothing);
    // Close bottom sheet
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    // Verify deleting the stop from Trip Planning NEVER deletes historical expenses!
    await tripRepo.deleteStop(trip.id, museumStop.id);
    await tester.pumpAndSettle();
    final savedExpenses = await expenseRepo.watchExpenses(trip.id, kTestUid).first;
    expect(savedExpenses.length, 2);
    expect(savedExpenses.first.activityName, 'National Museum of Singapore');
    expect(savedExpenses.first.referencePriceSnapshot?.pricingType, 'FIXED');

    // 4. Open Overall Spending -> verify Reference vs. Actual compares ONLY the matching Tickets
    // expense (S$15 vs S$20 ref -> green "S$5.00 below ref"), excluding the Food cafe expense!
    await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, 400));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('my-spending-card')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('my-spending-card')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('overall-reference-actual-card')), findsOneWidget);
    expect(find.text('Reference vs. Actual'), findsOneWidget);
    expect(find.text('1 LINKED'), findsOneWidget);
    expect(find.text('S\$5.00 below ref'), findsOneWidget);

    // Strictly ZERO DeepSeek API calls throughout the entire Expense / Overall Spending journey!
    expect(askAiRepo.researchPricingCalls, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Ask AI Vision Chat keeps sent photo + text in User Message Bubble across failure, opens fullscreen image preview, and Retry resends BOTH image & prompt',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final fakePng = Uint8List.fromList(const [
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
    PlanoraImagePicker.debugPickImageOverride = () async => PickedImageData(
          bytes: fakePng,
          mimeType: 'image/png',
          fileName: 'notice.png',
        );
    addTearDown(() => PlanoraImagePicker.debugPickImageOverride = null);

    final phase4Repo = FakePhase4ToolsRepository()
      ..failNextVisionChatError = Exception('Temporary vision error');

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(phase4Repo: phase4Repo),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('ASK AI'));
    await tester.pumpAndSettle();

    // Attach photo & type "Translate in Mandarin"
    await tester.tap(find.byKey(const ValueKey('ask-ai-attach-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('planora-photo-source-library')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ask-ai-attachment-preview')), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('ask-ai-message-input')),
      'Translate in Mandarin',
    );
    await tester.tap(find.byKey(const ValueKey('ask-ai-send-btn')));
    await tester.pumpAndSettle();

    // Even when Vision fails, User Message Bubble preserves BOTH sent photo AND text!
    expect(find.text('Translate in Mandarin'), findsOneWidget);
    final bubbleImageFinder = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('user-msg-img-btn-'),
    );
    expect(bubbleImageFinder, findsOneWidget);
    expect(find.byKey(const ValueKey('ask-ai-retry-btn')), findsOneWidget);

    // Tapping bubble image opens fullscreen viewer
    await tester.tap(bubbleImageFinder);
    await tester.pumpAndSettle();
    expect(find.text('Attached Photo'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    // Tap Retry -> resends BOTH original image AND "Translate in Mandarin" without duplicate bubble!
    await tester.tap(find.byKey(const ValueKey('ask-ai-retry-btn')));
    await tester.pumpAndSettle();

    expect(phase4Repo.visionChatCalls, 2);
    expect(phase4Repo.lastVisionPrompt, 'Translate in Mandarin');
    expect(phase4Repo.lastVisionImage?.bytes, isNotEmpty);
    expect(find.text('Translate in Mandarin'), findsOneWidget);
    expect(find.textContaining('BRT 服务已恢复正常运作'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Scan Receipt clamps >120-char merchant+notes for Firestore rules, and Mobile (390x844) Manual Split supports decimal entry (22.40 + 21.90 = 44.30) cleanly',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // 1. Unit assertion: ExpenseItem.toMap() strictly clamps title <= 120 chars for Firestore Rules
    final longTitleExpense = ExpenseItem(
      id: 'exp-long',
      title: 'A' * 165,
      category: 'Food',
      amountMinor: 4430,
      currency: 'MYR',
      baseAmountMinor: 4430,
      settlementCurrency: 'MYR',
      fxRateUsed: 1.0,
      paidBy: kTestUid,
      splitMode: ExpenseSplitMode.exact,
      participants: const [kTestUid, kTestPartnerUid],
      shares: const {kTestUid: 2240, kTestPartnerUid: 2190},
      visibility: ExpenseVisibility.group,
      spentAt: DateTime(2026, 12, 1),
      actualPaymentDate: DateTime(2026, 12, 1),
      createdBy: kTestUid,
    );
    expect((longTitleExpense.toMap()['title'] as String).length, lessThanOrEqualTo(120));

    final fakePng = Uint8List.fromList(const [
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
    PlanoraImagePicker.debugPickImageOverride = () async => PickedImageData(
          bytes: fakePng,
          mimeType: 'image/png',
          fileName: 'hotpot.png',
        );
    addTearDown(() => PlanoraImagePicker.debugPickImageOverride = null);

    final trip = Trip(
      id: 'trip-hotpot-manual',
      title: 'Kuala Lumpur',
      destination: const TripDestination(city: 'Kuala Lumpur', country: 'Malaysia'),
      travelDateMode: TravelDateMode.specificDates,
      startDate: DateTime(2027, 1, 9),
      endDate: DateTime(2027, 1, 12),
      tripDuration: 4,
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
        budgetMinor: 200000,
      ),
      stopCount: 0,
      totalSpentMinor: 0,
      status: TripStatus.upcoming,
      updatedAt: DateTime(2026, 12, 20),
    );
    final expenseRepo = FakeExpenseRepository();
    final phase4Repo = FakePhase4ToolsRepository()
      ..nextScanReceiptOverride = const ReceiptScanResult(
        merchant: 'The Walking Hotpot Sunway Square Mall Selangor Malaysia',
        amountMinor: 4430,
        currency: 'MYR',
        category: 'Food',
        dateYmd: '2026-12-01',
        confidence: 'high',
        notes:
            'Paid via DuitNow QR including 6% service tax and 10% service charge with extra soup base and drinks on table 12',
      );

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(
          tripRepo: FakeTripRepository(initialTrips: [trip]),
          expenseRepo: expenseRepo,
          phase4Repo: phase4Repo,
        ),
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('EXPENSE'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mobile-log-expense-btn')));
    await tester.pumpAndSettle();

    // Scan Receipt with >140-char merchant + notes -> clamped safely <= 120 chars!
    await tester.tap(find.byKey(const ValueKey('log-expense-scan-receipt-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('planora-photo-source-library')));
    await tester.pumpAndSettle();

    final noteText = tester
        .widget<TextField>(find.byKey(const ValueKey('expense-note-input')))
        .controller!
        .text;
    expect(noteText.length, lessThanOrEqualTo(120));
    expect(noteText, contains('The Walking Hotpot'));

    // Open Participants -> shows compact total summary bar & switches to Manual Split
    await tester.ensureVisible(find.byKey(const ValueKey('open-participants-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('open-participants-btn')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('participants-total-summary-bar')),
      findsOneWidget,
    );

    await tester.tap(find.text('Manual'));
    await tester.pumpAndSettle();

    // Enter decimals 22.40 and 21.90 (sum = 44.30)
    await tester.enterText(
      find.byKey(const ValueKey('manual-share-$kTestUid')),
      '22.40',
    );
    await tester.enterText(
      find.byKey(const ValueKey('manual-share-$kTestPartnerUid')),
      '21.90',
    );
    await tester.pumpAndSettle();

    expect(find.text('Matched'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('confirm-participants-btn')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('save-expense-btn')));
    await tester.pumpAndSettle();

    final saved = await expenseRepo.watchExpenses(trip.id, kTestUid).first;
    expect(saved.length, 1);
    expect(saved.first.amountMinor, 4430);
    expect(saved.first.shares[kTestUid], 2240);
    expect(saved.first.shares[kTestPartnerUid], 2190);
    expect(saved.first.title.length, lessThanOrEqualTo(120));
    expect(saved.first.receiptUrl, contains('planora/receipts/hotpot.png'));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Photo Selection Bottom Sheet removes Cancel button and Add Stop Bottom Sheet removes Close (X) button while keeping drag/outside-tap dismiss',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final tripRepo = FakeTripRepository();
    final trips = await tripRepo.watchTrips(kTestUid).first;
    final trip = trips.first;

    await tester.pumpWidget(
      ProviderScope(
        overrides: createPlanoraTestOverrides(tripRepo: tripRepo),
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ElevatedButton(
                    key: const ValueKey('open-photo-sheet-test'),
                    onPressed: () => showPlanoraImageSourceSheet(
                      context,
                      title: 'Cover Photo',
                      subtitle:
                          'Choose a cover photo from your library or take a new one.',
                    ),
                    child: const Text('Open Photo Sheet'),
                  ),
                  ElevatedButton(
                    key: const ValueKey('open-add-stop-sheet-test'),
                    onPressed: () => showPlaceSearchSheet(
                      context,
                      trip: trip,
                      initialDayIndex: 1,
                      allStops: const [],
                    ),
                    child: const Text('Open Add Stop Sheet'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1. Photo Selection Bottom Sheet: only Photo Library & Take Photo, NO Cancel button
    await tester.tap(find.byKey(const ValueKey('open-photo-sheet-test')));
    await tester.pumpAndSettle();
    expect(find.text('Cover Photo'), findsOneWidget);
    expect(find.byKey(const ValueKey('planora-photo-source-library')), findsOneWidget);
    expect(find.byKey(const ValueKey('planora-photo-source-camera')), findsOneWidget);
    expect(find.text('Cancel'), findsNothing);
    expect(find.byKey(const ValueKey('planora-photo-source-cancel')), findsNothing);

    // Dismiss by tapping outside the sheet
    await tester.tapAt(const Offset(195, 80));
    await tester.pumpAndSettle();
    expect(find.text('Cover Photo'), findsNothing);

    // 2. Add Stop Bottom Sheet: Day Selector + Search places input, NO Close (X) button
    await tester.tap(find.byKey(const ValueKey('open-add-stop-sheet-test')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('place-search-day-selector')), findsOneWidget);
    expect(find.byKey(const ValueKey('place-search-input')), findsOneWidget);
    expect(find.byTooltip('Close'), findsNothing);
    expect(find.byIcon(LucideIcons.x), findsNothing);

    // Dismiss by tapping outside the sheet
    await tester.tapAt(const Offset(195, 40));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('place-search-input')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
