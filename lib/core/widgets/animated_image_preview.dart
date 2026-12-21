import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import '../theme/planora_colors.dart';
import '../theme/planora_tokens.dart';
import '../theme/planora_typography.dart';

/// Captures the global screen [Rect] of a thumbnail widget so
/// [showAnimatedImagePreview] can smoothly animate from its exact origin.
Rect? captureWidgetGlobalRect(BuildContext context) {
  final renderObject = context.findRenderObject();
  if (renderObject is! RenderBox || !renderObject.hasSize) return null;
  final topLeft = renderObject.localToGlobal(Offset.zero);
  return topLeft & renderObject.size;
}

int? _activePreviewInstanceId;
int _nextPreviewInstanceId = 0;

/// Opens a full-screen interactive image preview with:
/// - **Opening Animation (Image Open Tilt)**: 380ms smooth expansion from
///   [sourceRect] to center with subtle 3D perspective tilt (~6.5°) and
///   rotation that settles cleanly to 0°.
/// - **Interaction**: Pinch-to-Zoom and pan via [InteractiveViewer] while
///   preserving original aspect ratio (`BoxFit.contain`).
/// - **Closing Animation (Smoky Dissolve)**: 460ms gentle smoky decomposition
///   and soft mist dispersion of ONLY the preview image while the dark
///   backdrop fades smoothly out. Never deletes or modifies underlying data.
///
/// Supports backdrop tap, Close button, system Back, Desktop Escape key, and
/// system Reduce Motion (`MediaQuery.disableAnimationsOf`).
Future<void> showAnimatedImagePreview(
  BuildContext context, {
  required ImageProvider imageProvider,
  Rect? sourceRect,
  BorderRadius sourceBorderRadius = const BorderRadius.all(Radius.circular(16)),
  String? title,
  String? semanticsLabel,
}) async {
  if (_activePreviewInstanceId != null) return;
  final instanceId = ++_nextPreviewInstanceId;
  _activePreviewInstanceId = instanceId;
  try {
    await Navigator.of(context, rootNavigator: true).push<void>(
      PageRouteBuilder<void>(
        opaque: false,
        barrierDismissible: false,
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (routeContext, _, _) => AnimatedImagePreview(
          imageProvider: imageProvider,
          sourceRect: sourceRect,
          sourceBorderRadius: sourceBorderRadius,
          title: title,
          semanticsLabel: semanticsLabel,
          instanceId: instanceId,
        ),
      ),
    );
  } finally {
    if (_activePreviewInstanceId == instanceId) {
      _activePreviewInstanceId = null;
    }
  }
}

class _SmokeWisp {
  const _SmokeWisp({
    required this.normX,
    required this.normY,
    required this.baseRadius,
    required this.maxRadius,
    required this.risePx,
    required this.driftX,
    required this.delay,
    required this.peakAlpha,
    required this.coolTint,
  });

  final double normX;
  final double normY;
  final double baseRadius;
  final double maxRadius;
  final double risePx;
  final double driftX;
  final double delay;
  final double peakAlpha;
  final bool coolTint;
}

/// Reusable interactive full-screen Image Preview widget featuring:
/// - Opening: Image Open Tilt (380ms, 3D perspective + ~6.5° tilt)
/// - Closing: Smoky Dissolve (460ms, lightweight mist dispersion + fade)
class AnimatedImagePreview extends StatefulWidget {
  const AnimatedImagePreview({
    super.key,
    required this.imageProvider,
    this.sourceRect,
    this.sourceBorderRadius = const BorderRadius.all(Radius.circular(16)),
    this.title,
    this.semanticsLabel,
    this.instanceId,
  });

  final ImageProvider imageProvider;
  final Rect? sourceRect;
  final BorderRadius sourceBorderRadius;
  final String? title;
  final String? semanticsLabel;
  final int? instanceId;

  @override
  State<AnimatedImagePreview> createState() => _AnimatedImagePreviewState();
}

class _AnimatedImagePreviewState extends State<AnimatedImagePreview>
    with TickerProviderStateMixin {
  static const Duration _openDuration = Duration(milliseconds: 380);
  static const Duration _closeDuration = Duration(milliseconds: 460);

  late final AnimationController _openController;
  late final AnimationController _closeController;
  final TransformationController _transformCtrl = TransformationController();
  final FocusNode _keyboardFocusNode = FocusNode();
  late final List<_SmokeWisp> _wisps;

  bool _startedOpen = false;
  bool _isClosing = false;
  bool _allowPop = false;

  @override
  void initState() {
    super.initState();
    _openController = AnimationController(
      vsync: this,
      duration: _openDuration,
    );
    _closeController = AnimationController(
      vsync: this,
      duration: _closeDuration,
    );

    // Deterministic lightweight smoke wisps (20 total) for smooth 60fps mobile/Web playback.
    final rng = math.Random(2026);
    _wisps = List.generate(20, (i) {
      final col = i % 5;
      final row = i ~/ 5;
      return _SmokeWisp(
        normX: ((col + 0.5) / 5.0) + ((rng.nextDouble() - 0.5) * 0.16),
        normY: ((row + 0.5) / 4.0) + ((rng.nextDouble() - 0.5) * 0.18),
        baseRadius: 14.0 + rng.nextDouble() * 14.0,
        maxRadius: 42.0 + rng.nextDouble() * 34.0,
        risePx: 22.0 + rng.nextDouble() * 44.0,
        driftX: (rng.nextDouble() - 0.5) * 34.0,
        delay: rng.nextDouble() * 0.24,
        peakAlpha: 0.14 + rng.nextDouble() * 0.14,
        coolTint: i.isEven,
      );
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_startedOpen) return;
    _startedOpen = true;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion) {
      _openController.value = 1.0;
    } else {
      _openController.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    if (widget.instanceId != null &&
        _activePreviewInstanceId == widget.instanceId) {
      _activePreviewInstanceId = null;
    }
    _openController.dispose();
    _closeController.dispose();
    _transformCtrl.dispose();
    _keyboardFocusNode.dispose();
    super.dispose();
  }

  Future<void> _closeWithSmokyDissolve() async {
    if (_isClosing) return;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    setState(() => _isClosing = true);

    if (reduceMotion) {
      if (!mounted) return;
      setState(() => _allowPop = true);
      Navigator.of(context).pop();
      return;
    }

    // Stop opening animation if closing mid-open so transitions never fight.
    if (_openController.isAnimating) {
      _openController.stop();
    }

    try {
      await _closeController.forward(from: 0.0);
    } catch (_) {
      // Widget disposed during close animation — safe to ignore.
    }
    if (!mounted) return;
    setState(() => _allowPop = true);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final viewport = MediaQuery.sizeOf(context);
    final safePadding = MediaQuery.paddingOf(context);

    final horizontalMargin = viewport.width < 600 ? 18.0 : 48.0;
    final maxPreviewWidth =
        (viewport.width - horizontalMargin * 2).clamp(160.0, 760.0);
    final maxPreviewHeight = (viewport.height -
            safePadding.top -
            safePadding.bottom -
            136.0)
        .clamp(180.0, 680.0);

    final targetCenter = Offset(viewport.width / 2, viewport.height / 2);

    return PopScope(
      canPop: _allowPop,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _closeWithSmokyDissolve();
        }
      },
      child: KeyboardListener(
        focusNode: _keyboardFocusNode,
        autofocus: true,
        onKeyEvent: (event) {
          if (event is KeyDownEvent &&
              event.logicalKey == LogicalKeyboardKey.escape) {
            _closeWithSmokyDissolve();
          }
        },
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: AnimatedBuilder(
            animation: Listenable.merge([_openController, _closeController]),
            builder: (context, _) {
              final openT = reduceMotion
                  ? 1.0
                  : Curves.easeOutCubic.transform(_openController.value);
              final closeT = reduceMotion
                  ? (_isClosing ? 1.0 : 0.0)
                  : Curves.easeInOutCubic.transform(_closeController.value);

              final backdropAlpha =
                  (0.84 * openT * (1.0 - closeT)).clamp(0.0, 0.84);
              final chromeOpacity =
                  (openT * (1.0 - (closeT * 2.2))).clamp(0.0, 1.0);

              // Opening Image Open Tilt geometry: smoothly interpolate from
              // thumbnail rect -> center with subtle 3D perspective & ~6.5° tilt.
              final src = widget.sourceRect;
              final startOffset = src != null
                  ? (src.center - targetCenter)
                  : const Offset(0, 28);
              final openingTranslate = Offset.lerp(
                startOffset,
                Offset.zero,
                openT,
              )!;

              final startScale = src != null
                  ? (src.width / maxPreviewWidth).clamp(0.18, 0.85)
                  : 0.78;
              final openScale = lerpDouble(startScale, 1.0, openT)!;

              // Bell curve peaks mid-flight (~6.5° Y-tilt, ~4° X-tilt, ~3° Z-rotation)
              // and returns smoothly to 0° when openT reaches 1.0.
              final tiltEnvelope =
                  (reduceMotion || _isClosing) ? 0.0 : math.sin(math.pi * openT);
              final tiltMatrix = Matrix4.identity()
                ..setEntry(3, 2, 0.0012)
                ..rotateY(tiltEnvelope * (6.5 * math.pi / 180))
                ..rotateX(-tiltEnvelope * (4.0 * math.pi / 180))
                ..rotateZ(-tiltEnvelope * (3.0 * math.pi / 180));

              // Closing Smoky Dissolve parameters (ONLY applied to preview image):
              final dissolveDriftY = _isClosing ? (-14.0 * closeT) : 0.0;
              final dissolveScale = _isClosing ? (1.0 + (0.045 * closeT)) : 1.0;
              final dissolveBlur = _isClosing ? (6.5 * closeT) : 0.0;
              final imageOpacity = _isClosing
                  ? (1.0 - (closeT * 1.18)).clamp(0.0, 1.0)
                  : openT.clamp(0.0, 1.0);

              final currentRadius = BorderRadius.lerp(
                    widget.sourceBorderRadius,
                    const BorderRadius.all(Radius.circular(16)),
                    openT,
                  ) ??
                  const BorderRadius.all(Radius.circular(16));

              Widget previewContent = ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: maxPreviewWidth,
                  maxHeight: maxPreviewHeight,
                ),
                child: ClipRRect(
                  borderRadius: currentRadius,
                  child: Image(
                    key: const ValueKey('animated-image-preview-img'),
                    image: widget.imageProvider,
                    fit: BoxFit.contain,
                    semanticLabel:
                        widget.semanticsLabel ?? widget.title ?? 'Image preview',
                    errorBuilder: (_, _, _) => Container(
                      width: 240,
                      height: 200,
                      color: PlanoraColors.surfaceSecondary,
                      alignment: Alignment.center,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            LucideIcons.imageOff,
                            size: 28,
                            color: PlanoraColors.inkMuted,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Unable to load image',
                            style: PlanoraTypography.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );

              // Wrap with InteractiveViewer for Pinch-to-Zoom & pan when open.
              if (!_isClosing) {
                previewContent = InteractiveViewer(
                  key: const ValueKey('animated-image-preview-viewer'),
                  transformationController: _transformCtrl,
                  minScale: 1.0,
                  maxScale: 4.0,
                  clipBehavior: Clip.none,
                  child: previewContent,
                );
              }

              // Apply lightweight Smoky Dissolve decomposition on close ONLY.
              if (_isClosing && !reduceMotion) {
                previewContent = Stack(
                  alignment: Alignment.center,
                  clipBehavior: Clip.none,
                  children: [
                    Opacity(
                      opacity: imageOpacity,
                      child: ImageFiltered(
                        imageFilter: ImageFilter.blur(
                          sigmaX: dissolveBlur,
                          sigmaY: dissolveBlur,
                        ),
                        child: ShaderMask(
                          blendMode: BlendMode.dstIn,
                          shaderCallback: (bounds) {
                            // Soft dispersing edge mask that breaks up the preview
                            // from top/edges inward as it turns into mist.
                            final fadeEdge = (closeT * 1.15).clamp(0.0, 1.0);
                            return LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.white.withValues(
                                  alpha: (1.0 - fadeEdge * 1.35).clamp(0.0, 1.0),
                                ),
                                Colors.white.withValues(
                                  alpha: (1.0 - fadeEdge * 0.85).clamp(0.0, 1.0),
                                ),
                                Colors.white.withValues(
                                  alpha: (1.0 - fadeEdge * 1.1).clamp(0.0, 1.0),
                                ),
                              ],
                              stops: const [0.0, 0.55, 1.0],
                            ).createShader(bounds);
                          },
                          child: previewContent,
                        ),
                      ),
                    ),
                    Positioned.fill(
                      child: IgnorePointer(
                        child: CustomPaint(
                          key: const ValueKey('smoky-dissolve-painter'),
                          painter: _SmokyDissolvePainter(
                            progress: closeT,
                            wisps: _wisps,
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              } else {
                previewContent = Opacity(
                  opacity: imageOpacity,
                  child: previewContent,
                );
              }

              return Stack(
                fit: StackFit.expand,
                children: [
                  // Dimmed Backdrop — tapping outside image triggers Smoky Dissolve close.
                  GestureDetector(
                    key: const ValueKey('image-preview-backdrop'),
                    behavior: HitTestBehavior.opaque,
                    onTap: _closeWithSmokyDissolve,
                    child: ColoredBox(
                      color: Colors.black.withValues(alpha: backdropAlpha),
                    ),
                  ),

                  // Centered Preview Image with Opening Tilt & Closing Smoky Dissolve.
                  Center(
                    child: GestureDetector(
                      // Prevent tapping directly on the image from closing via backdrop.
                      behavior: HitTestBehavior.deferToChild,
                      onTap: () {},
                      child: Transform.translate(
                        offset: openingTranslate + Offset(0, dissolveDriftY),
                        child: Transform(
                          key: const ValueKey('image-preview-tilt-transform'),
                          alignment: Alignment.center,
                          transform: tiltMatrix,
                          child: Transform.scale(
                            scale: openScale * dissolveScale,
                            child: previewContent,
                          ),
                        ),
                      ),
                    ),
                  ),

                  // Top Bar: optional title + accessible Close (X) button
                  Positioned(
                    top: safePadding.top + 10,
                    left: 16,
                    right: 16,
                    child: Opacity(
                      opacity: chromeOpacity,
                      child: Row(
                        children: [
                          if (widget.title != null &&
                              widget.title!.trim().isNotEmpty)
                            Expanded(
                              child: Text(
                                widget.title!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: PlanoraTypography.titleSmall.copyWith(
                                  color: Colors.white,
                                ),
                              ),
                            )
                          else
                            const Spacer(),
                          Material(
                            color: Colors.black.withValues(alpha: 0.48),
                            shape: const CircleBorder(),
                            child: InkWell(
                              key: const ValueKey('image-preview-close-btn'),
                              customBorder: const CircleBorder(),
                              onTap: _closeWithSmokyDissolve,
                              child: const SizedBox(
                                width: 42,
                                height: 42,
                                child: Icon(
                                  LucideIcons.x,
                                  size: 20,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Subtle hint footer on desktop/mobile
                  Positioned(
                    bottom: safePadding.bottom + 18,
                    left: 16,
                    right: 16,
                    child: IgnorePointer(
                      child: Opacity(
                        opacity: chromeOpacity * 0.78,
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.42),
                              borderRadius: PlanoraRadii.pillBorder,
                            ),
                            child: Text(
                              'Pinch to zoom · Tap outside to close',
                              style: PlanoraTypography.bodySmall.copyWith(
                                color: Colors.white.withValues(alpha: 0.92),
                                fontSize: 11.5,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Lightweight radial-mist painter for the Smoky Dissolve close transition.
class _SmokyDissolvePainter extends CustomPainter {
  const _SmokyDissolvePainter({
    required this.progress,
    required this.wisps,
  });

  final double progress;
  final List<_SmokeWisp> wisps;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0.001 || progress >= 0.999 || size.isEmpty) return;

    for (final wisp in wisps) {
      final localT =
          ((progress - wisp.delay) / (1.0 - wisp.delay)).clamp(0.0, 1.0);
      if (localT <= 0.0 || localT >= 1.0) continue;

      // Smooth fade-in then mist dissipation curve.
      final alphaCurve = localT < 0.25
          ? (localT / 0.25)
          : math.pow(1.0 - ((localT - 0.25) / 0.75), 1.35).toDouble();
      final alpha = (wisp.peakAlpha * alphaCurve).clamp(0.0, 0.35);
      if (alpha <= 0.005) continue;

      final radius = lerpDouble(wisp.baseRadius, wisp.maxRadius, localT)!;
      final cx = (wisp.normX * size.width) +
          (wisp.driftX * localT) +
          (math.sin(localT * math.pi * 1.5) * 6.0);
      final cy = (wisp.normY * size.height) - (wisp.risePx * localT);
      final center = Offset(cx, cy);

      final tint = wisp.coolTint
          ? const Color(0xFFDCE8F5)
          : const Color(0xFFFFFFFF);

      final paint = Paint()
        ..shader = RadialGradient(
          colors: [
            tint.withValues(alpha: alpha),
            tint.withValues(alpha: alpha * 0.45),
            tint.withValues(alpha: 0.0),
          ],
          stops: const [0.0, 0.55, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: radius));

      canvas.drawCircle(center, radius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SmokyDissolvePainter oldDelegate) =>
      oldDelegate.progress != progress;
}
