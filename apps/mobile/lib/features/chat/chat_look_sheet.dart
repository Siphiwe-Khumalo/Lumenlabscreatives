import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/studio_models.dart';
import '../../design_system/appearance.dart';
import '../studio/studio_screen.dart';
import '../studio/studio_widgets.dart';
import '../../design_system/glass.dart';
import '../../design_system/tokens.dart';

/// Per-conversation colour and wallpaper (visible only to you).
Future<void> showChatLookSheet(BuildContext context, String conversationId) => showGlassSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _ChatLookSheet(conversationId: conversationId),
    );

class _ChatLookSheet extends StatelessWidget {
  const _ChatLookSheet({required this.conversationId});

  final String conversationId;

  @override
  Widget build(BuildContext context) {
    final a = AppScope.of(context).appearance;
    final tt = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: a,
      builder: (context, _) {
        final look = a.lookFor(conversationId);
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.xl),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('This chat’s look', style: tt.titleLarge),
              const SizedBox(height: 2),
              Text('Only you see these colours.', style: tt.bodySmall),
              const SizedBox(height: Space.l),
              Text('Theme', style: tt.labelLarge),
              const SizedBox(height: Space.s),
              ChatThemePicker(
                selected: look.theme,
                onPick: (t) => a.setChatLook(conversationId, ChatLook(accent: look.accent, wallpaper: look.wallpaper, theme: t)),
              ),
              const SizedBox(height: Space.l),
              Text('Accent colour', style: tt.labelLarge),
              const SizedBox(height: Space.s),
              Wrap(spacing: Space.s, runSpacing: Space.s, children: [
                for (final o in accentOptions)
                  AccentSwatch(
                    color: o.light,
                    label: o.name,
                    selected: look.accent == o.id,
                    onTap: () => a.setChatLook(conversationId, ChatLook(accent: o.id, wallpaper: look.wallpaper, theme: look.theme)),
                  ),
              ]),
              const SizedBox(height: Space.l),
              Text('Wallpaper', style: tt.labelLarge),
              const SizedBox(height: Space.s),
              WallpaperPicker(
                selected: look.wallpaper,
                onPick: (w) => a.setChatLook(conversationId, ChatLook(accent: look.accent, wallpaper: w, theme: look.theme)),
              ),
              const SizedBox(height: Space.l),
              OutlinedButton.icon(
                key: const Key('look.studio'),
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CreationsPickerForChat(conversationId: conversationId))),
                icon: const Icon(Icons.auto_awesome_rounded),
                label: const Text('My themes & wallpapers from Studio'),
              ),
              TextButton.icon(
                onPressed: () => a.setChatLook(conversationId, null),
                icon: const Icon(Icons.restart_alt_rounded),
                label: const Text('Use my default look'),
              ),
            ]),
          ),
        );
      },
    );
  }
}

/// Wallpaper chooser: neutral patterns plus the photo gallery with category filters.
class WallpaperPicker extends StatefulWidget {
  const WallpaperPicker({super.key, required this.selected, required this.onPick});

  final String? selected;
  final ValueChanged<String> onPick;

  @override
  State<WallpaperPicker> createState() => _WallpaperPickerState();
}

class _WallpaperPickerState extends State<WallpaperPicker> {
  String? _category; // null = all photos

  Widget _tile(BuildContext context, String w, String label) {
    final c = context.colors;
    final selected = widget.selected == w;
    return Padding(
      padding: const EdgeInsets.only(right: Space.s),
      child: Semantics(
        button: true,
        selected: selected,
        label: 'Wallpaper $label',
        excludeSemantics: true,
        child: GestureDetector(
          onTap: () => widget.onPick(w),
          child: Column(children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              width: 60,
              height: 96,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: selected ? c.accent : c.glassStroke, width: selected ? 2.5 : 1),
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(fit: StackFit.expand, children: [
                ChatWallpaper(id: w, base: c.canvas, thumbnail: true),
                if (selected)
                  Align(
                    alignment: Alignment.bottomRight,
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Icon(Icons.check_circle_rounded, size: 18, color: c.accent),
                    ),
                  ),
              ]),
            ),
            const SizedBox(height: 4),
            Text(label, style: Theme.of(context).textTheme.bodySmall),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    String photoLabel(String id) {
      final (cat, n) = (id.substring(6).split('-').first, id.split('-').last);
      return '${photoWallpaperCategories.firstWhere((e) => e.$1 == cat).$2} $n';
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text('Patterns', style: tt.bodySmall),
      const SizedBox(height: Space.xs),
      SizedBox(
        height: 120,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          for (final w in wallpaperOptions) _tile(context, w, w == 'none' ? 'Plain' : '${w[0].toUpperCase()}${w.substring(1)}'),
        ]),
      ),
      if (customWallpapers.isNotEmpty) ...[
        const SizedBox(height: Space.s),
        Text('My wallpapers', style: tt.bodySmall),
        const SizedBox(height: Space.xs),
        SizedBox(
          height: 120,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final (i, w) in customWallpapers.indexed) _tile(context, w, 'Mine ${i + 1}'),
          ]),
        ),
      ],
      const SizedBox(height: Space.s),
      Text('Photos', style: tt.bodySmall),
      const SizedBox(height: Space.xs),
      Wrap(spacing: Space.s, runSpacing: Space.s, children: [
        ChoiceChip(label: const Text('All'), selected: _category == null, onSelected: (_) => setState(() => _category = null)),
        for (final (id, label) in photoWallpaperCategories)
          ChoiceChip(label: Text(label), selected: _category == id, onSelected: (_) => setState(() => _category = id)),
      ]),
      const SizedBox(height: Space.s),
      SizedBox(
        height: 120,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          for (final w in photoWallpapers(_category)) _tile(context, w, photoLabel(w)),
        ]),
      ),
      Text('Photos from Unsplash (Unsplash License).', style: tt.bodySmall),
    ]);
  }
}

/// Studio shortcut from a chat: apply one of my themes/wallpapers here, or create a new one.
class CreationsPickerForChat extends StatelessWidget {
  const CreationsPickerForChat({super.key, required this.conversationId});

  final String conversationId;

  @override
  Widget build(BuildContext context) {
    final studio = StudioController.of(context);
    studio.ensure();
    return Scaffold(
      appBar: AppBar(title: const Text('Studio designs'), actions: [
        TextButton(onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const StudioScreen())), child: const Text('Open Studio')),
      ]),
      body: ListenableBuilder(
        listenable: studio,
        builder: (context, _) {
          final items = (studio.library?.items ?? const <StudioItem>[]).where((i) => i.kind == 'theme' || i.kind == 'wallpaper').toList();
          return ListView(padding: const EdgeInsets.all(Space.xl), children: [
            Row(children: [
              Expanded(child: OutlinedButton(onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ThemeCreatorScreen())), child: const Text('New theme'))),
              const SizedBox(width: Space.m),
              Expanded(child: OutlinedButton(onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const WallpaperCreatorScreen())), child: const Text('New wallpaper'))),
            ]),
            const SizedBox(height: Space.l),
            if (items.isEmpty) const Text('You haven’t made any themes or wallpapers yet.'),
            Wrap(spacing: Space.m, runSpacing: Space.m, children: [
              for (final i in items) StudioItemTile(item: i, onTap: () => showItemActions(context, i, conversationId: conversationId)),
            ]),
          ]);
        },
      ),
    );
  }
}
