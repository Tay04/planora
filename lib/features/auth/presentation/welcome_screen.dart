import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../core/theme/planora_assets.dart';
import '../../../core/theme/planora_colors.dart';
import '../../../core/theme/planora_typography.dart';
import '../../../core/widgets/animated_navigation_arrow.dart';

/// Planora Welcome Screen matching Panel 1 of `Planora_Authentication_UI.png`.
///
/// Features the sky-blue hero canvas with Pip the Explorer Otter, floating
/// travel decorations, curved pastel mint hill, and the rounded crisp white
/// action sheet with "Get Started" (Sign Up) and "I Already Have an Account"
/// (Sign In). Adapts cleanly across Android, iOS, and Flutter Web viewports.
class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  void _goToSignUp(BuildContext context) {
    context.push('/auth?mode=signup');
  }

  void _goToSignIn(BuildContext context) {
    context.push('/auth?mode=login');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PlanoraColors.surface,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 760;
          if (isWide) {
            return _WideWelcomeLayout(
              maxHeight: constraints.maxHeight,
              onGetStarted: () => _goToSignUp(context),
              onAlreadyHaveAccount: () => _goToSignIn(context),
            );
          }
          return _MobileWelcomeLayout(
            viewportHeight: constraints.maxHeight,
            onGetStarted: () => _goToSignUp(context),
            onAlreadyHaveAccount: () => _goToSignIn(context),
          );
        },
      ),
    );
  }
}

class _MobileWelcomeLayout extends StatelessWidget {
  const _MobileWelcomeLayout({
    required this.viewportHeight,
    required this.onGetStarted,
    required this.onAlreadyHaveAccount,
  });

  final double viewportHeight;
  final VoidCallback onGetStarted;
  final VoidCallback onAlreadyHaveAccount;

  @override
  Widget build(BuildContext context) {
    // Allow natural full-viewport layout on standard phones while gracefully
    // scrolling on unusually short screens so zero RenderFlex overflow occurs.
    final minFullHeight = viewportHeight.clamp(620.0, double.infinity);

    return Container(
      color: PlanoraColors.surface,
      child: SingleChildScrollView(
        physics: const ClampingScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: minFullHeight),
          child: IntrinsicHeight(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Top Hero Sky + Pip Explorer Illustration + Curved Green Hill
                // with a seamless rounded-top white lip along its bottom edge.
                Expanded(
                  flex: 12,
                  child: Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0xFFBCE3FA),
                          Color(0xFFD9F0FC),
                          Color(0xFFECF7FE),
                        ],
                        stops: [0.0, 0.55, 1.0],
                      ),
                    ),
                    child: _WelcomeSkyHero(
                      isCompact: viewportHeight < 700,
                      showBottomHill: true,
                      showSheetLip: true,
                    ),
                  ),
                ),

                // Bottom Crisp White Sheet seamlessly joined to the rounded lip
                ColoredBox(
                  color: PlanoraColors.surface,
                  child: SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(26, 8, 26, 28),
                      child: _WelcomeCopyAndActions(
                        onGetStarted: onGetStarted,
                        onAlreadyHaveAccount: onAlreadyHaveAccount,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WideWelcomeLayout extends StatelessWidget {
  const _WideWelcomeLayout({
    required this.maxHeight,
    required this.onGetStarted,
    required this.onAlreadyHaveAccount,
  });

  final double maxHeight;
  final VoidCallback onGetStarted;
  final VoidCallback onAlreadyHaveAccount;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFFEAF6FD),
            Color(0xFFF6FAFD),
          ],
        ),
      ),
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: 940,
                minHeight: 540,
              ),
              child: Container(
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: PlanoraColors.surface,
                  borderRadius: BorderRadius.circular(32),
                  border: Border.all(color: PlanoraColors.border),
                  boxShadow: [
                    BoxShadow(
                      color: PlanoraColors.accent.withValues(alpha: 0.08),
                      blurRadius: 36,
                      offset: const Offset(0, 16),
                    ),
                  ],
                ),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Left: Sky Hero with Pip & Decorations
                      Expanded(
                        flex: 11,
                        child: Container(
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Color(0xFFBCE3FA),
                                Color(0xFFD9F0FC),
                                Color(0xFFECF7FE),
                              ],
                              stops: [0.0, 0.58, 1.0],
                            ),
                          ),
                          child: const _WelcomeSkyHero(
                            isCompact: false,
                            showBottomHill: true,
                          ),
                        ),
                      ),

                      // Right: Crisp White Copy & Action Buttons
                      Expanded(
                        flex: 10,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 42,
                            vertical: 48,
                          ),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 360),
                              child: _WelcomeCopyAndActions(
                                onGetStarted: onGetStarted,
                                onAlreadyHaveAccount: onAlreadyHaveAccount,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WelcomeSkyHero extends StatelessWidget {
  const _WelcomeSkyHero({
    required this.isCompact,
    required this.showBottomHill,
    this.showSheetLip = false,
  });

  final bool isCompact;
  final bool showBottomHill;
  final bool showSheetLip;

  @override
  Widget build(BuildContext context) {
    final mascotSize = isCompact ? 215.0 : 300.0;
    final topGap = isCompact ? 12.0 : 20.0;

    return Stack(
      alignment: Alignment.bottomCenter,
      children: [
        // Subtle curved pastel mint-green hill peeking along the bottom edge
        if (showBottomHill)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: showSheetLip ? 78 : 54,
            child: CustomPaint(
              painter: _PastelHillPainter(),
              size: Size(double.infinity, showSheetLip ? 78 : 54),
            ),
          ),

        // Seamless rounded-top white sheet lip overlapping the bottom of the hill
        if (showSheetLip)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 28,
            child: Container(
              decoration: const BoxDecoration(
                color: PlanoraColors.surface,
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(32),
                ),
              ),
            ),
          ),

        SafeArea(
          bottom: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              topGap,
              20,
              showSheetLip ? 46 : 28,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // Centered Brand Lockup
                Image.asset(
                  PlanoraAssets.planoraLogo,
                  height: isCompact ? 38 : 44,
                  fit: BoxFit.contain,
                ),
                SizedBox(height: isCompact ? 8 : 16),

                // Hero Illustration Composition: Cloud, Paper Plane, Sparkles & Pip
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.bottomCenter,
                    child: SizedBox(
                      width: isCompact ? 330 : 420,
                      height: mascotSize + 35,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          // Floating Cloud (upper-left)
                          Positioned(
                            left: 6,
                            top: 14,
                            child: Image.asset(
                              PlanoraAssets.decoCloud,
                              width: isCompact ? 56 : 70,
                              fit: BoxFit.contain,
                            ),
                          ),

                          // Floating Paper Airplane (upper-right)
                          Positioned(
                            right: 4,
                            top: 4,
                            child: Image.asset(
                              PlanoraAssets.decoAirplane,
                              width: isCompact ? 64 : 82,
                              fit: BoxFit.contain,
                            ),
                          ),

                          // Floating Sparkles (lower-left)
                          Positioned(
                            left: 10,
                            bottom: 18,
                            child: Image.asset(
                              PlanoraAssets.decoSparkles,
                              width: isCompact ? 40 : 48,
                              fit: BoxFit.contain,
                            ),
                          ),

                          // Center Hero Mascot — Pip the Explorer Otter with Suitcase
                          Align(
                            alignment: Alignment.bottomCenter,
                            child: Image.asset(
                              PlanoraAssets.mascotExplorer,
                              height: mascotSize,
                              fit: BoxFit.contain,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _WelcomeCopyAndActions extends StatelessWidget {
  const _WelcomeCopyAndActions({
    required this.onGetStarted,
    required this.onAlreadyHaveAccount,
  });

  final VoidCallback onGetStarted;
  final VoidCallback onAlreadyHaveAccount;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Two-Tone Centered Headline
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: 'Every journey,\n',
                style: PlanoraTypography.displayHero.copyWith(
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                  height: 1.15,
                  letterSpacing: -0.6,
                  color: PlanoraColors.inkPrimary,
                ),
              ),
              TextSpan(
                text: 'made yours.',
                style: PlanoraTypography.displayHero.copyWith(
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                  height: 1.15,
                  letterSpacing: -0.6,
                  color: PlanoraColors.accent,
                ),
              ),
            ],
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 14),

        // Centered Subtitle
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 290),
            child: Text(
              'Plan your perfect trip, manage your budget and explore together.',
              textAlign: TextAlign.center,
              style: PlanoraTypography.bodyMedium.copyWith(
                fontSize: 14,
                height: 1.48,
                color: PlanoraColors.inkSecondary,
              ),
            ),
          ),
        ),
        const SizedBox(height: 28),

        // Primary CTA — Ocean Travel Blue "Get Started" with trailing arrow
        NavigationArrowInteraction(
          child: SizedBox(
            height: 54,
            child: ElevatedButton(
              key: const ValueKey('welcome-get-started-btn'),
              onPressed: onGetStarted,
              style: ElevatedButton.styleFrom(
                backgroundColor: PlanoraColors.accent,
                foregroundColor: Colors.white,
                elevation: 0,
                shadowColor: Colors.transparent,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Text(
                    'Get Started',
                    style: PlanoraTypography.labelLarge.copyWith(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Align(
                    alignment: Alignment.centerRight,
                    child: AnimatedNavigationArrow(
                      icon: LucideIcons.arrowRight,
                      size: 18,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),

        // Secondary CTA — Crisp White Outlined "I Already Have an Account"
        SizedBox(
          height: 54,
          child: OutlinedButton(
            key: const ValueKey('welcome-login-btn'),
            onPressed: onAlreadyHaveAccount,
            style: OutlinedButton.styleFrom(
              backgroundColor: PlanoraColors.surface,
              foregroundColor: PlanoraColors.accent,
              side: const BorderSide(
                color: PlanoraColors.borderStrong,
                width: 1.15,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 20),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
            ),
            child: Text(
              'I Already Have an Account',
              style: PlanoraTypography.labelLarge.copyWith(
                color: PlanoraColors.accent,
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Paints the gentle curved pastel mint-green hill peeking behind the bottom
/// card on the Welcome Screen, matching Panel 1 of the Authentication UI spec.
class _PastelHillPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFFD2EED5)
      ..style = PaintingStyle.fill;

    final path = Path()
      ..moveTo(0, size.height * 0.42)
      ..quadraticBezierTo(
        size.width * 0.5,
        -size.height * 0.12,
        size.width,
        size.height * 0.42,
      )
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
