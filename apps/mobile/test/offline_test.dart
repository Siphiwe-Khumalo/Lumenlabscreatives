import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pingo/core/api_client.dart';
import 'package:pingo/core/local_cache.dart';
import 'package:pingo/core/models.dart';
import 'package:pingo/core/outbox.dart';
import 'package:pingo/core/session_store.dart';

class MemoryCache extends LocalCache {
  final files = <String, String>{};
  @override
  Future<String?> read(String key) async => files[key];
  @override
  Future<void> write(String key, String value) async => files[key] = value;
  @override
  Future<void> delete(String key) async => files.remove(key);
  @override
  Future<void> clear() async => files.clear();
}

void main() {
  const conv = '01900000-0000-7000-8000-0000000000aa';
  var online = true;
  final sent = <String>[];

  Map<String, dynamic> msg(int seq, String clientId, String text) => {
        'conversation_id': conv,
        'seq': seq,
        'rev': seq,
        'client_msg_id': clientId,
        'sender_id': 'me',
        'type': 'user',
        'envelope': 'plain-v0',
        'payload': base64Encode(utf8.encode(jsonEncode({'v': 1, 'type': 'text', 'text': text}))),
        'created_at': '2026-12-08T10:00:00Z',
        'reactions': [],
      };

  ApiClient api(MemoryCache cache) {
    final client = MockClient((req) async {
      if (!online) throw http.ClientException('offline');
      if (req.url.path == '/v1/conversations') {
        return http.Response(jsonEncode({'conversations': []}), 200, headers: {'content-type': 'application/json'});
      }
      if (req.method == 'GET' && req.url.path.endsWith('/messages')) {
        return http.Response(jsonEncode({'messages': [msg(1, 'c1', 'hello')]}), 200, headers: {'content-type': 'application/json'});
      }
      if (req.method == 'POST' && req.url.path.endsWith('/messages')) {
        final b = jsonDecode(req.body) as Map<String, dynamic>;
        sent.add(b['client_msg_id'] as String);
        return http.Response(jsonEncode(msg(2, b['client_msg_id'] as String, 'queued text')), 201, headers: {'content-type': 'application/json'});
      }
      return http.Response('{}', 404);
    });
    final a = ApiClient(baseUrl: 'http://api.test', store: MemorySessionStore(), httpClient: client)..offlineCache = cache;
    a.session = Session(accountId: 'me', deviceId: 'd', accessToken: 't', refreshToken: 'r');
    return a;
  }

  setUp(() {
    online = true;
    sent.clear();
  });

  test('chat list and messages are readable offline after one online load', () async {
    final cache = MemoryCache();
    final a = api(cache);
    await a.conversations();
    final online1 = await a.latestMessages(conv, beforeSeq: 10);
    expect(online1.single.content.text, 'hello');
    online = false;
    final b = api(cache); // app restarted, no connection
    expect(await b.conversations(), isEmpty);
    expect((await b.latestMessages(conv, beforeSeq: 10)).single.content.text, 'hello');
    expect(b.offline, isTrue);
    // Never cached → offline error surfaces.
    expect(() => b.latestMessages('01900000-0000-7000-8000-0000000000bb', beforeSeq: 1), throwsA(isA<ApiException>()));
  });

  test('outbox keeps texts across restarts and sends them once when back online', () async {
    final cache = MemoryCache();
    online = false;
    final box = Outbox(api(cache), cache: cache);
    await box.add(OutboxEntry(conversationId: conv, clientMsgId: 'q1', text: 'queued text', createdAt: DateTime.now()));
    await box.flush(); // offline: stays queued
    expect(sent, isEmpty);
    expect(await box.forConversation(conv), hasLength(1));

    online = true;
    final restarted = Outbox(api(cache), cache: cache); // app was closed and reopened
    final delivered = <Message>[];
    restarted.onSent = delivered.add;
    await restarted.flush();
    expect(sent, ['q1']);
    expect(delivered.single.clientMsgId, 'q1');
    expect(await restarted.forConversation(conv), isEmpty);
    await restarted.flush();
    expect(sent, ['q1']); // not sent twice
  });
}
