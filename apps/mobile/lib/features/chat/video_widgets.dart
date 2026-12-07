import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../app.dart';
import '../../core/models.dart';
import '../../core/platform/video_source.dart';
import '../../design_system/tokens.dart';
import 'media_widgets.dart';

/// Video in a bubble: poster frame (from the server) with play button, duration and an
/// upload progress ring while sending.
class VideoBubbleContent extends StatelessWidget {
  const VideoBubbleContent({super.key, this.attachment, this.localBytes, this.progress, required this.maxWidth});

  final AttachmentInfo? attachment;
  final Uint8List? localBytes;
  final ValueNotifier<double>? progress;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final a = attachment;
    final w = a?.width ?? 16, h = a?.height ?? 9;
    final ratio = (w / h).clamp(0.56, 1.9);
    final width = maxWidth.clamp(160.0, 300.0);
    final dur = a?.durationMs;
    return Semantics(
      button: a != null,
      label: 'Video${dur != null ? ', ${formatDuration(Duration(milliseconds: dur))}' : ''}${a != null ? '. Play' : ''}',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: a == null ? null : () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => VideoPlayerScreen(attachment: a))),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(Radii.bubble - 4),
          child: SizedBox(
            width: width,
            height: width / ratio,
            child: Stack(fit: StackFit.expand, children: [
              if (a != null && a.hasPreview)
                AttachmentImage(attachment: a)
              else
                const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [Color(0xFF2A1C7A), Color(0xFF5B3FE6)]))),
              Center(
                child: progress != null && a == null
                    ? ValueListenableBuilder<double>(
                        valueListenable: progress!,
                        builder: (_, v, _) => Stack(alignment: Alignment.center, children: [
                          SizedBox(
                            width: 56,
                            height: 56,
                            child: CircularProgressIndicator(value: v > 0 ? v : null, strokeWidth: 4, color: Colors.white, backgroundColor: Colors.white24),
                          ),
                          Text('${(v * 100).round()}%', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12)),
                        ]),
                      )
                    : Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.45), shape: BoxShape.circle),
                        child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 36),
                      ),
              ),
              if (dur != null)
                Positioned(
                  left: 8,
                  bottom: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(10)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.videocam_rounded, size: 13, color: Colors.white),
                      const SizedBox(width: 4),
                      Text(formatDuration(Duration(milliseconds: dur)), style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
                    ]),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Full-screen player. Starts with the 480p rendition when the server has one (fast start on
/// any network) and lets the user switch to the full-quality original ("HD").
class VideoPlayerScreen extends StatefulWidget {
  const VideoPlayerScreen({super.key, required this.attachment});

  final AttachmentInfo attachment;

  @override
  State<VideoPlayerScreen> createState() => _VideoPlayerScreenState();
}

class _VideoPlayerScreenState extends State<VideoPlayerScreen> {
  VideoPlayerController? _c;
  String? _error;
  late bool _hd = !widget.attachment.hasLow;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _open();
    }
  }

  Future<void> _open() async {
    final api = AppScope.of(context).api;
    final old = _c;
    final pos = old?.value.position;
    setState(() => (_c = null, _error = null));
    await old?.dispose();
    try {
      final c = await openVideo(api, widget.attachment.id, variant: _hd ? null : 'low');
      await c.initialize();
      if (pos != null) await c.seekTo(pos);
      await c.play();
      if (!mounted) return c.dispose();
      c.addListener(() {
        if (mounted) setState(() {});
      });
      setState(() => _c = c);
    } catch (_) {
      if (mounted) setState(() => _error = 'This video can’t be played on this device.');
    }
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    final v = c?.value;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(children: [
        Center(
          child: c == null || !(v?.isInitialized ?? false)
              ? (_error != null
                  ? Padding(padding: const EdgeInsets.all(Space.xxl), child: Text(_error!, style: const TextStyle(color: Colors.white70)))
                  : const CircularProgressIndicator(color: Colors.white))
              : GestureDetector(
                  onTap: () => v!.isPlaying ? c.pause() : c.play(),
                  child: AspectRatio(aspectRatio: v!.aspectRatio, child: VideoPlayer(c)),
                ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(Space.s),
            child: Row(children: [
              IconButton.filledTonal(tooltip: 'Close', onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close)),
              const Spacer(),
              if (widget.attachment.hasLow)
                FilterChip(
                  label: const Text('HD'),
                  selected: _hd,
                  onSelected: (on) {
                    setState(() => _hd = on);
                    _open();
                  },
                ),
            ]),
          ),
        ),
        if (c != null && (v?.isInitialized ?? false))
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(Space.s, 0, Space.l, Space.m),
                child: Row(children: [
                  IconButton(
                    tooltip: v!.isPlaying ? 'Pause' : 'Play',
                    onPressed: () => v.isPlaying ? c.pause() : c.play(),
                    icon: Icon(v.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded, color: Colors.white, size: 32),
                  ),
                  Expanded(child: VideoProgressIndicator(c, allowScrubbing: true, colors: const VideoProgressColors(playedColor: Brand.violetLight))),
                  const SizedBox(width: Space.m),
                  Text('${formatDuration(v.position)} / ${formatDuration(v.duration)}', style: const TextStyle(color: Colors.white, fontSize: 12)),
                ]),
              ),
            ),
          ),
      ]),
    );
  }
}
