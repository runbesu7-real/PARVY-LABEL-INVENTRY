import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Optical refraction mode matching rdev/liquid-glass-react (`standard | polar | prominent | shader`).
enum LiquidGlassRefractionMode {
  standard,
  polar,
  prominent,
  shader;

  String get label => switch (this) {
        LiquidGlassRefractionMode.standard => 'Standard',
        LiquidGlassRefractionMode.polar => 'Polar',
        LiquidGlassRefractionMode.prominent => 'Prominent',
        LiquidGlassRefractionMode.shader => 'Shader',
      };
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

  Future<void>? _initFuture;

  Future<void> init() => _initFuture ??= _load();

  Future<void> _load() async {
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
    } catch (e) {
      debugPrint('LiquidGlassController load notice: $e');
    }
  }

  void update(LiquidGlassSettingsData next) {
    settingsNotifier.value = next;
    _persist(next);
  }

  void resetToDefaults() => update(const LiquidGlassSettingsData());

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
    } catch (e) {
      debugPrint('LiquidGlassController save notice: $e');
    }
  }
}
