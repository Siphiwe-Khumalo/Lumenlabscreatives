import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import 'api_client.dart';

/// Push notifications (Android, via Firebase Cloud Messaging). Notifications are content-free
/// ("New message" / "Incoming call"); the system shows them while Pingo is closed. Tapping one
/// opens Pingo, which then loads the real content over its own authenticated connection.
/// Without Firebase configuration (google-services.json) this quietly does nothing.
class PushService {
  PushService(this.api);

  final ApiClient api;
  bool available = false;
  StreamSubscription<String>? _refresh;

  /// Called when the user opens Pingo from a notification (kind: message | call).
  void Function(String kind)? onOpened;

  Future<void> start() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return; // iOS needs APNs (Apple account)
    try {
      if (Firebase.apps.isEmpty) await Firebase.initializeApp();
      final fm = FirebaseMessaging.instance;
      await fm.requestPermission(alert: true, sound: true, badge: true); // Android 13+ asks once
      // Classic FCM registration tokens (what the server's HTTP v1 sender targets).
      // ignore: deprecated_member_use
      final token = await fm.getToken();
      if (token != null) await api.registerPushToken('android', token);
      // ignore: deprecated_member_use
      _refresh ??= fm.onTokenRefresh.listen((t) => api.registerPushToken('android', t).catchError((_) {}));
      FirebaseMessaging.onMessageOpenedApp.listen((m) => onOpened?.call(m.data['kind'] ?? 'message'));
      final initial = await fm.getInitialMessage();
      if (initial != null) onOpened?.call(initial.data['kind'] ?? 'message');
      available = true;
    } catch (_) {
      available = false; // not configured, or Google Play services unavailable
    }
  }

  /// Logout: this phone must stop receiving this account's notifications.
  Future<void> stop() async {
    try {
      await api.removePushToken();
      // ignore: deprecated_member_use
      if (available) await FirebaseMessaging.instance.deleteToken();
    } catch (_) {}
  }
}
