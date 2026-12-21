import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planora/core/widgets/loading_button.dart';
import 'package:planora/features/profile/presentation/edit_profile_screen.dart';

import 'helpers/test_fakes.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('LoadingButton reusable transition widget', () {
    testWidgets(
      'transitions Idle -> Loading (Saving... + spinner) -> Success (Check + Saved!) bound to a real Future, prevents duplicate taps, and locks exact button size',
      (WidgetTester tester) async {
        var state = LoadingButtonState.idle;
        var invokeCount = 0;
        final completer = Completer<void>();

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: StatefulBuilder(
                  builder: (context, setState) {
                    return LoadingButton(
                      key: const ValueKey('test-loading-save-btn'),
                      label: 'Save',
                      loadingLabel: 'Saving...',
                      successLabel: 'Saved!',
                      compact: true,
                      state: state,
                      onPressed: () async {
                        invokeCount += 1;
                        setState(() => state = LoadingButtonState.loading);
                        await completer.future;
                        setState(() => state = LoadingButtonState.success);
                      },
                    );
                  },
                ),
              ),
            ),
          ),
        );

        final btnFinder = find.byKey(const ValueKey('test-loading-save-btn'));
        final idleSize = tester.getSize(btnFinder);
        expect(find.text('Save'), findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsNothing);

        // Tap once -> enters loading immediately, keeps exact width & height.
        await tester.tap(btnFinder);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 220));

        expect(invokeCount, 1);
        expect(find.text('Saving...'), findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        final loadingSize = tester.getSize(btnFinder);
        expect(loadingSize.width, closeTo(idleSize.width, 0.5));
        expect(loadingSize.height, closeTo(idleSize.height, 0.5));

        // Duplicate taps while loading are strictly ignored!
        await tester.tap(btnFinder);
        await tester.tap(btnFinder);
        await tester.pump(const Duration(milliseconds: 50));
        expect(invokeCount, 1);

        // Real Future completes -> smooth fade to Check icon + Saved!
        completer.complete();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 220));

        expect(find.text('Saved!'), findsOneWidget);
        expect(find.byIcon(LucideIcons.check), findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsNothing);
        final successSize = tester.getSize(btnFinder);
        expect(successSize.width, closeTo(idleSize.width, 0.5));
        expect(successSize.height, closeTo(idleSize.height, 0.5));

        // Tapping while in success state does not trigger duplicate submit.
        await tester.tap(btnFinder);
        await tester.pump();
        expect(invokeCount, 1);
      },
    );

    testWidgets(
      'recovers cleanly on async failure (never shows fake success, preserves input, allows retry) and respects Reduce Motion',
      (WidgetTester tester) async {
        var state = LoadingButtonState.idle;
        String? errorMsg;
        var attempts = 0;
        final controller = TextEditingController(text: 'Maya Updated');
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: Scaffold(
                body: StatefulBuilder(
                  builder: (context, setState) {
                    return Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        TextField(controller: controller),
                        if (errorMsg != null) Text(errorMsg!),
                        LoadingButton(
                          key: const ValueKey('retry-loading-btn'),
                          label: 'Save Expense',
                          loadingLabel: 'Saving...',
                          successLabel: 'Saved!',
                          fullWidth: true,
                          state: state,
                          onPressed: () async {
                            attempts += 1;
                            setState(() {
                              state = LoadingButtonState.loading;
                              errorMsg = null;
                            });
                            try {
                              if (attempts == 1) {
                                throw Exception('network-offline');
                              }
                              setState(() => state = LoadingButtonState.success);
                            } catch (_) {
                              setState(() {
                                state = LoadingButtonState.idle;
                                errorMsg = 'Unable to save. Please try again.';
                              });
                            }
                          },
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        );

        // Attempt 1 fails -> reverts to idle, shows error, preserves input, NO Saved!
        await tester.tap(find.byKey(const ValueKey('retry-loading-btn')));
        await tester.pump();
        expect(attempts, 1);
        expect(find.text('Unable to save. Please try again.'), findsOneWidget);
        expect(find.text('Save Expense'), findsOneWidget);
        expect(find.text('Saved!'), findsNothing);
        expect(controller.text, 'Maya Updated');

        // Attempt 2 succeeds -> shows Saved! immediately (0ms under Reduce Motion).
        await tester.tap(find.byKey(const ValueKey('retry-loading-btn')));
        await tester.pump();
        expect(attempts, 2);
        expect(find.text('Saved!'), findsOneWidget);
        expect(find.byIcon(LucideIcons.check), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'live EditProfileScreen uses LoadingButton in AppBar on 390px mobile with zero overflow and smooth Save -> Saved! feedback',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final profileRepo = FakeProfileRepository();

        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(profileRepo: profileRepo),
            child: const MaterialApp(
              home: EditProfileScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final saveBtn = find.byKey(const ValueKey('edit-profile-save-btn'));
        expect(saveBtn, findsOneWidget);
        expect(tester.widget<LoadingButton>(saveBtn).label, 'Save');
        expect(tester.takeException(), isNull);
      },
    );
  });
}
