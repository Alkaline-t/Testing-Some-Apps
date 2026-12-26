import 'package:flutter/material.dart';

/// Colours of the writing surface, which differ from the app chrome.
class PaperColors extends ThemeExtension<PaperColors> {
  const PaperColors(this.paper, this.rule, this.ink);
  final Color paper, rule, ink;

  @override
  PaperColors copyWith({Color? paper, Color? rule, Color? ink}) =>
      PaperColors(paper ?? this.paper, rule ?? this.rule, ink ?? this.ink);

  @override
  PaperColors lerp(PaperColors? other, double t) => other == null
      ? this
      : PaperColors(
          Color.lerp(paper, other.paper, t)!,
          Color.lerp(rule, other.rule, t)!,
          Color.lerp(ink, other.ink, t)!,
        );
}

class AppPalette {
  const AppPalette(
    this.label,
    this.brightness,
    this.background,
    this.surface,
    this.primary,
    this.onPrimary,
    this.accent,
    this.text,
    this.paper,
  );
  final String label;
  final Brightness brightness;
  final Color background, surface, primary, onPrimary, accent, text;
  final PaperColors paper;
}

/// Warm daytime paper.
const beige = AppPalette(
  'Beige',
  Brightness.light,
  Color(0xFFF2E9D8),
  Color(0xFFFBF5E9),
  Color(0xFF7C4F2A),
  Color(0xFFFFFBF3),
  Color(0xFFE6CFA8),
  Color(0xFF33261A),
  PaperColors(Color(0xFFFFFCF4), Color(0xFFE3D3B5), Color(0xFF3A2A1C)),
);

/// Deep violet for evenings.
const purple = AppPalette(
  'Purple',
  Brightness.dark,
  Color(0xFF1B1130),
  Color(0xFF281A45),
  Color(0xFFC0A0FF),
  Color(0xFF23104A),
  Color(0xFF5B3A91),
  Color(0xFFF0E8FF),
  PaperColors(Color(0xFF221640), Color(0xFF45316E), Color(0xFFF3ECFF)),
);

ThemeData buildTheme(AppPalette p) {
  final scheme =
      ColorScheme.fromSeed(
        seedColor: p.primary,
        brightness: p.brightness,
      ).copyWith(
        primary: p.primary,
        onPrimary: p.onPrimary,
        primaryContainer: p.accent,
        onPrimaryContainer: p.text,
        secondaryContainer: p.accent,
        onSecondaryContainer: p.text,
        surface: p.surface,
        onSurface: p.text,
      );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: p.background,
    appBarTheme: AppBarTheme(
      backgroundColor: p.background,
      foregroundColor: p.text,
      scrolledUnderElevation: 0,
    ),
    cardTheme: CardThemeData(
      color: p.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.surface,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: p.primary,
      foregroundColor: p.onPrimary,
    ),
    extensions: [p.paper],
  );
}
