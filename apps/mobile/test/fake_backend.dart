import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Scriptable in-memory stand-in for pingod used by unit/widget tests.
/// (Real end-to-end coverage runs against the actual Go server — see tools/e2e_web.mjs.)
class FakeBackend {
  final requests = <http.Request>[];
  final handlers = <String, http.Response Function(http.Request)>{};

  void on(String methodAndPath, http.Response Function(http.Request) h) => handlers[methodAndPath] = h;

  static http.Response json(Object body, [int status = 200]) =>
      http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

  late final client = MockClient((req) async {
    requests.add(req);
    final key = '${req.method} ${req.url.path}';
    final h = handlers[key];
    if (h == null) return json({'code': 'not_found', 'detail': 'no fake for $key'}, 404);
    return h(req);
  });

  static Map<String, dynamic> session([String suffix = '1']) => {
        'account_id': 'acc-me',
        'device_id': 'dev-me',
        'access_token': 'access-$suffix',
        'refresh_token': 'refresh-$suffix',
        'expires_in': 900,
      };

  static Map<String, dynamic> message(int seq, String clientMsgId,
          {String sender = 'acc-me', String text = 'hi', int? rev, Map<String, dynamic>? extra}) =>
      {
        'conversation_id': 'conv-1',
        'seq': seq,
        'rev': rev ?? seq,
        'client_msg_id': clientMsgId,
        'sender_id': sender,
        'envelope': 'plain-v0',
        'payload': base64Encode(utf8.encode(jsonEncode({'v': 1, 'type': 'text', 'text': text}))),
        'created_at': '2026-12-04T10:00:00Z',
        ...?extra,
      };

  static Map<String, dynamic> group({int head = 0, String myRole = 'member'}) => {
        'id': 'conv-1',
        'kind': 'group',
        'title': 'Hikers',
        'my_state': 'active',
        'my_role': myRole,
        'head_seq': head,
        'head_rev': head,
        'updated_at': '2026-12-04T10:00:00Z',
        'members': [
          {'account_id': 'acc-me', 'username': 'me', 'display_name': 'Me', 'role': myRole, 'state': 'active', 'delivered_seq': head},
          {'account_id': 'acc-a', 'username': 'thandi', 'display_name': 'Thandi M', 'role': 'owner', 'state': 'active', 'delivered_seq': 0},
          {'account_id': 'acc-b', 'username': 'sipho', 'display_name': 'Sipho', 'role': 'member', 'state': 'active', 'delivered_seq': 0},
          {'account_id': 'acc-c', 'username': 'lerato', 'display_name': 'Lerato', 'role': 'member', 'state': 'requested', 'delivered_seq': 0},
        ],
      };

  static Map<String, dynamic> conversation({String myState = 'active', int head = 0, int peerDelivered = 0}) => {
        'id': 'conv-1',
        'kind': 'direct',
        'my_state': myState,
        'head_seq': head,
        'updated_at': '2026-12-04T10:00:00Z',
        'members': [
          {'account_id': 'acc-me', 'username': 'me', 'display_name': 'Me', 'role': 'member', 'state': myState, 'delivered_seq': head},
          {'account_id': 'acc-peer', 'username': 'thandi', 'display_name': 'Thandi', 'role': 'member', 'state': 'active', 'delivered_seq': peerDelivered},
        ],
      };
}
