import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planora/core/widgets/animated_image_preview.dart';
import 'package:planora/features/itinerary/presentation/plan_settings_screen.dart';
import 'package:planora/features/profile/presentation/profile_screen.dart';

import 'helpers/test_fakes.dart';

/// Minimal valid 1×1 PNG for deterministic offline widget tests.
final Uint8List _kTestPngBytes = Uint8List.fromList(<int>[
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

Widget _buildPreviewHarness({
  bool disableAnimations = false,
  String title = 'Cover Photo',
}) {
  return MediaQuery(
    data: MediaQueryData(
      size: const Size(800, 600),
      disableAnimations: disableAnimations,
    ),
    child: MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Builder(
              builder: (thumbCtx) => GestureDetector(
                key: const ValueKey('test-thumb-trigger'),
                onTap: () => showAnimatedImagePreview(
                  thumbCtx,
                  imageProvider: MemoryImage(_kTestPngBytes),
                  sourceRect: captureWidgetGlobalRect(thumbCtx),
                  sourceBorderRadius: BorderRadius.circular(16),
                  title: title,
                ),
                child: SizedBox(
                  width: 96,
                  height: 96,
                  child: Image.memory(_kTestPngBytes, fit: BoxFit.cover),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('AnimatedImagePreview — Image Open Tilt & Smoky Dissolve', () {
    testWidgets(
      'opening animation applies 3D tilt mid-flight and settles flat with InteractiveViewer & BoxFit.contain',
      (WidgetTester tester) async {
        await tester.pumpWidget(_buildPreviewHarness());
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('test-thumb-trigger')));
        await tester.pump();

        // Mid-opening (~190ms of 380ms): 3D tilt matrix should have perspective + rotation.
        await tester.pump(const Duration(milliseconds: 190));
        final midTransform = tester.widget<Transform>(
          find.byKey(const ValueKey('image-preview-tilt-transform')),
        );
        expect(midTransform.transform.entry(3, 2), isNot(0.0));
        expect(
          midTransform.transform.entry(0, 2).abs() +
              midTransform.transform.entry(1, 2).abs(),
          greaterThan(0.01),
        );

        // Settled (>380ms): tilt settles smoothly back to 0° flat angle.
        await tester.pump(const Duration(milliseconds: 240));
        final settledTransform = tester.widget<Transform>(
          find.byKey(const ValueKey('image-preview-tilt-transform')),
        );
        expect(settledTransform.transform.entry(0, 2).abs(), lessThan(1e-5));
        expect(settledTransform.transform.entry(1, 2).abs(), lessThan(1e-5));
        expect(settledTransform.transform.entry(0, 1).abs(), lessThan(1e-5));

        // InteractiveViewer supports Pinch-to-Zoom and preserves original aspect ratio.
        expect(
          find.byKey(const ValueKey('animated-image-preview-viewer')),
          findsOneWidget,
        );
        final previewImg = tester.widget<Image>(
          find.byKey(const ValueKey('animated-image-preview-img')),
        );
        expect(previewImg.fit, BoxFit.contain);
      },
    );

    testWidgets(
      'closing via Close button triggers Smoky Dissolve painter and ignores duplicate taps',
      (WidgetTester tester) async {
        await tester.pumpWidget(_buildPreviewHarness());
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('test-thumb-trigger')));
        await tester.pumpAndSettle();

        // Tapping directly on the image should NOT close the preview.
        await tester.tap(find.byKey(const ValueKey('animated-image-preview-img')));
        await tester.pump(const Duration(milliseconds: 120));
        expect(find.byType(AnimatedImagePreview), findsOneWidget);

        // Tap Close button -> starts Smoky Dissolve (460ms).
        await tester.tap(find.byKey(const ValueKey('image-preview-close-btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.byKey(const ValueKey('smoky-dissolve-painter')), findsOneWidget);
        expect(find.byType(AnimatedImagePreview), findsOneWidget);

        // Duplicate tap during close does not double-pop or throw.
        await tester.tap(
          find.byKey(const ValueKey('image-preview-close-btn')),
          warnIfMissed: false,
        );
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pumpAndSettle();

        expect(find.byType(AnimatedImagePreview), findsNothing);
        expect(find.byKey(const ValueKey('test-thumb-trigger')), findsOneWidget);
      },
    );

    testWidgets(
      'backdrop tap, Escape key, and system Back all trigger Smoky Dissolve close',
      (WidgetTester tester) async {
        await tester.pumpWidget(_buildPreviewHarness());
        await tester.pumpAndSettle();

        // 1. Tap outside (backdrop)
        await tester.tap(find.byKey(const ValueKey('test-thumb-trigger')));
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(10, 10));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 180));
        expect(find.byKey(const ValueKey('smoky-dissolve-painter')), findsOneWidget);
        await tester.pumpAndSettle();
        expect(find.byType(AnimatedImagePreview), findsNothing);

        // 2. Desktop Escape key
        await tester.tap(find.byKey(const ValueKey('test-thumb-trigger')));
        await tester.pumpAndSettle();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 180));
        expect(find.byKey(const ValueKey('smoky-dissolve-painter')), findsOneWidget);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byType(AnimatedImagePreview), findsNothing);

        // 3. System Back (Navigator.maybePop via PopScope)
        await tester.tap(find.byKey(const ValueKey('test-thumb-trigger')));
        await tester.pumpAndSettle();
        final ctx = tester.element(find.byType(AnimatedImagePreview));
        Navigator.of(ctx).maybePop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 180));
        expect(find.byKey(const ValueKey('smoky-dissolve-painter')), findsOneWidget);
        await tester.pumpAndSettle();
        expect(find.byType(AnimatedImagePreview), findsNothing);
      },
    );

    testWidgets(
      'respects system Reduce Motion by skipping 3D tilt and Smoky Dissolve',
      (WidgetTester tester) async {
        await tester.pumpWidget(_buildPreviewHarness(disableAnimations: true));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('test-thumb-trigger')));
        await tester.pump();

        // Immediately flat without tilt.
        final transform = tester.widget<Transform>(
          find.byKey(const ValueKey('image-preview-tilt-transform')),
        );
        expect(transform.transform.entry(0, 2).abs(), lessThan(1e-5));
        expect(transform.transform.entry(1, 2).abs(), lessThan(1e-5));

        // Closing pops immediately without rendering Smoky Dissolve painter.
        await tester.tap(find.byKey(const ValueKey('image-preview-close-btn')));
        await tester.pump();
        expect(find.byKey(const ValueKey('smoky-dissolve-painter')), findsNothing);
        await tester.pumpAndSettle();
        expect(find.byType(AnimatedImagePreview), findsNothing);
      },
    );
  });

  group('Plan Settings & Profile live Image Preview integration', () {
    testWidgets(
      'Plan Settings: tapping uploaded Cover Photo opens preview & closing never deletes cover or clears unsaved edits; + button still opens source sheet',
      (WidgetTester tester) async {
        const coverUrl = 'https://res.cloudinary.com/demo/image/upload/cover.jpg';
        final baseTripRepo = FakeTripRepository();
        final seededTrips = await baseTripRepo.watchTrips(kTestUid).first;
        final seededWithCover = seededTrips
            .map((t) => t.id == 'trip-sg-2026'
                ? t.copyWith(coverPhotoUrl: coverUrl)
                : t)
            .toList();
        final tripRepo = FakeTripRepository(initialTrips: seededWithCover);

        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(tripRepo: tripRepo),
            child: const MaterialApp(
              home: PlanSettingsScreen(tripId: 'trip-sg-2026'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Enter an unsaved title edit to verify closing preview preserves form state.
        final titleField = find.byKey(const ValueKey('plan-settings-title-input'));
        await tester.enterText(titleField, 'Singapore Unsaved Draft');
        await tester.pump();

        // Tap the uploaded Cover Photo thumbnail -> opens AnimatedImagePreview.
        final coverTrigger = find.byKey(
          const ValueKey('plan-settings-cover-preview-trigger'),
        );
        expect(coverTrigger, findsOneWidget);
        await tester.tap(coverTrigger);
        await tester.pumpAndSettle();

        expect(find.byType(AnimatedImagePreview), findsOneWidget);
        expect(find.text('Cover Photo'), findsWidgets);

        // Close preview via Close button -> triggers Smoky Dissolve and closes cleanly.
        await tester.tap(find.byKey(const ValueKey('image-preview-close-btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 180));
        expect(find.byKey(const ValueKey('smoky-dissolve-painter')), findsOneWidget);
        await tester.pumpAndSettle();

        expect(find.byType(AnimatedImagePreview), findsNothing);
        // Unsaved form input preserved & coverPhotoUrl NEVER deleted/modified.
        expect(find.text('Singapore Unsaved Draft'), findsOneWidget);
        final latestTrip = await tripRepo.watchTrip('trip-sg-2026').first;
        expect(latestTrip?.coverPhotoUrl, coverUrl);

        // Tapping the '+' tile still opens the existing Photo Library / Take Photo sheet.
        await tester.tap(find.byKey(const ValueKey('plan-settings-cover-btn')));
        await tester.pumpAndSettle();
        expect(find.text('Photo Library'), findsOneWidget);
        expect(find.text('Take Photo'), findsOneWidget);
      },
    );

    testWidgets(
      'Profile: tapping Profile Photo opens preview without navigating to Edit Profile, while tapping the rest of the card navigates to Edit Profile',
      (WidgetTester tester) async {
        const avatarUrl =
            'https://res.cloudinary.com/demo/image/upload/maya-avatar.jpg';
        final profileRepo = FakeProfileRepository();
        final current = await profileRepo.fetchLatestProfile(kTestUid);
        await profileRepo.updateProfile(current!.copyWith(photoUrl: avatarUrl));

        bool navigatedToEditProfile = false;
        final router = GoRouter(
          initialLocation: '/profile',
          routes: [
            GoRoute(
              path: '/profile',
              builder: (_, _) => const Scaffold(body: ProfileScreen()),
            ),
            GoRoute(
              path: '/profile/edit',
              builder: (_, _) {
                navigatedToEditProfile = true;
                return const Scaffold(
                  body: Center(child: Text('Edit Profile Destination')),
                );
              },
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(profileRepo: profileRepo),
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Tap Profile Photo -> opens AnimatedImagePreview, does NOT navigate.
        final avatarTrigger = find.byKey(
          const ValueKey('profile-avatar-preview-trigger'),
        );
        expect(avatarTrigger, findsOneWidget);
        await tester.tap(avatarTrigger);
        await tester.pumpAndSettle();

        expect(find.byType(AnimatedImagePreview), findsOneWidget);
        expect(navigatedToEditProfile, isFalse);

        // Close preview via backdrop tap -> Smoky Dissolve runs & never mutates profile.
        await tester.tapAt(const Offset(10, 10));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 180));
        expect(find.byKey(const ValueKey('smoky-dissolve-painter')), findsOneWidget);
        await tester.pumpAndSettle();

        expect(find.byType(AnimatedImagePreview), findsNothing);
        expect(navigatedToEditProfile, isFalse);
        final latestProfile = await profileRepo.fetchLatestProfile(kTestUid);
        expect(latestProfile?.photoUrl, avatarUrl);

        // 2. Tap elsewhere on Profile Card -> navigates to Edit Profile.
        await tester.tap(find.text('Maya Lin'));
        await tester.pumpAndSettle();
        expect(navigatedToEditProfile, isTrue);
        expect(find.text('Edit Profile Destination'), findsOneWidget);
      },
    );
  });
}
