import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pingo/core/api_client.dart';
import 'package:pingo/core/models.dart';
import 'package:pingo/core/realtime_client.dart';
import 'package:pingo/core/session_store.dart';
import 'package:pingo/features/chat/chat_controller.dart';

import 'fake_backend.dart';

void main() {
  late FakeBackend fake;
  late ApiClient api;
  late ChatController ctrl;

  setUp(() async {
    fake = FakeBackend();
    final store = MemorySessionStore()..value = Session.fromJson(FakeBackend.session());
    api = ApiClient(baseUrl: 'http://api.test', store: store, httpClient: fake.client);
    await api.restoreSession();
    fake.on('POST /v1/conversations/conv-1/ack', (_) => FakeBackend.json({'delivered_seq': 1}));
    ctrl = ChatController(
      api: api,
      realtime: RealtimeClient(api),
      conversation: Conversation.fromJson(FakeBackend.conversation(head: 1, peerDelivered: 1)),
    );
  });

  test('loads history and marks delivered by peer cursor', () async {
    fake.on('GET /v1/conversations/conv-1/messages', (_) => FakeBackend.json({'messages': [FakeBackend.message(1, 'm1')]}));
    await ctrl.loadInitial();
    expect(ctrl.items.single.seq, 1);
    expect(ctrl.stateOf(ctrl.items.single), DeliveryState.delivered);
  });

  test('failed send can be retried with the SAME client_msg_id (idempotent)', () async {
    fake.on('GET /v1/conversations/conv-1/messages', (_) => FakeBackend.json({'messages': []}));
    await ctrl.loadInitial();
    final sentIds = <String>[];
    var fail = true;
    fake.on('POST /v1/conversations/conv-1/messages', (r) {
      final id = jsonDecode(r.body)['client_msg_id'] as String;
      sentIds.add(id);
      if (fail) return FakeBackend.json({'code': 'internal', 'detail': 'boom'}, 500);
      return FakeBackend.json(FakeBackend.message(2, id, text: 'hello'), 201);
    });

    await ctrl.send('hello');
    expect(ctrl.items.single.state, DeliveryState.failed);

    fail = false;
    await ctrl.retry(ctrl.items.single);
    expect(sentIds, hasLength(2));
    expect(sentIds[0], sentIds[1]);
    expect(ctrl.items.single.seq, 2);
    expect(ctrl.stateOf(ctrl.items.single), DeliveryState.sent);
    // Payload is plain-v0 JSON content, decodable by the recipient.
    final body = jsonDecode(fake.requests.last.body);
    expect(body['envelope'], 'plain-v0');
    expect(MessageContent.decode(base64Decode(body['payload'] as String)).text, 'hello');
  });

  test('ignores blank messages', () async {
    await ctrl.send('   ');
    expect(ctrl.items, isEmpty);
  });
}
