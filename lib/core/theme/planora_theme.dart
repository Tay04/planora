import 'package:flutter/material.dart';
import 'planora_colors.dart';
import 'planora_tokens.dart';
import 'planora_typography.dart';

/// Builds the unified Material 3 theme configured with Planora A+B+D tokens.
abstract final class PlanoraTheme {
  static ThemeData light() {
    final textTheme = PlanoraTypography.buildTextTheme();
    const colorScheme = ColorScheme(
      brightness: Brightness.light,
      primary: PlanoraColors.accent,
      onPrimary: Colors.white,
      primaryContainer: PlanoraColors.accentSoft,
      onPrimaryContainer: PlanoraColors.accentInk,
      secondary: PlanoraColors.sage,
      onSecondary: Colors.white,
      secondaryContainer: PlanoraColors.sageSoft,
      onSecondaryContainer: PlanoraColors.sageInk,
      tertiary: PlanoraColors.lavender,
      onTertiary: Colors.white,
      tertiaryContainer: PlanoraColors.lavenderSoft,
      onTertiaryContainer: PlanoraColors.lavender,
      error: PlanoraColors.danger,
      onError: Colors.white,
      errorContainer: PlanoraColors.dangerSoft,
      onErrorContainer: PlanoraColors.danger,
      surface: PlanoraColors.surface,
      onSurface: PlanoraColors.inkPrimary,
      surfaceContainerHighest: PlanoraColors.surfaceSecondary,
      onSurfaceVariant: PlanoraColors.inkSecondary,
      outline: PlanoraColors.border,
      outlineVariant: PlanoraColors.borderStrong,
      shadow: Color(0x1F1F1916),
      scrim: Color(0x7A1F1916),
      inverseSurface: PlanoraColors.ctaDark,
      onInverseSurface: PlanoraColors.ctaDarkInk,
      inversePrimary: PlanoraColors.accentBorder,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: PlanoraColors.canvas,
      textTheme: textTheme,
      splashColor: PlanoraColors.accentSoft.withValues(alpha: 0.7),
      highlightColor: PlanoraColors.surfaceSecondary.withValues(alpha: 0.6),
      dividerTheme: const DividerThemeData(
        color: PlanoraColors.border,
        thickness: PlanoraStrokes.hairline,
        space: 1,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: PlanoraColors.canvas,
        foregroundColor: PlanoraColors.inkPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: PlanoraTypography.headlineMedium,
      ),
      cardTheme: const CardThemeData(
        color: PlanoraColors.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: PlanoraRadii.cardBorder,
          side: BorderSide(
            color: PlanoraColors.border,
            width: PlanoraStrokes.hairline,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: PlanoraColors.surfaceSecondary,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: PlanoraSpacing.md,
          vertical: PlanoraSpacing.sm,
        ),
        hintStyle: PlanoraTypography.bodySmall.copyWith(
          color: PlanoraColors.inkMuted,
        ),
        border: const OutlineInputBorder(
          borderRadius: PlanoraRadii.mdBorder,
          borderSide: BorderSide(color: PlanoraColors.border),
        ),
        enabledBorder: const OutlineInputBorder(
          borderRadius: PlanoraRadii.mdBorder,
          borderSide: BorderSide(color: PlanoraColors.border),
        ),
        focusedBorder: const OutlineInputBorder(
          borderRadius: PlanoraRadii.mdBorder,
          borderSide: BorderSide(
            color: PlanoraColors.accent,
            width: PlanoraStrokes.emphasis,
          ),
        ),
        errorBorder: const OutlineInputBorder(
          borderRadius: PlanoraRadii.mdBorder,
          borderSide: BorderSide(
            color: PlanoraColors.danger,
            width: PlanoraStrokes.emphasis,
          ),
        ),
        focusedErrorBorder: const OutlineInputBorder(
          borderRadius: PlanoraRadii.mdBorder,
          borderSide: BorderSide(
            color: PlanoraColors.danger,
            width: PlanoraStrokes.emphasis,
          ),
        ),
      ),
    );
  }
}
