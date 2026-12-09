import 'package:material_ui/material_ui.dart';
import 'package:nocapsender/domain/models/settings_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persisted Light / Dark / System theme controller.
class ThemeController extends ChangeNotifier {
  ThemeController({this._prefs});

  static const String _prefKey = 'nocapsender.theme_mode';

  SharedPreferences? _prefs;
  AppThemePreference _preference = AppThemePreference.system;

  AppThemePreference get preference => _preference;
  ThemeMode get themeMode => _preference.themeMode;

  Future<void> load() async {
    _prefs ??= await SharedPreferences.getInstance();
    final savedName = _prefs!.getString(_prefKey);
    if (savedName != null) {
      for (final opt in AppThemePreference.values) {
        if (opt.name == savedName) {
          _preference = opt;
          notifyListeners();
          break;
        }
      }
    }
  }

  Future<void> setPreference(AppThemePreference preference) async {
    if (_preference == preference) return;
    _preference = preference;
    notifyListeners();
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.setString(_prefKey, preference.name);
  }
}
