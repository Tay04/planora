import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../theme/planora_colors.dart';
import '../theme/planora_tokens.dart';
import '../theme/planora_typography.dart';
import '../utils/planora_image_picker.dart';
import 'planora_button.dart';

/// Captures a photo via device camera on mobile (with graceful permission-denied
/// and Web file-upload fallbacks), then presents an interactive preview modal
/// with **Retake** and **Use Photo** actions before returning the confirmed photo.
Future<PickedImageData?> captureOrUploadPhotoWithReview(
  BuildContext context, {
  required String title,
  String subtitle = 'Review your photo before continuing.',
  String uploadFallbackLabel = 'Upload Photo Instead',
}) async {
  bool usedGalleryFallback = kIsWeb;

  Future<PickedImageData?> acquirePhoto() async {
    if (usedGalleryFallback) {
      return PlanoraImagePicker.pickImage();
    }
    try {
      return await PlanoraImagePicker.captureImage();
    } on PlanoraCameraException catch (e) {
      if (!context.mounted) return null;
      if (e.type == PlanoraCameraErrorType.cameraUnavailable) {
        usedGalleryFallback = true;
        return PlanoraImagePicker.pickImage();
      }
      // Permission denied or capture failed -> show clear English notice with
      // direct fallback to Photo Gallery / file upload.
      final chooseUpload = await showDialog<bool>(
        context: context,
        useRootNavigator: true,
        builder: (dialogCtx) => AlertDialog(
          backgroundColor: PlanoraColors.surface,
          shape: const RoundedRectangleBorder(
            borderRadius: PlanoraRadii.cardBorder,
            side: BorderSide(color: PlanoraColors.border),
          ),
          title: Row(
            children: [
              const Icon(
                LucideIcons.cameraOff,
                size: 20,
                color: PlanoraColors.ochreInk,
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text('Camera Access Unavailable'),
              ),
              IconButton(
                tooltip: 'Close',
                icon: const Icon(LucideIcons.x, size: 18),
                onPressed: () => Navigator.of(dialogCtx).pop(false),
              ),
            ],
          ),
          content: Text(
            e.message,
            style: PlanoraTypography.bodyMedium,
          ),
          actions: [
            PlanoraButton(
              key: const ValueKey('camera-fallback-upload-btn'),
              label: uploadFallbackLabel,
              icon: LucideIcons.imagePlus,
              variant: PlanoraButtonVariant.primary,
              compact: true,
              onPressed: () => Navigator.of(dialogCtx).pop(true),
            ),
          ],
        ),
      );
      if (chooseUpload == true && context.mounted) {
        usedGalleryFallback = true;
        return PlanoraImagePicker.pickImage();
      }
      return null;
    }
  }

  final messenger = ScaffoldMessenger.maybeOf(context);
  PickedImageData? current;
  try {
    current = await acquirePhoto();
  } catch (e) {
    messenger?.showSnackBar(
      SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
    );
    return null;
  }

  if (current == null || !context.mounted) return null;

  final validationErr = PlanoraImagePicker.validateImage(current);
  if (validationErr != null) {
    messenger?.showSnackBar(
      SnackBar(content: Text(validationErr)),
    );
    return null;
  }

  while (current != null) {
    if (!context.mounted) return null;
    final photoToShow = current;
    final action = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: PlanoraColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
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
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: PlanoraTypography.headlineMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    icon: const Icon(LucideIcons.x, size: 18),
                    onPressed: () => Navigator.of(sheetCtx).pop('cancel'),
                  ),
                ],
              ),
              Text(subtitle, style: PlanoraTypography.bodySmall),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: PlanoraRadii.cardBorder,
                child: Container(
                  constraints: const BoxConstraints(maxHeight: 300),
                  color: PlanoraColors.surfaceSecondary,
                  alignment: Alignment.center,
                  child: Image.memory(
                    photoToShow.bytes,
                    key: const ValueKey('camera-review-preview-img'),
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => const Padding(
                      padding: EdgeInsets.all(24),
                      child: Icon(
                        LucideIcons.image,
                        size: 42,
                        color: PlanoraColors.inkMuted,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: PlanoraButton(
                      key: const ValueKey('camera-review-retake-btn'),
                      label: 'Retake',
                      icon: LucideIcons.rotateCcw,
                      variant: PlanoraButtonVariant.secondary,
                      onPressed: () => Navigator.of(sheetCtx).pop('retake'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: PlanoraButton(
                      key: const ValueKey('camera-review-use-photo-btn'),
                      label: 'Use Photo',
                      icon: LucideIcons.check,
                      variant: PlanoraButtonVariant.primary,
                      onPressed: () => Navigator.of(sheetCtx).pop('use'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    if (action == 'use') return photoToShow;
    if (action != 'retake') return null;

    try {
      current = await acquirePhoto();
    } catch (e) {
      messenger?.showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
      return null;
    }
    if (current != null) {
      final err = PlanoraImagePicker.validateImage(current);
      if (err != null) {
        messenger?.showSnackBar(
          SnackBar(content: Text(err)),
        );
        return null;
      }
    }
  }
  return null;
}
