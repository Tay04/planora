import 'package:material_ui/material_ui.dart';
import '../theme/planora_colors.dart';
import '../theme/planora_tokens.dart';

/// Structure A signature 12-segment progress strip used on itinerary & route cards.
class PlanoraSegmentedBar extends StatelessWidget {
  const PlanoraSegmentedBar({
    super.key,
    this.totalSegments = 12,
    required this.completedSegments,
    this.activeSegments = 0,
  });

  final int totalSegments;
  final int completedSegments;
  final int activeSegments;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: List.generate(totalSegments, (index) {
        final Color color;
        if (index < completedSegments) {
          color = PlanoraColors.sage;
        } else if (index < completedSegments + activeSegments) {
          color = PlanoraColors.accent;
        } else {
          color = PlanoraColors.surfaceTertiary;
        }

        return Expanded(
          child: Container(
            height: 4,
            margin: EdgeInsets.only(right: index == totalSegments - 1 ? 0 : 4),
            decoration: BoxDecoration(
              color: color,
              borderRadius: PlanoraRadii.pillBorder,
            ),
          ),
        );
      }),
    );
  }
}
