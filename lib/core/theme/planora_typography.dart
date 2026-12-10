import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'planora_colors.dart';

/// Typography D system:
/// - Space Grotesk: Display headings, titles, key figures, and button labels
/// - Inter: Body paragraphs, descriptions, and form inputs
/// - JetBrains Mono: Uppercase kickers, status tags, timestamps, and tabular data
abstract final class PlanoraTypography {
  static const List<FontFeature> _tabular = [FontFeature.tabularFigures()];

  static TextStyle get displayHero => GoogleFonts.spaceGrotesk(
        fontSize: 36,
        height: 1.05,
        fontWeight: FontWeight.w700,
        letterSpacing: -1.2,
        color: PlanoraColors.inkPrimary,
        fontFeatures: _tabular,
      );

  static TextStyle get headlineLarge => GoogleFonts.spaceGrotesk(
        fontSize: 22,
        height: 1.2,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.6,
        color: PlanoraColors.inkPrimary,
      );

  static TextStyle get headlineMedium => GoogleFonts.spaceGrotesk(
        fontSize: 18,
        height: 1.25,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.4,
        color: PlanoraColors.inkPrimary,
      );

  static TextStyle get titleMedium => GoogleFonts.spaceGrotesk(
        fontSize: 16,
        height: 1.3,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
        color: PlanoraColors.inkPrimary,
      );

  static TextStyle get titleSmall => GoogleFonts.spaceGrotesk(
        fontSize: 14,
        height: 1.3,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
        color: PlanoraColors.inkPrimary,
      );

  static TextStyle get bodyMedium => GoogleFonts.inter(
        fontSize: 14,
        height: 1.5,
        fontWeight: FontWeight.w400,
        color: PlanoraColors.inkPrimary,
      );

  static TextStyle get bodySmall => GoogleFonts.inter(
        fontSize: 12.5,
        height: 1.48,
        fontWeight: FontWeight.w400,
        color: PlanoraColors.inkSecondary,
      );

  static TextStyle get labelLarge => GoogleFonts.spaceGrotesk(
        fontSize: 13.5,
        height: 1.2,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.1,
        color: PlanoraColors.inkPrimary,
      );

  static TextStyle get monoKicker => GoogleFonts.jetBrainsMono(
        fontSize: 10.5,
        height: 1.2,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.9,
        color: PlanoraColors.inkSecondary,
        fontFeatures: _tabular,
      );

  static TextStyle get monoTag => GoogleFonts.jetBrainsMono(
        fontSize: 10,
        height: 1.1,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.6,
        color: PlanoraColors.accentInk,
        fontFeatures: _tabular,
      );

  static TextStyle get monoData => GoogleFonts.jetBrainsMono(
        fontSize: 12,
        height: 1.3,
        fontWeight: FontWeight.w600,
        color: PlanoraColors.inkPrimary,
        fontFeatures: _tabular,
      );

  static TextTheme buildTextTheme() {
    return TextTheme(
      displaySmall: displayHero,
      headlineLarge: headlineLarge,
      headlineMedium: headlineMedium,
      titleMedium: titleMedium,
      titleSmall: titleSmall,
      bodyMedium: bodyMedium,
      bodySmall: bodySmall,
      labelLarge: labelLarge,
      labelMedium: monoKicker,
      labelSmall: monoTag,
    );
  }
}
