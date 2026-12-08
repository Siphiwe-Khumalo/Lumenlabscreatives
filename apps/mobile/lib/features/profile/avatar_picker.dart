import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image_picker/image_picker.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/api_client.dart';
import '../../design_system/glass.dart';
import '../../design_system/tokens.dart';
import '../../design_system/widgets.dart';

/// Bundled illustrated avatars (DiceBear CC0 styles, see assets/avatars/LICENSE.md).
const avatarCategories = <(String id, String label)>[
  ('sketch', 'Sketch'),
  ('portraits', 'Portraits'),
  ('peeps', 'Peeps'),
  ('playful', 'Playful'),
];

/// Profile picture chooser: upload a photo (with crop), pick an illustrated avatar,
/// or use the automatic initials avatar.
Future<void> showAvatarPicker(BuildContext context) => showGlassSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _AvatarSheet(),
    );

class _AvatarSheet extends StatefulWidget {
  const _AvatarSheet();

  @override
  State<_AvatarSheet> createState() => _AvatarSheetState();
}

class _AvatarSheetState extends State<_AvatarSheet> {
  String _category = 'sketch';
  bool _busy = false;
  String? _status;
  bool _error = false;

  Future<void> _apply(Future<void> Function() action, String done) async {
    setState(() => (_busy = true, _status = null));
    try {
      await action();
      if (mounted) setState(() => (_status = done, _error = false));
    } on ApiException catch (e) {
      if (mounted) setState(() => (_status = e.message, _error = true));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _upload() async {
    final s = AppScope.of(context);
    final nav = Navigator.of(context);
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, requestFullMetadata: false);
    if (x == null || !mounted) return;
    final bytes = await x.readAsBytes();
    final cropped = await nav.push<Uint8List>(MaterialPageRoute(builder: (_) => PhotoCropScreen(bytes: bytes)));
    if (cropped == null || !mounted) return;
    await _apply(() async {
      final att = await s.api.uploadProfilePhoto(cropped);
      await s.auth.setAvatar('att:${att.id}');
    }, 'Profile photo updated');
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: s.auth,
      builder: (context, _) {
        final p = s.auth.profile;
        final current = p?.avatar;
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.xl),
              children: [
                Center(child: Avatar(name: p?.displayName ?? '?', seed: p?.id ?? '', size: 104, image: current)),
                const SizedBox(height: Space.m),
                Text('Profile picture', style: tt.titleMedium, textAlign: TextAlign.center),
                Text('Shown to people you chat with, everywhere in Pingo.', style: tt.bodySmall, textAlign: TextAlign.center),
                if (_busy) const Padding(padding: EdgeInsets.only(top: Space.m), child: LinearProgressIndicator()),
                if (_status != null)
                  Padding(
                    padding: const EdgeInsets.only(top: Space.m),
                    child: Semantics(
                      liveRegion: true,
                      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Icon(_error ? Icons.error_outline : Icons.check_circle_rounded, size: 18, color: _error ? c.danger : c.success),
                        const SizedBox(width: Space.xs),
                        Flexible(child: Text(_status!, style: tt.bodyMedium?.copyWith(color: _error ? c.danger : c.success))),
                      ]),
                    ),
                  ),
                const SizedBox(height: Space.l),
                Row(children: [
                  Expanded(
                    child: FilledButton.icon(
                      key: const Key('avatar.upload'),
                      onPressed: _busy ? null : _upload,
                      icon: const Icon(Icons.photo_library_rounded),
                      label: Text(current?.startsWith('att:') == true ? 'Replace photo' : 'Upload photo'),
                    ),
                  ),
                  if (current != null) ...[
                    const SizedBox(width: Space.s),
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const Key('avatar.remove'),
                        onPressed: _busy ? null : () => _apply(() => s.auth.setAvatar(''), 'Using your initials'),
                        icon: Icon(Icons.delete_outline_rounded, color: c.danger),
                        label: Text('Remove', style: TextStyle(color: c.danger)),
                      ),
                    ),
                  ],
                ]),
                const SizedBox(height: Space.xl),
                Text('Initials', style: tt.labelLarge),
                const SizedBox(height: Space.s),
                ListTile(
                  key: const Key('avatar.initials'),
                  contentPadding: EdgeInsets.zero,
                  leading: Avatar(name: p?.displayName ?? '?', seed: p?.id ?? '', size: 48),
                  title: const Text('Use my initials'),
                  subtitle: const Text('Updates automatically when you change your name'),
                  trailing: current == null ? Icon(Icons.check_circle_rounded, color: c.accent) : null,
                  onTap: _busy || current == null ? null : () => _apply(() => s.auth.setAvatar(''), 'Using your initials'),
                ),
                const SizedBox(height: Space.l),
                Text('Avatars', style: tt.labelLarge),
                const SizedBox(height: Space.s),
                Wrap(spacing: Space.s, children: [
                  for (final (id, label) in avatarCategories)
                    ChoiceChip(
                      key: Key('avatar.cat.$id'),
                      label: Text(label),
                      selected: _category == id,
                      onSelected: (_) => setState(() => _category = id),
                    ),
                ]),
                const SizedBox(height: Space.m),
                GridView.count(
                  crossAxisCount: 4,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: Space.m,
                  crossAxisSpacing: Space.m,
                  children: [
                    for (var i = 1; i <= 8; i++)
                      _PresetTile(
                        id: '$_category-$i',
                        selected: current == 'preset:$_category-$i',
                        onTap: _busy ? null : () => _apply(() => s.auth.setAvatar('preset:$_category-$i'), 'Avatar updated'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _PresetTile extends StatelessWidget {
  const _PresetTile({required this.id, required this.selected, this.onTap});

  final String id;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      button: true,
      selected: selected,
      label: 'Avatar ${id.replaceAll('-', ' ')}',
      child: InkWell(
        key: Key('avatar.preset.$id'),
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: selected ? c.accent : Colors.transparent, width: 3),
          ),
          child: ClipOval(
            child: ColoredBox(
              color: c.surface,
              child: Image.asset('assets/avatars/$id.png', fit: BoxFit.cover),
            ),
          ),
        ),
      ),
    );
  }
}

/// Crop step for an uploaded photo: pinch/scroll to zoom, drag to reposition inside the circle,
/// then preview before using it. Pops with a 512×512 PNG.
class PhotoCropScreen extends StatefulWidget {
  const PhotoCropScreen({super.key, required this.bytes});

  final Uint8List bytes;

  @override
  State<PhotoCropScreen> createState() => _PhotoCropScreenState();
}

class _PhotoCropScreenState extends State<PhotoCropScreen> {
  static const _view = 300.0;
  final _boundary = GlobalKey();
  final _tc = TransformationController();
  Uint8List? _preview;
  bool _busy = false;

  Future<void> _capture() async {
    setState(() => _busy = true);
    try {
      final ro = _boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final img = await ro.toImage(pixelRatio: 512 / _view);
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      if (mounted) setState(() => _preview = data!.buffer.asUint8List());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _zoom(double f) {
    final m = _tc.value.clone();
    final cur = m.getMaxScaleOnAxis();
    final next = (cur * f).clamp(1.0, 5.0);
    final k = next / cur;
    // Zoom around the centre of the viewport.
    m
      ..translateByDouble(_view / 2, _view / 2, 0, 1)
      ..scaleByDouble(k, k, 1, 1)
      ..translateByDouble(-_view / 2, -_view / 2, 0, 1);
    _tc.value = m;
  }

  @override
  void dispose() {
    _tc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    final preview = _preview;
    return Scaffold(
      appBar: AppBar(title: Text(preview == null ? 'Crop photo' : 'Preview')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(Space.xl),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (preview == null) ...[
              SizedBox.square(
                dimension: _view,
                child: Stack(children: [
                  RepaintBoundary(
                    key: _boundary,
                    child: ClipRect(
                      child: InteractiveViewer(
                        transformationController: _tc,
                        minScale: 1,
                        maxScale: 5,
                        child: SizedBox.square(dimension: _view, child: Image.memory(widget.bytes, fit: BoxFit.cover)),
                      ),
                    ),
                  ),
                  IgnorePointer(child: CustomPaint(size: const Size.square(_view), painter: _CircleMask(c.canvas.withValues(alpha: 0.72), c.accent))),
                ]),
              ),
              const SizedBox(height: Space.m),
              Text('Drag to reposition. Pinch or use the buttons to zoom.', style: tt.bodySmall, textAlign: TextAlign.center),
              const SizedBox(height: Space.s),
              Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton.filledTonal(key: const Key('crop.zoomOut'), tooltip: 'Zoom out', onPressed: () => _zoom(1 / 1.2), icon: const Icon(Icons.zoom_out_rounded)),
                const SizedBox(width: Space.m),
                IconButton.filledTonal(key: const Key('crop.zoomIn'), tooltip: 'Zoom in', onPressed: () => _zoom(1.2), icon: const Icon(Icons.zoom_in_rounded)),
              ]),
              const SizedBox(height: Space.xl),
              FilledButton(key: const Key('crop.next'), onPressed: _busy ? null : _capture, child: const Text('Preview')),
            ] else ...[
              ClipOval(child: Image.memory(preview, width: 200, height: 200)),
              const SizedBox(height: Space.l),
              Row(mainAxisSize: MainAxisSize.min, children: [
                ClipOval(child: Image.memory(preview, width: 44, height: 44)),
                const SizedBox(width: Space.m),
                Text('How it looks in chats', style: tt.bodyMedium),
              ]),
              const SizedBox(height: Space.xl),
              SizedBox(
                width: 320,
                child: Row(children: [
                  Expanded(child: OutlinedButton(key: const Key('crop.adjust'), onPressed: () => setState(() => _preview = null), child: const Text('Adjust'))),
                  const SizedBox(width: Space.m),
                  Expanded(child: FilledButton(key: const Key('crop.use'), onPressed: () => Navigator.of(context).pop(preview), child: const Text('Use photo'))),
                ]),
              ),
            ],
          ]),
        ),
      ),
    );
  }
}

class _CircleMask extends CustomPainter {
  _CircleMask(this.shade, this.ring);

  final Color shade, ring;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(r)
      ..addOval(r.deflate(2));
    canvas.drawPath(path, Paint()..color = shade);
    canvas.drawOval(r.deflate(2), Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = ring);
  }

  @override
  bool shouldRepaint(_CircleMask old) => old.shade != shade || old.ring != ring;
}
