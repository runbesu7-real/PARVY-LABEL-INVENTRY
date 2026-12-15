import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'screens/record_deduction_screen.dart';
import 'screens/deduction_history_screen.dart';
import 'screens/ai_chat_screen.dart';
import 'screens/stock_catalog_screen.dart';
import 'screens/settings_screen.dart';
import 'services/google_sheets_service.dart';
import 'services/ai_agent_service.dart';
import 'widgets/ai_provider_options.dart';
import 'widgets/telegram_widgets.dart';
import 'widgets/quantix_ui.dart';
import 'theme/app_theme.dart';

ThemeMode _parseThemeMode(String mode) {
  switch (mode) {
    case 'light':
      return ThemeMode.light;
    case 'dark':
      return ThemeMode.dark;
    default:
      return ThemeMode.system;
  }
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  LiquidGlassController.instance.init();
  AiAgentService().init();

  // Fail-safe error presentation to prevent black screen in release builds
  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    debugPrint('Flutter Error: ${details.exception}');
  };

  ErrorWidget.builder = (FlutterErrorDetails details) {
    return Material(
      color: AppColors.canvasLight,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.info_outline, color: AppColors.primaryLight, size: 48),
              const SizedBox(height: 16),
              const Text(
                'Parvy Pharma',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                details.exceptionAsString(),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12, color: Colors.black54),
              ),
            ],
          ),
        ),
      ),
    );
  };

  // Initialize theme mode from cache synchronously (defaults to system auto dark/light)
  themeModeNotifier.value = _parseThemeMode(GoogleSheetsService().themeMode);

  // Launch UI immediately without waiting on network or disk
  runApp(const RdaApp());

  // Initialize service asynchronously in background and sync persisted theme mode
  GoogleSheetsService().init().then((_) {
    final syncedMode = _parseThemeMode(GoogleSheetsService().themeMode);
    if (themeModeNotifier.value != syncedMode) {
      themeModeNotifier.value = syncedMode;
    }
  }).catchError((e) {
    debugPrint('GoogleSheetsService init background error: $e');
  });
}

final ValueNotifier<ThemeMode> themeModeNotifier =
    ValueNotifier<ThemeMode>(ThemeMode.system);

void updateAppThemeMode(ThemeMode mode) {
  themeModeNotifier.value = mode;
  final str = mode == ThemeMode.dark
      ? 'dark'
      : (mode == ThemeMode.light ? 'light' : 'system');
  GoogleSheetsService().saveThemeMode(str);
}

class RdaApp extends StatelessWidget {
  const RdaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeModeNotifier,
      builder: (context, currentThemeMode, _) {
        return MaterialApp(
          title: 'Parvy Pharma - Deduction Logger',
          debugShowCheckedModeBanner: false,
          themeMode: currentThemeMode,
          theme: AppTheme.lightTheme(),
          darkTheme: AppTheme.darkTheme(),
          themeAnimationDuration: const Duration(milliseconds: 350),
          themeAnimationCurve: Curves.easeOutCubic,
          home: const MainNavigationShell(),
        );
      },
    );
  }
}

class MainNavigationShell extends StatefulWidget {
  const MainNavigationShell({super.key});

  @override
  State<MainNavigationShell> createState() => _MainNavigationShellState();
}

class _MainNavigationShellState extends State<MainNavigationShell>
    with TickerProviderStateMixin {
  int _currentIndex = 0;
  String? _preselectedProduct;
  bool _sidebarCollapsed = false;
  late final PageController _pageController;

  bool _isLoading = true;
  bool _startupWarningShown = false;
  bool _bannerDismissed = false;

  final List<double> _tabScrollOffsets = List<double>.filled(5, 0.0);
  final ValueNotifier<double> _headerFrostNotifier = ValueNotifier<double>(0.0);
  late final AnimationController _headerFrostController;
  Animation<double>? _headerFrostAnim;

  late final AnimationController _splashController;
  late final Animation<double> _scaleAnimation;
  late final Animation<double> _fadeAnimation;

  static const List<_NavTabMeta> _tabs = [
    _NavTabMeta(
      index: 0,
      section: 'Overview',
      shortLabel: 'Deduct',
      title: 'Deduct Stock',
      iconKind: QuantixIconKind.deduct,
    ),
    _NavTabMeta(
      index: 1,
      section: 'Overview',
      shortLabel: 'Log',
      title: 'History Log',
      iconKind: QuantixIconKind.ledger,
    ),
    _NavTabMeta(
      index: 2,
      section: 'Intelligence',
      shortLabel: 'AI Agent',
      title: 'Sai AI Assistant',
      iconKind: QuantixIconKind.spark,
      badgeText: 'AI',
    ),
    _NavTabMeta(
      index: 3,
      section: 'Inventory',
      shortLabel: 'SKUs',
      title: 'SKU Catalog',
      iconKind: QuantixIconKind.catalog,
    ),
    _NavTabMeta(
      index: 4,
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
        if (anim != null) {
          _headerFrostNotifier.value = anim.value;
        }
      });

    _splashController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    );

    _scaleAnimation = Tween<double>(begin: 0.90, end: 1.0).animate(
      CurvedAnimation(parent: _splashController, curve: Curves.easeOutCubic),
    );

    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _splashController, curve: Curves.easeOut),
    );

    _splashController.forward();

    GoogleSheetsService().connectionNotifier.addListener(_onConnectionChanged);

    Future.delayed(const Duration(milliseconds: 700), () {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
        _maybeShowStartupSheetWarning();
      }
    });
  }

  void _onConnectionChanged() {
    if (!mounted) return;
    final state = GoogleSheetsService().connectionNotifier.value;
    if (!state.isWarning && _bannerDismissed) {
      setState(() => _bannerDismissed = false);
    }
    _maybeShowStartupSheetWarning();
  }

  void _maybeShowStartupSheetWarning() {
    if (_isLoading || _startupWarningShown || !mounted) return;
    final state = GoogleSheetsService().connectionNotifier.value;
    if (state.isWarning) {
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
    _splashController.dispose();
    super.dispose();
  }

  void _handleTabScrollMetrics(int tabIndex, ScrollMetrics metrics) {
    if (metrics.axis != Axis.vertical) return;
    final clampedPx = metrics.pixels.clamp(0.0, 64.0);
    if ((_tabScrollOffsets[tabIndex] - clampedPx).abs() < 0.25) return;
    _tabScrollOffsets[tabIndex] = clampedPx;
    if (tabIndex != _currentIndex) return;

    if (_headerFrostController.isAnimating) {
      _headerFrostController.stop();
    }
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
      CurvedAnimation(
        parent: _headerFrostController,
        curve: Curves.easeOutCubic,
      ),
    );
    _headerFrostController.forward(from: 0.0);
  }

  Widget _wrapTabScrollTracker(int tabIndex, Widget child) {
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        _handleTabScrollMetrics(tabIndex, notification.metrics);
        return false;
      },
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: (notification) {
          _handleTabScrollMetrics(tabIndex, notification.metrics);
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
    final current = themeModeNotifier.value;
    final next = current == ThemeMode.system
        ? ThemeMode.dark
        : (current == ThemeMode.dark ? ThemeMode.light : ThemeMode.system);
    updateAppThemeMode(next);
    final label = next == ThemeMode.system
        ? 'Theme: Auto (System)'
        : (next == ThemeMode.dark ? 'Theme: Dark Mode' : 'Theme: Light Mode');
    TelegramToast.show(
      context,
      message: label,
      isSuccess: true,
      icon: next == ThemeMode.system
          ? Icons.brightness_auto_rounded
          : (next == ThemeMode.dark
              ? Icons.dark_mode_rounded
              : Icons.light_mode_rounded),
      duration: const Duration(seconds: 2),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    // Update system UI overlay style dynamically for Light / Dark modes
    SystemChrome.setSystemUIOverlayStyle(
      SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
        statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
        systemNavigationBarColor: AppColors.surface(isDark),
        systemNavigationBarIconBrightness:
            isDark ? Brightness.light : Brightness.dark,
      ),
    );

    if (_isLoading) {
      return Scaffold(
        backgroundColor: AppColors.canvas(isDark),
        body: QuantixAmbientBackground(
          isDark: isDark,
          child: Center(
            child: FadeTransition(
              opacity: reduceMotion
                  ? const AlwaysStoppedAnimation(1.0)
                  : _fadeAnimation,
              child: ScaleTransition(
                scale: reduceMotion
                    ? const AlwaysStoppedAnimation(1.0)
                    : _scaleAnimation,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 96,
                      height: 96,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(24),
                        color: AppColors.surface(isDark),
                        border: Border.all(
                          color: AppColors.borderHighlight(isDark),
                          width: 1.2,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.primary(isDark)
                                .withValues(alpha: isDark ? 0.24 : 0.14),
                            blurRadius: 32,
                            offset: const Offset(0, 10),
                          ),
                        ],
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Image.asset(
                        'assets/images/parvy_logo.png',
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stackTrace) => Center(
                          child: QuantixVectorIcon(
                            kind: QuantixIconKind.catalog,
                            color: AppColors.primary(isDark),
                            size: 42,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    QuantixGradientText(
                      'PARVY PHARMA',
                      isDark: isDark,
                      style: AppTypography.display(
                        isDark,
                        size: 22,
                        weight: FontWeight.w800,
                        letterSpacing: 0.4,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Quality Through Excellence',
                      style: AppTypography.label(
                        isDark,
                        size: 12,
                        color: AppColors.textSecondary(isDark),
                      ),
                    ),
                    const SizedBox(height: 22),
                    SizedBox(
                      width: 132,
                      height: 3,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(
                          backgroundColor: AppColors.border(isDark),
                          valueColor: AlwaysStoppedAnimation<Color>(
                            AppColors.primary(isDark),
                          ),
                        ),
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

    final media = MediaQuery.of(context);
    final screenWidth = media.size.width;
    final isWideLayout = screenWidth >= 960;
    final showFloatingNav = !isWideLayout && media.viewInsets.bottom == 0;
    final bottomInsetPad = media.padding.bottom > 4 ? media.padding.bottom : 8.0;
    final topOverlayHeight = media.padding.top + 52.0;
    final navOverlayHeight = showFloatingNav ? (76.0 + bottomInsetPad) : 0.0;

    final screens = [
      _wrapTabScrollTracker(
        0,
        RecordDeductionScreen(
          key: ValueKey(_preselectedProduct ?? 'default_record'),
          initialProduct: _preselectedProduct,
          topOverlayInset: topOverlayHeight,
          bottomOverlayInset: navOverlayHeight,
          onNavigateToTab: _navigateToTab,
        ),
      ),
      _wrapTabScrollTracker(
        1,
        DeductionHistoryScreen(
          topOverlayInset: topOverlayHeight,
          bottomOverlayInset: navOverlayHeight,
          onAddDeductionPressed: () => _navigateToTab(0),
        ),
      ),
      _wrapTabScrollTracker(
        2,
        AiChatScreen(
          isEmbedded: true,
          isActive: _currentIndex == 2,
          topOverlayInset: topOverlayHeight,
          bottomOverlayInset: navOverlayHeight,
          onNavigateToTab: _navigateToTab,
        ),
      ),
      _wrapTabScrollTracker(
        3,
        StockCatalogScreen(
          topOverlayInset: topOverlayHeight,
          bottomOverlayInset: navOverlayHeight,
          onSelectProductForDeduction: (productName) {
            _navigateToTab(0, preselectedProduct: productName);
          },
        ),
      ),
      _wrapTabScrollTracker(
        4,
        SettingsScreen(
          topOverlayInset: topOverlayHeight,
          bottomOverlayInset: navOverlayHeight,
          onSettingsUpdated: () => setState(() {}),
          onNavigateToTab: _navigateToTab,
        ),
      ),
    ];

    return Scaffold(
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
                          if (index != 0) {
                            _preselectedProduct = null;
                          }
                        });
                        _syncHeaderFrostForTab(
                          index,
                          reduceMotion: reduceMotion,
                        );
                      },
                      children: screens,
                    ),
                  ),

                  // Subtle lip scrim at extreme bottom edge so scrolling colors refract vibrantly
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

                  // Scroll-reactive Curved Frosted Glass Header Canopy + Controls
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

                  Positioned(
                    top: topOverlayHeight,
                    left: 0,
                    right: 0,
                    child: _buildSheetWarningBanner(isDark),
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
    );
  }

  /// Quantix-inspired Collapsible Left Sidebar for Tablet/Desktop (>=960px)
  Widget _buildQuantixSidebar(BuildContext context, bool isDark) {
    final width = _sidebarCollapsed ? 76.0 : 244.0;
    final pendingCount = GoogleSheetsService().pendingSyncCount;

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
        border: Border(
          right: BorderSide(color: AppColors.border(isDark), width: 1.0),
        ),
      ),
      child: SafeArea(
        right: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Brand + Collapse Chevron
            Padding(
              padding: EdgeInsets.fromLTRB(
                _sidebarCollapsed ? 14 : 16,
                16,
                _sidebarCollapsed ? 14 : 14,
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
                          _buildBrandEmblem(isDark, size: 32),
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
                                  style: AppTypography.heading(
                                    isDark,
                                    size: 15,
                                    weight: FontWeight.w700,
                                  ),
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
                      style: AppTypography.display(
                        isDark,
                        size: 19,
                        weight: FontWeight.w700,
                        height: 1.22,
                      ),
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
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                children: _buildSidebarItems(isDark, pendingCount),
              ),
            ),
            // Bottom Theme Mode Quick Card
            Padding(
              padding: const EdgeInsets.all(12),
              child: ValueListenableBuilder<ThemeMode>(
                valueListenable: themeModeNotifier,
                builder: (context, mode, _) {
                  final modeLabel = mode == ThemeMode.system
                      ? 'Auto Theme'
                      : (mode == ThemeMode.dark ? 'Dark Theme' : 'Light Theme');
                  final modeIcon = mode == ThemeMode.system
                      ? Icons.brightness_auto_rounded
                      : (mode == ThemeMode.dark
                          ? Icons.dark_mode_rounded
                          : Icons.light_mode_rounded);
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
      final badge = tab.index == 4 && pendingCount > 0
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
              padding: EdgeInsets.symmetric(
                horizontal: _sidebarCollapsed ? 0 : 12,
              ),
              decoration: BoxDecoration(
                gradient: isSelected ? AppColors.activeNavGradient(isDark) : null,
                borderRadius: BorderRadius.circular(12),
                border: isSelected
                    ? Border.all(
                        color: AppColors.borderHighlight(isDark),
                        width: 1.0,
                      )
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
                mainAxisAlignment: _sidebarCollapsed
                    ? MainAxisAlignment.center
                    : MainAxisAlignment.start,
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
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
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
                          color: isDark
                              ? Colors.white
                              : AppColors.primary(isDark),
                          borderRadius: BorderRadius.circular(2),
                          boxShadow: [
                            BoxShadow(
                              color: (isDark
                                      ? Colors.white
                                      : AppColors.primary(isDark))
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

  Widget _buildBrandEmblem(bool isDark, {double size = 34}) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: AppColors.glassControlFill(isDark),
        border: Border.all(
          color: AppColors.glassRim(isDark),
          width: 1.1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.08),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: ClipOval(
        child: Image.asset(
          'assets/images/parvy_logo.png',
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) => Center(
            child: QuantixVectorIcon(
              kind: QuantixIconKind.catalog,
              size: size * 0.54,
              color: AppColors.primary(isDark),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAiSparkOrb(bool isDark, {double size = 26}) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF9C84FF),
            Color(0xFF6B4BFF),
            Color(0xFF4F38E2),
          ],
        ),
        border: Border.all(
          color: Colors.white.withValues(alpha: isDark ? 0.36 : 0.72),
          width: 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary(isDark).withValues(alpha: 0.35),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Center(
        child: QuantixVectorIcon(
          kind: QuantixIconKind.spark,
          size: size * 0.56,
          color: Colors.white,
          filled: false,
        ),
      ),
    );
  }

  /// Full-width curved-bottom frosted Liquid Glass header canopy that blooms
  /// smoothly as page content scrolls beneath it (inspired by iOS/Spotify frost scroll).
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
              // Subtle curved bottom specular rim highlighted as header locks over scrolled items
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
                        color: Colors.white.withValues(
                          alpha: (isDark ? 0.22 : 0.92) * p,
                        ),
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
              // Subtle status bar scrim when unscrolled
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
                            AppColors.canvas(isDark).withValues(
                              alpha: 0.34 * (1.0 - p),
                            ),
                            AppColors.canvas(isDark).withValues(alpha: 0.0),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

              // Frosted Liquid Glass Canopy blooming with scroll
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
                              color: Colors.black.withValues(
                                alpha: (isDark ? 0.34 : 0.08) * p,
                              ),
                              blurRadius: 24 * p,
                              offset: Offset(0, 8 * p),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: bottomRadius,
                          child: blurSigma > 0.3
                              ? BackdropFilter(
                                  filter: ui.ImageFilter.blur(
                                    sigmaX: blurSigma,
                                    sigmaY: blurSigma,
                                  ),
                                  child: canopySurface,
                                )
                              : canopySurface,
                        ),
                      ),
                    ),
                  ),
                ),

              // Foreground header controls aligned over the canopy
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

  /// Split Floating Liquid Glass Header Pills that dissolve smoothly into the canopy
  Widget _buildTopBar(
    BuildContext context,
    bool isDark, {
    required bool isWideLayout,
    double scrollFrostProgress = 0.0,
  }) {
    final pendingCount = GoogleSheetsService().pendingSyncCount;
    final currentTab = _tabs[_currentIndex];
    final isChatTab = _currentIndex == 2;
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
                      child: QuantixGlassContainer(
                        borderRadius: 999,
                        padding: EdgeInsets.zero,
                        child: const SizedBox.expand(),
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
                          ? _buildAiSparkOrb(isDark, size: 26)
                          : _buildBrandEmblem(isDark, size: 26),
                      const SizedBox(width: 8),
                    ],
                    Flexible(
                      child: AnimatedSwitcher(
                        duration: reduceMotion
                            ? Duration.zero
                            : const Duration(milliseconds: 220),
                        transitionBuilder: (child, animation) => FadeTransition(
                          opacity: animation,
                          child: reduceMotion
                              ? child
                              : SlideTransition(
                                  position: Tween<Offset>(
                                    begin: const Offset(0.0, 0.14),
                                    end: Offset.zero,
                                  ).animate(
                                    CurvedAnimation(
                                      parent: animation,
                                      curve: Curves.easeOutCubic,
                                    ),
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
                                style: AppTypography.heading(
                                  isDark,
                                  size: 13.5,
                                  weight: FontWeight.w700,
                                ),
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
            ValueListenableBuilder<SheetConnectionState>(
              valueListenable: GoogleSheetsService().connectionNotifier,
              builder: (context, connState, _) {
                final isUnsynced = pendingCount > 0;
                final isConnected =
                    connState.status == SheetConnectionStatus.connected;
                final isChecking =
                    connState.status == SheetConnectionStatus.checking;

                final String statusText;
                final Color dotColor;
                final Color textTone;
                final String tooltipMsg;

                if (isUnsynced) {
                  statusText = '$pendingCount';
                  dotColor = AppColors.warningTone(isDark);
                  textTone = isDark ? dotColor : const Color(0xFFB45309);
                  tooltipMsg =
                      '$pendingCount offline deductions waiting to sync';
                } else if (isConnected) {
                  statusText = 'Live';
                  dotColor = AppColors.successTone(isDark);
                  textTone = isDark ? dotColor : const Color(0xFF047857);
                  tooltipMsg = 'Connected to Google Sheets';
                } else if (isChecking) {
                  statusText = 'Syncing';
                  dotColor = AppColors.infoTone(isDark);
                  textTone = isDark ? dotColor : const Color(0xFF1D4ED8);
                  tooltipMsg = 'Checking Google Sheet connection...';
                } else {
                  statusText = 'Offline';
                  dotColor = AppColors.errorTone(isDark);
                  textTone = isDark ? dotColor : const Color(0xFFB91C1C);
                  tooltipMsg = connState.message;
                }

                return QuantixGlassContainer(
                  borderRadius: 999,
                  rimColor: dotColor.withValues(alpha: isDark ? 0.36 : 0.42),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  child: Tooltip(
                    message: tooltipMsg,
                    child: InkWell(
                      onTap: () => _navigateToTab(4),
                      borderRadius: BorderRadius.circular(999),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 2,
                          vertical: 4,
                        ),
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
            if (isChatTab) ...[
              const SizedBox(width: 6),
              QuantixGlassContainer(
                borderRadius: 999,
                padding: EdgeInsets.zero,
                child: PopupMenuButton<String>(
                  icon: Icon(
                    Icons.more_vert_rounded,
                    size: 17,
                    color: AppColors.textPrimary(isDark),
                  ),
                  padding: const EdgeInsets.all(6),
                  constraints: const BoxConstraints(
                    minWidth: 34,
                    minHeight: 34,
                  ),
                  tooltip: 'Agent Options',
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                    side: BorderSide(color: AppColors.glassRimSoft(isDark)),
                  ),
                  color: AppColors.surface(isDark),
                  onSelected: (value) {
                    HapticFeedback.selectionClick();
                    if (value == 'key') {
                      _showApiKeyDialog(context, isDark);
                    } else if (value == 'clear') {
                      AiAgentService().clearHistory();
                      setState(() {});
                      TelegramToast.show(
                        context,
                        message: 'Chat history cleared',
                        isSuccess: true,
                      );
                    }
                  },
                  itemBuilder: (ctx) => [
                    PopupMenuItem(
                      value: 'clear',
                      child: Row(
                        children: [
                          Icon(
                            Icons.delete_outline_rounded,
                            size: 16,
                            color: AppColors.textPrimary(isDark),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'Clear Thread',
                            style: AppTypography.body(isDark, size: 12.5),
                          ),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'key',
                      child: Row(
                        children: [
                          Icon(
                            Icons.tune_rounded,
                            size: 16,
                            color: AppColors.primary(isDark),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'AI Provider & Key',
                            style: AppTypography.body(isDark, size: 12.5),
                          ),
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

  Widget _buildSheetWarningBanner(bool isDark) {
    return ValueListenableBuilder<SheetConnectionState>(
      valueListenable: GoogleSheetsService().connectionNotifier,
      builder: (context, connState, _) {
        if (!connState.isWarning || _bannerDismissed) {
          return const SizedBox.shrink();
        }
        final isNotConfigured =
            connState.status == SheetConnectionStatus.notConfigured;
        final accent = isNotConfigured
            ? AppColors.warningTone(isDark)
            : AppColors.errorTone(isDark);
        final bg = isNotConfigured
            ? AppColors.warningSoft(isDark)
            : AppColors.errorSoft(isDark);

        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 2, 12, 4),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: bg.withValues(alpha: isDark ? 0.85 : 0.92),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: accent.withValues(alpha: 0.35),
                width: 1.0,
              ),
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
                    _navigateToTab(4);
                  },
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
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
                const SizedBox(width: 4),
                InkWell(
                  onTap: () => setState(() => _bannerDismissed = true),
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
            ),
          ),
        );
      },
    );
  }

  void _showApiKeyDialog(BuildContext context, bool isDark) {
    showDialog(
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
                    if (mounted) setState(() {});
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

  /// Floating Liquid Glass Bottom Pill with Sliding Droplet Selector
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
                if (_pageController.hasClients &&
                    _pageController.position.hasContentDimensions) {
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
              _NavItemButton(
                key: const ValueKey('nav_item_0'),
                index: 0,
                isSelected: _currentIndex == 0,
                label: 'Deduct',
                iconKind: QuantixIconKind.deduct,
                activeColor: activeColor,
                inactiveColor: inactiveColor,
                isDark: isDark,
                onTap: () => _navigateToTab(0),
              ),
              _NavItemButton(
                key: const ValueKey('nav_item_1'),
                index: 1,
                isSelected: _currentIndex == 1,
                label: 'Log',
                iconKind: QuantixIconKind.ledger,
                activeColor: activeColor,
                inactiveColor: inactiveColor,
                isDark: isDark,
                onTap: () => _navigateToTab(1),
              ),
              _NavItemButton(
                key: const ValueKey('nav_item_2'),
                index: 2,
                isSelected: _currentIndex == 2,
                label: 'AI Agent',
                iconKind: QuantixIconKind.spark,
                activeColor: activeColor,
                inactiveColor: inactiveColor,
                isDark: isDark,
                onTap: () => _navigateToTab(2),
              ),
              _NavItemButton(
                key: const ValueKey('nav_item_3'),
                index: 3,
                isSelected: _currentIndex == 3,
                label: 'SKUs',
                iconKind: QuantixIconKind.catalog,
                activeColor: activeColor,
                inactiveColor: inactiveColor,
                isDark: isDark,
                onTap: () => _navigateToTab(3),
              ),
              _NavItemButton(
                key: const ValueKey('nav_item_4'),
                index: 4,
                isSelected: _currentIndex == 4,
                label: 'Sync',
                iconKind: QuantixIconKind.sync,
                activeColor: activeColor,
                inactiveColor: inactiveColor,
                isDark: isDark,
                onTap: () => _navigateToTab(4),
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

/// Tactile Frosted Glass Navigation Button with Unified Thin-Stroke Icon
class _NavItemButton extends StatefulWidget {
  final int index;
  final bool isSelected;
  final String label;
  final QuantixIconKind iconKind;
  final Color activeColor;
  final Color inactiveColor;
  final bool isDark;
  final VoidCallback onTap;

  const _NavItemButton({
    super.key,
    required this.index,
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
        tween: Tween(begin: 1.0, end: 0.90)
            .chain(CurveTween(curve: Curves.easeIn)),
        weight: 35,
      ),
      TweenSequenceItem(
        tween: Tween(begin: 0.90, end: 1.08)
            .chain(CurveTween(curve: Curves.easeOutBack)),
        weight: 40,
      ),
      TweenSequenceItem(
        tween: Tween(begin: 1.08, end: 1.0)
            .chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 25,
      ),
    ]).animate(_bounceController);

    if (widget.isSelected) {
      _bounceController.value = 1.0;
    }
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
    final activeColor = widget.activeColor;
    final inactiveColor = widget.inactiveColor;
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
                      color: isSelected
                          ? activeColor
                          : inactiveColor,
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
                        color: isSelected
                            ? activeColor
                            : inactiveColor,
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
