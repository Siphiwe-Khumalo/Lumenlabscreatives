import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../app.dart';
import '../../core/api_client.dart';
import '../../core/models.dart';
import '../../core/platform/video_source.dart';
import '../../core/studio_models.dart';
import '../../design_system/tokens.dart';

/// Holds the user's Studio library (one per signed-in API client).
class StudioController extends ChangeNotifier {
  StudioController(this.api);

  final ApiClient api;
  StudioLibrary? library;
  String? error;
  bool loading = false;

  static final _byApi = Expando<StudioController>();
  static StudioController of(BuildContext context) {
    final api = AppScope.of(context).api;
    return _byApi[api] ??= StudioController(api);
  }

  Future<void> load() async {
    loading = true;
    notifyListeners();
    try {
      library = await api.studio();
      error = null;
    } on ApiException catch (e) {
      error = e.message;
    } catch (_) {
      error = 'Couldn’t load your Studio';
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> ensure() async {
    if (library == null && !loading) await load();
  }

  /// Runs a Studio API call, reloads the library, and returns an error message or null.
  Future<String?> run(Future<void> Function() fn) async {
    try {
      await fn();
      await load();
      return null;
    } on ApiException catch (e) {
      return e.message;
    }
  }
}

void toast(BuildContext context, String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

/// Checkerboard behind transparent stickers.
class Checkerboard extends StatelessWidget {
  const Checkerboard({super.key, this.child});

  final Widget? child;

  @override
  Widget build(BuildContext context) => CustomPaint(painter: _CheckerPainter(Theme.of(context).brightness == Brightness.dark), child: child);
}

class _CheckerPainter extends CustomPainter {
  _CheckerPainter(this.dark);

  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final a = Paint()..color = dark ? const Color(0xFF2A2B2E) : const Color(0xFFF2F2F2);
    final b = Paint()..color = dark ? const Color(0xFF232427) : const Color(0xFFE6E6E6);
    const s = 10.0;
    for (double y = 0; y < size.height; y += s) {
      for (double x = 0; x < size.width; x += s) {
        canvas.drawRect(Rect.fromLTWH(x, y, s, s), ((x + y) ~/ s).isEven ? a : b);
      }
    }
  }

  @override
  bool shouldRepaint(_CheckerPainter old) => old.dark != dark;
}

/// Renders a sticker or GIF: images/GIFs animate natively; video stickers loop silently and
/// play with sound on tap when they have it (clearly marked).
class StickerView extends StatelessWidget {
  const StickerView({super.key, required this.attachment, this.sound = false, this.size = 120, this.interactive = true});

  final AttachmentInfo attachment;
  final bool sound;
  final double size;
  final bool interactive;

  @override
  Widget build(BuildContext context) {
    if (attachment.kind == 'video') return _VideoSticker(attachment: attachment, sound: sound, size: size, interactive: interactive);
    return SizedBox.square(
      dimension: size,
      child: FutureBuilder<Uint8List>(
        // Full variant: keeps transparency and GIF animation (previews are flattened JPEGs).
        future: AppScope.of(context).cache.get(attachment.id),
        builder: (_, snap) => snap.hasData
            ? Image.memory(snap.data!, fit: BoxFit.contain, gaplessPlayback: true)
            : Center(child: SizedBox.square(dimension: 18, child: snap.hasError ? const Icon(Icons.broken_image_outlined) : const CircularProgressIndicator(strokeWidth: 2))),
      ),
    );
  }
}

class _VideoSticker extends StatefulWidget {
  const _VideoSticker({required this.attachment, required this.sound, required this.size, required this.interactive});

  final AttachmentInfo attachment;
  final bool sound, interactive;
  final double size;

  @override
  State<_VideoSticker> createState() => _VideoStickerState();
}

class _VideoStickerState extends State<_VideoSticker> {
  VideoPlayerController? _c;
  bool _unmuted = false, _failed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_c == null && !_failed) _open();
  }

  Future<void> _open() async {
    try {
      final c = await openVideo(AppScope.of(context).api, widget.attachment.id);
      await c.initialize();
      await c.setLooping(true);
      await c.setVolume(0); // muted autoplay (browsers block sound without a tap)
      await c.play();
      if (!mounted) return await c.dispose();
      setState(() => _c = c);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _toggleSound() async {
    final c = _c;
    if (c == null || !widget.sound) return;
    _unmuted = !_unmuted;
    await c.setVolume(_unmuted ? 1 : 0);
    if (_unmuted) await c.seekTo(Duration.zero);
    setState(() {});
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final ctrl = _c;
    return Semantics(
      label: widget.sound ? (_unmuted ? 'Animated sticker with sound, playing sound' : 'Animated sticker with sound. Tap to hear it') : 'Animated sticker',
      button: widget.sound && widget.interactive,
      child: GestureDetector(
        onTap: widget.interactive ? _toggleSound : null,
        child: SizedBox.square(
          dimension: widget.size,
          child: Stack(fit: StackFit.expand, children: [
            if (ctrl != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: FittedBox(fit: BoxFit.contain, child: SizedBox(width: ctrl.value.size.width, height: ctrl.value.size.height, child: VideoPlayer(ctrl))),
              )
            else if (_failed)
              Center(child: Text('Can’t play this sticker here', textAlign: TextAlign.center, style: TextStyle(color: c.textSecondary, fontSize: 12)))
            else
              const Center(child: SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))),
            if (widget.sound)
              Positioned(
                right: 4,
                bottom: 4,
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.55), shape: BoxShape.circle),
                  child: Icon(_unmuted ? Icons.volume_up_rounded : Icons.volume_off_rounded, size: widget.size < 80 ? 12 : 16, color: Colors.white),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

/// Library tile for any Studio item.
class StudioItemTile extends StatelessWidget {
  const StudioItemTile({super.key, required this.item, this.onTap, this.onLongPress, this.selected = false, this.size = 96});

  final StudioItem item;
  final VoidCallback? onTap, onLongPress;
  final bool selected;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget body;
    if (item.kind == 'theme') {
      final b = _hex(item.data['bubble']), cv = _hex(item.data['canvas']);
      body = Container(
        color: cv,
        padding: const EdgeInsets.all(10),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
          Container(height: 14, width: size * 0.55, decoration: BoxDecoration(color: b, borderRadius: BorderRadius.circular(8))),
          const SizedBox(height: 6),
          Align(alignment: Alignment.centerLeft, child: Container(height: 14, width: size * 0.45, decoration: BoxDecoration(color: c.bubbleIn, borderRadius: BorderRadius.circular(8)))),
        ]),
      );
    } else if (item.kind == 'wallpaper' && item.attachment == null) {
      body = ColoredBox(color: _hex(item.data['color']));
    } else if (item.attachment != null) {
      body = Checkerboard(child: Center(child: StickerView(attachment: item.attachment!, sound: item.sound, size: size - 8, interactive: false)));
    } else {
      body = const Icon(Icons.help_outline);
    }
    return Semantics(
      button: true,
      selected: selected,
      label: '${item.label}${item.sound ? ', with sound' : ''}${item.favourite ? ', favourite' : ''}',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: selected ? c.accent : c.glassStroke, width: selected ? 2.5 : 1),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(fit: StackFit.expand, children: [
            body,
            if (item.favourite) const Positioned(left: 4, top: 4, child: Icon(Icons.star_rounded, size: 16, color: Color(0xFFE8B931))),
            if (item.kind == 'gif') Positioned(right: 4, top: 4, child: _Badge('GIF')),
            if (item.sound) const Positioned(right: 4, bottom: 4, child: _Badge('🔊')),
          ]),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(6)),
        child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700)),
      );
}

Color _hex(Object? s) {
  final h = (s as String? ?? '').replaceAll('#', '');
  final v = int.tryParse(h, radix: 16);
  return h.length == 6 && v != null ? Color(0xFF000000 | v) : Colors.grey;
}

/// Asks for a short name.
Future<String?> askName(BuildContext context, {required String title, String initial = '', String label = 'Name', int max = 48}) {
  final ctl = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        key: const Key('studio.nameField'),
        controller: ctl,
        autofocus: true,
        maxLength: max,
        decoration: InputDecoration(labelText: label),
        onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(key: const Key('studio.nameOk'), onPressed: () => Navigator.pop(ctx, ctl.text.trim()), child: const Text('Save')),
      ],
    ),
  );
}

/// Small section header.
class StudioHeader extends StatelessWidget {
  const StudioHeader(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(0, Space.l, 0, Space.s),
        child: Row(children: [Expanded(child: Text(text, style: Theme.of(context).textTheme.titleSmall)), ?trailing]),
      );
}
