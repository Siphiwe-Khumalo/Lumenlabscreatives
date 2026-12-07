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
    canvas: Color(0xFFF4F2FA),
    surface: Color(0xFFFFFFFF),
    glassFill: Color(0xC7FFFFFF),
    glassStroke: Color(0x14231B4D),
    textPrimary: Color(0xFF17142B),
    textSecondary: Color(0xFF625E78),
    accent: Color(0xFF5B3FE6),
    onAccent: Color(0xFFFFFFFF),
    bubbleOut: Color(0xFF5B3FE6),
    onBubbleOut: Color(0xFFFFFFFF),
    bubbleIn: Color(0xFFFFFFFF),
    danger: Color(0xFFC62828),
    warning: Color(0xFF8A5A00),
    success: Color(0xFF1B7F45),
  );

  static const dark = PingoColors(
    canvas: Color(0xFF0E0C17),
    surface: Color(0xFF1A1729),
    glassFill: Color(0xB31A1729),
    glassStroke: Color(0x1FFFFFFF),
    textPrimary: Color(0xFFF1EFFA),
    textSecondary: Color(0xFFA7A3BE),
    accent: Color(0xFFA493FF),
    onAccent: Color(0xFF150F33),
    bubbleOut: Color(0xFF5A45DB),
    onBubbleOut: Color(0xFFFFFFFF),
    bubbleIn: Color(0xFF252036),
    danger: Color(0xFFFF8A80),
    warning: Color(0xFFF2C46D),
    success: Color(0xFF6FD69A),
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
  static const double chip = 10, input = 16, bubble = 22, bubbleTail = 6, sheet = 28, card = 20;
}

abstract final class Motion {
  static const fast = Duration(milliseconds: 120);
  static const base = Duration(milliseconds: 220);
  static const slow = Duration(milliseconds: 320);
  static const curve = Cubic(0.2, 0, 0, 1);
}

/// Brand palette beyond the semantic tokens: gradients for the hero header, outgoing bubbles
/// and status rings. Kept here so every screen uses the same Pingo colours.
abstract final class Brand {
  static const violet = Color(0xFF5B3FE6), violetLight = Color(0xFF6E4FFA), indigo = Color(0xFF2A1C7A);
  static const apricot = Color(0xFFFFB45E), pink = Color(0xFFFF6FAE), mint = Color(0xFF4FD8B8);
  static const heroLight = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF4A31D6), Color(0xFF3A24A8), indigo]);
  static const heroDark = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF241A55), Color(0xFF17123A), Color(0xFF0E0C17)]);
  static const bubbleOut = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [violetLight, violet]);
  static const bubbleOutDark = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF6B54F0), Color(0xFF4A36C4)]);
  static const storyRing = SweepGradient(colors: [apricot, pink, violetLight, mint, apricot]);
  static LinearGradient hero(BuildContext c) => Theme.of(c).brightness == Brightness.dark ? heroDark : heroLight;
}

extension PingoThemeX on BuildContext {
  PingoColors get colors => Theme.of(this).extension<PingoColors>()!;
}
