import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';

import '../models/product_model.dart';
import '../services/ai_agent_service.dart';
import '../services/google_sheets_service.dart';
import '../theme/app_theme.dart';
import '../utils/image_picker_helper.dart';
import '../widgets/ai_provider_options.dart';
import '../widgets/product_search_dialog.dart';
import '../widgets/telegram_widgets.dart';
import '../widgets/quantix_ui.dart';

/// Full-Page AI Chat Screen for Sai AI Assistant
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
  final Set<String> _expandedThinking = {};
  final Set<String> _revealedMessageIds = {};
  final Set<String> _enteredBubbleIds = {};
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

  // Voice recording & playback state
  bool _isRecordingVoice = false;
  int _recordingSeconds = 0;
  Timer? _recordingTimer;
  String? _playingVoiceId;
  int _playbackRemaining = 0;
  Timer? _playbackTimer;

  @override
  void initState() {
    super.initState();
    _aiService.init();
    for (final m in _aiService.messages) {
      _revealedMessageIds.add(m.id);
      _enteredBubbleIds.add(m.id);
    }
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

  void _requestInputFocus() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.isActive && !_isRecordingVoice) {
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
    _recordingTimer?.cancel();
    _playbackTimer?.cancel();
    _scrollController.removeListener(_handleScroll);
    _edgeFadeNotifier.dispose();
    _inputFocusNode.dispose();
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _startNewConversation() {
    _aiService.clearHistory();
    _aiService.clearOperationalMemory();
    _revealedMessageIds.clear();
    _enteredBubbleIds.clear();
    _expandedToolCalls.clear();
    _expandedThinking.clear();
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

  void _startVoiceRecording() {
    HapticFeedback.heavyImpact();
    setState(() {
      _isRecordingVoice = true;
      _recordingSeconds = 0;
    });
    _recordingTimer?.cancel();
    _recordingTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (mounted) setState(() => _recordingSeconds++);
    });
  }

  void _cancelVoiceRecording() {
    HapticFeedback.lightImpact();
    _recordingTimer?.cancel();
    setState(() {
      _isRecordingVoice = false;
      _recordingSeconds = 0;
    });
  }

  Future<void> _sendVoiceRecording() async {
    HapticFeedback.mediumImpact();
    _recordingTimer?.cancel();
    final duration = _recordingSeconds;
    setState(() {
      _isRecordingVoice = false;
      _recordingSeconds = 0;
      _isLoading = true;
    });
    _scrollToBottom();

    try {
      final typed = _inputController.text.trim();
      _inputController.clear();
      await _aiService.sendMessage(
        typed.isNotEmpty ? typed : 'Record deduction from voice instructions',
        isVoice: true,
        audioDurationSeconds: duration > 0 ? duration : 3,
      );
    } catch (e) {
      debugPrint('Voice message send error: $e');
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
        _scrollToBottom();
      }
    }
  }

  void _togglePlayVoice(String msgId, int durationSec) {
    HapticFeedback.selectionClick();
    if (_playingVoiceId == msgId) {
      _playbackTimer?.cancel();
      setState(() {
        _playingVoiceId = null;
        _playbackRemaining = 0;
      });
      return;
    }

    _playbackTimer?.cancel();
    setState(() {
      _playingVoiceId = msgId;
      _playbackRemaining = durationSec > 0 ? durationSec : 3;
    });

    _playbackTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_playbackRemaining <= 1) {
        t.cancel();
        setState(() {
          _playingVoiceId = null;
          _playbackRemaining = 0;
        });
      } else {
        setState(() => _playbackRemaining--);
      }
    });
  }

  void _showMemoriesSheet(bool isDark) {
    HapticFeedback.selectionClick();
    final keyCtrl = TextEditingController();
    final valCtrl = TextEditingController();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final memories = _aiService.getMemories();
          return Container(
            margin: EdgeInsets.only(
              bottom: MediaQuery.of(ctx).viewInsets.bottom,
            ),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
            decoration: BoxDecoration(
              color: AppColors.surface(isDark),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(22),
              ),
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
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: AppColors.border(isDark),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Row(
                  children: [
                    Icon(
                      Icons.psychology_rounded,
                      size: 20,
                      color: AppColors.primary(isDark),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Saved Memories & Preferences',
                      style: GoogleFonts.inter(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary(isDark),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Sai remembers these non-sensitive preferences across sessions. You can delete or add memories at any time.',
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    color: AppColors.textSecondary(isDark),
                  ),
                ),
                const SizedBox(height: 12),
                if (memories.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Center(
                      child: Text(
                        'No memories saved yet.',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: AppColors.textTertiary(isDark),
                        ),
                      ),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 180),
                    child: QuantixScrollEdgeFade(
                      axis: Axis.vertical,
                      fadeExtent: 10.0,
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: memories.length,
                        separatorBuilder: (context, index) =>
                            const SizedBox(height: 6),
                        itemBuilder: (ctx, i) {
                          final m = memories[i];
                          final k = m['key']?.toString() ?? '';
                          final v = m['value']?.toString() ?? '';
                          return Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceNested(isDark),
                              borderRadius: BorderRadius.circular(8),
                              border:
                                  Border.all(color: AppColors.border(isDark)),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text.rich(
                                    TextSpan(
                                      children: [
                                        TextSpan(
                                          text: '$k: ',
                                          style: GoogleFonts.inter(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.textPrimary(isDark),
                                          ),
                                        ),
                                        TextSpan(
                                          text: v,
                                          style: GoogleFonts.inter(
                                            fontSize: 12,
                                            color: AppColors.textSecondary(
                                              isDark,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(
                                    Icons.delete_outline_rounded,
                                    size: 16,
                                    color: AppColors.error,
                                  ),
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(),
                                  onPressed: () async {
                                    await _aiService.deleteMemory(k);
                                    setSheetState(() {});
                                    setState(() {});
                                  },
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: keyCtrl,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: AppColors.textPrimary(isDark),
                        ),
                        decoration: InputDecoration(
                          hintText: 'Key (e.g. role)',
                          hintStyle: GoogleFonts.inter(
                            fontSize: 11,
                            color: AppColors.textTertiary(isDark),
                          ),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      flex: 3,
                      child: TextField(
                        controller: valCtrl,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: AppColors.textPrimary(isDark),
                        ),
                        decoration: InputDecoration(
                          hintText: 'Value (e.g. Pharmacist)',
                          hintStyle: GoogleFonts.inter(
                            fontSize: 11,
                            color: AppColors.textTertiary(isDark),
                          ),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    TelegramBouncyButton(
                      height: 34,
                      borderRadius: 8,
                      backgroundColor: AppColors.primary(isDark),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      onPressed: () async {
                        if (keyCtrl.text.trim().isNotEmpty &&
                            valCtrl.text.trim().isNotEmpty) {
                          await _aiService.saveMemory(
                            keyCtrl.text.trim(),
                            valCtrl.text.trim(),
                          );
                          keyCtrl.clear();
                          valCtrl.clear();
                          setSheetState(() {});
                          setState(() {});
                        }
                      },
                      child: Text(
                        'Add',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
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
    if (card['isExecuting'] == true || card['isConfirmed'] == true) return;

    setState(() {
      card['isExecuting'] = true;
    });

    HapticFeedback.lightImpact();
    final productName = card['productName']?.toString() ?? '';
    final batchId = card['batchId']?.toString() ?? '';
    final qty = int.tryParse(card['quantityDeducted']?.toString() ?? '0') ?? 0;
    final notes = card['notes']?.toString() ?? '';

    try {
      final result = await GoogleSheetsService().recordDeduction(
        batchId: batchId,
        productName: productName,
        quantityDeducted: qty,
        operatorNotes: notes,
      );

      if (!mounted) return;

      if (result['success'] == true) {
        setState(() {
          card['isExecuting'] = false;
          card['isConfirmed'] = true;
        });
        _aiService.recordEpisode(
          'deduction',
          'Deducted $qty labels from batch $batchId for $productName.',
        );
        _aiService.persistHistory();

        final syncNote = result['synced'] == true
            ? 'Synced directly to cloud ledger (Date & Balance auto-updated by Sheet)'
            : 'Stored in offline queue (ready to sync)';

        _aiService.addMessage(
          AiChatMessage(
            id: 'conf_${DateTime.now().millisecondsSinceEpoch}',
            text:
                'Done — $qty labels deducted from batch $batchId for **$productName**.\n\n'
                '• **Status**: $syncNote',
            isUser: false,
            sources: [
              const AiSource(
                title: 'Batch Deduction Log',
                type: 'sheet',
                reference: 'Google Sheet (GID 975697915)',
                snippet: 'Appended deduction record with verified batch and quantity.',
              ),
              const AiSource(
                title: 'Label Inventory Tracker',
                type: 'catalog',
                reference: 'Google Sheet (GID 0)',
                snippet: 'Verified running SKU stock balance.',
              ),
            ],
          ),
        );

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
        setState(() {
          card['isExecuting'] = false;
        });
        TelegramToast.show(
          context,
          message: result['message'] ?? 'Failed to log deduction',
          isSuccess: false,
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          card['isExecuting'] = false;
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
              'Please resolve the $flaggedCount flagged item(s) using Edit in Form first.',
          isSuccess: false,
        );
      }
      return;
    }

    setState(() {
      for (final c in unconfirmed) {
        c['isExecuting'] = true;
      }
    });

    HapticFeedback.mediumImpact();
    int successCount = 0;
    int syncedCount = 0;
    final List<String> confirmedSummary = [];
    final List<String> failedSummary = [];

    for (final card in unconfirmed) {
      final productName = card['productName']?.toString() ?? '';
      final batchId = card['batchId']?.toString() ?? '';
      final qty =
          int.tryParse(card['quantityDeducted']?.toString() ?? '0') ?? 0;
      final notes = card['notes']?.toString() ?? '';

      try {
        final result = await GoogleSheetsService().recordDeduction(
          batchId: batchId,
          productName: productName,
          quantityDeducted: qty,
          operatorNotes: notes,
        );

        if (result['success'] == true) {
          successCount++;
          if (result['synced'] == true) syncedCount++;
          card['isConfirmed'] = true;
          confirmedSummary.add('• **$productName** (`$batchId`): -$qty units');
        } else {
          final err = result['message']?.toString() ?? 'Validation failed';
          card['error'] = err;
          card['readyToLog'] = false;
          failedSummary.add('• **$productName** (`$batchId`): $err');
        }
      } catch (e) {
        debugPrint('Batch deduction error for $productName: $e');
        failedSummary.add('• **$productName** (`$batchId`): $e');
      } finally {
        card['isExecuting'] = false;
      }
    }

    if (!mounted) return;
    _aiService.persistHistory();
    setState(() {});

    if (successCount > 0) {
      _aiService.recordEpisode(
        'batch_deduction',
        'Confirmed $successCount batch deduction(s) ($syncedCount synced, ${flaggedCount + failedSummary.length} flagged/failed).',
      );
      final allSynced = syncedCount == successCount;
      final skippedNote = (flaggedCount > 0 || failedSummary.isNotEmpty)
          ? '\n\n⚠️ **Needs Review**: ${flaggedCount + failedSummary.length} item(s) were not deducted and require manual verification.'
          : '';
      _aiService.addMessage(
        AiChatMessage(
          id: 'batch_conf_${DateTime.now().millisecondsSinceEpoch}',
          text:
              '✅ **Batch Deductions Confirmed ($successCount items)!**\n\n'
              '${confirmedSummary.join('\n')}\n\n'
              '• **Sync Status**: ${allSynced ? 'Synced directly to Google Sheets.' : 'Warning: Google Sheet not connected — saved offline only.'}$skippedNote',
          isUser: false,
          sources: [
            const AiSource(
              title: 'Multimodal Vision OCR',
              type: 'vision',
              reference: 'Paper Slip / Screenshot OCR',
              snippet: 'Extracted multiple row deductions with batch numbers and quantities.',
            ),
            const AiSource(
              title: 'Google Sheets Deductions Log',
              type: 'sheet',
              reference: 'Tab: Deductions Ledger',
              snippet: 'Appended batch entries to cloud ledger.',
            ),
          ],
        ),
      );

      HapticFeedback.heavyImpact();
      TelegramToast.show(
        context,
        message: allSynced
            ? 'Successfully logged $successCount deductions to Google Sheets!'
            : 'Warning: Sheet not connected — $successCount deductions saved offline only',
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

  void _showApiKeyDialog() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: AppColors.surface(isDark),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: AppColors.border(isDark)),
        ),
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.tune_rounded,
                      size: 20,
                      color: AppColors.primary(isDark),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'AI Provider & Key',
                        style: GoogleFonts.inter(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary(isDark),
                        ),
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
    );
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
            return _buildLoadingBubble(isDark);
          }
          final msg = _aiService.messages[index];
          final shouldAnimateEntrance = !_enteredBubbleIds.contains(msg.id);
          _enteredBubbleIds.add(msg.id);

          return _ChatBubbleEntrance(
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
        : _FullChatScrollMask(
            edgeNotifier: _edgeFadeNotifier,
            isStandalone: isStandalone,
            topOverlayInset: widget.topOverlayInset,
            composerReserve: composerReserve,
            reduceMotion: reduceMotion,
            child: listView,
          );

    final mainStack = Stack(
      children: [
        // Full-bleed message stream scrolling behind top glass pills & floating composer
        Positioned.fill(child: listBody),
        // Floating Scroll-to-Bottom Glass Orb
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
        // Floating Liquid Glass Composer + Attachment Tray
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
                ExcludeSemantics(child: _EmptyChatHeroOrb(isDark: isDark)),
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
          // Back button when pushed as a route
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
          // Agent Avatar with Radiant Gradient & Glow
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              gradient: AppColors.primaryGradient(isDark),
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: AppColors.primary(isDark).withValues(alpha: 0.35),
                  blurRadius: 10,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: const Center(
              child: QuantixVectorIcon(
                kind: QuantixIconKind.spark,
                color: Colors.white,
                size: 18,
                filled: true,
              ),
            ),
          ),
          const SizedBox(width: 10),
          // Title & Status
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
            onPressed: () => _showMemoriesSheet(isDark),
          ),
          // Actions Menu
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
                _showApiKeyDialog();
              } else if (value == 'clear') {
                setState(() => _aiService.clearHistory());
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
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: AppColors.textPrimary(isDark),
                      ),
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
                      color: AppColors.textPrimary(isDark),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'AI Provider & Key',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: AppColors.textPrimary(isDark),
                      ),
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
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (msg.isVoiceMessage) ...[
                        _buildVoiceMessageBubble(msg, isDark, isUser: true),
                        const SizedBox(height: 4),
                      ],
                      Text(
                        msg.text,
                        style: GoogleFonts.inter(
                          fontSize: 14.5,
                          color: AppColors.textPrimary(isDark),
                          height: 1.45,
                        ),
                      ),
                    ],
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
            // 1. Inline DeepSeek-style Thinking / Reasoning Accordion
            if (msg.thinking != null && msg.thinking!.isNotEmpty) ...[
              _buildThinkingSection(msg, isDark),
            ],

            // 2. Inline Borderless Tool Calls
            if (msg.toolCalls.isNotEmpty || msg.toolName != null) ...[
              _buildToolCallsSection(msg, isDark),
            ],

            // 3. Main Message Text directly on canvas
            if (msg.isVoiceMessage) ...[
              _buildVoiceMessageBubble(msg, isDark, isUser: false),
              const SizedBox(height: 6),
            ],
            _StreamingAiText(
              key: ValueKey('stream_${msg.id}'),
              text: msg.text,
              alreadyRevealed: _revealedMessageIds.contains(msg.id),
              style: GoogleFonts.inter(
                fontSize: 14.5,
                color: AppColors.textPrimary(isDark),
                height: 1.55,
              ),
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

            // Render interactive action cards immediately so confirm/edit needs zero wait
            if (msg.actionCard != null) ...[
              const SizedBox(height: 12),
              _buildActionCard(msg.actionCard!, isDark),
            ],
            if (msg.actionCards != null && msg.actionCards!.isNotEmpty) ...[
              const SizedBox(height: 12),
              _buildBatchActionCards(msg.actionCards!, isDark),
            ],

            // 4. Sources & minimal icon toolbar fade in cleanly once text finishes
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

  // -------------------------------------------------------------
  // React Bits Pro AI Chat 1: Thinking / Reasoning Step
  // -------------------------------------------------------------
  Widget _buildThinkingSection(AiChatMessage msg, bool isDark) {
    if (msg.thinking == null || msg.thinking!.isEmpty) {
      return const SizedBox.shrink();
    }

    final isExpanded = _expandedThinking.contains(msg.id);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final secondsVal = msg.thinkingDurationMs != null
        ? (msg.thinkingDurationMs! / 1000).round().clamp(1, 999)
        : 1;
    final durationText = '$secondsVal seconds';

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
                  _expandedThinking.remove(msg.id);
                } else {
                  _expandedThinking.add(msg.id);
                }
              });
            },
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Thought for $durationText',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textSecondary(isDark),
                    ),
                  ),
                  const SizedBox(width: 4),
                  AnimatedRotation(
                    turns: isExpanded ? 0.25 : 0.0,
                    duration: reduceMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 200),
                    child: Icon(
                      Icons.chevron_right_rounded,
                      size: 16,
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
              margin: const EdgeInsets.only(top: 4, left: 2),
              padding: const EdgeInsets.only(left: 12, top: 2, bottom: 4),
              decoration: BoxDecoration(
                border: Border(
                  left: BorderSide(color: AppColors.border(isDark), width: 2),
                ),
              ),
              child: Text(
                msg.thinking!,
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  color: AppColors.textSecondary(isDark),
                  height: 1.5,
                ),
              ),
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

  // -------------------------------------------------------------
  // React Bits Pro AI Chat 1: Structured Tool Calls Block
  // -------------------------------------------------------------
  Widget _buildToolCallsSection(AiChatMessage msg, bool isDark) {
    if (msg.toolCalls.isEmpty && msg.toolName == null) {
      return const SizedBox.shrink();
    }

    final calls = msg.toolCalls.isNotEmpty
        ? msg.toolCalls
        : [
            AiToolCall(
              id: 'call_0',
              name: msg.toolName ?? 'tool',
              arguments: msg.toolArgs ?? {},
              result: msg.toolResult,
              status: msg.isError ? 'failed' : 'completed',
            ),
          ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: calls.map((call) {
        final key = '${msg.id}_${call.id}';
        final isExpanded = _expandedToolCalls.contains(key);

        final isCompleted = call.status == 'completed';
        final isFailed = call.status == 'failed';
        final statusColor = isCompleted
            ? AppColors.success
            : (isFailed ? AppColors.error : AppColors.primary(isDark));
        final statusIcon = isCompleted
            ? Icons.check_circle_rounded
            : (isFailed ? Icons.error_outline_rounded : Icons.sync_rounded);

        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Borderless DeepSeek-style inline tool disclosure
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
                          style: GoogleFonts.jetBrainsMono(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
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

              // Expanded Details beside vertical left rail (no heavy box)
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
                            style: GoogleFonts.inter(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.6,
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
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 10.5,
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
                              style: GoogleFonts.inter(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.6,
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
                                style: GoogleFonts.jetBrainsMono(
                                  fontSize: 10.5,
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

  // -------------------------------------------------------------
  // React Bits Pro AI Chat 1: Sources & Citations Section
  // -------------------------------------------------------------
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
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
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

  // -------------------------------------------------------------
  // React Bits Pro AI Chat 1: Citation Details Modal
  // -------------------------------------------------------------
  void _showSourceDetailsSheet(AiSource source, bool isDark) {
    HapticFeedback.lightImpact();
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
                            style: GoogleFonts.inter(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary(isDark),
                            ),
                          ),
                          Text(
                            'Verified Citation Source',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              color: AppColors.primary(isDark),
                              fontWeight: FontWeight.w600,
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
                        color: AppColors.success.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.check_circle_rounded,
                            size: 10,
                            color: AppColors.success,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'Live Synced',
                            style: GoogleFonts.inter(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.success,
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
                        style: GoogleFonts.inter(
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.5,
                          color: AppColors.textTertiary(isDark),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        source.reference,
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary(isDark),
                        ),
                      ),
                      if (source.snippet.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(
                          'DATA PREVIEW & EVIDENCE',
                          style: GoogleFonts.inter(
                            fontSize: 9,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.5,
                            color: AppColors.textTertiary(isDark),
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          source.snippet,
                          style: GoogleFonts.inter(
                            fontSize: 12,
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
                      style: GoogleFonts.inter(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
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

  // -------------------------------------------------------------
  // React Bits Pro AI Chat 1: Message Actions Toolbar
  // -------------------------------------------------------------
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
                        ? AppColors.error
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
            style: GoogleFonts.inter(
              fontSize: 10.5,
              fontWeight: FontWeight.w500,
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
    bool isCompact = false,
    List<Map<String, dynamic>>? batchCards,
  }) {
    final isReady = card['readyToLog'] != false;
    final cardError = card['error']?.toString();
    final borderColor = isReady
        ? AppColors.primary(isDark).withValues(alpha: 0.4)
        : AppColors.error.withValues(alpha: 0.5);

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
                  style: GoogleFonts.inter(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: isReady
                        ? AppColors.primary(isDark)
                        : AppColors.error,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.error.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '-${card['quantityDeducted']} units',
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: AppColors.error,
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
            style: GoogleFonts.inter(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary(isDark),
            ),
          ),
          Text(
            card['currentStock'] != null
                ? 'Batch: ${card['batchId']} • Stock: ${card['currentStock']} units'
                : 'Batch: ${card['batchId']}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              fontSize: 11,
              color: AppColors.textSecondary(isDark),
            ),
          ),
          if (!isReady && cardError != null && cardError.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              cardError,
              style: GoogleFonts.inter(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: AppColors.error,
              ),
            ),
          ],
          const SizedBox(height: 10),
          if (card['isConfirmed'] == true) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.success.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: AppColors.success.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.check_circle_rounded,
                    size: 16,
                    color: AppColors.success,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Logged to Sheets Ledger',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.success,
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
                      backgroundColor: card['isExecuting'] == true
                          ? AppColors.primaryGlow
                          : AppColors.primary(isDark),
                      isLoading: card['isExecuting'] == true,
                      onPressed: card['isExecuting'] == true
                          ? null
                          : () => _executePreparedDeduction(card),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (card['isExecuting'] == true) ...[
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
                              style: GoogleFonts.inter(
                                fontWeight: FontWeight.w700,
                                fontSize: 12,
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
                                  style: GoogleFonts.inter(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12,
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
                    onPressed: card['isExecuting'] == true
                        ? null
                        : () =>
                              _showEditCardSheet(card, batchCards: batchCards),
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
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary(isDark),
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
      builder: (_) => _EditDeductionSheet(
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
      card['projectedRemaining'] = prep['projectedRemaining'];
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
    final anyExecuting = cards.any((c) => c['isExecuting'] == true);
    final unconfirmedCount = readyCards
        .where((c) => c['isConfirmed'] != true)
        .length;
    final flaggedCount = cards.where((c) => c['readyToLog'] == false).length;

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
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: AppColors.primary(isDark),
                          letterSpacing: 0.4,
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
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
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
                    color: AppColors.success.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.check_circle_rounded,
                        size: 12,
                        color: AppColors.success,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'All Logged',
                        style: GoogleFonts.inter(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: AppColors.success,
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
                    color: AppColors.error.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.warning_amber_rounded,
                        size: 12,
                        color: AppColors.error,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '$flaggedCount Needs Review',
                        style: GoogleFonts.inter(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: AppColors.error,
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
              child: _buildActionCard(
                card,
                isDark,
                isCompact: true,
                batchCards: cards,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLoadingBubble(bool isDark) {
    return _GeminiThinkingIndicator(isDark: isDark);
  }

  Widget _buildVoiceMessageBubble(
    AiChatMessage msg,
    bool isDark, {
    required bool isUser,
  }) {
    final isPlaying = _playingVoiceId == msg.id;
    final duration = msg.audioDurationSeconds ?? 3;
    final remaining = isPlaying ? _playbackRemaining : duration;
    final displayTimer = '0:${remaining.toString().padLeft(2, '0')}';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: isUser
            ? Colors.white.withValues(alpha: 0.15)
            : AppColors.surface(isDark),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isUser
              ? Colors.white.withValues(alpha: 0.25)
              : AppColors.border(isDark),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: () => _togglePlayVoice(msg.id, duration),
            borderRadius: BorderRadius.circular(16),
            child: Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: isUser ? Colors.white : AppColors.primary(isDark),
                shape: BoxShape.circle,
              ),
              child: Icon(
                isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                size: 20,
                color: isUser ? AppColors.primary(isDark) : Colors.white,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: List.generate(12, (index) {
              final baseH = 8.0 + ((index * 7 + 3) % 16);
              final h = isPlaying
                  ? (baseH * (1.0 + (index % 3) * 0.3)).clamp(6.0, 24.0)
                  : baseH;
              return Container(
                width: 3,
                height: h,
                margin: const EdgeInsets.symmetric(horizontal: 1.5),
                decoration: BoxDecoration(
                  color: isUser
                      ? (index < (12 * (1 - remaining / duration))
                            ? Colors.white
                            : Colors.white.withValues(alpha: 0.4))
                      : (index < (12 * (1 - remaining / duration))
                            ? AppColors.primary(isDark)
                            : AppColors.textTertiary(isDark)),
                  borderRadius: BorderRadius.circular(2),
                ),
              );
            }),
          ),
          const SizedBox(width: 8),
          Text(
            displayTimer,
            style: GoogleFonts.jetBrainsMono(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: isUser ? Colors.white : AppColors.textSecondary(isDark),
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
                            style: GoogleFonts.inter(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary(isDark),
                            ),
                          ),
                          Text(
                            'Ready to analyze & extract deductions',
                            style: GoogleFonts.inter(
                              fontSize: 10,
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
            if (_isRecordingVoice)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: AppColors.error.withValues(
                    alpha: isDark ? 0.16 : 0.08,
                  ),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: AppColors.error.withValues(alpha: 0.4),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: const BoxDecoration(
                        color: AppColors.error,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '0:${_recordingSeconds.toString().padLeft(2, '0')}',
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: AppColors.error,
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Expanded(child: _VoiceWaveBars()),
                    IconButton(
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        size: 20,
                        color: AppColors.error,
                      ),
                      onPressed: _cancelVoiceRecording,
                      tooltip: 'Cancel recording',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 36,
                        minHeight: 36,
                      ),
                    ),
                    const SizedBox(width: 4),
                    TelegramBouncyButton(
                      height: 36,
                      borderRadius: 18,
                      backgroundColor: AppColors.primary(isDark),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      onPressed: _sendVoiceRecording,
                      child: const Icon(
                        Icons.arrow_upward_rounded,
                        size: 18,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              )
            else
              // Frosted Liquid Glass Rounded Composer Capsule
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
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        color: AppColors.textPrimary(isDark),
                      ),
                      decoration: InputDecoration(
                        hintText: _selectedImageBytes != null
                            ? 'Add a note to slip...'
                            : 'Type a message or hold to speak...',
                        hintStyle: GoogleFonts.inter(
                          fontSize: 14,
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
                      children: [
                        // Frosted Glass Voice Orb (44dp tap zone around 38dp orb)
                        _buildComposerOrbButton(
                          isDark: isDark,
                          semanticsLabel: 'Record voice message',
                          onTap: _startVoiceRecording,
                          child: Icon(
                            Icons.mic_none_rounded,
                            size: 19,
                            color: AppColors.textPrimary(isDark),
                          ),
                        ),
                        const Spacer(),
                        // Rotating + / x Frosted Glass Orb (44dp tap zone around 38dp orb)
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
                        // Radiant Violet Gradient Send Orb (44dp tap zone around 38dp orb)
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
                                              const Color(0xFF4F38E2)
                                                  .withValues(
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

            // DeepSeek-style Inline Animated Attachment Tray (Camera & Photo cards)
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

  /// Frosted 38dp composer circular button centered inside a 44dp touch target.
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

class _EditDeductionSheet extends StatefulWidget {
  final Map<String, dynamic> card;
  final List<Map<String, dynamic>>? batchCards;
  final AiAgentService aiService;

  const _EditDeductionSheet({
    required this.card,
    this.batchCards,
    required this.aiService,
  });

  @override
  State<_EditDeductionSheet> createState() => _EditDeductionSheetState();
}

class _EditDeductionSheetState extends State<_EditDeductionSheet> {
  late final TextEditingController _productCtrl;
  late final TextEditingController _batchCtrl;
  late final TextEditingController _qtyCtrl;
  late final TextEditingController _notesCtrl;
  String? _inlineError;
  bool _isRefreshingCatalog = false;

  @override
  void initState() {
    super.initState();
    _productCtrl = TextEditingController(
      text: widget.card['productName']?.toString() ?? '',
    );
    _batchCtrl = TextEditingController(
      text: widget.card['batchId']?.toString() ?? '',
    );
    _qtyCtrl = TextEditingController(
      text: widget.card['quantityDeducted']?.toString() ?? '',
    );
    _notesCtrl = TextEditingController(
      text: widget.card['notes']?.toString() ?? '',
    );
    if (widget.card['readyToLog'] == false) {
      _inlineError = widget.card['error']?.toString();
    }
  }

  @override
  void dispose() {
    _productCtrl.dispose();
    _batchCtrl.dispose();
    _qtyCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Map<String, dynamic> _validateDraft() {
    final qty = int.tryParse(_qtyCtrl.text.trim()) ?? 0;
    final prep = widget.aiService.prepareDeduction(
      productName: _productCtrl.text.trim(),
      batchId: _batchCtrl.text.trim(),
      quantity: qty,
      notes: _notesCtrl.text.trim(),
      updateState: false,
    );

    if (prep['readyToLog'] == true && widget.batchCards != null) {
      final targetSku = prep['productName']?.toString() ?? '';
      int reservedByOthers = 0;
      for (final other in widget.batchCards!) {
        if (identical(other, widget.card)) continue;
        if (other['isConfirmed'] != true &&
            other['readyToLog'] == true &&
            other['productName'] == targetSku) {
          reservedByOthers +=
              int.tryParse(other['quantityDeducted']?.toString() ?? '0') ?? 0;
        }
      }
      final avail = (prep['currentStock'] as int? ?? 0) - reservedByOthers;
      if (qty > avail) {
        return {
          'readyToLog': false,
          'error':
              'Insufficient stock after pending slip rows: requested $qty, only $avail left for $targetSku.',
        };
      }
      prep['currentStock'] = avail;
      prep['projectedRemaining'] = avail - qty;
    }
    return prep;
  }

  void _submit({required bool logNow}) {
    final prep = _validateDraft();
    if (prep['readyToLog'] != true) {
      setState(() {
        _inlineError =
            prep['error']?.toString() ??
            'Please check product, batch, and quantity.';
      });
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    Navigator.of(context).pop({'prep': prep, 'logNow': logNow});
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(left: 12, right: 12, bottom: bottomInset + 12),
        child: Center(
          heightFactor: 1.0,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Container(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
              decoration: BoxDecoration(
                color: AppColors.surface(isDark),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppColors.border(isDark)),
                boxShadow: AppColors.cardShadow(isDark),
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.edit_note_rounded,
                          color: AppColors.primary(isDark),
                          size: 22,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Edit Deduction Item',
                            style: GoogleFonts.inter(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary(isDark),
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () {
                            FocusManager.instance.primaryFocus?.unfocus();
                            Navigator.of(context).pop();
                          },
                          icon: Icon(
                            Icons.close_rounded,
                            color: AppColors.textSecondary(isDark),
                          ),
                          tooltip: 'Close',
                        ),
                      ],
                    ),
                    if (_inlineError != null && _inlineError!.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.error.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: AppColors.error.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Text(
                          _inlineError!,
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppColors.error,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Text(
                      'Product SKU',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary(isDark),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _productCtrl,
                            style: GoogleFonts.inter(
                              fontSize: 13.5,
                              color: AppColors.textPrimary(isDark),
                            ),
                            decoration: InputDecoration(
                              hintText: 'e.g. TZ - 250 mL',
                              filled: true,
                              fillColor: AppColors.surfaceNested(isDark),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                                borderSide: BorderSide(
                                  color: AppColors.border(isDark),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          onPressed: () async {
                            FocusManager.instance.primaryFocus?.unfocus();
                            final selected = await showDialog<ProductItem>(
                              context: context,
                              builder: (_) => ProductSearchDialog(
                                products: GoogleSheetsService().cachedProducts,
                                selectedProduct: _productCtrl.text.trim(),
                              ),
                            );
                            if (selected != null && mounted) {
                              setState(() {
                                _productCtrl.text = selected.productName;
                                _inlineError = null;
                              });
                            }
                          },
                          icon: const Icon(Icons.search_rounded, size: 16),
                          label: const Text('Pick'),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 44),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        IconButton(
                          tooltip: 'Sync latest SKUs from Google Sheet',
                          onPressed: _isRefreshingCatalog
                              ? null
                              : () async {
                                  setState(() => _isRefreshingCatalog = true);
                                  await GoogleSheetsService().fetchProducts(
                                    forceRefresh: true,
                                  );
                                  if (mounted) {
                                    setState(() {
                                      _isRefreshingCatalog = false;
                                      _inlineError = null;
                                    });
                                  }
                                },
                          icon: _isRefreshingCatalog
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.sync_rounded, size: 18),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Batch ID',
                                style: GoogleFonts.inter(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textSecondary(isDark),
                                ),
                              ),
                              const SizedBox(height: 6),
                              TextField(
                                controller: _batchCtrl,
                                textCapitalization:
                                    TextCapitalization.characters,
                                style: GoogleFonts.inter(
                                  fontSize: 13.5,
                                  color: AppColors.textPrimary(isDark),
                                ),
                                decoration: InputDecoration(
                                  hintText: 'TZ-2603',
                                  filled: true,
                                  fillColor: AppColors.surfaceNested(isDark),
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(10),
                                    borderSide: BorderSide(
                                      color: AppColors.border(isDark),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Quantity',
                                style: GoogleFonts.inter(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textSecondary(isDark),
                                ),
                              ),
                              const SizedBox(height: 6),
                              TextField(
                                controller: _qtyCtrl,
                                keyboardType: TextInputType.number,
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                ],
                                style: GoogleFonts.inter(
                                  fontSize: 13.5,
                                  color: AppColors.textPrimary(isDark),
                                ),
                                decoration: InputDecoration(
                                  hintText: '25',
                                  filled: true,
                                  fillColor: AppColors.surfaceNested(isDark),
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(10),
                                    borderSide: BorderSide(
                                      color: AppColors.border(isDark),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Notes (Optional)',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary(isDark),
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _notesCtrl,
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        color: AppColors.textPrimary(isDark),
                      ),
                      decoration: InputDecoration(
                        hintText: 'Operator notes',
                        filled: true,
                        fillColor: AppColors.surfaceNested(isDark),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(
                            color: AppColors.border(isDark),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => _submit(logNow: false),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 44),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            child: const Text('Save'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ElevatedButton(
                            onPressed: () => _submit(logNow: true),
                            style: ElevatedButton.styleFrom(
                              minimumSize: const Size(0, 44),
                              backgroundColor: AppColors.primary(isDark),
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            child: const Text('Save & Log'),
                          ),
                        ),
                      ],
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
}

/// Gemini / DeepSeek style breathing + orbital thinking indicator with shimmer lines
class _GeminiThinkingIndicator extends StatefulWidget {
  final bool isDark;

  const _GeminiThinkingIndicator({required this.isDark});

  @override
  State<_GeminiThinkingIndicator> createState() =>
      _GeminiThinkingIndicatorState();
}

class _GeminiThinkingIndicatorState extends State<_GeminiThinkingIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Timer _phaseTimer;
  int _phaseIndex = 0;
  int _elapsedTenths = 0;

  static const List<String> _phases = [
    'Thinking...',
    'Checking stock ledger...',
    'Analyzing context...',
    'Composing response...',
  ];

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat();

    _phaseTimer = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (!mounted) return;
      setState(() {
        _elapsedTenths++;
        if (_elapsedTenths % 9 == 0) {
          _phaseIndex = (_phaseIndex + 1) % _phases.length;
        }
      });
    });
  }

  @override
  void dispose() {
    _phaseTimer.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final accent = AppColors.primary(isDark);
    final elapsedSec = (_elapsedTenths * 0.2).toStringAsFixed(1);

    return _ChatBubbleEntrance(
      isUser: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Rotating & breathing Gemini-style sparkle orb
                AnimatedBuilder(
                  animation: _controller,
                  builder: (context, child) {
                    final angle = reduceMotion
                        ? 0.0
                        : _controller.value * 2 * math.pi;
                    final pulse = reduceMotion
                        ? 1.0
                        : 0.92 +
                              0.10 * math.sin(_controller.value * 2 * math.pi);
                    return Transform.scale(
                      scale: pulse,
                      child: Transform.rotate(
                        angle: angle,
                        child: Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: SweepGradient(
                              colors: [
                                accent,
                                const Color(0xFF38BDF8),
                                const Color(0xFFA78BFA),
                                accent,
                              ],
                            ),
                          ),
                          child: Center(
                            child: Container(
                              width: 19,
                              height: 19,
                              decoration: BoxDecoration(
                                color: AppColors.surface(isDark),
                                shape: BoxShape.circle,
                              ),
                              child: Center(
                                child: QuantixVectorIcon(
                                  kind: QuantixIconKind.spark,
                                  size: 11,
                                  color: accent,
                                  filled: true,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 280),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeIn,
                    transitionBuilder: (child, anim) => FadeTransition(
                      opacity: anim,
                      child: SlideTransition(
                        position: Tween<Offset>(
                          begin: const Offset(0, 0.25),
                          end: Offset.zero,
                        ).animate(anim),
                        child: child,
                      ),
                    ),
                    child: Text(
                      _phases[_phaseIndex],
                      key: ValueKey<int>(_phaseIndex),
                      style: AppTypography.label(
                        isDark,
                        size: 12,
                        weight: FontWeight.w600,
                        color: AppColors.textPrimary(isDark),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${elapsedSec}s',
                  style: AppTypography.mono(
                    isDark,
                    size: 10.5,
                    weight: FontWeight.w600,
                    color: AppColors.textTertiary(isDark),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            // ChatGPT / Gemini soft sweeping skeleton bars
            _ShimmerWaveLine(
              controller: _controller,
              widthFraction: 1.0,
              phaseOffset: 0.0,
              isDark: isDark,
              reduceMotion: reduceMotion,
            ),
            const SizedBox(height: 7),
            _ShimmerWaveLine(
              controller: _controller,
              widthFraction: 0.78,
              phaseOffset: 0.22,
              isDark: isDark,
              reduceMotion: reduceMotion,
            ),
            const SizedBox(height: 7),
            _ShimmerWaveLine(
              controller: _controller,
              widthFraction: 0.52,
              phaseOffset: 0.44,
              isDark: isDark,
              reduceMotion: reduceMotion,
            ),
          ],
        ),
      ),
    );
  }
}

class _ShimmerWaveLine extends StatelessWidget {
  final AnimationController controller;
  final double widthFraction;
  final double phaseOffset;
  final bool isDark;
  final bool reduceMotion;

  const _ShimmerWaveLine({
    required this.controller,
    required this.widthFraction,
    required this.phaseOffset,
    required this.isDark,
    required this.reduceMotion,
  });

  @override
  Widget build(BuildContext context) {
    final baseColor = AppColors.surfaceNested(isDark);
    final highlightColor = AppColors.primary(isDark)
        .withValues(alpha: isDark ? 0.24 : 0.16);

    return FractionallySizedBox(
      widthFactor: widthFraction,
      alignment: Alignment.centerLeft,
      child: reduceMotion
          ? Container(
              height: 8,
              decoration: BoxDecoration(
                color: baseColor,
                borderRadius: BorderRadius.circular(4),
              ),
            )
          : AnimatedBuilder(
              animation: controller,
              builder: (context, _) {
                final t = ((controller.value + phaseOffset) % 1.0) * 3.0 - 1.0;
                return Container(
                  height: 8,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(4),
                    gradient: LinearGradient(
                      begin: Alignment(t - 0.8, 0),
                      end: Alignment(t + 0.8, 0),
                      colors: [baseColor, highlightColor, baseColor],
                    ),
                  ),
                );
              },
            ),
    );
  }
}

/// ChatGPT / Gemini / DeepSeek style token-by-token natural text reveal
class _StreamingAiText extends StatefulWidget {
  final String text;
  final bool alreadyRevealed;
  final TextStyle style;
  final Color cursorColor;
  final VoidCallback? onProgress;
  final VoidCallback? onCompleted;

  const _StreamingAiText({
    super.key,
    required this.text,
    required this.alreadyRevealed,
    required this.style,
    required this.cursorColor,
    this.onProgress,
    this.onCompleted,
  });

  @override
  State<_StreamingAiText> createState() => _StreamingAiTextState();
}

class _StreamingAiTextState extends State<_StreamingAiText>
    with SingleTickerProviderStateMixin {
  Timer? _streamTimer;
  late int _visibleLength;
  bool _isStreaming = false;
  late final AnimationController _cursorPulse;

  @override
  void initState() {
    super.initState();
    _cursorPulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );

    if (widget.alreadyRevealed || widget.text.isEmpty) {
      _visibleLength = widget.text.length;
      _isStreaming = false;
    } else {
      _visibleLength = 0;
      _isStreaming = true;
      _cursorPulse.repeat(reverse: true);
      _startStreaming();
    }
  }

  void _startStreaming() {
    final total = widget.text.length;
    // Brisk chunking: finish reveal in <= ~200ms without artificially delaying operator actions
    final stepSize = (total / 14).ceil().clamp(8, 48);

    _streamTimer = Timer.periodic(const Duration(milliseconds: 14), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (MediaQuery.disableAnimationsOf(context)) {
        _finishImmediately();
        return;
      }
      setState(() {
        _visibleLength = (_visibleLength + stepSize).clamp(0, total);
      });
      widget.onProgress?.call();
      if (_visibleLength >= total) {
        _finishImmediately();
      }
    });
  }

  void _finishImmediately() {
    _streamTimer?.cancel();
    _cursorPulse.stop();
    if (!mounted) return;
    setState(() {
      _visibleLength = widget.text.length;
      _isStreaming = false;
    });
    widget.onCompleted?.call();
  }

  @override
  void didUpdateWidget(covariant _StreamingAiText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.alreadyRevealed && _isStreaming) {
      _finishImmediately();
    } else if (oldWidget.text != widget.text) {
      _streamTimer?.cancel();
      if (widget.alreadyRevealed) {
        _visibleLength = widget.text.length;
        _isStreaming = false;
      } else {
        _visibleLength = 0;
        _isStreaming = true;
        _cursorPulse.repeat(reverse: true);
        _startStreaming();
      }
    }
  }

  @override
  void dispose() {
    _streamTimer?.cancel();
    _cursorPulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion && _isStreaming) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _finishImmediately());
    }

    var safeEnd = _visibleLength.clamp(0, widget.text.length);
    if (safeEnd > 0 && safeEnd < widget.text.length) {
      final prevUnit = widget.text.codeUnitAt(safeEnd - 1);
      if (prevUnit >= 0xD800 && prevUnit <= 0xDBFF) {
        safeEnd = (safeEnd + 1).clamp(0, widget.text.length);
      }
    }
    final shownText = widget.text.substring(0, safeEnd);

    return GestureDetector(
      onTap: _isStreaming ? _finishImmediately : null,
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(text: shownText, style: widget.style),
            if (_isStreaming)
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: FadeTransition(
                  opacity: Tween<double>(
                    begin: 0.25,
                    end: 1.0,
                  ).animate(_cursorPulse),
                  child: Container(
                    width: 8,
                    height: 8,
                    margin: const EdgeInsets.only(left: 4),
                    decoration: BoxDecoration(
                      color: widget.cursorColor,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: widget.cursorColor.withValues(alpha: 0.55),
                          blurRadius: 6,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Continuous top & bottom viewport alpha mask across the full chat stream,
/// expanding smoothly as content scrolls under header/composer edges.
class _FullChatScrollMask extends StatelessWidget {
  final ValueNotifier<({bool hasTop, bool hasBottom})> edgeNotifier;
  final bool isStandalone;
  final double topOverlayInset;
  final double composerReserve;
  final bool reduceMotion;
  final Widget child;

  const _FullChatScrollMask({
    required this.edgeNotifier,
    required this.isStandalone,
    required this.topOverlayInset,
    required this.composerReserve,
    required this.reduceMotion,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final animDuration =
        reduceMotion ? Duration.zero : const Duration(milliseconds: 200);

    return LayoutBuilder(
      builder: (context, constraints) {
        final h = math.max(constraints.maxHeight, 120.0);

        return ValueListenableBuilder<({bool hasTop, bool hasBottom})>(
          valueListenable: edgeNotifier,
          child: child,
          builder: (context, edges, listChild) {
            return TweenAnimationBuilder<double>(
              tween: Tween<double>(end: edges.hasTop ? 1.0 : 0.0),
              duration: animDuration,
              curve: Curves.easeOutCubic,
              child: listChild,
              builder: (context, topAmount, innerChild) {
                return TweenAnimationBuilder<double>(
                  tween: Tween<double>(end: edges.hasBottom ? 1.0 : 0.0),
                  duration: animDuration,
                  curve: Curves.easeOutCubic,
                  child: innerChild,
                  builder: (context, bottomAmount, maskedChild) {
                    final topStartPx =
                        isStandalone ? 0.0 : (topOverlayInset * 0.18);
                    final topMidPx = topStartPx +
                        (isStandalone ? 14.0 : 28.0) +
                        28.0 * topAmount;
                    final topEndPx = topStartPx +
                        (isStandalone ? 28.0 : topOverlayInset * 0.85) +
                        56.0 * topAmount;

                    final bottomStartPx =
                        h - composerReserve - 10.0 - 52.0 * bottomAmount;
                    final bottomMidPx =
                        bottomStartPx + 16.0 + 26.0 * bottomAmount;
                    final bottomEndPx = h - composerReserve * 0.36;

                    final s1 = (topStartPx / h).clamp(0.0, 0.20);
                    final s2 = (topMidPx / h).clamp(s1 + 0.005, 0.30);
                    final s3 = (topEndPx / h).clamp(s2 + 0.005, 0.38);
                    final s4 = (bottomStartPx / h).clamp(s3 + 0.04, 0.90);
                    final s5 = (bottomMidPx / h).clamp(s4 + 0.005, 0.96);
                    final s6 = (bottomEndPx / h).clamp(s5 + 0.005, 1.0);

                    return ShaderMask(
                      blendMode: BlendMode.dstIn,
                      shaderCallback: (rect) {
                        return LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: const [
                            Colors.transparent,
                            Colors.transparent,
                            Color(0x73FFFFFF),
                            Colors.white,
                            Colors.white,
                            Color(0x73FFFFFF),
                            Colors.transparent,
                            Colors.transparent,
                          ],
                          stops: [0.0, s1, s2, s3, s4, s5, s6, 1.0],
                        ).createShader(rect);
                      },
                      child: maskedChild,
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }
}

/// Natural upward-spring bubble entrance (like ChatGPT / iMessage)
class _ChatBubbleEntrance extends StatefulWidget {
  final Widget child;
  final bool isUser;
  final bool animate;

  const _ChatBubbleEntrance({
    super.key,
    required this.child,
    required this.isUser,
    this.animate = true,
  });

  @override
  State<_ChatBubbleEntrance> createState() => _ChatBubbleEntranceState();
}

class _ChatBubbleEntranceState extends State<_ChatBubbleEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fade;
  late final Animation<Offset> _slide;
  late final Animation<double> _scale;
  late final bool _playEntrance;

  @override
  void initState() {
    super.initState();
    _playEntrance = widget.animate;
    _controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: widget.isUser ? 240 : 300),
    );
    _fade = CurvedAnimation(parent: _controller, curve: Curves.easeOut);
    _slide = Tween<Offset>(
      begin: Offset(0, widget.isUser ? 0.14 : 0.06),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));
    _scale = Tween<double>(
      begin: widget.isUser ? 0.96 : 0.985,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));
    if (_playEntrance) {
      _controller.forward();
    } else {
      _controller.value = 1.0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_playEntrance || MediaQuery.disableAnimationsOf(context)) {
      return widget.child;
    }
    return FadeTransition(
      opacity: _fade,
      child: SlideTransition(
        position: _slide,
        child: ScaleTransition(
          scale: _scale,
          alignment: widget.isUser
              ? Alignment.bottomRight
              : Alignment.bottomLeft,
          child: widget.child,
        ),
      ),
    );
  }
}

/// Gemini-style softly breathing welcome sparkle orb
class _EmptyChatHeroOrb extends StatefulWidget {
  final bool isDark;

  const _EmptyChatHeroOrb({required this.isDark});

  @override
  State<_EmptyChatHeroOrb> createState() => _EmptyChatHeroOrbState();
}

class _EmptyChatHeroOrbState extends State<_EmptyChatHeroOrb>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2800),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final accent = AppColors.primary(widget.isDark);

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = reduceMotion
            ? 0.5
            : Curves.easeInOutSine.transform(_controller.value);
        return Transform.scale(
          scale: 0.96 + t * 0.06,
          child: Container(
            width: 62,
            height: 62,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFF9074FF),
                  Color(0xFF6B4BFF),
                  Color(0xFF4F38E2),
                ],
              ),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: Colors.white.withValues(alpha: widget.isDark ? 0.34 : 0.65),
                width: 1.1,
              ),
              boxShadow: [
                BoxShadow(
                  color: accent.withValues(alpha: 0.28 + t * 0.22),
                  blurRadius: 22 + t * 12,
                  spreadRadius: t * 2,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: const Center(
              child: QuantixVectorIcon(
                kind: QuantixIconKind.spark,
                color: Colors.white,
                size: 28,
                filled: false,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Smooth 60fps oscillating equalizer bars for voice recording
class _VoiceWaveBars extends StatefulWidget {
  const _VoiceWaveBars();

  @override
  State<_VoiceWaveBars> createState() => _VoiceWaveBarsState();
}

class _VoiceWaveBarsState extends State<_VoiceWaveBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        return Row(
          children: List.generate(14, (i) {
            final phase = (_controller.value * 2 * math.pi) + (i * 0.65);
            final wave = reduceMotion ? 0.5 : (0.5 + 0.5 * math.sin(phase));
            final h = 6.0 + wave * 16.0;
            return Container(
              width: 3,
              height: h,
              margin: const EdgeInsets.symmetric(horizontal: 1.5),
              decoration: BoxDecoration(
                color: AppColors.error.withValues(alpha: 0.5 + wave * 0.4),
                borderRadius: BorderRadius.circular(2),
              ),
            );
          }),
        );
      },
    );
  }
}
