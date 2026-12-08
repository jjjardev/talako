import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/app_logger.dart';

class ThemeProvider extends ChangeNotifier {
  static const String _key = 'theme_mode';
  static const String _modeKey = 'theme_mode_name';
  ThemeMode _themeMode;

  ThemeMode get themeMode => _themeMode;

  /// Effective darkness given the platform brightness (DA-12): under
  /// ThemeMode.system this follows the platform, unlike a raw ==dark check.
  bool isDarkFor(Brightness platform) =>
      _themeMode == ThemeMode.dark ||
      (_themeMode == ThemeMode.system && platform == Brightness.dark);

  ThemeProvider({ThemeMode? initialMode})
    : _themeMode = initialMode ?? ThemeMode.system;

  /// First run (nothing stored) follows the system (DA-12); previously this
  /// forced Dark even though a System option exists.
  static ThemeMode loadMode(SharedPreferences prefs) {
    final stored = prefs.getString(_modeKey);
    if (stored != null) {
      for (final mode in ThemeMode.values) {
        if (mode.name == stored) return mode;
      }
    }
    final legacy = prefs.getBool(_key);
    if (legacy != null) return legacy ? ThemeMode.dark : ThemeMode.light;
    return ThemeMode.system;
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (_themeMode == mode) return;
    _themeMode = mode;
    // B-22: notify first (optimistic UI), persist after; a persistence
    // failure is logged but never leaves the UI waiting on disk.
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_modeKey, mode.name);
      if (mode != ThemeMode.system) {
        await prefs.setBool(_key, mode == ThemeMode.dark);
      }
    } catch (e, s) {
      logError('theme-persist', e, s);
    }
  }
}
