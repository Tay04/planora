import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/responsive/planora_breakpoints.dart';
import '../../core/theme/planora_tokens.dart';
import '../../core/theme/planora_typography.dart';
import '../../core/widgets/planora_module_shell_card.dart';

/// Phase 0 Ask AI Shell — adapts to persistent history sidebar + workspace on Web.
class AskAiShellScreen extends StatelessWidget {
  const AskAiShellScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final pad = context.horizontalPadding;
    final historyPane = const PlanoraModuleShellCard(
      icon: LucideIcons.history,
      title: 'Conversation Threads',
      description:
          'Trip-linked AI threads stored under Cloud Firestore subcollections so companions share context cleanly.',
      phaseLabel: 'PHASE 2',
      highlights: ['Thread History', 'Travel Preferences Injection'],
    );
    final chatPane = const PlanoraModuleShellCard(
      icon: LucideIcons.sparkles,
      title: 'Planora AI Travel Companion',
      description:
          'Powered by Google Gemini 2.5 Flash (@google/genai) with Zod JSON schema validation, Geoapify coordinate grounding, and automatic Groq fallback.',
      phaseLabel: 'PHASE 2 + 4',
      highlights: [
        'Gemini 2.5 Flash',
        'Groq Fallback',
        'Structured Route Card',
        'Receipt OCR (Phase 4)',
      ],
    );

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(pad, PlanoraSpacing.md, pad, 32),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1120),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Ask AI', style: PlanoraTypography.headlineLarge),
              const SizedBox(height: 4),
              Text(
                'Server-side AI itinerary generation and fallback orchestration arrive in Phase 2.',
                style: PlanoraTypography.bodySmall,
              ),
              const SizedBox(height: PlanoraSpacing.md),
              if (context.isExpanded)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(width: 300, child: historyPane),
                    const SizedBox(width: PlanoraSpacing.md),
                    Expanded(child: chatPane),
                  ],
                )
              else ...[
                chatPane,
                const SizedBox(height: PlanoraSpacing.sm),
                historyPane,
              ],
            ],
          ),
        ),
      ),
    );
  }
}
