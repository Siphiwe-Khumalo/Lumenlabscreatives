import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/models.dart';
import '../../design_system/layout.dart';
import '../chat/chat_screen.dart';

/// Opens a conversation: in the right pane on wide screens, as a page on phones. Any floating
/// sheets (profile, new chat) are closed first.
void openChat(BuildContext context, Conversation c) {
  final s = AppScope.of(context);
  final nav = Navigator.of(context);
  if (isWide(context)) {
    s.selectedChat.value = c;
    nav.popUntil((r) => r.isFirst);
    return;
  }
  nav.popUntil((r) => r.isFirst);
  nav.push(MaterialPageRoute<void>(builder: (_) => ChatScreen(conversation: c)));
}
