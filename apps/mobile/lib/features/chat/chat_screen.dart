import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../app.dart';
import '../../core/api_client.dart';
import '../../core/models.dart';
import '../../design_system/tokens.dart';
import '../../design_system/widgets.dart';
import '../groups/conversation_avatar.dart';
import '../../design_system/appearance.dart';
import '../../design_system/glass.dart';
import '../../design_system/theme.dart';
import '../../design_system/layout.dart';
import '../groups/group_info_screen.dart';
import '../profile/profile_screens.dart';
import '../profile/safety.dart';
import 'chat_controller.dart';
import 'chat_lock.dart';
import 'chat_look_sheet.dart';
import 'view_once.dart';
import 'swipe_actions.dart';
import 'chat_search_screen.dart';
import 'composer.dart';
import '../updates/feature_gate.dart';
import 'media_widgets.dart';
import 'message_bubble.dart';
import 'polls_events.dart';

const quickReactions = ['👍', '❤️', '😂', '😮', '😢', '🙏'];

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.conversation, this.embedded = false});

  final Conversation conversation;

  /// Shown in the right pane of the wide layout (no back navigation; closing clears the pane).
  final bool embedded;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with WidgetsBindingObserver {
  ChatController? _ctrl;
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _keys = <int, GlobalKey>{};
  late AppServices _s;

  ChatController get ctrl => _ctrl!;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ctrl != null) return;
    _s = AppScope.of(context);
    _s.conversations.openConversationId = widget.conversation.id;
    _ctrl = ChatController(api: _s.api, realtime: _s.realtime, conversation: widget.conversation, cache: _s.cache, outbox: _s.outbox)..loadInitial();
    _ctrl!.visible = true;
    WidgetsBinding.instance.addObserver(this);
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 400) ctrl.loadOlder();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    ctrl.visible = state == AppLifecycleState.resumed && (ModalRoute.of(context)?.isCurrent ?? true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_s.conversations.openConversationId == widget.conversation.id) _s.conversations.openConversationId = null;
    _s.conversations.markReadLocally(widget.conversation.id);
    _ctrl?.dispose();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  String _name(String accountId) => ctrl.conversation.shortName(accountId, ctrl.me);

  void _send() {
    final text = _input.text;
    if (text.trim().isEmpty) return;
    _input.clear();
    ctrl.send(text).then((_) {
      if (ctrl.lastError != null && mounted) _snack(ctrl.lastError!);
    });
    if (_scroll.hasClients) _scroll.animateTo(0, duration: Motion.base, curve: Motion.curve);
  }

  void _snack(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  /// Scrolls the (lazily built, reversed) list until the message is laid out, then centres it.
  Future<void> _jumpTo(int seq) async {
    if (!await ctrl.jumpTo(seq)) {
      if (mounted) _snack('That message isn’t available');
      return;
    }
    for (var i = 0; i < 40 && mounted; i++) {
      await WidgetsBinding.instance.endOfFrame;
      final ctx = _keys[seq]?.currentContext;
      if (ctx != null && ctx.mounted) {
        await Scrollable.ensureVisible(ctx, alignment: 0.5, duration: Motion.slow, curve: Motion.curve);
        return;
      }
      if (!_scroll.hasClients) return;
      final pos = _scroll.position;
      if (pos.pixels >= pos.maxScrollExtent) return;
      _scroll.jumpTo((pos.pixels + pos.viewportDimension * 0.8).clamp(0, pos.maxScrollExtent));
    }
  }

  Future<void> _openSearch() async {
    final seq = await openPage<int>(context, (_) => ChatSearchScreen(controller: ctrl));
    if (seq != null) _jumpTo(seq);
  }

  void _openInfo() {
    final c = ctrl.conversation;
    if (!c.isGroup) {
      _openPeer();
      return;
    }
    openPage<void>(context, (_) => GroupInfoScreen(conversationId: c.id, initial: c));
  }

  /// 1:1 chat: their profile (call, nickname…).
  Future<void> _openPeer() async {
    final peer = ctrl.conversation.peer(ctrl.me);
    if (peer == null) return;
    try {
      final p = await _s.api.user(peer.username);
      if (mounted) await openPage<void>(context, (_) => UserProfileScreen(user: p));
      if (mounted) setState(() {});
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {}
  }

  Future<void> _actions(ChatItem item) async {
    if (item.isDeleted || item.isSystem) return;
    HapticFeedback.selectionClick();
    final canReact = item.seq != null && !ctrl.conversation.isRequest && !ctrl.removed;
    final mine = item.senderId == ctrl.me;
    final choice = await showGlassSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (canReact)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.xs),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    for (final e in quickReactions)
                      Semantics(
                        button: true,
                        label: 'React $e',
                        excludeSemantics: true,
                        child: InkResponse(
                          onTap: () => Navigator.pop(sheet, 'react:$e'),
                          radius: 28,
                          child: Padding(
                            padding: const EdgeInsets.all(Space.s),
                            child: Text(e, style: const TextStyle(fontSize: 28)),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            if (item.seq != null && !ctrl.removed && !item.isViewOnce)
              ListTile(leading: const Icon(Icons.reply), title: const Text('Reply'), onTap: () => Navigator.pop(sheet, 'reply')),
            if ((item.content.text ?? '').isNotEmpty && !item.isViewOnce)
              ListTile(leading: const Icon(Icons.copy_rounded), title: const Text('Copy text'), onTap: () => Navigator.pop(sheet, 'copy')),
            if (item.seq != null && _canForward(item))
              ListTile(leading: const Icon(Icons.shortcut_rounded), title: const Text('Forward'), onTap: () => Navigator.pop(sheet, 'forward')),
            if (ctrl.canEdit(item) && !item.isViewOnce)
              ListTile(leading: const Icon(Icons.edit_outlined), title: const Text('Edit'), onTap: () => Navigator.pop(sheet, 'edit')),
            if (mine && item.seq != null)
              ListTile(leading: const Icon(Icons.info_outline), title: const Text('Message info'), onTap: () => Navigator.pop(sheet, 'info')),
            if (ctrl.conversation.isChannel && !mine && item.seq != null && ChannelCommunity.map.containsKey(ctrl.conversation.id))
              ListTile(
                leading: Icon(Icons.flag_outlined, color: context.colors.danger),
                title: Text('Report to moderators', style: TextStyle(color: context.colors.danger)),
                onTap: () => Navigator.pop(sheet, 'reportpost'),
              ),
            if (ctrl.canDelete(item))
              ListTile(
                leading: Icon(Icons.delete_outline, color: context.colors.danger),
                title: Text(mine ? 'Delete for everyone' : 'Delete as admin', style: TextStyle(color: context.colors.danger)),
                onTap: () => Navigator.pop(sheet, 'delete'),
              ),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case 'reply':
        ctrl.startReply(item);
      case 'forward':
        _forward(item);
      case 'copy':
        await Clipboard.setData(ClipboardData(text: item.content.text ?? ''));
        if (mounted) _snack('Copied');
      case 'edit':
        ctrl.startEdit(item);
      case 'info':
        _info(item);
      case 'reportpost':
        final reason = await showDialog<String>(
          context: context,
          builder: (d) => SimpleDialog(title: const Text('What’s wrong with this post?'), children: [
            for (final r in const ['Spam or scam', 'Bullying or harassment', 'Inappropriate or sexual content', 'Fake news', 'Something else'])
              SimpleDialogOption(onPressed: () => Navigator.pop(d, r), child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(r))),
          ]),
        );
        if (reason == null || !mounted) return;
        try {
          await _s.api.reportInCommunity(ChannelCommunity.map[ctrl.conversation.id]!,
              kind: 'message', conversationId: ctrl.conversation.id, seq: item.seq, accountId: item.senderId, reason: reason);
          if (mounted) _snack('Reported to the community’s moderators');
        } on ApiException catch (e) {
          if (mounted) _snack(e.message);
        }
      case 'delete':
        final ok = await showDialog<bool>(
          context: context,
          builder: (d) => AlertDialog(
            title: const Text('Delete message?'),
            content: Text(
              mine ? 'It will be removed for everyone in this chat.' : 'As an admin, you’re removing ${_name(item.senderId)}’s message for everyone.',
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
              TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Delete')),
            ],
          ),
        );
        if (ok == true) {
          final err = await ctrl.deleteMessage(item);
          if (err != null && mounted) _snack(err);
        }
      default:
        if (choice.startsWith('react:')) {
          final err = await ctrl.toggleReaction(item, choice.substring(6));
          if (err != null && mounted) _snack(err);
        }
    }
  }

  void _info(ChatItem item) {
    final receipts = ctrl.receiptsFor(item);
    showGlassSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s),
              child: Text('Message info', style: Theme.of(context).textTheme.titleMedium),
            ),
            for (final (m, st) in receipts)
              ListTile(
                leading: Avatar(name: m.displayName, seed: m.accountId, size: 36, image: m.avatar),
                title: Text(m.displayName),
                subtitle: Text(switch (st) {
                  DeliveryState.read => 'Read',
                  DeliveryState.delivered => 'Delivered',
                  _ => 'Not delivered yet',
                }),
                trailing: Icon(deliveryIcon(st).$1, color: st == DeliveryState.read ? context.colors.accent : context.colors.textSecondary),
              ),
          ],
        ),
      ),
    );
  }

  void _reactionDetails(Reaction r) {
    showGlassSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s),
              child: Text('${r.emoji}  ${r.accountIds.length}', style: const TextStyle(fontSize: 20)),
            ),
            for (final id in r.accountIds)
              ListTile(
                leading: Avatar(name: ctrl.conversation.fullName(id), seed: id, size: 36, image: ctrl.conversation.member(id)?.avatar),
                title: Text(id == ctrl.me ? 'You' : ctrl.conversation.fullName(id)),
              ),
          ],
        ),
      ),
    );
  }

  String? _typingText() {
    final ids = ctrl.typingAccounts;
    if (ids.isEmpty) return null;
    if (!ctrl.conversation.isGroup) return 'typing…';
    final names = ids.map(_name).toList();
    return names.length == 1
        ? '${names.first} is typing…'
        : (names.length == 2 ? '${names[0]} and ${names[1]} are typing…' : 'Several people are typing…');
  }

  /// "What's happening" post card: who posted, when, the text/photo, long-press for actions.
  Widget _boardCard(ChatItem item, bool mine) {
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    final m = ctrl.conversation.member(item.senderId);
    final name = mine ? 'You' : _name(item.senderId);
    final text = item.isDeleted ? 'This post was deleted' : (item.content.text ?? '');
    final a = item.attachment;
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 6, 2, 4),
      child: Material(
        color: c.surface,
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onLongPress: item.isDeleted ? null : () => _actions(item),
          child: Padding(
            padding: const EdgeInsets.all(Space.m),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Avatar(name: m?.displayName ?? name, seed: item.senderId, size: 38, image: m?.avatar),
                const SizedBox(width: Space.s),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(name, style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                    Text(formatShortTime(item.createdAt.toLocal()), style: tt.bodySmall?.copyWith(color: c.textSecondary)),
                  ]),
                ),
                if (!item.isDeleted)
                  IconButton(tooltip: 'Post options', icon: Icon(Icons.more_horiz_rounded, color: c.textSecondary), onPressed: () => _actions(item)),
              ]),
              if (a != null && item.content.type == 'image' && !item.isDeleted) ...[
                const SizedBox(height: Space.s),
                ClipRRect(borderRadius: BorderRadius.circular(16), child: SizedBox(height: 240, width: double.infinity, child: AttachmentImage(attachment: a))),
              ] else if (item.content.type != 'text' && !item.isDeleted) ...[
                const SizedBox(height: Space.s),
                Text(item.content.preview, style: tt.bodyMedium?.copyWith(color: c.textSecondary)),
              ],
              if (text.isNotEmpty) ...[
                const SizedBox(height: Space.s),
                Text.rich(mentionSpans(text, tt.bodyLarge, c.accent), style: tt.bodyLarge?.copyWith(fontStyle: item.isDeleted ? FontStyle.italic : null)),
              ],
            ]),
          ),
        ),
      ),
    );
  }

  Map<String, int>? _commentCounts;
  bool _countsLoading = false;

  void _loadCommentCounts() {
    if (_countsLoading) return;
    _countsLoading = true;
    _s.api.commentCounts(ctrl.conversation.id).then((m) {
      if (mounted) setState(() => _commentCounts = m);
    }).catchError((_) {}).whenComplete(() => _countsLoading = false);
  }

  Widget _commentChip(int seq, bool mine) {
    if (_commentCounts == null) _loadCommentCounts();
    final n = _commentCounts?['$seq'] ?? 0;
    final c = context.colors;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.only(left: 6, right: 6, bottom: 6),
        child: Semantics(
          button: true,
          label: n == 0 ? 'Comment on this post' : '$n comment${n == 1 ? '' : 's'}',
          excludeSemantics: true,
          onTap: () => _openPostComments(seq),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => _openPostComments(seq),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: c.surface.withValues(alpha: 0.85), borderRadius: BorderRadius.circular(16)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.mode_comment_outlined, size: 14, color: c.accent),
                const SizedBox(width: 5),
                Text(n == 0 ? 'Comment' : '$n comment${n == 1 ? '' : 's'}', style: TextStyle(color: c.accent, fontWeight: FontWeight.w700, fontSize: 12.5)),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openPostComments(int seq) async {
    final convId = ctrl.conversation.id;
    final input = TextEditingController();
    await showGlassSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
          child: SizedBox(
            height: MediaQuery.sizeOf(ctx).height * 0.6,
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.all(Space.m),
                child: Text('Comments', style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
              ),
              Expanded(
                child: FutureBuilder<List<Map<String, dynamic>>>(
                  future: _s.api.postComments(convId, seq),
                  builder: (ctx, snap) {
                    if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
                    final list = snap.data ?? const [];
                    if (list.isEmpty) return const Center(child: Text('No comments yet. Be the first!'));
                    return ListView(children: [
                      for (final c in list)
                        ListTile(
                          leading: Avatar(name: c['name'] as String? ?? '?', seed: c['author_id'] as String, size: 36, image: c['avatar'] as String?),
                          title: Text(c['name'] as String? ?? '', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                          subtitle: Text(c['body'] as String? ?? ''),
                          trailing: c['can_delete'] == true
                              ? IconButton(
                                  tooltip: 'Delete comment',
                                  icon: const Icon(Icons.delete_outline_rounded),
                                  onPressed: () async {
                                    await _s.api.deletePostComment(convId, seq, c['id'] as String).catchError((_) {});
                                    set(() {});
                                  },
                                )
                              : null,
                        ),
                    ]);
                  },
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(Space.m, Space.xs, Space.m, Space.m),
                  child: Row(children: [
                    Expanded(
                      child: TextField(
                        controller: input,
                        maxLength: 1000,
                        minLines: 1,
                        maxLines: 4,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: const InputDecoration(hintText: 'Write a comment…', counterText: ''),
                      ),
                    ),
                    const SizedBox(width: Space.s),
                    IconButton.filled(
                      tooltip: 'Post comment',
                      icon: const Icon(Icons.arrow_upward_rounded),
                      onPressed: () async {
                        final t = input.text.trim();
                        if (t.isEmpty) return;
                        try {
                          await _s.api.addPostComment(convId, seq, t);
                          input.clear();
                          set(() {});
                        } on ApiException catch (e) {
                          if (ctx.mounted) ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text(e.message)));
                        }
                      },
                    ),
                  ]),
                ),
              ),
            ]),
          ),
        );
      }),
    );
    input.dispose();
    if (mounted) setState(() => _commentCounts = null); // refresh counts
  }

  /// Flattens items into rows newest-first (the list is reversed), with date separators.
  List<Widget> _rows() {
    final conv = ctrl.conversation;
    final me = ctrl.me;
    final rows = <Widget>[];
    for (var idx = ctrl.items.length - 1; idx >= 0; idx--) {
      final item = ctrl.items[idx];
      if (item.content.isBookkeeping) continue;
      var pi = idx - 1;
      while (pi >= 0 && ctrl.items[pi].content.isBookkeeping) {
        pi--;
      }
      final prev = pi >= 0 ? ctrl.items[pi] : null;
      final key = item.seq != null ? _keys.putIfAbsent(item.seq!, GlobalKey.new) : null;
      if (item.isSystem) {
        rows.add(
          KeyedSubtree(
            key: key,
            child: SystemMessageRow(text: describeSystem(item.content.system ?? const {}, _name)),
          ),
        );
      } else {
        final mine = item.senderId == me;
        final canSwipe = item.seq != null && !item.isDeleted && !ctrl.removed;
        // Channels: comments under each post (shown below the post).
        if (conv.isChannel && item.seq != null && !item.isDeleted) rows.add(_commentChip(item.seq!, conv.isBoard ? false : mine));
        if (conv.isBoard) {
          rows.add(KeyedSubtree(key: key ?? ValueKey(item.clientMsgId), child: _boardCard(item, mine)));
          if (prev == null || !_sameDay(prev.createdAt, item.createdAt)) rows.add(DateSeparator(date: item.createdAt));
          continue;
        }
        rows.add(
          KeyedSubtree(
            key: key ?? ValueKey(item.clientMsgId),
            child: SwipeActions(
              onReply: canSwipe && !item.isViewOnce && !ctrl.conversation.isRequest ? () => ctrl.startReply(item) : null,
              onForward: canSwipe && _canForward(item) ? () => _forward(item) : null,
              child: MessageBubble(
              onOpenViewOnce: () => openViewOnce(context, ctrl, item),
              structuredBuilder: (it, fg) => it.content.type == 'poll' ? PollCard(ctrl: ctrl, item: it, foreground: fg, nameOf: _name) : EventCard(ctrl: ctrl, item: it, foreground: fg, nameOf: _name),
              item: item,
              mine: mine,
              me: me,
              state: ctrl.stateOf(item),
              groupedWithPrevious: prev != null && !prev.isSystem && prev.senderId == item.senderId && _sameDay(prev.createdAt, item.createdAt),
              senderName: conv.isGroup ? _name(item.senderId) : null,
              replyAuthor: item.replyTo?.senderId == null ? null : _name(item.replyTo!.senderId!),
              onReplyTap: item.replyTo == null ? null : () => _jumpTo(item.replyTo!.seq),
              onRetry: () => ctrl.retry(item),
              onActions: () => _actions(item),
              onReactionTap: ctrl.conversation.isRequest ? null : (e) => ctrl.toggleReaction(item, e),
              onReactionDetails: _reactionDetails,
              nameOf: _name,
              highlighted: item.seq != null && item.seq == ctrl.highlightSeq,
            ),
            ),
          ),
        );
      }
      if (prev == null || !_sameDay(prev.createdAt, item.createdAt)) rows.add(DateSeparator(date: item.createdAt));
    }
    return rows;
  }

  bool _canForward(ChatItem item) =>
      !item.isViewOnce && !item.isDeleted && const {'text', 'image', 'file', 'voice', 'video', 'sticker', 'gif'}.contains(item.content.type);

  /// Pick a chat and forward the message there.
  Future<void> _forward(ChatItem item) async {
    final me = ctrl.me;
    final targets = _s.conversations.items.where((c) => c.canPost && !c.isRequest).toList();
    final to = await showGlassSheet<Conversation>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * 0.7),
          child: ListView(shrinkWrap: true, children: [
            const ListTile(title: Text('Forward to…')),
            for (final c in targets)
              ListTile(
                leading: ConversationAvatar(conversation: c, me: me, size: 40),
                title: Text(c.displayTitle(me)),
                onTap: () => Navigator.pop(sheet, c),
              ),
          ]),
        ),
      ),
    );
    if (to == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _s.api.forward(ctrl.conversation.id, item.seq!, toConversationId: to.id, clientMsgId: const Uuid().v7());
      messenger.showSnackBar(SnackBar(content: Text('Forwarded to ${to.displayTitle(me)}')));
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  static bool _sameDay(DateTime a, DateTime b) {
    final x = a.toLocal(), y = b.toLocal();
    return x.year == y.year && x.month == y.month && x.day == y.day;
  }

  /// "More" menu in the chat header: search, chat theme, profile / group info.
  Widget _moreMenu(PingoColors c, Conversation conv) {
    final look = _s.config.on('customisation');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: PopupMenuButton<String>(
        key: const Key('chat.more'),
        tooltip: 'More options',
        position: PopupMenuPosition.under,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        onSelected: (v) => switch (v) {
          'block' => toggleBlock(context, conv.peer(ctrl.me)!.accountId, conv.displayTitle(ctrl.me)),
          'report' => reportUser(context, conv.peer(ctrl.me)!.accountId, conv.displayTitle(ctrl.me), conversationId: conv.id),
          'lock' => ChatLocks.toggle(conv.id).then((ok) {
              if (!ok || !mounted) return;
              _s.conversations.notifyBlocksChanged();
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                  content: Text(ChatLocks.ids.contains(conv.id) ? 'Chat locked. It opens with your fingerprint or face.' : 'Chat unlocked')));
            }),
          'search' => _openSearch(),
          'look' => showChatLookSheet(context, conv.id),
          _ => _openInfo(),
        },
        itemBuilder: (_) => [
          if (!conv.isGroup && !conv.isSelf && conv.peer(ctrl.me) != null) ...[
            PopupMenuItem(
              value: 'block',
              child: ListTile(
                leading: const Icon(Icons.block_rounded),
                title: Text(Blocks.ids.contains(conv.peer(ctrl.me)!.accountId) ? 'Unblock' : 'Block'),
                contentPadding: EdgeInsets.zero,
              ),
            ),
            const PopupMenuItem(value: 'report', child: ListTile(leading: Icon(Icons.flag_outlined), title: Text('Report'), contentPadding: EdgeInsets.zero)),
          ],
          const PopupMenuItem(value: 'search', child: ListTile(leading: Icon(Icons.search_rounded), title: Text('Search in chat'), contentPadding: EdgeInsets.zero)),
          if (ChatLocks.supported)
            PopupMenuItem(
              value: 'lock',
              child: ListTile(
                leading: Icon(ChatLocks.ids.contains(conv.id) ? Icons.lock_open_rounded : Icons.fingerprint_rounded),
                title: Text(ChatLocks.ids.contains(conv.id) ? 'Unlock chat' : 'Lock chat'),
                contentPadding: EdgeInsets.zero,
              ),
            ),
          if (look)
            const PopupMenuItem(
                value: 'look', child: ListTile(leading: Icon(Icons.palette_outlined), title: Text('Chat theme and wallpaper'), contentPadding: EdgeInsets.zero)),
          if (!conv.isChannel && !conv.isSelf)
            PopupMenuItem(
              value: 'info',
              child: ListTile(
                leading: Icon(conv.isGroup ? Icons.info_outline_rounded : Icons.person_outline_rounded),
                title: Text(conv.isGroup ? 'Group info' : 'View profile'),
                contentPadding: EdgeInsets.zero,
              ),
            ),
        ],
        child: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(color: c.textPrimary.withValues(alpha: 0.06), shape: BoxShape.circle),
          child: Icon(Icons.more_horiz_rounded, color: c.textPrimary, size: 22),
        ),
      ),
    );
  }

  /// A round glass icon button for the conversation header (solid in Standard).
  Widget _glassBtn(PingoColors c, String tooltip, IconData icon, VoidCallback onTap, {Key? key}) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Tooltip(
          message: tooltip,
          child: Semantics(
            button: true,
            label: tooltip,
            excludeSemantics: true,
            child: FloatingGlass(
              key: key,
              borderRadius: BorderRadius.circular(19),
              fill: c.textPrimary.withValues(alpha: 0.06),
              onTap: onTap,
              child: SizedBox(width: 38, height: 38, child: Icon(icon, color: c.textPrimary, size: 20)),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    // Per-conversation colours: the chat's own accent/bubble colour if the user picked one.
    final look = _s.appearance;
    final brightness = Theme.of(context).brightness;
    final chatAccentId = look.lookFor(widget.conversation.id).accent;
    var data = buildTheme(brightness,
        accent: chatAccentId == null ? look.accentOption : accentById(chatAccentId), bubble: look.chatAccent(widget.conversation.id));
    final preset = look.themeFor(widget.conversation.id);
    if (preset != null) {
      final pc = data.extension<PingoColors>()!;
      data = data.copyWith(extensions: [
        pc.copyWith(bubbleOut: preset.bubble, onBubbleOut: preset.onBubble, canvas: preset.background(pc.canvas, brightness)),
      ]);
    }
    return Theme(data: data, child: Builder(builder: (context) => _build(context)));
  }

  Widget _build(BuildContext context) {
    final c = context.colors;
    return ListenableBuilder(
      listenable: Listenable.merge([ctrl, _s.presence, _s.appearance, _s.conversations]),
      builder: (context, _) {
        final conv = ctrl.conversation;
        final me = ctrl.me;
        final title = conv.isBoard ? 'What’s happening' : conv.displayTitle(me);
        final typing = _typingText();
        final activeCount = conv.members.where((m) => m.state == 'active').length;
        final peerOnline = !conv.isGroup && _s.presence.isOnline(conv.peer(me)?.accountId);
        final subtitle =
            typing ??
            (peerOnline ? 'Online' : null) ??
            (conv.isSelf
                ? 'Notes, links and files just for you'
                : conv.isGroup
                    ? '$activeCount member${activeCount == 1 ? '' : 's'}'
                    : (conv.peer(me) == null ? null : (Blocks.ids.contains(conv.peer(me)!.accountId) ? 'Blocked' : '@${conv.peer(me)!.username}')));
        final rows = _rows();
        final canPop = Navigator.of(context).canPop();
        final header = GlassSurface(
          border: Border(bottom: BorderSide(color: c.glassStroke)),
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Space.xs, Space.s, Space.xs, Space.s),
              child: Row(
                children: [
                  if (canPop)
                    _glassBtn(c, 'Back', Icons.arrow_back_rounded, () => Navigator.of(context).maybePop())
                  else
                    const SizedBox(width: Space.m),
                  const SizedBox(width: Space.s),
                  Expanded(
                    child: Semantics(
                      button: !conv.isChannel,
                      child: GestureDetector(
                        onTap: !conv.isChannel ? _openInfo : null,
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(2),
                              decoration: BoxDecoration(
                                shape: conv.isGroup ? BoxShape.rectangle : BoxShape.circle,
                                borderRadius: conv.isGroup ? BorderRadius.circular(14) : null,
                                color: c.surface,
                              ),
                              child: Stack(clipBehavior: Clip.none, children: [
                                ConversationAvatar(conversation: conv, me: me, size: 40),
                                if (peerOnline)
                                  Positioned(
                                    right: -1,
                                    bottom: -1,
                                    child: Container(
                                      width: 13,
                                      height: 13,
                                      decoration: BoxDecoration(color: Brand.online, shape: BoxShape.circle, border: Border.all(color: c.surface, width: 2.5)),
                                    ),
                                  ),
                              ]),
                            ),
                            const SizedBox(width: Space.m),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: c.textPrimary, fontSize: 17, fontWeight: FontWeight.w700, letterSpacing: -0.2),
                                  ),
                                  if (subtitle != null)
                                    AnimatedSwitcher(
                                      duration: Motion.base,
                                      child: Text(
                                        subtitle,
                                        key: ValueKey(subtitle),
                                        maxLines: 1,
                                        style: TextStyle(
                                          color: typing != null ? c.accent : (peerOnline ? Brand.online : c.textSecondary),
                                          fontSize: 12.5,
                                          fontWeight: typing != null ? FontWeight.w600 : FontWeight.w400,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (!conv.isChannel && !conv.isSelf && conv.myState == 'active')
                    FeatureGate('calls', child: Row(mainAxisSize: MainAxisSize.min, children: [
                    _glassBtn(c, 'Voice call', Icons.call_outlined, () => _s.calls.start(conv.id, conv.displayTitle(ctrl.me), video: false), key: const Key('chat.voiceCall')),
                    _glassBtn(c, 'Video call', Icons.videocam_outlined, () => _s.calls.start(conv.id, conv.displayTitle(ctrl.me), video: true), key: const Key('chat.videoCall')),
                    ])),
                  _moreMenu(c, conv),
                ],
              ),
            ),
          ),
        );
        final headerH = MediaQuery.paddingOf(context).top + 64;
        return Scaffold(
            body: Stack(
              children: [
                Positioned.fill(
                  child: RepaintBoundary(
                    child: ChatWallpaper(id: _s.appearance.chatWallpaper(conv.id), base: c.canvas),
                  ),
                ),
                Positioned.fill(
                      child: Column(
                        children: [
                          Expanded(
                            child: Stack(
                              children: [
                                if (ctrl.loadingInitial)
                                  const Center(child: CircularProgressIndicator())
                                else if (ctrl.items.isEmpty)
                                  conv.isBoard
                                      ? const EmptyState(icon: Icons.newspaper_rounded, title: 'Nothing here yet', body: 'Post news, events, lost & found or things for sale for everyone in this community.')
                                      : conv.isSelf
                                      ? const EmptyState(icon: Icons.bookmark_rounded, title: 'Message yourself', body: 'Save notes, links, photos and files here. Nobody else is in this chat.')
                                      : _SayHello(name: title.split(' ').first, enabled: conv.myState == 'active' && !conv.isChannel, onSend: (t) => ctrl.send(t))
                                else
                                  ListView.builder(
                                    controller: _scroll,
                                    reverse: true,
                                    padding: EdgeInsets.fromLTRB(
                                      widget.embedded ? Space.xxl : Space.m,
                                      Space.m,
                                      widget.embedded ? Space.xxl : Space.m,
                                      headerH + 52,
                                    ),
                                    itemCount: rows.length + (ctrl.loadingOlder ? 1 : 0),
                                    itemBuilder: (context, i) => i == rows.length
                                        ? const Padding(
                                            padding: EdgeInsets.all(Space.l),
                                            child: Center(child: CircularProgressIndicator()),
                                          )
                                        : rows[i],
                                  ),
                                Positioned(
                                  top: headerH + Space.s,
                                  left: Space.l,
                                  right: Space.l,
                                  child: const Center(child: EncryptionPill()),
                                ),
                              ],
                            ),
                          ),
                          if (ctrl.removed)
                            NoticeBanner(icon: Icons.person_off_outlined, color: c.textSecondary, text: 'You’re no longer a member of this group.')
                          else if (conv.isRequest)
                            _RequestBar(
                              name: conv.isGroup ? title : (conv.peer(me)?.displayName ?? title),
                              group: conv.isGroup,
                              onAccept: ctrl.acceptRequest,
                              onDecline: conv.isGroup
                                  ? () async {
                                      await _s.api.leave(conv.id);
                                      _s.conversations.remove(conv.id);
                                      if (widget.embedded) {
                                        _s.selectedChat.value = null;
                                      } else if (context.mounted) {
                                        Navigator.of(context).pop();
                                      }
                                    }
                                  : null,
                            ),
                          if (ctrl.error != null && ctrl.items.isEmpty)
                            NoticeBanner(icon: Icons.error_outline, text: ctrl.error!.message, color: c.danger),
                          Composer(ctrl: ctrl, input: _input, onSend: _send, replyAuthor: _name),
                        ],
                      ),
                ),
                Positioned(top: 0, left: 0, right: 0, child: header),
              ],
            ),
        );
      },
    );
  }
}

class _RequestBar extends StatelessWidget {
  const _RequestBar({required this.name, required this.group, required this.onAccept, this.onDecline});

  final String name;
  final bool group;
  final Future<void> Function() onAccept;
  final Future<void> Function()? onDecline;

  @override
  Widget build(BuildContext context) {
    void fail(Object e) {
      if (context.mounted && e is ApiException) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }

    return Container(
      padding: const EdgeInsets.all(Space.l),
      color: context.colors.surface,
      child: Column(
        children: [
          Text(
            group
                ? 'You’ve been invited to “$name”. Members won’t see read receipts from you until you join.'
                : '$name wants to message you. They won’t know you’ve seen this until you reply or accept.',
            style: Theme.of(context).textTheme.bodyMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: Space.m),
          Row(
            children: [
              if (onDecline != null) ...[
                Expanded(
                  child: OutlinedButton(onPressed: () => onDecline!().catchError(fail), child: const Text('Decline')),
                ),
                const SizedBox(width: Space.m),
              ],
              Expanded(
                child: FilledButton(
                  key: const Key('chat.accept'),
                  onPressed: () => onAccept().catchError(fail),
                  child: Text(group ? 'Join group' : 'Accept'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// New chat: a wave and one-tap South African greetings.
class _SayHello extends StatelessWidget {
  const _SayHello({required this.name, required this.onSend, required this.enabled});

  final String name;
  final bool enabled;
  final void Function(String text) onSend;

  static const greetings = ['Howzit! 👋', 'Sawubona 🙏', 'Hola 😎', 'Dumela ✌️', 'Eish, long time 😅', 'Hey you ✨'];

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(Space.xl),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('👋', style: TextStyle(fontSize: 56)),
          const SizedBox(height: Space.m),
          Text('Say hi to $name', style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w800), textAlign: TextAlign.center),
          const SizedBox(height: 4),
          Text('Tap a greeting to send it', style: tt.bodyMedium?.copyWith(color: c.textSecondary)),
          const SizedBox(height: Space.l),
          if (enabled)
            Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
              for (final g in greetings)
                Semantics(
                  button: true,
                  label: 'Send $g',
                  excludeSemantics: true,
                  onTap: () => onSend(g),
                  child: ActionChip(
                  label: Text(g, style: TextStyle(color: c.textPrimary, fontWeight: FontWeight.w600)),
                  backgroundColor: c.surface,
                  side: BorderSide(color: c.accent.withValues(alpha: 0.35)),
                  shape: const StadiumBorder(),
                  onPressed: () => onSend(g),
                  ),
                ),
            ]),
        ]),
      ),
    );
  }
}
