import 'package:flutter/material.dart';

// ═══════════════════════════════════════════════════════════════════════════════
// Colour theme config — review before merge
// ═══════════════════════════════════════════════════════════════════════════════

class ThemeProvider extends ChangeNotifier {
  ThemeMode _mode = ThemeMode.system;
  ThemeMode get mode => _mode;

  /// Switches to the opposite of [current], the brightness now on screen.
  /// Passed in because [mode] is [ThemeMode.system] until the first toggle.
  void toggle(Brightness current) {
    _mode = current == Brightness.dark ? ThemeMode.light : ThemeMode.dark;
    notifyListeners();
  }
}
