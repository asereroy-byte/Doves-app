import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Small on-device settings: theme, welcome screens seen, data saver.
class SettingsStore extends ChangeNotifier {
  final SharedPreferences _p;
  SettingsStore(this._p);

  static Future<SettingsStore> load() async => SettingsStore(await SharedPreferences.getInstance());

  ThemeMode get themeMode => switch (_p.getString('theme')) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };
  set themeMode(ThemeMode m) {
    _p.setString('theme', m.name);
    notifyListeners();
  }

  bool get welcomed => _p.getBool('welcomed') ?? false;
  set welcomed(bool v) {
    _p.setBool('welcomed', v);
    notifyListeners();
  }

  bool get dataSaver => _p.getBool('dataSaver') ?? false;
  set dataSaver(bool v) {
    _p.setBool('dataSaver', v);
    notifyListeners();
  }
}
