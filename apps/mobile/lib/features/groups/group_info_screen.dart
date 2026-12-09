import 'dart:async';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/api_client.dart';
import '../../core/models.dart';
import '../../design_system/glass.dart';
import '../../design_system/tokens.dart';
import '../../design_system/profile_hero.dart';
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
    final ok = await showGlassSheet<bool>(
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
    final choice = await showGlassSheet<String>(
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
    final members = _c.members.where((m) => m.state == 'active' || m.state == 'requested').toList()
      ..sort((a, b) {
        int rank(Member m) => m.state == 'requested' ? 3 : (m.role == 'owner' ? 0 : (m.role == 'admin' ? 1 : 2));
        return rank(a) != rank(b) ? rank(a) - rank(b) : a.displayName.compareTo(b.displayName);
      });
    final admin = _c.iAmAdmin && _c.myState == 'active';
    final count = members.where((m) => m.state == 'active').length;
    final title = _c.displayTitle(me);
    final canCall = !_c.isChannel && _c.myState == 'active';
    return Scaffold(
      body: ListView(
        padding: const EdgeInsets.only(bottom: Space.xxxl),
        children: [
          ProfileHero(
            seed: _c.id,
            title: title,
            subtitle: 'Group · $count member${count == 1 ? '' : 's'}',
            actions: [if (admin) HeroIconButton(icon: Icons.edit_rounded, tooltip: 'Rename group', onTap: _busy ? () {} : _rename)],
            avatar: Stack(clipBehavior: Clip.none, children: [
              ConversationAvatar(conversation: _c, me: me, size: 124),
              if (admin)
                Positioned(
                  right: -2,
                  bottom: -2,
                  child: Semantics(
                    button: true,
                    label: 'Change group photo',
                    excludeSemantics: true,
                    child: GestureDetector(
                      onTap: _busy ? null : _photo,
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(color: c.accent, shape: BoxShape.circle, border: Border.all(color: c.canvas, width: 3)),
                        child: Icon(Icons.photo_camera_rounded, size: 17, color: c.onAccent),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
          const SizedBox(height: Space.xl),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.l),
            child: Row(children: [
              if (canCall) HeroAction(icon: Icons.call_rounded, label: 'Call', primary: true, onTap: () => _s.calls.start(_c.id, title, video: false)),
              if (canCall) HeroAction(icon: Icons.videocam_rounded, label: 'Video', onTap: () => _s.calls.start(_c.id, title, video: true)),
              if (admin) HeroAction(key: const Key('group.add'), icon: Icons.person_add_alt_1_rounded, label: 'Add', onTap: _busy ? null : _addPeople),
              if (admin && !_c.isChannel) HeroAction(key: const Key('group.inviteLink'), icon: Icons.link_rounded, label: 'Invite link', onTap: () => showInviteLinkSheet(context, _c)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.l + Space.s, Space.xl, Space.l, Space.s),
            child: Text('$count MEMBER${count == 1 ? '' : 'S'}', style: TextStyle(color: c.textSecondary, fontWeight: FontWeight.w700, fontSize: 12, letterSpacing: 1.1)),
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
