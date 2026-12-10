import 'package:flutter/material.dart';

/// Immutable color tokens for the Planora Unified Design System (Palette B).
/// All foreground/background pairs are calibrated for WCAG AA readability.
abstract final class PlanoraColors {
  // Surfaces & Backgrounds (Warm Linen & Paper)
  static const Color canvas = Color(0xFFFAF6F0);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceSecondary = Color(0xFFF3ECE2);
  static const Color surfaceTertiary = Color(0xFFE8DED0);

  // Borders & Hairlines
  static const Color border = Color(0xFFE7DDD0);
  static const Color borderStrong = Color(0xFFD5C6B4);

  // Espresso Ink Hierarchy
  static const Color inkPrimary = Color(0xFF1F1916);
  static const Color inkSecondary = Color(0xFF5E534A);
  static const Color inkMuted = Color(0xFF72655B); // >= 5.2:1 on canvas & surface

  // Primary Brand Accent (Terracotta Coral)
  static const Color accent = Color(0xFFDF6A50);
  static const Color accentInk = Color(0xFFB3422B); // >= 4.8:1 AA-safe text on accentSoft & surface
  static const Color accentSoft = Color(0xFFFCECE7);
  static const Color accentBorder = Color(0xFFF0CABD);

  // Secondary Semantic Accent (Botanical Sage)
  static const Color sage = Color(0xFF4A7C5D);
  static const Color sageInk = Color(0xFF386549); // AA-safe text on sageSoft
  static const Color sageSoft = Color(0xFFEAF3ED);

  // Supporting Editorial Accents
  static const Color lavender = Color(0xFF7660A0);
  static const Color lavenderSoft = Color(0xFFF2EEF8);
  static const Color ochre = Color(0xFFC97A1E);
  static const Color ochreInk = Color(0xFF9A5A0F);
  static const Color ochreSoft = Color(0xFFFCF2E0);

  // Error & Destructive
  static const Color danger = Color(0xFFB8372B); // >= 5.0:1 AA-safe on dangerSoft & surface
  static const Color dangerSoft = Color(0xFFFDECEB);

  // High-Contrast Primary Action Surface (Espresso Charcoal)
  static const Color ctaDark = Color(0xFF221D1A);
  static const Color ctaDarkInk = Color(0xFFFAF6F0);
}
