import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// The Pingo mark: a speech bubble with a "ping" dot on a teal gradient tile.
class PingoMark extends StatelessWidget {
  const PingoMark({super.key, this.size = 40, this.onDark = false});

  final double size;

  /// Draw for a dark/coloured background (white tile, teal glyph).
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    const teal = Color(0xFF0B7470), aqua = Color(0xFF2FB5A9), sky = Color(0xFF3C8DD9);
    final r = size * 0.3;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(r),
          color: onDark ? Colors.white : null,
          gradient: onDark ? null : const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [aqua, teal, Color(0xFF0D5E73)]),
          boxShadow: [BoxShadow(color: teal.withValues(alpha: 0.28), blurRadius: size * 0.35, offset: Offset(0, size * 0.1))],
        ),
        child: Stack(alignment: Alignment.center, children: [
          Icon(Icons.chat_bubble_rounded, size: size * 0.56, color: onDark ? teal : Colors.white),
          Positioned(
            right: size * 0.2,
            top: size * 0.19,
            child: Container(
              width: size * 0.2,
              height: size * 0.2,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: onDark ? sky : const Color(0xFFB9F3EC),
                border: Border.all(color: onDark ? Colors.white : teal, width: size * 0.035),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Wordmark: mark + "Pingo".
class PingoWordmark extends StatelessWidget {
  const PingoWordmark({super.key, this.size = 32, this.color});

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        PingoMark(size: size),
        SizedBox(width: size * 0.3),
        Text('Pingo',
            style: TextStyle(fontSize: size * 0.68, fontWeight: FontWeight.w700, letterSpacing: -0.4, color: color ?? context.colors.textPrimary)),
      ]);
}

/// Soft, static colour field behind glass surfaces, so frosted chrome has something to frost.
/// Restrained by design (UI_DESIGN_SYSTEM §5): low-opacity blobs, no animation, no neon.
class AmbientBackground extends StatelessWidget {
  const AmbientBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return CustomPaint(
      painter: _AmbientPainter(context.colors.canvas, dark),
      isComplex: false,
      willChange: false,
      child: child,
    );
  }
}

class _AmbientPainter extends CustomPainter {
  _AmbientPainter(this.canvasColor, this.dark);

  final Color canvasColor;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = canvasColor);
    final blobs = dark
        ? const [(Offset(0.08, 0.02), 0.75, Color(0x245CC8BE)), (Offset(0.95, 0.9), 0.8, Color(0x1F5B6CFF)), (Offset(0.7, 0.35), 0.45, Color(0x142FB5A9))]
        : const [(Offset(0.05, 0.0), 0.75, Color(0x2E2FB5A9)), (Offset(1.0, 0.95), 0.85, Color(0x243C8DD9)), (Offset(0.75, 0.3), 0.5, Color(0x1A0B7470))];
    final ext = size.longestSide;
    for (final (pos, radius, color) in blobs) {
      final center = Offset(pos.dx * size.width, pos.dy * size.height);
      final r = radius * ext;
      canvas.drawCircle(
        center,
        r,
        Paint()..shader = RadialGradient(colors: [color, color.withValues(alpha: 0)]).createShader(Rect.fromCircle(center: center, radius: r)),
      );
    }
  }

  @override
  bool shouldRepaint(_AmbientPainter old) => old.canvasColor != canvasColor || old.dark != dark;
}

/// Page transitions that give every route its own ambient backdrop (scaffolds are transparent).
class AmbientPageTransitions extends PageTransitionsBuilder {
  const AmbientPageTransitions(this.inner);

  final PageTransitionsBuilder inner;

  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) =>
      inner.buildTransitions(route, context, animation, secondaryAnimation, AmbientBackground(child: child));
}
