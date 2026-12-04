import 'dart:typed_data';

import 'api_client.dart';

/// In-memory LRU of attachment bytes fetched through the authenticated API.
/// (There are no public attachment URLs, so images can't be loaded by URL.)
class AttachmentCache {
  AttachmentCache(this.api, {this.capacity = 80});

  final ApiClient api;
  final int capacity;
  final _entries = <String, Future<Uint8List>>{}; // insertion-ordered

  Future<Uint8List> get(String id, {bool preview = false}) {
    final key = preview ? '$id:preview' : id;
    final hit = _entries.remove(key);
    if (hit != null) return _entries[key] = hit;
    final f = api.attachmentBytes(id, preview: preview);
    _entries[key] = f;
    f.then((_) {}, onError: (Object _) {
      if (identical(_entries[key], f)) _entries.remove(key); // failed loads are retried next time
    });
    while (_entries.length > capacity) {
      _entries.remove(_entries.keys.first);
    }
    return f;
  }

  /// Seeds bytes we already have (our own uploads), avoiding a re-download.
  void put(String id, Uint8List bytes, {bool preview = false}) =>
      _entries[preview ? '$id:preview' : id] = Future.value(bytes);
}
