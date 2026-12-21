import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import '../theme/planora_colors.dart';
import '../theme/planora_tokens.dart';
import '../theme/planora_typography.dart';
import '../utils/planora_image_picker.dart';
import 'animated_navigation_arrow.dart';

/// Unified Planora photo picker bottom sheet offering **Photo Library** and
/// **Take Photo** (dismissible via drag handle, tapping outside, or system Back).
///
/// IMPORTANT for iPhone Safari (Flutter Web):
/// Invokes `PlanoraImagePicker.pickFromSource(...)` **synchronously inside the
/// user's tap handler** before closing the bottom sheet so WebKit preserves
/// transient user activation for `<input type="file">` and `<input capture>`.
Future<PickedImageData?> showPlanoraImageSourceSheet(
  BuildContext context, {
  String title = 'Add Photo',
  String? subtitle,
}) async {
  Future<PickedImageData?>? pendingPick;
  var optionChosen = false;

  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isDismissible: true,
    enableDrag: true,
    backgroundColor: PlanoraColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetCtx) => SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: PlanoraColors.borderStrong,
                  borderRadius: PlanoraRadii.pillBorder,
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              style: PlanoraTypography.headlineMedium.copyWith(fontSize: 18),
            ),
            if (subtitle != null && subtitle.trim().isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(subtitle, style: PlanoraTypography.bodySmall),
            ],
            const SizedBox(height: 12),
            _SourceOptionTile(
              key: const ValueKey('planora-photo-source-library'),
              icon: LucideIcons.images,
              title: 'Photo Library',
              subtitle: 'Choose an existing photo from your device',
              onTap: () {
                if (optionChosen) return;
                optionChosen = true;
                // Trigger synchronously inside the tap gesture for iOS Safari!
                pendingPick = PlanoraImagePicker.pickFromSource(
                  PlanoraImageSource.photoLibrary,
                );
                Navigator.of(sheetCtx).pop();
              },
            ),
            const SizedBox(height: 8),
            _SourceOptionTile(
              key: const ValueKey('planora-photo-source-camera'),
              icon: LucideIcons.camera,
              title: 'Take Photo',
              subtitle: 'Open your camera to capture a new photo',
              onTap: () {
                if (optionChosen) return;
                optionChosen = true;
                // Trigger synchronously inside the tap gesture for iOS Safari!
                pendingPick = PlanoraImagePicker.pickFromSource(
                  PlanoraImageSource.camera,
                );
                Navigator.of(sheetCtx).pop();
              },
            ),
          ],
        ),
      ),
    ),
  );

  final future = pendingPick;
  pendingPick = null;
  if (future == null) return null;
  final picked = PlanoraImagePicker.sanitizePickedImage(await future);
  if (picked == null) return null;
  final err = PlanoraImagePicker.validateImage(picked);
  if (err != null) {
    throw Exception(err);
  }
  return picked;
}

class _SourceOptionTile extends StatelessWidget {
  const _SourceOptionTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return NavigationArrowInteraction(
      child: Material(
        color: PlanoraColors.surfaceSecondary,
        borderRadius: PlanoraRadii.mdBorder,
        child: InkWell(
          borderRadius: PlanoraRadii.mdBorder,
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: PlanoraRadii.mdBorder,
              border: Border.all(color: PlanoraColors.border),
            ),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: PlanoraColors.accentSoft,
                    borderRadius: PlanoraRadii.smBorder,
                    border: Border.all(color: PlanoraColors.accentBorder),
                  ),
                  child: Icon(
                    icon,
                    size: 18,
                    color: PlanoraColors.accentInk,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: PlanoraTypography.titleSmall),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: PlanoraTypography.bodySmall.copyWith(fontSize: 12),
                      ),
                    ],
                  ),
                ),
                const AnimatedNavigationArrow(
                  icon: LucideIcons.chevronRight,
                  size: 16,
                  color: PlanoraColors.inkMuted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
