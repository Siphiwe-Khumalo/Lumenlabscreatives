import 'package:video_player/video_player.dart';

import '../api_client.dart';

/// Android/iOS: stream with range requests and the user's credentials (no full download).
Future<VideoPlayerController> openVideo(ApiClient api, String attachmentId, {String? variant}) async {
  final s = api.attachmentStream(attachmentId, variant: variant);
  return VideoPlayerController.networkUrl(s.url, httpHeaders: s.headers);
}
