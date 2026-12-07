import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../design_system/appearance.dart';
import '../../design_system/tokens.dart';

/// Per-conversation colour and wallpaper (visible only to you).
Future<void> showChatLookSheet(BuildContext context, String conversationId) => showModalBottomSheet<void>(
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
          child: Padding(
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

/// Row of wallpaper previews.
class WallpaperPicker extends StatelessWidget {
  const WallpaperPicker({super.key, required this.selected, required this.onPick});

  final String? selected;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox(
      height: 92,
      child: ListView(scrollDirection: Axis.horizontal, children: [
        for (final w in wallpaperOptions)
          Padding(
            padding: const EdgeInsets.only(right: Space.s),
            child: Semantics(
              button: true,
              selected: selected == w,
              label: 'Wallpaper $w',
              excludeSemantics: true,
              child: GestureDetector(
                onTap: () => onPick(w),
                child: Column(children: [
                  Container(
                    width: 56,
                    height: 70,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: selected == w ? c.accent : c.glassStroke, width: selected == w ? 2.5 : 1),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: CustomPaint(painter: WallpaperPainter(w, dark, c.canvas)),
                  ),
                  const SizedBox(height: 4),
                  Text(w == 'none' ? 'Plain' : '${w[0].toUpperCase()}${w.substring(1)}', style: Theme.of(context).textTheme.bodySmall),
                ]),
              ),
            ),
          ),
      ]),
    );
  }
}
