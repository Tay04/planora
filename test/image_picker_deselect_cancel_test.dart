import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planora/core/utils/planora_image_picker.dart';
import 'package:planora/core/widgets/loading_button.dart';
import 'package:planora/features/ask_ai/data/phase4_tools_repository.dart';
import 'package:planora/features/ask_ai/presentation/ask_ai_screen.dart';
import 'package:planora/features/expense_tracker/presentation/widgets/log_expense_modal.dart';
import 'package:planora/features/itinerary/presentation/plan_settings_screen.dart';
import 'package:planora/features/profile/presentation/edit_profile_screen.dart';

import 'helpers/test_fakes.dart';

// Valid 1x1 transparent PNG bytes so Image.memory decodes cleanly in widget tests.
final Uint8List _kSamplePng1 = Uint8List.fromList(const [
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

PickedImageData _sampleImage(String name) => PickedImageData(
      bytes: _kSamplePng1,
      mimeType: 'image/png',
      fileName: name,
    );

PickedImageData _emptyGhostImage() => PickedImageData(
      bytes: Uint8List(0),
      mimeType: 'image/jpeg',
      fileName: 'ghost.jpg',
    );

class _SpyPhase4ToolsRepository extends FakePhase4ToolsRepository {
  int scanReceiptCalls = 0;
  int uploadCalls = 0;

  @override
  Future<ReceiptScanResult> scanReceipt(
    PickedImageData image, {
    required String defaultCurrency,
    String? receiptUrl,
  }) async {
    scanReceiptCalls++;
    return super.scanReceipt(
      image,
      defaultCurrency: defaultCurrency,
      receiptUrl: receiptUrl,
    );
  }

  @override
  Future<String> uploadImageStrict(
    PickedImageData image, {
    String folder = 'receipts',
    void Function(double progress)? onProgress,
  }) async {
    uploadCalls++;
    return super.uploadImageStrict(
      image,
      folder: folder,
      onProgress: onProgress,
    );
  }
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  tearDown(() {
    PlanoraImagePicker.debugPickImageOverride = null;
    PlanoraImagePicker.debugCaptureImageOverride = null;
  });

  group('Global PlanoraImagePicker Web Selection & Sanitization Guards', () {
    test('isValidWebSelection rejects 0 items, 0-byte ghost files, and cleared input values', () {
      // Valid selection -> true
      expect(
        PlanoraImagePicker.isValidWebSelection(
          fileCount: 1,
          firstFileSize: 4096,
          inputValue: r'C:\fakepath\IMG_001.JPG',
        ),
        isTrue,
      );

      // Deselect All ("0 Items Selected") -> false
      expect(
        PlanoraImagePicker.isValidWebSelection(
          fileCount: 0,
          firstFileSize: null,
          inputValue: '',
        ),
        isFalse,
      );

      // Safari WebKit ghost FileList when input.value was cleared -> false
      expect(
        PlanoraImagePicker.isValidWebSelection(
          fileCount: 1,
          firstFileSize: 4096,
          inputValue: '   ',
        ),
        isFalse,
      );

      // 0-byte ghost file -> false
      expect(
        PlanoraImagePicker.isValidWebSelection(
          fileCount: 1,
          firstFileSize: 0,
          inputValue: r'C:\fakepath\IMG_001.JPG',
        ),
        isFalse,
      );
    });

    test('pickImage & captureImage sanitize null and 0-byte results to null without retaining previous selection', () async {
      // 1. Valid selection
      PlanoraImagePicker.debugPickImageOverride = () async => _sampleImage('first.png');
      final first = await PlanoraImagePicker.pickImage();
      expect(first, isNotNull);
      expect(first!.fileName, 'first.png');

      // 2. Deselect All / 0-byte ghost selection -> must return null (NOT first.png)
      PlanoraImagePicker.debugPickImageOverride = () async => _emptyGhostImage();
      final deselected = await PlanoraImagePicker.pickImage();
      expect(deselected, isNull);

      // 3. Cancel -> must return null
      PlanoraImagePicker.debugPickImageOverride = () async => null;
      final cancelled = await PlanoraImagePicker.pickImage();
      expect(cancelled, isNull);

      // 4. Take Photo -> Cancel -> must return null
      PlanoraImagePicker.debugCaptureImageOverride = () async => null;
      final cancelledCam = await PlanoraImagePicker.captureImage();
      expect(cancelledCam, isNull);

      // 5. Take Photo -> Use Photo -> returns valid image
      PlanoraImagePicker.debugCaptureImageOverride = () async => _sampleImage('camera.png');
      final captured = await PlanoraImagePicker.captureImage();
      expect(captured, isNotNull);
      expect(captured!.fileName, 'camera.png');
    });
  });

  group('Global Upload Flows: Deselect / Cancel Preserves State Across All Screens', () {
    testWidgets(
      'Ask AI: Deselect All / Cancel does not attach image, preserves existing attachment on cancel, and never reuses stale photo after removal',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(),
            child: const MaterialApp(
              home: Scaffold(body: AskAiScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Step A: Open Photo Library -> Deselect All (0-byte ghost) -> no preview added
        PlanoraImagePicker.debugPickImageOverride = () async => _emptyGhostImage();
        await tester.tap(find.byKey(const ValueKey('ask-ai-attach-btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('planora-photo-source-library')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('ask-ai-attachment-preview')), findsNothing);

        // Step B: Select Photo -> Confirm -> preview shown
        PlanoraImagePicker.debugPickImageOverride = () async => _sampleImage('chat_1.png');
        await tester.tap(find.byKey(const ValueKey('ask-ai-attach-btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('planora-photo-source-library')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('ask-ai-attachment-preview')), findsOneWidget);

        // Step C: Existing attachment -> re-open Photo Library -> Cancel -> keeps existing preview
        PlanoraImagePicker.debugPickImageOverride = () async => null;
        await tester.tap(find.byKey(const ValueKey('ask-ai-attach-btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('planora-photo-source-library')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('ask-ai-attachment-preview')), findsOneWidget);

        // Step D: Remove preview -> open Take Photo -> Cancel -> stays empty (no stale image!)
        await tester.tap(find.byKey(const ValueKey('ask-ai-remove-attachment-btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('ask-ai-attachment-preview')), findsNothing);

        PlanoraImagePicker.debugCaptureImageOverride = () async => null;
        await tester.tap(find.byKey(const ValueKey('ask-ai-attach-btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('planora-photo-source-camera')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('ask-ai-attachment-preview')), findsNothing);

        // Step E: Take Photo -> Use Photo -> preview shown
        PlanoraImagePicker.debugCaptureImageOverride = () async => _sampleImage('cam_1.png');
        await tester.tap(find.byKey(const ValueKey('ask-ai-attach-btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('planora-photo-source-camera')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('ask-ai-attachment-preview')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Edit Profile & Plan Settings: Deselect All / Cancel keeps Save disabled and never triggers upload',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final spyPhase4 = _SpyPhase4ToolsRepository();

        // Edit Profile
        PlanoraImagePicker.debugPickImageOverride = () async => _emptyGhostImage();
        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(phase4Repo: spyPhase4),
            child: const MaterialApp(home: EditProfileScreen()),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('edit-profile-avatar-btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('planora-photo-source-library')));
        await tester.pumpAndSettle();

        // Save button must stay disabled (no unsaved photo change) & zero upload!
        final editSaveBtn = tester.widget<LoadingButton>(
          find.byKey(const ValueKey('edit-profile-save-btn')),
        );
        expect(editSaveBtn.onPressed, isNull);
        expect(spyPhase4.uploadCalls, 0);

        // Plan Settings
        PlanoraImagePicker.debugPickImageOverride = () async => null;
        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(phase4Repo: spyPhase4),
            child: const MaterialApp(
              home: PlanSettingsScreen(tripId: 'trip-sg-2026'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('plan-settings-cover-btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('planora-photo-source-library')));
        await tester.pumpAndSettle();

        final settingsSaveBtn = tester.widget<LoadingButton>(
          find.byKey(const ValueKey('plan-settings-save-btn')),
        );
        expect(settingsSaveBtn.onPressed, isNull);
        expect(spyPhase4.uploadCalls, 0);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Log Expense (Scan Receipt): Deselect All / Cancel does not attach receipt or trigger AI receipt scanning, and preserves existing receipt on subsequent cancel',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final tripRepo = FakeTripRepository();
        final trip = (await tripRepo.watchTrip('trip-sg-2026').first)!;
        final spyPhase4 = _SpyPhase4ToolsRepository();

        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(
              tripRepo: tripRepo,
              phase4Repo: spyPhase4,
            ),
            child: MaterialApp(
              home: Scaffold(
                body: LogExpenseModal(trip: trip, currentUid: kTestUid),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Deselect All / 0-byte ghost -> zero receipt preview & zero AI scan
        PlanoraImagePicker.debugPickImageOverride = () async => _emptyGhostImage();
        await tester.tap(find.byKey(const ValueKey('log-expense-scan-receipt-btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('planora-photo-source-library')));
        await tester.pumpAndSettle();

        expect(spyPhase4.scanReceiptCalls, 0);
        expect(find.byKey(const ValueKey('log-expense-receipt-preview')), findsNothing);

        // Select real receipt -> preview appears & scans once
        PlanoraImagePicker.debugPickImageOverride = () async => _sampleImage('receipt_1.png');
        await tester.tap(find.byKey(const ValueKey('log-expense-scan-receipt-btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('planora-photo-source-library')));
        await tester.pumpAndSettle();

        expect(spyPhase4.scanReceiptCalls, 1);
        expect(find.byKey(const ValueKey('log-expense-receipt-preview')), findsOneWidget);

        // Re-open Scan Receipt -> Cancel -> preserves existing receipt preview & does NOT re-scan
        PlanoraImagePicker.debugPickImageOverride = () async => null;
        await tester.tap(find.byKey(const ValueKey('log-expense-scan-receipt-btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('planora-photo-source-library')));
        await tester.pumpAndSettle();

        expect(spyPhase4.scanReceiptCalls, 1);
        expect(find.byKey(const ValueKey('log-expense-receipt-preview')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
