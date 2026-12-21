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

  static Future<PickedImageData?> pickImage() async {
    final picked = debugPickImageOverride != null
        ? await debugPickImageOverride!()
        : await impl.pickImagePlatform();
    return sanitizePickedImage(picked);
  }

  static Future<PickedImageData?> captureImage() async {
    final picked = debugCaptureImageOverride != null
        ? await debugCaptureImageOverride!()
        : await impl.captureImagePlatform();
    return sanitizePickedImage(picked);
  }

  /// Normalizes empty / cancelled picker results to `null` so no caller ever
  /// receives a 0-byte or stale selection.
  static PickedImageData? sanitizePickedImage(PickedImageData? image) {
    if (image == null || image.bytes.isEmpty) return null;
    return image;
  }

  /// Validates raw HTML `<input type="file">` state on Web (especially iPhone
  /// Safari PHPicker). Returns `false` when the user deselected all items
  /// ("0 Items Selected"), cancelled, or WebKit left a 0-byte / empty-value
  /// ghost reference.
  static bool isValidWebSelection({
    required int fileCount,
    required int? firstFileSize,
    required String inputValue,
  }) {
    if (fileCount <= 0) return false;
    if (firstFileSize == null || firstFileSize <= 0) return false;
    if (inputValue.trim().isEmpty) return false;
    return true;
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
