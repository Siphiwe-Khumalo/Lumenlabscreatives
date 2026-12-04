import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:record/record.dart';

import '../../core/platform/recording.dart';

/// Records a voice note: AAC/M4A on Android & iOS, Opus/WebM in browsers.
class VoiceRecorder extends ChangeNotifier {
  VoiceRecorder({AudioRecorder? recorder}) : _rec = recorder ?? AudioRecorder();

  final AudioRecorder _rec;
  static const maxDuration = Duration(minutes: 15);
  static const minDuration = Duration(milliseconds: 700);

  bool recording = false;
  Duration elapsed = Duration.zero;
  String? error;
  final _watch = Stopwatch();
  Timer? _ticker;
  String? _path;
  void Function()? onLimitReached;

  Future<bool> start() async {
    error = null;
    try {
      if (!await _rec.hasPermission()) {
        error = 'Allow microphone access to record voice messages';
        notifyListeners();
        return false;
      }
      final encoder = kIsWeb ? AudioEncoder.opus : AudioEncoder.aacLc;
      if (!await _rec.isEncoderSupported(encoder)) {
        error = 'Voice recording isn’t supported on this device';
        notifyListeners();
        return false;
      }
      _path = await tempRecordingPath();
      await _rec.start(RecordConfig(encoder: encoder, numChannels: 1, bitRate: 64000, sampleRate: kIsWeb ? 48000 : 44100), path: _path!);
    } catch (_) {
      error = 'Couldn’t start recording';
      notifyListeners();
      return false;
    }
    recording = true;
    elapsed = Duration.zero;
    _watch
      ..reset()
      ..start();
    _ticker = Timer.periodic(const Duration(milliseconds: 200), (_) {
      elapsed = _watch.elapsed;
      if (elapsed >= maxDuration) onLimitReached?.call();
      notifyListeners();
    });
    notifyListeners();
    return true;
  }

  /// Stops and returns the recording, or null if it was too short or failed.
  Future<({Uint8List bytes, int durationMs})?> stop() async {
    if (!recording) return null;
    _ticker?.cancel();
    _watch.stop();
    recording = false;
    final duration = _watch.elapsed;
    notifyListeners();
    try {
      final out = await _rec.stop();
      if (out == null) return null;
      final bytes = await readRecording(out);
      await deleteRecording(out);
      if (duration < minDuration || bytes.isEmpty) {
        error = 'Hold on a little longer to record';
        notifyListeners();
        return null;
      }
      return (bytes: bytes, durationMs: duration.inMilliseconds);
    } catch (_) {
      error = 'Recording failed';
      notifyListeners();
      return null;
    }
  }

  Future<void> cancel() async {
    _ticker?.cancel();
    _watch.stop();
    if (recording) {
      recording = false;
      try {
        await _rec.cancel();
      } catch (_) {}
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _rec.dispose();
    super.dispose();
  }
}
