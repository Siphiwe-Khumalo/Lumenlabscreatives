import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageTransitionsBuilder;

import 'appearance.dart';
import 'brand.dart';
import 'tokens.dart';

/// Builds the light or dark theme from tokens (type scale: UI_DESIGN_SYSTEM §2).
ThemeData buildTheme(Brightness brightness, {AccentOption? accent, AccentOption? bubble}) {
  final a = accent ?? accentOptions.first;
  final bb = bubble ?? a;
  // My bubbles use the light-theme tone in both themes (white text, ≥ 4.5:1), so a chosen
  // bubble colour looks the same in light and dark.
  final base = (brightness == Brightness.light ? PingoColors.light : PingoColors.dark)
      .copyWith(accent: a.tone(brightness), onAccent: a.onTone(brightness), bubbleOut: bb.light, onBubbleOut: Colors.white);
  // Dark mode: true charcoal black, neutral (no colour tint), so the theme colour only appears
  // on buttons, highlights and my bubbles.
  final c = brightness == Brightness.dark ? base.copyWith(canvas: const Color(0xFF0E0E0F), surface: const Color(0xFF1B1B1D)) : base;
  final scheme = ColorScheme.fromSeed(
    seedColor: c.accent,
    brightness: brightness,
    primary: c.accent,
    onPrimary: c.onAccent,
    surface: c.surface,
    onSurface: c.textPrimary,
    error: c.danger,
  );
  TextStyle t(double size, double height, FontWeight w, [Color? color]) =>
      TextStyle(fontSize: size, height: height / size, fontWeight: w, color: color ?? c.textPrimary);
  final text = TextTheme(
    displaySmall: t(32, 40, FontWeight.w600),
    headlineSmall: t(24, 32, FontWeight.w600),
    titleLarge: t(20, 28, FontWeight.w600),
    titleMedium: t(17, 24, FontWeight.w600),
    bodyLarge: t(17, 24, FontWeight.w400),
    bodyMedium: t(15, 22, FontWeight.w400),
    labelLarge: t(13, 18, FontWeight.w500),
    bodySmall: t(12, 16, FontWeight.w400, c.textSecondary),
  );
  final inputBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(Radii.pill),
    borderSide: BorderSide(color: c.textSecondary.withValues(alpha: 0.25)),
  );
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    // Scaffolds are transparent: every route paints AmbientBackground behind its glass chrome.
    scaffoldBackgroundColor: Colors.transparent,
    canvasColor: c.canvas,
    pageTransitionsTheme: PageTransitionsTheme(builders: {
      for (final p in TargetPlatform.values)
        p: AmbientPageTransitions(p == TargetPlatform.iOS || p == TargetPlatform.macOS
            ? const CupertinoPageTransitionsBuilder()
            : const FadeForwardsPageTransitionsBuilder()),
    }),
    dialogTheme: DialogThemeData(backgroundColor: c.surface),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: c.surface, modalBackgroundColor: c.surface),
    textTheme: text,
    extensions: [c],
    splashFactory: InkSparkle.splashFactory,
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.surface,
      border: inputBorder,
      enabledBorder: inputBorder,
      focusedBorder: inputBorder.copyWith(borderSide: BorderSide(color: c.accent, width: 2)),
      contentPadding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.m),
    ),
    chipTheme: ChipThemeData(
      shape: const StadiumBorder(),
      side: BorderSide.none,
      backgroundColor: c.textPrimary.withValues(alpha: 0.07),
      selectedColor: c.accent.withValues(alpha: 0.22),
      labelStyle: TextStyle(color: c.textPrimary, fontWeight: FontWeight.w600, fontSize: 13),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(style: SegmentedButton.styleFrom(shape: const StadiumBorder(), side: BorderSide(color: c.textSecondary.withValues(alpha: 0.3)))),
    cardTheme: CardThemeData(
      color: c.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.card), side: BorderSide(color: c.glassStroke)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        shape: const StadiumBorder(),
        side: BorderSide(color: c.textSecondary.withValues(alpha: 0.35)),
        foregroundColor: c.textPrimary,
      ),
    ),
  );
}
