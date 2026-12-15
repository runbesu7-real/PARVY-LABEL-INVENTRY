import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';
import 'quantix_ui.dart';

/// Interactive control panel for live Liquid Glass parameter tuning.
class LiquidGlassControlPanel extends StatelessWidget {
  final bool isDark;
  final LiquidGlassSettingsData settings;

  const LiquidGlassControlPanel({
    super.key,
    required this.isDark,
    required this.settings,
  });

  void _update(LiquidGlassSettingsData next) =>
      LiquidGlassController.instance.update(next);

  @override
  Widget build(BuildContext context) {
    final controller = LiquidGlassController.instance;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: SizedBox(
            height: 108,
            width: double.infinity,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image.asset(
                  'assets/images/dot_matrix_bg.jpg',
                  fit: BoxFit.cover,
                  alignment: Alignment.center,
                ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.24),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'LIVE SAMPLE\nRED / GOLD MATRIX',
                        style: TextStyle(
                          color: Color(0xCCFFFFFF),
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                        ),
                      ),
                      Container(
                        width: 28,
                        height: 28,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            colors: [Color(0xFFEF4444), Color(0xFFF59E0B)],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Center(
                  child: QuantixGlassContainer(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: Color(0xFF34D399),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          settings.elasticity > 0
                              ? 'Liquid Glass • Drag Me'
                              : 'Liquid Glass • ${settings.mode.label}',
                          style: AppTypography.label(
                            isDark,
                            size: 13,
                            weight: FontWeight.w700,
                            color: (settings.overLightOverride == true && !isDark)
                                ? Colors.white
                                : AppColors.textPrimary(isDark),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            _presetChip(
              label: 'Shader Water',
              onTap: () => _update(const LiquidGlassSettingsData()),
            ),
            _presetChip(
              label: 'Smoked Frosted',
              onTap: () => _update(
                const LiquidGlassSettingsData(
                  mode: LiquidGlassRefractionMode.shader,
                  displacementScale: 100.0,
                  blurAmount: 0.40,
                  saturation: 110.0,
                  aberrationIntensity: 2.0,
                  elasticity: 0.00,
                ),
              ),
            ),
            _presetChip(
              label: 'rdev Classic',
              onTap: () => _update(
                const LiquidGlassSettingsData(
                  mode: LiquidGlassRefractionMode.standard,
                  displacementScale: 70.0,
                  blurAmount: 0.06,
                  saturation: 140.0,
                  aberrationIntensity: 2.0,
                  elasticity: 0.15,
                ),
              ),
            ),
            _presetChip(
              label: 'Reset',
              isSubtle: true,
              onTap: controller.resetToDefaults,
            ),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          'Refraction Mode',
          style: AppTypography.label(
            isDark,
            size: 12.5,
            weight: FontWeight.w700,
            color: AppColors.textPrimary(isDark),
          ),
        ),
        const SizedBox(height: 8),
        QuantixLiquidSegmentedSwitch<LiquidGlassRefractionMode>(
          segments: LiquidGlassRefractionMode.values
              .map((m) => QuantixLiquidSegment(value: m, label: m.label))
              .toList(),
          value: settings.mode,
          minHeight: 44,
          onChanged: (m) => _update(settings.copyWith(mode: m)),
        ),
        const SizedBox(height: 12),
        _glassSliderRow(
          label: 'Displacement Scale',
          caption: 'Controls edge refraction intensity',
          valueText: '${settings.displacementScale.round()}',
          accentColor: AppColors.infoTone(isDark),
          value: settings.displacementScale.clamp(0.0, 200.0),
          min: 0.0,
          max: 200.0,
          divisions: 200,
          onChanged: (v) =>
              _update(settings.copyWith(displacementScale: v.roundToDouble())),
        ),
        _glassSliderRow(
          label: 'Blur Amount',
          caption: 'Controls optical backdrop frost (0.00 = clear)',
          valueText: settings.blurAmount.toStringAsFixed(2),
          accentColor: AppColors.successTone(isDark),
          value: settings.blurAmount.clamp(0.0, 1.0),
          min: 0.0,
          max: 1.0,
          divisions: 100,
          onChanged: (v) => _update(
            settings.copyWith(blurAmount: double.parse(v.toStringAsFixed(2))),
          ),
        ),
        _glassSliderRow(
          label: 'Saturation',
          caption: 'Controls backdrop color saturation',
          valueText: '${settings.saturation.round()}%',
          accentColor: AppColors.secondaryAccent(isDark),
          value: settings.saturation.clamp(0.0, 300.0),
          min: 0.0,
          max: 300.0,
          divisions: 30,
          onChanged: (v) =>
              _update(settings.copyWith(saturation: (v / 10).round() * 10.0)),
        ),
        _glassSliderRow(
          label: 'Chromatic Aberration',
          caption: 'Controls RGB edge dispersion split',
          valueText: '${settings.aberrationIntensity.round()}',
          accentColor: const Color(0xFF22D3EE),
          value: settings.aberrationIntensity.clamp(0.0, 20.0),
          min: 0.0,
          max: 20.0,
          divisions: 20,
          onChanged: (v) =>
              _update(settings.copyWith(aberrationIntensity: v.roundToDouble())),
        ),
        _glassSliderRow(
          label: 'Elasticity',
          caption: 'Controls interactive liquid drag stretch & spring bounce',
          valueText: settings.elasticity.toStringAsFixed(2),
          accentColor: AppColors.warningTone(isDark),
          value: settings.elasticity.clamp(0.0, 1.0),
          min: 0.0,
          max: 1.0,
          divisions: 20,
          onChanged: (v) => _update(
            settings.copyWith(elasticity: double.parse(v.toStringAsFixed(2))),
          ),
        ),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Corner Radius',
                    style: AppTypography.label(
                      isDark,
                      size: 12.5,
                      weight: FontWeight.w700,
                      color: AppColors.textPrimary(isDark),
                    ),
                  ),
                  Text(
                    settings.cornerRadius == null
                        ? 'Auto (per-widget pill/card radius)'
                        : 'Override: ${settings.cornerRadius!.round()}px',
                    style: AppTypography.body(
                      isDark,
                      size: 11,
                      weight: FontWeight.w400,
                      color: AppColors.textSecondary(isDark),
                    ),
                  ),
                ],
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  settings.cornerRadius == null ? 'Auto' : 'Manual',
                  style: AppTypography.label(
                    isDark,
                    size: 11.5,
                    weight: FontWeight.w600,
                    color: AppColors.textSecondary(isDark),
                  ),
                ),
                const SizedBox(width: 8),
                QuantixLiquidSwitch(
                  value: settings.cornerRadius == null,
                  semanticsLabel: 'Auto full pill corner radius',
                  onChanged: (auto) {
                    if (auto) {
                      _update(settings.copyWith(clearCornerRadius: true));
                    } else {
                      _update(settings.copyWith(cornerRadius: 32.0));
                    }
                  },
                ),
              ],
            ),
          ],
        ),
        Slider(
          value: (settings.cornerRadius ?? 32.0).clamp(0.0, 60.0),
          min: 0.0,
          max: 60.0,
          divisions: 60,
          activeColor: const Color(0xFFF472B6),
          onChanged: (v) => _update(settings.copyWith(cornerRadius: v.roundToDouble())),
        ),
        const SizedBox(height: 6),
        Text(
          'Over Light',
          style: AppTypography.label(
            isDark,
            size: 12.5,
            weight: FontWeight.w700,
            color: AppColors.textPrimary(isDark),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Tint glass darker on bright backgrounds',
          style: AppTypography.body(
            isDark,
            size: 11,
            weight: FontWeight.w400,
            color: AppColors.textSecondary(isDark),
          ),
        ),
        const SizedBox(height: 8),
        QuantixLiquidSegmentedSwitch<int>(
          segments: const [
            QuantixLiquidSegment<int>(value: 0, label: 'Auto'),
            QuantixLiquidSegment<int>(value: 1, label: 'Dark Glass'),
            QuantixLiquidSegment<int>(value: 2, label: 'Over Light'),
          ],
          value: settings.overLightOverride == null
              ? 0
              : (settings.overLightOverride! ? 2 : 1),
          minHeight: 44,
          onChanged: (idx) {
            if (idx == 0) {
              _update(settings.copyWith(clearOverLight: true));
            } else {
              _update(settings.copyWith(overLightOverride: idx == 2));
            }
          },
        ),
      ],
    );
  }

  Widget _presetChip({
    required String label,
    required VoidCallback onTap,
    bool isSubtle = false,
  }) {
    return ActionChip(
      label: Text(
        label,
        style: AppTypography.label(
          isDark,
          size: 11,
          weight: FontWeight.w600,
          color: isSubtle ? AppColors.textSecondary(isDark) : AppColors.textPrimary(isDark),
        ),
      ),
      backgroundColor: AppColors.glassControlFill(isDark),
      side: BorderSide(color: AppColors.glassRimSoft(isDark)),
      onPressed: () {
        HapticFeedback.selectionClick();
        onTap();
      },
    );
  }

  Widget _glassSliderRow({
    required String label,
    required String caption,
    required String valueText,
    required Color accentColor,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required ValueChanged<double> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: AppTypography.label(
                    isDark,
                    size: 12.5,
                    weight: FontWeight.w700,
                    color: AppColors.textPrimary(isDark),
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: accentColor.withValues(alpha: 0.40)),
                ),
                child: Text(
                  valueText,
                  style: AppTypography.numeric(
                    isDark,
                    size: 11.5,
                    weight: FontWeight.w700,
                    color: accentColor,
                  ),
                ),
              ),
            ],
          ),
          Text(
            caption,
            style: AppTypography.body(
              isDark,
              size: 11,
              weight: FontWeight.w400,
              color: AppColors.textSecondary(isDark),
            ),
          ),
          Slider(
            value: value,
            min: min,
            max: max,
            divisions: divisions,
            activeColor: accentColor,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}
