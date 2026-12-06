import 'dart:convert';
import 'dart:io';

import 'package:authenticator_app/core/system_keyring.dart';
import 'package:authenticator_app/core/vault_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory dir;
  late MemoryKeyring keyring;
  late VaultStore store;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('vault-test');
    keyring = MemoryKeyring();
    store = VaultStore(directory: dir, keyring: keyring);
  });

  tearDown(() => dir.delete(recursive: true));

  File file(String name) => File(p.join(dir.path, name));

  test('két mới: tạo khóa, lưu vào tệp và keychain, nội dung được mã hóa', () async {
    expect((await store.status()).unlocked, isTrue);
    expect(await store.load(), defaultVault);
    await store.save('{"version":1,"accounts":[{"secret":"JBSWY3DPEHPK3PXP"}]}');
    final blob = await file('vault.bin').readAsBytes();
    expect(ascii.decode(blob.sublist(0, 4)), 'MRD1');
    expect(latin1.decode(blob).contains('JBSWY3'), isFalse);
    expect((await file('vault.key').readAsBytes()).length, 32);
    expect(keyring.value, isNotNull);

    // Another process (fresh session) opens the same vault from the key file.
    final again = VaultStore(directory: dir, keyring: keyring);
    expect(await again.load(), contains('JBSWY3DPEHPK3PXP'));
  });

  test('khôi phục khóa từ keychain khi tệp khóa mất', () async {
    await store.load();
    await store.save('{"version":1,"accounts":[],"x":1}');
    await file('vault.key').delete();
    final again = VaultStore(directory: dir, keyring: keyring);
    expect(await again.load(), contains('"x":1'));
    expect(await file('vault.key').exists(), isTrue);
  });

  test('đặt mật khẩu: xóa khóa trần, khóa két, mở lại bằng mật khẩu', () async {
    await store.load();
    await store.save('{"version":1,"accounts":[],"x":2}');
    await expectLater(store.setPassphrase('short'), throwsA(predicate((e) => '$e'.contains('8 ký tự'))));
    await store.setPassphrase('mat-khau-dai');
    expect(await file('vault.key').exists(), isFalse);
    expect(keyring.value, isNull);
    final meta = jsonDecode(await file('vault.meta.json').readAsString()) as Map;
    expect(meta['iterations'], kdfIterations);
    expect(meta.keys, containsAll(['version', 'salt', 'nonce', 'wrapped_key']));

    await store.lock();
    expect((await store.status()).unlocked, isFalse);
    await expectLater(store.load(), throwsA(predicate((e) => '$e' == 'Két đang khóa.')));
    await expectLater(store.unlock('sai-mat-khau'), throwsA(predicate((e) => '$e' == 'Mật khẩu không đúng.')));
    await store.unlock('mat-khau-dai');
    expect(await store.load(), contains('"x":2'));

    // Changing needs the current passphrase.
    await expectLater(
      store.setPassphrase('mat-khau-moi-1'),
      throwsA(predicate((e) => '$e' == 'Nhập mật khẩu hiện tại.')),
    );
    await store.setPassphrase('mat-khau-moi-1', current: 'mat-khau-dai');
    await store.lock();
    await store.unlock('mat-khau-moi-1');
    expect(await store.load(), contains('"x":2'));
  });

  test('gỡ mật khẩu: khóa trở lại tệp và keychain', () async {
    await store.load();
    await store.setPassphrase('mat-khau-dai');
    await store.clearPassphrase('mat-khau-dai');
    expect(await file('vault.meta.json').exists(), isFalse);
    expect(await file('vault.key').exists(), isTrue);
    expect(keyring.value, isNotNull);
    expect((await store.status()).hasPassphrase, isFalse);
  });

  test('chặn đoán mật khẩu: sau 5 lần sai phải chờ', () async {
    await store.load();
    await store.setPassphrase('mat-khau-dai');
    await store.lock();
    for (var i = 0; i < 5; i++) {
      await expectLater(store.unlock('sai-$i-xxxxx'), throwsA(anything));
    }
    await expectLater(store.unlock('mat-khau-dai'), throwsA(predicate((e) => '$e' == 'Thử lại sau vài giây.')));
  }, timeout: const Timeout(Duration(minutes: 2)));

  test(
    'xác nhận mật khẩu trước khi hiện mã QR: không khóa két, tính vào lần thử',
    () async {
      await store.load();
      await store.verifyPassphrase('bat-ky'); // chưa đặt mật khẩu: không cần xác nhận
      await store.setPassphrase('mat-khau-dai');
      await store.verifyPassphrase('mat-khau-dai');
      expect(await store.load(), isNotEmpty); // két vẫn mở
      for (var i = 0; i < 5; i++) {
        await expectLater(
          store.verifyPassphrase('sai-$i-xxxxx'),
          throwsA(predicate((e) => '$e' == 'Mật khẩu không đúng.')),
        );
      }
      await expectLater(
        store.verifyPassphrase('mat-khau-dai'),
        throwsA(predicate((e) => '$e' == 'Thử lại sau vài giây.')),
      );
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test('khóa không khớp: báo lỗi, tạo két mới và giữ bản cũ', () async {
    await store.load();
    await file('vault.key').writeAsBytes(List.filled(32, 7));
    keyring.value = null;
    final fresh = VaultStore(directory: dir, keyring: keyring);
    await expectLater(fresh.load(), throwsA(predicate((e) => '$e'.contains('Không giải mã được két'))));
    expect(await fresh.reset(), defaultVault);
    final archived = dir.listSync().where((e) => p.basename(e.path).startsWith('vault-khong-mo-duoc-'));
    expect(archived, hasLength(1));
  });

  test('từ chối dữ liệu không phải JSON hoặc quá lớn', () async {
    await expectLater(store.save('not json'), throwsA(predicate((e) => '$e' == 'Dữ liệu két không hợp lệ.')));
    await expectLater(store.save('"${'x' * 2000001}"'), throwsA(predicate((e) => '$e' == 'Dữ liệu két quá lớn.')));
  });
}
