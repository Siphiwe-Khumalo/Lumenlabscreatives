import 'dart:async';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../app.dart';
import '../../core/api_client.dart';
import '../../core/models.dart';
import '../../core/platform/video_source.dart';
import '../../core/studio_models.dart';
import '../../design_system/tokens.dart';
import 'studio_widgets.dart';

const clipMaxMs = 8000; // server limit for video stickers and GIFs

/// Video → animated sticker with sound, or → GIF. The segment is cut on the server (FFmpeg) so
/// audio and video stay in sync; the preview here plays the exact range at the chosen volume.
class ClipScreen extends StatefulWidget {
  const ClipScreen({super.key, required this.format});

  final String format; // sticker | gif

  @override
  State<ClipScreen> createState() => _ClipScreenState();
}

class _ClipScreenState extends State<ClipScreen> {
  AttachmentInfo? _src;
  VideoPlayerController? _c;
  RangeValues _range = const RangeValues(0, 3000);
  double _volume = 1;
  bool _busy = false;
  String? _status;
  Timer? _loopTimer;

  bool get _gif => widget.format == 'gif';
  int get _durMs => _src?.durationMs ?? _c?.value.duration.inMilliseconds ?? 0;

  Future<void> _pick() async {
    final api = AppScope.of(context).api;
    final x = await ImagePicker().pickVideo(source: ImageSource.gallery, maxDuration: const Duration(minutes: 3));
    if (x == null || !mounted) return;
    setState(() => (_busy = true, _status = 'Uploading video…'));
    try {
      final bytes = await x.readAsBytes();
      final att = await api.uploadStudio(bytes, kind: 'video');
      final c = await openVideo(api, att.id);
      await c.initialize();
      c.addListener(_onTick);
      final d = c.value.duration.inMilliseconds;
      setState(() {
        _src = att;
        _c = c;
        _range = RangeValues(0, (d < clipMaxMs ? d : 3000).toDouble().clamp(300, d.toDouble().clamp(300, clipMaxMs.toDouble())));
        _status = null;
      });
      _play();
    } on ApiException catch (e) {
      setState(() => _status = e.message);
    } catch (_) {
      setState(() => _status = 'This video can’t be played here. Try an MP4.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _onTick() {
    final c = _c;
    if (c == null) return;
    if (c.value.position.inMilliseconds >= _range.end) c.seekTo(Duration(milliseconds: _range.start.round()));
    if (mounted) setState(() {});
  }

  Future<void> _play() async {
    final c = _c;
    if (c == null) return;
    await c.setVolume(_gif ? 0 : _volume.clamp(0, 1));
    await c.seekTo(Duration(milliseconds: _range.start.round()));
    await c.play();
  }

  void _setRange(RangeValues v) {
    var s = v.start, e = v.end;
    if (e - s > clipMaxMs) {
      if (s != _range.start) {
        e = s + clipMaxMs;
      } else {
        s = e - clipMaxMs;
      }
    }
    if (e - s < 300) e = (s + 300).clamp(0, _durMs.toDouble());
    setState(() => _range = RangeValues(s, e));
  }

  Future<void> _create() async {
    final s = AppScope.of(context);
    final studio = StudioController.of(context);
    final nav = Navigator.of(context);
    final name = await askName(context, title: _gif ? 'Name your GIF' : 'Name your sticker', label: 'Name (optional)');
    if (name == null || !mounted) return;
    setState(() => (_busy = true, _status = _gif ? 'Making your GIF…' : 'Making your sticker…'));
    _c?.pause();
    try {
      final item = await s.api.createClip(
          attachmentId: _src!.id, startMs: _range.start.round(), endMs: _range.end.round(), volume: _gif ? 0 : _volume, format: widget.format, name: name);
      await studio.load();
      if (!_gif && _volume > 0 && !item.sound && mounted) {
        // Never pretend: the source had no audio track.
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('No sound in this video'),
            content: const Text('The video has no audio track, so your sticker was saved without sound.'),
            actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
          ),
        );
      }
      nav.pop<StudioItem>(item);
    } on ApiException catch (e) {
      setState(() => _status = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _loopTimer?.cancel();
    _c?.removeListener(_onTick);
    _c?.dispose();
    super.dispose();
  }

  String _fmt(double ms) => '${(ms / 1000).toStringAsFixed(1)} s';

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final c = _c;
    final segment = _range.end - _range.start;
    return Scaffold(
      appBar: AppBar(title: Text(_gif ? 'GIF from video' : 'Video sticker with sound')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListView(padding: const EdgeInsets.all(Space.xl), children: [
            if (c == null) ...[
              Icon(_gif ? Icons.gif_box_outlined : Icons.music_video_outlined, size: 64),
              const SizedBox(height: Space.m),
              Text(
                _gif
                    ? 'Pick a video, choose up to 8 seconds, and Pingo turns it into a looping GIF (GIFs have no sound).'
                    : 'Pick a video and choose up to 8 seconds. The sticker keeps its sound — you can adjust or mute it.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: Space.xl),
              FilledButton.icon(
                key: const Key('clip.pick'),
                onPressed: _busy ? null : _pick,
                icon: const Icon(Icons.video_library_outlined),
                label: const Text('Choose a video'),
              ),
            ] else ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: AspectRatio(aspectRatio: c.value.aspectRatio == 0 ? 1 : c.value.aspectRatio, child: VideoPlayer(c)),
              ),
              const SizedBox(height: Space.m),
              Row(children: [
                IconButton.filledTonal(
                  tooltip: c.value.isPlaying ? 'Pause preview' : 'Play preview',
                  onPressed: () => c.value.isPlaying ? c.pause() : _play(),
                  icon: Icon(c.value.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded),
                ),
                const SizedBox(width: Space.s),
                Expanded(child: Text('${_fmt(_range.start)} – ${_fmt(_range.end)} · ${_fmt(segment)}', style: tt.titleSmall)),
              ]),
              RangeSlider(
                key: const Key('clip.range'),
                values: _range,
                min: 0,
                max: _durMs.toDouble().clamp(300, double.infinity),
                labels: RangeLabels(_fmt(_range.start), _fmt(_range.end)),
                onChanged: _setRange,
                onChangeEnd: (_) => _play(),
              ),
              Text('Up to 8 seconds.', style: tt.bodySmall),
              if (!_gif) ...[
                const StudioHeader('Sound'),
                Row(children: [
                  IconButton(
                    key: const Key('clip.mute'),
                    tooltip: _volume == 0 ? 'Unmute' : 'Mute',
                    onPressed: () {
                      setState(() => _volume = _volume == 0 ? 1 : 0);
                      c.setVolume(_volume.clamp(0, 1));
                    },
                    icon: Icon(_volume == 0 ? Icons.volume_off_rounded : Icons.volume_up_rounded),
                  ),
                  Expanded(
                    child: Slider(
                      value: _volume,
                      min: 0,
                      max: 2,
                      divisions: 20,
                      label: '${(_volume * 100).round()}%',
                      onChanged: (v) {
                        setState(() => _volume = v);
                        c.setVolume(v.clamp(0, 1));
                      },
                    ),
                  ),
                  SizedBox(width: 48, child: Text('${(_volume * 100).round()}%')),
                ]),
                Text(_volume == 0 ? 'This sticker will be silent.' : 'Volume above 100% is applied when the sticker is made.', style: tt.bodySmall),
              ],
              const SizedBox(height: Space.xl),
              FilledButton(key: const Key('clip.create'), onPressed: _busy ? null : _create, child: Text(_gif ? 'Make GIF' : 'Make sticker')),
            ],
            if (_busy) const Padding(padding: EdgeInsets.only(top: Space.l), child: LinearProgressIndicator()),
            if (_status != null) Padding(padding: const EdgeInsets.only(top: Space.m), child: Text(_status!, textAlign: TextAlign.center)),
          ]),
        ),
      ),
    );
  }
}
