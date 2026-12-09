import 'dart:ui';

import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:material_ui/material_ui.dart';

import '../../design_system/tokens.dart';
import '../../design_system/widgets.dart';
import 'call_controller.dart';

/// Full-screen call UI, shown above the app whenever a call is ringing, live or just ended.
class CallOverlay extends StatelessWidget {
  const CallOverlay({super.key, required this.ctrl});

  final CallController ctrl;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: ctrl,
        builder: (context, _) => ctrl.phase == CallPhase.idle ? const SizedBox.shrink() : _CallScreen(ctrl: ctrl),
      );
}

class _CallScreen extends StatefulWidget {
  const _CallScreen({required this.ctrl});

  final CallController ctrl;

  @override
  State<_CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<_CallScreen> with SingleTickerProviderStateMixin {
  Offset _pip = const Offset(16, 80);
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200));

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  CallController get c => widget.ctrl;

  String get _status => switch (c.phase) {
        CallPhase.outgoing => c.isGroup ? 'Ringing everyone…' : 'Ringing…',
        CallPhase.incoming => c.isGroup
            ? '${c.callerName ?? 'Someone'} is calling the group'
            : (c.video ? 'Incoming video call' : 'Incoming voice call'),
        CallPhase.connecting when c.isGroup => c.groupPresent.isEmpty ? 'Waiting for others…' : 'Connecting…',
        CallPhase.connected when c.isGroup => '${_fmt(c.elapsed)} · ${c.groupPresent.length + 1} people',
        CallPhase.connecting => 'Connecting…',
        CallPhase.reconnecting => 'Reconnecting…',
        CallPhase.connected => _fmt(c.elapsed),
        CallPhase.ended => c.error ??
            switch (c.endedReason) {
              'declined' => 'Call declined',
              'busy' => 'Busy — they’re on another call',
              'missed' => 'No answer',
              'cancelled' => 'Call cancelled',
              'failed' => 'Call failed',
              'answered_elsewhere' => 'Answered on another device',
              'left' => 'You left the call',
              'missed_group' => 'Missed group call',
              _ => 'Call ended',
            },
        CallPhase.idle => '',
      };

  static String _fmt(Duration d) {
    final s = d.inSeconds;
    return s >= 3600 ? '${s ~/ 3600}:${((s % 3600) ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}' : '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  bool get _groupLive => c.isGroup && (c.phase == CallPhase.connecting || c.phase == CallPhase.connected || c.phase == CallPhase.reconnecting);

  Widget _groupGrid(Color fg) {
    final ids = c.groupPresent;
    final tiles = [
      for (final id in ids) _tile(id, c.peers[id]?.remoteRenderer, c.nameOf(id), c.video && c.peerCamera[id] != false, connected: c.peerConnected(id)),
      _tile('me', c.engine?.localRenderer, 'You', c.video && c.cameraOn, mirror: true, connected: true),
    ];
    final cols = tiles.length <= 2 ? 1 : 2;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.m),
      child: GridView.count(
        crossAxisCount: cols,
        mainAxisSpacing: Space.s,
        crossAxisSpacing: Space.s,
        childAspectRatio: cols == 1 ? 1.4 : 0.8,
        shrinkWrap: true,
        children: tiles,
      ),
    );
  }

  Widget _tile(String id, RTCVideoRenderer? r, String name, bool showVideo, {bool mirror = false, bool connected = true}) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: ColoredBox(
        color: Colors.white.withValues(alpha: 0.10), // dark glass: white names stay readable
        child: Stack(fit: StackFit.expand, children: [
          if (showVideo && r != null)
            RTCVideoView(r, mirror: mirror, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover)
          else
            Center(child: Avatar(name: name, seed: id, size: 64)),
          Positioned(
            left: 8,
            bottom: 8,
            right: 8,
            child: Text(connected ? name : '$name · connecting…',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, shadows: [Shadow(blurRadius: 6)])),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final local = c.engine?.localRenderer, remote = c.engine?.remoteRenderer;
    final showRemoteVideo = !c.isGroup && c.video && c.remoteCameraOn && remote != null && c.phase == CallPhase.connected || (c.phase == CallPhase.reconnecting && c.video && remote != null);
    final showLocalFull = c.video && c.cameraOn && local != null && (c.phase == CallPhase.outgoing || c.phase == CallPhase.connecting);
    final videoBg = showRemoteVideo || showLocalFull;
    const fg = Colors.white;
    final tt = Theme.of(context).textTheme;
    final ringing = c.phase == CallPhase.outgoing || c.phase == CallPhase.incoming || c.phase == CallPhase.connecting || c.phase == CallPhase.reconnecting;
    if (ringing && !_pulse.isAnimating) _pulse.repeat();
    if (!ringing && _pulse.isAnimating) _pulse.stop();
    // Immersive background: the person's colour fading into deep twilight (video calls show video).
    final hue = Avatar.hueFor(c.conversationId ?? '');
    final top = HSLColor.fromAHSL(1, hue, 0.50, 0.36).toColor();
    return Material(
      color: const Color(0xFF10142A),
      child: Stack(fit: StackFit.expand, children: [
        if (!videoBg)
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [top, const Color(0xFF151A36), const Color(0xFF10142A)], stops: const [0, 0.55, 1]),
            ),
          ),
        if (showRemoteVideo) RTCVideoView(remote, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover),
        if (showLocalFull) RTCVideoView(local, mirror: true, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover),
        if (videoBg) const DecoratedBox(decoration: BoxDecoration(color: Color(0x33000000))),
        SafeArea(
          child: Column(children: [
            const SizedBox(height: Space.m),
            // Honest security note, as a small pill.
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.lock_outline_rounded, size: 13, color: Colors.white70),
                const SizedBox(width: 5),
                Text('Encrypted in transit · not end-to-end yet', style: tt.labelSmall?.copyWith(color: Colors.white70)),
              ]),
            ),
            SizedBox(height: _groupLive || showRemoteVideo ? Space.l : Space.xxxl),
            if (!showRemoteVideo && !_groupLive) ...[
              SizedBox.square(
                dimension: 230,
                child: Stack(alignment: Alignment.center, children: [
                  if (ringing)
                    AnimatedBuilder(
                      animation: _pulse,
                      builder: (_, _) => CustomPaint(size: const Size.square(230), painter: _PulsePainter(_pulse.value)),
                    ),
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: 0.18)),
                    child: Avatar(name: c.peerName ?? '?', seed: c.conversationId ?? '', size: 148),
                  ),
                ]),
              ),
              const SizedBox(height: Space.l),
            ],
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.xl),
              child: Text(c.peerName ?? '', textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: tt.headlineMedium?.copyWith(color: fg, fontWeight: FontWeight.w800, letterSpacing: -0.5, shadows: videoBg ? const [Shadow(blurRadius: 8)] : null)),
            ),
            const SizedBox(height: Space.s),
            Semantics(
              liveRegion: true,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(20)),
                child: Text(_status, key: const Key('call.status'), style: tt.titleSmall?.copyWith(color: fg, fontWeight: FontWeight.w600, fontFeatures: const [FontFeature.tabularFigures()])),
              ),
            ),
            if (c.phase == CallPhase.connected && c.video && !c.remoteCameraOn)
              Padding(padding: const EdgeInsets.only(top: Space.s), child: Text('Their camera is off', style: tt.bodySmall?.copyWith(color: fg))),
            if (_groupLive) ...[const SizedBox(height: Space.l), Expanded(child: Center(child: SingleChildScrollView(child: _groupGrid(fg))))] else const Spacer(),
            Padding(padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l), child: _controls(fg)),
          ]),
        ),
        if (!c.isGroup && c.video && c.cameraOn && local != null && (c.phase == CallPhase.connected || c.phase == CallPhase.reconnecting))
          Positioned(
            left: _pip.dx.clamp(8, size.width - 128),
            top: _pip.dy.clamp(8, size.height - 188),
            child: GestureDetector(
              onPanUpdate: (d) => setState(() => _pip += d.delta),
              child: Semantics(
                label: 'Your camera',
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(22),
                  child: SizedBox(width: 120, height: 170, child: RTCVideoView(local, mirror: true, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover)),
                ),
              ),
            ),
          ),
      ]),
    );
  }

  /// Round control inside the dock: white glass when off, solid white when switched on.
  Widget _round({required String label, required IconData icon, required VoidCallback? onTap, bool on = false, Key? key}) {
    final bg = on ? Colors.white : Colors.white.withValues(alpha: onTap == null ? 0.06 : 0.14);
    final fg = on ? const Color(0xFF10142A) : Colors.white.withValues(alpha: onTap == null ? 0.4 : 1);
    return Expanded(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Semantics(
          button: true,
          label: label,
          toggled: on,
          excludeSemantics: true,
          child: Material(
            color: bg,
            shape: const CircleBorder(),
            child: InkWell(key: key, customBorder: const CircleBorder(), onTap: onTap, child: SizedBox.square(dimension: 58, child: Icon(icon, color: fg, size: 26))),
          ),
        ),
        const SizedBox(height: 6),
        Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Colors.white70, fontWeight: FontWeight.w500)),
      ]),
    );
  }

  /// Big pill button (Accept, Decline, End call).
  Widget _pill({required Key key, required String label, required String text, required IconData icon, required Color color, required VoidCallback onTap}) {
    return Expanded(
      child: Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: Material(
          color: color,
          borderRadius: BorderRadius.circular(32),
          child: InkWell(
            key: key,
            borderRadius: BorderRadius.circular(32),
            onTap: onTap,
            child: SizedBox(
              height: 62,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(icon, color: Colors.white, size: 26),
                const SizedBox(width: 10),
                Text(text, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16)),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _dock(Widget child) => ClipRRect(
        borderRadius: BorderRadius.circular(36),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Container(
            padding: const EdgeInsets.fromLTRB(Space.m, Space.l, Space.m, Space.m),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.09), borderRadius: BorderRadius.circular(36)),
            child: child,
          ),
        ),
      );

  Widget _controls(Color fg) {
    const red = Color(0xFFE5484D), green = Color(0xFF2FB36B);
    if (c.phase == CallPhase.incoming) {
      return Row(children: [
        _pill(key: const Key('call.decline'), label: 'Decline', text: 'Decline', icon: Icons.call_end_rounded, color: red, onTap: c.decline),
        const SizedBox(width: Space.m),
        _pill(
            key: const Key('call.accept'),
            label: c.isGroup ? 'Join' : 'Accept',
            text: c.isGroup ? 'Join' : 'Accept',
            icon: c.video ? Icons.videocam_rounded : Icons.call_rounded,
            color: green,
            onTap: c.accept),
      ]);
    }
    if (c.phase == CallPhase.ended) {
      return TextButton(onPressed: c.dismissEnded, child: Text('Close', style: TextStyle(color: fg, fontWeight: FontWeight.w700)));
    }
    return _dock(Column(mainAxisSize: MainAxisSize.min, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _round(key: const Key('call.speaker'), label: 'Speaker', icon: c.speakerOn ? Icons.volume_up_rounded : Icons.hearing_rounded, onTap: c.toggleSpeaker, on: c.speakerOn),
        _round(
          key: const Key('call.camera'),
          label: c.video ? (c.cameraOn ? 'Camera off' : 'Camera on') : 'Video',
          icon: c.video && c.cameraOn ? Icons.videocam_rounded : Icons.videocam_off_rounded,
          onTap: c.video || (c.phase == CallPhase.connected && !c.isGroup) ? c.toggleCamera : null,
          on: c.video && !c.cameraOn,
        ),
        _round(key: const Key('call.mic'), label: c.micOn ? 'Mute' : 'Unmute', icon: c.micOn ? Icons.mic_rounded : Icons.mic_off_rounded, onTap: c.toggleMic, on: !c.micOn),
        if (c.video) _round(key: const Key('call.flip'), label: 'Flip', icon: Icons.cameraswitch_rounded, onTap: c.switchCamera),
      ]),
      const SizedBox(height: Space.l),
      Row(children: [
        _pill(key: const Key('call.end'), label: c.isGroup ? 'Leave' : 'End', text: c.isGroup ? 'Leave call' : 'End call', icon: Icons.call_end_rounded, color: red, onTap: c.hangUp),
      ]),
    ]));
  }
}

/// Soft rings that ripple out from the photo while the call is ringing or connecting.
class _PulsePainter extends CustomPainter {
  _PulsePainter(this.t);

  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    for (var i = 0; i < 2; i++) {
      final p = (t + i / 2) % 1;
      final r = 78 + p * 37;
      canvas.drawCircle(center, r, Paint()..color = Colors.white.withValues(alpha: (1 - p) * 0.22));
    }
  }

  @override
  bool shouldRepaint(_PulsePainter old) => old.t != t;
}
