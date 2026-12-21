import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'planora_image_picker.dart';

const _channel = MethodChannel('planora/media_picker');
final ImagePicker _pluginPicker = ImagePicker();

String _mimeFromFileName(String name, String? fallback) {
  final f = fallback?.trim().toLowerCase() ?? '';
  if (f.startsWith('image/')) return f;
  final lower = name.toLowerCase();
  if (lower.endsWith('.png')) return 'image/png';
  if (lower.endsWith('.webp')) return 'image/webp';
  if (lower.endsWith('.heic') || lower.endsWith('.heif')) return 'image/heic';
  return 'image/jpeg';
}

/// Native Android / iOS Photo Library picker using `image_picker` (`XFile.readAsBytes()`
/// with automatic resizing & HEIC→JPEG transcoding) and MethodChannel fallback.
Future<PickedImageData?> pickImagePlatform() async {
  try {
    final xfile = await _pluginPicker.pickImage(
      source: ImageSource.gallery,
      maxWidth: PlanoraImagePicker.maxWebDimensionPx.toDouble(),
      maxHeight: PlanoraImagePicker.maxWebDimensionPx.toDouble(),
      imageQuality: 86,
    );
    if (xfile == null) return null;
    final bytes = await xfile.readAsBytes();
    if (bytes.isEmpty) return null;
    final fileName = xfile.name.trim().isNotEmpty ? xfile.name.trim() : 'photo.jpg';
    final data = PickedImageData(
      bytes: bytes,
      mimeType: _mimeFromFileName(fileName, xfile.mimeType),
      fileName: fileName,
    );
    final err = PlanoraImagePicker.validateImage(data);
    if (err != null) throw Exception(err);
    return data;
  } on MissingPluginException {
    return _pickViaMethodChannel();
  } on PlatformException catch (e) {
    final code = e.code.toLowerCase();
    if (code.contains('cancel') || code.contains('already_active')) {
      return null;
    }
    if (code.contains('photo_access_denied') || code.contains('permission')) {
      throw Exception(
        'Photo library access was denied. Please enable Photos permission in your device Settings.',
      );
    }
    return _pickViaMethodChannel();
  }
}

/// Native Android / iOS Camera capture using `image_picker` (`XFile.readAsBytes()`)
/// with MethodChannel fallback.
Future<PickedImageData?> captureImagePlatform() async {
  try {
    final xfile = await _pluginPicker.pickImage(
      source: ImageSource.camera,
      maxWidth: PlanoraImagePicker.maxWebDimensionPx.toDouble(),
      maxHeight: PlanoraImagePicker.maxWebDimensionPx.toDouble(),
      imageQuality: 86,
      preferredCameraDevice: CameraDevice.rear,
    );
    if (xfile == null) return null;
    final bytes = await xfile.readAsBytes();
    if (bytes.isEmpty) return null;
    final fileName =
        xfile.name.trim().isNotEmpty ? xfile.name.trim() : 'camera.jpg';
    final data = PickedImageData(
      bytes: bytes,
      mimeType: _mimeFromFileName(fileName, xfile.mimeType),
      fileName: fileName,
    );
    final err = PlanoraImagePicker.validateImage(data);
    if (err != null) throw Exception(err);
    return data;
  } on MissingPluginException {
    return _captureViaMethodChannel();
  } on PlatformException catch (e) {
    final code = e.code.toLowerCase();
    if (code.contains('cancel') || code.contains('already_active')) {
      return null;
    }
    if (code.contains('camera_access_denied') || code.contains('permission')) {
      throw const PlanoraCameraException(
        PlanoraCameraErrorType.permissionDenied,
        'Camera permission was denied. Please enable camera access in Settings or choose from Photo Library.',
      );
    }
    if (code.contains('no_available_camera') || code.contains('unavailable')) {
      throw const PlanoraCameraException(
        PlanoraCameraErrorType.cameraUnavailable,
        'Camera is not available on this device. Please choose a photo from your Photo Library.',
      );
    }
    return _captureViaMethodChannel();
  }
}

Future<PickedImageData?> _pickViaMethodChannel() async {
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
  } on PlatformException catch (e) {
    if (e.code == 'FILE_TOO_LARGE' || e.code == 'READ_FAILED') {
      throw Exception(e.message ?? 'Unable to read the selected image.');
    }
    return null;
  }
}

Future<PickedImageData?> _captureViaMethodChannel() async {
  try {
    final result =
        await _channel.invokeMapMethod<String, dynamic>('captureImage');
    if (result == null) return null;
    final bytes = result['bytes'];
    if (bytes is! Uint8List || bytes.isEmpty) return null;
    return PickedImageData(
      bytes: bytes,
      mimeType: (result['mimeType'] as String?) ?? 'image/jpeg',
      fileName: (result['fileName'] as String?) ?? 'camera.jpg',
    );
  } on MissingPluginException {
    throw const PlanoraCameraException(
      PlanoraCameraErrorType.cameraUnavailable,
      'Camera is unavailable on this device. You can choose a photo from Photo Library instead.',
    );
  } on PlatformException catch (e) {
    if (e.code == 'CAMERA_PERMISSION_DENIED') {
      throw PlanoraCameraException(
        PlanoraCameraErrorType.permissionDenied,
        e.message ??
            'Camera permission was denied. Please enable camera access in Settings or choose from Photo Library.',
      );
    }
    if (e.code == 'CAMERA_UNAVAILABLE') {
      throw PlanoraCameraException(
        PlanoraCameraErrorType.cameraUnavailable,
        e.message ??
            'Camera is not available on this device. You can choose a photo from Photo Library instead.',
      );
    }
    throw PlanoraCameraException(
      PlanoraCameraErrorType.captureFailed,
      e.message ??
          'Unable to capture photo. Please try again or choose from Photo Library.',
    );
  }
}
