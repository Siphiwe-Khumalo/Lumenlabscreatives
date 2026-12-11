import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// Pingo glass, the material. One recipe for every glass surface in the app:
///
/// - **Body:** a translucent pane, faintly tinted with the accent (real glass has a body colour).
/// - **Frost:** a fine static grain, so it reads as frosted glass rather than see-through plastic.
/// - **Light:** lit from the top left. A soft specular sheen across the top, and a rim that is
///   bright where light hits and slightly deeper (tinted) along the bottom, which gives thickness.
/// - **Depth:** a wide, tinted ambient shadow plus a tight contact shadow.
/// - **Blur:** only where content moves behind the surface (nav, bars, sheets). Static panes skip
///   the backdrop blur: over a still background it costs GPU time and shows nothing.
enum GlassTier {
  /// Large panes that hold content (the chat-list sheet, cards).
  pane,

  /// Small controls: search field, inactive chips, round buttons.
  control,

  /// Floating chrome over moving content: bottom nav, top bars. Blurred.
  chrome,

  /// Active, accent-coloured controls: lit teal glass.
  lit,
}

class _GlassRecipe {
  const _GlassRecipe({required this.body, this.bodyTop, required this.sheen, required this.rimHi, required this.rimLo, required this.shadow, required this.grain});

  final Color body;
  final Color? bodyTop; // lit glass: lighter at the top
  final double sheen; // specular strength (white alpha at the very top)
  final Color rimHi, rimLo; // rim light: top-left → bottom-right
  final List<BoxShadow> shadow;
  final double grain; // 0..1 frost strength
}

_GlassRecipe _recipe(BuildContext context, GlassTier tier, {required bool solid, double opacity = 1}) {
  final c = context.colors;
  final dark = Theme.of(context).brightness == Brightness.dark;
  final shade = dark ? Colors.black : Color.lerp(const Color(0xFF1B2A44), c.accent, 0.35)!;
  List<BoxShadow> depth(double s) => [
        BoxShadow(color: shade.withValues(alpha: (dark ? 0.30 : 0.10) * s), blurRadius: 30 * s, offset: Offset(0, 12 * s)),
        BoxShadow(color: shade.withValues(alpha: (dark ? 0.22 : 0.07) * s), blurRadius: 3, offset: const Offset(0, 1)),
      ];
  if (tier == GlassTier.lit) {
    final top = Color.lerp(c.accent, Colors.white, dark ? 0.10 : 0.16)!;
    return _GlassRecipe(
      body: c.accent,
      bodyTop: top,
      sheen: dark ? 0.10 : 0.20,
      rimHi: Colors.white.withValues(alpha: dark ? 0.35 : 0.55),
      rimLo: Color.lerp(c.accent, Colors.black, 0.35)!.withValues(alpha: 0.35),
      shadow: [
        BoxShadow(color: c.accent.withValues(alpha: dark ? 0.30 : 0.32), blurRadius: 18, offset: const Offset(0, 6)),
        BoxShadow(color: shade.withValues(alpha: 0.12), blurRadius: 3, offset: const Offset(0, 1)),
      ],
      grain: 0.5,
    );
  }
  final (alpha, sheen, shadowScale) = switch (tier) {
    GlassTier.pane => (dark ? 0.07 : 0.56, dark ? 0.05 : 0.30, 0.8),
    GlassTier.control => (dark ? 0.10 : 0.66, dark ? 0.07 : 0.45, 0.55),
    GlassTier.chrome => (dark ? 0.13 : 0.62, dark ? 0.06 : 0.40, 1.0),
    GlassTier.lit => (1.0, 0.0, 1.0),
  };
  // Body: white glass with a whisper of the accent in it.
  final glass = Color.lerp(Colors.white, c.accent, dark ? 0.18 : 0.035)!;
  final a = (alpha * opacity).clamp(0.0, 0.97);
  final body = solid ? Color.alphaBlend(glass.withValues(alpha: a), dark ? c.surface : c.canvas).withValues(alpha: 1) : glass.withValues(alpha: a);
  return _GlassRecipe(
    body: body,
    sheen: solid ? sheen * 0.4 : sheen,
    rimHi: Colors.white.withValues(alpha: dark ? 0.20 : 0.95),
    rimLo: (dark ? Colors.white : Color.lerp(c.accent, const Color(0xFF1B2A44), 0.5)!).withValues(alpha: dark ? 0.04 : 0.10),
    shadow: depth(shadowScale),
    grain: solid ? 0 : (dark ? 0.8 : 0.6),
  );
}

/// The shared frost texture: a small tile of static grain, generated once.
class _Frost {
  static final ValueNotifier<ui.Image?> image = ValueNotifier(null);
  static bool _started = false;

  static void ensure() {
    if (_started) return;
    _started = true;
    const n = 128;
    final rnd = math.Random(7);
    final px = Uint8List(n * n * 4);
    // Premultiplied pixels, baked very faint: light specks (white) and dark specks (black).
    // The strength lives in the pixels themselves, because a paint's colour alpha does not
    // reliably scale an image shader on every renderer.
    for (var i = 0; i < n * n; i++) {
      final light = rnd.nextBool();
      final a = rnd.nextInt(light ? 5 : 4); // a matte finish you feel, not grain you see
      final v = light ? a : 0;
      px[i * 4] = v;
      px[i * 4 + 1] = v;
      px[i * 4 + 2] = v;
      px[i * 4 + 3] = a;
    }
    ui.decodeImageFromPixels(px, n, n, ui.PixelFormat.rgba8888, (img) => image.value = img);
  }
}

class _GlassBodyPainter extends CustomPainter {
  _GlassBodyPainter(this.radius, this.r, [this.dpr = 1]) : super(repaint: _Frost.image);

  final BorderRadius radius;
  final _GlassRecipe r;

  /// Device pixel ratio: the frost is drawn at one speck per physical pixel, so it stays
  /// equally fine on every screen (a 2.75× phone would otherwise show coarse grain).
  final double dpr;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rr = radius.toRRect(rect);
    final body = Paint();
    if (r.bodyTop != null) {
      body.shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [r.bodyTop!, r.body]).createShader(rect);
    } else {
      body.color = r.body;
    }
    canvas.drawRRect(rr, body);
    if (r.sheen > 0) {
      // Specular sheen: light falling on the top of a curved pane.
      final h = math.min(size.height * 0.6, 90.0);
      canvas.save();
      canvas.clipRRect(rr);
      canvas.drawRect(
        Rect.fromLTWH(0, 0, size.width, h),
        Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.white.withValues(alpha: r.sheen), Colors.white.withValues(alpha: 0)]).createShader(Rect.fromLTWH(0, 0, size.width, h)),
      );
      canvas.restore();
    }
    final img = _Frost.image.value;
    if (img != null && r.grain > 0) {
      final m = Matrix4.diagonal3Values(1 / dpr, 1 / dpr, 1).storage;
      canvas.drawRRect(rr, Paint()..shader = ImageShader(img, TileMode.repeated, TileMode.repeated, m));
    }
  }

  @override
  bool shouldRepaint(_GlassBodyPainter old) => old.radius != radius || old.r != r || old.dpr != dpr;
}

class _GlassRimPainter extends CustomPainter {
  _GlassRimPainter(this.radius, this.r);

  final BorderRadius radius;
  final _GlassRecipe r;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rr = radius.toRRect(rect).deflate(0.5);
    canvas.drawRRect(
      rr,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [r.rimHi, r.rimHi.withValues(alpha: r.rimHi.a * 0.35), r.rimLo],
          stops: const [0, 0.45, 1],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_GlassRimPainter old) => old.radius != radius || old.r != r;
}

/// A piece of Pingo glass (see [GlassTier]). With Reduce transparency it becomes a solid,
/// still-lit surface: same shape, rim and depth, no see-through or blur.
class GlassMaterial extends StatelessWidget {
  const GlassMaterial({super.key, required this.child, required this.borderRadius, this.tier = GlassTier.control, this.blur = 0, this.shadow = true, this.opacity = 1});

  final Widget child;
  final BorderRadius borderRadius;
  final GlassTier tier;

  /// Backdrop blur sigma. Use only where content moves behind the surface.
  final double blur;
  final bool shadow;

  /// Multiplies the body opacity (e.g. denser panes that hold a lot of text).
  final double opacity;

  @override
  Widget build(BuildContext context) {
    _Frost.ensure();
    return ValueListenableBuilder<bool>(
      valueListenable: GlassSurface.reduceTransparency,
      builder: (context, solid, _) {
        final r = _recipe(context, tier, solid: solid, opacity: opacity);
        Widget core = CustomPaint(
          painter: _GlassBodyPainter(borderRadius, r, MediaQuery.devicePixelRatioOf(context)),
          foregroundPainter: _GlassRimPainter(borderRadius, r),
          child: child,
        );
        if (blur > 0 && !solid) core = BackdropFilter(filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur), child: core);
        core = ClipRRect(borderRadius: borderRadius, child: core);
        if (shadow) core = DecoratedBox(decoration: BoxDecoration(borderRadius: borderRadius, boxShadow: r.shadow), child: core);
        return RepaintBoundary(child: core);
      },
    );
  }
}

/// Frosted-glass surface for app chrome only (bars, composer, sheets) — never inside
/// scrolling list items (UI_DESIGN_SYSTEM §5). Blurred, frosted, with the chrome tint. With
/// [reduceTransparency] (accessibility or performance fallback) it renders as an opaque surface.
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
    _Frost.ensure();
    return ValueListenableBuilder<bool>(
      valueListenable: reduceTransparency,
      builder: (context, reduce, _) {
        final r = _recipe(context, GlassTier.chrome, solid: reduce);
        final box = CustomPaint(
          painter: _GlassBodyPainter(borderRadius, r, MediaQuery.devicePixelRatioOf(context)),
          child: DecoratedBox(decoration: BoxDecoration(borderRadius: borderRadius, border: border), child: child),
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

/// A glass pane on the app background (cards, the chat-list sheet): the [GlassTier.pane]
/// material. No backdrop blur, since nothing moves behind it.
class PearlGlass extends StatelessWidget {
  const PearlGlass({super.key, required this.child, required this.borderRadius, this.sigma = 0, this.strength = 1});

  final Widget child;
  final BorderRadius borderRadius;

  /// Backdrop blur, only for panes that float over moving content.
  final double sigma;

  /// 1 = standard pane; higher = denser (panes that hold a lot of text).
  final double strength;

  @override
  Widget build(BuildContext context) => GlassMaterial(
        tier: GlassTier.pane,
        borderRadius: borderRadius,
        blur: sigma,
        opacity: strength,
        child: ClipRRect(borderRadius: borderRadius, child: child),
      );
}

/// The app background: the canvas with a barely-there linear light field (accent light from
/// the top left, a warm bounce at the bottom right) so glass has something to pick up.
/// Linear only: no blobs.
class AmbientBackdrop extends StatelessWidget {
  const AmbientBackdrop({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(color: c.canvas),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              c.accent.withValues(alpha: dark ? 0.12 : 0.085),
              c.accent.withValues(alpha: 0),
              (dark ? const Color(0xFF7A5BA8) : const Color(0xFFFFC9A0)).withValues(alpha: 0),
              (dark ? const Color(0xFF7A5BA8) : const Color(0xFFFFC9A0)).withValues(alpha: dark ? 0.10 : 0.16),
            ],
            stops: const [0, 0.42, 0.62, 1],
          ),
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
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
    const r = BorderRadius.vertical(top: Radius.circular(30));
    return ValueListenableBuilder<bool>(
      valueListenable: GlassSurface.reduceTransparency,
      builder: (context, solid, _) {
        final rec = _recipe(context, GlassTier.chrome, solid: solid, opacity: 1.3);
        final body = CustomPaint(
          painter: _GlassBodyPainter(r, rec, MediaQuery.devicePixelRatioOf(context)),
          foregroundPainter: _GlassRimPainter(r, rec),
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

/// A floating control (button, nav pill, chip) in Pingo glass: [GlassTier.control], or lit
/// accent glass when [fill] is the accent colour. Springy hover (1.02) and press (0.97).
/// Pass [blur] (and [tier] chrome) only when content moves behind it, like the bottom nav.
class FloatingGlass extends StatefulWidget {
  const FloatingGlass({super.key, required this.child, required this.borderRadius, this.onTap, this.fill, this.tier, this.blur = 0, this.shadow = true});

  final Widget child;
  final BorderRadius borderRadius;
  final VoidCallback? onTap;

  /// The accent colour makes it lit glass; anything else is ignored (kept for compatibility).
  final Color? fill;
  final GlassTier? tier;
  final double blur;
  final bool shadow;

  @override
  State<FloatingGlass> createState() => _FloatingGlassState();
}

class _FloatingGlassState extends State<FloatingGlass> {
  bool _hover = false, _down = false;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tier = widget.tier ?? (widget.fill == c.accent ? GlassTier.lit : GlassTier.control);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final scale = reduced ? 1.0 : (_down ? 0.97 : (_hover ? 1.02 : 1.0));
    Widget glass = GlassMaterial(tier: tier, borderRadius: widget.borderRadius, blur: widget.blur, shadow: widget.shadow, child: widget.child);
    glass = AnimatedScale(scale: scale, duration: const Duration(milliseconds: 220), curve: Curves.easeOutBack, child: glass);
    if (widget.onTap == null) return glass;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _down = true),
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) => setState(() => _down = false),
        onTap: widget.onTap,
        child: glass,
      ),
    );
  }
}
