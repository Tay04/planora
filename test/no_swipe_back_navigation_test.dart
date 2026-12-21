import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planora/app/router.dart';
import 'package:planora/core/theme/planora_theme.dart';
import 'package:planora/main.dart';

import 'helpers/test_fakes.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('Global iOS Parallax Screen Transition & No-Swipe-Back Navigation', () {
    test('PlanoraTheme registers PlanoraParallaxPageTransitionsBuilder (300ms) on every platform', () {
      final builders = PlanoraTheme.light().pageTransitionsTheme.builders;
      for (final platform in TargetPlatform.values) {
        final builder = builders[platform];
        expect(
          builder,
          isA<PlanoraParallaxPageTransitionsBuilder>(),
          reason: '$platform must use the unified 300ms no-swipe parallax builder',
        );
        expect(builder!.transitionDuration, const Duration(milliseconds: 300));
        expect(
          builder.reverseTransitionDuration,
          const Duration(milliseconds: 300),
        );
      }
    });

    testWidgets(
      'PlanoraParallaxTransition slides incoming right->center & outgoing center->left at 100% opacity (zero Fade/Scale/Blur) and reverses cleanly on Back',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          MaterialApp(
            theme: PlanoraTheme.light(),
            home: Builder(
              builder: (context) => Scaffold(
                key: const ValueKey('parallax-page-a'),
                body: Center(
                  child: ElevatedButton(
                    key: const ValueKey('push-page-b-btn'),
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => Scaffold(
                            key: const ValueKey('parallax-page-b'),
                            body: Center(
                              child: ElevatedButton(
                                key: const ValueKey('pop-page-b-btn'),
                                onPressed: () => Navigator.of(context).pop(),
                                child: const Text('Back'),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                    child: const Text('Go to B'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          tester.getTopLeft(find.byKey(const ValueKey('parallax-page-a'))).dx,
          closeTo(0.0, 0.5),
        );

        // Push Page B -> inspect mid-flight at 150ms (halfway through 300ms EaseOutCubic)
        await tester.tap(find.byKey(const ValueKey('push-page-b-btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));

        // Incoming Page B is sliding in from the right (0 < dx < 390)
        final bMidDx =
            tester.getTopLeft(find.byKey(const ValueKey('parallax-page-b'))).dx;
        expect(bMidDx, greaterThan(0.0));
        expect(bMidDx, lessThan(390.0));

        // Outgoing Page A has shifted slightly to the left (dx < 0, within -30% width)
        final aMidDx =
            tester.getTopLeft(find.byKey(const ValueKey('parallax-page-a'))).dx;
        expect(aMidDx, lessThan(0.0));
        expect(aMidDx, greaterThanOrEqualTo(-390.0 * 0.30 - 1.0));

        // Zero FadeTransition, ScaleTransition, or BackdropFilter wrapping the
        // transitioning pages (both screens remain 100% opaque throughout).
        for (final pageKey in const [
          ValueKey('parallax-page-a'),
          ValueKey('parallax-page-b'),
        ]) {
          expect(
            find.ancestor(
              of: find.byKey(pageKey),
              matching: find.byType(FadeTransition),
            ),
            findsNothing,
          );
          expect(
            find.ancestor(
              of: find.byKey(pageKey),
              matching: find.byType(ScaleTransition),
            ),
            findsNothing,
          );
          expect(
            find.ancestor(
              of: find.byKey(pageKey),
              matching: find.byType(BackdropFilter),
            ),
            findsNothing,
          );
        }

        // Finish push (remaining 150ms -> total 300ms) -> Page B settled at dx == 0
        await tester.pump(const Duration(milliseconds: 160));
        await tester.pump();
        expect(
          tester.getTopLeft(find.byKey(const ValueKey('parallax-page-b'))).dx,
          closeTo(0.0, 0.5),
        );

        // Tap Back -> inspect mid-flight reverse at 150ms
        await tester.tap(find.byKey(const ValueKey('pop-page-b-btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));

        // Page B slides out to the right; Page A slides back from left toward 0
        final bBackMidDx =
            tester.getTopLeft(find.byKey(const ValueKey('parallax-page-b'))).dx;
        final aBackMidDx =
            tester.getTopLeft(find.byKey(const ValueKey('parallax-page-a'))).dx;
        expect(bBackMidDx, greaterThan(0.0));
        expect(bBackMidDx, lessThan(390.0));
        expect(aBackMidDx, lessThan(0.0));
        expect(aBackMidDx, greaterThan(-390.0 * 0.30));

        // Finish pop -> Page A back at dx == 0, Page B gone
        await tester.pumpAndSettle();
        expect(
          tester.getTopLeft(find.byKey(const ValueKey('parallax-page-a'))).dx,
          closeTo(0.0, 0.5),
        );
        expect(find.byKey(const ValueKey('parallax-page-b')), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'iOS left-edge swipe-back does NOT pop Trip Details or switch Bottom Nav tabs, while Back button & Swipe-to-Delete keep working',
      (WidgetTester tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          debugDefaultTargetPlatformOverride = null;
          tester.view.reset();
        });

        final container = ProviderContainer(
          overrides: createPlanoraTestOverrides(),
        );
        addTearDown(container.dispose);

        // Verify GoRouter enables routerNeglect so Web browser history never accumulates
        final router = container.read(planoraRouterProvider);
        expect(router.routerDelegate.routerNeglect, isTrue);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const PlanoraApp(),
          ),
        );
        await tester.pumpAndSettle();

        // 1. From Plan -> open Trip Details
        await tester.tap(find.text('Singapore Culinary & Heritage Walk').first);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('trip-detail-back-btn')), findsOneWidget);

        // 2. Simulate iOS left-edge swipe right -> MUST remain on Trip Details!
        await tester.dragFrom(const Offset(4, 320), const Offset(280, 0));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('trip-detail-back-btn')), findsOneWidget);

        // 3. Explicit top-left Back button MUST return to Plan
        await tester.tap(find.byKey(const ValueKey('trip-detail-back-btn')));
        await tester.pumpAndSettle();
        expect(find.text('PLAN'), findsOneWidget);
        expect(find.text('EXPENSE'), findsOneWidget);

        // 4. Switch Bottom Navigation: Plan -> Expense, then left-edge swipe -> MUST stay on Expense!
        await tester.tap(find.text('EXPENSE'));
        await tester.pumpAndSettle();
        expect(find.text('Transactions'), findsOneWidget);

        await tester.dragFrom(const Offset(4, 320), const Offset(280, 0));
        await tester.pumpAndSettle();
        expect(find.text('Transactions'), findsOneWidget);

        // 5. Switch back to Plan via Bottom Navigation -> verify Swipe-to-Delete still works
        await tester.tap(find.text('PLAN'));
        await tester.pumpAndSettle();
        final swipeCard = find.byKey(const ValueKey('swipeable-trip-trip-sg-2026'));
        expect(swipeCard, findsOneWidget);
        await tester.drag(swipeCard, const Offset(-140, 0));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('trip-swipe-delete-trip-sg-2026')), findsOneWidget);

        expect(tester.takeException(), isNull);
      },
    );
  });
}
