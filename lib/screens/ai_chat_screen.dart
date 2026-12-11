import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import '../models/product_model.dart';
import '../services/ai_agent_service.dart';
import '../services/google_sheets_service.dart';
import '../theme/app_theme.dart';
import '../utils/image_picker_helper.dart';
import '../widgets/product_search_dialog.dart';
import '../widgets/telegram_widgets.dart';
import '../widgets/quantix_ui.dart';

/// Full-Page AI Chat Screen for Sai AI Assistant
class AiChatScreen extends StatefulWidget {
  final bool isEmbedded;
  final void Function(int tabIndex, {String? preselectedProduct})? onNavigateToTab;

  const AiChatScreen({
    super.key,
    this.isEmbedded = true,
    this.onNavigateToTab,
  });

  @override
  State<AiChatScreen> createState() => _AiChatScreenState();
}

class _AiChatScreenState extends State<AiChatScreen> {
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final AiAgentService _aiService = AiAgentService();

  final Set<String> _expandedToolCalls = {};
  final Set<String> _expandedThinking = {};
  final Set<String> _revealedMessageIds = {};

  bool _isLoading = false;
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
    }
    _inputController.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _recordingTimer?.cancel();
    _playbackTimer?.cancel();
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _startNewConversation() {
    _aiService.clearHistory();
    _aiService.clearOperationalMemory();
    _revealedMessageIds.clear();
    _expandedToolCalls.clear();
    _expandedThinking.clear();
    _selectedImageBytes = null;
    _selectedImageName = null;
    _inputController.clear();
    setState(() {});
    TelegramToast.show(context, message: 'Started new conversation', isSuccess: true, icon: Icons.refresh_rounded);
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
              borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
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
                    Icon(Icons.psychology_rounded, size: 20, color: AppColors.primary(isDark)),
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
                  style: GoogleFonts.inter(fontSize: 11, color: AppColors.textSecondary(isDark)),
                ),
                const SizedBox(height: 12),
                if (memories.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Center(
                      child: Text(
                        'No memories saved yet.',
                        style: GoogleFonts.inter(fontSize: 12, color: AppColors.textTertiary(isDark)),
                      ),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 180),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: memories.length,
                      separatorBuilder: (context, index) => const SizedBox(height: 6),
                      itemBuilder: (ctx, i) {
                        final m = memories[i];
                        final k = m['key']?.toString() ?? '';
                        final v = m['value']?.toString() ?? '';
                        return Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceNested(isDark),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: AppColors.border(isDark)),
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
                                          color: AppColors.textSecondary(isDark),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete_outline_rounded, size: 16, color: AppColors.error),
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
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: keyCtrl,
                        style: GoogleFonts.inter(fontSize: 12, color: AppColors.textPrimary(isDark)),
                        decoration: InputDecoration(
                          hintText: 'Key (e.g. role)',
                          hintStyle: GoogleFonts.inter(fontSize: 11, color: AppColors.textTertiary(isDark)),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      flex: 3,
                      child: TextField(
                        controller: valCtrl,
                        style: GoogleFonts.inter(fontSize: 12, color: AppColors.textPrimary(isDark)),
                        decoration: InputDecoration(
                          hintText: 'Value (e.g. Pharmacist)',
                          hintStyle: GoogleFonts.inter(fontSize: 11, color: AppColors.textTertiary(isDark)),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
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
                        if (keyCtrl.text.trim().isNotEmpty && valCtrl.text.trim().isNotEmpty) {
                          await _aiService.saveMemory(keyCtrl.text.trim(), valCtrl.text.trim());
                          keyCtrl.clear();
                          valCtrl.clear();
                          setSheetState(() {});
                          setState(() {});
                        }
                      },
                      child: Text('Add', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white)),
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
      _isLoading = true;
    });

    HapticFeedback.selectionClick();
    _scrollToBottom();

    try {
      await _aiService.sendMessage(text, imageBytes: imgBytes);
    } catch (e) {
      debugPrint('AI Chat send error: $e');
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
        _scrollToBottom();
      }
    }
  }

  void _showImagePickerOptions() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    HapticFeedback.selectionClick();

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: Material(
          color: AppColors.surface(isDark),
          borderRadius: BorderRadius.circular(22),
          elevation: 10,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: AppColors.border(isDark)),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            child: SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: AppColors.border(isDark),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppColors.primary(isDark).withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(Icons.document_scanner_rounded, color: AppColors.primary(isDark), size: 20),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Scan Deduction Slip',
                              style: GoogleFonts.inter(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary(isDark),
                              ),
                            ),
                            Text(
                              'AI automatically matches batch codes and units',
                              style: GoogleFonts.inter(
                                fontSize: 11,
                                color: AppColors.textSecondary(isDark),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: _imageOptionButton(
                          icon: Icons.camera_alt_rounded,
                          label: 'Take Photo',
                          isDark: isDark,
                          onTap: () {
                            Navigator.pop(ctx);
                            _pickImage(ImageSource.camera);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _imageOptionButton(
                          icon: Icons.photo_library_rounded,
                          label: 'Choose Image',
                          isDark: isDark,
                          onTap: () {
                            Navigator.pop(ctx);
                            _pickImage(ImageSource.gallery);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _imageOptionButton({
    required IconData icon,
    required String label,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceNested(isDark),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border(isDark)),
      ),
      child: TelegramBouncyButton(
        height: 46,
        borderRadius: 12,
        backgroundColor: AppColors.surfaceNested(isDark),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        onPressed: onTap,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 17, color: AppColors.primary(isDark)),
            const SizedBox(width: 5),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary(isDark),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      if (kIsWeb) {
        final webImage = await pickImageWeb(useCamera: source == ImageSource.camera);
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
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 85,
      );
      if (picked != null) {
        final bytes = await picked.readAsBytes();
        setState(() {
          _selectedImageBytes = bytes;
          _selectedImageName = picked.name;
        });
        HapticFeedback.lightImpact();
      }
    } catch (e) {
      try {
        final fallback = await pickImageWeb(useCamera: source == ImageSource.camera);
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
        _aiService.persistHistory();

        final syncNote = result['synced'] == true
            ? 'Synced directly to cloud ledger (Date & Balance auto-updated by Sheet)'
            : 'Stored in offline queue (ready to sync)';

        _aiService.addMessage(
          AiChatMessage(
            id: 'conf_${DateTime.now().millisecondsSinceEpoch}',
            text: 'Done — $qty labels deducted from batch $batchId for **$productName**.\n\n'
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
          message: 'Please resolve the $flaggedCount flagged item(s) using Edit in Form first.',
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
      final qty = int.tryParse(card['quantityDeducted']?.toString() ?? '0') ?? 0;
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
      final allSynced = syncedCount == successCount;
      final skippedNote = (flaggedCount > 0 || failedSummary.isNotEmpty)
          ? '\n\n⚠️ **Needs Review**: ${flaggedCount + failedSummary.length} item(s) were not deducted and require manual verification.'
          : '';
      _aiService.addMessage(
        AiChatMessage(
          id: 'batch_conf_${DateTime.now().millisecondsSinceEpoch}',
          text: '✅ **Batch Deductions Confirmed ($successCount items)!**\n\n'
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
    final keyController = TextEditingController(text: _aiService.apiKey);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface(isDark),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: AppColors.border(isDark)),
        ),
        title: Row(
          children: [
            Icon(Icons.key_rounded, size: 20, color: AppColors.primary(isDark)),
            const SizedBox(width: 8),
            Text(
              'AI Studio Key',
              style: GoogleFonts.inter(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary(isDark),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Enter your AI Studio API key for vision slip scanning and intelligent tool execution:',
              style: GoogleFonts.inter(
                fontSize: 12,
                color: AppColors.textSecondary(isDark),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: keyController,
              obscureText: true,
              style: GoogleFonts.jetBrainsMono(
                fontSize: 12,
                color: AppColors.textPrimary(isDark),
              ),
              decoration: InputDecoration(
                hintText: 'AQ.Ab8RN6...',
                hintStyle: GoogleFonts.inter(
                  color: AppColors.textSecondary(isDark),
                  fontSize: 12,
                ),
                filled: true,
                fillColor: AppColors.surfaceNested(isDark),
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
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
                  borderSide: BorderSide(color: AppColors.primary(isDark), width: 1.5),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel', style: GoogleFonts.inter(color: AppColors.textSecondary(isDark))),
          ),
          ElevatedButton(
            onPressed: () async {
              await _aiService.saveApiKey(keyController.text.trim());
              if (ctx.mounted) Navigator.pop(ctx);
              setState(() {});
              if (mounted) {
                TelegramToast.show(
                  context,
                  message: 'API key updated',
                  isSuccess: true,
                );
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary(isDark),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            child: Text('Save Key', style: GoogleFonts.inter(fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final canPop = Navigator.of(context).canPop();
    final isStandalone = !widget.isEmbedded || canPop;

    final content = QuantixAmbientBackground(
      isDark: isDark,
      child: Column(
        children: [
          // 1. Dedicated Page Header (only when standalone or pushed)
          if (isStandalone) _buildPageHeader(isDark, canPop: canPop),

          // 2. Main Chat Timeline
          Expanded(
            child: _aiService.messages.isEmpty && !_isLoading
                ? _buildEmptyChatState(isDark)
                : ListView.separated(
                    controller: _scrollController,
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                    physics: const BouncingScrollPhysics(),
                    itemCount: _aiService.messages.length + (_isLoading ? 1 : 0),
                    separatorBuilder: (context, index) =>
                        const SizedBox(height: 16),
                    itemBuilder: (context, index) {
                      if (index == _aiService.messages.length) {
                        return _buildLoadingBubble(isDark);
                      }
                      final msg = _aiService.messages[index];
                      return _ChatBubbleEntrance(
                        key: ValueKey('msg_${msg.id}'),
                        isUser: msg.isUser,
                        child: _buildMessageBubble(msg, isDark),
                      );
                    },
                  ),
          ),

          // 3. Input Bar (always visible at bottom)
          _buildInputBar(isDark),
        ],
      ),
    );

    if (!isStandalone) {
      return Material(
        color: AppColors.canvas(isDark),
        child: content,
      );
    }

    return Scaffold(
      backgroundColor: AppColors.canvas(isDark),
      body: SafeArea(child: content),
    );
  }

  Widget _buildEmptyChatState(bool isDark) {
    final quickPrompts = [
      'Show low stock SKUs',
      'Summarize recent deductions',
      'Check AZ - 100 mL balance',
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
                _EmptyChatHeroOrb(isDark: isDark),
                const SizedBox(height: 16),
                QuantixGradientText(
                  'Sai AI Assistant',
                  isDark: isDark,
                  style: AppTypography.display(isDark, size: 22),
                ),
                const SizedBox(height: 6),
                Text(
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
                const SizedBox(height: 18),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: quickPrompts.map((prompt) {
                    return InkWell(
                      onTap: () => _submitMessage(prompt),
                      borderRadius: BorderRadius.circular(999),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.surface(isDark),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: AppColors.borderHighlight(isDark),
                          ),
                        ),
                        child: Text(
                          prompt,
                          style: AppTypography.label(
                            isDark,
                            size: 12,
                            weight: FontWeight.w600,
                            color: AppColors.textPrimary(isDark),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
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
          bottom: BorderSide(
            color: AppColors.border(isDark),
            width: 1.0,
          ),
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
                    Text(
                      'Sai',
                      style: AppTypography.heading(isDark, size: 15),
                    ),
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
                Text(
                  'AI Assistant • 101 Live SKUs',
                  style: AppTypography.label(
                    isDark,
                    size: 10.5,
                    weight: FontWeight.w500,
                    color: AppColors.textSecondary(isDark),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'New Conversation',
            icon: Icon(Icons.edit_note_rounded, size: 21, color: AppColors.textPrimary(isDark)),
            onPressed: _startNewConversation,
          ),
          IconButton(
            tooltip: 'Saved Memories',
            icon: Icon(Icons.psychology_rounded, size: 20, color: AppColors.primary(isDark)),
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
                TelegramToast.show(context, message: 'Chat history cleared', isSuccess: true);
              }
            },
            itemBuilder: (ctx) => [
              PopupMenuItem(
                value: 'clear',
                child: Row(
                  children: [
                    Icon(Icons.delete_outline_rounded, size: 16, color: AppColors.textPrimary(isDark)),
                    const SizedBox(width: 8),
                    Text('Clear Thread', style: GoogleFonts.inter(fontSize: 12, color: AppColors.textPrimary(isDark))),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'key',
                child: Row(
                  children: [
                    Icon(Icons.key_rounded, size: 16, color: AppColors.textPrimary(isDark)),
                    const SizedBox(width: 8),
                    Text('AI Studio Key', style: GoogleFonts.inter(fontSize: 12, color: AppColors.textPrimary(isDark))),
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
    final hasCards = msg.actionCards != null || msg.actionCard != null;
    final maxAvail = (screenW - 64).clamp(160.0, 800.0);
    final bubbleMaxWidth = msg.isUser
        ? (screenW * 0.82).clamp(160.0, 480.0).clamp(160.0, maxAvail)
        : (hasCards
            ? maxAvail
            : (screenW * 0.90).clamp(160.0, 680.0).clamp(160.0, maxAvail));

    final timeStr = DateFormat('h:mm a').format(msg.timestamp);

    if (msg.isUser) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.end,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 4, bottom: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'You',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textSecondary(isDark),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        timeStr,
                        style: GoogleFonts.inter(
                          fontSize: 10,
                          color: AppColors.textTertiary(isDark),
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  constraints: BoxConstraints(maxWidth: bubbleMaxWidth),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: AppColors.primary(isDark),
                    borderRadius: BorderRadius.circular(16).copyWith(topRight: const Radius.circular(3)),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.primary(isDark).withValues(alpha: 0.25),
                        blurRadius: 8,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (msg.imageBytes != null) ...[
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.memory(
                            msg.imageBytes!,
                            width: 190,
                            height: 130,
                            fit: BoxFit.cover,
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                      if (msg.isVoiceMessage) ...[
                        _buildVoiceMessageBubble(msg, isDark, isUser: true),
                        const SizedBox(height: 4),
                      ],
                      Text(
                        msg.text,
                        style: GoogleFonts.inter(fontSize: 13, color: Colors.white, height: 1.4),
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

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Bubble Content (Clean, minimized, NO bulky avatar, NO "Parvy AI" tag)
        Flexible(
          child: Container(
            constraints: BoxConstraints(maxWidth: bubbleMaxWidth),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.surface(isDark),
              borderRadius: BorderRadius.circular(18)
                  .copyWith(topLeft: const Radius.circular(4)),
              border: Border.all(
                color: AppColors.border(isDark),
              ),
              boxShadow: AppColors.cardShadow(isDark),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                    // 1. Thinking / Reasoning Process (React Bits Pro AI Chat 1)
                    if (msg.thinking != null && msg.thinking!.isNotEmpty) ...[
                      _buildThinkingSection(msg, isDark),
                    ],

                    // 2. Structured Tool Calls Execution Block (React Bits Pro AI Chat 1)
                    if (msg.toolCalls.isNotEmpty || msg.toolName != null) ...[
                      _buildToolCallsSection(msg, isDark),
                    ],

                    // 3. Main Message Text (natural token-by-token streaming for new replies)
                    if (msg.isVoiceMessage) ...[
                      _buildVoiceMessageBubble(msg, isDark, isUser: false),
                      const SizedBox(height: 6),
                    ],
                    _StreamingAiText(
                      key: ValueKey('stream_${msg.id}'),
                      text: msg.text,
                      alreadyRevealed: _revealedMessageIds.contains(msg.id),
                      style: GoogleFonts.inter(
                        fontSize: 13.5,
                        color: AppColors.textPrimary(isDark),
                        height: 1.5,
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

                    // 4-7. Follow-up cards, sources & toolbar fade in smoothly once streamed
                    AnimatedSize(
                      duration: const Duration(milliseconds: 240),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topCenter,
                      child: AnimatedOpacity(
                        opacity: _revealedMessageIds.contains(msg.id) ? 1.0 : 0.0,
                        duration: const Duration(milliseconds: 260),
                        curve: Curves.easeOutCubic,
                        child: _revealedMessageIds.contains(msg.id)
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (msg.sources.isNotEmpty) ...[
                                    _buildSourcesSection(msg, isDark),
                                  ],
                                  if (msg.actionCard != null &&
                                      msg.actionCard!['readyToLog'] == true) ...[
                                    const SizedBox(height: 12),
                                    _buildActionCard(msg.actionCard!, isDark),
                                  ],
                                  if (msg.actionCards != null &&
                                      msg.actionCards!.isNotEmpty) ...[
                                    const SizedBox(height: 12),
                                    _buildBatchActionCards(
                                        msg.actionCards!, isDark),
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
            ),
          ],
        );
      }

  // -------------------------------------------------------------
  // React Bits Pro AI Chat 1: Thinking / Reasoning Step
  // -------------------------------------------------------------
  Widget _buildThinkingSection(AiChatMessage msg, bool isDark) {
    if (msg.thinking == null || msg.thinking!.isEmpty) return const SizedBox.shrink();

    final isExpanded = _expandedThinking.contains(msg.id);
    final durationText = msg.thinkingDurationMs != null
        ? '${(msg.thinkingDurationMs! / 1000).toStringAsFixed(2)}s'
        : '0.1s';

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: AppColors.surface(isDark),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: AppColors.border(isDark).withValues(alpha: 0.6),
        ),
      ),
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
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              child: Row(
                children: [
                  Icon(
                    Icons.psychology_outlined,
                    size: 14,
                    color: AppColors.textSecondary(isDark),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Thought for $durationText',
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary(isDark),
                    ),
                  ),
                  const Spacer(),
                  AnimatedRotation(
                    turns: isExpanded ? 0.5 : 0.0,
                    duration: const Duration(milliseconds: 200),
                    child: Icon(
                      Icons.keyboard_arrow_down_rounded,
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
            secondChild: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Divider(
                  height: 1,
                  thickness: 1,
                  color: AppColors.border(isDark).withValues(alpha: 0.5),
                ),
                Padding(
                  padding: const EdgeInsets.all(10),
                  child: Text(
                    msg.thinking!,
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      fontStyle: FontStyle.italic,
                      color: AppColors.textSecondary(isDark),
                      height: 1.4,
                    ),
                  ),
                ),
              ],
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
  }

  // -------------------------------------------------------------
  // React Bits Pro AI Chat 1: Structured Tool Calls Block
  // -------------------------------------------------------------
  Widget _buildToolCallsSection(AiChatMessage msg, bool isDark) {
    if (msg.toolCalls.isEmpty && msg.toolName == null) return const SizedBox.shrink();

    final calls = msg.toolCalls.isNotEmpty
        ? msg.toolCalls
        : [
            AiToolCall(
              id: 'call_0',
              name: msg.toolName ?? 'tool',
              arguments: msg.toolArgs ?? {},
              result: msg.toolResult,
              status: msg.isError ? 'failed' : 'completed',
            )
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
        final statusText = isCompleted ? 'Success' : (isFailed ? 'Failed' : 'Running');
        final statusIcon = isCompleted
            ? Icons.check_circle_rounded
            : (isFailed ? Icons.error_outline_rounded : Icons.sync_rounded);

        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(
            color: AppColors.surface(isDark),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: AppColors.border(isDark),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header bar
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
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: AppColors.primary(isDark).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Icon(
                          Icons.terminal_rounded,
                          size: 13,
                          color: AppColors.primary(isDark),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    call.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.jetBrainsMono(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.textPrimary(isDark),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                                  decoration: BoxDecoration(
                                    color: statusColor.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(
                                      color: statusColor.withValues(alpha: 0.25),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(statusIcon, size: 9, color: statusColor),
                                      const SizedBox(width: 3),
                                      Text(
                                        statusText,
                                        style: GoogleFonts.inter(
                                          fontSize: 9,
                                          fontWeight: FontWeight.w700,
                                          color: statusColor,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            Text(
                              'Executed in ${call.executionMs}ms • click to inspect',
                              style: GoogleFonts.inter(
                                fontSize: 9.5,
                                color: AppColors.textTertiary(isDark),
                              ),
                            ),
                          ],
                        ),
                      ),
                      AnimatedRotation(
                        turns: isExpanded ? 0.5 : 0.0,
                        duration: const Duration(milliseconds: 200),
                        child: Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 18,
                          color: AppColors.textSecondary(isDark),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Expanded Details: Parameters & Output (smooth DeepSeek-style fold)
              AnimatedCrossFade(
                firstChild: const SizedBox(width: double.infinity, height: 0),
                secondChild: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Divider(height: 1, thickness: 1, color: AppColors.border(isDark)),
                    Padding(
                      padding: const EdgeInsets.all(10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Parameters block
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'PARAMETERS',
                                style: GoogleFonts.inter(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.6,
                                  color: AppColors.textSecondary(isDark),
                                ),
                              ),
                              InkWell(
                                onTap: () {
                                  final text = const JsonEncoder.withIndent('  ').convert(call.arguments);
                                  Clipboard.setData(ClipboardData(text: text));
                                  HapticFeedback.lightImpact();
                                  TelegramToast.show(context, message: 'Parameters copied', isSuccess: true);
                                },
                                child: Padding(
                                  padding: const EdgeInsets.all(2),
                                  child: Row(
                                    children: [
                                      Icon(Icons.copy_rounded, size: 11, color: AppColors.primary(isDark)),
                                      const SizedBox(width: 3),
                                      Text(
                                        'Copy',
                                        style: GoogleFonts.inter(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.primary(isDark),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceNested(isDark),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: AppColors.border(isDark).withValues(alpha: 0.5)),
                            ),
                            child: Text(
                              call.arguments.isEmpty
                                  ? '{}'
                                  : const JsonEncoder.withIndent('  ').convert(call.arguments),
                              style: GoogleFonts.jetBrainsMono(
                                fontSize: 10.5,
                                color: AppColors.textPrimary(isDark),
                              ),
                            ),
                          ),

                          // Result block
                          if (call.result != null) ...[
                            const SizedBox(height: 10),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'RESULT',
                                  style: GoogleFonts.inter(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.6,
                                    color: AppColors.textSecondary(isDark),
                                  ),
                                ),
                                InkWell(
                                  onTap: () {
                                    final text = call.result is Map || call.result is List
                                        ? const JsonEncoder.withIndent('  ').convert(call.result)
                                        : call.result.toString();
                                    Clipboard.setData(ClipboardData(text: text));
                                    HapticFeedback.lightImpact();
                                    TelegramToast.show(context, message: 'Result copied', isSuccess: true);
                                  },
                                  child: Padding(
                                    padding: const EdgeInsets.all(2),
                                    child: Row(
                                      children: [
                                        Icon(Icons.copy_rounded, size: 11, color: AppColors.primary(isDark)),
                                        const SizedBox(width: 3),
                                        Text(
                                          'Copy',
                                          style: GoogleFonts.inter(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w600,
                                            color: AppColors.primary(isDark),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Container(
                              width: double.infinity,
                              constraints: const BoxConstraints(maxHeight: 180),
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: AppColors.surfaceNested(isDark),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: AppColors.border(isDark).withValues(alpha: 0.5)),
                              ),
                              child: SingleChildScrollView(
                                child: Text(
                                  call.result is Map || call.result is List
                                      ? const JsonEncoder.withIndent('  ').convert(call.result)
                                      : call.result.toString(),
                                  style: GoogleFonts.jetBrainsMono(
                                    fontSize: 10.5,
                                    color: AppColors.textPrimary(isDark),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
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
        Row(
          children: [
            Icon(
              Icons.auto_stories_outlined,
              size: 13,
              color: AppColors.textSecondary(isDark),
            ),
            const SizedBox(width: 5),
            Text(
              'Sources & References (${msg.sources.length})',
              style: GoogleFonts.inter(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: AppColors.textSecondary(isDark),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 52,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            itemCount: msg.sources.length,
            separatorBuilder: (context, index) => const SizedBox(width: 8),
            itemBuilder: (context, idx) {
              final src = msg.sources[idx];
              final IconData iconData;
              switch (src.type) {
                case 'catalog':
                  iconData = Icons.inventory_2_outlined;
                  break;
                case 'sheet':
                  iconData = Icons.table_chart_outlined;
                  break;
                case 'database':
                  iconData = Icons.insights_rounded;
                  break;
                case 'vision':
                  iconData = Icons.document_scanner_outlined;
                  break;
                default:
                  iconData = Icons.link_rounded;
              }

              return InkWell(
                onTap: () => _showSourceDetailsSheet(src, isDark),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.surface(isDark),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: AppColors.border(isDark),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(iconData, size: 14, color: AppColors.primary(isDark)),
                      const SizedBox(width: 6),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            src.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              height: 1.2,
                              color: AppColors.textPrimary(isDark),
                            ),
                          ),
                          Text(
                            src.reference,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 8.5,
                              height: 1.2,
                              color: AppColors.textTertiary(isDark),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(width: 4),
                      Icon(Icons.north_east_rounded, size: 10, color: AppColors.textTertiary(isDark)),
                    ],
                  ),
                ),
              );
            },
          ),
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
                        color: AppColors.primary(isDark).withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(Icons.menu_book_rounded, color: AppColors.primary(isDark), size: 18),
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
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(
                        color: AppColors.success.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.check_circle_rounded, size: 10, color: AppColors.success),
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
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                    child: Text('Done', style: GoogleFonts.inter(fontWeight: FontWeight.w600, fontSize: 13)),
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
  Widget _buildMessageActionsToolbar(AiChatMessage msg, bool isDark) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          // Copy message button
          InkWell(
            onTap: () {
              Clipboard.setData(ClipboardData(text: msg.text));
              HapticFeedback.lightImpact();
              TelegramToast.show(context, message: 'Message copied', isSuccess: true, icon: Icons.copy_rounded);
            },
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.copy_rounded, size: 12, color: AppColors.textTertiary(isDark)),
                  const SizedBox(width: 4),
                  Text(
                    'Copy',
                    style: GoogleFonts.inter(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textTertiary(isDark),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          // Model/Engine badge
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
            decoration: BoxDecoration(
              color: AppColors.surface(isDark),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: AppColors.border(isDark).withValues(alpha: 0.5)),
            ),
            child: Text(
              msg.isError
                  ? 'Error'
                  : (msg.isLocalFallback
                        ? 'Local Engine'
                        : (_aiService.hasApiKey ? 'Cloud AI' : 'Offline Engine')),
              style: GoogleFonts.inter(
                fontSize: 8.5,
                fontWeight: FontWeight.w600,
                color: AppColors.textTertiary(isDark),
              ),
            ),
          ),
          const Spacer(),
          Text(
            DateFormat('h:mm a').format(msg.timestamp),
            style: GoogleFonts.inter(
              fontSize: 9.5,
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

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface(isDark),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: borderColor,
        ),
      ),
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
                    color: isReady ? AppColors.primary(isDark) : AppColors.error,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.error.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(6),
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
                  const Icon(Icons.check_circle_rounded, size: 16, color: AppColors.success),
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
                    borderRadius: 8,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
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
                              valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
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
                          const Icon(Icons.cloud_upload_outlined, size: 14, color: Colors.white),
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
                        : () => _showEditCardSheet(card, batchCards: batchCards),
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(
                        color: AppColors.border(isDark),
                      ),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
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
    _aiService.persistHistory();

    if (res['logNow'] == true && card['readyToLog'] == true) {
      await _executePreparedDeduction(card);
    }
  }

  Widget _buildBatchActionCards(List<Map<String, dynamic>> cards, bool isDark) {
    final readyCards = cards.where((c) => c['readyToLog'] != false).toList();
    final allConfirmed = cards.isNotEmpty && cards.every((c) => c['isConfirmed'] == true);
    final anyExecuting = cards.any((c) => c['isExecuting'] == true);
    final unconfirmedCount = readyCards.where((c) => c['isConfirmed'] != true).length;
    final flaggedCount = cards.where((c) => c['readyToLog'] == false).length;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface(isDark),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: AppColors.primary(isDark).withValues(alpha: 0.4),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.document_scanner_rounded, size: 15, color: AppColors.primary(isDark)),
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
                  height: 32,
                  borderRadius: 8,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  backgroundColor: AppColors.primary(isDark),
                  isLoading: anyExecuting,
                  onPressed: anyExecuting ? null : () => _executeBatchDeduction(cards),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.done_all_rounded, size: 13, color: Colors.white),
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
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.success.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.check_circle_rounded, size: 12, color: AppColors.success),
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
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.error.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.warning_amber_rounded, size: 12, color: AppColors.error),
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
          ...cards.map((card) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _buildActionCard(card, isDark, isCompact: true, batchCards: cards),
              )),
        ],
      ),
    );
  }

  Widget _buildLoadingBubble(bool isDark) {
    return _GeminiThinkingIndicator(isDark: isDark);
  }

  Widget _buildVoiceMessageBubble(AiChatMessage msg, bool isDark, {required bool isUser}) {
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
              final h = isPlaying ? (baseH * (1.0 + (index % 3) * 0.3)).clamp(6.0, 24.0) : baseH;
              return Container(
                width: 3,
                height: h,
                margin: const EdgeInsets.symmetric(horizontal: 1.5),
                decoration: BoxDecoration(
                  color: isUser
                      ? (index < (12 * (1 - remaining / duration)) ? Colors.white : Colors.white.withValues(alpha: 0.4))
                      : (index < (12 * (1 - remaining / duration)) ? AppColors.primary(isDark) : AppColors.textTertiary(isDark)),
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
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
      decoration: BoxDecoration(
        color: AppColors.surface(isDark),
        border: Border(
          top: BorderSide(
            color: AppColors.border(isDark),
            width: 1.0,
          ),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_selectedImageBytes != null) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: AppColors.surfaceNested(isDark),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: AppColors.primary(isDark).withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: Image.memory(
                        _selectedImageBytes!,
                        width: 32,
                        height: 32,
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
            ],
            if (_isRecordingVoice)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: AppColors.error.withValues(alpha: isDark ? 0.15 : 0.08),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: AppColors.error.withValues(alpha: 0.4)),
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
                      icon: const Icon(Icons.delete_outline_rounded, size: 20, color: AppColors.error),
                      onPressed: _cancelVoiceRecording,
                      tooltip: 'Cancel recording',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                    ),
                    const SizedBox(width: 4),
                    TelegramBouncyButton(
                      height: 34,
                      borderRadius: 17,
                      backgroundColor: AppColors.primary(isDark),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      onPressed: _sendVoiceRecording,
                      child: const Icon(Icons.arrow_upward_rounded, size: 18, color: Colors.white),
                    ),
                  ],
                ),
              )
            else
              AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: AppColors.surfaceNested(isDark),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: (_inputController.text.trim().isNotEmpty ||
                            _selectedImageBytes != null)
                        ? AppColors.primary(isDark).withValues(alpha: 0.55)
                        : AppColors.borderHighlight(isDark),
                  ),
                ),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: _showImagePickerOptions,
                      icon: Icon(
                        Icons.add_rounded,
                        size: 22,
                        color: AppColors.textSecondary(isDark),
                      ),
                      tooltip: 'Attach or scan slip',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                    ),
                    IconButton(
                      onPressed: _startVoiceRecording,
                      icon: Icon(
                        Icons.mic_none_rounded,
                        size: 21,
                        color: AppColors.primary(isDark),
                      ),
                      tooltip: 'Record voice message',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: TextField(
                        controller: _inputController,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _submitMessage(),
                        style: GoogleFonts.inter(
                          fontSize: 13.5,
                          color: AppColors.textPrimary(isDark),
                        ),
                        decoration: InputDecoration(
                          hintText: _selectedImageBytes != null
                              ? 'Add a note to slip...'
                              : 'Message Sai…',
                          hintStyle: GoogleFonts.inter(
                            fontSize: 13.0,
                            color: AppColors.textTertiary(isDark),
                          ),
                          isDense: true,
                          border: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      switchInCurve: Curves.easeOutBack,
                      switchOutCurve: Curves.easeIn,
                      transitionBuilder: (child, anim) => ScaleTransition(
                        scale: anim,
                        child: FadeTransition(opacity: anim, child: child),
                      ),
                      child: TelegramBouncyButton(
                        key: ValueKey<String>(
                          _isLoading
                              ? 'sending'
                              : ((_inputController.text.trim().isNotEmpty ||
                                      _selectedImageBytes != null)
                                  ? 'ready'
                                  : 'idle'),
                        ),
                        height: 34,
                        borderRadius: 17,
                        backgroundColor: _isLoading
                            ? AppColors.surface(isDark)
                            : ((_inputController.text.trim().isNotEmpty ||
                                    _selectedImageBytes != null)
                                ? AppColors.primary(isDark)
                                : AppColors.surface(isDark)),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        onPressed: _isLoading ? null : () => _submitMessage(),
                        child: _isLoading
                            ? SizedBox(
                                width: 15,
                                height: 15,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    AppColors.primary(isDark),
                                  ),
                                ),
                              )
                            : Icon(
                                Icons.arrow_upward_rounded,
                                size: 18,
                                color: (_inputController.text.trim().isNotEmpty ||
                                        _selectedImageBytes != null)
                                    ? Colors.white
                                    : AppColors.textTertiary(isDark),
                              ),
                      ),
                    ),
                  ],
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
        _inlineError = prep['error']?.toString() ??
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
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Flexible(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 340),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.surface(isDark),
                borderRadius: BorderRadius.circular(18)
                    .copyWith(topLeft: const Radius.circular(4)),
                border: Border.all(color: AppColors.border(isDark)),
                boxShadow: AppColors.cardShadow(isDark),
              ),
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
                                  0.10 *
                                      math.sin(_controller.value * 2 * math.pi);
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
          ),
        ],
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
    final highlightColor = AppColors.primary(isDark).withValues(
      alpha: isDark ? 0.24 : 0.16,
    );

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
    // Adaptive chunking: short replies feel brisk; long replies finish cleanly (~1.4s max)
    final stepSize = (total / 55).ceil().clamp(2, 18);

    _streamTimer = Timer.periodic(const Duration(milliseconds: 18), (timer) {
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

    final shownText = widget.text.substring(
      0,
      _visibleLength.clamp(0, widget.text.length),
    );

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
                  opacity: Tween<double>(begin: 0.25, end: 1.0)
                      .animate(_cursorPulse),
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

/// Natural upward-spring bubble entrance (like ChatGPT / iMessage)
class _ChatBubbleEntrance extends StatefulWidget {
  final Widget child;
  final bool isUser;

  const _ChatBubbleEntrance({
    super.key,
    required this.child,
    required this.isUser,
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

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: widget.isUser ? 240 : 300),
    );
    _fade = CurvedAnimation(parent: _controller, curve: Curves.easeOut);
    _slide = Tween<Offset>(
      begin: Offset(0, widget.isUser ? 0.14 : 0.06),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic),
    );
    _scale = Tween<double>(
      begin: widget.isUser ? 0.96 : 0.985,
      end: 1.0,
    ).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic),
    );
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return widget.child;
    }
    return FadeTransition(
      opacity: _fade,
      child: SlideTransition(
        position: _slide,
        child: ScaleTransition(
          scale: _scale,
          alignment:
              widget.isUser ? Alignment.bottomRight : Alignment.bottomLeft,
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
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              gradient: AppColors.primaryGradient(widget.isDark),
              borderRadius: BorderRadius.circular(18),
              boxShadow: [
                BoxShadow(
                  color: accent.withValues(alpha: 0.22 + t * 0.22),
                  blurRadius: 18 + t * 12,
                  spreadRadius: t * 2,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: const Center(
              child: QuantixVectorIcon(
                kind: QuantixIconKind.spark,
                color: Colors.white,
                size: 26,
                filled: true,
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
