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
    canvas: Color(0xFFF4F6F8),
    surface: Color(0xFFFFFFFF),
    glassFill: Color(0xB8FFFFFF), // white @ 72%
    glassStroke: Color(0x0F0B0F14),
    textPrimary: Color(0xFF111820),
    textSecondary: Color(0xFF56616B),
    accent: Color(0xFF0B7470),
    onAccent: Color(0xFFFFFFFF),
    bubbleOut: Color(0xFF0B7470),
    onBubbleOut: Color(0xFFFFFFFF),
    bubbleIn: Color(0xFFFFFFFF),
    danger: Color(0xFFB3261E),
    warning: Color(0xFF8A5A00),
    success: Color(0xFF1E7A3C),
  );

  static const dark = PingoColors(
    canvas: Color(0xFF0B0F14),
    surface: Color(0xFF151B22),
    glassFill: Color(0xAD1A222B), // @ 68%
    glassStroke: Color(0x1AFFFFFF),
    textPrimary: Color(0xFFE9EEF2),
    textSecondary: Color(0xFF9AA6B1),
    accent: Color(0xFF5CC8BE),
    onAccent: Color(0xFF06201E),
    bubbleOut: Color(0xFF1F5C58),
    onBubbleOut: Color(0xFFEAF6F5),
    bubbleIn: Color(0xFF1E262F),
    danger: Color(0xFFFF8A80),
    warning: Color(0xFFF2C46D),
    success: Color(0xFF7FD69A),
  );

  @override
  PingoColors copyWith() => this;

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
  static const double chip = 8, input = 12, bubble = 18, bubbleTail = 6, sheet = 24;
}

abstract final class Motion {
  static const fast = Duration(milliseconds: 120);
  static const base = Duration(milliseconds: 220);
  static const slow = Duration(milliseconds: 320);
  static const curve = Cubic(0.2, 0, 0, 1);
}

extension PingoThemeX on BuildContext {
  PingoColors get colors => Theme.of(this).extension<PingoColors>()!;
}
