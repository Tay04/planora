import 'package:material_ui/material_ui.dart';

/// Shared Motion Tokens & reusable Number Pop-in Transition widget inspired by
/// transitions.dev/detail.html?t=number-pop-in.
///
/// Unified motion specification:
/// - Duration: 380ms
/// - Scale: 0.8 → 1.08 → 1.0
/// - Opacity: 0.0 → 1.0
/// - Easing: [Curves.easeOutCubic]
///
/// Design guarantees:
/// - Never animates on initial mount, page reopen, or historical data load.
/// - Only animates the numeric text itself — never shifts sibling labels,
///   currency symbols, +/- buttons, or parent cards.
/// - Handles rapid consecutive updates cleanly by restarting a single
///   [AnimationController] (no ghost/overlapping digits or stale values).
/// - Respects system Reduce Motion (`MediaQuery.disableAnimationsOf`).
class AnimatedNumberPopIn extends StatefulWidget {
  const AnimatedNumberPopIn({
    super.key,
    required this.value,
    this.triggerToken,
    this.animateOnChange = true,
    this.style,
    this.alignment = Alignment.center,
    this.textAlign,
    this.maxLines,
    this.overflow,
    this.semanticsLabel,
  });

  /// Formatted numeric string to display (e.g. `'2'`, `'44.30'`, `'36.50'`).
  final String value;

  /// Optional monotonic trigger counter for explicit event-driven pop-in
  /// (e.g. Scan Receipt auto-fill, Save Expense success, or +/- button tap).
  ///
  /// When non-null, animation triggers ONLY when [triggerToken] changes from
  /// its previous value. When null, animation triggers whenever [value]
  /// changes and [animateOnChange] is true.
  final int? triggerToken;

  /// Used when [triggerToken] is null: whether [value] changes trigger pop-in.
  final bool animateOnChange;

  final TextStyle? style;
  final Alignment alignment;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;
  final String? semanticsLabel;

  /// Unified Motion Tokens.
  static const Duration duration = Duration(milliseconds: 380);
  static const double startScale = 0.8;
  static const double peakScale = 1.08;
  static const double endScale = 1.0;

  @override
  State<AnimatedNumberPopIn> createState() => _AnimatedNumberPopInState();
}

class _AnimatedNumberPopInState extends State<AnimatedNumberPopIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scaleAnimation;
  late final Animation<double> _opacityAnimation;

  @override
  void initState() {
    super.initState();
    // Start settled at 1.0 so initial load / page reopen NEVER plays pop-in.
    _controller = AnimationController(
      vsync: this,
      duration: AnimatedNumberPopIn.duration,
      value: 1.0,
    );

    _scaleAnimation = TweenSequence<double>([
      TweenSequenceItem<double>(
        tween: Tween<double>(
          begin: AnimatedNumberPopIn.startScale,
          end: AnimatedNumberPopIn.peakScale,
        ).chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 58,
      ),
      TweenSequenceItem<double>(
        tween: Tween<double>(
          begin: AnimatedNumberPopIn.peakScale,
          end: AnimatedNumberPopIn.endScale,
        ).chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 42,
      ),
    ]).animate(_controller);

    _opacityAnimation = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.0, 0.72, curve: Curves.easeOutCubic),
      ),
    );
  }

  @override
  void didUpdateWidget(covariant AnimatedNumberPopIn oldWidget) {
    super.didUpdateWidget(oldWidget);

    final bool shouldAnimate;
    if (widget.triggerToken != null) {
      shouldAnimate = widget.triggerToken != oldWidget.triggerToken;
    } else {
      shouldAnimate = widget.animateOnChange && widget.value != oldWidget.value;
    }

    if (!shouldAnimate) return;

    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion) {
      _controller.value = 1.0;
    } else {
      _controller.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final textChild = Text(
      widget.value,
      style: widget.style,
      textAlign: widget.textAlign,
      maxLines: widget.maxLines,
      overflow: widget.overflow,
      semanticsLabel: widget.semanticsLabel,
    );

    if (reduceMotion) {
      return textChild;
    }

    return FadeTransition(
      opacity: _opacityAnimation,
      child: ScaleTransition(
        scale: _scaleAnimation,
        alignment: widget.alignment,
        child: textChild,
      ),
    );
  }
}
