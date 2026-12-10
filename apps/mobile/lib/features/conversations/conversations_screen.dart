import 'package:material_ui/material_ui.dart';

import '../../app.dart';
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
              const SizedBox(width: Space.s),
              _HeroButton(key: const Key('home.newChat'), tooltip: 'New chat', icon: Icons.edit_outlined, onTap: newChat, filled: true),
            ]),
          ),
          const SizedBox(height: Space.l),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.l),
            child: GlassSurface(
              borderRadius: BorderRadius.circular(26),
              border: Border.all(color: c.glassStroke),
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
              _Filter.unread => cv.unreadCount > 0,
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
                    ? GestureDetector(
                        onTap: () => setState(() => _mode = f),
                        child: AnimatedContainer(
                          duration: Motion.base,
                          curve: Motion.curve,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(color: c.accent, borderRadius: BorderRadius.circular(20)),
                          child: Text(count == null || count == 0 ? label : '$label  $count', style: TextStyle(color: c.onAccent, fontWeight: FontWeight.w600, fontSize: 13)),
                        ),
                      )
                    : FloatingGlass(
                        borderRadius: BorderRadius.circular(20),
                        fill: c.textPrimary.withValues(alpha: dark ? 0.08 : 0.05),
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
            body = ListView(padding: const EdgeInsets.fromLTRB(Space.s, 0, Space.s, 120), children: [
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
                padding: const EdgeInsets.fromLTRB(Space.s, 0, Space.s, 120),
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
            Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(top: 10, bottom: 6),
              decoration: BoxDecoration(color: c.textSecondary.withValues(alpha: 0.25), borderRadius: BorderRadius.circular(2)),
            ),
            SizedBox(
              height: 52,
              child: SingleChildScrollView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: 8), child: Row(children: [
                chip(_Filter.all, 'All'),
                chip(_Filter.unread, 'Unread', ctrl.items.where((cv) => cv.unreadCount > 0).length),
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
      body: Container(
        color: Colors.transparent,
        child: Column(children: [
          hero,
          Expanded(child: sheet),
        ]),
      ),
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
      key: const Key('home.pip'),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      leading: CircleAvatar(radius: 24, backgroundColor: c.accent.withValues(alpha: 0.15), child: Icon(Icons.auto_awesome_rounded, color: c.accent)),
      title: const Text('Pip', style: TextStyle(fontWeight: FontWeight.w700)),
      subtitle: const Text('Your AI assistant — ask anything', maxLines: 1, overflow: TextOverflow.ellipsis),
      onTap: () => openPage<void>(context, (_) => const PipScreen()),
    ));
  }
}

class _HeroButton extends StatelessWidget {
  const _HeroButton({super.key, required this.tooltip, required this.icon, required this.onTap, this.filled = false});

  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        excludeSemantics: true,
        child: filled
            ? Material(
                color: c.accent,
                shape: const CircleBorder(),
                elevation: 0,
                child: InkWell(customBorder: const CircleBorder(), onTap: onTap, child: SizedBox(width: 46, height: 46, child: Icon(icon, color: c.onAccent, size: 21))),
              )
            : FloatingGlass(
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
      label: '$name. ${online ? 'Online. ' : ''}${conversation.isRequest ? (conversation.isGroup ? 'Group invitation. ' : 'Message request. ') : ''}${unread > 0 ? '$unread unread. ' : ''}$preview',
      excludeSemantics: true,
      child: GestureDetector(
        onTapDown: (_) => setState(() => _down = true),
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) => setState(() => _down = false),
        onTap: () => openChat(context, conversation),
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
                    if (unread > 0)
                      Container(
                        margin: const EdgeInsets.only(left: Space.s),
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        constraints: const BoxConstraints(minWidth: 22),
                        decoration: BoxDecoration(color: c.accent, borderRadius: BorderRadius.circular(11)),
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
