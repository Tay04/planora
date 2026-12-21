import 'package:material_ui/material_ui.dart';
import '../theme/planora_colors.dart';
import '../theme/planora_tokens.dart';
import 'animated_navigation_arrow.dart';

/// Base warm paper card implementing Structure A hairline framing & Palette B depth.
class PlanoraCard extends StatelessWidget {
  const PlanoraCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(PlanoraSpacing.md),
    this.onTap,
    this.selected = false,
    this.backgroundColor,
    this.borderColor,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final bool selected;
  final Color? backgroundColor;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    final bg = backgroundColor ??
        (selected ? PlanoraColors.accentSoft : PlanoraColors.surface);
    final stroke = borderColor ??
        (selected ? PlanoraColors.accentBorder : PlanoraColors.border);

    return AnimatedContainer(
      duration: PlanoraDurations.fast,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: PlanoraRadii.cardBorder,
        border: Border.all(
          color: stroke,
          width: selected ? PlanoraStrokes.emphasis : PlanoraStrokes.hairline,
        ),
        boxShadow: PlanoraShadows.card,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: PlanoraRadii.cardBorder,
        child: onTap != null
            ? NavigationArrowInteraction(
                enabled: true,
                child: InkWell(
                  onTap: onTap,
                  borderRadius: PlanoraRadii.cardBorder,
                  child: Padding(padding: padding, child: child),
                ),
              )
            : Padding(padding: padding, child: child),
      ),
    );
  }
}
