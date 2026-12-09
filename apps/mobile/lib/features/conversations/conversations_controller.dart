import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/api_client.dart';
import '../../core/models.dart';
import '../../core/realtime_client.dart';

/// The conversation list. Applies real-time events and re-syncs after every reconnect.
class ConversationsController extends ChangeNotifier {
  /// Someone was blocked or unblocked: screens that show it rebuild.
  void notifyBlocksChanged() => notifyListeners();

  ConversationsController(this.api, this.realtime) {
    _subs.add(realtime.events.listen(_onEvent));
    _subs.add(realtime.onConnected.listen((_) => load()));
  }

  final ApiClient api;
  final RealtimeClient realtime;
  final _subs = <StreamSubscription<dynamic>>[];

  List<Conversation> items = [];
  bool loading = false;
  ApiException? error;

  /// The conversation currently open on screen (its controller acks instead of us).
  String? openConversationId;

  Future<void> load() async {
    loading = true;
    notifyListeners();
    try {
      items = await api.conversations();
      error = null;
      for (final c in items) {
        _ackIfNeeded(c);
      }
    } on ApiException catch (e) {
      error = e;
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Conversation? byId(String id) {
    for (final c in items) {
      if (c.id == id) return c;
    }
    return null;
  }

  void upsert(Conversation c) {
    items = [c, ...items.where((x) => x.id != c.id)]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    notifyListeners();
  }

  void remove(String id) {
    items = items.where((c) => c.id != id).toList();
    notifyListeners();
  }

  /// Called when the open chat is closed: everything visible there has been read.
  void markReadLocally(String id) {
    final c = byId(id);
    if (c == null || c.unreadCount == 0) return;
    c.unreadCount = 0;
    notifyListeners();
  }

  /// "Delivered" means this device has received the message.
  void _ackIfNeeded(Conversation c) {
    final me = api.session?.accountId;
    final mine = c.members.where((m) => m.accountId == me).firstOrNull;
    if (mine != null && c.headSeq > mine.deliveredSeq && c.id != openConversationId) {
      mine.deliveredSeq = c.headSeq;
      api.ack(c.id, c.headSeq).catchError((_) {});
    }
  }

  void _onEvent(Map<String, dynamic> e) {
    final id = e['conversation_id'] as String?;
    if (id == null) return;
    final c = byId(id);
    switch (e['type']) {
      case 'message.new':
        if (c == null) {
          load(); // new conversation (e.g. incoming message request)
          return;
        }
        final m = Message.fromJson(e['message'] as Map<String, dynamic>);
        if (m.seq > c.headSeq) {
          c.headSeq = m.seq;
          c.lastMessage = m;
          c.updatedAt = m.createdAt;
          final me = api.session?.accountId;
          if (m.senderId != me && m.type != 'system' && id != openConversationId) c.unreadCount++;
          _ackIfNeeded(c);
          upsert(c);
        }
      case 'delivery.update':
        if (c == null) return;
        for (final m in c.members) {
          if (m.accountId == e['account_id']) m.deliveredSeq = (e['delivered_seq'] as num).toInt();
        }
        notifyListeners();
      case 'message.updated':
        final m = Message.fromJson(e['message'] as Map<String, dynamic>);
        if (c != null && c.lastMessage?.seq == m.seq) {
          c.lastMessage = m;
          notifyListeners();
        }
      case 'read.update':
        if (c == null) return;
        final seq = (e['read_seq'] as num).toInt();
        for (final m in c.members) {
          if (m.accountId == e['account_id'] && seq > m.readSeq) m.readSeq = seq;
        }
        if (e['account_id'] == api.session?.accountId) {
          c.myReadSeq = seq;
          if (seq >= c.headSeq) c.unreadCount = 0;
        }
        notifyListeners();
      case 'conversation.updated':
        api.conversation(id).then(upsert).catchError((Object err) {
          if (err is ApiException && err.status == 404) remove(id);
        });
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
