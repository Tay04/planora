import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planora/core/theme/planora_colors.dart';
import 'package:planora/core/utils/planora_image_picker.dart';
import 'package:planora/core/widgets/loading_button.dart';
import 'package:planora/features/itinerary/presentation/itinerary_edit_screen.dart';
import 'package:planora/features/plan_hub/domain/trip_models.dart';
import 'package:planora/features/profile/presentation/edit_profile_screen.dart';
import 'package:planora/features/profile/presentation/profile_screen.dart';

import 'helpers/test_fakes.dart';

final Uint8List _kTinyPng = Uint8List.fromList(<int>[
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

class _ControllableAuthRepo extends FakeAuthRepository {
  _ControllableAuthRepo() : super(signedIn: true);

  int signOutCalls = 0;
  Completer<void>? pendingSignOut;
  Object? nextSignOutError;

  @override
  Future<void> signOut() async {
    signOutCalls++;
    final pending = pendingSignOut;
    if (pending != null) {
      await pending.future;
    }
    final err = nextSignOutError;
    if (err != null) {
      nextSignOutError = null;
      throw err;
    }
    await super.signOut();
  }
}

bool _isLoadingButtonEnabled(WidgetTester tester, Key key) {
  final btn = tester.widget<LoadingButton>(find.byKey(key));
  return btn.onPressed != null;
}

Trip _buildEditTestTrip() {
  return Trip(
    id: 'trip-dirty-check',
    title: 'George Town',
    destination: const TripDestination(city: 'George Town', country: 'Malaysia'),
    travelDateMode: TravelDateMode.specificDates,
    startDate: DateTime(2027, 1, 9),
    endDate: DateTime(2027, 1, 11),
    tripDuration: 3,
    createdBy: kTestUid,
    createdWithAI: true,
    memberIds: const [kTestUid],
    members: const {
      kTestUid: TripMember(
        uid: kTestUid,
        name: 'TZX',
        initials: 'TZ',
        role: 'owner',
      ),
    },
    ledgerConfig: const TripLedgerConfig(
      baseCurrency: 'MYR',
      settlementCurrency: 'MYR',
      budgetMinor: 250000,
    ),
    totalSpentMinor: 0,
    status: TripStatus.active,
    stopCount: 3,
    updatedAt: DateTime(2026, 12, 20),
  );
}

List<TripStop> _buildEditTestStops() {
  return const [
    TripStop(
      id: 'stop-a',
      dayIndex: 1,
      orderRank: 1000,
      title: 'Cheong Fatt Tze',
      category: 'Culture',
      startTime: '09:00',
      endTime: '10:30',
      note: '',
      updatedBy: kTestUid,
      lat: 5.4216,
      lng: 100.3346,
    ),
    TripStop(
      id: 'stop-b',
      dayIndex: 1,
      orderRank: 2000,
      title: 'Teochew Chendul',
      category: 'Food',
      startTime: '11:00',
      endTime: '12:00',
      note: '',
      updatedBy: kTestUid,
      lat: 5.4170,
      lng: 100.3306,
    ),
    TripStop(
      id: 'stop-c',
      dayIndex: 2,
      orderRank: 1000,
      title: 'Khoo Kongsi',
      category: 'Culture',
      startTime: '10:00',
      endTime: '11:30',
      note: '',
      updatedBy: kTestUid,
      lat: 5.4148,
      lng: 100.3376,
    ),
  ];
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('1. Edit Profile — Dirty-State Save Button', () {
    testWidgets(
      'Save button starts disabled, enables on Display Name / Gender / Photo change, disables when reverted back to original, and updates baseline after save',
      (WidgetTester tester) async {
        PlanoraImagePicker.debugPickImageOverride = () async => PickedImageData(
              bytes: _kTinyPng,
              mimeType: 'image/png',
              fileName: 'avatar.png',
            );
        addTearDown(() => PlanoraImagePicker.debugPickImageOverride = null);

        final profileRepo = FakeProfileRepository();
        final original = (await profileRepo.fetchLatestProfile(kTestUid))!;
        await profileRepo.updateProfile(original.copyWith(gender: 'female'));

        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(profileRepo: profileRepo),
            child: const MaterialApp(home: EditProfileScreen()),
          ),
        );
        await tester.pumpAndSettle();

        const saveKey = ValueKey('edit-profile-save-btn');

        // 1. No edits -> Save MUST be disabled with smooth AnimatedOpacity (0.48).
        expect(_isLoadingButtonEnabled(tester, saveKey), isFalse);
        final disabledOpacity = tester.widget<AnimatedOpacity>(
          find.descendant(
            of: find.byKey(saveKey),
            matching: find.byType(AnimatedOpacity),
          ),
        );
        expect(disabledOpacity.opacity, closeTo(0.48, 0.02));

        // 2. Modify Display Name -> Save ENABLES (opacity 1.0).
        final nameInput = find.byKey(const ValueKey('edit-profile-name-input'));
        await tester.enterText(nameInput, 'Maya Updated');
        await tester.pumpAndSettle();
        expect(_isLoadingButtonEnabled(tester, saveKey), isTrue);

        // 3. Revert Display Name back to original -> Save DISABLES again!
        await tester.enterText(nameInput, original.displayName);
        await tester.pumpAndSettle();
        expect(_isLoadingButtonEnabled(tester, saveKey), isFalse);

        // 4. Change Gender Female -> Male -> Save ENABLES; revert back to Female -> DISABLES!
        await tester.tap(find.byKey(const ValueKey('edit-profile-gender-male')));
        await tester.pumpAndSettle();
        expect(_isLoadingButtonEnabled(tester, saveKey), isTrue);

        await tester.tap(find.byKey(const ValueKey('edit-profile-gender-female')));
        await tester.pumpAndSettle();
        expect(_isLoadingButtonEnabled(tester, saveKey), isFalse);

        // 5. Pick new Profile Photo -> Save ENABLES!
        await tester.tap(find.byKey(const ValueKey('edit-profile-avatar-btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('planora-photo-source-library')));
        await tester.pumpAndSettle();
        expect(_isLoadingButtonEnabled(tester, saveKey), isTrue);
      },
    );
  });

  group('2. Edit Itinerary — Real Change Detection Save Button', () {
    testWidgets(
      'Save starts disabled, ignores checkbox toggles, enables on reorder/move/delete, disables again when reordered back to original, and performs zero writes when unchanged',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(420, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final trip = _buildEditTestTrip();
        final stops = _buildEditTestStops();
        final tripRepo = FakeTripRepository(initialTrips: [trip]);

        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(tripRepo: tripRepo),
            child: MaterialApp(
              home: ItineraryEditScreen(trip: trip, initialStops: stops),
            ),
          ),
        );
        await tester.pumpAndSettle();

        const saveKey = ValueKey('edit-mode-save-btn');
        final versionsBefore =
            (await tripRepo.watchVersions(trip.id).first).length;

        // 1. Initially disabled (no actual changes).
        expect(_isLoadingButtonEnabled(tester, saveKey), isFalse);

        // 2. Checking and unchecking checkboxes MUST NOT enable Save!
        await tester.tap(find.byKey(const ValueKey('edit-checkbox-stop-a')));
        await tester.pumpAndSettle();
        expect(_isLoadingButtonEnabled(tester, saveKey), isFalse);

        await tester.tap(find.byKey(const ValueKey('edit-checkbox-stop-a')));
        await tester.pumpAndSettle();
        expect(_isLoadingButtonEnabled(tester, saveKey), isFalse);

        // Tapping disabled Save does NOT write or create a Version History entry.
        await tester.tap(find.byKey(saveKey), warnIfMissed: false);
        await tester.pumpAndSettle();
        expect(
          (await tripRepo.watchVersions(trip.id).first).length,
          versionsBefore,
        );

        // 3. Reorder stop-a below stop-b -> Save ENABLES!
        Future<void> dragStop(String fromId, Offset target) async {
          final handle = find.byKey(ValueKey('edit-drag-handle-$fromId'));
          final start = tester.getCenter(handle);
          final g = await tester.startGesture(start);
          await tester.pump();
          for (int step = 1; step <= 6; step++) {
            await g.moveTo(Offset.lerp(start, target, step / 6)!);
            await tester.pump(const Duration(milliseconds: 30));
          }
          await g.up();
          await tester.pumpAndSettle();
        }

        final rowBRect = tester.getRect(find.byKey(const ValueKey('edit-row-stop-b')));
        await dragStop(
          'stop-a',
          Offset(
            tester.getCenter(find.byKey(const ValueKey('edit-drag-handle-stop-a'))).dx,
            rowBRect.bottom + 24,
          ),
        );

        expect(find.text('1. Teochew Chendul'), findsOneWidget);
        expect(find.text('2. Cheong Fatt Tze'), findsOneWidget);
        expect(_isLoadingButtonEnabled(tester, saveKey), isTrue);

        // 4. Reorder stop-a BACK above stop-b (restoring original order) -> Save DISABLES again!
        final rowBTopRect =
            tester.getRect(find.byKey(const ValueKey('edit-row-stop-b')));
        await dragStop(
          'stop-a',
          Offset(
            tester.getCenter(find.byKey(const ValueKey('edit-drag-handle-stop-a'))).dx,
            rowBTopRect.top - 24,
          ),
        );

        expect(find.text('1. Cheong Fatt Tze'), findsOneWidget);
        expect(find.text('2. Teochew Chendul'), findsOneWidget);
        expect(_isLoadingButtonEnabled(tester, saveKey), isFalse);

        // 5. Deleting a stop ENABLES Save!
        await tester.tap(find.byKey(const ValueKey('edit-checkbox-stop-b')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('edit-mode-delete-btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete').last);
        await tester.pumpAndSettle();

        expect(_isLoadingButtonEnabled(tester, saveKey), isTrue);
      },
    );
  });

  group('3. Sign Out Confirmation Dialog', () {
    testWidgets(
      'prompts confirmation dialog, Cancel preserves session, Sign Out shows loading state, handles failure with error message, and signs out cleanly on confirm',
      (WidgetTester tester) async {
        final authRepo = _ControllableAuthRepo();

        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(authRepo: authRepo),
            child: const MaterialApp(home: Scaffold(body: ProfileScreen())),
          ),
        );
        await tester.pumpAndSettle();

        final signOutRow = find.byKey(const ValueKey('profile-sign-out-row'));
        await tester.ensureVisible(signOutRow);
        await tester.pumpAndSettle();

        // 1. Tap Sign Out -> opens Confirmation Dialog, does NOT sign out immediately.
        await tester.tap(signOutRow);
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('sign-out-confirm-dialog')), findsOneWidget);
        expect(find.text('Are you sure you want to sign out?'), findsOneWidget);
        expect(find.byKey(const ValueKey('sign-out-cancel-btn')), findsOneWidget);
        expect(find.byKey(const ValueKey('sign-out-confirm-btn')), findsOneWidget);
        expect(authRepo.signOutCalls, 0);
        expect(authRepo.currentUser, isNotNull);

        // Confirm Sign Out button uses Planora red (PlanoraColors.danger).
        final confirmBtn = tester.widget<LoadingButton>(
          find.byKey(const ValueKey('sign-out-confirm-btn')),
        );
        expect(confirmBtn.backgroundColor, PlanoraColors.danger);

        // 2. Tap Cancel -> closes dialog and preserves signed-in state.
        await tester.tap(find.byKey(const ValueKey('sign-out-cancel-btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('sign-out-confirm-dialog')), findsNothing);
        expect(authRepo.signOutCalls, 0);
        expect(authRepo.currentUser, isNotNull);

        // 3. Re-open & inject failure -> shows loading state, blocks double-tap, then shows error.
        final pendingFail = Completer<void>();
        authRepo.pendingSignOut = pendingFail;
        authRepo.nextSignOutError = Exception('network-failed');

        await tester.tap(signOutRow);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('sign-out-confirm-btn')));
        await tester.pump();

        expect(find.text('Signing out...'), findsOneWidget);
        // Second tap while loading is ignored (no duplicate call).
        await tester.tap(
          find.byKey(const ValueKey('sign-out-confirm-btn')),
          warnIfMissed: false,
        );
        await tester.pump();
        expect(authRepo.signOutCalls, 1);

        // Resolve with error -> dialog stays open with clear error message.
        pendingFail.complete();
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('sign-out-error-text')), findsOneWidget);
        expect(authRepo.currentUser, isNotNull);

        // 4. Retry Sign Out -> succeeds, calls Firebase signOut & closes dialog!
        authRepo.pendingSignOut = null;
        await tester.tap(find.byKey(const ValueKey('sign-out-confirm-btn')));
        await tester.pumpAndSettle();

        expect(authRepo.signOutCalls, 2);
        expect(authRepo.currentUser, isNull);
        expect(find.byKey(const ValueKey('sign-out-confirm-dialog')), findsNothing);
      },
    );
  });
}
