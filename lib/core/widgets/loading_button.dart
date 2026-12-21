import 'dart:math' as math;

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import '../theme/planora_colors.dart';
import '../theme/planora_tokens.dart';
import '../theme/planora_typography.dart';
import 'animated_navigation_arrow.dart';
import 'planora_button.dart';

/// Lifecycle states for an asynchronous [LoadingButton].
///
/// - [idle]: Default clickable (or disabled) state showing [label] and optional icon.
/// - [loading]: Async operation in progress; blocks duplicate taps, preserves
///   Planora's primary theme color & button dimensions, and smoothly fades to a
///   16–18px spinner + [loadingLabel].
/// - [success]: Async operation succeeded; smoothly fades to a check icon +
///   [successLabel] without altering button dimensions.
enum LoadingButtonState { idle, loading, success }

/// Reusable Planora asynchronous submit / save button implementing the
/// Button Loading Transition pattern:
/// - 200ms subtle fade [AnimatedSwitcher] (zero bounce, scale, or blur)
/// - Stable button width, height, border radius, and layout position across
///   idle / loading / success states (measured with [TextPainter] so zero
///   duplicate text nodes or hidden tickers are mounted)
/// - Blocks repeated taps while loading or showing success
/// - Respects system Reduce Motion (`MediaQuery.disableAnimationsOf`)
class LoadingButton extends StatelessWidget {
  const LoadingButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.state = LoadingButtonState.idle,
    this.loadingLabel,
    this.successLabel,
    this.variant = PlanoraButtonVariant.primary,
    this.icon,
    this.isSelected = false,
    this.hasError = false,
    this.fullWidth = false,
    this.compact = false,
    this.height,
    this.borderRadius,
    this.backgroundColor,
    this.foregroundColor,
    this.disabledBackgroundColor,
    this.disabledForegroundColor,
    this.lockWidthAcrossStates = true,
  });

  final String label;
  final VoidCallback? onPressed;
  final LoadingButtonState state;
  final String? loadingLabel;
  final String? successLabel;
  final PlanoraButtonVariant variant;
  final IconData? icon;
  final bool isSelected;
  final bool hasError;
  final bool fullWidth;
  final bool compact;
  final double? height;
  final BorderRadius? borderRadius;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final Color? disabledBackgroundColor;
  final Color? disabledForegroundColor;

  /// When true on non-[fullWidth] buttons, reserves enough width for [label],
  /// [loadingLabel], and [successLabel] so button width never jumps during
  /// state transitions.
  final bool lockWidthAcrossStates;

  bool get _isLoading => state == LoadingButtonState.loading;
  bool get _isSuccess => state == LoadingButtonState.success;
  bool get _isBusy => _isLoading || _isSuccess;

  String get _resolvedLoadingLabel {
    final custom = loadingLabel?.trim();
    if (custom != null && custom.isNotEmpty) return custom;
    final lower = label.trim().toLowerCase();
    if (lower.startsWith('save')) return 'Saving...';
    if (lower.startsWith('create') || lower.contains('create')) {
      return 'Creating...';
    }
    if (lower.startsWith('restore')) return 'Restoring...';
    if (lower.startsWith('sign in')) return 'Signing in...';
    if (lower.startsWith('sign out')) return 'Signing out...';
    if (lower.startsWith('join')) return 'Joining...';
    if (lower.startsWith('add')) return 'Adding...';
    if (lower.startsWith('extract')) return 'Extracting...';
    if (lower.startsWith('generate')) return 'Generating...';
    return 'Saving...';
  }

  String get _resolvedSuccessLabel {
    final custom = successLabel?.trim();
    if (custom != null && custom.isNotEmpty) return custom;
    final lower = label.trim().toLowerCase();
    if (lower.startsWith('create') || lower.contains('create')) {
      return 'Created!';
    }
    if (lower.startsWith('restore')) return 'Restored!';
    if (lower.startsWith('sign in')) return 'Signed in!';
    if (lower.startsWith('sign out')) return 'Signed out!';
    if (lower.startsWith('join')) return 'Joined!';
    if (lower.startsWith('add')) return 'Added!';
    if (lower.startsWith('extract')) return 'Extracted!';
    if (lower.startsWith('generate')) return 'Ready!';
    return 'Saved!';
  }

  double _computeStableMinWidth(
    BuildContext context,
    TextStyle textStyle,
    double iconSize,
    double spinnerSize,
  ) {
    final scaler = MediaQuery.textScalerOf(context);
    final dir = Directionality.of(context);
    double measure(String text) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: textStyle),
        maxLines: 1,
        textDirection: dir,
        textScaler: scaler,
      )..layout();
      return painter.width;
    }

    final idleW = measure(label) + (icon != null ? iconSize + 7 : 0);
    final loadW = measure(_resolvedLoadingLabel) + spinnerSize + 8;
    final succW = measure(_resolvedSuccessLabel) + spinnerSize + 6;
    final contentMax = math.max(idleW, math.max(loadW, succW));
    return contentMax + (compact ? 30.0 : 44.0);
  }

  @override
  Widget build(BuildContext context) {
    final isDisabled = onPressed == null && !_isBusy;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    Color bg;
    Color fg;
    Color border = Colors.transparent;

    if (hasError && !_isBusy) {
      bg = PlanoraColors.dangerSoft;
      fg = PlanoraColors.danger;
      border = PlanoraColors.danger;
    } else if (isSelected && !_isBusy) {
      bg = PlanoraColors.accentSoft;
      fg = PlanoraColors.accentInk;
      border = PlanoraColors.accent;
    } else {
      switch (variant) {
        case PlanoraButtonVariant.primary:
          bg = PlanoraColors.ctaDark;
          fg = PlanoraColors.ctaDarkInk;
        case PlanoraButtonVariant.accent:
          bg = PlanoraColors.accent;
          fg = Colors.white;
        case PlanoraButtonVariant.softAccent:
          bg = PlanoraColors.accentSoft;
          fg = PlanoraColors.accentInk;
          border = PlanoraColors.accentBorder;
        case PlanoraButtonVariant.secondary:
          bg = PlanoraColors.surface;
          fg = PlanoraColors.inkPrimary;
          border = PlanoraColors.borderStrong;
        case PlanoraButtonVariant.ghost:
          bg = Colors.transparent;
          fg = PlanoraColors.accentInk;
      }
    }

    if (backgroundColor != null) bg = backgroundColor!;
    if (foregroundColor != null) fg = foregroundColor!;

    final useExplicitDisabledColors =
        isDisabled &&
        (disabledBackgroundColor != null || disabledForegroundColor != null);
    if (useExplicitDisabledColors) {
      if (disabledBackgroundColor != null) bg = disabledBackgroundColor!;
      if (disabledForegroundColor != null) fg = disabledForegroundColor!;
    }

    final effectiveRadius =
        borderRadius ?? (compact ? PlanoraRadii.mdBorder : PlanoraRadii.pillBorder);
    final effectiveMinHeight = height ?? (compact ? 38.0 : 48.0);
    final fontSize = compact ? 12.5 : 14.0;
    final iconSize = compact ? 15.0 : 17.0;
    final spinnerSize = compact ? 16.0 : 18.0;
    final textStyle = PlanoraTypography.labelLarge.copyWith(
      color: fg,
      fontSize: fontSize,
    );

    final hasNavArrow =
        !_isBusy &&
        icon != null &&
        AnimatedNavigationArrow.isNavigationForwardIcon(icon!);

    final Widget activeChild = switch (state) {
      LoadingButtonState.loading => Row(
          key: const ValueKey('loading-btn-loading'),
          mainAxisSize: fullWidth ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              width: spinnerSize,
              height: spinnerSize,
              child: CircularProgressIndicator(
                strokeWidth: 2.0,
                valueColor: AlwaysStoppedAnimation<Color>(fg),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                _resolvedLoadingLabel,
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
                style: textStyle,
              ),
            ),
          ],
        ),
      LoadingButtonState.success => Row(
          key: const ValueKey('loading-btn-success'),
          mainAxisSize: fullWidth ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              LucideIcons.check,
              size: spinnerSize,
              color: fg,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                _resolvedSuccessLabel,
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
                style: textStyle,
              ),
            ),
          ],
        ),
      LoadingButtonState.idle => Row(
          key: const ValueKey('loading-btn-idle'),
          mainAxisSize: fullWidth ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null && !hasNavArrow) ...[
              Icon(icon, size: iconSize, color: fg),
              const SizedBox(width: 7),
            ],
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
                style: textStyle,
              ),
            ),
            if (hasNavArrow) ...[
              const SizedBox(width: 6),
              AnimatedNavigationArrow(
                icon: icon!,
                size: iconSize,
                color: fg,
                slideDistance: 4.5,
                enabled: !isDisabled,
              ),
            ],
          ],
        ),
    };

    final switcher = AnimatedSwitcher(
      duration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 200),
      reverseDuration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 160),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: child,
      ),
      child: activeChild,
    );

    final double computedMinWidth = (!fullWidth && lockWidthAcrossStates)
        ? _computeStableMinWidth(context, textStyle, iconSize, spinnerSize)
        : 0.0;

    final colorTransitionDuration = reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 200);

    Widget buildShell(double resolvedMinWidth) {
      return AnimatedOpacity(
        opacity: (isDisabled && !useExplicitDisabledColors) ? 0.48 : 1.0,
        duration: colorTransitionDuration,
        curve: Curves.easeOutCubic,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: effectiveMinHeight,
            maxHeight: height ?? double.infinity,
            minWidth: fullWidth ? double.infinity : resolvedMinWidth,
          ),
          child: Material(
            color: bg,
            animationDuration: colorTransitionDuration,
            shape: RoundedRectangleBorder(
              borderRadius: effectiveRadius,
              side: border == Colors.transparent
                  ? BorderSide.none
                  : BorderSide(
                      color: border,
                      width: isSelected || hasError
                          ? PlanoraStrokes.emphasis
                          : PlanoraStrokes.hairline,
                    ),
            ),
            child: InkWell(
              onTap: (isDisabled || _isBusy) ? null : onPressed,
              borderRadius: effectiveRadius,
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: compact ? 14 : 20,
                  vertical: height != null ? 0 : (compact ? 8 : 12),
                ),
                child: Center(
                  widthFactor: fullWidth ? null : 1.0,
                  heightFactor: height != null ? null : 1.0,
                  child: switcher,
                ),
              ),
            ),
          ),
        ),
      );
    }

    final Widget button = (!fullWidth && lockWidthAcrossStates)
        ? LayoutBuilder(
            builder: (context, constraints) {
              final safeMin = constraints.hasBoundedWidth
                  ? math.min(computedMinWidth, constraints.maxWidth)
                  : computedMinWidth;
              return buildShell(safeMin);
            },
          )
        : buildShell(0.0);

    if (!hasNavArrow) return button;
    return NavigationArrowInteraction(
      enabled: !isDisabled && !_isBusy,
      child: button,
    );
  }
}

/// Optional micro-beat to let the user glimpse the `Saved!` / `Created!` check
/// feedback after a real async operation succeeds, without delaying navigation.
/// Immediately returns with zero delay when Reduce Motion is enabled.
Future<void> showBriefButtonSuccessBeat(BuildContext context) async {
  if (!context.mounted) return;
  if (MediaQuery.disableAnimationsOf(context)) return;
  await Future<void>.delayed(const Duration(milliseconds: 180));
}
