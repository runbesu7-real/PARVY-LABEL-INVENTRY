import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Atmospheric Quantix-style background with subtle top-left cool-indigo radial glow
class QuantixAmbientBackground extends StatelessWidget {
  final Widget child;
  final bool isDark;

  const QuantixAmbientBackground({
    super.key,
    required this.child,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: AppColors.canvas(isDark),
            ),
          ),
        ),
        Positioned(
          top: -120,
          left: -80,
          right: -40,
          height: 360,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(-0.55, -0.45),
                  radius: 1.15,
                  colors: [
                    AppColors.ambientTop(isDark).withValues(alpha: isDark ? 0.85 : 0.90),
                    AppColors.ambientTop(isDark).withValues(alpha: isDark ? 0.25 : 0.35),
                    AppColors.canvas(isDark).withValues(alpha: 0.0),
                  ],
                  stops: const [0.0, 0.48, 1.0],
                ),
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

/// Elevated Quantix card with hairline border, specular top sheen, and ambient shadow
class QuantixSurfaceCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final bool highlighted;
  final Color? customBorderColor;

  const QuantixSurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.borderRadius = 16,
    this.highlighted = false,
    this.customBorderColor,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final borderColor = customBorderColor ??
        (highlighted
            ? AppColors.primary(isDark).withValues(alpha: 0.45)
            : AppColors.border(isDark));

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        color: AppColors.surface(isDark),
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(color: borderColor, width: 1.0),
        boxShadow: AppColors.cardShadow(isDark),
        gradient: isDark
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  AppColors.surfaceElevatedDark.withValues(alpha: 0.55),
                  AppColors.surfaceDark,
                ],
              )
            : null,
      ),
      padding: padding,
      child: child,
    );
  }
}

/// Gradient-masked headline text matching the Quantix "Live Crypto Updates" aesthetic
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
        ? const [
            Color(0xFFFFFFFF),
            Color(0xFFE4E6F0),
            Color(0xFF9EA3B8),
          ]
        : const [
            Color(0xFF0F121E),
            Color(0xFF282F4B),
            Color(0xFF5459E8),
          ];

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

/// Two-tone numeric readout (e.g. "12,450" crisp primary + " units" muted slate)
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

/// Quantix-style translucent status pill (matches +1.09% / -2.01% / Beta badges)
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
    late final Color fg;
    late final Color bg;

    switch (tone) {
      case QuantixBadgeTone.positive:
        fg = AppColors.successTone(isDark);
        bg = AppColors.successSoft(isDark);
        break;
      case QuantixBadgeTone.negative:
        fg = AppColors.errorTone(isDark);
        bg = AppColors.errorSoft(isDark);
        break;
      case QuantixBadgeTone.warning:
        fg = AppColors.warningTone(isDark);
        bg = AppColors.warningSoft(isDark);
        break;
      case QuantixBadgeTone.info:
        fg = AppColors.infoTone(isDark);
        bg = AppColors.infoSoft(isDark);
        break;
      case QuantixBadgeTone.primary:
        fg = AppColors.primary(isDark);
        bg = AppColors.primarySoft(isDark);
        break;
      case QuantixBadgeTone.neutral:
        fg = AppColors.textSecondary(isDark);
        bg = AppColors.surfaceNested(isDark);
        break;
    }

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 7 : 9,
        vertical: compact ? 3 : 4,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: fg.withValues(alpha: isDark ? 0.28 : 0.22),
          width: 1.0,
        ),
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

/// Pulsing live dot indicator (respects system reduced-motion setting)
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
    if (widget.pulse) {
      _controller.repeat(reverse: true);
    }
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
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: widget.color,
        ),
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
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.color,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Staggered fade + subtle slide entrance animation (respects reduced motion)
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

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
    _fade = CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic);
    _slide = Tween<Offset>(
      begin: const Offset(0, 0.04),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));

    final delayMs = (widget.index.clamp(0, 6)) * 38;
    if (delayMs == 0) {
      _controller.forward();
    } else {
      Future.delayed(Duration(milliseconds: delayMs), () {
        if (mounted) _controller.forward();
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return widget.child;
    }
    return FadeTransition(
      opacity: _fade,
      child: SlideTransition(
        position: _slide,
        child: widget.child,
      ),
    );
  }
}

/// Smooth Quantix-style glowing area sparkline (inspired by BTC/ETH cards in screenshot)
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

    final padTop = 6.0;
    final padBot = 4.0;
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

    // Area fill gradient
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

    // Subtle glow under line
    final glowPaint = Paint()
      ..color = color.withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
    canvas.drawPath(linePath, glowPaint);

    // Crisp vector stroke
    final strokePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(linePath, strokePaint);

    // Endpoint glowing dot
    if (progress > 0.92) {
      final end = offsets.last;
      canvas.drawCircle(
        end,
        5.5,
        Paint()..color = color.withValues(alpha: 0.25),
      );
      canvas.drawCircle(
        end,
        3.0,
        Paint()..color = Colors.white,
      );
      canvas.drawCircle(
        end,
        2.0,
        Paint()..color = color,
      );
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _QuantixSparklinePainter oldDelegate) =>
      oldDelegate.points != points ||
      oldDelegate.color != color ||
      oldDelegate.progress != progress;
}

/// Consistent 1.65px-stroke Quantix minimalist vector icons
enum QuantixIconKind {
  dashboard,
  deduct,
  ledger,
  catalog,
  sync,
  spark,
  palette,
  search,
  trends,
  beaker,
}

class QuantixVectorIcon extends StatelessWidget {
  final QuantixIconKind kind;
  final Color color;
  final double size;
  final bool filled;

  const QuantixVectorIcon({
    super.key,
    required this.kind,
    required this.color,
    this.size = 20,
    this.filled = false,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _QuantixIconPainter(
          kind: kind,
          color: color,
          filled: filled,
        ),
      ),
    );
  }
}

class _QuantixIconPainter extends CustomPainter {
  final QuantixIconKind kind;
  final Color color;
  final bool filled;

  _QuantixIconPainter({
    required this.kind,
    required this.color,
    required this.filled,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 24.0;
    canvas.save();
    canvas.scale(scale, scale);

    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.65
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final fill = Paint()
      ..color = color.withValues(alpha: 0.16)
      ..style = PaintingStyle.fill;

    switch (kind) {
      case QuantixIconKind.dashboard:
        final rects = [
          const Rect.fromLTWH(3.5, 3.5, 7, 7),
          const Rect.fromLTWH(13.5, 3.5, 7, 7),
          const Rect.fromLTWH(3.5, 13.5, 7, 7),
          const Rect.fromLTWH(13.5, 13.5, 7, 7),
        ];
        for (final r in rects) {
          final rr = RRect.fromRectAndRadius(r, const Radius.circular(2));
          if (filled) canvas.drawRRect(rr, fill);
          canvas.drawRRect(rr, stroke);
        }
        break;

      case QuantixIconKind.deduct:
        final box = RRect.fromRectAndRadius(
          const Rect.fromLTWH(3.5, 3.5, 17, 17),
          const Radius.circular(4.5),
        );
        if (filled) canvas.drawRRect(box, fill);
        canvas.drawRRect(box, stroke);
        canvas.drawLine(const Offset(8, 12), const Offset(16, 12), stroke);
        break;

      case QuantixIconKind.ledger:
        final doc = RRect.fromRectAndRadius(
          const Rect.fromLTWH(4.5, 3, 15, 18),
          const Radius.circular(3),
        );
        if (filled) canvas.drawRRect(doc, fill);
        canvas.drawRRect(doc, stroke);
        canvas.drawLine(const Offset(8.5, 8.5), const Offset(15.5, 8.5), stroke);
        canvas.drawLine(const Offset(8.5, 12.5), const Offset(15.5, 12.5), stroke);
        canvas.drawLine(const Offset(8.5, 16.5), const Offset(12.5, 16.5), stroke);
        break;

      case QuantixIconKind.catalog:
        // Hex / 3D cube outline matching Quantix minimalist geometry
        final hex = Path()
          ..moveTo(12, 2.8)
          ..lineTo(20, 7.2)
          ..lineTo(20, 16.8)
          ..lineTo(12, 21.2)
          ..lineTo(4, 16.8)
          ..lineTo(4, 7.2)
          ..close();
        if (filled) canvas.drawPath(hex, fill);
        canvas.drawPath(hex, stroke);
        canvas.drawLine(const Offset(4, 7.2), const Offset(12, 11.8), stroke);
        canvas.drawLine(const Offset(20, 7.2), const Offset(12, 11.8), stroke);
        canvas.drawLine(const Offset(12, 11.8), const Offset(12, 21.2), stroke);
        break;

      case QuantixIconKind.sync:
        // Dual directional exchange arrows like Quantix "Transactions"
        final top = Path()
          ..moveTo(4.5, 8.5)
          ..lineTo(19.5, 8.5)
          ..moveTo(15.5, 4.5)
          ..lineTo(19.5, 8.5)
          ..lineTo(15.5, 12.5);
        final bot = Path()
          ..moveTo(19.5, 16)
          ..lineTo(4.5, 16)
          ..moveTo(8.5, 12)
          ..lineTo(4.5, 16)
          ..lineTo(8.5, 20);
        canvas.drawPath(top, stroke);
        canvas.drawPath(bot, stroke);
        break;

      case QuantixIconKind.spark:
        final star = Path()
          ..moveTo(12, 2.8)
          ..cubicTo(12, 7.8, 14.2, 10, 19.2, 10)
          ..cubicTo(14.2, 10, 12, 12.2, 12, 17.2)
          ..cubicTo(12, 12.2, 9.8, 10, 4.8, 10)
          ..cubicTo(9.8, 10, 12, 7.8, 12, 2.8)
          ..close();
        canvas.drawPath(star, filled ? (Paint()..color = color) : stroke);
        canvas.drawCircle(
          const Offset(18, 17.5),
          1.4,
          Paint()..color = color,
        );
        break;

      case QuantixIconKind.palette:
        final circle = Path()
          ..addOval(Rect.fromCircle(center: const Offset(12, 12), radius: 8.5));
        if (filled) canvas.drawPath(circle, fill);
        canvas.drawPath(circle, stroke);
        canvas.drawCircle(const Offset(9, 9.5), 1.1, Paint()..color = color);
        canvas.drawCircle(const Offset(14.5, 9), 1.1, Paint()..color = color);
        canvas.drawCircle(const Offset(15.5, 14), 1.1, Paint()..color = color);
        break;

      case QuantixIconKind.search:
        canvas.drawCircle(const Offset(11, 11), 6.5, stroke);
        canvas.drawLine(const Offset(16, 16), const Offset(20.5, 20.5), stroke);
        break;

      case QuantixIconKind.trends:
        final frame = RRect.fromRectAndRadius(
          const Rect.fromLTWH(3.5, 4, 17, 16),
          const Radius.circular(3.5),
        );
        if (filled) canvas.drawRRect(frame, fill);
        canvas.drawRRect(frame, stroke);
        final trend = Path()
          ..moveTo(7, 14.5)
          ..lineTo(10.5, 11)
          ..lineTo(13.5, 13.5)
          ..lineTo(17, 9);
        canvas.drawPath(trend, stroke);
        break;

      case QuantixIconKind.beaker:
        // Rim & laboratory beaker body with liquid level and graduation ticks
        canvas.drawLine(const Offset(6.5, 4), const Offset(17.5, 4), stroke);
        final body = Path()
          ..moveTo(8, 4)
          ..lineTo(8, 17.5)
          ..quadraticBezierTo(8, 20.5, 11, 20.5)
          ..lineTo(14.5, 20.5)
          ..quadraticBezierTo(17, 20.5, 17, 17.5)
          ..lineTo(17, 4);
        canvas.drawPath(body, stroke);
        // Liquid wave fill
        final liquid = Path()
          ..moveTo(8.3, 13.2)
          ..quadraticBezierTo(10.5, 12.2, 12.5, 13.4)
          ..quadraticBezierTo(14.6, 14.4, 16.7, 13.0)
          ..lineTo(16.7, 17.5)
          ..quadraticBezierTo(16.7, 20.2, 14.4, 20.2)
          ..lineTo(11.1, 20.2)
          ..quadraticBezierTo(8.3, 20.2, 8.3, 17.5)
          ..close();
        canvas.drawPath(
          liquid,
          Paint()
            ..color = color.withValues(alpha: 0.28)
            ..style = PaintingStyle.fill,
        );
        canvas.drawPath(
          Path()
            ..moveTo(8.3, 13.2)
            ..quadraticBezierTo(10.5, 12.2, 12.5, 13.4)
            ..quadraticBezierTo(14.6, 14.4, 16.7, 13.0),
          stroke,
        );
        // Graduation ticks
        canvas.drawLine(const Offset(13.5, 8), const Offset(16.5, 8), stroke);
        canvas.drawLine(const Offset(14.2, 10.6), const Offset(16.5, 10.6), stroke);
        break;
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _QuantixIconPainter oldDelegate) =>
      oldDelegate.kind != kind ||
      oldDelegate.color != color ||
      oldDelegate.filled != filled;
}
