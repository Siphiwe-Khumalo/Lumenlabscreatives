import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../core/api_client.dart';
import '../../core/attachment_cache.dart';
import '../../core/models.dart';
import '../../core/outbox.dart';
import '../../core/platform/video_source.dart';
import '../../core/realtime_client.dart';

enum DeliveryState { uploading, sending, failed, sent, delivered, read }

/// An attachment chosen locally, kept until the message carrying it is confirmed so a
/// failed send can be retried without re-picking the file.
class PendingAttachment {
  PendingAttachment({required this.kind, required this.bytes, this.filename, this.durationMs, this.quality = 'hd'});

  final String kind, quality;
  final Uint8List bytes;
  final String? filename;
  final int? durationMs;
  AttachmentInfo? uploaded;

  /// Upload progress 0–1 (resumable uploads only).
  final progress = ValueNotifier<double>(0);

  /// Resumable session, kept so a retry continues instead of starting over.
  String? sessionId;

  /// Videos, original-quality photos and large files use resumable uploads.
  bool get resumable => kind == 'video' || quality == 'original' || bytes.length > 8 * 1024 * 1024;
}

/// A message as displayed: confirmed by the server (has seq) or a local pending send.
class ChatItem {
  ChatItem({
    required this.clientMsgId,
    required this.senderId,
    required this.content,
    required this.createdAt,
    this.seq,
    this.state = DeliveryState.sent,
    this.replyTo,
    this.pending,
    this.viewOnce = false,
  });

  /// Sent (or being sent) as view once.
  final bool viewOnce;
  bool get isViewOnce => viewOnce || (message?.viewOnce ?? false);

  final String clientMsgId, senderId;
  MessageContent content;
  DateTime createdAt;
  int? seq;
  DeliveryState state;
  ReplyRef? replyTo;
  PendingAttachment? pending;
  Message? message;

  factory ChatItem.fromMessage(Message m) => ChatItem(
        clientMsgId: m.clientMsgId,
        senderId: m.senderId,
        content: m.content,
        createdAt: m.createdAt,
        seq: m.seq,
        replyTo: m.replyTo,
      )..message = m;

  AttachmentInfo? get attachment => message?.attachment ?? pending?.uploaded;
  List<Reaction> get reactions => message?.reactions ?? const [];
  bool get isDeleted => message?.isDeleted ?? false;
  bool get isSystem => message?.isSystem ?? false;
  bool get isEdited => message?.editedAt != null;
  int get rev => message?.rev ?? 0;
}

/// One open conversation: history paging, optimistic idempotent sends (text and
/// attachments), edits, deletions, reactions, receipts, typing and live updates.
///
/// Sync: every server-side change to a message bumps the conversation's `rev`. After each
/// (re)connect the controller fetches everything with rev > [_cursor], so edits, deletions
/// and reactions missed while offline are applied, not just new messages.
/// Pending sends live in memory only — durable offline queueing is Phase 5 (OFFLINE_SYNC).
class ChatController extends ChangeNotifier {
  ChatController({required this.api, required this.realtime, required this.conversation, AttachmentCache? cache, this.outbox})
      : cache = cache ?? AttachmentCache(api) {
    _subs.add(realtime.events.listen(_onEvent));
    _subs.add(realtime.onConnected.listen((_) async {
      await _catchUp();
      // Back online: send what was queued while offline (same client_msg_id: no duplicates).
      for (final i in List.of(items)) {
        if (i.message == null && i.pending == null && i.state == DeliveryState.sending) unawaited(_deliver(i));
      }
    }));
  }

  /// Durable offline queue for texts (null in tests that don't need it).
  final Outbox? outbox;

  final ApiClient api;
  final RealtimeClient realtime;
  final AttachmentCache cache;
  Conversation conversation;
  final _subs = <StreamSubscription<dynamic>>[];
  static const _uuid = Uuid();
  static const pageSize = 50;
  static const typingTimeout = Duration(seconds: 6);

  /// Ascending by seq; pending sends at the end in compose order.
  final List<ChatItem> items = [];
  bool loadingInitial = true;
  bool loadingOlder = false;
  bool hasOlder = true;
  bool removed = false; // no longer a member (removed from group / left elsewhere)
  ApiException? error;
  int _cursor = 0; // highest rev applied
  bool _disposed = false;

  /// Composer state.
  ChatItem? replyingTo;
  ChatItem? editing;

  /// Message briefly highlighted after jumping to it (reply tap, search result).
  int? highlightSeq;

  String get me => api.session!.accountId;
  int get _lastSeq => items.where((i) => i.seq != null).fold(0, (a, i) => i.seq! > a ? i.seq! : a);
  int? get _firstSeq => items.where((i) => i.seq != null).map((i) => i.seq!).fold<int?>(null, (a, s) => a == null || s < a ? s : a);

  // --- receipts ---

  /// Other participants whose receipts decide a message's state (left members excluded).
  Iterable<Member> get _others =>
      conversation.members.where((m) => m.accountId != me && (!conversation.isGroup || m.state == 'active'));

  DeliveryState stateOf(ChatItem i) {
    if (i.seq == null) return i.state;
    final others = _others.toList();
    if (others.isEmpty) return DeliveryState.sent;
    if (others.every((m) => m.readSeq >= i.seq!)) return DeliveryState.read;
    if (others.every((m) => m.deliveredSeq >= i.seq! || m.readSeq >= i.seq!)) return DeliveryState.delivered;
    return DeliveryState.sent;
  }

  /// Per-person receipt details for the message info sheet.
  List<(Member, DeliveryState)> receiptsFor(ChatItem i) => [
        for (final m in _others)
          (m, m.readSeq >= (i.seq ?? 1 << 62) ? DeliveryState.read : (m.deliveredSeq >= (i.seq ?? 1 << 62) ? DeliveryState.delivered : DeliveryState.sent)),
      ];

  // --- visibility & read receipts ---

  bool _visible = false;
  int _readSent = 0;

  /// The screen sets this while the chat is on screen and the app is in the foreground.
  /// Read receipts are only sent while visible: delivery alone is never treated as read.
  set visible(bool v) {
    _visible = v;
    if (v) _markRead();
  }

  void _markRead() {
    if (!_visible || conversation.isRequest || removed) return;
    final last = _lastSeq;
    if (last <= _readSent || last <= conversation.myReadSeq) return;
    _readSent = last;
    conversation.myReadSeq = last;
    conversation.unreadCount = 0;
    api.markRead(conversation.id, last).catchError((_) => _readSent = 0);
  }

  void _ack() {
    final last = _lastSeq;
    if (last > 0) api.ack(conversation.id, last).catchError((_) {});
  }

  // --- loading ---

  Future<void> loadInitial() async {
    try {
      final page = await api.latestMessages(conversation.id, beforeSeq: conversation.headSeq + 1, limit: pageSize);
      _merge(page, initial: true);
      // Messages written offline (possibly before the app was restarted) show as waiting.
      final outbox = this.outbox;
      if (outbox != null) {
        for (final e in await outbox.forConversation(conversation.id)) {
          if (items.any((i) => i.clientMsgId == e.clientMsgId)) continue;
          items.add(ChatItem(
              clientMsgId: e.clientMsgId,
              senderId: me,
              content: MessageContent.text(e.text),
              createdAt: e.createdAt,
              state: DeliveryState.sending,
              viewOnce: e.viewOnce));
        }
      }
      hasOlder = page.length == pageSize && (page.firstOrNull?.seq ?? 1) > conversation.myJoinedSeq;
      error = null;
      _ack();
      _markRead();
    } on ApiException catch (e) {
      error = e;
    } finally {
      loadingInitial = false;
      _notify();
    }
  }

  Future<void> loadOlder({int limit = pageSize}) async {
    if (loadingOlder || !hasOlder) return;
    final first = _firstSeq;
    if (first == null || first <= conversation.myJoinedSeq) {
      hasOlder = false;
      return;
    }
    loadingOlder = true;
    _notify();
    try {
      final page = await api.messages(conversation.id, beforeSeq: first, limit: limit);
      _merge(page, older: true);
      hasOlder = page.length == limit && (page.firstOrNull?.seq ?? 1) > conversation.myJoinedSeq;
    } on ApiException catch (e) {
      error = e;
    } finally {
      loadingOlder = false;
      _notify();
    }
  }

  /// Loads history until [seq] is present. Returns false if it isn't available
  /// (deleted from view, or from before this person joined).
  Future<bool> jumpTo(int seq) async {
    var guard = 0;
    while (!items.any((i) => i.seq == seq) && hasOlder && guard++ < 50) {
      await loadOlder(limit: 200);
    }
    if (!items.any((i) => i.seq == seq)) return false;
    highlightSeq = seq;
    _notify();
    Timer(const Duration(milliseconds: 1800), () {
      if (highlightSeq == seq) {
        highlightSeq = null;
        _notify();
      }
    });
    return true;
  }

  bool _catchingUp = false;

  Future<void> _catchUp() async {
    if (_catchingUp || loadingInitial) return;
    _catchingUp = true;
    try {
      while (true) {
        final page = await api.changedSince(conversation.id, _cursor);
        _merge(page);
        if (page.length < 200) break;
      }
      await _refreshConversation();
      _ack();
      _markRead();
      _notify();
    } on ApiException {
      // The next reconnect retries.
    } finally {
      _catchingUp = false;
    }
  }

  Future<void> _refreshConversation() async {
    try {
      conversation = await api.conversation(conversation.id);
    } on ApiException catch (e) {
      if (e.status == 404) removed = true;
    }
  }

  /// Merges server messages, de-duplicating by (sender, client_msg_id) so optimistic sends,
  /// WebSocket echoes and REST responses can arrive in any order. Changes to messages
  /// older than the loaded window are ignored (they are fetched when scrolled to).
  void _merge(Iterable<Message> msgs, {bool initial = false, bool older = false}) {
    final first = _firstSeq;
    for (final m in msgs) {
      if (m.rev > _cursor) _cursor = m.rev;
      final existing = items.where((i) => i.clientMsgId == m.clientMsgId && i.senderId == m.senderId).firstOrNull;
      if (existing != null) {
        if (existing.message != null && existing.message!.rev > m.rev) continue; // stale
        existing
          ..message = m
          ..seq = m.seq
          ..content = m.content
          ..createdAt = m.createdAt
          ..replyTo = m.replyTo
          ..state = DeliveryState.sent;
        if (m.attachment != null && existing.pending != null) {
          cache.put(m.attachment!.id, existing.pending!.bytes);
          existing.pending = null;
        }
      } else if (initial || older || first == null || m.seq > first) {
        items.add(ChatItem.fromMessage(m));
      }
      // Keep received media on this device: the server erases it once everyone has it.
      final att = m.attachment;
      if (att != null && !att.expired && !m.viewOnce && m.senderId != me && m.deletedAt == null) {
        if (att.kind == 'video') {
          unawaited(saveVideo(api, att.id));
        } else {
          unawaited(cache.save(att.id));
        }
      }
    }
    items.sort((a, b) {
      if (a.seq != null && b.seq != null) return a.seq!.compareTo(b.seq!);
      if (a.seq == null && b.seq == null) return a.createdAt.compareTo(b.createdAt);
      return a.seq == null ? 1 : -1; // pending after confirmed
    });
  }

  ChatItem? itemBySeq(int seq) => items.where((i) => i.seq == seq).firstOrNull;

  // --- sending ---

  void startReply(ChatItem item) {
    editing = null;
    replyingTo = item;
    _notify();
  }

  void startEdit(ChatItem item) {
    replyingTo = null;
    editing = item;
    _notify();
  }

  void cancelComposerMode() {
    replyingTo = null;
    editing = null;
    _notify();
  }

  ReplyRef? _takeReply() {
    final r = replyingTo;
    replyingTo = null;
    if (r?.seq == null) return null;
    return ReplyRef(seq: r!.seq!, senderId: r.senderId, content: r.content, attachmentKind: r.attachment?.kind);
  }

  /// The next text/photo/video/voice note is sent as view once (toggled in the composer).
  bool viewOnceNext = false;
  void toggleViewOnce() {
    viewOnceNext = !viewOnceNext;
    if (viewOnceNext) replyingTo = null; // view-once messages can't be replies
    _notify();
  }

  bool _takeViewOnce() {
    final v = viewOnceNext;
    viewOnceNext = false;
    return v;
  }

  Future<void> send(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    if (editing != null) return _submitEdit(trimmed);
    stopTyping();
    final vo = _takeViewOnce();
    final item = ChatItem(
      clientMsgId: _uuid.v7(),
      senderId: me,
      content: MessageContent.text(trimmed),
      createdAt: DateTime.now(),
      state: DeliveryState.sending,
      replyTo: vo ? null : _takeReply(),
      viewOnce: vo,
    );
    items.add(item);
    _notify();
    await _deliver(item);
  }

  /// Sends a poll, event, vote or RSVP (see [MessageContent.structured]).
  Future<void> sendStructured(String type, Map<String, dynamic> data) async {
    final item = ChatItem(
      clientMsgId: _uuid.v7(),
      senderId: me,
      content: MessageContent.structured(type, data),
      createdAt: DateTime.now(),
      state: DeliveryState.sending,
    );
    items.add(item);
    _notify();
    await _deliver(item);
  }

  /// Latest reply per person for a poll or event: account id -> data of their newest vote/RSVP.
  /// Computed from the messages this device has loaded; later replies replace earlier ones.
  Map<String, Map<String, dynamic>> repliesFor(String replyType, String key, int seq) {
    final out = <String, Map<String, dynamic>>{};
    for (final it in items) {
      if (it.content.type != replyType || it.isDeleted) continue;
      final d = it.content.meta;
      if (d == null || d[key] != seq) continue;
      out[it.senderId] = d;
    }
    return out;
  }

  /// Sends a photo, document or voice note: upload first, then the message referencing it.
  Future<void> sendAttachment(String kind, Uint8List bytes, {String? filename, int? durationMs, String? caption, String quality = 'hd'}) async {
    final vo = (kind == 'image' || kind == 'video' || kind == 'voice') && _takeViewOnce();
    final item = ChatItem(
      viewOnce: vo,
      clientMsgId: _uuid.v7(),
      senderId: me,
      content: MessageContent.attachment(kind, text: (caption?.trim().isEmpty ?? true) ? null : caption!.trim()),
      createdAt: DateTime.now(),
      state: DeliveryState.uploading,
      replyTo: _takeReply(),
      pending: PendingAttachment(kind: kind, bytes: bytes, filename: filename, durationMs: durationMs, quality: quality),
    );
    items.add(item);
    _notify();
    await _deliver(item);
  }

  /// Retrying reuses the same client_msg_id (and the already-uploaded attachment), so the
  /// server never stores a duplicate.
  /// Sends a Studio sticker/GIF (copied into this chat server-side).
  Future<String?> sendStudioItem(String itemId) async {
    try {
      final m = await api.sendStudioItem(conversation.id, itemId, _uuid.v7());
      _merge([m]);
      _notify();
      return null;
    } on ApiException catch (e) {
      return e.message;
    }
  }

  /// Shares a sticker pack or a creation (theme/wallpaper/sticker) into this chat.
  Future<String?> shareStudio({String? packId, String? itemId}) async {
    try {
      final m = await api.shareStudio(conversation.id, _uuid.v7(), packId: packId, itemId: itemId);
      _merge([m]);
      _notify();
      return null;
    } on ApiException catch (e) {
      return e.message;
    }
  }

  /// Opens a view-once message for this user (only once). Media bytes are fetched directly
  /// and never cached or saved on the device.
  Future<({MessageContent content, AttachmentInfo? attachment})> openViewOnce(ChatItem item) async {
    final r = await api.openViewOnce(conversation.id, item.seq!);
    item.message?.viewed = true;
    _notify();
    return r;
  }

  Future<void> retry(ChatItem item) async {
    item.state = item.pending != null && item.pending!.uploaded == null ? DeliveryState.uploading : DeliveryState.sending;
    _notify();
    await _deliver(item);
  }

  String? lastError;

  Future<void> _deliver(ChatItem item) async {
    // Texts go through the durable outbox: kept on the device until the server has them.
    final queued = item.pending == null && outbox != null && item.content.type == 'text';
    if (queued) {
      await outbox!.add(OutboxEntry(
          conversationId: conversation.id,
          clientMsgId: item.clientMsgId,
          text: item.content.text ?? '',
          createdAt: item.createdAt,
          replyToSeq: item.replyTo?.seq,
          viewOnce: item.viewOnce));
    }
    try {
      final p = item.pending;
      if (p != null && p.uploaded == null) {
        p.uploaded = p.resumable
            ? await api.uploadResumable(p.bytes,
                conversationId: conversation.id,
                kind: p.kind,
                quality: p.quality,
                filename: p.filename,
                durationMs: p.durationMs,
                resumeSessionId: p.sessionId,
                onSession: (id) => p.sessionId = id,
                onProgress: (v) => p.progress.value = v)
            : await api.upload(conversation.id, p.bytes, kind: p.kind, filename: p.filename, durationMs: p.durationMs);
        item.state = DeliveryState.sending;
        _notify();
      }
      final m = await api.send(conversation.id,
          clientMsgId: item.clientMsgId, content: item.content, replyToSeq: item.replyTo?.seq, attachmentId: p?.uploaded?.id, viewOnce: item.viewOnce);
      if (conversation.isRequest) conversation.myState = 'active';
      if (queued) unawaited(outbox!.remove(item.clientMsgId));
      _merge([m]);
      lastError = null;
    } on ApiException catch (e) {
      if (queued && e.isNetwork) {
        // Offline: stays queued (clock icon) and is sent automatically when back online.
        item.state = DeliveryState.sending;
        lastError = null;
        _notify();
        return;
      }
      if (queued) unawaited(outbox!.remove(item.clientMsgId));
      item.state = DeliveryState.failed;
      // Validation failures (bad file type, too large) won't succeed on retry: say why.
      lastError = e.isNetwork ? null : e.message;
    }
    _notify();
  }

  Future<void> _submitEdit(String text) async {
    final item = editing!;
    editing = null;
    _notify();
    final content = item.content.type == 'text' ? MessageContent.text(text) : MessageContent.attachment(item.content.type, text: text);
    try {
      _merge([await api.edit(conversation.id, item.seq!, content)]);
    } on ApiException catch (e) {
      lastError = e.message;
    }
    _notify();
  }

  Future<String?> deleteMessage(ChatItem item) async {
    if (item.seq == null) {
      items.remove(item); // never reached the server
      _notify();
      return null;
    }
    try {
      _merge([await api.deleteMessage(conversation.id, item.seq!)]);
      if (replyingTo == item) replyingTo = null;
      if (editing == item) editing = null;
      _notify();
      return null;
    } on ApiException catch (e) {
      return e.message;
    }
  }

  Future<String?> toggleReaction(ChatItem item, String emoji) async {
    if (item.seq == null) return null;
    final mine = item.reactions.any((r) => r.emoji == emoji && r.accountIds.contains(me));
    try {
      _merge([await api.react(conversation.id, item.seq!, emoji, add: !mine)]);
      _notify();
      return null;
    } on ApiException catch (e) {
      return e.message;
    }
  }

  bool canEdit(ChatItem i) =>
      i.senderId == me && i.seq != null && !i.isDeleted && !i.isSystem && i.content.type != 'voice' &&
      DateTime.now().difference(i.createdAt) < const Duration(hours: 24);

  bool canDelete(ChatItem i) =>
      !i.isDeleted && !i.isSystem && (i.senderId == me || (conversation.isGroup && conversation.iAmAdmin));

  Future<void> acceptRequest() async {
    conversation = await api.accept(conversation.id);
    _markRead();
    _notify();
  }

  // --- typing ---

  final Map<String, Timer> _typing = {};
  DateTime _lastTypingSent = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _typingIdle;

  /// Account ids currently typing (other people only).
  List<String> get typingAccounts => _typing.keys.toList();

  /// Called on every composer change. Sends "start" at most every 3 s while typing and
  /// "stop" after 4 s idle; the server never stores either.
  void onComposerChanged(String text) {
    if (conversation.isRequest || removed) return;
    if (text.trim().isEmpty) {
      stopTyping();
      return;
    }
    final now = DateTime.now();
    if (now.difference(_lastTypingSent) > const Duration(seconds: 3)) {
      _lastTypingSent = now;
      realtime.send({'type': 'typing', 'conversation_id': conversation.id, 'state': 'start'});
    }
    _typingIdle?.cancel();
    _typingIdle = Timer(const Duration(seconds: 4), stopTyping);
  }

  void stopTyping() {
    _typingIdle?.cancel();
    if (_lastTypingSent.millisecondsSinceEpoch == 0) return;
    _lastTypingSent = DateTime.fromMillisecondsSinceEpoch(0);
    realtime.send({'type': 'typing', 'conversation_id': conversation.id, 'state': 'stop'});
  }

  void _setTyping(String account, bool on) {
    _typing.remove(account)?.cancel();
    if (on) {
      _typing[account] = Timer(typingTimeout, () {
        _typing.remove(account);
        _notify();
      });
    }
    _notify();
  }

  // --- events ---

  void _onEvent(Map<String, dynamic> e) {
    if (e['conversation_id'] != conversation.id) return;
    switch (e['type']) {
      case 'message.opened':
        final seq = (e['seq'] as num).toInt();
        final it = items.where((i) => i.seq == seq).firstOrNull;
        if (it?.message != null) {
          if (e['account_id'] == me) {
            it!.message!.viewed = true;
          } else {
            it!.message!.opened = true;
          }
          _notify();
        }
      case 'message.new' || 'message.updated':
        final m = Message.fromJson(e['message'] as Map<String, dynamic>);
        if (m.rev > _cursor + 1 && !loadingInitial) {
          _catchUp(); // missed something (OFFLINE_SYNC F4)
          return;
        }
        _merge([m]);
        if (e['type'] == 'message.new' && m.senderId != me) {
          _setTyping(m.senderId, false);
          _ack();
          _markRead();
        }
        _notify();
      case 'delivery.update':
        conversation.member(e['account_id'] as String)?.deliveredSeq = (e['delivered_seq'] as num).toInt();
        _notify();
      case 'read.update':
        final m = conversation.member(e['account_id'] as String);
        if (m != null) {
          m.readSeq = (e['read_seq'] as num).toInt();
          if (m.readSeq > m.deliveredSeq) m.deliveredSeq = m.readSeq;
        }
        _notify();
      case 'typing':
        final who = e['account_id'] as String;
        if (who != me) _setTyping(who, e['state'] == 'start');
      case 'conversation.updated':
        _refreshConversation().then((_) => _notify());
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    stopTyping();
    for (final t in _typing.values) {
      t.cancel();
    }
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}
