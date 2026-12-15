import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../../widgets/app_chrome_widgets.dart';
import '../../widgets/quantix_ui.dart';
import '../../widgets/telegram_widgets.dart';

/// Breathing + orbital thinking indicator with shimmer skeleton lines.
class GeminiThinkingIndicator extends StatefulWidget {
  final bool isDark;

  const GeminiThinkingIndicator({super.key, required this.isDark});

  @override
  State<GeminiThinkingIndicator> createState() =>
      _GeminiThinkingIndicatorState();
}

class _GeminiThinkingIndicatorState extends State<GeminiThinkingIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Timer _phaseTimer;
  int _phaseIndex = 0;
  int _elapsedTenths = 0;

  static const List<String> _phases = [
    'Thinking...',
    'Checking stock ledger...',
    'Analyzing context...',
    'Composing response...',
  ];

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat();

    _phaseTimer = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (!mounted) return;
      setState(() {
        _elapsedTenths++;
        if (_elapsedTenths % 9 == 0) {
          _phaseIndex = (_phaseIndex + 1) % _phases.length;
        }
      });
    });
  }

  @override
  void dispose() {
    _phaseTimer.cancel();
    _controller.dispose();
    super.dispose();
  }

  Widget _shimmerRow(double fraction, bool reduceMotion, bool isDark) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = (constraints.maxWidth * fraction).clamp(24.0, 600.0);
        if (reduceMotion) {
          return Container(
            width: w,
            height: 8,
            decoration: BoxDecoration(
              color: AppColors.surfaceNested(isDark),
              borderRadius: BorderRadius.circular(4),
            ),
          );
        }
        return TelegramShimmer(width: w, height: 8, borderRadius: 4);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final accent = AppColors.primary(isDark);
    final elapsedSec = (_elapsedTenths * 0.2).toStringAsFixed(1);

    return ChatBubbleEntrance(
      isUser: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedBuilder(
                  animation: _controller,
                  builder: (context, child) {
                    final angle = reduceMotion
                        ? 0.0
                        : _controller.value * 2 * math.pi;
                    final pulse = reduceMotion
                        ? 1.0
                        : 0.92 +
                            0.10 * math.sin(_controller.value * 2 * math.pi);
                    return Transform.scale(
                      scale: pulse,
                      child: Transform.rotate(
                        angle: angle,
                        child: Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: SweepGradient(
                              colors: [
                                accent,
                                const Color(0xFF38BDF8),
                                const Color(0xFFA78BFA),
                                accent,
                              ],
                            ),
                          ),
                          child: Center(
                            child: Container(
                              width: 19,
                              height: 19,
                              decoration: BoxDecoration(
                                color: AppColors.surface(isDark),
                                shape: BoxShape.circle,
                              ),
                              child: Center(
                                child: QuantixVectorIcon(
                                  kind: QuantixIconKind.spark,
                                  size: 11,
                                  color: accent,
                                  filled: true,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 280),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeIn,
                    transitionBuilder: (child, anim) => FadeTransition(
                      opacity: anim,
                      child: SlideTransition(
                        position: Tween<Offset>(
                          begin: const Offset(0, 0.25),
                          end: Offset.zero,
                        ).animate(anim),
                        child: child,
                      ),
                    ),
                    child: Text(
                      _phases[_phaseIndex],
                      key: ValueKey<int>(_phaseIndex),
                      style: AppTypography.label(
                        isDark,
                        size: 12,
                        weight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${elapsedSec}s',
                  style: AppTypography.mono(
                    isDark,
                    size: 10.5,
                    weight: FontWeight.w600,
                    color: AppColors.textTertiary(isDark),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _shimmerRow(1.0, reduceMotion, isDark),
            const SizedBox(height: 7),
            _shimmerRow(0.78, reduceMotion, isDark),
            const SizedBox(height: 7),
            _shimmerRow(0.52, reduceMotion, isDark),
          ],
        ),
      ),
    );
  }
}

/// Token-by-token natural text reveal for newly received assistant responses.
class StreamingAiText extends StatefulWidget {
  final String text;
  final bool alreadyRevealed;
  final TextStyle style;
  final Color cursorColor;
  final VoidCallback? onProgress;
  final VoidCallback? onCompleted;

  const StreamingAiText({
    super.key,
    required this.text,
    required this.alreadyRevealed,
    required this.style,
    required this.cursorColor,
    this.onProgress,
    this.onCompleted,
  });

  @override
  State<StreamingAiText> createState() => _StreamingAiTextState();
}

class _StreamingAiTextState extends State<StreamingAiText>
    with SingleTickerProviderStateMixin {
  Timer? _streamTimer;
  late int _visibleLength;
  bool _isStreaming = false;
  late final AnimationController _cursorPulse;

  @override
  void initState() {
    super.initState();
    _cursorPulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );

    if (widget.alreadyRevealed || widget.text.isEmpty) {
      _visibleLength = widget.text.length;
      _isStreaming = false;
    } else {
      _visibleLength = 0;
      _isStreaming = true;
      _cursorPulse.repeat(reverse: true);
      _startStreaming();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_isStreaming && MediaQuery.disableAnimationsOf(context)) {
      _finishImmediately(notifyParent: true);
    }
  }

  void _startStreaming() {
    final total = widget.text.length;
    final stepSize = (total / 14).ceil().clamp(8, 48);

    _streamTimer = Timer.periodic(const Duration(milliseconds: 14), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (MediaQuery.disableAnimationsOf(context)) {
        _finishImmediately(notifyParent: true);
        return;
      }
      setState(() {
        _visibleLength = (_visibleLength + stepSize).clamp(0, total);
      });
      widget.onProgress?.call();
      if (_visibleLength >= total) {
        _finishImmediately(notifyParent: true);
      }
    });
  }

  void _finishImmediately({bool notifyParent = false}) {
    _streamTimer?.cancel();
    _cursorPulse.stop();
    if (!mounted) return;
    setState(() {
      _visibleLength = widget.text.length;
      _isStreaming = false;
    });
    if (notifyParent) {
      widget.onCompleted?.call();
    }
  }

  @override
  void didUpdateWidget(covariant StreamingAiText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.alreadyRevealed && _isStreaming) {
      _finishImmediately();
    } else if (oldWidget.text != widget.text) {
      _streamTimer?.cancel();
      if (widget.alreadyRevealed) {
        _visibleLength = widget.text.length;
        _isStreaming = false;
      } else {
        _visibleLength = 0;
        _isStreaming = true;
        _cursorPulse.repeat(reverse: true);
        _startStreaming();
      }
    }
  }

  @override
  void dispose() {
    _streamTimer?.cancel();
    _cursorPulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    var safeEnd = _visibleLength.clamp(0, widget.text.length);
    if (safeEnd > 0 && safeEnd < widget.text.length) {
      final prevUnit = widget.text.codeUnitAt(safeEnd - 1);
      if (prevUnit >= 0xD800 && prevUnit <= 0xDBFF) {
        safeEnd = (safeEnd + 1).clamp(0, widget.text.length);
      }
    }
    final shownText = widget.text.substring(0, safeEnd);

    return GestureDetector(
      onTap: _isStreaming ? () => _finishImmediately(notifyParent: true) : null,
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(text: shownText, style: widget.style),
            if (_isStreaming)
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: FadeTransition(
                  opacity: Tween<double>(
                    begin: 0.25,
                    end: 1.0,
                  ).animate(_cursorPulse),
                  child: Container(
                    width: 8,
                    height: 8,
                    margin: const EdgeInsets.only(left: 4),
                    decoration: BoxDecoration(
                      color: widget.cursorColor,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: widget.cursorColor.withValues(alpha: 0.55),
                          blurRadius: 6,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Continuous top & bottom viewport alpha mask across the chat scroll view.
class FullChatScrollMask extends StatelessWidget {
  final ValueNotifier<({bool hasTop, bool hasBottom})> edgeNotifier;
  final bool isStandalone;
  final double topOverlayInset;
  final double composerReserve;
  final bool reduceMotion;
  final Widget child;

  const FullChatScrollMask({
    super.key,
    required this.edgeNotifier,
    required this.isStandalone,
    required this.topOverlayInset,
    required this.composerReserve,
    required this.reduceMotion,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final animDuration =
        reduceMotion ? Duration.zero : const Duration(milliseconds: 200);

    return LayoutBuilder(
      builder: (context, constraints) {
        final h = math.max(constraints.maxHeight, 120.0);

        return ValueListenableBuilder<({bool hasTop, bool hasBottom})>(
          valueListenable: edgeNotifier,
          child: child,
          builder: (context, edges, listChild) {
            return TweenAnimationBuilder<double>(
              tween: Tween<double>(end: edges.hasTop ? 1.0 : 0.0),
              duration: animDuration,
              curve: Curves.easeOutCubic,
              child: listChild,
              builder: (context, topAmount, innerChild) {
                return TweenAnimationBuilder<double>(
                  tween: Tween<double>(end: edges.hasBottom ? 1.0 : 0.0),
                  duration: animDuration,
                  curve: Curves.easeOutCubic,
                  child: innerChild,
                  builder: (context, bottomAmount, maskedChild) {
                    final topStartPx =
                        isStandalone ? 0.0 : (topOverlayInset * 0.18);
                    final topMidPx = topStartPx +
                        (isStandalone ? 14.0 : 28.0) +
                        28.0 * topAmount;
                    final topEndPx = topStartPx +
                        (isStandalone ? 28.0 : topOverlayInset * 0.85) +
                        56.0 * topAmount;

                    final bottomStartPx =
                        h - composerReserve - 10.0 - 52.0 * bottomAmount;
                    final bottomMidPx =
                        bottomStartPx + 16.0 + 26.0 * bottomAmount;
                    final bottomEndPx = h - composerReserve * 0.36;

                    final s1 = (topStartPx / h).clamp(0.0, 0.20);
                    final s2 = (topMidPx / h).clamp(s1 + 0.005, 0.30);
                    final s3 = (topEndPx / h).clamp(s2 + 0.005, 0.38);
                    final s4 = (bottomStartPx / h).clamp(s3 + 0.04, 0.90);
                    final s5 = (bottomMidPx / h).clamp(s4 + 0.005, 0.96);
                    final s6 = (bottomEndPx / h).clamp(s5 + 0.005, 1.0);

                    return ShaderMask(
                      blendMode: BlendMode.dstIn,
                      shaderCallback: (rect) {
                        return LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: const [
                            Colors.transparent,
                            Colors.transparent,
                            Color(0x73FFFFFF),
                            Colors.white,
                            Colors.white,
                            Color(0x73FFFFFF),
                            Colors.transparent,
                            Colors.transparent,
                          ],
                          stops: [0.0, s1, s2, s3, s4, s5, s6, 1.0],
                        ).createShader(rect);
                      },
                      child: maskedChild,
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }
}

/// Natural upward-spring bubble entrance animation.
class ChatBubbleEntrance extends StatefulWidget {
  final Widget child;
  final bool isUser;
  final bool animate;

  const ChatBubbleEntrance({
    super.key,
    required this.child,
    required this.isUser,
    this.animate = true,
  });

  @override
  State<ChatBubbleEntrance> createState() => _ChatBubbleEntranceState();
}

class _ChatBubbleEntranceState extends State<ChatBubbleEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fade;
  late final Animation<Offset> _slide;
  late final Animation<double> _scale;
  late final bool _playEntrance;

  @override
  void initState() {
    super.initState();
    _playEntrance = widget.animate;
    _controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: widget.isUser ? 240 : 300),
    );
    _fade = CurvedAnimation(parent: _controller, curve: Curves.easeOut);
    _slide = Tween<Offset>(
      begin: Offset(0, widget.isUser ? 0.14 : 0.06),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));
    _scale = Tween<double>(
      begin: widget.isUser ? 0.96 : 0.985,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));
    if (_playEntrance) {
      _controller.forward();
    } else {
      _controller.value = 1.0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_playEntrance || MediaQuery.disableAnimationsOf(context)) {
      return widget.child;
    }
    return FadeTransition(
      opacity: _fade,
      child: SlideTransition(
        position: _slide,
        child: ScaleTransition(
          scale: _scale,
          alignment: widget.isUser
              ? Alignment.bottomRight
              : Alignment.bottomLeft,
          child: widget.child,
        ),
      ),
    );
  }
}

/// Softly breathing welcome sparkle orb backed by [AiSparkOrb].
class EmptyChatHeroOrb extends StatefulWidget {
  const EmptyChatHeroOrb({super.key});

  @override
  State<EmptyChatHeroOrb> createState() => _EmptyChatHeroOrbState();
}

class _EmptyChatHeroOrbState extends State<EmptyChatHeroOrb>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2800),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = reduceMotion
            ? 0.5
            : Curves.easeInOutSine.transform(_controller.value);
        return Transform.scale(scale: 0.96 + t * 0.06, child: child);
      },
      child: const AiSparkOrb(size: 62, borderRadius: 18, iconSize: 28),
    );
  }
}
