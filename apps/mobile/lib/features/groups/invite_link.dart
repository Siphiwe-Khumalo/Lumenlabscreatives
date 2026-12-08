import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../app.dart';
import '../../core/api_client.dart';
import '../../core/models.dart';
import '../../design_system/glass.dart';
import '../../design_system/tokens.dart';
import '../home/navigation.dart';

final _codeRe = RegExp(r'(?:/g/|join=)?([A-Za-z0-9_-]{10,32})\s*$');

/// Accepts a full invite link (…/g/CODE or ?join=CODE) or the bare code.
String? parseInviteCode(String input) => _codeRe.firstMatch(input.trim())?.group(1);

/// Admins: share, reset or turn off the group's invite link.
Future<void> showInviteLinkSheet(BuildContext context, Conversation group) => showGlassSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _InviteSheet(group: group),
    );

class _InviteSheet extends StatefulWidget {
  const _InviteSheet({required this.group});

  final Conversation group;

  @override
  State<_InviteSheet> createState() => _InviteSheetState();
}

class _InviteSheetState extends State<_InviteSheet> {
  String? _link, _error;
  bool _busy = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_link == null && _error == null) _load();
  }

  Future<void> _load({bool reset = false}) async {
    final api = AppScope.of(context).api;
    setState(() => (_busy = true, _error = null));
    try {
      final code = await api.groupInviteCode(widget.group.id, reset: reset);
      _link = api.inviteLink(code);
    } on ApiException catch (e) {
      _error = e.message;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _off() async {
    final api = AppScope.of(context).api;
    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await api.revokeGroupInvite(widget.group.id);
      nav.pop();
      messenger.showSnackBar(const SnackBar(content: Text('Invite link turned off. The old link no longer works.')));
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final c = context.colors;
    final link = _link;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.xl),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Group invite link', style: tt.titleLarge),
          const SizedBox(height: Space.xs),
          Text('Anyone with Pingo who has this link can join “${widget.group.title ?? 'this group'}”. Only share it with people you trust.',
              style: tt.bodyMedium?.copyWith(color: c.textSecondary)),
          const SizedBox(height: Space.l),
          if (_busy) const Center(child: Padding(padding: EdgeInsets.all(Space.l), child: CircularProgressIndicator())),
          if (_error != null) Text(_error!, style: TextStyle(color: c.danger)),
          if (link != null && !_busy) ...[
            Container(
              padding: const EdgeInsets.all(Space.m),
              decoration: BoxDecoration(color: c.textPrimary.withValues(alpha: 0.05), borderRadius: BorderRadius.circular(14)),
              child: Text(link, key: const Key('invite.link'), style: tt.bodyMedium),
            ),
            const SizedBox(height: Space.m),
            FilledButton.icon(
              key: const Key('invite.share'),
              onPressed: () => SharePlus.instance.share(ShareParams(text: 'Join my group “${widget.group.title ?? ''}” on Pingo: $link', subject: 'Join my Pingo group')),
              icon: const Icon(Icons.share_outlined),
              label: const Text('Share link'),
            ),
            const SizedBox(height: Space.s),
            OutlinedButton.icon(
              key: const Key('invite.copy'),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: link));
                if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Link copied')));
              },
              icon: const Icon(Icons.copy_rounded),
              label: const Text('Copy link'),
            ),
            const SizedBox(height: Space.s),
            Row(children: [
              Expanded(child: TextButton(onPressed: () => _load(reset: true), child: const Text('Reset link'))),
              Expanded(child: TextButton(onPressed: _off, child: Text('Turn off link', style: TextStyle(color: c.danger)))),
            ]),
          ],
        ]),
      ),
    );
  }
}

/// Paste a group link (or code), see which group it is, then join.
class JoinGroupScreen extends StatefulWidget {
  const JoinGroupScreen({super.key, this.initial});

  final String? initial;

  @override
  State<JoinGroupScreen> createState() => _JoinGroupScreenState();
}

class _JoinGroupScreenState extends State<JoinGroupScreen> {
  late final _ctrl = TextEditingController(text: widget.initial ?? '');
  Map<String, dynamic>? _preview;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if ((widget.initial ?? '').isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _check());
    } else {
      _fromClipboard();
    }
  }

  Future<void> _fromClipboard() async {
    try {
      final t = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
      if (t.contains('/g/') && parseInviteCode(t) != null && _ctrl.text.isEmpty && mounted) {
        _ctrl.text = t.trim();
        await _check();
      }
    } catch (_) {/* clipboard not available */}
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    final code = parseInviteCode(_ctrl.text);
    if (code == null) {
      setState(() => (_error = 'That doesn’t look like a Pingo group link.', _preview = null));
      return;
    }
    setState(() => (_busy = true, _error = null, _preview = null));
    try {
      final p = await AppScope.of(context).api.previewInvite(code);
      setState(() => _preview = p);
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _join() async {
    final code = parseInviteCode(_ctrl.text);
    if (code == null) return;
    final s = AppScope.of(context);
    setState(() => (_busy = true, _error = null));
    try {
      final conv = await s.api.joinByInvite(code);
      s.conversations.upsert(conv);
      if (!mounted) return;
      Navigator.of(context).pop();
      openChat(context, conv);
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final c = context.colors;
    final p = _preview;
    return Scaffold(
      appBar: AppBar(title: const Text('Join a group')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListView(padding: const EdgeInsets.all(Space.xl), children: [
            Text('Paste the group link someone shared with you.', style: tt.bodyMedium),
            const SizedBox(height: Space.m),
            TextField(
              key: const Key('join.link'),
              controller: _ctrl,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: 'Group link',
                hintText: 'https://…/g/…',
                suffixIcon: IconButton(tooltip: 'Paste', icon: const Icon(Icons.content_paste_rounded), onPressed: () async {
                  final t = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
                  if (t != null) {
                    _ctrl.text = t.trim();
                    await _check();
                  }
                }),
              ),
              onSubmitted: (_) => _check(),
            ),
            const SizedBox(height: Space.m),
            if (p == null) FilledButton(key: const Key('join.check'), onPressed: _busy ? null : _check, child: const Text('Continue')),
            if (p != null) ...[
              Card(
                child: ListTile(
                  leading: const Icon(Icons.groups_rounded),
                  title: Text(p['title'] as String? ?? 'Group'),
                  subtitle: Text('${p['member_count']} members'),
                ),
              ),
              const SizedBox(height: Space.m),
              if (p['already_member'] == true)
                FilledButton(onPressed: _join, child: const Text('You’re already in this group — open it'))
              else
                FilledButton(key: const Key('join.go'), onPressed: _busy ? null : _join, child: const Text('Join group')),
            ],
            if (_busy) const Padding(padding: EdgeInsets.only(top: Space.l), child: LinearProgressIndicator()),
            if (_error != null) Padding(padding: const EdgeInsets.only(top: Space.m), child: Text(_error!, style: TextStyle(color: c.danger))),
          ]),
        ),
      ),
    );
  }
}
