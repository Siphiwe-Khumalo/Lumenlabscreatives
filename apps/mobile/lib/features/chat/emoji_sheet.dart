import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../../design_system/tokens.dart';
import '../studio/sticker_panel.dart';
import 'chat_controller.dart';

/// Emoji picker with categories, search and recents; tabs at the bottom switch to GIFs and stickers.
Future<void> showEmojiSheet(BuildContext context, ChatController ctrl, TextEditingController input) => showModalBottomSheet<void>(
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
            textEditingController: input,
            onEmojiSelected: (_, _) => ctrl.onComposerChanged(input.text),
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
                backgroundColor: c.surface,
                indicatorColor: c.accent,
                iconColor: c.textSecondary,
                iconColorSelected: c.accent,
                backspaceColor: c.accent,
                dividerColor: c.textPrimary.withValues(alpha: 0.08),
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
