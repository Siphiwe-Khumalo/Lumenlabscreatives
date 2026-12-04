import 'dart:convert';

/// Data models mirroring the pingod JSON API (docs/API_SPECIFICATION.md).

class Session {
  Session({required this.accountId, required this.deviceId, required this.accessToken, required this.refreshToken});

  final String accountId, deviceId;
  final String accessToken, refreshToken;

  factory Session.fromJson(Map<String, dynamic> j) => Session(
        accountId: j['account_id'] as String,
        deviceId: j['device_id'] as String,
        accessToken: j['access_token'] as String,
        refreshToken: j['refresh_token'] as String,
      );

  Map<String, dynamic> toJson() =>
      {'account_id': accountId, 'device_id': deviceId, 'access_token': accessToken, 'refresh_token': refreshToken};
}

class Profile {
  Profile({required this.id, required this.username, required this.displayName, required this.bio});

  final String id, username, displayName, bio;

  factory Profile.fromJson(Map<String, dynamic> j) => Profile(
        id: j['id'] as String,
        username: j['username'] as String,
        displayName: j['display_name'] as String,
        bio: (j['bio'] as String?) ?? '',
      );
}

class Member {
  Member({required this.accountId, required this.username, required this.displayName, required this.state, required this.deliveredSeq});

  final String accountId, username, displayName, state;
  int deliveredSeq;

  factory Member.fromJson(Map<String, dynamic> j) => Member(
        accountId: j['account_id'] as String,
        username: j['username'] as String,
        displayName: j['display_name'] as String,
        state: j['state'] as String,
        deliveredSeq: (j['delivered_seq'] as num).toInt(),
      );
}

/// Pre-E2EE message content (envelope "plain-v0"). NOT end-to-end encrypted — see ADR-021.
/// The same JSON content schema will be carried inside MLS application messages later.
class MessageContent {
  const MessageContent.text(this.text) : type = 'text';
  const MessageContent._(this.type, this.text);

  final String type;
  final String? text;

  List<int> encode() => utf8.encode(jsonEncode({'v': 1, 'type': type, 'text': text}));

  static MessageContent decode(List<int> bytes) {
    try {
      final j = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      if (j['v'] == 1 && j['type'] == 'text' && j['text'] is String) return MessageContent.text(j['text'] as String);
      return MessageContent._(j['type']?.toString() ?? 'unknown', null);
    } catch (_) {
      return const MessageContent._('unreadable', null);
    }
  }

  /// One-line preview for lists.
  String get preview => switch (type) {
        'text' => text ?? '',
        'unreadable' => 'Message could not be read',
        _ => 'Unsupported message — update Pingo',
      };
}

class Message {
  Message({
    required this.conversationId,
    required this.seq,
    required this.clientMsgId,
    required this.senderId,
    required this.envelope,
    required this.payload,
    required this.createdAt,
  });

  final String conversationId, clientMsgId, senderId, envelope;
  final int seq;
  final List<int> payload;
  final DateTime createdAt;

  late final MessageContent content = MessageContent.decode(payload);

  factory Message.fromJson(Map<String, dynamic> j) => Message(
        conversationId: j['conversation_id'] as String,
        seq: (j['seq'] as num).toInt(),
        clientMsgId: j['client_msg_id'] as String,
        senderId: j['sender_id'] as String,
        envelope: j['envelope'] as String,
        payload: base64Decode(j['payload'] as String),
        createdAt: DateTime.parse(j['created_at'] as String),
      );
}

class Conversation {
  Conversation({
    required this.id,
    required this.kind,
    required this.myState,
    required this.headSeq,
    required this.updatedAt,
    required this.members,
    this.lastMessage,
  });

  final String id, kind;
  String myState;
  int headSeq;
  DateTime updatedAt;
  final List<Member> members;
  Message? lastMessage;

  bool get isRequest => myState == 'requested';

  /// The other participant in a direct conversation.
  Member? peer(String myAccountId) {
    for (final m in members) {
      if (m.accountId != myAccountId) return m;
    }
    return null;
  }

  factory Conversation.fromJson(Map<String, dynamic> j) => Conversation(
        id: j['id'] as String,
        kind: j['kind'] as String,
        myState: j['my_state'] as String,
        headSeq: (j['head_seq'] as num).toInt(),
        updatedAt: DateTime.parse(j['updated_at'] as String),
        members: [for (final m in (j['members'] as List)) Member.fromJson(m as Map<String, dynamic>)],
        lastMessage: j['last_message'] == null ? null : Message.fromJson(j['last_message'] as Map<String, dynamic>),
      );
}
