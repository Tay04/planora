import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';
import '../theme/planora_colors.dart';
import '../theme/planora_tokens.dart';
import '../theme/planora_typography.dart';

/// Descriptor for a single option inside [PlanoraSlidingTabs].
class PlanoraSlidingTabItem {
  const PlanoraSlidingTabItem({
    required this.label,
    this.icon,
    this.key,
  });

  final String label;
  final IconData? icon;
  final Key? key;
}

/// Unified single-select sliding tab / segmented control widget inspired by
/// transitions.dev's Tabs Sliding Transition.
///
/// Built strictly with Flutter's native animation primitives
/// ([AnimationController], [CurvedAnimation], [AnimatedBuilder],
/// [AnimatedDefaultTextStyle], and [TweenAnimationBuilder]) — zero external
/// dependencies, zero Riverpod coupling, zero bounce/blur.
///
/// Features:
/// - Smooth 280ms [Curves.easeOutCubic] horizontal slide + width morphing
///   between tabs of equal or variable widths.
/// - Safe mid-flight retargeting for rapid consecutive taps.
/// - Automatic horizontal centering via [Scrollable.ensureVisible] when
///   [scrollable] is true (e.g., Trip Day Tabs).
/// - Responsive re-measurement on viewport / keyboard / orientation resizes.
/// - Respects system Reduce Motion ([MediaQuery.disableAnimationsOf]).
/// - Optional nullable [selectedIndex] (e.g., toggleable Male / Female pills).
class PlanoraSlidingTabs extends StatefulWidget {
  const PlanoraSlidingTabs({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
    this.expand = true,
    this.scrollable = false,
    this.duration = defaultDuration,
    this.curve = defaultCurve,
    this.trackColor = PlanoraColors.surfaceSecondary,
    this.trackBorderColor = PlanoraColors.border,
    this.trackPadding = const EdgeInsets.all(4),
    this.trackBorderRadius = PlanoraRadii.pillBorder,
    this.trackBoxShadow,
    this.indicatorColor = PlanoraColors.accent,
    this.indicatorBorderColor,
    this.indicatorBorderRadius = PlanoraRadii.pillBorder,
    this.indicatorBoxShadow,
    this.activeTextColor = Colors.white,
    this.inactiveTextColor = PlanoraColors.inkSecondary,
    this.tabPadding = const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    this.tabSpacing = 4,
    this.textStyle,
    this.iconSize = 14,
    this.iconSpacing = 5,
    this.scrollPadding = EdgeInsets.zero,
    this.indicatorKey,
  });

  static const Duration defaultDuration = Duration(milliseconds: 280);
  static const Curve defaultCurve = Curves.easeOutCubic;

  final List<PlanoraSlidingTabItem> items;
  final int? selectedIndex;
  final ValueChanged<int> onSelected;

  /// When `true`, tabs divide the available track width equally (`Expanded`).
  /// When `false`, each tab sizes to its intrinsic content width and the
  /// sliding indicator smoothly morphs both position and width.
  final bool expand;

  /// When `true` (and `expand` is `false`), wraps the tab strip in a horizontal
  /// [SingleChildScrollView] and automatically scrolls the active tab into view.
  final bool scrollable;

  final Duration duration;
  final Curve curve;

  final Color trackColor;
  final Color? trackBorderColor;
  final EdgeInsetsGeometry trackPadding;
  final BorderRadius trackBorderRadius;
  final List<BoxShadow>? trackBoxShadow;

  final Color indicatorColor;
  final Color? indicatorBorderColor;
  final BorderRadius indicatorBorderRadius;
  final List<BoxShadow>? indicatorBoxShadow;

  final Color activeTextColor;
  final Color inactiveTextColor;

  final EdgeInsetsGeometry tabPadding;
  final double tabSpacing;
  final TextStyle? textStyle;
  final double iconSize;
  final double iconSpacing;
  final EdgeInsetsGeometry scrollPadding;
  final Key? indicatorKey;

  @override
  State<PlanoraSlidingTabs> createState() => _PlanoraSlidingTabsState();
}

class _PlanoraSlidingTabsState extends State<PlanoraSlidingTabs>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _controller;
  late CurvedAnimation _curvedAnimation;

  final GlobalKey _stackKey = GlobalKey();
  final List<GlobalKey> _itemKeys = <GlobalKey>[];
  final ScrollController _scrollController = ScrollController();

  double _fromLeft = 0;
  double _fromWidth = 0;
  double _toLeft = 0;
  double _toWidth = 0;
  bool _hasMeasured = false;
  double? _lastTrackMaxWidth;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
      value: 1.0,
    );
    _curvedAnimation = CurvedAnimation(
      parent: _controller,
      curve: widget.curve,
    );
    _syncItemKeys();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _measureAndSnap(scrollIntoView: widget.scrollable);
    });
  }

  @override
  void didChangeMetrics() {
    // Re-align indicator smoothly after iOS Safari keyboard or viewport resize.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _measureAndSnap(scrollIntoView: false);
    });
  }

  void _syncItemKeys() {
    while (_itemKeys.length < widget.items.length) {
      _itemKeys.add(GlobalKey());
    }
    if (_itemKeys.length > widget.items.length) {
      _itemKeys.removeRange(widget.items.length, _itemKeys.length);
    }
  }

  double get _currentLeft =>
      lerpDouble(_fromLeft, _toLeft, _curvedAnimation.value) ?? _toLeft;

  double get _currentWidth =>
      lerpDouble(_fromWidth, _toWidth, _curvedAnimation.value) ?? _toWidth;

  ({double left, double width})? _measureTab(int index) {
    if (index < 0 || index >= _itemKeys.length) return null;
    final stackCtx = _stackKey.currentContext;
    final tabCtx = _itemKeys[index].currentContext;
    if (stackCtx == null || tabCtx == null) return null;
    final stackRender = stackCtx.findRenderObject();
    final tabRender = tabCtx.findRenderObject();
    if (stackRender is! RenderBox ||
        tabRender is! RenderBox ||
        !stackRender.hasSize ||
        !tabRender.hasSize) {
      return null;
    }
    final offset = tabRender.localToGlobal(Offset.zero, ancestor: stackRender);
    return (left: offset.dx, width: tabRender.size.width);
  }

  void _scrollTabIntoView(int index, {required bool reduceMotion}) {
    if (!widget.scrollable ||
        widget.expand ||
        !_scrollController.hasClients ||
        index < 0 ||
        index >= _itemKeys.length) {
      return;
    }
    final position = _scrollController.position;
    if (position.maxScrollExtent <= 0) return;
    final rect = _measureTab(index);
    if (rect == null) return;

    final dir = Directionality.of(context);
    final trackLeftPad = widget.trackPadding.resolve(dir).left;
    final scrollLeftPad = widget.scrollPadding.resolve(dir).left;
    final tabCenterX =
        scrollLeftPad + trackLeftPad + rect.left + (rect.width / 2);
    final targetOffset = (tabCenterX - position.viewportDimension / 2)
        .clamp(0.0, position.maxScrollExtent);

    if ((targetOffset - position.pixels).abs() < 1.0) return;
    if (reduceMotion) {
      _scrollController.jumpTo(targetOffset);
    } else {
      _scrollController.animateTo(
        targetOffset,
        duration: widget.duration,
        curve: widget.curve,
      );
    }
  }

  void _measureAndSnap({required bool scrollIntoView}) {
    final idx = widget.selectedIndex;
    if (idx == null || idx < 0 || idx >= widget.items.length) return;
    final rect = _measureTab(idx);
    if (rect == null) return;
    final changed = !_hasMeasured ||
        (rect.left - _toLeft).abs() > 0.25 ||
        (rect.width - _toWidth).abs() > 0.25;
    if (changed) {
      setState(() {
        _fromLeft = rect.left;
        _fromWidth = rect.width;
        _toLeft = rect.left;
        _toWidth = rect.width;
        _hasMeasured = true;
      });
      _controller.value = 1.0;
    }
    if (scrollIntoView && mounted) {
      final reduceMotion = MediaQuery.disableAnimationsOf(context);
      _scrollTabIntoView(idx, reduceMotion: reduceMotion);
    }
  }

  void _animateToIndex(int index, {required bool fromNull}) {
    if (!mounted) return;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final rect = _measureTab(index);
    if (rect == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _animateToIndex(index, fromNull: fromNull);
      });
      return;
    }

    if (reduceMotion || fromNull || !_hasMeasured) {
      setState(() {
        _fromLeft = rect.left;
        _fromWidth = rect.width;
        _toLeft = rect.left;
        _toWidth = rect.width;
        _hasMeasured = true;
      });
      _controller.value = 1.0;
    } else {
      // Capture in-flight interpolated geometry so rapid consecutive taps
      // seamlessly redirect without any jump or stutter.
      final startLeft = _currentLeft;
      final startWidth = _currentWidth;
      setState(() {
        _fromLeft = startLeft;
        _fromWidth = startWidth;
        _toLeft = rect.left;
        _toWidth = rect.width;
        _hasMeasured = true;
      });
      _controller.forward(from: 0.0);
    }

    if (widget.scrollable) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _scrollTabIntoView(index, reduceMotion: reduceMotion);
      });
    }
  }

  bool _labelsChanged(
    List<PlanoraSlidingTabItem> prev,
    List<PlanoraSlidingTabItem> next,
  ) {
    if (prev.length != next.length) return true;
    for (int i = 0; i < prev.length; i++) {
      if (prev[i].label != next[i].label || prev[i].icon != next[i].icon) {
        return true;
      }
    }
    return false;
  }

  @override
  void didUpdateWidget(covariant PlanoraSlidingTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.duration != oldWidget.duration) {
      _controller.duration = widget.duration;
    }
    if (widget.curve != oldWidget.curve) {
      _curvedAnimation.dispose();
      _curvedAnimation = CurvedAnimation(
        parent: _controller,
        curve: widget.curve,
      );
    }

    final itemsChanged = _labelsChanged(oldWidget.items, widget.items);
    if (itemsChanged) {
      _syncItemKeys();
    }

    final selectionChanged = widget.selectedIndex != oldWidget.selectedIndex;
    if (selectionChanged) {
      final nextIdx = widget.selectedIndex;
      if (nextIdx != null && nextIdx >= 0 && nextIdx < widget.items.length) {
        final fromNull = oldWidget.selectedIndex == null;
        if (itemsChanged) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _animateToIndex(nextIdx, fromNull: fromNull);
          });
        } else {
          _animateToIndex(nextIdx, fromNull: fromNull);
        }
      }
    } else if (itemsChanged) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _measureAndSnap(scrollIntoView: false);
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scrollController.dispose();
    _curvedAnimation.dispose();
    _controller.dispose();
    super.dispose();
  }

  Widget _buildTabSlot(
    BuildContext context, {
    required int index,
    required PlanoraSlidingTabItem item,
    required bool isSelected,
    required bool reduceMotion,
    required bool usePreMeasureFallbackBg,
  }) {
    final targetColor =
        isSelected ? widget.activeTextColor : widget.inactiveTextColor;
    final baseStyle = (widget.textStyle ??
            PlanoraTypography.labelLarge.copyWith(fontSize: 13))
        .copyWith(color: targetColor);
    final animDuration = reduceMotion ? Duration.zero : widget.duration;

    final tabWidget = Container(
      key: _itemKeys[index],
      decoration: usePreMeasureFallbackBg && isSelected
          ? BoxDecoration(
              color: widget.indicatorColor,
              borderRadius: widget.indicatorBorderRadius,
              border: widget.indicatorBorderColor != null
                  ? Border.all(color: widget.indicatorBorderColor!)
                  : null,
              boxShadow: widget.indicatorBoxShadow,
            )
          : null,
      child: Semantics(
        button: true,
        selected: isSelected,
        label: item.label,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: item.key,
            borderRadius: widget.indicatorBorderRadius,
            splashColor: widget.indicatorColor.withValues(alpha: 0.12),
            highlightColor: Colors.transparent,
            onTap: () => widget.onSelected(index),
            child: Padding(
              padding: widget.tabPadding,
              child: Row(
                mainAxisSize:
                    widget.expand ? MainAxisSize.max : MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (item.icon != null) ...[
                    TweenAnimationBuilder<Color?>(
                      tween: ColorTween(end: targetColor),
                      duration: animDuration,
                      curve: widget.curve,
                      builder: (_, color, _) => Icon(
                        item.icon,
                        size: widget.iconSize,
                        color: color ?? targetColor,
                      ),
                    ),
                    SizedBox(width: widget.iconSpacing),
                  ],
                  Flexible(
                    child: AnimatedDefaultTextStyle(
                      duration: animDuration,
                      curve: widget.curve,
                      style: baseStyle,
                      child: Text(
                        item.label,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    if (widget.expand) {
      return Expanded(child: tabWidget);
    }
    return tabWidget;
  }

  Widget _buildTrackContent(BuildContext context, {required bool reduceMotion}) {
    final hasSelection = widget.selectedIndex != null &&
        widget.selectedIndex! >= 0 &&
        widget.selectedIndex! < widget.items.length;
    final showIndicator = hasSelection && _hasMeasured;
    final usePreMeasureFallback = hasSelection && !_hasMeasured;

    final rowChildren = <Widget>[];
    for (int i = 0; i < widget.items.length; i++) {
      if (i > 0 && widget.tabSpacing > 0) {
        rowChildren.add(SizedBox(width: widget.tabSpacing));
      }
      rowChildren.add(
        _buildTabSlot(
          context,
          index: i,
          item: widget.items[i],
          isSelected: widget.selectedIndex == i,
          reduceMotion: reduceMotion,
          usePreMeasureFallbackBg: usePreMeasureFallback,
        ),
      );
    }

    return Container(
      padding: widget.trackPadding,
      decoration: BoxDecoration(
        color: widget.trackColor,
        borderRadius: widget.trackBorderRadius,
        border: widget.trackBorderColor != null
            ? Border.all(color: widget.trackBorderColor!)
            : null,
        boxShadow: widget.trackBoxShadow,
      ),
      child: Stack(
        key: _stackKey,
        clipBehavior: Clip.none,
        children: [
          if (_hasMeasured)
            AnimatedBuilder(
              animation: _curvedAnimation,
              builder: (_, _) {
                final left = _currentLeft;
                final width = _currentWidth;
                return Positioned(
                  left: left,
                  top: 0,
                  bottom: 0,
                  width: width > 0 ? width : 0,
                  child: IgnorePointer(
                    child: AnimatedOpacity(
                      key: widget.indicatorKey ??
                          const ValueKey('planora-sliding-tabs-indicator'),
                      opacity: showIndicator ? 1.0 : 0.0,
                      duration: reduceMotion
                          ? Duration.zero
                          : const Duration(milliseconds: 160),
                      curve: Curves.easeOut,
                      child: Container(
                        decoration: BoxDecoration(
                          color: widget.indicatorColor,
                          borderRadius: widget.indicatorBorderRadius,
                          border: widget.indicatorBorderColor != null
                              ? Border.all(color: widget.indicatorBorderColor!)
                              : null,
                          boxShadow: widget.indicatorBoxShadow,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          Row(
            mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
            children: rowChildren,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return const SizedBox.shrink();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth;
        if (_lastTrackMaxWidth != null &&
            (maxW - _lastTrackMaxWidth!).abs() > 0.5) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _measureAndSnap(scrollIntoView: false);
          });
        }
        _lastTrackMaxWidth = maxW;

        final track = _buildTrackContent(context, reduceMotion: reduceMotion);
        if (widget.scrollable && !widget.expand) {
          return SingleChildScrollView(
            controller: _scrollController,
            scrollDirection: Axis.horizontal,
            padding: widget.scrollPadding,
            child: track,
          );
        }
        return track;
      },
    );
  }
}
