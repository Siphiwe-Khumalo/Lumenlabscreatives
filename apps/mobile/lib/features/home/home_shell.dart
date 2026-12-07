import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../design_system/brand.dart';
import '../../design_system/layout.dart';
import '../../design_system/tokens.dart';
import '../../design_system/widgets.dart';
import '../chat/chat_screen.dart';
import '../conversations/conversations_screen.dart';

/// Home: the chat list on phones; list + conversation side by side on wide screens.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  late AppServices _s;
  bool _init = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_init) return;
    _init = true;
    _s = AppScope.of(context);
    _s.conversations.addListener(_syncSelection);
  }

  /// Drop the selection when that conversation disappears (left, removed, declined).
  void _syncSelection() {
    final sel = _s.selectedChat.value;
    if (sel != null && !_s.conversations.loading && _s.conversations.byId(sel.id) == null) _s.selectedChat.value = null;
  }

  @override
  void dispose() {
    _s.conversations.removeListener(_syncSelection);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!isWide(context)) return const ConversationsScreen();
    final c = context.colors;
    return Scaffold(
      body: Row(children: [
        SizedBox(
          width: 380,
          child: DecoratedBox(
            decoration: BoxDecoration(border: Border(right: BorderSide(color: c.glassStroke))),
            child: const ConversationsScreen(embedded: true),
          ),
        ),
        Expanded(
          child: ValueListenableBuilder(
            valueListenable: _s.selectedChat,
            builder: (context, conv, _) => AnimatedSwitcher(
              duration: Motion.base,
              child: conv == null
                  ? const _NoChatSelected()
                  : ChatScreen(key: ValueKey(conv.id), conversation: conv, embedded: true),
            ),
          ),
        ),
      ]),
    );
  }
}

class _NoChatSelected extends StatelessWidget {
  const _NoChatSelected();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const PingoMark(size: 72),
          const SizedBox(height: Space.xxl),
          Text('Pick up where you left off', style: tt.headlineSmall, textAlign: TextAlign.center),
          const SizedBox(height: Space.s),
          Text('Choose a conversation on the left, or start a new one with someone’s username.',
              style: tt.bodyMedium?.copyWith(color: c.textSecondary), textAlign: TextAlign.center),
          const SizedBox(height: Space.xxl),
          const EncryptionPill(),
        ]),
      ),
    );
  }
}
