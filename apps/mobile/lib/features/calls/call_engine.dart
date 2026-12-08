import 'package:flutter_webrtc/flutter_webrtc.dart';

/// Media side of a call. The real implementation is WebRTC (DTLS-SRTP media, peer-to-peer or
/// via TURN); tests use a fake.
abstract class CallEngine {
  void Function(Map<String, dynamic> candidate)? onIceCandidate;
  void Function(String state)? onConnectionState; // new|checking|connected|disconnected|failed|closed
  void Function()? onRemoteMedia;

  /// Opens camera/mic (asks permission) and the local preview. Throws if denied.
  Future<void> prepare({required bool video});

  /// Group calls: one connection per person, all sharing [primary]'s camera/mic.
  Future<void> prepareShared(CallEngine primary, {required bool video}) => prepare(video: video);

  /// Creates the peer connection with the local tracks.
  Future<void> connect({required List<Map<String, dynamic>> iceServers});
  Future<Map<String, dynamic>> createOffer({bool iceRestart = false});
  Future<Map<String, dynamic>> answer(Map<String, dynamic> offer);
  Future<void> setAnswer(Map<String, dynamic> answer);
  Future<void> addIce(Map<String, dynamic> candidate);
  Future<void> setMic(bool on);
  Future<void> setCamera(bool on);

  /// Adds a camera track to an audio call; the caller must renegotiate.
  Future<void> addVideo();
  Future<void> switchCamera();
  Future<void> setSpeaker(bool on);
  Future<void> close();

  RTCVideoRenderer? get localRenderer;
  RTCVideoRenderer? get remoteRenderer;
}

class WebRtcEngine extends CallEngine {
  RTCPeerConnection? _pc;
  MediaStream? _local;
  final _remote = <MediaStream>[];
  final _pendingIce = <RTCIceCandidate>[];
  bool _remoteSet = false;
  RTCVideoRenderer? _lr, _rr;

  @override
  RTCVideoRenderer? get localRenderer => _lr;
  @override
  RTCVideoRenderer? get remoteRenderer => _rr;

  Future<MediaStream> _media(bool video) => navigator.mediaDevices.getUserMedia({
        'audio': {'echoCancellation': true, 'noiseSuppression': true, 'autoGainControl': true},
        'video': video ? {'facingMode': 'user', 'width': {'ideal': 1280}, 'height': {'ideal': 720}} : false,
      });

  bool _video = false;
  bool _ownsLocal = true;

  @override
  Future<void> prepareShared(CallEngine primary, {required bool video}) async {
    if (primary is! WebRtcEngine || primary._local == null) return prepare(video: video);
    _ownsLocal = false;
    _video = primary._video;
    _local = primary._local;
    _lr = primary._lr;
    _rr = RTCVideoRenderer();
    await _rr!.initialize();
  }

  @override
  Future<void> prepare({required bool video}) async {
    _video = video;
    _lr = RTCVideoRenderer();
    _rr = RTCVideoRenderer();
    await _lr!.initialize();
    await _rr!.initialize();
    _local = await _media(video); // throws if permission is denied
    _lr!.srcObject = _local;
  }

  @override
  Future<void> connect({required List<Map<String, dynamic>> iceServers}) async {
    final video = _video;
    final pc = await createPeerConnection({'iceServers': iceServers, 'sdpSemantics': 'unified-plan', 'bundlePolicy': 'max-bundle'});
    _pc = pc;
    for (final t in _local!.getTracks()) {
      await pc.addTrack(t, _local!);
    }
    if (!video) {
      // Keep a video transceiver so either side can turn the camera on later.
      await pc.addTransceiver(kind: RTCRtpMediaType.RTCRtpMediaTypeVideo, init: RTCRtpTransceiverInit(direction: TransceiverDirection.RecvOnly));
    }
    pc.onIceCandidate = (c) {
      if (c.candidate != null) onIceCandidate?.call({'candidate': c.candidate, 'sdpMid': c.sdpMid, 'sdpMLineIndex': c.sdpMLineIndex});
    };
    pc.onTrack = (e) {
      if (e.streams.isNotEmpty) {
        _remote
          ..clear()
          ..add(e.streams.first);
        _rr!.srcObject = e.streams.first;
        onRemoteMedia?.call();
      }
    };
    pc.onIceConnectionState = (s) => onConnectionState?.call(switch (s) {
          RTCIceConnectionState.RTCIceConnectionStateConnected || RTCIceConnectionState.RTCIceConnectionStateCompleted => 'connected',
          RTCIceConnectionState.RTCIceConnectionStateDisconnected => 'disconnected',
          RTCIceConnectionState.RTCIceConnectionStateFailed => 'failed',
          RTCIceConnectionState.RTCIceConnectionStateClosed => 'closed',
          RTCIceConnectionState.RTCIceConnectionStateChecking => 'checking',
          _ => 'new',
        });
  }

  @override
  Future<Map<String, dynamic>> createOffer({bool iceRestart = false}) async {
    final o = await _pc!.createOffer({if (iceRestart) 'iceRestart': true});
    await _pc!.setLocalDescription(o);
    return {'sdp': o.sdp, 'type': o.type};
  }

  Future<void> _flushIce() async {
    _remoteSet = true;
    for (final c in _pendingIce) {
      await _pc!.addCandidate(c);
    }
    _pendingIce.clear();
  }

  @override
  Future<Map<String, dynamic>> answer(Map<String, dynamic> offer) async {
    await _pc!.setRemoteDescription(RTCSessionDescription(offer['sdp'] as String, offer['type'] as String));
    await _flushIce();
    final a = await _pc!.createAnswer();
    await _pc!.setLocalDescription(a);
    return {'sdp': a.sdp, 'type': a.type};
  }

  @override
  Future<void> setAnswer(Map<String, dynamic> answer) async {
    await _pc!.setRemoteDescription(RTCSessionDescription(answer['sdp'] as String, answer['type'] as String));
    await _flushIce();
  }

  @override
  Future<void> addIce(Map<String, dynamic> c) async {
    final cand = RTCIceCandidate(c['candidate'] as String?, c['sdpMid'] as String?, (c['sdpMLineIndex'] as num?)?.toInt());
    if (_remoteSet) {
      await _pc?.addCandidate(cand);
    } else {
      _pendingIce.add(cand);
    }
  }

  @override
  Future<void> setMic(bool on) async {
    for (final t in _local?.getAudioTracks() ?? const <MediaStreamTrack>[]) {
      t.enabled = on;
    }
  }

  @override
  Future<void> setCamera(bool on) async {
    for (final t in _local?.getVideoTracks() ?? const <MediaStreamTrack>[]) {
      t.enabled = on;
    }
  }

  @override
  Future<void> addVideo() async {
    if ((_local?.getVideoTracks() ?? const []).isNotEmpty) return;
    final cam = await navigator.mediaDevices.getUserMedia({'audio': false, 'video': {'facingMode': 'user'}});
    final track = cam.getVideoTracks().first;
    await _local!.addTrack(track);
    _lr!.srcObject = _local;
    final trs = await _pc!.getTransceivers();
    final video = trs.where((t) => t.receiver.track?.kind == 'video').firstOrNull;
    if (video != null) {
      await video.sender.replaceTrack(track);
      await video.setDirection(TransceiverDirection.SendRecv);
    } else {
      await _pc!.addTrack(track, _local!);
    }
  }

  @override
  Future<void> switchCamera() async {
    final v = _local?.getVideoTracks() ?? const <MediaStreamTrack>[];
    if (v.isNotEmpty) await Helper.switchCamera(v.first);
  }

  @override
  Future<void> setSpeaker(bool on) async {
    try {
      await Helper.setSpeakerphoneOn(on); // Android/iOS; Bluetooth headsets are used automatically when connected
    } catch (_) {/* not supported on web/desktop */}
  }

  @override
  Future<void> close() async {
    if (_ownsLocal) {
      for (final t in _local?.getTracks() ?? const <MediaStreamTrack>[]) {
        await t.stop();
      }
      await _local?.dispose();
    }
    await _pc?.close();
    _rr?.srcObject = null;
    await _rr?.dispose();
    if (_ownsLocal) {
      _lr?.srcObject = null;
      await _lr?.dispose();
    }
    _pc = null;
    _local = null;
    _lr = _rr = null;
  }
}
