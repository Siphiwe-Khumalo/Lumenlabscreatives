import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'models.dart';
import 'session_store.dart';

/// An API error (RFC 9457 problem document) or a network failure (status 0).
class ApiException implements Exception {
  ApiException(this.status, this.code, this.message);

  final int status;
  final String code;
  final String message;

  bool get isNetwork => status == 0;

  @override
  String toString() => 'ApiException($status, $code): $message';
}

/// HTTP client for pingod. Attaches the access token and transparently refreshes it once
/// on 401. Concurrent requests share a single in-flight refresh.
class ApiClient {
  ApiClient({required this.baseUrl, required this.store, http.Client? httpClient, this.platform = 'unknown'})
      : _http = httpClient ?? http.Client();

  final String baseUrl;
  final SessionStore store;
  final String platform;
  final http.Client _http;

  Session? session;
  Future<bool>? _refreshing;

  /// Called when the session can no longer be refreshed (user must sign in again).
  void Function()? onSessionExpired;

  static const _timeout = Duration(seconds: 20);

  Future<dynamic> _send(String method, String path, {Object? body, bool auth = true, bool retry = true}) async {
    final headers = {'Content-Type': 'application/json'};
    if (auth && session != null) headers['Authorization'] = 'Bearer ${session!.accessToken}';
    final req = http.Request(method, Uri.parse('$baseUrl$path'))..headers.addAll(headers);
    if (body != null) req.body = jsonEncode(body);
    http.Response res;
    try {
      res = await http.Response.fromStream(await _http.send(req).timeout(_timeout));
    } on TimeoutException {
      throw ApiException(0, 'timeout', 'The server took too long to respond');
    } catch (_) {
      throw ApiException(0, 'network', 'No connection to Pingo');
    }
    if (res.statusCode == 401 && auth && retry && session != null) {
      if (await refresh()) return _send(method, path, body: body, auth: auth, retry: false);
    }
    final decoded = res.body.isEmpty ? null : jsonDecode(utf8.decode(res.bodyBytes));
    if (res.statusCode >= 400) {
      final m = decoded is Map<String, dynamic> ? decoded : const <String, dynamic>{};
      throw ApiException(res.statusCode, (m['code'] ?? 'error').toString(), (m['detail'] ?? 'Something went wrong').toString());
    }
    return decoded;
  }

  /// Rotates tokens. Returns false (and signs out) if the refresh token is rejected.
  Future<bool> refresh() {
    return _refreshing ??= () async {
      try {
        final s = session;
        if (s == null) return false;
        final j = await _send('POST', '/v1/sessions/refresh', body: {'refresh_token': s.refreshToken}, auth: false);
        await _setSession(Session.fromJson(j as Map<String, dynamic>));
        return true;
      } on ApiException catch (e) {
        if (e.status == 401) {
          await clearSession();
          onSessionExpired?.call();
        }
        return false;
      } finally {
        _refreshing = null;
      }
    }();
  }

  Future<void> _setSession(Session s) async {
    session = s;
    await store.save(s);
  }

  Future<void> clearSession() async {
    session = null;
    await store.clear();
  }

  Future<bool> restoreSession() async {
    session = await store.load();
    return session != null;
  }

  // --- Identity ---

  Future<bool> usernameAvailable(String username) async {
    final j = await _send('GET', '/v1/usernames/${Uri.encodeComponent(username)}/availability', auth: false);
    return (j as Map)['available'] == true;
  }

  Future<void> register({required String username, required String password, required String displayName}) async {
    final j = await _send('POST', '/v1/accounts',
        body: {'username': username, 'password': password, 'display_name': displayName, 'platform': platform}, auth: false);
    await _setSession(Session.fromJson(j as Map<String, dynamic>));
  }

  Future<void> login({required String username, required String password}) async {
    final j = await _send('POST', '/v1/sessions',
        body: {'username': username, 'password': password, 'platform': platform}, auth: false);
    await _setSession(Session.fromJson(j as Map<String, dynamic>));
  }

  Future<void> logout() async {
    try {
      await _send('DELETE', '/v1/sessions/current', retry: false);
    } on ApiException {
      // Best effort: the local session is cleared regardless.
    }
    await clearSession();
  }

  Future<Profile> me() async => Profile.fromJson(await _send('GET', '/v1/me') as Map<String, dynamic>);

  Future<Profile> updateProfile({String? displayName, String? bio}) async => Profile.fromJson(await _send('PATCH', '/v1/me',
      body: {'display_name': ?displayName, 'bio': ?bio}) as Map<String, dynamic>);

  Future<Profile> user(String username) async =>
      Profile.fromJson(await _send('GET', '/v1/users/${Uri.encodeComponent(username)}') as Map<String, dynamic>);

  Future<List<Profile>> searchUsers(String query) async {
    final j = await _send('GET', '/v1/users?query=${Uri.encodeQueryComponent(query)}') as Map<String, dynamic>;
    return [for (final u in j['users'] as List) Profile.fromJson(u as Map<String, dynamic>)];
  }

  // --- Conversations ---

  Future<List<Conversation>> conversations() async {
    final j = await _send('GET', '/v1/conversations') as Map<String, dynamic>;
    return [for (final c in j['conversations'] as List) Conversation.fromJson(c as Map<String, dynamic>)];
  }

  Future<Conversation> conversation(String id) async =>
      Conversation.fromJson(await _send('GET', '/v1/conversations/$id') as Map<String, dynamic>);

  Future<Conversation> openDirect(String username) async => Conversation.fromJson(
      await _send('POST', '/v1/conversations', body: {'kind': 'direct', 'username': username}) as Map<String, dynamic>);

  Future<Conversation> accept(String id) async =>
      Conversation.fromJson(await _send('POST', '/v1/conversations/$id/accept') as Map<String, dynamic>);

  Future<List<Message>> messages(String id, {int afterSeq = 0, int? beforeSeq, int limit = 50}) async {
    final q = beforeSeq != null ? 'before_seq=$beforeSeq' : 'after_seq=$afterSeq';
    final j = await _send('GET', '/v1/conversations/$id/messages?$q&limit=$limit') as Map<String, dynamic>;
    return [for (final m in j['messages'] as List) Message.fromJson(m as Map<String, dynamic>)];
  }

  /// Idempotent: retrying with the same [clientMsgId] never creates a duplicate.
  Future<Message> send(String id, {required String clientMsgId, required MessageContent content}) async {
    final j = await _send('POST', '/v1/conversations/$id/messages',
        body: {'client_msg_id': clientMsgId, 'envelope': 'plain-v0', 'payload': base64Encode(content.encode())});
    return Message.fromJson(j as Map<String, dynamic>);
  }

  Future<void> ack(String id, int upToSeq) => _send('POST', '/v1/conversations/$id/ack', body: {'up_to_seq': upToSeq});
}
