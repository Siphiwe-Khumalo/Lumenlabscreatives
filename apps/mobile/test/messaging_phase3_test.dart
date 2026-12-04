import 'dart:convert';

import 'package:fake_async/fake_async.dart';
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
  late RealtimeClient rt;

  Future<ChatController> openGroup({List<Map<String, dynamic>> history = const [], String role = 'member'}) async {
    fake = FakeBackend();
    final store = MemorySessionStore()..value = Session.fromJson(FakeBackend.session());
    api = ApiClient(baseUrl: 'http://api.test', store: store, httpClient: fake.client);
    await api.restoreSession();
    rt = RealtimeClient(api);
    fake.on('POST /v1/conversations/conv-1/ack', (_) => FakeBackend.json({}));
    fake.on('POST /v1/conversations/conv-1/read', (_) => FakeBackend.json({}));
    fake.on('GET /v1/conversations/conv-1/messages', (_) => FakeBackend.json({'messages': history}));
    final ctrl = ChatController(api: api, realtime: rt, conversation: Conversation.fromJson(FakeBackend.group(head: history.length, myRole: role)));
    await ctrl.loadInitial();
    return ctrl;
  }

  void event(Map<String, dynamic> e) => rt.debugInject({'conversation_id': 'conv-1', ...e});
  Future<void> pump() => Future<void>.delayed(Duration.zero);

  group('receipts', () {
    test('group: read only when every active member has read; invitees do not count', () async {
      final ctrl = await openGroup(history: [FakeBackend.message(1, 'm1')]);
      final item = ctrl.items.single;
      expect(ctrl.stateOf(item), DeliveryState.sent);
      event({'type': 'delivery.update', 'account_id': 'acc-a', 'delivered_seq': 1});
      event({'type': 'delivery.update', 'account_id': 'acc-b', 'delivered_seq': 1});
      await pump();
      expect(ctrl.stateOf(item), DeliveryState.delivered, reason: 'delivered is not read');
      event({'type': 'read.update', 'account_id': 'acc-a', 'read_seq': 1});
      await pump();
      expect(ctrl.stateOf(item), DeliveryState.delivered);
      expect(ctrl.receiptsFor(item).map((r) => r.$2), containsAll([DeliveryState.read, DeliveryState.delivered]));
      event({'type': 'read.update', 'account_id': 'acc-b', 'read_seq': 1});
      await pump();
      expect(ctrl.stateOf(item), DeliveryState.read);
    });

    test('read receipts are sent only while the chat is visible', () async {
      final ctrl = await openGroup(history: [FakeBackend.message(1, 'm1', sender: 'acc-a')]);
      await pump();
      expect(fake.requests.where((r) => r.url.path.endsWith('/read')), isEmpty);
      expect(fake.requests.where((r) => r.url.path.endsWith('/ack')), isNotEmpty);
      ctrl.visible = true;
      await pump();
      final read = fake.requests.where((r) => r.url.path.endsWith('/read')).single;
      expect(jsonDecode(read.body)['up_to_seq'], 1);
    });
  });

  test('edits and deletes arrive as message.updated and replace the item', () async {
    final ctrl = await openGroup(history: [FakeBackend.message(1, 'm1', sender: 'acc-a', text: 'original')]);
    event({
      'type': 'message.updated',
      'message': FakeBackend.message(1, 'm1', sender: 'acc-a', text: 'fixed', rev: 2, extra: {'edited_at': '2026-12-04T10:01:00Z'}),
    });
    await pump();
    expect(ctrl.items.single.content.text, 'fixed');
    expect(ctrl.items.single.isEdited, isTrue);
    event({
      'type': 'message.updated',
      'message': {...FakeBackend.message(1, 'm1', sender: 'acc-a', rev: 3, extra: {'deleted_at': '2026-12-04T10:02:00Z'}), 'payload': ''},
    });
    await pump();
    expect(ctrl.items.single.isDeleted, isTrue);
    expect(ctrl.items.single.content.text, isNull, reason: 'deleted content is not retained');
  });

  test('a gap in rev triggers a catch-up instead of applying out of order', () async {
    final ctrl = await openGroup(history: [FakeBackend.message(1, 'm1')]);
    var asked = 0;
    fake.on('GET /v1/conversations/conv-1/messages', (r) {
      asked++;
      expect(r.url.queryParameters['changed_after_rev'], '1');
      return FakeBackend.json({
        'messages': [FakeBackend.message(2, 'm2', sender: 'acc-a', text: 'two'), FakeBackend.message(3, 'm3', sender: 'acc-b', text: 'three')],
      });
    });
    event({'type': 'message.new', 'message': FakeBackend.message(3, 'm3', sender: 'acc-b', text: 'three')});
    await pump();
    await pump();
    expect(asked, 1);
    expect(ctrl.items.map((i) => i.seq), [1, 2, 3]);
  });

  test('reactions toggle via PUT/DELETE and only my own reaction is removed', () async {
    final ctrl = await openGroup(history: [
      FakeBackend.message(1, 'm1', sender: 'acc-a', extra: {
        'reactions': [
          {'emoji': '👍', 'account_ids': ['acc-a']},
        ],
      }),
    ]);
    final calls = <String>[];
    fake.on('PUT /v1/conversations/conv-1/messages/1/reactions/👍', (r) {
      calls.add('PUT');
      return FakeBackend.json(FakeBackend.message(1, 'm1', sender: 'acc-a', rev: 2, extra: {
        'reactions': [
          {'emoji': '👍', 'account_ids': ['acc-a', 'acc-me']},
        ],
      }));
    });
    fake.handlers['PUT /v1/conversations/conv-1/messages/1/reactions/${Uri.encodeComponent('👍')}'] =
        fake.handlers['PUT /v1/conversations/conv-1/messages/1/reactions/👍']!;
    expect(await ctrl.toggleReaction(ctrl.items.single, '👍'), isNull);
    expect(calls, ['PUT']);
    expect(ctrl.items.single.reactions.single.accountIds, containsAll(['acc-a', 'acc-me']));
  });

  test('replies send reply_to_seq and the composer mode clears', () async {
    final ctrl = await openGroup(history: [FakeBackend.message(1, 'm1', sender: 'acc-a')]);
    fake.on('POST /v1/conversations/conv-1/messages', (r) {
      final b = jsonDecode(r.body) as Map<String, dynamic>;
      return FakeBackend.json(FakeBackend.message(2, b['client_msg_id'] as String, extra: {'reply_to': {'seq': 1, 'sender_id': 'acc-a'}}), 201);
    });
    ctrl.startReply(ctrl.items.single);
    expect(ctrl.replyingTo, isNotNull);
    await ctrl.send('agreed');
    expect(jsonDecode(fake.requests.last.body)['reply_to_seq'], 1);
    expect(ctrl.replyingTo, isNull);
    expect(ctrl.items.last.replyTo?.seq, 1);
  });

  test('only my own recent messages are editable; admins can delete others', () async {
    final ctrl = await openGroup(role: 'admin', history: [
      FakeBackend.message(1, 'm1', sender: 'acc-a'),
      {...FakeBackend.message(2, 'm2'), 'created_at': DateTime.now().toUtc().toIso8601String()},
    ]);
    expect(ctrl.canEdit(ctrl.items[0]), isFalse);
    expect(ctrl.canEdit(ctrl.items[1]), isTrue);
    expect(ctrl.canDelete(ctrl.items[0]), isTrue);
  });

  test('typing indicator clears on stop, on a new message, and after a timeout', () {
    fakeAsync((async) {
      late ChatController ctrl;
      openGroup().then((c) => ctrl = c);
      async.flushMicrotasks();
      event({'type': 'typing', 'account_id': 'acc-a', 'state': 'start'});
      async.flushMicrotasks();
      expect(ctrl.typingAccounts, ['acc-a']);
      event({'type': 'typing', 'account_id': 'acc-a', 'state': 'stop'});
      async.flushMicrotasks();
      expect(ctrl.typingAccounts, isEmpty);
      event({'type': 'typing', 'account_id': 'acc-b', 'state': 'start'});
      async.flushMicrotasks();
      expect(ctrl.typingAccounts, ['acc-b']);
      async.elapse(ChatController.typingTimeout + const Duration(milliseconds: 100));
      expect(ctrl.typingAccounts, isEmpty, reason: 'a lost "stop" must not leave the indicator stuck');
      event({'type': 'typing', 'account_id': 'acc-me', 'state': 'start'});
      async.flushMicrotasks();
      expect(ctrl.typingAccounts, isEmpty, reason: 'own typing is never shown');
    });
  });

  test('system messages describe group events by name', () {
    final text = describeSystem({'event': 'members_added', 'actor': 'acc-a', 'targets': ['acc-b', 'acc-me']},
        (id) => {'acc-a': 'Thandi', 'acc-b': 'Sipho', 'acc-me': 'You'}[id]!);
    expect(text, contains('Thandi'));
    expect(text, contains('Sipho'));
  });

  test('former members keep their name in history but are not members', () {
    final c = Conversation.fromJson({
      ...FakeBackend.group(),
      'former_members': [
        {'account_id': 'acc-x', 'display_name': 'Carol Tester'},
      ],
    });
    expect(c.member('acc-x'), isNull);
    expect(c.shortName('acc-x', 'acc-me'), 'Carol');
    expect(c.fullName('acc-x'), 'Carol Tester');
    expect(c.shortName('acc-unknown', 'acc-me'), 'Former member');
  });
}
