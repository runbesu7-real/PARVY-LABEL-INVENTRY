import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

/// Gradient-masked headline text.
class QuantixGradientText extends StatelessWidget {
  final String text;
  final TextStyle style;
  final bool isDark;
  final int maxLines;
  final TextOverflow overflow;

  const QuantixGradientText(
    this.text, {
    super.key,
    required this.style,
    required this.isDark,
    this.maxLines = 2,
    this.overflow = TextOverflow.ellipsis,
  });

  @override
  Widget build(BuildContext context) {
    final colors = isDark
        ? const [Color(0xFFFFFFFF), Color(0xFFE4E6F0), Color(0xFF9EA3B8)]
        : const [Color(0xFF0F121E), Color(0xFF282F4B), Color(0xFF5459E8)];

    return ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (bounds) => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: colors,
        stops: const [0.0, 0.55, 1.0],
      ).createShader(Rect.fromLTWH(0, 0, bounds.width, bounds.height)),
      child: Text(
        text,
        style: style.copyWith(color: Colors.white),
        maxLines: maxLines,
        overflow: overflow,
      ),
    );
  }
}

/// Two-tone numeric readout (primary figure + muted unit suffix).
class QuantixSplitMetric extends StatelessWidget {
  final String primaryText;
  final String? secondaryText;
  final double fontSize;
  final bool isDark;
  final Color? primaryColor;

  const QuantixSplitMetric({
    super.key,
    required this.primaryText,
    this.secondaryText,
    this.fontSize = 24,
    required this.isDark,
    this.primaryColor,
  });

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: primaryText,
            style: AppTypography.numeric(
              isDark,
              size: fontSize,
              weight: FontWeight.w700,
              color: primaryColor ?? AppColors.textPrimary(isDark),
              letterSpacing: -0.6,
            ),
          ),
          if (secondaryText != null && secondaryText!.isNotEmpty)
            TextSpan(
              text: secondaryText,
              style: AppTypography.numeric(
                isDark,
                size: fontSize * 0.72,
                weight: FontWeight.w600,
                color: AppColors.textTertiary(isDark),
                letterSpacing: -0.2,
              ),
            ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

enum QuantixBadgeTone { positive, negative, warning, info, primary, neutral }

/// Quantix-style translucent status pill.
class QuantixStatusPill extends StatelessWidget {
  final String label;
  final QuantixBadgeTone tone;
  final IconData? icon;
  final bool compact;

  const QuantixStatusPill({
    super.key,
    required this.label,
    this.tone = QuantixBadgeTone.neutral,
    this.icon,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final (fg, bg) = switch (tone) {
      QuantixBadgeTone.positive => (AppColors.successTone(isDark), AppColors.successSoft(isDark)),
      QuantixBadgeTone.negative => (AppColors.errorTone(isDark), AppColors.errorSoft(isDark)),
      QuantixBadgeTone.warning => (AppColors.warningTone(isDark), AppColors.warningSoft(isDark)),
      QuantixBadgeTone.info => (AppColors.infoTone(isDark), AppColors.infoSoft(isDark)),
      QuantixBadgeTone.primary => (AppColors.primary(isDark), AppColors.primarySoft(isDark)),
      QuantixBadgeTone.neutral => (AppColors.textSecondary(isDark), AppColors.surfaceNested(isDark)),
    };

    return Container(
      padding: EdgeInsets.symmetric(horizontal: compact ? 7 : 9, vertical: compact ? 3 : 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: fg.withValues(alpha: isDark ? 0.28 : 0.22), width: 1.0),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: compact ? 11 : 12.5, color: fg),
            SizedBox(width: compact ? 3.5 : 4.5),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.label(
                isDark,
                size: compact ? 10.5 : 11,
                weight: FontWeight.w700,
                color: fg,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Pulsing live dot indicator (respects system reduced-motion setting).
class QuantixLiveDot extends StatefulWidget {
  final Color color;
  final double size;
  final bool pulse;

  const QuantixLiveDot({
    super.key,
    required this.color,
    this.size = 7,
    this.pulse = true,
  });

  @override
  State<QuantixLiveDot> createState() => _QuantixLiveDotState();
}

class _QuantixLiveDotState extends State<QuantixLiveDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    );
    if (widget.pulse) _controller.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant QuantixLiveDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.pulse && !_controller.isAnimating) {
      _controller.repeat(reverse: true);
    } else if (!widget.pulse && _controller.isAnimating) {
      _controller.stop();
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
    if (reduceMotion || !widget.pulse) {
      return Container(
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(shape: BoxShape.circle, color: widget.color),
      );
    }

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = Curves.easeInOut.transform(_controller.value);
        return SizedBox(
          width: widget.size * 2,
          height: widget.size * 2,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: widget.size * (1.2 + t * 0.7),
                height: widget.size * (1.2 + t * 0.7),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.color.withValues(alpha: 0.32 * (1 - t * 0.6)),
                ),
              ),
              Container(
                width: widget.size,
                height: widget.size,
                decoration: BoxDecoration(shape: BoxShape.circle, color: widget.color),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Staggered fade + subtle slide entrance animation (respects reduced motion).
class QuantixEntrance extends StatefulWidget {
  final Widget child;
  final int index;
  final Duration duration;

  const QuantixEntrance({
    super.key,
    required this.child,
    this.index = 0,
    this.duration = const Duration(milliseconds: 360),
  });

  @override
  State<QuantixEntrance> createState() => _QuantixEntranceState();
}

class _QuantixEntranceState extends State<QuantixEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fade;
  late final Animation<Offset> _slide;
  Timer? _delayTimer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
    _fade = CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic);
    _slide = Tween<Offset>(begin: const Offset(0, 0.04), end: Offset.zero)
        .animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));

    final delayMs = (widget.index.clamp(0, 6)) * 38;
    if (delayMs == 0) {
      _controller.forward();
    } else {
      _delayTimer = Timer(Duration(milliseconds: delayMs), () {
        if (mounted) _controller.forward();
      });
    }
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    return FadeTransition(
      opacity: _fade,
      child: SlideTransition(position: _slide, child: widget.child),
    );
  }
}

/// Smooth glowing area sparkline.
class QuantixSparkline extends StatefulWidget {
  final List<double> points;
  final Color color;
  final double height;
  final bool animate;

  const QuantixSparkline({
    super.key,
    required this.points,
    required this.color,
    this.height = 44,
    this.animate = true,
  });

  @override
  State<QuantixSparkline> createState() => _QuantixSparklineState();
}

class _QuantixSparklineState extends State<QuantixSparkline>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    if (widget.animate) {
      _controller.forward();
    } else {
      _controller.value = 1.0;
    }
  }

  @override
  void didUpdateWidget(covariant QuantixSparkline oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.points != widget.points && widget.animate) {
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
    return SizedBox(
      height: widget.height,
      width: double.infinity,
      child: reduceMotion
          ? CustomPaint(
              painter: _QuantixSparklinePainter(
                points: widget.points,
                color: widget.color,
                progress: 1.0,
              ),
            )
          : AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                return CustomPaint(
                  painter: _QuantixSparklinePainter(
                    points: widget.points,
                    color: widget.color,
                    progress: Curves.easeOutCubic.transform(_controller.value),
                  ),
                );
              },
            ),
    );
  }
}

class _QuantixSparklinePainter extends CustomPainter {
  final List<double> points;
  final Color color;
  final double progress;

  _QuantixSparklinePainter({
    required this.points,
    required this.color,
    required this.progress,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2 || size.width <= 0 || size.height <= 0) return;

    final minV = points.reduce(math.min);
    final maxV = points.reduce(math.max);
    final range = (maxV - minV).abs() < 0.0001 ? 1.0 : (maxV - minV);

    const padTop = 6.0;
    const padBot = 4.0;
    final usableH = size.height - padTop - padBot;

    final offsets = <Offset>[];
    for (int i = 0; i < points.length; i++) {
      final x = (i / (points.length - 1)) * size.width;
      final norm = (points[i] - minV) / range;
      final y = padTop + usableH * (1.0 - norm);
      offsets.add(Offset(x, y));
    }

    final linePath = Path()..moveTo(offsets.first.dx, offsets.first.dy);
    for (int i = 0; i < offsets.length - 1; i++) {
      final p0 = offsets[i];
      final p1 = offsets[i + 1];
      final midX = (p0.dx + p1.dx) / 2;
      linePath.cubicTo(midX, p0.dy, midX, p1.dy, p1.dx, p1.dy);
    }

    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, size.width * progress + 6, size.height));

    final fillPath = Path.from(linePath)
      ..lineTo(offsets.last.dx, size.height)
      ..lineTo(offsets.first.dx, size.height)
      ..close();

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          color.withValues(alpha: 0.24),
          color.withValues(alpha: 0.02),
          color.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawPath(fillPath, fillPaint);

    final glowPaint = Paint()
      ..color = color.withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
    canvas.drawPath(linePath, glowPaint);

    final strokePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(linePath, strokePaint);

    if (progress > 0.92) {
      final end = offsets.last;
      canvas.drawCircle(end, 5.5, Paint()..color = color.withValues(alpha: 0.25));
      canvas.drawCircle(end, 3.0, Paint()..color = Colors.white);
      canvas.drawCircle(end, 2.0, Paint()..color = color);
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _QuantixSparklinePainter oldDelegate) =>
      oldDelegate.points != points ||
      oldDelegate.color != color ||
      oldDelegate.progress != progress;
}
