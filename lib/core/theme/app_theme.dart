import 'package:flutter/material.dart';

class AppTheme {
  static const primary = Color(0xFFA5361B);
  static const page = Color(0xFFF2F4F1);
  static const ink = Color(0xFF172724);
  static const muted = Color(0xFF4F645F);
  static const line = Color(0xFFDCE4DF);
  static const mint = Color(0xFFE5F0EB);
  static const primarySoft = Color(0xFFF9E9E0);
  static const teal = Color(0xFF126354);
  static const navy = Color(0xFF142D30);
  static const accent = Color(0xFFFFB893);
  static const successGreen = teal;
  static const primaryBlue = primary;
  static const backgroundGray = page;
  static const warningOrange = Color(0xFF854D00);
  static const cardGap = 12.0;
  static const bodySize = 19.0;
  static final lightTheme = _build(Brightness.light);
  static final darkTheme = _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final ink = dark ? const Color(0xFFEDF5F1) : AppTheme.ink;
    final secondary = dark ? const Color(0xFFBCCDC5) : muted;
    final paper = dark ? const Color(0xFF202730) : Colors.white;
    final line = dark ? const Color(0xFF495A54) : AppTheme.line;
    final scheme = ColorScheme.fromSeed(
      seedColor: primary,
      brightness: brightness,
      primary: dark ? accent : primary,
      onPrimary: dark ? const Color(0xFF4E1C0D) : Colors.white,
      primaryContainer: dark ? const Color(0xFF5D2515) : primarySoft,
      onPrimaryContainer: dark ? const Color(0xFFFFDBC9) : primary,
      secondary: dark ? const Color(0xFF9BCDBD) : teal,
      onSecondary: dark ? navy : Colors.white,
      secondaryContainer: dark ? const Color(0xFF28443C) : mint,
      onSecondaryContainer: dark ? const Color(0xFFD7F0E8) : AppTheme.ink,
      tertiary: dark ? const Color(0xFF9BCDBD) : teal,
      onTertiary: dark ? navy : Colors.white,
      tertiaryContainer: dark ? const Color(0xFF28443C) : mint,
      onTertiaryContainer: dark ? const Color(0xFFD7F0E8) : AppTheme.ink,
      surface: paper,
      onSurface: ink,
      onSurfaceVariant: secondary,
      outline: dark ? const Color(0xFF87978F) : const Color(0xFF82988E),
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
      scaffoldBackgroundColor: dark ? const Color(0xFF14191F) : page,
      textTheme: text,
      cardTheme: CardThemeData(
          color: paper,
          elevation: 0,
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: line),
          ),
          surfaceTintColor: Colors.transparent),
      appBarTheme: AppBarTheme(
          backgroundColor: dark ? paper : page,
          foregroundColor: ink,
          elevation: 0,
          scrolledUnderElevation: 0,
          centerTitle: false,
          titleTextStyle: text.titleLarge?.copyWith(fontSize: 22)),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: paper,
        surfaceTintColor: Colors.transparent,
        indicatorColor: scheme.secondaryContainer,
        elevation: 0,
        height: 68,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontSize: 12,
            color: states.contains(WidgetState.selected) ? ink : secondary,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
          ),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: paper,
        selectedColor: scheme.primaryContainer,
        checkmarkColor: scheme.onPrimaryContainer,
        side: BorderSide(color: line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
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
          filled: true,
          fillColor: paper,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: line),
          ),
          contentPadding: const EdgeInsets.all(12),
          helperMaxLines: 4,
          errorMaxLines: 4),
    );
  }
}
