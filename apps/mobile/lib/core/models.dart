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
  Profile(
      {required this.id,
      required this.username,
      required this.displayName,
      required this.bio,
      this.showOnline = true,
      this.readReceipts = true,
      this.email,
      this.emailVerified = false,
      this.verification = 'verified',
      this.phone,
      this.avatar});

  final String id, username, displayName, bio, verification;
  final String? email, phone; // owner-only
  final String? avatar; // "preset:<id>" | "att:<id>" | null = initials
  final bool showOnline, readReceipts, emailVerified;

  factory Profile.fromJson(Map<String, dynamic> j) => Profile(
        id: j['id'] as String,
        username: j['username'] as String,
        displayName: j['display_name'] as String,
        bio: (j['bio'] as String?) ?? '',
        showOnline: (j['show_online'] as bool?) ?? true,
        readReceipts: (j['read_receipts'] as bool?) ?? true,
        email: (j['email'] as String?)?.isEmpty ?? true ? null : j['email'] as String,
        emailVerified: j['email_verified'] == true,
        verification: (j['verification'] as String?) ?? 'verified',
        phone: j['phone'] as String?,
        avatar: j['avatar'] as String?,
      );
}

/// Private nicknames you gave people (account id → nickname), shown instead of their name
/// everywhere in the app. Only you see them.
/// Which community each channel belongs to (channel conversation id → community id), filled in
/// when a community is opened; used to report posts to that community's moderators.
class ChannelCommunity {
  static final Map<String, String> map = {};
}

/// People you blocked (account ids). Loaded at sign-in.
class Blocks {
  static Set<String> ids = {};
}

class Nicknames {
  static Map<String, String> map = {};
  static String of(String accountId, String name) => map[accountId] ?? name;
}

int _int(Object? v) => (v as num?)?.toInt() ?? 0;
DateTime? _time(Object? v) => v == null ? null : DateTime.parse(v as String);

class Member {
  Member({
    required this.accountId,
    required this.username,
    required this.displayName,
    required this.state,
    required this.deliveredSeq,
    this.role = 'member',
    this.readSeq = 0,
    this.avatar,
    String? realName,
  }) : realName = realName ?? displayName;

  final String? avatar;

  /// Their own name (displayName shows your nickname for them, if you set one).
  final String realName;

  final String accountId, username, displayName, state, role;
  int deliveredSeq, readSeq;

  bool get isAdmin => role == 'owner' || role == 'admin';

  factory Member.fromJson(Map<String, dynamic> j) => Member(
        accountId: j['account_id'] as String,
        username: j['username'] as String,
        displayName: Nicknames.of(j['account_id'] as String, j['display_name'] as String),
        realName: j['display_name'] as String,
        state: j['state'] as String,
        role: (j['role'] as String?) ?? 'member',
        deliveredSeq: _int(j['delivered_seq']),
        readSeq: _int(j['read_seq']),
        avatar: j['avatar'] as String?,
      );
}

/// Pre-E2EE message content (envelope "plain-v0"). NOT end-to-end encrypted — see ADR-021/022.
/// The same JSON schema will be carried inside MLS application messages later.
///
/// type: text | image | file | voice (text = caption for attachments) | system.
class MessageContent {
  const MessageContent.text(this.text, {this.statusRef})
      : type = 'text',
        system = null,
        meta = null,
        forwarded = false;
  const MessageContent.attachment(this.type, {this.text})
      : system = null,
        statusRef = null,
        meta = null,
        forwarded = false;
  const MessageContent._(this.type, this.text, [this.system, this.statusRef, this.meta, this.forwarded = false]);

  /// Polls, events and their replies. [data] is stored beside `v` and `type` in the payload.
  const MessageContent.structured(this.type, Map<String, dynamic> data)
      : text = null,
        system = null,
        statusRef = null,
        meta = data,
        forwarded = false;

  static const structuredTypes = {'poll', 'poll_vote', 'event', 'event_rsvp'};

  /// Votes and RSVPs are bookkeeping: never shown as chat rows.
  bool get isBookkeeping => type == 'poll_vote' || type == 'event_rsvp';

  /// Copied from another chat (shown as "Forwarded").
  final bool forwarded;

  /// Studio content fields: sticker/gif {sound}, pack/creation {ref (share id), kind}.
  final Map<String, dynamic>? meta;
  bool get sound => meta?['sound'] == true;
  String? get ref => meta?['ref'] as String?;

  final String type;
  final String? text;

  /// Set on replies/reactions to a status: {id, kind, preview, reaction?} (FR-STO-04).
  final Map<String, dynamic>? statusRef;

  /// Server-generated membership/title event (type == 'system').
  final Map<String, dynamic>? system;

  static const _known = {'text', 'image', 'file', 'voice', 'video'};
  static const _studio = {'sticker', 'gif', 'pack', 'creation'};

  List<int> encode() => structuredTypes.contains(type)
      ? utf8.encode(jsonEncode({...?meta, 'v': 1, 'type': type}))
      : utf8.encode(jsonEncode({'v': 1, 'type': type, 'text': ?text, 'status': ?statusRef}));

  static MessageContent decode(List<int> bytes) {
    if (bytes.isEmpty) return const MessageContent._('deleted', null);
    try {
      final j = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      final type = j['type']?.toString() ?? 'unknown';
      if (j['v'] != 1) return MessageContent._(type, null);
      if (type == 'system') return MessageContent._('system', null, j);
      if (type == 'text' && j['text'] is! String) return const MessageContent._('unreadable', null);
      final fwd = j['fwd'] == true;
      if (structuredTypes.contains(type)) return MessageContent._(type, null, null, null, j);
      if (_studio.contains(type)) return MessageContent._(type, j['text'] as String?, null, null, j, fwd);
      if (_known.contains(type)) {
        final ref = j['status'];
        return MessageContent._(type, j['text'] as String?, null, ref is Map<String, dynamic> ? ref : null, null, fwd);
      }
      return MessageContent._(type, null);
    } catch (_) {
      return const MessageContent._('unreadable', null);
    }
  }

  bool get isAttachment => type == 'image' || type == 'file' || type == 'voice' || type == 'video' || type == 'sticker' || type == 'gif';
  bool get isSticker => type == 'sticker' || type == 'gif';

  /// One-line preview for lists and reply quotes.
  String get preview => switch (type) {
        'text' => text ?? '',
        'image' => (text?.isNotEmpty ?? false) ? '📷 $text' : '📷 Photo',
        'file' => (text?.isNotEmpty ?? false) ? '📄 $text' : '📄 Document',
        'voice' => '🎤 Voice message',
        'video' => (text?.isNotEmpty ?? false) ? '🎬 $text' : '🎬 Video',
        'view_once' => '👁 View once',
        'sticker' => sound ? '🔊 Sticker with sound' : '🙂 Sticker',
        'gif' => 'GIF',
        'pack' => '🗂 Sticker pack: ${text ?? ''}',
        'creation' => '🎨 ${text ?? 'Creation'}',
        'poll' => '📊 ${meta?['q'] ?? 'Poll'}',
        'event' => '📅 ${meta?['title'] ?? 'Event'}',
        'poll_vote' => '📊 Vote',
        'event_rsvp' => '📅 Reply',
        'deleted' => 'Message deleted',
        'system' => 'Group update',
        'unreadable' => 'Message could not be read',
        _ => 'Unsupported message — update Pingo',
      };
}

class Reaction {
  Reaction(this.emoji, this.accountIds);

  final String emoji;
  final List<String> accountIds;

  factory Reaction.fromJson(Map<String, dynamic> j) =>
      Reaction(j['emoji'] as String, [for (final a in j['account_ids'] as List) a as String]);
}

class AttachmentInfo {
  AttachmentInfo({
    required this.id,
    required this.kind,
    required this.mime,
    required this.sizeBytes,
    this.filename,
    this.width,
    this.height,
    this.durationMs,
    this.hasPreview = false,
    this.quality = 'hd',
    this.hasOriginal = false,
    this.hasLow = false,
    this.expired = false,
    this.originalSize,
    this.codec,
  });

  final String id, kind, mime, quality;
  final String? filename, codec;
  final int sizeBytes;
  final int? width, height, durationMs, originalSize;
  final bool hasPreview, hasOriginal, hasLow;

  /// Erased from the server by media retention; only devices that saved it still have it.
  final bool expired;

  factory AttachmentInfo.fromJson(Map<String, dynamic> j) => AttachmentInfo(
        id: j['id'] as String,
        kind: j['kind'] as String,
        mime: j['mime'] as String,
        sizeBytes: _int(j['size_bytes']),
        filename: j['filename'] as String?,
        width: (j['width'] as num?)?.toInt(),
        height: (j['height'] as num?)?.toInt(),
        durationMs: (j['duration_ms'] as num?)?.toInt(),
        hasPreview: j['has_preview'] == true,
        quality: (j['quality'] as String?) ?? 'hd',
        hasOriginal: j['has_original'] == true,
        hasLow: j['has_low'] == true,
        expired: j['expired'] == true,
        originalSize: (j['original_size_bytes'] as num?)?.toInt(),
        codec: j['codec'] as String?,
      );
}

/// The quoted original of a reply, as the server lets this viewer see it.
class ReplyRef {
  ReplyRef({required this.seq, this.senderId, this.content, this.attachmentKind, this.deleted = false, this.unavailable = false});

  final int seq;
  final String? senderId, attachmentKind;
  final MessageContent? content;
  final bool deleted, unavailable;

  factory ReplyRef.fromJson(Map<String, dynamic> j) => ReplyRef(
        seq: _int(j['seq']),
        senderId: j['sender_id'] as String?,
        content: j['payload'] == null ? null : MessageContent.decode(base64Decode(j['payload'] as String)),
        attachmentKind: j['attachment_kind'] as String?,
        deleted: j['deleted'] == true,
        unavailable: j['unavailable'] == true,
      );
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
    this.rev = 0,
    this.type = 'user',
    this.editedAt,
    this.deletedAt,
    this.replyTo,
    this.attachment,
    this.reactions = const [],
    this.viewOnce = false,
    this.viewOnceKind,
    this.viewed = false,
    this.opened = false,
  });

  /// View-once: content arrives only via ApiClient.openViewOnce, once per recipient.
  final bool viewOnce;
  final String? viewOnceKind; // text | image | video | voice
  bool viewed, opened;

  final String conversationId, clientMsgId, senderId, envelope, type;
  final int seq, rev;
  final List<int> payload;
  final DateTime createdAt;
  final DateTime? editedAt, deletedAt;
  final ReplyRef? replyTo;
  final AttachmentInfo? attachment;
  final List<Reaction> reactions;

  bool get isDeleted => deletedAt != null;
  bool get isSystem => type == 'system';

  late final MessageContent content =
      isDeleted ? const MessageContent._('deleted', null) : MessageContent.decode(payload);

  factory Message.fromJson(Map<String, dynamic> j) => Message(
        conversationId: j['conversation_id'] as String,
        seq: _int(j['seq']),
        rev: _int(j['rev']),
        clientMsgId: j['client_msg_id'] as String,
        senderId: j['sender_id'] as String,
        type: (j['type'] as String?) ?? 'user',
        envelope: j['envelope'] as String,
        payload: base64Decode(j['payload'] as String),
        createdAt: DateTime.parse(j['created_at'] as String),
        editedAt: _time(j['edited_at']),
        deletedAt: _time(j['deleted_at']),
        replyTo: j['reply_to'] == null ? null : ReplyRef.fromJson(j['reply_to'] as Map<String, dynamic>),
        attachment: j['attachment'] == null ? null : AttachmentInfo.fromJson(j['attachment'] as Map<String, dynamic>),
        reactions: [for (final r in (j['reactions'] as List?) ?? const []) Reaction.fromJson(r as Map<String, dynamic>)],
        viewOnce: j['view_once'] == true,
        viewOnceKind: j['view_once_kind'] as String?,
        viewed: j['viewed'] == true,
        opened: j['opened'] == true,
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
    this.title,
    this.avatarAttachmentId,
    this.myRole = 'member',
    this.myJoinedSeq = 1,
    this.myReadSeq = 0,
    this.unreadCount = 0,
    this.headRev = 0,
    this.formerNames = const {},
    this.postPolicy = 'everyone',
    this.pinnedAt,
    this.mutedUntil,
    this.markedUnread = false,
  });

  final String postPolicy;

  /// My own chat settings (long-press menu). Nobody else sees them.
  DateTime? pinnedAt, mutedUntil;
  bool markedUnread;
  bool get isPinned => pinnedAt != null;
  bool get isMuted => mutedUntil != null && mutedUntil!.isAfter(DateTime.now());

  final String id, kind;
  /// Display names of people who left or were removed (account id → name), for history only.
  final Map<String, String> formerNames;
  String? title, avatarAttachmentId;
  String myState, myRole;
  int headSeq, headRev, myJoinedSeq, myReadSeq, unreadCount;
  DateTime updatedAt;
  final List<Member> members;
  Message? lastMessage;

  bool get isRequest => myState == 'requested';
  /// Groups and community channels share multi-member behaviour (sender names, receipts).
  bool get isGroup => kind == 'group' || kind == 'channel';
  bool get isChannel => kind == 'channel';

  /// Announcement channels: only admins/moderators (conversation role owner/admin) may post.
  bool get canPost => postPolicy != 'admins' || iAmAdmin;
  bool get iAmAdmin => myRole == 'owner' || myRole == 'admin';

  /// The other participant in a direct conversation.
  Member? peer(String myAccountId) {
    for (final m in members) {
      if (m.accountId != myAccountId) return m;
    }
    return null;
  }

  Member? member(String accountId) {
    for (final m in members) {
      if (m.accountId == accountId) return m;
    }
    return null;
  }

  /// Full display name of a current or former participant.
  String fullName(String accountId) => member(accountId)?.displayName ?? formerNames[accountId] ?? 'Former member';

  /// "Message yourself": a one-person chat.
  bool get isSelf => !isGroup && members.length == 1;

  /// A community's "What's happening" board (shown as a card feed).
  bool get isBoard => isChannel && title == '#whats-happening';

  String displayTitle(String me) => isGroup ? (title ?? 'Group') : (isSelf ? 'Message yourself' : (peer(me)?.displayName ?? 'Conversation'));

  /// First name (or username) for compact group labels.
  String shortName(String accountId, String me) {
    if (accountId == me) return 'You';
    final m = member(accountId);
    if (m == null) {
      final former = formerNames[accountId]?.trim().split(RegExp(r'\s+')).first;
      return (former == null || former.isEmpty) ? 'Former member' : former;
    }
    final first = m.displayName.trim().split(RegExp(r'\s+')).first;
    return first.isEmpty ? '@${m.username}' : first;
  }

  factory Conversation.fromJson(Map<String, dynamic> j) => Conversation(
        id: j['id'] as String,
        kind: j['kind'] as String,
        title: j['title'] as String?,
        avatarAttachmentId: j['avatar_attachment_id'] as String?,
        myState: j['my_state'] as String,
        myRole: (j['my_role'] as String?) ?? 'member',
        postPolicy: (j['post_policy'] as String?) ?? 'everyone',
        myJoinedSeq: (j['my_joined_seq'] as num?)?.toInt() ?? 1,
        myReadSeq: _int(j['my_read_seq']),
        unreadCount: _int(j['unread_count']),
        headSeq: _int(j['head_seq']),
        headRev: _int(j['head_rev']),
        updatedAt: DateTime.parse(j['updated_at'] as String),
        members: [for (final m in (j['members'] as List)) Member.fromJson(m as Map<String, dynamic>)],
        formerNames: {
          for (final f in (j['former_members'] as List?) ?? const [])
            (f as Map<String, dynamic>)['account_id'] as String: f['display_name'] as String,
        },
        lastMessage: j['last_message'] == null ? null : Message.fromJson(j['last_message'] as Map<String, dynamic>),
        pinnedAt: j['pinned_at'] == null ? null : DateTime.parse(j['pinned_at'] as String),
        mutedUntil: j['muted_until'] == null ? null : DateTime.parse(j['muted_until'] as String),
        markedUnread: (j['marked_unread'] as bool?) ?? false,
      );
}

/// Human-readable text for a system message.
String describeSystem(Map<String, dynamic> e, String Function(String accountId) name) {
  final actor = name(e['actor'] as String? ?? '');
  final targets = [for (final t in (e['targets'] as List?) ?? const []) name(t as String)];
  String list(List<String> xs) => xs.length <= 2 ? xs.join(' and ') : '${xs.take(xs.length - 1).join(', ')} and ${xs.last}';
  return switch (e['event']) {
    'group_created' => '$actor created “${e['title']}” and added ${list(targets)}',
    'members_added' => '$actor added ${list(targets)}',
    'member_removed' => '$actor removed ${list(targets)}',
    'member_left' => '$actor left',
    'invite_declined' => '$actor declined the invitation',
    'title_changed' => '$actor renamed the group to “${e['title']}”',
    'photo_changed' => e['removed'] == true ? '$actor removed the group photo' : '$actor changed the group photo',
    'role_changed' => e['role'] == 'admin' ? '$actor made ${list(targets)} an admin' : '$actor removed ${list(targets)} as admin',
    'joined_via_link' => '$actor joined using the invite link',
    'call' => _describeCall(e, actor),
    _ => 'Group updated',
  };
}

String _describeCall(Map<String, dynamic> e, String caller) {
  final kind = e['group'] == true ? (e['video'] == true ? 'Group video call' : 'Group call') : (e['video'] == true ? 'Video call' : 'Voice call');
  final d = (e['duration_s'] as num?)?.toInt();
  String dur(int s) => s >= 3600 ? '${s ~/ 3600}h ${(s % 3600) ~/ 60}m' : '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  return switch (e['outcome']) {
    'completed' => d == null ? '📞 $kind' : '📞 $kind · ${dur(d)}',
    'missed' => e['group'] == true ? '📵 Nobody joined $caller’s ${kind.toLowerCase()}' : '📵 Missed ${kind.toLowerCase()} from $caller',
    'declined' => e['group'] == true ? '📵 Nobody joined the ${kind.toLowerCase()}' : '📵 $kind declined',
    'busy' => '📵 $kind — busy',
    'cancelled' => '📵 Cancelled ${kind.toLowerCase()}',
    _ => '📵 $kind failed',
  };
}

String formatBytes(int b) {
  if (b < 1024) return '$b B';
  if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(0)} KB';
  return '${(b / (1024 * 1024)).toStringAsFixed(1)} MB';
}

String formatDuration(Duration d) {
  final s = d.inSeconds;
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}


// --- Status (Phase 4A) ---

class StatusItem {
  StatusItem({required this.id, required this.authorId, required this.kind, required this.createdAt, required this.expiresAt,
      this.body, this.background, this.attachment, this.viewed = false, this.audience, this.viewCount, this.closeFriends = false, this.scheduled = false});

  final String id, authorId, kind; // text | image | video
  final String? body, audience;
  final int? background, viewCount;
  final AttachmentInfo? attachment;
  final DateTime createdAt, expiresAt;
  bool viewed;

  /// Shared with the author's Day Ones list (shown as ✦).
  final bool closeFriends;

  /// Mine, scheduled with "Drop later" and not live yet ([createdAt] is when it drops).
  final bool scheduled;

  factory StatusItem.fromJson(Map<String, dynamic> j) => StatusItem(
        id: j['id'] as String,
        authorId: j['author_id'] as String,
        kind: j['kind'] as String,
        body: j['body'] as String?,
        background: (j['background'] as num?)?.toInt(),
        attachment: j['attachment'] == null ? null : AttachmentInfo.fromJson(j['attachment'] as Map<String, dynamic>),
        createdAt: DateTime.parse(j['created_at'] as String),
        expiresAt: DateTime.parse(j['expires_at'] as String),
        viewed: (j['viewed'] as bool?) ?? false,
        audience: j['audience'] as String?,
        viewCount: (j['view_count'] as num?)?.toInt(),
        closeFriends: (j['close_friends'] as bool?) ?? false,
        scheduled: (j['scheduled'] as bool?) ?? false,
      );
}

/// The built-in "Pingo ✓" account (server migration 00024). Its statuses reach everyone.
const officialAccountId = '01900000-0000-7000-8000-0000000000a1';

class StatusGroup {
  StatusGroup({required this.author, required this.statuses, this.muted = false, this.allViewed = false});

  final Profile author;
  final List<StatusItem> statuses;
  final bool muted;
  bool allViewed;

  /// Official Pingo update: reactions only (no comments or replies).
  bool get isOfficial => author.id == officialAccountId;

  factory StatusGroup.fromJson(Map<String, dynamic> j) => StatusGroup(
        author: Profile.fromJson(j['author'] as Map<String, dynamic>),
        muted: (j['muted'] as bool?) ?? false,
        allViewed: (j['all_viewed'] as bool?) ?? false,
        statuses: [for (final s in (j['statuses'] as List)) StatusItem.fromJson(s as Map<String, dynamic>)],
      );
}

class StatusViewer {
  StatusViewer({required this.user, required this.viewedAt, this.reaction});

  final Profile user;
  final DateTime viewedAt;
  final String? reaction;

  factory StatusViewer.fromJson(Map<String, dynamic> j) => StatusViewer(
        user: Profile.fromJson(j['user'] as Map<String, dynamic>),
        viewedAt: DateTime.parse(j['viewed_at'] as String),
        reaction: j['reaction'] as String?,
      );
}

/// Backgrounds for text statuses (index sent to the server, 0–15).
/// Solid, muted backgrounds for text statuses (white text ≥ 4.5:1 on each).
const statusBackgrounds = [0xFF2F6690, 0xFF3F6E5B, 0xFFA5523A, 0xFF7A4E8C, 0xFF44546A, 0xFFA8476B, 0xFF0B7470, 0xFF3A3A3C];

// --- Communities (Phase 4C) ---

class CommunityChannel {
  CommunityChannel({required this.conversationId, required this.name, required this.kind});

  final String conversationId, name, kind; // kind: text | announcement | board
  bool get isAnnouncement => kind == 'announcement';
  bool get isBoard => kind == 'board';

  factory CommunityChannel.fromJson(Map<String, dynamic> j) =>
      CommunityChannel(conversationId: j['conversation_id'] as String, name: j['name'] as String, kind: j['kind'] as String);
}

class Community {
  Community({
    required this.id,
    required this.handle,
    required this.name,
    required this.description,
    required this.visibility,
    required this.joinMode,
    required this.memberCount,
    this.myRole = '',
    this.myState = '',
    this.channels = const [],
    this.openReports = 0,
    this.pendingRequests = 0,
  });

  final String id, handle, name, description, visibility, joinMode, myRole, myState;
  final int memberCount, openReports, pendingRequests;
  final List<CommunityChannel> channels;

  bool get isPublic => visibility == 'public';
  bool get isMember => myState == 'active';
  int get rank => const {'owner': 3, 'admin': 2, 'moderator': 1}[myRole] ?? 0;

  factory Community.fromJson(Map<String, dynamic> j) => Community(
        id: j['id'] as String,
        handle: j['handle'] as String,
        name: j['name'] as String,
        description: (j['description'] as String?) ?? '',
        visibility: j['visibility'] as String,
        joinMode: j['join_mode'] as String,
        memberCount: _int(j['member_count']),
        myRole: (j['my_role'] as String?) ?? '',
        myState: (j['my_state'] as String?) ?? '',
        openReports: _int(j['open_reports']),
        pendingRequests: _int(j['pending_requests']),
        channels: [for (final c in (j['channels'] as List?) ?? const []) CommunityChannel.fromJson(c as Map<String, dynamic>)],
      );
}

class CommunityMember {
  CommunityMember({required this.user, required this.role, required this.state});

  final Profile user;
  final String role, state;
  int get rank => const {'owner': 3, 'admin': 2, 'moderator': 1}[role] ?? 0;

  factory CommunityMember.fromJson(Map<String, dynamic> j) =>
      CommunityMember(user: Profile.fromJson(j['user'] as Map<String, dynamic>), role: j['role'] as String, state: j['state'] as String);
}

class CommunityReport {
  CommunityReport({required this.id, required this.kind, required this.reason, required this.createdAt, this.target, this.conversationId, this.seq});

  final String id, kind, reason;
  final Profile? target;
  final String? conversationId;
  final int? seq;
  final DateTime createdAt;

  factory CommunityReport.fromJson(Map<String, dynamic> j) => CommunityReport(
        id: j['id'] as String,
        kind: j['target_kind'] as String,
        reason: j['reason'] as String,
        createdAt: DateTime.parse(j['created_at'] as String),
        target: j['target'] == null ? null : Profile.fromJson(j['target'] as Map<String, dynamic>),
        conversationId: j['conversation_id'] as String?,
        seq: (j['seq'] as num?)?.toInt(),
      );
}


/// My status privacy: who sees my statuses by default, and my three lists.
class StatusPrivacy {
  StatusPrivacy({required this.defaultAudience, required this.only, required this.except, required this.close});

  String defaultAudience; // contacts | except | only | close | public
  final List<Profile> only, except, close;

  factory StatusPrivacy.fromJson(Map<String, dynamic> j) {
    List<Profile> people(String k) => [for (final u in (j[k] as List?) ?? const []) Profile.fromJson(u as Map<String, dynamic>)];
    return StatusPrivacy(defaultAudience: (j['default_audience'] as String?) ?? 'contacts', only: people('only'), except: people('except'), close: people('close'));
  }
}
