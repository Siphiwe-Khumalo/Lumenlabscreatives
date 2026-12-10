import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/models.dart';
import '../../design_system/layout.dart';
import '../chat/chat_lock.dart';
import '../chat/chat_screen.dart';

/// Asks the home screen to switch tab (0 Chats, 1 Status, 2 Communities, 3 Profile).
final homeTabRequest = ValueNotifier<int?>(null);

/// Opens a conversation: in the right pane on wide screens, as a page on phones. Any floating
/// sheets (profile, new chat) are closed first.
Future<void> openChat(BuildContext context, Conversation c) async {
  final s = AppScope.of(context);
  final nav = Navigator.of(context);
  // Locked chat: fingerprint / face first.
  if (ChatLocks.ids.contains(c.id) && !await ChatLocks.verify('Open ${c.displayTitle(s.auth.accountId ?? '')}')) return;
  if (!context.mounted) return;
  if (isWide(context)) {
    s.selectedChat.value = c;
    nav.popUntil((r) => r.isFirst);
    return;
  }
  nav.popUntil((r) => r.isFirst);
  nav.push(MaterialPageRoute<void>(builder: (_) => ChatScreen(conversation: c)));
}
