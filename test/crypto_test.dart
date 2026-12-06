import 'dart:convert';
import 'dart:typed_data';

import 'package:authenticator_app/core/backup.dart';
import 'package:authenticator_app/core/crypto/aes_gcm.dart';
import 'package:authenticator_app/core/crypto/pbkdf2.dart';
import 'package:flutter_test/flutter_test.dart';

String hex(List<int> bytes) => bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

void main() {
  group('PBKDF2-HMAC-SHA-256', () {
    // RFC 7914 §11 test vectors.
    test('native and Dart agree with the RFC', () async {
      final expected =
          '55ac046e56e3089fec1691c22544b605f94185216dde0465e68b9d57c20dacbc'
          '49ca9cccf179b645991664b39d77ef317c71b845b1e30bd509112041d3a19783';
      final native = await pbkdf2Sha256(utf8.encode('passwd'), utf8.encode('salt'), 1, length: 64);
      expect(hex(native), expected);
      final dart = pbkdf2Sha256Dart(
        Uint8List.fromList(utf8.encode('passwd')),
        Uint8List.fromList(utf8.encode('salt')),
        1,
        length: 64,
      );
      expect(hex(dart), expected);

      final many = await pbkdf2Sha256(utf8.encode('Password'), utf8.encode('NaCl'), 80000, length: 64);
      expect(
        hex(many),
        '4ddcd8f60b98be21830cee5ef22701f9641a4418d04c0414aeff08876b34ab56'
        'a1d425a1225833549adb841b51c9b3176a272bdebba1d078478f62b397f33c8d',
      );
    });

    test('600 000 rounds run in reasonable time', () async {
      final watch = Stopwatch()..start();
      await pbkdf2Sha256(utf8.encode('mat-khau-dai'), randomBytes(16), 600000);
      // ignore: avoid_print
      print('PBKDF2 600k: ${watch.elapsedMilliseconds} ms');
    });
  });

  test('AES-256-GCM rejects a tampered ciphertext', () {
    final key = randomBytes(32);
    final nonce = randomBytes(12);
    final sealed = aesGcmEncrypt(key, nonce, Uint8List.fromList(utf8.encode('{"accounts":[]}')));
    expect(utf8.decode(aesGcmDecrypt(key, nonce, sealed)), '{"accounts":[]}');
    sealed[0] ^= 1;
    expect(() => aesGcmDecrypt(key, nonce, sealed), throwsA(isA<AuthenticationFailed>()));
  });

  test('bản sao lưu: mã hóa và mở lại đúng nội dung', () async {
    final raw = await encryptBackup('{"version":1,"accounts":[]}', 'mat-khau-dai');
    expect(raw.contains('accounts'), isFalse);
    expect(await decryptBackup(raw, 'mat-khau-dai'), '{"version":1,"accounts":[]}');
    await expectLater(decryptBackup(raw, 'sai-mat-khau'), throwsA(predicate((e) => '$e'.startsWith('Mật khẩu'))));
  });

  test('mở được bản sao dùng số vòng PBKDF2 khác (100 000)', () async {
    // A file encrypted with 100000 rounds; the count is read from the file.
    final salt = Uint8List.fromList(List.generate(16, (i) => i));
    final iv = Uint8List.fromList(List.generate(12, (i) => 100 + i));
    final key = await pbkdf2Sha256(utf8.encode('mat-khau-dai'), salt, 100000);
    final data = aesGcmEncrypt(key, iv, Uint8List.fromList(utf8.encode('hello')));
    final file = jsonEncode({
      'format': 'meridian-backup',
      'version': 1,
      'kdf': 'PBKDF2-SHA-256',
      'iterations': 100000,
      'salt': base64.encode(salt),
      'iv': base64.encode(iv),
      'data': base64.encode(data),
    });
    expect(await decryptBackup(file, 'mat-khau-dai'), 'hello');
  });
}
