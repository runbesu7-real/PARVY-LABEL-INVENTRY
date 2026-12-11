import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'screens/record_deduction_screen.dart';
import 'screens/deduction_history_screen.dart';
import 'screens/ai_chat_screen.dart';
import 'screens/stock_catalog_screen.dart';
import 'screens/settings_screen.dart';
import 'services/google_sheets_service.dart';
import 'services/ai_agent_service.dart';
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
    with SingleTickerProviderStateMixin {
  int _currentIndex = 0;
  String? _preselectedProduct;
  bool _sidebarCollapsed = false;
  late final PageController _pageController;

  bool _isLoading = true;
  bool _startupWarningShown = false;
  bool _bannerDismissed = false;

  late final AnimationController _splashController;
  late final Animation<double> _scaleAnimation;
  late final Animation<double> _fadeAnimation;

  static const List<_NavTabMeta> _tabs = [
    _NavTabMeta(
      index: 0,
      section: 'Overview',
      shortLabel: 'Deduct',
      title: 'Deduct Stock',
      subtitle: 'Fast batch entry',
      iconKind: QuantixIconKind.deduct,
    ),
    _NavTabMeta(
      index: 1,
      section: 'Overview',
      shortLabel: 'Log',
      title: 'History Log',
      subtitle: 'Synced ledger',
      iconKind: QuantixIconKind.ledger,
    ),
    _NavTabMeta(
      index: 2,
      section: 'Intelligence',
      shortLabel: 'AI Agent',
      title: 'Sai AI Assistant',
      subtitle: 'Neural inventory co-pilot',
      iconKind: QuantixIconKind.spark,
      badgeText: 'AI',
    ),
    _NavTabMeta(
      index: 3,
      section: 'Inventory',
      shortLabel: 'SKUs',
      title: 'SKU Catalog',
      subtitle: '101 active SKUs',
      iconKind: QuantixIconKind.catalog,
    ),
    _NavTabMeta(
      index: 4,
      section: 'System',
      shortLabel: 'Sync',
      title: 'Settings',
      subtitle: 'Sync & appearance',
      iconKind: QuantixIconKind.sync,
    ),
  ];

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: _currentIndex);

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
    _splashController.dispose();
    super.dispose();
  }

  void _navigateToTab(int index, {String? preselectedProduct}) {
    HapticFeedback.selectionClick();
    setState(() {
      _currentIndex = index;
      if (preselectedProduct != null) {
        _preselectedProduct = preselectedProduct;
      }
    });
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

    final screens = [
      RecordDeductionScreen(
        key: ValueKey(_preselectedProduct ?? 'default_record'),
        initialProduct: _preselectedProduct,
        onNavigateToTab: _navigateToTab,
      ),
      DeductionHistoryScreen(
        onAddDeductionPressed: () => _navigateToTab(0),
      ),
      AiChatScreen(
        isEmbedded: true,
        onNavigateToTab: _navigateToTab,
      ),
      StockCatalogScreen(
        onSelectProductForDeduction: (productName) {
          _navigateToTab(0, preselectedProduct: productName);
        },
      ),
      SettingsScreen(
        onSettingsUpdated: () => setState(() {}),
        onNavigateToTab: _navigateToTab,
      ),
    ];

    final hasScript = GoogleSheetsService().hasScriptUrl;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isWideLayout = screenWidth >= 960;

    return Scaffold(
      backgroundColor: AppColors.canvas(isDark),
      body: Row(
        children: [
          if (isWideLayout) _buildQuantixSidebar(context, isDark),
          Expanded(
            child: Column(
              children: [
                _buildTopBar(context, isDark, hasScript, isWideLayout: isWideLayout),
                _buildSheetWarningBanner(isDark),
                Expanded(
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
                    },
                    children: screens,
                  ),
                ),
                if (!isWideLayout && MediaQuery.of(context).viewInsets.bottom == 0)
                  _buildBottomNav(context, isDark),
              ],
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
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: AppColors.surfaceNested(isDark),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.border(isDark)),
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
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: _sidebarCollapsed ? 0 : 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceNested(isDark),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.border(isDark)),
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

  Widget _buildBrandEmblem(bool isDark, {double size = 32}) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(9),
        color: AppColors.surfaceNested(isDark),
        border: Border.all(
          color: AppColors.borderHighlight(isDark),
          width: 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.06),
            blurRadius: 6,
            offset: const Offset(0, 2),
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
            size: size * 0.56,
            color: AppColors.primary(isDark),
          ),
        ),
      ),
    );
  }

  /// Quantix Breadcrumb Top Bar (Edge-to-edge, 58px content height)
  Widget _buildTopBar(
    BuildContext context,
    bool isDark,
    bool hasScript, {
    required bool isWideLayout,
  }) {
    final topPadding = MediaQuery.of(context).padding.top;
    final pendingCount = GoogleSheetsService().pendingSyncCount;
    final currentTab = _tabs[_currentIndex];

    return Container(
      width: double.infinity,
      padding: EdgeInsets.only(top: topPadding, left: 16, right: 12),
      height: topPadding + 58,
      decoration: BoxDecoration(
        color: AppColors.surface(isDark),
        border: Border(
          bottom: BorderSide(
            color: AppColors.border(isDark),
            width: 1.0,
          ),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (!isWideLayout) ...[
            _buildBrandEmblem(isDark, size: 32),
            const SizedBox(width: 10),
          ],
          // Breadcrumb / Active Page Header
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              transitionBuilder: (child, animation) {
                return FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0, 0.12),
                      end: Offset.zero,
                    ).animate(
                      CurvedAnimation(
                        parent: animation,
                        curve: Curves.easeOutCubic,
                      ),
                    ),
                    child: child,
                  ),
                );
              },
              child: Align(
                key: ValueKey<int>(_currentIndex),
                alignment: Alignment.centerLeft,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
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
                            '${currentTab.section}  /  ',
                            style: AppTypography.label(
                              isDark,
                              size: 12.5,
                              weight: FontWeight.w500,
                              color: AppColors.textTertiary(isDark),
                            ),
                          ),
                        ],
                        Flexible(
                          child: Text(
                            currentTab.title,
                            style: AppTypography.heading(
                              isDark,
                              size: 14.5,
                              weight: FontWeight.w700,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    Text(
                      currentTab.subtitle,
                      style: AppTypography.label(
                        isDark,
                        size: 10.5,
                        weight: FontWeight.w500,
                        color: AppColors.textTertiary(isDark),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Live Sheets Status Pill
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
              final Color bgColor;
              final Color borderColor;
              final String tooltipMsg;

              if (isUnsynced) {
                statusText = '$pendingCount';
                dotColor = AppColors.warningTone(isDark);
                bgColor = AppColors.warningSoft(isDark);
                borderColor =
                    AppColors.warningTone(isDark).withValues(alpha: 0.35);
                tooltipMsg = '$pendingCount offline deductions waiting to sync';
              } else if (isConnected) {
                statusText = 'Live';
                dotColor = AppColors.successTone(isDark);
                bgColor = AppColors.successSoft(isDark);
                borderColor =
                    AppColors.successTone(isDark).withValues(alpha: 0.35);
                tooltipMsg = 'Connected to Google Sheets';
              } else if (isChecking) {
                statusText = 'Checking';
                dotColor = AppColors.infoTone(isDark);
                bgColor = AppColors.infoSoft(isDark);
                borderColor =
                    AppColors.infoTone(isDark).withValues(alpha: 0.35);
                tooltipMsg = 'Checking Google Sheet connection...';
              } else {
                statusText = 'Offline';
                dotColor = AppColors.errorTone(isDark);
                bgColor = AppColors.errorSoft(isDark);
                borderColor =
                    AppColors.errorTone(isDark).withValues(alpha: 0.35);
                tooltipMsg = connState.message;
              }

              return Tooltip(
                message: tooltipMsg,
                child: InkWell(
                  onTap: () => _navigateToTab(4),
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 34),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: bgColor,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: borderColor),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        QuantixLiveDot(
                          color: dotColor,
                          size: 6,
                          pulse: isConnected || isUnsynced || isChecking,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          statusText,
                          style: AppTypography.label(
                            isDark,
                            size: 11,
                            weight: FontWeight.w700,
                            color: dotColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),

          // AI Agent Quick Options Menu in Top Bar
          if (_currentIndex == 2) ...[
            const SizedBox(width: 2),
            PopupMenuButton<String>(
              icon: Icon(
                Icons.more_vert_rounded,
                size: 20,
                color: AppColors.textSecondary(isDark),
              ),
              tooltip: 'Agent Options',
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: AppColors.border(isDark)),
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
                        Icons.key_rounded,
                        size: 16,
                        color: AppColors.primary(isDark),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'AI Key',
                        style: AppTypography.body(isDark, size: 12.5),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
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

        return Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: bg,
            border: Border(
              bottom: BorderSide(
                color: accent.withValues(alpha: 0.32),
                width: 1.0,
              ),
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
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(8),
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
                borderRadius: BorderRadius.circular(8),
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
        );
      },
    );
  }

  void _showApiKeyDialog(BuildContext context, bool isDark) {
    final aiService = AiAgentService();
    final keyController = TextEditingController(text: aiService.apiKey);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface(isDark),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: AppColors.border(isDark)),
        ),
        title: Row(
          children: [
            Icon(Icons.key_rounded, size: 20, color: AppColors.primary(isDark)),
            const SizedBox(width: 8),
            Text(
              'AI Key',
              style: AppTypography.heading(isDark, size: 16),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Enter your AI Studio key for vision slip scanning and intelligent tool execution:',
              style: AppTypography.body(
                isDark,
                size: 12.5,
                color: AppColors.textSecondary(isDark),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: keyController,
              obscureText: true,
              style: AppTypography.mono(isDark, size: 12),
              decoration: InputDecoration(
                hintText: 'AQ.Ab8RN6...',
                hintStyle: AppTypography.label(isDark, size: 12),
                filled: true,
                fillColor: AppColors.surfaceNested(isDark),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: AppColors.border(isDark)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: AppColors.border(isDark)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(
                    color: AppColors.primary(isDark),
                    width: 1.5,
                  ),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              'Cancel',
              style: AppTypography.label(isDark, size: 13),
            ),
          ),
          ElevatedButton(
            onPressed: () async {
              await aiService.saveApiKey(keyController.text.trim());
              if (ctx.mounted) Navigator.pop(ctx);
              if (mounted) {
                setState(() {});
                TelegramToast.show(
                  this.context,
                  message: 'AI key updated',
                  isSuccess: true,
                );
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary(isDark),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: Text(
              'Save Key',
              style: GoogleFonts.inter(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  /// Quantix Bottom Navigation Bar for Compact/Mobile Viewports
  Widget _buildBottomNav(BuildContext context, bool isDark) {
    final bottomPadding = MediaQuery.of(context).padding.bottom;
    final activeColor = AppColors.primary(isDark);
    final inactiveColor = AppColors.textSecondary(isDark);

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: AppColors.surface(isDark),
        border: Border(
          top: BorderSide(
            color: AppColors.border(isDark),
            width: 1.0,
          ),
        ),
        boxShadow: isDark
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.45),
                  blurRadius: 16,
                  offset: const Offset(0, -4),
                ),
              ]
            : [
                BoxShadow(
                  color: const Color(0xFF0F121E).withValues(alpha: 0.05),
                  blurRadius: 14,
                  offset: const Offset(0, -3),
                ),
              ],
      ),
      padding: EdgeInsets.only(
        top: 5,
        bottom: bottomPadding > 4 ? bottomPadding : 6,
        left: 6,
        right: 6,
      ),
      child: Row(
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
          _AiNavButton(
            isDark: isDark,
            isSelected: _currentIndex == 2,
            onTap: () {
              HapticFeedback.mediumImpact();
              _navigateToTab(2);
            },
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
    );
  }
}

class _NavTabMeta {
  final int index;
  final String section;
  final String shortLabel;
  final String title;
  final String subtitle;
  final QuantixIconKind iconKind;
  final String? badgeText;

  const _NavTabMeta({
    required this.index,
    required this.section,
    required this.shortLabel,
    required this.title,
    required this.subtitle,
    required this.iconKind,
    this.badgeText,
  });
}

/// Center Hero AI Orb with subtle diffuse glow and reduced-motion awareness
class _AiNavButton extends StatefulWidget {
  final bool isDark;
  final bool isSelected;
  final VoidCallback onTap;

  const _AiNavButton({
    required this.isDark,
    required this.isSelected,
    required this.onTap,
  });

  @override
  State<_AiNavButton> createState() => _AiNavButtonState();
}

class _AiNavButtonState extends State<_AiNavButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController;
  late final Animation<double> _glowAnimation;
  late final Animation<double> _sparkleScale;
  bool _isPressed = false;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat(reverse: true);

    _glowAnimation = Tween<double>(begin: 0.22, end: 0.50).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    _sparkleScale = Tween<double>(begin: 0.94, end: 1.06).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final activeColor = AppColors.primary(widget.isDark);

    return Expanded(
      child: Semantics(
        button: true,
        selected: widget.isSelected,
        label: 'Sai AI Assistant',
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
            duration: const Duration(milliseconds: 110),
            curve: Curves.easeOutCubic,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AnimatedBuilder(
                  animation: _pulseController,
                  builder: (context, child) {
                    final glowAlpha = widget.isSelected
                        ? 0.55
                        : (reduceMotion ? 0.30 : _glowAnimation.value);
                    final scale = reduceMotion ? 1.0 : _sparkleScale.value;

                    return Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: AppColors.primaryGradient(widget.isDark),
                        border: Border.all(
                          color: Colors.white.withValues(
                            alpha: widget.isSelected ? 0.55 : 0.18,
                          ),
                          width: widget.isSelected ? 1.4 : 1.0,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: activeColor.withValues(alpha: glowAlpha),
                            blurRadius: widget.isSelected ? 16 : 10,
                            spreadRadius: widget.isSelected ? 1.5 : 0.5,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Center(
                        child: Transform.scale(
                          scale: scale,
                          child: const QuantixVectorIcon(
                            kind: QuantixIconKind.spark,
                            color: Colors.white,
                            size: 18,
                            filled: true,
                          ),
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 3),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'AI Agent',
                    style: AppTypography.label(
                      widget.isDark,
                      size: 10,
                      weight:
                          widget.isSelected ? FontWeight.w700 : FontWeight.w600,
                      color: activeColor,
                    ),
                    maxLines: 1,
                  ),
                ),
                const SizedBox(height: 2),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  width: widget.isSelected ? 14 : 0,
                  height: 2.5,
                  decoration: BoxDecoration(
                    color: widget.isSelected ? activeColor : Colors.transparent,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Tactile Quantix Navigation Button with Frosted Active Capsule & Glowing Indicator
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
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                  decoration: BoxDecoration(
                    gradient:
                        isSelected ? AppColors.activeNavGradient(isDark) : null,
                    borderRadius: BorderRadius.circular(14),
                    border: isSelected
                        ? Border.all(
                            color: AppColors.borderHighlight(isDark),
                            width: 1.0,
                          )
                        : null,
                  ),
                  child: ScaleTransition(
                    scale: isSelected && !reduceMotion
                        ? _scaleAnimation
                        : const AlwaysStoppedAnimation(1.0),
                    child: QuantixVectorIcon(
                      kind: widget.iconKind,
                      size: 20,
                      filled: isSelected,
                      color: isSelected
                          ? AppColors.textPrimary(isDark)
                          : inactiveColor,
                    ),
                  ),
                ),
                const SizedBox(height: 3),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    widget.label,
                    style: AppTypography.label(
                      isDark,
                      size: 10.5,
                      weight: isSelected ? FontWeight.w700 : FontWeight.w500,
                      color: isSelected
                          ? AppColors.textPrimary(isDark)
                          : inactiveColor,
                    ),
                    maxLines: 1,
                  ),
                ),
                const SizedBox(height: 2),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  width: isSelected ? 14 : 0,
                  height: 2.5,
                  decoration: BoxDecoration(
                    color: isSelected ? activeColor : Colors.transparent,
                    borderRadius: BorderRadius.circular(2),
                    boxShadow: isSelected && isDark
                        ? [
                            BoxShadow(
                              color: activeColor.withValues(alpha: 0.65),
                              blurRadius: 6,
                            ),
                          ]
                        : null,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
