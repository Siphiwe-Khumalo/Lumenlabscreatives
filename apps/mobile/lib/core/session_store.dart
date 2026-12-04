import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'models.dart';

/// Persists the device session. Tokens live only in Keychain / Keystore (or the
/// browser's encrypted storage on web) — never in plain preferences.
abstract class SessionStore {
  Future<Session?> load();
  Future<void> save(Session s);
  Future<void> clear();
}

class SecureSessionStore implements SessionStore {
  SecureSessionStore([FlutterSecureStorage? storage]) : _s = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _s;
  static const _key = 'pingo.session.v1';

  @override
  Future<Session?> load() async {
    try {
      final raw = await _s.read(key: _key);
      return raw == null ? null : Session.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null; // corrupted or inaccessible storage → treat as signed out
    }
  }

  @override
  Future<void> save(Session s) => _s.write(key: _key, value: jsonEncode(s.toJson()));

  @override
  Future<void> clear() => _s.delete(key: _key);
}

/// In-memory store for tests.
class MemorySessionStore implements SessionStore {
  Session? value;

  @override
  Future<Session?> load() async => value;

  @override
  Future<void> save(Session s) async => value = s;

  @override
  Future<void> clear() async => value = null;
}
