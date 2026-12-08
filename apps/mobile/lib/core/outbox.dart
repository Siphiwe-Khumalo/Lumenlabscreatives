import 'dart:async';
import 'dart:convert';

import 'api_client.dart';
import 'local_cache.dart';
import 'models.dart';

/// A text message waiting for a connection.
class OutboxEntry {
  OutboxEntry({required this.conversationId, required this.clientMsgId, required this.text, required this.createdAt, this.replyToSeq, this.viewOnce = false});

  final String conversationId, clientMsgId, text;
  final DateTime createdAt;
  final int? replyToSeq;
  final bool viewOnce;

  Map<String, dynamic> toJson() => {
        'conversation_id': conversationId,
        'client_msg_id': clientMsgId,
        'text': text,
        'created_at': createdAt.toIso8601String(),
        'reply_to_seq': ?replyToSeq,
        if (viewOnce) 'view_once': true,
      };

  factory OutboxEntry.fromJson(Map<String, dynamic> j) => OutboxEntry(
        conversationId: j['conversation_id'] as String,
        clientMsgId: j['client_msg_id'] as String,
        text: j['text'] as String,
        createdAt: DateTime.parse(j['created_at'] as String),
        replyToSeq: (j['reply_to_seq'] as num?)?.toInt(),
        viewOnce: j['view_once'] == true,
      );
}

/// Durable outbox (Android/iOS): texts written offline are kept on the device and sent when the
/// connection returns, even after the app was closed. Sending reuses each message's
/// client_msg_id, so the server never stores a duplicate.
class Outbox {
  Outbox(this.api, {LocalCache? cache}) : _cache = cache ?? LocalCache.instance;

  final ApiClient api;
  final LocalCache _cache;
  List<OutboxEntry>? _entries;
  Future<void> _lock = Future.value();
  bool _flushing = false;

  /// Called with each message the outbox delivered (so open chats can update).
  void Function(Message m)? onSent;

  Future<List<OutboxEntry>> entries() async {
    if (_entries != null) return _entries!;
    try {
      final raw = await _cache.read('outbox');
      _entries = raw == null ? [] : [for (final e in jsonDecode(raw) as List) OutboxEntry.fromJson(e as Map<String, dynamic>)];
    } catch (_) {
      _entries = [];
    }
    return _entries!;
  }

  Future<void> _save() async {
    final list = await entries();
    await _cache.write('outbox', jsonEncode([for (final e in list) e.toJson()]));
  }

  Future<T> _serial<T>(Future<T> Function() fn) {
    final done = _lock.then((_) => fn());
    _lock = done.then((_) {}, onError: (_) {});
    return done;
  }

  Future<void> add(OutboxEntry e) => _serial(() async {
        final list = await entries();
        if (!list.any((x) => x.clientMsgId == e.clientMsgId)) list.add(e);
        await _save();
      });

  Future<void> remove(String clientMsgId) => _serial(() async {
        (await entries()).removeWhere((x) => x.clientMsgId == clientMsgId);
        await _save();
      });

  /// Forget everything (logout): queued texts must never be sent from another account.
  void reset() => _entries = [];

  Future<List<OutboxEntry>> forConversation(String id) async => [for (final e in await entries()) if (e.conversationId == id) e];

  /// Sends everything queued, oldest first. Stops at the first network failure; drops messages
  /// the server refuses (e.g. the chat no longer exists) so they don't block the queue.
  Future<void> flush() async {
    if (_flushing) return;
    _flushing = true;
    try {
      for (final e in List.of(await entries())) {
        try {
          final m = await api.send(e.conversationId,
              clientMsgId: e.clientMsgId, content: MessageContent.text(e.text), replyToSeq: e.replyToSeq, viewOnce: e.viewOnce);
          await remove(e.clientMsgId);
          onSent?.call(m);
        } on ApiException catch (err) {
          if (err.isNetwork) break;
          await remove(e.clientMsgId);
        }
      }
    } finally {
      _flushing = false;
    }
  }
}
