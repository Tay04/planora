import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';
import 'package:web/web.dart' as web;
import 'planora_image_picker.dart';

// Keep a strong module-level reference to the active DOM-attached <input>
// so iOS Safari WebKit never garbage-collects it or drops the `change` event
// while the native Photo Library or Camera sheet is presented.
web.HTMLInputElement? _activeInput;
Completer<PickedImageData?>? _activeCompleter;
JSFunction? _activeFocusListener;

/// Flutter Web Photo Library picker: opens native image chooser synchronously
/// within the caller's tap gesture (`capture` omitted so Photo Library opens).
Future<PickedImageData?> pickImagePlatform() {
  return _launchWebFileInput(useCameraCapture: false);
}

/// Flutter Web Take Photo picker: opens mobile device camera directly via
/// `<input type="file" accept="image/*" capture="environment">` synchronously
/// within the caller's tap gesture (falls back to file chooser on desktops).
Future<PickedImageData?> captureImagePlatform() {
  return _launchWebFileInput(useCameraCapture: true);
}

void _cleanupActiveInput() {
  if (_activeFocusListener != null) {
    web.window.removeEventListener('focus', _activeFocusListener!);
    _activeFocusListener = null;
  }
  final existing = _activeInput;
  _activeInput = null;
  if (existing != null && existing.parentNode != null) {
    existing.remove();
  }
}

Future<PickedImageData?> _launchWebFileInput({
  required bool useCameraCapture,
}) {
  // Cancel any superseded picker cleanly so the previous awaiter never leaks.
  final staleCompleter = _activeCompleter;
  _cleanupActiveInput();
  if (staleCompleter != null && !staleCompleter.isCompleted) {
    staleCompleter.complete(null);
  }

  final completer = Completer<PickedImageData?>();
  _activeCompleter = completer;

  final input = web.document.createElement('input') as web.HTMLInputElement;
  input.type = 'file';
  input.accept = 'image/*';
  input.multiple = false;
  if (useCameraCapture) {
    input.setAttribute('capture', 'environment');
  }
  // Keep off-screen yet mounted inside document.body so iOS Safari WebKit
  // preserves event listeners across the native Photo Library / Camera lifecycle.
  input.style.position = 'fixed';
  input.style.left = '-9999px';
  input.style.top = '-9999px';
  input.style.width = '1px';
  input.style.height = '1px';
  input.style.opacity = '0';
  input.style.pointerEvents = 'none';
  input.setAttribute('aria-hidden', 'true');
  input.tabIndex = -1;

  web.document.body?.append(input);
  _activeInput = input;

  var fileSelected = false;

  void finish(PickedImageData? data) {
    if (_activeCompleter == completer) {
      _cleanupActiveInput();
      _activeCompleter = null;
    }
    if (!completer.isCompleted) {
      completer.complete(data);
    }
  }

  void fail(Object error) {
    if (_activeCompleter == completer) {
      _cleanupActiveInput();
      _activeCompleter = null;
    }
    if (!completer.isCompleted) {
      completer.completeError(error);
    }
  }

  input.addEventListener(
    'change',
    (web.Event _) {
      fileSelected = true;
      final files = input.files;
      if (files == null || files.length == 0) {
        finish(null);
        return;
      }
      final file = files.item(0);
      if (file == null) {
        finish(null);
        return;
      }
      unawaited(
        _decodeNormalizeWebFile(file).then(
          (data) {
            if (data == null) {
              finish(null);
              return;
            }
            final validationErr = PlanoraImagePicker.validateImage(data);
            if (validationErr != null) {
              fail(Exception(validationErr));
              return;
            }
            finish(data);
          },
          onError: (Object err) => fail(err),
        ),
      );
    }.toJS,
  );

  input.addEventListener(
    'cancel',
    ((web.Event _) {
      if (!fileSelected) {
        finish(null);
      }
    }).toJS,
  );

  // Older iOS Safari builds do not fire `cancel` when the user dismisses the
  // Photo Library / Camera sheet. Listen for `window.focus` with a generous
  // grace period (so iCloud/HEIC transfers still trigger `change`), then clean
  // up only if no file was selected.
  final focusHandler = (web.Event _) {
    Timer(const Duration(milliseconds: 1400), () {
      if (completer.isCompleted || fileSelected) return;
      final files = input.files;
      if (files == null || files.length == 0) {
        finish(null);
      }
    });
  }.toJS;
  _activeFocusListener = focusHandler;
  web.window.addEventListener('focus', focusHandler);

  // Invoke synchronously inside the caller's user gesture!
  input.click();
  return completer.future;
}

/// Decodes and normalizes a browser [web.File] into universally renderable
/// JPEG/PNG/WebP bytes:
/// - Automatically transcodes iPhone HEIC/HEIF into JPEG via Safari's native
///   image decoder + `<canvas>` so Flutter Web CanvasKit `Image.memory()`
///   always renders cleanly.
/// - Automatically applies EXIF camera orientation and downscales oversized
///   12–48 MP camera photos to <= 1600px so uploads stay fast and under 8 MB.
/// - Safely falls back to raw `FileReader.readAsArrayBuffer` if canvas decode
///   is unavailable.
Future<PickedImageData?> _decodeNormalizeWebFile(web.File file) async {
  final origName = file.name.trim().isNotEmpty ? file.name.trim() : 'photo.jpg';
  final origMime = _resolveMimeType(file.type, origName);
  final needsTranscode = origMime == 'image/heic' ||
      origMime == 'image/heif' ||
      origMime == 'application/octet-stream' ||
      file.size > 1500 * 1024;

  // Always attempt browser-native canvas normalization first for HEIC/HEIF,
  // large camera photos, or JPEG/WebP images so EXIF rotation + size are clean.
  final normalized = await _transcodeViaCanvas(
    file,
    origName: origName,
    origMime: origMime,
  );
  if (normalized != null) {
    return normalized;
  }

  // Fallback: read raw bytes directly if already a CanvasKit-compatible format.
  final rawBytes = await _readFileBytesRaw(file);
  if (rawBytes == null || rawBytes.isEmpty) return null;

  if (needsTranscode &&
      (origMime == 'image/heic' || origMime == 'image/heif')) {
    throw Exception(
      'Unable to decode this HEIC image in your browser. Please choose a JPEG or PNG photo, or take a new photo.',
    );
  }

  return PickedImageData(
    bytes: rawBytes,
    mimeType: origMime,
    fileName: origName,
  );
}

Future<PickedImageData?> _transcodeViaCanvas(
  web.File file, {
  required String origName,
  required String origMime,
}) async {
  final objectUrl = web.URL.createObjectURL(file);
  try {
    final img = web.HTMLImageElement();
    final loadCompleter = Completer<bool>();
    img.addEventListener(
      'load',
      ((web.Event _) {
        if (!loadCompleter.isCompleted) loadCompleter.complete(true);
      }).toJS,
    );
    img.addEventListener(
      'error',
      ((web.Event _) {
        if (!loadCompleter.isCompleted) loadCompleter.complete(false);
      }).toJS,
    );
    img.src = objectUrl;

    final loaded = await loadCompleter.future.timeout(
      const Duration(seconds: 12),
      onTimeout: () => false,
    );
    if (!loaded || img.naturalWidth <= 0 || img.naturalHeight <= 0) {
      return null;
    }

    final srcW = img.naturalWidth;
    final srcH = img.naturalHeight;
    final maxDim = PlanoraImagePicker.maxWebDimensionPx;
    int dstW = srcW;
    int dstH = srcH;
    if (srcW > maxDim || srcH > maxDim) {
      if (srcW >= srcH) {
        dstW = maxDim;
        dstH = ((srcH * maxDim) / srcW).round().clamp(1, maxDim);
      } else {
        dstH = maxDim;
        dstW = ((srcW * maxDim) / srcH).round().clamp(1, maxDim);
      }
    }

    // Small PNG/JPEG/WebP already under limit & <= 1600px: still draw to canvas
    // for JPEG/HEIC so EXIF orientation is baked in, or preserve PNG transparency.
    final outputMime = origMime == 'image/png' ? 'image/png' : 'image/jpeg';
    final canvas =
        web.document.createElement('canvas') as web.HTMLCanvasElement;
    canvas.width = dstW;
    canvas.height = dstH;
    final ctx = canvas.getContext('2d') as web.CanvasRenderingContext2D?;
    if (ctx == null) return null;
    ctx.drawImage(img, 0, 0, dstW.toDouble(), dstH.toDouble());

    final blobCompleter = Completer<web.Blob?>();
    canvas.toBlob(
      ((web.Blob? blob) {
        if (!blobCompleter.isCompleted) blobCompleter.complete(blob);
      }).toJS,
      outputMime,
      0.86.toJS,
    );

    final blob = await blobCompleter.future.timeout(
      const Duration(seconds: 10),
      onTimeout: () => null,
    );
    if (blob == null) return null;

    final jsBuffer = await blob.arrayBuffer().toDart;
    final bytes = Uint8List.fromList(jsBuffer.toDart.asUint8List());
    if (bytes.isEmpty) return null;

    final baseName = origName.contains('.')
        ? origName.substring(0, origName.lastIndexOf('.'))
        : origName;
    final ext = outputMime == 'image/png' ? 'png' : 'jpg';
    return PickedImageData(
      bytes: bytes,
      mimeType: outputMime,
      fileName: '${baseName.isEmpty ? 'photo' : baseName}.$ext',
    );
  } catch (_) {
    return null;
  } finally {
    web.URL.revokeObjectURL(objectUrl);
  }
}

Future<Uint8List?> _readFileBytesRaw(web.File file) {
  final completer = Completer<Uint8List?>();
  final reader = web.FileReader();
  reader.addEventListener(
    'load',
    ((web.Event _) {
      if (completer.isCompleted) return;
      final result = reader.result;
      if (result == null) {
        completer.complete(null);
        return;
      }
      final buf = (result as JSArrayBuffer).toDart;
      completer.complete(Uint8List.fromList(Uint8List.view(buf)));
    }).toJS,
  );
  reader.addEventListener(
    'error',
    ((web.Event _) {
      if (!completer.isCompleted) completer.complete(null);
    }).toJS,
  );
  reader.readAsArrayBuffer(file);
  return completer.future;
}

String _resolveMimeType(String browserMime, String fileName) {
  final trimmed = browserMime.trim().toLowerCase();
  if (trimmed.isNotEmpty) return trimmed;
  final lower = fileName.toLowerCase();
  if (lower.endsWith('.png')) return 'image/png';
  if (lower.endsWith('.webp')) return 'image/webp';
  if (lower.endsWith('.heic') || lower.endsWith('.heif')) return 'image/heic';
  if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
  return 'application/octet-stream';
}
