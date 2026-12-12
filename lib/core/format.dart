import 'otp.dart' show AppError;
import '../l10n/l10n.dart';

int secondsLeft(int period, int now) {
  final span = period * 1000;
  final into = ((now % span) + span) % span;
  return ((span - into) / 1000).ceil();
}

double elapsedFraction(int period, int now) {
  final span = period * 1000;
  return (((now % span) + span) % span) / span;
}

const _accents = {
  'a': 'àáạảãâầấậẩẫăằắặẳẵ',
  'e': 'èéẹẻẽêềếệểễ',
  'i': 'ìíịỉĩ',
  'o': 'òóọỏõôồốộổỗơờớợởỡ',
  'u': 'ùúụủũưừứựửữ',
  'y': 'ỳýỵỷỹ',
  'd': 'đ',
  'c': 'ç',
  'n': 'ñ',
};

final Map<String, String> _fold = {
  for (final entry in _accents.entries)
    for (final ch in entry.value.split('')) ch: entry.key,
};

/// Lowercases and strips diacritics so "dang nhap" finds "Đăng nhập".
String fold(String value) {
  final lower = value.toLowerCase();
  final out = StringBuffer();
  for (final rune in lower.runes) {
    final ch = String.fromCharCode(rune);
    // Combining diacritical marks (U+0300–U+036F) are dropped.
    if (rune >= 0x300 && rune <= 0x36f) continue;
    out.write(_fold[ch] ?? ch);
  }
  return out.toString();
}

String errorMessage(Object? error) {
  if (error is AppError && error.message.trim().isNotEmpty) return error.message;
  if (error is String && error.trim().isNotEmpty) return error;
  return tr('Đã xảy ra lỗi.');
}

String twoDigits(int value) => value.toString().padLeft(2, '0');

String timeHm(DateTime time) => '${twoDigits(time.hour)}:${twoDigits(time.minute)}';
