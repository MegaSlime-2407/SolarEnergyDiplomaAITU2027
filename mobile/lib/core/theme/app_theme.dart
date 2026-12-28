import 'package:flutter/material.dart';

import 'app_colors.dart';

class AppTheme {
  static const _bgLight = Color(0xFFF5F6FA);
  static const _panelLight = Color(0xFFFFFFFF);
  static const _inkLight = Color(0xFF111827);
  static const _priLight = Color(0xFF2357D9);

  static const _bgDark = Color(0xFF0F141B);
  static const _panelDark = Color(0xFF171E28);
  static const _inkDark = Color(0xFFE8EDF4);
  static const _priDark = Color(0xFF7AA2FF);

  static ThemeData light() => _build(
    brightness: Brightness.light,
    bg: _bgLight,
    panel: _panelLight,
    ink: _inkLight,
    primary: _priLight,
    onPrimary: Colors.white,
    colors: AppColors.light,
  );

  static ThemeData dark() => _build(
    brightness: Brightness.dark,
    bg: _bgDark,
    panel: _panelDark,
    ink: _inkDark,
    primary: _priDark,
    onPrimary: _bgDark,
    colors: AppColors.dark,
  );

  static ThemeData _build({
    required Brightness brightness,
    required Color bg,
    required Color panel,
    required Color ink,
    required Color primary,
    required Color onPrimary,
    required AppColors colors,
  }) {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: primary,
          brightness: brightness,
        ).copyWith(
          primary: primary,
          onPrimary: onPrimary,
          surface: panel,
          onSurface: ink,
          outline: colors.line,
        );

    final base = ThemeData(
      brightness: brightness,
      colorScheme: scheme,
      fontFamily: 'IBM Plex Sans',
      useMaterial3: true,
    );
    final typography = base.textTheme.apply(bodyColor: ink, displayColor: ink);
    const button = TextStyle(
      fontFamily: 'IBM Plex Sans',
      fontSize: 16,
      height: 1.25,
      fontWeight: FontWeight.w600,
    );

    return base.copyWith(
      colorScheme: scheme,
      scaffoldBackgroundColor: bg,
      textTheme: typography.copyWith(
        bodySmall: typography.bodySmall?.copyWith(
          fontSize: 14,
          height: 1.4,
          letterSpacing: 0,
        ),
        bodyMedium: typography.bodyMedium?.copyWith(
          fontSize: 16,
          height: 1.4,
          letterSpacing: 0,
        ),
        titleSmall: typography.titleSmall?.copyWith(
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
        titleMedium: typography.titleMedium?.copyWith(
          fontSize: 18,
          height: 1.3,
          fontWeight: FontWeight.w600,
        ),
        titleLarge: typography.titleLarge?.copyWith(fontSize: 21, height: 1.25),
        headlineSmall: typography.headlineSmall?.copyWith(
          fontSize: 25,
          height: 1.2,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          textStyle: button,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 50),
          textStyle: button,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 50),
          textStyle: button,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          foregroundColor: ink,
          side: BorderSide(color: colors.faint),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
          textStyle: button.copyWith(fontSize: 15),
          backgroundColor: colors.soft,
          selectedBackgroundColor: primary,
          foregroundColor: colors.muted,
          selectedForegroundColor: onPrimary,
          side: BorderSide(color: colors.line),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: panel,
        indicatorColor: Colors.transparent,
        height: 74,
        elevation: 0,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontFamily: "IBM Plex Sans",
            fontSize: 14,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? primary : colors.faint,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(color: selected ? primary : colors.faint);
        }),
      ),
      extensions: <ThemeExtension<dynamic>>[colors],
    );
  }
}
