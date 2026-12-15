import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/ai_agent_service.dart';
import '../theme/app_theme.dart';
import 'quantix_ui.dart';
import 'telegram_widgets.dart';

/// Shared provider switcher (Gemini <-> Groq) and API key form
/// used by both Settings and the Sai AI Chat options modal.
class AiProviderOptionsPanel extends StatefulWidget {
  final VoidCallback? onSaved;
  final Widget? secondaryAction;

  const AiProviderOptionsPanel({
    super.key,
    this.onSaved,
    this.secondaryAction,
  });

  @override
  State<AiProviderOptionsPanel> createState() => _AiProviderOptionsPanelState();
}

class _AiProviderOptionsPanelState extends State<AiProviderOptionsPanel> {
  final AiAgentService _aiService = AiAgentService();
  late final TextEditingController _geminiKeyController;
  late final TextEditingController _groqKeyController;
  late String _selectedProvider;
  bool _obscureKey = true;
  bool _isSaving = false;
  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    _geminiKeyController = TextEditingController();
    _groqKeyController = TextEditingController();
    _syncFromService();
    _aiService.settingsVersion.addListener(_handleExternalSettingsChange);
  }

  void _syncFromService() {
    _selectedProvider = _aiService.activeProvider;
    if (_geminiKeyController.text != _aiService.apiKey) {
      _geminiKeyController.text = _aiService.apiKey;
    }
    if (_groqKeyController.text != _aiService.groqApiKey) {
      _groqKeyController.text = _aiService.groqApiKey;
    }
  }

  void _handleExternalSettingsChange() {
    if (!mounted || _isSaving || _dirty) return;
    setState(_syncFromService);
  }

  @override
  void dispose() {
    _aiService.settingsVersion.removeListener(_handleExternalSettingsChange);
    _geminiKeyController.dispose();
    _groqKeyController.dispose();
    super.dispose();
  }

  Future<void> _saveSettings() async {
    FocusManager.instance.primaryFocus?.unfocus();
    HapticFeedback.selectionClick();
    final geminiKey = _geminiKeyController.text.trim();
    final groqKey = _groqKeyController.text.trim();
    final activeKey = _selectedProvider == AiAgentService.providerGroq
        ? groqKey
        : geminiKey;
    setState(() => _isSaving = true);
    await _aiService.saveProviderSettings(
      provider: _selectedProvider,
      geminiApiKey: geminiKey,
      groqApiKey: groqKey,
    );
    if (!mounted) return;
    setState(() {
      _isSaving = false;
      _dirty = false;
    });
    TelegramToast.show(
      context,
      message: activeKey.isNotEmpty
          ? '${_aiService.activeProviderLabel} API saved'
          : '${_aiService.activeProviderLabel} selected — paste an API key to connect',
      isSuccess: activeKey.isNotEmpty,
    );
    widget.onSaved?.call();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isGroq = _selectedProvider == AiAgentService.providerGroq;
    final activeController = isGroq ? _groqKeyController : _geminiKeyController;

    final otherConfigured = isGroq
        ? _geminiKeyController.text.trim().isNotEmpty
        : _groqKeyController.text.trim().isNotEmpty;
    final otherStatusText = isGroq
        ? 'Gemini backup: ${otherConfigured ? 'key saved' : 'no key'}'
        : 'Groq backup: ${otherConfigured ? 'key saved' : 'no key'}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'AI Provider',
          style: AppTypography.label(
            isDark,
            size: 12,
            color: AppColors.textSecondary(isDark),
          ),
        ),
        const SizedBox(height: 6),
        QuantixLiquidSegmentedSwitch<String>(
          segments: [
            QuantixLiquidSegment<String>(
              value: AiAgentService.providerGemini,
              label: 'Gemini API',
              sublabel: _geminiKeyController.text.trim().isNotEmpty
                  ? 'Ready'
                  : 'No key',
              icon: Icons.auto_awesome_rounded,
            ),
            QuantixLiquidSegment<String>(
              value: AiAgentService.providerGroq,
              label: 'Groq API',
              sublabel: _groqKeyController.text.trim().isNotEmpty
                  ? 'Ready'
                  : 'No key',
              icon: Icons.bolt_rounded,
            ),
          ],
          value: _selectedProvider,
          onChanged: (val) {
            setState(() {
              _dirty = true;
              _selectedProvider = val;
            });
          },
        ),
        const SizedBox(height: 12),
        Text(
          isGroq ? 'Groq API Key' : 'Gemini AI Studio Key',
          style: AppTypography.label(
            isDark,
            size: 12,
            color: AppColors.textSecondary(isDark),
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          key: ValueKey('key_field_$_selectedProvider'),
          controller: activeController,
          obscureText: _obscureKey,
          style: AppTypography.mono(isDark, size: 12.5),
          textInputAction: TextInputAction.done,
          onChanged: (_) => setState(() => _dirty = true),
          onSubmitted: (_) => _saveSettings(),
          decoration: InputDecoration(
            hintText: isGroq ? 'gsk_...' : 'AIzaSy... / AQ.Ab8R...',
            hintStyle: AppTypography.label(
              isDark,
              size: 12,
              color: AppColors.textTertiary(isDark),
            ),
            filled: true,
            fillColor: AppColors.glassFieldFill(isDark),
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            prefixIcon: Icon(
              Icons.key_rounded,
              size: 18,
              color: AppColors.textTertiary(isDark),
            ),
            suffixIcon: IconButton(
              tooltip: _obscureKey ? 'Show key' : 'Hide key',
              icon: Icon(
                _obscureKey ? Icons.visibility_rounded : Icons.visibility_off_rounded,
                size: 18,
                color: AppColors.textTertiary(isDark),
              ),
              onPressed: () => setState(() => _obscureKey = !_obscureKey),
            ),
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
        const SizedBox(height: 6),
        Text(
          otherStatusText,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.label(
            isDark,
            size: 10.5,
            weight: FontWeight.w500,
            color: AppColors.textTertiary(isDark),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TelegramBouncyButton(
                onPressed: _saveSettings,
                isLoading: _isSaving,
                height: 44,
                borderRadius: 999,
                backgroundColor: AppColors.primary(isDark),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'Save & Apply',
                    maxLines: 1,
                    style: AppTypography.label(
                      isDark,
                      size: 12.5,
                      weight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
            if (widget.secondaryAction != null) ...[
              const SizedBox(width: 8),
              widget.secondaryAction!,
            ],
          ],
        ),
      ],
    );
  }
}
