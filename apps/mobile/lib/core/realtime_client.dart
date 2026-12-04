import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'api_client.dart';

enum RealtimeStatus { offline, connecting, connected }

/// Maintains the WebSocket to pingod with exponential backoff + jitter (OFFLINE_SYNC §11).
/// Events are hints; listeners re-sync from the REST API after every (re)connect.
class RealtimeClient {
  RealtimeClient(this.api, {WebSocketChannel Function(Uri)? connect})
      : _connect = connect ?? WebSocketChannel.connect;

  final ApiClient api;
  final WebSocketChannel Function(Uri) _connect;

  final status = ValueNotifier(RealtimeStatus.offline);
  final _events = StreamController<Map<String, dynamic>>.broadcast();
  final _rng = Random();

  /// Server events (message.new, delivery.update, conversation.updated, ...).
  Stream<Map<String, dynamic>> get events => _events.stream;

  /// Fires after each successful (re)connection so listeners can catch up.
  final _connected = StreamController<void>.broadcast();
  Stream<void> get onConnected => _connected.stream;

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _sub;
  Timer? _retry;
  Timer? _heartbeat;
  int _attempt = 0;
  bool _running = false;

  Uri get _uri {
    final base = Uri.parse(api.baseUrl);
    return base.replace(scheme: base.scheme == 'https' ? 'wss' : 'ws', path: '/v1/ws');
  }

  void start() {
    if (_running) return;
    _running = true;
    _open();
  }

  Future<void> stop() async {
    _running = false;
    _retry?.cancel();
    _heartbeat?.cancel();
    await _sub?.cancel();
    await _channel?.sink.close();
    _channel = null;
    status.value = RealtimeStatus.offline;
  }

  /// Reconnect immediately (e.g. app resumed or connectivity regained).
  void nudge() {
    if (!_running || status.value == RealtimeStatus.connected) return;
    _retry?.cancel();
    _attempt = 0;
    _open();
  }

  void send(Map<String, dynamic> event) {
    if (status.value == RealtimeStatus.connected) _channel?.sink.add(jsonEncode(event));
  }

  Future<void> _open() async {
    final session = api.session;
    if (!_running || session == null) return;
    status.value = RealtimeStatus.connecting;
    final ch = _connect(_uri);
    _channel = ch;
    try {
      await ch.ready;
    } catch (_) {
      _scheduleReconnect();
      return;
    }
    ch.sink.add(jsonEncode({'type': 'auth', 'token': session.accessToken}));
    _sub = ch.stream.listen(
      (data) {
        final Map<String, dynamic> event;
        try {
          event = jsonDecode(data as String) as Map<String, dynamic>;
        } catch (_) {
          return;
        }
        if (event['type'] == 'ready') {
          _attempt = 0;
          status.value = RealtimeStatus.connected;
          _heartbeat?.cancel();
          _heartbeat = Timer.periodic(const Duration(seconds: 25), (_) => send({'type': 'ping'}));
          _connected.add(null);
          return;
        }
        if (event['type'] == 'pong') return;
        _events.add(event);
      },
      onDone: () async {
        _heartbeat?.cancel();
        if (ch.closeCode == 4001) await api.refresh(); // token expired → refresh then retry
        if (identical(_channel, ch)) _scheduleReconnect();
      },
      onError: (_) {},
      cancelOnError: false,
    );
  }

  void _scheduleReconnect() {
    status.value = RealtimeStatus.offline;
    if (!_running) return;
    // Full jitter: random(0, min(30 s, 0.5 s · 2^attempt)).
    final capMs = min(30000, 500 * pow(2, _attempt).toInt());
    _attempt = min(_attempt + 1, 10);
    _retry?.cancel();
    _retry = Timer(Duration(milliseconds: 250 + _rng.nextInt(capMs)), _open);
  }

  /// Feeds a server event into the stream (tests only).
  @visibleForTesting
  void debugInject(Map<String, dynamic> event) => _events.add(event);

  void dispose() {
    stop();
    _events.close();
    _connected.close();
  }
}
