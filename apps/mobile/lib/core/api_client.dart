import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'local_cache.dart';
import 'models.dart';
import 'studio_models.dart';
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

  static const _uploadTimeout = Duration(minutes: 3);

  Future<http.Response> _raw(String method, String path,
      {Object? body, Uint8List? bytes, Map<String, String>? headers, bool auth = true, bool retry = true}) async {
    final h = {'Content-Type': bytes != null ? 'application/octet-stream' : 'application/json', ...?headers};
    if (auth && session != null) h['Authorization'] = 'Bearer ${session!.accessToken}';
    final req = http.Request(method, Uri.parse('$baseUrl$path'))..headers.addAll(h);
    if (bytes != null) {
      req.bodyBytes = bytes;
    } else if (body != null) {
      req.body = jsonEncode(body);
    }
    http.Response res;
    try {
      res = await http.Response.fromStream(await _http.send(req).timeout(bytes != null ? _uploadTimeout : _timeout));
    } on TimeoutException {
      throw ApiException(0, 'timeout', 'The server took too long to respond');
    } catch (_) {
      throw ApiException(0, 'network', 'No connection to Pingo');
    }
    if (res.statusCode == 401 && auth && retry && session != null) {
      if (await refresh()) return _raw(method, path, body: body, bytes: bytes, headers: headers, auth: auth, retry: false);
    }
    if (res.statusCode >= 400) {
      Map<String, dynamic> m = const {};
      try {
        final d = jsonDecode(utf8.decode(res.bodyBytes));
        if (d is Map<String, dynamic>) m = d;
      } catch (_) {}
      throw ApiException(res.statusCode, (m['code'] ?? 'error').toString(), (m['detail'] ?? 'Something went wrong').toString());
    }
    return res;
  }

  Future<dynamic> _send(String method, String path, {Object? body, bool auth = true, bool retry = true}) async {
    final res = await _raw(method, path, body: body, auth: auth, retry: retry);
    return res.bodyBytes.isEmpty ? null : jsonDecode(utf8.decode(res.bodyBytes));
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

  /// Creates a pending account; returns the masked email the code was sent to.
  /// Returns the masked email, and whether the account was activated right away (temporary
  /// no-email launch mode: the device is signed in; the email stays unverified).
  Future<({String masked, bool activated})> register({required String email, required String username, required String password, required String displayName}) async {
    final j = await _send('POST', '/v1/accounts',
        body: {'email': email, 'username': username, 'password': password, 'display_name': displayName, 'platform': platform}, auth: false) as Map;
    final tokens = j['tokens'];
    if (j['status'] == 'activated' && tokens is Map<String, dynamic>) {
      await _setSession(Session.fromJson(tokens));
      return (masked: j['email'] as String, activated: true);
    }
    return (masked: j['email'] as String, activated: false);
  }

  Future<void> verifyEmail(String email, String code) async {
    final j = await _send('POST', '/v1/email/verify', body: {'email': email, 'code': code, 'platform': platform}, auth: false);
    await _setSession(Session.fromJson(j as Map<String, dynamic>));
  }

  Future<void> resendVerification(String email) => _send('POST', '/v1/email/resend', body: {'email': email}, auth: false);
  Future<void> forgotPassword(String email) => _send('POST', '/v1/password/forgot', body: {'email': email}, auth: false);
  Future<void> resetPassword(String email, String code, String newPassword) =>
      _send('POST', '/v1/password/reset', body: {'email': email, 'code': code, 'new_password': newPassword}, auth: false);
  Future<void> changePassword(String current, String next) =>
      _send('POST', '/v1/me/password', body: {'current_password': current, 'new_password': next});
  Future<void> requestEmailChange(String email, String password) => _send('POST', '/v1/me/email', body: {'email': email, 'password': password});
  Future<void> confirmEmailChange(String email, String code) => _send('POST', '/v1/me/email/confirm', body: {'email': email, 'code': code});

  Future<void> login({required String username, required String password, String? otp}) async {
    final j = await _send('POST', '/v1/sessions',
        body: {'username': username, 'password': password, 'platform': platform, if (otp != null && otp.isNotEmpty) 'otp': otp}, auth: false);
    await _setSession(Session.fromJson(j as Map<String, dynamic>));
  }

  /// Devices signed in to this account (newest first); `current` marks this one.
  Future<List<({String id, String platform, DateTime createdAt, DateTime? lastSeen, bool current})>> devices() async {
    final j = await _send('GET', '/v1/me/devices') as Map;
    return [
      for (final d in (j['devices'] as List).cast<Map<String, dynamic>>())
        (
          id: d['id'] as String,
          platform: d['platform'] as String,
          createdAt: DateTime.parse(d['created_at'] as String),
          lastSeen: d['last_seen_at'] == null ? null : DateTime.parse(d['last_seen_at'] as String),
          current: d['current'] == true,
        ),
    ];
  }

  Future<void> revokeDevice(String id) => _send('DELETE', '/v1/me/devices/$id');
  Future<void> revokeOtherSessions() => _send('POST', '/v1/me/sessions/revoke-others');

  Future<bool> twoFactorEnabled() async => (await _send('GET', '/v1/me/2fa') as Map)['enabled'] == true;
  Future<({String secret, String uri})> twoFactorSetup() async {
    final j = await _send('POST', '/v1/me/2fa/setup') as Map;
    return (secret: j['secret'] as String, uri: j['otpauth_uri'] as String);
  }

  Future<List<String>> twoFactorEnable(String code) async =>
      ((await _send('POST', '/v1/me/2fa/enable', body: {'code': code}) as Map)['recovery_codes'] as List).cast<String>();
  Future<void> twoFactorDisable(String password, String code) => _send('POST', '/v1/me/2fa/disable', body: {'password': password, 'code': code});

  Future<void> logout() async {
    try {
      await _send('DELETE', '/v1/sessions/current', retry: false);
    } on ApiException {
      // Best effort: the local session is cleared regardless.
    }
    await clearSession();
  }

  Future<Profile> me() async => Profile.fromJson(await _send('GET', '/v1/me') as Map<String, dynamic>);

  /// [avatar]: `preset:<id>`, `att:<id>`, or '' to go back to the initials avatar.
  Future<Profile> updateProfile({String? displayName, String? bio, String? avatar}) async => Profile.fromJson(await _send('PATCH', '/v1/me',
      body: {'display_name': ?displayName, 'bio': ?bio, 'avatar': ?avatar}) as Map<String, dynamic>);

  /// Uploads a profile photo (metadata stripped by the server). Set it with updateProfile(avatar: `att:ID`).
  Future<AttachmentInfo> uploadProfilePhoto(Uint8List bytes) async {
    final res = await _raw('POST', '/v1/attachments?kind=image&purpose=profile', bytes: bytes);
    return AttachmentInfo.fromJson(jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>);
  }

  Future<Profile> user(String username) async =>
      Profile.fromJson(await _send('GET', '/v1/users/${Uri.encodeComponent(username)}') as Map<String, dynamic>);

  Future<List<Profile>> searchUsers(String query) async {
    final j = await _send('GET', '/v1/users?query=${Uri.encodeQueryComponent(query)}') as Map<String, dynamic>;
    return [for (final u in j['users'] as List) Profile.fromJson(u as Map<String, dynamic>)];
  }

  // --- Conversations ---

  /// Offline copies (Android/iOS): the chat list and each chat's latest page are saved after
  /// every successful load and used when there's no connection.
  LocalCache offlineCache = LocalCache.instance;
  bool offline = false;

  Future<dynamic> _cached(String key, String path) async {
    try {
      final j = await _send('GET', path);
      offline = false;
      unawaited(offlineCache.write(key, jsonEncode(j)).catchError((_) {}));
      return j;
    } on ApiException catch (e) {
      if (!e.isNetwork) rethrow;
      final raw = await offlineCache.read(key);
      if (raw == null) rethrow;
      offline = true;
      return jsonDecode(raw);
    }
  }

  Future<List<Conversation>> conversations() async {
    final j = await _cached('conversations', '/v1/conversations') as Map<String, dynamic>;
    return [for (final c in j['conversations'] as List) Conversation.fromJson(c as Map<String, dynamic>)];
  }

  /// The newest page of a chat (cached for offline reading).
  Future<List<Message>> latestMessages(String id, {required int beforeSeq, int limit = 50}) async =>
      _messages(await _cached('msgs_$id', '/v1/conversations/$id/messages?before_seq=$beforeSeq&limit=$limit'));

  Future<Conversation> conversation(String id) async =>
      Conversation.fromJson(await _send('GET', '/v1/conversations/$id') as Map<String, dynamic>);

  Future<Conversation> openDirect(String username) async => Conversation.fromJson(
      await _send('POST', '/v1/conversations', body: {'kind': 'direct', 'username': username}) as Map<String, dynamic>);

  Future<Conversation> accept(String id) async =>
      Conversation.fromJson(await _send('POST', '/v1/conversations/$id/accept') as Map<String, dynamic>);

  List<Message> _messages(dynamic j) =>
      [for (final m in (j as Map<String, dynamic>)['messages'] as List) Message.fromJson(m as Map<String, dynamic>)];

  Future<List<Message>> messages(String id, {int afterSeq = 0, int? beforeSeq, int limit = 50}) async {
    final q = beforeSeq != null ? 'before_seq=$beforeSeq' : 'after_seq=$afterSeq';
    return _messages(await _send('GET', '/v1/conversations/$id/messages?$q&limit=$limit'));
  }

  /// Everything that changed after [rev]: new, edited, deleted and re-reacted messages.
  Future<List<Message>> changedSince(String id, int rev, {int limit = 200}) async =>
      _messages(await _send('GET', '/v1/conversations/$id/messages?changed_after_rev=$rev&limit=$limit'));

  Future<Message> message(String id, int seq) async =>
      Message.fromJson(await _send('GET', '/v1/conversations/$id/messages/$seq') as Map<String, dynamic>);

  /// Idempotent: retrying with the same [clientMsgId] never creates a duplicate.
  Future<Message> send(String id,
      {required String clientMsgId, required MessageContent content, int? replyToSeq, String? attachmentId, bool viewOnce = false}) async {
    final j = await _send('POST', '/v1/conversations/$id/messages', body: {
      'client_msg_id': clientMsgId,
      'envelope': 'plain-v0',
      'payload': base64Encode(content.encode()),
      'reply_to_seq': ?replyToSeq,
      'attachment_id': ?attachmentId,
      if (viewOnce) 'view_once': true,
    });
    return Message.fromJson(j as Map<String, dynamic>);
  }

  /// Forwards a message into another chat (media is copied; marked as forwarded).
  Future<Message> forward(String fromConversationId, int seq, {required String toConversationId, required String clientMsgId}) async =>
      Message.fromJson(await _send('POST', '/v1/conversations/$fromConversationId/messages/$seq/forward',
          body: {'to_conversation_id': toConversationId, 'client_msg_id': clientMsgId}) as Map<String, dynamic>);

  /// Opens a view-once message (once). Returns its content and, for media, the attachment,
  /// which can be downloaded only for a short time afterwards.
  Future<({MessageContent content, AttachmentInfo? attachment})> openViewOnce(String id, int seq) async {
    final j = await _send('POST', '/v1/conversations/$id/messages/$seq/open') as Map<String, dynamic>;
    return (
      content: MessageContent.decode(base64Decode(j['payload'] as String)),
      attachment: j['attachment'] == null ? null : AttachmentInfo.fromJson(j['attachment'] as Map<String, dynamic>),
    );
  }

  Future<Message> edit(String id, int seq, MessageContent content) async => Message.fromJson(await _send(
      'PATCH', '/v1/conversations/$id/messages/$seq',
      body: {'envelope': 'plain-v0', 'payload': base64Encode(content.encode())}) as Map<String, dynamic>);

  Future<Message> deleteMessage(String id, int seq) async =>
      Message.fromJson(await _send('DELETE', '/v1/conversations/$id/messages/$seq') as Map<String, dynamic>);

  Future<Message> react(String id, int seq, String emoji, {required bool add}) async => Message.fromJson(await _send(
      add ? 'PUT' : 'DELETE', '/v1/conversations/$id/messages/$seq/reactions/${Uri.encodeComponent(emoji)}') as Map<String, dynamic>);

  Future<void> ack(String id, int upToSeq) => _send('POST', '/v1/conversations/$id/ack', body: {'up_to_seq': upToSeq});

  /// Read receipt: only call while the conversation is actually on screen.
  Future<void> markRead(String id, int upToSeq) => _send('POST', '/v1/conversations/$id/read', body: {'up_to_seq': upToSeq});

  /// My chat settings: pin, mute ("8h" | "1w" | "always" | "off"), mark unread.
  Future<Conversation> setChatPrefs(String id, {bool? pinned, String? mute, bool? markedUnread}) async => Conversation.fromJson(
      await _send('PUT', '/v1/conversations/$id/prefs', body: {'pinned': ?pinned, 'mute': ?mute, 'marked_unread': ?markedUnread}) as Map<String, dynamic>);

  /// Deletes the chat for me (my devices); the other members keep theirs.
  Future<void> clearChat(String id) async {
    await _send('POST', '/v1/conversations/$id/clear');
    await offlineCache.delete('msgs_$id').catchError((_) {});
  }

  /// Search inside one conversation. The query goes in the body, never in the URL.
  Future<List<Message>> search(String id, String query) async =>
      _messages(await _send('POST', '/v1/conversations/$id/search', body: {'query': query}));

  // --- Groups ---

  Future<Conversation> createGroup(String title, List<String> usernames) async => Conversation.fromJson(
      await _send('POST', '/v1/conversations', body: {'kind': 'group', 'title': title, 'usernames': usernames})
          as Map<String, dynamic>);

  /// [avatarAttachmentId] '' removes the photo.
  Future<Conversation> updateGroup(String id, {String? title, String? avatarAttachmentId}) async => Conversation.fromJson(
      await _send('PATCH', '/v1/conversations/$id', body: {'title': ?title, 'avatar_attachment_id': ?avatarAttachmentId})
          as Map<String, dynamic>);

  Future<Conversation> addMembers(String id, List<String> usernames) async => Conversation.fromJson(
      await _send('POST', '/v1/conversations/$id/members', body: {'usernames': usernames}) as Map<String, dynamic>);

  Future<void> removeMember(String id, String accountId) => _send('DELETE', '/v1/conversations/$id/members/$accountId');

  Future<Conversation> setRole(String id, String accountId, String role) async => Conversation.fromJson(
      await _send('PATCH', '/v1/conversations/$id/members/$accountId', body: {'role': role}) as Map<String, dynamic>);

  Future<void> leave(String id) => _send('POST', '/v1/conversations/$id/leave');

  // --- Group invite links ---

  Future<String> groupInviteCode(String id, {bool reset = false}) async =>
      ((await _send('POST', '/v1/conversations/$id/invite${reset ? '?reset=1' : ''}')) as Map)['code'] as String;
  Future<void> revokeGroupInvite(String id) => _send('DELETE', '/v1/conversations/$id/invite');
  Future<Map<String, dynamic>> previewInvite(String code) async =>
      (await _send('GET', '/v1/invites/${Uri.encodeComponent(code)}') as Map).cast<String, dynamic>();
  Future<Conversation> joinByInvite(String code) async =>
      Conversation.fromJson(await _send('POST', '/v1/invites/${Uri.encodeComponent(code)}/join') as Map<String, dynamic>);

  /// The shareable link for an invite code (served by the Pingo server).
  String inviteLink(String code) => '${baseUrl.toString().replaceAll(RegExp(r'/+$'), '')}/g/$code';

  // --- Pip, the AI assistant ---

  Future<Map<String, dynamic>> aiStatus() async => (await _send('GET', '/v1/ai/status') as Map).cast<String, dynamic>();
  Future<Map<String, dynamic>> aiChat(List<Map<String, String>> messages) async =>
      (await _send('POST', '/v1/ai/chat', body: {'messages': messages}) as Map).cast<String, dynamic>();

  // --- Communities (Phase 4C) ---

  Future<List<Community>> myCommunities() async =>
      [for (final c in ((await _send('GET', '/v1/communities')) as Map)['communities'] as List) Community.fromJson(c as Map<String, dynamic>)];

  Future<List<Community>> discoverCommunities(String query) async => [
        for (final c in ((await _send('POST', '/v1/communities/discover', body: {'query': query})) as Map)['communities'] as List)
          Community.fromJson(c as Map<String, dynamic>)
      ];

  Future<Community> community(String id) async => Community.fromJson(await _send('GET', '/v1/communities/$id') as Map<String, dynamic>);
  Future<Community> ensureBoard(String id) async => Community.fromJson(await _send('POST', '/v1/communities/$id/board') as Map<String, dynamic>);

  Future<Community> communityByInvite(String code) async =>
      Community.fromJson(await _send('GET', '/v1/community-invites/${Uri.encodeComponent(code)}') as Map<String, dynamic>);

  Future<Community> createCommunity({required String handle, required String name, String description = '', required String visibility, String? joinMode}) async =>
      Community.fromJson(await _send('POST', '/v1/communities',
          body: {'handle': handle, 'name': name, 'description': description, 'visibility': visibility, 'join_mode': ?joinMode}) as Map<String, dynamic>);

  Future<Community> updateCommunity(String id, {String? name, String? description, String? joinMode}) async => Community.fromJson(
      await _send('PATCH', '/v1/communities/$id', body: {'name': ?name, 'description': ?description, 'join_mode': ?joinMode}) as Map<String, dynamic>);

  Future<Community> joinCommunity(String id, {String? invite}) async =>
      Community.fromJson(await _send('POST', '/v1/communities/$id/join', body: invite == null ? null : {'invite': invite}) as Map<String, dynamic>);

  Future<void> leaveCommunity(String id) => _send('POST', '/v1/communities/$id/leave');

  Future<List<CommunityMember>> communityMembers(String id) async => [
        for (final m in ((await _send('GET', '/v1/communities/$id/members')) as Map)['members'] as List)
          CommunityMember.fromJson(m as Map<String, dynamic>)
      ];

  /// approve | reject | remove | ban | unban | role:admin | role:moderator | role:member | role:owner
  Future<void> moderate(String id, String accountId, String action) =>
      _send('POST', '/v1/communities/$id/members/$accountId', body: {'action': action});

  Future<Community> createChannel(String id, String name, String kind) async =>
      Community.fromJson(await _send('POST', '/v1/communities/$id/channels', body: {'name': name, 'kind': kind}) as Map<String, dynamic>);

  Future<String> createInvite(String id) async => ((await _send('POST', '/v1/communities/$id/invites')) as Map)['code'] as String;

  Future<void> reportInCommunity(String id, {required String kind, String? accountId, String? conversationId, int? seq, required String reason}) =>
      _send('POST', '/v1/communities/$id/reports',
          body: {'target_kind': kind, 'account_id': ?accountId, 'conversation_id': ?conversationId, 'seq': ?seq, 'reason': reason});

  Future<List<CommunityReport>> communityReports(String id) async => [
        for (final r in ((await _send('GET', '/v1/communities/$id/reports')) as Map)['reports'] as List)
          CommunityReport.fromJson(r as Map<String, dynamic>)
      ];

  Future<void> resolveReport(String id, String reportId, String outcome) =>
      _send('POST', '/v1/communities/$id/reports/$reportId', body: {'outcome': outcome});

  // --- Status (Phase 4A) ---

  Future<List<StatusGroup>> statusFeed() async =>
      [for (final g in ((await _send('GET', '/v1/status')) as Map)['groups'] as List) StatusGroup.fromJson(g as Map<String, dynamic>)];

  Future<StatusPrivacy> statusPrivacy() async => StatusPrivacy.fromJson(await _send('GET', '/v1/status-settings') as Map<String, dynamic>);

  /// Saves my status privacy; null fields stay as they are. Lists hold account ids (contacts only).
  Future<StatusPrivacy> updateStatusPrivacy({String? defaultAudience, List<String>? only, List<String>? except, List<String>? close}) async =>
      StatusPrivacy.fromJson(await _send('PUT', '/v1/status-settings',
          body: {'default_audience': ?defaultAudience, 'only': ?only, 'except': ?except, 'close': ?close}) as Map<String, dynamic>);

  Future<StatusItem> postStatus({required String clientId, required String kind, String? body, int? background, String? attachmentId, DateTime? publishAt}) async =>
      StatusItem.fromJson(await _send('POST', '/v1/status', body: {
        'client_id': clientId,
        'publish_at': ?publishAt?.toUtc().toIso8601String(),
        'kind': kind,
        'body': ?body,
        'background': ?background,
        'attachment_id': ?attachmentId,
      }) as Map<String, dynamic>);

  /// Uploads status media (one request; up to 64 MiB).
  Future<AttachmentInfo> uploadStatusMedia(Uint8List bytes, {required String kind, String quality = 'hd'}) async {
    final res = await _raw('POST', '/v1/attachments?kind=$kind&purpose=status&quality=$quality', bytes: bytes);
    return AttachmentInfo.fromJson(jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>);
  }

  Future<void> viewStatus(String id, {String? reaction}) =>
      _send('POST', '/v1/status/$id/view', body: reaction == null ? null : {'reaction': reaction});

  Future<List<StatusViewer>> statusViewers(String id) async =>
      [for (final v in ((await _send('GET', '/v1/status/$id/viewers')) as Map)['viewers'] as List) StatusViewer.fromJson(v as Map<String, dynamic>)];

  Future<void> deleteStatus(String id) => _send('DELETE', '/v1/status/$id');

  Future<void> muteStatus(String accountId, {required bool muted}) => _send(muted ? 'PUT' : 'DELETE', '/v1/status-mutes/$accountId');

  // --- Attachments ---

  /// Uploads attachment bytes. The server validates the content and ignores [filename]'s
  /// extension when deciding the type.
  Future<AttachmentInfo> upload(String conversationId, Uint8List bytes,
      {required String kind, String purpose = 'message', String? filename, int? durationMs}) async {
    final res = await _raw('POST', '/v1/conversations/$conversationId/attachments?kind=$kind&purpose=$purpose',
        bytes: bytes,
        headers: {
          if (filename != null) 'X-Pingo-Filename': Uri.encodeComponent(filename),
          if (durationMs != null) 'X-Pingo-Duration-Ms': '$durationMs',
        });
    return AttachmentInfo.fromJson(jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>);
  }

  /// Resumable, chunked upload (ADR-024) with progress. Survives dropped connections: on a
  /// failed chunk it asks the server how much arrived and continues from there.
  /// [conversationId] is null for status media.
  Future<AttachmentInfo> uploadResumable(Uint8List bytes,
      {String? conversationId,
      required String kind,
      String purpose = 'message',
      String quality = 'hd',
      String? filename,
      int? durationMs,
      void Function(double)? onProgress,
      String? resumeSessionId,
      void Function(String sessionId)? onSession}) async {
    var sid = resumeSessionId;
    if (sid == null) {
      final j = await _send('POST', '/v1/uploads', body: {
        'conversation_id': ?conversationId,
        'kind': kind,
        'purpose': purpose,
        'quality': quality,
        'filename': ?filename,
        'duration_ms': ?durationMs,
        'size_bytes': bytes.length,
      }) as Map<String, dynamic>;
      sid = j['id'] as String;
      onSession?.call(sid);
    }
    const chunk = 4 * 1024 * 1024;
    var offset = ((await _send('GET', '/v1/uploads/$sid')) as Map)['received_bytes'] as int;
    var failures = 0;
    while (offset < bytes.length) {
      final end = (offset + chunk).clamp(0, bytes.length);
      try {
        final res = await _raw('PUT', '/v1/uploads/$sid', bytes: Uint8List.sublistView(bytes, offset, end), headers: {'Upload-Offset': '$offset'});
        offset = (jsonDecode(utf8.decode(res.bodyBytes)) as Map)['received_bytes'] as int;
        failures = 0;
        onProgress?.call(offset / bytes.length);
      } on ApiException catch (e) {
        if (e.status != 409 && e.status < 500 && e.status != 0) rethrow;
        if (++failures > 6) rethrow;
        await Future<void>.delayed(Duration(milliseconds: 400 * (1 << failures)));
        offset = ((await _send('GET', '/v1/uploads/$sid')) as Map)['received_bytes'] as int; // resume point
      }
    }
    return AttachmentInfo.fromJson(await _send('POST', '/v1/uploads/$sid/complete') as Map<String, dynamic>);
  }

  Future<List<String>> presence() async => [for (final id in ((await _send('GET', '/v1/presence')) as Map)['online'] as List) id as String];

  Future<Profile> setReadReceipts(bool v) async => Profile.fromJson(await _send('PATCH', '/v1/me', body: {'read_receipts': v}) as Map<String, dynamic>);

  Future<Profile> setShowOnline(bool v) async => Profile.fromJson(await _send('PATCH', '/v1/me', body: {'show_online': v}) as Map<String, dynamic>);

  /// Downloads attachment bytes with the caller's credentials (no public URLs exist).
  Future<Uint8List> attachmentBytes(String attachmentId, {bool preview = false, String? variant}) async =>
      (await _raw('GET', '/v1/attachments/$attachmentId${variant != null ? '/$variant' : (preview ? '/preview' : '')}')).bodyBytes;

  /// URL + headers for streaming players on Android/iOS (range requests, no full download).
  ({Uri url, Map<String, String> headers}) attachmentStream(String attachmentId, {String? variant}) => (
        url: Uri.parse('$baseUrl/v1/attachments/$attachmentId${variant != null ? '/$variant' : ''}'),
        headers: {'Authorization': 'Bearer ${session?.accessToken ?? ''}'},
      );

  // --- Pingo Studio ---

  Future<StudioLibrary> studio() async => StudioLibrary.fromJson(await _send('GET', '/v1/studio') as Map<String, dynamic>);

  /// Uploads Studio media (image/GIF or video); the server strips metadata. Not yet in the library.
  Future<AttachmentInfo> uploadStudio(Uint8List bytes, {required String kind}) async {
    final res = await _raw('POST', '/v1/attachments?kind=$kind&purpose=studio', bytes: bytes);
    return AttachmentInfo.fromJson(jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>);
  }

  Future<StudioItem> createStudioItem({required String kind, String name = '', String? attachmentId, Map<String, dynamic>? data}) async =>
      StudioItem.fromJson(await _send('POST', '/v1/studio/items', body: {'kind': kind, 'name': name, 'attachment_id': ?attachmentId, 'data': ?data})
          as Map<String, dynamic>);

  Future<StudioItem> createClip({required String attachmentId, required int startMs, required int endMs, double volume = 1, required String format, String name = ''}) async =>
      StudioItem.fromJson(await _send('POST', '/v1/studio/clips',
          body: {'attachment_id': attachmentId, 'start_ms': startMs, 'end_ms': endMs, 'volume': volume, 'format': format, 'name': name}) as Map<String, dynamic>);

  Future<void> updateStudioItem(String id, {String? name, bool? favourite}) =>
      _send('PATCH', '/v1/studio/items/$id', body: {'name': ?name, 'favourite': ?favourite});

  Future<void> deleteStudioItem(String id) => _send('DELETE', '/v1/studio/items/$id');

  Future<StickerPack> createPack(String name) async => StickerPack.fromJson(await _send('POST', '/v1/studio/packs', body: {'name': name}) as Map<String, dynamic>);

  Future<void> updatePack(String id, {String? name, String? iconItemId}) => _send('PATCH', '/v1/studio/packs/$id', body: {'name': ?name, 'icon_item_id': ?iconItemId});

  Future<void> deletePack(String id) => _send('DELETE', '/v1/studio/packs/$id');

  Future<void> setPackItem(String packId, String itemId, bool add) => _send(add ? 'PUT' : 'DELETE', '/v1/studio/packs/$packId/items/$itemId');

  Future<Message> sendStudioItem(String conversationId, String itemId, String clientMsgId) async => Message.fromJson(
      await _send('POST', '/v1/studio/send', body: {'conversation_id': conversationId, 'item_id': itemId, 'client_msg_id': clientMsgId}) as Map<String, dynamic>);

  Future<Message> shareStudio(String conversationId, String clientMsgId, {String? packId, String? itemId}) async => Message.fromJson(await _send('POST', '/v1/studio/share',
      body: {'conversation_id': conversationId, 'client_msg_id': clientMsgId, 'pack_id': ?packId, 'item_id': ?itemId}) as Map<String, dynamic>);

  Future<List<SharePreview>> studioShared() async =>
      [for (final s in ((await _send('GET', '/v1/studio/shared')) as Map)['shares'] as List) SharePreview.fromJson(s as Map<String, dynamic>)];

  Future<SharePreview> studioShare(String id) async => SharePreview.fromJson(await _send('GET', '/v1/studio/shares/$id') as Map<String, dynamic>);

  Future<SharePreview> saveStudioShare(String id) async => SharePreview.fromJson(await _send('POST', '/v1/studio/shares/$id/save') as Map<String, dynamic>);

  Future<List<ExternalGif>> searchGifs(String q) async =>
      [for (final g in ((await _send('GET', '/v1/gifs/search?q=${Uri.encodeQueryComponent(q)}')) as Map)['gifs'] as List) ExternalGif.fromJson(g as Map<String, dynamic>)];

  Future<StudioItem> importGif(String id) async => StudioItem.fromJson(await _send('POST', '/v1/gifs/import', body: {'id': id}) as Map<String, dynamic>);

  // --- Calls (signalling only; media is WebRTC) ---

  Future<Map<String, dynamic>> startCall(String conversationId, {required bool video}) async =>
      await _send('POST', '/v1/calls', body: {'conversation_id': conversationId, 'video': video}) as Map<String, dynamic>;
  Future<Map<String, dynamic>> acceptCall(String id) async => await _send('POST', '/v1/calls/$id/accept') as Map<String, dynamic>;
  Future<Map<String, dynamic>> declineCall(String id) async => await _send('POST', '/v1/calls/$id/decline') as Map<String, dynamic>;
  Future<Map<String, dynamic>> endCall(String id, {String? reason}) async =>
      await _send('POST', '/v1/calls/$id/end${reason == null ? '' : '?reason=$reason'}') as Map<String, dynamic>;
  /// [to]: group calls address each signal to one participant.
  Future<void> callSignal(String id, String kind, Map<String, dynamic> data, {String? to}) =>
      _send('POST', '/v1/calls/$id/signal', body: {'kind': kind, 'data': data, 'to': ?to});
  Future<List<Map<String, dynamic>>> callHistory() async =>
      [for (final c in ((await _send('GET', '/v1/calls')) as Map)['calls'] as List) (c as Map).cast<String, dynamic>()];
  Future<Map<String, dynamic>> callIceServers() async => await _send('GET', '/v1/calls/ice-servers') as Map<String, dynamic>;
  Future<Map<String, dynamic>> activeCall() async => await _send('GET', '/v1/calls/active') as Map<String, dynamic>;

  // --- Push notifications ---

  /// [key]: base64 of this phone's 32-byte notification key (seals caller names in call alerts).
  Future<void> registerPushToken(String platform, String token, {String? key}) =>
      _send('PUT', '/v1/devices/push-token', body: {'platform': platform, 'token': token, 'key': ?key});
  Future<void> removePushToken() => _send('DELETE', '/v1/devices/push-token');
  Future<void> testPush() => _send('POST', '/v1/devices/push-test');

  // --- Official Pingo account ---

  Future<List<Map<String, dynamic>>> announcements() async =>
      [for (final a in ((await _send('GET', '/v1/announcements')) as Map)['announcements'] as List) (a as Map).cast<String, dynamic>()];

  Future<bool> officialMuted() async => ((await _send('GET', '/v1/announcements/mute')) as Map)['muted'] == true;
  Future<void> setOfficialMuted(bool muted) => _send(muted ? 'PUT' : 'DELETE', '/v1/announcements/mute');

  /// Absolute URL for a picture in an announcement (uploaded pictures are server paths).
  String announcementImage(String url) => url.startsWith('/') ? '${baseUrl.replaceAll(RegExp(r'/+$'), '')}$url' : url;

  // --- Channel post comments ---

  Future<Map<String, int>> commentCounts(String convId) async =>
      ((await _send('GET', '/v1/conversations/$convId/comment-counts') as Map)['counts'] as Map).map((k, v) => MapEntry(k as String, (v as num).toInt()));
  Future<List<Map<String, dynamic>>> postComments(String convId, int seq) async =>
      [for (final c in ((await _send('GET', '/v1/conversations/$convId/messages/$seq/comments')) as Map)['comments'] as List) (c as Map).cast<String, dynamic>()];
  Future<void> addPostComment(String convId, int seq, String body) => _send('POST', '/v1/conversations/$convId/messages/$seq/comments', body: {'body': body});
  Future<void> deletePostComment(String convId, int seq, String id) => _send('DELETE', '/v1/conversations/$convId/messages/$seq/comments/$id');

  // --- Status reactions & comments ---

  Future<Map<String, dynamic>> statusSocial(String id) async => (await _send('GET', '/v1/status/$id/social') as Map).cast<String, dynamic>();
  Future<void> commentStatus(String id, String body) => _send('POST', '/v1/status/$id/comments', body: {'body': body});
  Future<void> deleteStatusComment(String id, String commentId) => _send('DELETE', '/v1/status/$id/comments/$commentId');

  // --- Block & report ---

  Future<Set<String>> blocks() async => {for (final id in ((await _send('GET', '/v1/blocks')) as Map)['blocked'] as List) id as String};
  Future<void> block(String accountId) => _send('PUT', '/v1/blocks/$accountId');
  Future<void> unblock(String accountId) => _send('DELETE', '/v1/blocks/$accountId');
  Future<void> report(String accountId, {required String reason, String details = '', String? conversationId, bool block = false}) => _send('POST', '/v1/reports',
      body: {'account_id': accountId, 'reason': reason, 'details': details, 'conversation_id': ?conversationId, 'block': block});

  // --- Nicknames (private: only you see them) ---

  Future<Map<String, String>> nicknames() async =>
      ((await _send('GET', '/v1/nicknames') as Map)['nicknames'] as Map).map((k, v) => MapEntry(k as String, v as String));
  Future<void> setNickname(String accountId, String nickname) => nickname.trim().isEmpty
      ? _send('DELETE', '/v1/nicknames/$accountId')
      : _send('PUT', '/v1/nicknames/$accountId', body: {'nickname': nickname.trim()});

  // --- App updates & remote config ---

  Future<Map<String, dynamic>> appUpdate(String platform, int build) async =>
      await _send('GET', '/v1/app/update?platform=$platform&build=$build', auth: false) as Map<String, dynamic>;
  Future<Map<String, dynamic>> appConfig(String platform, int build) async =>
      await _send('GET', '/v1/app/config?platform=$platform&build=$build') as Map<String, dynamic>;
}
