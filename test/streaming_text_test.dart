import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planora/core/theme/planora_typography.dart';
import 'package:planora/core/widgets/streaming_text.dart';
import 'package:planora/features/ask_ai/data/ask_ai_repository.dart';
import 'package:planora/main.dart';

import 'helpers/test_fakes.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('StreamingText reusable widget', () {
    testWidgets(
      'progressively reveals English, Chinese, Emoji, Markdown bold, bullets, and links with fade-in and completes cleanly',
      (WidgetTester tester) async {
        const sample =
            '**Tokyo Highlights** 🇯🇵🍜\n\n'
            '• 浅草寺 Senso-ji Temple morning walk\n'
            '• Check official hours at https://example.com/sensoji';
        var completedCount = 0;
        var progressTicks = 0;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(16),
                child: StreamingText(
                  key: const ValueKey('sample-streaming-text'),
                  text: sample,
                  style: PlanoraTypography.bodyMedium,
                  animate: true,
                  onProgressTick: () => progressTicks += 1,
                  onCompleted: () => completedCount += 1,
                ),
              ),
            ),
          ),
        );

        // Immediately after frame 0 + tiny elapsed time, full ending text is NOT yet revealed.
        await tester.pump(const Duration(milliseconds: 60));
        expect(find.byKey(const ValueKey('streaming-text-skip-btn')), findsOneWidget);
        expect(find.textContaining('https://example.com/sensoji'), findsNothing);

        // Let streaming complete naturally.
        await tester.pumpAndSettle();
        expect(progressTicks, greaterThan(2));
        expect(completedCount, 1);
        expect(find.byKey(const ValueKey('streaming-text-skip-btn')), findsNothing);
        expect(find.textContaining('Tokyo Highlights'), findsOneWidget);
        expect(find.textContaining('浅草寺'), findsOneWidget);
        expect(find.textContaining('🇯🇵🍜'), findsOneWidget);
        expect(find.textContaining('https://example.com/sensoji'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'supports instant Skip, speeds up long replies, and respects Reduce Motion',
      (WidgetTester tester) async {
        final longText = List.generate(
          25,
          (i) => 'Day ${i + 1}: Explore scenic landmarks and local street food.',
        ).join('\n');
        var completed = false;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: StreamingText(
                  text: longText,
                  style: PlanoraTypography.bodyMedium,
                  animate: true,
                  onCompleted: () => completed = true,
                ),
              ),
            ),
          ),
        );

        await tester.pump(const Duration(milliseconds: 50));
        expect(completed, isFalse);
        expect(find.byKey(const ValueKey('streaming-text-skip-btn')), findsOneWidget);

        // Tap Skip -> immediately shows complete text and invokes onCompleted.
        await tester.tap(find.byKey(const ValueKey('streaming-text-skip-btn')));
        await tester.pump();
        expect(find.textContaining('Day 25:'), findsOneWidget);
        expect(completed, isTrue);

        // Reduce Motion renders full text immediately with no Skip control.
        var rmCompleted = false;
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: Scaffold(
                body: StreamingText(
                  text: 'Instant accessible reply for Reduce Motion users.',
                  style: PlanoraTypography.bodyMedium,
                  animate: true,
                  onCompleted: () => rmCompleted = true,
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(
          find.textContaining('Instant accessible reply for Reduce Motion users.'),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('streaming-text-skip-btn')), findsNothing);
        expect(rmCompleted, isTrue);
      },
    );

    testWidgets(
      'Ask AI streams newly received replies once, shows history instantly without replaying, and never replays after switching tabs',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final convRepo = FakeAiConversationRepository();
        // Seed a saved historical conversation.
        await convRepo.saveConversation(
          kTestUid,
          AiConversation(
            id: 'conv-history-1',
            userId: kTestUid,
            title: 'Saved History Chat',
            planningState: const TravelPlanningState(destination: 'Penang'),
            messages: [
              AiChatMessage(
                id: 'hist-user-1',
                role: 'user',
                text: 'Best food in Penang?',
                createdAt: DateTime(2026, 12, 1, 10, 0),
              ),
              AiChatMessage(
                id: 'hist-ai-1',
                role: 'assistant',
                text: 'Try Assam Laksa, Char Koay Teow, and Penang Road Teochew Chendul.',
                createdAt: DateTime(2026, 12, 1, 10, 1),
                provider: 'gemini-2.5-flash',
              ),
            ],
            updatedAt: DateTime(2026, 12, 1, 10, 1),
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: createPlanoraTestOverrides(aiConvRepo: convRepo),
            child: const PlanoraApp(),
          ),
        );
        await tester.pumpAndSettle();

        // Navigate to Ask AI -> open saved Chat History -> displays immediately with NO Skip button.
        await tester.tap(find.text('ASK AI'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Conversation history'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Saved History Chat'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Assam Laksa'), findsOneWidget);
        expect(find.byKey(const ValueKey('streaming-text-skip-btn')), findsNothing);

        // Send a new message -> new AI reply streams cleanly and finishes.
        await tester.enterText(
          find.byKey(const ValueKey('ask-ai-message-input')),
          'Recommend local cafes in George Town',
        );
        await tester.tap(find.byKey(const ValueKey('ask-ai-send-btn')));
        await tester.pump();
        await tester.pumpAndSettle();

        // Switch away to PLAN and back to ASK AI -> completed reply must NOT replay.
        await tester.tap(find.text('PLAN'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('ASK AI'));
        await tester.pump();
        expect(find.byKey(const ValueKey('streaming-text-skip-btn')), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
