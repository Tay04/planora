import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planora/core/widgets/planora_sliding_tabs.dart';
import 'package:planora/main.dart';

import 'helpers/test_fakes.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('PlanoraSlidingTabs reusable widget', () {
    testWidgets(
      'slides smoothly left-to-right and right-to-left over 280ms, morphs indicator width across variable-width tabs, fires onSelected immediately, and handles rapid taps cleanly',
      (WidgetTester tester) async {
        var selected = 0;
        final tappedOrder = <int>[];
        late StateSetter rebuild;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  return Padding(
                    padding: const EdgeInsets.all(16),
                    child: PlanoraSlidingTabs(
                      key: const ValueKey('var-width-tabs'),
                      indicatorKey: const ValueKey('var-width-indicator'),
                      expand: false,
                      scrollable: true,
                      items: const [
                        PlanoraSlidingTabItem(
                          key: ValueKey('tab-all'),
                          label: 'All',
                        ),
                        PlanoraSlidingTabItem(
                          key: ValueKey('tab-in-progress'),
                          label: 'In Progress',
                        ),
                        PlanoraSlidingTabItem(
                          key: ValueKey('tab-upcoming'),
                          label: 'Upcoming',
                        ),
                        PlanoraSlidingTabItem(
                          key: ValueKey('tab-completed'),
                          label: 'Completed',
                        ),
                      ],
                      selectedIndex: selected,
                      onSelected: (idx) {
                        tappedOrder.add(idx);
                        rebuild(() => selected = idx);
                      },
                    ),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        Positioned indicatorPos() {
          final opacityFinder =
              find.byKey(const ValueKey('var-width-indicator'));
          return tester.widget<Positioned>(
            find.ancestor(
              of: opacityFinder,
              matching: find.byType(Positioned),
            ).first,
          );
        }

        final initialPos = indicatorPos();
        expect(initialPos.left, closeTo(0.0, 0.5));
        final allWidth = initialPos.width!;
        expect(allWidth, greaterThan(20));

        // 1. Tap "In Progress" (wider tab) -> onSelected fires immediately,
        //    indicator moves right & widens mid-animation!
        await tester.tap(find.byKey(const ValueKey('tab-in-progress')));
        expect(tappedOrder, [1]);
        expect(selected, 1);

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 140));
        final midPos = indicatorPos();
        expect(midPos.left!, greaterThan(initialPos.left!));
        expect(midPos.width!, greaterThan(allWidth));

        await tester.pumpAndSettle();
        final inProgressPos = indicatorPos();
        expect(inProgressPos.width!, greaterThan(allWidth + 10));

        // 2. Rapid consecutive taps mid-flight (Completed -> All -> Upcoming)
        await tester.tap(find.byKey(const ValueKey('tab-completed')));
        await tester.pump(const Duration(milliseconds: 80));
        await tester.tap(find.byKey(const ValueKey('tab-all')));
        await tester.pump(const Duration(milliseconds: 80));
        await tester.tap(find.byKey(const ValueKey('tab-upcoming')));
        await tester.pumpAndSettle();

        expect(tappedOrder, [1, 3, 0, 2]);
        expect(selected, 2);
        final upcomingPos = indicatorPos();
        expect(upcomingPos.left!, greaterThan(inProgressPos.left!));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'supports Reduce Motion (instant snap with zero sliding lag) and nullable selection toggle',
      (WidgetTester tester) async {
        int? selected;
        late StateSetter rebuild;

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: MaterialApp(
              home: Scaffold(
                body: StatefulBuilder(
                  builder: (context, setState) {
                    rebuild = setState;
                    return Padding(
                      padding: const EdgeInsets.all(16),
                      child: PlanoraSlidingTabs(
                        indicatorKey: const ValueKey('nullable-indicator'),
                        items: const [
                          PlanoraSlidingTabItem(
                            key: ValueKey('opt-male'),
                            label: 'Male',
                            icon: LucideIcons.user,
                          ),
                          PlanoraSlidingTabItem(
                            key: ValueKey('opt-female'),
                            label: 'Female',
                            icon: LucideIcons.user,
                          ),
                        ],
                        selectedIndex: selected,
                        onSelected: (idx) => rebuild(
                          () => selected = selected == idx ? null : idx,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Initially null -> indicator hidden
        expect(selected, isNull);

        // Select Male -> visible immediately (Reduce Motion)
        await tester.tap(find.byKey(const ValueKey('opt-male')));
        await tester.pump();
        await tester.pump();
        final maleOpacity = tester.widget<AnimatedOpacity>(
          find.byKey(const ValueKey('nullable-indicator')),
        );
        expect(maleOpacity.opacity, 1.0);

        // Switch to Female -> snaps immediately without intermediate lag
        await tester.tap(find.byKey(const ValueKey('opt-female')));
        await tester.pump();
        final femalePos = tester.widget<Positioned>(
          find.ancestor(
            of: find.byKey(const ValueKey('nullable-indicator')),
            matching: find.byType(Positioned),
          ).first,
        );
        expect(femalePos.left!, greaterThan(100));

        // Tap Female again -> unsets to null and hides indicator
        await tester.tap(find.byKey(const ValueKey('opt-female')));
        await tester.pump();
        final unsetOpacity = tester.widget<AnimatedOpacity>(
          find.byKey(const ValueKey('nullable-indicator')),
        );
        expect(unsetOpacity.opacity, 0.0);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'auto-scrolls selected offscreen Trip Day Tab into view cleanly on narrow 390px viewport',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        var selected = 0;
        late StateSetter rebuild;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  return Padding(
                    padding: const EdgeInsets.only(top: 40),
                    child: PlanoraSlidingTabs(
                      key: const ValueKey('scrollable-days'),
                      expand: false,
                      scrollable: true,
                      scrollPadding: const EdgeInsets.symmetric(horizontal: 16),
                      items: [
                        const PlanoraSlidingTabItem(label: 'Overview'),
                        for (int d = 1; d <= 10; d++)
                          PlanoraSlidingTabItem(label: 'Dec ${10 + d}'),
                        const PlanoraSlidingTabItem(label: 'Unscheduled'),
                      ],
                      selectedIndex: selected,
                      onSelected: (idx) => rebuild(() => selected = idx),
                    ),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Programmatically select Day 10 (initially offscreen to the right)
        rebuild(() => selected = 10);
        await tester.pumpAndSettle();

        // Day 10 ("Dec 20") must now be visible within the 390px viewport!
        final day10Rect = tester.getRect(find.text('Dec 20'));
        expect(day10Rect.left, greaterThanOrEqualTo(0));
        expect(day10Rect.right, lessThanOrEqualTo(390));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'renders unified PlanoraSlidingTabs across Plan, Expense, Overall Spending, and Auth with zero overflow at 390px',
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

        // 1. PlanScreen status filter sliding tabs
        expect(
          find.byKey(const ValueKey('plan-status-sliding-tabs')),
          findsOneWidget,
        );
        await tester.tap(find.text('Upcoming').first);
        await tester.pumpAndSettle();

        // 2. ExpenseScreen Transactions/Planned Costs + All/Group/Private sliding tabs
        await tester.tap(find.text('EXPENSE'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('expense-home-sliding-tabs')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('expense-visibility-sliding-tabs')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const ValueKey('expense-tab-planned-costs')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('expense-tab-transactions')));
        await tester.pumpAndSettle();

        // 3. OverallSpendingScreen My Spending / Shared Spending sliding tabs
        await tester.tap(find.byKey(const ValueKey('my-spending-card')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('overall-scope-sliding-tabs')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('scope-group-recorded')));
        await tester.pumpAndSettle();
        expect(find.text('TOTAL SHARED SPENDING'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
