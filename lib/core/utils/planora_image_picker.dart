import 'dart:convert';
import 'package:flutter/foundation.dart';

import 'planora_image_picker_io.dart'
    if (dart.library.js_interop) 'planora_image_picker_web.dart' as impl;

enum PlanoraCameraErrorType {
  permissionDenied,
  cameraUnavailable,
  captureFailed,
}

class PlanoraCameraException implements Exception {
  const PlanoraCameraException(this.type, this.message);

  final PlanoraCameraErrorType type;
  final String message;

  @override
  String toString() => message;
}

/// Source chosen by the user in the unified Planora photo picker sheet.
enum PlanoraImageSource {
  photoLibrary,
  camera,
}

/// Picked image payload shared across Android, iOS, and Flutter Web.
class PickedImageData {
  const PickedImageData({
    required this.bytes,
    required this.mimeType,
    required this.fileName,
  });

  final Uint8List bytes;
  final String mimeType;
  final String fileName;

  String get base64Data => base64Encode(bytes);
}

/// Unified cross-platform image & camera picker:
/// - Flutter Web (iPhone Safari, Android Chrome, Desktop): DOM-attached
///   `<input type="file" accept="image/*">` (with `capture="environment"` for
///   Take Photo), invoked synchronously inside the user tap gesture, with
///   browser-native `<canvas>` HEIC/HEIF→JPEG transcoding, EXIF orientation
///   normalization, and max-dimension resizing so CanvasKit `Image.memory()`
///   and Cloudinary uploads succeed reliably on iPhone Safari.
/// - Native iOS & Android: `image_picker` (`XFile.readAsBytes()` with
///   compression & native permissions) with MethodChannel fallback.
abstract final class PlanoraImagePicker {
  static const int maxBytes = 8 * 1024 * 1024;
  static const int maxWebDimensionPx = 1600;
  static const Set<String> supportedMimeTypes = {
    'image/jpeg',
    'image/jpg',
    'image/png',
    'image/webp',
    'image/heic',
    'image/heif',
  };

  /// Optional test-only hooks for deterministic widget tests.
  @visibleForTesting
  static Future<PickedImageData?> Function()? debugPickImageOverride;

  @visibleForTesting
  static Future<PickedImageData?> Function()? debugCaptureImageOverride;

  static Future<PickedImageData?> pickFromSource(PlanoraImageSource source) {
    return switch (source) {
      PlanoraImageSource.photoLibrary => pickImage(),
      PlanoraImageSource.camera => captureImage(),
    };
  }

  static Future<PickedImageData?> pickImage() {
    if (debugPickImageOverride != null) {
      return debugPickImageOverride!();
    }
    return impl.pickImagePlatform();
  }

  static Future<PickedImageData?> captureImage() {
    if (debugCaptureImageOverride != null) {
      return debugCaptureImageOverride!();
    }
    return impl.captureImagePlatform();
  }

  /// Validates that an image is non-empty, <= 8 MB, and a supported format.
  static String? validateImage(PickedImageData image) {
    if (image.bytes.isEmpty) {
      return 'Selected image is empty. Please choose another photo.';
    }
    if (image.bytes.length > maxBytes) {
      return 'Please select an image smaller than 8 MB.';
    }
    final mime = image.mimeType.trim().toLowerCase();
    if (mime.isNotEmpty && !supportedMimeTypes.contains(mime)) {
      return 'Unsupported file format. Please choose a JPEG, PNG, or WebP image.';
    }
    return null;
  }
}
