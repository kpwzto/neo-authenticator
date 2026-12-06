import 'dart:convert';
import 'dart:io';

import 'package:authenticator_app/app/controller.dart';
import 'package:authenticator_app/core/backup.dart';
import 'package:authenticator_app/core/drive.dart';
import 'package:authenticator_app/core/merge.dart';
import 'package:authenticator_app/core/models.dart';
import 'package:authenticator_app/core/sync.dart';
import 'package:authenticator_app/core/system_keyring.dart';
import 'package:authenticator_app/core/vault_codec.dart';
import 'package:authenticator_app/core/vault_store.dart';
import 'package:authenticator_app/ui/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Just enough of the Drive v3 API for the sync file.
class FakeDrive {
  final files = <String, String>{};
  final deleted = <String>[];
  var revoked = 0;
  var _next = 0;

  String add(String contents) {
    final id = 'f${_next++}';
    files[id] = contents;
    return id;
  }

  late final client = MockClient((request) async {
    final url = request.url;
    final path = url.path;
    if (url.host == 'oauth2.googleapis.com' && path == '/token') {
      return http.Response(jsonEncode({'access_token': 'access', 'expires_in': 3600}), 200);
    }
    if (url.host == 'oauth2.googleapis.com' && path == '/revoke') {
      revoked++;
      return http.Response('', 200);
    }
    expect(request.headers['Authorization'], 'Bearer access');
    if (path == '/drive/v3/files' && request.method == 'GET') {
      final ids = files.keys.toList().reversed.toList();
      return http.Response(
        jsonEncode({
          'files': [
            for (final id in ids.take(1)) {'id': id},
          ],
        }),
        200,
      );
    }
    final segments = url.pathSegments;
    final id = segments.last;
    if (request.method == 'GET' && url.queryParameters['alt'] == 'media') {
      final body = files[id];
      return body == null ? http.Response('{}', 404) : http.Response(body, 200);
    }
    if (request.method == 'PATCH' && path.startsWith('/upload/')) {
      files[id] = request.body;
      return http.Response('{}', 200);
    }
    if (request.method == 'DELETE') {
      deleted.add(id);
      return files.remove(id) == null ? http.Response('{}', 404) : http.Response('', 204);
    }
    return http.Response('unexpected ${request.method} $url', 500);
  });
}

Account account(String id, String secret) => Account(
  id: id,
  issuer: id,
  label: '$id@example.com',
  secret: secret,
  algorithm: Algorithm.sha1,
  digits: 6,
  period: 30,
  type: OtpType.totp,
  pinned: false,
  createdAt: 1000,
);

Future<String> remoteCopy(List<Account> accounts, String password) =>
    encryptBackup(jsonEncode(snapshot(VaultData(accounts: accounts))), password);

void main() {
  late Directory dir;
  late FakeDrive fake;
  late AppController controller;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('drive-delete');
    fake = FakeDrive();
    final store = VaultStore(directory: dir, keyring: MemoryKeyring());
    await store.load();
    await store.save(serializeVault(VaultData(accounts: [account('Local', 'JBSWY3DPEHPK3PXP')])));
    controller = AppController(
      store: store,
      drive: DriveClient(client: fake.client, testClientId: 'test-client'),
      theme: ThemeChoice.dark,
    );
    await controller.boot();
  });

  tearDown(() async {
    controller.dispose();
    await dir.delete(recursive: true);
  });

  test('DriveClient xóa mọi bản trùng tên, bỏ qua tệp đã mất', () async {
    fake.add('a');
    fake.add('b');
    final drive = DriveClient(client: fake.client, testClientId: 'test-client');
    expect(await drive.deleteSyncFiles('refresh'), 2);
    expect(fake.files, isEmpty);
    expect(await drive.deleteSyncFiles('refresh'), 0);
  });

  test('xóa bản trên Drive: gộp tài khoản chỉ có trên Drive, xóa tệp, ngắt kết nối', () async {
    fake.add(await remoteCopy([account('Remote', 'GEZDGNBVGY3TQOJQ')], 'sync-password'));
    await controller.linkDrive(const DriveLink(refreshToken: 'refresh', email: 'me@example.com'), 'sync-password');
    expect(controller.syncLink, isNotNull);

    // Another machine pushes an account this one has not pulled yet.
    final id = fake.files.keys.single;
    fake.files[id] = await remoteCopy([
      account('Local', 'JBSWY3DPEHPK3PXP'),
      account('Remote', 'GEZDGNBVGY3TQOJQ'),
      account('Later', 'MFRGGZDFMZTWQ2LK'),
    ], 'sync-password');

    await controller.deleteDriveCopy();
    expect(fake.files, isEmpty);
    expect(controller.syncLink, isNull);
    await pumpEventQueue(); // the token is revoked in the background
    expect(fake.revoked, 1);
    expect(controller.vault!.accounts.map((a) => a.issuer), containsAll(['Local', 'Remote', 'Later']));
  });

  test('không mở được bản trên Drive: không xóa gì, trừ khi chọn vẫn xóa', () async {
    fake.add(await remoteCopy([account('Remote', 'GEZDGNBVGY3TQOJQ')], 'sync-password'));
    await controller.linkDrive(const DriveLink(refreshToken: 'refresh', email: ''), 'sync-password');
    final id = fake.files.keys.single;
    fake.files[id] = await remoteCopy([account('Other', 'MFRGGZDFMZTWQ2LK')], 'changed-elsewhere');

    await expectLater(controller.deleteDriveCopy(), throwsA(isA<DriveCopyUnreadable>()));
    expect(fake.files, hasLength(1));
    expect(controller.syncLink, isNotNull);

    await controller.deleteDriveCopy(force: true);
    expect(fake.files, isEmpty);
    expect(controller.syncLink, isNull);
  });
}
