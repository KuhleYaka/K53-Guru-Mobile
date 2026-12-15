import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// K53 Guru design tokens: road-sign colours, hard shadows, thick outlines.
abstract final class K53Colors {
  static const ink = Color(0xFF111111);
  static const paper = Color(0xFFFFF8E6);
  static const yellow = Color(0xFFFFC400);
  static const red = Color(0xFFE3242B);
  static const redDark = Color(0xFFB3171E);
  static const blue = Color(0xFF1F5FD6);
  static const green = Color(0xFF12A150); // decorative only
  static const greenDark = Color(0xFF0B7A3B); // safe behind white text
  static const asphalt = Color(0xFF1C1C1C);
  static const muted = Color(0xFF4A4A4A);
  static const white = Color(0xFFFFFFFF);
}

abstract final class K53Style {
  static const border = 2.5;
  static const radius = 16.0;

  static List<BoxShadow> shadow([Color color = K53Colors.ink, double d = 4]) =>
      [BoxShadow(color: color, offset: Offset(d, d))];

  static BoxDecoration card({
    Color color = K53Colors.white,
    double radius = K53Style.radius,
    bool shadow = true,
  }) =>
      BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: K53Colors.ink, width: border),
        boxShadow: shadow ? K53Style.shadow() : null,
      );

  static TextStyle display(double size, {Color color = K53Colors.ink}) =>
      GoogleFonts.bebasNeue(fontSize: size, height: 0.95, color: color);
}

ThemeData buildTheme({bool highContrast = false}) {
  final base = ThemeData(
    useMaterial3: true,
    scaffoldBackgroundColor: highContrast ? K53Colors.white : K53Colors.paper,
    colorScheme: const ColorScheme.light(
      primary: K53Colors.ink,
      onPrimary: K53Colors.yellow,
      secondary: K53Colors.yellow,
      onSecondary: K53Colors.ink,
      error: K53Colors.redDark,
      surface: K53Colors.white,
      onSurface: K53Colors.ink,
    ),
  );
  final text = GoogleFonts.sourceSans3TextTheme(base.textTheme).apply(
    bodyColor: K53Colors.ink,
    displayColor: K53Colors.ink,
  );
  final outline = OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: BorderSide(color: K53Colors.ink, width: highContrast ? 3.5 : K53Style.border),
  );
  return base.copyWith(
    textTheme: text,
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      foregroundColor: K53Colors.ink,
      elevation: 0,
      titleTextStyle: K53Style.display(30),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: K53Colors.white,
      border: outline,
      enabledBorder: outline,
      focusedBorder: outline.copyWith(
        borderSide: const BorderSide(color: K53Colors.blue, width: 3),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: K53Colors.ink,
        foregroundColor: K53Colors.yellow,
        minimumSize: const Size.fromHeight(52),
        textStyle: GoogleFonts.bebasNeue(fontSize: 22),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    switchTheme: SwitchThemeData(
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? K53Colors.greenDark : K53Colors.white,
      ),
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? K53Colors.white : K53Colors.ink,
      ),
      trackOutlineColor: const WidgetStatePropertyAll(K53Colors.ink),
    ),
  );
}
