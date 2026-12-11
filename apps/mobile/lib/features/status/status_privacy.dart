import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/api_client.dart';
import '../../core/models.dart';
import '../../design_system/glass.dart';
import '../../design_system/layout.dart';
import '../../design_system/tokens.dart';
import '../../design_system/widgets.dart';

/// Labels for a status audience (used by the composer chip too).
String audienceLabel(String a) => switch (a) {
      'except' => 'My contacts except…',
      'only' => 'Only share with…',
      'close' => 'Day Ones',
      'public' => 'Everyone',
      _ => 'My contacts',
    };

/// Who can see my status: My contacts / except… / only… / Close friends 💜.
/// New statuses use this choice; statuses already shared keep the audience they had.
class StatusPrivacyScreen extends StatefulWidget {
  const StatusPrivacyScreen({super.key});

  @override
  State<StatusPrivacyScreen> createState() => _StatusPrivacyScreenState();
}

class _StatusPrivacyScreenState extends State<StatusPrivacyScreen> {
  StatusPrivacy? _p;
  String? _error;
  bool _saving = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_p == null && _error == null) _load();
  }

  Future<void> _load() async {
    try {
      final p = await AppScope.of(context).api.statusPrivacy();
      if (mounted) setState(() => _p = p);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _save({String? audience, List<String>? only, List<String>? except, List<String>? close}) async {
    final api = AppScope.of(context).api;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _saving = true);
    try {
      final p = await api.updateStatusPrivacy(defaultAudience: audience, only: only, except: except, close: close);
      if (mounted) setState(() => _p = p);
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Edit a list, then choose that audience (like tapping Edit on a row).
  Future<void> _edit(String list) async {
    final p = _p!;
    final current = switch (list) { 'only' => p.only, 'except' => p.except, _ => p.close };
    final picked = await openPage<List<String>>(context, (_) => ContactPickerScreen(list: list, selected: {for (final u in current) u.id}));
    if (picked == null || !mounted) return;
    await _save(
      audience: list,
      only: list == 'only' ? picked : null,
      except: list == 'except' ? picked : null,
      close: list == 'close' ? picked : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    final p = _p;
    String n(int k, String one, String many) => '$k ${k == 1 ? one : many}';

    Widget tile(String id, Widget icon, String title, String caption, {String? count}) {
      final on = p?.defaultAudience == id;
      final fg = on ? c.onAccent : c.textPrimary;
      void tap() {
        if (_saving || p == null) return;
        id == 'contacts' ? _save(audience: id) : (on ? _edit(id) : _choose(id));
      }

      return Semantics(
        button: true,
        selected: on,
        label: '$title. $caption${count == null ? '' : '. $count'}${on ? '. Selected' : ''}',
        excludeSemantics: true,
        onTap: tap,
        child: FloatingGlass(
          key: Key('privacy.$id'),
          borderRadius: BorderRadius.circular(26),
          fill: on ? c.accent : null,
          onTap: tap,
          child: Padding(
            padding: const EdgeInsets.all(Space.m),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                icon,
                const Spacer(),
                AnimatedSwitcher(
                  duration: Motion.base,
                  child: on
                      ? Icon(Icons.check_circle_rounded, key: const ValueKey(1), color: c.onAccent, size: 22)
                      : Icon(Icons.circle_outlined, key: const ValueKey(0), color: c.textSecondary.withValues(alpha: 0.5), size: 22),
                ),
              ]),
              const SizedBox(height: Space.m),
              Text(title, style: tt.titleMedium?.copyWith(color: fg, fontWeight: FontWeight.w800, height: 1.15)),
              const SizedBox(height: 4),
              Text(caption, style: tt.bodySmall?.copyWith(color: on ? c.onAccent.withValues(alpha: 0.85) : c.textSecondary, height: 1.3)),
              if (count != null) ...[
                const SizedBox(height: Space.s),
                Text('$count · Edit', style: tt.labelLarge?.copyWith(color: on ? c.onAccent : c.accent, fontWeight: FontWeight.w800)),
              ],
            ]),
          ),
        ),
      );
    }

    Widget glyph(IconData i) => Icon(i, color: c.accent, size: 28);
    return Scaffold(
      appBar: const GlassAppBar(title: Text('Who sees my status')),
      body: p == null
          ? Center(child: _error != null ? Text(_error!) : const CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.fromLTRB(Space.l, Space.l, Space.l, Space.xxl), children: [
              Text('Pick who sees what you share. Tap a picked card to edit its people.', style: tt.bodyMedium?.copyWith(color: c.textSecondary)),
              const SizedBox(height: Space.l),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: Space.m,
                crossAxisSpacing: Space.m,
                childAspectRatio: 0.92,
                children: [
                  tile('contacts', glyph(Icons.people_alt_rounded), 'My contacts', 'Everyone you chat with one-to-one'),
                  tile('except', glyph(Icons.person_off_rounded), 'All except…', 'Hide it from a few people', count: n(p.except.length, 'hidden', 'hidden')),
                  tile('only', glyph(Icons.how_to_reg_rounded), 'Just these…', 'Only the people you choose', count: n(p.only.length, 'person', 'people')),
                  tile('close', const DayOnesMark(size: 30), 'Day Ones', 'The ones who’ve been there from day one', count: n(p.close.length, 'person', 'people')),
                ],
              ),
              const SizedBox(height: Space.l),
              Text(
                'Changes apply to statuses you share from now on, not ones already out there. Your Day Ones see a ✦ on statuses shared just with them. '
                'Lists only include your contacts, and nobody is told when you add or remove them.',
                style: tt.bodySmall?.copyWith(color: c.textSecondary, height: 1.4),
              ),
            ]),
    );
  }

  /// Choosing a list option: an empty list opens the picker first.
  Future<void> _choose(String id) async {
    final p = _p!;
    final list = switch (id) { 'only' => p.only, 'except' => p.except, _ => p.close };
    if (list.isEmpty && id != 'except') return _edit(id);
    await _save(audience: id);
  }
}

/// Picks people from my contacts (people I have an accepted one-to-one chat with).
class ContactPickerScreen extends StatefulWidget {
  const ContactPickerScreen({super.key, required this.list, required this.selected});

  final String list; // only | except | close
  final Set<String> selected;

  @override
  State<ContactPickerScreen> createState() => _ContactPickerScreenState();
}

class _ContactPickerScreenState extends State<ContactPickerScreen> {
  late final Set<String> _sel = {...widget.selected};
  final _q = TextEditingController();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final c = context.colors;
    final me = s.auth.accountId ?? '';
    final seen = <String>{};
    final contacts = <Member>[
      for (final cv in s.conversations.items)
        if (!cv.isGroup && !cv.isRequest && cv.peer(me) != null && cv.peer(me)!.accountId != me && seen.add(cv.peer(me)!.accountId)) cv.peer(me)!,
    ]..sort((a, b) => a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()));
    final q = _q.text.trim().toLowerCase();
    final shown = contacts.where((m) => q.isEmpty || m.displayName.toLowerCase().contains(q) || m.username.toLowerCase().contains(q)).toList();
    final title = switch (widget.list) { 'except' => 'Hide my status from…', 'only' => 'Just these people…', _ => 'My Day Ones ✦' };
    return Scaffold(
      appBar: GlassAppBar(title: Text(title), subtitle: Text('${_sel.length} selected')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.s),
          child: GlassMaterial(
            tier: GlassTier.control,
            borderRadius: BorderRadius.circular(24),
            child: TextField(
              controller: _q,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                hintText: 'Search contacts',
                prefixIcon: Icon(Icons.search_rounded),
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
              ),
            ),
          ),
        ),
        Expanded(
          child: contacts.isEmpty
              ? const EmptyState(icon: Icons.people_outline_rounded, title: 'No contacts yet', body: 'Your contacts are people you’ve chatted with one-to-one.')
              : ListView(padding: const EdgeInsets.fromLTRB(Space.s, 0, Space.s, 120), children: [
                  for (final m in shown)
                    CheckboxListTile(
                      key: Key('pick.${m.username}'),
                      value: _sel.contains(m.accountId),
                      onChanged: (v) => setState(() => v == true ? _sel.add(m.accountId) : _sel.remove(m.accountId)),
                      secondary: Avatar(name: m.displayName, seed: m.accountId, size: 44, image: m.avatar),
                      title: Text(m.displayName, style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text('@${m.username}'),
                      activeColor: c.accent,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    ),
                ]),
        ),
      ]),
      floatingActionButton: Semantics(
        button: true,
        label: 'Done',
        excludeSemantics: true,
        onTap: () => Navigator.of(context).pop(_sel.toList()),
        child: FloatingGlass(
        key: const Key('pick.done'),
        borderRadius: BorderRadius.circular(20),
        fill: c.accent,
        onTap: () => Navigator.of(context).pop(_sel.toList()),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.check_rounded, color: c.onAccent),
            const SizedBox(width: 8),
            Text('Done', style: TextStyle(color: c.onAccent, fontWeight: FontWeight.w800)),
          ]),
        ),
      ),
      ),
    );
  }
}


/// The Day Ones mark: a gold four-point star on a teal glass disc. Pingo's own, not a heart.
class DayOnesMark extends StatelessWidget {
  const DayOnesMark({super.key, this.size = 22});
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.lerp(c.accent, Colors.white, 0.15)!, c.accent]),
        border: Border.all(color: const Color(0xFFF2C46D), width: size / 14),
        boxShadow: [BoxShadow(color: const Color(0xFFF2C46D).withValues(alpha: 0.35), blurRadius: size / 3)],
      ),
      alignment: Alignment.center,
      child: Text('✦', style: TextStyle(color: const Color(0xFFFFD983), fontSize: size * 0.56, height: 1, fontWeight: FontWeight.w900)),
    );
  }
}

/// "✦ Day Ones" pill shown on statuses shared with someone's Day Ones.
class DayOnesBadge extends StatelessWidget {
  const DayOnesBadge({super.key, this.onDark = true});
  final bool onDark;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(4, 3, 10, 3),
        decoration: BoxDecoration(
          color: (onDark ? Colors.black : Colors.white).withValues(alpha: 0.28),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xFFF2C46D).withValues(alpha: 0.8)),
        ),
        child: const Row(mainAxisSize: MainAxisSize.min, children: [
          DayOnesMark(size: 16),
          SizedBox(width: 5),
          Text('Day Ones', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.2)),
        ]),
      );
}
