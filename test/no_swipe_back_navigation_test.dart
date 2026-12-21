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

  group('Global No-Swipe-Back Navigation & Clean History', () {
    test('PlanoraTheme registers PlanoraNoSwipePageTransitionsBuilder on every platform', () {
      final builders = PlanoraTheme.light().pageTransitionsTheme.builders;
      for (final platform in TargetPlatform.values) {
        expect(
          builders[platform],
          isA<PlanoraNoSwipePageTransitionsBuilder>(),
          reason: '$platform must not use swipe-back Cupertino/PredictiveBack builders',
        );
      }
    });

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
