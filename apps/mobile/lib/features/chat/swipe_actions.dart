import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';

import '../../design_system/tokens.dart';

/// Swipe a message right to reply, left to forward (WhatsApp-style). The bubble follows the
/// finger up to a short distance; releasing past the threshold triggers the action.
class SwipeActions extends StatefulWidget {
  const SwipeActions({super.key, required this.child, this.onReply, this.onForward});

  final Widget child;
  final VoidCallback? onReply, onForward;

  @override
  State<SwipeActions> createState() => _SwipeActionsState();
}

class _SwipeActionsState extends State<SwipeActions> with SingleTickerProviderStateMixin {
  static const _max = 84.0, _trigger = 60.0;
  double _dx = 0;
  bool _armed = false;
  late final AnimationController _back = AnimationController(vsync: this, duration: const Duration(milliseconds: 180))
    ..addListener(() => setState(() => _dx = _from * (1 - Curves.easeOut.transform(_back.value))));
  double _from = 0;

  void _update(DragUpdateDetails d) {
    var next = _dx + d.delta.dx;
    if (widget.onReply == null && next > 0) next = 0;
    if (widget.onForward == null && next < 0) next = 0;
    next = next.clamp(-_max, _max);
    final armed = next.abs() >= _trigger;
    if (armed && !_armed) HapticFeedback.selectionClick();
    setState(() => (_dx = next, _armed = armed));
  }

  void _end([DragEndDetails? _]) {
    if (_armed) {
      if (_dx > 0) {
        widget.onReply?.call();
      } else {
        widget.onForward?.call();
      }
    }
    _armed = false;
    _from = _dx;
    _back.forward(from: 0);
  }

  @override
  void dispose() {
    _back.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.onReply == null && widget.onForward == null) return widget.child;
    final c = context.colors;
    final progress = (_dx.abs() / _trigger).clamp(0.0, 1.0);
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragUpdate: _update,
      onHorizontalDragEnd: _end,
      onHorizontalDragCancel: _end,
      child: Stack(alignment: Alignment.center, children: [
        if (_dx != 0)
          Positioned(
            left: _dx > 0 ? Space.l : null,
            right: _dx < 0 ? Space.l : null,
            child: Opacity(
              opacity: progress,
              child: Transform.scale(
                scale: 0.6 + 0.4 * progress,
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(color: _armed ? c.accent : c.surface, shape: BoxShape.circle),
                  child: Icon(_dx > 0 ? Icons.reply_rounded : Icons.shortcut_rounded, size: 20, color: _armed ? c.onAccent : c.textSecondary),
                ),
              ),
            ),
          ),
        Transform.translate(offset: Offset(_dx, 0), child: widget.child),
      ]),
    );
  }
}
