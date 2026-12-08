import 'dart:async';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/models.dart';
import '../../design_system/tokens.dart';

/// Loads attachment bytes through the authenticated cache (or uses local bytes while a
/// send is still uploading) and shows them as an image.
class AttachmentImage extends StatelessWidget {
  const AttachmentImage({super.key, this.attachment, this.localBytes, this.preview = true, this.fit = BoxFit.cover});

  final AttachmentInfo? attachment;
  final Uint8List? localBytes;
  final bool preview;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    if (localBytes != null) return Image.memory(localBytes!, fit: fit, gaplessPlayback: true);
    final a = attachment;
    if (a == null) return const SizedBox.shrink();
    return FutureBuilder<Uint8List>(
      future: AppScope.of(context).cache.get(a.id, preview: preview && a.hasPreview),
      builder: (context, snap) {
        if (snap.hasData) return Image.memory(snap.data!, fit: fit, gaplessPlayback: true);
        if (snap.hasError) {
          return ColoredBox(
            color: c.surface,
            child: Center(
              child: a.expired
                  ? Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text('Media no longer available', textAlign: TextAlign.center, style: TextStyle(color: c.textSecondary, fontSize: 12)),
                    )
                  : Icon(Icons.broken_image_outlined, color: c.textSecondary, semanticLabel: 'Image unavailable'),
            ),
          );
        }
        return ColoredBox(color: c.textSecondary.withValues(alpha: 0.08));
      },
    );
  }
}

/// Photo inside a bubble, sized from its known dimensions so the list doesn't jump.
class ImageBubbleContent extends StatelessWidget {
  const ImageBubbleContent({super.key, this.attachment, this.localBytes, required this.maxWidth, this.progress});

  final AttachmentInfo? attachment;
  final Uint8List? localBytes;
  final double maxWidth;
  final ValueNotifier<double>? progress;

  @override
  Widget build(BuildContext context) {
    final w = attachment?.width ?? 4, h = attachment?.height ?? 3;
    final ratio = (w / h).clamp(0.5, 2.0);
    final width = maxWidth.clamp(120.0, 300.0);
    return Semantics(
      image: true,
      label: 'Photo',
      button: attachment != null,
      child: GestureDetector(
        onTap: attachment == null
            ? null
            : () => Navigator.of(context).push(PageRouteBuilder<void>(
                  opaque: false,
                  barrierColor: Colors.black,
                  pageBuilder: (_, _, _) => ImageViewerScreen(attachment: attachment!),
                  transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
                )),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(Radii.bubble - 4),
          child: SizedBox(
            width: width,
            height: width / ratio,
            child: Stack(fit: StackFit.expand, children: [
              AttachmentImage(attachment: attachment, localBytes: localBytes),
              if (attachment?.hasOriginal ?? false)
                Positioned(
                  right: 6,
                  top: 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(8)),
                    child: const Text('ORIGINAL', style: TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w800, letterSpacing: 0.6)),
                  ),
                ),
              if (progress != null && attachment == null)
                ColoredBox(
                  color: Colors.black26,
                  child: Center(
                    child: ValueListenableBuilder<double>(
                      valueListenable: progress!,
                      builder: (_, v, _) => SizedBox(
                        width: 48,
                        height: 48,
                        child: CircularProgressIndicator(value: v > 0 ? v : null, strokeWidth: 4, color: Colors.white, backgroundColor: Colors.white24),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

class ImageViewerScreen extends StatelessWidget {
  const ImageViewerScreen({super.key, required this.attachment});

  final AttachmentInfo attachment;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(children: [
        Positioned.fill(
          child: InteractiveViewer(
            maxScale: 5,
            child: Center(child: AttachmentImage(attachment: attachment, preview: false, fit: BoxFit.contain)),
          ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(Space.s),
            child: Row(children: [
              IconButton.filledTonal(
                tooltip: 'Close',
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close),
              ),
              const Spacer(),
              if (attachment.hasOriginal)
                FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                  onPressed: () => saveAttachment(context, attachment, variant: 'original'),
                  icon: const Icon(Icons.download_rounded),
                  label: Text('Original${attachment.originalSize != null ? ' · ${formatBytes(attachment.originalSize!)}' : ''}'),
                ),
            ]),
          ),
        ),
      ]),
    );
  }
}

IconData _fileIcon(String mime) {
  if (mime.contains('pdf')) return Icons.picture_as_pdf_outlined;
  if (mime.contains('spreadsheet') || mime.contains('csv')) return Icons.table_chart_outlined;
  if (mime.contains('presentation')) return Icons.slideshow_outlined;
  return Icons.description_outlined;
}

/// Document row inside a bubble. Tapping downloads it (with auth) and hands it to the
/// platform save dialog / browser download.
class FileBubbleContent extends StatefulWidget {
  const FileBubbleContent({super.key, this.attachment, this.pendingName, this.pendingSize, required this.foreground});

  final AttachmentInfo? attachment;
  final String? pendingName;
  final int? pendingSize;
  final Color foreground;

  @override
  State<FileBubbleContent> createState() => _FileBubbleContentState();
}

class _FileBubbleContentState extends State<FileBubbleContent> {
  bool _busy = false;

  Future<void> _save() async {
    final a = widget.attachment;
    if (a == null || _busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final bytes = await AppScope.of(context).cache.get(a.id);
      await FilePicker.saveFile(fileName: a.filename ?? 'document', bytes: bytes, mimeType: a.mime.split(';').first);
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('Couldn’t download the document')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.attachment;
    final name = a?.filename ?? widget.pendingName ?? 'Document';
    final size = a?.sizeBytes ?? widget.pendingSize ?? 0;
    final fg = widget.foreground;
    return Semantics(
      button: a != null,
      label: 'Document $name, ${formatBytes(size)}. ${a != null ? 'Download' : ''}',
      excludeSemantics: true,
      child: InkWell(
        onTap: a == null ? null : _save,
        borderRadius: BorderRadius.circular(Radii.input),
        child: Container(
          constraints: const BoxConstraints(minWidth: 200, maxWidth: 300),
          padding: const EdgeInsets.all(Space.s),
          decoration: BoxDecoration(color: fg.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(Radii.input)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(_fileIcon(a?.mime ?? ''), color: fg, size: 32),
            const SizedBox(width: Space.s),
            Flexible(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: fg, fontWeight: FontWeight.w600)),
                Text(formatBytes(size), style: TextStyle(color: fg.withValues(alpha: 0.75), fontSize: 12)),
              ]),
            ),
            const SizedBox(width: Space.s),
            _busy
                ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: fg))
                : Icon(Icons.download_rounded, color: fg.withValues(alpha: a == null ? 0.3 : 0.9)),
          ]),
        ),
      ),
    );
  }
}

/// Voice note playback: play/pause, scrubbable progress, duration.
class VoiceNotePlayer extends StatefulWidget {
  const VoiceNotePlayer({super.key, this.attachment, this.localBytes, required this.durationMs, required this.foreground});

  final AttachmentInfo? attachment;
  final Uint8List? localBytes;
  final int durationMs;
  final Color foreground;

  @override
  State<VoiceNotePlayer> createState() => _VoiceNotePlayerState();
}

class _VoiceNotePlayerState extends State<VoiceNotePlayer> {
  AudioPlayer? _player;
  final _subs = <StreamSubscription<dynamic>>[];
  PlayerState _state = PlayerState.stopped;
  Duration _pos = Duration.zero;
  Duration? _dur;
  bool _loading = false;
  bool _failed = false;

  Duration get _total => _dur ?? Duration(milliseconds: widget.durationMs);

  Future<void> _toggle() async {
    if (_state == PlayerState.playing) {
      await _player?.pause();
      return;
    }
    if (_player != null && _state == PlayerState.paused) {
      await _player!.resume();
      return;
    }
    setState(() => (_loading = true, _failed = false));
    try {
      final bytes = widget.localBytes ?? await AppScope.of(context).cache.get(widget.attachment!.id);
      final p = _player ??= _createPlayer();
      await p.play(BytesSource(bytes, mimeType: widget.attachment?.mime));
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  AudioPlayer _createPlayer() {
    final p = AudioPlayer();
    _subs
      ..add(p.onPlayerStateChanged.listen((s) => mounted ? setState(() => _state = s) : null))
      ..add(p.onPositionChanged.listen((d) => mounted ? setState(() => _pos = d) : null))
      ..add(p.onDurationChanged.listen((d) => mounted && d > Duration.zero ? setState(() => _dur = d) : null))
      ..add(p.onPlayerComplete.listen((_) => mounted ? setState(() => (_pos = Duration.zero, _state = PlayerState.stopped)) : null));
    return p;
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fg = widget.foreground;
    final playing = _state == PlayerState.playing;
    final total = _total.inMilliseconds <= 0 ? const Duration(seconds: 1) : _total;
    final progress = (_pos.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
    final canPlay = widget.attachment != null || widget.localBytes != null;
    return SizedBox(
      width: 240,
      child: Row(children: [
        Semantics(
          button: true,
          label: _failed ? 'Voice message could not be played. Try again' : (playing ? 'Pause voice message' : 'Play voice message'),
          excludeSemantics: true,
          child: IconButton(
            onPressed: canPlay && !_loading ? _toggle : null,
            icon: _loading
                ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: fg))
                : Icon(_failed ? Icons.error_outline : (playing ? Icons.pause_rounded : Icons.play_arrow_rounded), color: fg, size: 30),
          ),
        ),
        Expanded(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 3,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                overlayShape: SliderComponentShape.noOverlay,
                activeTrackColor: fg,
                inactiveTrackColor: fg.withValues(alpha: 0.3),
                thumbColor: fg,
              ),
              child: Slider(
                value: progress,
                onChanged: _player == null ? null : (v) => _player!.seek(Duration(milliseconds: (v * total.inMilliseconds).round())),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              playing || _pos > Duration.zero ? formatDuration(_pos) : formatDuration(_total),
              style: TextStyle(color: fg.withValues(alpha: 0.8), fontSize: 12, fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ]),
        ),
      ]),
    );
  }
}


/// Downloads an attachment variant and offers to save it (all platforms via file_picker).
Future<void> saveAttachment(BuildContext context, AttachmentInfo a, {String? variant}) async {
  final s = AppScope.of(context);
  final messenger = ScaffoldMessenger.of(context);
  try {
    final bytes = await s.api.attachmentBytes(a.id, variant: variant);
    final ext = switch (a.mime) { 'image/png' => 'png', 'image/webp' => 'webp', 'image/gif' => 'gif', 'video/mp4' => 'mp4', 'video/quicktime' => 'mov', _ => 'jpg' };
    await FilePicker.saveFile(fileName: a.filename ?? 'pingo-${a.id.substring(0, 8)}.$ext', bytes: bytes);
  } catch (_) {
    messenger.showSnackBar(const SnackBar(content: Text('Couldn’t download the file')));
  }
}
