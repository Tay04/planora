import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import '../theme/planora_colors.dart';
import '../theme/planora_tokens.dart';
import '../theme/planora_typography.dart';

/// Single selectable option inside [PlanoraMenuDropdown].
class PlanoraMenuDropdownItem<T> {
  const PlanoraMenuDropdownItem({
    required this.value,
    required this.label,
    this.subtitle,
    this.icon,
    this.itemKey,
  });

  final T value;
  final String label;
  final String? subtitle;
  final IconData? icon;
  final Key? itemKey;
}

/// Reusable animated menu dropdown inspired by Transitions.dev — Menu Dropdown:
/// - **Open Duration**: 250ms (`Cubic(0.22, 1.0, 0.36, 1.0)`)
/// - **Close Duration**: 150ms (`Cubic(0.22, 1.0, 0.36, 1.0)`)
/// - **Scale**: 0.97 -> 1.00 on open; 1.00 -> 0.99 on close
/// - **Origin-aware expansion**: anchors cleanly to the trigger edge (flips
///   upward automatically if near the bottom of the viewport) with a subtle
///   4px vertical glide and opacity fade.
/// - **Reduce Motion**: switches immediately with zero motion when enabled.
class PlanoraMenuDropdown<T> extends StatefulWidget {
  const PlanoraMenuDropdown({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.enabled = true,
    this.menuMinWidth = 148,
    this.menuMaxWidth = 220,
    this.menuMaxHeight,
    this.menuAlignRight = true,
    this.triggerBackgroundColor = PlanoraColors.surfaceSecondary,
    this.triggerBorderColor = PlanoraColors.border,
    this.triggerTextStyle,
    this.triggerIconColor = PlanoraColors.inkSecondary,
    this.triggerPadding = const EdgeInsets.symmetric(
      horizontal: 10,
      vertical: 6,
    ),
    this.triggerBorderRadius = PlanoraRadii.pillBorder,
    this.selectedItemBackgroundColor = PlanoraColors.accentSoft,
    this.selectedItemTextColor = PlanoraColors.accentInk,
    this.tooltip,
    this.menuKey,
  });

  /// Canonical Transitions.dev Menu Dropdown motion tokens.
  static const Duration openDuration = Duration(milliseconds: 250);
  static const Duration closeDuration = Duration(milliseconds: 150);
  static const Curve motionCurve = Cubic(0.22, 1.0, 0.36, 1.0);
  static const double openStartScale = 0.97;
  static const double closeEndScale = 0.99;
  static const double verticalTravelPx = 4.0;

  final T value;
  final List<PlanoraMenuDropdownItem<T>> items;
  final ValueChanged<T> onChanged;
  final bool enabled;
  final double menuMinWidth;
  final double menuMaxWidth;
  final double? menuMaxHeight;
  final bool menuAlignRight;
  final Color triggerBackgroundColor;
  final Color? triggerBorderColor;
  final TextStyle? triggerTextStyle;
  final Color triggerIconColor;
  final EdgeInsetsGeometry triggerPadding;
  final BorderRadius triggerBorderRadius;
  final Color selectedItemBackgroundColor;
  final Color selectedItemTextColor;
  final String? tooltip;
  final Key? menuKey;

  @override
  State<PlanoraMenuDropdown<T>> createState() => _PlanoraMenuDropdownState<T>();
}

class _PlanoraMenuDropdownState<T> extends State<PlanoraMenuDropdown<T>>
    with SingleTickerProviderStateMixin {
  final GlobalKey _triggerKey = GlobalKey();
  late final AnimationController _controller;
  OverlayEntry? _overlayEntry;
  bool _isOpen = false;
  bool _isClosing = false;
  bool _openAbove = false;
  Rect _triggerRect = Rect.zero;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: PlanoraMenuDropdown.openDuration,
      reverseDuration: PlanoraMenuDropdown.closeDuration,
    );
  }

  @override
  void dispose() {
    _removeOverlayImmediate();
    _controller.dispose();
    super.dispose();
  }

  void _removeOverlayImmediate() {
    _overlayEntry?.remove();
    _overlayEntry = null;
    _isOpen = false;
    _isClosing = false;
  }

  bool get _reduceMotion =>
      mounted && MediaQuery.disableAnimationsOf(context);

  void _toggleMenu() {
    if (!widget.enabled || widget.items.isEmpty) return;
    if (_isOpen && !_isClosing) {
      _closeMenu();
    } else {
      _openMenu();
    }
  }

  void _openMenu() {
    if (!mounted) return;
    final renderBox =
        _triggerKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox == null || !renderBox.hasSize) return;

    final overlay = Overlay.of(context, rootOverlay: true);
    final overlayBox = overlay.context.findRenderObject() as RenderBox?;
    final topLeft = renderBox.localToGlobal(
      Offset.zero,
      ancestor: overlayBox,
    );
    final size = renderBox.size;
    _triggerRect = topLeft & size;

    final screenSize = overlayBox?.size ?? MediaQuery.sizeOf(context);
    final estimatedHeight = ((widget.items.length * 44.0) + 16.0).clamp(
      60.0,
      widget.menuMaxHeight ?? (screenSize.height * 0.44).clamp(180.0, 360.0),
    );
    final spaceBelow = screenSize.height - _triggerRect.bottom - 16.0;
    final spaceAbove = _triggerRect.top - 16.0;
    _openAbove = spaceBelow < estimatedHeight && spaceAbove > spaceBelow;

    _removeOverlayImmediate();
    _isOpen = true;
    _isClosing = false;

    final reduceMotion = _reduceMotion;
    _controller.duration = reduceMotion
        ? Duration.zero
        : PlanoraMenuDropdown.openDuration;
    _controller.reverseDuration = reduceMotion
        ? Duration.zero
        : PlanoraMenuDropdown.closeDuration;

    _overlayEntry = OverlayEntry(
      builder: (overlayContext) => _PlanoraMenuDropdownOverlay<T>(
        menuKey: widget.menuKey,
        controller: _controller,
        triggerRect: _triggerRect,
        openAbove: _openAbove,
        alignRight: widget.menuAlignRight,
        minWidth: widget.menuMinWidth,
        maxWidth: widget.menuMaxWidth,
        maxHeight: widget.menuMaxHeight,
        items: widget.items,
        selectedValue: widget.value,
        selectedBackgroundColor: widget.selectedItemBackgroundColor,
        selectedTextColor: widget.selectedItemTextColor,
        isClosing: () => _isClosing,
        onDismiss: _closeMenu,
        onSelect: _handleSelect,
      ),
    );
    overlay.insert(_overlayEntry!);
    setState(() {});
    _controller.forward(from: 0.0);
  }

  Future<void> _closeMenu() async {
    if (!_isOpen || _isClosing) return;
    _isClosing = true;
    _overlayEntry?.markNeedsBuild();
    if (mounted) setState(() {});

    final reduceMotion = _reduceMotion;
    _controller.reverseDuration = reduceMotion
        ? Duration.zero
        : PlanoraMenuDropdown.closeDuration;

    try {
      await _controller.reverse();
    } catch (_) {
      // Safe no-op if disposed mid-animation.
    }

    if (!mounted) {
      _removeOverlayImmediate();
      return;
    }
    _removeOverlayImmediate();
    setState(() {});
  }

  Future<void> _handleSelect(T nextValue) async {
    await _closeMenu();
    if (!mounted) return;
    widget.onChanged(nextValue);
  }

  @override
  Widget build(BuildContext context) {
    final activeItem = widget.items.firstWhere(
      (item) => item.value == widget.value,
      orElse: () => widget.items.first,
    );

    final effectiveTextStyle = widget.triggerTextStyle ??
        PlanoraTypography.bodySmall.copyWith(
          color: PlanoraColors.inkPrimary,
          fontWeight: FontWeight.w600,
        );

    final trigger = Material(
      color: Colors.transparent,
      child: InkWell(
        key: _triggerKey,
        borderRadius: widget.triggerBorderRadius,
        onTap: widget.enabled ? _toggleMenu : null,
        child: AnimatedContainer(
          duration: _reduceMotion
              ? Duration.zero
              : PlanoraMenuDropdown.closeDuration,
          curve: PlanoraMenuDropdown.motionCurve,
          padding: widget.triggerPadding,
          decoration: BoxDecoration(
            color: widget.triggerBackgroundColor,
            borderRadius: widget.triggerBorderRadius,
            border: widget.triggerBorderColor != null
                ? Border.all(
                    color: _isOpen && !_isClosing
                        ? PlanoraColors.accent
                        : widget.triggerBorderColor!,
                  )
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(activeItem.label, style: effectiveTextStyle),
              const SizedBox(width: 4),
              AnimatedBuilder(
                animation: _controller,
                builder: (context, child) {
                  final curved = PlanoraMenuDropdown.motionCurve.transform(
                    _controller.value.clamp(0.0, 1.0),
                  );
                  return Transform.rotate(
                    angle: curved * 3.1415926535,
                    child: child,
                  );
                },
                child: Icon(
                  LucideIcons.chevronDown,
                  size: 14,
                  color: widget.triggerIconColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (widget.tooltip != null && widget.tooltip!.isNotEmpty) {
      return Tooltip(message: widget.tooltip!, child: trigger);
    }
    return trigger;
  }
}

class _PlanoraMenuDropdownOverlay<T> extends StatelessWidget {
  const _PlanoraMenuDropdownOverlay({
    required this.controller,
    required this.triggerRect,
    required this.openAbove,
    required this.alignRight,
    required this.minWidth,
    required this.maxWidth,
    required this.items,
    required this.selectedValue,
    required this.selectedBackgroundColor,
    required this.selectedTextColor,
    required this.isClosing,
    required this.onDismiss,
    required this.onSelect,
    this.maxHeight,
    this.menuKey,
  });

  final Key? menuKey;
  final AnimationController controller;
  final Rect triggerRect;
  final bool openAbove;
  final bool alignRight;
  final double minWidth;
  final double maxWidth;
  final double? maxHeight;
  final List<PlanoraMenuDropdownItem<T>> items;
  final T selectedValue;
  final Color selectedBackgroundColor;
  final Color selectedTextColor;
  final bool Function() isClosing;
  final VoidCallback onDismiss;
  final ValueChanged<T> onSelect;

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.sizeOf(context);
    const screenMargin = 12.0;
    const gap = 6.0;

    final menuWidth = minWidth
        .clamp(120.0, (screenSize.width - screenMargin * 2).clamp(120.0, maxWidth));

    double left = alignRight
        ? (triggerRect.right - menuWidth)
        : triggerRect.left;
    left = left.clamp(
      screenMargin,
      (screenSize.width - menuWidth - screenMargin).clamp(
        screenMargin,
        screenSize.width,
      ),
    );

    final Alignment originAlignment;
    if (openAbove) {
      originAlignment =
          alignRight ? Alignment.bottomRight : Alignment.bottomLeft;
    } else {
      originAlignment = alignRight ? Alignment.topRight : Alignment.topLeft;
    }

    final double? top = openAbove ? null : (triggerRect.bottom + gap);
    final double? bottom =
        openAbove ? (screenSize.height - triggerRect.top + gap) : null;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): onDismiss,
      },
      child: Stack(
        children: [
          // Full-screen barrier dismissing on outside tap.
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: onDismiss,
              child: const SizedBox.expand(),
            ),
          ),
          Positioned(
            left: left,
            top: top,
            bottom: bottom,
            width: menuWidth,
            child: AnimatedBuilder(
              animation: controller,
              builder: (context, child) {
                final raw = controller.value.clamp(0.0, 1.0);
                final closing = isClosing();
                final eased = PlanoraMenuDropdown.motionCurve.transform(raw);

                // Transitions.dev Menu Dropdown exact scale tokens:
                // Open: 0.97 -> 1.00 over 250ms
                // Close: 1.00 -> 0.99 over 150ms
                final startScale = closing
                    ? PlanoraMenuDropdown.closeEndScale
                    : PlanoraMenuDropdown.openStartScale;
                final scale = startScale + (1.0 - startScale) * eased;

                final travelDir = openAbove ? 1.0 : -1.0;
                final translateY =
                    travelDir * PlanoraMenuDropdown.verticalTravelPx * (1.0 - eased);

                return Opacity(
                  opacity: eased.clamp(0.0, 1.0),
                  child: Transform.translate(
                    offset: Offset(0, translateY),
                    child: Transform.scale(
                      scale: scale,
                      alignment: originAlignment,
                      child: child,
                    ),
                  ),
                );
              },
              child: Material(
                key: menuKey ?? const ValueKey('planora-menu-dropdown-surface'),
                color: PlanoraColors.surface,
                elevation: 0,
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  decoration: BoxDecoration(
                    color: PlanoraColors.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: PlanoraColors.border),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x1F1B2B3A),
                        blurRadius: 20,
                        offset: Offset(0, 8),
                      ),
                      BoxShadow(
                        color: Color(0x0A1B2B3A),
                        blurRadius: 4,
                        offset: Offset(0, 1),
                      ),
                    ],
                  ),
                  padding: const EdgeInsets.all(6),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: maxHeight ??
                          (screenSize.height * 0.44).clamp(180.0, 360.0),
                    ),
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: items.map((item) {
                          final isSelected = item.value == selectedValue;
                          return _PlanoraMenuOptionTile(
                            key: item.itemKey,
                            label: item.label,
                            subtitle: item.subtitle,
                            icon: item.icon,
                            isSelected: isSelected,
                            selectedBackgroundColor: selectedBackgroundColor,
                            selectedTextColor: selectedTextColor,
                            onTap: () => onSelect(item.value),
                          );
                        }).toList(),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PlanoraMenuOptionTile extends StatefulWidget {
  const _PlanoraMenuOptionTile({
    super.key,
    required this.label,
    required this.isSelected,
    required this.selectedBackgroundColor,
    required this.selectedTextColor,
    required this.onTap,
    this.subtitle,
    this.icon,
  });

  final String label;
  final String? subtitle;
  final IconData? icon;
  final bool isSelected;
  final Color selectedBackgroundColor;
  final Color selectedTextColor;
  final VoidCallback onTap;

  @override
  State<_PlanoraMenuOptionTile> createState() => _PlanoraMenuOptionTileState();
}

class _PlanoraMenuOptionTileState extends State<_PlanoraMenuOptionTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final bgColor = widget.isSelected
        ? widget.selectedBackgroundColor
        : (_hovered ? PlanoraColors.surfaceSecondary : Colors.transparent);
    final fgColor = widget.isSelected
        ? widget.selectedTextColor
        : PlanoraColors.inkPrimary;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Material(
        color: bgColor,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: widget.onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            child: Row(
              children: [
                if (widget.icon != null) ...[
                  Icon(widget.icon, size: 15, color: fgColor),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PlanoraTypography.labelLarge.copyWith(
                          fontSize: 13,
                          color: fgColor,
                          fontWeight: widget.isSelected
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                      if (widget.subtitle != null) ...[
                        const SizedBox(height: 1),
                        Text(
                          widget.subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PlanoraTypography.bodySmall.copyWith(
                            fontSize: 11,
                            color: PlanoraColors.inkMuted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (widget.isSelected) ...[
                  const SizedBox(width: 8),
                  Icon(
                    LucideIcons.check,
                    size: 14,
                    color: widget.selectedTextColor,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
