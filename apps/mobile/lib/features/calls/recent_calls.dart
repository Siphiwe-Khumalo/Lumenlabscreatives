import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/api_client.dart';
import '../../core/models.dart';
import '../../design_system/tokens.dart';
import '../../design_system/widgets.dart';
import '../groups/conversation_avatar.dart';
import '../home/navigation.dart';
import 'call_controller.dart';

/// Recent calls (voice, video and group), newest first, with call-back buttons.
class RecentCalls extends StatefulWidget {
  const RecentCalls({super.key});

  @override
  State<RecentCalls> createState() => _RecentCallsState();
}

class _RecentCallsState extends State<RecentCalls> {
  List<Map<String, dynamic>>? _calls;
  String? _error;
  late AppServices _s;
  bool _init = false;
  CallPhase _lastPhase = CallPhase.idle;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_init) return;
    _init = true;
    _s = AppScope.of(context);
    _s.calls.addListener(_onCall);
    _load();
  }

  void _onCall() {
    final p = _s.calls.phase;
    if (p == CallPhase.ended && _lastPhase != CallPhase.ended) Future.delayed(const Duration(seconds: 1), _load);
    _lastPhase = p;
  }

  @override
  void dispose() {
    _s.calls.removeListener(_onCall);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final list = await _s.api.callHistory();
      if (mounted) setState(() => (_calls = list, _error = null));
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'You’re offline. Recent calls will show when you’re back online.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    final me = _s.auth.accountId ?? '';
    final calls = _calls;
    if (calls == null && _error == null) return const Center(child: CircularProgressIndicator());
    if (calls == null || calls.isEmpty) {
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.all(Space.xxl), children: [
          Icon(Icons.call_outlined, size: 48, color: c.textSecondary),
          const SizedBox(height: Space.m),
          Text(_error ?? 'No calls yet. Tap the phone or camera button in a chat to call.', textAlign: TextAlign.center, style: tt.bodyMedium?.copyWith(color: c.textSecondary)),
        ]),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(Space.s, 0, Space.s, 120),
        itemCount: calls.length,
        itemBuilder: (context, i) => _row(calls[i], me),
      ),
    );
  }

  Widget _row(Map<String, dynamic> call, String me) {
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    final Conversation? conv = _s.conversations.byId(call['conversation_id'] as String? ?? '');
    final title = conv?.displayTitle(me) ?? 'Chat you’re no longer in';
    final outgoing = call['caller_id'] == me;
    final group = call['group'] == true;
    final video = call['video'] == true;
    final mine = (call['participants'] as List? ?? const []).cast<Map>().where((p) => p['account_id'] == me).firstOrNull;
    final answeredByMe = outgoing ? call['answered_at'] != null : (mine?['state'] == 'joined' || mine?['state'] == 'left');
    final missed = !outgoing && !answeredByMe && call['state'] == 'ended';
    final live = call['state'] != 'ended';
    String? dur;
    final a = DateTime.tryParse(call['answered_at'] as String? ?? ''), e = DateTime.tryParse(call['ended_at'] as String? ?? '');
    if (a != null && e != null && answeredByMe) {
      final s = e.difference(a).inSeconds;
      dur = s >= 3600 ? '${s ~/ 3600}h ${(s % 3600) ~/ 60}m' : '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
    }
    final what = [
      if (live) 'Going on now' else if (missed) 'Missed' else if (outgoing) (answeredByMe ? 'Outgoing' : 'Not answered') else 'Incoming',
      group ? (video ? 'group video' : 'group call') : (video ? 'video' : 'voice'),
      ?dur,
      formatShortTime(DateTime.parse(call['created_at'] as String).toLocal()),
    ].join(' · ');
    final canCall = conv != null && conv.myState == 'active' && !conv.isChannel;
    return ListTile(
      leading: conv == null ? const CircleAvatar(child: Icon(Icons.person_outline)) : ConversationAvatar(conversation: conv, me: me),
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: missed ? c.danger : null, fontWeight: FontWeight.w600)),
      subtitle: Row(children: [
        Icon(outgoing ? Icons.call_made_rounded : (missed ? Icons.call_missed_rounded : Icons.call_received_rounded), size: 16, color: missed ? c.danger : c.textSecondary),
        const SizedBox(width: 4),
        Expanded(child: Text(what, maxLines: 1, overflow: TextOverflow.ellipsis, style: tt.bodySmall)),
      ]),
      onTap: conv == null ? null : () => openChat(context, conv),
      trailing: !canCall
          ? null
          : Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                tooltip: live && group ? 'Join call' : 'Voice call',
                icon: Icon(Icons.call_outlined, color: c.accent),
                onPressed: () => _s.calls.start(conv.id, title, video: false),
              ),
              IconButton(
                tooltip: 'Video call',
                icon: Icon(Icons.videocam_outlined, color: c.accent),
                onPressed: () => _s.calls.start(conv.id, title, video: true),
              ),
            ]),
    );
  }
}
