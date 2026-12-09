import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:pingo/app.dart';
import 'package:pingo/core/api_client.dart';
import 'package:pingo/core/models.dart';
import 'package:pingo/core/realtime_client.dart';
import 'package:pingo/core/session_store.dart';
import 'package:pingo/features/home/home_shell.dart';

import 'fake_backend.dart';

class _InertRealtime extends RealtimeClient {
  _InertRealtime(super.api);

  @override
  void start() {}
}

Map<String, dynamic> _status(String id, String author, {bool viewed = false}) => {
      'id': id,
      'author_id': author,
      'kind': 'text',
      'body': 'hello',
      'background': 1,
      'created_at': '2026-12-07T08:00:00Z',
      'expires_at': '2026-12-08T08:00:00Z',
      'viewed': viewed,
    };

void main() {
  testWidgets('home shows the stories strip with real feed data and the pill navigation', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final fake = FakeBackend()
      ..on('GET /v1/me', (_) => FakeBackend.json({'id': 'acc-me', 'username': 'me', 'display_name': 'Rethabile M', 'bio': ''}))
      ..on('GET /v1/conversations', (_) => FakeBackend.json({'conversations': [FakeBackend.conversation(head: 0)]}))
      ..on('GET /v1/presence', (_) => FakeBackend.json({'online': ['acc-peer']}))
      ..on('GET /v1/status', (_) => FakeBackend.json({
            'groups': [
              {
                'author': {'id': 'acc-peer', 'username': 'thandi', 'display_name': 'Thandi', 'bio': ''},
                'muted': false,
                'all_viewed': false,
                'latest_at': '2026-12-07T08:00:00Z',
                'statuses': [_status('s1', 'acc-peer')],
              },
            ],
          }));
    final store = MemorySessionStore()..value = Session.fromJson(FakeBackend.session());
    final api = ApiClient(baseUrl: 'http://api.test', store: store, httpClient: fake.client);
    final services = AppServices(api: api, realtime: _InertRealtime(api));
    await tester.pumpWidget(PingoApp(services: services));
    await tester.pumpAndSettle();
    await services.status.load();
    await services.presence.load();
    await tester.pumpAndSettle();

    expect(find.text('Hey, Rethabile'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'^Create a story')), findsOneWidget);
    expect(find.text('Thandi'), findsWidgets); // chat row
    expect(find.bySemanticsLabel(RegExp(r'^Thandi, new story')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'^Thandi\. Online\.')), findsOneWidget, reason: 'online contact gets the presence dot');
    expect(find.byType(PillNav), findsOneWidget);

    // Filter chips: "Requests" shows only requests (none here).
    final requests = find.bySemanticsLabel(RegExp(r'^Requests'));
    await tester.ensureVisible(requests);
    await tester.pumpAndSettle();
    await tester.tap(requests);
    await tester.pumpAndSettle();
    expect(find.text('Nothing here right now.'), findsOneWidget);

    // Navigation: switch to the Status tab.
    await tester.tap(find.bySemanticsLabel('Status'));
    await tester.pumpAndSettle();
    expect(find.text('My status'), findsOneWidget);
    expect(find.text('Recent updates'.toUpperCase()), findsOneWidget);
  });

  test('status replies carry a reference to the status and survive encode/decode', () {
    const c = MessageContent.text('Love it', statusRef: {'id': 's1', 'kind': 'image', 'preview': 'Photo', 'reaction': '❤️'});
    final d = MessageContent.decode(c.encode());
    expect(d.text, 'Love it');
    expect(d.statusRef?['id'], 's1');
    expect(d.statusRef?['reaction'], '❤️');
  });

  test('resumable upload asks for the resume offset after a failed chunk and does not resend received bytes', () async {
    final fake = FakeBackend();
    final store = MemorySessionStore()..value = Session.fromJson(FakeBackend.session());
    final api = ApiClient(baseUrl: 'http://api.test', store: store, httpClient: fake.client);
    await api.restoreSession();
    final data = Uint8List(10 * 1024 * 1024); // 3 chunks of ≤ 4 MiB
    var received = 0;
    var failOnce = true;
    final offsets = <int>[];
    fake.on('POST /v1/uploads', (_) => FakeBackend.json({'id': 'up1', 'received_bytes': 0}, 201));
    fake.on('GET /v1/uploads/up1', (_) => FakeBackend.json({'id': 'up1', 'received_bytes': received}));
    fake.on('PUT /v1/uploads/up1', (http.Request r) {
      final off = int.parse(r.headers['Upload-Offset']!);
      offsets.add(off);
      if (off == 4 * 1024 * 1024 && failOnce) {
        failOnce = false;
        received = off + 1024 * 1024; // part of the chunk arrived before the connection dropped
        return FakeBackend.json({'code': 'internal', 'detail': 'connection reset'}, 502);
      }
      received = off + r.bodyBytes.length;
      return FakeBackend.json({'received_bytes': received});
    });
    fake.on('POST /v1/uploads/up1/complete',
        (_) => FakeBackend.json({'id': 'att1', 'kind': 'video', 'mime': 'video/mp4', 'size_bytes': data.length, 'has_low': true}, 201));
    final progress = <double>[];
    final info = await api.uploadResumable(data, conversationId: 'conv-1', kind: 'video', onProgress: progress.add);
    expect(info.id, 'att1');
    expect(info.hasLow, isTrue);
    expect(offsets, [0, 4 * 1024 * 1024, 5 * 1024 * 1024, 9 * 1024 * 1024]);
    expect(progress.last, 1.0);
    expect(jsonDecode(fake.requests.first.body)['size_bytes'], data.length);
  });
}
