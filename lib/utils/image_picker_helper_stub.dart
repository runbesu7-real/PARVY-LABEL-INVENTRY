import 'dart:typed_data';

class PickedImageData {
  final Uint8List bytes;
  final String name;

  const PickedImageData({required this.bytes, required this.name});
}

Future<PickedImageData?> pickImageWeb({bool useCamera = false}) async {
  return null;
}

Future<bool> shareTextNativeOrWeb(String text) async {
  return false;
}
