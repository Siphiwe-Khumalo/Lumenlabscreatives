import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/api_client.dart';
import '../../core/models.dart';

/// Block or unblock someone (asks first when blocking).
Future<void> toggleBlock(BuildContext context, String accountId, String name) async {
  final s = AppScope.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final blocked = Blocks.ids.contains(accountId);
  if (!blocked) {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Block $name?'),
        content: const Text('They won’t be able to message you, call you or start a new chat with you. They won’t be told.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Block')),
        ],
      ),
    );
    if (ok != true) return;
  }
  try {
    if (blocked) {
      await s.api.unblock(accountId);
      Blocks.ids = {...Blocks.ids}..remove(accountId);
    } else {
      await s.api.block(accountId);
      Blocks.ids = {...Blocks.ids, accountId};
    }
    s.conversations.notifyBlocksChanged();
    messenger.showSnackBar(SnackBar(content: Text(blocked ? '$name unblocked' : '$name blocked')));
  } on ApiException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
  }
}

const _reasons = [
  ('spam', 'Spam or unwanted messages'),
  ('harassment', 'Harassment or bullying'),
  ('inappropriate', 'Inappropriate or sexual content'),
  ('scam', 'Scam or fraud'),
  ('underage', 'They seem to be a child at risk'),
  ('other', 'Something else'),
];

/// Report someone to the Pingo team, optionally blocking them too.
Future<void> reportUser(BuildContext context, String accountId, String name, {String? conversationId}) async {
  final s = AppScope.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final details = TextEditingController();
  var reason = 'spam';
  var alsoBlock = true;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: Text('Report $name'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('The Pingo team will review this. They won’t know who reported them.'),
            const SizedBox(height: 8),
            RadioGroup<String>(
              groupValue: reason,
              onChanged: (v) => set(() => reason = v ?? reason),
              child: Column(children: [for (final (id, label) in _reasons) RadioListTile<String>(value: id, title: Text(label), dense: true, contentPadding: EdgeInsets.zero)]),
            ),
            TextField(controller: details, maxLength: 1000, maxLines: 3, minLines: 1, decoration: const InputDecoration(labelText: 'Details (optional)')),
            CheckboxListTile(
              value: alsoBlock,
              onChanged: (v) => set(() => alsoBlock = v ?? true),
              title: Text('Also block $name'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Report')),
        ],
      ),
    ),
  );
  if (ok != true) return;
  try {
    await s.api.report(accountId, reason: reason, details: details.text, conversationId: conversationId, block: alsoBlock);
    if (alsoBlock) {
      Blocks.ids = {...Blocks.ids, accountId};
      s.conversations.notifyBlocksChanged();
    }
    messenger.showSnackBar(const SnackBar(content: Text('Thanks. Your report was sent.')));
  } on ApiException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
  }
}
