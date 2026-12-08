import 'package:material_ui/material_ui.dart';

/// Semantic colour tokens from docs/UI_DESIGN_SYSTEM.md §3 (contrast-checked by
/// tools/check_contrast.py). Widgets use these, never raw hex values.
@immutable
class PingoColors extends ThemeExtension<PingoColors> {
  const PingoColors({
    required this.canvas,
    required this.surface,
    required this.glassFill,
    required this.glassStroke,
    required this.textPrimary,
    required this.textSecondary,
    required this.accent,
    required this.onAccent,
    required this.bubbleOut,
    required this.onBubbleOut,
    required this.bubbleIn,
    required this.danger,
    required this.warning,
    required this.success,
  });

  final Color canvas, surface, glassFill, glassStroke, textPrimary, textSecondary;
  final Color accent, onAccent, bubbleOut, onBubbleOut, bubbleIn, danger, warning, success;

  static const light = PingoColors(
    canvas: Color(0xFFF3F5FA),
    surface: Color(0xFFFFFFFF),
    glassFill: Color(0x9EFFFFFF),
    glassStroke: Color(0x1A000000),
    textPrimary: Color(0xFF1B1C1E),
    textSecondary: Color(0xFF5E6166),
    accent: Color(0xFF2F6690),
    onAccent: Color(0xFFFFFFFF),
    bubbleOut: Color(0xFF2F6690),
    onBubbleOut: Color(0xFFFFFFFF),
    bubbleIn: Color(0xFFFFFFFF),
    danger: Color(0xFFB3261E),
    warning: Color(0xFF8A5A00),
    success: Color(0xFF1E7A3C),
  );

  static const dark = PingoColors(
    canvas: Color(0xFF1C2240),
    surface: Color(0xFF283055),
    glassFill: Color(0x2EFFFFFF),
    glassStroke: Color(0x1FFFFFFF),
    textPrimary: Color(0xFFECEDEF),
    textSecondary: Color(0xFFB8BED6),
    accent: Color(0xFF9CC4E4),
    onAccent: Color(0xFF0B1E2C),
    bubbleOut: Color(0xFF2F6690),
    onBubbleOut: Color(0xFFFFFFFF),
    bubbleIn: Color(0xFF2E3760),
    danger: Color(0xFFFF8A80),
    warning: Color(0xFFF2C46D),
    success: Color(0xFF7FD69A),
  );

  @override
  PingoColors copyWith({Color? accent, Color? onAccent, Color? bubbleOut, Color? onBubbleOut, Color? canvas, Color? surface}) => PingoColors(
        canvas: canvas ?? this.canvas,
        surface: surface ?? this.surface,
        glassFill: glassFill,
        glassStroke: glassStroke,
        textPrimary: textPrimary,
        textSecondary: textSecondary,
        accent: accent ?? this.accent,
        onAccent: onAccent ?? this.onAccent,
        bubbleOut: bubbleOut ?? this.bubbleOut,
        onBubbleOut: onBubbleOut ?? this.onBubbleOut,
        bubbleIn: bubbleIn,
        danger: danger,
        warning: warning,
        success: success,
      );

  @override
  PingoColors lerp(PingoColors? other, double t) {
    if (other == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return PingoColors(
      canvas: l(canvas, other.canvas),
      surface: l(surface, other.surface),
      glassFill: l(glassFill, other.glassFill),
      glassStroke: l(glassStroke, other.glassStroke),
      textPrimary: l(textPrimary, other.textPrimary),
      textSecondary: l(textSecondary, other.textSecondary),
      accent: l(accent, other.accent),
      onAccent: l(onAccent, other.onAccent),
      bubbleOut: l(bubbleOut, other.bubbleOut),
      onBubbleOut: l(onBubbleOut, other.onBubbleOut),
      bubbleIn: l(bubbleIn, other.bubbleIn),
      danger: l(danger, other.danger),
      warning: l(warning, other.warning),
      success: l(success, other.success),
    );
  }
}

/// Spacing (4-pt grid), radii and motion tokens.
abstract final class Space {
  static const double xs = 4, s = 8, m = 12, l = 16, xl = 20, xxl = 24, xxxl = 32;
}

abstract final class Radii {
  static const double chip = 10, input = 16, pill = 28, bubble = 22, bubbleTail = 6, sheet = 28, card = 20;
}

abstract final class Motion {
  static const fast = Duration(milliseconds: 120);
  static const base = Duration(milliseconds: 220);
  static const slow = Duration(milliseconds: 320);
  static const curve = Cubic(0.2, 0, 0, 1);
}

/// Fixed, neutral helper colours (no gradients, no glow: the accent comes from the user's choice).
abstract final class Brand {
  static const online = Color(0xFF34A86A);
  static const unreadDot = Color(0xFFD9822B);

  /// A soft, natural shadow for floating surfaces.
  static List<BoxShadow> shadow(BuildContext c, {double strength = 1}) {
    final dark = Theme.of(c).brightness == Brightness.dark;
    return [
      BoxShadow(color: Colors.black.withValues(alpha: (dark ? 0.35 : 0.07) * strength), blurRadius: 18, offset: const Offset(0, 6)),
      BoxShadow(color: Colors.black.withValues(alpha: (dark ? 0.2 : 0.04) * strength), blurRadius: 3, offset: const Offset(0, 1)),
    ];
  }
}

extension PingoThemeX on BuildContext {
  PingoColors get colors => Theme.of(this).extension<PingoColors>()!;
}
