import 'dart:convert';
import 'dart:typed_data';

import 'crypto/aes_gcm.dart';
import 'crypto/pbkdf2.dart';
import 'models.dart';
import 'otp.dart';
import '../l10n/l10n.dart';

/// PBKDF2 rounds for backups and the Drive sync file. Files record their own
/// count, so older files with fewer rounds still open.
const backupIterations = 600000;

Future<String> encryptBackup(String json, String password, {int iterations = backupIterations}) async {
  if (password.length < 8) throw AppError(tr('Mật khẩu bản sao cần ít nhất 8 ký tự.'));
  final salt = randomBytes(16);
  final iv = randomBytes(12);
  final key = await pbkdf2Sha256(utf8.encode(password), salt, iterations);
  try {
    final cipher = aesGcmEncrypt(key, iv, Uint8List.fromList(utf8.encode(json)));
    final payload = <String, Object>{
      'format': 'meridian-backup',
      'version': 1,
      'kdf': 'PBKDF2-SHA-256',
      'iterations': iterations,
      'salt': base64.encode(salt),
      'iv': base64.encode(iv),
      'data': base64.encode(cipher),
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  } finally {
    zeroize(key);
  }
}

AppError get _notBackup => AppError(tr('Tệp không phải bản sao Authenticator.'));

Future<String> decryptBackup(String raw, String password) async {
  Object? parsed;
  try {
    parsed = jsonDecode(raw);
  } catch (_) {
    throw _notBackup;
  }
  if (parsed is! Map || parsed['format'] != 'meridian-backup' || parsed['version'] != 1) {
    throw _notBackup;
  }
  final iterations = parsed['iterations'];
  if (iterations is! int || iterations < 100000 || iterations > 2000000) {
    throw AppError(tr('Bản sao dùng thông số không hợp lệ.'));
  }
  Uint8List? key;
  try {
    final salt = base64.decode(parsed['salt'] as String);
    final iv = base64.decode(parsed['iv'] as String);
    final data = base64.decode(parsed['data'] as String);
    key = await pbkdf2Sha256(utf8.encode(password), salt, iterations);
    final plain = aesGcmDecrypt(key, iv, data);
    return utf8.decode(plain);
  } catch (_) {
    throw AppError(tr('Mật khẩu không đúng hoặc tệp đã hỏng.'));
  } finally {
    zeroize(key);
  }
}

bool isBackupFile(String raw) {
  try {
    final parsed = jsonDecode(raw);
    return parsed is Map && parsed['format'] == 'meridian-backup';
  } catch (_) {
    return false;
  }
}

String exportBody(List<Account> accounts) => jsonEncode({
  'version': 1,
  'accounts': [for (final account in accounts) account.toJson()],
});
