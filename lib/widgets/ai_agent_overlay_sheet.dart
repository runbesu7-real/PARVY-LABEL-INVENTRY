import 'package:flutter/material.dart';
import '../screens/ai_chat_screen.dart';

/// Legacy overlay sheet deprecated in favor of unified full-screen [AiChatScreen].
/// Retained as a thin wrapper for backwards compatibility.
class AiAgentOverlaySheet extends StatelessWidget {
  final void Function(int tabIndex, {String? preselectedProduct})? onNavigateToTab;

  const AiAgentOverlaySheet({
    super.key,
    this.onNavigateToTab,
  });

  static Future<void> show(
    BuildContext context, {
    void Function(int tabIndex, {String? preselectedProduct})? onNavigateToTab,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => FractionallySizedBox(
        heightFactor: 0.92,
        child: ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          child: AiChatScreen(
            isEmbedded: true,
            onNavigateToTab: onNavigateToTab,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AiChatScreen(
      isEmbedded: true,
      onNavigateToTab: onNavigateToTab,
    );
  }
}
