import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../main.dart';
import '../services/google_sheets_service.dart';
import '../services/ai_agent_service.dart';
import 'ai_chat_screen.dart';
import '../widgets/ai_provider_options.dart';
import '../widgets/telegram_widgets.dart';
import '../widgets/quantix_ui.dart';
import '../theme/app_theme.dart';

class SettingsScreen extends StatefulWidget {
  final VoidCallback? onSettingsUpdated;
  final double topOverlayInset;
  final double bottomOverlayInset;
  final void Function(int tabIndex, {String? preselectedProduct})?
      onNavigateToTab;

  const SettingsScreen({
    super.key,
    this.onSettingsUpdated,
    this.topOverlayInset = 0.0,
    this.bottomOverlayInset = 0.0,
    this.onNavigateToTab,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final TextEditingController _urlController = TextEditingController();
  final GoogleSheetsService _service = GoogleSheetsService();
  final AiAgentService _aiService = AiAgentService();

  bool _isSaving = false;
  bool _isSyncing = false;
  String? _testMessage;
  bool _testSuccess = false;

  // All arranged folder tabs start minimized cleanly like an arrangement manager
  final Set<String> _expandedFolders = <String>{};

  static const List<String> _folderKeys = [
    'appearance',
    'liquid_glass',
    'tracker',
    'webhook',
    'offline',
    'ai',
    'guide',
  ];

  @override
  void initState() {
    super.initState();
    _urlController.text = _service.appsScriptUrl;
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  void _toggleFolder(String key) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_expandedFolders.contains(key)) {
        _expandedFolders.remove(key);
      } else {
        _expandedFolders.add(key);
      }
    });
  }

  void _toggleAllFolders() {
    HapticFeedback.selectionClick();
    setState(() {
      if (_expandedFolders.length == _folderKeys.length) {
        _expandedFolders.clear();
      } else {
        _expandedFolders.addAll(_folderKeys);
      }
    });
  }

  Future<void> _saveAndTest() async {
    final url = _urlController.text.trim();
    setState(() {
      _isSaving = true;
      _testMessage = null;
    });

    await _service.saveAppsScriptUrl(url);

    if (url.isEmpty) {
      setState(() {
        _isSaving = false;
        _testSuccess = true;
        _testMessage = 'Saved! App is in local offline mode.';
      });
      widget.onSettingsUpdated?.call();
      return;
    }

    final testResult = await _service.testAppsScriptConnection(url);
    setState(() {
      _isSaving = false;
      _testSuccess = testResult['success'] == true;
      _testMessage = testResult['message'];
    });

    widget.onSettingsUpdated?.call();
  }

  Future<void> _syncPending() async {
    setState(() => _isSyncing = true);
    final result = await _service.syncPendingEntries();
    setState(() => _isSyncing = false);

    if (mounted) {
      TelegramToast.show(
        context,
        message: result.syncedCount > 0
            ? 'Synced ${result.syncedCount} of ${result.totalCount} records!'
            : (result.errorMessage != null
                ? 'Sync failed: ${result.errorMessage}'
                : 'No pending records to sync.'),
        isSuccess: result.syncedCount > 0,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final pendingCount = _service.pendingEntries.length;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final allExpanded = _expandedFolders.length == _folderKeys.length;

    return Scaffold(
      backgroundColor: widget.topOverlayInset > 0
          ? Colors.transparent
          : AppColors.canvas(isDark),
      body: QuantixAmbientBackground(
        isDark: isDark,
        enabled: widget.topOverlayInset == 0,
        child: QuantixScrollEdgeFade(
          axis: Axis.vertical,
          fadeLeading: false,
          fadeTrailing: true,
          fadeExtent: 22.0,
          child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          padding: EdgeInsets.fromLTRB(
            16,
            12 + widget.topOverlayInset,
            16,
            24 + (widget.bottomOverlayInset > 0 ? widget.bottomOverlayInset : 68),
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Header + Arrangement Manager Toggle
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            QuantixGradientText(
                              'Settings & Sync',
                              isDark: isDark,
                              style: AppTypography.display(isDark, size: 22),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Tap any folder to configure',
                              style: AppTypography.body(
                                isDark,
                                size: 12.5,
                                weight: FontWeight.w400,
                                color: AppColors.textSecondary(isDark),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      InkWell(
                        onTap: _toggleAllFolders,
                        borderRadius: BorderRadius.circular(999),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.glassControlFill(isDark),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: AppColors.glassRimSoft(isDark),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                allExpanded
                                    ? Icons.unfold_less_rounded
                                    : Icons.unfold_more_rounded,
                                size: 15,
                                color: AppColors.primary(isDark),
                              ),
                              const SizedBox(width: 5),
                              Text(
                                allExpanded ? 'Minimize' : 'Expand All',
                                style: AppTypography.label(
                                  isDark,
                                  size: 11.5,
                                  weight: FontWeight.w600,
                                  color: AppColors.textPrimary(isDark),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // 1. Folder: Theme & Appearance
                  QuantixEntrance(
                    index: 0,
                    child: ValueListenableBuilder<ThemeMode>(
                      valueListenable: themeModeNotifier,
                      builder: (context, currentMode, _) {
                        final modeName = currentMode == ThemeMode.system
                            ? 'Auto'
                            : (currentMode == ThemeMode.dark
                                ? 'Dark'
                                : 'Light');
                        return _SettingsFolderCard(
                          isDark: isDark,
                          isExpanded: _expandedFolders.contains('appearance'),
                          onToggle: () => _toggleFolder('appearance'),
                          iconWidget: QuantixVectorIcon(
                            kind: QuantixIconKind.palette,
                            color: AppColors.primary(isDark),
                            size: 18,
                          ),
                          iconBg: AppColors.primarySoft(isDark),
                          title: 'Theme & Appearance',
                          subtitle: '$modeName • ${isDark ? "Dark" : "Light"} active',
                          badgeLabel: modeName,
                          badgeTone: QuantixBadgeTone.primary,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                currentMode == ThemeMode.system
                                    ? 'Auto-syncing with system (${isDark ? "Dark" : "Light"})'
                                    : 'Fixed ${isDark ? "Dark" : "Light"} theme active',
                                style: AppTypography.label(
                                  isDark,
                                  size: 11.5,
                                  weight: FontWeight.w500,
                                  color: AppColors.textSecondary(isDark),
                                ),
                              ),
                              const SizedBox(height: 12),
                              QuantixLiquidSegmentedSwitch<ThemeMode>(
                                segments: const [
                                  QuantixLiquidSegment<ThemeMode>(
                                    value: ThemeMode.system,
                                    label: 'Auto',
                                    icon: Icons.brightness_auto_rounded,
                                  ),
                                  QuantixLiquidSegment<ThemeMode>(
                                    value: ThemeMode.light,
                                    label: 'Light',
                                    icon: Icons.light_mode_rounded,
                                  ),
                                  QuantixLiquidSegment<ThemeMode>(
                                    value: ThemeMode.dark,
                                    label: 'Dark',
                                    icon: Icons.dark_mode_rounded,
                                  ),
                                ],
                                value: currentMode,
                                onChanged: updateAppThemeMode,
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 10),

                  // 2. Folder: Liquid Glass Controls (rdev/liquid-glass-react)
                  QuantixEntrance(
                    index: 1,
                    child: ValueListenableBuilder<LiquidGlassSettingsData>(
                      valueListenable:
                          LiquidGlassController.instance.settingsNotifier,
                      builder: (context, glassCfg, _) {
                        return _SettingsFolderCard(
                          isDark: isDark,
                          isExpanded: _expandedFolders.contains('liquid_glass'),
                          onToggle: () => _toggleFolder('liquid_glass'),
                          iconWidget: Icon(
                            Icons.water_drop_rounded,
                            color: AppColors.primary(isDark),
                            size: 18,
                          ),
                          iconBg: AppColors.primarySoft(isDark),
                          title: 'Liquid Glass Controls',
                          subtitle:
                              '${glassCfg.mode.label} • Disp ${glassCfg.displacementScale.round()} • Blur ${glassCfg.blurAmount.toStringAsFixed(2)}',
                          badgeLabel: glassCfg.mode.label,
                          badgeTone: QuantixBadgeTone.primary,
                          child: _LiquidGlassControlPanel(
                            isDark: isDark,
                            settings: glassCfg,
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 10),

                  // 3. Folder: Parvy Pharma Tracker
                  QuantixEntrance(
                    index: 2,
                    child: _SettingsFolderCard(
                      isDark: isDark,
                      isExpanded: _expandedFolders.contains('tracker'),
                      onToggle: () => _toggleFolder('tracker'),
                      iconWidget: ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: Image.asset(
                          'assets/images/parvy_logo.png',
                          width: 22,
                          height: 22,
                          fit: BoxFit.cover,
                          errorBuilder: (context, error, stackTrace) => Icon(
                            Icons.table_chart_rounded,
                            size: 18,
                            color: AppColors.primary(isDark),
                          ),
                        ),
                      ),
                      iconBg: Colors.white,
                      title: 'Parvy Pharma Tracker',
                      subtitle: 'Master Google Spreadsheet',
                      badgeLabel: 'Sheet',
                      badgeTone: QuantixBadgeTone.positive,
                      child: InkWell(
                        onTap: () {
                          HapticFeedback.selectionClick();
                          Clipboard.setData(
                            ClipboardData(text: GoogleSheetsService.sheetUrl),
                          );
                          TelegramToast.show(
                            context,
                            message: 'Spreadsheet link copied to clipboard',
                            isSuccess: true,
                            icon: Icons.copy_rounded,
                          );
                        },
                        borderRadius: BorderRadius.circular(999),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 11,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.glassFieldFill(isDark),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: AppColors.glassRimSoft(isDark),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.open_in_new_rounded,
                                size: 15,
                                color: AppColors.primary(isDark),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Copy Google Sheet Link',
                                  style: AppTypography.label(
                                    isDark,
                                    size: 12,
                                    weight: FontWeight.w600,
                                    color: AppColors.primary(isDark),
                                  ),
                                ),
                              ),
                              Icon(
                                Icons.copy_rounded,
                                size: 14,
                                color: AppColors.primary(isDark),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),

                  // 4. Folder: Sync Webhook
                  QuantixEntrance(
                    index: 3,
                    child: ValueListenableBuilder<SheetConnectionState>(
                      valueListenable: _service.connectionNotifier,
                      builder: (context, connState, _) {
                        final isConnected =
                            connState.status == SheetConnectionStatus.connected;
                        final isChecking =
                            connState.status == SheetConnectionStatus.checking;
                        return _SettingsFolderCard(
                          isDark: isDark,
                          isExpanded: _expandedFolders.contains('webhook'),
                          onToggle: () => _toggleFolder('webhook'),
                          iconWidget: QuantixVectorIcon(
                            kind: QuantixIconKind.sync,
                            color: AppColors.primary(isDark),
                            size: 18,
                          ),
                          iconBg: AppColors.primarySoft(isDark),
                          title: 'Sync Webhook',
                          subtitle: _service.hasScriptUrl
                              ? (isConnected
                                  ? 'Live endpoint verified'
                                  : connState.message)
                              : 'Not configured • Offline mode',
                          badgeLabel: isConnected
                              ? 'Live'
                              : (isChecking ? 'Checking' : 'Not Linked'),
                          badgeTone: isConnected
                              ? QuantixBadgeTone.positive
                              : (isChecking
                                  ? QuantixBadgeTone.info
                                  : QuantixBadgeTone.warning),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: SizedBox(
                                      height: 42,
                                      child: TextField(
                                        controller: _urlController,
                                        style:
                                            AppTypography.mono(isDark, size: 11.5),
                                        decoration: InputDecoration(
                                          hintText:
                                              'https://script.google.com/.../exec',
                                          hintStyle: AppTypography.label(
                                            isDark,
                                            size: 11.5,
                                            color: AppColors.textTertiary(isDark),
                                          ),
                                          prefixIcon: Icon(
                                            Icons.link_rounded,
                                            size: 16,
                                            color: AppColors.textTertiary(isDark),
                                          ),
                                          filled: true,
                                          fillColor:
                                              AppColors.glassFieldFill(isDark),
                                          contentPadding:
                                              const EdgeInsets.symmetric(
                                            horizontal: 14,
                                            vertical: 8,
                                          ),
                                          border: OutlineInputBorder(
                                            borderRadius:
                                                BorderRadius.circular(999),
                                            borderSide: BorderSide(
                                              color:
                                                  AppColors.glassRimSoft(isDark),
                                            ),
                                          ),
                                          enabledBorder: OutlineInputBorder(
                                            borderRadius:
                                                BorderRadius.circular(999),
                                            borderSide: BorderSide(
                                              color:
                                                  AppColors.glassRimSoft(isDark),
                                            ),
                                          ),
                                          focusedBorder: OutlineInputBorder(
                                            borderRadius:
                                                BorderRadius.circular(999),
                                            borderSide: BorderSide(
                                              color: AppColors.primary(isDark),
                                              width: 1.5,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  TelegramBouncyButton(
                                    onPressed: _saveAndTest,
                                    isLoading: _isSaving,
                                    height: 42,
                                    borderRadius: 999,
                                    backgroundColor: AppColors.primary(isDark),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(
                                          Icons.check_rounded,
                                          size: 15,
                                          color: Colors.white,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          'Save',
                                          style: AppTypography.label(
                                            isDark,
                                            size: 12,
                                            weight: FontWeight.w700,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              if (_testMessage != null) ...[
                                const SizedBox(height: 10),
                                QuantixStatusPill(
                                  label: _testMessage!,
                                  tone: _testSuccess
                                      ? QuantixBadgeTone.positive
                                      : QuantixBadgeTone.negative,
                                  icon: _testSuccess
                                      ? Icons.check_circle_rounded
                                      : Icons.error_outline_rounded,
                                ),
                              ],
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 10),

                  // 5. Folder: Offline Deductions Queue
                  QuantixEntrance(
                    index: 4,
                    child: _SettingsFolderCard(
                      isDark: isDark,
                      isExpanded: _expandedFolders.contains('offline'),
                      onToggle: () => _toggleFolder('offline'),
                      iconWidget: Icon(
                        pendingCount > 0
                            ? Icons.cloud_off_rounded
                            : Icons.cloud_done_rounded,
                        color: pendingCount > 0
                            ? AppColors.warningTone(isDark)
                            : AppColors.successTone(isDark),
                        size: 18,
                      ),
                      iconBg: pendingCount > 0
                          ? AppColors.warningSoft(isDark)
                          : AppColors.successSoft(isDark),
                      title: 'Offline Deductions',
                      subtitle: pendingCount > 0
                          ? '$pendingCount pending sync'
                          : 'All deductions synced',
                      badgeLabel: pendingCount > 0 ? '$pendingCount' : 'Synced',
                      badgeTone: pendingCount > 0
                          ? QuantixBadgeTone.warning
                          : QuantixBadgeTone.positive,
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              pendingCount > 0
                                  ? '$pendingCount deduction(s) waiting to upload to Google Sheets.'
                                  : 'No pending offline deductions in queue.',
                              style: AppTypography.body(
                                isDark,
                                size: 12.5,
                                weight: FontWeight.w400,
                                color: AppColors.textSecondary(isDark),
                              ),
                            ),
                          ),
                          if (pendingCount > 0) ...[
                            const SizedBox(width: 10),
                            TelegramBouncyButton(
                              onPressed: _syncPending,
                              isLoading: _isSyncing,
                              height: 36,
                              borderRadius: 999,
                              backgroundColor: AppColors.warningTone(isDark),
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 14),
                              child: Text(
                                'Sync Now',
                                style: AppTypography.label(
                                  isDark,
                                  size: 12,
                                  weight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),

                  // 6. Folder: Sai AI Assistant
                  QuantixEntrance(
                    index: 5,
                    child: ValueListenableBuilder<int>(
                      valueListenable: _aiService.settingsVersion,
                      builder: (context, _, _) {
                        return _SettingsFolderCard(
                          isDark: isDark,
                          isExpanded: _expandedFolders.contains('ai'),
                          onToggle: () => _toggleFolder('ai'),
                          iconWidget: const QuantixVectorIcon(
                            kind: QuantixIconKind.spark,
                            color: Colors.white,
                            size: 17,
                            filled: true,
                          ),
                          iconGradient: AppColors.primaryGradient(isDark),
                          title: 'Sai AI Assistant',
                          subtitle:
                              'Neural Engine • ${_aiService.activeProviderLabel} API',
                          badgeLabel: _aiService.hasApiKey
                              ? '${_aiService.activeProviderLabel} Active'
                              : 'Offline',
                          badgeTone: QuantixBadgeTone.primary,
                          child: AiProviderOptionsPanel(
                            onSaved: () {
                              if (mounted) setState(() {});
                              widget.onSettingsUpdated?.call();
                            },
                            secondaryAction: TelegramBouncyButton(
                              onPressed: () {
                                HapticFeedback.selectionClick();
                                if (widget.onNavigateToTab != null) {
                                  widget.onNavigateToTab!(2);
                                } else {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          const AiChatScreen(isEmbedded: false),
                                    ),
                                  );
                                }
                              },
                              height: 44,
                              borderRadius: 999,
                              backgroundColor:
                                  AppColors.glassControlFill(isDark),
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.open_in_new_rounded,
                                      size: 14,
                                      color: AppColors.textPrimary(isDark),
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      'Open Sai',
                                      maxLines: 1,
                                      style: AppTypography.label(
                                        isDark,
                                        size: 12.5,
                                        weight: FontWeight.w700,
                                        color: AppColors.textPrimary(isDark),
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
                  const SizedBox(height: 10),

                  // 7. Folder: Setup Instructions
                  QuantixEntrance(
                    index: 6,
                    child: _SettingsFolderCard(
                      isDark: isDark,
                      isExpanded: _expandedFolders.contains('guide'),
                      onToggle: () => _toggleFolder('guide'),
                      iconWidget: Icon(
                        Icons.help_outline_rounded,
                        color: AppColors.textSecondary(isDark),
                        size: 18,
                      ),
                      iconBg: AppColors.surfaceNested(isDark),
                      title: 'Setup Instructions',
                      subtitle: '1-minute Apps Script guide',
                      badgeLabel: 'Guide',
                      badgeTone: QuantixBadgeTone.neutral,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _setupStep(
                            1,
                            'In spreadsheet, click Extensions > Apps Script.',
                            isDark,
                          ),
                          _setupStep(
                            2,
                            'Ensure your spreadsheet has the RDA Web App script deployed.',
                            isDark,
                          ),
                          _setupStep(
                            3,
                            'Click Deploy > New deployment > Web app.',
                            isDark,
                          ),
                          _setupStep(
                            4,
                            'Set "Who has access: Anyone", then Deploy.',
                            isDark,
                          ),
                          _setupStep(
                            5,
                            'Paste Web App URL in Sync Webhook folder and tap "Save".',
                            isDark,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        ),
      ),
    );
  }

  Widget _setupStep(int num, String text, bool isDark) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 9,
            backgroundColor: AppColors.primary(isDark),
            child: Text(
              '$num',
              style: AppTypography.numeric(
                isDark,
                size: 9.5,
                weight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: AppTypography.body(
                isDark,
                size: 12,
                weight: FontWeight.w400,
                color: AppColors.textSecondary(isDark),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Collapsible folder-style card for arranged Settings sections
class _SettingsFolderCard extends StatelessWidget {
  final bool isDark;
  final bool isExpanded;
  final VoidCallback onToggle;
  final Widget iconWidget;
  final Color? iconBg;
  final Gradient? iconGradient;
  final String title;
  final String subtitle;
  final String badgeLabel;
  final QuantixBadgeTone badgeTone;
  final Widget child;

  const _SettingsFolderCard({
    required this.isDark,
    required this.isExpanded,
    required this.onToggle,
    required this.iconWidget,
    this.iconBg,
    this.iconGradient,
    required this.title,
    required this.subtitle,
    required this.badgeLabel,
    required this.badgeTone,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return QuantixSurfaceCard(
      padding: EdgeInsets.zero,
      borderRadius: 24,
      highlighted: isExpanded,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: onToggle,
            borderRadius: BorderRadius.circular(24),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: iconGradient == null ? iconBg : null,
                      gradient: iconGradient,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: AppColors.glassRimSoft(isDark),
                        width: 0.9,
                      ),
                    ),
                    child: Center(child: iconWidget),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.heading(isDark, size: 14.5),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.label(
                            isDark,
                            size: 11,
                            weight: FontWeight.w500,
                            color: AppColors.textSecondary(isDark),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  QuantixStatusPill(
                    label: badgeLabel,
                    tone: badgeTone,
                    compact: true,
                  ),
                  const SizedBox(width: 6),
                  AnimatedRotation(
                    turns: isExpanded ? 0.5 : 0.0,
                    duration: reduceMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    child: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 20,
                      color: AppColors.textSecondary(isDark),
                    ),
                  ),
                ],
              ),
            ),
          ),
          AnimatedCrossFade(
            firstChild: const SizedBox(width: double.infinity, height: 0),
            secondChild: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Divider(height: 1, color: AppColors.border(isDark)),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                  child: child,
                ),
              ],
            ),
            crossFadeState: isExpanded
                ? CrossFadeState.showSecond
                : CrossFadeState.showFirst,
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 220),
            sizeCurve: Curves.easeOutCubic,
          ),
        ],
      ),
    );
  }
}

/// Interactive rdev/liquid-glass-react control panel for live glass parameter tuning.
class _LiquidGlassControlPanel extends StatelessWidget {
  final bool isDark;
  final LiquidGlassSettingsData settings;

  const _LiquidGlassControlPanel({
    required this.isDark,
    required this.settings,
  });

  void _update(LiquidGlassSettingsData next) {
    LiquidGlassController.instance.update(next);
  }

  @override
  Widget build(BuildContext context) {
    final controller = LiquidGlassController.instance;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Live interactive preview over dot-matrix texture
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
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 11,
                    ),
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

        // Quick Presets & Reset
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
              onTap: () => controller.resetToDefaults(),
            ),
          ],
        ),
        const SizedBox(height: 14),

        // 1. Refraction Mode (`standard | polar | prominent | shader`)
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
              .map(
                (m) => QuantixLiquidSegment<LiquidGlassRefractionMode>(
                  value: m,
                  label: m.label,
                ),
              )
              .toList(),
          value: settings.mode,
          minHeight: 44,
          onChanged: (m) => _update(settings.copyWith(mode: m)),
        ),
        const SizedBox(height: 12),

        // 2. Displacement Scale (0..200)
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

        // 3. Blur Amount (0.00..1.00)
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
            settings.copyWith(
              blurAmount: double.parse(v.toStringAsFixed(2)),
            ),
          ),
        ),

        // 4. Saturation (0..300%)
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

        // 5. Chromatic Aberration (0..20)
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

        // 6. Elasticity (0.00..1.00)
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
            settings.copyWith(
              elasticity: double.parse(v.toStringAsFixed(2)),
            ),
          ),
        ),

        // 7. Corner Radius (Auto / 0..60 px)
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
          onChanged: (v) =>
              _update(settings.copyWith(cornerRadius: v.roundToDouble())),
        ),
        const SizedBox(height: 6),

        // 8. Over Light Contrast Mode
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
          color: isSubtle
              ? AppColors.textSecondary(isDark)
              : AppColors.textPrimary(isDark),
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
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                  border:
                      Border.all(color: accentColor.withValues(alpha: 0.40)),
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
