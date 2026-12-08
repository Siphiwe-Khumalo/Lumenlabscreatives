import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:video_player/video_player.dart';

import '../api_client.dart';
import '../media_store.dart';

/// Android/iOS: play the saved copy if we have it; otherwise stream with range requests and
/// save the full file in the background (the server erases media once everyone has it).
Future<VideoPlayerController> openVideo(ApiClient api, String attachmentId, {String? variant}) async {
  final store = MediaStore.instance;
  final saved = await store.path(attachmentId);
  if (saved != null) return VideoPlayerController.file(File(saved));
  final s = api.attachmentStream(attachmentId, variant: variant);
  unawaited(saveVideo(api, attachmentId));
  return VideoPlayerController.networkUrl(s.url, httpHeaders: s.headers);
}

final _inFlight = <String, Future<void>>{};

/// Streams the full video to the device (no whole-file buffering in memory).
Future<void> saveVideo(ApiClient api, String attachmentId) => _inFlight[attachmentId] ??= () async {
      final target = await MediaStore.instance.pathForNew(attachmentId);
      if (target == null || await File(target).exists()) return;
      final s = api.attachmentStream(attachmentId);
      final client = http.Client();
      final part = File('$target.part');
      try {
        final req = http.Request('GET', s.url)..headers.addAll(s.headers);
        final res = await client.send(req);
        if (res.statusCode != 200) return;
        final sink = part.openWrite();
        await res.stream.pipe(sink);
        await part.rename(target);
      } catch (_) {
        if (await part.exists()) await part.delete();
      } finally {
        client.close();
        _inFlight.remove(attachmentId);
      }
    }();

/// Streams without saving (view-once media).
Future<VideoPlayerController> openVideoEphemeral(ApiClient api, String attachmentId) async {
  final s = api.attachmentStream(attachmentId);
  return VideoPlayerController.networkUrl(s.url, httpHeaders: s.headers);
}
