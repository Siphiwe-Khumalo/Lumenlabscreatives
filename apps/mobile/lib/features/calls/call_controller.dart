import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/api_client.dart';
import 'call_engine.dart';

enum CallPhase { idle, outgoing, incoming, connecting, connected, reconnecting, ended }

/// Server signalling used by [CallController] (ApiClient in the app, a fake in tests).
abstract class CallSignalling {
  Future<Map<String, dynamic>> startCall(String conversationId, {required bool video});
  Future<Map<String, dynamic>> acceptCall(String id);
  Future<Map<String, dynamic>> declineCall(String id);
  Future<Map<String, dynamic>> endCall(String id, {String? reason});
  Future<void> callSignal(String id, String kind, Map<String, dynamic> data, {String? to});
  Future<Map<String, dynamic>> iceServers();
}

class ApiCallSignalling implements CallSignalling {
  ApiCallSignalling(this.api);

  final ApiClient api;
  @override
  Future<Map<String, dynamic>> startCall(String c, {required bool video}) => api.startCall(c, video: video);
  @override
  Future<Map<String, dynamic>> acceptCall(String id) => api.acceptCall(id);
  @override
  Future<Map<String, dynamic>> declineCall(String id) => api.declineCall(id);
  @override
  Future<Map<String, dynamic>> endCall(String id, {String? reason}) => api.endCall(id, reason: reason);
  @override
  Future<void> callSignal(String id, String kind, Map<String, dynamic> data, {String? to}) => api.callSignal(id, kind, data, to: to);
  @override
  Future<Map<String, dynamic>> iceServers() => api.callIceServers();
}

/// One call at a time. Camera and microphone open only after the user taps Call or Accept.
///
/// Group calls are a mesh: one WebRTC connection to each other person (all sharing one
/// camera/mic, held by [engine]). For each pair, the person with the smaller account id sends
/// the offer, so nobody offers twice.
class CallController extends ChangeNotifier {
  CallController({required this.signalling, required this.events, required this.myAccount, required this.myDevice, CallEngine Function()? engineFactory})
      : _engineFactory = engineFactory ?? WebRtcEngine.new {
    _sub = events.listen(_onEvent);
  }

  final CallSignalling signalling;
  final Stream<Map<String, dynamic>> events;
  final String Function() myAccount, myDevice;
  final CallEngine Function() _engineFactory;
  late final StreamSubscription<Map<String, dynamic>> _sub;

  CallPhase phase = CallPhase.idle;
  Map<String, dynamic>? call;
  String? peerName, callerName, conversationId, endedReason, error;
  bool video = false, micOn = true, cameraOn = true, speakerOn = false, remoteCameraOn = true;
  CallEngine? engine;
  Duration elapsed = Duration.zero;
  List<Map<String, dynamic>> _ice = const [];
  Timer? _ticker, _reconnectTimer, _clearTimer;
  DateTime? _connectedAt;
  bool get isCaller => call?['caller_id'] == myAccount();
  bool get isGroup => call?['group'] == true;

  /// Group calls: one connection per other person in the call (account id → engine).
  final peers = <String, CallEngine>{};
  final _peerReady = <String, Future<CallEngine>>{};
  final peerCamera = <String, bool>{};
  final _connectedPeers = <String>{};
  Timer? _groupRingTimer;

  /// Group calls: the people (other than me) in the call right now.
  List<String> get groupPresent {
    final c = call;
    if (c == null) return const [];
    return [
      if (c['caller_left'] != true && c['caller_id'] != myAccount()) c['caller_id'] as String,
      for (final p in (c['participants'] as List? ?? const []).cast<Map>())
        if (p['state'] == 'joined' && p['account_id'] != myAccount()) p['account_id'] as String,
    ];
  }

  /// Display name for someone in this call's chat.
  String nameOf(String account) => peerNameFor?.call(conversationId ?? '', account) ?? 'Someone';
  String? get callId => call?['id'] as String?;
  bool get active => phase != CallPhase.idle && phase != CallPhase.ended;

  static List<Map<String, dynamic>> _iceOf(Map<String, dynamic> r) => [for (final s in (r['ice_servers'] as List? ?? const [])) (s as Map).cast<String, dynamic>()];

  void _set(CallPhase p) {
    phase = p;
    notifyListeners();
  }

  // ---- user actions ----

  Future<void> start(String conversationId, String peerName, {required bool video}) async {
    if (active) return;
    _reset();
    this.conversationId = conversationId;
    this.peerName = peerName;
    this.video = video;
    cameraOn = video;
    speakerOn = video;
    _set(CallPhase.outgoing);
    try {
      // Open media first: video calls show a camera preview while ringing.
      engine = _engineFactory();
      _wire(engine!);
      await engine!.prepare(video: video); // permission prompt before anyone is rung
      final r = await signalling.startCall(conversationId, video: video);
      call = (r['call'] as Map).cast<String, dynamic>();
      _ice = _iceOf(r);
      if (call!['outcome'] == 'busy') return _end('busy');
      if (isGroup) {
        await engine!.setSpeaker(speakerOn);
        final ringingMine = call!['caller_id'] == myAccount() && call!['caller_left'] != true && call!['state'] == 'ringing';
        if (!ringingMine) {
          // A group call is already going on in this chat: join it.
          video = call!['video'] == true && video;
          final a = await signalling.acceptCall(callId!);
          call = (a['call'] as Map).cast<String, dynamic>();
          _set(CallPhase.connecting);
        }
        _syncGroup();
        notifyListeners();
        return;
      }
      await engine!.connect(iceServers: _ice);
      await engine!.setSpeaker(speakerOn);
      notifyListeners();
    } on ApiException catch (e) {
      error = e.message;
      _end('failed');
    } catch (e) {
      debugPrint('call start failed: $e');
      error = video ? 'Pingo needs camera and microphone access for video calls.' : 'Pingo needs microphone access for calls.';
      final id = callId;
      if (id != null) unawaited(signalling.endCall(id, reason: 'failed').catchError((_) => <String, dynamic>{}));
      _end('failed');
    }
  }

  Future<void> accept() async {
    final id = callId;
    if (phase != CallPhase.incoming || id == null) return;
    _set(CallPhase.connecting);
    try {
      engine = _engineFactory();
      _wire(engine!);
      await engine!.prepare(video: video);
      _ice = _iceOf(await signalling.iceServers());
      if (isGroup) {
        _groupRingTimer?.cancel();
        await engine!.setSpeaker(speakerOn);
        final r = await signalling.acceptCall(id);
        call = (r['call'] as Map).cast<String, dynamic>();
        _syncGroup();
        notifyListeners();
        return;
      }
      await engine!.connect(iceServers: _ice); // ready before the caller's offer can arrive
      await engine!.setSpeaker(speakerOn);
      final r = await signalling.acceptCall(id);
      call = (r['call'] as Map).cast<String, dynamic>();
      notifyListeners(); // the caller sends the offer once it sees we answered
    } on ApiException catch (e) {
      error = e.message;
      _end('failed');
    } catch (e) {
      debugPrint('call accept failed: $e');
      error = video ? 'Pingo needs camera and microphone access to answer.' : 'Pingo needs microphone access to answer.';
      unawaited(signalling.declineCall(id).catchError((_) => <String, dynamic>{}));
      _end('failed');
    }
  }

  Future<void> decline() async {
    final id = callId;
    if (id == null) return;
    _end('declined');
    try {
      await signalling.declineCall(id);
    } catch (_) {}
  }

  Future<void> hangUp() async {
    final id = callId;
    final reason = isGroup && phase != CallPhase.outgoing ? 'left' : (phase == CallPhase.outgoing ? 'cancelled' : 'completed');
    _end(reason);
    if (id != null) {
      try {
        await signalling.endCall(id);
      } catch (_) {}
    }
  }

  Future<void> toggleMic() async {
    micOn = !micOn;
    await engine?.setMic(micOn);
    notifyListeners();
  }

  Future<void> toggleCamera() async {
    if (!video) return isGroup ? null : upgradeToVideo();
    cameraOn = !cameraOn;
    await engine?.setCamera(cameraOn);
    _signal('media', {'camera': cameraOn});
    notifyListeners();
  }

  Future<void> switchCamera() async => engine?.switchCamera();

  Future<void> toggleSpeaker() async {
    speakerOn = !speakerOn;
    await engine?.setSpeaker(speakerOn);
    notifyListeners();
  }

  /// Voice → video during a connected call: adds the camera and renegotiates.
  Future<void> upgradeToVideo() async {
    final e = engine;
    if (e == null || phase != CallPhase.connected) return;
    try {
      await e.addVideo();
      video = cameraOn = true;
      notifyListeners();
      _signal('offer', await e.createOffer());
      _signal('media', {'camera': true});
    } catch (_) {
      error = 'Couldn’t turn on the camera.';
      notifyListeners();
    }
  }

  void dismissEnded() {
    if (phase == CallPhase.ended) _reset();
  }

  // ---- signalling ----

  void _signal(String kind, Map<String, dynamic> data, {String? to}) {
    final id = callId;
    if (id == null) return;
    signalling.callSignal(id, kind, data, to: to).catchError((_) {});
  }

  // ---- group calls ----

  bool get _inGroupCall => isGroup && (phase == CallPhase.outgoing || phase == CallPhase.connecting || phase == CallPhase.connected || phase == CallPhase.reconnecting);

  Future<CallEngine> _peer(String id) => _peerReady[id] ??= () async {
        final e = _engineFactory();
        peers[id] = e;
        e.onIceCandidate = (c) => _signal('ice', c, to: id);
        e.onRemoteMedia = notifyListeners;
        e.onConnectionState = (s) => _peerState(id, s);
        await e.prepareShared(engine!, video: video);
        await e.connect(iceServers: _ice);
        return e;
      }();

  void _dropPeer(String id) {
    _peerReady.remove(id);
    peerCamera.remove(id);
    _connectedPeers.remove(id);
    peers.remove(id)?.close();
  }

  /// Opens connections to people who joined, closes those to people who left.
  void _syncGroup() {
    if (!_inGroupCall || engine == null) return;
    final present = groupPresent.toSet();
    for (final id in peers.keys.toList()) {
      if (!present.contains(id)) _dropPeer(id);
    }
    final me = myAccount();
    for (final id in present) {
      if (_peerReady.containsKey(id) || me.compareTo(id) >= 0) continue; // the smaller id offers
      _peer(id).then((e) => e.createOffer()).then((o) => _signal('offer', o, to: id)).catchError((_) {});
    }
    if (present.isNotEmpty && phase == CallPhase.outgoing) _set(CallPhase.connecting);
    notifyListeners();
  }

  void _peerState(String id, String s) {
    switch (s) {
      case 'connected':
        _connectedPeers.add(id);
        if (phase != CallPhase.connected) {
          _connectedAt ??= DateTime.now();
          _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) {
            elapsed = DateTime.now().difference(_connectedAt!);
            notifyListeners();
          });
          _set(CallPhase.connected);
        } else {
          notifyListeners();
        }
      case 'disconnected' || 'failed':
        _connectedPeers.remove(id);
        if (myAccount().compareTo(id) < 0) {
          peers[id]?.createOffer(iceRestart: true).then((o) => _signal('offer', o, to: id)).catchError((_) {});
        }
        notifyListeners();
    }
  }

  bool peerConnected(String id) => _connectedPeers.contains(id);

  Future<void> _onGroupSignal(String from, String kind, Map<String, dynamic> data) async {
    if (!_inGroupCall || from == myAccount()) return;
    switch (kind) {
      case 'offer':
        final e = await _peer(from);
        _signal('answer', await e.answer(data), to: from);
      case 'answer':
        await (await _peerReady[from])?.setAnswer(data);
      case 'ice':
        await (await _peer(from)).addIce(data);
      case 'media':
        peerCamera[from] = data['camera'] != false;
        notifyListeners();
    }
  }

  void _wire(CallEngine e) {
    e.onIceCandidate = (c) => _signal('ice', c);
    e.onRemoteMedia = notifyListeners;
    e.onConnectionState = (s) {
      switch (s) {
        case 'connected':
          _reconnectTimer?.cancel();
          if (phase != CallPhase.connected) {
            _connectedAt ??= DateTime.now();
            _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) {
              elapsed = DateTime.now().difference(_connectedAt!);
              notifyListeners();
            });
            _set(CallPhase.connected);
          }
        case 'disconnected' || 'failed':
          if (phase == CallPhase.connected || phase == CallPhase.connecting || phase == CallPhase.reconnecting) {
            _set(CallPhase.reconnecting);
            // Wi-Fi ↔ mobile data or a brief drop: the caller restarts ICE; give up after 30 s.
            if (isCaller) {
              engine?.createOffer(iceRestart: true).then((o) => _signal('offer', o)).catchError((_) {});
            }
            _reconnectTimer ??= Timer(const Duration(seconds: 30), () {
              error = 'The connection was lost.';
              final id = callId;
              _end('failed');
              if (id != null) signalling.endCall(id, reason: 'failed').catchError((_) => <String, dynamic>{});
            });
          }
      }
    };
  }

  /// After network changes / app resume: ask for an ICE restart if we're not connected.
  void nudge() {
    if (_inGroupCall) {
      for (final id in peers.keys) {
        if (!_connectedPeers.contains(id) && myAccount().compareTo(id) < 0) {
          peers[id]!.createOffer(iceRestart: true).then((o) => _signal('offer', o, to: id)).catchError((_) {});
        }
      }
      return;
    }
    if (phase == CallPhase.reconnecting && isCaller) {
      engine?.createOffer(iceRestart: true).then((o) => _signal('offer', o)).catchError((_) {});
    }
  }

  Future<void> _onEvent(Map<String, dynamic> e) async {
    switch (e['type']) {
      case 'call.incoming':
        final c = (e['call'] as Map).cast<String, dynamic>();
        if (active) {
          // Already in a call: tell the new caller we're busy (declines this one only).
          unawaited(signalling.declineCall(c['id'] as String).catchError((_) => <String, dynamic>{}));
          return;
        }
        _reset();
        call = c;
        video = c['video'] == true;
        cameraOn = video;
        speakerOn = video;
        conversationId = c['conversation_id'] as String?;
        callerName = peerNameFor?.call(conversationId ?? '', c['caller_id'] as String) ?? 'Someone';
        peerName = c['group'] == true ? (titleFor?.call(conversationId ?? '') ?? 'Group call') : callerName;
        _set(CallPhase.incoming);
        if (c['group'] == true) {
          // Others may already be talking; stop ringing after a while (they can still join from the chat).
          _groupRingTimer?.cancel();
          _groupRingTimer = Timer(const Duration(seconds: 45), () {
            if (phase == CallPhase.incoming) _end('missed_group');
          });
        }
      case 'call.update':
        final c = (e['call'] as Map).cast<String, dynamic>();
        if (c['id'] != callId) return;
        call = c;
        if (c['state'] == 'ended') {
          _end(c['outcome'] as String? ?? 'completed');
          return;
        }
        if (c['group'] == true) {
          final mine = (c['participants'] as List).cast<Map>().where((p) => p['account_id'] == myAccount()).firstOrNull;
          if (phase == CallPhase.incoming && mine?['state'] == 'joined' && mine?['device_id'] != myDevice()) {
            _end('answered_elsewhere');
            return;
          }
          if (phase == CallPhase.incoming && mine?['state'] == 'declined') {
            _end('declined');
            return;
          }
          _syncGroup();
          notifyListeners();
          return;
        }
        if (c['state'] == 'active') {
          final mine = (c['participants'] as List).cast<Map>().where((p) => p['account_id'] == myAccount()).firstOrNull;
          if (!isCaller && phase == CallPhase.incoming && mine?['device_id'] != myDevice()) {
            _end('answered_elsewhere');
            return;
          }
          if (isCaller && phase == CallPhase.outgoing) {
            _set(CallPhase.connecting);
            try {
              _signal('offer', await engine!.createOffer());
            } catch (_) {
              error = 'Couldn’t start the call.';
              await hangUp();
            }
          }
        }
      case 'call.signal':
        if (e['call_id'] != callId || engine == null) return;
        final data = (e['data'] as Map).cast<String, dynamic>();
        if (isGroup) {
          try {
            await _onGroupSignal(e['from'] as String? ?? '', e['kind'] as String? ?? '', data);
          } catch (_) {/* stale signal: ICE restart recovers */}
          return;
        }
        try {
          switch (e['kind']) {
            case 'offer':
              final ans = await engine!.answer(data);
              _signal('answer', ans);
            case 'answer':
              await engine!.setAnswer(data);
            case 'ice':
              await engine!.addIce(data);
            case 'media':
              remoteCameraOn = data['camera'] != false;
              if (data['camera'] == true && !video) video = true;
              notifyListeners();
          }
        } catch (_) {/* stale or out-of-order signal: ICE restart recovers */}
    }
  }

  /// After opening Pingo from an "Incoming call" notification (or on start): if a call is
  /// still ringing for us, show it.
  Future<void> resumeRinging(Future<Map<String, dynamic>> Function() fetchActive) async {
    if (active) return;
    try {
      final r = await fetchActive();
      final c = (r['call'] as Map?)?.cast<String, dynamic>();
      if (c == null || c['state'] != 'ringing' || c['caller_id'] == myAccount()) return;
      final me = (c['participants'] as List).cast<Map>().where((p) => p['account_id'] == myAccount()).firstOrNull;
      if (me == null || me['state'] != 'invited') return;
      await _onEvent({'type': 'call.incoming', 'call': c});
    } catch (_) {}
  }

  /// Resolves a display name for incoming calls (set by the app).
  String? Function(String conversationId, String accountId)? peerNameFor;

  /// Resolves a group's name (set by the app).
  String? Function(String conversationId)? titleFor;

  void _end(String reason) {
    if (phase == CallPhase.idle) return;
    endedReason = reason;
    _ticker?.cancel();
    _reconnectTimer?.cancel();
    _ticker = _reconnectTimer = null;
    _groupRingTimer?.cancel();
    for (final id in peers.keys.toList()) {
      _dropPeer(id);
    }
    final e = engine;
    engine = null;
    e?.close();
    _set(CallPhase.ended);
    _clearTimer?.cancel();
    _clearTimer = Timer(const Duration(seconds: 2), dismissEnded);
  }

  void _reset() {
    _clearTimer?.cancel();
    phase = CallPhase.idle;
    call = null;
    endedReason = error = callerName = null;
    micOn = true;
    remoteCameraOn = true;
    elapsed = Duration.zero;
    _connectedAt = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _sub.cancel();
    _ticker?.cancel();
    _reconnectTimer?.cancel();
    _clearTimer?.cancel();
    _groupRingTimer?.cancel();
    for (final p in peers.values) {
      p.close();
    }
    engine?.close();
    super.dispose();
  }
}
