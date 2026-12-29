import 'package:flutter/material.dart';

class AppTheme {
  // Teal for interaction, peach for emphasis on dark brand surfaces.
  static const primary = Color(0xFF126354);
  static const navy = Color(0xFF142D30);
  static const accent = Color(0xFFFFAB7D);
  static const navyRaised = Color(0xFF244447);
  static const onNavyMuted = Color(0xFFD3E9E2);
  static const copper = Color(0xFFA54221);
  static const success = Color(0xFF196B52);
  static const warning = Color(0xFF854D00);
  static const danger = Color(0xFFAD3030);
  static const page = Color(0xFFF2F4F1);
  static const ink = Color(0xFF172724);
  static const muted = Color(0xFF4F645F);
  static const line = Color(0xFFDCE4DF);
  static const mint = Color(0xFFE5F0EB);
  static const cardGap = 12.0;
  static const bodySize = 19.0;
  static final lightTheme = _build(Brightness.light);
  static final darkTheme = _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final ink = dark ? const Color(0xFFEDF5F1) : AppTheme.ink;
    final secondary = dark ? const Color(0xFFBCCDC5) : muted;
    final paper = dark ? const Color(0xFF1C2B2B) : Colors.white;
    final line = dark ? const Color(0xFF495A54) : AppTheme.line;
    final scheme = ColorScheme.fromSeed(
      seedColor: primary,
      brightness: brightness,
      primary: dark ? const Color(0xFF90DCC8) : primary,
      onPrimary: dark ? navy : Colors.white,
      primaryContainer: dark ? const Color(0xFF244B44) : mint,
      onPrimaryContainer: dark ? mint : primary,
      secondary: dark ? const Color(0xFF9BDDBD) : success,
      onSecondary: dark ? navy : Colors.white,
      secondaryContainer: dark ? const Color(0xFF233E35) : mint,
      onSecondaryContainer: dark ? mint : success,
      tertiary: dark ? const Color(0xFFF2C378) : warning,
      onTertiary: dark ? const Color(0xFF412800) : Colors.white,
      tertiaryContainer:
          dark ? const Color(0xFF443622) : const Color(0xFFFFF3DC),
      onTertiaryContainer: dark ? const Color(0xFFF2C378) : warning,
      error: dark ? const Color(0xFFFFB1B1) : danger,
      onError: dark ? const Color(0xFF591B20) : Colors.white,
      errorContainer: dark ? const Color(0xFF482C31) : const Color(0xFFFFEDEE),
      onErrorContainer: dark ? const Color(0xFFFFB1B1) : danger,
      surfaceContainerLowest: dark ? const Color(0xFF101C1C) : Colors.white,
      surfaceContainerLow: paper,
      surfaceContainer: dark ? const Color(0xFF243534) : page,
      surfaceContainerHigh:
          dark ? const Color(0xFF2B3F3D) : const Color(0xFFEAF0EC),
      surfaceContainerHighest: dark ? const Color(0xFF344A47) : line,
      inverseSurface: dark ? mint : navy,
      onInverseSurface: dark ? navy : Colors.white,
      inversePrimary: dark ? primary : accent,
      surface: paper,
      onSurface: ink,
      onSurfaceVariant: secondary,
      outline: dark ? const Color(0xFF87978F) : const Color(0xFF687F77),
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
      scaffoldBackgroundColor: dark ? const Color(0xFF101C1C) : page,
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
        indicatorColor: scheme.primaryContainer,
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? scheme.primary
                : secondary,
          ),
        ),
        elevation: 0,
        height: 68,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontSize: 12,
            color: states.contains(WidgetState.selected)
                ? scheme.primary
                : secondary,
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
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: scheme.surfaceContainerHighest,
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

/// Shared colors for chart series, thresholds and their legends.
extension AppChartColors on ColorScheme {
  Color get copper =>
      brightness == Brightness.dark ? AppTheme.accent : AppTheme.copper;
  Color get slate => brightness == Brightness.dark
      ? const Color(0xFFB1CADF)
      : const Color(0xFF435C75);
  Color get gold =>
      brightness == Brightness.dark ? tertiary : const Color(0xFFAE7518);
  List<Color> get comparisonSeries => [slate, primary, copper];
}
