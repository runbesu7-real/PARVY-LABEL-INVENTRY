import 'package:flutter/material.dart';
import 'telegram_widgets.dart';
import 'quantix_ui.dart';
import '../screens/ai_chat_screen.dart';
import '../theme/app_theme.dart';

class AiMiniPill extends StatefulWidget {
  final void Function(int tabIndex, {String? preselectedProduct})?
      onNavigateToTab;

  const AiMiniPill({
    super.key,
    this.onNavigateToTab,
  });

  @override
  State<AiMiniPill> createState() => _AiMiniPillState();
}

class _AiMiniPillState extends State<AiMiniPill>
    with SingleTickerProviderStateMixin {
  late AnimationController _pulseController;
  late Animation<double> _glowAnimation;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat(reverse: true);

    _glowAnimation = Tween<double>(begin: 0.14, end: 0.40).animate(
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
          child: AnimatedBuilder(
            animation: _glowAnimation,
            builder: (context, child) {
              return Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.borderHighlight(isDark)),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.primary(isDark).withValues(
                        alpha: (reduceMotion ? 0.25 : _glowAnimation.value) *
                            0.5,
                      ),
                      blurRadius: 14,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: child,
              );
            },
            child: TelegramBouncyButton(
              height: 44,
              borderRadius: 16,
              backgroundColor: AppColors.surface(isDark),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              onPressed: () {
                if (widget.onNavigateToTab != null) {
                  widget.onNavigateToTab!(2);
                } else {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => AiChatScreen(
                        isEmbedded: false,
                        onNavigateToTab: widget.onNavigateToTab,
                      ),
                    ),
                  );
                }
              },
              child: Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      gradient: AppColors.primaryGradient(isDark),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: const Center(
                      child: QuantixVectorIcon(
                        kind: QuantixIconKind.spark,
                        color: Colors.white,
                        size: 14,
                        filled: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                'SAI AI ASSISTANT',
                                style: AppTypography.heading(
                                  isDark,
                                  size: 11,
                                  weight: FontWeight.w800,
                                  color: AppColors.primary(isDark),
                                  letterSpacing: 0.4,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 6),
                            QuantixLiveDot(
                              color: AppColors.successTone(isDark),
                              size: 5,
                            ),
                          ],
                        ),
                        Text(
                          'Ask stock, shortages, or log deductions...',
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
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primary(isDark),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.chat_bubble_outline_rounded,
                          size: 12,
                          color: Colors.white,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Ask AI',
                          style: AppTypography.label(
                            isDark,
                            size: 11,
                            weight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ],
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
