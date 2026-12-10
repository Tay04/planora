import 'dart:convert';
import 'dart:typed_data';

import 'planora_image_picker_io.dart'
    if (dart.library.js_interop) 'planora_image_picker_web.dart' as impl;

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

/// Cross-platform image picker with zero Windows C++ plugin symlink issues:
/// - Flutter Web: native HTML `<input type="file" accept="image/*">`
/// - Android: native `Intent.ACTION_GET_CONTENT` via MethodChannel
abstract final class PlanoraImagePicker {
  static Future<PickedImageData?> pickImage() => impl.pickImagePlatform();

  /// Deterministic tiny 1x1 PNG sample used strictly when the user clicks
  /// "Try Sample Receipt" or "Try Sample Menu" in Offline Demo / AI Mock Mode.
  static PickedImageData sampleDemoImage(String fileName) {
    final bytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+X2dIAAAAASUVORK5CYII=',
    );
    return PickedImageData(
      bytes: bytes,
      mimeType: 'image/png',
      fileName: fileName,
    );
  }
}
