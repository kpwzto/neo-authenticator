import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart' show MethodChannel, MissingPluginException, PlatformException;
import 'package:pointycastle/export.dart' as pc;

/// PBKDF2-HMAC-SHA-256, the same KDF the Rust core and WebCrypto used.
///
/// Runs off the UI isolate. Uses the OS implementation where there is one
/// (CommonCrypto on macOS/iOS, CNG on Windows, a native Java loop on Android)
/// because 600 000 rounds in pure Dart take several seconds; falls back to
/// pointycastle elsewhere.
Future<Uint8List> pbkdf2Sha256(List<int> password, List<int> salt, int iterations, {int length = 32}) async {
  final pw = Uint8List.fromList(password);
  final sa = Uint8List.fromList(salt);
  if (Platform.isAndroid) {
    try {
      final key = await _android.invokeMethod<Uint8List>('pbkdf2', {
        'password': pw,
        'salt': sa,
        'iterations': iterations,
        'length': length,
      });
      if (key != null && key.length == length) return key;
    } on MissingPluginException {
      // Not running inside the app (tests): use the Dart implementation.
    } on PlatformException {
      // Fall through to the Dart implementation.
    }
  }
  return Isolate.run(() => pbkdf2Sha256Sync(pw, sa, iterations, length: length));
}

/// `MainActivity.kt` → `Pbkdf2.java`, a byte-exact PBKDF2-HMAC-SHA-256.
const _android = MethodChannel('authenticator/crypto');

Uint8List pbkdf2Sha256Sync(Uint8List password, Uint8List salt, int iterations, {int length = 32}) {
  if (iterations < 1) throw ArgumentError('iterations');
  Uint8List? native;
  try {
    if (Platform.isMacOS || Platform.isIOS) {
      native = _commonCrypto(password, salt, iterations, length);
    } else if (Platform.isWindows) {
      native = _cng(password, salt, iterations, length);
    }
  } catch (_) {
    native = null;
  }
  return native ?? pbkdf2Sha256Dart(password, salt, iterations, length: length);
}

Uint8List pbkdf2Sha256Dart(Uint8List password, Uint8List salt, int iterations, {int length = 32}) {
  final derivator = pc.PBKDF2KeyDerivator(pc.HMac(pc.SHA256Digest(), 64))
    ..init(pc.Pbkdf2Parameters(salt, iterations, length));
  return derivator.process(password);
}

// --- macOS / iOS: CommonCrypto ------------------------------------------------

typedef _CCKeyDerivationPBKDFNative =
    Int32 Function(
      Uint32 algorithm,
      Pointer<Uint8> password,
      Size passwordLen,
      Pointer<Uint8> salt,
      Size saltLen,
      Uint32 prf,
      Uint32 rounds,
      Pointer<Uint8> derivedKey,
      Size derivedKeyLen,
    );
typedef _CCKeyDerivationPBKDF =
    int Function(
      int algorithm,
      Pointer<Uint8> password,
      int passwordLen,
      Pointer<Uint8> salt,
      int saltLen,
      int prf,
      int rounds,
      Pointer<Uint8> derivedKey,
      int derivedKeyLen,
    );

const _kCCPBKDF2 = 2;
const _kCCPRFHmacAlgSHA256 = 3;

Uint8List? _commonCrypto(Uint8List password, Uint8List salt, int iterations, int length) {
  if (iterations > 0xFFFFFFFF) return null;
  final fn = DynamicLibrary.process().lookupFunction<_CCKeyDerivationPBKDFNative, _CCKeyDerivationPBKDF>(
    'CCKeyDerivationPBKDF',
  );
  return using((arena) {
    final pw = arena<Uint8>(password.isEmpty ? 1 : password.length);
    final sa = arena<Uint8>(salt.isEmpty ? 1 : salt.length);
    final out = arena<Uint8>(length);
    pw.asTypedList(password.isEmpty ? 1 : password.length).setAll(0, password);
    sa.asTypedList(salt.isEmpty ? 1 : salt.length).setAll(0, salt);
    try {
      final status = fn(
        _kCCPBKDF2,
        pw,
        password.length,
        sa,
        salt.length,
        _kCCPRFHmacAlgSHA256,
        iterations,
        out,
        length,
      );
      if (status != 0) return null;
      return Uint8List.fromList(out.asTypedList(length));
    } finally {
      pw.asTypedList(password.isEmpty ? 1 : password.length).fillRange(0, password.isEmpty ? 1 : password.length, 0);
      out.asTypedList(length).fillRange(0, length, 0);
    }
  });
}

// --- Windows: CNG (bcrypt.dll) -------------------------------------------------

typedef _OpenNative = Int32 Function(Pointer<IntPtr> handle, Pointer<Utf16> algId, Pointer<Utf16> impl, Uint32 flags);
typedef _Open = int Function(Pointer<IntPtr> handle, Pointer<Utf16> algId, Pointer<Utf16> impl, int flags);
typedef _DeriveNative =
    Int32 Function(
      IntPtr handle,
      Pointer<Uint8> password,
      Uint32 passwordLen,
      Pointer<Uint8> salt,
      Uint32 saltLen,
      Uint64 iterations,
      Pointer<Uint8> out,
      Uint32 outLen,
      Uint32 flags,
    );
typedef _Derive =
    int Function(
      int handle,
      Pointer<Uint8> password,
      int passwordLen,
      Pointer<Uint8> salt,
      int saltLen,
      int iterations,
      Pointer<Uint8> out,
      int outLen,
      int flags,
    );
typedef _CloseNative = Int32 Function(IntPtr handle, Uint32 flags);
typedef _Close = int Function(int handle, int flags);

const _bcryptAlgHandleHmacFlag = 0x00000008;

Uint8List? _cng(Uint8List password, Uint8List salt, int iterations, int length) {
  final lib = DynamicLibrary.open('bcrypt.dll');
  final open = lib.lookupFunction<_OpenNative, _Open>('BCryptOpenAlgorithmProvider');
  final derive = lib.lookupFunction<_DeriveNative, _Derive>('BCryptDeriveKeyPBKDF2');
  final close = lib.lookupFunction<_CloseNative, _Close>('BCryptCloseAlgorithmProvider');
  return using((arena) {
    final handle = arena<IntPtr>();
    final alg = 'SHA256'.toNativeUtf16(allocator: arena);
    if (open(handle, alg, nullptr, _bcryptAlgHandleHmacFlag) != 0) return null;
    final pwLen = password.isEmpty ? 1 : password.length;
    final saLen = salt.isEmpty ? 1 : salt.length;
    final pw = arena<Uint8>(pwLen);
    final sa = arena<Uint8>(saLen);
    final out = arena<Uint8>(length);
    pw.asTypedList(pwLen).setAll(0, password);
    sa.asTypedList(saLen).setAll(0, salt);
    try {
      final status = derive(handle.value, pw, password.length, sa, salt.length, iterations, out, length, 0);
      if (status != 0) return null;
      return Uint8List.fromList(out.asTypedList(length));
    } finally {
      close(handle.value, 0);
      pw.asTypedList(pwLen).fillRange(0, pwLen, 0);
      out.asTypedList(length).fillRange(0, length, 0);
    }
  });
}
