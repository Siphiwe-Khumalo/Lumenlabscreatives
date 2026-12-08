import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

/// Android/iOS: chat media saved in the app's private storage (WhatsApp-style). The server
/// erases media once everyone has it, so this copy is what the chat shows from then on.
/// Survives app restarts and updates; removed only if the app is uninstalled or data cleared.
class MediaStore {
  static final instance = MediaStore();
  bool get persistent => true;
  Directory? _dir;

  Future<Directory> _root() async {
    if (_dir != null) return _dir!;
    final base = await getApplicationSupportDirectory();
    final d = Directory('${base.path}/media');
    await d.create(recursive: true);
    return _dir = d;
  }

  static final _safe = RegExp(r'^[0-9a-f-]{36}(\.preview|\.low)?$');

  Future<File?> _file(String key) async {
    if (!_safe.hasMatch(key)) return null;
    return File('${(await _root()).path}/$key');
  }

  Future<Uint8List?> read(String key) async {
    final f = await _file(key);
    if (f == null || !await f.exists()) return null;
    try {
      return await f.readAsBytes();
    } catch (_) {
      return null;
    }
  }

  Future<void> write(String key, Uint8List bytes) async {
    final f = await _file(key);
    if (f == null) return;
    final tmp = File('${f.path}.part');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(f.path); // atomic: never a half-written file
  }

  /// Path of a saved file, or null.
  Future<String?> path(String key) async {
    final f = await _file(key);
    return f != null && await f.exists() ? f.path : null;
  }

  /// Where to write a new file (callers write `<path>.part` then rename).
  Future<String?> pathForNew(String key) async => (await _file(key))?.path;

  Future<int> usageBytes() async {
    var n = 0;
    await for (final e in (await _root()).list()) {
      if (e is File) n += await e.length();
    }
    return n;
  }
}
