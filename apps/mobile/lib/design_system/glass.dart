import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// Frosted-glass surface for app chrome only (bars, composer, sheets) — never inside
/// scrolling list items (UI_DESIGN_SYSTEM §5). With [reduceTransparency] (accessibility
/// or performance fallback) it renders the same tint as an opaque surface.
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.sigma = 20,
    this.borderRadius = BorderRadius.zero,
    this.border = const Border(),
  });

  final Widget child;
  final double sigma;
  final BorderRadius borderRadius;
  final BoxBorder border;

  /// Global switch for the opaque fallback (set from settings / platform hints).
  static final ValueNotifier<bool> reduceTransparency = ValueNotifier(false);

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ValueListenableBuilder<bool>(
      valueListenable: reduceTransparency,
      builder: (context, reduce, _) {
        final fill = reduce ? Color.alphaBlend(c.glassFill.withValues(alpha: 0.96), c.surface) : c.glassFill;
        final box = DecoratedBox(
          decoration: BoxDecoration(color: fill, borderRadius: borderRadius, border: border),
          child: child,
        );
        if (reduce) return ClipRRect(borderRadius: borderRadius, child: box);
        return RepaintBoundary(
          child: ClipRRect(
            borderRadius: borderRadius,
            child: BackdropFilter(filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma), child: box),
          ),
        );
      },
    );
  }
}

/// Glass top bar used across screens. Content scrolls underneath it.
class GlassAppBar extends StatelessWidget implements PreferredSizeWidget {
  const GlassAppBar({super.key, required this.title, this.leading, this.actions = const [], this.subtitle});

  final Widget title;
  final Widget? subtitle;
  final Widget? leading;
  final List<Widget> actions;

  @override
  Size get preferredSize => const Size.fromHeight(60);

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final canPop = Navigator.of(context).canPop();
    return GlassSurface(
      border: Border(bottom: BorderSide(color: c.glassStroke)),
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: preferredSize.height,
          child: Row(
            children: [
              const SizedBox(width: Space.xs),
              leading ?? (canPop ? const BackButton() : const SizedBox(width: Space.m)),
              const SizedBox(width: Space.xs),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    DefaultTextStyle.merge(
                      style: Theme.of(context).textTheme.titleMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      child: title,
                    ),
                    if (subtitle != null)
                      DefaultTextStyle.merge(
                        style: Theme.of(context).textTheme.bodySmall,
                        maxLines: 1,
                        child: subtitle!,
                      ),
                  ],
                ),
              ),
              ...actions,
              const SizedBox(width: Space.xs),
            ],
          ),
        ),
      ),
    );
  }
}

/// Large panels (grouped lists, sheets) are always solid. Glass is reserved for small interactive
/// controls (see [FloatingGlass]).
class GlassCard extends StatelessWidget {
  const GlassCard({super.key, required this.child, this.borderRadius, this.padding});

  final Widget child;
  final BorderRadius? borderRadius;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final r = borderRadius ?? BorderRadius.circular(Radii.card);
    return DecoratedBox(
      decoration: BoxDecoration(color: c.surface, borderRadius: r, border: Border.all(color: c.glassStroke)),
      child: ClipRRect(borderRadius: r, child: padding == null ? child : Padding(padding: padding!, child: child)),
    );
  }
}

/// A floating control (button, nav pill, chip) in the Liquid glass style: clear glass with a
/// whisper of white, a curved specular rim made of layered inner highlights, springy hover
/// (1.02) and press (0.98). In Standard (or Reduce motion) it is a plain solid control.
class FloatingGlass extends StatefulWidget {
  const FloatingGlass({super.key, required this.child, required this.borderRadius, this.onTap, this.fill});

  final Widget child;
  final BorderRadius borderRadius;
  final VoidCallback? onTap;

  /// Solid fill used by Standard (defaults to the surface colour).
  final Color? fill;

  @override
  State<FloatingGlass> createState() => _FloatingGlassState();
}

class _FloatingGlassState extends State<FloatingGlass> {
  bool _hover = false, _down = false;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ValueListenableBuilder<bool>(
      valueListenable: GlassSurface.reduceTransparency,
      builder: (context, solid, _) {
        final r = widget.borderRadius;
        if (solid) {
          final box = DecoratedBox(
            decoration: BoxDecoration(color: widget.fill ?? c.surface, borderRadius: r, border: Border.all(color: c.glassStroke)),
            child: ClipRRect(borderRadius: r, child: widget.child),
          );
          return widget.onTap == null ? box : GestureDetector(behavior: HitTestBehavior.opaque, onTap: widget.onTap, child: box);
        }
        final scale = _down ? 0.98 : (_hover ? 1.02 : 1.0);
        Widget glass = RepaintBoundary(
          child: ClipRRect(
            borderRadius: r,
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 2, sigmaY: 2),
              child: CustomPaint(
                foregroundPainter: _RimPainter(r, hover: _hover),
                child: DecoratedBox(
                  decoration: BoxDecoration(color: const Color(0xFF1C1C1E).withValues(alpha: 0.72)),
                  child: widget.child,
                ),
              ),
            ),
          ),
        );
        glass = AnimatedScale(scale: scale, duration: const Duration(milliseconds: 260), curve: Curves.easeOutBack, child: glass);
        return MouseRegion(
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: widget.onTap == null
              ? glass
              : GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (_) => setState(() => _down = true),
                  onTapCancel: () => setState(() => _down = false),
                  onTapUp: (_) => setState(() => _down = false),
                  onTap: widget.onTap,
                  child: glass,
                ),
        );
      },
    );
  }
}

/// Layered inner highlights: a sharp 1px bright edge top-left, a softer reflection
/// bottom-right and a faint inner glow, plus a hairline outline.
class _RimPainter extends CustomPainter {
  _RimPainter(this.radius, {required this.hover});

  final BorderRadius radius;
  final bool hover;

  @override
  void paint(Canvas canvas, Size size) {
    final rr = radius.toRRect(Offset.zero & size);
    final outer = Path()..addRRect(rr);
    canvas.save();
    canvas.clipRRect(rr);
    // inner glow
    canvas.drawRRect(rr, Paint()..style = PaintingStyle.stroke..strokeWidth = 12..color = Colors.white.withValues(alpha: 0.08)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
    // top-left specular (outer minus the same shape nudged down-right)
    final tl = Path.combine(PathOperation.difference, outer, Path()..addRRect(rr.shift(const Offset(1, 1))));
    canvas.drawPath(tl, Paint()..color = Colors.white.withValues(alpha: hover ? 0.75 : 0.5));
    // bottom-right reflection
    final br = Path.combine(PathOperation.difference, outer, Path()..addRRect(rr.shift(const Offset(-1, -1))));
    canvas.drawPath(br, Paint()..color = Colors.white.withValues(alpha: 0.15));
    canvas.restore();
    // crisp continuous white edge, a little brighter along the bottom (light catching the lip)
    canvas.drawRRect(
      rr.deflate(0.6),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.white.withValues(alpha: hover ? 0.85 : 0.62), Colors.white.withValues(alpha: 0.96)]).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(_RimPainter old) => old.radius != radius || old.hover != hover;
}
