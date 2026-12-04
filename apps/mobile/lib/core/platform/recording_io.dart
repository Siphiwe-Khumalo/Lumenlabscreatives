import 'dart:io';
import 'dart:typed_data';

/// Android/iOS: record to a file in the app's temporary directory, then delete it once sent.
Future<String> tempRecordingPath() async =>
    '${Directory.systemTemp.path}/pingo-voice-${DateTime.now().microsecondsSinceEpoch}.m4a';

Future<Uint8List> readRecording(String path) => File(path).readAsBytes();

Future<void> deleteRecording(String path) async {
  try {
    await File(path).delete();
  } catch (_) {}
}
