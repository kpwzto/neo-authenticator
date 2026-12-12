import 'dart:io';

import 'package:authenticator_app/l10n/l10n.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every `tr('…')` in lib/, as the text the code passes at run time.
Set<String> sourceStrings() {
  final call = RegExp(r"\btr\(\s*'((?:[^'\\]|\\.)*)'");
  final found = <String>{};
  for (final file in Directory('lib').listSync(recursive: true).whereType<File>()) {
    if (!file.path.endsWith('.dart') || file.path.contains('${Platform.pathSeparator}l10n${Platform.pathSeparator}')) {
      continue;
    }
    for (final match in call.allMatches(file.readAsStringSync())) {
      found.add(
        match[1]!.replaceAllMapped(
          RegExp(r'\\(.)'),
          (m) => switch (m[1]!) {
            'n' => '\n',
            't' => '\t',
            final other => other,
          },
        ),
      );
    }
  }
  return found;
}

Set<String> slots(String text) => {for (final m in RegExp(r'\{(\d+)').allMatches(text)) m[1]!};

void main() {
  tearDown(() => useLanguage(AppLanguage.vi));

  test('mọi chuỗi trong mã nguồn đều có bản dịch ở cả sáu ngôn ngữ', () {
    final sources = sourceStrings();
    expect(sources.length, greaterThan(300));
    for (final language in AppLanguage.values) {
      final table = translationsOf(language);
      if (language == AppLanguage.vi) {
        expect(table, isNull);
        continue;
      }
      final missing = sources.difference(table!.keys.toSet());
      expect(missing, isEmpty, reason: '${language.code} thiếu bản dịch');
      for (final entry in table.entries) {
        expect(entry.value.trim(), isNotEmpty, reason: '${language.code}: ${entry.key}');
        expect(slots(entry.value), slots(entry.key), reason: '${language.code}: ${entry.key}');
      }
    }
  });

  test('chọn ngôn ngữ: theo lựa chọn, rồi theo hệ thống, cuối cùng là tiếng Anh', () {
    expect(resolveLanguage(AppLanguage.ja, ['vi']), AppLanguage.ja);
    expect(resolveLanguage(null, ['fr', 'ko', 'vi']), AppLanguage.ko);
    expect(resolveLanguage(null, ['ZH']), AppLanguage.zh);
    expect(resolveLanguage(null, ['fr', 'de']), AppLanguage.en);
    expect(resolveLanguage(null, []), AppLanguage.en);
  });

  test('tr: thay tham số và chọn dạng số ít, số nhiều', () {
    expect(tr('{0} tài khoản', [3]), '3 tài khoản');

    useLanguage(AppLanguage.en);
    expect(tr('{0} tài khoản', [1]), '1 account');
    expect(tr('{0} tài khoản', [8]), '8 accounts');
    expect(tr('Chuỗi không có trong bảng'), 'Chuỗi không có trong bảng');

    useLanguage(AppLanguage.ru);
    final forms = {
      for (final n in [1, 2, 5, 11, 21, 22, 25]) n: tr('{0} tài khoản', [n]).split(' ').last,
    };
    expect(forms[1], forms[21]);
    expect(forms[2], forms[22]);
    expect(forms[5], forms[11]);
    expect(forms[5], forms[25]);
    expect({forms[1], forms[2], forms[5]}.length, 3);

    useLanguage(AppLanguage.ja);
    expect(tr('{0} tài khoản', [8]), contains('8'));
  });
}
