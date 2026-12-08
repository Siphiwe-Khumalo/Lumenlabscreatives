import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Android/iOS: small JSON files in the app's private storage (chat list, recent messages,
/// outbox) so Pingo opens and reads offline. Removed on logout.
class LocalCache {
  static final instance = LocalCache();
  Directory? _dir;

  Future<Directory> _root() async {
    if (_dir != null) return _dir!;
    final base = await getApplicationSupportDirectory();
    final d = Directory('${base.path}/offline');
    await d.create(recursive: true);
    return _dir = d;
  }

  static final _safe = RegExp(r'^[a-z0-9_.-]{1,120}$');

  Future<File?> _file(String key) async => _safe.hasMatch(key) ? File('${(await _root()).path}/$key.json') : null;

  Future<String?> read(String key) async {
    final f = await _file(key);
    if (f == null || !await f.exists()) return null;
    try {
      return await f.readAsString();
    } catch (_) {
      return null;
    }
  }

  Future<void> write(String key, String value) async {
    final f = await _file(key);
    if (f == null) return;
    final tmp = File('${f.path}.part');
    await tmp.writeAsString(value, flush: true);
    await tmp.rename(f.path);
  }

  Future<void> delete(String key) async {
    final f = await _file(key);
    if (f != null && await f.exists()) await f.delete();
  }

  Future<void> clear() async {
    final d = await _root();
    if (await d.exists()) await d.delete(recursive: true);
    _dir = null;
  }
}
