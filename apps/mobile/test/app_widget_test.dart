import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pingo/app.dart';
import 'package:pingo/core/api_client.dart';
import 'package:pingo/core/realtime_client.dart';
import 'package:pingo/core/session_store.dart';

import 'fake_backend.dart';

void main() {
  testWidgets('signed-out users see the welcome screen; registration leads to an empty chat list', (tester) async {
    final fake = FakeBackend()
      ..on('GET /v1/usernames/thandi_z/availability', (_) => FakeBackend.json({'available': true}))
      ..on('POST /v1/accounts', (_) => FakeBackend.json({'account_id': 'acc-me', 'status': 'pending_verification', 'email': 't•••@example.test'}, 201))
      ..on('POST /v1/email/verify', (r) {
        final b = jsonDecode(r.body) as Map;
        return b['code'] == '123456' && b['email'] == 'thandi@example.test'
            ? FakeBackend.json(FakeBackend.session(), 200)
            : FakeBackend.json({'code': 'invalid_code', 'detail': 'That code is incorrect or has expired'}, 422);
      })
      ..on('GET /v1/me', (_) => FakeBackend.json({'id': 'acc-me', 'username': 'thandi_z', 'display_name': 'Thandi', 'bio': ''}))
      ..on('GET /v1/conversations', (_) => FakeBackend.json({'conversations': []}));
    final api = ApiClient(baseUrl: 'http://api.test', store: MemorySessionStore(), httpClient: fake.client);
    final services = AppServices(api: api, realtime: _InertRealtime(api));

    await tester.pumpWidget(PingoApp(services: services));
    await tester.pumpAndSettle();
    expect(find.text('Stay close. Stay connected.'), findsOneWidget);

    await tester.tap(find.text('Create account'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('register.email')), 'thandi@example.test');
    await tester.enterText(find.byKey(const Key('register.username')), 'thandi_z');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.enterText(find.byKey(const Key('register.displayName')), 'Thandi');
    await tester.enterText(find.byKey(const Key('register.password')), 'a good password');
    await tester.tap(find.byKey(const Key('register.submit')));
    await tester.pumpAndSettle();

    // Pending until the emailed code is entered; a wrong code is rejected.
    expect(find.text('Check your email'), findsOneWidget);
    expect(find.textContaining('t•••@example.test'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('verify.code')), '000000');
    await tester.tap(find.byKey(const Key('verify.submit')));
    await tester.pumpAndSettle();
    expect(find.textContaining('incorrect or has expired'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('verify.code')), '123456');
    await tester.tap(find.byKey(const Key('verify.submit')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('home.filter')), findsOneWidget);
    expect(find.text('No conversations yet'), findsOneWidget);
    await services.realtime.stop();
  });

  testWidgets('registration form validates usernames before calling the server', (tester) async {
    final fake = FakeBackend();
    final api = ApiClient(baseUrl: 'http://api.test', store: MemorySessionStore(), httpClient: fake.client);
    await tester.pumpWidget(PingoApp(services: AppServices(api: api, realtime: _InertRealtime(api))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create account'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('register.username')), 'a..b');
    await tester.tap(find.byKey(const Key('register.submit')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Dots'), findsOneWidget);
    expect(fake.requests.where((r) => r.url.path == '/v1/accounts'), isEmpty);
  });
}

/// Widget tests don't open sockets; real-time behaviour is covered by the Go
/// integration tests and the browser end-to-end test.
class _InertRealtime extends RealtimeClient {
  _InertRealtime(super.api);

  @override
  void start() {}
}
