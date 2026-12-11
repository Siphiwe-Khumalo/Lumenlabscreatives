import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/api_client.dart';
import '../../core/models.dart';
import '../../core/realtime_client.dart';
import '../../design_system/glass.dart';
import '../../design_system/tokens.dart';
import '../../design_system/widgets.dart';
import '../../design_system/layout.dart';
import '../home/navigation.dart';
import '../status/status_widgets.dart';
import '../groups/conversation_avatar.dart';
import '../groups/new_group_screen.dart';
import '../ai/pip_screen.dart';
import '../calls/recent_calls.dart';
import '../updates/feature_gate.dart';
import '../official/official.dart';
import '../chat/chat_lock.dart';
import '../profile/profile_screens.dart';
import '../profile/safety.dart';

class ConversationsScreen extends StatefulWidget {
  const ConversationsScreen({super.key, this.embedded = false});

  /// Shown as the left pane of the wide layout (selection instead of navigation).
  final bool embedded;

  @override
  State<ConversationsScreen> createState() => _ConversationsScreenState();
}

enum _Filter { all, unread, groups, calls, requests }

class _ConversationsScreenState extends State<ConversationsScreen> {
  final _filter = TextEditingController();
  _Filter _mode = _Filter.all;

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
    final dark = Theme.of(context).brightness == Brightness.dark;
    void newChat() => openPage<void>(context, (_) => const NewChatScreen());
    final firstName = (s.auth.profile?.displayName ?? '').trim().split(RegExp(r'\s+')).first;

    final hero = SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.only(top: Space.m),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.m, 0),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  ListenableBuilder(
                    listenable: s.auth,
                    builder: (_, _) => Text(firstName.isEmpty ? 'Welcome back' : 'Hey, $firstName',
                        style: tt.bodyMedium?.copyWith(color: c.textSecondary, fontWeight: FontWeight.w500)),
                  ),
                  const SizedBox(height: 2),
                  Text('Chats', style: TextStyle(color: c.textPrimary, fontSize: 32, fontWeight: FontWeight.w800, letterSpacing: -1)),
                ]),
              ),
              _HeroButton(key: const Key('home.newGroup'), tooltip: 'New group', icon: Icons.group_add_outlined, onTap: () => openPage<void>(context, (_) => const NewGroupScreen())),
            ]),
          ),
          const SizedBox(height: Space.l),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.l),
            child: GlassMaterial(
              tier: GlassTier.control,
              borderRadius: BorderRadius.circular(26),
              child: SizedBox(
                height: 50,
                child: TextField(
                  key: const Key('home.filter'),
                  controller: _filter,
                  onChanged: (_) => setState(() {}),
                  style: tt.bodyMedium,
                  decoration: InputDecoration(
                    hintText: 'Search chats',
                    prefixIcon: Icon(Icons.search_rounded, color: c.textSecondary),
                    filled: false,
                    contentPadding: const EdgeInsets.symmetric(vertical: 14),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: Space.l),
          ValueListenableBuilder<RealtimeStatus>(
            valueListenable: s.realtime.status,
            builder: (_, st, _) {
              if (st == RealtimeStatus.connected) return const SizedBox.shrink();
              final (label, col) = st == RealtimeStatus.connecting ? ('Connecting…', c.warning) : ('Offline. Waiting for network', c.danger);
              return Padding(
                padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.s),
                child: Row(children: [
                  Container(width: 7, height: 7, decoration: BoxDecoration(color: col, shape: BoxShape.circle)),
                  const SizedBox(width: 6),
                  Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: tt.bodySmall)),
                ]),
              );
            },
          ),
          const SizedBox(height: Space.s),
        ]),
      ),
    );

    final sheet = GlassCard(
      blur: 28,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
      child: ListenableBuilder(
        listenable: Listenable.merge([s.conversations, s.selectedChat, s.status, s.presence, s.config, s.official]),
        builder: (context, _) {
          final ctrl = s.conversations;
          final me = s.auth.accountId ?? '';
          final requests = ctrl.items.where((cv) => cv.isRequest).length;
          final unseenAuthors = {for (final g in s.status.others) if (!g.allViewed && !g.muted) g.author.id};
          final q = _filter.text.trim().toLowerCase();
          final items = ctrl.items.where((cv) {
            if (q.isNotEmpty && !(cv.displayTitle(me).toLowerCase().contains(q) || cv.members.any((m) => m.username.toLowerCase().contains(q)))) return false;
            return switch (_mode) {
              _Filter.all => true,
              _Filter.unread => cv.unreadCount > 0 || cv.markedUnread,
              _Filter.groups => cv.isGroup,
              _Filter.requests => cv.isRequest,
              _Filter.calls => false,
            };
          }).toList();
          final selected = widget.embedded ? s.selectedChat.value?.id : null;
          final showPip = _mode == _Filter.all && q.isEmpty && s.config.on('pingo_ai');
          final showStories = _mode == _Filter.all && q.isEmpty;
          Widget chip(_Filter f, String label, [int? count]) {
            final on = _mode == f;
            return Padding(
              padding: const EdgeInsets.only(right: Space.s),
              child: Semantics(
                button: true,
                selected: on,
                label: count == null ? label : '$label, $count',
                excludeSemantics: true,
                child: on
                    ? FloatingGlass(
                        borderRadius: BorderRadius.circular(20),
                        fill: c.accent,
                        onTap: () => setState(() => _mode = f),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          child: Text(count == null || count == 0 ? label : '$label  $count', style: TextStyle(color: c.onAccent, fontWeight: FontWeight.w700, fontSize: 13)),
                        ),
                      )
                    : FloatingGlass(
                        borderRadius: BorderRadius.circular(20),
                        shadow: false,
                        onTap: () => setState(() => _mode = f),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          child: Text(count == null || count == 0 ? label : '$label  $count', style: TextStyle(color: c.textPrimary, fontWeight: FontWeight.w600, fontSize: 13)),
                        ),
                      ),
              ),
            );
          }

          Widget body;
          if (_mode == _Filter.calls) {
            body = const RecentCalls();
          } else if (ctrl.items.isEmpty && ctrl.loading) {
            body = const Center(child: CircularProgressIndicator());
          } else if (ctrl.items.isEmpty) {
            // New account: still show stories, the official Pingo chat (welcome) and Pip.
            body = ListView(padding: const EdgeInsets.fromLTRB(Space.s, 0, Space.s, 220), children: [
              if (_mode == _Filter.all) ...[
                const StoryCards(),
                const OfficialTile(),
                if (showPip) const _PipTile(),
              ],
              EmptyState(
                icon: Icons.forum_rounded,
                title: ctrl.error != null ? 'Can’t load chats' : 'No conversations yet',
                body: ctrl.error != null ? ctrl.error!.message : 'Find someone by their username to start chatting.',
                action: FilledButton.icon(
                  onPressed: ctrl.error != null ? ctrl.load : newChat,
                  icon: Icon(ctrl.error != null ? Icons.refresh : Icons.search),
                  label: Text(ctrl.error != null ? 'Try again' : 'Find people'),
                ),
              ),
            ]);
          } else if (items.isEmpty) {
            body = Padding(
              padding: const EdgeInsets.all(Space.xxl),
              child: Text(q.isNotEmpty ? 'No chats match “${_filter.text.trim()}”.' : 'Nothing here right now.',
                  textAlign: TextAlign.center, style: tt.bodyMedium?.copyWith(color: c.textSecondary)),
            );
          } else {
            body = RefreshIndicator(
              onRefresh: () async => await Future.wait([ctrl.load(), s.status.load()]),
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(Space.s, 0, Space.s, 220),
                itemCount: items.length + (showPip ? 1 : 0) + (showStories ? 2 : 0),
                itemBuilder: (context, i) {
                  if (showStories) {
                    if (i == 0) return const StoryCards();
                    i--;
                  }
                  if (showStories) {
                    if (i == 0) return const OfficialTile();
                    i--;
                  }
                  if (showPip) {
                    if (i == 0) return const _PipTile();
                    i--;
                  }
                  final cv = items[i];
                  final peer = cv.isGroup ? null : cv.peer(me);
                  return _ConversationTile(
                    conversation: cv,
                    me: me,
                    selected: cv.id == selected,
                    storyRing: peer != null && unseenAuthors.contains(peer.accountId),
                  );
                },
              ),
            );
          }
          return Column(children: [
            // Etched into the glass: a groove with a highlight on its lower lip.
            Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(top: 10, bottom: 6),
              decoration: BoxDecoration(
                color: c.textSecondary.withValues(alpha: dark ? 0.35 : 0.22),
                borderRadius: BorderRadius.circular(2),
                boxShadow: [BoxShadow(color: Colors.white.withValues(alpha: dark ? 0.10 : 0.9), offset: const Offset(0, 1))],
              ),
            ),
            SizedBox(
              height: 52,
              child: SingleChildScrollView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: 8), child: Row(children: [
                chip(_Filter.all, 'All'),
                chip(_Filter.unread, 'Unread', ctrl.items.where((cv) => cv.unreadCount > 0 || cv.markedUnread).length),
                chip(_Filter.groups, 'Groups'),
                FeatureGate('calls', child: chip(_Filter.calls, 'Calls')),
                chip(_Filter.requests, 'Requests', requests),
              ])),
            ),
            Expanded(child: body),
          ]);
        },
      ),
    );

    return Scaffold(
      body: Stack(children: [
        Column(children: [
          hero,
          Expanded(child: sheet),
        ]),
        // Quick actions, floating above the nav: ask Pip, start a chat.
        Positioned(
          right: Space.l,
          bottom: (widget.embedded ? 96 : 100) + MediaQuery.paddingOf(context).bottom,
          child: ListenableBuilder(
            listenable: s.config,
            builder: (context, _) => Column(mainAxisSize: MainAxisSize.min, children: [
              if (s.config.on('pingo_ai')) ...[
                _QuickAction(
                  key: const Key('home.pip'),
                  label: 'Ask Pip',
                  size: 48,
                  radius: 16,
                  onTap: () => openPage<void>(context, (_) => const PipScreen()),
                  child: ShaderMask(
                    shaderCallback: (r) => LinearGradient(colors: [c.accent, const Color(0xFF8B6CFF)]).createShader(r),
                    child: const Icon(Icons.auto_awesome_rounded, color: Colors.white, size: 22),
                  ),
                ),
                const SizedBox(height: Space.m),
              ],
              _QuickAction(
                key: const Key('home.newChat'),
                label: 'New chat',
                size: 60,
                radius: 20,
                lit: true,
                onTap: newChat,
                child: Icon(Icons.add_comment_rounded, color: c.onAccent, size: 26),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// Pinned at the top of Chats: opens Pip, the AI assistant.
class _PipTile extends StatelessWidget {
  const _PipTile();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(type: MaterialType.transparency, child: ListTile(
      key: const Key('home.pipTile'),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      leading: CircleAvatar(radius: 24, backgroundColor: c.accent.withValues(alpha: 0.15), child: Icon(Icons.auto_awesome_rounded, color: c.accent)),
      title: const Text('Pip', style: TextStyle(fontWeight: FontWeight.w700)),
      subtitle: const Text('Your AI assistant — ask anything', maxLines: 1, overflow: TextOverflow.ellipsis),
      onTap: () => openPage<void>(context, (_) => const PipScreen()),
    ));
  }
}

class _HeroButton extends StatelessWidget {
  const _HeroButton({super.key, required this.tooltip, required this.icon, required this.onTap});

  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        excludeSemantics: true,
        child: FloatingGlass(
          borderRadius: BorderRadius.circular(23),
          onTap: onTap,
          child: SizedBox(width: 46, height: 46, child: Icon(icon, color: c.textPrimary, size: 21)),
        ),
      ),
    );
  }
}

class _ConversationTile extends StatefulWidget {
  const _ConversationTile({required this.conversation, required this.me, this.selected = false, this.storyRing = false});

  final Conversation conversation;
  final String me;
  final bool selected, storyRing;

  @override
  State<_ConversationTile> createState() => _ConversationTileState();
}

class _ConversationTileState extends State<_ConversationTile> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final conversation = widget.conversation;
    final me = widget.me;
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final name = conversation.displayTitle(me);
    final last = conversation.lastMessage;
    final mine = last != null && last.senderId == me;
    final String preview;
    if (ChatLocks.ids.contains(conversation.id)) {
      preview = '🔒 Locked chat';
    } else if (last == null) {
      preview = conversation.isGroup ? 'Say hello to the group 👋' : 'No messages yet';
    } else if (last.isSystem) {
      preview = describeSystem(last.content.system ?? const {}, (id) => conversation.shortName(id, me));
    } else {
      final who = mine ? '' : (conversation.isGroup ? '${conversation.shortName(last.senderId, me)}: ' : '');
      preview = '$who${last.content.preview}';
    }
    final unread = conversation.unreadCount;
    final requestLabel = conversation.isGroup ? 'Invite' : 'Request';
    // Delivery state of my last message in a 1:1 chat (read → violet double tick).
    IconData? tick;
    Color? tickColor;
    if (mine && last.seq > 0 && !conversation.isGroup) {
      final peer = conversation.peer(me);
      if (peer != null && peer.readSeq >= last.seq) {
        (tick, tickColor) = (Icons.done_all_rounded, c.accent);
      } else if (peer != null && peer.deliveredSeq >= last.seq) {
        (tick, tickColor) = (Icons.done_all_rounded, c.textSecondary);
      } else {
        (tick, tickColor) = (Icons.check_rounded, c.textSecondary);
      }
    }
    final peerId = conversation.isGroup ? null : conversation.peer(me)?.accountId;
    final online = AppScope.of(context).presence.isOnline(peerId);
    final avatar = ConversationAvatar(conversation: conversation, me: me, size: 52);
    return Semantics(
      button: true,
      selected: widget.selected,
      label: '$name. ${conversation.isPinned ? 'Pinned. ' : ''}${conversation.isMuted ? 'Muted. ' : ''}${conversation.markedUnread ? 'Marked unread. ' : ''}${online ? 'Online. ' : ''}${conversation.isRequest ? (conversation.isGroup ? 'Group invitation. ' : 'Message request. ') : ''}${unread > 0 ? '$unread unread. ' : ''}$preview',
      excludeSemantics: true,
      child: GestureDetector(
        onTapDown: (_) => setState(() => _down = true),
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) => setState(() => _down = false),
        onTap: () => openChat(context, conversation),
        onLongPress: () {
          HapticFeedback.mediumImpact();
          setState(() => _down = false);
          showChatActions(context, conversation, me);
        },
        child: AnimatedScale(
          scale: _down ? 0.98 : 1,
          duration: Motion.fast,
          child: AnimatedContainer(
            duration: Motion.base,
            margin: const EdgeInsets.symmetric(vertical: 2),
            padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: 10),
            decoration: BoxDecoration(
              color: widget.selected
                  ? c.accent.withValues(alpha: dark ? 0.18 : 0.10)
                  : (_down ? c.accent.withValues(alpha: 0.06) : Colors.transparent),
              borderRadius: BorderRadius.circular(Radii.card),
            ),
            child: Row(children: [
              Stack(clipBehavior: Clip.none, children: [
              widget.storyRing
                  ? Container(
                      padding: const EdgeInsets.all(2.5),
                      decoration: BoxDecoration(shape: BoxShape.circle, color: c.accent),
                      child: Container(
                          padding: const EdgeInsets.all(2),
                          decoration: BoxDecoration(shape: BoxShape.circle, color: c.surface),
                          child: ConversationAvatar(conversation: conversation, me: me, size: 44)),
                    )
                  : avatar,
                if (online)
                  Positioned(
                    right: 1,
                    bottom: 1,
                    child: Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: Brand.online,
                        shape: BoxShape.circle,
                        border: Border.all(color: c.surface, width: 2.5),
                      ),
                    ),
                  ),
              ]),
              const SizedBox(width: Space.m),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(
                      child: Text(name,
                          style: tt.titleMedium?.copyWith(fontWeight: unread > 0 ? FontWeight.w800 : FontWeight.w700, fontSize: 16),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                    ),
                    if (last != null)
                      Text(formatShortTime(last.createdAt),
                          style: tt.bodySmall?.copyWith(color: unread > 0 ? c.accent : c.textSecondary, fontWeight: unread > 0 ? FontWeight.w700 : null)),
                  ]),
                  const SizedBox(height: 3),
                  Row(children: [
                    if (conversation.isRequest)
                      Container(
                        margin: const EdgeInsets.only(right: Space.s),
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(color: c.warning.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(10)),
                        child: Text(requestLabel, style: tt.labelMedium?.copyWith(color: c.warning, fontWeight: FontWeight.w700)),
                      ),
                    if (tick != null) ...[Icon(tick, size: 16, color: tickColor), const SizedBox(width: 4)],
                    Expanded(
                      child: Text(preview,
                          style: tt.bodyMedium?.copyWith(
                              color: unread > 0 ? c.textPrimary : c.textSecondary, fontWeight: unread > 0 ? FontWeight.w600 : null, fontSize: 14),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                    ),
                    if (conversation.isMuted) Padding(padding: const EdgeInsets.only(left: 6), child: Icon(Icons.notifications_off_rounded, size: 17, color: c.textSecondary)),
                    if (conversation.isPinned) Padding(padding: const EdgeInsets.only(left: 6), child: Icon(Icons.push_pin_rounded, size: 16, color: c.textSecondary)),
                    if (unread == 0 && conversation.markedUnread)
                      Container(margin: const EdgeInsets.only(left: Space.s), width: 14, height: 14, decoration: BoxDecoration(color: c.accent, shape: BoxShape.circle)),
                    if (unread > 0)
                      Container(
                        margin: const EdgeInsets.only(left: Space.s),
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        constraints: const BoxConstraints(minWidth: 22),
                        decoration: BoxDecoration(color: conversation.isMuted ? c.textSecondary.withValues(alpha: 0.55) : c.accent, borderRadius: BorderRadius.circular(11)),
                        child: Text(unread > 99 ? '99+' : '$unread',
                            textAlign: TextAlign.center, style: TextStyle(color: c.onAccent, fontSize: 11, fontWeight: FontWeight.w800)),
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


/// A floating quick action above the nav: lit teal glass (primary) or frosted glass.
class _QuickAction extends StatelessWidget {
  const _QuickAction({super.key, required this.label, required this.child, required this.onTap, this.size = 56, this.radius = 18, this.lit = false});

  final String label;
  final Widget child;
  final VoidCallback onTap;
  final double size, radius;
  final bool lit;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: FloatingGlass(
          borderRadius: BorderRadius.circular(radius),
          fill: lit ? c.accent : null,
          blur: lit ? 0 : 12, // the list scrolls behind it
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: SizedBox(width: size, height: size, child: Center(child: child)),
        ),
      ),
    );
  }
}

/// Long-press menu for a chat: my own settings, in a glass sheet.
Future<void> showChatActions(BuildContext context, Conversation cv, String me) async {
  final s = AppScope.of(context);
  final ctrl = s.conversations;
  final messenger = ScaffoldMessenger.of(context);
  final name = cv.displayTitle(me);
  final peer = cv.isGroup ? null : cv.peer(me);
  final unread = cv.unreadCount > 0 || cv.markedUnread;
  final locked = ChatLocks.ids.contains(cv.id);
  final blocked = peer != null && Blocks.ids.contains(peer.accountId);

  Future<void> run(Future<void> Function() action, [String? done]) async {
    try {
      await action();
      if (done != null) messenger.showSnackBar(SnackBar(content: Text(done), duration: const Duration(seconds: 2)));
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  final choice = await showGlassSheet<String>(
    context: context,
    builder: (ctx) {
      final c = ctx.colors;
      final tt = Theme.of(ctx).textTheme;
      Widget item(String id, IconData icon, String label, {Color? color, String? sub}) => ListTile(
            key: Key('chatActions.$id'),
            leading: Icon(icon, color: color ?? c.textPrimary),
            title: Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w600)),
            subtitle: sub == null ? null : Text(sub),
            onTap: () => Navigator.pop(ctx, id),
          );
      return SafeArea(
        top: false,
        child: Material(
          type: MaterialType.transparency,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.l, Space.xs, Space.l, Space.s),
              child: Row(children: [
                ConversationAvatar(conversation: cv, me: me, size: 44),
                const SizedBox(width: Space.m),
                Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w800))),
              ]),
            ),
            item('pin', cv.isPinned ? Icons.push_pin_outlined : Icons.push_pin_rounded, cv.isPinned ? 'Unpin chat' : 'Pin chat'),
            item('mute', cv.isMuted ? Icons.notifications_active_outlined : Icons.notifications_off_outlined, cv.isMuted ? 'Unmute notifications' : 'Mute notifications',
                sub: cv.isMuted ? (cv.mutedUntil!.year > 9000 ? 'Muted until you turn it back on' : 'Muted until ${formatShortTime(cv.mutedUntil!)}') : null),
            item('read', unread ? Icons.mark_chat_read_outlined : Icons.mark_chat_unread_outlined, unread ? 'Mark as read' : 'Mark as unread'),
            if (ChatLocks.supported) item('lock', locked ? Icons.lock_open_rounded : Icons.lock_outline_rounded, locked ? 'Unlock chat' : 'Lock chat'),
            if (peer != null) item('block', Icons.block_rounded, blocked ? 'Unblock ${peer.displayName}' : 'Block ${peer.displayName}', color: c.danger),
            item('delete', Icons.delete_outline_rounded, 'Delete chat', color: c.danger),
            const SizedBox(height: Space.s),
          ]),
        ),
      );
    },
  );
  if (choice == null || !context.mounted) return;
  switch (choice) {
    case 'pin':
      await run(() => ctrl.setPinned(cv, !cv.isPinned), cv.isPinned ? 'Chat unpinned' : 'Chat pinned');
    case 'mute':
      if (cv.isMuted) {
        await run(() => ctrl.setMute(cv, 'off'), 'Notifications on');
        return;
      }
      final how = await showGlassSheet<String>(
        context: context,
        builder: (ctx) => SafeArea(
          top: false,
          child: Material(
            type: MaterialType.transparency,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.l, Space.xs, Space.l, Space.xs),
                child: Text('Mute notifications for…', style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.l),
                child: Text('You’ll still get the messages. Your phone just won’t buzz.', style: Theme.of(ctx).textTheme.bodySmall),
              ),
              for (final (id, label) in [('8h', '8 hours'), ('1w', '1 week'), ('always', 'Always')])
                ListTile(key: Key('mute.$id'), title: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)), onTap: () => Navigator.pop(ctx, id)),
              const SizedBox(height: Space.s),
            ]),
          ),
        ),
      );
      if (how != null) await run(() => ctrl.setMute(cv, how), 'Notifications muted');
    case 'read':
      await run(() => unread ? ctrl.markRead(cv) : ctrl.markUnread(cv));
    case 'lock':
      if (await ChatLocks.toggle(cv.id)) ctrl.notifyBlocksChanged();
    case 'block':
      await toggleBlock(context, peer!.accountId, peer.displayName);
    case 'delete':
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Delete this chat?'),
          content: Text(cv.isGroup
              ? 'This clears the messages on your devices. You stay in the group, and it comes back when someone sends a new message.'
              : 'This clears the messages on your devices. $name keeps their copy. The chat comes back if a new message arrives.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(
              key: const Key('chatActions.confirmDelete'),
              style: FilledButton.styleFrom(backgroundColor: ctx.colors.danger),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Delete'),
            ),
          ],
        ),
      );
      if (ok == true) await run(() => ctrl.deleteChat(cv), 'Chat deleted');
  }
}
