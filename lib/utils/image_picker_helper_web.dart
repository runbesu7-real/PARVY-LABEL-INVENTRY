// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:async';
import 'dart:html' as html;
import 'dart:typed_data';

class PickedImageData {
  final Uint8List bytes;
  final String name;

  const PickedImageData({required this.bytes, required this.name});
}

Future<PickedImageData?> pickImageWeb({bool useCamera = false}) async {
  final completer = Completer<PickedImageData?>();
  final uploadInput = html.FileUploadInputElement();
  uploadInput.accept = 'image/*';
  if (useCamera) {
    uploadInput.setAttribute('capture', 'environment');
  }

  uploadInput.onChange.listen((e) {
    final files = uploadInput.files;
    if (files != null && files.isNotEmpty) {
      final file = files[0];
      final reader = html.FileReader();
      reader.onLoadEnd.listen((e) async {
        if (completer.isCompleted) return;
        if (reader.result != null) {
          final res = reader.result;
          Uint8List? bytes;
          if (res is Uint8List) {
            bytes = res;
          } else if (res is ByteBuffer) {
            bytes = res.asUint8List();
          } else if (res is List<int>) {
            bytes = Uint8List.fromList(res);
          }
          if (bytes != null) {
            final compressed = await _compressImageIfLarge(file, bytes);
            if (!completer.isCompleted) {
              completer.complete(PickedImageData(bytes: compressed, name: file.name));
            }
          } else if (!completer.isCompleted) {
            completer.complete(null);
          }
        } else if (!completer.isCompleted) {
          completer.complete(null);
        }
      });
      reader.onError.listen((e) {
        if (!completer.isCompleted) completer.complete(null);
      });
      reader.readAsArrayBuffer(file);
    } else {
      completer.complete(null);
    }
  });

  uploadInput.click();

  return completer.future;
}

Future<Uint8List> _compressImageIfLarge(html.File file, Uint8List rawBytes) async {
  const maxDim = 1280;
  // Skip compression for already compact images under 350 KB
  if (rawBytes.length <= 350 * 1024) return rawBytes;
  String? objectUrl;
  try {
    objectUrl = html.Url.createObjectUrlFromBlob(file);
    final img = html.ImageElement();
    final loadCompleter = Completer<void>();
    img.onLoad.first.then((_) {
      if (!loadCompleter.isCompleted) loadCompleter.complete();
    });
    img.onError.first.then((_) {
      if (!loadCompleter.isCompleted) loadCompleter.completeError('img error');
    });
    img.src = objectUrl;
    await loadCompleter.future.timeout(const Duration(seconds: 4));

    final w = img.naturalWidth > 0 ? img.naturalWidth : img.width ?? 0;
    final h = img.naturalHeight > 0 ? img.naturalHeight : img.height ?? 0;
    if (w <= 0 || h <= 0) return rawBytes;

    var targetW = w;
    var targetH = h;
    if (w > maxDim || h > maxDim) {
      if (w >= h) {
        targetW = maxDim;
        targetH = (h * (maxDim / w)).round().clamp(1, maxDim);
      } else {
        targetH = maxDim;
        targetW = (w * (maxDim / h)).round().clamp(1, maxDim);
      }
    }

    final canvas = html.CanvasElement(width: targetW, height: targetH);
    canvas.context2D.drawImageScaled(img, 0, 0, targetW, targetH);
    final blob = await canvas.toBlob('image/jpeg', 0.78);
    final outCompleter = Completer<Uint8List?>();
    final outReader = html.FileReader();
    outReader.onLoadEnd.listen((_) {
      if (outCompleter.isCompleted) return;
      final res = outReader.result;
      if (res is Uint8List) {
        outCompleter.complete(res);
      } else if (res is ByteBuffer) {
        outCompleter.complete(res.asUint8List());
      } else {
        outCompleter.complete(null);
      }
    });
    outReader.onError.listen((_) {
      if (!outCompleter.isCompleted) outCompleter.complete(null);
    });
    outReader.readAsArrayBuffer(blob);
    final compressed = await outCompleter.future.timeout(const Duration(seconds: 4));
    if (compressed != null && compressed.isNotEmpty && compressed.length < rawBytes.length) {
      return compressed;
    }
  } catch (_) {
    // Keep original bytes if canvas decode/encode is unsupported
  } finally {
    if (objectUrl != null) {
      html.Url.revokeObjectUrl(objectUrl);
    }
  }
  return rawBytes;
}

Future<bool> shareTextNativeOrWeb(String text) async {
  try {
    await html.window.navigator.share({'text': text});
    return true;
  } catch (_) {
    return false;
  }
}
