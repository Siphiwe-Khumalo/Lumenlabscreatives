import 'package:material_ui/material_ui.dart';

import '../../core/studio_models.dart';
import '../../design_system/glass.dart';
import '../../design_system/tokens.dart';
import '../chat/chat_controller.dart';
import 'studio_screen.dart';
import 'studio_widgets.dart';

/// Sticker & GIF picker in a chat: recent, favourites, each pack, all stickers, GIFs.
/// Tap sends; long-press toggles favourite.
Future<void> showStickerPanel(BuildContext context, ChatController ctrl) => showGlassSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _StickerPanel(ctrl: ctrl),
    );

class _StickerPanel extends StatefulWidget {
  const _StickerPanel({required this.ctrl});

  final ChatController ctrl;

  @override
  State<_StickerPanel> createState() => _StickerPanelState();
}

class _StickerPanelState extends State<_StickerPanel> {
  String _tab = 'recent';
  bool _sending = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    StudioController.of(context).load();
  }

  Future<void> _send(StudioItem i) async {
    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _sending = true);
    final err = await widget.ctrl.sendStudioItem(i.id);
    if (!mounted) return;
    setState(() => _sending = false);
    if (err != null) {
      messenger.showSnackBar(SnackBar(content: Text(err)));
    } else {
      nav.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final studio = StudioController.of(context);
    final tt = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: studio,
      builder: (context, _) {
        final lib = studio.library;
        final tabs = <(String, String)>[
          ('recent', 'Recent'),
          ('fav', 'Favourites'),
          for (final p in lib?.packs ?? const <StickerPack>[]) ('pack:${p.id}', p.name),
          ('stickers', 'All stickers'),
          ('gifs', 'GIFs'),
        ];
        final List<StudioItem> items = lib == null
            ? []
            : switch (_tab) {
                'recent' => lib.recent,
                'fav' => lib.favourites,
                'stickers' => lib.ofKind('sticker').toList(),
                'gifs' => lib.ofKind('gif').toList(),
                _ => [for (final id in lib.packs.firstWhere((p) => 'pack:${p.id}' == _tab, orElse: () => StickerPack(id: '', name: '', itemIds: [])).itemIds) ?lib.item(id)],
              };
        return SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.55,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SizedBox(
                height: 44,
                child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: Space.l), children: [
                  for (final (id, label) in tabs)
                    Padding(
                      padding: const EdgeInsets.only(right: Space.s),
                      child: ChoiceChip(key: Key('panel.tab.$id'), label: Text(label), selected: _tab == id, onSelected: (_) => setState(() => _tab = id)),
                    ),
                  ActionChip(
                    key: const Key('panel.studio'),
                    avatar: const Icon(Icons.auto_awesome_rounded, size: 18),
                    label: const Text('Studio'),
                    onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const StudioScreen())),
                  ),
                ]),
              ),
              if (_sending || (studio.loading && lib == null)) const LinearProgressIndicator(),
              Expanded(
                child: items.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(Space.xl),
                          child: Text(
                            _tab == 'recent' ? 'Stickers you send show up here. Make your own in Pingo Studio.' : 'Nothing here yet.',
                            textAlign: TextAlign.center,
                            style: tt.bodyMedium,
                          ),
                        ),
                      )
                    : GridView.extent(
                        maxCrossAxisExtent: 96,
                        padding: const EdgeInsets.all(Space.l),
                        mainAxisSpacing: Space.s,
                        crossAxisSpacing: Space.s,
                        children: [
                          for (final i in items)
                            StudioItemTile(
                              item: i,
                              size: 88,
                              onTap: _sending ? null : () => _send(i),
                              onLongPress: () => studio.run(() => studio.api.updateStudioItem(i.id, favourite: !i.favourite)),
                            ),
                        ],
                      ),
              ),
            ]),
          ),
        );
      },
    );
  }
}
