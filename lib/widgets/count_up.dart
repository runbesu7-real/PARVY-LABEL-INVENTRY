import 'dart:async';

import 'package:flutter/material.dart';

import '../utils/formatters.dart';

/// Smoothly animates numeric text from [from] to [to] using easing curves,
/// optional delay, prefixes, suffixes, separators, and decimals.
class CountUp extends StatefulWidget {
  final num to;
  final num from;
  final Duration duration;
  final Duration delay;
  final Curve curve;
  final String prefix;
  final String suffix;
  final String separator;
  final int decimals;
  final TextStyle? style;
  final TextAlign? textAlign;
  final TextOverflow? overflow;
  final int? maxLines;

  const CountUp({
    super.key,
    required this.to,
    this.from = 0,
    this.duration = const Duration(milliseconds: 1100),
    this.delay = Duration.zero,
    this.curve = Curves.easeOutCubic,
    this.prefix = '',
    this.suffix = '',
    this.separator = ',',
    this.decimals = 0,
    this.style,
    this.textAlign,
    this.overflow,
    this.maxLines,
  });

  @override
  State<CountUp> createState() => _CountUpState();
}

class _CountUpState extends State<CountUp> with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _animation;
  Timer? _delayTimer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
    _animation = Tween<double>(
      begin: widget.from.toDouble(),
      end: widget.to.toDouble(),
    ).animate(CurvedAnimation(parent: _controller, curve: widget.curve));

    if (widget.delay == Duration.zero) {
      _controller.forward();
    } else {
      _delayTimer = Timer(widget.delay, () {
        if (mounted) _controller.forward();
      });
    }
  }

  @override
  void didUpdateWidget(covariant CountUp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.to != widget.to) {
      _animation = Tween<double>(
        begin: _animation.value,
        end: widget.to.toDouble(),
      ).animate(CurvedAnimation(parent: _controller, curve: widget.curve));
      _controller.duration = widget.duration;
      _controller.forward(from: 0.0);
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
    return AnimatedBuilder(
      animation: _animation,
      builder: (context, child) {
        final formatted = AppFormatters.formatNumber(
          _animation.value,
          decimals: widget.decimals,
          separator: widget.separator,
        );
        return Text(
          '${widget.prefix}$formatted${widget.suffix}',
          style: widget.style,
          textAlign: widget.textAlign,
          overflow: widget.overflow,
          maxLines: widget.maxLines,
        );
      },
    );
  }
}
