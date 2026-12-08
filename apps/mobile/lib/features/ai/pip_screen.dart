import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/api_client.dart';
import '../../design_system/tokens.dart';

const pipName = 'Pip';

/// Chat with Pip, the AI assistant (Claude by Anthropic, through the Pingo server). The chat
/// is kept only on this device; the server forwards it to Anthropic and keeps nothing.
class PipScreen extends StatefulWidget {
  const PipScreen({super.key});

  @override
  State<PipScreen> createState() => _PipScreenState();
}

class _Turn {
  _Turn(this.role, this.text, {this.note});
  final String role; // user | assistant
  final String text;
  final String? note;
  Map<String, String> toJson() => {'role': role, 'text': text, 'note': ?note};
  static _Turn fromJson(Map j) => _Turn(j['role'] as String, j['text'] as String, note: j['note'] as String?);
}

class _PipScreenState extends State<PipScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _turns = <_Turn>[];
  Map<String, dynamic>? _status;
  String? _error;
  bool _thinking = false, _loaded = false;
  late ApiClient _api;
  String _key = 'pip_chat';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    _api = AppScope.of(context).api;
    _key = 'pip_chat_${_api.session?.accountId ?? ''}';
    _restore();
    _refreshStatus();
  }

  Future<void> _restore() async {
    try {
      final raw = await _api.offlineCache.read(_key);
      if (raw == null) return;
      final list = jsonDecode(raw) as List;
      setState(() => _turns.addAll([for (final t in list) _Turn.fromJson(t as Map)]));
      _toEnd();
    } catch (_) {}
  }

  void _save() {
    final keep = _turns.length > 200 ? _turns.sublist(_turns.length - 200) : _turns;
    unawaited(_api.offlineCache.write(_key, jsonEncode([for (final t in keep) t.toJson()])).catchError((_) {}));
  }

  Future<void> _refreshStatus() async {
    try {
      final s = await _api.aiStatus();
      if (mounted) setState(() => _status = s);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'You’re offline. $pipName needs the internet.');
    }
  }

  void _toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: Motion.base, curve: Motion.curve);
      });

  Future<void> _send([String? retry]) async {
    final text = (retry ?? _input.text).trim();
    if (text.isEmpty || _thinking) return;
    if (retry == null) {
      _input.clear();
      _turns.add(_Turn('user', text));
    }
    setState(() => (_thinking = true, _error = null));
    _toEnd();
    try {
      final recent = _turns.length > 40 ? _turns.sublist(_turns.length - 40) : _turns;
      final r = await _api.aiChat([for (final t in recent) {'role': t.role, 'text': t.text}]);
      _turns.add(_Turn('assistant', r['text'] as String? ?? '',
          note: r['refused'] == true ? 'Pip can’t help with this one.' : (r['truncated'] == true ? 'Answer cut short — ask Pip to continue.' : null)));
      _status = {...?_status, 'used_today': r['used_today'], 'daily_limit': r['daily_limit']};
      _save();
    } on ApiException catch (e) {
      _error = e.message;
    } catch (_) {
      _error = 'Couldn’t reach $pipName. Check your connection and try again.';
    } finally {
      if (mounted) setState(() => _thinking = false);
      _toEnd();
    }
  }

  Future<void> _clear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear chat with Pip?'),
        content: const Text('This removes the conversation from this phone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Clear')),
        ],
      ),
    );
    if (ok != true) return;
    setState(_turns.clear);
    _save();
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Widget _bubble(_Turn t) {
    final c = context.colors;
    final mine = t.role == 'user';
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onLongPress: () async {
          await Clipboard.setData(ClipboardData(text: t.text));
          if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copied')));
        },
        child: Container(
          constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.82),
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: mine ? c.accent : c.surface,
            borderRadius: BorderRadius.circular(18),
            border: mine ? null : Border.all(color: c.textPrimary.withValues(alpha: 0.08)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(t.text, style: TextStyle(color: mine ? c.onAccent : c.textPrimary, fontSize: 15, height: 1.35)),
            if (t.note != null)
              Padding(padding: const EdgeInsets.only(top: 6), child: Text(t.note!, style: TextStyle(color: c.textSecondary, fontSize: 12))),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    final st = _status;
    final available = st?['available'] == true;
    final left = st == null ? null : ((st['daily_limit'] as num? ?? 0) - (st['used_today'] as num? ?? 0)).clamp(0, 1 << 30);
    return Scaffold(
      appBar: AppBar(
        title: Row(children: [
          CircleAvatar(radius: 16, backgroundColor: c.accent.withValues(alpha: 0.15), child: Icon(Icons.auto_awesome_rounded, size: 18, color: c.accent)),
          const SizedBox(width: Space.s),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text(pipName),
            Text(left == null ? 'AI assistant' : 'AI assistant · $left left today', style: tt.bodySmall?.copyWith(color: c.textSecondary)),
          ]),
        ]),
        actions: [if (_turns.isNotEmpty) IconButton(tooltip: 'Clear chat', icon: const Icon(Icons.delete_sweep_outlined), onPressed: _clear)],
      ),
      body: Column(children: [
        Expanded(
          child: ListView(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.m),
            children: [
              Container(
                padding: const EdgeInsets.all(Space.m),
                margin: const EdgeInsets.only(bottom: Space.m),
                decoration: BoxDecoration(color: c.textPrimary.withValues(alpha: 0.04), borderRadius: BorderRadius.circular(16)),
                child: Text(
                  'Hi, I’m Pip — ask me anything, or ask me to write or reply to a message for you.\n\n'
                  'Pip is AI (Claude by Anthropic) and can make mistakes. What you type here is sent to Anthropic to get an answer; '
                  'it isn’t end-to-end encrypted and Pip can’t see your other chats. Don’t share passwords or private details. '
                  'This chat is saved only on this phone.',
                  style: tt.bodySmall?.copyWith(color: c.textSecondary),
                ),
              ),
              for (final t in _turns) _bubble(t),
              if (_thinking)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: Space.s),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                      const SizedBox(width: Space.s),
                      Text('Pip is thinking…', style: tt.bodySmall),
                    ]),
                  ),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: Space.s),
                  child: Row(children: [
                    Expanded(child: Text(_error!, style: TextStyle(color: c.danger))),
                    if (_turns.isNotEmpty && _turns.last.role == 'user')
                      TextButton(onPressed: () => _send(_turns.last.text), child: const Text('Try again')),
                  ]),
                ),
              if (st != null && !available)
                Padding(padding: const EdgeInsets.all(Space.m), child: Text(st['reason'] as String? ?? 'Pip isn’t available right now.', textAlign: TextAlign.center)),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Space.m, Space.xs, Space.m, Space.m),
            child: Row(children: [
              Expanded(
                child: TextField(
                  key: const Key('pip.input'),
                  controller: _input,
                  enabled: available,
                  minLines: 1,
                  maxLines: 5,
                  maxLength: 8000,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(hintText: 'Message Pip', counterText: ''),
                  onSubmitted: (_) => _send(),
                ),
              ),
              const SizedBox(width: Space.s),
              IconButton.filled(
                key: const Key('pip.send'),
                tooltip: 'Send',
                onPressed: available && !_thinking ? _send : null,
                icon: const Icon(Icons.arrow_upward_rounded),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}
