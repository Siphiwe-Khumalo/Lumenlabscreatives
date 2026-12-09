import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

/// Chats locked with the phone's fingerprint / face (or screen lock). Stored on this phone only.
class ChatLocks {
  static Set<String> ids = {};
  static const _storage = FlutterSecureStorage();
  static const _key = 'locked_chats';
  static final _auth = LocalAuthentication();

  /// Android/iOS only (the web app can't use the fingerprint sensor).
  static bool get supported => !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  static Future<void> load() async {
    try {
      final raw = await _storage.read(key: _key);
      ids = raw == null ? {} : (jsonDecode(raw) as List).cast<String>().toSet();
    } catch (_) {}
  }

  static Future<void> clear() async {
    ids = {};
    await _storage.delete(key: _key).catchError((_) {});
  }

  /// Asks for fingerprint / face / screen lock. True when the person is verified.
  static Future<bool> verify(String reason) async {
    if (!supported) return true;
    try {
      if (!await _auth.isDeviceSupported()) return true; // no screen lock set up on this phone
      return await _auth.authenticate(localizedReason: reason, persistAcrossBackgrounding: true);
    } catch (_) {
      return false;
    }
  }

  static Future<bool> toggle(String convId) async {
    final locking = !ids.contains(convId);
    if (!await verify(locking ? 'Lock this chat' : 'Unlock this chat')) return false;
    ids = locking ? {...ids, convId} : ({...ids}..remove(convId));
    await _storage.write(key: _key, value: jsonEncode(ids.toList())).catchError((_) {});
    return true;
  }
}
