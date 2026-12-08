import 'dart:async';
import 'dart:typed_data';

import 'api_client.dart';
import 'media_store.dart';

/// Attachment bytes: memory LRU → saved on the device → downloaded through the authenticated
/// API (then saved). Media stays viewable after the server erases it (media retention).
class AttachmentCache {
  AttachmentCache(this.api, {this.capacity = 80, MediaStore? store}) : store = store ?? MediaStore.instance;

  final ApiClient api;
  final int capacity;
  final MediaStore store;
  final _entries = <String, Future<Uint8List>>{}; // insertion-ordered

  Future<Uint8List> get(String id, {bool preview = false}) {
    final key = preview ? '$id:preview' : id;
    final hit = _entries.remove(key);
    if (hit != null) return _entries[key] = hit;
    final f = _load(id, preview);
    _entries[key] = f;
    f.then((_) {}, onError: (Object _) {
      if (identical(_entries[key], f)) _entries.remove(key); // failed loads are retried next time
    });
    while (_entries.length > capacity) {
      _entries.remove(_entries.keys.first);
    }
    return f;
  }

  Future<Uint8List> _load(String id, bool preview) async {
    final saved = await store.read(preview ? '$id.preview' : id) ?? (preview ? await store.read(id) : null);
    if (saved != null) return saved;
    // Previews are small and shown first; the full file is what's kept long-term.
    final bytes = await api.attachmentBytes(id, preview: preview);
    unawaited(store.write(preview ? '$id.preview' : id, bytes).catchError((_) {}));
    if (preview) unawaited(save(id)); // keep the full media too, before the server erases it
    return bytes;
  }

  /// Downloads and keeps the full media on the device (no-op if already saved).
  final _saving = <String, Future<void>>{};
  Future<void> save(String id) => _saving[id] ??= () async {
        try {
          if (await store.path(id) != null) return;
          final bytes = await api.attachmentBytes(id);
          await store.write(id, bytes);
        } catch (_) {
          _saving.remove(id); // retry later
        }
      }();

  /// Seeds bytes we already have (our own uploads): no re-download, and kept on the device.
  void put(String id, Uint8List bytes, {bool preview = false}) {
    _entries[preview ? '$id:preview' : id] = Future.value(bytes);
    unawaited(store.write(preview ? '$id.preview' : id, bytes).catchError((_) {}));
  }
}
