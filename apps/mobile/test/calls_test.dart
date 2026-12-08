import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:pingo/features/calls/call_controller.dart';
import 'package:pingo/features/calls/call_engine.dart';

class FakeEngine extends CallEngine {
  final log = <String>[];
  bool denyPermission = false;
  @override
  RTCVideoRenderer? get localRenderer => null;
  @override
  RTCVideoRenderer? get remoteRenderer => null;
  @override
  Future<void> prepare({required bool video}) async {
    if (denyPermission) throw Exception('NotAllowedError');
    log.add('prepare video=$video');
  }

  @override
  Future<void> connect({required List<Map<String, dynamic>> iceServers}) async => log.add('connect ${iceServers.length}');
  @override
  Future<Map<String, dynamic>> createOffer({bool iceRestart = false}) async {
    log.add(iceRestart ? 'offer restart' : 'offer');
    return {'type': 'offer', 'sdp': 'o'};
  }

  @override
  Future<Map<String, dynamic>> answer(Map<String, dynamic> offer) async {
    log.add('answer');
    return {'type': 'answer', 'sdp': 'a'};
  }

  @override
  Future<void> setAnswer(Map<String, dynamic> answer) async => log.add('setAnswer');
  @override
  Future<void> addIce(Map<String, dynamic> c) async => log.add('ice');
  @override
  Future<void> setMic(bool on) async => log.add('mic $on');
  @override
  Future<void> setCamera(bool on) async => log.add('camera $on');
  @override
  Future<void> addVideo() async => log.add('addVideo');
  @override
  Future<void> switchCamera() async => log.add('switch');
  @override
  Future<void> setSpeaker(bool on) async => log.add('speaker $on');
  @override
  Future<void> close() async => log.add('close');
}

class FakeSignalling implements CallSignalling {
  final sent = <String>[];
  String outcome = '';
  Map<String, dynamic> call(String state, {String? outcome}) => {
        'id': 'c1',
        'conversation_id': 'conv',
        'caller_id': 'me',
        'video': true,
        'state': state,
        'outcome': ?outcome,
        'participants': [
          {'account_id': 'peer', 'state': 'invited'}
        ],
      };
  @override
  Future<Map<String, dynamic>> startCall(String c, {required bool video}) async {
    sent.add('start $c video=$video');
    return {'call': call(outcome == 'busy' ? 'ended' : 'ringing', outcome: outcome == 'busy' ? 'busy' : null), 'ice_servers': [{'urls': ['stun:x']}]};
  }

  @override
  Future<Map<String, dynamic>> acceptCall(String id) async {
    sent.add('accept');
    return {'call': call('active')};
  }

  @override
  Future<Map<String, dynamic>> declineCall(String id) async {
    sent.add('decline');
    return {};
  }

  @override
  Future<Map<String, dynamic>> endCall(String id, {String? reason}) async {
    sent.add('end${reason == null ? '' : ' $reason'}');
    return {};
  }

  @override
  Future<void> callSignal(String id, String kind, Map<String, dynamic> data, {String? to}) async => sent.add(to == null ? "signal $kind" : "signal $kind to=$to");
  @override
  Future<Map<String, dynamic>> iceServers() async => {'ice_servers': []};
}

void main() {
  late StreamController<Map<String, dynamic>> events;
  late FakeSignalling sig;
  late FakeEngine eng;
  CallController make(String me, String device) => CallController(
      signalling: sig, events: events.stream, myAccount: () => me, myDevice: () => device, engineFactory: () => eng);

  setUp(() {
    events = StreamController.broadcast();
    sig = FakeSignalling();
    eng = FakeEngine();
  });

  Future<void> pump() => Future<void>.delayed(Duration.zero);

  test('outgoing video call: media before ringing, offer after answer, controls, hang up', () async {
    final c = make('me', 'd1');
    await c.start('conv', 'Bob', video: true);
    expect(eng.log.first, 'prepare video=true'); // permission/preview before the callee is rung
    expect(sig.sent.first, 'start conv video=true');
    expect(c.phase, CallPhase.outgoing);
    events.add({'type': 'call.update', 'call': sig.call('active')});
    await pump();
    expect(c.phase, CallPhase.connecting);
    expect(sig.sent, contains('signal offer'));
    events.add({'type': 'call.signal', 'call_id': 'c1', 'kind': 'answer', 'data': {'type': 'answer', 'sdp': 'a'}});
    events.add({'type': 'call.signal', 'call_id': 'c1', 'kind': 'ice', 'data': {'candidate': 'x'}});
    await pump();
    expect(eng.log, containsAll(['setAnswer', 'ice']));
    eng.onConnectionState!('connected');
    expect(c.phase, CallPhase.connected);
    await c.toggleMic();
    await c.toggleCamera();
    await c.switchCamera();
    await c.toggleSpeaker();
    expect(eng.log, containsAll(['mic false', 'camera false', 'switch']));
    expect(sig.sent, contains('signal media'));
    // Network drop → reconnecting + ICE restart from the caller; recovery → connected.
    eng.onConnectionState!('disconnected');
    expect(c.phase, CallPhase.reconnecting);
    await pump();
    expect(eng.log, contains('offer restart'));
    eng.onConnectionState!('connected');
    expect(c.phase, CallPhase.connected);
    await c.hangUp();
    expect(c.phase, CallPhase.ended);
    expect(sig.sent.last, 'end');
    expect(eng.log.last, 'close'); // tracks released
  });

  test('incoming call: accept connects before answering; decline; answered elsewhere', () async {
    final c = make('peer', 'd2');
    final incoming = {...sig.call('ringing'), 'video': false};
    events.add({'type': 'call.incoming', 'call': incoming});
    await pump();
    expect(c.phase, CallPhase.incoming);
    expect(eng.log, isEmpty); // nothing opens until the user accepts
    await c.accept();
    expect(eng.log.take(2), ['prepare video=false', 'connect 0']);
    expect(sig.sent, contains('accept'));
    events.add({'type': 'call.signal', 'call_id': 'c1', 'kind': 'offer', 'data': {'type': 'offer', 'sdp': 'o'}});
    await pump();
    expect(sig.sent, contains('signal answer'));
    // Voice → video upgrade renegotiates.
    eng.onConnectionState!('connected');
    await c.upgradeToVideo();
    expect(c.video, isTrue);
    expect(eng.log, containsAll(['addVideo', 'offer']));
    events.add({'type': 'call.update', 'call': sig.call('ended', outcome: 'completed')});
    await pump();
    expect(c.phase, CallPhase.ended);

    // Another device answers → this one stops ringing.
    c.dismissEnded();
    events.add({'type': 'call.incoming', 'call': incoming});
    await pump();
    final answered = sig.call('active')
      ..['participants'] = [
        {'account_id': 'peer', 'device_id': 'other', 'state': 'joined'}
      ];
    events.add({'type': 'call.update', 'call': answered});
    await pump();
    expect(c.endedReason, 'answered_elsewhere');

    // Decline.
    c.dismissEnded();
    events.add({'type': 'call.incoming', 'call': incoming});
    await pump();
    await c.decline();
    expect(sig.sent.last, 'decline');
    expect(c.endedReason, 'declined');
  });

  test('busy, permission denied and a second incoming call while in a call', () async {
    sig.outcome = 'busy';
    final c = make('me', 'd1');
    await c.start('conv', 'Bob', video: false);
    expect(c.endedReason, 'busy');

    c.dismissEnded();
    sig.outcome = '';
    eng.denyPermission = true;
    sig.sent.clear();
    await c.start('conv', 'Bob', video: true);
    expect(c.endedReason, 'failed');
    expect(c.error, contains('camera'));
    expect(sig.sent, isEmpty); // nobody was rung

    c.dismissEnded();
    eng.denyPermission = false;
    await c.start('conv', 'Bob', video: false);
    events.add({'type': 'call.incoming', 'call': {...sig.call('ringing'), 'id': 'c2', 'caller_id': 'carol'}});
    await pump();
    expect(c.callId, 'c1');
    expect(sig.sent.last, 'decline'); // the new caller gets "declined"; our call continues
  });

  test('opening Pingo from an "Incoming call" notification shows the ringing call', () async {
    final c = make('peer', 'd2');
    await c.resumeRinging(() async => {'call': {...sig.call('ringing'), 'video': true}});
    await pump();
    expect(c.phase, CallPhase.incoming);
    expect(c.video, isTrue);
    // Nothing ringing (already answered elsewhere / ended): nothing shown.
    final d = make('peer', 'd3');
    await d.resumeRinging(() async => {'call': null});
    expect(d.phase, CallPhase.idle);
  });

  group('group calls (mesh)', () {
    Map<String, dynamic> gcall(String state, Map<String, String> parts, {String caller = 'a', bool callerLeft = false}) => {
          'id': 'g1',
          'conversation_id': 'grp',
          'caller_id': caller,
          'caller_left': callerLeft,
          'group': true,
          'video': false,
          'state': state,
          'participants': [for (final e in parts.entries) {'account_id': e.key, 'state': e.value, if (e.value == 'joined') 'device_id': 'dev-${e.key}'}],
        };

    test('caller offers to each person who joins; leaving people are dropped', () async {
      final engines = <FakeEngine>[];
      final gs = _GroupSignalling(gcall('ringing', {'b': 'invited', 'c': 'invited'}));
      final c = CallController(signalling: gs, events: events.stream, myAccount: () => 'a', myDevice: () => 'dev-a', engineFactory: () {
        final e = FakeEngine();
        engines.add(e);
        return e;
      });
      await c.start('grp', 'Crew', video: false);
      expect(c.phase, CallPhase.outgoing);
      expect(engines.single.log, isNot(contains(startsWith('connect')))); // the shared mic has no connection of its own
      events.add({'type': 'call.update', 'call': gcall('active', {'b': 'joined', 'c': 'invited'})});
      await pump();
      await pump();
      expect(c.phase, CallPhase.connecting);
      expect(gs.sent, contains('signal offer to=b'));
      events.add({'type': 'call.update', 'call': gcall('active', {'b': 'joined', 'c': 'joined'})});
      await pump();
      await pump();
      expect(gs.sent, contains('signal offer to=c'));
      expect(c.peers.keys, unorderedEquals(['b', 'c']));
      events.add({'type': 'call.signal', 'call_id': 'g1', 'from': 'b', 'kind': 'answer', 'data': {'type': 'answer', 'sdp': 'x'}});
      await pump();
      final eb = c.peers['b'] as FakeEngine;
      expect(eb.log, contains('setAnswer'));
      eb.onConnectionState!('connected');
      expect(c.phase, CallPhase.connected);
      events.add({'type': 'call.update', 'call': gcall('active', {'b': 'left', 'c': 'joined'})});
      await pump();
      expect(c.peers.keys, ['c']);
      expect(eb.log.last, 'close');
      await c.hangUp();
      expect(c.endedReason, 'left');
      expect(gs.sent.last, 'end');
    });

    test('joining a call already going on: answers offers from people with smaller ids', () async {
      final gs = _GroupSignalling(gcall('active', {'b': 'joined', 'z': 'invited'}));
      final c = CallController(signalling: gs, events: events.stream, myAccount: () => 'z', myDevice: () => 'dev-z', engineFactory: FakeEngine.new);
      gs.afterAccept = gcall('active', {'b': 'joined', 'z': 'joined'});
      await c.start('grp', 'Crew', video: false);
      expect(gs.sent, contains('accept'));
      expect(gs.sent.where((x) => x.startsWith('signal offer')), isEmpty); // 'a' and 'b' offer to 'z'
      events.add({'type': 'call.signal', 'call_id': 'g1', 'from': 'a', 'kind': 'offer', 'data': {'type': 'offer', 'sdp': 'o'}});
      await pump();
      await pump();
      expect(gs.sent, contains('signal answer to=a'));
    });

    test('incoming group call shows the group name and who is calling', () async {
      final c = make('b', 'dev-b')
        ..titleFor = ((_) => 'Crew')
        ..peerNameFor = ((_, acc) => acc == 'a' ? 'Ann' : null);
      events.add({'type': 'call.incoming', 'call': gcall('ringing', {'b': 'invited'})});
      await pump();
      expect(c.phase, CallPhase.incoming);
      expect(c.peerName, 'Crew');
      expect(c.callerName, 'Ann');
    });
  });
}

class _GroupSignalling extends FakeSignalling {
  _GroupSignalling(this.initial);
  Map<String, dynamic> initial;
  Map<String, dynamic>? afterAccept;
  @override
  Future<Map<String, dynamic>> startCall(String c, {required bool video}) async {
    sent.add('start $c');
    return {'call': initial, 'ice_servers': []};
  }

  @override
  Future<Map<String, dynamic>> acceptCall(String id) async {
    sent.add('accept');
    return {'call': afterAccept ?? initial};
  }
}
