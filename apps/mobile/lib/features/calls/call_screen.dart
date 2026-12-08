import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:material_ui/material_ui.dart';

import '../../design_system/glass.dart';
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

class _CallScreenState extends State<_CallScreen> {
  Offset _pip = const Offset(16, 80);

  CallController get c => widget.ctrl;

  String get _status => switch (c.phase) {
        CallPhase.outgoing => 'Ringing…',
        CallPhase.incoming => c.video ? 'Incoming video call' : 'Incoming voice call',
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
              _ => 'Call ended',
            },
        CallPhase.idle => '',
      };

  static String _fmt(Duration d) {
    final s = d.inSeconds;
    return s >= 3600 ? '${s ~/ 3600}:${((s % 3600) ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}' : '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final col = context.colors;
    final size = MediaQuery.sizeOf(context);
    final local = c.engine?.localRenderer, remote = c.engine?.remoteRenderer;
    final showRemoteVideo = c.video && c.remoteCameraOn && remote != null && c.phase == CallPhase.connected || (c.phase == CallPhase.reconnecting && c.video && remote != null);
    final showLocalFull = c.video && c.cameraOn && local != null && (c.phase == CallPhase.outgoing || c.phase == CallPhase.connecting);
    final dark = showRemoteVideo || showLocalFull;
    final fg = dark ? Colors.white : col.textPrimary;
    final tt = Theme.of(context).textTheme;
    return Material(
      color: dark ? Colors.black : col.canvas,
      child: Stack(fit: StackFit.expand, children: [
        if (showRemoteVideo) RTCVideoView(remote, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover),
        if (showLocalFull) RTCVideoView(local, mirror: true, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover),
        if (dark) const DecoratedBox(decoration: BoxDecoration(color: Color(0x33000000))),
        SafeArea(
          child: Column(children: [
            const SizedBox(height: Space.xxl),
            if (!showRemoteVideo) ...[
              Avatar(name: c.peerName ?? '?', seed: c.conversationId ?? '', size: 112),
              const SizedBox(height: Space.l),
            ],
            Text(c.peerName ?? '', style: tt.headlineSmall?.copyWith(color: fg, fontWeight: FontWeight.w700)),
            const SizedBox(height: Space.xs),
            Semantics(liveRegion: true, child: Text(_status, key: const Key('call.status'), style: tt.titleMedium?.copyWith(color: fg.withValues(alpha: 0.85)))),
            if (c.phase == CallPhase.connected && c.video && !c.remoteCameraOn)
              Padding(padding: const EdgeInsets.only(top: Space.s), child: Text('Their camera is off', style: tt.bodySmall?.copyWith(color: fg))),
            const Spacer(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.xl),
              child: Text(
                'Calls are encrypted in transit (WebRTC DTLS-SRTP). End-to-end encryption isn’t independently verified yet.',
                textAlign: TextAlign.center,
                style: tt.bodySmall?.copyWith(color: fg.withValues(alpha: 0.7)),
              ),
            ),
            const SizedBox(height: Space.l),
            _controls(fg),
            const SizedBox(height: Space.xxl),
          ]),
        ),
        if (c.video && c.cameraOn && local != null && (c.phase == CallPhase.connected || c.phase == CallPhase.reconnecting))
          Positioned(
            left: _pip.dx.clamp(8, size.width - 128),
            top: _pip.dy.clamp(8, size.height - 188),
            child: GestureDetector(
              onPanUpdate: (d) => setState(() => _pip += d.delta),
              child: Semantics(
                label: 'Your camera',
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: SizedBox(width: 120, height: 170, child: RTCVideoView(local, mirror: true, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover)),
                ),
              ),
            ),
          ),
      ]),
    );
  }

  Widget _round({required String label, required IconData icon, required VoidCallback? onTap, Color? bg, Color? fg, bool on = false, Key? key, double size = 60}) {
    final col = context.colors;
    final b = bg ?? (on ? col.textPrimary : col.surface.withValues(alpha: 0.9));
    final f = fg ?? (on ? col.canvas : col.textPrimary);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: (bg == null && !on)
            ? FloatingGlass(
                key: key,
                borderRadius: BorderRadius.circular(size / 2),
                fill: b,
                onTap: onTap,
                child: SizedBox.square(dimension: size, child: Icon(icon, color: f, size: size * 0.45)),
              )
            : Material(
                color: b,
                shape: const CircleBorder(),
                elevation: 2,
                child: InkWell(
                  key: key,
                  customBorder: const CircleBorder(),
                  onTap: onTap,
                  child: SizedBox.square(dimension: size, child: Icon(icon, color: f, size: size * 0.45)),
                ),
              ),
      ),
      const SizedBox(height: 6),
      Text(label, style: const TextStyle(fontSize: 12, color: Colors.white70, shadows: [Shadow(blurRadius: 4)])),
    ]);
  }

  Widget _controls(Color fg) {
    const red = Color(0xFFD64541), green = Color(0xFF2E9E5B);
    if (c.phase == CallPhase.incoming) {
      return Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
        _round(key: const Key('call.decline'), label: 'Decline', icon: Icons.call_end_rounded, onTap: c.decline, bg: red, fg: Colors.white, size: 70),
        _round(key: const Key('call.accept'), label: 'Accept', icon: c.video ? Icons.videocam_rounded : Icons.call_rounded, onTap: c.accept, bg: green, fg: Colors.white, size: 70),
      ]);
    }
    if (c.phase == CallPhase.ended) {
      return TextButton(onPressed: c.dismissEnded, child: Text('Close', style: TextStyle(color: fg)));
    }
    return Wrap(alignment: WrapAlignment.center, spacing: Space.l, runSpacing: Space.l, children: [
      _round(key: const Key('call.mic'), label: c.micOn ? 'Mute' : 'Unmute', icon: c.micOn ? Icons.mic_rounded : Icons.mic_off_rounded, onTap: c.toggleMic, on: !c.micOn),
      _round(
        key: const Key('call.camera'),
        label: c.video ? (c.cameraOn ? 'Camera off' : 'Camera on') : 'Video',
        icon: c.video && c.cameraOn ? Icons.videocam_rounded : Icons.videocam_off_rounded,
        onTap: c.video || c.phase == CallPhase.connected ? c.toggleCamera : null,
        on: c.video && !c.cameraOn,
      ),
      if (c.video) _round(key: const Key('call.flip'), label: 'Flip', icon: Icons.cameraswitch_rounded, onTap: c.switchCamera),
      _round(key: const Key('call.speaker'), label: 'Speaker', icon: c.speakerOn ? Icons.volume_up_rounded : Icons.hearing_rounded, onTap: c.toggleSpeaker, on: c.speakerOn),
      _round(key: const Key('call.end'), label: 'End', icon: Icons.call_end_rounded, onTap: c.hangUp, bg: red, fg: Colors.white),
    ]);
  }
}
