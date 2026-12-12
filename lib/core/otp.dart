import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;

import 'crypto/aes_gcm.dart' show randomBytes;
import 'models.dart';
import '../l10n/l10n.dart';

/// A user-facing error: the message is already in the interface language.
class AppError implements Exception {
  const AppError(this.message);
  final String message;
  @override
  String toString() => message;
}

const _base32Alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

String toBase32(List<int> bytes) {
  var value = 0;
  var bits = 0;
  final out = StringBuffer();
  for (final byte in bytes) {
    value = ((value << 8) | byte) & 0xFFFFFFFF;
    bits += 8;
    while (bits >= 5) {
      out.write(_base32Alphabet[(value >> (bits - 5)) & 31]);
      bits -= 5;
    }
  }
  if (bits > 0) out.write(_base32Alphabet[(value << (5 - bits)) & 31]);
  return out.toString();
}

Uint8List fromBase32(String input) {
  final text = input.replaceAll(' ', '').replaceAll(RegExp(r'=+$'), '').toUpperCase();
  final out = BytesBuilder(copy: false);
  var value = 0;
  var bits = 0;
  for (var i = 0; i < text.length; i++) {
    final index = _base32Alphabet.indexOf(text[i]);
    if (index < 0) throw const FormatException('Invalid character found');
    value = ((value << 5) | index) & 0xFFFF;
    bits += 5;
    if (bits >= 8) {
      out.addByte((value >> (bits - 8)) & 0xFF);
      bits -= 8;
    }
  }
  return out.toBytes();
}

String normalizeSecret(String secret) {
  return secret.replaceAll(RegExp(r'[\s-]'), '').replaceAll(RegExp(r'=+$'), '').toUpperCase();
}

String assertSecret(String secret) {
  final normalized = normalizeSecret(secret);
  if (normalized.length < 8) throw AppError(tr('Khóa bí mật quá ngắn.'));
  if (!RegExp(r'^[A-Z2-7]+$').hasMatch(normalized)) {
    throw AppError(tr('Khóa bí mật phải là chuỗi Base32.'));
  }
  fromBase32(normalized);
  return normalized;
}

String _uuidV4() {
  final b = randomBytes(16);
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final hex = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
      '${hex.substring(16, 20)}-${hex.substring(20)}';
}

int nowMs() => DateTime.now().millisecondsSinceEpoch;

Account createAccount(AccountDraft draft) {
  return Account(
    id: _uuidV4(),
    issuer: draft.issuer.trim(),
    label: draft.label.trim(),
    secret: assertSecret(draft.secret),
    algorithm: draft.algorithm,
    digits: draft.digits,
    period: draft.period,
    type: draft.type,
    counter: draft.counter,
    pinned: draft.pinned ?? false,
    createdAt: nowMs(),
  );
}

AccountDraft buildDraft(AccountDraft input) {
  final issuer = input.issuer.trim();
  final label = input.label.trim();
  if (label.isEmpty) throw AppError(tr('Hãy nhập tên tài khoản.'));
  if (input.digits != 6 && input.digits != 8) throw AppError(tr('Chỉ hỗ trợ mã 6 hoặc 8 chữ số.'));
  if (input.period < 1 || input.period > 180) {
    throw AppError(tr('Chu kỳ phải từ 1 đến 180 giây.'));
  }
  final secret = assertSecret(input.secret);
  final hotp = input.type == OtpType.hotp;
  return AccountDraft(
    issuer: issuer,
    label: label,
    secret: secret,
    algorithm: input.algorithm,
    digits: input.digits,
    period: hotp ? 30 : input.period,
    type: input.type,
    counter: hotp ? (input.counter ?? 0).clamp(0, 1 << 53) : null,
  );
}

// --- otpauth:// URIs (same grammar as the `otpauth` JS library) --------------

final _uriRegex = RegExp(
  r'^otpauth:\/\/([ht]otp)\/(.+)\?([A-Z0-9.~_-]+=[^?&]*(?:&[A-Z0-9.~_-]+=[^?&]*)*)$',
  caseSensitive: false,
);
final _secretRegex = RegExp(r'^[2-7A-Z]+=*$', caseSensitive: false);
final _algorithmRegex = RegExp(r'^SHA(?:1|224|256|384|512|3-224|3-256|3-384|3-512)$', caseSensitive: false);
final _integerRegex = RegExp(r'^[+-]?\d+$');
final _positiveIntegerRegex = RegExp(r'^\+?[1-9]\d*$');

class _UriError implements Exception {}

String _decode(String value) {
  try {
    return Uri.decodeComponent(value);
  } catch (_) {
    throw _UriError();
  }
}

class _ParsedUri {
  _ParsedUri(this.type, this.label, this.issuer, this.secret, this.algorithm, this.digits, this.period, this.counter);
  final String type;
  final String label;
  final String issuer;
  final String secret;
  final String algorithm;
  final int digits;
  final int period;
  final int? counter;
}

/// Mirrors `OTPAuth.URI.parse`: throws on anything the library would reject.
_ParsedUri _parseUri(String uri) {
  final match = _uriRegex.firstMatch(uri);
  if (match == null) throw _UriError();
  final type = match.group(1)!.toLowerCase();
  final rawLabel = match.group(2)!;
  final labelSplit = RegExp(r'(?::|%3A) *(.+)', caseSensitive: false).firstMatch(rawLabel);
  final labelParts = labelSplit == null
      ? [_decode(rawLabel)]
      : [_decode(rawLabel.substring(0, labelSplit.start)), _decode(labelSplit.group(1)!)];
  final params = <String, String>{};
  for (final pair in match.group(3)!.split('&')) {
    final eq = pair.indexOf('=');
    params[_decode(pair.substring(0, eq)).toLowerCase()] = _decode(pair.substring(eq + 1));
  }

  int? counter;
  var period = 30;
  if (type == 'hotp') {
    final raw = params['counter'];
    if (raw == null || !_integerRegex.hasMatch(raw)) throw _UriError();
    counter = int.parse(raw.replaceFirst('+', ''));
  } else {
    final raw = params['period'];
    if (raw != null) {
      if (!_positiveIntegerRegex.hasMatch(raw)) throw _UriError();
      period = int.parse(raw.replaceFirst('+', ''));
    }
  }

  String label;
  var issuer = '';
  if (labelParts.length == 2) {
    label = labelParts[1];
    final param = params['issuer'];
    issuer = (param == null || param.isEmpty) ? labelParts[0] : param;
  } else {
    label = labelParts[0];
    issuer = params['issuer'] ?? '';
  }

  final secret = params['secret'];
  if (secret == null || !_secretRegex.hasMatch(secret)) throw _UriError();

  var algorithm = 'SHA1';
  final algParam = params['algorithm'];
  if (algParam != null) {
    if (!_algorithmRegex.hasMatch(algParam)) throw _UriError();
    algorithm = algParam.toUpperCase();
  }

  var digits = 6;
  final digitsParam = params['digits'];
  if (digitsParam != null) {
    if (!_positiveIntegerRegex.hasMatch(digitsParam)) throw _UriError();
    digits = int.parse(digitsParam.replaceFirst('+', ''));
  }
  return _ParsedUri(type, label, issuer, secret, algorithm, digits, period, counter);
}

AccountDraft draftFromOtpauth(String uri) {
  _ParsedUri parsed;
  String secret;
  try {
    parsed = _parseUri(uri.trim());
    secret = toBase32(fromBase32(parsed.secret));
  } on Object {
    throw AppError(tr('Liên kết otpauth không hợp lệ.'));
  }

  if (parsed.digits != 6 && parsed.digits != 8) throw AppError(tr('Số chữ số không được hỗ trợ.'));
  final label = parsed.label.trim().isEmpty ? tr('tài khoản') : parsed.label.trim();
  final checkedSecret = assertSecret(secret);
  final algorithm = Algorithm.parse(parsed.algorithm);
  if (algorithm == null) throw AppError(tr('Thuật toán không được hỗ trợ.'));
  final hotp = parsed.type == 'hotp';
  return buildDraft(
    AccountDraft(
      issuer: parsed.issuer.trim(),
      label: label,
      secret: checkedSecret,
      algorithm: algorithm,
      digits: parsed.digits,
      period: hotp ? 30 : parsed.period,
      type: hotp ? OtpType.hotp : OtpType.totp,
      counter: parsed.counter,
    ),
  );
}

String toOtpauth(AccountDraft account) {
  final secret = toBase32(fromBase32(assertSecret(account.secret)));
  String e(Object value) => Uri.encodeComponent(value.toString());
  final head = account.issuer.isNotEmpty
      ? '${e(account.issuer)}:${e(account.label)}?issuer=${e(account.issuer)}&'
      : '${e(account.label)}?';
  final tail = account.type == OtpType.hotp ? 'counter=${e(account.counter ?? 0)}' : 'period=${e(account.period)}';
  return 'otpauth://${account.type.id}/$head'
      'secret=${e(secret)}&algorithm=${e(account.algorithm.id)}&digits=${e(account.digits)}&$tail';
}

// --- HOTP / TOTP (RFC 4226 / RFC 6238) ----------------------------------------

String _hotp(Uint8List key, int counter, Algorithm algorithm, int digits) {
  final message = Uint8List(8);
  var value = counter;
  for (var i = 7; i >= 0; i--) {
    message[i] = value & 0xff;
    value = value >> 8;
  }
  final hash = switch (algorithm) {
    Algorithm.sha1 => crypto.sha1,
    Algorithm.sha256 => crypto.sha256,
    Algorithm.sha512 => crypto.sha512,
  };
  final digest = crypto.Hmac(hash, key).convert(message).bytes;
  final offset = digest[digest.length - 1] & 0x0f;
  final binary =
      ((digest[offset] & 0x7f) << 24) |
      ((digest[offset + 1] & 0xff) << 16) |
      ((digest[offset + 2] & 0xff) << 8) |
      (digest[offset + 3] & 0xff);
  var mod = 1;
  for (var i = 0; i < digits; i++) {
    mod *= 10;
  }
  return (binary % mod).toString().padLeft(digits, '0');
}

String generateCode(AccountDraft account, [int? at]) {
  final key = fromBase32(assertSecret(account.secret));
  if (account.type == OtpType.hotp) {
    return _hotp(key, account.counter ?? 0, account.algorithm, account.digits);
  }
  final timestamp = at ?? nowMs();
  final counter = (timestamp / 1000 / account.period).floor();
  return _hotp(key, counter, account.algorithm, account.digits);
}

String? tryGenerate(AccountDraft account, [int? at]) {
  try {
    return generateCode(account, at);
  } catch (_) {
    return null;
  }
}
