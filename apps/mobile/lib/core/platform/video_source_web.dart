import 'dart:js_interop';

import 'package:video_player/video_player.dart';
import 'package:web/web.dart' as web;

import '../api_client.dart';

/// Web: <video> can't send an Authorization header, so the authorised bytes are fetched and
/// played from a blob: URL, which is revoked when the player is disposed.
Future<VideoPlayerController> openVideo(ApiClient api, String attachmentId, {String? variant}) async {
  final bytes = await api.attachmentBytes(attachmentId, variant: variant);
  final url = web.URL.createObjectURL(web.Blob([bytes.toJS].toJS));
  return _BlobVideoController(url);
}

class _BlobVideoController extends VideoPlayerController {
  _BlobVideoController(this._url) : super.networkUrl(Uri.parse(_url));

  final String _url;

  @override
  Future<void> dispose() async {
    await super.dispose();
    web.URL.revokeObjectURL(_url);
  }
}

/// Web: no durable device storage; videos stream from the server.
Future<void> saveVideo(ApiClient api, String attachmentId) async {}

/// Web never saves media, so this is the normal player.
Future<VideoPlayerController> openVideoEphemeral(ApiClient api, String attachmentId) => openVideo(api, attachmentId);
