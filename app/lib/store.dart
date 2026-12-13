// Small wrapper around shared_preferences: best scores and the last name and class code.
import 'package:shared_preferences/shared_preferences.dart';

import 'game/engine.dart';

class Store {
  static SharedPreferences? _prefs;

  static Future<void> init() async {
    try {
      _prefs = await SharedPreferences.getInstance();
    } catch (_) {
      _prefs = null; // The game still works without saved scores.
    }
  }

  static int best(GameMode mode) => _prefs?.getInt('best_${mode.name}') ?? 0;
  static void setBest(GameMode mode, int score) => _prefs?.setInt('best_${mode.name}', score);
  static String text(String key) => _prefs?.getString(key) ?? '';
  static void setText(String key, String value) => _prefs?.setString(key, value);
}
