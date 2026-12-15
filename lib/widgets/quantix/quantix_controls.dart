import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/app_theme.dart';
import 'quantix_glass.dart';

/// Option descriptor for [QuantixLiquidSegmentedSwitch].
class QuantixLiquidSegment<T> {
  final T value;
  final String label;
  final String? sublabel;
  final IconData? icon;

  const QuantixLiquidSegment({
    required this.value,
    required this.label,
    this.sublabel,
    this.icon,
  });
}

/// Fluid morphing Liquid Glass multi-segment switching bar.
class QuantixLiquidSegmentedSwitch<T> extends StatefulWidget {
  final List<QuantixLiquidSegment<T>> segments;
  final T value;
  final ValueChanged<T> onChanged;
  final double borderRadius;
  final double minHeight;

  const QuantixLiquidSegmentedSwitch({
    super.key,
    required this.segments,
    required this.value,
    required this.onChanged,
    this.borderRadius = 20,
    this.minHeight = 46,
  });

  @override
  State<QuantixLiquidSegmentedSwitch<T>> createState() =>
      _QuantixLiquidSegmentedSwitchState<T>();
}

class _QuantixLiquidSegmentedSwitchState<T>
    extends State<QuantixLiquidSegmentedSwitch<T>>
    with SingleTickerProviderStateMixin {
  late final AnimationController _slideController;
  late double _fromIndex;
  late double _toIndex;
  bool _isDragging = false;
  double? _dragIndex;

  int get _selectedIndex {
    final idx = widget.segments.indexWhere((s) => s.value == widget.value);
    return idx < 0 ? 0 : idx;
  }

  @override
  void initState() {
    super.initState();
    final initial = _selectedIndex.toDouble();
    _fromIndex = initial;
    _toIndex = initial;
    _slideController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
      value: 1.0,
    );
  }

  @override
  void didUpdateWidget(covariant QuantixLiquidSegmentedSwitch<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextIdx = _selectedIndex.toDouble();
    if (!_isDragging && (nextIdx - _toIndex).abs() > 0.001) {
      _fromIndex = _currentPos;
      _toIndex = nextIdx;
      _slideController.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _slideController.dispose();
    super.dispose();
  }

  double get _currentPos {
    if (_isDragging && _dragIndex != null) return _dragIndex!;
    final t = Curves.easeOutCubic.transform(_slideController.value);
    return ui.lerpDouble(_fromIndex, _toIndex, t) ?? _toIndex;
  }

  void _handleDrag(Offset localPos, double trackWidth) {
    if (widget.segments.length < 2 || trackWidth <= 0) return;
    final maxIdx = (widget.segments.length - 1).toDouble();
    final raw = ((localPos.dx / trackWidth) * widget.segments.length - 0.5).clamp(0.0, maxIdx);
    setState(() {
      _isDragging = true;
      _dragIndex = raw;
    });
  }

  void _endDrag() {
    if (!_isDragging) return;
    final pos = _dragIndex ?? _selectedIndex.toDouble();
    final targetIdx = pos.round().clamp(0, widget.segments.length - 1);
    setState(() {
      _isDragging = false;
      _fromIndex = pos;
      _toIndex = targetIdx.toDouble();
    });
    _slideController.forward(from: 0.0);
    if (widget.segments[targetIdx].value != widget.value) {
      HapticFeedback.selectionClick();
      widget.onChanged(widget.segments[targetIdx].value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.segments.length;
    if (count == 0) return const SizedBox.shrink();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final innerRadius = math.max(0.0, widget.borderRadius - 4);

    return LayoutBuilder(
      builder: (context, constraints) {
        final trackW = math.max(constraints.maxWidth - 8, 1.0);
        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragStart: reduceMotion ? null : (d) => _handleDrag(d.localPosition, trackW),
          onHorizontalDragUpdate: reduceMotion ? null : (d) => _handleDrag(d.localPosition, trackW),
          onHorizontalDragEnd: reduceMotion ? null : (_) => _endDrag(),
          onHorizontalDragCancel: reduceMotion ? null : _endDrag,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(widget.borderRadius),
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF0D1425).withValues(alpha: 0.54)
                      : const Color(0xFFE2E8F0).withValues(alpha: 0.56),
                  borderRadius: BorderRadius.circular(widget.borderRadius),
                  border: Border.all(
                    color: isDark
                        ? AppColors.glassRimSoft(true)
                        : Colors.white.withValues(alpha: 0.85),
                    width: 1.0,
                  ),
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Positioned.fill(
                      child: AnimatedBuilder(
                        animation: _slideController,
                        builder: (context, _) {
                          final pos = reduceMotion ? _selectedIndex.toDouble() : _currentPos;
                          final alignX = count <= 1 ? 0.0 : -1.0 + (pos / (count - 1)) * 2.0;
                          final flightMorph = reduceMotion
                              ? 0.0
                              : (_isDragging ? 0.72 : math.sin(_slideController.value * math.pi));
                          return Align(
                            alignment: Alignment(alignX.clamp(-1.0, 1.0), 0),
                            child: FractionallySizedBox(
                              widthFactor: 1.0 / count,
                              heightFactor: 1.0,
                              child: QuantixLiquidDropletLens(
                                borderRadius: innerRadius,
                                isDark: isDark,
                                morphAmount: flightMorph,
                                radiantTint: true,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    Row(
                      children: List.generate(count, (i) {
                        final seg = widget.segments[i];
                        final selected = i == _selectedIndex;
                        final activeColor =
                            isDark ? AppColors.textPrimaryDark : const Color(0xFF3730A3);
                        final inactiveColor = AppColors.textSecondary(isDark);

                        return Expanded(
                          child: Semantics(
                            button: true,
                            selected: selected,
                            label: seg.sublabel != null ? '${seg.label}, ${seg.sublabel}' : seg.label,
                            child: InkWell(
                              onTap: () {
                                if (!selected) {
                                  HapticFeedback.selectionClick();
                                  widget.onChanged(seg.value);
                                }
                              },
                              borderRadius: BorderRadius.circular(innerRadius),
                              child: ConstrainedBox(
                                constraints: BoxConstraints(minHeight: widget.minHeight),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                                  child: AnimatedScale(
                                    scale: (selected && !reduceMotion) ? 1.03 : 1.0,
                                    duration: const Duration(milliseconds: 180),
                                    curve: Curves.easeOutCubic,
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (seg.icon != null) ...[
                                            Icon(
                                              seg.icon,
                                              size: 18,
                                              color: selected
                                                  ? (isDark ? Colors.white : activeColor)
                                                  : inactiveColor,
                                            ),
                                            const SizedBox(height: 3),
                                          ],
                                          Text(
                                            seg.label,
                                            maxLines: 1,
                                            style: AppTypography.label(
                                              isDark,
                                              size: 12,
                                              weight: selected ? FontWeight.w700 : FontWeight.w500,
                                              color: selected ? activeColor : inactiveColor,
                                            ),
                                          ),
                                          if (seg.sublabel != null) ...[
                                            const SizedBox(height: 1),
                                            Text(
                                              seg.sublabel!,
                                              maxLines: 1,
                                              style: AppTypography.label(
                                                isDark,
                                                size: 10,
                                                weight: FontWeight.w600,
                                                color: selected
                                                    ? AppColors.primary(isDark)
                                                    : AppColors.textTertiary(isDark),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      }),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// iOS-style Liquid Glass On/Off switch with elastic thumb elongation.
class QuantixLiquidSwitch extends StatefulWidget {
  final bool value;
  final ValueChanged<bool> onChanged;
  final String? semanticsLabel;

  const QuantixLiquidSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.semanticsLabel,
  });

  @override
  State<QuantixLiquidSwitch> createState() => _QuantixLiquidSwitchState();
}

class _QuantixLiquidSwitchState extends State<QuantixLiquidSwitch>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _isPressed = false;
  double? _dragPos;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
      value: widget.value ? 1.0 : 0.0,
    );
  }

  @override
  void didUpdateWidget(covariant QuantixLiquidSwitch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value && _dragPos == null) {
      if (widget.value) {
        _controller.forward();
      } else {
        _controller.reverse();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _toggle() {
    HapticFeedback.selectionClick();
    widget.onChanged(!widget.value);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final activeTrack = AppColors.primary(isDark);

    return Semantics(
      toggled: widget.value,
      button: true,
      label: widget.semanticsLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _toggle,
        onTapDown: (_) => setState(() => _isPressed = true),
        onTapUp: (_) => setState(() => _isPressed = false),
        onTapCancel: () => setState(() => _isPressed = false),
        onHorizontalDragUpdate: reduceMotion
            ? null
            : (d) {
                setState(() {
                  _isPressed = true;
                  _dragPos = ((_dragPos ?? _controller.value) + d.delta.dx / 28.0).clamp(0.0, 1.0);
                });
              },
        onHorizontalDragEnd: reduceMotion
            ? null
            : (_) {
                final pos = _dragPos ?? _controller.value;
                final next = pos >= 0.5;
                setState(() {
                  _isPressed = false;
                  _dragPos = null;
                });
                _controller.value = pos;
                if (next) {
                  _controller.forward();
                } else {
                  _controller.reverse();
                }
                if (next != widget.value) {
                  HapticFeedback.selectionClick();
                  widget.onChanged(next);
                }
              },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 60, minHeight: 44),
          child: Center(
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                final t = _dragPos ??
                    (reduceMotion
                        ? (widget.value ? 1.0 : 0.0)
                        : Curves.easeOutCubic.transform(_controller.value));
                final inFlight =
                    reduceMotion ? 0.0 : (_isPressed ? 0.85 : math.sin(t * math.pi));
                final trackBg = Color.lerp(
                  isDark
                      ? const Color(0xFF172036).withValues(alpha: 0.72)
                      : const Color(0xFFCBD5E1).withValues(alpha: 0.72),
                  activeTrack.withValues(alpha: isDark ? 0.86 : 0.90),
                  t,
                )!;
                final thumbW = 26.0 + inFlight * 10.0;
                final thumbH = 26.0 - inFlight * 1.5;

                return Container(
                  width: 60,
                  height: 32,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: trackBg,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: Color.lerp(
                        isDark
                            ? AppColors.glassRimSoft(true)
                            : Colors.white.withValues(alpha: 0.90),
                        Colors.white.withValues(alpha: 0.65),
                        t,
                      )!,
                      width: 1.0,
                    ),
                    boxShadow: [
                      if (t > 0.15)
                        BoxShadow(
                          color: activeTrack.withValues(alpha: 0.30 * t),
                          blurRadius: 12,
                          offset: const Offset(0, 2),
                        ),
                    ],
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Align(
                        alignment: Alignment(t * 2.0 - 1.0, 0),
                        child: SizedBox(
                          width: thumbW,
                          height: thumbH,
                          child: QuantixLiquidDropletLens(
                            borderRadius: 999,
                            isDark: isDark,
                            morphAmount: inFlight,
                            isTranslucent: _isPressed || _dragPos != null,
                            accentColor: activeTrack,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Interactive frosted pill for horizontal filter switching bars.
class QuantixLiquidFilterPill extends StatefulWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const QuantixLiquidFilterPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  State<QuantixLiquidFilterPill> createState() => _QuantixLiquidFilterPillState();
}

class _QuantixLiquidFilterPillState extends State<QuantixLiquidFilterPill> {
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final selected = widget.selected;
    final accent = AppColors.primary(isDark);

    return Semantics(
      button: true,
      selected: selected,
      label: widget.label,
      child: GestureDetector(
        onTapDown: (_) => setState(() => _isPressed = true),
        onTapUp: (_) => setState(() => _isPressed = false),
        onTapCancel: () => setState(() => _isPressed = false),
        onTap: () {
          HapticFeedback.selectionClick();
          widget.onTap();
        },
        child: AnimatedScale(
          scale: reduceMotion ? 1.0 : (_isPressed ? 0.94 : (selected ? 1.03 : 1.0)),
          duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 160),
          curve: Curves.easeOutBack,
          child: AnimatedContainer(
            duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              gradient: selected
                  ? LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: isDark
                          ? [accent.withValues(alpha: 0.42), accent.withValues(alpha: 0.18)]
                          : [Colors.white.withValues(alpha: 0.88), accent.withValues(alpha: 0.16)],
                    )
                  : LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: isDark
                          ? [
                              const Color(0xFF1E2640).withValues(alpha: 0.50),
                              const Color(0xFF0F1629).withValues(alpha: 0.44),
                            ]
                          : [
                              Colors.white.withValues(alpha: 0.68),
                              Colors.white.withValues(alpha: 0.46),
                            ],
                    ),
              border: Border.all(
                color: selected
                    ? (isDark
                        ? Colors.white.withValues(alpha: 0.54)
                        : accent.withValues(alpha: 0.65))
                    : (isDark
                        ? Colors.white.withValues(alpha: 0.14)
                        : Colors.white.withValues(alpha: 0.85)),
                width: selected ? 1.25 : 1.0,
              ),
              boxShadow: selected
                  ? [
                      BoxShadow(
                        color: accent.withValues(alpha: isDark ? 0.28 : 0.16),
                        blurRadius: 12,
                        offset: const Offset(0, 3),
                      ),
                    ]
                  : null,
            ),
            child: Center(
              child: Text(
                widget.label,
                style: AppTypography.label(
                  isDark,
                  size: 11.5,
                  weight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected
                      ? (isDark ? Colors.white : const Color(0xFF3730A3))
                      : AppColors.textSecondary(isDark),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Adaptive edge-to-edge scroll feather mask.
class QuantixScrollEdgeFade extends StatefulWidget {
  final Widget child;
  final Axis axis;
  final double fadeExtent;
  final bool fadeLeading;
  final bool fadeTrailing;

  const QuantixScrollEdgeFade({
    super.key,
    required this.child,
    this.axis = Axis.horizontal,
    this.fadeExtent = 16.0,
    this.fadeLeading = true,
    this.fadeTrailing = true,
  });

  @override
  State<QuantixScrollEdgeFade> createState() => _QuantixScrollEdgeFadeState();
}

class _QuantixScrollEdgeFadeState extends State<QuantixScrollEdgeFade> {
  final ValueNotifier<({bool start, bool end})> _edges =
      ValueNotifier<({bool start, bool end})>((start: false, end: false));

  @override
  void dispose() {
    _edges.dispose();
    super.dispose();
  }

  void _syncFromMetrics(ScrollMetrics m) {
    if (m.axis != widget.axis) return;
    final nextStart = widget.fadeLeading && m.pixels > 1.0;
    final nextEnd = widget.fadeTrailing &&
        m.maxScrollExtent > 1.0 &&
        m.pixels < (m.maxScrollExtent - 1.0);
    final cur = _edges.value;
    if (cur.start != nextStart || cur.end != nextEnd) {
      _edges.value = (start: nextStart, end: nextEnd);
    }
  }

  @override
  Widget build(BuildContext context) {
    final listened = NotificationListener<ScrollNotification>(
      onNotification: (n) {
        _syncFromMetrics(n.metrics);
        return false;
      },
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: (n) {
          _syncFromMetrics(n.metrics);
          return false;
        },
        child: widget.child,
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final span =
            widget.axis == Axis.horizontal ? constraints.maxWidth : constraints.maxHeight;
        if (!span.isFinite || span <= widget.fadeExtent * 2) return listened;
        final frac = (widget.fadeExtent / span).clamp(0.01, 0.25);

        return ValueListenableBuilder<({bool start, bool end})>(
          valueListenable: _edges,
          child: listened,
          builder: (context, edges, innerChild) {
            if (!edges.start && !edges.end) return innerChild!;
            final isHoriz = widget.axis == Axis.horizontal;
            return ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (bounds) => LinearGradient(
                begin: isHoriz ? Alignment.centerLeft : Alignment.topCenter,
                end: isHoriz ? Alignment.centerRight : Alignment.bottomCenter,
                colors: [
                  edges.start ? Colors.transparent : Colors.white,
                  Colors.white,
                  Colors.white,
                  edges.end ? Colors.transparent : Colors.white,
                ],
                stops: [0.0, frac, 1.0 - frac, 1.0],
              ).createShader(bounds),
              child: innerChild!,
            );
          },
        );
      },
    );
  }
}
