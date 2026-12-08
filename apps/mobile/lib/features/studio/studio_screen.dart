import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../app.dart';
import '../../core/api_client.dart';
import '../../core/studio_models.dart';
import '../../design_system/appearance.dart';
import '../../design_system/glass.dart';
import '../../design_system/tokens.dart';
import 'clip_screen.dart';
import 'sticker_editor.dart';
import 'studio_widgets.dart';
import '../updates/feature_gate.dart';

/// Pingo Studio hub. Opened from Profile, the chat look sheet and the sticker panel — never
/// from the bottom navigation.
class StudioScreen extends StatefulWidget {
  const StudioScreen({super.key});

  @override
  State<StudioScreen> createState() => _StudioScreenState();
}

class _StudioScreenState extends State<StudioScreen> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    StudioController.of(context).load();
  }

  @override
  Widget build(BuildContext context) {
    final studio = StudioController.of(context);
    final tt = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Pingo Studio')),
      body: ListenableBuilder(
        listenable: Listenable.merge([studio, AppScope.of(context).config]),
        builder: (context, _) {
          final lib = studio.library;
          String count(Iterable<StudioItem>? i, String one, String many) {
            final n = i?.length ?? 0;
            return '$n ${n == 1 ? one : many}';
          }

          final cfg = AppScope.of(context).config;
          bool ok(String title) => switch (title) {
                'Sticker Maker' => cfg.on('sticker_creation'),
                'GIF Creator' => cfg.on('gif_creation'),
                'Theme Creator' || 'Wallpaper Creator' => cfg.on('customisation'),
                _ => true,
              };
          if (!cfg.on('studio')) return const FeatureUnavailable(name: 'Pingo Studio');
          final sections = <(String, IconData, String, Widget Function())>[
            ('My Creations', Icons.auto_awesome_mosaic_outlined, count(lib?.items, 'creation', 'creations'), () => const CreationsScreen()),
            ('Sticker Maker', Icons.emoji_emotions_outlined, 'From photos, or videos with sound', () => const StickerMakerScreen()),
            ('Sticker Packs', Icons.collections_bookmark_outlined, '${lib?.packs.length ?? 0} packs', () => const PacksScreen()),
            ('Theme Creator', Icons.palette_outlined, count(lib?.ofKind('theme'), 'theme', 'themes'), () => const ThemeCreatorScreen()),
            ('Wallpaper Creator', Icons.wallpaper_outlined, count(lib?.ofKind('wallpaper'), 'wallpaper', 'wallpapers'), () => const WallpaperCreatorScreen()),
            ('GIF Creator', Icons.gif_box_outlined, count(lib?.ofKind('gif'), 'GIF', 'GIFs'), () => const GifScreen()),
            ('Shared with me', Icons.inbox_outlined, 'Packs and designs friends sent you', () => const SharedScreen()),
          ];
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView(padding: const EdgeInsets.all(Space.xl), children: [
                Text('Make stickers, GIFs, themes and wallpapers, and share them in your chats.', style: tt.bodyMedium),
                if (studio.error != null) Padding(padding: const EdgeInsets.only(top: Space.m), child: Text(studio.error!)),
                const SizedBox(height: Space.l),
                LayoutBuilder(builder: (context, cons) {
                  final cols = cons.maxWidth > 560 ? 3 : 2;
                  return GridView.count(
                    crossAxisCount: cols,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: Space.m,
                    crossAxisSpacing: Space.m,
                    childAspectRatio: 1.25,
                    children: [
                      for (final (title, icon, sub, page) in sections.where((x) => ok(x.$1)))
                        _SectionCard(title: title, icon: icon, subtitle: sub, onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => page()))),
                    ],
                  );
                }),
              ]),
            ),
          );
        },
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.title, required this.icon, required this.subtitle, required this.onTap});

  final String title, subtitle;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    return Material(
      color: c.surface,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(Space.l),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(22), border: Border.all(color: c.glassStroke)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(color: c.accent.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
              child: Icon(icon, color: c.accent),
            ),
            const Spacer(),
            Text(title, style: tt.titleSmall),
            Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: tt.bodySmall),
          ]),
        ),
      ),
    );
  }
}

Widget _grid(List<Widget> children) => Wrap(spacing: Space.m, runSpacing: Space.m, children: children);

// ---------------------------------------------------------------------------------------------
// My Creations

class CreationsScreen extends StatefulWidget {
  const CreationsScreen({super.key, this.initialKind});

  final String? initialKind;

  @override
  State<CreationsScreen> createState() => _CreationsScreenState();
}

class _CreationsScreenState extends State<CreationsScreen> {
  late String? _kind = widget.initialKind;

  @override
  Widget build(BuildContext context) {
    final studio = StudioController.of(context);
    studio.ensure();
    return Scaffold(
      appBar: AppBar(title: const Text('My Creations')),
      body: ListenableBuilder(
        listenable: studio,
        builder: (context, _) {
          final items = (studio.library?.items ?? const <StudioItem>[]).where((i) => _kind == null || i.kind == _kind).toList();
          return ListView(padding: const EdgeInsets.all(Space.xl), children: [
            Wrap(spacing: Space.s, runSpacing: Space.s, children: [
              for (final (k, l) in [(null, 'All'), ('sticker', 'Stickers'), ('gif', 'GIFs'), ('theme', 'Themes'), ('wallpaper', 'Wallpapers')])
                ChoiceChip(label: Text(l), selected: _kind == k, onSelected: (_) => setState(() => _kind = k)),
            ]),
            const SizedBox(height: Space.l),
            if (studio.loading && studio.library == null) const Center(child: CircularProgressIndicator()),
            if (studio.library != null && items.isEmpty) const Padding(padding: EdgeInsets.all(Space.xxl), child: Text('Nothing here yet.', textAlign: TextAlign.center)),
            _grid([for (final i in items) StudioItemTile(item: i, onTap: () => showItemActions(context, i))]),
          ]);
        },
      ),
    );
  }
}

/// Applies a theme or wallpaper creation on this device.
void applyCreation(BuildContext context, StudioItem item, {String? conversationId}) {
  final ap = AppScope.of(context).appearance;
  if (item.kind == 'theme') {
    final b = parseHex(item.data['bubble'] as String?), cv = parseHex(item.data['canvas'] as String?);
    if (b == null || cv == null) return;
    ap.addCustomTheme(item.id, item.name, b, cv);
    final id = 'custom:${item.id}';
    if (conversationId != null) {
      final look = ap.lookFor(conversationId);
      ap.setChatLook(conversationId, ChatLook(accent: look.accent, wallpaper: look.wallpaper, theme: id));
    } else {
      ap.setChatTheme(id);
    }
  } else if (item.kind == 'wallpaper') {
    final id = item.attachment != null ? 'custom:${item.attachment!.id}' : 'color:${item.data['color']}';
    ap.addCustomWallpaper(id);
    if (conversationId != null) {
      final look = ap.lookFor(conversationId);
      ap.setChatLook(conversationId, ChatLook(accent: look.accent, wallpaper: id, theme: look.theme));
    } else {
      ap.setWallpaper(id);
    }
  }
}

/// Picks one of the user's conversations.
Future<String?> pickConversation(BuildContext context) {
  final s = AppScope.of(context);
  final me = s.auth.accountId ?? '';
  return showGlassSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: ListView(shrinkWrap: true, children: [
        const ListTile(title: Text('Share to…')),
        for (final c in s.conversations.items.where((c) => c.canPost))
          ListTile(leading: const Icon(Icons.chat_bubble_outline_rounded), title: Text(c.displayTitle(me)), onTap: () => Navigator.pop(ctx, c.id)),
      ]),
    ),
  );
}

Future<void> shareToChat(BuildContext context, {String? packId, String? itemId}) async {
  final api = AppScope.of(context).api;
  final conv = await pickConversation(context);
  if (conv == null || !context.mounted) return;
  try {
    await api.shareStudio(conv, _uuid(), packId: packId, itemId: itemId);
    if (context.mounted) toast(context, 'Shared');
  } on ApiException catch (e) {
    if (context.mounted) toast(context, e.message);
  }
}

String _uuid() => const Uuid().v7();

Future<void> showItemActions(BuildContext context, StudioItem item, {String? conversationId}) {
  final studio = StudioController.of(context);
  return showGlassSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) {
      Future<void> act(Future<String?> f, [String? ok]) async {
        Navigator.pop(ctx);
        final err = await f;
        if (context.mounted && (err != null || ok != null)) toast(context, err ?? ok!);
      }

      final lib = studio.library;
      final mediaKind = item.kind == 'sticker' || item.kind == 'gif';
      return SafeArea(
        child: ListView(shrinkWrap: true, children: [
          ListTile(title: Text(item.label), subtitle: Text(item.sound ? 'Animated · with sound' : (item.animated ? 'Animated' : item.kind))),
          if (mediaKind)
            ListTile(
              leading: Icon(item.favourite ? Icons.star_rounded : Icons.star_border_rounded),
              title: Text(item.favourite ? 'Remove from favourites' : 'Add to favourites'),
              onTap: () => act(studio.run(() => studio.api.updateStudioItem(item.id, favourite: !item.favourite))),
            ),
          if (item.kind == 'theme' || item.kind == 'wallpaper') ...[
            ListTile(
              key: const Key('item.applyAll'),
              leading: const Icon(Icons.check_circle_outline),
              title: const Text('Use for all chats'),
              onTap: () {
                Navigator.pop(ctx);
                applyCreation(context, item);
                toast(context, 'Applied');
              },
            ),
            if (conversationId != null)
              ListTile(
                leading: const Icon(Icons.chat_outlined),
                title: const Text('Use for this chat'),
                onTap: () {
                  Navigator.pop(ctx);
                  applyCreation(context, item, conversationId: conversationId);
                  toast(context, 'Applied to this chat');
                },
              ),
          ],
          if (mediaKind && lib != null && lib.packs.isNotEmpty)
            ListTile(
              leading: const Icon(Icons.library_add_outlined),
              title: const Text('Add to a pack'),
              onTap: () async {
                Navigator.pop(ctx);
                final pack = await showGlassSheet<StickerPack>(
                  context: context,
                  builder: (c2) => SafeArea(
                    child: ListView(shrinkWrap: true, children: [
                      for (final p in lib.packs) ListTile(title: Text(p.name), trailing: p.itemIds.contains(item.id) ? const Icon(Icons.check) : null, onTap: () => Navigator.pop(c2, p)),
                    ]),
                  ),
                );
                if (pack == null) return;
                final err = await studio.run(() => studio.api.setPackItem(pack.id, item.id, true));
                if (context.mounted) toast(context, err ?? 'Added to ${pack.name}');
              },
            ),
          ListTile(leading: const Icon(Icons.ios_share_rounded), title: const Text('Share to a chat'), onTap: () {
            Navigator.pop(ctx);
            shareToChat(context, itemId: item.id);
          }),
          ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: const Text('Rename'),
            onTap: () async {
              Navigator.pop(ctx);
              final n = await askName(context, title: 'Rename', initial: item.name, max: 64);
              if (n == null) return;
              final err = await studio.run(() => studio.api.updateStudioItem(item.id, name: n));
              if (err != null && context.mounted) toast(context, err);
            },
          ),
          ListTile(
            leading: Icon(Icons.delete_outline_rounded, color: context.colors.danger),
            title: Text('Delete', style: TextStyle(color: context.colors.danger)),
            onTap: () => act(studio.run(() => studio.api.deleteStudioItem(item.id)), 'Deleted'),
          ),
        ]),
      );
    },
  );
}

// ---------------------------------------------------------------------------------------------
// Sticker maker

class StickerMakerScreen extends StatelessWidget {
  const StickerMakerScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final studio = StudioController.of(context);
    studio.ensure();
    Future<void> photo() async {
      final nav = Navigator.of(context);
      final x = await ImagePicker().pickImage(source: ImageSource.gallery, requestFullMetadata: false);
      if (x == null) return;
      final bytes = await x.readAsBytes();
      final item = await nav.push<StudioItem>(MaterialPageRoute(builder: (_) => StickerEditorScreen(bytes: bytes)));
      if (item != null && context.mounted) toast(context, 'Sticker saved');
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Sticker Maker')),
      body: ListenableBuilder(
        listenable: studio,
        builder: (context, _) {
          final lib = studio.library;
          return ListView(padding: const EdgeInsets.all(Space.xl), children: [
            Card(
              child: ListTile(
                key: const Key('maker.photo'),
                leading: const Icon(Icons.photo_outlined),
                title: const Text('From a photo'),
                subtitle: const Text('Crop, remove the background, add an outline or text'),
                onTap: photo,
              ),
            ),
            Card(
              child: ListTile(
                key: const Key('maker.video'),
                leading: const Icon(Icons.music_video_outlined),
                title: const Text('From a video, with sound'),
                subtitle: Text(lib == null || lib.videoTools ? 'Trim up to 8 seconds, adjust the volume' : 'Not available: this server has no video processing (FFmpeg)'),
                enabled: lib == null || lib.videoTools,
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ClipScreen(format: 'sticker'))),
              ),
            ),
            const StudioHeader('My stickers'),
            _grid([for (final i in lib?.ofKind('sticker') ?? const <StudioItem>[]) StudioItemTile(item: i, onTap: () => showItemActions(context, i))]),
          ]);
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Packs

class PacksScreen extends StatelessWidget {
  const PacksScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final studio = StudioController.of(context);
    studio.ensure();
    return Scaffold(
      appBar: AppBar(title: const Text('Sticker Packs')),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('packs.new'),
        onPressed: () async {
          final name = await askName(context, title: 'New pack');
          if (name == null || name.isEmpty) return;
          final err = await studio.run(() => studio.api.createPack(name));
          if (err != null && context.mounted) toast(context, err);
        },
        icon: const Icon(Icons.add),
        label: const Text('New pack'),
      ),
      body: ListenableBuilder(
        listenable: studio,
        builder: (context, _) {
          final lib = studio.library;
          if (lib == null) return const Center(child: CircularProgressIndicator());
          if (lib.packs.isEmpty) return const Center(child: Padding(padding: EdgeInsets.all(Space.xxl), child: Text('Create a pack to organise your stickers.')));
          return ListView(padding: const EdgeInsets.all(Space.l), children: [
            for (final p in lib.packs)
              ListTile(
                leading: SizedBox.square(
                  dimension: 48,
                  child: () {
                    final icon = lib.item(p.iconItemId ?? (p.itemIds.isEmpty ? '' : p.itemIds.first));
                    return icon?.attachment == null
                        ? const Icon(Icons.collections_bookmark_outlined)
                        : StickerView(attachment: icon!.attachment!, size: 48, interactive: false);
                  }(),
                ),
                title: Text(p.name),
                subtitle: Text('${p.itemIds.length} stickers'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PackScreen(packId: p.id))),
              ),
          ]);
        },
      ),
    );
  }
}

class PackScreen extends StatelessWidget {
  const PackScreen({super.key, required this.packId});

  final String packId;

  @override
  Widget build(BuildContext context) {
    final studio = StudioController.of(context);
    return ListenableBuilder(
      listenable: studio,
      builder: (context, _) {
        final lib = studio.library;
        final pack = lib?.packs.where((p) => p.id == packId).firstOrNull;
        if (lib == null || pack == null) return const Scaffold(body: Center(child: Text('Pack not found')));
        final items = [for (final id in pack.itemIds) ?lib.item(id)];
        return Scaffold(
          appBar: AppBar(title: Text(pack.name), actions: [
            IconButton(tooltip: 'Share pack', icon: const Icon(Icons.ios_share_rounded), onPressed: () => shareToChat(context, packId: pack.id)),
            IconButton(
              tooltip: 'Rename pack',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () async {
                final n = await askName(context, title: 'Rename pack', initial: pack.name);
                if (n == null || n.isEmpty) return;
                final err = await studio.run(() => studio.api.updatePack(pack.id, name: n));
                if (err != null && context.mounted) toast(context, err);
              },
            ),
            IconButton(
              tooltip: 'Delete pack',
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: Text('Delete “${pack.name}”?'),
                    content: const Text('The stickers stay in My Creations.'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                      FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
                    ],
                  ),
                );
                if (ok != true || !context.mounted) return;
                final nav = Navigator.of(context);
                await studio.run(() => studio.api.deletePack(pack.id));
                nav.pop();
              },
            ),
          ]),
          floatingActionButton: FloatingActionButton.extended(
            key: const Key('pack.add'),
            onPressed: () async {
              final candidates = lib.items.where((i) => (i.kind == 'sticker' || i.kind == 'gif') && !pack.itemIds.contains(i.id)).toList();
              if (candidates.isEmpty) return toast(context, 'Make some stickers first');
              final chosen = await showGlassSheet<Set<String>>(context: context, isScrollControlled: true, builder: (_) => _MultiPick(items: candidates));
              if (chosen == null || chosen.isEmpty) return;
              final err = await studio.run(() async {
                for (final id in chosen) {
                  await studio.api.setPackItem(pack.id, id, true);
                }
              });
              if (err != null && context.mounted) toast(context, err);
            },
            icon: const Icon(Icons.add),
            label: const Text('Add stickers'),
          ),
          body: ListView(padding: const EdgeInsets.all(Space.xl), children: [
            if (items.isEmpty) const Text('This pack is empty.'),
            _grid([
              for (final i in items)
                StudioItemTile(
                  item: i,
                  selected: pack.iconItemId == i.id,
                  onTap: () => showGlassSheet<void>(
                    context: context,
                    builder: (ctx) => SafeArea(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        ListTile(
                          leading: const Icon(Icons.image_outlined),
                          title: const Text('Use as pack icon'),
                          onTap: () {
                            Navigator.pop(ctx);
                            studio.run(() => studio.api.updatePack(pack.id, iconItemId: i.id));
                          },
                        ),
                        ListTile(
                          leading: const Icon(Icons.remove_circle_outline),
                          title: const Text('Remove from pack'),
                          onTap: () {
                            Navigator.pop(ctx);
                            studio.run(() => studio.api.setPackItem(pack.id, i.id, false));
                          },
                        ),
                      ]),
                    ),
                  ),
                ),
            ]),
          ]),
        );
      },
    );
  }
}

class _MultiPick extends StatefulWidget {
  const _MultiPick({required this.items});

  final List<StudioItem> items;

  @override
  State<_MultiPick> createState() => _MultiPickState();
}

class _MultiPickState extends State<_MultiPick> {
  final _sel = <String>{};

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(Space.l),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Choose stickers', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: Space.m),
            Flexible(
              child: SingleChildScrollView(
                child: _grid([
                  for (final i in widget.items)
                    StudioItemTile(
                      item: i,
                      size: 84,
                      selected: _sel.contains(i.id),
                      onTap: () => setState(() => _sel.contains(i.id) ? _sel.remove(i.id) : _sel.add(i.id)),
                    ),
                ]),
              ),
            ),
            const SizedBox(height: Space.m),
            FilledButton(key: const Key('pick.done'), onPressed: () => Navigator.pop(context, _sel), child: Text('Add ${_sel.length}')),
          ]),
        ),
      );
}

// ---------------------------------------------------------------------------------------------
// Theme creator

class ThemeCreatorScreen extends StatefulWidget {
  const ThemeCreatorScreen({super.key});

  @override
  State<ThemeCreatorScreen> createState() => _ThemeCreatorScreenState();
}

class _ThemeCreatorScreenState extends State<ThemeCreatorScreen> {
  Color _bubble = const Color(0xFF3D5A80), _canvas = const Color(0xFFF1EFEA);
  final _name = TextEditingController(text: 'My theme');
  bool _busy = false;

  static const _bubbles = [Color(0xFF3D5A80), Color(0xFF2E5A43), Color(0xFF7A2E3A), Color(0xFF5B4B8A), Color(0xFF36393F), Color(0xFFF7A48B), Color(0xFFA8E0C6), Color(0xFFF6D365)];
  static const _canvases = [Color(0xFFF1EFEA), Color(0xFFEEF2F5), Color(0xFFF6EFF0), Color(0xFFEEF3EE), Color(0xFF15171A), Color(0xFF1C1A17), Color(0xFF111827)];

  Widget _colors(String label, Color value, List<Color> options, ValueChanged<Color> set) {
    final c = context.colors;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      StudioHeader(label),
      Wrap(spacing: Space.s, runSpacing: Space.s, crossAxisAlignment: WrapCrossAlignment.center, children: [
        for (final o in options) AccentSwatch(color: o, size: 36, label: '$label ${toHex(o)}', selected: o == value, onTap: () => set(o)),
        SizedBox(
          width: 120,
          child: TextFormField(
            key: Key('theme.hex.$label'),
            initialValue: toHex(value),
            decoration: InputDecoration(labelText: 'HEX', isDense: true, prefixIcon: Icon(Icons.tag, size: 16, color: c.textSecondary)),
            onChanged: (v) {
              final col = parseHex(v);
              if (col != null) set(col);
            },
          ),
        ),
      ]),
    ]);
  }

  Future<void> _save({bool apply = false}) async {
    final studio = StudioController.of(context);
    setState(() => _busy = true);
    try {
      final item = await studio.api.createStudioItem(kind: 'theme', name: _name.text.trim(), data: {'bubble': toHex(_bubble), 'canvas': toHex(_canvas)});
      await studio.load();
      if (!mounted) return;
      AppScope.of(context).appearance.addCustomTheme(item.id, item.name, _bubble, _canvas);
      if (apply) applyCreation(context, item);
      toast(context, apply ? 'Theme saved and applied' : 'Theme saved');
      Navigator.pop(context);
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final preset = ChatThemePreset.custom('preview', _name.text, _bubble, _canvas);
    return Scaffold(
      appBar: AppBar(title: const Text('Theme Creator')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(padding: const EdgeInsets.all(Space.xl), children: [
            ChatThemePreview(preset: preset),
            const SizedBox(height: Space.m),
            TextField(key: const Key('theme.name'), controller: _name, maxLength: 64, decoration: const InputDecoration(labelText: 'Theme name'), onChanged: (_) => setState(() {})),
            _colors('Bubble', _bubble, _bubbles, (v) => setState(() => _bubble = v)),
            _colors('Background', _canvas, _canvases, (v) => setState(() => _canvas = v)),
            const SizedBox(height: Space.s),
            Text('Text colour is chosen automatically for readability.', style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: Space.xl),
            Row(children: [
              Expanded(child: OutlinedButton(onPressed: _busy ? null : () => _save(), child: const Text('Save'))),
              const SizedBox(width: Space.m),
              Expanded(child: FilledButton(key: const Key('theme.saveApply'), onPressed: _busy ? null : () => _save(apply: true), child: const Text('Save & use'))),
            ]),
          ]),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Wallpaper creator

class WallpaperCreatorScreen extends StatefulWidget {
  const WallpaperCreatorScreen({super.key});

  @override
  State<WallpaperCreatorScreen> createState() => _WallpaperCreatorScreenState();
}

class _WallpaperCreatorScreenState extends State<WallpaperCreatorScreen> {
  static const _w = 180.0, _h = 320.0;
  final _boundary = GlobalKey();
  Uint8List? _photo;
  double _dim = 0.15;
  Color _color = const Color(0xFFE9E4DA);
  bool _busy = false;

  Future<void> _pick() async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, requestFullMetadata: false);
    if (x == null) return;
    final b = await x.readAsBytes();
    setState(() => _photo = b);
  }

  Future<void> _save({required bool photo}) async {
    final studio = StudioController.of(context);
    setState(() => _busy = true);
    try {
      StudioItem item;
      if (photo) {
        final ro = _boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await ro.toImage(pixelRatio: 4); // 720×1280
        final png = (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
        final att = await studio.api.uploadStudio(png, kind: 'image');
        item = await studio.api.createStudioItem(kind: 'wallpaper', name: 'My wallpaper', attachmentId: att.id);
      } else {
        item = await studio.api.createStudioItem(kind: 'wallpaper', name: 'Colour ${toHex(_color)}', data: {'color': toHex(_color)});
      }
      await studio.load();
      if (!mounted) return;
      applyCreation(context, item);
      toast(context, 'Wallpaper saved and applied');
      Navigator.pop(context);
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Wallpaper Creator')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(padding: const EdgeInsets.all(Space.xl), children: [
            const StudioHeader('From your photo'),
            if (_photo == null)
              OutlinedButton.icon(key: const Key('wallpaper.pick'), onPressed: _pick, icon: const Icon(Icons.photo_outlined), label: const Text('Choose a photo'))
            else ...[
              Center(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: SizedBox(
                    width: _w,
                    height: _h,
                    child: RepaintBoundary(
                      key: _boundary,
                      child: Stack(fit: StackFit.expand, children: [
                        ClipRect(child: InteractiveViewer(minScale: 1, maxScale: 5, child: SizedBox(width: _w, height: _h, child: Image.memory(_photo!, fit: BoxFit.cover)))),
                        IgnorePointer(child: ColoredBox(color: Colors.black.withValues(alpha: _dim))),
                      ]),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: Space.s),
              Text('Drag and pinch to frame it.', style: tt.bodySmall, textAlign: TextAlign.center),
              Row(children: [const Text('Dim'), Expanded(child: Slider(value: _dim, max: 0.6, onChanged: (v) => setState(() => _dim = v)))]),
              Row(children: [
                TextButton(onPressed: _pick, child: const Text('Change photo')),
                const SizedBox(width: Space.m),
                Expanded(child: FilledButton(key: const Key('wallpaper.savePhoto'), onPressed: _busy ? null : () => _save(photo: true), child: const Text('Save & use'))),
              ]),
            ],
            const StudioHeader('Solid colour'),
            Wrap(spacing: Space.s, runSpacing: Space.s, children: [
              for (final c in const [Color(0xFFE9E4DA), Color(0xFFDDE6EE), Color(0xFFE4EDE4), Color(0xFFF1E4E6), Color(0xFF1E2126), Color(0xFF22201C), Color(0xFF16202C)])
                AccentSwatch(color: c, size: 40, label: 'Wallpaper colour ${toHex(c)}', selected: _color == c, onTap: () => setState(() => _color = c)),
            ]),
            const SizedBox(height: Space.m),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton(key: const Key('wallpaper.saveColor'), onPressed: _busy ? null : () => _save(photo: false), child: const Text('Save colour & use')),
            ),
            if (_busy) const LinearProgressIndicator(),
          ]),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// GIFs

class GifScreen extends StatefulWidget {
  const GifScreen({super.key});

  @override
  State<GifScreen> createState() => _GifScreenState();
}

class _GifScreenState extends State<GifScreen> {
  final _q = TextEditingController();
  List<ExternalGif>? _results;
  bool _busy = false;
  String? _searchError;

  Future<void> _import() async {
    final studio = StudioController.of(context);
    final res = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['gif']);
    if (res.isEmpty) return;
    final f = res.first;
    final bytes = await f.xFile.readAsBytes();
    setState(() => _busy = true);
    final err = await studio.run(() async {
      final att = await studio.api.uploadStudio(bytes, kind: 'image');
      await studio.api.createStudioItem(kind: 'gif', name: f.name.replaceAll('.gif', ''), attachmentId: att.id);
    });
    if (mounted) {
      setState(() => _busy = false);
      toast(context, err ?? 'GIF added');
    }
  }

  Future<void> _search() async {
    final api = AppScope.of(context).api;
    setState(() => (_busy = true, _searchError = null));
    try {
      final r = await api.searchGifs(_q.text);
      setState(() => _results = r);
    } on ApiException catch (e) {
      setState(() => _searchError = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final studio = StudioController.of(context);
    studio.ensure();
    final tt = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('GIF Creator')),
      body: ListenableBuilder(
        listenable: studio,
        builder: (context, _) {
          final lib = studio.library;
          return ListView(padding: const EdgeInsets.all(Space.xl), children: [
            Card(child: ListTile(key: const Key('gif.import'), leading: const Icon(Icons.upload_file_outlined), title: const Text('Import a GIF'), subtitle: const Text('From your device'), onTap: _busy ? null : _import)),
            Card(
              child: ListTile(
                key: const Key('gif.fromVideo'),
                leading: const Icon(Icons.movie_creation_outlined),
                title: const Text('Make a GIF from a video'),
                subtitle: Text(lib == null || lib.videoTools ? 'Choose up to 8 seconds' : 'Not available: this server has no video processing (FFmpeg)'),
                enabled: lib == null || lib.videoTools,
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ClipScreen(format: 'gif'))),
              ),
            ),
            if (_busy) const LinearProgressIndicator(),
            const StudioHeader('Search GIFs'),
            if (lib != null && !lib.gifSearch)
              Text('GIF search isn’t set up on this server. It needs a GIPHY API key (Tenor’s API has shut down). Your own GIFs work without it.', style: tt.bodySmall)
            else ...[
              TextField(
                key: const Key('gif.search'),
                controller: _q,
                decoration: InputDecoration(hintText: 'Search or leave empty for trending', prefixIcon: const Icon(Icons.search), suffixIcon: IconButton(onPressed: _search, icon: const Icon(Icons.arrow_forward))),
                onSubmitted: (_) => _search(),
              ),
              if (_searchError != null) Text(_searchError!),
              if (_results != null)
                _grid([
                  for (final g in _results!)
                    GestureDetector(
                      onTap: () async {
                        final err = await studio.run(() => studio.api.importGif(g.id));
                        if (context.mounted) toast(context, err ?? 'Saved to My GIFs');
                      },
                      child: ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.network(g.previewUrl, width: 110, height: 110, fit: BoxFit.cover)),
                    ),
                ]),
              Padding(padding: const EdgeInsets.only(top: Space.s), child: Text('Powered by ${lib?.gifProvider ?? 'GIPHY'}', style: tt.labelSmall)),
            ],
            const StudioHeader('My GIFs'),
            _grid([for (final i in lib?.ofKind('gif') ?? const <StudioItem>[]) StudioItemTile(item: i, onTap: () => showItemActions(context, i))]),
          ]);
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Shared with me

class SharedScreen extends StatefulWidget {
  const SharedScreen({super.key});

  @override
  State<SharedScreen> createState() => _SharedScreenState();
}

class _SharedScreenState extends State<SharedScreen> {
  Future<List<SharePreview>>? _f;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _f ??= AppScope.of(context).api.studioShared();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Shared with me')),
        body: FutureBuilder<List<SharePreview>>(
          future: _f,
          builder: (context, snap) {
            if (snap.hasError) return const Center(child: Text('Couldn’t load shared items'));
            final list = snap.data;
            if (list == null) return const Center(child: CircularProgressIndicator());
            if (list.isEmpty) return const Center(child: Padding(padding: EdgeInsets.all(Space.xxl), child: Text('When friends share packs or designs in a chat, they appear here.')));
            return ListView(children: [
              for (final s in list)
                ListTile(
                  leading: Icon(s.kind == 'pack' ? Icons.collections_bookmark_outlined : Icons.palette_outlined),
                  title: Text(s.name),
                  subtitle: Text('${s.kind == 'pack' ? 'Sticker pack · ${s.items.length}' : s.kind}${s.saved ? ' · saved' : ''}'),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => SharePreviewScreen(shareId: s.id))),
                ),
            ]);
          },
        ),
      );
}

/// Preview of a shared pack/creation with Save to my Studio.
class SharePreviewScreen extends StatefulWidget {
  const SharePreviewScreen({super.key, required this.shareId});

  final String shareId;

  @override
  State<SharePreviewScreen> createState() => _SharePreviewScreenState();
}

class _SharePreviewScreenState extends State<SharePreviewScreen> {
  SharePreview? _p;
  String? _error;
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_p == null && _error == null) _load();
  }

  Future<void> _load() async {
    try {
      final p = await AppScope.of(context).api.studioShare(widget.shareId);
      setState(() => _p = p);
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    }
  }

  Future<void> _save() async {
    final studio = StudioController.of(context);
    setState(() => _busy = true);
    try {
      final p = await studio.api.saveStudioShare(widget.shareId);
      await studio.load();
      setState(() => _p = p);
      if (mounted) toast(context, 'Saved to your Studio');
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    return Scaffold(
      appBar: AppBar(title: Text(p?.name ?? 'Shared')),
      body: _error != null
          ? Center(child: Text(_error!))
          : p == null
              ? const Center(child: CircularProgressIndicator())
              : ListView(padding: const EdgeInsets.all(Space.xl), children: [
                  Text(p.kind == 'pack' ? 'Sticker pack · ${p.items.length} stickers' : 'Shared ${p.kind}', style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: Space.l),
                  _grid([for (final i in p.items) StudioItemTile(item: i, size: 110)]),
                  const SizedBox(height: Space.xl),
                  FilledButton.icon(
                    key: const Key('share.save'),
                    onPressed: p.saved || _busy ? null : _save,
                    icon: Icon(p.saved ? Icons.check : Icons.download_rounded),
                    label: Text(p.saved ? 'In your Studio' : 'Save to my Studio'),
                  ),
                ]),
    );
  }
}
