import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/api_client.dart';
import '../../core/models.dart';
import '../../design_system/glass.dart';
import '../../design_system/tokens.dart';
import '../../design_system/widgets.dart';
import 'avatar_picker.dart';
import '../studio/studio_screen.dart';
import '../../design_system/appearance.dart';
import '../../design_system/layout.dart';
import '../chat/chat_look_sheet.dart';
import '../updates/feature_gate.dart';
import '../calls/ringer.dart';
import '../updates/update_ui.dart';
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

class MyProfileScreen extends StatefulWidget {
  const MyProfileScreen({super.key});

  @override
  State<MyProfileScreen> createState() => _MyProfileScreenState();
}

class _MyProfileScreenState extends State<MyProfileScreen> {
  final _form = GlobalKey<FormState>();
  TextEditingController? _nameCtl;
  TextEditingController? _bioCtl;
  TextEditingController get _name => _nameCtl!;
  TextEditingController get _bio => _bioCtl!;
  bool _busy = false;
  String? _message;
  bool _isError = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_nameCtl != null) return;
    final p = AppScope.of(context).auth.profile;
    _nameCtl = TextEditingController(text: p?.displayName ?? '');
    _bioCtl = TextEditingController(text: p?.bio ?? '');
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => (_busy = true, _message = null));
    try {
      await AppScope.of(context).auth.updateProfile(displayName: _name.text.trim(), bio: _bio.text.trim());
      setState(() => (_message = 'Profile saved', _isError = false));
    } on ApiException catch (e) {
      setState(() => (_message = e.message, _isError = true));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _bio.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = s.auth.profile;
    final tt = Theme.of(context).textTheme;
    final c = context.colors;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: const GlassAppBar(title: Text('Profile')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Form(
            key: _form,
            child: ListView(
              padding: EdgeInsets.fromLTRB(Space.xxl, MediaQuery.paddingOf(context).top + 60 + Space.xxl, Space.xxl, 140),
              children: [
                Center(
                  child: ListenableBuilder(
                    listenable: s.auth,
                    builder: (context, _) {
                      final p = s.auth.profile;
                      return Semantics(
                        button: true,
                        label: 'Change profile picture',
                        child: InkWell(
                          key: const Key('me.avatar'),
                          customBorder: const CircleBorder(),
                          onTap: () => showAvatarPicker(context),
                          child: Stack(clipBehavior: Clip.none, children: [
                            Avatar(name: p?.displayName ?? '?', seed: p?.id ?? '', size: 96, image: p?.avatar),
                            Positioned(
                              right: -2,
                              bottom: -2,
                              child: Container(
                                padding: const EdgeInsets.all(7),
                                decoration: BoxDecoration(color: c.accent, shape: BoxShape.circle, border: Border.all(color: c.canvas, width: 3)),
                                child: Icon(Icons.photo_camera_rounded, size: 16, color: c.onAccent),
                              ),
                            ),
                          ]),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: Space.m),
                Text('@${p?.username ?? ''}', style: tt.titleMedium, textAlign: TextAlign.center),
                if (p != null && p.email != null && p.email!.isNotEmpty && !p.emailVerified)
                  Padding(
                    padding: const EdgeInsets.only(top: Space.xs),
                    child: Text('${p.email} · not verified yet', key: const Key('me.emailUnverified'), style: tt.bodySmall, textAlign: TextAlign.center),
                  ),
                const SizedBox(height: Space.xxl),
                TextFormField(
                  key: const Key('me.displayName'),
                  controller: _name,
                  decoration: const InputDecoration(labelText: 'Display name'),
                  validator: (v) => (v ?? '').trim().isEmpty ? 'Enter a display name' : ((v ?? '').trim().length > 64 ? 'Too long' : null),
                ),
                const SizedBox(height: Space.l),
                TextFormField(
                  key: const Key('me.bio'),
                  controller: _bio,
                  maxLength: 160,
                  maxLines: 3,
                  minLines: 1,
                  decoration: const InputDecoration(labelText: 'Bio'),
                ),
                if (_message != null)
                  NoticeBanner(
                      icon: _isError ? Icons.error_outline : Icons.check_circle_outline,
                      text: _message!,
                      color: _isError ? c.danger : c.success),
                const SizedBox(height: Space.l),
                FilledButton(key: const Key('me.save'), onPressed: _busy ? null : _save, child: const Text('Save profile')),
                const SizedBox(height: Space.xxxl),
                FeatureGate('studio', child: Card(
                  child: ListTile(
                    key: const Key('me.studio'),
                    leading: Icon(Icons.auto_awesome_rounded, color: c.accent),
                    title: const Text('Pingo Studio'),
                    subtitle: const Text('Stickers, GIFs, themes and wallpapers'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const StudioScreen())),
                  ),
                )),
                const SizedBox(height: Space.xl),
                Text('Appearance', style: tt.titleMedium),
                const SizedBox(height: Space.s),
                ListenableBuilder(
                  listenable: s.appearance,
                  builder: (context, _) {
                    final ap = s.appearance;
                    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      SegmentedButton<ThemeMode>(
                        segments: const [
                          ButtonSegment(value: ThemeMode.system, label: Text('System')),
                          ButtonSegment(value: ThemeMode.light, label: Text('Light')),
                          ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
                        ],
                        selected: {ap.mode},
                        onSelectionChanged: (v) => ap.setMode(v.first),
                      ),
                      const SizedBox(height: Space.l),
                      Text('Accent colour', style: tt.labelLarge),
                      const SizedBox(height: Space.s),
                      Wrap(spacing: Space.s, runSpacing: Space.s, children: [
                        for (final o in accentOptions)
                          AccentSwatch(color: o.light, label: 'Accent ${o.name}', selected: ap.accent == o.id, onTap: () => ap.setAccent(o.id)),
                      ]),
                      const SizedBox(height: Space.l),
                      Text('My message bubbles', style: tt.labelLarge),
                      const SizedBox(height: Space.s),
                      Wrap(spacing: Space.s, runSpacing: Space.s, crossAxisAlignment: WrapCrossAlignment.center, children: [
                        ChoiceChip(label: const Text('Match accent'), selected: ap.bubble == 'accent', onSelected: (_) => ap.setBubble('accent')),
                        for (final o in accentOptions)
                          AccentSwatch(color: o.light, size: 36, label: 'Bubbles ${o.name}', selected: ap.bubble == o.id, onTap: () => ap.setBubble(o.id)),
                      ]),
                      const SizedBox(height: Space.l),
                      Text('Chat theme', style: tt.labelLarge),
                      const SizedBox(height: Space.s),
                      ChatThemePicker(selected: ap.chatTheme, onPick: ap.setChatTheme),
                      const SizedBox(height: Space.l),
                      Text('Chat wallpaper', style: tt.labelLarge),
                      const SizedBox(height: Space.s),
                      WallpaperPicker(selected: ap.wallpaper, onPick: ap.setWallpaper),
                      Text('Change a single chat’s colour from the palette button in that chat.', style: tt.bodySmall),
                      TextButton.icon(onPressed: ap.reset, icon: const Icon(Icons.restart_alt_rounded), label: const Text('Reset appearance')),
                    ]);
                  },
                ),
                const SizedBox(height: Space.l),
                Text('Look & feel', style: tt.labelLarge),
                const SizedBox(height: Space.s),
                ListenableBuilder(
                  listenable: s.appearance,
                  builder: (context, _) => SegmentedButton<String>(
                    key: const Key('me.motion'),
                    segments: const [
                      ButtonSegment(value: 'smooth', label: Text('Smooth & glassy'), icon: Icon(Icons.blur_on_rounded)),
                      ButtonSegment(value: 'standard', label: Text('Standard'), icon: Icon(Icons.crop_square_rounded)),
                      ButtonSegment(value: 'reduced', label: Text('Less motion'), icon: Icon(Icons.motion_photos_off_outlined)),
                    ],
                    selected: {s.appearance.motion},
                    onSelectionChanged: (v) => s.appearance.setMotion(v.first),
                  ),
                ),
                const SizedBox(height: Space.xs),
                ListenableBuilder(
                  listenable: s.appearance,
                  builder: (context, _) => Text(
                    switch (s.appearance.motion) {
                      'smooth' => 'Frosted glass on navigation and menus, fluid page transitions.',
                      'standard' => 'Solid surfaces with your device’s standard transitions.',
                      _ => 'Solid surfaces and minimal animation — easier on the eyes and battery.',
                    },
                    style: tt.bodySmall,
                  ),
                ),
                ListenableBuilder(
                  listenable: s.appearance,
                  builder: (context, _) => ListTile(
                    key: const Key('me.ringtone'),
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.music_note_rounded),
                    title: const Text('Ringtone'),
                    subtitle: Text(ringtones.firstWhere((r) => r.$1 == s.appearance.ringtone, orElse: () => ringtones.first).$2),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => showModalBottomSheet<void>(
                      context: context,
                      showDragHandle: true,
                      builder: (ctx) => ListenableBuilder(
                        listenable: s.appearance,
                        builder: (ctx, _) => SafeArea(
                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                            const ListTile(title: Text('Ringtone'), subtitle: Text('Tap to choose and hear it. Original Pingo sounds.')),
                            for (final (id, label) in ringtones)
                              ListTile(
                                key: Key('ringtone.$id'),
                                leading: Icon(s.appearance.ringtone == id ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded),
                                title: Text(label),
                                onTap: () {
                                  s.appearance.setRingtone(id);
                                  Ringer.preview(id);
                                },
                              ),
                          ]),
                        ),
                      ),
                    ).whenComplete(Ringer.stopPreview),
                  ),
                ),
                const SizedBox(height: Space.l),
                Text('Privacy', style: tt.titleMedium),
                ListenableBuilder(
                  listenable: s.auth,
                  builder: (context, _) => SwitchListTile(
                    key: const Key('me.showOnline'),
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Show when I’m online'),
                    subtitle: const Text('Only your contacts see it. If you turn it off, you won’t see theirs either.'),
                    value: s.auth.profile?.showOnline ?? false,
                    onChanged: (v) async {
                      try {
                        s.auth.setProfile(await s.api.setShowOnline(v));
                        s.presence.load();
                      } on ApiException catch (e) {
                        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
                      }
                    },
                  ),
                ),
                ListenableBuilder(
                  listenable: s.auth,
                  builder: (context, _) => SwitchListTile(
                    key: const Key('me.readReceipts'),
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Read receipts'),
                    subtitle: const Text('If you turn this off, you won’t send or see read receipts. Off by default.'),
                    value: s.auth.profile?.readReceipts ?? false,
                    onChanged: (v) async {
                      try {
                        s.auth.setProfile(await s.api.setReadReceipts(v));
                      } on ApiException catch (e) {
                        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
                      }
                    },
                  ),
                ),
                Text('Your phone number is never shown to anyone, and nobody can find you by it.', style: tt.bodySmall),
                ListenableBuilder(
                  listenable: s.config,
                  builder: (context, _) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.info_outline_rounded),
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
                const SizedBox(height: Space.xxl),
                OutlinedButton.icon(
                  key: const Key('me.logout'),
                  onPressed: () async {
                    await s.auth.logout();
                    if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
                  },
                  icon: Icon(Icons.logout, color: c.danger),
                  label: Text('Log out', style: TextStyle(color: c.danger)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
