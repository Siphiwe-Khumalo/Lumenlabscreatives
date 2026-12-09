import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// Initials avatar. Colour is derived deterministically from the user id (no images yet).
class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.name, required this.seed, this.size = 44, this.square = false, this.image});

  final String name;
  final String seed;
  final double size;

  /// `preset:<id>` (bundled gallery avatar) or `att:<attachment id>` (uploaded photo).
  /// Null = automatic initials avatar.
  final String? image;

  /// Loads uploaded photos with the user's credentials (set once by the app).
  static Future<Uint8List> Function(String attachmentId)? loadPhoto;

  /// Rounded-square ("squircle") shape, used for groups so they read differently from people.
  final bool square;

  static const _hues = [210.0, 150.0, 25.0, 280.0, 190.0, 340.0, 45.0, 120.0, 230.0];

  /// The hue this person's (or group's) colour is based on.
  static double hueFor(String seed) => _hues[seed.codeUnits.fold<int>(0, (a, b) => (a * 31 + b) & 0x7fffffff) % _hues.length];

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final hue = hueFor(seed);
    final bg = HSLColor.fromAHSL(1, hue, dark ? 0.22 : 0.32, dark ? 0.27 : 0.88).toColor();
    final fg = HSLColor.fromAHSL(1, hue, 0.40, dark ? 0.84 : 0.30).toColor();
    final trimmed = name.trim();
    final initials = trimmed.isEmpty
        ? '?'
        : trimmed.split(RegExp(r'\s+')).take(2).map((w) => w.characters.first.toUpperCase()).join();
    final radius = square ? BorderRadius.circular(size * 0.32) : BorderRadius.circular(size / 2);
    final img = image;
    if (img != null && img.startsWith('preset:')) {
      return ExcludeSemantics(
        child: ClipRRect(
          borderRadius: radius,
          child: Image.asset('assets/avatars/${img.substring(7)}.png', width: size, height: size, fit: BoxFit.cover,
              errorBuilder: (_, _, _) => Avatar(name: name, seed: seed, size: size, square: square)),
        ),
      );
    }
    if (img != null && img.startsWith('att:') && loadPhoto != null) {
      return ExcludeSemantics(
        child: ClipRRect(
          borderRadius: radius,
          child: SizedBox.square(
            dimension: size,
            child: FutureBuilder<Uint8List>(
              future: loadPhoto!(img.substring(4)),
              builder: (_, snap) => snap.hasData
                  ? Image.memory(snap.data!, fit: BoxFit.cover, gaplessPlayback: true)
                  : Avatar(name: name, seed: seed, size: size, square: square),
            ),
          ),
        ),
      );
    }
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: bg,
          shape: square ? BoxShape.rectangle : BoxShape.circle,
          borderRadius: square ? BorderRadius.circular(size * 0.32) : null,
        ),
        child: Text(initials, style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: size * 0.36, height: 1, letterSpacing: -0.3)),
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
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(Space.xxxl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: c.accent.withValues(alpha: 0.10),
              ),
              child: Icon(icon, size: 38, color: c.accent),
            ),
            const SizedBox(height: Space.xl),
            Text(title, style: tt.titleLarge, textAlign: TextAlign.center),
            const SizedBox(height: Space.s),
            Text(body, style: tt.bodyMedium?.copyWith(color: c.textSecondary), textAlign: TextAlign.center),
            if (action != null) ...[
              const SizedBox(height: Space.xxl),
              ConstrainedBox(constraints: const BoxConstraints(maxWidth: 240), child: action),
            ],
          ]),
        ),
      ),
    );
  }
}

/// The always-visible honesty notice for the interim build: messages are not end-to-end
/// encrypted yet (ADR-021). Compact, but never hidden or dismissible.
class EncryptionPill extends StatelessWidget {
  const EncryptionPill({super.key});

  static const message = 'Development build: messages are not end-to-end encrypted yet.';

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Tooltip(
      message: 'Pingo is in development. Until end-to-end encryption ships, the server can read messages and media.',
      child: Semantics(
        container: true,
        label: message,
        excludeSemantics: true,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: 6),
          decoration: BoxDecoration(
            color: Color.alphaBlend(c.warning.withValues(alpha: 0.10), c.surface).withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: c.warning.withValues(alpha: 0.35)),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.lock_open_rounded, size: 14, color: c.warning),
            const SizedBox(width: 6),
            Flexible(
              child: Text('Development build · not end-to-end encrypted yet',
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.warning, fontWeight: FontWeight.w500)),
            ),
          ]),
        ),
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
