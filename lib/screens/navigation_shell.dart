import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/ai_agent_service.dart';
import '../services/google_sheets_service.dart';
import '../theme/app_navigation.dart';
import '../theme/app_theme.dart';
import '../theme/theme_controller.dart';
import '../widgets/app_chrome_widgets.dart';
import '../widgets/quantix_ui.dart';
import '../widgets/telegram_widgets.dart';
import 'ai_chat_screen.dart';
import 'deduction_history_screen.dart';
import 'record_deduction_screen.dart';
import 'settings_screen.dart';
import 'stock_catalog_screen.dart';

class MainNavigationShell extends StatefulWidget {
  const MainNavigationShell({super.key});

  @override
  State<MainNavigationShell> createState() => _MainNavigationShellState();
}

class _MainNavigationShellState extends State<MainNavigationShell>
    with TickerProviderStateMixin {
  int _currentIndex = AppTab.deduct;
  String? _preselectedProduct;
  bool _sidebarCollapsed = false;
  late final PageController _pageController;

  bool _startupWarningShown = false;
  bool _bannerDismissed = false;

  final List<double> _tabScrollOffsets = List<double>.filled(5, 0.0);
  final ValueNotifier<double> _headerFrostNotifier = ValueNotifier<double>(0.0);
  late final AnimationController _headerFrostController;
  Animation<double>? _headerFrostAnim;

  static const List<_NavTabMeta> _tabs = [
    _NavTabMeta(
      index: AppTab.deduct,
      section: 'Overview',
      shortLabel: 'Deduct',
      title: 'Deduct Stock',
      iconKind: QuantixIconKind.deduct,
    ),
    _NavTabMeta(
      index: AppTab.log,
      section: 'Overview',
      shortLabel: 'Log',
      title: 'History Log',
      iconKind: QuantixIconKind.ledger,
    ),
    _NavTabMeta(
      index: AppTab.ai,
      section: 'Intelligence',
      shortLabel: 'AI Agent',
      title: 'Sai AI Assistant',
      iconKind: QuantixIconKind.spark,
      badgeText: 'AI',
    ),
    _NavTabMeta(
      index: AppTab.skus,
      section: 'Inventory',
      shortLabel: 'SKUs',
      title: 'SKU Catalog',
      iconKind: QuantixIconKind.catalog,
    ),
    _NavTabMeta(
      index: AppTab.settings,
      section: 'System',
      shortLabel: 'Sync',
      title: 'Settings',
      iconKind: QuantixIconKind.sync,
    ),
  ];

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: _currentIndex);
    _headerFrostController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    )..addListener(() {
        final anim = _headerFrostAnim;
        if (anim != null) _headerFrostNotifier.value = anim.value;
      });

    GoogleSheetsService().connectionNotifier.addListener(_onConnectionChanged);
  }

  void _onConnectionChanged() {
    if (!mounted) return;
    final state = GoogleSheetsService().connectionNotifier.value;
    if (!state.isWarning && _bannerDismissed) {
      setState(() => _bannerDismissed = false);
    }
    if (!_startupWarningShown && state.isWarning) {
      _startupWarningShown = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        TelegramToast.show(
          context,
          message: state.status == SheetConnectionStatus.notConfigured
              ? 'Warning: Google Sheet is not connected — setup in Settings'
              : 'Warning: Not connected to Google Sheet (${state.message})',
          isSuccess: false,
          icon: Icons.warning_amber_rounded,
          duration: const Duration(seconds: 4),
        );
      });
    }
  }

  @override
  void dispose() {
    GoogleSheetsService().connectionNotifier.removeListener(_onConnectionChanged);
    _pageController.dispose();
    _headerFrostController.dispose();
    _headerFrostNotifier.dispose();
    super.dispose();
  }

  void _handleTabScrollMetrics(int tabIndex, ScrollMetrics metrics) {
    if (metrics.axis != Axis.vertical) return;
    final clampedPx = metrics.pixels.clamp(0.0, 64.0);
    if ((_tabScrollOffsets[tabIndex] - clampedPx).abs() < 0.25) return;
    _tabScrollOffsets[tabIndex] = clampedPx;
    if (tabIndex != _currentIndex) return;

    if (_headerFrostController.isAnimating) _headerFrostController.stop();
    final nextProgress = (clampedPx / 44.0).clamp(0.0, 1.0);
    if ((_headerFrostNotifier.value - nextProgress).abs() >= 0.005 ||
        nextProgress == 0.0 ||
        nextProgress == 1.0) {
      _headerFrostNotifier.value = nextProgress;
    }
  }

  void _syncHeaderFrostForTab(int index, {bool reduceMotion = false}) {
    final target = (_tabScrollOffsets[index] / 44.0).clamp(0.0, 1.0);
    if (reduceMotion || (_headerFrostNotifier.value - target).abs() < 0.01) {
      _headerFrostController.stop();
      _headerFrostNotifier.value = target;
      return;
    }
    _headerFrostAnim = Tween<double>(
      begin: _headerFrostNotifier.value,
      end: target,
    ).animate(
      CurvedAnimation(parent: _headerFrostController, curve: Curves.easeOutCubic),
    );
    _headerFrostController.forward(from: 0.0);
  }

  Widget _wrapTabScrollTracker(int tabIndex, Widget child) {
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        _handleTabScrollMetrics(tabIndex, n.metrics);
        return false;
      },
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: (n) {
          _handleTabScrollMetrics(tabIndex, n.metrics);
          return false;
        },
        child: child,
      ),
    );
  }

  void _navigateToTab(int index, {String? preselectedProduct}) {
    HapticFeedback.selectionClick();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    setState(() {
      _currentIndex = index;
      if (preselectedProduct != null) {
        _preselectedProduct = preselectedProduct;
      }
    });
    _syncHeaderFrostForTab(index, reduceMotion: reduceMotion);
    if (_pageController.hasClients) {
      _pageController.animateToPage(
        index,
        duration: const Duration(milliseconds: 280),
        curve: Curves.fastOutSlowIn,
      );
    }
  }

  void _cycleThemeMode() {
    HapticFeedback.selectionClick();
    final current = ThemeController().mode;
    final next = current == ThemeMode.system
        ? ThemeMode.dark
        : (current == ThemeMode.dark ? ThemeMode.light : ThemeMode.system);
    ThemeController().setMode(next);
    final label = switch (next) {
      ThemeMode.system => 'Theme: Auto (System)',
      ThemeMode.dark => 'Theme: Dark Mode',
      ThemeMode.light => 'Theme: Light Mode',
    };
    TelegramToast.show(
      context,
      message: label,
      isSuccess: true,
      icon: switch (next) {
        ThemeMode.system => Icons.brightness_auto_rounded,
        ThemeMode.dark => Icons.dark_mode_rounded,
        ThemeMode.light => Icons.light_mode_rounded,
      },
      duration: const Duration(seconds: 2),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final media = MediaQuery.of(context);
    final isWideLayout = media.size.width >= 960;
    final showFloatingNav = !isWideLayout && media.viewInsets.bottom == 0;
    final bottomInsetPad = media.padding.bottom > 4 ? media.padding.bottom : 8.0;
    final topOverlayHeight = media.padding.top + 52.0;
    final navOverlayHeight = showFloatingNav ? (76.0 + bottomInsetPad) : 0.0;

    final screens = [
      _wrapTabScrollTracker(
        AppTab.deduct,
        RecordDeductionScreen(
          key: ValueKey(_preselectedProduct ?? 'default_record'),
          initialProduct: _preselectedProduct,
          topOverlayInset: topOverlayHeight,
          bottomOverlayInset: navOverlayHeight,
          onNavigateToTab: _navigateToTab,
        ),
      ),
      _wrapTabScrollTracker(
        AppTab.log,
        DeductionHistoryScreen(
          topOverlayInset: topOverlayHeight,
          bottomOverlayInset: navOverlayHeight,
          onAddDeductionPressed: () => _navigateToTab(AppTab.deduct),
        ),
      ),
      _wrapTabScrollTracker(
        AppTab.ai,
        AiChatScreen(
          isEmbedded: true,
          isActive: _currentIndex == AppTab.ai,
          topOverlayInset: topOverlayHeight,
          bottomOverlayInset: navOverlayHeight,
          onNavigateToTab: _navigateToTab,
        ),
      ),
      _wrapTabScrollTracker(
        AppTab.skus,
        StockCatalogScreen(
          topOverlayInset: topOverlayHeight,
          bottomOverlayInset: navOverlayHeight,
          onSelectProductForDeduction: (productName) {
            _navigateToTab(AppTab.deduct, preselectedProduct: productName);
          },
        ),
      ),
      _wrapTabScrollTracker(
        AppTab.settings,
        SettingsScreen(
          topOverlayInset: topOverlayHeight,
          bottomOverlayInset: navOverlayHeight,
          onSettingsUpdated: () => setState(() {}),
          onNavigateToTab: _navigateToTab,
        ),
      ),
    ];

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
        statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
        systemNavigationBarColor: AppColors.surface(isDark),
        systemNavigationBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: AppColors.canvas(isDark),
        body: Row(
          children: [
            if (isWideLayout) _buildQuantixSidebar(context, isDark),
            Expanded(
              child: QuantixAmbientBackground(
                isDark: isDark,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: PageView(
                        controller: _pageController,
                        physics: const BouncingScrollPhysics(),
                        onPageChanged: (index) {
                          setState(() {
                            _currentIndex = index;
                            if (index != AppTab.deduct) {
                              _preselectedProduct = null;
                            }
                          });
                          _syncHeaderFrostForTab(index, reduceMotion: reduceMotion);
                        },
                        children: screens,
                      ),
                    ),
                    if (showFloatingNav)
                      Positioned(
                        bottom: 0,
                        left: 0,
                        right: 0,
                        height: bottomInsetPad + 18,
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.bottomCenter,
                                end: Alignment.topCenter,
                                colors: [
                                  AppColors.canvas(isDark).withValues(alpha: 0.36),
                                  AppColors.canvas(isDark).withValues(alpha: 0.0),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: _buildScrollReactiveTopHeader(
                        context,
                        isDark,
                        isWideLayout: isWideLayout,
                        topPadding: media.padding.top,
                      ),
                    ),
                    if (!_bannerDismissed)
                      Positioned(
                        top: topOverlayHeight,
                        left: 0,
                        right: 0,
                        child: SheetDisconnectedBanner(
                          onOpenSettings: () => _navigateToTab(AppTab.settings),
                          onDismiss: () => setState(() => _bannerDismissed = true),
                        ),
                      ),
                    if (showFloatingNav)
                      Positioned(
                        left: 14,
                        right: 14,
                        bottom: bottomInsetPad,
                        child: _buildBottomNav(context, isDark),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuantixSidebar(BuildContext context, bool isDark) {
    final width = _sidebarCollapsed ? 76.0 : 244.0;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      width: width,
      decoration: BoxDecoration(
        color: AppColors.surface(isDark),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            AppColors.ambientTop(isDark).withValues(alpha: isDark ? 0.55 : 0.45),
            AppColors.surface(isDark),
            AppColors.surface(isDark),
          ],
          stops: const [0.0, 0.28, 1.0],
        ),
        border: Border(right: BorderSide(color: AppColors.border(isDark), width: 1.0)),
      ),
      child: SafeArea(
        right: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                _sidebarCollapsed ? 14 : 16,
                16,
                14,
                14,
              ),
              child: Row(
                mainAxisAlignment: _sidebarCollapsed
                    ? MainAxisAlignment.center
                    : MainAxisAlignment.spaceBetween,
                children: [
                  if (!_sidebarCollapsed)
                    Expanded(
                      child: Row(
                        children: [
                          const AppBrandLogo(size: 32, borderRadius: 16),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'Parvy',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTypography.heading(isDark, size: 15, weight: FontWeight.w700),
                                ),
                                Text(
                                  'Stock Intelligence',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTypography.label(
                                    isDark,
                                    size: 10.5,
                                    weight: FontWeight.w500,
                                    color: AppColors.textTertiary(isDark),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  Semantics(
                    button: true,
                    label: _sidebarCollapsed ? 'Expand sidebar' : 'Collapse sidebar',
                    child: InkWell(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() => _sidebarCollapsed = !_sidebarCollapsed);
                      },
                      borderRadius: BorderRadius.circular(999),
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: AppColors.glassControlFill(isDark),
                          shape: BoxShape.circle,
                          border: Border.all(color: AppColors.glassRimSoft(isDark)),
                        ),
                        child: Icon(
                          _sidebarCollapsed
                              ? Icons.chevron_right_rounded
                              : Icons.chevron_left_rounded,
                          size: 18,
                          color: AppColors.textSecondary(isDark),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (!_sidebarCollapsed)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    QuantixGradientText(
                      'Parvy Pharma\nWorkspace',
                      isDark: isDark,
                      style: AppTypography.display(isDark, size: 19, weight: FontWeight.w700, height: 1.22),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Live label ledger & AI ops',
                      style: AppTypography.label(
                        isDark,
                        size: 11,
                        weight: FontWeight.w500,
                        color: AppColors.textTertiary(isDark),
                      ),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: ValueListenableBuilder<int>(
                valueListenable: GoogleSheetsService().pendingCountNotifier,
                builder: (context, pendingCount, _) => ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  children: _buildSidebarItems(isDark, pendingCount),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: ValueListenableBuilder<ThemeMode>(
                valueListenable: ThemeController().modeNotifier,
                builder: (context, mode, _) {
                  final modeLabel = switch (mode) {
                    ThemeMode.system => 'Auto Theme',
                    ThemeMode.dark => 'Dark Theme',
                    ThemeMode.light => 'Light Theme',
                  };
                  final modeIcon = switch (mode) {
                    ThemeMode.system => Icons.brightness_auto_rounded,
                    ThemeMode.dark => Icons.dark_mode_rounded,
                    ThemeMode.light => Icons.light_mode_rounded,
                  };
                  return InkWell(
                    onTap: _cycleThemeMode,
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: _sidebarCollapsed ? 0 : 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.glassControlFill(isDark),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: AppColors.glassRimSoft(isDark)),
                      ),
                      child: Row(
                        mainAxisAlignment: _sidebarCollapsed
                            ? MainAxisAlignment.center
                            : MainAxisAlignment.start,
                        children: [
                          Icon(modeIcon, size: 17, color: AppColors.primary(isDark)),
                          if (!_sidebarCollapsed) ...[
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                modeLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.label(
                                  isDark,
                                  size: 12,
                                  color: AppColors.textPrimary(isDark),
                                ),
                              ),
                            ),
                            Icon(
                              Icons.swap_horiz_rounded,
                              size: 15,
                              color: AppColors.textTertiary(isDark),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildSidebarItems(bool isDark, int pendingCount) {
    final List<Widget> widgets = [];
    String? lastSection;

    for (final tab in _tabs) {
      if (tab.section != lastSection) {
        lastSection = tab.section;
        if (!_sidebarCollapsed) {
          widgets.add(
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 14, 10, 6),
              child: Text(
                tab.section,
                style: AppTypography.label(
                  isDark,
                  size: 11,
                  weight: FontWeight.w500,
                  color: AppColors.textTertiary(isDark),
                ),
              ),
            ),
          );
        } else {
          widgets.add(const SizedBox(height: 8));
        }
      }

      final isSelected = _currentIndex == tab.index;
      final badge = tab.index == AppTab.settings && pendingCount > 0
          ? '$pendingCount'
          : tab.badgeText;

      widgets.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: InkWell(
            onTap: () => _navigateToTab(tab.index),
            borderRadius: BorderRadius.circular(12),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              height: 44,
              padding: EdgeInsets.symmetric(horizontal: _sidebarCollapsed ? 0 : 12),
              decoration: BoxDecoration(
                gradient: isSelected ? AppColors.activeNavGradient(isDark) : null,
                borderRadius: BorderRadius.circular(12),
                border: isSelected
                    ? Border.all(color: AppColors.borderHighlight(isDark), width: 1.0)
                    : Border.all(color: Colors.transparent),
                boxShadow: isSelected && isDark
                    ? [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.35),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ]
                    : null,
              ),
              child: Row(
                mainAxisAlignment:
                    _sidebarCollapsed ? MainAxisAlignment.center : MainAxisAlignment.start,
                children: [
                  QuantixVectorIcon(
                    kind: tab.iconKind,
                    size: 18,
                    filled: isSelected,
                    color: isSelected
                        ? AppColors.textPrimary(isDark)
                        : AppColors.textSecondary(isDark),
                  ),
                  if (!_sidebarCollapsed) ...[
                    const SizedBox(width: 11),
                    Expanded(
                      child: Text(
                        tab.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.body(
                          isDark,
                          size: 13.5,
                          weight: isSelected ? FontWeight.w600 : FontWeight.w500,
                          color: isSelected
                              ? AppColors.textPrimary(isDark)
                              : AppColors.textSecondary(isDark),
                        ),
                      ),
                    ),
                    if (badge != null && !isSelected)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceNested(isDark),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: AppColors.border(isDark)),
                        ),
                        child: Text(
                          badge,
                          style: AppTypography.label(
                            isDark,
                            size: 10,
                            weight: FontWeight.w600,
                            color: AppColors.textSecondary(isDark),
                          ),
                        ),
                      ),
                    if (isSelected)
                      Container(
                        width: 2.5,
                        height: 16,
                        decoration: BoxDecoration(
                          color: isDark ? Colors.white : AppColors.primary(isDark),
                          borderRadius: BorderRadius.circular(2),
                          boxShadow: [
                            BoxShadow(
                              color: (isDark ? Colors.white : AppColors.primary(isDark))
                                  .withValues(alpha: 0.55),
                              blurRadius: 6,
                            ),
                          ],
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    }
    return widgets;
  }

  Widget _buildScrollReactiveTopHeader(
    BuildContext context,
    bool isDark, {
    required bool isWideLayout,
    required double topPadding,
  }) {
    final canopyHeight = topPadding + 54.0;
    const bottomRadius = BorderRadius.vertical(bottom: Radius.circular(28));
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return ValueListenableBuilder<double>(
      valueListenable: _headerFrostNotifier,
      builder: (context, rawProgress, _) {
        final p = Curves.easeOutCubic.transform(rawProgress.clamp(0.0, 1.0));
        final blurSigma = 22.0 * p;
        final slideY = reduceMotion ? 0.0 : -14.0 * (1.0 - p);

        final canopySurface = DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: bottomRadius,
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: isDark
                  ? [
                      const Color(0xFF121628).withValues(alpha: 0.78 * p),
                      const Color(0xFF181D34).withValues(alpha: 0.62 * p),
                      const Color(0xFF121628).withValues(alpha: 0.46 * p),
                    ]
                  : [
                      Colors.white.withValues(alpha: 0.88 * p),
                      const Color(0xFFF3F6FF).withValues(alpha: 0.74 * p),
                      Colors.white.withValues(alpha: 0.62 * p),
                    ],
            ),
          ),
          child: Stack(
            children: [
              Positioned(
                left: -1,
                right: -1,
                top: -2,
                bottom: 0,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: bottomRadius,
                      border: Border.all(
                        color: Colors.white.withValues(alpha: (isDark ? 0.22 : 0.92) * p),
                        width: 1.0,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );

        return SizedBox(
          height: canopyHeight,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              if (p < 0.98)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: topPadding + 24,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            AppColors.canvas(isDark).withValues(alpha: 0.34 * (1.0 - p)),
                            AppColors.canvas(isDark).withValues(alpha: 0.0),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              if (p > 0.01)
                Positioned.fill(
                  child: IgnorePointer(
                    child: Transform.translate(
                      offset: Offset(0, slideY),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: bottomRadius,
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: (isDark ? 0.34 : 0.08) * p),
                              blurRadius: 24 * p,
                              offset: Offset(0, 8 * p),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: bottomRadius,
                          child: blurSigma > 0.3
                              ? BackdropFilter(
                                  filter: ui.ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
                                  child: canopySurface,
                                )
                              : canopySurface,
                        ),
                      ),
                    ),
                  ),
                ),
              Positioned(
                top: topPadding + (ui.lerpDouble(6.0, 5.0, p) ?? 6.0),
                left: 12,
                right: 12,
                child: _buildTopBar(
                  context,
                  isDark,
                  isWideLayout: isWideLayout,
                  scrollFrostProgress: p,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildTopBar(
    BuildContext context,
    bool isDark, {
    required bool isWideLayout,
    double scrollFrostProgress = 0.0,
  }) {
    final currentTab = _tabs[_currentIndex];
    final isChatTab = _currentIndex == AppTab.ai;
    final headerTitle = isChatTab && !isWideLayout ? 'Sai AI' : currentTab.title;
    final pillOpacity = (1.0 - scrollFrostProgress * 1.15).clamp(0.0, 1.0);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final leftPad = isWideLayout
        ? (ui.lerpDouble(14, 6, scrollFrostProgress) ?? 14)
        : (ui.lerpDouble(4, 2, scrollFrostProgress) ?? 4);

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Flexible(
          child: Stack(
            alignment: Alignment.centerLeft,
            children: [
              if (pillOpacity > 0.01)
                Positioned.fill(
                  child: IgnorePointer(
                    child: Opacity(
                      opacity: pillOpacity,
                      child: const QuantixGlassContainer(
                        borderRadius: 999,
                        padding: EdgeInsets.zero,
                        child: SizedBox.expand(),
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: EdgeInsets.fromLTRB(leftPad, 4, 12, 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    if (!isWideLayout) ...[
                      isChatTab
                          ? const AiSparkOrb(size: 26, borderRadius: 13, iconSize: 14)
                          : const AppBrandLogo(size: 26, borderRadius: 13),
                      const SizedBox(width: 8),
                    ],
                    Flexible(
                      child: AnimatedSwitcher(
                        duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 220),
                        transitionBuilder: (child, animation) => FadeTransition(
                          opacity: animation,
                          child: reduceMotion
                              ? child
                              : SlideTransition(
                                  position: Tween<Offset>(
                                    begin: const Offset(0.0, 0.14),
                                    end: Offset.zero,
                                  ).animate(
                                    CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
                                  ),
                                  child: child,
                                ),
                        ),
                        child: Row(
                          key: ValueKey<int>(_currentIndex),
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (isWideLayout) ...[
                              QuantixVectorIcon(
                                kind: currentTab.iconKind,
                                size: 14,
                                color: AppColors.textTertiary(isDark),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '${currentTab.section} / ',
                                style: AppTypography.label(
                                  isDark,
                                  size: 12,
                                  weight: FontWeight.w500,
                                  color: AppColors.textTertiary(isDark),
                                ),
                              ),
                            ],
                            Flexible(
                              child: Text(
                                headerTitle,
                                style: AppTypography.heading(isDark, size: 13.5, weight: FontWeight.w700),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ValueListenableBuilder<int>(
              valueListenable: GoogleSheetsService().pendingCountNotifier,
              builder: (context, pendingCount, _) =>
                  ValueListenableBuilder<SheetConnectionState>(
                valueListenable: GoogleSheetsService().connectionNotifier,
                builder: (context, connState, _) {
                  final isUnsynced = pendingCount > 0;
                  final isConnected = connState.status == SheetConnectionStatus.connected;
                  final isChecking = connState.status == SheetConnectionStatus.checking;

                  final (statusText, dotColor, textTone, tooltipMsg) = isUnsynced
                      ? (
                          '$pendingCount',
                          AppColors.warningTone(isDark),
                          isDark ? AppColors.warningTone(isDark) : const Color(0xFFB45309),
                          '$pendingCount offline deductions waiting to sync',
                        )
                      : isConnected
                          ? (
                              'Live',
                              AppColors.successTone(isDark),
                              isDark ? AppColors.successTone(isDark) : const Color(0xFF047857),
                              'Connected to Google Sheets',
                            )
                          : isChecking
                              ? (
                                  'Syncing',
                                  AppColors.infoTone(isDark),
                                  isDark ? AppColors.infoTone(isDark) : const Color(0xFF1D4ED8),
                                  'Checking Google Sheet connection...',
                                )
                              : (
                                  'Offline',
                                  AppColors.errorTone(isDark),
                                  isDark ? AppColors.errorTone(isDark) : const Color(0xFFB91C1C),
                                  connState.message,
                                );

                  return QuantixGlassContainer(
                    borderRadius: 999,
                    rimColor: dotColor.withValues(alpha: isDark ? 0.36 : 0.42),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    child: Tooltip(
                      message: tooltipMsg,
                      child: InkWell(
                        onTap: () => _navigateToTab(AppTab.settings),
                        borderRadius: BorderRadius.circular(999),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              QuantixLiveDot(
                                color: dotColor,
                                size: 5.5,
                                pulse: isConnected || isUnsynced || isChecking,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                statusText,
                                style: AppTypography.label(
                                  isDark,
                                  size: 10.5,
                                  weight: FontWeight.w700,
                                  color: textTone,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            if (isChatTab) ...[
              const SizedBox(width: 6),
              QuantixGlassContainer(
                borderRadius: 999,
                padding: EdgeInsets.zero,
                child: PopupMenuButton<String>(
                  icon: Icon(Icons.more_vert_rounded, size: 17, color: AppColors.textPrimary(isDark)),
                  padding: const EdgeInsets.all(6),
                  constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                  tooltip: 'Agent Options',
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                    side: BorderSide(color: AppColors.glassRimSoft(isDark)),
                  ),
                  color: AppColors.surface(isDark),
                  onSelected: (value) {
                    HapticFeedback.selectionClick();
                    if (value == 'key') {
                      showAiProviderDialog(context, onSaved: () {
                        if (mounted) setState(() {});
                      });
                    } else if (value == 'clear') {
                      AiAgentService().clearHistory();
                      TelegramToast.show(
                        context,
                        message: 'Started new conversation',
                        isSuccess: true,
                        icon: Icons.refresh_rounded,
                      );
                    }
                  },
                  itemBuilder: (ctx) => [
                    PopupMenuItem(
                      value: 'clear',
                      child: Row(
                        children: [
                          Icon(Icons.delete_outline_rounded, size: 16, color: AppColors.textPrimary(isDark)),
                          const SizedBox(width: 8),
                          Text('New Conversation', style: AppTypography.body(isDark, size: 12.5)),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'key',
                      child: Row(
                        children: [
                          Icon(Icons.tune_rounded, size: 16, color: AppColors.primary(isDark)),
                          const SizedBox(width: 8),
                          Text('AI Provider & Key', style: AppTypography.body(isDark, size: 12.5)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _buildBottomNav(BuildContext context, bool isDark) {
    final activeColor = isDark ? Colors.white : const Color(0xFF3730A3);
    final inactiveColor = isDark
        ? Colors.white.withValues(alpha: 0.72)
        : const Color(0xFF1F2937).withValues(alpha: 0.80);

    return QuantixGlassContainer(
      borderRadius: 999,
      padding: const EdgeInsets.all(5),
      shadows: [
        BoxShadow(
          color: Colors.black.withValues(alpha: isDark ? 0.52 : 0.12),
          blurRadius: 30,
          offset: const Offset(0, 12),
        ),
        BoxShadow(
          color: AppColors.primary(isDark).withValues(alpha: isDark ? 0.14 : 0.06),
          blurRadius: 16,
          offset: const Offset(0, 2),
        ),
      ],
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: AnimatedBuilder(
              animation: _pageController,
              builder: (context, _) {
                double page = _currentIndex.toDouble();
                if (_pageController.hasClients && _pageController.position.hasContentDimensions) {
                  page = _pageController.page ?? _currentIndex.toDouble();
                }
                final alignX = -1.0 + (page.clamp(0.0, 4.0) / 4.0) * 2.0;
                final glide = (page - page.roundToDouble()).abs() * 2.0;
                return Align(
                  alignment: Alignment(alignX, 0),
                  child: FractionallySizedBox(
                    widthFactor: 0.2,
                    heightFactor: 1.0,
                    child: QuantixLiquidDropletLens(
                      borderRadius: 999,
                      isDark: isDark,
                      morphAmount: glide,
                      radiantTint: true,
                    ),
                  ),
                );
              },
            ),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              for (final tab in _tabs)
                _NavItemButton(
                  key: ValueKey('nav_item_${tab.index}'),
                  isSelected: _currentIndex == tab.index,
                  label: tab.shortLabel,
                  iconKind: tab.iconKind,
                  activeColor: activeColor,
                  inactiveColor: inactiveColor,
                  isDark: isDark,
                  onTap: () => _navigateToTab(tab.index),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _NavTabMeta {
  final int index;
  final String section;
  final String shortLabel;
  final String title;
  final QuantixIconKind iconKind;
  final String? badgeText;

  const _NavTabMeta({
    required this.index,
    required this.section,
    required this.shortLabel,
    required this.title,
    required this.iconKind,
    this.badgeText,
  });
}

class _NavItemButton extends StatefulWidget {
  final bool isSelected;
  final String label;
  final QuantixIconKind iconKind;
  final Color activeColor;
  final Color inactiveColor;
  final bool isDark;
  final VoidCallback onTap;

  const _NavItemButton({
    super.key,
    required this.isSelected,
    required this.label,
    required this.iconKind,
    required this.activeColor,
    required this.inactiveColor,
    required this.isDark,
    required this.onTap,
  });

  @override
  State<_NavItemButton> createState() => _NavItemButtonState();
}

class _NavItemButtonState extends State<_NavItemButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _bounceController;
  late final Animation<double> _scaleAnimation;
  bool _isPressed = false;

  @override
  void initState() {
    super.initState();
    _bounceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    );
    _scaleAnimation = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween(begin: 1.0, end: 0.90).chain(CurveTween(curve: Curves.easeIn)),
        weight: 35,
      ),
      TweenSequenceItem(
        tween: Tween(begin: 0.90, end: 1.08).chain(CurveTween(curve: Curves.easeOutBack)),
        weight: 40,
      ),
      TweenSequenceItem(
        tween: Tween(begin: 1.08, end: 1.0).chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 25,
      ),
    ]).animate(_bounceController);

    if (widget.isSelected) _bounceController.value = 1.0;
  }

  @override
  void didUpdateWidget(covariant _NavItemButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isSelected && widget.isSelected) {
      _bounceController.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _bounceController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isSelected = widget.isSelected;
    final isDark = widget.isDark;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return Expanded(
      child: Semantics(
        button: true,
        selected: isSelected,
        label: widget.label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _isPressed = true),
          onTapUp: (_) {
            setState(() => _isPressed = false);
            widget.onTap();
          },
          onTapCancel: () => setState(() => _isPressed = false),
          child: AnimatedScale(
            scale: _isPressed && !reduceMotion ? 0.92 : 1.0,
            duration: const Duration(milliseconds: 100),
            curve: Curves.easeOutCubic,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ScaleTransition(
                    scale: isSelected && !reduceMotion
                        ? _scaleAnimation
                        : const AlwaysStoppedAnimation(1.0),
                    child: QuantixVectorIcon(
                      kind: widget.iconKind,
                      size: 20,
                      filled: isSelected,
                      color: isSelected ? widget.activeColor : widget.inactiveColor,
                    ),
                  ),
                  const SizedBox(height: 3),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      widget.label,
                      style: AppTypography.label(
                        isDark,
                        size: 10,
                        weight: isSelected ? FontWeight.w700 : FontWeight.w500,
                        color: isSelected ? widget.activeColor : widget.inactiveColor,
                      ),
                      maxLines: 1,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
