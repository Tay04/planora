import 'package:material_ui/material_ui.dart';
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
    this.focusNode,
    this.prefixIcon,
    this.errorText,
    this.hasErrorHighlight = false,
    this.enabled = true,
    this.keyboardType,
    this.textInputAction,
    this.onChanged,
    this.onSubmitted,
  });

  final String label;
  final String? hintText;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final IconData? prefixIcon;
  final String? errorText;
  final bool hasErrorHighlight;
  final bool enabled;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final isError = errorText != null || hasErrorHighlight;
    const dangerBorder = OutlineInputBorder(
      borderRadius: PlanoraRadii.mdBorder,
      borderSide: BorderSide(
        color: PlanoraColors.danger,
        width: PlanoraStrokes.emphasis,
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label.toUpperCase(), style: PlanoraTypography.monoKicker),
        const SizedBox(height: PlanoraSpacing.xs),
        TextField(
          controller: controller,
          focusNode: focusNode,
          enabled: enabled,
          keyboardType: keyboardType,
          textInputAction: textInputAction,
          onChanged: onChanged,
          onSubmitted: onSubmitted,
          style: PlanoraTypography.bodyMedium,
          decoration: InputDecoration(
            hintText: hintText,
            errorText: errorText,
            errorMaxLines: 2,
            fillColor: isError
                ? PlanoraColors.dangerSoft
                : PlanoraColors.surfaceSecondary,
            enabledBorder: hasErrorHighlight && errorText == null
                ? dangerBorder
                : null,
            focusedBorder: hasErrorHighlight && errorText == null
                ? dangerBorder
                : null,
            prefixIcon: prefixIcon != null
                ? Icon(
                    prefixIcon,
                    size: 18,
                    color: isError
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
