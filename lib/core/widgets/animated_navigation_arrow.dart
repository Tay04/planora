import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Shared hover & tap interaction scope for navigation cards, list tiles, and
/// buttons that contain an [AnimatedNavigationArrow].
///
/// Tracks desktop pointer hover via [MouseRegion] and mobile touch press via a
/// translucent [Listener] across the **entire** clickable widget so:
/// - Hovering anywhere on the card/tile/button glides the arrow right.
/// - Touching down briefly nudges the arrow right and releases smoothly without
///   competing with [InkWell]/[GestureDetector] or delaying navigation.
/// - Dragging to scroll cancels the tap nudge cleanly.
/// - Disabled widgets (`enabled: false`) never activate arrow motion.
class NavigationArrowInteraction extends StatefulWidget {
  const NavigationArrowInteraction({
    super.key,
    required this.child,
    this.enabled = true,
  });

  final Widget child;
  final bool enabled;

  /// Returns whether the nearest ancestor [NavigationArrowInteraction] is
  /// currently hovered or pressed.
  static bool isActiveOf(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<_NavigationArrowScope>();
    return scope?.notifier?.value ?? false;
  }

  @override
  State<NavigationArrowInteraction> createState() =>
      _NavigationArrowInteractionState();
}

class _NavigationArrowInteractionState
    extends State<NavigationArrowInteraction> {
  final ValueNotifier<bool> _active = ValueNotifier<bool>(false);
  bool _hovered = false;
  bool _pressed = false;
  Offset? _pointerDownPosition;

  void _sync() {
    final next = widget.enabled && (_hovered || _pressed);
    if (_active.value != next) {
      _active.value = next;
    }
  }

  @override
  void didUpdateWidget(covariant NavigationArrowInteraction oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && (_hovered || _pressed || _active.value)) {
      _hovered = false;
      _pressed = false;
      _pointerDownPosition = null;
      _active.value = false;
    }
  }

  @override
  void dispose() {
    _active.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _NavigationArrowScope(
      notifier: _active,
      child: MouseRegion(
        opaque: false,
        onEnter: (_) {
          if (!widget.enabled) return;
          _hovered = true;
          _sync();
        },
        onExit: (_) {
          _hovered = false;
          _sync();
        },
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (event) {
            if (!widget.enabled) return;
            _pointerDownPosition = event.position;
            _pressed = true;
            _sync();
          },
          onPointerMove: (event) {
            if (!_pressed || _pointerDownPosition == null) return;
            // Cancel touch-press nudge when the user begins scrolling/dragging.
            if ((event.position - _pointerDownPosition!).distance > 12.0) {
              _pressed = false;
              _pointerDownPosition = null;
              _sync();
            }
          },
          onPointerUp: (_) {
            _pressed = false;
            _pointerDownPosition = null;
            _sync();
          },
          onPointerCancel: (_) {
            _pressed = false;
            _pointerDownPosition = null;
            _sync();
          },
          child: widget.child,
        ),
      ),
    );
  }
}

class _NavigationArrowScope extends InheritedNotifier<ValueNotifier<bool>> {
  const _NavigationArrowScope({
    required super.notifier,
    required super.child,
  });
}

/// Reusable Learn More hover & tap right-arrow indicator.
///
/// Translates ONLY the arrow icon rightward by [slideDistance] (default 5px)
/// over [duration] (default 220ms) with [Curves.easeOutCubic] when the enclosing
/// [NavigationArrowInteraction] is hovered (desktop) or pressed (mobile).
///
/// Pre-reserves [slideDistance] trailing space so translating the icon never
/// triggers clipping, RenderFlex overflow, or layout shift, and disables motion
/// automatically when system Reduce Motion (`MediaQuery.disableAnimationsOf`)
/// is active or [enabled] is false.
class AnimatedNavigationArrow extends StatelessWidget {
  const AnimatedNavigationArrow({
    super.key,
    this.icon = LucideIcons.chevronRight,
    this.size = 16,
    this.color,
    this.slideDistance = 5.0,
    this.duration = const Duration(milliseconds: 220),
    this.curve = Curves.easeOutCubic,
    this.active,
    this.enabled = true,
    this.reserveSpace = true,
    this.transformKey,
  });

  final IconData icon;
  final double size;
  final Color? color;
  final double slideDistance;
  final Duration duration;
  final Curve curve;

  /// Optional explicit active state. When null, subscribes automatically to the
  /// nearest ancestor [NavigationArrowInteraction].
  final bool? active;

  /// When false, arrow remains stationary regardless of hover/press state.
  final bool enabled;

  /// Reserves [slideDistance] on the trailing edge so sliding never overflows
  /// or gets clipped by card/button bounds.
  final bool reserveSpace;

  /// Optional key placed on the inner [Transform] for targeted testing.
  final Key? transformKey;

  /// Returns true when [icon] represents a forward navigation arrow/chevron.
  static bool isNavigationForwardIcon(IconData icon) {
    return icon == LucideIcons.chevronRight ||
        icon == LucideIcons.arrowRight ||
        icon == Icons.chevron_right ||
        icon == Icons.arrow_forward ||
        icon == Icons.arrow_forward_ios;
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final isActive =
        enabled && (active ?? NavigationArrowInteraction.isActiveOf(context));
    final targetDx = (isActive && !reduceMotion) ? slideDistance : 0.0;
    final effectiveDuration = reduceMotion ? Duration.zero : duration;
    final directionSign =
        Directionality.of(context) == TextDirection.rtl ? -1.0 : 1.0;

    final arrow = TweenAnimationBuilder<double>(
      tween: Tween<double>(end: targetDx),
      duration: effectiveDuration,
      curve: curve,
      child: Icon(
        icon,
        size: size,
        color: color,
      ),
      builder: (context, dx, child) {
        return Transform.translate(
          key: transformKey,
          offset: Offset(dx * directionSign, 0),
          child: child,
        );
      },
    );

    if (!reserveSpace || slideDistance <= 0) {
      return arrow;
    }

    return Padding(
      padding: EdgeInsetsDirectional.only(end: slideDistance),
      child: arrow,
    );
  }
}
