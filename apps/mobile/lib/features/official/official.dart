import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app.dart';
import '../../core/api_client.dart';
import '../../design_system/layout.dart';
import '../../design_system/tokens.dart';
import '../../design_system/widgets.dart';
import '../ai/pip_screen.dart';
import '../groups/new_group_screen.dart';
import '../home/navigation.dart';
import '../profile/my_profile.dart';
import '../profile/profile_screens.dart';
import '../studio/studio_screen.dart';
import '../updates/update_ui.dart';

/// A post from the official Pingo account.
class Announcement {
  Announcement(this.j);
  final Map<String, dynamic> j;
  String get id => j['id'] as String;
  String get title => j['title'] as String? ?? '';
  String get body => j['body'] as String? ?? '';
  String? get image => j['image_url'] as String?;
  String? get buttonLabel => j['button_label'] as String?;
  String? get buttonAction => j['button_action'] as String?;
  DateTime get createdAt => DateTime.parse(j['created_at'] as String).toLocal();
}

/// The official "Pingo ✓" account: read-only announcements from the Pingo team.
class Official extends ChangeNotifier {
  Official(this.api);

  final ApiClient api;
  static const _storage = FlutterSecureStorage();
  List<Announcement> items = []; // newest first
  String? _seen; // newest announcement id the person has seen

  bool get unread => items.isNotEmpty && items.first.id != _seen;

  Future<void> load() async {
    try {
      _seen ??= await _storage.read(key: 'official_seen');
      final cached = await api.offlineCache.read('official');
      if (cached != null && items.isEmpty) {
        items = [for (final a in jsonDecode(cached) as List) Announcement((a as Map).cast<String, dynamic>())];
        notifyListeners();
      }
      final r = await api.announcements();
      items = [for (final a in r) Announcement(a)];
      await api.offlineCache.write('official', jsonEncode([for (final a in items) a.j]));
      notifyListeners();
    } catch (_) {/* offline: keep the cached posts */}
  }

  Future<void> markSeen() async {
    if (items.isEmpty) return;
    _seen = items.first.id;
    notifyListeners();
    await _storage.write(key: 'official_seen', value: _seen).catchError((_) {});
  }
}

/// Opens what an announcement's button points to.
Future<void> runAnnouncementAction(BuildContext context, String action) async {
  final s = AppScope.of(context);
  if (action.startsWith('https://')) {
    await launchUrl(Uri.parse(action), mode: LaunchMode.externalApplication);
    return;
  }
  switch (action) {
    case 'open:new_chat':
      await openPage<void>(context, (_) => const NewChatScreen());
    case 'open:new_group':
      await openPage<void>(context, (_) => const NewGroupScreen());
    case 'open:pip':
      await openPage<void>(context, (_) => const PipScreen());
    case 'open:sounds':
      await openPage<void>(context, (_) => const SoundsScreen());
    case 'open:studio':
      await openPage<void>(context, (_) => const StudioScreen());
    case 'open:update':
      await s.config.checkUpdate();
      final u = s.config.update;
      if (!context.mounted) return;
      if (u == null) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('You’re on the latest version')));
      } else {
        await showUpdateSheet(context, s.config, u);
      }
    case 'open:status' || 'open:communities' || 'open:profile':
      Navigator.of(context).popUntil((r) => r.isFirst);
      homeTabRequest.value = switch (action) {
        'open:status' => 1,
        'open:communities' => 2,
        _ => 3,
      };
  }
}

/// The Pingo logo with a verified tick.
class OfficialAvatar extends StatelessWidget {
  const OfficialAvatar({super.key, this.size = 48});
  final double size;

  @override
  Widget build(BuildContext context) => Stack(clipBehavior: Clip.none, children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(size / 2),
          child: Image.asset('assets/branding/icon.png', width: size, height: size, fit: BoxFit.cover),
        ),
        Positioned(right: -2, bottom: -2, child: VerifiedTick(size: size * 0.4)),
      ]);
}

class VerifiedTick extends StatelessWidget {
  const VerifiedTick({super.key, this.size = 16});
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Verified',
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(color: const Color(0xFF1D9BF0), shape: BoxShape.circle, border: Border.all(color: context.colors.surface, width: 1.5)),
          child: Icon(Icons.check_rounded, color: Colors.white, size: size * 0.7),
        ),
      );
}

/// Pinned at the top of Chats.
class OfficialTile extends StatelessWidget {
  const OfficialTile({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final c = context.colors;
    return ListenableBuilder(
      listenable: s.official,
      builder: (context, _) {
        final o = s.official;
        final latest = o.items.isEmpty ? null : o.items.first;
        return Material(type: MaterialType.transparency, child: ListTile(
          key: const Key('home.official'),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          leading: const OfficialAvatar(),
          title: Row(children: [
            const Text('Pingo', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(width: 4),
            const VerifiedTick(size: 15),
          ]),
          subtitle: Text(latest?.title ?? 'Official Pingo account', maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(fontWeight: o.unread ? FontWeight.w700 : FontWeight.w400, color: o.unread ? c.textPrimary : null)),
          trailing: o.unread ? Container(width: 10, height: 10, decoration: BoxDecoration(color: c.accent, shape: BoxShape.circle)) : null,
          onTap: () => openPage<void>(context, (_) => const OfficialScreen()),
        ));
      },
    );
  }
}

class OfficialScreen extends StatefulWidget {
  const OfficialScreen({super.key});

  @override
  State<OfficialScreen> createState() => _OfficialScreenState();
}

class _OfficialScreenState extends State<OfficialScreen> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final o = AppScope.of(context).official;
    o.markSeen();
    o.load().then((_) => o.markSeen());
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: InkWell(
          key: const Key('official.info'),
          onTap: () => openPage<void>(context, (_) => const OfficialInfoScreen()),
          child: Row(children: [
          const OfficialAvatar(size: 38),
          const SizedBox(width: Space.m),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [const Text('Pingo'), const SizedBox(width: 4), const VerifiedTick(size: 15)]),
            Text('Official Pingo account', style: tt.bodySmall?.copyWith(color: c.textSecondary)),
          ]),
        ]),
        ),
      ),
      body: ListenableBuilder(
        listenable: s.official,
        builder: (context, _) {
          final items = s.official.items.reversed.toList(); // oldest first, like a chat
          return Column(children: [
            Expanded(
              child: ListView(
                reverse: true,
                padding: const EdgeInsets.all(Space.m),
                children: [
                  for (final a in items.reversed) _post(context, a),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: Space.m),
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(14)),
                        child: Text('This is the official Pingo account. Pingo will never ask for your password.',
                            textAlign: TextAlign.center, style: tt.bodySmall?.copyWith(color: c.accent)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(Space.l),
                child: Text('Only Pingo can send messages', style: tt.bodyMedium?.copyWith(color: c.textSecondary)),
              ),
            ),
          ]);
        },
      ),
    );
  }

  Widget _post(BuildContext context, Announcement a) {
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 420),
        margin: const EdgeInsets.symmetric(vertical: 6),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(22),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 10, offset: const Offset(0, 3))],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.m, Space.m, Space.m, 0),
            child: Row(children: [
              Text('Pingo', style: tt.labelLarge?.copyWith(color: c.accent, fontWeight: FontWeight.w800)),
              const SizedBox(width: 4),
              const VerifiedTick(size: 14),
            ]),
          ),
          if (a.image != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.s, Space.s, Space.s, 0),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Image.network(AppScope.of(context).api.announcementImage(a.image!),
                    fit: BoxFit.cover, height: 220, errorBuilder: (_, _, _) => const SizedBox.shrink()),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.s),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(a.title, style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
              if (a.body.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(a.body, style: tt.bodyLarge)),
              Align(
                alignment: Alignment.centerRight,
                child: Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(formatShortTime(a.createdAt), style: tt.bodySmall?.copyWith(color: c.textSecondary)),
                ),
              ),
            ]),
          ),
          if (a.buttonLabel != null && a.buttonAction != null) ...[
            Divider(height: 1, color: c.textPrimary.withValues(alpha: 0.08)),
            TextButton(
              onPressed: () => runAnnouncementAction(context, a.buttonAction!),
              style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
              child: Text(a.buttonLabel!, style: TextStyle(fontWeight: FontWeight.w700, color: c.accent)),
            ),
          ],
        ]),
      ),
    );
  }
}


/// About the official account: who it is, its website, notifications on/off, security note.
class OfficialInfoScreen extends StatefulWidget {
  const OfficialInfoScreen({super.key});

  @override
  State<OfficialInfoScreen> createState() => _OfficialInfoScreenState();
}

class _OfficialInfoScreenState extends State<OfficialInfoScreen> {
  bool? _muted;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_muted == null) {
      AppScope.of(context).api.officialMuted().then((m) {
        if (mounted) setState(() => _muted = m);
      }).catchError((_) {});
    }
  }

  Future<void> _toggle(bool on) async {
    final api = AppScope.of(context).api;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _muted = !on);
    try {
      await api.setOfficialMuted(!on);
    } on ApiException catch (e) {
      setState(() => _muted = on);
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    final site = AppScope.of(context).api.baseUrl.replaceAll(RegExp(r'/+$'), '');
    Widget card(List<Widget> children) => Padding(
          padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.m),
          child: Material(color: c.surface, borderRadius: BorderRadius.circular(22), clipBehavior: Clip.antiAlias, child: Column(children: children)),
        );
    return Scaffold(
      appBar: AppBar(),
      body: ListView(padding: const EdgeInsets.only(bottom: Space.xxl), children: [
        const SizedBox(height: Space.m),
        const Center(child: OfficialAvatar(size: 120)),
        const SizedBox(height: Space.m),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Text('Pingo', style: tt.headlineMedium?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(width: 6),
          const VerifiedTick(size: 24),
        ]),
        Center(child: Text('Official Pingo account', style: tt.titleSmall?.copyWith(color: c.textSecondary))),
        const SizedBox(height: Space.xl),
        card([
          ListTile(
            leading: Icon(Icons.storefront_outlined, color: c.accent),
            title: const Text('This is the official chat of the Pingo team. We share new features, tips and safety news here. '
                'Pingo is chat by username: your phone number stays private.'),
          ),
          ListTile(
            leading: Icon(Icons.public_rounded, color: c.accent),
            title: Text(site.replaceFirst(RegExp(r'^https?://'), ''), style: TextStyle(color: c.accent, fontWeight: FontWeight.w600)),
            onTap: () => launchUrl(Uri.parse('$site/download'), mode: LaunchMode.externalApplication),
          ),
        ]),
        card([
          SwitchListTile(
            key: const Key('official.notify'),
            secondary: Icon(Icons.notifications_outlined, color: c.accent),
            title: const Text('Notifications'),
            subtitle: Text(_muted == true ? 'Off: you won’t be notified of new posts' : 'On: you’ll be notified of new posts'),
            value: _muted == null ? true : !_muted!,
            onChanged: _muted == null ? null : _toggle,
          ),
          ListTile(
            leading: Icon(Icons.verified_user_outlined, color: c.accent),
            title: const Text('Security'),
            subtitle: const Text('This is an official account of Pingo, marked with the blue tick. Pingo will never ask for your password or login codes.'),
          ),
        ]),
      ]),
    );
  }
}
