import 'dart:io';

import 'package:flutter/services.dart';
import 'package:local_auth/error_codes.dart' as codes;
import 'package:local_auth/local_auth.dart';
import 'package:local_auth_android/local_auth_android.dart';
import 'package:local_auth_darwin/local_auth_darwin.dart';
import 'package:local_auth_darwin/types/auth_messages_macos.dart';

/// How the device proves its owner is present.
enum DeviceAuthMethod { faceId, touchId, fingerprint, face, windowsHello, passcode }

class DeviceAuthInfo {
  const DeviceAuthInfo({required this.available, required this.method});

  /// The device has a screen lock (passcode, PIN, pattern, password) or biometrics.
  final bool available;
  final DeviceAuthMethod method;

  static const none = DeviceAuthInfo(available: false, method: DeviceAuthMethod.passcode);

  /// "Face ID", "vân tay", "mã khóa máy"…
  String get label => switch (method) {
    DeviceAuthMethod.faceId => 'Face ID',
    DeviceAuthMethod.touchId => 'Touch ID',
    DeviceAuthMethod.fingerprint => 'vân tay',
    DeviceAuthMethod.face => 'khuôn mặt',
    DeviceAuthMethod.windowsHello => 'Windows Hello',
    DeviceAuthMethod.passcode => 'mã khóa máy',
  };
}

enum DeviceAuthOutcome {
  success,

  /// The person closed the prompt.
  cancelled,

  /// The device has no screen lock any more.
  unavailable,

  /// Too many wrong attempts; the system wants its own unlock first.
  lockedOut,
  failed,
}

class DeviceAuthResult {
  const DeviceAuthResult(this.outcome, [this.message]);
  final DeviceAuthOutcome outcome;
  final String? message;

  bool get ok => outcome == DeviceAuthOutcome.success;
}

/// Face ID / Touch ID / fingerprint, falling back to the device passcode.
abstract class DeviceAuth {
  Future<DeviceAuthInfo> probe();
  Future<DeviceAuthResult> authenticate(String reason);
}

/// Picks the method to name from what the platform reports.
DeviceAuthMethod methodFor(String os, List<BiometricType> biometrics) {
  final apple = os == 'ios' || os == 'macos';
  if (os == 'windows') return DeviceAuthMethod.windowsHello;
  if (biometrics.contains(BiometricType.face)) return apple ? DeviceAuthMethod.faceId : DeviceAuthMethod.face;
  if (biometrics.contains(BiometricType.fingerprint)) {
    return apple ? DeviceAuthMethod.touchId : DeviceAuthMethod.fingerprint;
  }
  // Android mostly reports only "strong"/"weak": nearly always a fingerprint.
  if (!apple && biometrics.isNotEmpty) return DeviceAuthMethod.fingerprint;
  return DeviceAuthMethod.passcode;
}

class LocalDeviceAuth implements DeviceAuth {
  LocalDeviceAuth([LocalAuthentication? auth]) : _auth = auth ?? LocalAuthentication();
  final LocalAuthentication _auth;

  static bool get platformSupported => Platform.isIOS || Platform.isAndroid || Platform.isMacOS || Platform.isWindows;

  @override
  Future<DeviceAuthInfo> probe() async {
    if (!platformSupported) return DeviceAuthInfo.none;
    try {
      if (!await _auth.isDeviceSupported()) return DeviceAuthInfo.none;
      final biometrics = await _auth.getAvailableBiometrics().catchError((_) => <BiometricType>[]);
      return DeviceAuthInfo(available: true, method: methodFor(Platform.operatingSystem, biometrics));
    } on PlatformException {
      return DeviceAuthInfo.none;
    } on MissingPluginException {
      return DeviceAuthInfo.none;
    }
  }

  @override
  Future<DeviceAuthResult> authenticate(String reason) async {
    if (!platformSupported) return const DeviceAuthResult(DeviceAuthOutcome.unavailable);
    try {
      final ok = await _auth.authenticate(
        localizedReason: reason,
        authMessages: const [
          IOSAuthMessages(cancelButton: 'Hủy', localizedFallbackTitle: 'Dùng mật mã'),
          MacOSAuthMessages(cancelButton: 'Hủy', localizedFallbackTitle: 'Dùng mật khẩu'),
          AndroidAuthMessages(
            signInTitle: 'Mở khóa Neo Authenticator',
            biometricHint: 'Xác minh danh tính',
            cancelButton: 'Hủy',
            biometricNotRecognized: 'Không nhận ra, thử lại',
            biometricSuccess: 'Đã xác thực',
            deviceCredentialsRequiredTitle: 'Cần mã khóa máy',
            deviceCredentialsSetupDescription: 'Hãy đặt mã khóa màn hình trong Cài đặt',
            goToSettingsButton: 'Cài đặt',
            goToSettingsDescription: 'Hãy đặt mã khóa màn hình trong Cài đặt',
          ),
        ],
        options: const AuthenticationOptions(stickyAuth: true, useErrorDialogs: false),
      );
      return DeviceAuthResult(ok ? DeviceAuthOutcome.success : DeviceAuthOutcome.cancelled);
    } on PlatformException catch (error) {
      return switch (error.code) {
        codes.passcodeNotSet ||
        codes.notAvailable ||
        codes.notEnrolled => DeviceAuthResult(DeviceAuthOutcome.unavailable, 'Máy chưa đặt mã khóa màn hình.'),
        codes.lockedOut || codes.permanentlyLockedOut => const DeviceAuthResult(
          DeviceAuthOutcome.lockedOut,
          'Sai quá nhiều lần. Khóa màn hình máy rồi mở lại để thử tiếp.',
        ),
        // Closed the prompt, or chose "Enter password" where there is none to offer.
        'UserCancelled' || 'UserFallback' || 'auth_in_progress' => const DeviceAuthResult(DeviceAuthOutcome.cancelled),
        'BiometricNotAvailable' => const DeviceAuthResult(
          DeviceAuthOutcome.failed,
          'Face ID / Touch ID đang bị tắt cho ứng dụng này. Bật lại trong Cài đặt của máy, hoặc dùng mã khóa máy.',
        ),
        _ => DeviceAuthResult(DeviceAuthOutcome.failed, 'Không xác thực được (${error.code}).'),
      };
    } on MissingPluginException {
      return const DeviceAuthResult(DeviceAuthOutcome.unavailable);
    }
  }
}
