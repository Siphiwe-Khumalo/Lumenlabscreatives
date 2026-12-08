import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../core/api_client.dart';
import '../../core/models.dart';
import '../../core/platform/video_source.dart';
import '../../design_system/tokens.dart';
import 'chat_controller.dart';
import 'media_widgets.dart';

String viewOnceLabel(String? kind) => switch (kind) {
      'image' => 'Photo',
      'video' => 'Video',
      'voice' => 'Voice message',
      _ => 'Message',
    };

IconData viewOnceIcon(String? kind) => switch (kind) {
      'image' => Icons.photo_outlined,
      'video' => Icons.videocam_outlined,
      'voice' => Icons.mic_none_rounded,
      _ => Icons.chat_bubble_outline_rounded,
    };

/// Bubble body for a view-once message.
class ViewOnceBody extends StatelessWidget {
  const ViewOnceBody({super.key, required this.item, required this.mine, required this.foreground, this.onOpen});

  final ChatItem item;
  final bool mine;
  final Color foreground;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final m = item.message;
    final kind = m?.viewOnceKind ?? (item.pending?.kind ?? 'text');
    final tt = Theme.of(context).textTheme;
    final String status;
    final bool canOpen;
    if (mine) {
      status = (m?.opened ?? false) ? 'Opened' : 'View once';
      canOpen = false;
    } else if (m?.viewed ?? false) {
      status = 'Opened';
      canOpen = false;
    } else {
      status = 'Tap to view once';
      canOpen = true;
    }
    final opened = status == 'Opened';
    return Semantics(
      button: canOpen,
      label: 'View-once ${viewOnceLabel(kind).toLowerCase()}. $status',
      onTap: canOpen ? onOpen : null,
      excludeSemantics: true,
      child: InkWell(
        key: Key('viewOnce.${item.seq ?? item.clientMsgId}'),
        borderRadius: BorderRadius.circular(12),
        onTap: canOpen ? onOpen : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: foreground.withValues(alpha: opened ? 0.35 : 0.9), width: 2, strokeAlign: BorderSide.strokeAlignInside),
              ),
              child: Center(
                child: opened
                    ? Icon(Icons.check_rounded, size: 16, color: foreground.withValues(alpha: 0.6))
                    : Text('1', style: TextStyle(color: foreground, fontWeight: FontWeight.w800, fontSize: 14)),
              ),
            ),
            const SizedBox(width: 10),
            Icon(viewOnceIcon(kind), size: 18, color: foreground.withValues(alpha: opened ? 0.6 : 1)),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                opened ? viewOnceLabel(kind) : '${viewOnceLabel(kind)} · $status',
                style: tt.bodyLarge?.copyWith(color: foreground.withValues(alpha: opened ? 0.65 : 1), fontStyle: opened ? FontStyle.italic : null),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Opens a view-once message full screen. Nothing is cached or saved on the device; closing
/// the screen ends access for good.
Future<void> openViewOnce(BuildContext context, ChatController ctrl, ChatItem item) async {
  final messenger = ScaffoldMessenger.of(context);
  final nav = Navigator.of(context);
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('View once'),
      content: const Text('You can open this only once. It disappears after you close it.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Not now')),
        FilledButton(key: const Key('viewOnce.open'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Open')),
      ],
    ),
  );
  if (ok != true) return;
  try {
    final r = await ctrl.openViewOnce(item);
    Uint8List? bytes;
    if (r.attachment != null && r.attachment!.kind != 'video') {
      bytes = await ctrl.api.attachmentBytes(r.attachment!.id); // direct: no cache, not saved
    }
    await nav.push(MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => _ViewOnceScreen(api: ctrl.api, content: r.content, attachment: r.attachment, bytes: bytes),
    ));
  } on ApiException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
  }
}

class _ViewOnceScreen extends StatefulWidget {
  const _ViewOnceScreen({required this.api, required this.content, this.attachment, this.bytes});

  final ApiClient api;
  final MessageContent content;
  final AttachmentInfo? attachment;
  final Uint8List? bytes;

  @override
  State<_ViewOnceScreen> createState() => _ViewOnceScreenState();
}

class _ViewOnceScreenState extends State<_ViewOnceScreen> {
  VideoPlayerController? _video;

  @override
  void initState() {
    super.initState();
    final a = widget.attachment;
    if (a != null && a.kind == 'video') {
      openVideoEphemeral(widget.api, a.id).then((c) async {
        await c.initialize();
        await c.play();
        if (!mounted) return c.dispose();
        setState(() => _video = c);
      }).catchError((_) {});
    }
  }

  @override
  void dispose() {
    _video?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.attachment;
    final text = widget.content.text ?? '';
    Widget body;
    if (a == null) {
      body = Padding(
        padding: const EdgeInsets.all(28),
        child: SelectionContainer.disabled(
          child: Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 26, height: 1.35)),
        ),
      );
    } else if (a.kind == 'image' && widget.bytes != null) {
      body = InteractiveViewer(child: Image.memory(widget.bytes!, fit: BoxFit.contain));
    } else if (a.kind == 'voice' && widget.bytes != null) {
      body = Padding(
        padding: const EdgeInsets.all(28),
        child: VoiceNotePlayer(attachment: a, localBytes: widget.bytes, durationMs: a.durationMs ?? 0, foreground: Colors.white),
      );
    } else if (a.kind == 'video') {
      final c = _video;
      body = c == null
          ? const CircularProgressIndicator(color: Colors.white)
          : AspectRatio(aspectRatio: c.value.aspectRatio == 0 ? 1 : c.value.aspectRatio, child: VideoPlayer(c));
    } else {
      body = const Text('This can’t be shown here', style: TextStyle(color: Colors.white));
    }
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('View once'),
        leading: IconButton(tooltip: 'Close', icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.pop(context)),
      ),
      body: SafeArea(
        child: Column(children: [
          Expanded(child: Center(child: body)),
          if (a != null && (widget.content.text ?? '').isNotEmpty)
            Padding(padding: const EdgeInsets.all(Space.l), child: Text(widget.content.text!, style: const TextStyle(color: Colors.white))),
          const Padding(
            padding: EdgeInsets.all(Space.m),
            child: Text('This message disappears when you close it.', style: TextStyle(color: Colors.white70, fontSize: 13)),
          ),
        ]),
      ),
    );
  }
}
