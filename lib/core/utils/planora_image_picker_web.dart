import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';
import 'package:web/web.dart' as web;
import 'planora_image_picker.dart';

/// Flutter Web image picker using native `<input type="file" accept="image/*">`.
Future<PickedImageData?> pickImagePlatform() {
  final completer = Completer<PickedImageData?>();
  final input = web.document.createElement('input') as web.HTMLInputElement;
  input.type = 'file';
  input.accept = 'image/jpeg,image/png,image/webp,image/*';

  void finish(PickedImageData? data) {
    if (!completer.isCompleted) {
      completer.complete(data);
    }
  }

  input.addEventListener(
    'change',
    (web.Event _) {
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

      final reader = web.FileReader();
      reader.addEventListener(
        'load',
        (web.Event _) {
          final result = reader.result;
          if (result == null) {
            finish(null);
            return;
          }
          final buf = (result as JSArrayBuffer).toDart;
          final bytes = Uint8List.view(buf);
          final mime = file.type.isNotEmpty ? file.type : 'image/jpeg';
          finish(
            PickedImageData(
              bytes: bytes,
              mimeType: mime,
              fileName: file.name.isNotEmpty ? file.name : 'photo.jpg',
            ),
          );
        }.toJS,
      );
      reader.addEventListener(
        'error',
        ((web.Event _) => finish(null)).toJS,
      );
      reader.readAsArrayBuffer(file);
    }.toJS,
  );

  input.addEventListener(
    'cancel',
    ((web.Event _) => finish(null)).toJS,
  );

  input.click();
  return completer.future;
}
