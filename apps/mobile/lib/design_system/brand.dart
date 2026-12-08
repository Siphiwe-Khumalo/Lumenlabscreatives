import 'package:material_ui/material_ui.dart';

import 'glass.dart';
import 'tokens.dart';

/// The Pingo mark: a speech bubble with a "ping" dot on a teal gradient tile.
class PingoMark extends StatelessWidget {
  const PingoMark({super.key, this.size = 40, this.onDark = false});

  final double size;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tile = onDark ? Colors.white : c.accent;
    final glyph = onDark ? c.accent : c.onAccent;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: tile, borderRadius: BorderRadius.circular(size * 0.32), boxShadow: Brand.shadow(context, strength: 0.7)),
        child: Stack(alignment: Alignment.center, children: [
          Icon(Icons.chat_bubble_rounded, size: size * 0.54, color: glyph),
          Positioned(
            right: size * 0.2,
            top: size * 0.2,
            child: Container(
              width: size * 0.18,
              height: size * 0.18,
              decoration: BoxDecoration(shape: BoxShape.circle, color: Brand.unreadDot, border: Border.all(color: tile, width: size * 0.035)),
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

/// The neutral canvas behind every route (scaffolds are transparent). Deliberately plain:
/// depth comes from layered surfaces, soft shadows and selective glass, not colour washes.
class AmbientBackground extends StatelessWidget {
  const AmbientBackground({super.key, this.child});

  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ValueListenableBuilder<bool>(
      valueListenable: GlassSurface.reduceTransparency,
      builder: (context, reduce, _) {
        if (reduce) return ColoredBox(color: c.canvas, child: child);
        // Liquid glass keeps the same solid charcoal black as Standard; only the controls are glass.
        return ColoredBox(color: dark ? const Color(0xFF0E0E0F) : const Color(0xFFF2F2F0), child: child ?? const SizedBox.expand());
      },
    );
  }
}

/// Page transitions that give every route its own ambient backdrop (scaffolds are transparent).
class AmbientPageTransitions extends PageTransitionsBuilder {
  const AmbientPageTransitions(this.inner);

  final PageTransitionsBuilder inner;

  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) =>
      inner.buildTransitions(route, context, animation, secondaryAnimation, AmbientBackground(child: child));
}
