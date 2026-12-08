import 'invite_link.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/api_client.dart';
import '../../core/models.dart';
import '../../design_system/glass.dart';
import '../../design_system/tokens.dart';
import '../home/navigation.dart';
import 'people_picker.dart';

class NewGroupScreen extends StatefulWidget {
  const NewGroupScreen({super.key});

  @override
  State<NewGroupScreen> createState() => _NewGroupScreenState();
}

class _NewGroupScreenState extends State<NewGroupScreen> {
  final _title = TextEditingController();
  List<Profile> _selected = [];
  bool _busy = false;
  String? _error;

  bool get _valid => _title.text.trim().isNotEmpty && _title.text.trim().length <= 80;

  Future<void> _create() async {
    if (!_valid || _busy) return;
    setState(() => (_busy = true, _error = null));
    final s = AppScope.of(context);
    try {
      final conv = await s.api.createGroup(_title.text.trim(), [for (final p in _selected) p.username]);
      s.conversations.upsert(conv);
      if (!mounted) return;
      openChat(context, conv);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top + 60;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: GlassAppBar(
        title: const Text('New group'),
        actions: [
          TextButton(
            key: const Key('group.create'),
            onPressed: _valid && !_busy ? _create : null,
            child: const Text('Create'),
          ),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.only(top: top + Space.m, bottom: Space.xxxl),
        children: [
          ListTile(
            key: const Key('group.joinWithLink'),
            leading: const Icon(Icons.link_rounded),
            title: const Text('Join with a link'),
            subtitle: const Text('Someone shared a group link with you'),
            onTap: () => Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => const JoinGroupScreen())),
          ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.l),
            child: TextField(
              key: const Key('group.title'),
              controller: _title,
              maxLength: 80,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Group name'),
              onChanged: (_) => setState(() {}),
            ),
          ),
          if (_error != null)
            Padding(padding: const EdgeInsets.symmetric(horizontal: Space.l), child: Text(_error!, style: TextStyle(color: context.colors.danger))),
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, Space.s),
            child: Text('Invite people (${_selected.length})', style: Theme.of(context).textTheme.labelLarge),
          ),
          PeoplePicker(selected: _selected, onChanged: (v) => setState(() => _selected = v)),
          Padding(
            padding: const EdgeInsets.all(Space.l),
            child: Text(
              'People you add get an invitation and can choose to join. New members see messages from when they join.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}
