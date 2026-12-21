import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';
import 'planora_colors.dart';

/// Typography system aligned with the Planora UI design boards:
/// - Plus Jakarta Sans: Clean friendly geometric headings, titles, and buttons
/// - Inter: Legible body copy, metadata, and form inputs
/// - JetBrains Mono: Compact badges, timestamps, and tabular currency data
abstract final class PlanoraTypography {
  static const List<FontFeature> _tabular = [FontFeature.tabularFigures()];

  static TextStyle get displayHero => GoogleFonts.plusJakartaSans(
        fontSize: 34,
        height: 1.08,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.9,
        color: PlanoraColors.inkPrimary,
        fontFeatures: _tabular,
      );

  static TextStyle get headlineLarge => GoogleFonts.plusJakartaSans(
        fontSize: 23,
        height: 1.2,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.5,
        color: PlanoraColors.inkPrimary,
      );

  static TextStyle get headlineMedium => GoogleFonts.plusJakartaSans(
        fontSize: 18,
        height: 1.25,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.35,
        color: PlanoraColors.inkPrimary,
      );

  static TextStyle get titleMedium => GoogleFonts.plusJakartaSans(
        fontSize: 16,
        height: 1.3,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
        color: PlanoraColors.inkPrimary,
      );

  static TextStyle get titleSmall => GoogleFonts.plusJakartaSans(
        fontSize: 14,
        height: 1.32,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.1,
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

  static TextStyle get labelLarge => GoogleFonts.plusJakartaSans(
        fontSize: 13.5,
        height: 1.2,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.05,
        color: PlanoraColors.inkPrimary,
      );

  static TextStyle get monoKicker => GoogleFonts.plusJakartaSans(
        fontSize: 11,
        height: 1.2,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.7,
        color: PlanoraColors.inkSecondary,
        fontFeatures: _tabular,
      );

  static TextStyle get monoTag => GoogleFonts.plusJakartaSans(
        fontSize: 10.5,
        height: 1.15,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.4,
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
