import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/api_client.dart';
import '../../core/models.dart';
import '../../design_system/glass.dart';
import '../../design_system/tokens.dart';
import '../../design_system/widgets.dart';
import '../../design_system/layout.dart';
import '../home/navigation.dart';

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

  Widget _action(BuildContext context, {required Key key, required IconData icon, required String label, required VoidCallback onTap}) {
    final c = context.colors;
    return Expanded(
      child: Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        onTap: _busy ? null : onTap,
        child: Column(children: [
          FloatingGlass(
            key: key,
            borderRadius: BorderRadius.circular(30),
            fill: c.surface,
            onTap: _busy ? null : onTap,
            child: SizedBox(width: 60, height: 60, child: Icon(icon, color: c.textPrimary)),
          ),
          const SizedBox(height: 6),
          Text(label, style: Theme.of(context).textTheme.labelLarge?.copyWith(color: c.textSecondary)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.user;
    final tt = Theme.of(context).textTheme;
    final c = context.colors;
    final top = MediaQuery.paddingOf(context).top;
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListView(
            padding: const EdgeInsets.only(bottom: Space.xxxl),
            children: [
              SizedBox(
                height: 132 + top + 52,
                child: Stack(clipBehavior: Clip.none, children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    height: 132 + top,
                    child: DecoratedBox(decoration: BoxDecoration(color: c.surface, borderRadius: const BorderRadius.vertical(bottom: Radius.circular(36)))),
                  ),
                  Positioned(
                    top: top + 4,
                    left: Space.s,
                    child: IconButton(tooltip: 'Back', onPressed: () => Navigator.of(context).maybePop(), icon: Icon(Icons.arrow_back_rounded, color: c.textPrimary)),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(color: c.canvas, shape: BoxShape.circle),
                        child: Avatar(name: u.displayName, seed: u.id, size: 104, image: u.avatar),
                      ),
                    ),
                  ),
                ]),
              ),
              const SizedBox(height: Space.m),
              Text(Nicknames.of(u.id, u.displayName), style: tt.headlineSmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.5), textAlign: TextAlign.center),
              if (Nicknames.map.containsKey(u.id))
                Text('Their name: ${u.displayName}', style: tt.bodySmall?.copyWith(color: c.textSecondary), textAlign: TextAlign.center),
              const SizedBox(height: 2),
              Text('@${u.username}', style: tt.bodyMedium?.copyWith(color: c.textSecondary), textAlign: TextAlign.center),
              if (u.bio.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(Space.xxxl, Space.m, Space.xxxl, 0),
                  child: Text(u.bio, style: tt.bodyMedium, textAlign: TextAlign.center),
                ),
              const SizedBox(height: Space.xxl),
              if (_error != null) NoticeBanner(icon: Icons.error_outline, text: _error!, color: c.danger),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.xl),
                child: Row(children: [
                  _action(context, key: const Key('profile.message'), icon: Icons.chat_bubble_outline_rounded, label: 'Message', onTap: _message),
                  _action(context, key: const Key('profile.voice'), icon: Icons.call_outlined, label: 'Voice', onTap: () => _call(video: false)),
                  _action(context, key: const Key('profile.video'), icon: Icons.videocam_outlined, label: 'Video', onTap: () => _call(video: true)),
                  if (u.id != (AppScope.of(context).auth.accountId ?? ''))
                    _action(context, key: const Key('profile.nickname'), icon: Icons.edit_note_rounded, label: 'Nickname', onTap: _editNickname),
                ]),
              ),
              if (_busy) const Padding(padding: EdgeInsets.only(top: Space.xl), child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)))),
            ],
          ),
        ),
      ),
    );
  }
}
