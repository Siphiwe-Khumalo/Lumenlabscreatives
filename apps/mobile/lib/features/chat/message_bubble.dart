import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../../design_system/tokens.dart';
import '../../design_system/widgets.dart';
import 'chat_controller.dart';
import 'media_widgets.dart';
import '../studio/studio_screen.dart' show SharePreviewScreen;
import '../studio/studio_widgets.dart' show StickerView;
import 'video_widgets.dart';
import 'view_once.dart';

/// Ticks colour for "read" on the outgoing bubble (distinct from delivered, not colour-only:
/// the accessible label and message info sheet also state it).
const _readTick = Color(0xFF9FF0FF);

(IconData, String) deliveryIcon(DeliveryState s) => switch (s) {
  DeliveryState.uploading => (Icons.cloud_upload_outlined, 'Uploading'),
  DeliveryState.sending => (Icons.schedule, 'Sending'),
  DeliveryState.failed => (Icons.error_outline, 'Not sent'),
  DeliveryState.sent => (Icons.check, 'Sent'),
  DeliveryState.delivered => (Icons.done_all, 'Delivered'),
  DeliveryState.read => (Icons.done_all, 'Read'),
};

class MessageBubble extends StatelessWidget {
  const MessageBubble({
    super.key,
    required this.item,
    required this.mine,
    required this.state,
    required this.groupedWithPrevious,
    required this.onRetry,
    required this.me,
    this.senderName,
    this.replyAuthor,
    this.onReplyTap,
    this.onActions,
    this.onReactionTap,
    this.onReactionDetails,
    this.highlighted = false,
    this.nameOf,
    this.onOpenViewOnce,
    this.structuredBuilder,
  });

  final VoidCallback? onOpenViewOnce;

  /// Builds the card for polls and events (needs the chat controller, so the screen supplies it).
  final Widget Function(ChatItem item, Color foreground)? structuredBuilder;

  final ChatItem item;
  final bool mine, groupedWithPrevious, highlighted;
  final DeliveryState state;
  final VoidCallback onRetry;
  final String me;

  /// Shown above incoming messages in groups.
  final String? senderName;
  final String? replyAuthor;
  final VoidCallback? onReplyTap;
  final VoidCallback? onActions;
  final void Function(String emoji)? onReactionTap;
  final void Function(Reaction r)? onReactionDetails;
  final String Function(String accountId)? nameOf;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    final fg = mine ? c.onBubbleOut : c.textPrimary;
    final time = formatShortTime(item.createdAt);
    final (icon, label) = deliveryIcon(state);
    final width = MediaQuery.sizeOf(context).width;
    final maxW = width * 0.78 > 560 ? 560.0 : width * 0.78;
    final content = item.content;
    final deleted = item.isDeleted;
    final att = item.attachment;
    final local = item.pending;

    const r = Radius.circular(Radii.bubble);
    final near = Radius.circular(groupedWithPrevious ? 8 : Radii.bubble); // sender-side top corner
    const tail = Radius.circular(8);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final children = <Widget>[];
    if (senderName != null && !mine && !groupedWithPrevious) {
      children.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: Text(
            senderName!,
            style: tt.labelLarge?.copyWith(color: c.accent, fontWeight: FontWeight.w600),
          ),
        ),
      );
    }
    if (content.forwarded && !deleted) {
      children.add(Padding(
        padding: const EdgeInsets.only(bottom: 2),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.shortcut_rounded, size: 14, color: fg.withValues(alpha: 0.7)),
          const SizedBox(width: 4),
          Text('Forwarded', style: tt.bodySmall?.copyWith(color: fg.withValues(alpha: 0.7), fontStyle: FontStyle.italic)),
        ]),
      ));
    }
    final statusRef = content.statusRef;
    if (statusRef != null && !deleted) {
      children.add(
        Container(
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
          decoration: BoxDecoration(
            color: fg.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(12),
            border: Border(left: BorderSide(color: mine ? fg.withValues(alpha: 0.7) : c.accent, width: 3)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.auto_awesome_rounded, size: 14, color: fg.withValues(alpha: 0.8)),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  'Status · ${statusRef['preview'] ?? ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tt.bodySmall?.copyWith(color: fg.withValues(alpha: 0.85)),
                ),
              ),
            ],
          ),
        ),
      );
      if (statusRef['reaction'] is String) {
        children.add(Text(statusRef['reaction'] as String, style: const TextStyle(fontSize: 34)));
      }
    }
    if (item.replyTo != null && !deleted) {
      children.add(_ReplyQuote(reply: item.replyTo!, author: replyAuthor, foreground: fg, onTap: onReplyTap));
    }
    if (deleted) {
      children.add(
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.block, size: 16, color: fg.withValues(alpha: 0.7)),
            const SizedBox(width: 6),
            Text(
              'This message was deleted',
              style: tt.bodyLarge?.copyWith(color: fg.withValues(alpha: 0.75), fontStyle: FontStyle.italic),
            ),
          ],
        ),
      );
    } else if (item.isViewOnce) {
      children.add(ViewOnceBody(item: item, mine: mine, foreground: fg, onOpen: onOpenViewOnce));
    } else {
      switch (content.type) {
        case 'image':
          children.add(ImageBubbleContent(attachment: att, localBytes: local?.bytes, maxWidth: maxW - 24, progress: local != null && local.resumable ? local.progress : null));
        case 'video':
          children.add(VideoBubbleContent(attachment: att, localBytes: local?.bytes, progress: local?.progress, maxWidth: maxW - 24));
        case 'file':
          children.add(FileBubbleContent(attachment: att, pendingName: local?.filename, pendingSize: local?.bytes.length, foreground: fg));
        case 'sticker' || 'gif':
          if (att != null) children.add(StickerView(attachment: att, sound: content.sound, size: 160));
        case 'pack' || 'creation':
          children.add(_SharedCard(content: content, foreground: fg));
        case 'poll' || 'event':
          children.add(structuredBuilder?.call(item, fg) ?? Text(content.preview, style: tt.bodyLarge?.copyWith(color: fg)));
        case 'voice':
          children.add(
            VoiceNotePlayer(attachment: att, localBytes: local?.bytes, durationMs: att?.durationMs ?? local?.durationMs ?? 0, foreground: fg),
          );
      }
      final text = item.isViewOnce ? null : content.text;
      if (item.isViewOnce) {
        // body already added
      } else if (text != null && text.isNotEmpty && !(statusRef?['reaction'] is String && text.startsWith('Reacted '))) {
        children.add(
          Padding(
            padding: EdgeInsets.only(top: content.isAttachment ? Space.xs : 0),
            child: Text.rich(mentionSpans(text, tt.bodyLarge?.copyWith(color: fg), mine ? fg : c.accent), style: tt.bodyLarge?.copyWith(color: fg)),
          ),
        );
      } else if (!content.isAttachment && content.type != 'pack' && content.type != 'creation' && content.type != 'poll' && content.type != 'event') {
        children.add(
          Text(
            content.preview,
            style: tt.bodyLarge?.copyWith(color: fg, fontStyle: FontStyle.italic),
          ),
        );
      }
    }
    children.add(const SizedBox(height: 2));
    children.add(
      Align(
        alignment: Alignment.centerRight,
        widthFactor: 1,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (item.isEdited && !deleted) Text('Edited · ', style: tt.bodySmall?.copyWith(color: fg.withValues(alpha: 0.7), fontSize: 12)),
            Text(time, style: tt.bodySmall?.copyWith(color: fg.withValues(alpha: 0.75), fontSize: 12)),
            if (mine && !deleted) ...[
              const SizedBox(width: 4),
              Icon(
                icon,
                size: 15,
                color: switch (state) {
                  DeliveryState.failed => c.danger,
                  DeliveryState.read => _readTick,
                  _ => fg.withValues(alpha: 0.8),
                },
              ),
            ],
          ],
        ),
      ),
    );

    final bubble = AnimatedContainer(
      duration: Motion.slow,
      curve: Motion.curve,
      constraints: BoxConstraints(maxWidth: maxW),
      padding: EdgeInsets.fromLTRB(
        (content.type == 'image' || content.type == 'video') && !deleted ? Space.xs : Space.m,
        Space.s,
        (content.type == 'image' || content.type == 'video') && !deleted ? Space.xs : Space.m,
        6,
      ),
      decoration: BoxDecoration(
        color: content.isSticker && !deleted && !highlighted
            ? (mine ? c.bubbleOut : c.bubbleIn).withValues(alpha: 0.0)
            : highlighted ? Color.alphaBlend(c.accent.withValues(alpha: 0.22), mine ? c.bubbleOut : c.bubbleIn) : (mine ? c.bubbleOut : c.bubbleIn),
        borderRadius: BorderRadius.only(
          topLeft: mine ? r : near,
          topRight: mine ? near : r,
          bottomLeft: mine ? r : tail,
          bottomRight: mine ? tail : r,
        ),
        border: highlighted ? Border.all(color: c.accent, width: 2) : null,
        boxShadow: content.isSticker && !deleted ? null : [BoxShadow(color: Colors.black.withValues(alpha: dark ? 0.22 : 0.06), blurRadius: 6, offset: const Offset(0, 2))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: children),
    );

    final reactions = item.reactions;
    final who = mine ? 'You' : (senderName ?? 'They');
    final semantic = StringBuffer('$who said: ')
      ..write(deleted ? 'This message was deleted' : (content.type == 'text' ? (content.text ?? '') : content.preview))
      ..write('. $time');
    if (item.replyTo != null && !deleted) semantic.write('. Reply to ${replyAuthor ?? 'a message'}');
    if (item.isEdited && !deleted) semantic.write('. Edited');
    if (reactions.isNotEmpty) semantic.write('. Reactions: ${reactions.map((r) => '${r.emoji} ${r.accountIds.length}').join(', ')}');
    if (mine && !deleted) semantic.write('. $label');

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Motion.base,
      curve: Motion.curve,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, (1 - t) * 10), child: child),
      ),
      child: Padding(
        padding: EdgeInsets.only(top: groupedWithPrevious ? 3 : Space.m),
        child: Column(
          crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start,
              children: [
                if (mine && state == DeliveryState.failed)
                  IconButton(
                    tooltip: 'Retry sending',
                    icon: Icon(Icons.refresh, color: c.danger),
                    onPressed: onRetry,
                  ),
                Flexible(
                  child: Semantics(
                    container: true,
                    label: semantic.toString(),
                    onLongPressHint: 'Message actions',
                    onLongPress: onActions,
                    child: GestureDetector(
                      onLongPress: onActions,
                      onSecondaryTap: onActions,
                      child: ExcludeSemantics(excluding: content.type == 'text' || deleted, child: bubble),
                    ),
                  ),
                ),
              ],
            ),
            if (reactions.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  alignment: mine ? WrapAlignment.end : WrapAlignment.start,
                  children: [
                    for (final r in reactions)
                      _ReactionChip(
                        reaction: r,
                        mineReacted: r.accountIds.contains(me),
                        onTap: () => onReactionTap?.call(r.emoji),
                        onLongPress: () => onReactionDetails?.call(r),
                        names: nameOf == null ? null : r.accountIds.map(nameOf!).join(', '),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ReplyQuote extends StatelessWidget {
  const _ReplyQuote({required this.reply, required this.author, required this.foreground, this.onTap});

  final ReplyRef reply;
  final String? author;
  final Color foreground;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final fg = foreground;
    final text = reply.unavailable
        ? 'Original message isn’t available'
        : reply.deleted
        ? 'Original message was deleted'
        : (reply.content?.preview ?? '');
    final tappable = !reply.unavailable && !reply.deleted && onTap != null;
    return Semantics(
      button: tappable,
      label: 'Replying to ${author ?? 'a message'}: $text${tappable ? '. Show original' : ''}',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: tappable ? onTap : null,
        child: Container(
          margin: const EdgeInsets.only(bottom: Space.xs),
          padding: const EdgeInsets.fromLTRB(Space.s, 6, Space.s, 6),
          decoration: BoxDecoration(
            color: fg.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(Radii.chip),
            border: Border(left: BorderSide(color: fg == c.textPrimary ? c.accent : fg.withValues(alpha: 0.8), width: 3)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (author != null && !reply.unavailable)
                Text(
                  author!,
                  style: TextStyle(color: fg, fontWeight: FontWeight.w600, fontSize: 13),
                ),
              Text(
                text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: fg.withValues(alpha: 0.85),
                  fontSize: 13,
                  fontStyle: reply.unavailable || reply.deleted ? FontStyle.italic : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReactionChip extends StatelessWidget {
  const _ReactionChip({required this.reaction, required this.mineReacted, required this.onTap, required this.onLongPress, this.names});

  final Reaction reaction;
  final bool mineReacted;
  final VoidCallback onTap, onLongPress;
  final String? names;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final n = reaction.accountIds.length;
    return Semantics(
      container: true,
      button: true,
      selected: mineReacted,
      label: '${reaction.emoji} $n${names != null ? ', $names' : ''}. ${mineReacted ? 'Remove your reaction' : 'Add this reaction'}',
      excludeSemantics: true,
      child: Material(
        color: mineReacted ? c.accent.withValues(alpha: 0.16) : c.surface,
        shape: StadiumBorder(side: BorderSide(color: mineReacted ? c.accent : c.glassStroke)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          onLongPress: onLongPress,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            child: Text('${reaction.emoji} $n', style: TextStyle(fontSize: 13, color: c.textPrimary)),
          ),
        ),
      ),
    );
  }
}

/// Centered group-event line ("Ann added Ben").
class SystemMessageRow extends StatelessWidget {
  const SystemMessageRow({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.s),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: 6),
          decoration: BoxDecoration(
            color: c.surface.withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(Radii.input),
            border: Border.all(color: c.glassStroke),
          ),
          child: Text(text, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
        ),
      ),
    );
  }
}

class DateSeparator extends StatelessWidget {
  const DateSeparator({super.key, required this.date});

  final DateTime date;

  static String label(DateTime d, {DateTime? now}) {
    final n = now ?? DateTime.now();
    final local = d.toLocal();
    final today = DateTime(n.year, n.month, n.day);
    final day = DateTime(local.year, local.month, local.day);
    final diff = today.difference(day).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${local.day} ${months[local.month - 1]}${local.year != n.year ? ' ${local.year}' : ''}';
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: Space.l, bottom: Space.xs),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: context.colors.surface.withValues(alpha: 0.75),
            borderRadius: BorderRadius.circular(20),
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 8, offset: const Offset(0, 2))],
          ),
          child: Text(label(date).toUpperCase(),
              style: Theme.of(context).textTheme.labelSmall?.copyWith(color: context.colors.textSecondary, fontWeight: FontWeight.w700, letterSpacing: 1)),
        ),
      ),
    );
  }
}

/// A shared Studio pack or creation, with a button to preview and save it.
class _SharedCard extends StatelessWidget {
  const _SharedCard({required this.content, required this.foreground});

  final MessageContent content;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final pack = content.type == 'pack';
    final ref = content.ref;
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 200),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(pack ? Icons.collections_bookmark_outlined : Icons.palette_outlined, color: foreground),
          const SizedBox(width: 8),
          Flexible(child: Text(content.text ?? '', style: tt.titleSmall?.copyWith(color: foreground))),
        ]),
        Text(pack ? 'Sticker pack' : 'Shared from Pingo Studio', style: tt.bodySmall?.copyWith(color: foreground.withValues(alpha: 0.8))),
        const SizedBox(height: 6),
        if (ref != null)
          OutlinedButton(
            style: OutlinedButton.styleFrom(foregroundColor: foreground, side: BorderSide(color: foreground.withValues(alpha: 0.5))),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => SharePreviewScreen(shareId: ref))),
            child: const Text('View'),
          ),
      ]),
    );
  }
}

final _mentionRe = RegExp(r'(?<![\w@])@\w+');

/// Message text with @mentions (and @everyone) in bold.
TextSpan mentionSpans(String text, TextStyle? base, Color highlight) {
  final spans = <InlineSpan>[];
  var i = 0;
  for (final m in _mentionRe.allMatches(text)) {
    if (m.start > i) spans.add(TextSpan(text: text.substring(i, m.start)));
    spans.add(TextSpan(text: m.group(0), style: TextStyle(color: highlight, fontWeight: FontWeight.w800)));
    i = m.end;
  }
  if (i < text.length) spans.add(TextSpan(text: text.substring(i)));
  return TextSpan(style: base, children: spans);
}
