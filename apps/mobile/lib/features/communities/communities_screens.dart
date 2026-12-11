import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/api_client.dart';
import '../../core/models.dart';
import '../../design_system/glass.dart';
import '../../design_system/layout.dart';
import '../../design_system/tokens.dart';
import '../../design_system/widgets.dart';
import '../home/navigation.dart';
import 'editorial_screens.dart';
import 'waves_art.dart';

const _roleLabels = {'owner': 'Owner', 'admin': 'Admin', 'moderator': 'Moderator', 'member': 'Member'};

void _snack(BuildContext context, String text) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(text)));

Future<T?> _guard<T>(BuildContext context, Future<T> Function() f) async {
  try {
    return await f();
  } on ApiException catch (e) {
    if (context.mounted) _snack(context, e.message);
    return null;
  }
}

/// Community avatar: a rounded square with initials (or the community image when set).
class CommunityBadge extends StatelessWidget {
  const CommunityBadge({super.key, required this.community, this.size = 52});

  final Community community;
  final double size;

  @override
  Widget build(BuildContext context) => Avatar(name: community.name, seed: community.id, size: size, square: true);
}

class _VisibilityChip extends StatelessWidget {
  const _VisibilityChip({required this.community});

  final Community community;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final public = community.isPublic;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: c.textPrimary.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(12)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(public ? Icons.public_rounded : Icons.lock_outline_rounded, size: 14, color: c.textSecondary),
        const SizedBox(width: 4),
        Text(public ? 'Public' : 'Private', style: Theme.of(context).textTheme.labelMedium?.copyWith(color: c.textSecondary)),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Tab: my communities + discovery

class CommunitiesTab extends StatefulWidget {
  const CommunitiesTab({super.key});

  @override
  State<CommunitiesTab> createState() => _CommunitiesTabState();
}

class _CommunitiesTabState extends State<CommunitiesTab> {
  final _q = TextEditingController();
  Timer? _debounce;
  List<Community>? _mine;
  List<Community>? _found;
  String? _error;
  StreamSubscription<Map<String, dynamic>>? _sub;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_sub != null) return;
    final s = AppScope.of(context);
    _sub = s.realtime.events.listen((e) {
      if (e['type'] == 'community.updated') _load();
    });
    _load();
  }

  Future<void> _load() async {
    try {
      final api = AppScope.of(context).api;
      final mine = await api.myCommunities();
      final found = await api.discoverCommunities(_q.text);
      if (mounted) setState(() => (_mine = mine, _found = found, _error = null));
    } on ApiException catch (e) {
      if (mounted) setState(() => (_error = e.message, _mine ??= const []));
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  void _open(Community cm) => openPage<void>(context, (_) => CommunityScreen(communityId: cm.id, initial: cm)).then((_) => _load());

  void _startWave() => openPage<Community>(context, (_) => const CreateCommunityScreen()).then((cm) {
        _load();
        if (cm != null && mounted) _open(cm);
      });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    final mineIds = {for (final m in _mine ?? const <Community>[]) m.id};
    final discover = (_found ?? const <Community>[]).where((x) => !mineIds.contains(x.id)).toList();
    Widget tile(Community cm) => ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: 4),
          leading: SizedBox(
            width: 56,
            height: 56,
            child: Stack(clipBehavior: Clip.none, children: [
              WaveCover(community: cm, width: 56, height: 56, radius: 16),
              Positioned(right: -4, bottom: -4, child: DecoratedBox(
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(9), border: Border.all(color: c.surface, width: 2)),
                child: CommunityBadge(community: cm, size: 24),
              )),
            ]),
          ),
          title: Text(cm.name, style: tt.titleMedium),
          subtitle: Text(
              '@${cm.handle} · ${cm.memberCount} tuned in${cm.myState == 'requested' ? ' · Requested' : ''}',
              style: tt.bodySmall),
          trailing: cm.isMember && cm.rank > 0 ? Text(_roleLabels[cm.myRole]!, style: tt.labelMedium?.copyWith(color: c.accent)) : null,
          onTap: () => _open(cm),
        );
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(padding: const EdgeInsets.only(bottom: 130), children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.xl, Space.l, Space.m, Space.s),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Tune in to what’s happening', style: tt.bodyMedium?.copyWith(color: c.textSecondary, fontWeight: FontWeight.w500)),
                    Text('Waves', style: TextStyle(color: c.textPrimary, fontSize: 32, fontWeight: FontWeight.w800, letterSpacing: -1)),
                  ]),
                ),
                Tooltip(
                  message: 'Start a Wave',
                  child: FloatingGlass(
                    key: const Key('communities.create'),
                    borderRadius: BorderRadius.circular(23),
                    fill: c.surface,
                    onTap: _startWave,
                    child: SizedBox(width: 46, height: 46, child: Icon(Icons.add_rounded, color: c.textPrimary)),
                  ),
                ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.s),
              child: GlassMaterial(
                tier: GlassTier.control,
                borderRadius: BorderRadius.circular(26),
                child: TextField(
                  key: const Key('communities.search'),
                  controller: _q,
                  decoration: InputDecoration(
                    hintText: 'Search Waves',
                    suffixIcon: _q.text.isEmpty
                        ? null
                        : IconButton(tooltip: 'Clear', icon: const Icon(Icons.close_rounded), onPressed: () {
                            _q.clear();
                            _load();
                          }),
                    prefixIcon: Icon(Icons.search_rounded, color: c.textSecondary),
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  onChanged: (_) {
                    _debounce?.cancel();
                    _debounce = Timer(const Duration(milliseconds: 300), _load);
                  },
                ),
              ),
            ),
            if (_error != null) NoticeBanner(icon: Icons.error_outline, text: _error!, color: c.danger),
            if (_q.text.trim().isEmpty) ...[
              _WaveHero(onStart: _startWave),
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.xl, Space.l, Space.xl, Space.s),
                child: Text('Explore by vibe', style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.3)),
              ),
              SizedBox(
                height: 132,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: Space.l),
                  itemCount: waveVibes.length,
                  separatorBuilder: (_, _) => const SizedBox(width: Space.s),
                  itemBuilder: (context, i) => _VibeTile(vibe: waveVibes[i], onTap: () {
                    _q.text = waveVibes[i].search;
                    _load();
                  }),
                ),
              ),
              const EditorialSection(),
            ],
            if (_mine == null) const Padding(padding: EdgeInsets.all(Space.xxl), child: Center(child: CircularProgressIndicator())),
            if (_mine != null && _mine!.isNotEmpty) ...[
              Padding(padding: const EdgeInsets.fromLTRB(Space.xl, Space.l, Space.xl, Space.xs), child: Text('YOUR WAVES', style: tt.labelLarge?.copyWith(color: c.textSecondary, letterSpacing: 0.8))),
              for (final cm in _mine!) tile(cm),
            ],
            if (_found != null) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.xl, Space.xl, Space.xl, Space.xs),
                child: Text(_q.text.trim().isEmpty ? 'DISCOVER' : 'RESULTS', style: tt.labelLarge?.copyWith(color: c.textSecondary, letterSpacing: 0.8)),
              ),
              if (discover.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(Space.xl),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_q.text.trim().isEmpty ? 'No public Waves yet. Start the first one!' : 'No Waves about “${_q.text.trim()}” yet.',
                        style: tt.bodyMedium?.copyWith(color: c.textSecondary)),
                    const SizedBox(height: Space.s),
                    FilledButton.icon(onPressed: _startWave, icon: const Icon(Icons.waves_rounded), label: const Text('Start a Wave')),
                  ]),
                ),
              for (final cm in discover) tile(cm),
            ],
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.xl, Space.xl, Space.xl, 0),
              child: Text('Only public Waves can be found here. Private Waves are joined with an invite code.\n$wavePhotoCredits.', style: tt.bodySmall),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.m),
                child: TextButton.icon(
                  key: const Key('communities.invite'),
                  icon: const Icon(Icons.key_outlined),
                  label: const Text('I have an invite code'),
                  onPressed: () async {
                    final ctl = TextEditingController();
                    final code = await showDialog<String>(
                      context: context,
                      builder: (d) => AlertDialog(
                        title: const Text('Invite code'),
                        content: TextField(controller: ctl, autofocus: true, decoration: const InputDecoration(hintText: 'Paste the code')),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
                          TextButton(onPressed: () => Navigator.pop(d, ctl.text), child: const Text('Open')),
                        ],
                      ),
                    );
                    if (code != null && code.trim().isNotEmpty && context.mounted) await openInvite(context, code);
                    _load();
                  },
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Create

class CreateCommunityScreen extends StatefulWidget {
  const CreateCommunityScreen({super.key});

  @override
  State<CreateCommunityScreen> createState() => _CreateCommunityScreenState();
}

class _CreateCommunityScreenState extends State<CreateCommunityScreen> {
  final _name = TextEditingController(), _handle = TextEditingController(), _desc = TextEditingController();
  String _visibility = 'public', _join = 'open';
  bool _busy = false;
  String? _error;

  Future<void> _create() async {
    setState(() => (_busy = true, _error = null));
    try {
      final cm = await AppScope.of(context).api.createCommunity(
          handle: _handle.text, name: _name.text, description: _desc.text, visibility: _visibility, joinMode: _visibility == 'private' && _join == 'open' ? 'invite' : _join);
      if (mounted) Navigator.of(context).pop(cm);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final top = MediaQuery.paddingOf(context).top + 60;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: GlassAppBar(title: const Text('New Wave'), actions: [
        TextButton(key: const Key('community.createSubmit'), onPressed: _busy ? null : _create, child: const Text('Create')),
      ]),
      body: ListView(padding: EdgeInsets.fromLTRB(Space.xl, top + Space.l, Space.xl, Space.xxxl), children: [
        TextField(key: const Key('community.name'), controller: _name, maxLength: 60, decoration: const InputDecoration(labelText: 'Name')),
        const SizedBox(height: Space.s),
        TextField(
            key: const Key('community.handle'),
            controller: _handle,
            maxLength: 30,
            autocorrect: false,
            decoration: const InputDecoration(labelText: 'Handle', prefixText: '@', helperText: 'Lowercase letters, numbers and _')),
        const SizedBox(height: Space.s),
        TextField(controller: _desc, maxLength: 500, minLines: 2, maxLines: 4, decoration: const InputDecoration(labelText: 'Description')),
        const SizedBox(height: Space.l),
        Text('Who can find it', style: tt.labelLarge),
        const SizedBox(height: Space.s),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'public', icon: Icon(Icons.public_rounded), label: Text('Public')),
            ButtonSegment(value: 'private', icon: Icon(Icons.lock_outline_rounded), label: Text('Private')),
          ],
          selected: {_visibility},
          onSelectionChanged: (v) => setState(() => (_visibility = v.first, _join = v.first == 'private' ? 'invite' : 'open')),
        ),
        const SizedBox(height: Space.l),
        Text('How people join', style: tt.labelLarge),
        const SizedBox(height: Space.s),
        SegmentedButton<String>(
          segments: [
            if (_visibility == 'public') const ButtonSegment(value: 'open', label: Text('Anyone')),
            const ButtonSegment(value: 'request', label: Text('Approval')),
            const ButtonSegment(value: 'invite', label: Text('Invite only')),
          ],
          selected: {_join},
          onSelectionChanged: (v) => setState(() => _join = v.first),
        ),
        const SizedBox(height: Space.l),
        Text(
            _visibility == 'public'
                ? 'Public communities can be found by anyone and are not end-to-end encrypted.'
                : 'Private communities are hidden from search; people join with an invite link. Not end-to-end encrypted yet.',
            style: tt.bodySmall),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: Space.m), child: Text(_error!, style: TextStyle(color: context.colors.danger))),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Community home

class CommunityScreen extends StatefulWidget {
  const CommunityScreen({super.key, required this.communityId, this.initial, this.invite});

  final String communityId;
  final Community? initial;
  final String? invite;

  @override
  State<CommunityScreen> createState() => _CommunityScreenState();
}

class _CommunityScreenState extends State<CommunityScreen> {
  late Community? _c = widget.initial;
  bool _busy = false;
  StreamSubscription<Map<String, dynamic>>? _sub;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_sub != null) return;
    _sub = AppScope.of(context).realtime.events.listen((e) {
      if (e['type'] == 'community.updated' && e['community_id'] == widget.communityId) _reload();
    });
    _reload();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _reload() async {
    final api = AppScope.of(context).api;
    var c = await _guard(context, () => api.community(widget.communityId));
    // Older communities get their "What's happening" board the first time a member opens them.
    if (c != null && c.isMember && !c.channels.any((ch) => ch.isBoard) && mounted) {
      c = await _guard(context, () => api.ensureBoard(widget.communityId)) ?? c;
    }
    if (c != null) {
      for (final ch in c.channels) {
        ChannelCommunity.map[ch.conversationId] = c.id;
      }
    }
    if (c != null && mounted) setState(() => _c = c);
  }

  Future<void> _join() async {
    setState(() => _busy = true);
    final c = await _guard(context, () => AppScope.of(context).api.joinCommunity(widget.communityId, invite: widget.invite));
    if (mounted) setState(() => (_busy = false, _c = c ?? _c));
  }

  Future<void> _leave() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('Leave ${_c!.name}?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Leave')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _guard(context, () => AppScope.of(context).api.leaveCommunity(widget.communityId));
    _reload();
  }

  Future<void> _openChannel(CommunityChannel ch) async {
    final s = AppScope.of(context);
    final conv = await _guard(context, () => s.api.conversation(ch.conversationId));
    if (conv != null && mounted) openChat(context, conv);
  }

  @override
  Widget build(BuildContext context) {
    final cm = _c;
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    final top = MediaQuery.paddingOf(context).top + 60;
    if (cm == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final mod = cm.isMember && cm.rank >= 1, admin = cm.isMember && cm.rank >= 2;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: GlassAppBar(title: Text(cm.name), actions: [
        if (admin)
          IconButton(
            tooltip: 'Wave settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => openPage<void>(context, (_) => CommunitySettingsScreen(community: cm)).then((_) => _reload()),
          ),
      ]),
      body: RefreshIndicator(
        onRefresh: _reload,
        child: ListView(padding: EdgeInsets.fromLTRB(Space.l, top + Space.l, Space.l, Space.xxxl), children: [
          GlassCard(
            borderRadius: BorderRadius.circular(Radii.sheet),
            child: Column(children: [
              Stack(clipBehavior: Clip.none, alignment: Alignment.bottomCenter, children: [
                WaveCover(community: cm, height: 150, width: double.infinity, radius: 0),
                Positioned(
                  bottom: -38,
                  child: DecoratedBox(
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(26), border: Border.all(color: c.surface, width: 4), boxShadow: Brand.shadow(context, strength: 0.6)),
                    child: CommunityBadge(community: cm, size: 76),
                  ),
                ),
              ]),
              const SizedBox(height: 46),
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.xl),
                child: Column(children: [
              const SizedBox(height: Space.m),
              Text(cm.name, style: tt.headlineSmall?.copyWith(fontWeight: FontWeight.w800), textAlign: TextAlign.center),
              Text('@${cm.handle}', style: tt.bodyMedium?.copyWith(color: c.textSecondary)),
              const SizedBox(height: Space.s),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                _VisibilityChip(community: cm),
                const SizedBox(width: Space.s),
                Text('${cm.memberCount} tuned in', style: tt.bodySmall),
              ]),
              if (cm.description.isNotEmpty) ...[
                const SizedBox(height: Space.m),
                Text(cm.description, style: tt.bodyMedium, textAlign: TextAlign.center),
              ],
              const SizedBox(height: Space.l),
              if (!cm.isMember)
                FilledButton(
                  key: const Key('community.join'),
                  onPressed: _busy || cm.myState == 'requested' ? null : _join,
                  child: Text(cm.myState == 'requested'
                      ? 'Request sent'
                      : (cm.joinMode == 'request' && widget.invite == null ? 'Ask to tune in' : 'Tune in')),
                )
              else
                Wrap(spacing: Space.s, runSpacing: Space.s, alignment: WrapAlignment.center, children: [
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                    onPressed: () => openPage<void>(context, (_) => CommunityMembersScreen(community: cm)).then((_) => _reload()),
                    icon: const Icon(Icons.people_outline_rounded),
                    label: Text('Members${mod && cm.pendingRequests > 0 ? ' · ${cm.pendingRequests} waiting' : ''}'),
                  ),
                  if (mod)
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                      onPressed: () => openPage<void>(context, (_) => CommunityReportsScreen(community: cm)).then((_) => _reload()),
                      icon: const Icon(Icons.flag_outlined),
                      label: Text('Reports${cm.openReports > 0 ? ' · ${cm.openReports}' : ''}'),
                    ),
                  if (cm.myRole != 'owner')
                    TextButton(onPressed: _leave, child: Text('Leave', style: TextStyle(color: c.danger))),
                ]),
              if (cm.isPublic)
                Padding(
                  padding: const EdgeInsets.only(top: Space.m),
                  child: Text('Public Wave: not end-to-end encrypted, anyone who tunes in can read the channels.',
                      style: tt.bodySmall, textAlign: TextAlign.center),
                ),
                ]),
              ),
            ]),
          ),
          const SizedBox(height: Space.xl),
          if (cm.isMember)
            for (final ch in cm.channels.where((ch) => ch.isBoard))
              Padding(
                padding: const EdgeInsets.only(bottom: Space.l),
                child: Semantics(
                  button: true,
                  label: 'What’s happening. News, events, lost and found and things for sale',
                  excludeSemantics: true,
                  onTap: () => _openChannel(ch),
                  child: Material(
                    color: c.accent,
                    borderRadius: BorderRadius.circular(24),
                    child: InkWell(
                      key: const Key('community.board'),
                      borderRadius: BorderRadius.circular(24),
                      onTap: () => _openChannel(ch),
                      child: Padding(
                        padding: const EdgeInsets.all(Space.l),
                        child: Row(children: [
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(color: c.onAccent.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(16)),
                            child: Icon(Icons.newspaper_rounded, color: c.onAccent),
                          ),
                          const SizedBox(width: Space.m),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('What’s happening', style: tt.titleMedium?.copyWith(color: c.onAccent, fontWeight: FontWeight.w800)),
                              Text('News, events, lost & found, for sale', style: tt.bodySmall?.copyWith(color: c.onAccent.withValues(alpha: 0.85))),
                            ]),
                          ),
                          Icon(Icons.chevron_right_rounded, color: c.onAccent),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
          Padding(padding: const EdgeInsets.only(left: Space.s, bottom: Space.s), child: Text('CHANNELS', style: tt.labelLarge?.copyWith(color: c.textSecondary, letterSpacing: 0.8))),
          if (!cm.isMember)
            Padding(padding: const EdgeInsets.all(Space.l), child: Text('Join to read and take part in the channels.', style: tt.bodyMedium?.copyWith(color: c.textSecondary)))
          else
            Container(
              decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(Radii.card)),
              child: Column(children: [
                for (final ch in cm.channels.where((ch) => !ch.isBoard))
                  ListTile(
                    leading: CircleAvatar(
                      backgroundColor: c.accent.withValues(alpha: 0.10),
                      child: Icon(ch.isAnnouncement ? Icons.campaign_outlined : Icons.tag_rounded, color: c.accent, size: 20),
                    ),
                    title: Text(ch.name, style: tt.titleMedium),
                    subtitle: Text(ch.isAnnouncement ? 'Announcements · admins and moderators post' : 'Open discussion', style: tt.bodySmall),
                    onTap: () => _openChannel(ch),
                  ),
              ]),
            ),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Members & roles

class CommunityMembersScreen extends StatefulWidget {
  const CommunityMembersScreen({super.key, required this.community});

  final Community community;

  @override
  State<CommunityMembersScreen> createState() => _CommunityMembersScreenState();
}

class _CommunityMembersScreenState extends State<CommunityMembersScreen> {
  List<CommunityMember>? _members;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_members == null) _load();
  }

  Future<void> _load() async {
    final m = await _guard(context, () => AppScope.of(context).api.communityMembers(widget.community.id));
    if (m != null && mounted) setState(() => _members = m);
  }

  Future<void> _act(CommunityMember m) async {
    final me = widget.community;
    final myRank = me.rank;
    if (m.rank >= myRank) return;
    final actions = <(String, String, IconData)>[
      if (m.state == 'requested') ...[('approve', 'Approve request', Icons.check_rounded), ('reject', 'Decline request', Icons.close_rounded)],
      if (m.state == 'active') ...[
        if (myRank >= 2 && m.role != 'moderator') ('role:moderator', 'Make moderator', Icons.shield_outlined),
        if (myRank >= 3 && m.role != 'admin') ('role:admin', 'Make admin', Icons.admin_panel_settings_outlined),
        if (m.role != 'member') ('role:member', 'Remove role', Icons.remove_moderator_outlined),
        if (myRank >= 3) ('role:owner', 'Transfer ownership', Icons.workspace_premium_outlined),
        ('remove', 'Remove from community', Icons.person_remove_outlined),
        if (myRank >= 2) ('ban', 'Ban', Icons.block_rounded),
      ],
    ];
    final pick = await showGlassSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sh) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: Avatar(name: m.user.displayName, seed: m.user.id, image: m.user.avatar), title: Text(m.user.displayName), subtitle: Text('@${m.user.username}')),
          for (final (a, label, icon) in actions)
            ListTile(
              leading: Icon(icon, color: a == 'ban' || a == 'remove' ? context.colors.danger : null),
              title: Text(label, style: TextStyle(color: a == 'ban' || a == 'remove' ? context.colors.danger : null)),
              onTap: () => Navigator.pop(sh, a),
            ),
        ]),
      ),
    );
    if (pick == null || !mounted) return;
    await _guard(context, () => AppScope.of(context).api.moderate(me.id, m.user.id, pick));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final c = context.colors;
    final top = MediaQuery.paddingOf(context).top + 60;
    final ms = _members;
    final waiting = ms?.where((m) => m.state == 'requested').toList() ?? [];
    final active = ms?.where((m) => m.state == 'active').toList() ?? [];
    Widget row(CommunityMember m) => ListTile(
          leading: Avatar(name: m.user.displayName, seed: m.user.id, size: 42, image: m.user.avatar),
          title: Text(m.user.id == AppScope.of(context).auth.accountId ? '${m.user.displayName} (you)' : m.user.displayName),
          subtitle: Text('@${m.user.username}'),
          trailing: m.role == 'member'
              ? null
              : Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: c.accent.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(10)),
                  child: Text(_roleLabels[m.role]!, style: tt.labelMedium?.copyWith(color: c.accent)),
                ),
          onTap: widget.community.rank > m.rank ? () => _act(m) : null,
        );
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: GlassAppBar(title: const Text('Members')),
      body: ms == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: EdgeInsets.only(top: top + Space.s, bottom: Space.xxxl), children: [
              if (waiting.isNotEmpty) ...[
                Padding(padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.xs), child: Text('WAITING FOR APPROVAL', style: tt.labelLarge?.copyWith(color: c.textSecondary))),
                for (final m in waiting) row(m),
              ],
              Padding(padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.xs), child: Text('${active.length} MEMBERS', style: tt.labelLarge?.copyWith(color: c.textSecondary))),
              for (final m in active) row(m),
            ]),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Reports (moderators)

class CommunityReportsScreen extends StatefulWidget {
  const CommunityReportsScreen({super.key, required this.community});

  final Community community;

  @override
  State<CommunityReportsScreen> createState() => _CommunityReportsScreenState();
}

class _CommunityReportsScreenState extends State<CommunityReportsScreen> {
  List<CommunityReport>? _reports;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_reports == null) _load();
  }

  Future<void> _load() async {
    final r = await _guard(context, () => AppScope.of(context).api.communityReports(widget.community.id));
    if (r != null && mounted) setState(() => _reports = r);
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top + 60;
    final rs = _reports;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: GlassAppBar(title: const Text('Reports')),
      body: rs == null
          ? const Center(child: CircularProgressIndicator())
          : rs.isEmpty
              ? const EmptyState(icon: Icons.verified_outlined, title: 'All clear', body: 'No open reports.')
              : ListView(padding: EdgeInsets.only(top: top + Space.s), children: [
                  for (final r in rs)
                    ListTile(
                      leading: Icon(r.kind == 'message' ? Icons.chat_bubble_outline_rounded : Icons.person_outline_rounded),
                      title: Text(r.reason),
                      subtitle: Text('${r.kind == 'message' ? 'Message' : 'Member'}${r.target != null ? ' by ${r.target!.displayName}' : ''} · ${formatShortTime(r.createdAt)}'),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        IconButton(
                          tooltip: 'Dismiss',
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => _guard(context, () => AppScope.of(context).api.resolveReport(widget.community.id, r.id, 'dismissed')).then((_) => _load()),
                        ),
                        IconButton(
                          tooltip: 'Mark handled',
                          icon: const Icon(Icons.check_rounded),
                          onPressed: () => _guard(context, () => AppScope.of(context).api.resolveReport(widget.community.id, r.id, 'actioned')).then((_) => _load()),
                        ),
                      ]),
                    ),
                ]),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Settings (admins)

class CommunitySettingsScreen extends StatefulWidget {
  const CommunitySettingsScreen({super.key, required this.community});

  final Community community;

  @override
  State<CommunitySettingsScreen> createState() => _CommunitySettingsScreenState();
}

class _CommunitySettingsScreenState extends State<CommunitySettingsScreen> {
  late final _name = TextEditingController(text: widget.community.name);
  late final _desc = TextEditingController(text: widget.community.description);
  late String _join = widget.community.joinMode;
  final _channel = TextEditingController();
  bool _announcement = false;
  String? _invite;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final tt = Theme.of(context).textTheme;
    final top = MediaQuery.paddingOf(context).top + 60;
    final cm = widget.community;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: GlassAppBar(title: const Text('Wave settings')),
      body: ListView(padding: EdgeInsets.fromLTRB(Space.xl, top + Space.l, Space.xl, Space.xxxl), children: [
        TextField(controller: _name, maxLength: 60, decoration: const InputDecoration(labelText: 'Name')),
        TextField(controller: _desc, maxLength: 500, minLines: 2, maxLines: 4, decoration: const InputDecoration(labelText: 'Description')),
        const SizedBox(height: Space.s),
        Text('How people join', style: tt.labelLarge),
        const SizedBox(height: Space.s),
        SegmentedButton<String>(
          segments: [
            if (cm.isPublic) const ButtonSegment(value: 'open', label: Text('Anyone')),
            const ButtonSegment(value: 'request', label: Text('Approval')),
            const ButtonSegment(value: 'invite', label: Text('Invite only')),
          ],
          selected: {_join},
          onSelectionChanged: (v) => setState(() => _join = v.first),
        ),
        const SizedBox(height: Space.l),
        FilledButton(
          onPressed: () async {
            final r = await _guard(context, () => s.api.updateCommunity(cm.id, name: _name.text, description: _desc.text, joinMode: _join));
            if (r != null && context.mounted) _snack(context, 'Saved');
          },
          child: const Text('Save changes'),
        ),
        const Divider(height: 48),
        Text('Invite link', style: tt.titleMedium),
        const SizedBox(height: Space.s),
        if (_invite != null) SelectableText('pingo invite: $_invite', style: tt.bodyMedium),
        OutlinedButton.icon(
          onPressed: () async {
            final code = await _guard(context, () => s.api.createInvite(cm.id));
            if (code == null) return;
            await Clipboard.setData(ClipboardData(text: code));
            if (context.mounted) {
              setState(() => _invite = code);
              _snack(context, 'Invite code copied (valid 7 days)');
            }
          },
          icon: const Icon(Icons.link_rounded),
          label: const Text('Create invite code'),
        ),
        const Divider(height: 48),
        Text('New channel', style: tt.titleMedium),
        const SizedBox(height: Space.s),
        TextField(controller: _channel, decoration: const InputDecoration(labelText: 'Channel name', prefixText: '#')),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Announcement channel'),
          subtitle: const Text('Only admins and moderators can post'),
          value: _announcement,
          onChanged: (v) => setState(() => _announcement = v),
        ),
        OutlinedButton.icon(
          onPressed: () async {
            final r = await _guard(context, () => s.api.createChannel(cm.id, _channel.text, _announcement ? 'announcement' : 'text'));
            if (r != null && context.mounted) {
              _channel.clear();
              _snack(context, 'Channel created');
            }
          },
          icon: const Icon(Icons.add_rounded),
          label: const Text('Create channel'),
        ),
      ]),
    );
  }
}

/// Join a private community from an invite code.
Future<void> openInvite(BuildContext context, String code) async {
  final cm = await _guard(context, () => AppScope.of(context).api.communityByInvite(code.trim()));
  if (cm == null || !context.mounted) return;
  openPage<void>(context, (_) => CommunityScreen(communityId: cm.id, initial: cm, invite: code.trim()));
}


/// The Waves hero: a real South African photo with the idea in one line.
class _WaveHero extends StatelessWidget {
  const _WaveHero({required this.onStart});
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, 0),
      child: GlassMaterial(
        tier: GlassTier.pane,
        borderRadius: BorderRadius.circular(28),
        child: SizedBox(
          height: 200,
          child: Stack(fit: StackFit.expand, children: [
            Image.asset(waveHeroAsset, fit: BoxFit.cover, cacheWidth: 1080),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.black.withValues(alpha: 0.0), Colors.black.withValues(alpha: 0.62)]),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(Space.l),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.end, children: [
                const Text('Find your Wave 🌊', style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900, letterSpacing: -0.4, shadows: [Shadow(blurRadius: 8)])),
                const SizedBox(height: 4),
                const Text('Braai crews, campus, business, church, sport: tune in to the people and places you care about.',
                    style: TextStyle(color: Colors.white, fontSize: 13.5, height: 1.3, shadows: [Shadow(blurRadius: 6)])),
                const SizedBox(height: Space.s),
                Semantics(
                  button: true,
                  label: 'Start a Wave',
                  excludeSemantics: true,
                  onTap: onStart,
                  child: FloatingGlass(
                    borderRadius: BorderRadius.circular(20),
                    fill: c.accent,
                    onTap: onStart,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.waves_rounded, color: c.onAccent, size: 18),
                        const SizedBox(width: 6),
                        Text('Start a Wave', style: TextStyle(color: c.onAccent, fontWeight: FontWeight.w800)),
                      ]),
                    ),
                  ),
                ),
              ]),
            ),
            Positioned(right: 12, top: 10, child: Text('Photo: Sweet Life / Unsplash', style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 10))),
          ]),
        ),
      ),
    );
  }
}

/// A photo tile for a vibe (category); tapping searches Waves for it.
class _VibeTile extends StatelessWidget {
  const _VibeTile({required this.vibe, required this.onTap});
  final WaveVibe vibe;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: 'Explore ${vibe.label}',
        excludeSemantics: true,
        onTap: onTap,
        child: FloatingGlass(
          borderRadius: BorderRadius.circular(20),
          tier: GlassTier.pane,
          onTap: onTap,
          child: SizedBox(
            width: 112,
            height: 132,
            child: Stack(fit: StackFit.expand, children: [
              Image.asset(vibe.asset, fit: BoxFit.cover, cacheWidth: 360),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Colors.black.withValues(alpha: 0.65)], stops: const [0.35, 1]),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(10),
                child: Align(
                  alignment: Alignment.bottomLeft,
                  child: Text(vibe.label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13.5, height: 1.15, shadows: [Shadow(blurRadius: 6)])),
                ),
              ),
            ]),
          ),
        ),
      );
}
