import 'dart:convert';

import 'package:authenticator_app/core/backup.dart';
import 'package:authenticator_app/core/merge.dart';
import 'package:authenticator_app/core/models.dart';
import 'package:authenticator_app/core/sync.dart';
import 'package:flutter_test/flutter_test.dart';

Account account(String id, {String? label, String? secret, int createdAt = 1000, int? updatedAt}) {
  return Account(
    id: id,
    issuer: 'Issuer',
    label: label ?? id,
    secret: secret ?? 'JBSWY3DPEHPK3PX${id.toUpperCase().replaceAll(RegExp(r'[^A-Z2-7]'), 'A')}',
    algorithm: Algorithm.sha1,
    digits: 6,
    period: 30,
    type: OtpType.totp,
    pinned: false,
    createdAt: createdAt,
    updatedAt: updatedAt,
  );
}

VaultData vault(List<Account> accounts, [Map<String, int> deleted = const {}]) =>
    VaultData(accounts: accounts, deleted: deleted);

class MemoryTransport implements SyncTransport {
  MemoryTransport([this.body]);
  String? body;
  int writes = 0;

  @override
  Future<String?> read() async => body;

  @override
  Future<void> write(String contents) async {
    body = contents;
    writes += 1;
  }
}

void main() {
  group('gộp két', () {
    test('giữ bản sửa mới hơn', () {
      final local = vault([account('a', label: 'cũ', updatedAt: 2000)]);
      final remote = vault([account('a', label: 'mới', updatedAt: 3000)]);
      expect(mergeVaults(local, remote).accounts.first.label, 'mới');
      expect(mergeVaults(remote, local).accounts.first.label, 'mới');
    });

    test('xóa ở một máy thì máy kia cũng xóa, trừ khi máy kia sửa sau đó', () {
      final local = vault([account('a'), account('b', updatedAt: 5000)]);
      final remote = vault([], {'a': 2000, 'b': 3000});
      final merged = mergeVaults(local, remote);
      expect(merged.accounts.map((item) => item.id), ['b']);
      expect(merged.deleted, {'a': 2000, 'b': 3000});
    });

    test('cùng một khóa thêm ở hai máy chỉ giữ một bản, và hai phía chọn giống nhau', () {
      const secret = 'JBSWY3DPEHPK3PXP';
      final left = vault([account('x', secret: secret, createdAt: 10)]);
      final right = vault([account('y', secret: secret, createdAt: 20)]);
      final one = mergeVaults(left, right);
      final two = mergeVaults(right, left);
      expect(one.accounts.map((item) => item.id), ['x']);
      expect(fingerprint(one), fingerprint(two));
    });

    test('hòa thời gian vẫn hội tụ', () {
      final left = vault([account('a', label: 'trái', updatedAt: 7)]);
      final right = vault([account('a', label: 'phải', updatedAt: 7)]);
      expect(fingerprint(mergeVaults(left, right)), fingerprint(mergeVaults(right, left)));
    });

    test('giữ cài đặt của máy này', () {
      const local = VaultData(accounts: [], settings: Settings(hideCodes: true));
      expect(mergeVaults(local, vault([account('a')])).settings.hideCodes, isTrue);
    });
  });

  group('đồng bộ', () {
    test('tải lên khi Drive trống, rồi không tải lại khi không có gì đổi', () async {
      final drive = MemoryTransport();
      final first = await runSync(vault([account('a')]), drive, const SyncOptions(password: 'mat-khau-dong-bo'));
      expect(first.uploaded, isTrue);
      expect(drive.body!.contains('JBSWY3'), isFalse);
      final plain = jsonDecode(await decryptBackup(drive.body!, 'mat-khau-dong-bo')) as Map;
      expect((plain['accounts'] as List).length, 1);
      expect(plain.containsKey('settings'), isFalse);

      final second = await runSync(first.vault, drive, const SyncOptions(password: 'mat-khau-dong-bo'));
      expect(second.uploaded, isFalse);
      expect(drive.writes, 1);
    });

    test('hai máy nhận tài khoản của nhau', () async {
      final drive = MemoryTransport();
      const options = SyncOptions(password: 'mat-khau-dong-bo');
      await runSync(vault([account('a')]), drive, options);
      final other = await runSync(vault([account('b')]), drive, options);
      expect(other.vault.accounts.map((item) => item.id).toList()..sort(), ['a', 'b']);
      final back = await runSync(vault([account('a')]), drive, options);
      expect(back.vault.accounts.map((item) => item.id).toList()..sort(), ['a', 'b']);
      expect(back.uploaded, isFalse);
    });

    test('không ghi đè bản trên Drive khi sai mật khẩu', () async {
      final drive = MemoryTransport();
      await runSync(vault([account('a')]), drive, const SyncOptions(password: 'mat-khau-dong-bo'));
      final before = drive.body;
      await expectLater(
        runSync(vault([]), drive, const SyncOptions(password: 'mat-khau-khac-1')),
        throwsA(isA<SyncPasswordError>()),
      );
      expect(drive.body, before);
    });

    test('đổi mật khẩu: mở bằng mật khẩu cũ, mã hóa lại bằng mật khẩu mới', () async {
      final drive = MemoryTransport();
      await runSync(vault([account('a')]), drive, const SyncOptions(password: 'mat-khau-cu-1'));
      await runSync(
        vault([account('a')]),
        drive,
        const SyncOptions(password: 'mat-khau-moi-1', readPasswords: ['mat-khau-cu-1', 'mat-khau-moi-1'], force: true),
      );
      expect(await decryptBackup(drive.body!, 'mat-khau-moi-1'), contains('"a"'));
    });
  });

  test('khôi phục từ bản cũ: tìm lại tài khoản đã xóa', () async {
    final drive = MemoryTransport();
    const options = SyncOptions(password: 'mat-khau-dong-bo');
    final a = account('a');
    final b = account('b');
    await runSync(vault([a, b]), drive, options);
    final older = drive.body!;
    final afterDelete = await runSync(vault([a], {'b': 9999}), drive, options);
    expect(afterDelete.vault.accounts.map((item) => item.id), ['a']);

    final copy = await openRemote(older, ['mat-khau-dong-bo']);
    expect(missingFrom(afterDelete.vault.accounts, copy).map((item) => item.id), ['b']);
    await expectLater(openRemote(older, ['sai-mat-khau-1']), throwsA(isA<SyncPasswordError>()));
  });
}
