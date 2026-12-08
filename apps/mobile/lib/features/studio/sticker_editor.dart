import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/api_client.dart';
import '../../core/studio_models.dart';
import '../../design_system/tokens.dart';
import 'studio_widgets.dart';

const _out = 512.0; // sticker canvas (px)
const _pad = 28.0; // room for the outline

/// Removes the background by flood-filling from the image border: pixels connected to the edge
/// whose colour is within [tolerance] of the border colour where the fill started become
/// transparent. Works well on plain or evenly lit backgrounds; busy backgrounds need manual
/// cropping (there is no on-device segmentation model).
Uint8List removeBackground(Uint8List rgba, int w, int h, double tolerance) {
  final out = Uint8List.fromList(rgba);
  final seen = Uint8List(w * h);
  final stack = <int>[];
  final tol2 = tolerance * tolerance;
  void seed(int i) {
    if (seen[i] == 0) {
      seen[i] = 1;
      stack.add(i);
    }
  }

  for (var x = 0; x < w; x++) {
    seed(x);
    seed((h - 1) * w + x);
  }
  for (var y = 0; y < h; y++) {
    seed(y * w);
    seed(y * w + w - 1);
  }
  // Each border pixel fills with its own reference colour.
  final ref = Int32List(w * h);
  for (final i in stack) {
    ref[i] = i;
  }
  while (stack.isNotEmpty) {
    final i = stack.removeLast();
    final r = ref[i] * 4;
    final p = i * 4;
    final dr = rgba[p] - rgba[r], dg = rgba[p + 1] - rgba[r + 1], db = rgba[p + 2] - rgba[r + 2];
    if (dr * dr + dg * dg + db * db > tol2 && rgba[p + 3] > 0) continue;
    out[p + 3] = 0;
    final x = i % w, y = i ~/ w;
    for (final n in [if (x > 0) i - 1, if (x < w - 1) i + 1, if (y > 0) i - w, if (y < h - 1) i + w]) {
      if (seen[n] == 0) {
        seen[n] = 1;
        ref[n] = ref[i];
        stack.add(n);
      }
    }
  }
  // Soften the cut edge: half-transparent rim on kept pixels next to removed ones.
  for (var y = 1; y < h - 1; y++) {
    for (var x = 1; x < w - 1; x++) {
      final i = y * w + x;
      if (out[i * 4 + 3] == 0) continue;
      if (out[(i - 1) * 4 + 3] == 0 || out[(i + 1) * 4 + 3] == 0 || out[(i - w) * 4 + 3] == 0 || out[(i + w) * 4 + 3] == 0) {
        out[i * 4 + 3] = (out[i * 4 + 3] * 0.6).round();
      }
    }
  }
  return out;
}

Future<ui.Image> _fromPixels(Uint8List rgba, int w, int h) {
  final c = Completer<ui.Image>();
  ui.decodeImageFromPixels(rgba, w, h, ui.PixelFormat.rgba8888, c.complete);
  return c.future;
}

class _StickerPainter extends CustomPainter {
  _StickerPainter({required this.image, required this.outline, required this.outlineWidth, required this.text, required this.textColor, required this.textTop});

  final ui.Image image;
  final Color? outline;
  final double outlineWidth;
  final String text;
  final Color textColor;
  final bool textTop;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / _out);
    final dst = const Rect.fromLTWH(_pad, _pad, _out - 2 * _pad, _out - 2 * _pad);
    final src = Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());
    final o = outline;
    if (o != null && outlineWidth > 0) {
      final p = Paint()..colorFilter = ColorFilter.mode(o, BlendMode.srcIn);
      for (var k = 0; k < 24; k++) {
        final a = k * math.pi * 2 / 24;
        canvas.drawImageRect(image, src, dst.shift(Offset(math.cos(a) * outlineWidth, math.sin(a) * outlineWidth)), p);
      }
    }
    canvas.drawImageRect(image, src, dst, Paint()..filterQuality = FilterQuality.high);
    if (text.trim().isNotEmpty) {
      TextPainter tp(Paint fg) => TextPainter(
            text: TextSpan(text: text.trim(), style: TextStyle(fontSize: 64, fontWeight: FontWeight.w900, foreground: fg, height: 1.05)),
            textAlign: TextAlign.center,
            textDirection: TextDirection.ltr,
          )..layout(maxWidth: _out - 24);
      final stroke = tp(Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 10
        ..strokeJoin = StrokeJoin.round
        ..color = textColor.computeLuminance() > 0.5 ? Colors.black : Colors.white);
      final fill = tp(Paint()..color = textColor);
      final pos = Offset((_out - fill.width) / 2, textTop ? 14 : _out - fill.height - 14);
      stroke.paint(canvas, pos);
      fill.paint(canvas, pos);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_StickerPainter old) => true;
}

/// Photo → sticker: crop, optional background removal, outline, caption, preview, save.
class StickerEditorScreen extends StatefulWidget {
  const StickerEditorScreen({super.key, required this.bytes});

  final Uint8List bytes;

  @override
  State<StickerEditorScreen> createState() => _StickerEditorScreenState();
}

class _StickerEditorScreenState extends State<StickerEditorScreen> {
  static const _view = 300.0;
  final _boundary = GlobalKey();
  final _tc = TransformationController();
  final _text = TextEditingController();
  ui.Image? _base, _cut;
  Uint8List? _baseRgba;
  bool _removeBg = false, _busy = false;
  double _tolerance = 40;
  Color? _outline = Colors.white;
  double _outlineWidth = 10;
  Color _textColor = Colors.white;
  bool _textTop = false;

  ui.Image? get _current => _removeBg ? (_cut ?? _base) : _base;

  Future<void> _crop() async {
    setState(() => _busy = true);
    try {
      final ro = _boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final img = await ro.toImage(pixelRatio: (_out - 2 * _pad) / _view);
      final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      setState(() => (_base = img, _baseRgba = data!.buffer.asUint8List()));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _applyBg() async {
    final b = _base, px = _baseRgba;
    if (b == null || px == null) return;
    if (!_removeBg) return setState(() {});
    setState(() => _busy = true);
    final cut = await _fromPixels(removeBackground(px, b.width, b.height, _tolerance), b.width, b.height);
    if (mounted) setState(() => (_cut = cut, _busy = false));
  }

  Future<Uint8List> _render() async {
    final rec = ui.PictureRecorder();
    _StickerPainter(image: _current!, outline: _outline, outlineWidth: _outlineWidth, text: _text.text, textColor: _textColor, textTop: _textTop)
        .paint(Canvas(rec), const Size(_out, _out));
    final img = await rec.endRecording().toImage(_out.toInt(), _out.toInt());
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    return png!.buffer.asUint8List();
  }

  Future<void> _save() async {
    final s = AppScope.of(context);
    final studio = StudioController.of(context);
    final nav = Navigator.of(context);
    final name = await askName(context, title: 'Name your sticker', label: 'Name (optional)');
    if (name == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final png = await _render();
      final att = await s.api.uploadStudio(png, kind: 'image');
      final item = await s.api.createStudioItem(kind: 'sticker', name: name, attachmentId: att.id);
      await studio.load();
      nav.pop<StudioItem>(item);
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _tc.dispose();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    final img = _current;
    return Scaffold(
      appBar: AppBar(title: Text(_base == null ? 'Crop your sticker' : 'Sticker maker')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListView(padding: const EdgeInsets.all(Space.xl), children: [
            if (_base == null) ...[
              Center(
                child: SizedBox.square(
                  dimension: _view,
                  child: RepaintBoundary(
                    key: _boundary,
                    child: ClipRect(
                      child: InteractiveViewer(
                        transformationController: _tc,
                        minScale: 1,
                        maxScale: 6,
                        child: SizedBox.square(dimension: _view, child: Image.memory(widget.bytes, fit: BoxFit.cover)),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: Space.m),
              Text('Drag and pinch to frame your subject.', style: tt.bodySmall, textAlign: TextAlign.center),
              const SizedBox(height: Space.l),
              FilledButton(key: const Key('sticker.crop'), onPressed: _busy ? null : _crop, child: const Text('Next')),
            ] else ...[
              Center(
                child: SizedBox.square(
                  dimension: 260,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: Checkerboard(
                      child: img == null
                          ? null
                          : CustomPaint(
                              painter: _StickerPainter(image: img, outline: _outline, outlineWidth: _outlineWidth, text: _text.text, textColor: _textColor, textTop: _textTop),
                            ),
                    ),
                  ),
                ),
              ),
              if (_busy) const Padding(padding: EdgeInsets.only(top: Space.s), child: LinearProgressIndicator()),
              SwitchListTile(
                key: const Key('sticker.removeBg'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Remove background'),
                subtitle: const Text('Best with plain backgrounds. Adjust the strength if edges look off.'),
                value: _removeBg,
                onChanged: (v) {
                  _removeBg = v;
                  _applyBg();
                },
              ),
              if (_removeBg)
                Row(children: [
                  const Text('Strength'),
                  Expanded(
                    child: Slider(value: _tolerance, min: 10, max: 140, label: _tolerance.round().toString(), onChanged: (v) => setState(() => _tolerance = v), onChangeEnd: (_) => _applyBg()),
                  ),
                ]),
              const StudioHeader('Outline'),
              Wrap(spacing: Space.s, children: [
                for (final (label, col) in [('None', null), ('White', Colors.white), ('Black', Colors.black), ('Accent', c.accent)])
                  ChoiceChip(label: Text(label), selected: _outline == col, onSelected: (_) => setState(() => _outline = col)),
              ]),
              if (_outline != null) Slider(value: _outlineWidth, min: 2, max: 22, onChanged: (v) => setState(() => _outlineWidth = v)),
              const StudioHeader('Text'),
              TextField(
                key: const Key('sticker.text'),
                controller: _text,
                maxLength: 24,
                decoration: const InputDecoration(labelText: 'Caption (optional)'),
                onChanged: (_) => setState(() {}),
              ),
              Wrap(spacing: Space.s, crossAxisAlignment: WrapCrossAlignment.center, children: [
                for (final col in [Colors.white, Colors.black, const Color(0xFFF6D365), c.accent])
                  GestureDetector(
                    onTap: () => setState(() => _textColor = col),
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(color: col, shape: BoxShape.circle, border: Border.all(color: _textColor == col ? c.accent : c.glassStroke, width: _textColor == col ? 3 : 1)),
                    ),
                  ),
                ChoiceChip(label: const Text('Top'), selected: _textTop, onSelected: (_) => setState(() => _textTop = true)),
                ChoiceChip(label: const Text('Bottom'), selected: !_textTop, onSelected: (_) => setState(() => _textTop = false)),
              ]),
              const SizedBox(height: Space.xl),
              Row(children: [
                Expanded(child: OutlinedButton(onPressed: _busy ? null : () => setState(() => (_base = null, _cut = null, _removeBg = false)), child: const Text('Re-crop'))),
                const SizedBox(width: Space.m),
                Expanded(child: FilledButton(key: const Key('sticker.save'), onPressed: _busy ? null : _save, child: const Text('Save sticker'))),
              ]),
            ],
          ]),
        ),
      ),
    );
  }
}
