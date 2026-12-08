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

  Future<void> _message() async {
    setState(() => _busy = true);
    final s = AppScope.of(context);
    try {
      final conv = await s.api.openDirect(widget.user.username);
      s.conversations.upsert(conv);
      if (!mounted) return;
      openChat(context, conv);
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.user;
    final tt = Theme.of(context).textTheme;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: GlassAppBar(title: Text('@${u.username}')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: ListView(
            padding: EdgeInsets.fromLTRB(Space.xxl, MediaQuery.paddingOf(context).top + 60 + Space.xxxl, Space.xxl, Space.xxl),
            children: [
              Center(child: Avatar(name: u.displayName, seed: u.id, size: 96, image: u.avatar)),
              const SizedBox(height: Space.l),
              Text(u.displayName, style: tt.headlineSmall, textAlign: TextAlign.center),
              Text('@${u.username}', style: tt.bodyMedium?.copyWith(color: context.colors.textSecondary), textAlign: TextAlign.center),
              if (u.bio.isNotEmpty) ...[
                const SizedBox(height: Space.l),
                Text(u.bio, style: tt.bodyLarge, textAlign: TextAlign.center),
              ],
              const SizedBox(height: Space.xxl),
              if (_error != null) NoticeBanner(icon: Icons.error_outline, text: _error!, color: context.colors.danger),
              FilledButton.icon(
                key: const Key('profile.message'),
                onPressed: _busy ? null : _message,
                icon: const Icon(Icons.chat_bubble_outline),
                label: const Text('Message'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
