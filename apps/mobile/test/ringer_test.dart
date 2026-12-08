import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pingo/features/calls/call_controller.dart';
import 'package:pingo/features/calls/ringer.dart';

class FakeAudio implements RingerAudio {
  final log = <String>[];
  @override
  Future<void> loop(String asset, double volume) async => log.add('loop $asset');
  @override
  Future<void> stop() async => log.add('stop');
}

class FakeSignalling implements CallSignalling {
  @override
  Future<Map<String, dynamic>> startCall(String c, {required bool video}) async => {'call': {'id': 'c1', 'caller_id': 'me', 'state': 'ringing', 'participants': []}};
  @override
  Future<Map<String, dynamic>> acceptCall(String id) async => {'call': {'id': 'c1', 'state': 'active', 'participants': []}};
  @override
  Future<Map<String, dynamic>> declineCall(String id) async => {};
  @override
  Future<Map<String, dynamic>> endCall(String id, {String? reason}) async => {};
  @override
  Future<void> callSignal(String id, String kind, Map<String, dynamic> data, {String? to}) async {}
  @override
  Future<Map<String, dynamic>> iceServers() async => {};
}

void main() {
  Future<void> pump() => Future<void>.delayed(Duration.zero);

  test('incoming call rings with the chosen ringtone and stops when declined', () async {
    final events = StreamController<Map<String, dynamic>>.broadcast();
    final calls = CallController(signalling: FakeSignalling(), events: events.stream, myAccount: () => 'peer', myDevice: () => 'd');
    final audio = FakeAudio();
    var tone = 'rock';
    Ringer(calls: calls, ringtone: () => tone, audio: audio, vibrate: false);
    events.add({'type': 'call.incoming', 'call': {'id': 'c1', 'caller_id': 'me', 'conversation_id': 'x', 'video': false, 'state': 'ringing', 'participants': []}});
    await pump();
    await pump();
    expect(audio.log, contains('loop sounds/ring_rock.mp3'));
    await calls.decline();
    await pump();
    expect(audio.log.last, 'stop');

    // Silent: no sound at all.
    calls.dismissEnded();
    audio.log.clear();
    tone = 'silent';
    events.add({'type': 'call.incoming', 'call': {'id': 'c2', 'caller_id': 'me', 'conversation_id': 'x', 'video': false, 'state': 'ringing', 'participants': []}});
    await pump();
    await pump();
    expect(audio.log.where((l) => l.startsWith('loop')), isEmpty);
  });

  test('every ringtone file exists', () {
    for (final (id, _) in ringtones) {
      if (id == 'silent') continue;
      expect(File('assets/${ringtoneAsset(id)}').existsSync(), isTrue, reason: id);
    }
    expect(File('assets/sounds/ringback.mp3').existsSync(), isTrue);
  });
}
