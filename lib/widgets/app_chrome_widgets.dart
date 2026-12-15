import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/product_model.dart';
import '../services/google_sheets_service.dart';
import '../theme/app_theme.dart';
import 'ai_provider_options.dart';
import 'quantix_ui.dart';

/// Shared Parvy Pharma brand emblem with graceful asset fallback.
class AppBrandLogo extends StatelessWidget {
  final double size;
  final double borderRadius;

  const AppBrandLogo({
    super.key,
    this.size = 36,
    this.borderRadius = 11,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: Image.asset(
        'assets/images/parvy_logo.png',
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            gradient: AppColors.primaryGradient(isDark),
            borderRadius: BorderRadius.circular(borderRadius),
          ),
          child: Center(
            child: QuantixVectorIcon(
              kind: QuantixIconKind.beaker,
              color: Colors.white,
              size: size * 0.55,
            ),
          ),
        ),
      ),
    );
  }
}

/// Shared purple gradient AI spark orb used in navigation, headers, and avatars.
class AiSparkOrb extends StatelessWidget {
  final double size;
  final double borderRadius;
  final double iconSize;
  final bool showGlow;

  const AiSparkOrb({
    super.key,
    this.size = 34,
    this.borderRadius = 11,
    this.iconSize = 18,
    this.showGlow = true,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? const [Color(0xFF9074FF), Color(0xFF6B4BFF), Color(0xFF4F38E2)]
              : const [Color(0xFF6366F1), Color(0xFF7C3AED)],
        ),
        borderRadius: BorderRadius.circular(borderRadius),
        boxShadow: showGlow
            ? [
                BoxShadow(
                  color: AppColors.primary(isDark).withValues(alpha: isDark ? 0.42 : 0.25),
                  blurRadius: 12,
                  offset: const Offset(0, 3),
                ),
              ]
            : null,
      ),
      child: Center(
        child: QuantixVectorIcon(
          kind: QuantixIconKind.spark,
          color: Colors.white,
          size: iconSize,
          filled: true,
        ),
      ),
    );
  }
}

/// Single source of truth for mapping [StockTier] to UI badge colors & tones.
QuantixBadgeTone stockTierBadgeTone(StockTier tier) => switch (tier) {
      StockTier.critical => QuantixBadgeTone.negative,
      StockTier.low || StockTier.monitor => QuantixBadgeTone.warning,
      StockTier.adequate => QuantixBadgeTone.positive,
    };

Color stockTierColor(StockTier tier, bool isDark) => switch (tier) {
      StockTier.critical => AppColors.errorTone(isDark),
      StockTier.low || StockTier.monitor => AppColors.warningTone(isDark),
      StockTier.adequate => AppColors.successTone(isDark),
    };

/// Shared pill-shaped search input field with clear button.
class SearchPillField extends StatelessWidget {
  final TextEditingController controller;
  final String hintText;
  final bool hasQuery;
  final VoidCallback? onClear;
  final double height;
  final bool compact;

  const SearchPillField({
    super.key,
    required this.controller,
    required this.hintText,
    required this.hasQuery,
    this.onClear,
    this.height = 46,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox(
      height: height,
      child: TextField(
        controller: controller,
        style: AppTypography.body(isDark, size: compact ? 13 : 13.5),
        decoration: InputDecoration(
          hintText: hintText,
          hintStyle: AppTypography.body(
            isDark,
            size: compact ? 13 : 13.5,
            weight: FontWeight.w400,
            color: AppColors.textTertiary(isDark),
          ),
          prefixIcon: Padding(
            padding: const EdgeInsets.only(left: 14, right: 8),
            child: QuantixVectorIcon(
              kind: QuantixIconKind.search,
              size: compact ? 16 : 17,
              color: AppColors.textTertiary(isDark),
            ),
          ),
          prefixIconConstraints: const BoxConstraints(minWidth: 38, minHeight: 38),
          suffixIcon: hasQuery
              ? IconButton(
                  tooltip: 'Clear search',
                  icon: Icon(
                    Icons.clear_rounded,
                    size: 16,
                    color: AppColors.textTertiary(isDark),
                  ),
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    controller.clear();
                    onClear?.call();
                  },
                )
              : null,
          filled: true,
          fillColor: AppColors.glassFieldFill(isDark),
          contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: compact ? 8 : 11),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(999),
            borderSide: BorderSide(color: AppColors.glassRimSoft(isDark)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(999),
            borderSide: BorderSide(color: AppColors.glassRimSoft(isDark)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(999),
            borderSide: BorderSide(color: AppColors.primary(isDark), width: 1.5),
          ),
        ),
      ),
    );
  }
}

/// Shared Sheet-disconnected warning banner listening to [GoogleSheetsService.connectionNotifier].
class SheetDisconnectedBanner extends StatelessWidget {
  final VoidCallback onOpenSettings;
  final VoidCallback? onDismiss;
  final EdgeInsetsGeometry padding;

  const SheetDisconnectedBanner({
    super.key,
    required this.onOpenSettings,
    this.onDismiss,
    this.padding = const EdgeInsets.fromLTRB(12, 2, 12, 4),
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ValueListenableBuilder<SheetConnectionState>(
      valueListenable: GoogleSheetsService().connectionNotifier,
      builder: (context, connState, _) {
        if (!connState.isWarning) return const SizedBox.shrink();
        final isNotConfigured = connState.status == SheetConnectionStatus.notConfigured;
        final accent =
            isNotConfigured ? AppColors.warningTone(isDark) : AppColors.errorTone(isDark);
        final bg = isNotConfigured ? AppColors.warningSoft(isDark) : AppColors.errorSoft(isDark);

        return Padding(
          padding: padding,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: bg.withValues(alpha: isDark ? 0.85 : 0.92),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: accent.withValues(alpha: 0.35), width: 1.0),
            ),
            child: Row(
              children: [
                Icon(Icons.warning_amber_rounded, size: 18, color: accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isNotConfigured
                        ? 'Not connected to Google Sheet — deductions save locally only.'
                        : 'Google Sheet disconnected: ${connState.message}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.label(
                      isDark,
                      size: 11.5,
                      weight: FontWeight.w600,
                      color: AppColors.textPrimary(isDark),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                InkWell(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    onOpenSettings();
                  },
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: accent.withValues(alpha: 0.4)),
                    ),
                    child: Text(
                      isNotConfigured ? 'Connect' : 'Settings',
                      style: AppTypography.label(
                        isDark,
                        size: 11,
                        weight: FontWeight.w700,
                        color: accent,
                      ),
                    ),
                  ),
                ),
                if (onDismiss != null) ...[
                  const SizedBox(width: 4),
                  InkWell(
                    onTap: onDismiss,
                    borderRadius: BorderRadius.circular(999),
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Icon(
                        Icons.close_rounded,
                        size: 16,
                        color: AppColors.textSecondary(isDark),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Unified shell-aware page wrapper removing per-screen inset/ambient branching.
class QuantixPageShell extends StatelessWidget {
  final double topOverlayInset;
  final Widget child;

  const QuantixPageShell({
    super.key,
    required this.topOverlayInset,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final embedded = topOverlayInset > 0;
    return Scaffold(
      backgroundColor: embedded ? Colors.transparent : AppColors.canvas(isDark),
      body: QuantixAmbientBackground(
        isDark: isDark,
        enabled: !embedded,
        child: child,
      ),
    );
  }
}

/// Shared modal dialog for selecting Gemini/Groq provider & API keys.
Future<void> showAiProviderDialog(
  BuildContext context, {
  VoidCallback? onSaved,
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  return showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: QuantixGlassContainer(
          borderRadius: 28,
          enableElasticity: false,
          padding: EdgeInsets.zero,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.tune_rounded, size: 20, color: AppColors.primary(isDark)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'AI Provider & Key',
                        style: AppTypography.heading(isDark, size: 16),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      icon: Icon(
                        Icons.close_rounded,
                        size: 20,
                        color: AppColors.textSecondary(isDark),
                      ),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                AiProviderOptionsPanel(
                  onSaved: () {
                    if (ctx.mounted) Navigator.pop(ctx);
                    onSaved?.call();
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
