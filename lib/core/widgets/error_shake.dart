import 'package:material_ui/material_ui.dart';

/// Reusable horizontal error-state shake widget inspired by transitions.dev's
/// Error State Shake micro-interaction.
///
/// Uses only Flutter's native [AnimationController], [TweenSequence],
/// [AnimatedBuilder], and [Transform.translate] (no blur, no scale, no extra
/// dependencies). Increment [trigger] to play one decaying horizontal shake
/// (~380ms, 7px peak amplitude, easeInOut) without rebuilding [child] or
/// disturbing TextField focus / keyboard state.
///
/// Automatically respects the platform's Reduce Motion accessibility setting
/// ([MediaQuery.disableAnimationsOf]).
class ErrorShake extends StatefulWidget {
  const ErrorShake({
    super.key,
    required this.child,
    this.trigger = 0,
    this.duration = const Duration(milliseconds: 380),
    this.amplitude = 7.0,
  }) : assert(amplitude >= 0, 'amplitude must be non-negative');

  /// The widget to shake (typically a single form input or inline error banner).
  final Widget child;

  /// Monotonically increasing counter. Every increment triggers one shake.
  final int trigger;

  /// Total shake duration (defaults to 380ms).
  final Duration duration;

  /// Peak horizontal displacement in logical pixels (defaults to 7.0px).
  final double amplitude;

  @override
  State<ErrorShake> createState() => _ErrorShakeState();
}

class _ErrorShakeState extends State<ErrorShake>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late Animation<double> _offsetAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
    );
    _offsetAnimation = _buildShakeAnimation(widget.amplitude);
  }

  Animation<double> _buildShakeAnimation(double maxOffset) {
    final curve = CurveTween(curve: Curves.easeInOut);
    return TweenSequence<double>([
      TweenSequenceItem<double>(
        tween: Tween<double>(begin: 0.0, end: -maxOffset).chain(curve),
        weight: 12,
      ),
      TweenSequenceItem<double>(
        tween: Tween<double>(begin: -maxOffset, end: maxOffset).chain(curve),
        weight: 18,
      ),
      TweenSequenceItem<double>(
        tween: Tween<double>(begin: maxOffset, end: -maxOffset * 0.72)
            .chain(curve),
        weight: 18,
      ),
      TweenSequenceItem<double>(
        tween: Tween<double>(begin: -maxOffset * 0.72, end: maxOffset * 0.50)
            .chain(curve),
        weight: 18,
      ),
      TweenSequenceItem<double>(
        tween: Tween<double>(begin: maxOffset * 0.50, end: -maxOffset * 0.25)
            .chain(curve),
        weight: 17,
      ),
      TweenSequenceItem<double>(
        tween: Tween<double>(begin: -maxOffset * 0.25, end: 0.0).chain(curve),
        weight: 17,
      ),
    ]).animate(_controller);
  }

  @override
  void didUpdateWidget(covariant ErrorShake oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.duration != oldWidget.duration) {
      _controller.duration = widget.duration;
    }
    if (widget.amplitude != oldWidget.amplitude) {
      _offsetAnimation = _buildShakeAnimation(widget.amplitude);
    }
    if (widget.trigger != oldWidget.trigger && widget.trigger > 0) {
      final reduceMotion = MediaQuery.disableAnimationsOf(context);
      if (!reduceMotion && widget.amplitude > 0 && mounted) {
        _controller.forward(from: 0.0);
      } else if (_controller.isAnimating || _controller.value != 0.0) {
        _controller.reset();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _offsetAnimation,
      child: widget.child,
      builder: (context, child) {
        final dx = _controller.isAnimating ? _offsetAnimation.value : 0.0;
        return Transform.translate(
          offset: Offset(dx, 0.0),
          child: child,
        );
      },
    );
  }
}
