import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planora/core/widgets/error_shake.dart';
import 'package:planora/core/widgets/planora_button.dart';
import 'package:planora/features/auth/data/auth_repository.dart';
import 'package:planora/main.dart';

import 'helpers/test_fakes.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('ErrorShake reusable widget', () {
    testWidgets(
      'shakes horizontally within 6-8px over 380ms, settles cleanly at 0, and re-triggers cleanly',
      (WidgetTester tester) async {
        var trigger = 0;
        late StateSetter rebuild;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  return Center(
                    child: ErrorShake(
                      key: const ValueKey('unit-error-shake'),
                      trigger: trigger,
                      child: const SizedBox(
                        key: ValueKey('shake-target'),
                        width: 200,
                        height: 48,
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );

        double currentDx() {
          final transform = tester.widget<Transform>(
            find.descendant(
              of: find.byKey(const ValueKey('unit-error-shake')),
              matching: find.byType(Transform),
            ),
          );
          return transform.transform.getTranslation().x;
        }

        // Initial resting offset is 0.
        expect(currentDx(), 0.0);

        // Trigger shake #1
        rebuild(() => trigger = 1);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 45));

        final midOffsets = <double>[currentDx()];
        for (int i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          midOffsets.add(currentDx());
        }

        // Observed non-zero horizontal displacement within +-7px (6-8px range).
        expect(midOffsets.any((dx) => dx.abs() > 1.0), isTrue);
        expect(midOffsets.every((dx) => dx.abs() <= 7.05), isTrue);

        // Settles cleanly back to 0 after 380ms.
        await tester.pumpAndSettle();
        expect(currentDx(), 0.0);

        // Re-trigger shake #2
        rebuild(() => trigger = 2);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 45));
        expect(currentDx().abs(), greaterThan(1.0));

        await tester.pumpAndSettle();
        expect(currentDx(), 0.0);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'respects Reduce Motion (MediaQuery.disableAnimations == true) with zero translation',
      (WidgetTester tester) async {
        var trigger = 0;
        late StateSetter rebuild;

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: MaterialApp(
              home: Scaffold(
                body: StatefulBuilder(
                  builder: (context, setState) {
                    rebuild = setState;
                    return ErrorShake(
                      key: const ValueKey('reduced-motion-shake'),
                      trigger: trigger,
                      child: const SizedBox(width: 200, height: 48),
                    );
                  },
                ),
              ),
            ),
          ),
        );

        rebuild(() => trigger = 1);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        final transform = tester.widget<Transform>(
          find.descendant(
            of: find.byKey(const ValueKey('reduced-motion-shake')),
            matching: find.byType(Transform),
          ),
        );
        expect(transform.transform.getTranslation().x, 0.0);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('AuthScreen Sign In & Create Account Error State Shake', () {
    testWidgets(
      'Sign In shakes only invalid inputs, preserves input & focus, re-triggers on repeat failure, clears on valid edit, shakes on credential failure, and NEVER shakes on network error',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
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

        // Welcome -> Sign In
        await tester.tap(find.byKey(const ValueKey('welcome-login-btn')));
        await tester.pumpAndSettle();

        int emailTrigger() => tester
            .widget<ErrorShake>(find.byKey(const ValueKey('auth-email-shake')))
            .trigger;
        int pwdTrigger() => tester
            .widget<ErrorShake>(
              find.byKey(const ValueKey('auth-password-shake')),
            )
            .trigger;
        int bannerTrigger() => tester
            .widget<ErrorShake>(
              find.byKey(const ValueKey('auth-error-banner-shake')),
            )
            .trigger;

        // 1. Submit with empty Email & empty Password -> both shake & show clear errors
        final signInBtn = find.widgetWithText(PlanoraButton, 'Sign In');
        await tester.tap(signInBtn);
        await tester.pumpAndSettle();

        expect(emailTrigger(), 1);
        expect(pwdTrigger(), 1);
        expect(bannerTrigger(), 0);
        expect(find.text('Please enter your email address.'), findsOneWidget);
        expect(find.text('Please enter your password.'), findsOneWidget);

        // 2. Enter invalid email while focused -> keep focus & input on re-submit
        final textFields = find.byType(TextField);
        await tester.enterText(textFields.at(0), 'invalid-email');
        await tester.pumpAndSettle();
        await tester.tap(signInBtn);
        await tester.pumpAndSettle();

        expect(emailTrigger(), 2);
        expect(pwdTrigger(), 2);
        expect(find.text('Please enter a valid email address.'), findsOneWidget);
        // Preserves entered text
        expect(
          tester.widget<TextField>(textFields.at(0)).controller?.text,
          'invalid-email',
        );

        // 3. Fix email & password -> field errors automatically clear as user edits
        await tester.enterText(textFields.at(0), 'maya@planora.app');
        await tester.enterText(textFields.at(1), 'secret123');
        await tester.pumpAndSettle();
        expect(find.text('Please enter a valid email address.'), findsNothing);
        expect(find.text('Please enter your password.'), findsNothing);

        // 4. Firebase invalid-credential -> shakes error banner region, keeps input
        authRepo.nextSignInFailure = const AuthFailure(
          'Incorrect email or password. Please check and try again.',
          code: 'invalid-credential',
        );
        await tester.tap(signInBtn);
        await tester.pumpAndSettle();

        expect(bannerTrigger(), 1);
        expect(
          find.text(
            'Incorrect email or password. Please check and try again.',
          ),
          findsOneWidget,
        );
        expect(
          tester.widget<TextField>(textFields.at(0)).controller?.text,
          'maya@planora.app',
        );

        // 5. Firebase network-request-failed -> shows normal error WITHOUT shaking!
        authRepo.nextSignInFailure = const AuthFailure(
          'Network error. Please check your connection and try again.',
          code: 'network-request-failed',
        );
        final emailBeforeNet = emailTrigger();
        final pwdBeforeNet = pwdTrigger();
        final bannerBeforeNet = bannerTrigger();

        await tester.tap(signInBtn);
        await tester.pumpAndSettle();

        expect(
          find.text(
            'Network error. Please check your connection and try again.',
          ),
          findsOneWidget,
        );
        expect(emailTrigger(), emailBeforeNet);
        expect(pwdTrigger(), pwdBeforeNet);
        expect(bannerTrigger(), bannerBeforeNet);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Create Account shakes invalid required fields, clears errors on valid edits, and shakes Email on email-already-in-use',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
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

        // Welcome -> Create Account
        await tester.tap(find.byKey(const ValueKey('welcome-get-started-btn')));
        await tester.pumpAndSettle();

        int nameTrigger() => tester
            .widget<ErrorShake>(find.byKey(const ValueKey('auth-name-shake')))
            .trigger;
        int emailTrigger() => tester
            .widget<ErrorShake>(find.byKey(const ValueKey('auth-email-shake')))
            .trigger;
        int pwdTrigger() => tester
            .widget<ErrorShake>(
              find.byKey(const ValueKey('auth-password-shake')),
            )
            .trigger;

        final createBtn = find.widgetWithText(PlanoraButton, 'Create Account');
        final textFields = find.byType(TextField);

        // 1. Submit empty form -> all 3 required inputs shake with red errors
        await tester.tap(createBtn);
        await tester.pumpAndSettle();

        expect(nameTrigger(), 1);
        expect(emailTrigger(), 1);
        expect(pwdTrigger(), 1);
        expect(find.text('Please enter your display name.'), findsOneWidget);
        expect(find.text('Please enter your email address.'), findsOneWidget);
        expect(find.text('Please enter your password.'), findsOneWidget);

        // 2. Enter valid Name & Email, short Password ("123") -> ONLY Password shakes!
        await tester.enterText(textFields.at(0), 'Maya Lin');
        await tester.enterText(textFields.at(1), 'maya@planora.app');
        await tester.enterText(textFields.at(2), '123');
        await tester.pumpAndSettle();

        expect(find.text('Please enter your display name.'), findsNothing);
        expect(find.text('Please enter your email address.'), findsNothing);

        await tester.tap(createBtn);
        await tester.pumpAndSettle();

        expect(nameTrigger(), 1); // Did NOT shake again
        expect(emailTrigger(), 1); // Did NOT shake again
        expect(pwdTrigger(), 2); // Shook!
        expect(
          find.text('Password must be at least 6 characters long.'),
          findsOneWidget,
        );

        // 3. Fix password -> Firebase returns email-already-in-use -> ONLY Email shakes!
        await tester.enterText(textFields.at(2), 'secret123');
        await tester.pumpAndSettle();
        expect(
          find.text('Password must be at least 6 characters long.'),
          findsNothing,
        );

        authRepo.nextRegisterFailure = const AuthFailure(
          'An account already exists with this email address.',
          code: 'email-already-in-use',
        );
        await tester.tap(createBtn);
        await tester.pumpAndSettle();

        expect(emailTrigger(), 2);
        expect(pwdTrigger(), 2);
        expect(
          find.text('An account already exists with this email address.'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
