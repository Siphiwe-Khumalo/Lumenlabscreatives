import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/models.dart';
import '../../core/realtime_client.dart';
import '../../design_system/glass.dart';
import '../../design_system/tokens.dart';
import '../../design_system/widgets.dart';
import '../chat/chat_screen.dart';
import '../groups/conversation_avatar.dart';
import '../groups/new_group_screen.dart';
import '../profile/profile_screens.dart';

class ConversationsScreen extends StatelessWidget {
  const ConversationsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: GlassAppBar(
        title: const Text('Chats'),
        subtitle: ValueListenableBuilder<RealtimeStatus>(
          valueListenable: s.realtime.status,
          builder: (_, st, _) => Text(switch (st) {
            RealtimeStatus.connected => 'Connected',
            RealtimeStatus.connecting => 'Connecting…',
            RealtimeStatus.offline => 'Offline — waiting for network',
          }),
        ),
        leading: Padding(
          padding: const EdgeInsets.only(left: Space.s),
          child: ListenableBuilder(
            listenable: s.auth,
            builder: (context, _) => IconButton(
              tooltip: 'My profile',
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const MyProfileScreen())),
              icon: Avatar(name: s.auth.profile?.displayName ?? '?', seed: s.auth.accountId ?? '', size: 32),
            ),
          ),
        ),
        actions: [
          IconButton(
            key: const Key('home.newGroup'),
            tooltip: 'New group',
            icon: const Icon(Icons.group_add_outlined),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const NewGroupScreen())),
          ),
          IconButton(
            key: const Key('home.newChat'),
            tooltip: 'New chat',
            icon: const Icon(Icons.edit_square),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const NewChatScreen())),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: s.conversations,
        builder: (context, _) {
          final ctrl = s.conversations;
          if (ctrl.items.isEmpty && ctrl.loading) return const Center(child: CircularProgressIndicator());
          if (ctrl.items.isEmpty) {
            return EmptyState(
              icon: Icons.forum_outlined,
              title: ctrl.error != null ? 'Can’t load chats' : 'No conversations yet',
              body: ctrl.error != null ? ctrl.error!.message : 'Find someone by their username to start chatting.',
              action: FilledButton.icon(
                onPressed: ctrl.error != null
                    ? ctrl.load
                    : () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const NewChatScreen())),
                icon: Icon(ctrl.error != null ? Icons.refresh : Icons.search),
                label: Text(ctrl.error != null ? 'Try again' : 'Find people'),
              ),
            );
          }
          final top = MediaQuery.paddingOf(context).top + 60;
          return RefreshIndicator(
            edgeOffset: top,
            onRefresh: ctrl.load,
            child: ListView.builder(
              padding: EdgeInsets.only(top: top + Space.xs, bottom: Space.xxxl),
              itemCount: ctrl.items.length,
              itemBuilder: (context, i) => _ConversationTile(conversation: ctrl.items[i], me: s.auth.accountId ?? ''),
            ),
          );
        },
      ),
    );
  }
}

class _ConversationTile extends StatelessWidget {
  const _ConversationTile({required this.conversation, required this.me});

  final Conversation conversation;
  final String me;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    final name = conversation.displayTitle(me);
    final last = conversation.lastMessage;
    final mine = last != null && last.senderId == me;
    final String preview;
    if (last == null) {
      preview = 'No messages yet';
    } else if (last.isSystem) {
      preview = describeSystem(last.content.system ?? const {}, (id) => conversation.shortName(id, me));
    } else {
      final who = mine ? 'You: ' : (conversation.isGroup ? '${conversation.shortName(last.senderId, me)}: ' : '');
      preview = '$who${last.content.preview}';
    }
    final unread = conversation.unreadCount;
    final requestLabel = conversation.isGroup ? 'Invitation' : 'Request';
    return Semantics(
      button: true,
      label: '$name. ${conversation.isRequest ? (conversation.isGroup ? 'Group invitation. ' : 'Message request. ') : ''}${unread > 0 ? '$unread unread. ' : ''}$preview',
      excludeSemantics: true,
      child: InkWell(
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ChatScreen(conversation: conversation))),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.m),
          child: Row(children: [
            ConversationAvatar(conversation: conversation, me: me),
            const SizedBox(width: Space.m),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(name, style: tt.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis)),
                  if (last != null) Text(formatShortTime(last.createdAt), style: tt.bodySmall),
                ]),
                const SizedBox(height: 2),
                Row(children: [
                  if (conversation.isRequest)
                    Container(
                      margin: const EdgeInsets.only(right: Space.s),
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(color: c.accent.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(Radii.chip)),
                      child: Text(requestLabel, style: tt.labelLarge?.copyWith(color: c.accent)),
                    ),
                  Expanded(
                    child: Text(preview,
                        style: tt.bodyMedium?.copyWith(color: unread > 0 ? c.textPrimary : c.textSecondary), maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                  if (unread > 0)
                    Container(
                      margin: const EdgeInsets.only(left: Space.s),
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      constraints: const BoxConstraints(minWidth: 22),
                      decoration: BoxDecoration(color: c.accent, borderRadius: BorderRadius.circular(11)),
                      child: Text(unread > 99 ? '99+' : '$unread',
                          textAlign: TextAlign.center, style: tt.labelMedium?.copyWith(color: c.onAccent, fontWeight: FontWeight.w700)),
                    ),
                ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
