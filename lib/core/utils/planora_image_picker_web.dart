import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';
import 'package:web/web.dart' as web;
import 'planora_image_picker.dart';

// Keep strong module-level references strictly for the SINGLE active picker
// session so iOS Safari WebKit never garbage-collects the <input> while the
// native Photo Library / Camera sheet is open, while guaranteeing every new
// session cleanly invalidates and wipes any prior DOM node, timers, and listeners.
int _sessionSeq = 0;
int _activeSessionId = 0;
web.HTMLInputElement? _activeInput;
Completer<PickedImageData?>? _activeCompleter;
JSFunction? _activeChangeListener;
JSFunction? _activeCancelListener;
JSFunction? _activeFocusListener;
JSFunction? _activeVisibilityListener;
Timer? _activeDismissTimer;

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

void _clearInputValueSafe(web.HTMLInputElement input) {
  try {
    input.value = '';
  } catch (_) {
    // Ignore browser security exceptions if node is already detached.
  }
}

void _cleanupActiveInput() {
  _activeDismissTimer?.cancel();
  _activeDismissTimer = null;

  if (_activeFocusListener != null) {
    web.window.removeEventListener('focus', _activeFocusListener!);
    _activeFocusListener = null;
  }
  if (_activeVisibilityListener != null) {
    web.document.removeEventListener(
      'visibilitychange',
      _activeVisibilityListener!,
    );
    _activeVisibilityListener = null;
  }

  final existing = _activeInput;
  _activeInput = null;
  if (existing != null) {
    if (_activeChangeListener != null) {
      existing.removeEventListener('change', _activeChangeListener!);
    }
    if (_activeCancelListener != null) {
      existing.removeEventListener('cancel', _activeCancelListener!);
    }
    _clearInputValueSafe(existing);
    if (existing.parentNode != null) {
      existing.remove();
    }
  }
  _activeChangeListener = null;
  _activeCancelListener = null;
}

Future<PickedImageData?> _launchWebFileInput({
  required bool useCameraCapture,
}) {
  // Invalidate and clean up any previous picker session before opening a new
  // one so stale files, timers, or late callbacks can NEVER leak across opens.
  final sessionId = ++_sessionSeq;
  _activeSessionId = sessionId;
  final staleCompleter = _activeCompleter;
  _cleanupActiveInput();
  if (staleCompleter != null && !staleCompleter.isCompleted) {
    staleCompleter.complete(null);
  }

  final completer = Completer<PickedImageData?>();
  _activeCompleter = completer;

  // Always allocate a brand-new, reset <input type="file"> element per session.
  final input = web.document.createElement('input') as web.HTMLInputElement;
  input.type = 'file';
  input.accept = 'image/*';
  input.multiple = false;
  _clearInputValueSafe(input);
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

  var selectionAccepted = false;
  var cancelled = false;

  bool isStale() =>
      cancelled || sessionId != _activeSessionId || completer.isCompleted;

  void finish(PickedImageData? data) {
    if (sessionId == _activeSessionId) {
      _cleanupActiveInput();
      if (_activeCompleter == completer) {
        _activeCompleter = null;
      }
    } else {
      _clearInputValueSafe(input);
      if (input.parentNode != null) {
        input.remove();
      }
    }
    if (!completer.isCompleted) {
      completer.complete(PlanoraImagePicker.sanitizePickedImage(data));
    }
  }

  void fail(Object error) {
    if (sessionId == _activeSessionId) {
      _cleanupActiveInput();
      if (_activeCompleter == completer) {
        _activeCompleter = null;
      }
    } else {
      _clearInputValueSafe(input);
      if (input.parentNode != null) {
        input.remove();
      }
    }
    if (!completer.isCompleted) {
      completer.completeError(error);
    }
  }

  void scheduleDismissCheck() {
    if (isStale() || selectionAccepted) return;
    _activeDismissTimer?.cancel();
    // Generous grace period so iCloud/HEIC transfers on iOS Safari still fire
    // `change`, while empty dismissals / deselections resolve cleanly to `null`.
    _activeDismissTimer = Timer(const Duration(milliseconds: 1400), () {
      if (isStale() || selectionAccepted) return;
      final files = input.files;
      final firstFile =
          (files != null && files.length > 0) ? files.item(0) : null;
      final valid = PlanoraImagePicker.isValidWebSelection(
        fileCount: files?.length ?? 0,
        firstFileSize: firstFile?.size,
        inputValue: input.value,
      );
      if (!valid) {
        cancelled = true;
        _clearInputValueSafe(input);
        finish(null);
      }
    });
  }

  final changeListener = ((web.Event _) {
    if (isStale()) return;

    final files = input.files;
    final fileCount = files?.length ?? 0;
    final file = (files != null && fileCount > 0) ? files.item(0) : null;

    // Treat 0 selected items (e.g. Deselect All -> Confirm), 0-byte ghost
    // entries, or cleared input value strictly as "no photo selected".
    if (file == null ||
        !PlanoraImagePicker.isValidWebSelection(
          fileCount: fileCount,
          firstFileSize: file.size,
          inputValue: input.value,
        )) {
      cancelled = true;
      _clearInputValueSafe(input);
      finish(null);
      return;
    }

    selectionAccepted = true;
    _activeDismissTimer?.cancel();
    _activeDismissTimer = null;

    unawaited(
      _decodeNormalizeWebFile(file).then(
        (data) {
          if (isStale()) return;
          final sanitized = PlanoraImagePicker.sanitizePickedImage(data);
          if (sanitized == null) {
            finish(null);
            return;
          }
          final validationErr = PlanoraImagePicker.validateImage(sanitized);
          if (validationErr != null) {
            fail(Exception(validationErr));
            return;
          }
          finish(sanitized);
        },
        onError: (Object err) {
          if (isStale()) return;
          fail(err);
        },
      ),
    );
  }).toJS;
  _activeChangeListener = changeListener;
  input.addEventListener('change', changeListener);

  final cancelListener = ((web.Event _) {
    if (sessionId != _activeSessionId || completer.isCompleted) return;
    cancelled = true;
    _clearInputValueSafe(input);
    finish(null);
  }).toJS;
  _activeCancelListener = cancelListener;
  input.addEventListener('cancel', cancelListener);

  // Older & mobile Safari builds may not fire `cancel` reliably when the
  // native Photo Library / Camera sheet is dismissed or cleared. Listen to both
  // `window.focus` and `document.visibilitychange` (`visible`) to resolve `null`.
  final focusHandler = ((web.Event _) {
    scheduleDismissCheck();
  }).toJS;
  _activeFocusListener = focusHandler;
  web.window.addEventListener('focus', focusHandler);

  final visibilityHandler = ((web.Event _) {
    if (web.document.visibilityState == 'visible') {
      scheduleDismissCheck();
    }
  }).toJS;
  _activeVisibilityListener = visibilityHandler;
  web.document.addEventListener('visibilitychange', visibilityHandler);

  // Clear value immediately prior to click and invoke synchronously inside
  // the caller's user tap gesture so iOS Safari preserves transient activation.
  _clearInputValueSafe(input);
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
  if (file.size <= 0) return null;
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
