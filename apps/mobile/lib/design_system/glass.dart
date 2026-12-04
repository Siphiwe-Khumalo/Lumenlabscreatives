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
