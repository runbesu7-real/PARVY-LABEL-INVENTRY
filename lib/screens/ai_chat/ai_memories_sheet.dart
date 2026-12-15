import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/ai_agent_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/quantix_ui.dart';
import '../../widgets/telegram_widgets.dart';

/// Opens the persistent AI preference memories editor modal sheet.
Future<void> showAiMemoriesSheet({
  required BuildContext context,
  required AiAgentService aiService,
  required VoidCallback onChanged,
}) async {
  HapticFeedback.selectionClick();
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final keyCtrl = TextEditingController();
  final valCtrl = TextEditingController();

  try {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final memories = aiService.getMemories();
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
                      style: AppTypography.heading(isDark, size: 15),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Sai remembers these non-sensitive preferences across sessions. You can delete or add memories at any time.',
                  style: AppTypography.body(
                    isDark,
                    size: 11,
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
                        style: AppTypography.body(
                          isDark,
                          size: 12,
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
                                          style: AppTypography.label(
                                            isDark,
                                            size: 12,
                                            weight: FontWeight.w700,
                                          ),
                                        ),
                                        TextSpan(
                                          text: v,
                                          style: AppTypography.body(
                                            isDark,
                                            size: 12,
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
                                  tooltip: 'Delete memory',
                                  icon: Icon(
                                    Icons.delete_outline_rounded,
                                    size: 16,
                                    color: AppColors.errorTone(isDark),
                                  ),
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(),
                                  onPressed: () async {
                                    await aiService.deleteMemory(k);
                                    setSheetState(() {});
                                    onChanged();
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
                        style: AppTypography.body(isDark, size: 12),
                        decoration: InputDecoration(
                          hintText: 'Key (e.g. role)',
                          hintStyle: AppTypography.body(
                            isDark,
                            size: 11,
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
                        style: AppTypography.body(isDark, size: 12),
                        decoration: InputDecoration(
                          hintText: 'Value (e.g. Pharmacist)',
                          hintStyle: AppTypography.body(
                            isDark,
                            size: 11,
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
                          await aiService.saveMemory(
                            keyCtrl.text.trim(),
                            valCtrl.text.trim(),
                          );
                          keyCtrl.clear();
                          valCtrl.clear();
                          setSheetState(() {});
                          onChanged();
                        }
                      },
                      child: Text(
                        'Add',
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
              ],
            ),
          );
        },
      ),
    );
  } finally {
    keyCtrl.dispose();
    valCtrl.dispose();
  }
}
