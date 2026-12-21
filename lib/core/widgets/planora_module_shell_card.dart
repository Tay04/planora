import 'package:material_ui/material_ui.dart';
import '../theme/planora_colors.dart';
import '../theme/planora_tokens.dart';
import '../theme/planora_typography.dart';
import 'planora_card.dart';
import 'planora_status_tag.dart';

/// Honest Phase 0 module placeholder card explaining what arrives in upcoming phases.
class PlanoraModuleShellCard extends StatelessWidget {
  const PlanoraModuleShellCard({
    super.key,
    required this.icon,
    required this.title,
    required this.description,
    required this.phaseLabel,
    this.highlights = const [],
    this.action,
  });

  final IconData icon;
  final String title;
  final String description;
  final String phaseLabel;
  final List<String> highlights;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return PlanoraCard(
      padding: const EdgeInsets.all(PlanoraSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: const BoxDecoration(
                  color: PlanoraColors.accentSoft,
                  borderRadius: PlanoraRadii.mdBorder,
                ),
                child: Icon(icon, size: 20, color: PlanoraColors.accentInk),
              ),
              PlanoraStatusTag(label: phaseLabel, tone: PlanoraTagTone.sage),
            ],
          ),
          const SizedBox(height: PlanoraSpacing.md),
          Text(title, style: PlanoraTypography.headlineMedium),
          const SizedBox(height: PlanoraSpacing.xs),
          Text(description, style: PlanoraTypography.bodySmall),
          if (highlights.isNotEmpty) ...[
            const SizedBox(height: PlanoraSpacing.md),
            const Divider(),
            const SizedBox(height: PlanoraSpacing.sm),
            Wrap(
              spacing: PlanoraSpacing.xs,
              runSpacing: PlanoraSpacing.xs,
              children: highlights
                  .map((h) => PlanoraStatusTag(label: h, tone: PlanoraTagTone.neutral))
                  .toList(),
            ),
          ],
          if (action != null) ...[
            const SizedBox(height: PlanoraSpacing.md),
            action!,
          ],
        ],
      ),
    );
  }
}
