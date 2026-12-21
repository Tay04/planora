import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planora/core/widgets/animated_navigation_arrow.dart';
import 'package:planora/core/widgets/planora_button.dart';
import 'package:planora/core/widgets/planora_card.dart';
import 'package:planora/main.dart';

import 'helpers/test_fakes.dart';

double _arrowTranslateX(WidgetTester tester, Finder transformFinder) {
  final transform = tester.widget<Transform>(transformFinder);
  return transform.transform.getTranslation().x;
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('AnimatedNavigationArrow & NavigationArrowInteraction', () {
    testWidgets(
      'desktop hover over entire card body translates only the arrow right by 5px over 220ms and smoothly returns to 0 on exit',
      (WidgetTester tester) async {
        var taps = 0;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 320,
                  child: PlanoraCard(
                    key: const ValueKey('test-nav-card'),
                    onTap: () => taps += 1,
                    child: const Row(
                      children: [
                        Expanded(
                          child: Text(
                            'View overall spending',
                            key: ValueKey('test-nav-label'),
                          ),
                        ),
                        AnimatedNavigationArrow(
                          transformKey: ValueKey('test-nav-arrow-transform'),
                          icon: LucideIcons.chevronRight,
                          size: 18,
                          slideDistance: 5.0,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        final transformFinder =
            find.byKey(const ValueKey('test-nav-arrow-transform'));
        final labelFinder = find.byKey(const ValueKey('test-nav-label'));
        final initialLabelTopLeft = tester.getTopLeft(labelFinder);
        expect(_arrowTranslateX(tester, transformFinder), closeTo(0.0, 0.01));

        // Hover over the TEXT LABEL (far left of card, NOT just the arrow icon).
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        addTearDown(mouse.removePointer);

        await mouse.moveTo(tester.getCenter(labelFinder));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 110));

        final midDx = _arrowTranslateX(tester, transformFinder);
        expect(midDx, greaterThan(0.5));
        expect(midDx, lessThan(5.0));

        await tester.pump(const Duration(milliseconds: 150));
        expect(_arrowTranslateX(tester, transformFinder), closeTo(5.0, 0.05));

        // Ensure ONLY the arrow translated; the label stayed stationary.
        expect(tester.getTopLeft(labelFinder), equals(initialLabelTopLeft));

        // Move mouse outside the card -> arrow smoothly returns to 0.
        await mouse.moveTo(const Offset(5, 5));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 110));
        final returnMidDx = _arrowTranslateX(tester, transformFinder);
        expect(returnMidDx, greaterThan(0.0));
        expect(returnMidDx, lessThan(4.8));

        await tester.pumpAndSettle();
        expect(_arrowTranslateX(tester, transformFinder), closeTo(0.0, 0.01));
        expect(taps, 0);
      },
    );

    testWidgets(
      'mobile touch tap nudges arrow rightward on press, returns on release, fires navigation on single tap, and cancels on scroll drag',
      (WidgetTester tester) async {
        var taps = 0;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 320,
                  child: PlanoraCard(
                    key: const ValueKey('mobile-nav-card'),
                    onTap: () => taps += 1,
                    child: const Row(
                      children: [
                        Expanded(child: Text('Version History')),
                        AnimatedNavigationArrow(
                          transformKey: ValueKey('mobile-nav-arrow-transform'),
                          icon: LucideIcons.chevronRight,
                          size: 18,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        final cardFinder = find.byKey(const ValueKey('mobile-nav-card'));
        final transformFinder =
            find.byKey(const ValueKey('mobile-nav-arrow-transform'));

        // Touch down -> arrow nudges right.
        final gesture = await tester.startGesture(tester.getCenter(cardFinder));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 140));
        expect(
          _arrowTranslateX(tester, transformFinder),
          greaterThan(1.5),
        );

        // Release -> single tap fires immediately AND arrow glides back to 0.
        await gesture.up();
        await tester.pump();
        expect(taps, 1);

        await tester.pumpAndSettle();
        expect(_arrowTranslateX(tester, transformFinder), closeTo(0.0, 0.01));

        // Dragging >12px (simulating scroll) cancels press nudge cleanly.
        final dragGesture =
            await tester.startGesture(tester.getCenter(cardFinder));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 140));
        expect(_arrowTranslateX(tester, transformFinder), greaterThan(1.5));
        await dragGesture.moveBy(const Offset(0, -30));
        await tester.pumpAndSettle();
        expect(_arrowTranslateX(tester, transformFinder), closeTo(0.0, 0.01));
        await dragGesture.up();
        await tester.pumpAndSettle();
        expect(taps, 1);
      },
    );

    testWidgets(
      'respects disabled components and Reduce Motion accessibility setting',
      (WidgetTester tester) async {
        // 1. Disabled button & disabled NavigationArrowInteraction never move.
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  NavigationArrowInteraction(
                    key: ValueKey('disabled-scope'),
                    enabled: false,
                    child: SizedBox(
                      width: 240,
                      height: 48,
                      child: Row(
                        children: [
                          Expanded(child: Text('Disabled Row')),
                          AnimatedNavigationArrow(
                            transformKey: ValueKey('disabled-arrow-transform'),
                            enabled: false,
                          ),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(height: 16),
                  PlanoraButton(
                    key: ValueKey('disabled-nav-btn'),
                    label: 'Continue',
                    icon: LucideIcons.chevronRight,
                    onPressed: null,
                  ),
                ],
              ),
            ),
          ),
        );

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        addTearDown(mouse.removePointer);

        await mouse.moveTo(
          tester.getCenter(find.byKey(const ValueKey('disabled-scope'))),
        );
        await tester.pumpAndSettle();
        expect(
          _arrowTranslateX(
            tester,
            find.byKey(const ValueKey('disabled-arrow-transform')),
          ),
          closeTo(0.0, 0.01),
        );

        await mouse.moveTo(
          tester.getCenter(find.byKey(const ValueKey('disabled-nav-btn'))),
        );
        await tester.pumpAndSettle();
        final btnTransform = find.descendant(
          of: find.byKey(const ValueKey('disabled-nav-btn')),
          matching: find.byType(Transform),
        );
        expect(_arrowTranslateX(tester, btnTransform), closeTo(0.0, 0.01));

        // 2. Reduce Motion (disableAnimations: true) keeps arrow at 0px on hover.
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: Scaffold(
                body: Center(
                  child: PlanoraCard(
                    key: const ValueKey('reduce-motion-card'),
                    onTap: () {},
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('Travel Preferences'),
                        SizedBox(width: 8),
                        AnimatedNavigationArrow(
                          transformKey: ValueKey('reduce-motion-transform'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        await mouse.moveTo(
          tester.getCenter(find.byKey(const ValueKey('reduce-motion-card'))),
        );
        await tester.pumpAndSettle();
        expect(
          _arrowTranslateX(
            tester,
            find.byKey(const ValueKey('reduce-motion-transform')),
          ),
          closeTo(0.0, 0.01),
        );
      },
    );

    testWidgets(
      'live Planora screens render AnimatedNavigationArrow across Plan, Expense & Profile on 390px mobile with zero overflow and working hover feedback',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(),
            child: const PlanoraApp(),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Plan Screen: Upcoming Hero Card + My Trips cards
        expect(find.byType(AnimatedNavigationArrow), findsWidgets);
        final heroCard = find.byKey(const ValueKey('plan-hero-trip-card'));
        expect(heroCard, findsOneWidget);
        final heroArrowTransform = find.descendant(
          of: heroCard,
          matching: find.descendant(
            of: find.byType(AnimatedNavigationArrow),
            matching: find.byType(Transform),
          ),
        );
        expect(heroArrowTransform, findsOneWidget);

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        addTearDown(mouse.removePointer);

        await mouse.moveTo(tester.getCenter(heroCard));
        await tester.pumpAndSettle();
        expect(_arrowTranslateX(tester, heroArrowTransform), closeTo(5.0, 0.1));
        await mouse.moveTo(const Offset(1, 1));
        await tester.pumpAndSettle();
        expect(_arrowTranslateX(tester, heroArrowTransform), closeTo(0.0, 0.1));
        expect(tester.takeException(), isNull);

        // 2. Expense Screen: View overall spending card
        await tester.tap(find.text('EXPENSE'));
        await tester.pumpAndSettle();
        final spendingCard = find.byKey(const ValueKey('my-spending-card'));
        expect(spendingCard, findsOneWidget);
        expect(
          find.descendant(
            of: spendingCard,
            matching: find.byType(AnimatedNavigationArrow),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        // 3. Profile Screen: Travel Preferences, Edit Profile, Plan Trash, Sign Out
        // (and Language row remains static with zero chevron)
        await tester.tap(find.text('PROFILE'));
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('profile-travel-taste-card')),
            matching: find.byType(AnimatedNavigationArrow),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('profile-plan-trash-row')),
            matching: find.byType(AnimatedNavigationArrow),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('profile-language-row')),
            matching: find.byType(AnimatedNavigationArrow),
          ),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
