import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planora/core/utils/planora_image_picker.dart';
import 'package:planora/main.dart';

import 'helpers/test_fakes.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('Ask AI multi-line message composer', () {
    testWidgets(
      'auto-grows up to 5 lines, caps height with internal scroll, resets on clear & send, and keeps + and Send inside bottom-right without Think/Search',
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

        await tester.tap(find.text('ASK AI'));
        await tester.pumpAndSettle();

        final composerFinder = find.byKey(
          const ValueKey('ask-ai-composer-card'),
        );
        final inputFinder = find.byKey(const ValueKey('ask-ai-message-input'));
        final attachFinder = find.byKey(const ValueKey('ask-ai-attach-btn'));
        final sendFinder = find.byKey(const ValueKey('ask-ai-send-btn'));

        expect(composerFinder, findsOneWidget);
        expect(inputFinder, findsOneWidget);
        expect(attachFinder, findsOneWidget);
        expect(sendFinder, findsOneWidget);

        // No Think or Search buttons in the composer.
        expect(find.text('Think'), findsNothing);
        expect(find.text('Search'), findsNothing);

        // Multi-line TextField configuration (1 to 5 lines).
        final textField = tester.widget<TextField>(inputFinder);
        expect(textField.minLines, 1);
        expect(textField.maxLines, 5);
        expect(textField.keyboardType, TextInputType.multiline);
        expect(textField.textInputAction, TextInputAction.newline);

        // Verify Upload (+) and Send are inside the composer card at bottom-right,
        // with Upload (+) strictly to the left of Send.
        final composerRect = tester.getRect(composerFinder);
        final inputRect = tester.getRect(inputFinder);
        final attachRect = tester.getRect(attachFinder);
        final sendRect = tester.getRect(sendFinder);

        expect(attachRect.left, greaterThanOrEqualTo(composerRect.left));
        expect(attachRect.right, lessThanOrEqualTo(composerRect.right));
        expect(attachRect.top, greaterThanOrEqualTo(composerRect.top));
        expect(attachRect.bottom, lessThanOrEqualTo(composerRect.bottom));

        expect(sendRect.left, greaterThanOrEqualTo(composerRect.left));
        expect(sendRect.right, lessThanOrEqualTo(composerRect.right));
        expect(sendRect.top, greaterThanOrEqualTo(composerRect.top));
        expect(sendRect.bottom, lessThanOrEqualTo(composerRect.bottom));

        // Upload is left of Send, and both are below the text input row on the right half.
        expect(attachRect.right, lessThan(sendRect.left));
        expect(attachRect.top, greaterThanOrEqualTo(inputRect.bottom - 4));
        expect(sendRect.top, greaterThanOrEqualTo(inputRect.bottom - 4));
        expect(attachRect.left, greaterThan(composerRect.center.dx - 20));

        // 1-line initial height.
        final initialInputHeight = tester.getSize(inputFinder).height;
        final initialComposerHeight = tester.getSize(composerFinder).height;

        // 3 lines -> expands taller.
        await tester.enterText(inputFinder, 'Line 1\nLine 2\nLine 3');
        await tester.pumpAndSettle();
        final threeLineHeight = tester.getSize(inputFinder).height;
        expect(threeLineHeight, greaterThan(initialInputHeight));

        // 5 lines -> expands further.
        await tester.enterText(
          inputFinder,
          'Line 1\nLine 2\nLine 3\nLine 4\nLine 5',
        );
        await tester.pumpAndSettle();
        final fiveLineHeight = tester.getSize(inputFinder).height;
        expect(fiveLineHeight, greaterThan(threeLineHeight));

        // 9 lines -> capped at 5 lines (internal scroll handles overflow).
        await tester.enterText(
          inputFinder,
          'Line 1\nLine 2\nLine 3\nLine 4\nLine 5\nLine 6\nLine 7\nLine 8\nLine 9',
        );
        await tester.pumpAndSettle();
        final nineLineHeight = tester.getSize(inputFinder).height;
        expect(nineLineHeight, closeTo(fiveLineHeight, 1.0));
        expect(tester.takeException(), isNull);

        // Clearing text resets back to initial 1-line height.
        await tester.enterText(inputFinder, '');
        await tester.pumpAndSettle();
        expect(
          tester.getSize(inputFinder).height,
          closeTo(initialInputHeight, 1.0),
        );
        expect(
          tester.getSize(composerFinder).height,
          closeTo(initialComposerHeight, 1.0),
        );

        // Sending a multi-line message clears input and resets composer height.
        await tester.enterText(
          inputFinder,
          'Plan a 3-day Penang food trip\nInclude George Town heritage walks\nKeep daily budget affordable',
        );
        await tester.pumpAndSettle();
        expect(
          tester.getSize(composerFinder).height,
          greaterThan(initialComposerHeight),
        );

        await tester.tap(sendFinder);
        await tester.pumpAndSettle();

        expect(
          tester.widget<TextField>(inputFinder).controller?.text,
          isEmpty,
        );
        expect(
          tester.getSize(composerFinder).height,
          closeTo(initialComposerHeight, 1.0),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'keeps composer, image preview, Upload, and Send visible above mobile keyboard with zero overflow',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        PlanoraImagePicker.debugPickImageOverride = () async => PickedImageData(
          bytes: Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10]),
          fileName: 'menu.png',
          mimeType: 'image/png',
        );
        addTearDown(() => PlanoraImagePicker.debugPickImageOverride = null);

        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(),
            child: const PlanoraApp(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('ASK AI'));
        await tester.pumpAndSettle();

        // Attach a photo and verify preview renders inside the composer card.
        await tester.tap(find.byKey(const ValueKey('ask-ai-attach-btn')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('planora-photo-source-library')),
        );
        await tester.pumpAndSettle();

        final composerFinder = find.byKey(
          const ValueKey('ask-ai-composer-card'),
        );
        final previewFinder = find.byKey(
          const ValueKey('ask-ai-attachment-preview'),
        );
        final inputFinder = find.byKey(const ValueKey('ask-ai-message-input'));
        final attachFinder = find.byKey(const ValueKey('ask-ai-attach-btn'));
        final sendFinder = find.byKey(const ValueKey('ask-ai-send-btn'));

        expect(previewFinder, findsOneWidget);
        final composerRectBeforeKb = tester.getRect(composerFinder);
        final previewRect = tester.getRect(previewFinder);
        expect(
          previewRect.top,
          greaterThanOrEqualTo(composerRectBeforeKb.top),
        );
        expect(
          previewRect.bottom,
          lessThanOrEqualTo(composerRectBeforeKb.bottom),
        );

        // Simulate mobile soft keyboard open (300px tall) + 5 lines of wrapped text.
        tester.view.viewInsets = const FakeViewPadding(bottom: 300);
        await tester.enterText(
          inputFinder,
          'This is a long travel prompt that wraps naturally across multiple lines on a mobile phone screen so we can confirm the composer expands cleanly up to five lines without ever overflowing above the open keyboard.',
        );
        await tester.pumpAndSettle();

        final visibleBottom = 844.0 - 300.0;
        final composerRect = tester.getRect(composerFinder);
        final attachRect = tester.getRect(attachFinder);
        final sendRect = tester.getRect(sendFinder);

        expect(composerRect.top, greaterThanOrEqualTo(0));
        expect(composerRect.bottom, lessThanOrEqualTo(visibleBottom));
        expect(attachRect.bottom, lessThanOrEqualTo(visibleBottom));
        expect(sendRect.bottom, lessThanOrEqualTo(visibleBottom));
        expect(tester.takeException(), isNull);
      },
    );
  });
}
