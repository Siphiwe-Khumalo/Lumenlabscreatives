import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/models.dart';
import '../../design_system/widgets.dart';

/// A conversation's avatar: the group photo if set, else initials (group title or peer name).
class ConversationAvatar extends StatelessWidget {
  const ConversationAvatar({super.key, required this.conversation, required this.me, this.size = 44});

  final Conversation conversation;
  final String me;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = conversation;
    final fallback = c.isGroup
        ? Avatar(name: c.title ?? 'Group', seed: c.id, size: size, square: true)
        : c.isSelf
            ? Avatar(name: c.members.first.displayName, seed: me, size: size, image: c.members.first.avatar)
            : Avatar(name: c.peer(me)?.displayName ?? '?', seed: c.peer(me)?.accountId ?? c.id, size: size, image: c.peer(me)?.avatar);
    final photo = c.avatarAttachmentId;
    if (photo == null) return fallback;
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(c.isGroup ? size * 0.32 : size / 2),
        child: SizedBox.square(
          dimension: size,
          child: FutureBuilder<Uint8List>(
            future: AppScope.of(context).cache.get(photo),
            builder: (_, snap) => snap.hasData ? Image.memory(snap.data!, fit: BoxFit.cover, gaplessPlayback: true) : fallback,
          ),
        ),
      ),
    );
  }
}
