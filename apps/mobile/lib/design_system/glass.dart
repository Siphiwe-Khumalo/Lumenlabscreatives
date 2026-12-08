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

/// Pearl glass panel: milky frosted white with a bright rim (light and dark mode alike), over
/// the app background. Opaque with Reduce transparency.
class GlassCard extends StatelessWidget {
  const GlassCard({super.key, required this.child, this.borderRadius, this.padding});

  final Widget child;
  final BorderRadius? borderRadius;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final r = borderRadius ?? BorderRadius.circular(Radii.card);
    return PearlGlass(borderRadius: r, child: padding == null ? child : Padding(padding: padding!, child: child));
  }
}

/// The shared pearl-glass look: blur, a milky white tint, a bright hairline rim and a soft shadow.
class PearlGlass extends StatelessWidget {
  const PearlGlass({super.key, required this.child, required this.borderRadius, this.sigma = 24, this.strength = 1});

  final Widget child;
  final BorderRadius borderRadius;
  final double sigma;

  /// 1 = standard panel; higher = more opaque (sheets that hold a lot of text).
  final double strength;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ValueListenableBuilder<bool>(
      valueListenable: GlassSurface.reduceTransparency,
      builder: (context, solid, _) {
        final fill = solid
            ? c.surface
            : (dark ? Colors.white.withValues(alpha: (0.10 * strength).clamp(0, 1)) : Colors.white.withValues(alpha: (0.62 * strength).clamp(0, 0.95)));
        final rim = dark ? Colors.white.withValues(alpha: 0.20) : Colors.white.withValues(alpha: 0.85);
        final box = DecoratedBox(
          decoration: BoxDecoration(
            color: fill,
            borderRadius: borderRadius,
            border: Border.all(color: solid ? c.glassStroke : rim, width: solid ? 1 : 1.2),
            gradient: solid
                ? null
                : LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Colors.white.withValues(alpha: dark ? 0.10 : 0.35), Colors.white.withValues(alpha: 0)],
                  ),
          ),
          child: ClipRRect(borderRadius: borderRadius, child: child),
        );
        final shadow = DecoratedBox(
          decoration: BoxDecoration(borderRadius: borderRadius, boxShadow: [
            BoxShadow(color: (dark ? Colors.black : const Color(0xFF5B6B9A)).withValues(alpha: dark ? 0.22 : 0.10), blurRadius: 24, offset: const Offset(0, 8)),
          ]),
          child: solid
              ? box
              : ClipRRect(borderRadius: borderRadius, child: BackdropFilter(filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma), child: box)),
        );
        return RepaintBoundary(child: shadow);
      },
    );
  }
}

/// The app background: clean pearl white (light) or soft twilight blue (dark) — flat, no blobs.
class AmbientBackdrop extends StatelessWidget {
  const AmbientBackdrop({super.key});

  @override
  Widget build(BuildContext context) => ColoredBox(color: context.colors.canvas, child: const SizedBox.expand());
}

/// Bottom sheet in pearl glass (use instead of showModalBottomSheet).
Future<T?> showGlassSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = false,
  bool showDragHandle = true,
  bool useSafeArea = false,
}) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: isScrollControlled,
      useSafeArea: useSafeArea,
      backgroundColor: Colors.transparent,
      elevation: 0,
      barrierColor: Colors.black.withValues(alpha: 0.22),
      builder: (ctx) => _GlassSheet(handle: showDragHandle, child: builder(ctx)),
    );

class _GlassSheet extends StatelessWidget {
  const _GlassSheet({required this.child, required this.handle});

  final Widget child;
  final bool handle;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    const r = BorderRadius.vertical(top: Radius.circular(30));
    return ValueListenableBuilder<bool>(
      valueListenable: GlassSurface.reduceTransparency,
      builder: (context, solid, _) {
        final fill = solid ? c.surface : (dark ? const Color(0xFF2A3360).withValues(alpha: 0.78) : Colors.white.withValues(alpha: 0.80));
        final body = DecoratedBox(
          decoration: BoxDecoration(
            color: fill,
            borderRadius: r,
            border: Border(top: BorderSide(color: Colors.white.withValues(alpha: dark ? 0.25 : 0.9), width: 1.2)),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (handle)
              Container(
                width: 40,
                height: 5,
                margin: const EdgeInsets.only(top: 10, bottom: 6),
                decoration: BoxDecoration(color: c.textSecondary.withValues(alpha: 0.35), borderRadius: BorderRadius.circular(3)),
              ),
            Flexible(child: child),
          ]),
        );
        if (solid) return ClipRRect(borderRadius: r, child: body);
        return ClipRRect(borderRadius: r, child: BackdropFilter(filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30), child: body));
      },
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
              filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: CustomPaint(
                foregroundPainter: _RimPainter(r, hover: _hover),
                child: DecoratedBox(
                  // Pearl glass: milky white, bright in both themes.
                  decoration: BoxDecoration(
                    color: widget.fill == c.accent
                        ? c.accent.withValues(alpha: 0.88)
                        : Colors.white.withValues(alpha: Theme.of(context).brightness == Brightness.dark ? 0.16 : 0.62),
                  ),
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
