import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/google_sheets_service.dart';
import '../services/ai_agent_service.dart';
import 'ai_chat_screen.dart';
import '../theme/app_navigation.dart';
import '../theme/app_theme.dart';
import '../theme/theme_controller.dart';
import '../widgets/ai_provider_options.dart';
import '../widgets/app_chrome_widgets.dart';
import '../widgets/liquid_glass_panel.dart';
import '../widgets/telegram_widgets.dart';
import '../widgets/quantix_ui.dart';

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
    final pendingCount = _service.pendingSyncCount;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final allExpanded = _expandedFolders.length == _folderKeys.length;

    return QuantixPageShell(
      topOverlayInset: widget.topOverlayInset,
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
                      valueListenable: ThemeController().modeNotifier,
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
                                onChanged: ThemeController().setMode,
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
                          child: LiquidGlassControlPanel(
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
                      iconWidget: const AppBrandLogo(size: 22, borderRadius: 6),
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
                                  widget.onNavigateToTab!(AppTab.ai);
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
