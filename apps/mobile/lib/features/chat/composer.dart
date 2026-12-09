
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../../design_system/glass.dart';
import '../../design_system/tokens.dart';
import 'chat_controller.dart';
import 'polls_events.dart';
import 'emoji_sheet.dart';
import 'voice_recorder.dart';

const maxImageBytes = 50 * 1024 * 1024;
const maxVideoBytes = 512 * 1024 * 1024;
const maxFileBytes = 25 * 1024 * 1024;
const documentExtensions = ['pdf', 'docx', 'xlsx', 'pptx', 'txt', 'csv', 'md'];

class Composer extends StatefulWidget {
  const Composer({super.key, required this.ctrl, required this.input, required this.onSend, required this.replyAuthor});

  final ChatController ctrl;
  final TextEditingController input;
  final VoidCallback onSend;
  final String Function(String accountId) replyAuthor;

  @override
  State<Composer> createState() => _ComposerState();
}

class _ComposerState extends State<Composer> {
  final _recorder = VoiceRecorder();
  final _focus = FocusNode();
  ChatItem? _editingShown;

  ChatController get ctrl => widget.ctrl;

  @override
  void initState() {
    super.initState();
    _recorder.addListener(_onRecorder);
    _recorder.onLimitReached = _stopAndSend;
    ctrl.addListener(_onCtrl);
  }

  void _onRecorder() {
    if (_recorder.error != null) {
      _snack(_recorder.error!);
      _recorder.error = null;
    }
    if (mounted) setState(() {});
  }

  void _onCtrl() {
    // Entering edit mode pre-fills the text; reply/edit focus the field.
    if (ctrl.editing != _editingShown) {
      _editingShown = ctrl.editing;
      if (ctrl.editing != null) {
        widget.input.text = ctrl.editing!.content.text ?? '';
        _focus.requestFocus();
      } else {
        widget.input.clear();
      }
    }
  }

  @override
  void dispose() {
    ctrl.removeListener(_onCtrl);
    _recorder.removeListener(_onRecorder);
    _recorder.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _snack(String text) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(text)));

  Future<void> _pickImage(ImageSource source, {bool original = false}) async {
    try {
      // HD: the picker hands over a full-resolution JPEG (requestFullMetadata off; HEIC is
      // converted by the OS); the server keeps it unless it exceeds 4096 px. Original: no
      // resizing anywhere; only location metadata is removed on the server (OD-22).
      final x = await ImagePicker().pickImage(source: source, imageQuality: original ? 100 : 95, requestFullMetadata: false);
      if (x == null) return;
      final bytes = await x.readAsBytes();
      if (bytes.length > maxImageBytes) return _snack('Photos must be under 50 MB');
      await ctrl.sendAttachment('image', bytes, filename: x.name, caption: widget.input.text, quality: original ? 'original' : 'hd');
      widget.input.clear();
      _reportFailure();
    } catch (_) {
      _snack('Couldn’t open photos');
    }
  }

  Future<void> _pickVideo(ImageSource source) async {
    try {
      final x = await ImagePicker().pickVideo(source: source, maxDuration: const Duration(minutes: 30));
      if (x == null) return;
      final bytes = await x.readAsBytes();
      if (bytes.length > maxVideoBytes) return _snack('Videos must be under 512 MB');
      await ctrl.sendAttachment('video', bytes, filename: x.name, caption: widget.input.text, quality: 'original');
      widget.input.clear();
      _reportFailure();
    } catch (_) {
      _snack('Couldn’t open videos');
    }
  }

  Future<void> _pickDocument() async {
    try {
      final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: documentExtensions);
      if (files.isEmpty) return;
      final f = files.first;
      final Uint8List bytes = await f.xFile.readAsBytes();
      if (bytes.length > maxFileBytes) return _snack('Documents must be under 25 MB');
      await ctrl.sendAttachment('file', bytes, filename: f.name, caption: widget.input.text);
      widget.input.clear();
      _reportFailure();
    } catch (_) {
      _snack('Couldn’t open documents');
    }
  }

  void _reportFailure() {
    if (ctrl.lastError != null) _snack(ctrl.lastError!);
  }

  void _attachMenu() {
    showGlassSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            key: const Key('attach.poll'),
            leading: const Icon(Icons.poll_outlined),
            title: const Text('Poll'),
            onTap: () {
              Navigator.pop(sheet);
              showCreatePoll(context, ctrl);
            },
          ),
          ListTile(
            key: const Key('attach.event'),
            leading: const Icon(Icons.event_outlined),
            title: const Text('Event'),
            onTap: () {
              Navigator.pop(sheet);
              showCreateEvent(context, ctrl);
            },
          ),
          ListTile(
            leading: const Icon(Icons.photo_outlined),
            title: const Text('Photo'),
            subtitle: const Text('HD — sharp, up to 4096 px'),
            onTap: () {
              Navigator.pop(sheet);
              _pickImage(ImageSource.gallery);
            },
          ),
          ListTile(
            key: const Key('attach.original'),
            leading: const Icon(Icons.hd_outlined),
            title: const Text('Photo in original quality'),
            subtitle: const Text('Every pixel as taken · location removed'),
            onTap: () {
              Navigator.pop(sheet);
              _pickImage(ImageSource.gallery, original: true);
            },
          ),
          ListTile(
            leading: const Icon(Icons.videocam_outlined),
            title: const Text('Video'),
            subtitle: const Text('Sent in full quality · plays quickly on slow networks'),
            onTap: () {
              Navigator.pop(sheet);
              _pickVideo(ImageSource.gallery);
            },
          ),
          if (!kIsWeb)
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Camera'),
              onTap: () {
                Navigator.pop(sheet);
                _pickImage(ImageSource.camera);
              },
            ),
          ListTile(
            leading: const Icon(Icons.description_outlined),
            title: const Text('Document'),
            subtitle: const Text('PDF, Word, Excel, PowerPoint, text — up to 25 MB'),
            onTap: () {
              Navigator.pop(sheet);
              _pickDocument();
            },
          ),
        ])),
      ),
    );
  }

  Future<void> _startRecording() async {
    ctrl.stopTyping();
    await _recorder.start();
  }

  Future<void> _stopAndSend() async {
    final rec = await _recorder.stop();
    if (rec == null) return;
    await ctrl.sendAttachment('voice', rec.bytes, durationMs: rec.durationMs);
    _reportFailure();
  }

  /// The word being typed after "@", or null when not mentioning.
  String? _mentionQuery(TextEditingValue v) {
    final end = v.selection.isValid ? v.selection.baseOffset : v.text.length;
    if (end < 0 || end > v.text.length) return null;
    return RegExp(r'(?:^|\s)@(\w*)$').firstMatch(v.text.substring(0, end))?.group(1);
  }

  void _insertMention(String token) {
    final v = widget.input.value;
    final end = v.selection.isValid ? v.selection.baseOffset : v.text.length;
    final start = v.text.substring(0, end).lastIndexOf('@');
    if (start < 0) return;
    final text = '${v.text.substring(0, start)}@$token ${v.text.substring(end)}';
    widget.input.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: start + token.length + 2));
    ctrl.onComposerChanged(text);
  }

  /// Group chats: suggestions while typing "@" (admins also get @everyone).
  Widget _mentionBar() => ValueListenableBuilder<TextEditingValue>(
        valueListenable: widget.input,
        builder: (context, v, _) {
          final q = _mentionQuery(v)?.toLowerCase();
          if (q == null) return const SizedBox.shrink();
          final conv = ctrl.conversation;
          final c = context.colors;
          final options = <(String, String)>[
            if (conv.iAmAdmin && 'everyone'.startsWith(q)) ('everyone', 'Everyone in the group'),
            for (final m in conv.members)
              if (m.state == 'active' && m.accountId != ctrl.me && (m.username.toLowerCase().startsWith(q) || m.displayName.toLowerCase().startsWith(q)))
                (m.username, m.displayName),
          ];
          if (options.isEmpty) return const SizedBox.shrink();
          return SizedBox(
            height: 46,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(Space.m, 6, Space.m, 2),
              children: [
                for (final (token, label) in options)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Semantics(
                      button: true,
                      label: 'Mention $label',
                      excludeSemantics: true,
                      onTap: () => _insertMention(token),
                      child: ActionChip(
                        avatar: Icon(token == 'everyone' ? Icons.campaign_rounded : Icons.alternate_email_rounded, size: 16, color: c.accent),
                        label: Text(token == 'everyone' ? '@everyone' : label, style: TextStyle(color: c.textPrimary, fontWeight: FontWeight.w600)),
                        backgroundColor: c.surface,
                        side: BorderSide(color: c.accent.withValues(alpha: 0.35)),
                        shape: const StadiumBorder(),
                        onPressed: () => _insertMention(token),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      );

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    final disabled = ctrl.removed || !ctrl.conversation.canPost;
    Widget? modeBar;
    if (ctrl.replyingTo != null || ctrl.editing != null) {
      final editing = ctrl.editing != null;
      final target = ctrl.editing ?? ctrl.replyingTo!;
      modeBar = Container(
        padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.xs, 0),
        child: Row(children: [
          Icon(editing ? Icons.edit_outlined : Icons.reply, size: 20, color: c.accent),
          const SizedBox(width: Space.s),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(editing ? 'Edit message' : 'Replying to ${widget.replyAuthor(target.senderId)}',
                  style: tt.labelLarge?.copyWith(color: c.accent, fontWeight: FontWeight.w600)),
              Text(target.content.preview, maxLines: 1, overflow: TextOverflow.ellipsis, style: tt.bodySmall),
            ]),
          ),
          IconButton(
            tooltip: editing ? 'Cancel editing' : 'Cancel reply',
            icon: const Icon(Icons.close),
            onPressed: ctrl.cancelComposerMode,
          ),
        ]),
      );
    }

    final Widget row;
    if (_recorder.recording) {
      row = Row(children: [
        IconButton(tooltip: 'Cancel recording', icon: Icon(Icons.delete_outline, color: c.danger), onPressed: _recorder.cancel),
        const SizedBox(width: Space.s),
        const _RecordingDot(),
        const SizedBox(width: Space.s),
        Expanded(
          child: Semantics(
            liveRegion: true,
            label: 'Recording voice message, ${formatDuration(_recorder.elapsed)}',
            excludeSemantics: true,
            child: Text('Recording  ${formatDuration(_recorder.elapsed)}',
                style: tt.bodyLarge?.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
          ),
        ),
        IconButton.filled(tooltip: 'Send voice message', icon: const Icon(Icons.arrow_upward_rounded), onPressed: _stopAndSend),
      ]);
    } else {
      row = Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        if (ctrl.editing == null)
          IconButton(
            tooltip: 'Attach',
            icon: const Icon(Icons.add_circle_outline),
            onPressed: disabled ? null : _attachMenu,
          ),
        if (ctrl.editing == null)
          IconButton(
            key: const Key('chat.viewOnce'),
            tooltip: ctrl.viewOnceNext ? 'View once: on' : 'View once: off',
            isSelected: ctrl.viewOnceNext,
            onPressed: disabled ? null : ctrl.toggleViewOnce,
            icon: Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: ctrl.viewOnceNext ? c.accent : null,
                border: Border.all(color: ctrl.viewOnceNext ? c.accent : c.textSecondary, width: 2),
              ),
              child: Center(
                child: Text('1', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: ctrl.viewOnceNext ? c.onAccent : c.textSecondary)),
              ),
            ),
          ),
        if (ctrl.editing == null)
          IconButton(
            key: const Key('chat.stickers'),
            tooltip: 'Emoji, GIFs and stickers',
            icon: const Icon(Icons.emoji_emotions_outlined),
            onPressed: disabled ? null : () => showEmojiSheet(context, ctrl, widget.input),
          ),
        Expanded(
          child: TextField(
            key: const Key('chat.input'),
            controller: widget.input,
            focusNode: _focus,
            enabled: !disabled,
            minLines: 1,
            maxLines: 6,
            maxLength: 8000,
            buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
            textInputAction: TextInputAction.send,
            onChanged: ctrl.onComposerChanged,
            onSubmitted: (_) => widget.onSend(),
            decoration: InputDecoration(
              hintText: disabled ? (ctrl.conversation.canPost ? 'You can’t send messages here' : 'Only admins can post announcements') : (ctrl.editing != null ? 'Edit message' : (ctrl.viewOnceNext ? 'View-once message' : (ctrl.conversation.isBoard ? 'Share what’s happening…' : 'Message'))),
              filled: false,
              contentPadding: const EdgeInsets.symmetric(horizontal: Space.s, vertical: 12),
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              disabledBorder: InputBorder.none,
            ),
          ),
        ),
        const SizedBox(width: Space.xs),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: widget.input,
          builder: (_, v, _) => AnimatedSwitcher(
            duration: Motion.fast,
            child: v.text.trim().isEmpty && ctrl.editing == null
                ? IconButton.filledTonal(
                    key: const ValueKey('mic'),
                    style: IconButton.styleFrom(backgroundColor: c.accent.withValues(alpha: 0.12), foregroundColor: c.accent),
                    tooltip: 'Record voice message',
                    onPressed: disabled ? null : _startRecording,
                    icon: const Icon(Icons.mic_none_rounded),
                  )
                : IconButton.filled(
                    key: const ValueKey('send'),
                    style: IconButton.styleFrom(backgroundColor: c.accent, foregroundColor: c.onAccent),
                    tooltip: ctrl.editing != null ? 'Save edit' : 'Send',
                    onPressed: disabled || v.text.trim().isEmpty ? null : widget.onSend,
                    icon: Icon(ctrl.editing != null ? Icons.check_rounded : Icons.arrow_upward_rounded),
                  ),
          ),
        ),
      ]);
    }

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.m, Space.xs, Space.m, Space.m),
        child: DecoratedBox(
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(30), boxShadow: Brand.shadow(context)),
          child: FloatingGlass(
            borderRadius: BorderRadius.circular(30),
            fill: c.glassFill,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ?modeBar,
              if (ctrl.conversation.isGroup) _mentionBar(),
              Padding(padding: const EdgeInsets.fromLTRB(Space.xs, Space.xs, Space.xs, Space.xs), child: row),
            ]),
          ),
        ),
      ),
    );
  }
}

class _RecordingDot extends StatefulWidget {
  const _RecordingDot();

  @override
  State<_RecordingDot> createState() => _RecordingDotState();
}

class _RecordingDotState extends State<_RecordingDot> with SingleTickerProviderStateMixin {
  late final _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat(reverse: true);

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: Tween(begin: 0.35, end: 1.0).animate(_anim),
        child: Container(width: 12, height: 12, decoration: BoxDecoration(color: context.colors.danger, shape: BoxShape.circle)),
      );
}
