import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

class LocaleController extends ValueNotifier<Locale> {
  LocaleController({Future<SharedPreferences?>? preferences})
    : _preferences = preferences,
      super(const Locale('zh', 'CN'));

  static const _localeKey = 'mobile_locale';
  final Future<SharedPreferences?>? _preferences;

  Future<SharedPreferences> get _prefs async =>
      (await (_preferences ?? SharedPreferences.getInstance()))!;

  String _encode(Locale locale) {
    final country = locale.countryCode;
    return country == null || country.isEmpty
        ? locale.languageCode
        : '${locale.languageCode}_$country';
  }

  Locale _decode(String value) {
    final parts = value.split('_');
    if (parts.length == 2) {
      return Locale(parts[0], parts[1]);
    }
    return Locale(parts[0]);
  }

  Future<void> loadPreferredLocale() async {
    final prefs = await _prefs;
    final stored = prefs.getString(_localeKey);
    if (stored != null) {
      value = _decode(stored);
    }
  }

  Future<void> setLocale(Locale locale) async {
    final prefs = await _prefs;
    await prefs.setString(_localeKey, _encode(locale));
    value = locale;
  }
}
