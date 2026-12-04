import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../core/api_client.dart';
import '../../core/models.dart';
import '../../core/realtime_client.dart';

enum DeliveryState { sending, failed, sent, delivered }

/// A message as displayed: either confirmed by the server (has seq) or a local pending send.
class ChatItem {
  ChatItem({required this.clientMsgId, required this.senderId, required this.content, required this.createdAt, this.seq, this.state = DeliveryState.sent});

  final String clientMsgId, senderId;
  final MessageContent content;
  DateTime createdAt;
  int? seq;
  DeliveryState state;

  factory ChatItem.fromMessage(Message m) =>
      ChatItem(clientMsgId: m.clientMsgId, senderId: m.senderId, content: m.content, createdAt: m.createdAt, seq: m.seq);
}

/// One open conversation: history paging, optimistic idempotent sends, live updates.
/// Pending sends are in memory only for now — durable offline queueing is Phase 5 (OFFLINE_SYNC).
class ChatController extends ChangeNotifier {
  ChatController({required this.api, required this.realtime, required this.conversation}) {
    _subs.add(realtime.events.listen(_onEvent));
    _subs.add(realtime.onConnected.listen((_) => _catchUp()));
  }

  final ApiClient api;
  final RealtimeClient realtime;
  Conversation conversation;
  final _subs = <StreamSubscription<dynamic>>[];
  static const _uuid = Uuid();
  static const pageSize = 50;

  /// Ascending by seq; pending sends at the end in compose order.
  final List<ChatItem> items = [];
  bool loadingInitial = true;
  bool loadingOlder = false;
  bool hasOlder = true;
  ApiException? error;

  String get me => api.session!.accountId;
  int get _lastSeq => items.where((i) => i.seq != null).fold(0, (a, i) => i.seq! > a ? i.seq! : a);

  int get peerDeliveredSeq {
    var best = 0;
    for (final m in conversation.members) {
      if (m.accountId != me && m.deliveredSeq > best) best = m.deliveredSeq;
    }
    return best;
  }

  DeliveryState stateOf(ChatItem i) {
    if (i.seq == null) return i.state;
    return i.seq! <= peerDeliveredSeq ? DeliveryState.delivered : DeliveryState.sent;
  }

  Future<void> loadInitial() async {
    try {
      final page = await api.messages(conversation.id, beforeSeq: conversation.headSeq + 1, limit: pageSize);
      _merge(page);
      hasOlder = page.length == pageSize;
      error = null;
      _ack();
    } on ApiException catch (e) {
      error = e;
    } finally {
      loadingInitial = false;
      notifyListeners();
    }
  }

  Future<void> loadOlder() async {
    if (loadingOlder || !hasOlder) return;
    final first = items.where((i) => i.seq != null).map((i) => i.seq!).fold<int?>(null, (a, s) => a == null || s < a ? s : a);
    if (first == null || first <= 1) {
      hasOlder = false;
      return;
    }
    loadingOlder = true;
    notifyListeners();
    try {
      final page = await api.messages(conversation.id, beforeSeq: first, limit: pageSize);
      _merge(page);
      hasOlder = page.length == pageSize;
    } on ApiException catch (e) {
      error = e;
    } finally {
      loadingOlder = false;
      notifyListeners();
    }
  }

  Future<void> _catchUp() async {
    try {
      while (true) {
        final page = await api.messages(conversation.id, afterSeq: _lastSeq, limit: 200);
        _merge(page);
        if (page.length < 200) break;
      }
      conversation = await api.conversation(conversation.id);
      _ack();
      notifyListeners();
    } on ApiException {
      // Next reconnect retries.
    }
  }

  /// Merge server messages, de-duplicating by client_msg_id (covers optimistic sends,
  /// WebSocket echoes and REST responses arriving in any order).
  void _merge(Iterable<Message> msgs) {
    for (final m in msgs) {
      final existing = items.where((i) => i.clientMsgId == m.clientMsgId && i.senderId == m.senderId).firstOrNull;
      if (existing != null) {
        existing
          ..seq = m.seq
          ..createdAt = m.createdAt
          ..state = DeliveryState.sent;
      } else {
        items.add(ChatItem.fromMessage(m));
      }
    }
    items.sort((a, b) {
      if (a.seq != null && b.seq != null) return a.seq!.compareTo(b.seq!);
      if (a.seq == null && b.seq == null) return a.createdAt.compareTo(b.createdAt);
      return a.seq == null ? 1 : -1; // pending after confirmed
    });
  }

  void _ack() {
    final last = _lastSeq;
    if (last > 0) api.ack(conversation.id, last).catchError((_) {});
  }

  Future<void> send(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    final item = ChatItem(
      clientMsgId: _uuid.v7(),
      senderId: me,
      content: MessageContent.text(trimmed),
      createdAt: DateTime.now(),
      state: DeliveryState.sending,
    );
    items.add(item);
    notifyListeners();
    await _deliver(item);
  }

  /// Retrying reuses the same client_msg_id, so the server never stores a duplicate.
  Future<void> retry(ChatItem item) async {
    item.state = DeliveryState.sending;
    notifyListeners();
    await _deliver(item);
  }

  Future<void> _deliver(ChatItem item) async {
    try {
      final m = await api.send(conversation.id, clientMsgId: item.clientMsgId, content: item.content);
      if (conversation.isRequest) conversation.myState = 'active';
      _merge([m]);
    } on ApiException {
      item.state = DeliveryState.failed;
    }
    notifyListeners();
  }

  Future<void> acceptRequest() async {
    conversation = await api.accept(conversation.id);
    notifyListeners();
  }

  void _onEvent(Map<String, dynamic> e) {
    if (e['conversation_id'] != conversation.id) return;
    switch (e['type']) {
      case 'message.new':
        final m = Message.fromJson(e['message'] as Map<String, dynamic>);
        if (m.seq > _lastSeq + 1) {
          _catchUp(); // gap → fetch the missing range (OFFLINE_SYNC F4)
          return;
        }
        _merge([m]);
        if (m.senderId != me) _ack();
        notifyListeners();
      case 'delivery.update':
        for (final mem in conversation.members) {
          if (mem.accountId == e['account_id']) mem.deliveredSeq = (e['delivered_seq'] as num).toInt();
        }
        notifyListeners();
      case 'conversation.updated':
        api.conversation(conversation.id).then((c) {
          conversation = c;
          notifyListeners();
        }).catchError((_) {});
    }
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}
