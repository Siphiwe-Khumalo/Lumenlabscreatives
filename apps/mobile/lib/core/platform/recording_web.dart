import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// Web: the recorder ignores the path and returns a blob: URL from stop().
Future<String> tempRecordingPath() async => 'pingo-voice';

Future<Uint8List> readRecording(String pathOrUrl) async => (await http.get(Uri.parse(pathOrUrl))).bodyBytes;

Future<void> deleteRecording(String pathOrUrl) async {}
