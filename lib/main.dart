import 'package:flutter/material.dart';

import 'screens/navigation_shell.dart';
import 'services/ai_agent_service.dart';
import 'services/google_sheets_service.dart';
import 'theme/app_theme.dart';
import 'theme/theme_controller.dart';
import 'widgets/quantix_ui.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  ThemeController().init();
  LiquidGlassController.instance.init();
  GoogleSheetsService().init();
  AiAgentService().init();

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

  runApp(const RdaApp());
}

class RdaApp extends StatelessWidget {
  const RdaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: ThemeController().modeNotifier,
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
