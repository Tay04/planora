import 'package:flutter/services.dart';
import 'planora_image_picker.dart';

const _channel = MethodChannel('planora/media_picker');

/// Native Android / iOS image picker invoked over a lightweight MethodChannel.
Future<PickedImageData?> pickImagePlatform() async {
  try {
    final result = await _channel.invokeMapMethod<String, dynamic>('pickImage');
    if (result == null) return null;
    final bytes = result['bytes'];
    if (bytes is! Uint8List || bytes.isEmpty) return null;
    return PickedImageData(
      bytes: bytes,
      mimeType: (result['mimeType'] as String?) ?? 'image/jpeg',
      fileName: (result['fileName'] as String?) ?? 'photo.jpg',
    );
  } on MissingPluginException {
    return null;
  } on PlatformException {
    return null;
  }
}
