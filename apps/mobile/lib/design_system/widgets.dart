import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// Initials avatar. Colour is derived deterministically from the user id (no images yet).
class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.name, required this.seed, this.size = 44});

  final String name;
  final String seed;
  final double size;

  static const _hues = [174.0, 200.0, 230.0, 260.0, 290.0, 330.0, 20.0, 40.0, 140.0];

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final hue = _hues[seed.codeUnits.fold<int>(0, (a, b) => (a * 31 + b) & 0x7fffffff) % _hues.length];
    final bg = HSLColor.fromAHSL(1, hue, 0.35, dark ? 0.30 : 0.86).toColor();
    final fg = HSLColor.fromAHSL(1, hue, 0.45, dark ? 0.88 : 0.24).toColor();
    final trimmed = name.trim();
    final initials = trimmed.isEmpty
        ? '?'
        : trimmed.split(RegExp(r'\s+')).take(2).map((w) => w.characters.first.toUpperCase()).join();
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
        child: Text(initials,
            style: TextStyle(color: fg, fontWeight: FontWeight.w600, fontSize: size * 0.38, height: 1)),
      ),
    );
  }
}

/// Banner for status / honesty notices (offline, not E2EE, errors). Text + icon, never colour alone.
class NoticeBanner extends StatelessWidget {
  const NoticeBanner({super.key, required this.icon, required this.text, this.color, this.action});

  final IconData icon;
  final String text;
  final Color? color;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final col = color ?? c.textSecondary;
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.s),
        padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.s),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(Radii.input),
          border: Border.all(color: col.withValues(alpha: 0.35)),
        ),
        child: Row(children: [
          Icon(icon, size: 18, color: col),
          const SizedBox(width: Space.s),
          Expanded(child: Text(text, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: col))),
          ?action,
        ]),
      ),
    );
  }
}

/// Centered empty state with a single optional action.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, required this.body, this.action});

  final IconData icon;
  final String title;
  final String body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Space.xxxl),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 48, color: context.colors.accent),
          const SizedBox(height: Space.l),
          Text(title, style: tt.titleLarge, textAlign: TextAlign.center),
          const SizedBox(height: Space.s),
          Text(body, style: tt.bodyMedium?.copyWith(color: context.colors.textSecondary), textAlign: TextAlign.center),
          if (action != null) ...[const SizedBox(height: Space.xxl), action!],
        ]),
      ),
    );
  }
}

/// Formats a timestamp for lists: time today, weekday this week, else date.
String formatShortTime(DateTime t, {DateTime? now}) {
  final local = t.toLocal();
  final n = now ?? DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  final today = DateTime(n.year, n.month, n.day);
  final day = DateTime(local.year, local.month, local.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return '${two(local.hour)}:${two(local.minute)}';
  if (diff == 1) return 'Yesterday';
  if (diff < 7) return const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][local.weekday - 1];
  return '${two(local.day)}/${two(local.month)}/${local.year % 100}';
}
