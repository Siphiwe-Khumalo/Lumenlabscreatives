import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/api_client.dart';
import '../../design_system/appearance.dart';
import '../../design_system/glass.dart';
import '../../design_system/tokens.dart';
import '../../design_system/widgets.dart';
import '../calls/ringer.dart';
import '../chat/chat_look_sheet.dart';
import '../studio/studio_screen.dart';
import '../updates/feature_gate.dart';
import '../updates/update_ui.dart';
import '../lock/app_lock.dart';
import 'avatar_picker.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

/// "My space": a calm hero (picture, name, username, about) and a short list of places to go.
/// Everything else lives on its own sub-page so this screen never becomes a settings dump.
class MyProfileScreen extends StatelessWidget {
  const MyProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    return Scaffold(
      body: ListView(
        padding: const EdgeInsets.only(bottom: 140),
        children: [
          ListenableBuilder(
            listenable: s.auth,
            builder: (context, _) {
              final p = s.auth.profile;
              final unverified = p != null && (p.email ?? '').isNotEmpty && !p.emailVerified;
              return Column(children: [
                _Cover(
                  avatar: Semantics(
                    button: true,
                    label: 'Change profile picture',
                    child: InkWell(
                      key: const Key('me.avatar'),
                      customBorder: const CircleBorder(),
                      onTap: () => showAvatarPicker(context),
                      child: Stack(clipBehavior: Clip.none, children: [
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(color: c.canvas, shape: BoxShape.circle),
                          child: Avatar(name: p?.displayName ?? '?', seed: p?.id ?? '', size: 104, image: p?.avatar),
                        ),
                        Positioned(
                          right: 2,
                          bottom: 2,
                          child: Container(
                            padding: const EdgeInsets.all(7),
                            decoration: BoxDecoration(color: c.accent, shape: BoxShape.circle, border: Border.all(color: c.canvas, width: 3)),
                            child: Icon(Icons.photo_camera_rounded, size: 16, color: c.onAccent),
                          ),
                        ),
                      ]),
                    ),
                  ),
                ),
                const SizedBox(height: Space.m),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.xxl),
                  child: Text(p?.displayName ?? '', style: tt.headlineSmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.5), textAlign: TextAlign.center),
                ),
                const SizedBox(height: 2),
                Text('@${p?.username ?? ''}', style: tt.bodyMedium?.copyWith(color: c.textSecondary)),
                Padding(
                  padding: const EdgeInsets.fromLTRB(Space.xxxl, Space.m, Space.xxxl, 0),
                  child: Text(
                    (p?.bio ?? '').isEmpty ? 'Add a line about yourself' : p!.bio,
                    key: const Key('me.bio'),
                    style: tt.bodyMedium?.copyWith(color: (p?.bio ?? '').isEmpty ? c.textSecondary : c.textPrimary),
                    textAlign: TextAlign.center,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (unverified)
                  Padding(
                    padding: const EdgeInsets.only(top: Space.s),
                    child: Text('${p.email} · not verified yet', key: const Key('me.emailUnverified'), style: tt.bodySmall?.copyWith(color: c.warning)),
                  ),
                const SizedBox(height: Space.l),
                FloatingGlass(
                  key: const Key('me.edit'),
                  borderRadius: BorderRadius.circular(26),
                  fill: c.surface,
                  onTap: () => _push(context, const EditProfileScreen()),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: Space.xl, vertical: 12),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.edit_outlined, size: 18, color: c.textPrimary),
                      const SizedBox(width: Space.s),
                      Text('Edit profile', style: tt.labelLarge?.copyWith(fontWeight: FontWeight.w700, color: c.textPrimary, fontSize: 14)),
                    ]),
                  ),
                ),
              ]);
            },
          ),
          const SizedBox(height: Space.xxl),
          _Group(children: [
            _Row(key: const Key('me.appearance'), icon: Icons.palette_outlined, title: 'Appearance', subtitle: 'Theme, colours, wallpapers', onTap: () => _push(context, const AppearanceScreen())),
            ListenableBuilder(
              listenable: s.auth,
              builder: (context, _) => _Row(
                key: const Key('me.privacy'),
                icon: Icons.lock_outline_rounded,
                title: 'Privacy',
                subtitle: (s.auth.profile?.showOnline ?? false) ? 'Online status shown' : 'Online status hidden',
                onTap: () => _push(context, const PrivacyScreen()),
              ),
            ),
            _Row(key: const Key('me.sounds'), icon: Icons.music_note_outlined, title: 'Calls & sounds', subtitle: 'Ringtone, test notifications', onTap: () => _push(context, const SoundsScreen())),
          ]),
          _Group(children: [
            _Row(key: const Key('me.twofactor'), icon: Icons.shield_outlined, title: 'Two-step sign-in', subtitle: 'Authenticator app code at login', onTap: () => _push(context, const TwoFactorScreen())),
            ListenableBuilder(
              listenable: s.lock,
              builder: (context, _) => _Row(key: const Key('me.applock'), icon: Icons.pin_outlined, title: 'App lock', subtitle: s.lock.enabled ? 'On · ${s.lock.length}-digit PIN' : 'Ask for a PIN when Pingo opens', onTap: () => _push(context, const AppLockSetupScreen())),
            ),
            _Row(key: const Key('me.devices'), icon: Icons.devices_outlined, title: 'Devices', subtitle: 'Where you’re signed in', onTap: () => _push(context, const DevicesScreen())),
          ]),
          FeatureGate('studio', child: _Group(children: [
            _Row(
              key: const Key('me.studio'),
              icon: Icons.auto_awesome_outlined,
              title: 'Pingo Studio',
              subtitle: 'Stickers, GIFs, themes and wallpapers',
              onTap: () => _push(context, const StudioScreen()),
            ),
          ])),
          _Group(children: [
            ListenableBuilder(
              listenable: s.config,
              builder: (context, _) => _Row(
                icon: Icons.info_outline_rounded,
                title: 'About Pingo',
                subtitle: s.config.update == null ? 'Version and updates' : 'Update available',
                dot: s.config.update != null,
                onTap: () => _push(context, const AboutScreen()),
              ),
            ),
            _Row(
              key: const Key('me.logout'),
              icon: Icons.logout_rounded,
              title: 'Log out',
              danger: true,
              onTap: () async {
                await s.auth.logout();
                if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
              },
            ),
          ]),
        ],
      ),
    );
  }
}

void _push(BuildContext context, Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

/// Soft accent-toned banner behind the picture. (Uploading a custom cover picture needs a server
/// field that does not exist yet, so the banner follows the chosen accent colour for now.)
class _Cover extends StatelessWidget {
  const _Cover({required this.avatar});

  final Widget avatar;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final top = MediaQuery.paddingOf(context).top;
    final band = 132.0 + top;
    return SizedBox(
      height: band + 52,
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: band,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: const BorderRadius.vertical(bottom: Radius.circular(36)),
            ),
          ),
        ),
        Positioned(left: 0, right: 0, bottom: 0, child: Center(child: avatar)),
      ]),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l),
      child: GlassCard(child: Column(children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Divider(height: 1, thickness: 1, indent: 68, color: c.glassStroke),
            children[i],
          ],
        ]),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({super.key, required this.icon, required this.title, this.subtitle, this.onTap, this.danger = false, this.dot = false});

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final bool danger, dot;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    final tint = danger ? c.danger : c.accent;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 60),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.s),
          child: Row(children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(color: tint.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(11)),
              child: Icon(icon, size: 20, color: tint),
            ),
            const SizedBox(width: Space.l),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(title, style: tt.bodyLarge?.copyWith(fontWeight: FontWeight.w600, color: danger ? c.danger : c.textPrimary)),
                if (subtitle != null) Text(subtitle!, style: tt.bodySmall?.copyWith(color: c.textSecondary), maxLines: 1, overflow: TextOverflow.ellipsis),
              ]),
            ),
            if (dot) Container(width: 8, height: 8, margin: const EdgeInsets.only(right: Space.s), decoration: BoxDecoration(color: Brand.unreadDot, shape: BoxShape.circle)),
            if (!danger) Icon(Icons.chevron_right_rounded, color: c.textSecondary),
          ]),
        ),
      ),
    );
  }
}

/// Shared frame for sub-pages: glass bar, centred column, consistent padding.
class _Page extends StatelessWidget {
  const _Page({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: GlassAppBar(title: Text(title)),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListView(
            padding: EdgeInsets.fromLTRB(Space.l, MediaQuery.paddingOf(context).top + 60 + Space.l, Space.l, Space.xxxl),
            children: children,
          ),
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title, {this.hint, required this.child});

  final String title;
  final String? hint;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.xxl),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.only(left: Space.xs, bottom: Space.s),
          child: Text(title, style: tt.labelLarge?.copyWith(color: c.textSecondary, fontWeight: FontWeight.w700)),
        ),
        child,
        if (hint != null) Padding(padding: const EdgeInsets.only(left: Space.xs, top: Space.s), child: Text(hint!, style: tt.bodySmall?.copyWith(color: c.textSecondary))),
      ]),
    );
  }
}

class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({super.key});

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  final _form = GlobalKey<FormState>();
  TextEditingController? _name, _bio;
  bool _busy = false;
  String? _message;
  bool _isError = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_name != null) return;
    final p = AppScope.of(context).auth.profile;
    _name = TextEditingController(text: p?.displayName ?? '');
    _bio = TextEditingController(text: p?.bio ?? '');
  }

  @override
  void dispose() {
    _name?.dispose();
    _bio?.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => (_busy = true, _message = null));
    try {
      await AppScope.of(context).auth.updateProfile(displayName: _name!.text.trim(), bio: _bio!.text.trim());
      if (mounted) setState(() => (_message = 'Profile saved', _isError = false));
    } on ApiException catch (e) {
      if (mounted) setState(() => (_message = e.message, _isError = true));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return _Page(title: 'Edit profile', children: [
      Form(
        key: _form,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextFormField(
            key: const Key('me.displayName'),
            controller: _name,
            decoration: const InputDecoration(labelText: 'Display name'),
            validator: (v) => (v ?? '').trim().isEmpty ? 'Enter a display name' : ((v ?? '').trim().length > 64 ? 'Too long' : null),
          ),
          const SizedBox(height: Space.l),
          TextFormField(
            key: const Key('me.bioField'),
            controller: _bio,
            maxLength: 160,
            maxLines: 3,
            minLines: 2,
            decoration: const InputDecoration(labelText: 'About'),
          ),
          if (_message != null) NoticeBanner(icon: _isError ? Icons.error_outline : Icons.check_circle_outline, text: _message!, color: _isError ? c.danger : c.success),
          const SizedBox(height: Space.l),
          FilledButton(key: const Key('me.save'), onPressed: _busy ? null : _save, child: const Text('Save')),
        ]),
      ),
    ]);
  }
}

class AppearanceScreen extends StatelessWidget {
  const AppearanceScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final tt = Theme.of(context).textTheme;
    return _Page(title: 'Appearance', children: [
      ListenableBuilder(
        listenable: s.appearance,
        builder: (context, _) {
          final ap = s.appearance;
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _Section(
              'Theme',
              child: SizedBox(
                width: double.infinity,
                child: SegmentedButton<ThemeMode>(
                  segments: const [
                    ButtonSegment(value: ThemeMode.system, label: Text('System')),
                    ButtonSegment(value: ThemeMode.light, label: Text('Light')),
                    ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
                  ],
                  selected: {ap.mode},
                  onSelectionChanged: (v) => ap.setMode(v.first),
                ),
              ),
            ),
            _Section(
              'Theme colour',
              hint: 'One colour for buttons, highlights and your message bubbles.',
              child: Wrap(spacing: Space.s, runSpacing: Space.s, children: [
                for (final o in accentOptions) AccentSwatch(color: o.light, label: 'Accent ${o.name}', selected: ap.accent == o.id, onTap: () => ap.setAccent(o.id)),
              ]),
            ),
            _Section(
              'My message bubbles',
              child: Wrap(spacing: Space.s, runSpacing: Space.s, crossAxisAlignment: WrapCrossAlignment.center, children: [
                ChoiceChip(label: const Text('Match accent'), selected: ap.bubble == 'accent', onSelected: (_) => ap.setBubble('accent')),
                for (final o in accentOptions) AccentSwatch(color: o.light, size: 36, label: 'Bubbles ${o.name}', selected: ap.bubble == o.id, onTap: () => ap.setBubble(o.id)),
              ]),
            ),
            _Section('Chat theme', child: ChatThemePicker(selected: ap.chatTheme, onPick: ap.setChatTheme)),
            _Section(
              'Chat wallpaper',
              hint: 'To change one chat only, use the palette button inside that chat.',
              child: WallpaperPicker(selected: ap.wallpaper, onPick: ap.setWallpaper),
            ),
            _Section(
              'Interface style',
              hint: ap.motion == 'smooth'
                  ? 'Liquid glass: solid charcoal black with clear glass buttons and floating controls.'
                  : 'Standard: clean solid surfaces with your phone’s usual transitions.',
              child: SizedBox(
                width: double.infinity,
                child: SegmentedButton<String>(
                  key: const Key('me.motion'),
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: 'standard', label: Text('Standard'), icon: Icon(Icons.crop_square_rounded)),
                    ButtonSegment(value: 'smooth', label: Text('Liquid glass'), icon: Icon(Icons.water_drop_outlined)),
                  ],
                  selected: {ap.motion == 'smooth' ? 'smooth' : 'standard'},
                  onSelectionChanged: (v) => ap.setMotion(v.first),
                ),
              ),
            ),
            SwitchListTile(
              key: const Key('me.reduceMotion'),
              contentPadding: const EdgeInsets.symmetric(horizontal: Space.xs),
              title: const Text('Reduce motion'),
              subtitle: const Text('Solid surfaces and minimal animation. Easier on the eyes and battery.'),
              value: ap.motion == 'reduced',
              onChanged: (v) => ap.setMotion(v ? 'reduced' : 'standard'),
            ),
            Center(child: TextButton.icon(onPressed: ap.reset, icon: const Icon(Icons.restart_alt_rounded), label: Text('Reset appearance', style: tt.labelLarge))),
          ]);
        },
      ),
    ]);
  }
}

class PrivacyScreen extends StatelessWidget {
  const PrivacyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    void fail(ApiException e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }

    return _Page(title: 'Privacy', children: [
      ListenableBuilder(
        listenable: s.auth,
        builder: (context, _) => GlassCard(child: Column(children: [
            SwitchListTile(
              key: const Key('me.showOnline'),
              title: const Text('Show when I’m online'),
              subtitle: const Text('Only your contacts see it. If you turn it off, you won’t see theirs either.'),
              value: s.auth.profile?.showOnline ?? false,
              onChanged: (v) async {
                try {
                  s.auth.setProfile(await s.api.setShowOnline(v));
                  s.presence.load();
                } on ApiException catch (e) {
                  fail(e);
                }
              },
            ),
            Divider(height: 1, color: c.glassStroke),
            SwitchListTile(
              key: const Key('me.readReceipts'),
              title: const Text('Read receipts'),
              subtitle: const Text('If you turn this off, you won’t send or see read receipts. Off by default.'),
              value: s.auth.profile?.readReceipts ?? false,
              onChanged: (v) async {
                try {
                  s.auth.setProfile(await s.api.setReadReceipts(v));
                } on ApiException catch (e) {
                  fail(e);
                }
              },
            ),
          ]),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(Space.xs, Space.m, Space.xs, 0),
        child: Text('Your phone number is never shown to anyone, and nobody can find you by it.', style: tt.bodySmall?.copyWith(color: c.textSecondary)),
      ),
    ]);
  }
}

class SoundsScreen extends StatelessWidget {
  const SoundsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final c = context.colors;
    return PopScope(
      onPopInvokedWithResult: (_, _) => Ringer.stopPreview(),
      child: _Page(title: 'Calls & sounds', children: [
        ListenableBuilder(
          listenable: s.appearance,
          builder: (context, _) => _Section(
            'Ringtone',
            hint: 'Tap to choose and hear it. Original Pingo sounds.',
            child: GlassCard(
              key: const Key('me.ringtone'),
              child: Column(children: [
                for (final (id, label) in ringtones)
                  ListTile(
                    key: Key('ringtone.$id'),
                    leading: Icon(s.appearance.ringtone == id ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded, color: s.appearance.ringtone == id ? c.accent : c.textSecondary),
                    title: Text(label),
                    onTap: () {
                      s.appearance.setRingtone(id);
                      Ringer.preview(id);
                    },
                  ),
              ]),
            ),
          ),
        ),
        _Section(
          'Notifications',
          hint: 'Pingo alerts you to new messages and calls when it’s closed. Notifications never show names or message text.',
          child: GlassCard(
            child: ListTile(
              key: const Key('me.testPush'),
              leading: const Icon(Icons.notifications_active_outlined),
              title: const Text('Send a test notification'),
              subtitle: const Text('Then leave Pingo — it arrives in about 5 seconds'),
              onTap: () async {
                final m = ScaffoldMessenger.of(context);
                try {
                  await s.api.testPush();
                  m.showSnackBar(const SnackBar(content: Text('Sent. Go to your home screen now.')));
                } on ApiException catch (e) {
                  m.showSnackBar(SnackBar(content: Text(e.message)));
                } catch (_) {
                  m.showSnackBar(const SnackBar(content: Text('You’re offline.')));
                }
              },
            ),
          ),
        ),
      ]),
    );
  }
}

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return _Page(title: 'About Pingo', children: [
      ListenableBuilder(
        listenable: s.config,
        builder: (context, _) => GlassCard(child: ListTile(
            leading: const Icon(Icons.system_update_alt_rounded),
            title: Text('Pingo ${s.config.version.isEmpty ? '' : s.config.version}${s.config.build > 0 ? ' (${s.config.build})' : ''}'),
            subtitle: Text(s.config.update == null ? 'Check for updates' : 'Update available: ${s.config.update!.latest.version}'),
            onTap: () async {
              await s.config.checkUpdate();
              final u = s.config.update;
              if (!context.mounted) return;
              if (u == null) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('You’re on the latest version')));
              } else {
                showUpdateSheet(context, s.config, u);
              }
            },
          ),
        ),
      ),
      const SizedBox(height: Space.xxl),
      const Center(child: EncryptionPill()),
    ]);
  }
}

/// Signed-in devices, with sign-out for one device or all the others.
class DevicesScreen extends StatefulWidget {
  const DevicesScreen({super.key});

  @override
  State<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends State<DevicesScreen> {
  Future<List<({String id, String platform, DateTime createdAt, DateTime? lastSeen, bool current})>>? _future;
  String? _error;

  void _load() => _future = AppScope.of(context).api.devices();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _future ??= AppScope.of(context).api.devices();
  }

  Future<void> _run(Future<void> Function() f) async {
    try {
      await f();
      if (mounted) {
        setState(() {
          _error = null;
          _load();
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final api = AppScope.of(context).api;
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    String label(String p) => switch (p) { 'android' => 'Android phone', 'ios' => 'iPhone', 'web' => 'Web browser', 'desktop' => 'Computer', _ => 'Unknown device' };
    IconData icon(String p) => switch (p) { 'android' || 'ios' => Icons.smartphone_rounded, 'web' => Icons.language_rounded, 'desktop' => Icons.computer_rounded, _ => Icons.devices_other_rounded };
    String ago(DateTime t) {
      final d = DateTime.now().difference(t);
      if (d.inMinutes < 2) return 'just now';
      if (d.inHours < 1) return '${d.inMinutes} min ago';
      if (d.inDays < 1) return '${d.inHours} h ago';
      return '${d.inDays} d ago';
    }

    return _Page(title: 'Devices', children: [
      if (_error != null) NoticeBanner(icon: Icons.error_outline, text: _error!, color: c.danger),
      FutureBuilder(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const Padding(padding: EdgeInsets.all(Space.xxl), child: Center(child: CircularProgressIndicator()));
          if (snap.hasError) return const NoticeBanner(icon: Icons.error_outline, text: 'Couldn’t load your devices. Check your connection and try again.');
          final devs = snap.data!;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            GlassCard(child: Column(children: [
                for (final d in devs)
                  ListTile(
                    leading: Icon(icon(d.platform), color: c.accent),
                    title: Text(d.current ? '${label(d.platform)} (this device)' : label(d.platform)),
                    subtitle: Text('Signed in ${ago(d.createdAt)}${d.lastSeen == null ? '' : ' · active ${ago(d.lastSeen!)}'}'),
                    trailing: d.current
                        ? null
                        : TextButton(onPressed: () => _run(() => api.revokeDevice(d.id)), child: Text('Sign out', style: TextStyle(color: c.danger))),
                  ),
              ]),
            ),
            if (devs.length > 1) ...[
              const SizedBox(height: Space.l),
              OutlinedButton(onPressed: () => _run(api.revokeOtherSessions), child: const Text('Sign out all other devices')),
            ],
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.xs, Space.m, Space.xs, 0),
              child: Text('If you see a device you don’t recognise, sign it out and change your password.', style: tt.bodySmall?.copyWith(color: c.textSecondary)),
            ),
          ]);
        },
      ),
    ]);
  }
}

/// Authenticator-app two-step sign-in: turn on (secret + confirm a code + recovery codes) or off.
class TwoFactorScreen extends StatefulWidget {
  const TwoFactorScreen({super.key});

  @override
  State<TwoFactorScreen> createState() => _TwoFactorScreenState();
}

class _TwoFactorScreenState extends State<TwoFactorScreen> {
  bool? _on;
  ({String secret, String uri})? _setup;
  List<String>? _recovery;
  final _code = TextEditingController(), _password = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_on == null) {
      AppScope.of(context).api.twoFactorEnabled().then((v) {
        if (mounted) setState(() => _on = v);
      }).catchError((Object _) {
        if (mounted) setState(() => _error = 'Couldn’t load this setting. Check your connection.');
      });
    }
  }

  @override
  void dispose() {
    _code.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() f) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await f();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final api = AppScope.of(context).api;
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    final body = <Widget>[];
    if (_recovery != null) {
      body.addAll([
        Text('Two-step sign-in is on', style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: Space.s),
        Text('Save these recovery codes somewhere safe. Each works once if you lose your authenticator. They won’t be shown again.', style: tt.bodyMedium),
        const SizedBox(height: Space.l),
        Container(
          padding: const EdgeInsets.all(Space.l),
          decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(Radii.card), border: Border.all(color: c.glassStroke)),
          child: Wrap(spacing: Space.xxl, runSpacing: Space.s, children: [for (final r in _recovery!) SelectableText(r, style: const TextStyle(fontFamily: 'monospace', fontSize: 17, fontWeight: FontWeight.w600))]),
        ),
        const SizedBox(height: Space.m),
        OutlinedButton.icon(onPressed: () => Clipboard.setData(ClipboardData(text: _recovery!.join('\n'))), icon: const Icon(Icons.copy_rounded), label: const Text('Copy codes')),
        const SizedBox(height: Space.m),
        FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('I’ve saved them')),
      ]);
    } else if (_on == null) {
      body.add(_error == null ? const Center(child: CircularProgressIndicator()) : NoticeBanner(icon: Icons.error_outline, text: _error!, color: c.danger));
    } else if (_on == true) {
      body.addAll([
        Text('Two-step sign-in is on. After your password, Pingo asks for a 6-digit code from your authenticator app.', style: tt.bodyMedium),
        const SizedBox(height: Space.xl),
        TextField(key: const Key('2fa.password'), controller: _password, obscureText: true, decoration: const InputDecoration(labelText: 'Password')),
        const SizedBox(height: Space.m),
        TextField(key: const Key('2fa.code'), controller: _code, decoration: const InputDecoration(labelText: 'Authenticator or recovery code')),
        if (_error != null) NoticeBanner(icon: Icons.error_outline, text: _error!, color: c.danger),
        const SizedBox(height: Space.l),
        OutlinedButton(
          key: const Key('2fa.off'),
          onPressed: _busy
              ? null
              : () => _run(() async {
                    await api.twoFactorDisable(_password.text, _code.text.trim());
                    _password.clear();
                    _code.clear();
                    if (mounted) setState(() => _on = false);
                  }),
          child: Text('Turn off', style: TextStyle(color: c.danger)),
        ),
      ]);
    } else if (_setup == null) {
      body.addAll([
        Text('Add a second step to logging in. You’ll need an authenticator app such as Google Authenticator, Aegis or Microsoft Authenticator. It’s free and works without a network or phone number.', style: tt.bodyMedium),
        if (_error != null) NoticeBanner(icon: Icons.error_outline, text: _error!, color: c.danger),
        const SizedBox(height: Space.xl),
        FilledButton(key: const Key('2fa.start'), onPressed: _busy ? null : () => _run(() async {
                    final su = await api.twoFactorSetup();
                    if (mounted) setState(() => _setup = su);
                  }), child: const Text('Set up')),
      ]);
    } else {
      body.addAll([
        Text('1. Add Pingo to your authenticator app', style: tt.titleMedium),
        const SizedBox(height: Space.s),
        FilledButton.icon(
          onPressed: () async {
            final ok = await launchUrl(Uri.parse(_setup!.uri));
            if (!ok && context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No authenticator app found. Enter the key below instead.')));
          },
          icon: const Icon(Icons.open_in_new_rounded),
          label: const Text('Open in authenticator app'),
        ),
        const SizedBox(height: Space.m),
        Text('Or type this key in manually:', style: tt.bodySmall?.copyWith(color: c.textSecondary)),
        const SizedBox(height: Space.xs),
        Row(children: [
          Expanded(child: SelectableText(_setup!.secret, key: const Key('2fa.secret'), style: const TextStyle(fontFamily: 'monospace', fontSize: 16, fontWeight: FontWeight.w600))),
          IconButton(tooltip: 'Copy key', onPressed: () => Clipboard.setData(ClipboardData(text: _setup!.secret)), icon: const Icon(Icons.copy_rounded)),
        ]),
        const SizedBox(height: Space.xl),
        Text('2. Enter the 6-digit code it shows', style: tt.titleMedium),
        const SizedBox(height: Space.s),
        TextField(key: const Key('2fa.code'), controller: _code, keyboardType: TextInputType.number, maxLength: 6, decoration: const InputDecoration(labelText: '6-digit code', counterText: '')),
        if (_error != null) NoticeBanner(icon: Icons.error_outline, text: _error!, color: c.danger),
        const SizedBox(height: Space.l),
        FilledButton(
          key: const Key('2fa.enable'),
          onPressed: _busy
              ? null
              : () => _run(() async {
                    final codes = await api.twoFactorEnable(_code.text.trim());
                    if (mounted) setState(() => (_recovery = codes, _on = true));
                  }),
          child: const Text('Turn on'),
        ),
      ]);
    }
    return _Page(title: 'Two-step sign-in', children: body);
  }
}
