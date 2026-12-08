import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
// The picker hands us its own (legacy Material) TabController type.
// ignore: deprecated_member_use, depend_on_referenced_packages
import 'package:flutter/material.dart' as legacy show TabController;
import 'package:material_ui/material_ui.dart';

import '../../design_system/glass.dart';
import '../../design_system/tokens.dart';
import '../studio/sticker_panel.dart';
import 'chat_controller.dart';

/// Emoji picker with categories, search and recents; tabs at the bottom switch to GIFs and stickers.
Future<void> showEmojiSheet(BuildContext context, ChatController ctrl, TextEditingController input) => showGlassSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => _EmojiSheet(ctrl: ctrl, input: input, outer: context),
    );

class _EmojiSheet extends StatelessWidget {
  const _EmojiSheet({required this.ctrl, required this.input, required this.outer});

  final ChatController ctrl;
  final TextEditingController input;
  final BuildContext outer;

  /// Inserts at the cursor (or at the end if the message box isn't focused).
  void _insert(String emoji) {
    final v = input.value;
    final sel = v.selection.isValid ? v.selection : TextSelection.collapsed(offset: v.text.length);
    final text = v.text.replaceRange(sel.start, sel.end, emoji);
    input.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: sel.start + emoji.length));
    ctrl.onComposerChanged(text);
  }

  void _backspace() {
    final v = input.value;
    if (v.text.isEmpty) return;
    final end = v.selection.isValid ? v.selection.end : v.text.length;
    if (end == 0) return;
    final before = v.text.substring(0, end).characters.skipLast(1).toString();
    final text = before + v.text.substring(end);
    input.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: before.length));
    ctrl.onComposerChanged(text);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final h = (MediaQuery.sizeOf(context).height * 0.45).clamp(280.0, 420.0);
    return SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
          height: h,
          child: EmojiPicker(
            key: const Key('emoji.picker'),
            onEmojiSelected: (_, e) => _insert(e.emoji),
            onBackspacePressed: _backspace,
            config: Config(
              height: h,
              checkPlatformCompatibility: true,
              emojiViewConfig: EmojiViewConfig(
                columns: 8,
                emojiSizeMax: 30,
                backgroundColor: c.surface,
                recentsLimit: 32,
                noRecents: Text('Emojis you use show up here', style: TextStyle(color: c.textSecondary)),
              ),
              categoryViewConfig: CategoryViewConfig(
                initCategory: Category.SMILEYS,
                recentTabBehavior: RecentTabBehavior.RECENT,
                backgroundColor: c.surface,
                indicatorColor: c.accent,
                iconColor: c.textSecondary,
                iconColorSelected: c.accent,
                backspaceColor: c.accent,
                dividerColor: c.textPrimary.withValues(alpha: 0.08),
                // Pingo's own icon set (the package's default icons don't render in this app).
                customCategoryView: (config, state, tabs, pages) => _CategoryBar(state: state, tabs: tabs, pages: pages),
                categoryIcons: const CategoryIcons(
                  recentIcon: Icons.access_time_rounded,
                  smileyIcon: Icons.emoji_emotions_outlined,
                  animalIcon: Icons.pets_outlined,
                  foodIcon: Icons.local_cafe_outlined,
                  activityIcon: Icons.sports_basketball_outlined,
                  travelIcon: Icons.directions_car_outlined,
                  objectIcon: Icons.lightbulb_outline_rounded,
                  symbolIcon: Icons.emoji_symbols_outlined,
                  flagIcon: Icons.flag_outlined,
                ),
              ),
              bottomActionBarConfig: BottomActionBarConfig(
                backgroundColor: c.surface,
                buttonColor: c.surface,
                buttonIconColor: c.textSecondary,
              ),
              searchViewConfig: SearchViewConfig(
                backgroundColor: c.surface,
                buttonIconColor: c.textSecondary,
                hintText: 'Search emoji',
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, Space.s),
          child: SegmentedButton<int>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 0, icon: Icon(Icons.emoji_emotions_outlined), label: Text('Emoji')),
              ButtonSegment(value: 1, icon: Icon(Icons.gif_box_outlined), label: Text('GIFs & stickers')),
            ],
            selected: const {0},
            onSelectionChanged: (v) {
              if (v.first == 1) {
                Navigator.pop(context);
                showStickerPanel(outer, ctrl);
              }
            },
          ),
        ),
      ]),
    );
  }
}

const _icons = {
  Category.RECENT: Icons.access_time_rounded,
  Category.SMILEYS: Icons.emoji_emotions_outlined,
  Category.ANIMALS: Icons.pets_outlined,
  Category.FOODS: Icons.local_cafe_outlined,
  Category.ACTIVITIES: Icons.sports_basketball_outlined,
  Category.TRAVEL: Icons.directions_car_outlined,
  Category.OBJECTS: Icons.lightbulb_outline_rounded,
  Category.SYMBOLS: Icons.emoji_symbols_outlined,
  Category.FLAGS: Icons.flag_outlined,
};

const _names = {
  Category.RECENT: 'Recent',
  Category.SMILEYS: 'Smileys and people',
  Category.ANIMALS: 'Animals and nature',
  Category.FOODS: 'Food and drink',
  Category.ACTIVITIES: 'Activities',
  Category.TRAVEL: 'Travel and places',
  Category.OBJECTS: 'Objects',
  Category.SYMBOLS: 'Symbols',
  Category.FLAGS: 'Flags',
};

/// Category tabs (WhatsApp-style row of icons with an underline on the selected one).
class _CategoryBar extends StatefulWidget {
  const _CategoryBar({required this.state, required this.tabs, required this.pages});

  final EmojiViewState state;
  final legacy.TabController tabs;
  final PageController pages;

  @override
  State<_CategoryBar> createState() => _CategoryBarState();
}

class _CategoryBarState extends State<_CategoryBar> {
  @override
  void initState() {
    super.initState();
    widget.tabs.addListener(_changed);
  }

  @override
  void dispose() {
    widget.tabs.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final cats = widget.state.categoryEmoji;
    return SizedBox(
      height: 46,
      child: Row(children: [
        for (var i = 0; i < cats.length; i++)
          Expanded(
            child: Semantics(
              button: true,
              selected: widget.tabs.index == i,
              label: _names[cats[i].category] ?? cats[i].category.name,
              excludeSemantics: true,
              child: InkWell(
                onTap: () {
                  widget.tabs.animateTo(i);
                  widget.pages.jumpToPage(i);
                },
                child: Container(
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: widget.tabs.index == i ? c.accent : Colors.transparent, width: 2.5)),
                  ),
                  child: Icon(_icons[cats[i].category] ?? Icons.circle_outlined, size: 22, color: widget.tabs.index == i ? c.accent : c.textSecondary),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}
