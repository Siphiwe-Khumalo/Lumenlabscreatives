import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/api_client.dart';
import '../../core/models.dart';
import '../../design_system/glass.dart';
import '../../design_system/tokens.dart';
import '../../design_system/widgets.dart';
import 'chat_controller.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.conversation});

  final Conversation conversation;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  ChatController? _ctrl;
  final _input = TextEditingController();
  final _scroll = ScrollController();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ctrl != null) return;
    final s = AppScope.of(context);
    s.conversations.openConversationId = widget.conversation.id;
    _ctrl = ChatController(api: s.api, realtime: s.realtime, conversation: widget.conversation)..loadInitial();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 400) _ctrl!.loadOlder();
    });
  }

  @override
  void dispose() {
    final s = AppScope.of(context);
    if (s.conversations.openConversationId == widget.conversation.id) s.conversations.openConversationId = null;
    _ctrl?.dispose();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _send() {
    final text = _input.text;
    if (text.trim().isEmpty) return;
    _input.clear();
    _ctrl!.send(text);
    if (_scroll.hasClients) _scroll.animateTo(0, duration: Motion.base, curve: Motion.curve);
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = _ctrl!;
    final me = AppScope.of(context).auth.accountId ?? '';
    final c = context.colors;
    return ListenableBuilder(
      listenable: ctrl,
      builder: (context, _) {
        final peer = ctrl.conversation.peer(me);
        final name = peer?.displayName ?? 'Conversation';
        final top = MediaQuery.paddingOf(context).top + 60;
        return Scaffold(
          extendBodyBehindAppBar: true,
          appBar: GlassAppBar(
            title: Text(name),
            subtitle: peer == null ? null : Text('@${peer.username}'),
          ),
          body: Column(children: [
            Expanded(
              child: Stack(children: [
                if (ctrl.loadingInitial)
                  const Center(child: CircularProgressIndicator())
                else if (ctrl.items.isEmpty)
                  EmptyState(icon: Icons.waving_hand_outlined, title: 'Say hello', body: 'Send the first message to $name.')
                else
                  ListView.builder(
                    controller: _scroll,
                    reverse: true,
                    padding: EdgeInsets.fromLTRB(Space.m, Space.m, Space.m, top + 56),
                    itemCount: ctrl.items.length + (ctrl.loadingOlder ? 1 : 0),
                    itemBuilder: (context, i) {
                      if (i == ctrl.items.length) {
                        return const Padding(padding: EdgeInsets.all(Space.l), child: Center(child: CircularProgressIndicator()));
                      }
                      final idx = ctrl.items.length - 1 - i;
                      final item = ctrl.items[idx];
                      final prev = idx > 0 ? ctrl.items[idx - 1] : null;
                      return MessageBubble(
                        key: ValueKey(item.clientMsgId),
                        item: item,
                        mine: item.senderId == me,
                        state: ctrl.stateOf(item),
                        groupedWithPrevious: prev != null && prev.senderId == item.senderId,
                        onRetry: () => ctrl.retry(item),
                      );
                    },
                  ),
                Positioned(
                  top: top,
                  left: 0,
                  right: 0,
                  child: NoticeBanner(
                    icon: Icons.lock_open_outlined,
                    color: c.warning,
                    text: 'Development build: messages are not end-to-end encrypted yet.',
                  ),
                ),
              ]),
            ),
            if (ctrl.conversation.isRequest) _RequestBar(name: name, onAccept: ctrl.acceptRequest),
            if (ctrl.error != null && ctrl.items.isEmpty)
              NoticeBanner(icon: Icons.error_outline, text: ctrl.error!.message, color: c.danger),
            _Composer(controller: _input, onSend: _send),
          ]),
        );
      },
    );
  }
}

class _RequestBar extends StatelessWidget {
  const _RequestBar({required this.name, required this.onAccept});

  final String name;
  final Future<void> Function() onAccept;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(Space.l),
      color: context.colors.surface,
      child: Column(children: [
        Text('$name wants to message you. They won’t know you’ve seen this until you reply or accept.',
            style: Theme.of(context).textTheme.bodyMedium, textAlign: TextAlign.center),
        const SizedBox(height: Space.m),
        FilledButton(
          key: const Key('chat.accept'),
          onPressed: () => onAccept().catchError((Object e) {
            if (context.mounted && e is ApiException) {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
            }
          }),
          child: const Text('Accept'),
        ),
      ]),
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({required this.controller, required this.onSend});

  final TextEditingController controller;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return GlassSurface(
      border: Border(top: BorderSide(color: c.glassStroke)),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.s, Space.s),
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(
              child: TextField(
                key: const Key('chat.input'),
                controller: controller,
                minLines: 1,
                maxLines: 6,
                maxLength: 8000,
                buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => onSend(),
                decoration: InputDecoration(
                  hintText: 'Message',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none),
                  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide(color: c.accent)),
                ),
              ),
            ),
            const SizedBox(width: Space.xs),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: controller,
              builder: (_, v, _) => IconButton.filled(
                key: const Key('chat.send'),
                tooltip: 'Send',
                onPressed: v.text.trim().isEmpty ? null : onSend,
                icon: const Icon(Icons.arrow_upward_rounded),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class MessageBubble extends StatelessWidget {
  const MessageBubble({
    super.key,
    required this.item,
    required this.mine,
    required this.state,
    required this.groupedWithPrevious,
    required this.onRetry,
  });

  final ChatItem item;
  final bool mine;
  final DeliveryState state;
  final bool groupedWithPrevious;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    final fg = mine ? c.onBubbleOut : c.textPrimary;
    final time = formatShortTime(item.createdAt);
    final (IconData icon, String label) = switch (state) {
      DeliveryState.sending => (Icons.schedule, 'Sending'),
      DeliveryState.failed => (Icons.error_outline, 'Not sent'),
      DeliveryState.sent => (Icons.check, 'Sent'),
      DeliveryState.delivered => (Icons.done_all, 'Delivered'),
    };
    const r = Radius.circular(Radii.bubble);
    const tail = Radius.circular(Radii.bubbleTail);
    final bubble = Container(
      constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.78 > 560 ? 560 : MediaQuery.sizeOf(context).width * 0.78),
      padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, 6),
      decoration: BoxDecoration(
        color: mine ? c.bubbleOut : c.bubbleIn,
        borderRadius: BorderRadius.only(
          topLeft: r,
          topRight: r,
          bottomLeft: mine ? r : tail,
          bottomRight: mine ? tail : r,
        ),
        border: mine ? null : Border.all(color: c.glassStroke),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
        Align(
          alignment: Alignment.centerLeft,
          widthFactor: 1,
          child: Text(item.content.preview,
              style: tt.bodyLarge?.copyWith(color: fg, fontStyle: item.content.type == 'text' ? null : FontStyle.italic)),
        ),
        const SizedBox(height: 2),
        Row(mainAxisSize: MainAxisSize.min, children: [
          Text(time, style: tt.bodySmall?.copyWith(color: fg.withValues(alpha: 0.75), fontSize: 12)),
          if (mine) ...[
            const SizedBox(width: 4),
            Icon(icon, size: 14, color: state == DeliveryState.failed ? c.danger : fg.withValues(alpha: 0.85), semanticLabel: label),
          ],
        ]),
      ]),
    );
    return Padding(
      padding: EdgeInsets.only(top: groupedWithPrevious ? 2 : Space.s),
      child: Semantics(
        label: '${mine ? 'You' : 'They'} said: ${item.content.preview}. $time${mine ? '. $label' : ''}',
        excludeSemantics: true,
        child: Row(
          mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start,
          children: [
            if (mine && state == DeliveryState.failed)
              IconButton(
                tooltip: 'Retry sending',
                icon: Icon(Icons.refresh, color: c.danger),
                onPressed: onRetry,
              ),
            Flexible(child: bubble),
          ],
        ),
      ),
    );
  }
}
