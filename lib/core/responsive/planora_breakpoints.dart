import 'package:flutter/widgets.dart';
import '../theme/planora_tokens.dart';

/// Responsive layout breakpoints aligned with Material 3 & Planora Web spec.
enum PlanoraLayoutSize {
  /// Mobile phones (< 600 dp): Docked 4-tab bottom bar, single-column layout.
  compact,

  /// Tablets & foldables (600 - 1023 dp): Left NavigationRail, 2-column grids.
  medium,

  /// Desktop & Flutter Web (>= 1024 dp): Fixed 248dp sidebar + split-pane workspaces.
  expanded,
}

extension PlanoraBreakpointContext on BuildContext {
  double get viewportWidth => MediaQuery.sizeOf(this).width;

  PlanoraLayoutSize get layoutSize {
    final width = viewportWidth;
    if (width >= 1024) return PlanoraLayoutSize.expanded;
    if (width >= 600) return PlanoraLayoutSize.medium;
    return PlanoraLayoutSize.compact;
  }

  bool get isCompact => layoutSize == PlanoraLayoutSize.compact;
  bool get isMedium => layoutSize == PlanoraLayoutSize.medium;
  bool get isExpanded => layoutSize == PlanoraLayoutSize.expanded;

  double get horizontalPadding => switch (layoutSize) {
        PlanoraLayoutSize.compact => PlanoraSpacing.md,
        PlanoraLayoutSize.medium => PlanoraSpacing.xl,
        PlanoraLayoutSize.expanded => 28,
      };
}
