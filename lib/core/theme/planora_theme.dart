import 'package:material_ui/material_ui.dart';
import 'planora_colors.dart';
import 'planora_page_transitions.dart';
import 'planora_tokens.dart';
import 'planora_typography.dart';

export 'planora_page_transitions.dart';

/// Builds the unified Material 3 theme configured with the Planora UI tokens.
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
      shadow: Color(0x181B2B3A),
      scrim: Color(0x661B2B3A),
      inverseSurface: PlanoraColors.inkPrimary,
      onInverseSurface: PlanoraColors.surface,
      inversePrimary: PlanoraColors.accentBorder,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: PlanoraColors.canvas,
      textTheme: textTheme,
      // Globally apply Planora's 300ms iOS-style Parallax Screen Transition
      // (100% opaque, Ease Out Cubic, no Fade/Blur/Scale, no swipe-back gesture)
      // identically across Android, iOS, and Web while leaving Bottom Navigation
      // and Bottom Sheets untouched.
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: PlanoraParallaxPageTransitionsBuilder(),
          TargetPlatform.iOS: PlanoraParallaxPageTransitionsBuilder(),
          TargetPlatform.macOS: PlanoraParallaxPageTransitionsBuilder(),
          TargetPlatform.windows: PlanoraParallaxPageTransitionsBuilder(),
          TargetPlatform.linux: PlanoraParallaxPageTransitionsBuilder(),
          TargetPlatform.fuchsia: PlanoraParallaxPageTransitionsBuilder(),
        },
      ),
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
      dialogTheme: const DialogThemeData(
        backgroundColor: PlanoraColors.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(24)),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: PlanoraColors.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: PlanoraRadii.sheetBorder,
        ),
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
          vertical: 14,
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
