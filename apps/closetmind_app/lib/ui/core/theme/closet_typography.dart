import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'closet_colors.dart';

/// Typography tokens for Editorial Lookbook with full Vietnamese diacritics support.
///
/// - Playfair Display: display & editorial headlines.
/// - Plus Jakarta Sans: UI labels, body copy, metadata, and tabular numerals.
/// Minimum floor is 11sp so Vietnamese diacritics stay crisp.
class ClosetTypography {
  const ClosetTypography._();

  static TextTheme buildTextTheme(ClosetColors colors) {
    return TextTheme(
      displaySmall: GoogleFonts.playfairDisplay(
        fontSize: 32,
        height: 40 / 32,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.4,
        color: colors.charcoalInk,
      ),
      headlineLarge: GoogleFonts.playfairDisplay(
        fontSize: 26,
        height: 34 / 26,
        fontWeight: FontWeight.w500,
        letterSpacing: -0.25,
        color: colors.charcoalInk,
      ),
      headlineMedium: GoogleFonts.playfairDisplay(
        fontSize: 20,
        height: 28 / 20,
        fontWeight: FontWeight.w500,
        letterSpacing: 0,
        color: colors.charcoalInk,
      ),
      headlineSmall: GoogleFonts.playfairDisplay(
        fontSize: 16,
        height: 22 / 16,
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
        color: colors.charcoalInk,
      ),
      titleMedium: GoogleFonts.plusJakartaSans(
        fontSize: 15,
        height: 22 / 15,
        fontWeight: FontWeight.w600,
        color: colors.charcoalInk,
      ),
      bodyLarge: GoogleFonts.plusJakartaSans(
        fontSize: 15,
        height: 24 / 15,
        fontWeight: FontWeight.w400,
        color: colors.charcoalInk,
      ),
      bodyMedium: GoogleFonts.plusJakartaSans(
        fontSize: 14,
        height: 20 / 14,
        fontWeight: FontWeight.w400,
        color: colors.charcoalInk,
      ),
      bodySmall: GoogleFonts.plusJakartaSans(
        fontSize: 13,
        height: 18 / 13,
        fontWeight: FontWeight.w400,
        color: colors.warmUmber,
      ),
      labelLarge: GoogleFonts.plusJakartaSans(
        fontSize: 13,
        height: 18 / 13,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.6,
        color: colors.charcoalInk,
      ),
      labelMedium: GoogleFonts.plusJakartaSans(
        fontSize: 12,
        height: 16 / 12,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.4,
        color: colors.charcoalInk,
      ),
      labelSmall: GoogleFonts.plusJakartaSans(
        fontSize: 11,
        height: 15 / 11,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.8,
        color: colors.warmUmber,
      ),
    );
  }

  /// Applies tabular lining figures for temperatures, counts, dates, and VND prices.
  static TextStyle tabular(TextStyle? base) {
    return (base ?? const TextStyle()).copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }
}
