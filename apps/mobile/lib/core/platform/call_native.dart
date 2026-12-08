import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Android-only call helpers (no-ops elsewhere): the "Call in progress" foreground service that
/// keeps the mic/camera working when you leave Pingo, and stopping the native ringing screen.
class CallNative {
  static const _ch = MethodChannel('pingo/calls');
  static bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  static bool _running = false;

  static Future<void> startService({required bool video}) async {
    if (!_android || _running) return;
    try {
      _running = await _ch.invokeMethod<bool>('startCallService', {'video': video}) ?? false;
    } catch (_) {}
  }

  static Future<void> stopService() async {
    if (!_android || !_running) return;
    _running = false;
    try {
      await _ch.invokeMethod('stopCallService');
    } catch (_) {}
  }

  static Future<void> cancelIncoming() async {
    if (!_android) return;
    try {
      await _ch.invokeMethod('cancelIncoming');
    } catch (_) {}
  }
}
