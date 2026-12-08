import 'dart:async';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/api_client.dart';
import '../../core/models.dart';
import '../../design_system/glass.dart';
import '../../design_system/tokens.dart';
import '../../design_system/widgets.dart';
import 'conversation_avatar.dart';
import 'invite_link.dart';
import 'people_picker.dart';

/// Group details: photo, name, members and admin actions. Every action is re-checked by the server.
class GroupInfoScreen extends StatefulWidget {
  const GroupInfoScreen({super.key, required this.conversationId, required this.initial});

  final String conversationId;
  final Conversation initial;

  @override
  State<GroupInfoScreen> createState() => _GroupInfoScreenState();
}

class _GroupInfoScreenState extends State<GroupInfoScreen> {
  late Conversation _c = widget.initial;
  bool _busy = false;
  StreamSubscription<Map<String, dynamic>>? _sub;
  late AppServices _s;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_sub != null) return;
    _s = AppScope.of(context);
    _sub = _s.realtime.events.listen((e) {
      if (e['conversation_id'] == _c.id && e['type'] == 'conversation.updated') _reload();
    });
    _reload();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  String get me => _s.auth.accountId ?? '';

  Future<void> _reload() async {
    try {
      final c = await _s.api.conversation(_c.id);
      if (mounted) setState(() => _c = c);
    } on ApiException catch (e) {
      if (e.status == 404 && mounted) Navigator.of(context).pop();
    }
  }

  Future<void> _run(Future<Object?> Function() action, {String? done}) async {
    setState(() => _busy = true);
    try {
      final r = await action();
      if (r is Conversation) {
        _c = r;
        _s.conversations.upsert(r);
      }
      if (done != null && mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _rename() async {
    final ctl = TextEditingController(text: _c.title);
    final title = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Group name'),
        content: TextField(key: const Key('group.rename'), controller: ctl, autofocus: true, maxLength: 80),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(d, ctl.text.trim()), child: const Text('Save')),
        ],
      ),
    );
    if (title == null || title.isEmpty || title == _c.title) return;
    await _run(() => _s.api.updateGroup(_c.id, title: title));
  }

  Future<void> _photo() async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 85, maxWidth: 1024, maxHeight: 1024);
    if (x == null) return;
    final bytes = await x.readAsBytes();
    await _run(() async {
      final a = await _s.api.upload(_c.id, bytes, kind: 'image', purpose: 'avatar', filename: x.name);
      _s.cache.put(a.id, bytes);
      return _s.api.updateGroup(_c.id, avatarAttachmentId: a.id);
    });
  }

  Future<void> _addPeople() async {
    var picked = <Profile>[];
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => StatefulBuilder(
        builder: (context, set) => SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.75,
          child: Column(children: [
            Expanded(
              child: ListView(children: [
                PeoplePicker(
                  selected: picked,
                  exclude: {for (final m in _c.members) if (m.state == 'active' || m.state == 'requested') m.accountId},
                  onChanged: (v) => set(() => picked = v),
                ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.all(Space.l),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const Key('group.addConfirm'),
                  onPressed: picked.isEmpty ? null : () => Navigator.pop(sheet, true),
                  child: Text('Invite ${picked.length}'),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
    if (ok != true) return;
    await _run(() => _s.api.addMembers(_c.id, [for (final p in picked) p.username]), done: 'Invitations sent');
  }

  Future<void> _member(Member m) async {
    final mine = _c.member(me);
    if (mine == null || !_c.iAmAdmin || m.accountId == me || m.role == 'owner') return;
    final iAmOwner = mine.role == 'owner';
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (m.role == 'member' && m.state == 'active')
            ListTile(leading: const Icon(Icons.shield_outlined), title: const Text('Make admin'), onTap: () => Navigator.pop(sheet, 'promote')),
          if (m.role == 'admin' && iAmOwner)
            ListTile(leading: const Icon(Icons.remove_moderator_outlined), title: const Text('Remove as admin'), onTap: () => Navigator.pop(sheet, 'demote')),
          if (m.role == 'member' || iAmOwner)
            ListTile(
              leading: Icon(Icons.person_remove_outlined, color: context.colors.danger),
              title: Text(m.state == 'requested' ? 'Cancel invitation' : 'Remove from group', style: TextStyle(color: context.colors.danger)),
              onTap: () => Navigator.pop(sheet, 'remove'),
            ),
        ]),
      ),
    );
    switch (choice) {
      case 'promote':
        await _run(() => _s.api.setRole(_c.id, m.accountId, 'admin'));
      case 'demote':
        await _run(() => _s.api.setRole(_c.id, m.accountId, 'member'));
      case 'remove':
        await _run(() async {
          await _s.api.removeMember(_c.id, m.accountId);
          return _s.api.conversation(_c.id);
        });
    }
  }

  Future<void> _leave() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Leave group?'),
        content: Text(_c.myRole == 'owner' ? 'Ownership passes to another member.' : 'You’ll stop receiving messages from this group.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Leave')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _s.api.leave(_c.id);
      _s.conversations.remove(_c.id);
      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final c = context.colors;
    final top = MediaQuery.paddingOf(context).top + 60;
    final members = _c.members.where((m) => m.state == 'active' || m.state == 'requested').toList()
      ..sort((a, b) {
        int rank(Member m) => m.state == 'requested' ? 3 : (m.role == 'owner' ? 0 : (m.role == 'admin' ? 1 : 2));
        return rank(a) != rank(b) ? rank(a) - rank(b) : a.displayName.compareTo(b.displayName);
      });
    final admin = _c.iAmAdmin && _c.myState == 'active';
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: const GlassAppBar(title: Text('Group info')),
      body: ListView(
        padding: EdgeInsets.only(top: top + Space.l, bottom: Space.xxxl),
        children: [
          Center(
            child: Stack(children: [
              ConversationAvatar(conversation: _c, me: me, size: 96),
              if (admin)
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Tooltip(message: 'Change group photo', child: FloatingGlass(borderRadius: BorderRadius.circular(18), fill: c.surface, onTap: _busy ? null : _photo, child: SizedBox(width: 36, height: 36, child: Icon(Icons.photo_camera_outlined, size: 18, color: c.textPrimary)))),
                ),
            ]),
          ),
          const SizedBox(height: Space.m),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Flexible(child: Text(_c.displayTitle(me), style: tt.headlineSmall, textAlign: TextAlign.center)),
            if (admin) Padding(padding: const EdgeInsets.only(left: Space.s), child: Tooltip(message: 'Rename group', child: FloatingGlass(borderRadius: BorderRadius.circular(18), fill: c.surface, onTap: _busy ? null : _rename, child: SizedBox(width: 36, height: 36, child: Icon(Icons.edit_outlined, size: 18, color: c.textPrimary))))),
          ]),
          Text('${members.where((m) => m.state == 'active').length} members', style: tt.bodyMedium?.copyWith(color: c.textSecondary), textAlign: TextAlign.center),
          const SizedBox(height: Space.l),
          if (admin)
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l),
              child: Center(
                child: FloatingGlass(
                  key: const Key('group.add'),
                  borderRadius: BorderRadius.circular(26),
                  fill: c.surface,
                  onTap: _busy ? null : _addPeople,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: Space.xl, vertical: 12),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.person_add_alt_1_outlined, size: 18, color: c.textPrimary),
                      const SizedBox(width: Space.s),
                      Text('Add people', style: tt.labelLarge?.copyWith(fontWeight: FontWeight.w700, color: c.textPrimary, fontSize: 14)),
                    ]),
                  ),
                ),
              ),
            ),
          if (admin && !_c.isChannel)
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l),
              child: GlassCard(
                child: ListTile(
                  key: const Key('group.inviteLink'),
                  leading: CircleAvatar(backgroundColor: c.accent.withValues(alpha: 0.14), child: Icon(Icons.link_rounded, color: c.accent)),
                  title: const Text('Invite with a link'),
                  subtitle: const Text('Share a link anyone can use to join'),
                  onTap: () => showInviteLinkSheet(context, _c),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l),
            child: GlassCard(
              child: Column(children: [
                for (var i = 0; i < members.length; i++) ...[
                  if (i > 0) Divider(height: 1, thickness: 1, indent: 68, color: c.glassStroke),
                  ListTile(
                    leading: Avatar(name: members[i].displayName, seed: members[i].accountId, size: 40, image: members[i].avatar),
                    title: Text(members[i].accountId == me ? '${members[i].displayName} (you)' : members[i].displayName),
                    subtitle: Text('@${members[i].username}${members[i].state == 'requested' ? ' · Invited' : ''}'),
                    trailing: members[i].role == 'member'
                        ? null
                        : Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                            decoration: BoxDecoration(color: c.accent.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(Radii.pill)),
                            child: Text(members[i].role == 'owner' ? 'Owner' : 'Admin', style: tt.labelMedium?.copyWith(color: c.accent)),
                          ),
                    onTap: admin ? () => _member(members[i]) : null,
                  ),
                ],
              ]),
            ),
          ),
          if (_c.myState == 'active')
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.l),
              child: GlassCard(
                child: ListTile(
                  leading: Icon(Icons.logout, color: c.danger),
                  title: Text('Leave group', style: TextStyle(color: c.danger)),
                  onTap: _leave,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
