import 'package:shared_preferences/shared_preferences.dart';

class SpeechSettingsStore {
  SpeechSettingsStore({Future<SharedPreferences>? preferences})
    : _preferences = preferences;

  static const String _reviewBeforeSendKey = 'speech_review_before_send';

  final Future<SharedPreferences>? _preferences;

  Future<bool> loadReviewBeforeSend() async {
    final preferences = await (_preferences ?? SharedPreferences.getInstance());
    return preferences.getBool(_reviewBeforeSendKey) ?? false;
  }

  Future<void> saveReviewBeforeSend(bool value) async {
    final preferences = await (_preferences ?? SharedPreferences.getInstance());
    await preferences.setBool(_reviewBeforeSendKey, value);
  }
}
