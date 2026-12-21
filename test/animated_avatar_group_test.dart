import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planora/core/widgets/animated_avatar_group.dart';
import 'package:planora/core/widgets/planora_card.dart';
import 'package:planora/features/plan_hub/domain/trip_models.dart';
import 'package:planora/main.dart';

import 'helpers/test_fakes.dart';

const List<TripMember> _twoMembers = [
  TripMember(uid: kTestUid, name: 'Maya Lin', initials: 'ML', role: 'owner'),
  TripMember(
    uid: kTestPartnerUid,
    name: 'Leo Kim',
    initials: 'LK',
    role: 'editor',
  ),
];

const List<TripMember> _fiveMembers = [
  TripMember(uid: kTestUid, name: 'Maya Lin', initials: 'ML', role: 'owner'),
  TripMember(
    uid: kTestPartnerUid,
    name: 'Leo Kim',
    initials: 'LK',
    role: 'editor',
  ),
  TripMember(uid: 'uid-3', name: 'Ava Tan', initials: 'AT', role: 'editor'),
  TripMember(uid: 'uid-4', name: 'Ben Lim', initials: 'BL', role: 'viewer'),
  TripMember(uid: 'uid-5', name: 'Chloe Ng', initials: 'CN', role: 'viewer'),
];

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('AnimatedAvatarGroup Hover & Tap Transition', () {
    testWidgets(
      'desktop hover spreads overlapped avatars smoothly over 240ms, scales hovered avatar to 1.12 & lifts 4px, shows Name · Role tooltip, and never shifts sibling elements',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(),
            child: const MaterialApp(
              home: Scaffold(
                body: Center(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AnimatedAvatarGroup(
                        key: ValueKey('hover-avatar-group'),
                        members: _twoMembers,
                        ownerUid: kTestUid,
                        avatarSize: 24,
                      ),
                      SizedBox(width: 8),
                      Text('AI PLAN', key: ValueKey('sibling-ai-plan-label')),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final slot0 = find.byKey(const ValueKey('avatar-group-slot-$kTestUid'));
        final slot1 =
            find.byKey(const ValueKey('avatar-group-slot-$kTestPartnerUid'));
        final sibling = find.byKey(const ValueKey('sibling-ai-plan-label'));

        final initialSiblingPos = tester.getTopLeft(sibling);
        final pos0Collapsed = tester.widget<AnimatedPositioned>(slot0);
        final pos1Collapsed = tester.widget<AnimatedPositioned>(slot1);
        final collapsedGap = pos1Collapsed.left! - pos0Collapsed.left!;
        // Default overlapped spacing (< avatarSize 24px).
        expect(collapsedGap, lessThan(24.0));

        // Hover over the second avatar -> group spreads & avatar 1 scales 1.12 + lifts 4px.
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        addTearDown(mouse.removePointer);

        await mouse.moveTo(tester.getCenter(slot1));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 260));

        final pos0Expanded = tester.widget<AnimatedPositioned>(slot0);
        final pos1Expanded = tester.widget<AnimatedPositioned>(slot1);
        expect(pos1Expanded.left! - pos0Expanded.left!, greaterThan(24.0));
        expect(pos1Expanded.top!, closeTo(pos0Expanded.top! - 4.0, 0.1));

        final scale1 = tester.widget<AnimatedScale>(
          find.descendant(of: slot1, matching: find.byType(AnimatedScale)),
        );
        expect(scale1.scale, closeTo(1.12, 0.01));

        final tooltip1 = tester.widget<Tooltip>(
          find.descendant(of: slot1, matching: find.byType(Tooltip)),
        );
        expect(tooltip1.message, 'Leo Kim · Editor');

        // Sibling AI PLAN label MUST NOT move at all (pre-reserved space).
        expect(tester.getTopLeft(sibling), equals(initialSiblingPos));

        // Mouse exit -> returns smoothly to overlapped stack & scale 1.0.
        await mouse.moveTo(const Offset(2, 2));
        await tester.pumpAndSettle();
        final pos0Reset = tester.widget<AnimatedPositioned>(slot0);
        final pos1Reset = tester.widget<AnimatedPositioned>(slot1);
        expect(pos1Reset.left! - pos0Reset.left!, closeTo(collapsedGap, 0.1));
        expect(pos1Reset.top!, closeTo(pos0Reset.top!, 0.1));
      },
    );

    testWidgets(
      'mobile tap spreads avatars and shows member tooltip WITHOUT triggering enclosing Trip Card, collapses on outside tap, and card body still opens normally',
      (WidgetTester tester) async {
        var tripCardTaps = 0;

        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(),
            child: MaterialApp(
              home: Scaffold(
                body: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    children: [
                      const Text('Outside Area', key: ValueKey('outside-area')),
                      const SizedBox(height: 24),
                      PlanoraCard(
                        key: const ValueKey('mock-trip-card'),
                        onTap: () => tripCardTaps += 1,
                        child: const Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Singapore Trip',
                              key: ValueKey('mock-trip-title'),
                            ),
                            SizedBox(height: 12),
                            AnimatedAvatarGroup(
                              key: ValueKey('mobile-avatar-group'),
                              members: _twoMembers,
                              ownerUid: kTestUid,
                              avatarSize: 24,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final slot0 = find.byKey(const ValueKey('avatar-group-slot-$kTestUid'));
        final slot1 =
            find.byKey(const ValueKey('avatar-group-slot-$kTestPartnerUid'));
        final collapsedGap = tester.widget<AnimatedPositioned>(slot1).left! -
            tester.widget<AnimatedPositioned>(slot0).left!;

        // 1. First tap on avatar group -> spreads avatars, NEVER opens Trip Card!
        await tester.tap(slot0);
        await tester.pumpAndSettle();
        expect(tripCardTaps, 0);
        final expandedGap = tester.widget<AnimatedPositioned>(slot1).left! -
            tester.widget<AnimatedPositioned>(slot0).left!;
        expect(expandedGap, greaterThan(24.0));

        // 2. Tap individual avatar -> shows Name · Role tooltip, NEVER opens Trip Card!
        await tester.tap(slot0);
        await tester.pumpAndSettle();
        expect(tripCardTaps, 0);
        expect(find.text('Maya Lin · Owner'), findsOneWidget);

        // 3. Tap outside -> collapses back to overlapped stack!
        await tester.tap(find.byKey(const ValueKey('outside-area')));
        await tester.pumpAndSettle();
        expect(tripCardTaps, 0);
        final resetGap = tester.widget<AnimatedPositioned>(slot1).left! -
            tester.widget<AnimatedPositioned>(slot0).left!;
        expect(resetGap, closeTo(collapsedGap, 0.1));

        // 4. Tap Trip Card title -> opens Trip Details normally!
        await tester.tap(find.byKey(const ValueKey('mock-trip-title')));
        await tester.pumpAndSettle();
        expect(tripCardTaps, 1);
      },
    );

    testWidgets(
      'supports Solo Trip (1 avatar), +N overflow badge for large groups, and Reduce Motion',
      (WidgetTester tester) async {
        // 1. Solo Trip renders 1 avatar and no +N indicator.
        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(),
            child: MaterialApp(
              home: Scaffold(
                body: Center(
                  child: AnimatedAvatarGroup(
                    members: [_twoMembers.first],
                    ownerUid: kTestUid,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('avatar-group-slot-$kTestUid')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('avatar-group-overflow-slot')),
          findsNothing,
        );

        // 2. 5-member trip renders 3 avatars + "+2" overflow badge & honors Reduce Motion.
        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(),
            child: const MaterialApp(
              home: MediaQuery(
                data: MediaQueryData(disableAnimations: true),
                child: Scaffold(
                  body: Center(
                    child: AnimatedAvatarGroup(
                      members: _fiveMembers,
                      ownerUid: kTestUid,
                      maxVisible: 3,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('+2'), findsOneWidget);

        final slot0 = find.byKey(const ValueKey('avatar-group-slot-$kTestUid'));
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        addTearDown(mouse.removePointer);

        await mouse.moveTo(tester.getCenter(slot0));
        await tester.pump();
        final scale0 = tester.widget<AnimatedScale>(
          find.descendant(of: slot0, matching: find.byType(AnimatedScale)),
        );
        // Under Reduce Motion, scale stays 1.0 (zero bounce/scale motion).
        expect(scale0.scale, closeTo(1.0, 0.01));
      },
    );

    testWidgets(
      'live My Trips and Trip Details Overview render AnimatedAvatarGroup cleanly on 390px mobile with zero overflow',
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

        // 1. My Trips cards render AnimatedAvatarGroup.
        expect(
          find.byKey(const ValueKey('trip-card-avatar-group-trip-sg-2026')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        // 2. Open Trip Details -> Itinerary Overview top-right renders AnimatedAvatarGroup.
        await tester.tap(find.text('Singapore Culinary & Heritage Walk').first);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('trip-detail-avatar-group-trip-sg-2026')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
