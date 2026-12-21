import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import '../theme/planora_colors.dart';
import '../theme/planora_tokens.dart';
import '../theme/planora_typography.dart';

/// A single styled inline token used by [StreamingText].
class _StyledChunk {
  const _StyledChunk({
    required this.text,
    this.isBold = false,
    this.url,
  });

  final String text;
  final bool isBold;
  final String? url;
}

/// Parses lightweight Markdown bold (`**text**`), Markdown links
/// (`[label](https://...)`), and bare URLs (`https://...`) while preserving
/// paragraphs, line breaks, bullet points, CJK characters, and Emoji intact.
List<_StyledChunk> _parseInlineSegments(String input) {
  if (input.isEmpty) return const [];

  final pattern = RegExp(
    r'\*\*(.+?)\*\*|\[([^\]]+)\]\((https?://[^\s)]+)\)|(https?://[^\s<>\[\]()]+)',
    dotAll: true,
  );

  final segments = <_StyledChunk>[];
  var cursor = 0;

  for (final match in pattern.allMatches(input)) {
    if (match.start > cursor) {
      segments.add(_StyledChunk(text: input.substring(cursor, match.start)));
    }
    final boldText = match.group(1);
    final mdLinkLabel = match.group(2);
    final mdLinkUrl = match.group(3);
    final bareUrl = match.group(4);

    if (boldText != null) {
      segments.add(_StyledChunk(text: boldText, isBold: true));
    } else if (mdLinkLabel != null && mdLinkUrl != null) {
      segments.add(_StyledChunk(text: mdLinkLabel, url: mdLinkUrl));
    } else if (bareUrl != null) {
      // Strip trailing sentence punctuation from bare URLs cleanly.
      var cleanUrl = bareUrl;
      var trailing = '';
      while (cleanUrl.isNotEmpty &&
          const ['.', ',', ';', '!', '?', ')'].contains(
            cleanUrl[cleanUrl.length - 1],
          )) {
        trailing = '${cleanUrl[cleanUrl.length - 1]}$trailing';
        cleanUrl = cleanUrl.substring(0, cleanUrl.length - 1);
      }
      if (cleanUrl.isNotEmpty) {
        segments.add(_StyledChunk(text: cleanUrl, url: cleanUrl));
      }
      if (trailing.isNotEmpty) {
        segments.add(_StyledChunk(text: trailing));
      }
    }
    cursor = match.end;
  }

  if (cursor < input.length) {
    segments.add(_StyledChunk(text: input.substring(cursor)));
  }

  return segments;
}

/// Splits parsed inline segments into Unicode/grapheme-safe streaming chunks.
///
/// Automatically increases chunk size for longer replies so the user never
/// waits too long while preserving Emoji, CJK text, bullet points, paragraphs,
/// bold spans, and clickable URLs intact.
List<_StyledChunk> _tokenizeForStreaming(String input) {
  final segments = _parseInlineSegments(input);
  if (segments.isEmpty) return const [];

  final totalGraphemes = input.characters.length;
  // Adaptive chunking: short replies reveal ~1-2 words / 3-4 CJK chars per step;
  // long replies speed up smoothly to keep total duration comfortable (~<=2.4s).
  final int targetCharsPerChunk;
  if (totalGraphemes <= 160) {
    targetCharsPerChunk = 6;
  } else if (totalGraphemes <= 420) {
    targetCharsPerChunk = 12;
  } else {
    targetCharsPerChunk = math.max(16, (totalGraphemes / 58).ceil());
  }

  final chunks = <_StyledChunk>[];
  for (final seg in segments) {
    // Keep clickable links atomic so URLs never split mid-stream.
    if (seg.url != null) {
      chunks.add(seg);
      continue;
    }

    final chars = seg.text.characters.toList();
    var i = 0;
    while (i < chars.length) {
      final buf = StringBuffer();
      var count = 0;
      while (i < chars.length) {
        final ch = chars[i];
        buf.write(ch);
        i++;
        count++;

        // Break cleanly on newlines so paragraph/bullet cadence feels natural.
        if (ch == '\n') break;

        if (count >= targetCharsPerChunk) {
          // For Latin/word-spaced text, finish the current word cleanly (up to +8 chars)
          // so English words don't tear mid-word; CJK & emoji break immediately.
          final isAsciiWordChar =
              ch.length == 1 && RegExp(r'[A-Za-z0-9]').hasMatch(ch);
          if (!isAsciiWordChar) break;
          var extra = 0;
          while (i < chars.length &&
              extra < 8 &&
              chars[i].length == 1 &&
              RegExp(r'[A-Za-z0-9\x27\-]').hasMatch(chars[i])) {
            buf.write(chars[i]);
            i++;
            extra++;
          }
          // Consume trailing space with the word for smooth line wrapping.
          if (i < chars.length && chars[i] == ' ') {
            buf.write(' ');
            i++;
          }
          break;
        }
      }
      final piece = buf.toString();
      if (piece.isNotEmpty) {
        chunks.add(_StyledChunk(text: piece, isBold: seg.isBold));
      }
    }
  }

  return chunks;
}

/// ChatGPT-style Streaming Text Transition widget for Planora Ask AI replies.
///
/// - Progressively reveals Unicode/Emoji/CJK-safe chunks every ~32–42ms
/// - Applies a subtle 140ms fade-in (`Curves.easeOut`) per newly revealed chunk
/// - Preserves paragraphs, bullet points, bold Markdown, and clickable links
/// - Caps total animation duration cleanly on long replies
/// - Supports instant "Skip" to reveal the full reply immediately
/// - Respects system Reduce Motion (`MediaQuery.disableAnimationsOf`)
class StreamingText extends StatefulWidget {
  const StreamingText({
    super.key,
    required this.text,
    required this.style,
    this.animate = false,
    this.showSkipAction = true,
    this.onProgressTick,
    this.onCompleted,
  });

  final String text;
  final TextStyle style;
  final bool animate;
  final bool showSkipAction;
  final VoidCallback? onProgressTick;
  final VoidCallback? onCompleted;

  @override
  State<StreamingText> createState() => _StreamingTextState();
}

class _StreamingTextState extends State<StreamingText>
    with SingleTickerProviderStateMixin {
  static const double _fadeDurationMs = 140.0;

  late List<_StyledChunk> _chunks;
  late double _stepMs;
  late double _totalMs;
  late final AnimationController _controller;
  final List<TapGestureRecognizer> _linkRecognizers = [];
  int _lastReportedRevealed = 0;
  bool _completedNotified = false;
  bool _skipped = false;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this);
    _controller.addListener(_onTick);
    _controller.addStatusListener(_onStatusChanged);
    _prepareChunks(widget.text);
  }

  void _prepareChunks(String text) {
    _chunks = _tokenizeForStreaming(text);
    final count = _chunks.length;
    if (count <= 1) {
      _stepMs = 0;
      _totalMs = _fadeDurationMs;
    } else {
      // Adaptive step interval: 32–42ms per chunk (spec: 30–60ms), faster for long replies.
      _stepMs = count > 40 ? 32.0 : (count > 22 ? 36.0 : 42.0);
      _totalMs = ((count - 1) * _stepMs) + _fadeDurationMs;
    }
    _controller.duration = Duration(milliseconds: _totalMs.round().clamp(1, 3200));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;

    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (!widget.animate || reduceMotion || _chunks.isEmpty) {
      _controller.value = 1.0;
      _markCompletedOnce();
    } else {
      _controller.forward(from: 0.0);
    }
  }

  @override
  void didUpdateWidget(covariant StreamingText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.text != oldWidget.text) {
      _prepareChunks(widget.text);
      final reduceMotion = MediaQuery.disableAnimationsOf(context);
      if (!widget.animate || reduceMotion || _skipped || _chunks.isEmpty) {
        _controller.value = 1.0;
        _markCompletedOnce();
      } else {
        _completedNotified = false;
        _lastReportedRevealed = 0;
        _controller.forward(from: 0.0);
      }
    } else if (!widget.animate && _controller.isAnimating) {
      _controller.value = 1.0;
      _markCompletedOnce();
    }
  }

  void _onTick() {
    if (!mounted ||
        !widget.animate ||
        !_controller.isAnimating ||
        _chunks.isEmpty) {
      return;
    }
    final elapsedMs = _controller.value * _totalMs;
    final revealed = _stepMs <= 0
        ? _chunks.length
        : ((elapsedMs / _stepMs).floor() + 1).clamp(1, _chunks.length);
    if (revealed > _lastReportedRevealed) {
      _lastReportedRevealed = revealed;
      widget.onProgressTick?.call();
    }
  }

  void _onStatusChanged(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      _markCompletedOnce();
    }
  }

  void _markCompletedOnce() {
    if (_completedNotified) return;
    _completedNotified = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onCompleted?.call();
    });
  }

  void _skipAnimation() {
    if (_controller.value >= 1.0) return;
    setState(() {
      _skipped = true;
      _controller.value = 1.0;
    });
    _markCompletedOnce();
  }

  void _clearLinkRecognizers() {
    for (final rec in _linkRecognizers) {
      rec.dispose();
    }
    _linkRecognizers.clear();
  }

  TapGestureRecognizer _registerLinkRecognizer(String url) {
    final rec = TapGestureRecognizer()
      ..onTap = () {
        final uri = Uri.tryParse(url);
        if (uri != null) {
          launchUrl(uri, mode: LaunchMode.externalApplication);
        }
      };
    _linkRecognizers.add(rec);
    return rec;
  }

  @override
  void dispose() {
    _clearLinkRecognizers();
    _controller.removeListener(_onTick);
    _controller.removeStatusListener(_onStatusChanged);
    _controller.dispose();
    super.dispose();
  }

  InlineSpan _buildSpanForChunk(
    _StyledChunk chunk,
    TextStyle baseStyle,
    double alpha,
  ) {
    final baseColor = baseStyle.color ?? PlanoraColors.inkPrimary;
    final effectiveColor = alpha >= 0.999
        ? (chunk.url != null ? PlanoraColors.accent : baseColor)
        : (chunk.url != null ? PlanoraColors.accent : baseColor)
            .withValues(alpha: (baseColor.a * alpha).clamp(0.0, 1.0));

    final chunkStyle = baseStyle.copyWith(
      color: effectiveColor,
      fontWeight: chunk.isBold ? FontWeight.w700 : baseStyle.fontWeight,
      decoration: chunk.url != null ? TextDecoration.underline : null,
      decorationColor: chunk.url != null ? effectiveColor : null,
    );

    return TextSpan(
      text: chunk.text,
      style: chunkStyle,
      recognizer: chunk.url != null ? _registerLinkRecognizer(chunk.url!) : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final isComplete =
        !widget.animate || reduceMotion || _skipped || _controller.value >= 1.0;

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        _clearLinkRecognizers();
        final done = isComplete || _controller.value >= 1.0;

        if (done) {
          // Render cleanly merged styled spans when fully revealed.
          final merged = _parseInlineSegments(widget.text);
          if (merged.length == 1 &&
              !merged.first.isBold &&
              merged.first.url == null) {
            return Text(widget.text, style: widget.style);
          }
          return Text.rich(
            TextSpan(
              style: widget.style,
              children: merged
                  .map((seg) => _buildSpanForChunk(seg, widget.style, 1.0))
                  .toList(),
            ),
          );
        }

        final elapsedMs = _controller.value * _totalMs;
        final spans = <InlineSpan>[];

        // Merge consecutive fully-opaque plain chunks to keep TextSpan tree lean.
        final plainOpaqueBuffer = StringBuffer();
        void flushPlainOpaque() {
          if (plainOpaqueBuffer.isNotEmpty) {
            spans.add(TextSpan(text: plainOpaqueBuffer.toString()));
            plainOpaqueBuffer.clear();
          }
        }

        for (int i = 0; i < _chunks.length; i++) {
          final startMs = i * _stepMs;
          if (elapsedMs < startMs) break;
          final progress =
              ((elapsedMs - startMs) / _fadeDurationMs).clamp(0.0, 1.0);
          final alpha = Curves.easeOut.transform(progress);
          final chunk = _chunks[i];

          if (alpha >= 0.999 && !chunk.isBold && chunk.url == null) {
            plainOpaqueBuffer.write(chunk.text);
          } else {
            flushPlainOpaque();
            spans.add(_buildSpanForChunk(chunk, widget.style, alpha));
          }
        }
        flushPlainOpaque();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: widget.showSkipAction ? _skipAnimation : null,
              child: Text.rich(
                TextSpan(style: widget.style, children: spans),
              ),
            ),
            if (widget.showSkipAction) ...[
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerRight,
                child: InkWell(
                  key: const ValueKey('streaming-text-skip-btn'),
                  borderRadius: PlanoraRadii.pillBorder,
                  onTap: _skipAnimation,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    child: Text(
                      'Skip',
                      style: PlanoraTypography.monoTag.copyWith(
                        fontSize: 10.5,
                        color: PlanoraColors.accentInk,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// Subtle opacity fade-in wrapper for verified Itinerary Cards, Pricing Cards,
/// and Destination Recommendation Cards once validated and ready to display.
class PlanoraFadeInCard extends StatelessWidget {
  const PlanoraFadeInCard({
    super.key,
    required this.child,
    this.animate = true,
    this.duration = const Duration(milliseconds: 180),
  });

  final Widget child;
  final bool animate;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (!animate || reduceMotion) {
      return child;
    }

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.0, end: 1.0),
      duration: duration,
      curve: Curves.easeOut,
      child: child,
      builder: (context, opacity, inner) => Opacity(
        opacity: opacity,
        child: inner,
      ),
    );
  }
}
