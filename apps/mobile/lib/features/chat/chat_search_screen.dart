import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/models.dart';
import '../../design_system/glass.dart';
import '../../design_system/tokens.dart';
import '../../design_system/widgets.dart';
import 'chat_controller.dart';

/// Searches one conversation. Pops with the selected message's seq so the chat can jump to it.
class ChatSearchScreen extends StatefulWidget {
  const ChatSearchScreen({super.key, required this.controller});

  final ChatController controller;

  @override
  State<ChatSearchScreen> createState() => _ChatSearchScreenState();
}

class _ChatSearchScreenState extends State<ChatSearchScreen> {
  final _q = TextEditingController();
  Timer? _debounce;
  List<Message>? _results;
  bool _busy = false;
  String? _error;

  ChatController get ctrl => widget.controller;

  void _changed(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => _search(q));
  }

  Future<void> _search(String q) async {
    q = q.trim();
    if (q.length < 2) {
      setState(() => (_results = null, _error = null));
      return;
    }
    setState(() => _busy = true);
    try {
      final r = await ctrl.api.search(ctrl.conversation.id, q);
      if (mounted && _q.text.trim() == q) setState(() => (_results = r, _error = null));
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  /// Highlights matches of the query inside the text.
  TextSpan _highlight(String text, String q, TextStyle base, Color accent) {
    final lower = text.toLowerCase(), lq = q.toLowerCase();
    final spans = <TextSpan>[];
    var i = 0;
    while (lq.isNotEmpty) {
      final j = lower.indexOf(lq, i);
      if (j < 0) break;
      spans.add(TextSpan(text: text.substring(i, j)));
      spans.add(TextSpan(text: text.substring(j, j + q.length), style: TextStyle(color: accent, fontWeight: FontWeight.w700)));
      i = j + q.length;
    }
    spans.add(TextSpan(text: text.substring(i)));
    return TextSpan(style: base, children: spans);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    final conv = ctrl.conversation;
    final top = MediaQuery.paddingOf(context).top + 60;
    final results = _results;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: GlassAppBar(title: Text('Search ${conv.displayTitle(ctrl.me)}')),
      body: ListView(
        padding: EdgeInsets.only(top: top + Space.m, bottom: Space.xxxl),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.l),
            child: TextField(
              key: const Key('chatSearch.field'),
              controller: _q,
              autofocus: true,
              decoration: InputDecoration(
                hintText: 'Search messages',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _busy
                    ? const Padding(padding: EdgeInsets.all(14), child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)))
                    : null,
              ),
              onChanged: _changed,
              onSubmitted: _search,
            ),
          ),
          if (_error != null) NoticeBanner(icon: Icons.error_outline, text: _error!, color: c.danger),
          if (results != null && results.isEmpty)
            const Padding(padding: EdgeInsets.all(Space.xxl), child: Text('No messages found.', textAlign: TextAlign.center)),
          if (results != null && results.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.l, Space.l, Space.l, Space.xs),
              child: Semantics(liveRegion: true, child: Text('${results.length} result${results.length == 1 ? '' : 's'}', style: tt.labelLarge)),
            ),
          for (final m in results ?? const <Message>[])
            ListTile(
              leading: Avatar(name: conv.fullName(m.senderId), seed: m.senderId, size: 36, image: conv.member(m.senderId)?.avatar),
              title: Text(conv.shortName(m.senderId, ctrl.me), style: tt.labelLarge),
              subtitle: RichText(
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                text: _highlight(
                    m.content.type == 'text' ? (m.content.text ?? '') : (m.attachment?.filename ?? m.content.preview),
                    _q.text.trim(),
                    tt.bodyMedium!.copyWith(color: c.textPrimary),
                    c.accent),
              ),
              trailing: Text(formatShortTime(m.createdAt), style: tt.bodySmall),
              onTap: () => Navigator.of(context).pop(m.seq),
            ),
        ],
      ),
    );
  }
}
