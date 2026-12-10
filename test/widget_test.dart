import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:planora/app/app_providers.dart';
import 'package:planora/app/router.dart';
import 'package:planora/core/utils/map_launcher.dart';
import 'package:planora/features/ask_ai/data/ask_ai_repository.dart';
import 'package:planora/features/plan_hub/domain/trip_models.dart';
import 'package:planora/main.dart';
import 'package:url_launcher/url_launcher.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets(
      'Mobile compact flow: Auth guard -> Demo Mode -> Create Trip -> Add Stop -> Trash & Restore',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const ProviderScope(child: PlanoraApp()));
    await tester.pumpAndSettle();

    // Unauthenticated user is redirected to AuthScreen
    expect(find.text('Continue in Offline Demo Mode'), findsOneWidget);

    // Enter Offline Demo Mode
    await tester.scrollUntilVisible(
      find.text('Continue in Offline Demo Mode'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Continue in Offline Demo Mode'));
    await tester.pumpAndSettle();

    // Lands on Plan Hub with 4-tab bar & realistic Singapore trip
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

    // Confirm & Create -> lands on TripDetailScreen for Penang 6-Day Trip
    await tester.tap(find.byKey(const ValueKey('confirm-create-trip-btn')));
    await tester.pumpAndSettle();

    expect(find.text('Penang 6-Day Trip'), findsOneWidget);

    // Switch to Day 1 tab and add a stop
    await tester.tap(find.byKey(const ValueKey('day-tab-1')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add Stop'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Armenian Street');
    await tester.tap(find.text('Add Stop').last);
    await tester.pumpAndSettle();

    expect(find.text('1. Armenian Street'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Desktop Flutter Web flow: Split-pane Trip Detail (Overall/Daily/Reorder) & Profile',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const ProviderScope(child: PlanoraApp()));
    await tester.pumpAndSettle();

    // Enter Offline Demo Mode
    await tester.tap(find.text('Continue in Offline Demo Mode'));
    await tester.pumpAndSettle();

    // Sidebar + Plan header visible
    expect(find.text('WORKSPACE'), findsOneWidget);
    expect(find.text('Plan'), findsWidgets);
    expect(find.text('Expense'), findsOneWidget);

    // Open Singapore trip detail
    await tester.tap(find.text('Singapore Culinary & Heritage Walk').first);
    await tester.pumpAndSettle();

    // Desktop 50/50 Split Workspace renders Route Map panel + Overview
    expect(find.text('ROUTE MAP WORKSPACE'), findsOneWidget);
    expect(find.text('ITINERARY OVERVIEW'), findsOneWidget);

    // Switch to Day 1 (Sep 22 Tue) and verify left-rail stops & Reorder mode
    await tester.tap(find.text('Sep 22 Tue'));
    await tester.pumpAndSettle();
    expect(find.text('1. Little India'), findsOneWidget);
    expect(find.text('BOOKED'), findsOneWidget);

    await tester.tap(find.text('Reorder'));
    await tester.pumpAndSettle();
    expect(find.text('Done'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Ask AI Empty State, Plan My Trip prefill, Flexible Duration collection & Save to Plans',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const ProviderScope(child: PlanoraApp()));
    await tester.pumpAndSettle();

    // Enter Offline Demo Mode & open Ask AI tab
    await tester.tap(find.text('Continue in Offline Demo Mode'));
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
    expect(find.text('Specific Dates'), findsOneWidget);
    expect(find.text('Flexible Duration'), findsOneWidget);

    // 4. Select Flexible Duration -> shows 1-30 Days selector -> Confirm 5 days
    await tester.tap(find.text('Flexible Duration'));
    await tester.pumpAndSettle();
    expect(find.text('FLEXIBLE DURATION'), findsOneWidget);
    await tester.tap(find.text('Confirm 5 days'));
    await tester.pumpAndSettle();

    // 5. Provide Group Size ("Me and 2 friends") & Budget ("RM3,000 per person")
    await tester.enterText(
      find.byKey(const ValueKey('ask-ai-message-input')),
      'Me and 2 friends, budget is RM3,000 per person',
    );
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();

    // 6. Select Travel Interests chips ("Food" & "Culture") -> Confirm -> Generates Flexible Itinerary!
    expect(find.text('SELECT TRAVEL INTERESTS'), findsOneWidget);
    await tester.tap(find.text('Food'));
    await tester.tap(find.text('Culture'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm Interests'));
    await tester.pumpAndSettle();

    expect(find.text('Tokyo 5-Day Personalized Itinerary'), findsOneWidget);
    expect(find.textContaining('FLEXIBLE · 5 DAYS'), findsOneWidget);
    expect(find.text('Save to Plans (10 Stops)'), findsOneWidget);

    // 7. Save Flexible Duration itinerary to Plans & verify TripDetailScreen renders Day 1 without fake dates
    await tester.scrollUntilVisible(
      find.text('Save to Plans (10 Stops)'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('Save to Plans (10 Stops)'));
    await tester.pumpAndSettle();

    expect(find.text('Tokyo 5-Day Personalized Itinerary'), findsOneWidget);
    expect(find.text('FLEXIBLE · 5 DAYS'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('day-tab-1')));
    await tester.pumpAndSettle();
    expect(find.text('FLEXIBLE DURATION · NO FIXED DATES'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Phase 3 flow: Expense Dashboard, fl_chart analytics, 2-decimal Keypad Log & 24h Invite Link',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const ProviderScope(child: PlanoraApp()));
    await tester.pumpAndSettle();

    // Enter Offline Demo Mode & open Expense tab
    await tester.tap(find.text('Continue in Offline Demo Mode'));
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

    // Tap "My Spending" -> Overall Spending screen displays charts & Group Settlement
    await tester.tap(find.byKey(const ValueKey('my-spending-card')));
    await tester.pumpAndSettle();
    expect(find.text('Overall Spending'), findsOneWidget);
    expect(find.text('TOTAL SPENDING'), findsOneWidget);
    expect(find.text('Spending by Category'), findsOneWidget);
    expect(find.text('Daily Spending'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('scope-group-recorded')));
    await tester.pumpAndSettle();
    expect(find.text('GROUP SETTLEMENT'), findsOneWidget);
    expect(find.text('Leo Kim pays Maya Lin'), findsOneWidget);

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

    // Verify 24-hour Invite Companions modal via Log Expense -> Participants -> Invite Members
    await tester.tap(find.text('Log Expense'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('open-participants-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('participants-invite-btn')));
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

    await tester.pumpWidget(const ProviderScope(child: PlanoraApp()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Continue in Offline Demo Mode'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Singapore Culinary & Heritage Walk').first);
    await tester.pumpAndSettle();

    // Simulate transient Chrome/Windows degenerate 1.4x1.4px layout frame
    tester.view.physicalSize = const Size(1.4, 1.4);
    await tester.pump();
    expect(tester.takeException(), isNull);

    // Simulate ultra-narrow 300px phone viewport -> AppBar collapses to overflow menu
    tester.view.physicalSize = const Size(300, 700);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Trip options'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Restore desktop viewport
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Invite companions'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'NewTripScreen Desktop Web: Specific Dates calendar range & Plan with AI handoff',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const ProviderScope(child: PlanoraApp()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Continue in Offline Demo Mode'));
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
        overrides: [
          tripsStreamProvider.overrideWith((ref) => Stream.value(const <Trip>[])),
        ],
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue in Offline Demo Mode'));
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
        overrides: [
          tripsStreamProvider.overrideWith(
            (ref) => Stream<List<Trip>>.error(
              'Firestore query failed: index building',
            ),
          ),
        ],
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue in Offline Demo Mode'));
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

    await tester.pumpWidget(const ProviderScope(child: PlanoraApp()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue in Offline Demo Mode'));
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

    // 3. Verify Overall Spending -> Group Recorded Empty State for this new trip (0 expenses)
    await tester.tap(expenseFinder);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('my-spending-card')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('scope-group-recorded')));
    await tester.pumpAndSettle();
    expect(
      find.text("No expenses. Let's record your first one!"),
      findsOneWidget,
    );
    expect(find.text('Log an Expense'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('overall-log-expense-btn')));
    await tester.pumpAndSettle();
    expect(find.text('Log Expense'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    // 4. Open the Penang trip -> tap "Created with Planora AI" -> Trip-linked Ask AI flow
    await tester.tap(find.text('Plan').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Penang 5-Day Trip').first);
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

    // Confirm applying stops directly to existing "Penang 5-Day Trip" (no duplicate!)
    final applyBtn = find.byKey(const ValueKey('ai-route-apply-btn'));
    await tester.scrollUntilVisible(
      applyBtn,
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.textContaining('Penang 5-Day Trip'), findsWidgets);
    await tester.tap(applyBtn);
    await tester.pumpAndSettle();

    // Back on TripDetailScreen for the SAME Penang 5-Day Trip with 10 stops added
    expect(find.text('Penang 5-Day Trip'), findsOneWidget);
    expect(find.text('Penang · 10 places'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Record Book Settings (Privacy Toggle & Invite Friends) & Overall Spending analytics screens',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const ProviderScope(child: PlanoraApp()));
    await tester.pumpAndSettle();

    // Enter Offline Demo Mode & open Expense tab
    await tester.scrollUntilVisible(
      find.text('Continue in Offline Demo Mode'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Continue in Offline Demo Mode'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('EXPENSE'));
    await tester.pumpAndSettle();

    // 1. Tap top-left Settings Icon -> Record Book Settings
    await tester.tap(find.byKey(const ValueKey('expense-settings-btn')));
    await tester.pumpAndSettle();
    expect(find.text('Record Book Settings'), findsOneWidget);
    expect(find.text('Privacy Settings'), findsOneWidget);
    expect(find.text('Share Personal Spending with Members'), findsOneWidget);
    expect(find.text('Invite Friends'), findsOneWidget);

    // Toggle Privacy Settings switch ON and back OFF
    final switchFinder =
        find.byKey(const ValueKey('privacy-share-personal-switch'));
    expect(tester.widget<Switch>(switchFinder).value, isFalse);
    await tester.tap(switchFinder);
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(switchFinder).value, isTrue);
    await tester.tap(switchFinder);
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(switchFinder).value, isFalse);

    // Tap Invite Friends -> opens 24-hour invite dialog
    await tester.tap(find.byKey(const ValueKey('settings-invite-friends-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Generate 24-Hour Invite Link'));
    await tester.pumpAndSettle();
    expect(find.text('ACTIVE · EXPIRES IN 24 HOURS'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    // Navigate back to Expense Screen
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    // 2. Tap "My Spending" card -> Overall Spending Screen
    await tester.tap(find.byKey(const ValueKey('my-spending-card')));
    await tester.pumpAndSettle();
    expect(find.text('Overall Spending'), findsOneWidget);
    expect(find.text('TOTAL SPENDING'), findsOneWidget);
    expect(find.text('Budget vs. Actual Spending'), findsOneWidget);
    expect(find.text('REMAINING BUDGET'), findsOneWidget);
    expect(find.text('Spending by Category'), findsOneWidget);
    expect(find.text('Daily Spending'), findsOneWidget);
    expect(find.text('Top Spending'), findsOneWidget);

    // Switch scope to Group Recorded and verify zero exceptions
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

    await tester.pumpWidget(const ProviderScope(child: PlanoraApp()));
    await tester.pumpAndSettle();

    // Enter Offline Demo Mode
    await tester.tap(find.text('Continue in Offline Demo Mode'));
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

    // 1. Switch to Kyoto (JPY, 0 expenses) — must not pop ExpenseScreen or show SG expenses
    await switchTrip('trip-kyoto-2026');
    expect(find.byKey(const ValueKey('expense-trip-selector')), findsOneWidget);
    expect(find.text('Kyoto Autumn Slow Escape'), findsOneWidget);
    expect(find.text('Maxwell Hainanese Chicken Rice & Kopi'), findsNothing);
    expect(find.text('Log your first expense'), findsOneWidget);

    // 2. Rapidly switch to Klang (MYR) -> back to Singapore (SGD) -> Kyoto -> Singapore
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

    await tester.pumpWidget(const ProviderScope(child: PlanoraApp()));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Continue in Offline Demo Mode'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Continue in Offline Demo Mode'));
    await tester.pumpAndSettle();

    // Verify "Create" button removed on Mobile PlanScreen too
    expect(find.text('New Trip'), findsOneWidget);
    expect(find.text('Create'), findsNothing);

    // Navigate to Expense tab
    await tester.tap(find.text('EXPENSE'));
    await tester.pumpAndSettle();
    expect(find.text('Singapore Culinary & Heritage Walk'), findsOneWidget);

    // Switch to Kyoto -> Klang -> Singapore via Bottom Sheet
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

    await tester.pumpWidget(const ProviderScope(child: PlanoraApp()));
    await tester.pumpAndSettle();

    // Enter Offline Demo Mode
    await tester.tap(find.text('Continue in Offline Demo Mode'));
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

    await tester.tap(find.byKey(const ValueKey('edit-trip-budget-cancel')));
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

    // Plan Overview immediately recalculates Remaining Budget to RM 1,500.50 left
    expect(find.text('RM 1,500.50 left'), findsOneWidget);

    // 5. Open Expense -> Overall Spending and verify real-time sync + edit from Expense too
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

    // 6. Navigate back to Plan -> open AI-generated Singapore trip (with existing S$348.50 spent)
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Plan').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Singapore Culinary & Heritage Walk').first);
    await tester.pumpAndSettle();

    // Edit AI-generated trip budget from S$450 to S$1,000 -> Remaining recalculates to S$651.50 left
    await tester.tap(find.byKey(const ValueKey('overview-budget-card')));
    await tester.pumpAndSettle();
    expect(find.text('Edit Trip Budget'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('edit-trip-budget-input')),
      '1000',
    );
    await tester.tap(find.byKey(const ValueKey('edit-trip-budget-save')));
    await tester.pumpAndSettle();
    expect(find.text('S\$651.50 left'), findsOneWidget);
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

    await tester.pumpWidget(const ProviderScope(child: PlanoraApp()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Continue in Offline Demo Mode'));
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

    // 2. Switch Route Map to Transit mode and tap "Open in Maps"
    await tester.tap(find.text('Transit'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('route-map-open-maps-btn')));
    await tester.pumpAndSettle();
    expect(launchedUris.last.queryParameters['travelmode'], 'transit');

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

    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Simulate opening an invite deep link while signed out
    container.read(planoraRouterProvider).go('/invite/demo-token-2026');
    await tester.pumpAndSettle();

    // Redirected to AuthScreen with pending-invite banner visible
    expect(find.byKey(const ValueKey('auth-pending-invite-banner')), findsOneWidget);
    expect(
      find.textContaining('invited to join a collaborative trip'),
      findsOneWidget,
    );

    // Sign in (Offline Demo Mode) -> automatically resumes /invite/demo-token-2026
    await tester.scrollUntilVisible(
      find.text('Continue in Offline Demo Mode'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Continue in Offline Demo Mode'));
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
      'Phase 4 flow: 6-step Travel Taste wizard, Receipt OCR AI Log, Photo Translate, Parse Link & Itinerary Judge',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const ProviderScope(child: PlanoraApp()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Continue in Offline Demo Mode'));
    await tester.pumpAndSettle();

    // 1. 6-Step Travel Taste Wizard from Profile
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

    // Returned to Profile with updated Travel Taste visible (PlanoraStatusTag renders uppercase)
    expect(find.text('PARTNER / COUPLE'), findsWidgets);

    // 2. Expense -> AI Log -> Receipt OCR Scanner -> Prefilled LogExpenseModal
    await tester.tap(find.text('Expense').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('AI Log'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ai-quick-log-scan-receipt-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('receipt-try-sample-btn')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('receipt-scan-result-card')), findsOneWidget);
    expect(find.text('Tiong Bahru Bakery & Kopi'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('receipt-use-expense-btn')));
    await tester.pumpAndSettle();

    // LogExpenseModal opened prefilled with scanned receipt merchant
    expect(find.text('Tiong Bahru Bakery & Kopi'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    // 3. Ask AI -> Photo Translate & Parse Link
    await tester.tap(find.text('Ask AI').first);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('ask-ai-photo-translate-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('translate-try-sample-btn')));
    await tester.pumpAndSettle();
    expect(find.text('DETECTED: JAPANESE'), findsOneWidget);
    expect(
      find.text('Charcoal-Grilled Chicken Thigh with Sea Salt'),
      findsOneWidget,
    );
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('ask-ai-parse-link-btn')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('parse-link-text-input')),
      'Day 1 Singapore: Tiong Bahru Market, National Gallery, Marina Barrage.',
    );
    await tester.tap(find.byKey(const ValueKey('parse-link-extract-btn')));
    await tester.pumpAndSettle();
    expect(find.text('Add 3 Stops'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('parse-link-import-btn')));
    await tester.pumpAndSettle();

    // 4. Plan -> TripDetailScreen -> Itinerary Judge Scorecard
    await tester.tap(find.text('Plan').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Singapore Culinary & Heritage Walk').first);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('trip-judge-route-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('judge-score-card')), findsOneWidget);
    expect(find.text('STRENGTHS'), findsOneWidget);
    expect(find.text('SUGGESTED IMPROVEMENTS'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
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
        userId: 'demo-user-planora',
        title: 'Trip Conversation ${i + 1} — Destination Plan',
        planningState: TravelPlanningState.empty(
          conversationId: 'conv-$i',
          userId: 'demo-user-planora',
        ),
        messages: const [],
        updatedAt: DateTime(2026, 12, 10 - i),
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          aiConversationsStreamProvider.overrideWith(
            (ref) => Stream.value(seededConversations),
          ),
        ],
        child: const PlanoraApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Enter Offline Demo Mode
    await tester.scrollUntilVisible(
      find.text('Continue in Offline Demo Mode'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Continue in Offline Demo Mode'));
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
}
