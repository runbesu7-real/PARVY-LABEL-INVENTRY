import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Owns the application's [ThemeMode] preference and change notifications,
/// decoupled from Google Sheets persistence and navigation shells.
class ThemeController {
  static const String _prefKeyThemeMode = 'app_theme_mode';

  static final ThemeController _instance = ThemeController._internal();
  factory ThemeController() => _instance;
  ThemeController._internal();

  final ValueNotifier<ThemeMode> modeNotifier = ValueNotifier<ThemeMode>(ThemeMode.system);
  Future<void>? _initFuture;

  ThemeMode get mode => modeNotifier.value;

  Future<void> init() => _initFuture ??= _load();

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_prefKeyThemeMode);
      if (saved != null && saved.isNotEmpty) {
        _apply(saved);
      }
    } catch (e) {
      debugPrint('ThemeController load notice: $e');
    }
  }

  Future<void> setMode(ThemeMode mode) async {
    final str = switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };
    _apply(str);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefKeyThemeMode, str);
    } catch (e) {
      debugPrint('ThemeController save notice: $e');
    }
  }

  void _apply(String raw) {
    modeNotifier.value = switch (raw) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  }
}
