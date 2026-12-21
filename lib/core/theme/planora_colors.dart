import 'package:material_ui/material_ui.dart';

/// Immutable color tokens aligned with the Planora UI Design System:
/// airy sky-tinted canvas, crisp white cards, ocean travel blue primary CTAs,
/// and soft pastel semantic surfaces (sky, mint, warm cream, lavender, coral).
abstract final class PlanoraColors {
  // Surfaces & Backgrounds (Airy Sky White & Crisp Cards)
  static const Color canvas = Color(0xFFF6FAFD);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceSecondary = Color(0xFFF1F6FA);
  static const Color surfaceTertiary = Color(0xFFE3EDF6);

  // Borders & Hairlines
  static const Color border = Color(0xFFE1EBF3);
  static const Color borderStrong = Color(0xFFC8D8E6);

  // Slate Navy Ink Hierarchy
  static const Color inkPrimary = Color(0xFF1B2B3A);
  static const Color inkSecondary = Color(0xFF5A6E82);
  static const Color inkMuted = Color(0xFF7B8E9F);

  // Primary Brand Accent (Ocean Travel Blue)
  static const Color accent = Color(0xFF286EA8);
  static const Color accentInk = Color(0xFF1E5A8D);
  static const Color accentSoft = Color(0xFFE5F2FC);
  static const Color accentBorder = Color(0xFFBBD9F2);

  // Secondary Semantic Accent (Fresh Mint Green)
  static const Color sage = Color(0xFF2F855A);
  static const Color sageInk = Color(0xFF246947);
  static const Color sageSoft = Color(0xFFE8F6EE);

  // Supporting Soft Pastel Accents
  static const Color lavender = Color(0xFF6B58A6);
  static const Color lavenderSoft = Color(0xFFF0ECFA);
  static const Color ochre = Color(0xFFD68924);
  static const Color ochreInk = Color(0xFF9C5F11);
  static const Color ochreSoft = Color(0xFFFFF3DD);

  // Warm Coral / Error & Destructive
  static const Color coral = Color(0xFFDF6A50);
  static const Color coralSoft = Color(0xFFFCECE7);
  static const Color danger = Color(0xFFC9443E);
  static const Color dangerSoft = Color(0xFFFDECEB);

  // Primary Action Surface (Planora Ocean Travel Blue)
  static const Color ctaDark = Color(0xFF286EA8);
  static const Color ctaDarkInk = Color(0xFFFFFFFF);
}
