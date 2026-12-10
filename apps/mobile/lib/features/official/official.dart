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
  String? get seenId => _seen;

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
  String? _seenBefore; // newest post id the person had seen before opening (for NEW badges)
  bool _init = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_init) return;
    _init = true;
    final o = AppScope.of(context).official;
    _seenBefore = o.seenId;
    o.markSeen();
    o.load().then((_) => o.markSeen());
  }

  /// First emoji in a title (shown big on text-only posts).
  static String? _firstEmoji(String t) {
    for (final r in t.runes) {
      if (r >= 0x1F300 || (r >= 0x2600 && r <= 0x27BF)) return String.fromCharCode(r);
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    final top = MediaQuery.paddingOf(context).top;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      body: ListenableBuilder(
        listenable: s.official,
        builder: (context, _) {
          final items = s.official.items; // newest first
          final seenIdx = _seenBefore == null ? items.length : items.indexWhere((a) => a.id == _seenBefore);
          return Stack(children: [
            CustomScrollView(slivers: [
              // Hero banner.
              SliverToBoxAdapter(
                child: Container(
                  padding: EdgeInsets.fromLTRB(Space.s, top + Space.s, Space.s, Space.xl),
                  decoration: BoxDecoration(
                    borderRadius: const BorderRadius.vertical(bottom: Radius.circular(36)),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: dark ? [const Color(0xFF2B4C7E), const Color(0xFF1F2A55)] : [const Color(0xFFCFE4F7), const Color(0xFFE7E1FA)],
                    ),
                  ),
                  child: Column(children: [
                    Row(children: [
                      IconButton(tooltip: 'Back', onPressed: () => Navigator.of(context).maybePop(), icon: const Icon(Icons.arrow_back_rounded)),
                      const Spacer(),
                      IconButton(
                        key: const Key('official.info'),
                        tooltip: 'About this account',
                        onPressed: () => openPage<void>(context, (_) => const OfficialInfoScreen()),
                        icon: const Icon(Icons.info_outline_rounded),
                      ),
                    ]),
                    const OfficialAvatar(size: 84),
                    const SizedBox(height: Space.s),
                    Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Text('Pingo', style: tt.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                      const SizedBox(width: 6),
                      const VerifiedTick(size: 20),
                    ]),
                    const SizedBox(height: 2),
                    Text('Official Pingo account', style: tt.titleSmall?.copyWith(color: c.textSecondary, fontWeight: FontWeight.w500)),
                    const SizedBox(height: Space.s),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                      decoration: BoxDecoration(color: c.surface.withValues(alpha: 0.7), borderRadius: BorderRadius.circular(20)),
                      child: Text('News, new features & tips from the Pingo team', style: tt.labelMedium?.copyWith(color: c.textSecondary)),
                    ),
                  ]),
                ),
              ),
              if (items.isEmpty)
                const SliverFillRemaining(hasScrollBody: false, child: Center(child: CircularProgressIndicator()))
              else
                SliverPadding(
                  // Room for the floating "Only Pingo can send messages" pill (taller with big text).
                  padding: EdgeInsets.fromLTRB(Space.l, Space.l, Space.l, 96 + 44 * MediaQuery.textScalerOf(context).scale(1) + MediaQuery.paddingOf(context).bottom),
                  sliver: SliverList.list(children: [
                    for (var i = 0; i < items.length; i++) _post(context, items[i], isNew: i < seenIdx),
                    Padding(
                      padding: const EdgeInsets.only(top: Space.s),
                      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Icon(Icons.verified_user_outlined, size: 14, color: c.textSecondary),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text('Pingo will never ask for your password or login codes.',
                              textAlign: TextAlign.center, style: tt.bodySmall?.copyWith(color: c.textSecondary)),
                        ),
                      ]),
                    ),
                  ]),
                ),
            ]),
            // Read-only note, floating.
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: SafeArea(
                top: false,
                child: Center(
                  child: Container(
                    margin: const EdgeInsets.only(bottom: Space.m),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    decoration: BoxDecoration(
                      color: c.surface,
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 18, offset: const Offset(0, 6))],
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.lock_outline_rounded, size: 15, color: c.textSecondary),
                      const SizedBox(width: 6),
                      Text('Only Pingo can send messages', style: tt.labelLarge?.copyWith(color: c.textSecondary)),
                    ]),
                  ),
                ),
              ),
            ),
          ]);
        },
      ),
    );
  }

  String _ago(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'Just now';
    if (d.inMinutes < 60) return '${d.inMinutes}m ago';
    if (d.inHours < 24) return '${d.inHours}h ago';
    if (d.inDays < 7) return '${d.inDays}d ago';
    return formatShortTime(t);
  }

  Widget _post(BuildContext context, Announcement a, {required bool isNew}) {
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final api = AppScope.of(context).api;
    final emoji = _firstEmoji(a.title);
    final hue = (a.id.codeUnits.fold<int>(0, (x, y) => x * 31 + y) % 360).toDouble();
    final meta = Row(children: [
      const OfficialAvatar(size: 22),
      const SizedBox(width: 8),
      Text('Pingo', style: tt.labelLarge?.copyWith(fontWeight: FontWeight.w800)),
      const SizedBox(width: 4),
      const VerifiedTick(size: 13),
      const SizedBox(width: 6),
      Text('· ${_ago(a.createdAt)}', style: tt.labelMedium?.copyWith(color: c.textSecondary)),
      const Spacer(),
      if (isNew)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(color: c.accent, borderRadius: BorderRadius.circular(10)),
          child: Text('NEW', style: TextStyle(color: c.onAccent, fontWeight: FontWeight.w800, fontSize: 11, letterSpacing: 0.6)),
        ),
    ]);
    Widget cover;
    if (a.image != null) {
      cover = SizedBox(
        height: 210,
        child: Stack(fit: StackFit.expand, children: [
          Image.network(api.announcementImage(a.image!), fit: BoxFit.cover, errorBuilder: (_, _, _) => ColoredBox(color: c.accent.withValues(alpha: 0.2))),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0xB0000000)], stops: [0.45, 1]),
            ),
          ),
          Positioned(
            left: Space.m,
            right: Space.m,
            bottom: Space.m,
            child: Text(a.title, maxLines: 3, overflow: TextOverflow.ellipsis,
                style: tt.titleLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w800, height: 1.15, shadows: const [Shadow(blurRadius: 8)])),
          ),
        ]),
      );
    } else {
      cover = Container(
        height: 110,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              HSLColor.fromAHSL(1, hue, dark ? 0.45 : 0.6, dark ? 0.32 : 0.84).toColor(),
              HSLColor.fromAHSL(1, (hue + 50) % 360, dark ? 0.40 : 0.55, dark ? 0.26 : 0.9).toColor(),
            ],
          ),
        ),
        alignment: Alignment.center,
        child: emoji != null
            ? Text(emoji, style: const TextStyle(fontSize: 54))
            : Icon(Icons.campaign_rounded, size: 52, color: c.accent),
      );
    }
    final hasButton = a.buttonLabel != null && a.buttonAction != null;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.l),
      child: Material(
        color: c.surface,
        borderRadius: BorderRadius.circular(26),
        clipBehavior: Clip.antiAlias,
        elevation: 0,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            border: isNew ? Border.all(color: c.accent.withValues(alpha: 0.5), width: 1.5) : null,
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            cover,
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.m, Space.m, Space.m, Space.m),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                meta,
                if (a.image == null) ...[
                  const SizedBox(height: Space.s),
                  Text(a.title, style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w800, height: 1.2)),
                ],
                if (a.body.isNotEmpty) ...[
                  const SizedBox(height: Space.s),
                  Text(a.body, style: tt.bodyLarge?.copyWith(height: 1.4)),
                ],
                if (hasButton) ...[
                  const SizedBox(height: Space.m),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () => runAnnouncementAction(context, a.buttonAction!),
                      style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14), shape: const StadiumBorder()),
                      icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                      label: Text(a.buttonLabel!, style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ),
                ],
              ]),
            ),
          ]),
        ),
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
