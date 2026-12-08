import 'package:flutter/material.dart';

import 'atelier_motion.dart';
import 'closet_colors.dart';
import 'closet_typography.dart';

class ClosetTheme {
  const ClosetTheme._();

  static ThemeData light() {
    const colors = ClosetColors.light;
    final textTheme = ClosetTypography.buildTextTheme(colors);

    final colorScheme = ColorScheme.light(
      primary: colors.espressoBlack,
      onPrimary: colors.canvas,
      secondary: colors.deepTerracottaInk,
      onSecondary: colors.canvas,
      secondaryContainer: colors.terracottaWash,
      onSecondaryContainer: colors.deepTerracottaInk,
      tertiary: colors.deepSage,
      onTertiary: colors.canvas,
      tertiaryContainer: colors.sageMist,
      onTertiaryContainer: colors.deepSage,
      error: colors.crimson,
      onError: colors.canvas,
      errorContainer: colors.crimsonContainer,
      onErrorContainer: colors.crimson,
      surface: colors.runway,
      onSurface: colors.charcoalInk,
      onSurfaceVariant: colors.warmUmber,
      surfaceContainerLowest: colors.canvas,
      surfaceContainerLow: colors.softStone,
      surfaceContainerHigh: colors.warmPebble,
      outline: colors.parchmentOutline,
      outlineVariant: colors.hairlineSand,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: colors.runway,
      textTheme: textTheme,
      extensions: const [colors],
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: AtelierPageTransitionsBuilder(),
          TargetPlatform.iOS: AtelierPageTransitionsBuilder(),
          TargetPlatform.windows: AtelierPageTransitionsBuilder(),
          TargetPlatform.linux: AtelierPageTransitionsBuilder(),
          TargetPlatform.macOS: AtelierPageTransitionsBuilder(),
        },
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: colors.runway,
        foregroundColor: colors.charcoalInk,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: textTheme.headlineMedium,
      ),
      cardTheme: CardThemeData(
        color: colors.canvas,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: colors.hairlineSand),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: colors.hairlineSand,
        thickness: 1,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.softStone,
        hintStyle: textTheme.bodyMedium?.copyWith(color: colors.warmUmber),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 18,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(999),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(999),
          borderSide: BorderSide(color: colors.parchmentOutline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(999),
          borderSide: BorderSide(color: colors.espressoBlack, width: 1.2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(999),
          borderSide: BorderSide(color: colors.crimson),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: colors.espressoBlack,
        contentTextStyle: textTheme.bodyMedium?.copyWith(color: colors.canvas),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colors.canvas,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: colors.hairlineSand),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colors.canvas,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
    );
  }
}
