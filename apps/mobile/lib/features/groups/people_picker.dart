import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/api_client.dart';
import '../../core/models.dart';
import '../../design_system/tokens.dart';
import '../../design_system/widgets.dart';

/// Username search with multi-select chips. Used to create groups and add members.
class PeoplePicker extends StatefulWidget {
  const PeoplePicker({super.key, required this.selected, required this.onChanged, this.exclude = const {}});

  final List<Profile> selected;
  final ValueChanged<List<Profile>> onChanged;
  final Set<String> exclude;

  @override
  State<PeoplePicker> createState() => _PeoplePickerState();
}

class _PeoplePickerState extends State<PeoplePicker> {
  final _q = TextEditingController();
  Timer? _debounce;
  List<Profile> _results = [];
  String? _error;

  void _changed(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () => _search(q));
  }

  Future<void> _search(String q) async {
    if (q.trim().replaceFirst('@', '').length < 2) {
      setState(() => _results = []);
      return;
    }
    try {
      final r = await AppScope.of(context).api.searchUsers(q.trim());
      if (mounted && _q.text == q) setState(() => (_results = r, _error = null));
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  void _toggle(Profile p) {
    final sel = [...widget.selected];
    final i = sel.indexWhere((x) => x.id == p.id);
    if (i >= 0) {
      sel.removeAt(i);
    } else {
      sel.add(p);
    }
    widget.onChanged(sel);
  }

  @override
  Widget build(BuildContext context) {
    final me = AppScope.of(context).auth.accountId;
    final results = _results.where((p) => p.id != me && !widget.exclude.contains(p.id)).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (widget.selected.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s),
          child: Wrap(spacing: Space.s, runSpacing: Space.xs, children: [
            for (final p in widget.selected)
              InputChip(
                avatar: Avatar(name: p.displayName, seed: p.id, size: 24, image: p.avatar),
                label: Text(p.displayName),
                onDeleted: () => _toggle(p),
                deleteButtonTooltipMessage: 'Remove ${p.displayName}',
              ),
          ]),
        ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.l),
        child: TextField(
          key: const Key('people.search'),
          controller: _q,
          autocorrect: false,
          decoration: const InputDecoration(hintText: 'Search by username', prefixIcon: Icon(Icons.search)),
          onChanged: _changed,
        ),
      ),
      if (_error != null) Padding(padding: const EdgeInsets.all(Space.l), child: Text(_error!)),
      for (final p in results)
        CheckboxListTile(
          value: widget.selected.any((x) => x.id == p.id),
          onChanged: (_) => _toggle(p),
          secondary: Avatar(name: p.displayName, seed: p.id, size: 40, image: p.avatar),
          title: Text(p.displayName),
          subtitle: Text('@${p.username}'),
        ),
    ]);
  }
}
