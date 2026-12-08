import 'package:flutter/material.dart';

class AppTheme {
  static const primaryBlue = Color(0xFF2563EB);
  static const backgroundGray = Color(0xFFF3F5F8);
  static const successGreen = Color(0xFF176C48);
  static const warningOrange = Color(0xFF854D00);
  static const cardGap = 12.0;
  static const bodySize = 19.0;
  static final lightTheme = _build(Brightness.light);
  static final darkTheme = _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final ink = dark ? const Color(0xFFF3F5F8) : const Color(0xFF182434);
    final secondary = dark ? const Color(0xFFB9C3D0) : const Color(0xFF536174);
    final paper = dark ? const Color(0xFF202730) : Colors.white;
    final line = dark ? const Color(0xFF495565) : const Color(0xFFD6DEE8);
    final scheme = ColorScheme.fromSeed(
      seedColor: primaryBlue,
      brightness: brightness,
      primary: dark ? const Color(0xFF9BBDFF) : primaryBlue,
      onPrimary: dark ? const Color(0xFF102E64) : Colors.white,
      surface: paper,
      onSurface: ink,
      onSurfaceVariant: secondary,
      outlineVariant: line,
    );
    final base = ThemeData(useMaterial3: true, colorScheme: scheme);
    const figures = [FontFeature.tabularFigures()];
    final text = base.textTheme.copyWith(
      bodyLarge: TextStyle(
          fontSize: bodySize, height: 1.5, color: ink, fontFeatures: figures),
      bodyMedium: TextStyle(
          fontSize: bodySize, height: 1.5, color: ink, fontFeatures: figures),
      bodySmall: TextStyle(
          fontSize: 16, height: 1.5, color: secondary, fontFeatures: figures),
      titleLarge: TextStyle(
          fontSize: 24, height: 1.35, color: ink, fontWeight: FontWeight.w700),
      titleMedium: TextStyle(
          fontSize: 21, height: 1.4, color: ink, fontWeight: FontWeight.w700),
      titleSmall: TextStyle(
          fontSize: 19, height: 1.4, color: ink, fontWeight: FontWeight.w600),
      labelLarge: TextStyle(
          fontSize: 19, height: 1.4, color: ink, fontWeight: FontWeight.w600),
      labelMedium: TextStyle(fontSize: 16, height: 1.4, color: secondary),
      labelSmall: TextStyle(fontSize: 14, height: 1.4, color: secondary),
      headlineSmall: TextStyle(
          fontSize: 28,
          height: 1.25,
          color: ink,
          fontWeight: FontWeight.w700,
          fontFeatures: figures),
      headlineMedium: TextStyle(
          fontSize: 32,
          height: 1.25,
          color: ink,
          fontWeight: FontWeight.w700,
          fontFeatures: figures),
    );
    return base.copyWith(
      scaffoldBackgroundColor: dark ? const Color(0xFF14191F) : backgroundGray,
      textTheme: text,
      cardTheme: CardThemeData(
          color: paper,
          elevation: 0,
          margin: EdgeInsets.zero,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
          surfaceTintColor: Colors.transparent),
      appBarTheme: AppBarTheme(
          backgroundColor: paper,
          foregroundColor: ink,
          elevation: 0,
          centerTitle: false,
          titleTextStyle: text.titleLarge?.copyWith(fontSize: 22)),
      dividerTheme: DividerThemeData(color: line, thickness: 1, space: 1),
      listTileTheme: ListTileThemeData(
          titleTextStyle: text.bodyMedium,
          subtitleTextStyle: text.bodySmall,
          minVerticalPadding: 12,
          horizontalTitleGap: 12),
      filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
              minimumSize: const Size(48, 48),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(11)))),
      outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
              minimumSize: const Size(48, 48),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(11)))),
      textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
              minimumSize: const Size(44, 44),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8))),
      inputDecorationTheme: InputDecorationTheme(
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
          contentPadding: const EdgeInsets.all(12),
          helperMaxLines: 4,
          errorMaxLines: 4),
    );
  }
}
