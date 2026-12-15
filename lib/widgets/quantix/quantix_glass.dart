import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../theme/app_theme.dart';
import 'liquid_glass_controller.dart';

/// Full-bleed atmospheric glassmorphism backdrop.
class QuantixAmbientBackground extends StatelessWidget {
  final Widget child;
  final bool isDark;
  final bool enabled;

  const QuantixAmbientBackground({
    super.key,
    required this.child,
    required this.isDark,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;

    return Stack(
      children: [
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(color: AppColors.canvas(isDark)),
          ),
        ),
        if (isDark) ...[
          Positioned.fill(
            child: IgnorePointer(
              child: Opacity(
                opacity: 0.28,
                child: Image.asset(
                  'assets/images/dot_matrix_bg.jpg',
                  fit: BoxFit.cover,
                  alignment: Alignment.center,
                  filterQuality: FilterQuality.medium,
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(-0.56, -0.58),
                    radius: 1.32,
                    colors: [
                      const Color(0xFF58112D).withValues(alpha: 0.50),
                      const Color(0xFF2D1640).withValues(alpha: 0.28),
                      Colors.transparent,
                    ],
                    stops: const [0.0, 0.48, 0.90],
                  ),
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(0.76, -0.06),
                    radius: 1.18,
                    colors: [
                      const Color(0xFF4C1D42).withValues(alpha: 0.32),
                      Colors.transparent,
                    ],
                    stops: const [0.0, 0.82],
                  ),
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(-0.14, 0.92),
                    radius: 1.24,
                    colors: [
                      const Color(0xFF0F2F42).withValues(alpha: 0.52),
                      const Color(0xFF134E4A).withValues(alpha: 0.22),
                      Colors.transparent,
                    ],
                    stops: const [0.0, 0.44, 0.88],
                  ),
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      const Color(0xFF0B0E17).withValues(alpha: 0.24),
                      const Color(0xFF0B0E17).withValues(alpha: 0.34),
                      const Color(0xFF0B0E17).withValues(alpha: 0.20),
                    ],
                    stops: const [0.0, 0.50, 1.0],
                  ),
                ),
              ),
            ),
          ),
        ] else ...[
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(-0.72, -0.78),
                    radius: 1.25,
                    colors: [
                      AppColors.ambientTopLight.withValues(alpha: 0.64),
                      AppColors.ambientIndigoLight.withValues(alpha: 0.36),
                      AppColors.canvasLight.withValues(alpha: 0.0),
                    ],
                    stops: const [0.0, 0.45, 0.88],
                  ),
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(0.78, -0.05),
                    radius: 1.18,
                    colors: [
                      AppColors.ambientRoseLight.withValues(alpha: 0.58),
                      const Color(0xFFFDE68A).withValues(alpha: 0.28),
                      AppColors.canvasLight.withValues(alpha: 0.0),
                    ],
                    stops: const [0.0, 0.42, 0.86],
                  ),
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(-0.18, 0.90),
                    radius: 1.22,
                    colors: [
                      const Color(0xFFA7F3D0).withValues(alpha: 0.48),
                      AppColors.ambientIndigoLight.withValues(alpha: 0.32),
                      AppColors.canvasLight.withValues(alpha: 0.0),
                    ],
                    stops: const [0.0, 0.44, 0.88],
                  ),
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: Opacity(
                opacity: 0.08,
                child: Image.asset(
                  'assets/images/dot_matrix_bg.jpg',
                  fit: BoxFit.cover,
                  alignment: Alignment.center,
                  filterQuality: FilterQuality.medium,
                ),
              ),
            ),
          ),
        ],
        child,
      ],
    );
  }
}

class _LiquidGlassRimPainter extends CustomPainter {
  final double borderRadius;
  final bool isDark;
  final Color? overrideColor;
  final Offset tiltOffset;

  _LiquidGlassRimPainter({
    required this.borderRadius,
    required this.isDark,
    this.overrideColor,
    this.tiltOffset = Offset.zero,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final safeRadius = math.min(
      borderRadius,
      math.min(size.width, size.height) * 0.5,
    );
    final outerRRect = RRect.fromRectAndRadius(
      rect.deflate(0.75),
      Radius.circular(math.max(0.0, safeRadius - 0.75)),
    );

    final tiltX = tiltOffset.dx.clamp(-0.5, 0.5);
    final tiltY = tiltOffset.dy.clamp(-0.5, 0.5);
    final beginAlign = Alignment(-1.0 + tiltX * 0.85, -1.0 + tiltY * 0.85);
    final endAlign = Alignment(1.0 + tiltX * 0.85, 1.0 + tiltY * 0.85);

    final colors1 = overrideColor != null
        ? [
            overrideColor!.withValues(alpha: 0.88),
            overrideColor!.withValues(alpha: 0.14),
            overrideColor!.withValues(alpha: 0.58),
          ]
        : (isDark
            ? [
                Colors.white.withValues(alpha: 0.34),
                Colors.white.withValues(alpha: 0.05),
                const Color(0xFF5EEAD4).withValues(alpha: 0.22),
                const Color(0xFF818CF8).withValues(alpha: 0.20),
              ]
            : [
                Colors.white.withValues(alpha: 0.96),
                const Color(0xFF94A3B8).withValues(alpha: 0.22),
                Colors.white.withValues(alpha: 0.72),
                Colors.white.withValues(alpha: 0.88),
              ]);
    final stops1 = overrideColor != null
        ? const [0.0, 0.50, 1.0]
        : const [0.0, 0.36, 0.68, 1.0];

    final rimPaint1 = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = isDark ? 1.0 : 1.25
      ..shader = LinearGradient(
        begin: beginAlign,
        end: endAlign,
        colors: colors1,
        stops: stops1,
      ).createShader(rect);
    canvas.drawRRect(outerRRect, rimPaint1);

    final hairlineRRect = RRect.fromRectAndRadius(
      rect.deflate(isDark ? 1.25 : 1.55),
      Radius.circular(math.max(0.0, safeRadius - (isDark ? 1.25 : 1.55))),
    );
    final hairlinePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = isDark ? 0.65 : 1.35
      ..shader = LinearGradient(
        begin: beginAlign,
        end: endAlign,
        colors: isDark
            ? [
                Colors.white.withValues(alpha: 0.15),
                Colors.transparent,
                const Color(0xFF67E8F9).withValues(alpha: 0.10),
              ]
            : [
                Colors.white.withValues(alpha: 0.82),
                Colors.white.withValues(alpha: 0.08),
                Colors.white.withValues(alpha: 0.48),
              ],
        stops: const [0.0, 0.48, 1.0],
      ).createShader(rect);
    canvas.drawRRect(hairlineRRect, hairlinePaint);
  }

  @override
  bool shouldRepaint(covariant _LiquidGlassRimPainter oldDelegate) =>
      oldDelegate.borderRadius != borderRadius ||
      oldDelegate.isDark != isDark ||
      oldDelegate.overrideColor != overrideColor ||
      oldDelegate.tiltOffset != tiltOffset;
}

class _GlassBevelRingClipper extends CustomClipper<Path> {
  final double borderRadius;
  final double thickness;

  const _GlassBevelRingClipper({
    required this.borderRadius,
    required this.thickness,
  });

  @override
  Path getClip(Size size) {
    final rect = Offset.zero & size;
    final outerRadius = math.min(
      borderRadius,
      math.min(size.width, size.height) * 0.5,
    );
    final innerRect = rect.deflate(thickness);
    final path = Path()..fillType = PathFillType.evenOdd;
    path.addRRect(RRect.fromRectAndRadius(rect, Radius.circular(outerRadius)));
    if (innerRect.width > 0 && innerRect.height > 0) {
      final innerRadius = math.max(
        0.0,
        math.min(
          outerRadius - thickness,
          math.min(innerRect.width, innerRect.height) * 0.5,
        ),
      );
      path.addRRect(
        RRect.fromRectAndRadius(innerRect, Radius.circular(innerRadius)),
      );
    }
    return path;
  }

  @override
  bool shouldReclip(covariant _GlassBevelRingClipper oldClipper) =>
      oldClipper.borderRadius != borderRadius ||
      oldClipper.thickness != thickness;
}

List<double> _saturationColorMatrix(double satFactor) {
  const lumR = 0.2126;
  const lumG = 0.7152;
  const lumB = 0.0722;
  final inv = 1.0 - satFactor;
  final r = lumR * inv;
  final g = lumG * inv;
  final b = lumB * inv;
  return <double>[
    r + satFactor, g, b, 0, 0,
    r, g + satFactor, b, 0, 0,
    r, g, b + satFactor, 0, 0,
    0, 0, 0, 1, 0,
  ];
}

class _BackdropLensFilter extends SingleChildRenderObjectWidget {
  final double edgeInsetX;
  final double edgeInsetY;
  final double minScaleX;
  final double maxScaleX;
  final double minScaleY;
  final double maxScaleY;
  final double blurSigma;
  final double saturationFactor;

  const _BackdropLensFilter({
    required this.edgeInsetX,
    required this.edgeInsetY,
    required this.minScaleX,
    required this.maxScaleX,
    required this.minScaleY,
    required this.maxScaleY,
    required this.blurSigma,
    this.saturationFactor = 1.0,
    super.child,
  });

  @override
  _RenderBackdropLensFilter createRenderObject(BuildContext context) =>
      _RenderBackdropLensFilter(
        edgeInsetX,
        edgeInsetY,
        minScaleX,
        maxScaleX,
        minScaleY,
        maxScaleY,
        blurSigma,
        saturationFactor,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderBackdropLensFilter renderObject,
  ) {
    renderObject
      ..edgeInsetX = edgeInsetX
      ..edgeInsetY = edgeInsetY
      ..minScaleX = minScaleX
      ..maxScaleX = maxScaleX
      ..minScaleY = minScaleY
      ..maxScaleY = maxScaleY
      ..blurSigma = blurSigma
      ..saturationFactor = saturationFactor;
  }
}

class _RenderBackdropLensFilter extends RenderProxyBox {
  _RenderBackdropLensFilter(
    this._edgeInsetX,
    this._edgeInsetY,
    this._minScaleX,
    this._maxScaleX,
    this._minScaleY,
    this._maxScaleY,
    this._blurSigma,
    this._saturationFactor,
  );

  double _edgeInsetX;
  set edgeInsetX(double value) {
    if (_edgeInsetX == value) return;
    _edgeInsetX = value;
    markNeedsPaint();
  }

  double _edgeInsetY;
  set edgeInsetY(double value) {
    if (_edgeInsetY == value) return;
    _edgeInsetY = value;
    markNeedsPaint();
  }

  double _minScaleX;
  set minScaleX(double value) {
    if (_minScaleX == value) return;
    _minScaleX = value;
    markNeedsPaint();
  }

  double _maxScaleX;
  set maxScaleX(double value) {
    if (_maxScaleX == value) return;
    _maxScaleX = value;
    markNeedsPaint();
  }

  double _minScaleY;
  set minScaleY(double value) {
    if (_minScaleY == value) return;
    _minScaleY = value;
    markNeedsPaint();
  }

  double _maxScaleY;
  set maxScaleY(double value) {
    if (_maxScaleY == value) return;
    _maxScaleY = value;
    markNeedsPaint();
  }

  double _blurSigma;
  set blurSigma(double value) {
    if (_blurSigma == value) return;
    _blurSigma = value;
    markNeedsPaint();
  }

  double _saturationFactor;
  set saturationFactor(double value) {
    if (_saturationFactor == value) return;
    _saturationFactor = value;
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  BackdropFilterLayer? get layer => super.layer as BackdropFilterLayer?;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (size.isEmpty) {
      super.paint(context, offset);
      return;
    }

    final sx =
        (size.width / math.max(size.width - _edgeInsetX, size.width * 0.62))
            .clamp(_minScaleX, _maxScaleX);
    final sy =
        (size.height / math.max(size.height - _edgeInsetY, size.height * 0.56))
            .clamp(_minScaleY, _maxScaleY);

    final Offset center = Alignment.center.alongSize(size) + offset;
    final Matrix4 matrix = Matrix4.identity()
      ..translateByDouble(
        sx * (-center.dx) + center.dx,
        sy * (-center.dy) + center.dy,
        0.0,
        1.0,
      )
      ..scaleByDouble(sx, sy, 1.0, 1.0);

    final ui.ImageFilter lensFilter = ui.ImageFilter.matrix(
      matrix.storage,
      filterQuality: ui.FilterQuality.medium,
    );
    ui.ImageFilter effectiveFilter = _blurSigma > 0.05
        ? ui.ImageFilter.compose(
            outer: ui.ImageFilter.blur(sigmaX: _blurSigma, sigmaY: _blurSigma),
            inner: lensFilter,
          )
        : lensFilter;
    if ((_saturationFactor - 1.0).abs() > 0.02) {
      effectiveFilter = ui.ImageFilter.compose(
        outer: ui.ColorFilter.matrix(_saturationColorMatrix(_saturationFactor)),
        inner: effectiveFilter,
      );
    }

    if (layer == null) {
      layer = BackdropFilterLayer(filter: effectiveFilter);
    } else {
      layer!.filter = effectiveFilter;
    }
    context.pushLayer(layer!, super.paint, offset);
  }
}

class _LiquidGlassShaderCache {
  static final ValueNotifier<ui.FragmentProgram?> programNotifier =
      ValueNotifier<ui.FragmentProgram?>(null);
  static bool _loadAttempted = false;

  static void ensureLoaded() {
    if (_loadAttempted || !ui.ImageFilter.isShaderFilterSupported) return;
    _loadAttempted = true;
    ui.FragmentProgram.fromAsset('shaders/liquid_glass.frag')
        .then<void>((program) => programNotifier.value = program)
        .catchError((Object e) {
          debugPrint('Liquid glass shader fallback: $e');
        });
  }
}

/// Real Liquid Glass container supporting shader refraction on Impeller and
/// dual-zone lens fallback on Web/Skia.
class QuantixGlassContainer extends StatefulWidget {
  final Widget child;
  final double borderRadius;
  final double? blurSigma;
  final double? displacementScale;
  final double? saturation;
  final double? aberrationIntensity;
  final double? elasticity;
  final LiquidGlassRefractionMode? refractionMode;
  final bool? overLight;
  final bool enableElasticity;
  final EdgeInsetsGeometry? padding;
  final Color? tintColor;
  final Color? rimColor;
  final List<BoxShadow>? shadows;

  const QuantixGlassContainer({
    super.key,
    required this.child,
    this.borderRadius = 999,
    this.blurSigma,
    this.displacementScale,
    this.saturation,
    this.aberrationIntensity,
    this.elasticity,
    this.refractionMode,
    this.overLight,
    this.enableElasticity = true,
    this.padding,
    this.tintColor,
    this.rimColor,
    this.shadows,
  });

  @override
  State<QuantixGlassContainer> createState() => _QuantixGlassContainerState();
}

class _QuantixGlassContainerState extends State<QuantixGlassContainer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _springController;
  ui.FragmentShader? _shader;
  Offset _touchUv = const Offset(0.5, 0.5);
  Offset _dragDelta = Offset.zero;
  Offset _springStartDelta = Offset.zero;
  bool _isPressed = false;
  bool _isHovered = false;
  bool _didPostFrameMeasure = false;

  @override
  void initState() {
    super.initState();
    _LiquidGlassShaderCache.ensureLoaded();
    _springController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 360),
    )..value = 1.0;
    _springController.addListener(_onSpringTick);
  }

  void _onSpringTick() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _springController.removeListener(_onSpringTick);
    _springController.dispose();
    _shader?.dispose();
    super.dispose();
  }

  void _updatePointer(
    Offset localPos,
    Size size, {
    required bool active,
    required double activeElasticity,
  }) {
    if (MediaQuery.disableAnimationsOf(context)) return;

    final safeW = math.max(size.width, 1.0);
    final safeH = math.max(size.height, 1.0);
    final nx = (localPos.dx / safeW).clamp(0.0, 1.0);
    final ny = (localPos.dy / safeH).clamp(0.0, 1.0);
    final hasElasticPull = widget.enableElasticity && activeElasticity > 0;

    final pullScale = hasElasticPull ? activeElasticity * 18.0 : 0.0;
    final rawPull = hasElasticPull
        ? Offset(
            ((nx - 0.5) * pullScale).clamp(-8.0, 8.0),
            ((ny - 0.5) * pullScale * 0.70).clamp(-6.0, 6.0),
          )
        : Offset.zero;

    if (active) {
      setState(() {
        _isPressed = true;
        _touchUv = Offset(nx, ny);
        if (hasElasticPull) _dragDelta = rawPull;
      });
    } else {
      _springStartDelta = _dragDelta;
      setState(() => _isPressed = false);
      if (hasElasticPull) _springController.forward(from: 0.0);
    }
  }

  void _updateHover(Offset localPos, Size size, {required bool hovering}) {
    if (MediaQuery.disableAnimationsOf(context)) return;
    final safeW = math.max(size.width, 1.0);
    final safeH = math.max(size.height, 1.0);
    setState(() {
      _isHovered = hovering;
      _touchUv = hovering
          ? Offset((localPos.dx / safeW).clamp(0.0, 1.0), (localPos.dy / safeH).clamp(0.0, 1.0))
          : const Offset(0.5, 0.5);
    });
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<LiquidGlassSettingsData>(
      valueListenable: LiquidGlassController.instance.settingsNotifier,
      builder: (context, settings, _) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final reduceMotion = MediaQuery.disableAnimationsOf(context);
        final resolvedTint = widget.tintColor ?? AppColors.glassBarTint(isDark);
        final dpr = MediaQuery.devicePixelRatioOf(context);

        final effectiveMode = widget.refractionMode ?? settings.mode;
        final effectiveDisp = widget.displacementScale ?? settings.displacementScale;
        final effectiveSat = (widget.saturation ?? (settings.saturation / 100.0)).clamp(0.0, 3.0);
        final effectiveAb = widget.aberrationIntensity ?? settings.aberrationIntensity;
        final effectiveElasticity = widget.elasticity ?? settings.elasticity;
        final explicitDarkOverLight = widget.overLight ?? (settings.overLightOverride == true);
        final effectiveCorner = settings.cornerRadius ?? widget.borderRadius;
        final effectiveBlur = widget.blurSigma ??
            (settings.blurAmount <= 0.005
                ? (isDark ? 8.0 : 9.0)
                : (isDark ? 8.0 : 9.0) + settings.blurAmount * 18.0);

        final hasElasticity =
            !reduceMotion && widget.enableElasticity && effectiveElasticity > 0.0;
        final springT = Curves.easeOutBack.transform(_springController.value);
        final activeOffset = !hasElasticity
            ? Offset.zero
            : (_isPressed
                ? _dragDelta
                : Offset.lerp(_springStartDelta, Offset.zero, springT) ?? Offset.zero);
        final touchStrength = reduceMotion
            ? 0.0
            : (!hasElasticity
                ? ((_isPressed || _isHovered) ? 0.35 : 0.0)
                : (_isPressed ? 1.0 : (1.0 - _springController.value).clamp(0.0, 1.0)));

        final dxNorm = (_touchUv.dx - 0.5) * 2.0;
        final dyNorm = (_touchUv.dy - 0.5) * 2.0;
        final stretch = hasElasticity && _isPressed
            ? effectiveElasticity * 0.45 * touchStrength
            : 0.0;
        final dirScaleX =
            (1.0 + dxNorm.abs() * stretch * 0.30 - dyNorm.abs() * stretch * 0.15).clamp(0.85, 1.15);
        final dirScaleY =
            (1.0 + dyNorm.abs() * stretch * 0.30 - dxNorm.abs() * stretch * 0.15).clamp(0.85, 1.15);
        final pressDip = hasElasticity && _isPressed ? 0.985 : 1.0;

        return LayoutBuilder(
          builder: (context, constraints) {
            final ro = context.findRenderObject();
            Offset globalTopLeft = Offset.zero;
            final Size measuredSize;
            if (ro is RenderBox && ro.hasSize) {
              measuredSize = ro.size;
              globalTopLeft = ro.localToGlobal(Offset.zero);
            } else {
              measuredSize = Size(
                constraints.hasBoundedWidth && constraints.maxWidth.isFinite
                    ? constraints.maxWidth
                    : 240.0,
                constraints.hasBoundedHeight && constraints.maxHeight.isFinite
                    ? constraints.maxHeight
                    : 64.0,
              );
              if (!_didPostFrameMeasure) {
                _didPostFrameMeasure = true;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) setState(() {});
                });
              }
            }

            final rimTilt = (!reduceMotion && (_isPressed || _isHovered))
                ? (_touchUv - const Offset(0.5, 0.5))
                : Offset.zero;

            return MouseRegion(
              opaque: false,
              onHover: (e) => _updateHover(e.localPosition, measuredSize, hovering: true),
              onExit: (e) => _updateHover(e.localPosition, measuredSize, hovering: false),
              child: Listener(
                behavior: HitTestBehavior.translucent,
                onPointerDown: (e) => _updatePointer(
                  e.localPosition,
                  measuredSize,
                  active: true,
                  activeElasticity: effectiveElasticity,
                ),
                onPointerMove: (e) => _updatePointer(
                  e.localPosition,
                  measuredSize,
                  active: true,
                  activeElasticity: effectiveElasticity,
                ),
                onPointerUp: (e) => _updatePointer(
                  e.localPosition,
                  measuredSize,
                  active: false,
                  activeElasticity: effectiveElasticity,
                ),
                onPointerCancel: (e) => _updatePointer(
                  e.localPosition,
                  measuredSize,
                  active: false,
                  activeElasticity: effectiveElasticity,
                ),
                child: Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.diagonal3Values(
                    dirScaleX * pressDip,
                    dirScaleY * pressDip,
                    1.0,
                  ),
                  child: Transform.translate(
                    offset: activeOffset,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(effectiveCorner),
                        boxShadow: widget.shadows ??
                            [
                              BoxShadow(
                                color: (isDark ? Colors.black : const Color(0xFF0F172A)).withValues(
                                  alpha: explicitDarkOverLight ? 0.22 : (isDark ? 0.42 : 0.09),
                                ),
                                blurRadius: explicitDarkOverLight ? 28 : 24,
                                offset: const Offset(0, 8),
                              ),
                              BoxShadow(
                                color: Colors.white.withValues(alpha: isDark ? 0.04 : 0.52),
                                blurRadius: 10,
                                offset: const Offset(0, -1),
                              ),
                            ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(effectiveCorner),
                        child: ValueListenableBuilder<ui.FragmentProgram?>(
                          valueListenable: _LiquidGlassShaderCache.programNotifier,
                          builder: (context, program, child) {
                            final overLightDarkness = explicitDarkOverLight ? 0.22 : 0.0;
                            final sheenShiftX = rimTilt.dx * 0.8;
                            final sheenShiftY = rimTilt.dy * 0.8;
                            final surfaceDecoration = BoxDecoration(
                              borderRadius: BorderRadius.circular(effectiveCorner),
                              color: overLightDarkness > 0
                                  ? Colors.black.withValues(alpha: overLightDarkness)
                                  : null,
                              gradient: overLightDarkness > 0
                                  ? null
                                  : LinearGradient(
                                      begin: Alignment(-1.0 + sheenShiftX, -1.0 + sheenShiftY),
                                      end: Alignment(1.0 + sheenShiftX, 1.0 + sheenShiftY),
                                      colors: isDark
                                          ? [
                                              AppColors.glassFillTop(true).withValues(
                                                alpha: (_isHovered || _isPressed) ? 0.38 : 0.30,
                                              ),
                                              resolvedTint.withValues(alpha: 0.22),
                                              AppColors.glassFillBottom(true).withValues(alpha: 0.34),
                                            ]
                                          : [
                                              Colors.white.withValues(
                                                alpha: (_isHovered || _isPressed) ? 0.72 : 0.66,
                                              ),
                                              resolvedTint.withValues(alpha: 0.46),
                                              const Color(0xFFF3F6FF).withValues(alpha: 0.58),
                                            ],
                                      stops: const [0.0, 0.46, 1.0],
                                    ),
                            );

                            final double shaderLightMode =
                                explicitDarkOverLight ? 2.0 : (isDark ? 0.0 : 1.0);

                            if (program != null && ui.ImageFilter.isShaderFilterSupported) {
                              _shader?.dispose();
                              final shader = program.fragmentShader();
                              _shader = shader;

                              final clampedCorner = math.min(
                                effectiveCorner,
                                math.min(measuredSize.width, measuredSize.height) * 0.5,
                              );
                              final blurPx = effectiveBlur <= 0.05
                                  ? 0.0
                                  : (effectiveBlur * 0.65).clamp(0.5, 14.0);
                              shader
                                ..setFloat(2, clampedCorner * dpr)
                                ..setFloat(3, effectiveDisp * dpr)
                                ..setFloat(4, effectiveAb)
                                ..setFloat(5, shaderLightMode)
                                ..setFloat(6, _touchUv.dx)
                                ..setFloat(7, _touchUv.dy)
                                ..setFloat(8, touchStrength)
                                ..setFloat(9, effectiveElasticity)
                                ..setFloat(10, blurPx * dpr)
                                ..setFloat(11, globalTopLeft.dx * dpr)
                                ..setFloat(12, globalTopLeft.dy * dpr)
                                ..setFloat(13, measuredSize.width * dpr)
                                ..setFloat(14, measuredSize.height * dpr)
                                ..setFloat(15, effectiveSat)
                                ..setFloat(16, effectiveMode.index.toDouble());

                              return BackdropFilter(
                                filter: ui.ImageFilter.shader(shader),
                                child: CustomPaint(
                                  foregroundPainter: _LiquidGlassRimPainter(
                                    borderRadius: effectiveCorner,
                                    isDark: isDark,
                                    overrideColor: widget.rimColor,
                                    tiltOffset: rimTilt,
                                  ),
                                  child: Container(
                                    padding: widget.padding,
                                    decoration: surfaceDecoration,
                                    child: child,
                                  ),
                                ),
                              );
                            }

                            _shader?.dispose();
                            _shader = null;
                            final modeMult = switch (effectiveMode) {
                              LiquidGlassRefractionMode.standard => 1.0,
                              LiquidGlassRefractionMode.polar => 1.28,
                              LiquidGlassRefractionMode.prominent => 1.48,
                              LiquidGlassRefractionMode.shader => 1.32,
                            };
                            final domeInset = math.min(
                              effectiveMode == LiquidGlassRefractionMode.prominent ? 6.0 : 4.5,
                              measuredSize.height * 0.16,
                            );
                            final ringThickness = domeInset + 0.45;
                            final innerRadius = math.max(0.0, effectiveCorner - domeInset);
                            final dispFactor =
                                (effectiveDisp / 100.0).clamp(0.0, 2.0) * modeMult;
                            final hasDisp = effectiveDisp > 0.5;
                            final bevelBlur = effectiveBlur <= 0.05
                                ? 0.0
                                : (effectiveBlur * 0.55).clamp(1.0, 12.0);
                            final domeBlur = effectiveBlur <= 0.05
                                ? 0.0
                                : effectiveBlur.clamp(1.5, 22.0);

                            return CustomPaint(
                              foregroundPainter: _LiquidGlassRimPainter(
                                borderRadius: effectiveCorner,
                                isDark: isDark,
                                overrideColor: widget.rimColor,
                                tiltOffset: rimTilt,
                              ),
                              child: Stack(
                                fit: StackFit.passthrough,
                                children: [
                                  Positioned.fill(
                                    child: ClipPath(
                                      clipper: _GlassBevelRingClipper(
                                        borderRadius: effectiveCorner,
                                        thickness: ringThickness,
                                      ),
                                      child: _BackdropLensFilter(
                                        edgeInsetX: 16.0 * dispFactor,
                                        edgeInsetY: 14.0 * dispFactor,
                                        minScaleX: hasDisp ? 1.04 : 1.0,
                                        maxScaleX: hasDisp ? 1.30 : 1.0,
                                        minScaleY: hasDisp ? 1.05 : 1.0,
                                        maxScaleY: hasDisp ? 1.38 : 1.0,
                                        blurSigma: bevelBlur,
                                        saturationFactor: effectiveSat,
                                        child: const SizedBox.expand(),
                                      ),
                                    ),
                                  ),
                                  Positioned.fill(
                                    child: Padding(
                                      padding: EdgeInsets.all(domeInset),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(innerRadius),
                                        child: _BackdropLensFilter(
                                          edgeInsetX: 6.0 * dispFactor,
                                          edgeInsetY: 6.0 * dispFactor,
                                          minScaleX: hasDisp ? 1.02 : 1.0,
                                          maxScaleX: hasDisp ? 1.08 : 1.0,
                                          minScaleY: hasDisp ? 1.02 : 1.0,
                                          maxScaleY: hasDisp ? 1.08 : 1.0,
                                          blurSigma: domeBlur,
                                          saturationFactor: effectiveSat,
                                          child: const SizedBox.expand(),
                                        ),
                                      ),
                                    ),
                                  ),
                                  Container(
                                    padding: widget.padding,
                                    decoration: surfaceDecoration,
                                    child: child,
                                  ),
                                ],
                              ),
                            );
                          },
                          child: widget.child,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// Frosted Liquid Glass card with directional specular rim.
class QuantixSurfaceCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final bool highlighted;
  final Color? customBorderColor;
  final bool enableBlur;

  const QuantixSurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.borderRadius = 24,
    this.highlighted = false,
    this.customBorderColor,
    this.enableBlur = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final effectiveRimOverride = customBorderColor ??
        (highlighted ? AppColors.primary(isDark).withValues(alpha: 0.72) : null);

    final cardDecoration = BoxDecoration(
      borderRadius: BorderRadius.circular(borderRadius),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isDark
            ? [
                const Color(0xFF1A2238).withValues(alpha: highlighted ? 0.72 : 0.60),
                const Color(0xFF101626).withValues(alpha: 0.78),
                const Color(0xFF0D1824).withValues(alpha: 0.84),
              ]
            : [
                Colors.white.withValues(alpha: 0.74),
                const Color(0xFFF8FAFF).withValues(alpha: 0.62),
                const Color(0xFFEFF5FF).withValues(alpha: 0.70),
              ],
        stops: const [0.0, 0.50, 1.0],
      ),
    );

    final inner = CustomPaint(
      foregroundPainter: _LiquidGlassRimPainter(
        borderRadius: borderRadius,
        isDark: isDark,
        overrideColor: effectiveRimOverride,
      ),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        decoration: cardDecoration,
        padding: padding,
        child: child,
      ),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        boxShadow: AppColors.cardShadow(isDark),
      ),
      child: enableBlur
          ? ClipRRect(
              borderRadius: BorderRadius.circular(borderRadius),
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                child: inner,
              ),
            )
          : inner,
    );
  }
}

/// Optical magnifying droplet thumb shared by Liquid Glass nav bars, switches, and segmented selectors.
class QuantixLiquidDropletLens extends StatelessWidget {
  final double borderRadius;
  final bool isDark;
  final double morphAmount;
  final Color? accentColor;
  final bool isTranslucent;
  final bool radiantTint;
  final Widget? child;

  const QuantixLiquidDropletLens({
    super.key,
    this.borderRadius = 999,
    required this.isDark,
    this.morphAmount = 0.0,
    this.accentColor,
    this.isTranslucent = false,
    this.radiantTint = false,
    this.child,
  });

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final m = reduceMotion ? 0.0 : morphAmount.clamp(0.0, 1.0);
    final glowColor = accentColor ?? AppColors.primary(isDark);

    final lensZoom = 1.04 + 0.07 * m;
    final topAlpha = isTranslucent
        ? (isDark ? 0.34 : 0.62)
        : (isDark ? (0.18 + 0.08 * m) : (0.76 - 0.14 * m));
    final botAlpha = isTranslucent
        ? (isDark ? 0.14 : 0.34)
        : (isDark ? (0.07 + 0.04 * m) : (0.44 - 0.10 * m));

    final List<Color> gradientColors;
    final Color rimColor;
    if (radiantTint) {
      gradientColors = isDark
          ? [
              const Color(0xFF9074FF).withValues(alpha: 0.42 + 0.08 * m),
              glowColor.withValues(alpha: 0.30 + 0.08 * m),
              const Color(0xFF4338CA).withValues(alpha: 0.26 + 0.06 * m),
            ]
          : [
              Colors.white.withValues(alpha: 0.90),
              const Color(0xFFE0E7FF).withValues(alpha: 0.66),
              const Color(0xFFC7D2FE).withValues(alpha: 0.56),
            ];
      rimColor = isDark
          ? const Color(0xFFC4B5FD).withValues(alpha: 0.68 + 0.14 * m)
          : AppColors.primaryLight.withValues(alpha: 0.48);
    } else {
      gradientColors = [
        Colors.white.withValues(alpha: topAlpha),
        glowColor.withValues(alpha: isDark ? (0.10 + 0.06 * m) : (0.06 + 0.04 * m)),
        Colors.white.withValues(alpha: botAlpha),
      ];
      rimColor = Colors.white.withValues(alpha: isDark ? (0.36 + 0.18 * m) : 0.96);
    }

    return Transform(
      alignment: Alignment.center,
      transform: Matrix4.diagonal3Values(1.0 + m * 0.22, 1.0 - m * 0.07, 1.0),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(borderRadius),
          boxShadow: [
            BoxShadow(
              color: (radiantTint && isDark ? const Color(0xFF7C3AED) : glowColor).withValues(
                alpha: (radiantTint ? (isDark ? 0.36 : 0.18) : (isDark ? 0.22 : 0.14)) +
                    m * 0.14,
              ),
              blurRadius: (radiantTint ? 18 : 14) + m * 10,
              offset: const Offset(0, 3),
            ),
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.28 : 0.08),
              blurRadius: 10,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(borderRadius),
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              Positioned.fill(
                child: _BackdropLensFilter(
                  edgeInsetX: 4.0 + 4.0 * m,
                  edgeInsetY: 4.0 + 3.0 * m,
                  minScaleX: lensZoom,
                  maxScaleX: lensZoom + 0.04,
                  minScaleY: lensZoom,
                  maxScaleY: lensZoom + 0.04,
                  blurSigma: 0.0,
                  child: const SizedBox.expand(),
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(borderRadius),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: gradientColors,
                    stops: const [0.0, 0.52, 1.0],
                  ),
                  border: Border.all(
                    color: rimColor,
                    width: radiantTint ? 1.25 : (isDark ? 1.1 : 1.25),
                  ),
                ),
                child: child ?? const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
