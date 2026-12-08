import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:pingo/core/api_client.dart';
import 'package:pingo/core/models.dart';
import 'package:pingo/core/session_store.dart';
import 'package:pingo/features/auth/auth_screens.dart';

import 'fake_backend.dart';

void main() {
  group('MessageContent', () {
    test('round-trips text', () {
      const c = MessageContent.text('Sawubona 👋');
      expect(MessageContent.decode(c.encode()).text, 'Sawubona 👋');
    });
    test('unknown types and garbage degrade gracefully', () {
      expect(MessageContent.decode(utf8.encode('{"v":1,"type":"hologram"}')).preview, contains('Unsupported'));
      expect(MessageContent.decode([0xff, 0x00]).preview, 'Message could not be read');
    });
  });

  group('validateUsername (client mirror of server rules)', () {
    test('accepts and rejects like the server', () {
      for (final ok in ['abc', 'lerato.m', 'a_b_c']) {
        expect(validateUsername(ok), isNull, reason: ok);
      }
      for (final bad in ['ab', '.abc', 'abc.', 'a..b', 'ab-c', 'lérato', 'x' * 31]) {
        expect(validateUsername(bad), isNotNull, reason: bad);
      }
    });
  });

  group('ApiClient', () {
    late FakeBackend fake;
    late MemorySessionStore store;
    late ApiClient api;

    setUp(() {
      fake = FakeBackend();
      store = MemorySessionStore();
      api = ApiClient(baseUrl: 'http://api.test', store: store, httpClient: fake.client);
    });

    test('login stores the session securely and sends bearer token afterwards', () async {
      fake.on('POST /v1/sessions', (_) => FakeBackend.json(FakeBackend.session()));
      fake.on('GET /v1/me', (r) => r.headers['Authorization'] == 'Bearer access-1'
          ? FakeBackend.json({'id': 'acc-me', 'username': 'me', 'display_name': 'Me', 'bio': ''})
          : FakeBackend.json({'code': 'unauthenticated'}, 401));
      await api.login(username: 'me', password: 'password1');
      expect(store.value?.accessToken, 'access-1');
      expect((await api.me()).username, 'me');
    });

    test('refreshes once on 401 and retries the request', () async {
      store.value = Session.fromJson(FakeBackend.session('old'));
      await api.restoreSession();
      var refreshCalls = 0;
      fake.on('POST /v1/sessions/refresh', (r) {
        refreshCalls++;
        expect(jsonDecode(r.body)['refresh_token'], 'refresh-old');
        return FakeBackend.json(FakeBackend.session('new'));
      });
      fake.on('GET /v1/me', (r) => r.headers['Authorization'] == 'Bearer access-new'
          ? FakeBackend.json({'id': 'acc-me', 'username': 'me', 'display_name': 'Me', 'bio': ''})
          : FakeBackend.json({'code': 'unauthenticated'}, 401));
      // Two concurrent requests share one refresh.
      await Future.wait([api.me(), api.me()]);
      expect(refreshCalls, 1);
      expect(store.value?.refreshToken, 'refresh-new');
    });

    test('rejected refresh clears the session and signals expiry', () async {
      store.value = Session.fromJson(FakeBackend.session('old'));
      await api.restoreSession();
      var expired = false;
      api.onSessionExpired = () => expired = true;
      fake.on('POST /v1/sessions/refresh', (_) => FakeBackend.json({'code': 'unauthenticated'}, 401));
      fake.on('GET /v1/me', (_) => FakeBackend.json({'code': 'unauthenticated', 'detail': 'expired'}, 401));
      await expectLater(api.me(), throwsA(isA<ApiException>().having((e) => e.status, 'status', 401)));
      expect(expired, isTrue);
      expect(store.value, isNull);
    });

    test('maps problem documents and network failures', () async {
      fake.on('POST /v1/accounts', (_) => FakeBackend.json({'code': 'username_taken', 'detail': 'That username is already taken'}, 409));
      await expectLater(
        api.register(email: 'x@example.test', username: 'x', password: 'password1', displayName: 'X'),
        throwsA(isA<ApiException>().having((e) => e.code, 'code', 'username_taken')),
      );
      final offline = ApiClient(baseUrl: 'http://api.test', store: store,
          httpClient: _Throwing());
      await expectLater(offline.usernameAvailable('abc'), throwsA(isA<ApiException>().having((e) => e.isNetwork, 'isNetwork', true)));
    });
  });
}

class _Throwing extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) => Future.error(Exception('socket closed'));
}
