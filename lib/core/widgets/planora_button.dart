import 'package:flutter/material.dart';
import '../theme/planora_colors.dart';
import '../theme/planora_tokens.dart';
import '../theme/planora_typography.dart';

enum PlanoraButtonVariant { primary, accent, softAccent, secondary, ghost }

/// Reusable Planora button covering all 6 design states:
/// Default, Pressed, Selected, Disabled, Loading, and Error.
class PlanoraButton extends StatelessWidget {
  const PlanoraButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = PlanoraButtonVariant.primary,
    this.icon,
    this.isLoading = false,
    this.isSelected = false,
    this.hasError = false,
    this.fullWidth = false,
    this.compact = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final PlanoraButtonVariant variant;
  final IconData? icon;
  final bool isLoading;
  final bool isSelected;
  final bool hasError;
  final bool fullWidth;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final isDisabled = onPressed == null || isLoading;

    Color bg;
    Color fg;
    Color border = Colors.transparent;

    if (hasError) {
      bg = PlanoraColors.dangerSoft;
      fg = PlanoraColors.danger;
      border = PlanoraColors.danger;
    } else if (isSelected) {
      bg = PlanoraColors.accentSoft;
      fg = PlanoraColors.accentInk;
      border = PlanoraColors.accent;
    } else {
      switch (variant) {
        case PlanoraButtonVariant.primary:
          bg = PlanoraColors.ctaDark;
          fg = PlanoraColors.ctaDarkInk;
        case PlanoraButtonVariant.accent:
          bg = PlanoraColors.accent;
          fg = Colors.white;
        case PlanoraButtonVariant.softAccent:
          bg = PlanoraColors.accentSoft;
          fg = PlanoraColors.accentInk;
          border = PlanoraColors.accentBorder;
        case PlanoraButtonVariant.secondary:
          bg = PlanoraColors.surfaceSecondary;
          fg = PlanoraColors.inkPrimary;
          border = PlanoraColors.borderStrong;
        case PlanoraButtonVariant.ghost:
          bg = Colors.transparent;
          fg = PlanoraColors.inkPrimary;
      }
    }

    final buttonContent = Row(
      mainAxisSize: fullWidth ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (isLoading) ...[
          SizedBox(
            width: 15,
            height: 15,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              valueColor: AlwaysStoppedAnimation<Color>(fg),
            ),
          ),
          const SizedBox(width: 8),
        ] else if (icon != null) ...[
          Icon(icon, size: compact ? 15 : 17, color: fg),
          const SizedBox(width: 7),
        ],
        Flexible(
          child: Text(
            label,
            overflow: TextOverflow.ellipsis,
            maxLines: 1,
            style: PlanoraTypography.labelLarge.copyWith(
              color: fg,
              fontSize: compact ? 12.5 : 13.5,
            ),
          ),
        ),
      ],
    );

    return Opacity(
      opacity: isDisabled && !isLoading ? 0.45 : 1.0,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: compact ? 38 : 44,
          minWidth: fullWidth ? double.infinity : 0,
        ),
        child: Material(
          color: bg,
          shape: RoundedRectangleBorder(
            borderRadius: PlanoraRadii.mdBorder,
            side: border == Colors.transparent
                ? BorderSide.none
                : BorderSide(
                    color: border,
                    width: isSelected || hasError
                        ? PlanoraStrokes.emphasis
                        : PlanoraStrokes.hairline,
                  ),
          ),
          child: InkWell(
            onTap: isDisabled ? null : onPressed,
            borderRadius: PlanoraRadii.mdBorder,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 12 : 16,
                vertical: compact ? 8 : 11,
              ),
              child: buttonContent,
            ),
          ),
        ),
      ),
    );
  }
}
