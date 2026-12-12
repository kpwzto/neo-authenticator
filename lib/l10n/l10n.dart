import 'dart:ui' show PlatformDispatcher;

import 'package:shared_preferences/shared_preferences.dart';

import 'en.dart';
import 'es.dart';
import 'ja.dart';
import 'ko.dart';
import 'ru.dart';
import 'zh.dart';

/// Languages of the interface. The source text in the code is Vietnamese; the
/// other languages are tables keyed by that text.
enum AppLanguage {
  en('en', 'English'),
  vi('vi', 'Tiếng Việt'),
  ja('ja', '日本語'),
  zh('zh', '简体中文'),
  ko('ko', '한국어'),
  es('es', 'Español'),
  ru('ru', 'Русский');

  const AppLanguage(this.code, this.label);

  /// ISO 639-1 code, as the system reports it.
  final String code;

  /// The language's own name, shown in the picker whatever the current language.
  final String label;

  static AppLanguage? byCode(String? code) {
    for (final language in values) {
      if (language.code == code) return language;
    }
    return null;
  }
}

const _languageKey = 'authenticator.language';

/// The language picked in settings; null follows the system.
Future<AppLanguage?> readLanguageChoice() async {
  final prefs = await SharedPreferences.getInstance();
  return AppLanguage.byCode(prefs.getString(_languageKey));
}

Future<void> writeLanguageChoice(AppLanguage? choice) async {
  final prefs = await SharedPreferences.getInstance();
  if (choice == null) {
    await prefs.remove(_languageKey);
  } else {
    await prefs.setString(_languageKey, choice.code);
  }
}

/// The picked language, or the first system language the app has, or English.
AppLanguage resolveLanguage(AppLanguage? choice, Iterable<String> systemLanguageCodes) {
  if (choice != null) return choice;
  for (final code in systemLanguageCodes) {
    final language = AppLanguage.byCode(code.toLowerCase());
    if (language != null) return language;
  }
  return AppLanguage.en;
}

/// The languages set on the device, most wanted first.
List<String> systemLanguageCodes() => [for (final locale in PlatformDispatcher.instance.locales) locale.languageCode];

/// Until the app picks one at start-up the source text is used as is.
AppLanguage _active = AppLanguage.vi;

AppLanguage get activeLanguage => _active;

void useLanguage(AppLanguage language) => _active = language;

Map<String, String>? _table(AppLanguage language) => switch (language) {
  AppLanguage.vi => null,
  AppLanguage.en => en,
  AppLanguage.ja => ja,
  AppLanguage.zh => zh,
  AppLanguage.ko => ko,
  AppLanguage.es => es,
  AppLanguage.ru => ru,
};

/// The table of a language, for tests. Vietnamese has none.
Map<String, String>? translationsOf(AppLanguage language) => _table(language);

final _slot = RegExp(r'\{(\d+)(?:\|([^{}]*))?\}');

/// [source] in the active language, with `{0}`, `{1}`… replaced by [args].
///
/// A translation may also pick a word by number: `{0|account|accounts}` (one,
/// other) or three forms for Russian (one, few, many).
String tr(String source, [List<Object?> args = const []]) {
  final text = _table(_active)?[source] ?? (_active == AppLanguage.vi ? source : en[source] ?? source);
  if (args.isEmpty) return text;
  return text.replaceAllMapped(_slot, (match) {
    final index = int.parse(match[1]!);
    if (index >= args.length) return match[0]!;
    final value = args[index];
    final forms = match[2]?.split('|');
    if (forms == null) return '$value';
    return forms[_pluralIndex(value, forms.length)];
  });
}

int _pluralIndex(Object? value, int forms) {
  final n = value is num ? value.abs().toInt() : null;
  if (n == null) return forms - 1;
  if (forms == 2) return n == 1 ? 0 : 1;
  if (forms == 3) {
    final mod10 = n % 10, mod100 = n % 100;
    if (mod10 == 1 && mod100 != 11) return 0;
    if (mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14)) return 1;
    return 2;
  }
  return forms - 1;
}
