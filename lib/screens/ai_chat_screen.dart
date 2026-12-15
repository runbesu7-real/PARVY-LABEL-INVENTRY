import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../services/ai_agent_service.dart';
import '../theme/app_theme.dart';
import '../utils/image_picker_helper.dart';
import '../widgets/app_chrome_widgets.dart';
import '../widgets/quantix_ui.dart';
import '../widgets/telegram_widgets.dart';
import 'ai_chat/ai_chat_widgets.dart';
import 'ai_chat/ai_edit_deduction_sheet.dart';
import 'ai_chat/ai_memories_sheet.dart';

/// Full-Page AI Chat Screen for Sai AI Assistant.
class AiChatScreen extends StatefulWidget {
  final bool isEmbedded;
  final bool isActive;
  final double topOverlayInset;
  final double bottomOverlayInset;
  final void Function(int tabIndex, {String? preselectedProduct})?
      onNavigateToTab;

  const AiChatScreen({
    super.key,
    this.isEmbedded = true,
    this.isActive = true,
    this.topOverlayInset = 0.0,
    this.bottomOverlayInset = 0.0,
    this.onNavigateToTab,
  });

  @override
  State<AiChatScreen> createState() => _AiChatScreenState();
}

class _AiChatScreenState extends State<AiChatScreen> {
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final FocusNode _inputFocusNode = FocusNode();
  final AiAgentService _aiService = AiAgentService();

  final Set<String> _expandedToolCalls = {};
  final Set<String> _revealedMessageIds = {};
  final Set<String> _enteredBubbleIds = {};
  final Set<int> _executingCardIds = {};
  final ValueNotifier<({bool hasTop, bool hasBottom})> _edgeFadeNotifier =
      ValueNotifier<({bool hasTop, bool hasBottom})>(
        (hasTop: false, hasBottom: false),
      );
  final Map<String, bool> _messageFeedback = {};

  bool _isLoading = false;
  bool _isAttachmentTrayOpen = false;
  bool _showScrollToBottom = false;
  Uint8List? _selectedImageBytes;
  String? _selectedImageName;

  @override
  void initState() {
    super.initState();
    _aiService.historyVersion.addListener(_onHistoryChanged);
    _aiService.init();
    _markExistingMessagesRevealed();
    _inputController.addListener(() {
      if (mounted) setState(() {});
    });
    _scrollController.addListener(_handleScroll);
    _inputFocusNode.addListener(() {
      if (_inputFocusNode.hasFocus && _isAttachmentTrayOpen && mounted) {
        setState(() => _isAttachmentTrayOpen = false);
      }
    });
    if (widget.isActive) {
      _requestInputFocus();
    }
  }

  void _markExistingMessagesRevealed() {
    for (final m in _aiService.messages) {
      _revealedMessageIds.add(m.id);
      _enteredBubbleIds.add(m.id);
    }
  }

  void _onHistoryChanged() {
    if (!mounted) return;
    if (_aiService.messages.isEmpty) {
      _revealedMessageIds.clear();
      _enteredBubbleIds.clear();
      _expandedToolCalls.clear();
    } else {
      _markExistingMessagesRevealed();
    }
    setState(() {});
  }

  void _requestInputFocus() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.isActive) {
        _inputFocusNode.requestFocus();
      }
    });
  }

  @override
  void didUpdateWidget(covariant AiChatScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isActive && widget.isActive) {
      _requestInputFocus();
    } else if (oldWidget.isActive && !widget.isActive) {
      _inputFocusNode.unfocus();
    }
  }

  void _handleScroll() {
    if (!_scrollController.hasClients) return;
    _syncScrollEdgeFade();
    final distFromBottom =
        _scrollController.position.maxScrollExtent - _scrollController.offset;
    final shouldShow = distFromBottom > 90;
    if (shouldShow != _showScrollToBottom && mounted) {
      setState(() => _showScrollToBottom = shouldShow);
    }
  }

  void _syncScrollEdgeFade() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    final nextTop = pos.pixels > 6.0;
    final nextBottom = (pos.maxScrollExtent - pos.pixels) > 8.0;
    final cur = _edgeFadeNotifier.value;
    if (cur.hasTop != nextTop || cur.hasBottom != nextBottom) {
      _edgeFadeNotifier.value = (hasTop: nextTop, hasBottom: nextBottom);
    }
  }

  @override
  void dispose() {
    _aiService.historyVersion.removeListener(_onHistoryChanged);
    _scrollController.removeListener(_handleScroll);
    _edgeFadeNotifier.dispose();
    _inputFocusNode.dispose();
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _startNewConversation() {
    _aiService.clearHistory();
    _revealedMessageIds.clear();
    _enteredBubbleIds.clear();
    _expandedToolCalls.clear();
    _selectedImageBytes = null;
    _selectedImageName = null;
    _inputController.clear();
    setState(() {});
    TelegramToast.show(
      context,
      message: 'Started new conversation',
      isSuccess: true,
      icon: Icons.refresh_rounded,
    );
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  Future<void> _submitMessage([String? customPrompt]) async {
    final text = customPrompt ?? _inputController.text.trim();
    final imgBytes = _selectedImageBytes;
    if ((text.isEmpty && imgBytes == null) || _isLoading) return;

    if (customPrompt == null) {
      _inputController.clear();
    }

    setState(() {
      _selectedImageBytes = null;
      _selectedImageName = null;
      _isAttachmentTrayOpen = false;
      _isLoading = true;
    });

    HapticFeedback.selectionClick();
    _scrollToBottom();
    _requestInputFocus();

    try {
      await _aiService.sendMessage(text, imageBytes: imgBytes);
    } catch (e) {
      debugPrint('AI Chat send error: $e');
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
        _scrollToBottom();
        _requestInputFocus();
      }
    }
  }

  void _toggleAttachmentTray() {
    HapticFeedback.selectionClick();
    if (!_isAttachmentTrayOpen) {
      _inputFocusNode.unfocus();
    }
    setState(() {
      _isAttachmentTrayOpen = !_isAttachmentTrayOpen;
    });
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      if (kIsWeb) {
        final webImage = await pickImageWeb(
          useCamera: source == ImageSource.camera,
        );
        if (!mounted) return;
        if (webImage != null) {
          setState(() {
            _selectedImageBytes = webImage.bytes;
            _selectedImageName = webImage.name;
          });
          HapticFeedback.lightImpact();
        }
        return;
      }

      final picker = ImagePicker();
      final picked = await picker.pickImage(
        source: source,
        maxWidth: 1280,
        maxHeight: 1280,
        imageQuality: 78,
      );
      if (!mounted) return;
      if (picked != null) {
        final bytes = await picked.readAsBytes();
        if (!mounted) return;
        setState(() {
          _selectedImageBytes = bytes;
          _selectedImageName = picked.name;
        });
        HapticFeedback.lightImpact();
      }
    } catch (e) {
      try {
        final fallback = await pickImageWeb(
          useCamera: source == ImageSource.camera,
        );
        if (!mounted) return;
        if (fallback != null) {
          setState(() {
            _selectedImageBytes = fallback.bytes;
            _selectedImageName = fallback.name;
          });
          HapticFeedback.lightImpact();
          return;
        }
      } catch (_) {}

      if (mounted) {
        TelegramToast.show(
          context,
          message: 'Could not access image: $e',
          isSuccess: false,
        );
      }
    }
  }

  Future<void> _executePreparedDeduction(Map<String, dynamic> card) async {
    final cardId = identityHashCode(card);
    if (_executingCardIds.contains(cardId) || card['isConfirmed'] == true) {
      return;
    }

    setState(() {
      _executingCardIds.add(cardId);
    });

    HapticFeedback.lightImpact();
    final productName = card['productName']?.toString() ?? '';
    final qty = int.tryParse(card['quantityDeducted']?.toString() ?? '0') ?? 0;

    try {
      final result = await _aiService.commitPreparedDeduction(card);
      if (!mounted) return;

      setState(() {
        _executingCardIds.remove(cardId);
      });

      if (result['success'] == true) {
        final isSynced = result['synced'] == true;
        HapticFeedback.mediumImpact();
        TelegramToast.show(
          context,
          message: isSynced
              ? 'Deduction recorded: -$qty $productName'
              : 'Warning: Sheet not connected — saved -$qty $productName offline',
          isSuccess: isSynced,
          icon: isSynced
              ? Icons.check_circle_rounded
              : Icons.warning_amber_rounded,
          duration: Duration(seconds: isSynced ? 3 : 4),
        );
        _scrollToBottom();
      } else {
        TelegramToast.show(
          context,
          message: result['message']?.toString() ?? 'Failed to log deduction',
          isSuccess: false,
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _executingCardIds.remove(cardId);
        });
        TelegramToast.show(
          context,
          message: 'Error logging deduction: $e',
          isSuccess: false,
        );
      }
    }
  }

  Future<void> _executeBatchDeduction(List<Map<String, dynamic>> cards) async {
    final unconfirmed = cards
        .where((c) => c['isConfirmed'] != true && c['readyToLog'] != false)
        .toList();
    final flaggedCount = cards.where((c) => c['readyToLog'] == false).length;
    if (unconfirmed.isEmpty) {
      if (flaggedCount > 0 && mounted) {
        TelegramToast.show(
          context,
          message:
              'Please resolve the $flaggedCount flagged item(s) using Edit first.',
          isSuccess: false,
        );
      }
      return;
    }

    final unconfirmedIds = unconfirmed.map(identityHashCode).toList();
    setState(() {
      _executingCardIds.addAll(unconfirmedIds);
    });

    HapticFeedback.mediumImpact();
    final outcome = await _aiService.commitBatchDeductions(cards);
    if (!mounted) return;
    setState(() {
      _executingCardIds.removeAll(unconfirmedIds);
    });

    if (outcome.successCount > 0) {
      final allSynced = outcome.syncedCount == outcome.successCount;
      HapticFeedback.heavyImpact();
      TelegramToast.show(
        context,
        message: allSynced
            ? 'Successfully logged ${outcome.successCount} deductions to Google Sheets!'
            : 'Warning: Sheet not connected — ${outcome.successCount} deductions saved offline only',
        isSuccess: allSynced,
        icon: allSynced
            ? Icons.check_circle_rounded
            : Icons.warning_amber_rounded,
        duration: Duration(seconds: allSynced ? 3 : 4),
      );
      _scrollToBottom();
    } else {
      TelegramToast.show(
        context,
        message: 'Failed to record batch deductions. Please try individually.',
        isSuccess: false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final canPop = Navigator.of(context).canPop();
    final isStandalone = !widget.isEmbedded || canPop;

    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final composerReserve = 96.0 + widget.bottomOverlayInset;
    final topClearPx = isStandalone ? 14.0 : (14.0 + widget.topOverlayInset);

    final listView = NotificationListener<ScrollMetricsNotification>(
      onNotification: (_) {
        _syncScrollEdgeFade();
        return false;
      },
      child: ListView.separated(
        controller: _scrollController,
        padding: EdgeInsets.fromLTRB(
          16,
          topClearPx,
          16,
          composerReserve + 14,
        ),
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        itemCount: _aiService.messages.length + (_isLoading ? 1 : 0),
        separatorBuilder: (context, index) => const SizedBox(height: 18),
        itemBuilder: (context, index) {
          if (index == _aiService.messages.length) {
            return GeminiThinkingIndicator(isDark: isDark);
          }
          final msg = _aiService.messages[index];
          final shouldAnimateEntrance = !_enteredBubbleIds.contains(msg.id);
          _enteredBubbleIds.add(msg.id);

          return ChatBubbleEntrance(
            key: ValueKey('msg_${msg.id}'),
            isUser: msg.isUser,
            animate: shouldAnimateEntrance,
            child: _buildMessageBubble(msg, isDark),
          );
        },
      ),
    );

    final listBody = _aiService.messages.isEmpty && !_isLoading
        ? Padding(
            padding: EdgeInsets.only(
              top: isStandalone ? 0 : widget.topOverlayInset,
              bottom: composerReserve,
            ),
            child: _buildEmptyChatState(isDark),
          )
        : FullChatScrollMask(
            edgeNotifier: _edgeFadeNotifier,
            isStandalone: isStandalone,
            topOverlayInset: widget.topOverlayInset,
            composerReserve: composerReserve,
            reduceMotion: reduceMotion,
            child: listView,
          );

    final mainStack = Stack(
      children: [
        Positioned.fill(child: listBody),
        Positioned(
          right: 16,
          bottom: composerReserve + 6,
          child: IgnorePointer(
            ignoring: !_showScrollToBottom,
            child: AnimatedScale(
              scale: _showScrollToBottom ? 1.0 : 0.72,
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              child: AnimatedOpacity(
                opacity: _showScrollToBottom ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 180),
                child: Semantics(
                  button: true,
                  label: 'Scroll to bottom',
                  child: InkWell(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      _scrollToBottom();
                    },
                    borderRadius: BorderRadius.circular(999),
                    child: QuantixGlassContainer(
                      borderRadius: 999,
                      padding: const EdgeInsets.all(8),
                      child: Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 22,
                        color: AppColors.textPrimary(isDark),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: _buildInputBar(isDark),
        ),
      ],
    );

    if (!isStandalone) {
      return Material(color: Colors.transparent, child: mainStack);
    }

    return Scaffold(
      backgroundColor: AppColors.canvas(isDark),
      body: QuantixAmbientBackground(
        isDark: isDark,
        child: SafeArea(
          child: Column(
            children: [
              _buildPageHeader(isDark, canPop: canPop),
              Expanded(child: mainStack),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyChatState(bool isDark) {
    const quickPrompts = <({String label, IconData icon})>[
      (label: 'Show low stock SKUs', icon: Icons.warning_amber_rounded),
      (label: 'Summarize recent deductions', icon: Icons.description_outlined),
      (
        label: 'Check AZ - 100 mL balance',
        icon: Icons.assignment_turned_in_outlined,
      ),
    ];

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: QuantixEntrance(
            index: 0,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const ExcludeSemantics(child: EmptyChatHeroOrb()),
                const SizedBox(height: 18),
                Text(
                  'Sai AI Assistant',
                  textAlign: TextAlign.center,
                  style: AppTypography.display(
                    isDark,
                    size: 22,
                    weight: FontWeight.w700,
                    color: AppColors.textPrimary(isDark),
                  ),
                ),
                const SizedBox(height: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 320),
                  child: Text(
                    'Ask about SKU balances, shortage alerts, or attach a deduction slip to extract & log automatically.',
                    textAlign: TextAlign.center,
                    style: AppTypography.body(
                      isDark,
                      size: 13,
                      weight: FontWeight.w400,
                      color: AppColors.textSecondary(isDark),
                      height: 1.45,
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Wrap(
                  spacing: 8,
                  runSpacing: 10,
                  alignment: WrapAlignment.center,
                  children: quickPrompts
                      .map((item) => _buildQuickPromptPill(item, isDark))
                      .toList(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildQuickPromptPill(
    ({String label, IconData icon}) item,
    bool isDark,
  ) {
    return Semantics(
      button: true,
      label: item.label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            _submitMessage(item.label);
          },
          borderRadius: BorderRadius.circular(999),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Ink(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: isDark
                      ? [
                          Colors.white.withValues(alpha: 0.11),
                          Colors.white.withValues(alpha: 0.05),
                        ]
                      : [
                          Colors.white.withValues(alpha: 0.84),
                          Colors.white.withValues(alpha: 0.62),
                        ],
                ),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: Colors.white.withValues(alpha: isDark ? 0.18 : 0.90),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.24 : 0.06),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ExcludeSemantics(
                    child: Icon(
                      item.icon,
                      size: 15,
                      color: isDark
                          ? const Color(0xFFA5B4FC)
                          : AppColors.primaryLight,
                    ),
                  ),
                  const SizedBox(width: 7),
                  Text(
                    item.label,
                    style: AppTypography.label(
                      isDark,
                      size: 12,
                      weight: FontWeight.w600,
                      color: AppColors.textPrimary(isDark),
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

  Widget _buildPageHeader(bool isDark, {bool canPop = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.surface(isDark),
        border: Border(
          bottom: BorderSide(color: AppColors.border(isDark), width: 1.0),
        ),
      ),
      child: Row(
        children: [
          if (canPop) ...[
            SizedBox(
              width: 36,
              child: TelegramBouncyButton(
                height: 36,
                borderRadius: 10,
                backgroundColor: AppColors.surfaceNested(isDark),
                padding: EdgeInsets.zero,
                onPressed: () {
                  HapticFeedback.selectionClick();
                  Navigator.of(context).maybePop();
                },
                child: Icon(
                  Icons.arrow_back_rounded,
                  size: 19,
                  color: AppColors.textPrimary(isDark),
                ),
              ),
            ),
            const SizedBox(width: 10),
          ],
          const AiSparkOrb(size: 36, borderRadius: 18, iconSize: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Text('Sai', style: AppTypography.heading(isDark, size: 15)),
                    const SizedBox(width: 6),
                    QuantixLiveDot(
                      color: AppColors.successTone(isDark),
                      size: 5.5,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'Active',
                      style: AppTypography.label(
                        isDark,
                        size: 10,
                        weight: FontWeight.w700,
                        color: AppColors.successTone(isDark),
                      ),
                    ),
                  ],
                ),
                ValueListenableBuilder<int>(
                  valueListenable: _aiService.settingsVersion,
                  builder: (context, _, _) {
                    return Text(
                      'Neural Engine • ${_aiService.activeProviderLabel}',
                      style: AppTypography.label(
                        isDark,
                        size: 10.5,
                        weight: FontWeight.w500,
                        color: AppColors.textSecondary(isDark),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    );
                  },
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'New Conversation',
            icon: Icon(
              Icons.edit_note_rounded,
              size: 21,
              color: AppColors.textPrimary(isDark),
            ),
            onPressed: _startNewConversation,
          ),
          IconButton(
            tooltip: 'Saved Memories',
            icon: Icon(
              Icons.psychology_rounded,
              size: 20,
              color: AppColors.primary(isDark),
            ),
            onPressed: () => showAiMemoriesSheet(
              context: context,
              aiService: _aiService,
              onChanged: () {
                if (mounted) setState(() {});
              },
            ),
          ),
          PopupMenuButton<String>(
            icon: Icon(
              Icons.more_vert_rounded,
              size: 20,
              color: AppColors.textSecondary(isDark),
            ),
            tooltip: 'Agent Options',
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: AppColors.border(isDark)),
            ),
            color: AppColors.surface(isDark),
            onSelected: (value) {
              HapticFeedback.selectionClick();
              if (value == 'key') {
                showAiProviderDialog(
                  context,
                  onSaved: () {
                    if (mounted) setState(() {});
                  },
                );
              }
            },
            itemBuilder: (ctx) => [
              PopupMenuItem(
                value: 'key',
                child: Row(
                  children: [
                    Icon(
                      Icons.tune_rounded,
                      size: 16,
                      color: AppColors.textPrimary(isDark),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'AI Provider & Key',
                      style: AppTypography.body(isDark, size: 12),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMessageBubble(AiChatMessage msg, bool isDark) {
    final screenW = MediaQuery.of(context).size.width;
    final maxAvail = (screenW - 32).clamp(160.0, 820.0);
    final userMaxWidth = (screenW * 0.78)
        .clamp(140.0, 480.0)
        .clamp(140.0, maxAvail);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    if (msg.isUser) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.end,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (msg.imageBytes != null) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(22),
                    child: Image.memory(
                      msg.imageBytes!,
                      width: 200,
                      height: 150,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                Container(
                  constraints: BoxConstraints(maxWidth: userMaxWidth),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 17,
                    vertical: 11,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: AppColors.glassRim(isDark),
                      width: 1.0,
                    ),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: isDark
                          ? [
                              Colors.white.withValues(alpha: 0.14),
                              const Color(0xFF1D1F2C).withValues(alpha: 0.84),
                            ]
                          : [
                              Colors.white.withValues(alpha: 0.94),
                              const Color(0xFFE7EBFA).withValues(alpha: 0.88),
                            ],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: isDark ? 0.28 : 0.05,
                        ),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Text(
                    msg.text,
                    style: AppTypography.body(isDark, size: 14.5, height: 1.45),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxAvail),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (msg.toolCalls.isNotEmpty) ...[
              _buildToolCallsSection(msg, isDark),
            ],
            StreamingAiText(
              key: ValueKey('stream_${msg.id}'),
              text: msg.text,
              alreadyRevealed: _revealedMessageIds.contains(msg.id),
              style: AppTypography.body(isDark, size: 14.5, height: 1.55),
              cursorColor: AppColors.primary(isDark),
              onProgress: () {
                if (_scrollController.hasClients) {
                  final max = _scrollController.position.maxScrollExtent;
                  if ((max - _scrollController.offset) < 140) {
                    _scrollController.jumpTo(max);
                  }
                }
              },
              onCompleted: () {
                if (mounted && !_revealedMessageIds.contains(msg.id)) {
                  setState(() {
                    _revealedMessageIds.add(msg.id);
                  });
                  _scrollToBottom();
                }
              },
            ),
            if (msg.actionCard != null) ...[
              const SizedBox(height: 12),
              _buildActionCard(msg.actionCard!, isDark),
            ],
            if (msg.actionCards != null && msg.actionCards!.isNotEmpty) ...[
              const SizedBox(height: 12),
              _buildBatchActionCards(msg.actionCards!, isDark),
            ],
            AnimatedSize(
              duration: reduceMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 160),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: AnimatedOpacity(
                opacity: _revealedMessageIds.contains(msg.id) ? 1.0 : 0.0,
                duration: reduceMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 160),
                curve: Curves.easeOutCubic,
                child: _revealedMessageIds.contains(msg.id)
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (msg.sources.isNotEmpty) ...[
                            _buildSourcesSection(msg, isDark),
                          ],
                          _buildMessageActionsToolbar(msg, isDark),
                        ],
                      )
                    : const SizedBox.shrink(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildToolCallsSection(AiChatMessage msg, bool isDark) {
    if (msg.toolCalls.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: msg.toolCalls.map((call) {
        final key = '${msg.id}_${call.id}';
        final isExpanded = _expandedToolCalls.contains(key);

        final isCompleted = call.status == 'completed';
        final isFailed = call.status == 'failed';
        final statusColor = isCompleted
            ? AppColors.successTone(isDark)
            : (isFailed
                  ? AppColors.errorTone(isDark)
                  : AppColors.primary(isDark));
        final statusIcon = isCompleted
            ? Icons.check_circle_rounded
            : (isFailed ? Icons.error_outline_rounded : Icons.sync_rounded);

        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InkWell(
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() {
                    if (isExpanded) {
                      _expandedToolCalls.remove(key);
                    } else {
                      _expandedToolCalls.add(key);
                    }
                  });
                },
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 4,
                    horizontal: 2,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(statusIcon, size: 13, color: statusColor),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          '${call.name} • ${call.executionMs}ms',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.mono(
                            isDark,
                            size: 11.5,
                            weight: FontWeight.w500,
                            color: AppColors.textSecondary(isDark),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      AnimatedRotation(
                        turns: isExpanded ? 0.25 : 0.0,
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeOutCubic,
                        child: Icon(
                          Icons.chevron_right_rounded,
                          size: 17,
                          color: AppColors.textSecondary(isDark),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              AnimatedCrossFade(
                firstChild: const SizedBox(width: double.infinity, height: 0),
                secondChild: Container(
                  margin: const EdgeInsets.only(top: 6),
                  padding: const EdgeInsets.only(left: 12, top: 2, bottom: 2),
                  decoration: BoxDecoration(
                    border: Border(
                      left: BorderSide(
                        color: AppColors.borderHighlight(isDark),
                        width: 2,
                      ),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'PARAMETERS',
                            style: AppTypography.label(
                              isDark,
                              size: 9.5,
                              weight: FontWeight.w700,
                              color: AppColors.textTertiary(isDark),
                            ),
                          ),
                          InkWell(
                            onTap: () {
                              final text = const JsonEncoder.withIndent('  ')
                                  .convert(call.arguments);
                              Clipboard.setData(ClipboardData(text: text));
                              HapticFeedback.lightImpact();
                              TelegramToast.show(
                                context,
                                message: 'Parameters copied',
                                isSuccess: true,
                              );
                            },
                            child: Icon(
                              Icons.copy_rounded,
                              size: 12,
                              color: AppColors.textSecondary(isDark),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        call.arguments.isEmpty
                            ? '{}'
                            : const JsonEncoder.withIndent('  ')
                                  .convert(call.arguments),
                        style: AppTypography.mono(
                          isDark,
                          size: 10.5,
                          color: AppColors.textSecondary(isDark),
                        ),
                      ),
                      if (call.result != null) ...[
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'RESULT',
                              style: AppTypography.label(
                                isDark,
                                size: 9.5,
                                weight: FontWeight.w700,
                                color: AppColors.textTertiary(isDark),
                              ),
                            ),
                            InkWell(
                              onTap: () {
                                final text =
                                    call.result is Map || call.result is List
                                    ? const JsonEncoder.withIndent('  ')
                                          .convert(call.result)
                                    : call.result.toString();
                                Clipboard.setData(ClipboardData(text: text));
                                HapticFeedback.lightImpact();
                                TelegramToast.show(
                                  context,
                                  message: 'Result copied',
                                  isSuccess: true,
                                );
                              },
                              child: Icon(
                                Icons.copy_rounded,
                                size: 12,
                                color: AppColors.textSecondary(isDark),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 160),
                          child: QuantixScrollEdgeFade(
                            axis: Axis.vertical,
                            fadeExtent: 10.0,
                            child: SingleChildScrollView(
                              child: Text(
                                call.result is Map || call.result is List
                                    ? const JsonEncoder.withIndent('  ')
                                          .convert(call.result)
                                    : call.result.toString(),
                                style: AppTypography.mono(
                                  isDark,
                                  size: 10.5,
                                  color: AppColors.textSecondary(isDark),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                crossFadeState: isExpanded
                    ? CrossFadeState.showSecond
                    : CrossFadeState.showFirst,
                duration: const Duration(milliseconds: 220),
                sizeCurve: Curves.easeOutCubic,
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _buildSourcesSection(AiChatMessage msg, bool isDark) {
    if (msg.sources.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: msg.sources.map((src) {
            return InkWell(
              onTap: () => _showSourceDetailsSheet(src, isDark),
              borderRadius: BorderRadius.circular(999),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surfaceNested(isDark),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.link_rounded,
                      size: 12,
                      color: AppColors.primary(isDark),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      src.title,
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
            );
          }).toList(),
        ),
      ],
    );
  }

  void _showSourceDetailsSheet(AiSource source, bool isDark) {
    HapticFeedback.lightImpact();
    final successColor = AppColors.successTone(isDark);
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        margin: const EdgeInsets.all(14),
        child: Material(
          color: AppColors.surface(isDark),
          borderRadius: BorderRadius.circular(20),
          elevation: 12,
          child: Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.border(isDark)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: AppColors.border(isDark),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.primary(isDark)
                            .withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        Icons.menu_book_rounded,
                        color: AppColors.primary(isDark),
                        size: 18,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            source.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.heading(isDark, size: 15),
                          ),
                          Text(
                            'Verified Citation Source',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.label(
                              isDark,
                              size: 11,
                              weight: FontWeight.w600,
                              color: AppColors.primary(isDark),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: successColor.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.check_circle_rounded,
                            size: 10,
                            color: successColor,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'Live Synced',
                            style: AppTypography.label(
                              isDark,
                              size: 9.5,
                              weight: FontWeight.w700,
                              color: successColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceNested(isDark),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.border(isDark)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'LOCATION / REFERENCE',
                        style: AppTypography.label(
                          isDark,
                          size: 9,
                          weight: FontWeight.w800,
                          color: AppColors.textTertiary(isDark),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        source.reference,
                        style: AppTypography.mono(
                          isDark,
                          size: 12,
                          weight: FontWeight.w600,
                        ),
                      ),
                      if (source.snippet.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(
                          'DATA PREVIEW & EVIDENCE',
                          style: AppTypography.label(
                            isDark,
                            size: 9,
                            weight: FontWeight.w800,
                            color: AppColors.textTertiary(isDark),
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          source.snippet,
                          style: AppTypography.body(
                            isDark,
                            size: 12,
                            color: AppColors.textSecondary(isDark),
                            height: 1.35,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () => Navigator.pop(ctx),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.surfaceNested(isDark),
                      foregroundColor: AppColors.textPrimary(isDark),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                    child: Text(
                      'Done',
                      style: AppTypography.label(
                        isDark,
                        size: 13,
                        weight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _shareMessage(AiChatMessage msg) async {
    HapticFeedback.lightImpact();
    final shared = await shareTextNativeOrWeb(msg.text);
    if (!shared && mounted) {
      await Clipboard.setData(ClipboardData(text: msg.text));
      if (!mounted) return;
      TelegramToast.show(
        context,
        message: 'Copied to share',
        isSuccess: true,
        icon: Icons.share_rounded,
      );
    }
  }

  Widget _buildMessageActionsToolbar(AiChatMessage msg, bool isDark) {
    final providerLabel = msg.isError
        ? 'Error'
        : (msg.isLocalFallback
              ? 'Local'
              : (msg.provider == AiAgentService.providerGroq
                    ? 'Groq'
                    : (msg.provider == AiAgentService.providerGemini
                          ? 'Gemini'
                          : 'Sai')));

    final feedback = _messageFeedback[msg.id];
    final isLiked = feedback == true;
    final isDisliked = feedback == false;

    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          Tooltip(
            message: 'Copy',
            child: InkWell(
              onTap: () {
                Clipboard.setData(ClipboardData(text: msg.text));
                HapticFeedback.lightImpact();
                TelegramToast.show(
                  context,
                  message: 'Copied',
                  isSuccess: true,
                  icon: Icons.copy_rounded,
                );
              },
              borderRadius: BorderRadius.circular(999),
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Icon(
                  Icons.copy_rounded,
                  size: 16,
                  color: AppColors.textTertiary(isDark),
                ),
              ),
            ),
          ),
          if (!msg.isError) ...[
            const SizedBox(width: 2),
            Tooltip(
              message: 'Good response',
              child: InkWell(
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() {
                    if (isLiked) {
                      _messageFeedback.remove(msg.id);
                    } else {
                      _messageFeedback[msg.id] = true;
                    }
                  });
                },
                borderRadius: BorderRadius.circular(999),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Icon(
                    isLiked
                        ? Icons.thumb_up_rounded
                        : Icons.thumb_up_outlined,
                    size: 16,
                    color: isLiked
                        ? AppColors.primary(isDark)
                        : AppColors.textTertiary(isDark),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 2),
            Tooltip(
              message: 'Bad response',
              child: InkWell(
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() {
                    if (isDisliked) {
                      _messageFeedback.remove(msg.id);
                    } else {
                      _messageFeedback[msg.id] = false;
                    }
                  });
                },
                borderRadius: BorderRadius.circular(999),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Icon(
                    isDisliked
                        ? Icons.thumb_down_rounded
                        : Icons.thumb_down_outlined,
                    size: 16,
                    color: isDisliked
                        ? AppColors.errorTone(isDark)
                        : AppColors.textTertiary(isDark),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 2),
            Tooltip(
              message: 'Share',
              child: InkWell(
                onTap: () => _shareMessage(msg),
                borderRadius: BorderRadius.circular(999),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Icon(
                    Icons.share_outlined,
                    size: 16,
                    color: AppColors.textTertiary(isDark),
                  ),
                ),
              ),
            ),
          ],
          if (!msg.isError && msg.isVerified)
            Tooltip(
              message: msg.selfCorrected ? 'Self-Corrected' : 'Verified',
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Icon(
                  msg.selfCorrected
                      ? Icons.auto_fix_high_rounded
                      : Icons.verified_outlined,
                  size: 15,
                  color: msg.selfCorrected
                      ? AppColors.warningTone(isDark)
                      : AppColors.successTone(isDark),
                ),
              ),
            ),
          const Spacer(),
          Text(
            providerLabel,
            style: AppTypography.label(
              isDark,
              size: 10.5,
              weight: FontWeight.w500,
              color: AppColors.textTertiary(isDark),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionCard(
    Map<String, dynamic> card,
    bool isDark, {
    List<Map<String, dynamic>>? batchCards,
  }) {
    final isReady = card['readyToLog'] != false;
    final isExecuting = _executingCardIds.contains(identityHashCode(card));
    final cardError = card['error']?.toString();
    final errColor = AppColors.errorTone(isDark);
    final successColor = AppColors.successTone(isDark);
    final borderColor = isReady
        ? AppColors.primary(isDark).withValues(alpha: 0.4)
        : errColor.withValues(alpha: 0.5);

    return QuantixSurfaceCard(
      padding: const EdgeInsets.all(14),
      borderRadius: 22,
      customBorderColor: borderColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  isReady ? 'PREPARED DEDUCTION' : 'NEEDS REVIEW',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.label(
                    isDark,
                    size: 10,
                    weight: FontWeight.w800,
                    color: isReady ? AppColors.primary(isDark) : errColor,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: errColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '-${card['quantityDeducted']} units',
                  style: AppTypography.label(
                    isDark,
                    size: 11,
                    weight: FontWeight.w800,
                    color: errColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            card['productName']?.toString() ?? '',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.heading(isDark, size: 14),
          ),
          Text(
            card['currentStock'] != null
                ? 'Batch: ${card['batchId']} • Stock: ${card['currentStock']} units'
                : 'Batch: ${card['batchId']}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.body(isDark, size: 11),
          ),
          if (!isReady && cardError != null && cardError.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              cardError,
              style: AppTypography.label(
                isDark,
                size: 11,
                weight: FontWeight.w600,
                color: errColor,
              ),
            ),
          ],
          const SizedBox(height: 10),
          if (card['isConfirmed'] == true) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: successColor.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: successColor.withValues(alpha: 0.35)),
              ),
              child: Row(
                children: [
                  Icon(Icons.check_circle_rounded, size: 16, color: successColor),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Logged to Sheets Ledger',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.label(
                        isDark,
                        size: 12,
                        weight: FontWeight.w700,
                        color: successColor,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ] else ...[
            Row(
              children: [
                if (isReady) ...[
                  Expanded(
                    child: TelegramBouncyButton(
                      height: 38,
                      borderRadius: 999,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      backgroundColor: isExecuting
                          ? AppColors.primaryGlow
                          : AppColors.primary(isDark),
                      isLoading: isExecuting,
                      onPressed: isExecuting
                          ? null
                          : () => _executePreparedDeduction(card),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (isExecuting) ...[
                            const SizedBox(
                              width: 13,
                              height: 13,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  Colors.white,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Logging...',
                              style: AppTypography.label(
                                isDark,
                                size: 12,
                                weight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ] else ...[
                            const Icon(
                              Icons.cloud_upload_outlined,
                              size: 14,
                              color: Colors.white,
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  'Confirm & Log',
                                  maxLines: 1,
                                  style: AppTypography.label(
                                    isDark,
                                    size: 12,
                                    weight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: OutlinedButton(
                    onPressed: isExecuting
                        ? null
                        : () => _showEditCardSheet(card, batchCards: batchCards),
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(color: AppColors.glassRimSoft(isDark)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(999),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 8,
                      ),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        isReady ? 'Edit' : 'Edit & Fix',
                        maxLines: 1,
                        style: AppTypography.label(
                          isDark,
                          size: 11,
                          weight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _showEditCardSheet(
    Map<String, dynamic> card, {
    List<Map<String, dynamic>>? batchCards,
  }) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final res = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => EditDeductionSheet(
        card: card,
        batchCards: batchCards,
        aiService: _aiService,
      ),
    );

    if (!mounted || res == null) return;
    final prep = res['prep'] as Map<String, dynamic>?;
    if (prep == null) return;

    setState(() {
      card['readyToLog'] = true;
      card['productName'] = prep['productName'];
      card['batchId'] = prep['batchId'];
      card['quantityDeducted'] = prep['quantityDeducted'];
      card['currentStock'] = prep['currentStock'];
      card['notes'] = prep['notes'] ?? '';
      card['idempotencyKey'] = prep['idempotencyKey'];
      card.remove('error');
    });
    _aiService.recordEpisode(
      'slip_edit',
      'Edited slip card to ${prep['productName']} (${prep['batchId']}, -${prep['quantityDeducted']} labels).',
    );
    _aiService.persistHistory();

    if (res['logNow'] == true && card['readyToLog'] == true) {
      await _executePreparedDeduction(card);
    }
  }

  Widget _buildBatchActionCards(List<Map<String, dynamic>> cards, bool isDark) {
    final readyCards = cards.where((c) => c['readyToLog'] != false).toList();
    final allConfirmed =
        cards.isNotEmpty && cards.every((c) => c['isConfirmed'] == true);
    final anyExecuting = cards.any(
      (c) => _executingCardIds.contains(identityHashCode(c)),
    );
    final unconfirmedCount = readyCards
        .where((c) => c['isConfirmed'] != true)
        .length;
    final flaggedCount = cards.where((c) => c['readyToLog'] == false).length;
    final errColor = AppColors.errorTone(isDark);
    final successColor = AppColors.successTone(isDark);

    return QuantixSurfaceCard(
      padding: const EdgeInsets.all(14),
      borderRadius: 24,
      enableBlur: true,
      customBorderColor: AppColors.primary(isDark).withValues(alpha: 0.45),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.document_scanner_rounded,
                      size: 15,
                      color: AppColors.primary(isDark),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'SCANNED SLIP (${cards.length})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.label(
                          isDark,
                          size: 11,
                          weight: FontWeight.w800,
                          color: AppColors.primary(isDark),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (!allConfirmed && unconfirmedCount > 0)
                TelegramBouncyButton(
                  height: 34,
                  borderRadius: 999,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  backgroundColor: AppColors.primary(isDark),
                  isLoading: anyExecuting,
                  onPressed: anyExecuting
                      ? null
                      : () => _executeBatchDeduction(cards),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.done_all_rounded,
                        size: 13,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 4),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          flaggedCount > 0
                              ? 'Confirm Ready ($unconfirmedCount)'
                              : 'Confirm All ($unconfirmedCount)',
                          maxLines: 1,
                          style: AppTypography.label(
                            isDark,
                            size: 11,
                            weight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              else if (allConfirmed)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: successColor.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.check_circle_rounded,
                        size: 12,
                        color: successColor,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'All Logged',
                        style: AppTypography.label(
                          isDark,
                          size: 10,
                          weight: FontWeight.w700,
                          color: successColor,
                        ),
                      ),
                    ],
                  ),
                )
              else if (flaggedCount > 0)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: errColor.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        size: 12,
                        color: errColor,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '$flaggedCount Needs Review',
                        style: AppTypography.label(
                          isDark,
                          size: 10,
                          weight: FontWeight.w700,
                          color: errColor,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          ...cards.map(
            (card) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _buildActionCard(card, isDark, batchCards: cards),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInputBar(bool isDark) {
    final hasPayload =
        _inputController.text.trim().isNotEmpty || _selectedImageBytes != null;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return AnimatedPadding(
      duration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      padding: EdgeInsets.fromLTRB(
        12,
        6,
        12,
        10 + widget.bottomOverlayInset,
      ),
      child: SafeArea(
        top: false,
        bottom: widget.bottomOverlayInset == 0,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_selectedImageBytes != null) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: QuantixGlassContainer(
                  borderRadius: 22,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  rimColor: AppColors.primary(isDark).withValues(alpha: 0.45),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.memory(
                          _selectedImageBytes!,
                          width: 36,
                          height: 36,
                          fit: BoxFit.cover,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _selectedImageName ?? 'Deduction Slip Attached',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.label(
                                isDark,
                                size: 11.5,
                                weight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              'Ready to analyze & extract deductions',
                              style: AppTypography.label(
                                isDark,
                                size: 10,
                                color: AppColors.primary(isDark),
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => setState(() {
                          _selectedImageBytes = null;
                          _selectedImageName = null;
                        }),
                        icon: const Icon(Icons.close_rounded, size: 18),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        color: AppColors.textSecondary(isDark),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            QuantixGlassContainer(
              borderRadius: 24,
              enableElasticity: false,
              padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
              tintColor: AppColors.primary(isDark).withValues(
                alpha: isDark ? (hasPayload ? 0.11 : 0.06) : 0.04,
              ),
              rimColor: (isDark
                      ? const Color(0xFF8B7CFF)
                      : AppColors.primaryLight)
                  .withValues(alpha: hasPayload ? 0.85 : (isDark ? 0.48 : 0.36)),
              shadows: [
                BoxShadow(
                  color: AppColors.primary(isDark).withValues(
                    alpha: isDark ? (hasPayload ? 0.24 : 0.16) : 0.09,
                  ),
                  blurRadius: 24,
                  offset: const Offset(0, 6),
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.42 : 0.08),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: _inputController,
                    focusNode: _inputFocusNode,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    onEditingComplete: () {},
                    onSubmitted: (_) => _submitMessage(),
                    style: AppTypography.body(isDark, size: 14),
                    decoration: InputDecoration(
                      hintText: _selectedImageBytes != null
                          ? 'Add a note to slip...'
                          : 'Ask Sai about stock, or attach a deduction slip...',
                      hintStyle: AppTypography.body(
                        isDark,
                        size: 14,
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.56)
                            : AppColors.textTertiary(false),
                      ),
                      isDense: true,
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 2,
                        vertical: 6,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      _buildComposerOrbButton(
                        isDark: isDark,
                        semanticsLabel: _isAttachmentTrayOpen
                            ? 'Close attachments'
                            : 'Attach image',
                        isActive: _isAttachmentTrayOpen,
                        onTap: _toggleAttachmentTray,
                        child: AnimatedRotation(
                          turns: _isAttachmentTrayOpen ? 0.125 : 0.0,
                          duration: reduceMotion
                              ? Duration.zero
                              : const Duration(milliseconds: 220),
                          curve: Curves.easeOutBack,
                          child: Icon(
                            Icons.add_rounded,
                            size: 20,
                            color: _isAttachmentTrayOpen
                                ? AppColors.primary(isDark)
                                : AppColors.textPrimary(isDark),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Semantics(
                        button: true,
                        enabled: !_isLoading,
                        label: _isLoading ? 'Sending message' : 'Send message',
                        child: InkWell(
                          onTap: _isLoading ? null : () => _submitMessage(),
                          borderRadius: BorderRadius.circular(999),
                          child: SizedBox(
                            width: 44,
                            height: 44,
                            child: Center(
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 200),
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: _isLoading
                                        ? [
                                            AppColors.glassControlFill(isDark),
                                            AppColors.glassControlFill(isDark),
                                          ]
                                        : [
                                            (isDark
                                                    ? const Color(0xFF9074FF)
                                                    : AppColors.primaryLight)
                                                .withValues(
                                              alpha: hasPayload ? 1.0 : 0.88,
                                            ),
                                            (isDark
                                                    ? const Color(0xFF6B4BFF)
                                                    : const Color(0xFF4F46E5))
                                                .withValues(
                                              alpha: hasPayload ? 1.0 : 0.90,
                                            ),
                                            const Color(0xFF4F38E2).withValues(
                                              alpha: hasPayload ? 1.0 : 0.92,
                                            ),
                                          ],
                                  ),
                                  border: Border.all(
                                    color: _isLoading
                                        ? AppColors.glassRimSoft(isDark)
                                        : Colors.white.withValues(
                                            alpha: hasPayload ? 0.45 : 0.28,
                                          ),
                                  ),
                                  boxShadow: _isLoading
                                      ? null
                                      : [
                                          BoxShadow(
                                            color: const Color(0xFF7C3AED)
                                                .withValues(
                                              alpha: hasPayload ? 0.52 : 0.28,
                                            ),
                                            blurRadius: hasPayload ? 16 : 10,
                                            offset: const Offset(0, 3),
                                          ),
                                        ],
                                ),
                                child: Center(
                                  child: _isLoading
                                      ? SizedBox(
                                          width: 15,
                                          height: 15,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            valueColor:
                                                AlwaysStoppedAnimation<Color>(
                                              AppColors.primary(isDark),
                                            ),
                                          ),
                                        )
                                      : const Icon(
                                          Icons.arrow_upward_rounded,
                                          size: 19,
                                          color: Colors.white,
                                        ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            AnimatedCrossFade(
              firstChild: const SizedBox(width: double.infinity, height: 0),
              secondChild: Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: _buildDeepSeekAttachTile(
                        icon: Icons.camera_alt_outlined,
                        label: 'Camera',
                        isDark: isDark,
                        onTap: () {
                          setState(() => _isAttachmentTrayOpen = false);
                          _pickImage(ImageSource.camera);
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _buildDeepSeekAttachTile(
                        icon: Icons.photo_outlined,
                        label: 'Photo',
                        isDark: isDark,
                        onTap: () {
                          setState(() => _isAttachmentTrayOpen = false);
                          _pickImage(ImageSource.gallery);
                        },
                      ),
                    ),
                  ],
                ),
              ),
              crossFadeState: _isAttachmentTrayOpen
                  ? CrossFadeState.showSecond
                  : CrossFadeState.showFirst,
              duration: reduceMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 240),
              sizeCurve: Curves.easeOutCubic,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildComposerOrbButton({
    required bool isDark,
    required String semanticsLabel,
    required VoidCallback onTap,
    required Widget child,
    bool isActive = false,
  }) {
    return Semantics(
      button: true,
      label: semanticsLabel,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: isActive
                    ? AppColors.primary(isDark).withValues(
                        alpha: isDark ? 0.26 : 0.16,
                      )
                    : AppColors.glassControlFill(isDark),
                shape: BoxShape.circle,
                border: Border.all(
                  color: isActive
                      ? AppColors.primary(isDark).withValues(alpha: 0.70)
                      : Colors.white.withValues(alpha: isDark ? 0.20 : 0.88),
                ),
              ),
              child: Center(child: child),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDeepSeekAttachTile({
    required IconData icon,
    required String label,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      borderRadius: BorderRadius.circular(24),
      child: QuantixGlassContainer(
        borderRadius: 24,
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: AppColors.glassControlFill(isDark),
                shape: BoxShape.circle,
                border: Border.all(
                  color: AppColors.glassRim(isDark).withValues(
                    alpha: isDark ? 0.24 : 0.92,
                  ),
                ),
              ),
              child: Icon(icon, size: 20, color: AppColors.textPrimary(isDark)),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              style: AppTypography.label(
                isDark,
                size: 12.5,
                weight: FontWeight.w600,
                color: AppColors.textPrimary(isDark),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
