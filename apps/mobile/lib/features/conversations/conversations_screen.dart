import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/models.dart';
import '../../core/realtime_client.dart';
import '../../design_system/glass.dart';
import '../../design_system/tokens.dart';
import '../../design_system/widgets.dart';
import '../../design_system/brand.dart';
import '../../design_system/layout.dart';
import '../home/navigation.dart';
import '../groups/conversation_avatar.dart';
import '../groups/new_group_screen.dart';
import '../profile/profile_screens.dart';

class ConversationsScreen extends StatefulWidget {
  const ConversationsScreen({super.key, this.embedded = false});

  /// Shown as the left pane of the wide layout (selection instead of navigation).
  final bool embedded;

  @override
  State<ConversationsScreen> createState() => _ConversationsScreenState();
}

class _ConversationsScreenState extends State<ConversationsScreen> {
  final _filter = TextEditingController();

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    void newChat() => openPage<void>(context, (_) => const NewChatScreen());
    final header = GlassSurface(
      border: Border(bottom: BorderSide(color: c.glassStroke)),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.s, Space.m),
          child: Column(children: [
            Row(children: [
              const PingoMark(size: 34),
              const SizedBox(width: Space.m),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Pingo', style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.3)),
                  ValueListenableBuilder<RealtimeStatus>(
                    valueListenable: s.realtime.status,
                    builder: (_, st, _) {
                      final (label, col) = switch (st) {
                        RealtimeStatus.connected => ('Connected', c.success),
                        RealtimeStatus.connecting => ('Connecting…', c.warning),
                        RealtimeStatus.offline => ('Offline — waiting for network', c.danger),
                      };
                      return Row(children: [
                        Container(width: 7, height: 7, decoration: BoxDecoration(color: col, shape: BoxShape.circle)),
                        const SizedBox(width: 6),
                        Text(label, style: tt.bodySmall),
                      ]);
                    },
                  ),
                ]),
              ),
              IconButton(
                key: const Key('home.newGroup'),
                tooltip: 'New group',
                icon: const Icon(Icons.group_add_outlined),
                onPressed: () => openPage<void>(context, (_) => const NewGroupScreen()),
              ),
              IconButton(key: const Key('home.newChat'), tooltip: 'New chat', icon: const Icon(Icons.edit_square), onPressed: newChat),
              ListenableBuilder(
                listenable: s.auth,
                builder: (context, _) => IconButton(
                  tooltip: 'My profile',
                  onPressed: () => openPage<void>(context, (_) => const MyProfileScreen()),
                  icon: Avatar(name: s.auth.profile?.displayName ?? '?', seed: s.auth.accountId ?? '', size: 30),
                ),
              ),
            ]),
            const SizedBox(height: Space.m),
            Padding(
              padding: const EdgeInsets.only(right: Space.s),
              child: TextField(
                key: const Key('home.filter'),
                controller: _filter,
                onChanged: (_) => setState(() {}),
                style: tt.bodyMedium,
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Search chats',
                  prefixIcon: const Icon(Icons.search, size: 20),
                  fillColor: c.surface.withValues(alpha: 0.7),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide(color: c.accent)),
                ),
              ),
            ),
          ]),
        ),
      ),
    );

    return Scaffold(
      body: Column(children: [
        header,
        Expanded(
          child: ListenableBuilder(
            listenable: Listenable.merge([s.conversations, s.selectedChat]),
            builder: (context, _) {
              final ctrl = s.conversations;
              if (ctrl.items.isEmpty && ctrl.loading) return const Center(child: CircularProgressIndicator());
              if (ctrl.items.isEmpty) {
                return EmptyState(
                  icon: Icons.forum_outlined,
                  title: ctrl.error != null ? 'Can’t load chats' : 'No conversations yet',
                  body: ctrl.error != null ? ctrl.error!.message : 'Find someone by their username to start chatting.',
                  action: FilledButton.icon(
                    onPressed: ctrl.error != null ? ctrl.load : newChat,
                    icon: Icon(ctrl.error != null ? Icons.refresh : Icons.search),
                    label: Text(ctrl.error != null ? 'Try again' : 'Find people'),
                  ),
                );
              }
              final me = s.auth.accountId ?? '';
              final q = _filter.text.trim().toLowerCase();
              final items = q.isEmpty
                  ? ctrl.items
                  : ctrl.items.where((cv) => cv.displayTitle(me).toLowerCase().contains(q) || cv.members.any((m) => m.username.toLowerCase().contains(q))).toList();
              if (items.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.all(Space.xxl),
                  child: Text('No chats match “${_filter.text.trim()}”.', textAlign: TextAlign.center, style: tt.bodyMedium?.copyWith(color: c.textSecondary)),
                );
              }
              final selected = widget.embedded ? s.selectedChat.value?.id : null;
              return RefreshIndicator(
                onRefresh: ctrl.load,
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(Space.s, Space.s, Space.s, Space.xxxl),
                  itemCount: items.length,
                  itemBuilder: (context, i) => _ConversationTile(conversation: items[i], me: me, selected: items[i].id == selected),
                ),
              );
            },
          ),
        ),
      ]),
    );
  }
}

class _ConversationTile extends StatelessWidget {
  const _ConversationTile({required this.conversation, required this.me, this.selected = false});

  final Conversation conversation;
  final String me;
  final bool selected;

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
      selected: selected,
      child: Material(
        color: selected ? c.accent.withValues(alpha: 0.14) : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => openChat(context, conversation),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.m),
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
      ),
    );
  }
}
