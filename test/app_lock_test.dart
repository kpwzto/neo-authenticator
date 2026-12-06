import 'dart:io';

import 'package:authenticator_app/app/controller.dart';
import 'package:authenticator_app/core/device_auth.dart';
import 'package:authenticator_app/core/drive.dart';
import 'package:authenticator_app/core/models.dart';
import 'package:authenticator_app/core/system_keyring.dart';
import 'package:authenticator_app/core/vault_codec.dart';
import 'package:authenticator_app/core/vault_store.dart';
import 'package:authenticator_app/ui/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart';

class FakeDeviceAuth implements DeviceAuth {
  DeviceAuthInfo info = const DeviceAuthInfo(available: true, method: DeviceAuthMethod.faceId);
  DeviceAuthResult next = const DeviceAuthResult(DeviceAuthOutcome.success);
  final reasons = <String>[];

  @override
  Future<DeviceAuthInfo> probe() async => info;

  @override
  Future<DeviceAuthResult> authenticate(String reason) async {
    reasons.add(reason);
    return next;
  }
}

void main() {
  late Directory dir;
  late FakeDeviceAuth auth;

  Future<AppController> open({Settings settings = const Settings()}) async {
    final store = VaultStore(directory: dir, keyring: MemoryKeyring());
    await store.load();
    await store.save(serializeVault(VaultData(accounts: const [], settings: settings)));
    final controller = AppController(
      store: store,
      drive: DriveClient(testClientId: 'test'),
      theme: ThemeChoice.dark,
      deviceAuth: auth,
    );
    await controller.boot();
    return controller;
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('app-lock');
    auth = FakeDeviceAuth();
  });

  tearDown(() => dir.delete(recursive: true));

  test('cài đặt khóa ứng dụng được lưu trong két', () {
    const settings = Settings(appLock: true, lockAfter: 60);
    final back = parseVault(serializeVault(const VaultData(accounts: [], settings: settings))).settings;
    expect(back.appLock, isTrue);
    expect(back.lockAfter, 60);
    // Unknown delays fall back to "immediately".
    final odd = parseVault('{"version":1,"accounts":[],"settings":{"appLock":true,"lockAfter":7}}').settings;
    expect(odd.lockAfter, 0);
  });

  test('bật khóa cần xác thực; mở lại ứng dụng thì bị khóa', () async {
    final c = await open();
    expect(c.appLocked, isFalse);

    auth.next = const DeviceAuthResult(DeviceAuthOutcome.cancelled);
    expect(await c.setAppLock(true), isNull);
    expect(c.appLockOn, isFalse);

    auth.next = const DeviceAuthResult(DeviceAuthOutcome.success);
    await c.setAppLock(true);
    expect(c.appLockOn, isTrue);
    c.dispose();

    final again = await open(settings: const Settings(appLock: true));
    expect(again.appLocked, isTrue);
    expect(again.vault, isNotNull);

    auth.next = const DeviceAuthResult(DeviceAuthOutcome.cancelled);
    await again.unlockApp();
    expect(again.appLocked, isTrue);

    auth.next = const DeviceAuthResult(DeviceAuthOutcome.success);
    await again.unlockApp();
    expect(again.appLocked, isFalse);
    again.dispose();
  });

  test('rời ứng dụng: khóa ngay hoặc sau thời gian chờ', () async {
    final c = await open(settings: const Settings(appLock: true));
    await c.unlockApp();
    c.onAppHidden();
    expect(c.appLocked, isTrue);
    await c.unlockApp();

    await c.setLockAfter(60);
    expect(c.vault!.settings.lockAfter, 60);
    c.onAppHidden();
    expect(c.appLocked, isFalse);
    c.onAppResumed();
    expect(c.appLocked, isFalse, reason: 'back within a minute');
    c.dispose();
  });

  test('lỗi xác thực giữ khóa; máy bỏ khóa màn hình thì mở', () async {
    final c = await open(settings: const Settings(appLock: true));
    auth.next = const DeviceAuthResult(DeviceAuthOutcome.lockedOut, 'Sai quá nhiều lần.');
    expect(await c.unlockApp(), 'Sai quá nhiều lần.');
    expect(c.appLocked, isTrue);

    // Says unavailable, but the device still has a lock: stay locked.
    auth.next = const DeviceAuthResult(DeviceAuthOutcome.unavailable, 'x');
    expect(await c.unlockApp(), 'x');
    expect(c.appLocked, isTrue);

    auth.info = DeviceAuthInfo.none;
    expect(await c.unlockApp(), isNull);
    expect(c.appLocked, isFalse);
    c.dispose();
  });

  test('mật khẩu két cũng mở được khóa ứng dụng', () async {
    final c = await open(settings: const Settings(appLock: true));
    expect(c.appLocked, isTrue);
    await c.setPassphrase('correct horse', null);
    await expectLater(c.unlockAppWithPassphrase('wrong'), throwsA(anything));
    expect(c.appLocked, isTrue);
    await c.unlockAppWithPassphrase('correct horse');
    expect(c.appLocked, isFalse);
    c.dispose();
  });

  test('tên phương thức theo nền tảng', () {
    expect(methodFor('ios', [BiometricType.face]), DeviceAuthMethod.faceId);
    expect(methodFor('macos', [BiometricType.fingerprint]), DeviceAuthMethod.touchId);
    expect(methodFor('android', [BiometricType.strong, BiometricType.weak]), DeviceAuthMethod.fingerprint);
    expect(methodFor('android', []), DeviceAuthMethod.passcode);
    expect(methodFor('windows', []), DeviceAuthMethod.windowsHello);
  });
}
