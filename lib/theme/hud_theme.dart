import 'package:flutter/material.dart';

/// Dark holographic HUD theme matching the desktop JARVIS console.
/// Colors extracted from frontend/app.html CSS variables.
class HudTheme {
  // Near-black backgrounds
  static const Color bg0 = Color(0xFF000000); // --bg-0
  static const Color bg1 = Color(0xFF050607); // --bg-1
  static const Color bg2 = Color(0xFF08090A); // --bg-2
  static const Color bgRaised = Color(0xFF0B0C0E); // --bg-raised
  static const Color bgSubtle = Color(0xFF0E1012); // --bg-subtle

  // Legacy accent aliases
  static const Color cyan = Color(0xFFFF9D2E); // Amber
  static const Color cyanDim = Color(0x26FF9D2E); // rgba(0, 240, 255, 0.15)
  static const Color cyanGlow = Color(0x59FF9D2E); // rgba(0, 240, 255, 0.35)

  // Orange accents
  static const Color orange = Color(0xFFFF9D2E); // --accent
  static const Color orangeDim = Color(0x1FFF9D2E); // --accent-dim
  static const Color orangeGlow = Color(0x40FF9D2E); // --accent-glow
  static const Color orangeText = Color(0xFFFFB84D); // --accent-text

  // Semantic
  static const Color good = Color(0xFF22C55E); // --good
  static const Color danger = Color(0xFFEF4444); // --danger

  // Typography
  static const Color textPrimary = Color(0xFFE6E6E6); // --text-primary
  static const Color textSecondary = Color(0xFF8A8D91); // --text-secondary
  static const Color textMuted = Color(0xFF55595E); // --text-muted

  // Borders
  static const Color borderSubtle =
      Color(0x14FFFFFF); // rgba(255, 255, 255, 0.08)
  static const Color borderActive =
      Color(0x4DFF9D2E); // rgba(0, 240, 255, 0.30)
  static const Color borderOrange =
      Color(0x4DFF9D2E); // rgba(255, 157, 46, 0.30)

  static ThemeData get themeData {
    return ThemeData(
      brightness: Brightness.dark,
      splashColor: cyanDim,
      highlightColor: cyanDim,
      canvasColor: bg0,
      dividerColor: borderSubtle,
      switchTheme: SwitchThemeData(
          trackColor: WidgetStateProperty.resolveWith((states) =>
              states.contains(WidgetState.selected) ? orangeDim : bgSubtle),
          thumbColor: WidgetStateProperty.resolveWith((states) =>
              states.contains(WidgetState.selected) ? orange : textSecondary)),
      scaffoldBackgroundColor: bg0,
      primaryColor: cyan,
      colorScheme: const ColorScheme.dark(
        primary: cyan,
        secondary: orange,
        surface: bg1,
        error: danger,
        onPrimary: bg0,
        onSecondary: bg0,
        onSurface: textPrimary,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: bg0,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        centerTitle: true,
        iconTheme: IconThemeData(color: cyan),
        titleTextStyle: TextStyle(
          color: cyan,
          fontSize: 16,
          fontWeight: FontWeight.w600,
          letterSpacing: 2.0,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        helperMaxLines: 4,
        fillColor: bgRaised,
        labelStyle: const TextStyle(color: textSecondary, fontSize: 13),
        helperStyle: const TextStyle(color: textMuted, fontSize: 11),
        hintStyle: const TextStyle(color: textMuted, fontSize: 13),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: borderSubtle),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: borderSubtle),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: cyan, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: danger),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: cyanDim,
          foregroundColor: cyan,
          side: const BorderSide(color: cyan, width: 1),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        ),
      ),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: bgRaised,
        contentTextStyle: TextStyle(color: textPrimary),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}
