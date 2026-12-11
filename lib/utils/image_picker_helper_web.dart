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
      reader.onLoadEnd.listen((e) {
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
            completer.complete(PickedImageData(bytes: bytes, name: file.name));
          } else {
            completer.complete(null);
          }
        } else {
          completer.complete(null);
        }
      });
      reader.onError.listen((e) {
        completer.complete(null);
      });
      reader.readAsArrayBuffer(file);
    } else {
      completer.complete(null);
    }
  });

  uploadInput.click();

  return completer.future;
}
