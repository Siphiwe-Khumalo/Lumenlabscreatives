import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';
import 'package:video_player/video_player.dart';

import '../../app.dart';
import '../../core/api_client.dart';
import '../../core/models.dart';
import '../../design_system/glass.dart';
import '../../design_system/tokens.dart';
import '../../design_system/widgets.dart';
import '../chat/media_widgets.dart';
import '../../core/platform/video_source.dart';
import '../official/official.dart' show VerifiedTick;
import 'status_privacy.dart';
import '../../design_system/layout.dart';

/// Avatar with a status ring: a colourful sweep ring when there are unseen updates, a thin
/// muted ring when all are seen, and an optional "+" badge for adding your own.
class StoryAvatar extends StatelessWidget {
  const StoryAvatar({super.key, required this.name, required this.seed, this.size = 64, this.unseen = false, this.hasStatus = true, this.showAdd = false, this.image});

  final String? image;

  final String name, seed;
  final double size;
  final bool unseen, hasStatus, showAdd;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final inner = Avatar(name: name, seed: seed, size: size - 10, image: image);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned.fill(
          child: Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: hasStatus
                  ? Border.all(color: unseen ? c.accent : c.textSecondary.withValues(alpha: 0.35), width: unseen ? 2.5 : 1.5)
                  : null,
            ),
          ),
        ),
        Center(
          child: Container(
            padding: const EdgeInsets.all(2.5),
            decoration: BoxDecoration(shape: BoxShape.circle, color: hasStatus ? Theme.of(context).colorScheme.surface : Colors.transparent),
            child: inner,
          ),
        ),
        if (showAdd)
          Positioned(
            right: -1,
            bottom: -1,
            child: Container(
              width: size * 0.34,
              height: size * 0.34,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: c.accent,
                border: Border.all(color: Theme.of(context).colorScheme.surface, width: 2.5),
              ),
              child: Icon(Icons.add_rounded, size: size * 0.24, color: c.onAccent),
            ),
          ),
      ]),
    );
  }
}

/// Horizontal story strip for the home header: "Your story" first, then contacts.
class StoriesStrip extends StatelessWidget {
  const StoriesStrip({super.key, this.onDark = true});

  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final labelColor = onDark ? Colors.white : context.colors.textPrimary;
    return ListenableBuilder(
      listenable: s.status,
      builder: (context, _) {
        final ctrl = s.status;
        final mine = ctrl.mine;
        final me = s.auth.profile;
        final others = ctrl.others.where((g) => !g.muted).toList();
        return SizedBox(
          height: 98,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: Space.l),
            physics: const BouncingScrollPhysics(),
            children: [
              _StoryTile(
                key: const Key('status.mine'),
                label: mine == null ? 'Add story' : 'Your story',
                labelColor: labelColor,
                semantics: mine == null ? 'Add a status update' : 'Your status, ${mine.statuses.length} updates',
                avatar: StoryAvatar(name: me?.displayName ?? '?', seed: s.auth.accountId ?? '', image: me?.avatar, hasStatus: mine != null, unseen: false, showAdd: true),
                onTap: () => mine == null ? openStatusComposer(context) : openStatusViewer(context, [mine], 0),
                onLongPress: () => openStatusComposer(context),
              ),
              for (var i = 0; i < others.length; i++)
                _StoryTile(
                  label: others[i].author.displayName.split(' ').first,
                  labelColor: labelColor,
                  semantics: '${others[i].author.displayName}, ${others[i].allViewed ? 'viewed' : 'new'} status',
                  avatar: StoryAvatar(name: others[i].author.displayName, seed: others[i].author.id, image: others[i].author.avatar, unseen: !others[i].allViewed),
                  onTap: () => openStatusViewer(context, others, i),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _StoryTile extends StatefulWidget {
  const _StoryTile({super.key, required this.label, required this.avatar, required this.onTap, required this.labelColor, required this.semantics, this.onLongPress});

  final String label, semantics;
  final Widget avatar;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final Color labelColor;

  @override
  State<_StoryTile> createState() => _StoryTileState();
}

class _StoryTileState extends State<_StoryTile> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: widget.semantics,
      excludeSemantics: true,
      child: GestureDetector(
        onTapDown: (_) => setState(() => _down = true),
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) => setState(() => _down = false),
        onTap: () {
          HapticFeedback.selectionClick();
          widget.onTap();
        },
        onLongPress: widget.onLongPress,
        child: AnimatedScale(
          scale: _down ? 0.92 : 1,
          duration: Motion.fast,
          curve: Motion.curve,
          child: Padding(
            padding: const EdgeInsets.only(right: Space.l),
            child: Column(children: [
              widget.avatar,
              const SizedBox(height: 6),
              SizedBox(
                width: 68,
                child: Text(widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: widget.labelColor, fontSize: 12, fontWeight: FontWeight.w500)),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

// --------------------------------------------------------------------------------------------
// Viewer

Future<void> openStatusViewer(BuildContext context, List<StatusGroup> groups, int start) =>
    Navigator.of(context).push(PageRouteBuilder<void>(
      opaque: true,
      transitionDuration: Motion.slow,
      pageBuilder: (_, _, _) => StatusViewerScreen(groups: groups, start: start),
      transitionsBuilder: (_, a, _, child) => FadeTransition(
        opacity: a,
        child: ScaleTransition(scale: Tween(begin: 0.94, end: 1.0).animate(CurvedAnimation(parent: a, curve: Motion.curve)), child: child),
      ),
    ));

class StatusViewerScreen extends StatefulWidget {
  const StatusViewerScreen({super.key, required this.groups, required this.start});

  final List<StatusGroup> groups;
  final int start;

  @override
  State<StatusViewerScreen> createState() => _StatusViewerState();
}

class _StatusViewerState extends State<StatusViewerScreen> with SingleTickerProviderStateMixin {
  late int _g = widget.start;
  int _i = 0;
  late final _progress = AnimationController(vsync: this, duration: const Duration(seconds: 6))
    ..addStatusListener((st) {
      // Video stories drive the bar themselves and advance when the clip ends.
      if (st == AnimationStatus.completed && !_videoDriven) _next();
    });

  // Inline playback for video stories (autoplay, with sound; bar follows the clip).
  VideoPlayerController? _vc;
  String? _vcFor;
  bool _vErr = false;
  bool _ending = false;
  bool get _videoDriven => item.kind == 'video' && item.attachment != null && !_vErr;
  final _reply = TextEditingController();
  final _focus = FocusNode();
  bool _paused = false;

  StatusGroup get group => widget.groups[_g];
  StatusItem get item => group.statuses[_i];
  bool get mine => group.author.id == AppScope.of(context).auth.accountId;

  @override
  void initState() {
    super.initState();
    final first = widget.groups[_g].statuses.indexWhere((s) => !s.viewed);
    _i = first < 0 ? 0 : first;
    _focus.addListener(() => _setPaused(_focus.hasFocus));
    WidgetsBinding.instance.addPostFrameCallback((_) => _show());
  }

  void _show() {
    if (!mounted) return;
    AppScope.of(context).status.markViewedLocally(item);
    _disposeVideo();
    _vErr = false;
    if (_videoDriven) {
      _progress.stop();
      _progress.value = 0;
      _loadVideo(item);
    } else {
      _progress.forward(from: 0);
    }
  }

  Future<void> _loadVideo(StatusItem st) async {
    final id = st.id;
    _vcFor = id;
    final att = st.attachment!;
    try {
      // The 480p rendition starts fast on any network.
      final c = await openVideo(AppScope.of(context).api, att.id, variant: att.hasLow ? 'low' : null);
      await c.initialize();
      if (!mounted || _vcFor != id) return await c.dispose();
      c.addListener(_onVideoTick);
      setState(() => _vc = c);
      if (!_paused) await c.play();
    } catch (_) {
      if (!mounted || _vcFor != id) return;
      // Can't play here: show the message and fall back to the normal timer.
      setState(() => _vErr = true);
      if (!_paused) _progress.forward(from: 0);
    }
  }

  void _onVideoTick() {
    final c = _vc;
    if (c == null || !mounted) return;
    final v = c.value;
    final d = v.duration.inMilliseconds;
    if (d > 0) _progress.value = (v.position.inMilliseconds / d).clamp(0.0, 0.999);
    if (d > 0 && v.position >= v.duration && !v.isPlaying && !_ending) {
      _ending = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _ending = false;
        if (mounted && identical(_vc, c)) _next();
      });
    }
    setState(() {});
  }

  void _disposeVideo() {
    final c = _vc;
    _vc = null;
    _vcFor = null;
    if (c == null) return;
    c.removeListener(_onVideoTick);
    c.pause();
    // Let the outgoing story finish its cross-fade before releasing the player.
    Future<void>.delayed(const Duration(milliseconds: 800), c.dispose);
  }

  void _setPaused(bool p) {
    _paused = p;
    if (_videoDriven) {
      final c = _vc;
      if (c != null) p ? c.pause() : c.play();
    } else {
      p ? _progress.stop() : _progress.forward();
    }
    setState(() {});
  }

  void _next() {
    if (_i < group.statuses.length - 1) {
      setState(() => _i++);
    } else if (_g < widget.groups.length - 1) {
      setState(() => (_g++, _i = 0));
    } else {
      Navigator.of(context).maybePop();
      return;
    }
    _show();
  }

  void _prev() {
    if (_i > 0) {
      setState(() => _i--);
    } else if (_g > 0) {
      setState(() => (_g--, _i = widget.groups[_g].statuses.length - 1));
    }
    _show();
  }

  @override
  void dispose() {
    _disposeVideo();
    _progress.dispose();
    _reply.dispose();
    _focus.dispose();
    super.dispose();
  }

  // Reactions and comments live on the status (not in chats).
  Future<Map<String, dynamic>>? _social;
  String? _socialFor;

  Future<Map<String, dynamic>> _socialOf(String id) {
    if (_socialFor != id || _social == null) {
      _socialFor = id;
      _social = AppScope.of(context).api.statusSocial(id);
    }
    return _social!;
  }

  void _refreshSocial() => setState(() => _social = null);

  Future<void> _react(String e) async {
    final s = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await s.api.viewStatus(item.id, reaction: e);
      _refreshSocial();
    } on ApiException catch (err) {
      messenger.showSnackBar(SnackBar(content: Text(err.message)));
    }
  }

  Future<void> _comment(String text) async {
    final s = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await s.api.commentStatus(item.id, text);
      _refreshSocial();
      messenger.showSnackBar(const SnackBar(content: Text('Comment posted'), duration: Duration(seconds: 1)));
    } on ApiException catch (err) {
      messenger.showSnackBar(SnackBar(content: Text(err.message)));
    }
  }

  Future<void> _openComments() async {
    _setPaused(true);
    final s = AppScope.of(context);
    final id = item.id;
    await showGlassSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
        return FutureBuilder<Map<String, dynamic>>(
          future: s.api.statusSocial(id),
          builder: (ctx, snap) {
            final comments = (snap.data?['comments'] as List? ?? const []).cast<Map>();
            return SizedBox(
              height: MediaQuery.sizeOf(ctx).height * 0.55,
              child: Column(children: [
                Padding(
                  padding: const EdgeInsets.all(Space.m),
                  child: Text('Comments', style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                ),
                Expanded(
                  child: snap.connectionState != ConnectionState.done
                      ? const Center(child: CircularProgressIndicator())
                      : comments.isEmpty
                          ? const Center(child: Text('No comments yet'))
                          : ListView(children: [
                              for (final c in comments)
                                ListTile(
                                  leading: Avatar(name: c['name'] as String? ?? '?', seed: c['author_id'] as String, size: 36, image: c['avatar'] as String?),
                                  title: Text(c['name'] as String? ?? '', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                                  subtitle: Text(c['body'] as String? ?? ''),
                                  trailing: c['can_delete'] == true
                                      ? IconButton(
                                          tooltip: 'Delete comment',
                                          icon: const Icon(Icons.delete_outline_rounded),
                                          onPressed: () async {
                                            await s.api.deleteStatusComment(id, c['id'] as String).catchError((_) {});
                                            set(() {});
                                            _refreshSocial();
                                          },
                                        )
                                      : null,
                                ),
                            ]),
                ),
              ]),
            );
          },
        );
      }),
    );
    if (mounted) _setPaused(false);
  }

  /// Emoji counts + comments button, shown on the status for everyone who can see it.
  Widget _socialBar() => FutureBuilder<Map<String, dynamic>>(
        future: _socialOf(item.id),
        builder: (context, snap) {
          final reactions = (snap.data?['reactions'] as Map? ?? const {}).cast<String, dynamic>();
          final n = (snap.data?['comments'] as List? ?? const []).length;
          return Padding(
            padding: const EdgeInsets.only(bottom: Space.s),
            child: Wrap(alignment: WrapAlignment.center, spacing: 6, runSpacing: 6, children: [
              for (final e in reactions.entries)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(20)),
                  child: Text('${e.key} ${e.value}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                ),
              if (!group.isOfficial)
                Semantics(
                button: true,
                label: n == 0 ? 'Comments' : '$n comments',
                excludeSemantics: true,
                onTap: _openComments,
                child: InkWell(
                  key: const Key('status.comments'),
                  borderRadius: BorderRadius.circular(20),
                  onTap: _openComments,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(20)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.mode_comment_outlined, color: Colors.white, size: 16),
                      const SizedBox(width: 6),
                      Text(n == 0 ? 'Comment' : '$n', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                    ]),
                  ),
                ),
              ),
            ]),
          );
        },
      );

  Future<void> _sendToAuthor({String? text, String? reaction}) async {
    final s = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final ref = {'id': item.id, 'kind': item.kind, 'preview': item.body ?? (item.kind == 'image' ? 'Photo' : 'Video'), 'reaction': ?reaction};
    try {
      if (reaction != null) await s.api.viewStatus(item.id, reaction: reaction);
      final conv = await s.api.openDirect(group.author.username);
      await s.api.send(conv.id,
          clientMsgId: const Uuid().v7(), content: MessageContent.text(text ?? 'Reacted $reaction to your status', statusRef: ref));
      s.conversations.load();
      messenger.showSnackBar(SnackBar(content: Text(reaction != null ? 'Reaction sent' : 'Reply sent'), duration: const Duration(seconds: 1)));
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _viewers() async {
    _setPaused(true);
    final s = AppScope.of(context);
    List<StatusViewer> vs = [];
    try {
      vs = await s.api.statusViewers(item.id);
    } on ApiException catch (_) {}
    if (!mounted) return;
    await showGlassSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s),
            child: Text('Viewed by ${vs.length}', style: Theme.of(context).textTheme.titleMedium),
          ),
          if (vs.isEmpty) const Padding(padding: EdgeInsets.all(Space.xl), child: Text('No views yet', textAlign: TextAlign.center)),
          for (final v in vs)
            ListTile(
              leading: Avatar(name: v.user.displayName, seed: v.user.id, size: 40, image: v.user.avatar),
              title: Text(v.user.displayName),
              subtitle: Text(formatShortTime(v.viewedAt)),
              trailing: v.reaction == null ? null : Text(v.reaction!, style: const TextStyle(fontSize: 22)),
            ),
        ]),
      ),
    );
    if (mounted) _setPaused(false);
  }

  Future<void> _delete() async {
    _setPaused(true);
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Delete this status?'),
        content: const Text('It will be removed for everyone who can see it.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Delete')),
        ],
      ),
    );
    if (!mounted) return;
    if (ok == true) {
      await AppScope.of(context).status.delete(item);
      if (mounted) Navigator.of(context).maybePop();
    } else {
      _setPaused(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = item;
    final bg = Color(statusBackgrounds[(st.background ?? 0) % statusBackgrounds.length]);
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        onLongPressStart: (_) => _setPaused(true),
        onLongPressEnd: (_) => _setPaused(false),
        onVerticalDragEnd: (d) {
          if ((d.primaryVelocity ?? 0) > 300) Navigator.of(context).maybePop();
        },
        child: Stack(fit: StackFit.expand, children: [
          AnimatedSwitcher(
            duration: Motion.base,
            child: KeyedSubtree(
              key: ValueKey(st.id),
              child: st.kind == 'text'
                  ? Container(
                      color: bg,
                      alignment: Alignment.center,
                      padding: const EdgeInsets.all(40),
                      child: Text(st.body ?? '',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w700, height: 1.25)),
                    )
                  : st.kind == 'video'
                      ? Stack(fit: StackFit.expand, children: [
                          if (_vc != null && _vc!.value.isInitialized)
                            Center(child: AspectRatio(aspectRatio: _vc!.value.aspectRatio, child: VideoPlayer(_vc!)))
                          else ...[
                            if (st.attachment?.hasPreview ?? false) AttachmentImage(attachment: st.attachment, fit: BoxFit.contain),
                            Center(
                              child: _vErr
                                  ? const Padding(
                                      padding: EdgeInsets.all(Space.xxl),
                                      child: Text('This video can’t be played on this phone.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 16)),
                                    )
                                  : const CircularProgressIndicator(color: Colors.white),
                            ),
                          ],
                          if (_vc?.value.isBuffering ?? false) const Center(child: CircularProgressIndicator(color: Colors.white)),
                        ])
                      : Center(child: AttachmentImage(attachment: st.attachment, preview: false, fit: BoxFit.contain)),
            ),
          ),
          // Tap zones: left third = back, rest = next.
          Row(children: [
            Expanded(child: GestureDetector(behavior: HitTestBehavior.translucent, onTap: _prev)),
            Expanded(flex: 2, child: GestureDetector(behavior: HitTestBehavior.translucent, onTap: _next)),
          ]),
          // Top scrim + progress + author.
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: Container(
              decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x99000000), Color(0x00000000)])),
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.xs, Space.xl),
                  child: Column(children: [
                    Row(children: [
                      for (var k = 0; k < group.statuses.length; k++)
                        Expanded(
                          child: Container(
                            height: 3,
                            margin: const EdgeInsets.symmetric(horizontal: 2),
                            decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2)),
                            child: k < _i
                                ? const ColoredBox(color: Colors.white)
                                : k == _i
                                    ? AnimatedBuilder(
                                        animation: _progress,
                                        builder: (_, _) => FractionallySizedBox(
                                          alignment: Alignment.centerLeft,
                                          widthFactor: _progress.value,
                                          child: DecoratedBox(decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(2))),
                                        ),
                                      )
                                    : null,
                          ),
                        ),
                    ]),
                    const SizedBox(height: Space.m),
                    Row(children: [
                      Avatar(name: group.author.displayName, seed: group.author.id, size: 36, image: group.author.avatar),
                      const SizedBox(width: Space.s),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [
                            Flexible(
                              child: Text(mine ? 'My status' : group.author.displayName,
                                  overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 15)),
                            ),
                            if (group.isOfficial) ...[const SizedBox(width: 5), const VerifiedTick(size: 15)],
                          ]),
                          Row(children: [
                            Text(st.scheduled ? '⏰ Drops ${formatShortTime(st.createdAt)}' : formatShortTime(st.createdAt), style: const TextStyle(color: Colors.white70, fontSize: 12)),
                            if (st.closeFriends) ...[const SizedBox(width: 8), const DayOnesBadge()],
                          ]),
                        ]),
                      ),
                      if (_paused) const Icon(Icons.pause_rounded, color: Colors.white70),
                      if (mine) IconButton(tooltip: 'Delete status', onPressed: _delete, icon: const Icon(Icons.delete_outline, color: Colors.white)),
                      IconButton(tooltip: 'Close', onPressed: () => Navigator.of(context).maybePop(), icon: const Icon(Icons.close_rounded, color: Colors.white)),
                    ]),
                  ]),
                ),
              ),
            ),
          ),
          // Caption + reply / viewers.
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Color(0xB3000000), Color(0x00000000)])),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(Space.l, Space.xxl, Space.l, Space.m),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    if (st.kind != 'text' && (st.body ?? '').isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: Space.m),
                        child: Text(st.body!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 16)),
                      ),
                    _socialBar(),
                    if (mine)
                      TextButton.icon(
                        key: const Key('status.viewers'),
                        onPressed: _viewers,
                        icon: const Icon(Icons.visibility_outlined, color: Colors.white),
                        label: Text('${st.viewCount ?? 0} view${st.viewCount == 1 ? '' : 's'}', style: const TextStyle(color: Colors.white)),
                      )
                    else ...[
                      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        for (final e in ['❤️', '😂', '😮', '🔥', '👏'])
                          Semantics(
                            button: true,
                            label: 'React $e',
                            excludeSemantics: true,
                            onTap: () => _react(e),
                            child: InkResponse(
                              onTap: () => _react(e),
                              child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Text(e, style: const TextStyle(fontSize: 26))),
                            ),
                          ),
                      ]),
                      if (!group.isOfficial) ...[
                      const SizedBox(height: Space.s),
                      TextField(
                        key: const Key('status.reply'),
                        controller: _reply,
                        focusNode: _focus,
                        style: const TextStyle(color: Colors.white),
                        textInputAction: TextInputAction.send,
                        onSubmitted: (t) {
                          if (t.trim().isEmpty) return;
                          _reply.clear();
                          _focus.unfocus();
                          _comment(t.trim());
                        },
                        decoration: InputDecoration(
                          hintText: 'Add a comment…',
                          suffixIcon: IconButton(
                            tooltip: 'Reply privately in chat',
                            icon: const Icon(Icons.chat_bubble_outline_rounded, color: Colors.white70),
                            onPressed: () {
                              final t = _reply.text.trim();
                              if (t.isEmpty) return;
                              _reply.clear();
                              _focus.unfocus();
                              _sendToAuthor(text: t);
                            },
                          ),
                          hintStyle: const TextStyle(color: Colors.white70),
                          filled: true,
                          fillColor: Colors.white.withValues(alpha: 0.14),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide.none),
                          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: const BorderSide(color: Colors.white30)),
                          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: const BorderSide(color: Colors.white)),
                        ),
                      ),
                      ],
                    ],
                    const SizedBox(height: Space.xs),
                    const Text('Development build · statuses are not end-to-end encrypted yet',
                        style: TextStyle(color: Colors.white60, fontSize: 11)),
                  ]),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

// --------------------------------------------------------------------------------------------
// Composer

Future<void> openStatusComposer(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => const StatusComposer()));

class StatusComposer extends StatefulWidget {
  const StatusComposer({super.key});

  @override
  State<StatusComposer> createState() => _StatusComposerState();
}

class _StatusComposerState extends State<StatusComposer> {
  final _text = TextEditingController();
  int _bg = 0;
  Uint8List? _photo;
  bool _video = false;
  bool _original = false;
  String _audience = 'contacts';
  DateTime? _dropAt; // "Drop later"

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    AppScope.of(context).api.statusPrivacy().then((p) {
      if (mounted) setState(() => _audience = p.defaultAudience);
    }).catchError((_) {});
  }

  Future<void> _pickAudience() async {
    await openPage<void>(context, (_) => const StatusPrivacyScreen());
    if (!mounted) return;
    final p = await AppScope.of(context).api.statusPrivacy().catchError((_) => StatusPrivacy(defaultAudience: _audience, only: [], except: [], close: []));
    if (mounted) setState(() => _audience = p.defaultAudience);
  }

  /// "Drop later": schedule this status (midnight, in an hour, tomorrow morning, or any time).
  Future<void> _pickDrop() async {
    final now = DateTime.now();
    final midnight = DateTime(now.year, now.month, now.day + 1);
    final morning = DateTime(now.year, now.month, now.day + 1, 8);
    final choice = await showGlassSheet<Object>(
      context: context,
      builder: (ctx) => SafeArea(
        top: false,
        child: Material(
          type: MaterialType.transparency,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.l, Space.xs, Space.l, 2),
              child: Text('⏰ Drop later', style: Theme.of(ctx).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s),
              child: Text('Nobody sees it until it drops. Its 24 hours start then.', style: Theme.of(ctx).textTheme.bodySmall),
            ),
            ListTile(key: const Key('drop.midnight'), leading: const Text('🎂', style: TextStyle(fontSize: 22)), title: const Text('Tonight at 00:00'), subtitle: const Text('Perfect for birthdays'), onTap: () => Navigator.pop(ctx, midnight)),
            ListTile(leading: const Text('⏱️', style: TextStyle(fontSize: 22)), title: const Text('In 1 hour'), onTap: () => Navigator.pop(ctx, now.add(const Duration(hours: 1)))),
            ListTile(leading: const Text('☀️', style: TextStyle(fontSize: 22)), title: const Text('Tomorrow at 08:00'), onTap: () => Navigator.pop(ctx, morning)),
            ListTile(leading: const Icon(Icons.edit_calendar_rounded), title: const Text('Pick a day and time…'), onTap: () => Navigator.pop(ctx, 'pick')),
            const SizedBox(height: Space.s),
          ]),
        ),
      ),
    );
    if (!mounted || choice == null) return;
    DateTime? at = choice is DateTime ? choice : null;
    if (choice == 'pick') {
      final day = await showDatePicker(context: context, firstDate: now, lastDate: now.add(const Duration(days: 7)), initialDate: now);
      if (day == null || !mounted) return;
      final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(now.add(const Duration(hours: 1))));
      if (time == null) return;
      at = DateTime(day.year, day.month, day.day, time.hour, time.minute);
    }
    if (at == null) return;
    if (at.isBefore(DateTime.now().add(const Duration(minutes: 1)))) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Pick a time at least a minute from now')));
      return;
    }
    setState(() => _dropAt = at);
  }

  String _dropLabel(DateTime t) {
    final now = DateTime.now();
    final hm = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    final days = DateTime(t.year, t.month, t.day).difference(DateTime(now.year, now.month, now.day)).inDays;
    return days == 0 ? 'Today $hm' : (days == 1 ? (t.hour == 0 && t.minute == 0 ? 'Tonight 00:00' : 'Tomorrow $hm') : '${t.day}/${t.month} $hm');
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, requestFullMetadata: false);
    if (x == null) return;
    final b = await x.readAsBytes();
    setState(() => (_photo = b, _video = false));
  }

  Future<void> _pickVideo() async {
    final x = await ImagePicker().pickVideo(source: ImageSource.gallery, maxDuration: const Duration(seconds: 60));
    if (x == null) return;
    final b = await x.readAsBytes();
    setState(() => (_photo = b, _video = true));
  }

  Future<void> _post() async {
    final s = AppScope.of(context);
    if (_photo == null && _text.text.trim().isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    final err = await s.status.post(text: _text.text, background: _bg, mediaBytes: _photo, mediaKind: _video ? 'video' : 'image', quality: _original ? 'original' : 'hd', publishAt: _dropAt);
    if (!mounted) return;
    if (err != null) {
      messenger.showSnackBar(SnackBar(content: Text(err)));
    } else {
      if (_dropAt != null) messenger.showSnackBar(SnackBar(content: Text('⏰ Scheduled. It drops ${_dropLabel(_dropAt!)}.')));
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final bg = Color(statusBackgrounds[_bg]);
    return ListenableBuilder(
      listenable: s.status,
      builder: (context, _) => Scaffold(
        backgroundColor: Colors.black,
        body: Stack(fit: StackFit.expand, children: [
          AnimatedContainer(duration: Motion.slow, color: bg),
          if (_photo != null && !_video) Positioned.fill(child: Image.memory(_photo!, fit: BoxFit.contain)),
          if (_photo != null && _video)
            Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.videocam_rounded, color: Colors.white, size: 64),
                const SizedBox(height: Space.s),
                Text('Video ready · ${formatBytes(_photo!.length)}', style: const TextStyle(color: Colors.white, fontSize: 16)),
                if (s.status.posting)
                  Padding(
                    padding: const EdgeInsets.only(top: Space.l),
                    child: SizedBox(width: 200, child: LinearProgressIndicator(value: s.status.progress > 0 ? s.status.progress : null, color: Colors.white)),
                  ),
              ]),
            ),
          SafeArea(
            child: Column(children: [
              Row(children: [
                IconButton(tooltip: 'Close', onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded, color: Colors.white)),
                const Spacer(),
                if (_photo == null)
                  IconButton(
                    tooltip: 'Change colour',
                    onPressed: () => setState(() => _bg = (_bg + 1) % statusBackgrounds.length),
                    icon: const Icon(Icons.palette_outlined, color: Colors.white),
                  ),
                IconButton(
                  key: const Key('status.photo'),
                  tooltip: _photo == null ? 'Add photo' : 'Remove photo',
                  onPressed: _photo == null ? _pick : () => setState(() => _photo = null),
                  icon: Icon(_photo == null ? Icons.add_photo_alternate_outlined : Icons.hide_image_outlined, color: Colors.white),
                ),
                if (_photo == null)
                  IconButton(
                    tooltip: 'Add video',
                    onPressed: _pickVideo,
                    icon: const Icon(Icons.videocam_outlined, color: Colors.white),
                  ),
                if (_photo != null && !_video)
                  TextButton.icon(
                    onPressed: () => setState(() => _original = !_original),
                    icon: Icon(_original ? Icons.hd_rounded : Icons.hd_outlined, color: Colors.white),
                    label: Text(_original ? 'Original' : 'HD', style: const TextStyle(color: Colors.white)),
                  ),
              ]),
              Expanded(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(Space.xxl),
                    child: _photo != null
                        ? const SizedBox.shrink()
                        : TextField(
                            key: const Key('status.text'),
                            controller: _text,
                            autofocus: true,
                            maxLines: null,
                            maxLength: 700,
                            textAlign: TextAlign.center,
                            buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
                            style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w700, height: 1.25),
                            cursorColor: Colors.white,
                            decoration: const InputDecoration(
                              hintText: 'Type a status',
                              hintStyle: TextStyle(color: Colors.white60),
                              filled: false,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                            ),
                            onChanged: (_) => setState(() {}),
                          ),
                  ),
                ),
              ),
              // Who sees it + Drop later.
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, 0),
                child: Row(children: [
                  _ComposerChip(
                    key: const Key('status.audience'),
                    icon: _audience == 'close' ? const DayOnesMark(size: 18) : const Icon(Icons.people_alt_rounded, color: Colors.white, size: 18),
                    label: audienceLabel(_audience),
                    onTap: _pickAudience,
                  ),
                  const SizedBox(width: Space.s),
                  _ComposerChip(
                    key: const Key('status.drop'),
                    icon: const Text('⏰', style: TextStyle(fontSize: 15)),
                    label: _dropAt == null ? 'Drop later' : 'Drops ${_dropLabel(_dropAt!)}',
                    onTap: _pickDrop,
                    onClear: _dropAt == null ? null : () => setState(() => _dropAt = null),
                  ),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.all(Space.l),
                child: Row(children: [
                  if (_photo != null)
                    Expanded(
                      child: TextField(
                        controller: _text,
                        style: const TextStyle(color: Colors.white),
                        decoration: InputDecoration(
                          hintText: 'Add a caption…',
                          hintStyle: const TextStyle(color: Colors.white70),
                          fillColor: Colors.black38,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide.none),
                          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide.none),
                          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: const BorderSide(color: Colors.white)),
                        ),
                      ),
                    )
                  else
                    Expanded(
                      child: Text(_dropAt == null ? 'Live for 24 hours' : 'Live for 24 hours from when it drops', style: const TextStyle(color: Colors.white70, fontSize: 13)),
                    ),
                  const SizedBox(width: Space.m),
                  SizedBox(
                    width: 56,
                    height: 56,
                    child: FloatingActionButton(
                      key: const Key('status.post'),
                      tooltip: 'Post status',
                      onPressed: s.status.posting || (_photo == null && _text.text.trim().isEmpty) ? null : _post,
                      backgroundColor: Colors.white,
                      foregroundColor: bg,
                      shape: const CircleBorder(),
                      child: s.status.posting
                          ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                          : Transform.rotate(angle: -math.pi / 2 * 0, child: const Icon(Icons.send_rounded)),
                    ),
                  ),
                ]),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

// --------------------------------------------------------------------------------------------
// Status tab

class StatusTab extends StatelessWidget {
  const StatusTab({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: s.status,
      builder: (context, _) {
        final ctrl = s.status;
        final mine = ctrl.mine;
        final fresh = ctrl.others.where((g) => !g.muted && !g.allViewed).toList();
        final seen = ctrl.others.where((g) => !g.muted && g.allViewed).toList();
        final muted = ctrl.others.where((g) => g.muted).toList();
        Widget row(StatusGroup g, List<StatusGroup> list, {bool isMine = false}) => ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: 2),
              leading: StoryAvatar(name: g.author.displayName, seed: g.author.id, image: g.author.avatar, size: 54, unseen: !isMine && !g.allViewed),
              title: Text(isMine ? 'My status' : g.author.displayName, style: tt.titleMedium),
              subtitle: Text('${g.statuses.length} update${g.statuses.length == 1 ? '' : 's'} · ${formatShortTime(g.statuses.last.createdAt)}',
                  style: tt.bodySmall),
              onTap: () => openStatusViewer(context, list, list.indexOf(g)),
              onLongPress: isMine
                  ? null
                  : () async {
                      final ok = await showGlassSheet<bool>(
                        context: context,
                        showDragHandle: true,
                        builder: (sh) => SafeArea(
                          child: ListTile(
                            leading: Icon(g.muted ? Icons.notifications_active_outlined : Icons.notifications_off_outlined),
                            title: Text(g.muted ? 'Unmute ${g.author.displayName}' : 'Mute ${g.author.displayName}’s updates'),
                            onTap: () => Navigator.pop(sh, true),
                          ),
                        ),
                      );
                      if (ok == true) await ctrl.setMuted(g.author.id, !g.muted);
                    },
            );
        Widget header(String t) => Padding(
              padding: const EdgeInsets.fromLTRB(Space.l, Space.xl, Space.l, Space.s),
              child: Text(t.toUpperCase(), style: tt.labelLarge?.copyWith(color: c.textSecondary, letterSpacing: 0.8)),
            );
        return RefreshIndicator(
          onRefresh: ctrl.load,
          child: ListView(padding: const EdgeInsets.only(bottom: 120), children: [
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.s),
              leading: StoryAvatar(name: s.auth.profile?.displayName ?? '?', seed: s.auth.accountId ?? '', image: s.auth.profile?.avatar, size: 54, hasStatus: mine != null, showAdd: true),
              title: Text('My status', style: tt.titleMedium),
              subtitle: Text(mine == null ? 'Tap to share a moment with your contacts' : '${mine.statuses.length} update${mine.statuses.length == 1 ? '' : 's'} · tap to view',
                  style: tt.bodySmall),
              onTap: () => mine == null ? openStatusComposer(context) : openStatusViewer(context, [mine], 0),
              trailing: Tooltip(message: 'New status', child: FloatingGlass(borderRadius: BorderRadius.circular(22), onTap: () => openStatusComposer(context), child: SizedBox(width: 44, height: 44, child: Icon(Icons.edit_rounded, color: context.colors.textPrimary)))),
            ),
            if (fresh.isNotEmpty) ...[header('Recent updates'), for (final g in fresh) row(g, fresh)],
            if (seen.isNotEmpty) ...[header('Viewed'), for (final g in seen) row(g, seen)],
            if (muted.isNotEmpty) ...[header('Muted'), for (final g in muted) Opacity(opacity: 0.6, child: row(g, muted))],
            if (ctrl.others.isEmpty && !ctrl.loading)
              const Padding(
                padding: EdgeInsets.only(top: 40),
                child: EmptyState(
                  icon: Icons.auto_awesome_rounded,
                  title: 'No updates yet',
                  body: 'When your contacts share a status, it shows up here for 24 hours.',
                ),
              ),
          ]),
        );
      },
    );
  }
}

/// Story cards (tall previews of each friend's latest status, with their photo on top), shown at
/// the top of the chat list. The first card creates or opens your own story.
class StoryCards extends StatelessWidget {
  const StoryCards({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return ListenableBuilder(
      listenable: s.status,
      builder: (context, _) {
        final mine = s.status.mine;
        final me = s.auth.profile;
        final visible = s.status.others.where((g) => !g.muted);
        final others = [...visible.where((g) => !g.allViewed), ...visible.where((g) => g.allViewed)]; // new stories first (stable)
        return SizedBox(
          height: 196,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.s),
            physics: const BouncingScrollPhysics(),
            children: [
              _StoryCard(
                key: const Key('status.mine'),
                semantics: mine == null ? 'Create a story' : 'Your story, ${mine.statuses.length} updates',
                label: mine == null ? 'Create story' : 'Your story',
                item: mine?.statuses.last,
                name: me?.displayName ?? '?',
                seed: s.auth.accountId ?? '',
                avatar: me?.avatar,
                create: mine == null,
                unseen: false,
                onTap: () => mine == null ? openStatusComposer(context) : openStatusViewer(context, [mine], 0),
                onLongPress: () => openStatusComposer(context),
              ),
              for (var i = 0; i < others.length; i++)
                _StoryCard(
                  semantics: '${others[i].author.displayName}, ${others[i].allViewed ? 'viewed' : 'new'} story',
                  label: others[i].author.displayName,
                  item: others[i].statuses.last,
                  name: others[i].author.displayName,
                  seed: others[i].author.id,
                  avatar: others[i].author.avatar,
                  unseen: !others[i].allViewed,
                  onTap: () => openStatusViewer(context, others, i),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _StoryCard extends StatefulWidget {
  const _StoryCard({
    super.key,
    required this.semantics,
    required this.label,
    required this.item,
    required this.name,
    required this.seed,
    required this.avatar,
    required this.unseen,
    required this.onTap,
    this.create = false,
    this.onLongPress,
  });

  final String semantics, label, name, seed;
  final String? avatar;
  final StatusItem? item;
  final bool unseen, create;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  State<_StoryCard> createState() => _StoryCardState();
}

class _StoryCardState extends State<_StoryCard> {
  bool _down = false;

  Widget _preview(BuildContext context) {
    final it = widget.item;
    if (it == null) {
      // "Create story": your photo fills the card.
      // Scaled past the card edges so the avatar's own rounded corners are clipped away.
      return ClipRect(
        child: OverflowBox(
          maxWidth: 240,
          maxHeight: 240,
          child: Avatar(name: widget.name, seed: widget.seed, size: 240, square: true, image: widget.avatar),
        ),
      );
    }
    if (it.kind == 'text') {
      return Container(
        color: Color(statusBackgrounds[(it.background ?? 0) % statusBackgrounds.length]),
        alignment: Alignment.center,
        padding: const EdgeInsets.fromLTRB(10, 30, 10, 30),
        child: Text(it.body ?? '', maxLines: 5, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13, height: 1.2)),
      );
    }
    return Stack(fit: StackFit.expand, children: [
      AttachmentImage(attachment: it.attachment, fit: BoxFit.cover),
      if (it.kind == 'video') const Center(child: Icon(Icons.play_circle_fill_rounded, color: Colors.white70, size: 34)),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    const r = 20.0;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 5),
      child: Semantics(
        button: true,
        label: widget.semantics,
        excludeSemantics: true,
        onTap: widget.onTap,
        child: GestureDetector(
          onTapDown: (_) => setState(() => _down = true),
          onTapCancel: () => setState(() => _down = false),
          onTapUp: (_) => setState(() => _down = false),
          onTap: () {
            HapticFeedback.selectionClick();
            widget.onTap();
          },
          onLongPress: widget.onLongPress,
          child: AnimatedScale(
            scale: _down ? 0.95 : 1,
            duration: const Duration(milliseconds: 160),
            child: Container(
              width: 112,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(r),
                boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.10), blurRadius: 12, offset: const Offset(0, 5))],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(r),
                child: Stack(fit: StackFit.expand, children: [
                  ColoredBox(color: c.surface),
                  if (widget.create)
                    Column(children: [
                      Expanded(flex: 7, child: _preview(context)),
                      Expanded(
                        flex: 4,
                        child: ColoredBox(
                          color: c.surface,
                          child: Stack(clipBehavior: Clip.none, alignment: Alignment.topCenter, children: [
                            Positioned(
                              top: -17,
                              child: Container(
                                padding: const EdgeInsets.all(6),
                                decoration: BoxDecoration(color: c.accent, shape: BoxShape.circle, border: Border.all(color: c.surface, width: 3)),
                                child: Icon(Icons.add_rounded, color: c.onAccent, size: 20),
                              ),
                            ),
                            Align(
                              alignment: const Alignment(0, 0.55),
                              child: Text(widget.label, style: TextStyle(color: c.textPrimary, fontWeight: FontWeight.w700, fontSize: 13)),
                            ),
                          ]),
                        ),
                      ),
                    ])
                  else ...[
                    _preview(context),
                    // Scrim so the name is readable on any photo.
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0x55000000), Color(0x00000000), Color(0x00000000), Color(0x99000000)],
                          stops: [0, 0.3, 0.6, 1],
                        ),
                      ),
                    ),
                    Positioned(
                      top: 8,
                      left: 8,
                      child: Container(
                        padding: const EdgeInsets.all(2.5),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          // Day Ones: a teal-and-gold ring.
                          gradient: (widget.item?.closeFriends ?? false) ? LinearGradient(colors: [c.accent, const Color(0xFFF2C46D)]) : null,
                          color: (widget.item?.closeFriends ?? false) ? null : (widget.unseen ? c.accent : Colors.white54),
                        ),
                        child: Container(
                          padding: const EdgeInsets.all(1.5),
                          decoration: BoxDecoration(shape: BoxShape.circle, color: c.surface),
                          child: Avatar(name: widget.name, seed: widget.seed, size: 34, image: widget.avatar),
                        ),
                      ),
                    ),
                    if (widget.item?.closeFriends ?? false) const Positioned(top: 8, right: 8, child: DayOnesMark(size: 22)),
                    if (widget.item?.scheduled ?? false)
                      Positioned(
                        top: 10,
                        right: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(color: Colors.black45, borderRadius: BorderRadius.circular(10)),
                          child: const Text('⏰', style: TextStyle(fontSize: 12)),
                        ),
                      ),
                    Positioned(
                      left: 10,
                      right: 8,
                      bottom: 10,
                      child: Text(widget.label, maxLines: 2, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13, height: 1.15, shadows: [Shadow(blurRadius: 6)])),
                    ),
                  ],
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}


/// A frosted pill on the dark composer ("My contacts ▾", "⏰ Drop later").
class _ComposerChip extends StatelessWidget {
  const _ComposerChip({super.key, required this.icon, required this.label, required this.onTap, this.onClear});

  final Widget icon;
  final String label;
  final VoidCallback onTap;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        onTap: onTap,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.fromLTRB(10, 7, 12, 7),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Colors.white.withValues(alpha: 0.35)),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              icon,
              const SizedBox(width: 6),
              Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13)),
              const SizedBox(width: 2),
              onClear == null
                  ? const Icon(Icons.expand_more_rounded, color: Colors.white70, size: 18)
                  : GestureDetector(onTap: onClear, child: const Icon(Icons.close_rounded, color: Colors.white70, size: 18)),
            ]),
          ),
        ),
      );
}
