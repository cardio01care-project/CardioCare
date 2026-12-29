import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class DisplayTheme extends ChangeNotifier {
  DisplayTheme(this._preferences)
      : _mode = switch (_preferences?.getString(_key)) {
          'dark' => ThemeMode.dark,
          'system' => ThemeMode.system,
          _ => ThemeMode.light,
        };

  static const _key = 'display_theme';
  final SharedPreferences? _preferences;
  ThemeMode _mode;

  ThemeMode get mode => _mode;

  Future<bool> select(ThemeMode mode) async {
    if (mode != _mode) {
      _mode = mode;
      notifyListeners();
    }
    return await _preferences?.setString(_key, mode.name) ?? true;
  }
}
