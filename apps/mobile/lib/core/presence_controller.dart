import 'dart:async';

import 'package:flutter/foundation.dart';

import 'api_client.dart';
import 'realtime_client.dart';

/// Which contacts are online right now (server rules: contacts only, reciprocal, opt-out).
class PresenceController extends ChangeNotifier {
  PresenceController(this.api, this.realtime) {
    _subs.add(realtime.onConnected.listen((_) => load()));
    _subs.add(realtime.events.listen((e) {
      if (e['type'] != 'presence') return;
      final id = e['account_id'] as String;
      final changed = e['online'] == true ? online.add(id) : online.remove(id);
      if (changed) notifyListeners();
    }));
    realtime.status.addListener(_onStatus);
  }

  final ApiClient api;
  final RealtimeClient realtime;
  final _subs = <StreamSubscription<dynamic>>[];
  final online = <String>{};

  bool isOnline(String? accountId) => accountId != null && online.contains(accountId);

  Timer? _debounce;

  /// Re-check soon (e.g. someone just became a contact by accepting a chat).
  void refreshSoon() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 800), load);
  }

  void _onStatus() {
    if (realtime.status.value != RealtimeStatus.connected && online.isNotEmpty) {
      online.clear(); // we can't know while disconnected
      notifyListeners();
    }
  }

  Future<void> load() async {
    try {
      final ids = await api.presence();
      online
        ..clear()
        ..addAll(ids);
      notifyListeners();
    } on ApiException catch (_) {}
  }

  @override
  void dispose() {
    _debounce?.cancel();
    realtime.status.removeListener(_onStatus);
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}
