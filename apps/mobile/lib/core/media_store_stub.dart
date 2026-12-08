import 'dart:typed_data';

/// Web: browsers don't give apps durable file storage, so media isn't kept on the device.
class MediaStore {
  static final instance = MediaStore();
  bool get persistent => false;
  Future<Uint8List?> read(String key) async => null;
  Future<void> write(String key, Uint8List bytes) async {}
  Future<String?> path(String key) async => null;
  Future<String?> pathForNew(String key) async => null;
  Future<int> usageBytes() async => 0;
}
