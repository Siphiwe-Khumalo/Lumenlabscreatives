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
        ? Stack(alignment: Alignment.center, children: [
            Avatar(name: c.title ?? 'Group', seed: c.id, size: size),
          ])
        : Avatar(name: c.peer(me)?.displayName ?? '?', seed: c.peer(me)?.accountId ?? c.id, size: size);
    final photo = c.avatarAttachmentId;
    if (photo == null) return fallback;
    return ExcludeSemantics(
      child: ClipOval(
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
