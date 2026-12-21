import 'package:material_ui/material_ui.dart';
import '../theme/planora_assets.dart';
import '../theme/planora_colors.dart';
import '../theme/planora_tokens.dart';
import '../../features/plan_hub/domain/trip_models.dart';

/// Displays a trip's latest saved custom Cover Photo (`trip.coverPhotoUrl`),
/// falling back cleanly to the default destination asset only when no cover
/// is set or when the network image fails to load.
class PlanoraTripCoverThumb extends StatelessWidget {
  const PlanoraTripCoverThumb({
    super.key,
    required this.trip,
    this.size = 38,
    this.borderRadius = PlanoraRadii.smBorder,
    this.placeholderBackground = PlanoraColors.accentSoft,
    this.placeholderPadding = const EdgeInsets.all(5),
  });

  final Trip trip;
  final double size;
  final BorderRadius borderRadius;
  final Color placeholderBackground;
  final EdgeInsetsGeometry placeholderPadding;

  @override
  Widget build(BuildContext context) {
    final customCover = trip.coverPhotoUrl?.trim();
    final hasCustomCover = customCover != null && customCover.isNotEmpty;

    Widget fallback() {
      return Container(
        width: size,
        height: size,
        padding: placeholderPadding,
        decoration: BoxDecoration(
          color: placeholderBackground,
          borderRadius: borderRadius,
        ),
        child: Image.asset(
          PlanoraAssets.tripThumbnailAsset(
            trip.title,
            trip.destination.city,
          ),
          fit: BoxFit.contain,
        ),
      );
    }

    if (!hasCustomCover) return fallback();

    return ClipRRect(
      borderRadius: borderRadius,
      child: SizedBox(
        width: size,
        height: size,
        child: Image.network(
          customCover,
          key: ValueKey('trip-cover-thumb-${trip.id}-$customCover'),
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => fallback(),
        ),
      ),
    );
  }
}
