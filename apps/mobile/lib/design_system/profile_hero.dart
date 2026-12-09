import 'package:material_ui/material_ui.dart';

import 'tokens.dart';
import 'widgets.dart';

/// Shared header for a person's profile, your own profile and groups: a soft banner tinted with
/// their colour, a "thought" bubble (their bio), a big photo and the name.
class ProfileHero extends StatelessWidget {
  const ProfileHero({
    super.key,
    required this.seed,
    required this.avatar,
    required this.title,
    this.subtitle,
    this.caption,
    this.thought,
    this.thoughtPlaceholder,
    this.onThoughtTap,
    this.showBack = true,
    this.actions = const [],
  });

  final String seed;
  final Widget avatar; // ~124 px
  final String title;
  final String? subtitle; // e.g. @username or "Group · 26 members"
  final String? caption; // small line under the subtitle (e.g. "Their name: …")
  final String? thought; // bio / status line shown in the bubble
  final String? thoughtPlaceholder; // shown when [thought] is empty (your own profile)
  final VoidCallback? onThoughtTap;
  final bool showBack;
  final List<Widget> actions; // top-right icon buttons on the banner

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final top = MediaQuery.paddingOf(context).top;
    final hue = Avatar.hueFor(seed);
    final a = HSLColor.fromAHSL(1, hue, dark ? 0.50 : 0.55, dark ? 0.40 : 0.86).toColor();
    final b = HSLColor.fromAHSL(1, (hue + 40) % 360, dark ? 0.42 : 0.50, dark ? 0.30 : 0.92).toColor();
    final bannerH = 172 + top;
    const avatarSize = 124.0;
    final t = (thought ?? '').trim();
    final bubbleText = t.isNotEmpty ? t : thoughtPlaceholder;
    return Column(children: [
      SizedBox(
        height: bannerH + avatarSize / 2 + 8,
        child: Stack(clipBehavior: Clip.none, children: [
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: bannerH,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: const BorderRadius.vertical(bottom: Radius.circular(40)),
                gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [a, b]),
              ),
            ),
          ),
          if (showBack)
            Positioned(
              top: top + 6,
              left: Space.s,
              child: _BannerButton(icon: Icons.arrow_back_rounded, tooltip: 'Back', onTap: () => Navigator.of(context).maybePop()),
            ),
          if (actions.isNotEmpty)
            Positioned(top: top + 6, right: Space.s, child: Row(mainAxisSize: MainAxisSize.min, children: actions)),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Center(
              child: Container(
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  color: c.canvas,
                  shape: BoxShape.circle,
                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: dark ? 0.35 : 0.12), blurRadius: 24, offset: const Offset(0, 10))],
                ),
                child: SizedBox.square(dimension: avatarSize, child: avatar),
              ),
            ),
          ),
          if (bubbleText != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: avatarSize + 4,
              child: Center(child: _ThoughtBubble(text: bubbleText, placeholder: t.isEmpty, onTap: onThoughtTap)),
            ),
        ]),
      ),
      const SizedBox(height: Space.m),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.xl),
        child: Text(title, textAlign: TextAlign.center, style: tt.headlineMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.8)),
      ),
      if (subtitle != null) ...[
        const SizedBox(height: 4),
        Text(subtitle!, style: tt.titleSmall?.copyWith(color: c.textSecondary, fontWeight: FontWeight.w500)),
      ],
      if (caption != null) ...[
        const SizedBox(height: 2),
        Text(caption!, style: tt.bodySmall?.copyWith(color: c.textSecondary)),
      ],
    ]);
  }
}

class _BannerButton extends StatelessWidget {
  const _BannerButton({required this.icon, required this.tooltip, required this.onTap});

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Semantics(
      button: true,
      label: tooltip,
      excludeSemantics: true,
      child: Tooltip(
        message: tooltip,
        child: Material(
          color: Colors.white.withValues(alpha: dark ? 0.14 : 0.55),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox.square(dimension: 42, child: Icon(icon, size: 22, color: context.colors.textPrimary)),
          ),
        ),
      ),
    );
  }
}

/// Banner icon button for screens using [ProfileHero] (e.g. share, more).
class HeroIconButton extends StatelessWidget {
  const HeroIconButton({super.key, required this.icon, required this.tooltip, required this.onTap});

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(left: 6), child: _BannerButton(icon: icon, tooltip: tooltip, onTap: onTap));
}

/// A speech-style "thought" bubble with two small trailing dots pointing at the photo.
class _ThoughtBubble extends StatelessWidget {
  const _ThoughtBubble({required this.text, required this.placeholder, this.onTap});

  final String text;
  final bool placeholder;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fill = dark ? const Color(0xFF2F3866) : Colors.white;
    final bubble = Container(
      constraints: const BoxConstraints(maxWidth: 240),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: dark ? 0.3 : 0.10), blurRadius: 18, offset: const Offset(0, 6))],
      ),
      child: Text(
        placeholder ? '+ $text' : text,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 14.5, height: 1.25, fontWeight: placeholder ? FontWeight.w600 : FontWeight.w500, color: placeholder ? c.accent : c.textPrimary),
      ),
    );
    Widget dot(double s) => Container(width: s, height: s, decoration: BoxDecoration(color: fill, shape: BoxShape.circle));
    final w = Column(mainAxisSize: MainAxisSize.min, children: [
      bubble,
      Padding(padding: const EdgeInsets.only(left: 34, top: 3), child: dot(9)),
      Padding(padding: const EdgeInsets.only(left: 50, top: 2), child: dot(5)),
    ]);
    return Semantics(
      button: onTap != null,
      label: placeholder ? text : 'Thought: $text',
      excludeSemantics: true,
      child: onTap == null ? w : GestureDetector(onTap: onTap, child: w),
    );
  }
}

/// A big rounded-square action (Message, Call…). [primary] is filled with the accent colour.
class HeroAction extends StatelessWidget {
  const HeroAction({super.key, required this.icon, required this.label, required this.onTap, this.primary = false});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bg = primary ? c.accent : (dark ? Colors.white.withValues(alpha: 0.08) : Colors.white.withValues(alpha: 0.85));
    final fg = primary ? c.onAccent : c.textPrimary;
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5),
        child: Semantics(
          button: true,
          label: label,
          excludeSemantics: true,
          onTap: onTap,
          child: Material(
            color: bg,
            borderRadius: BorderRadius.circular(22),
            elevation: 0,
            child: InkWell(
              borderRadius: BorderRadius.circular(22),
              onTap: onTap,
              child: SizedBox(
                height: 74,
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(icon, color: fg, size: 24),
                  const SizedBox(height: 6),
                  Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: fg, fontWeight: FontWeight.w600, fontSize: 12.5)),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Titled card section under the hero.
class HeroSection extends StatelessWidget {
  const HeroSection({super.key, required this.title, required this.child, this.trailing});

  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.l, Space.l, Space.l, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.s, 0, Space.s, Space.s),
          child: Row(children: [
            Expanded(child: Text(title.toUpperCase(), style: TextStyle(color: c.textSecondary, fontWeight: FontWeight.w700, fontSize: 12, letterSpacing: 1.1))),
            ?trailing,
          ]),
        ),
        ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: ColoredBox(color: dark ? Colors.white.withValues(alpha: 0.06) : Colors.white.withValues(alpha: 0.85), child: child),
        ),
      ]),
    );
  }
}
