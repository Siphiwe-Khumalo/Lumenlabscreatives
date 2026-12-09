import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/api_client.dart';
import '../../core/models.dart';
import '../../design_system/glass.dart';
import '../../design_system/tokens.dart';
import '../../design_system/profile_hero.dart';
import '../../design_system/widgets.dart';
import '../../design_system/layout.dart';
import '../groups/conversation_avatar.dart';
import '../home/navigation.dart';
import 'safety.dart';

/// Find people by username (discovery is by username only — no suggestions or rankings).
class NewChatScreen extends StatefulWidget {
  const NewChatScreen({super.key});

  @override
  State<NewChatScreen> createState() => _NewChatScreenState();
}

class _NewChatScreenState extends State<NewChatScreen> {
  final _query = TextEditingController();
  Timer? _debounce;
  List<Profile> _results = [];
  bool _searching = false;
  String? _error;

  void _onChanged(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () => _search(q));
  }

  Future<void> _search(String q) async {
    if (q.trim().replaceFirst('@', '').length < 2) {
      setState(() => _results = []);
      return;
    }
    setState(() => _searching = true);
    try {
      final r = await AppScope.of(context).api.searchUsers(q.trim());
      if (mounted && _query.text == q) setState(() => (_results = r, _error = null));
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top + 60;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: const GlassAppBar(title: Text('New chat')),
      body: ListView(
        padding: EdgeInsets.only(top: top + Space.m, bottom: Space.xxxl),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.l),
            child: TextField(
              key: const Key('search.field'),
              controller: _query,
              autofocus: true,
              autocorrect: false,
              decoration: InputDecoration(
                hintText: 'Search by username',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searching ? const Padding(padding: EdgeInsets.all(14), child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))) : null,
              ),
              onChanged: _onChanged,
            ),
          ),
          if (_query.text.trim().isEmpty)
            ListTile(
              key: const Key('newchat.self'),
              leading: CircleAvatar(backgroundColor: context.colors.accent.withValues(alpha: 0.14), child: Icon(Icons.bookmark_rounded, color: context.colors.accent)),
              title: const Text('Message yourself'),
              subtitle: const Text('Notes, links and files just for you'),
              onTap: () async {
                final s = AppScope.of(context);
                try {
                  final conv = await s.api.openDirect(s.auth.profile?.username ?? '');
                  s.conversations.upsert(conv);
                  if (context.mounted) openChat(context, conv);
                } on ApiException catch (e) {
                  setState(() => _error = e.message);
                }
              },
            ),
          if (_error != null) NoticeBanner(icon: Icons.error_outline, text: _error!, color: context.colors.danger),
          if (_results.isEmpty && _query.text.trim().length >= 2 && !_searching)
            const Padding(padding: EdgeInsets.all(Space.xxl), child: Text('No one found with that username.', textAlign: TextAlign.center)),
          for (final u in _results)
            ListTile(
              key: Key('search.result.${u.username}'),
              leading: Avatar(name: u.displayName, seed: u.id, image: u.avatar),
              title: Text(u.displayName),
              subtitle: Text('@${u.username}'),
              onTap: () => openPage<void>(context, (_) => UserProfileScreen(user: u)),
            ),
        ],
      ),
    );
  }
}

class UserProfileScreen extends StatefulWidget {
  const UserProfileScreen({super.key, required this.user});

  final Profile user;

  @override
  State<UserProfileScreen> createState() => _UserProfileScreenState();
}

class _UserProfileScreenState extends State<UserProfileScreen> {
  bool _busy = false;
  String? _error;

  Future<Conversation?> _direct() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final s = AppScope.of(context);
    try {
      final conv = await s.api.openDirect(widget.user.username);
      s.conversations.upsert(conv);
      return conv;
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
      return null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// A private name for this person that only you see.
  Future<void> _editNickname() async {
    final s = AppScope.of(context);
    final u = widget.user;
    final ctrl = TextEditingController(text: Nicknames.map[u.id] ?? '');
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nickname'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Only you will see this name for ${u.displayName}. They won’t be told.'),
          const SizedBox(height: Space.m),
          TextField(
            key: const Key('nickname.field'),
            controller: ctrl,
            autofocus: true,
            maxLength: 40,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Nickname'),
            onSubmitted: (v) => Navigator.pop(ctx, v),
          ),
        ]),
        actions: [
          if (Nicknames.map.containsKey(u.id)) TextButton(onPressed: () => Navigator.pop(ctx, ''), child: const Text('Remove')),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(key: const Key('nickname.save'), onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('Save')),
        ],
      ),
    );
    if (result == null || !mounted) return;
    try {
      await s.api.setNickname(u.id, result);
      final m = Map<String, String>.from(Nicknames.map);
      if (result.trim().isEmpty) {
        m.remove(u.id);
      } else {
        m[u.id] = result.trim().split(RegExp(r'\s+')).join(' ');
      }
      Nicknames.map = m;
      await s.conversations.load();
      if (mounted) setState(() {});
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _message() async {
    final conv = await _direct();
    if (conv != null && mounted) openChat(context, conv);
  }

  Future<void> _call({required bool video}) async {
    final conv = await _direct();
    if (conv == null || !mounted) return;
    final s = AppScope.of(context);
    openChat(context, conv);
    s.calls.start(conv.id, widget.user.displayName, video: video);
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.user;
    final s = AppScope.of(context);
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    final me = s.auth.accountId ?? '';
    final isMe = u.id == me;
    final common = [
      for (final cv in s.conversations.items)
        if (cv.isGroup && !cv.isChannel && cv.members.any((m) => m.accountId == u.id && m.state == 'active')) cv,
    ];
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.only(bottom: Space.xxxl),
            children: [
              ProfileHero(
                seed: u.id,
                avatar: Avatar(name: u.displayName, seed: u.id, size: 124, image: u.avatar),
                title: Nicknames.of(u.id, u.displayName),
                subtitle: '@${u.username}',
                caption: Nicknames.map.containsKey(u.id) ? 'Their name: ${u.displayName}' : null,
                thought: u.bio,
              ),
              const SizedBox(height: Space.xl),
              if (_error != null) NoticeBanner(icon: Icons.error_outline, text: _error!, color: c.danger),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.l),
                child: Row(children: [
                  HeroAction(key: const Key('profile.message'), icon: Icons.chat_bubble_rounded, label: 'Message', primary: true, onTap: _busy ? null : _message),
                  HeroAction(key: const Key('profile.voice'), icon: Icons.call_rounded, label: 'Voice', onTap: _busy ? null : () => _call(video: false)),
                  HeroAction(key: const Key('profile.video'), icon: Icons.videocam_rounded, label: 'Video', onTap: _busy ? null : () => _call(video: true)),
                  if (!isMe) HeroAction(key: const Key('profile.nickname'), icon: Icons.edit_note_rounded, label: 'Nickname', onTap: _editNickname),
                ]),
              ),
              if (_busy) const Padding(padding: EdgeInsets.only(top: Space.l), child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)))),
              HeroSection(
                title: 'Info',
                child: Column(children: [
                  ListTile(
                    leading: Icon(Icons.alternate_email_rounded, color: c.accent),
                    title: Text(u.username),
                    subtitle: const Text('Username — tap to copy'),
                    onTap: () async {
                      await Clipboard.setData(ClipboardData(text: '@${u.username}'));
                      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Username copied')));
                    },
                  ),
                  if (u.bio.isNotEmpty) ListTile(leading: Icon(Icons.format_quote_rounded, color: c.accent), title: Text(u.bio), subtitle: const Text('Thought')),
                ]),
              ),
              if (!isMe)
                HeroSection(
                  title: 'Safety',
                  child: ListenableBuilder(
                    listenable: s.conversations,
                    builder: (context, _) {
                      final blocked = Blocks.ids.contains(u.id);
                      return Column(children: [
                        ListTile(
                          key: const Key('profile.block'),
                          leading: Icon(blocked ? Icons.lock_open_rounded : Icons.block_rounded, color: c.danger),
                          title: Text(blocked ? 'Unblock ${u.displayName}' : 'Block ${u.displayName}', style: TextStyle(color: c.danger, fontWeight: FontWeight.w600)),
                          subtitle: Text(blocked ? 'They can’t message or call you right now' : 'They won’t be able to message or call you'),
                          onTap: () => toggleBlock(context, u.id, u.displayName),
                        ),
                        ListTile(
                          key: const Key('profile.report'),
                          leading: Icon(Icons.flag_outlined, color: c.danger),
                          title: Text('Report ${u.displayName}', style: TextStyle(color: c.danger, fontWeight: FontWeight.w600)),
                          subtitle: const Text('Tell the Pingo team about a problem'),
                          onTap: () => reportUser(context, u.id, u.displayName),
                        ),
                      ]);
                    },
                  ),
                ),
              if (common.isNotEmpty)
                HeroSection(
                  title: '${common.length} group${common.length == 1 ? '' : 's'} in common',
                  child: Column(children: [
                    for (final g in common)
                      ListTile(
                        leading: ConversationAvatar(conversation: g, me: me, size: 40),
                        title: Text(g.displayTitle(me), maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text('${g.members.where((m) => m.state == 'active').length} members', style: tt.bodySmall),
                        onTap: () => openChat(context, g),
                      ),
                  ]),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
