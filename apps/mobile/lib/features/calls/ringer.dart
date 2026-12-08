import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import 'call_controller.dart';

/// Pingo's original ringtones (synthesised in tools/ringtones: no third-party audio).
const ringtones = <(String id, String label)>[
  ('classic', 'Classic phone'),
  ('rock', 'Rock'),
  ('hiphop', 'Hip hop'),
  ('ambient', 'Ambient'),
  ('silent', 'Silent (vibrate only)'),
];

String ringtoneAsset(String id) => 'sounds/ring_$id.mp3';

/// Looping audio output (real: audioplayers; tests: a fake).
abstract class RingerAudio {
  Future<void> loop(String asset, double volume);
  Future<void> stop();
}

class _Audioplayers implements RingerAudio {
  final _p = AudioPlayer(playerId: 'pingo-ringer');
  @override
  Future<void> loop(String asset, double volume) async {
    await _p.setReleaseMode(ReleaseMode.loop);
    await _p.setVolume(volume);
    await _p.play(AssetSource(asset));
  }

  @override
  Future<void> stop() => _p.stop();
}

/// Plays the ringtone for incoming calls and the ringback for outgoing ones, and stops as soon
/// as the call is answered, declined or ends.
class Ringer {
  Ringer({required this.calls, required this.ringtone, RingerAudio? audio, this.vibrate = !kIsWeb}) : _audio = audio ?? _Audioplayers() {
    calls.addListener(_update);
  }

  final bool vibrate;

  final CallController calls;
  final String Function() ringtone;
  final RingerAudio _audio;
  CallPhase? _playing;
  Timer? _buzz;

  Future<void> _update() async {
    final phase = calls.phase;
    if (phase == _playing) return;
    await _stop();
    if (phase == CallPhase.incoming) {
      _playing = phase;
      final id = ringtone();
      if (id != 'silent') await _loop(ringtoneAsset(id));
      if (vibrate) {
        HapticFeedback.heavyImpact();
        _buzz = Timer.periodic(const Duration(milliseconds: 1500), (_) => HapticFeedback.heavyImpact());
      }
    } else if (phase == CallPhase.outgoing) {
      _playing = phase;
      await _loop('sounds/ringback.mp3', volume: 0.6);
    }
  }

  Future<void> _loop(String asset, {double volume = 1}) async {
    try {
      await _audio.loop(asset, volume);
    } catch (_) {/* audio unavailable (e.g. browser autoplay rules): the call screen still shows */}
  }

  Future<void> _stop() async {
    _playing = null;
    _buzz?.cancel();
    _buzz = null;
    try {
      await _audio.stop();
    } catch (_) {}
  }

  /// Settings preview (plays one loop, then stops).
  static final _preview = AudioPlayer(playerId: 'pingo-ringtone-preview');
  static Future<void> preview(String id) async {
    await _preview.stop();
    if (id == 'silent') return;
    await _preview.setReleaseMode(ReleaseMode.stop);
    await _preview.play(AssetSource(ringtoneAsset(id)));
  }

  static Future<void> stopPreview() => _preview.stop();

  void dispose() {
    calls.removeListener(_update);
    _stop();
  }
}
