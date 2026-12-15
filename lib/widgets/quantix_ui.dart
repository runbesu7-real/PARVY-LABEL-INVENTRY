import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/app_theme.dart';

/// Optical refraction mode matching rdev/liquid-glass-react (`standard | polar | prominent | shader`).
enum LiquidGlassRefractionMode {
  standard,
  polar,
  prominent,
  shader;

  String get label {
    switch (this) {
      case LiquidGlassRefractionMode.standard:
        return 'Standard';
      case LiquidGlassRefractionMode.polar:
        return 'Polar';
      case LiquidGlassRefractionMode.prominent:
        return 'Prominent';
      case LiquidGlassRefractionMode.shader:
        return 'Shader';
    }
  }
}

/// Immutable Liquid Glass parameters mirroring rdev/liquid-glass-react props.
class LiquidGlassSettingsData {
  final LiquidGlassRefractionMode mode;
  final double displacementScale; // 0..200
  final double blurAmount; // 0.00..1.00
  final double saturation; // 0..300 (%)
  final double aberrationIntensity; // 0..20
  final double elasticity; // 0.00..1.00
  final double? cornerRadius; // null = component default, else 0..100 / 999
  final bool? overLightOverride; // null = auto from Theme brightness

  const LiquidGlassSettingsData({
    this.mode = LiquidGlassRefractionMode.shader,
    this.displacementScale = 100.0,
    this.blurAmount = 0.00,
    this.saturation = 100.0,
    this.aberrationIntensity = 2.0,
    this.elasticity = 0.00,
    this.cornerRadius,
    this.overLightOverride,
  });

  LiquidGlassSettingsData copyWith({
    LiquidGlassRefractionMode? mode,
    double? displacementScale,
    double? blurAmount,
    double? saturation,
    double? aberrationIntensity,
    double? elasticity,
    double? cornerRadius,
    bool clearCornerRadius = false,
    bool? overLightOverride,
    bool clearOverLight = false,
  }) {
    return LiquidGlassSettingsData(
      mode: mode ?? this.mode,
      displacementScale: displacementScale ?? this.displacementScale,
      blurAmount: blurAmount ?? this.blurAmount,
      saturation: saturation ?? this.saturation,
      aberrationIntensity: aberrationIntensity ?? this.aberrationIntensity,
      elasticity: elasticity ?? this.elasticity,
      cornerRadius:
          clearCornerRadius ? null : (cornerRadius ?? this.cornerRadius),
      overLightOverride:
          clearOverLight ? null : (overLightOverride ?? this.overLightOverride),
    );
  }
}

/// Persisted global Liquid Glass controller powering live parameter controls.
class LiquidGlassController {
  LiquidGlassController._();
  static final LiquidGlassController instance = LiquidGlassController._();

  static const _kModeKey = 'lg_refraction_mode';
  static const _kDispKey = 'lg_displacement_scale';
  static const _kBlurKey = 'lg_blur_amount';
  static const _kSatKey = 'lg_saturation';
  static const _kAbKey = 'lg_aberration';
  static const _kElastKey = 'lg_elasticity';
  static const _kCornerKey = 'lg_corner_radius';
  static const _kOverLightKey = 'lg_over_light';

  final ValueNotifier<LiquidGlassSettingsData> settingsNotifier =
      ValueNotifier<LiquidGlassSettingsData>(const LiquidGlassSettingsData());

  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final modeIndex = prefs.getInt(_kModeKey);
      final mode = (modeIndex != null &&
              modeIndex >= 0 &&
              modeIndex < LiquidGlassRefractionMode.values.length)
          ? LiquidGlassRefractionMode.values[modeIndex]
          : LiquidGlassRefractionMode.shader;
      final corner = prefs.getDouble(_kCornerKey);
      final overLight = prefs.containsKey(_kOverLightKey)
          ? prefs.getBool(_kOverLightKey)
          : null;

      settingsNotifier.value = LiquidGlassSettingsData(
        mode: mode,
        displacementScale: prefs.getDouble(_kDispKey) ?? 100.0,
        blurAmount: prefs.getDouble(_kBlurKey) ?? 0.00,
        saturation: prefs.getDouble(_kSatKey) ?? 100.0,
        aberrationIntensity: prefs.getDouble(_kAbKey) ?? 2.0,
        elasticity: prefs.getDouble(_kElastKey) ?? 0.00,
        cornerRadius: (corner != null && corner >= 0) ? corner : null,
        overLightOverride: overLight,
      );
    } catch (_) {
      // Keep default Liquid Glass settings if storage is unavailable
    }
  }

  void update(LiquidGlassSettingsData next) {
    settingsNotifier.value = next;
    _persist(next);
  }

  void resetToDefaults() {
    update(const LiquidGlassSettingsData());
  }

  Future<void> _persist(LiquidGlassSettingsData data) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_kModeKey, data.mode.index);
      await prefs.setDouble(_kDispKey, data.displacementScale);
      await prefs.setDouble(_kBlurKey, data.blurAmount);
      await prefs.setDouble(_kSatKey, data.saturation);
      await prefs.setDouble(_kAbKey, data.aberrationIntensity);
      await prefs.setDouble(_kElastKey, data.elasticity);
      if (data.cornerRadius == null) {
        await prefs.remove(_kCornerKey);
      } else {
        await prefs.setDouble(_kCornerKey, data.cornerRadius!);
      }
      if (data.overLightOverride == null) {
        await prefs.remove(_kOverLightKey);
      } else {
        await prefs.setBool(_kOverLightKey, data.overLightOverride!);
      }
    } catch (_) {
      // Ignore persistence failures cleanly
    }
  }
}

/// Full-bleed atmospheric glassmorphism backdrop (seam-free across all viewport sizes)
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
          // Halftone wave backdrop softened so atmospheric wine/indigo/teal waves stay silky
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
          // Upper-left moody deep crimson-plum aurora wave behind header & chat top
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
          // Mid-right deep burgundy-violet liquid depth wave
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
          // Lower deep oceanic slate-teal glow illuminating the floating bottom dock & composer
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
          // Balanced dark slate veil keeping borderless text >= 4.5:1 legible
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
          // Airy pastel sky/rose/mint orbs behind Light frosted glass for vivid lens refraction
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
          // Whisper-light halftone dot wave texture so refraction reveals subtle geometry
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

/// Dual-layer directional specular bevel rim matching rdev/liquid-glass-react
/// (`Border layer 1` + `Border layer 2` with dynamic cursor/touch tilt).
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

/// Clips strictly to the outer glass bevel ring (`0..thickness` from border) so
/// edge refraction and center dome lens filters never double-composite.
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

/// Pure Flutter optical lens BackdropFilter anchored to render box center in
/// layer coordinates (matches Flutter Magnifier's `BackdropFilterLayer` pattern).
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

/// Cached Impeller runtime effect loader for rdev/liquid-glass-react GLSL refraction
class _LiquidGlassShaderCache {
  static final ValueNotifier<ui.FragmentProgram?> programNotifier =
      ValueNotifier<ui.FragmentProgram?>(null);
  static bool _loadAttempted = false;

  static void ensureLoaded() {
    if (_loadAttempted || !ui.ImageFilter.isShaderFilterSupported) return;
    _loadAttempted = true;
    ui.FragmentProgram.fromAsset('shaders/liquid_glass.frag')
        .then((program) {
          programNotifier.value = program;
        })
        .catchError((_) {
          // Fall back gracefully to standard blur if shader fails to compile/load
        });
  }
}

/// Real Liquid Glass container (`standard | polar | prominent | shader`, inspired by rdev/liquid-glass-react):
/// - Reads live defaults from `LiquidGlassController.instance` unless overridden per-widget
/// - Exact GLSL modes (`shaders/liquid_glass.frag`) on Impeller & dual-zone lens fallback on Web/Skia
/// - Directional elastic rubber-band stretch + cursor/touch tilt border lighting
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
    if (!mounted) return;
    setState(() {});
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
      setState(() {
        _isPressed = false;
      });
      if (hasElasticPull) _springController.forward(from: 0.0);
    }
  }

  void _updateHover(Offset localPos, Size size, {required bool hovering}) {
    if (MediaQuery.disableAnimationsOf(context)) return;
    final safeW = math.max(size.width, 1.0);
    final safeH = math.max(size.height, 1.0);
    final nx = (localPos.dx / safeW).clamp(0.0, 1.0);
    final ny = (localPos.dy / safeH).clamp(0.0, 1.0);
    setState(() {
      _isHovered = hovering;
      _touchUv = hovering ? Offset(nx, ny) : const Offset(0.5, 0.5);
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
        final effectiveDisp =
            widget.displacementScale ?? settings.displacementScale;
        final effectiveSat =
            (widget.saturation ?? (settings.saturation / 100.0)).clamp(0.0, 3.0);
        final effectiveAb =
            widget.aberrationIntensity ?? settings.aberrationIntensity;
        final effectiveElasticity = widget.elasticity ?? settings.elasticity;
        final explicitDarkOverLight =
            widget.overLight ?? (settings.overLightOverride == true);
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
                : Offset.lerp(_springStartDelta, Offset.zero, springT) ??
                    Offset.zero);
        final touchStrength = reduceMotion
            ? 0.0
            : (!hasElasticity
                ? ((_isPressed || _isHovered) ? 0.35 : 0.0)
                : (_isPressed
                    ? 1.0
                    : (1.0 - _springController.value).clamp(0.0, 1.0)));

        // rdev/liquid-glass-react directional stretch matrix
        final dxNorm = (_touchUv.dx - 0.5) * 2.0;
        final dyNorm = (_touchUv.dy - 0.5) * 2.0;
        final stretch = hasElasticity && _isPressed
            ? effectiveElasticity * 0.45 * touchStrength
            : 0.0;
        final dirScaleX =
            (1.0 + dxNorm.abs() * stretch * 0.30 - dyNorm.abs() * stretch * 0.15)
                .clamp(0.85, 1.15);
        final dirScaleY =
            (1.0 + dyNorm.abs() * stretch * 0.30 - dxNorm.abs() * stretch * 0.15)
                .clamp(0.85, 1.15);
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
              onHover: (e) => _updateHover(
                e.localPosition,
                measuredSize,
                hovering: true,
              ),
              onExit: (e) => _updateHover(
                e.localPosition,
                measuredSize,
                hovering: false,
              ),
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
                                color: (isDark
                                        ? Colors.black
                                        : const Color(0xFF0F172A))
                                    .withValues(
                                  alpha: explicitDarkOverLight
                                      ? 0.22
                                      : (isDark ? 0.42 : 0.09),
                                ),
                                blurRadius: explicitDarkOverLight ? 28 : 24,
                                offset: const Offset(0, 8),
                              ),
                              BoxShadow(
                                color: Colors.white.withValues(
                                  alpha: isDark ? 0.04 : 0.52,
                                ),
                                blurRadius: 10,
                                offset: const Offset(0, -1),
                              ),
                            ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(effectiveCorner),
                        child: ValueListenableBuilder<ui.FragmentProgram?>(
                          valueListenable:
                              _LiquidGlassShaderCache.programNotifier,
                          builder: (context, program, child) {
                            final overLightDarkness =
                                explicitDarkOverLight ? 0.22 : 0.0;
                            final sheenShiftX = rimTilt.dx * 0.8;
                            final sheenShiftY = rimTilt.dy * 0.8;
                            final BoxDecoration surfaceDecoration =
                                BoxDecoration(
                              borderRadius:
                                  BorderRadius.circular(effectiveCorner),
                              color: overLightDarkness > 0
                                  ? Colors.black.withValues(
                                      alpha: overLightDarkness,
                                    )
                                  : null,
                              gradient: overLightDarkness > 0
                                  ? null
                                  : LinearGradient(
                                      begin: Alignment(
                                        -1.0 + sheenShiftX,
                                        -1.0 + sheenShiftY,
                                      ),
                                      end: Alignment(
                                        1.0 + sheenShiftX,
                                        1.0 + sheenShiftY,
                                      ),
                                      colors: isDark
                                          ? [
                                              AppColors.glassFillTop(true)
                                                  .withValues(
                                                alpha: (_isHovered || _isPressed)
                                                    ? 0.38
                                                    : 0.30,
                                              ),
                                              resolvedTint.withValues(
                                                alpha: 0.22,
                                              ),
                                              AppColors.glassFillBottom(true)
                                                  .withValues(alpha: 0.34),
                                            ]
                                          : [
                                              Colors.white.withValues(
                                                alpha: (_isHovered || _isPressed)
                                                    ? 0.72
                                                    : 0.66,
                                              ),
                                              resolvedTint.withValues(
                                                alpha: 0.46,
                                              ),
                                              const Color(0xFFF3F6FF).withValues(
                                                alpha: 0.58,
                                              ),
                                            ],
                                      stops: const [0.0, 0.46, 1.0],
                                    ),
                            );

                            final double shaderLightMode =
                                explicitDarkOverLight
                                    ? 2.0
                                    : (isDark ? 0.0 : 1.0);

                            final Widget refractedSurface;
                            if (program != null &&
                                ui.ImageFilter.isShaderFilterSupported) {
                              _shader?.dispose();
                              final shader = program.fragmentShader();
                              _shader = shader;

                              final clampedCorner = math.min(
                                effectiveCorner,
                                math.min(
                                      measuredSize.width,
                                      measuredSize.height,
                                    ) *
                                    0.5,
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

                              refractedSurface = BackdropFilter(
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
                            } else {
                              _shader?.dispose();
                              _shader = null;
                              final modeMult = switch (effectiveMode) {
                                LiquidGlassRefractionMode.standard => 1.0,
                                LiquidGlassRefractionMode.polar => 1.28,
                                LiquidGlassRefractionMode.prominent => 1.48,
                                LiquidGlassRefractionMode.shader => 1.32,
                              };
                              final domeInset = math.min(
                                effectiveMode ==
                                        LiquidGlassRefractionMode.prominent
                                    ? 6.0
                                    : 4.5,
                                measuredSize.height * 0.16,
                              );
                              final ringThickness = domeInset + 0.45;
                              final innerRadius = math.max(
                                0.0,
                                effectiveCorner - domeInset,
                              );
                              final dispFactor =
                                  (effectiveDisp / 100.0).clamp(0.0, 2.0) *
                                      modeMult;
                              final hasDisp = effectiveDisp > 0.5;
                              final bevelBlur = effectiveBlur <= 0.05
                                  ? 0.0
                                  : (effectiveBlur * 0.55).clamp(1.0, 12.0);
                              final domeBlur = effectiveBlur <= 0.05
                                  ? 0.0
                                  : effectiveBlur.clamp(1.5, 22.0);

                              refractedSurface = CustomPaint(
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
                                          borderRadius: BorderRadius.circular(
                                            innerRadius,
                                          ),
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
                            }

                            return refractedSurface;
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

/// Frosted Liquid Glass card with directional specular rim, luminous sheen, and soft ambient shadow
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
    final effectiveRimOverride =
        customBorderColor ??
        (highlighted
            ? AppColors.primary(isDark).withValues(alpha: 0.72)
            : null);

    final cardDecoration = BoxDecoration(
      borderRadius: BorderRadius.circular(borderRadius),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isDark
            ? [
                const Color(0xFF1A2238)
                    .withValues(alpha: highlighted ? 0.72 : 0.60),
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
      child: SlideTransition(position: _slide, child: widget.child),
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
    canvas.clipRect(
      Rect.fromLTWH(0, 0, size.width * progress + 6, size.height),
    );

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
        painter: _QuantixIconPainter(kind: kind, color: color, filled: filled),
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
        canvas.drawLine(
          const Offset(8.5, 8.5),
          const Offset(15.5, 8.5),
          stroke,
        );
        canvas.drawLine(
          const Offset(8.5, 12.5),
          const Offset(15.5, 12.5),
          stroke,
        );
        canvas.drawLine(
          const Offset(8.5, 16.5),
          const Offset(12.5, 16.5),
          stroke,
        );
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
        // Dual 4-point rounded sparkle icon matching sibling 1.65px stroke geometry
        Path buildSparkle(Offset c, double r) {
          final curve = r * 0.24;
          return Path()
            ..moveTo(c.dx, c.dy - r)
            ..cubicTo(
              c.dx + curve,
              c.dy - curve,
              c.dx + curve,
              c.dy - curve,
              c.dx + r,
              c.dy,
            )
            ..cubicTo(
              c.dx + curve,
              c.dy + curve,
              c.dx + curve,
              c.dy + curve,
              c.dx,
              c.dy + r,
            )
            ..cubicTo(
              c.dx - curve,
              c.dy + curve,
              c.dx - curve,
              c.dy + curve,
              c.dx - r,
              c.dy,
            )
            ..cubicTo(
              c.dx - curve,
              c.dy - curve,
              c.dx - curve,
              c.dy - curve,
              c.dx,
              c.dy - r,
            )
            ..close();
        }

        final mainStar = buildSparkle(const Offset(9.8, 9.6), 6.5);
        final miniStar = buildSparkle(const Offset(17.8, 17.5), 3.4);
        if (filled) {
          canvas.drawPath(mainStar, fill);
          canvas.drawPath(miniStar, fill);
        }
        canvas.drawPath(mainStar, stroke);
        canvas.drawPath(miniStar, stroke);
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
        canvas.drawLine(
          const Offset(14.2, 10.6),
          const Offset(16.5, 10.6),
          stroke,
        );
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

/// Optical magnifying droplet thumb shared by Liquid Glass nav bars, switches,
/// and segmented selectors. Uses zero extra blur so underlying frosted tracks
/// refract crisply like a lens bead while stretching during motion.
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

    // Pure glass magnification increases subtly when droplet stretches in flight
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
        glowColor.withValues(
          alpha: isDark ? (0.10 + 0.06 * m) : (0.06 + 0.04 * m),
        ),
        Colors.white.withValues(alpha: botAlpha),
      ];
      rimColor = Colors.white.withValues(
        alpha: isDark ? (0.36 + 0.18 * m) : 0.96,
      );
    }

    return Transform(
      alignment: Alignment.center,
      transform: Matrix4.diagonal3Values(
        1.0 + m * 0.22,
        1.0 - m * 0.07,
        1.0,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(borderRadius),
          boxShadow: [
            BoxShadow(
              color: (radiantTint && isDark
                      ? const Color(0xFF7C3AED)
                      : glowColor)
                  .withValues(
                alpha: (radiantTint
                        ? (isDark ? 0.36 : 0.18)
                        : (isDark ? 0.22 : 0.14)) +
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

/// Fluid morphing Liquid Glass multi-segment switching bar:
/// supports tap and horizontal finger drag with an elastic magnifying droplet pill.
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
    final raw = ((localPos.dx / trackWidth) * widget.segments.length - 0.5)
        .clamp(0.0, maxIdx);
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
          onHorizontalDragStart: reduceMotion
              ? null
              : (d) => _handleDrag(d.localPosition, trackW),
          onHorizontalDragUpdate: reduceMotion
              ? null
              : (d) => _handleDrag(d.localPosition, trackW),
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
                    // Sliding, morphing Liquid Glass lens pill
                    Positioned.fill(
                      child: AnimatedBuilder(
                        animation: _slideController,
                        builder: (context, _) {
                          final pos = reduceMotion
                              ? _selectedIndex.toDouble()
                              : _currentPos;
                          final alignX = count <= 1
                              ? 0.0
                              : -1.0 + (pos / (count - 1)) * 2.0;
                          final flightMorph = reduceMotion
                              ? 0.0
                              : (_isDragging
                                  ? 0.72
                                  : math.sin(
                                      _slideController.value * math.pi,
                                    ));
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
                    // Interactive segment labels & icons
                    Row(
                      children: List.generate(count, (i) {
                        final seg = widget.segments[i];
                        final selected = i == _selectedIndex;
                        final activeColor = isDark
                            ? AppColors.textPrimaryDark
                            : const Color(0xFF3730A3);
                        final inactiveColor = AppColors.textSecondary(isDark);

                        return Expanded(
                          child: Semantics(
                            button: true,
                            selected: selected,
                            label: seg.sublabel != null
                                ? '${seg.label}, ${seg.sublabel}'
                                : seg.label,
                            child: InkWell(
                              onTap: () {
                                if (!selected) {
                                  HapticFeedback.selectionClick();
                                  widget.onChanged(seg.value);
                                }
                              },
                              borderRadius: BorderRadius.circular(innerRadius),
                              child: ConstrainedBox(
                                constraints:
                                    BoxConstraints(minHeight: widget.minHeight),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 8,
                                  ),
                                  child: AnimatedScale(
                                    scale: (selected && !reduceMotion)
                                        ? 1.03
                                        : 1.0,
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
                                                  ? (isDark
                                                      ? Colors.white
                                                      : activeColor)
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
                                              weight: selected
                                                  ? FontWeight.w700
                                                  : FontWeight.w500,
                                              color: selected
                                                  ? activeColor
                                                  : inactiveColor,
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
                                                    : AppColors.textTertiary(
                                                        isDark,
                                                      ),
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

/// iOS-style Liquid Glass On/Off switch with elastic thumb elongation,
/// translucent backdrop lens refraction while sliding, and tap/drag support.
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
                  _dragPos = ((_dragPos ?? _controller.value) + d.delta.dx / 28.0)
                      .clamp(0.0, 1.0);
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
                final inFlight = reduceMotion
                    ? 0.0
                    : (_isPressed ? 0.85 : math.sin(t * math.pi));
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
  State<QuantixLiquidFilterPill> createState() =>
      _QuantixLiquidFilterPillState();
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
          duration: reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 160),
          curve: Curves.easeOutBack,
          child: AnimatedContainer(
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              gradient: selected
                  ? LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: isDark
                          ? [
                              accent.withValues(alpha: 0.42),
                              accent.withValues(alpha: 0.18),
                            ]
                          : [
                              Colors.white.withValues(alpha: 0.88),
                              accent.withValues(alpha: 0.16),
                            ],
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

/// Adaptive edge-to-edge scroll feather mask that activates only when content
/// extends beyond the leading or trailing viewport edge (zero layer cost at rest).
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
        final span = widget.axis == Axis.horizontal
            ? constraints.maxWidth
            : constraints.maxHeight;
        if (!span.isFinite || span <= widget.fadeExtent * 2) {
          return listened;
        }
        final frac = (widget.fadeExtent / span).clamp(0.01, 0.25);

        return ValueListenableBuilder<({bool start, bool end})>(
          valueListenable: _edges,
          child: listened,
          builder: (context, edges, innerChild) {
            if (!edges.start && !edges.end) {
              return innerChild!;
            }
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
