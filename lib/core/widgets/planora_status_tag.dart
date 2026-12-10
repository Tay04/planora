import 'package:flutter/material.dart';
import '../theme/planora_colors.dart';
import '../theme/planora_tokens.dart';
import '../theme/planora_typography.dart';

enum PlanoraTagTone { coral, sage, neutral, ochre, danger }

/// Compact 6dp monospace status badge (e.g., BOOKED, NOW, ACTIVE, DEMO).
class PlanoraStatusTag extends StatelessWidget {
  const PlanoraStatusTag({
    super.key,
    required this.label,
    this.tone = PlanoraTagTone.coral,
    this.icon,
  });

  final String label;
  final PlanoraTagTone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final (bg, fg, border) = switch (tone) {
      PlanoraTagTone.coral => (
          PlanoraColors.accentSoft,
          PlanoraColors.accentInk,
          PlanoraColors.accentBorder,
        ),
      PlanoraTagTone.sage => (
          PlanoraColors.sageSoft,
          PlanoraColors.sageInk,
          Colors.transparent,
        ),
      PlanoraTagTone.neutral => (
          PlanoraColors.surfaceSecondary,
          PlanoraColors.inkSecondary,
          Colors.transparent,
        ),
      PlanoraTagTone.ochre => (
          PlanoraColors.ochreSoft,
          PlanoraColors.ochreInk,
          Colors.transparent,
        ),
      PlanoraTagTone.danger => (
          PlanoraColors.dangerSoft,
          PlanoraColors.danger,
          PlanoraColors.danger.withValues(alpha: 0.35),
        ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: PlanoraRadii.tagBorder,
        border: border == Colors.transparent
            ? null
            : Border.all(color: border, width: PlanoraStrokes.hairline),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 11, color: fg),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: PlanoraTypography.monoTag.copyWith(color: fg),
            ),
          ),
        ],
      ),
    );
  }
}
