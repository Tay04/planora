import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Reusable iOS-style Parallax Screen Transition for Planora:
/// - **Enter (push)**: New page slides in from the right (`Offset(1.0, 0.0)` → `Offset.zero`)
///   while the previous page shifts gently left (`Offset.zero` → `Offset(-0.30, 0.0)`).
/// - **Back (pop)**: Current page slides out to the right (`Offset.zero` → `Offset(1.0, 0.0)`)
///   while the previous page slides synchronously back from the left (`Offset(-0.30, 0.0)` → `Offset.zero`).
/// - **100% Opaque**: Never applies Fade, Blur, or Scale to either screen.
/// - **No Swipe-Back**: Deliberately omits `CupertinoRouteTransitionMixin`'s left-edge drag detector
///   so users navigate strictly via Back buttons and Bottom Navigation.
/// - **Consistent**: Identical 300ms `Curves.easeOutCubic` motion across Android, iOS, and Web.
class PlanoraParallaxTransition extends StatelessWidget {
  const PlanoraParallaxTransition({
    super.key,
    required this.animation,
    required this.secondaryAnimation,
    required this.child,
  });

  /// Canonical transition duration (300ms forward and reverse).
  static const Duration duration = Duration(milliseconds: 300);

  /// Smooth deceleration curve used in both push and pop directions.
  static const Curve curve = Curves.easeOutCubic;

  /// Horizontal parallax travel for the underlying previous screen (-30% width).
  static const double outgoingParallaxOffset = -0.30;

  static final Animatable<Offset> _incomingTween = Tween<Offset>(
    begin: const Offset(1.0, 0.0),
    end: Offset.zero,
  );

  static final Animatable<Offset> _outgoingTween = Tween<Offset>(
    begin: Offset.zero,
    end: const Offset(outgoingParallaxOffset, 0.0),
  );

  final Animation<double> animation;
  final Animation<double> secondaryAnimation;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return child;
    }

    final primaryCurved = CurvedAnimation(
      parent: animation,
      curve: curve,
      reverseCurve: curve.flipped,
    );
    final secondaryCurved = CurvedAnimation(
      parent: secondaryAnimation,
      curve: curve,
      reverseCurve: curve.flipped,
    );

    final primaryPosition = _incomingTween.animate(primaryCurved);
    final secondaryPosition = _outgoingTween.animate(secondaryCurved);

    return SlideTransition(
      position: secondaryPosition,
      textDirection: TextDirection.ltr,
      child: SlideTransition(
        position: primaryPosition,
        textDirection: TextDirection.ltr,
        child: _ParallaxEdgeShadow(
          animation: animation,
          child: child,
        ),
      ),
    );
  }
}

/// Renders a crisp, subtle left-edge separation shadow ONLY while the incoming
/// screen is actively sliding over the previous screen, keeping both screens at
/// 100% opacity with zero fade, blur, or scale.
class _ParallaxEdgeShadow extends StatelessWidget {
  const _ParallaxEdgeShadow({
    required this.animation,
    required this.child,
  });

  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final t = animation.value;
        final showShadow = t > 0.0 && t < 1.0;
        if (!showShadow) return child!;
        return DecoratedBox(
          decoration: const BoxDecoration(
            boxShadow: [
              BoxShadow(
                color: Color(0x1A1B2B3A),
                blurRadius: 18,
                offset: Offset(-4, 0),
              ),
            ],
          ),
          child: child,
        );
      },
    );
  }
}

/// Global [PageTransitionsBuilder] wiring [PlanoraParallaxTransition] with exact
/// 300ms forward & reverse durations across Android, iOS, and Web while keeping
/// swipe-back gestures disabled.
class PlanoraParallaxPageTransitionsBuilder extends PageTransitionsBuilder {
  const PlanoraParallaxPageTransitionsBuilder();

  @override
  Duration get transitionDuration => PlanoraParallaxTransition.duration;

  @override
  Duration get reverseTransitionDuration => PlanoraParallaxTransition.duration;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return PlanoraParallaxTransition(
      animation: animation,
      secondaryAnimation: secondaryAnimation,
      child: child,
    );
  }
}

/// Reusable GoRouter [CustomTransitionPage] helper for routes needing explicit
/// parallax page construction with exact 300ms forward & reverse durations.
CustomTransitionPage<T> buildPlanoraParallaxPage<T>({
  required LocalKey key,
  required Widget child,
  String? name,
  Object? arguments,
  String? restorationId,
}) {
  return CustomTransitionPage<T>(
    key: key,
    name: name,
    arguments: arguments,
    restorationId: restorationId,
    transitionDuration: PlanoraParallaxTransition.duration,
    reverseTransitionDuration: PlanoraParallaxTransition.duration,
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      return PlanoraParallaxTransition(
        animation: animation,
        secondaryAnimation: secondaryAnimation,
        child: child,
      );
    },
    child: child,
  );
}

/// Reusable imperative [PageRoute] using Planora's 300ms 100%-opaque iOS
/// Parallax Screen Transition with swipe-back disabled.
class PlanoraParallaxPageRoute<T> extends PageRouteBuilder<T> {
  PlanoraParallaxPageRoute({
    required WidgetBuilder builder,
    super.settings,
  }) : super(
          transitionDuration: PlanoraParallaxTransition.duration,
          reverseTransitionDuration: PlanoraParallaxTransition.duration,
          opaque: true,
          barrierDismissible: false,
          pageBuilder: (context, animation, secondaryAnimation) =>
              builder(context),
          transitionsBuilder:
              (context, animation, secondaryAnimation, child) {
            return PlanoraParallaxTransition(
              animation: animation,
              secondaryAnimation: secondaryAnimation,
              child: child,
            );
          },
        );
}
