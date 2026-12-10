import 'package:flutter/material.dart';
import '../theme/planora_colors.dart';
import '../theme/planora_tokens.dart';
import '../theme/planora_typography.dart';

/// Unified text field adhering to Planora A+B+D tokens and accessible error states.
class PlanoraTextField extends StatelessWidget {
  const PlanoraTextField({
    super.key,
    required this.label,
    this.hintText,
    this.controller,
    this.prefixIcon,
    this.errorText,
    this.enabled = true,
    this.onChanged,
  });

  final String label;
  final String? hintText;
  final TextEditingController? controller;
  final IconData? prefixIcon;
  final String? errorText;
  final bool enabled;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label.toUpperCase(), style: PlanoraTypography.monoKicker),
        const SizedBox(height: PlanoraSpacing.xs),
        TextField(
          controller: controller,
          enabled: enabled,
          onChanged: onChanged,
          style: PlanoraTypography.bodyMedium,
          decoration: InputDecoration(
            hintText: hintText,
            errorText: errorText,
            fillColor: errorText != null
                ? PlanoraColors.dangerSoft
                : PlanoraColors.surfaceSecondary,
            prefixIcon: prefixIcon != null
                ? Icon(
                    prefixIcon,
                    size: 18,
                    color: errorText != null
                        ? PlanoraColors.danger
                        : PlanoraColors.inkMuted,
                  )
                : null,
          ),
        ),
      ],
    );
  }
}
