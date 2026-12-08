import 'package:material_ui/material_ui.dart';

import '../../design_system/glass.dart';
import '../../design_system/tokens.dart';
import 'chat_controller.dart';

/// Polls and events travel as ordinary messages (types poll / event); votes and RSVPs are small
/// follow-up messages (poll_vote / event_rsvp) that point at the poll or event's message number.
/// Results are counted on each device from the messages it has loaded, so a very old poll may show
/// partial counts until its history is loaded. Votes are visible to everyone in the chat (and the
/// server): there is no anonymous voting while messages are not end-to-end encrypted.

class PollCard extends StatelessWidget {
  const PollCard({super.key, required this.ctrl, required this.item, required this.foreground, required this.nameOf});

  final ChatController ctrl;
  final ChatItem item;
  final Color foreground;
  final String Function(String accountId) nameOf;

  @override
  Widget build(BuildContext context) {
    final d = item.content.meta ?? const {};
    final options = [for (final o in (d['options'] as List? ?? const [])) '$o'];
    final multi = d['multi'] == true;
    final seq = item.seq;
    final votes = seq == null ? <String, Map<String, dynamic>>{} : ctrl.repliesFor('poll_vote', 'poll', seq);
    final counts = List<int>.filled(options.length, 0);
    for (final v in votes.values) {
      for (final i in (v['c'] as List? ?? const [])) {
        if (i is int && i >= 0 && i < counts.length) counts[i]++;
      }
    }
    final mine = {for (final i in (votes[ctrl.me]?['c'] as List? ?? const [])) if (i is int) i};
    final total = votes.length;
    final tt = Theme.of(context).textTheme;

    void toggle(int i) {
      if (seq == null) return;
      final Set<int> next;
      if (multi) {
        next = {...mine};
        if (!next.remove(i)) next.add(i);
      } else {
        next = mine.contains(i) ? <int>{} : {i};
      }
      ctrl.sendStructured('poll_vote', {'poll': seq, 'c': next.toList()..sort()});
    }

    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 230),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text('📊 ${d['q'] ?? ''}', style: tt.titleMedium?.copyWith(color: foreground, fontWeight: FontWeight.w700)),
        const SizedBox(height: 2),
        Text(multi ? 'Select one or more' : 'Select one', style: tt.bodySmall?.copyWith(color: foreground.withValues(alpha: 0.75))),
        const SizedBox(height: Space.s),
        for (var i = 0; i < options.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: InkWell(
              key: Key('poll.option.$i'),
              borderRadius: BorderRadius.circular(12),
              onTap: seq == null ? null : () => toggle(i),
              child: Stack(children: [
                Positioned.fill(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(widthFactor: total == 0 ? 0 : counts[i] / total, child: ColoredBox(color: foreground.withValues(alpha: 0.18))),
                    ),
                  ),
                ),
                DecoratedBox(
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: foreground.withValues(alpha: mine.contains(i) ? 0.9 : 0.3))),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                    child: Row(children: [
                      Icon(mine.contains(i) ? Icons.check_circle_rounded : Icons.circle_outlined, size: 18, color: foreground),
                      const SizedBox(width: 8),
                      Expanded(child: Text(options[i], style: tt.bodyMedium?.copyWith(color: foreground))),
                      Text('${counts[i]}', style: tt.labelLarge?.copyWith(color: foreground, fontWeight: FontWeight.w700)),
                    ]),
                  ),
                ),
              ]),
            ),
          ),
        Text(seq == null ? 'Sending…' : '$total ${total == 1 ? 'vote' : 'votes'} · votes are visible to everyone in this chat',
            style: tt.bodySmall?.copyWith(color: foreground.withValues(alpha: 0.75), fontSize: 11)),
      ]),
    );
  }
}

class EventCard extends StatelessWidget {
  const EventCard({super.key, required this.ctrl, required this.item, required this.foreground, required this.nameOf});

  final ChatController ctrl;
  final ChatItem item;
  final Color foreground;
  final String Function(String accountId) nameOf;

  static String when(DateTime t) {
    const mon = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.day} ${mon[t.month - 1]} ${t.year} · ${two(t.hour)}:${two(t.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final d = item.content.meta ?? const {};
    final start = DateTime.tryParse('${d['at']}')?.toLocal();
    final seq = item.seq;
    final rsvps = seq == null ? <String, Map<String, dynamic>>{} : ctrl.repliesFor('event_rsvp', 'event', seq);
    int n(String a) => rsvps.values.where((r) => r['a'] == a).length;
    final mine = rsvps[ctrl.me]?['a'] as String?;
    final tt = Theme.of(context).textTheme;
    final going = [for (final e in rsvps.entries) if (e.value['a'] == 'going') nameOf(e.key)];

    Widget btn(String a, String label) {
      final on = mine == a;
      return Expanded(
        child: FloatingGlass(
          key: Key('event.rsvp.$a'),
          borderRadius: BorderRadius.circular(18),
          fill: on ? foreground.withValues(alpha: 0.25) : foreground.withValues(alpha: 0.08),
          onTap: seq == null ? null : () => ctrl.sendStructured('event_rsvp', {'event': seq, 'a': a}),
          child: Padding(padding: const EdgeInsets.symmetric(vertical: 9), child: Center(child: Text('$label ${n(a)}', style: tt.labelLarge?.copyWith(color: foreground, fontWeight: on ? FontWeight.w800 : FontWeight.w500)))),
        ),
      );
    }

    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 240),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text('📅 ${d['title'] ?? ''}', style: tt.titleMedium?.copyWith(color: foreground, fontWeight: FontWeight.w700)),
        if (start != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(when(start), style: tt.bodyMedium?.copyWith(color: foreground))),
        if ('${d['where'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text('📍 ${d['where']}', style: tt.bodyMedium?.copyWith(color: foreground))),
        if ('${d['desc'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text('${d['desc']}', style: tt.bodyMedium?.copyWith(color: foreground.withValues(alpha: 0.9)))),
        const SizedBox(height: Space.s),
        Row(children: [btn('going', 'Going'), const SizedBox(width: 6), btn('maybe', 'Maybe'), const SizedBox(width: 6), btn('no', 'Can’t')]),
        if (going.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Going: ${going.join(', ')}', style: tt.bodySmall?.copyWith(color: foreground.withValues(alpha: 0.8)))),
      ]),
    );
  }
}

/// Bottom sheet to write a poll. Returns after sending.
Future<void> showCreatePoll(BuildContext context, ChatController ctrl) {
  final q = TextEditingController();
  final opts = [TextEditingController(), TextEditingController()];
  var multi = false;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => Padding(
        padding: EdgeInsets.fromLTRB(Space.l, 0, Space.l, MediaQuery.viewInsetsOf(ctx).bottom + Space.l),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('New poll', style: Theme.of(ctx).textTheme.titleLarge),
            const SizedBox(height: Space.m),
            TextField(key: const Key('poll.question'), controller: q, maxLength: 120, decoration: const InputDecoration(labelText: 'Question', counterText: '')),
            for (var i = 0; i < opts.length; i++) ...[
              const SizedBox(height: Space.s),
              TextField(key: Key('poll.opt.$i'), controller: opts[i], maxLength: 60, decoration: InputDecoration(labelText: 'Option ${i + 1}', counterText: '')),
            ],
            if (opts.length < 8) TextButton.icon(onPressed: () => set(() => opts.add(TextEditingController())), icon: const Icon(Icons.add_rounded), label: const Text('Add option')),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Allow several answers'), value: multi, onChanged: (v) => set(() => multi = v)),
            const Text('Votes are visible to everyone in this chat.'),
            const SizedBox(height: Space.m),
            FilledButton(
              key: const Key('poll.send'),
              onPressed: () {
                final options = [for (final o in opts) if (o.text.trim().isNotEmpty) o.text.trim()];
                if (q.text.trim().isEmpty || options.length < 2) return;
                ctrl.sendStructured('poll', {'q': q.text.trim(), 'options': options, 'multi': multi});
                Navigator.pop(ctx);
              },
              child: const Text('Send poll'),
            ),
          ]),
        ),
      ),
    ),
  );
}

/// Bottom sheet to create an event (title, date, time, place, details).
Future<void> showCreateEvent(BuildContext context, ChatController ctrl) {
  final title = TextEditingController(), where = TextEditingController(), desc = TextEditingController();
  var date = DateTime.now().add(const Duration(days: 1));
  var time = const TimeOfDay(hour: 18, minute: 0);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => Padding(
        padding: EdgeInsets.fromLTRB(Space.l, 0, Space.l, MediaQuery.viewInsetsOf(ctx).bottom + Space.l),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('New event', style: Theme.of(ctx).textTheme.titleLarge),
            const SizedBox(height: Space.m),
            TextField(key: const Key('event.title'), controller: title, maxLength: 80, decoration: const InputDecoration(labelText: 'Event name', counterText: '')),
            const SizedBox(height: Space.s),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () async {
                    final d = await showDatePicker(context: ctx, initialDate: date, firstDate: DateTime.now().subtract(const Duration(days: 1)), lastDate: DateTime.now().add(const Duration(days: 730)));
                    if (d != null) set(() => date = d);
                  },
                  icon: const Icon(Icons.calendar_today_outlined, size: 18),
                  label: Text('${date.day}/${date.month}/${date.year}'),
                ),
              ),
              const SizedBox(width: Space.s),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () async {
                    final t = await showTimePicker(context: ctx, initialTime: time);
                    if (t != null) set(() => time = t);
                  },
                  icon: const Icon(Icons.schedule_rounded, size: 18),
                  label: Text(time.format(ctx)),
                ),
              ),
            ]),
            const SizedBox(height: Space.s),
            TextField(key: const Key('event.where'), controller: where, maxLength: 100, decoration: const InputDecoration(labelText: 'Place (optional)', counterText: '')),
            const SizedBox(height: Space.s),
            TextField(controller: desc, maxLength: 300, maxLines: 3, minLines: 1, decoration: const InputDecoration(labelText: 'Details (optional)', counterText: '')),
            const SizedBox(height: Space.m),
            FilledButton(
              key: const Key('event.send'),
              onPressed: () {
                if (title.text.trim().isEmpty) return;
                final at = DateTime(date.year, date.month, date.day, time.hour, time.minute).toUtc().toIso8601String();
                ctrl.sendStructured('event', {'title': title.text.trim(), 'at': at, 'where': where.text.trim(), 'desc': desc.text.trim()});
                Navigator.pop(ctx);
              },
              child: const Text('Send event'),
            ),
          ]),
        ),
      ),
    ),
  );
}
