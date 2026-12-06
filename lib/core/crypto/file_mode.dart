import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

typedef _ChmodMac = Int32 Function(Pointer<Utf8> path, Uint16 mode);
typedef _ChmodLinux = Int32 Function(Pointer<Utf8> path, Uint32 mode);
typedef _Chmod = int Function(Pointer<Utf8> path, int mode);

/// `chmod 600` on Unix (the Rust core did the same for `vault.key`). No-op on Windows,
/// where the file already sits in the user's own profile.
void restrictToOwner(String path) {
  if (Platform.isWindows) return;
  try {
    final libc = DynamicLibrary.process();
    final _Chmod chmod = Platform.isMacOS || Platform.isIOS
        ? libc.lookupFunction<_ChmodMac, _Chmod>('chmod')
        : libc.lookupFunction<_ChmodLinux, _Chmod>('chmod');
    using((arena) => chmod(path.toNativeUtf8(allocator: arena), 384 /* 0o600 */));
  } catch (_) {}
}

typedef _CFURLCreateNative = Pointer<Void> Function(Pointer<Void>, Pointer<Uint8>, IntPtr, Uint8);
typedef _CFURLCreate = Pointer<Void> Function(Pointer<Void>, Pointer<Uint8>, int, int);
typedef _CFURLSetNative = Uint8 Function(Pointer<Void>, Pointer<Void>, Pointer<Void>, Pointer<Pointer<Void>>);
typedef _CFURLSet = int Function(Pointer<Void>, Pointer<Void>, Pointer<Void>, Pointer<Pointer<Void>>);
typedef _CFReleaseNative = Void Function(Pointer<Void>);
typedef _CFRelease = void Function(Pointer<Void>);

/// iOS: keep a file out of iCloud / Finder backups (`NSURLIsExcludedFromBackupKey`).
/// Used for `vault.key`, so the raw key never leaves the phone alongside the vault
/// (the Keychain copy is "this device only" for the same reason). No-op elsewhere.
void excludeFromBackup(String path) {
  if (!Platform.isIOS) return;
  try {
    final cf = DynamicLibrary.process();
    final create = cf.lookupFunction<_CFURLCreateNative, _CFURLCreate>('CFURLCreateFromFileSystemRepresentation');
    final setProperty = cf.lookupFunction<_CFURLSetNative, _CFURLSet>('CFURLSetResourcePropertyForKey');
    final release = cf.lookupFunction<_CFReleaseNative, _CFRelease>('CFRelease');
    final key = cf.lookup<Pointer<Void>>('kCFURLIsExcludedFromBackupKey').value;
    final yes = cf.lookup<Pointer<Void>>('kCFBooleanTrue').value;
    using((arena) {
      final bytes = utf8.encode(path);
      final buffer = arena<Uint8>(bytes.length);
      buffer.asTypedList(bytes.length).setAll(0, bytes);
      final url = create(nullptr, buffer, bytes.length, 0);
      if (url == nullptr) return;
      setProperty(url, key, yes, nullptr);
      release(url);
    });
  } catch (_) {}
}
