import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'crypto/aes_gcm.dart';
import 'crypto/file_mode.dart';
import 'crypto/pbkdf2.dart';
import 'otp.dart' show AppError;

/// The encrypted vault on disk.
///
/// On disk, in the app data directory:
/// - `vault.bin`        `MRD1` | 12-byte nonce | AES-256-GCM(vault JSON)
/// - `vault.meta.json`  only when a passphrase is set: the vault key wrapped
///                      with AES-GCM under PBKDF2-SHA-256(passphrase, 600 000)
/// - `vault.key`        the raw vault key (0600), only while there is NO passphrase
/// The OS keychain keeps a second copy of the key, also only without a passphrase.
const kdfIterations = 600000;
const defaultVault = '{"version":1,"accounts":[],"settings":{"hideCodes":false}}';
final _magic = ascii.encode('MRD1');

String _secretStoreName() => Platform.isWindows
    ? 'Credential Manager'
    : Platform.isAndroid
    ? 'kho khóa Android Keystore'
    : 'Keychain';

/// The OS secret store (Keychain on macOS/iOS, Credential Manager on Windows, Keystore on Android).
abstract class Keyring {
  /// Returns null when there is no entry. Throws [KeyringError] when the store cannot be used.
  Future<String?> read();
  Future<void> write(String value);
  Future<void> delete();
}

class KeyringError implements Exception {
  KeyringError(this.detail);
  final String detail;
  @override
  String toString() => detail;
}

class VaultStatus {
  const VaultStatus({required this.hasPassphrase, required this.unlocked});
  final bool hasPassphrase;
  final bool unlocked;
}

class _Meta {
  _Meta({required this.iterations, required this.salt, required this.nonce, required this.wrappedKey});
  final int iterations;
  final String salt;
  final String nonce;
  final String wrappedKey;

  Map<String, Object> toJson() => {
    'version': 1,
    'iterations': iterations,
    'salt': salt,
    'nonce': nonce,
    'wrapped_key': wrappedKey,
  };
}

class VaultStore {
  VaultStore({required this.directory, required this.keyring});

  final Directory directory;
  final Keyring keyring;

  Uint8List? _key;
  int _failures = 0;
  DateTime? _retryAt;
  Future<void> _tail = Future.value();

  /// Serializes every operation, like the Mutex around the Rust session.
  Future<T> _locked<T>(Future<T> Function() body) {
    final completer = Completer<T>();
    final previous = _tail;
    _tail = completer.future.then((_) {}, onError: (_) {});
    previous.whenComplete(() async {
      try {
        completer.complete(await body());
      } catch (error, stack) {
        completer.completeError(error, stack);
      }
    });
    return completer.future;
  }

  // --- paths ------------------------------------------------------------------

  Future<Directory> _dataDir() async {
    try {
      if (!await directory.exists()) await directory.create(recursive: true);
    } catch (_) {
      throw const AppError('Không tạo được thư mục dữ liệu.');
    }
    return directory;
  }

  Future<File> _vaultFile() async => File(p.join((await _dataDir()).path, 'vault.bin'));
  Future<File> _metaFile() async => File(p.join((await _dataDir()).path, 'vault.meta.json'));
  Future<File> _keyFile() async => File(p.join((await _dataDir()).path, 'vault.key'));

  // --- helpers ----------------------------------------------------------------

  static Uint8List _b64(String value) {
    try {
      return base64.decode(value.trim());
    } catch (_) {
      throw const AppError('Dữ liệu mã hóa không hợp lệ.');
    }
  }

  Future<_Meta?> _readMeta() async {
    final file = await _metaFile();
    if (!await file.exists()) return null;
    String text;
    try {
      text = await file.readAsString();
    } catch (_) {
      throw const AppError('Không đọc được cấu hình két.');
    }
    Object? json;
    try {
      json = jsonDecode(text);
    } catch (_) {
      throw const AppError('Tệp cấu hình két bị hỏng.');
    }
    if (json is! Map ||
        json['iterations'] is! int ||
        json['salt'] is! String ||
        json['nonce'] is! String ||
        json['wrapped_key'] is! String ||
        json['version'] is! int) {
      throw const AppError('Tệp cấu hình két bị hỏng.');
    }
    final iterations = json['iterations'] as int;
    if (json['version'] != 1 || iterations < 100000 || iterations > 2000000) {
      throw const AppError('Tệp cấu hình két không hợp lệ.');
    }
    return _Meta(
      iterations: iterations,
      salt: json['salt'] as String,
      nonce: json['nonce'] as String,
      wrappedKey: json['wrapped_key'] as String,
    );
  }

  Future<void> _writeMeta(_Meta meta) async {
    await _atomicWrite(await _metaFile(), utf8.encode(jsonEncode(meta.toJson())));
  }

  Future<Uint8List?> _readKeyringKey() async {
    String? stored;
    try {
      stored = await keyring.read();
    } on KeyringError catch (error) {
      throw AppError('Không mở được ${_secretStoreName()}: ${error.detail}');
    }
    if (stored == null) return null;
    try {
      final key = _b64(stored);
      return key.length == 32 ? key : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeKeyring(Uint8List key) => keyring.write(base64.encode(key));

  Future<Uint8List?> _readKeyFile() async {
    final file = await _keyFile();
    if (!await file.exists()) return null;
    Uint8List bytes;
    try {
      bytes = await file.readAsBytes();
    } catch (_) {
      throw const AppError('Không đọc được khóa két.');
    }
    if (bytes.length != 32) throw const AppError('Tệp khóa két không đúng định dạng.');
    return bytes;
  }

  Future<void> _writeKeyFile(Uint8List key) async {
    final file = await _keyFile();
    await _atomicWrite(file, key);
    restrictToOwner(file.path);
    excludeFromBackup(file.path);
  }

  /// Keep a plaintext copy only while the vault has no passphrase.
  Future<void> _persistKey(Uint8List key) async {
    if (await (await _metaFile()).exists()) return;
    await _writeKeyFile(key);
    try {
      final existing = await _readKeyringKey();
      if (existing != null && bytesEqual(existing, key)) return;
    } catch (_) {}
    try {
      await _writeKeyring(key);
    } catch (_) {}
  }

  Future<void> _forgetPlaintextKey() async {
    try {
      final file = await _keyFile();
      if (await file.exists()) {
        // Overwrite before unlinking so the raw key does not linger in the file's blocks.
        try {
          await file.writeAsBytes(Uint8List(32), flush: true);
        } catch (_) {}
        await file.delete();
      }
    } catch (_) {}
    try {
      await keyring.delete();
    } catch (_) {}
  }

  void _rememberKey(Uint8List key) {
    if (_key != null && !identical(_key, key)) zeroize(_key);
    _key = key;
  }

  Future<Uint8List> _installNewKey() async {
    final key = randomBytes(32);
    await _persistKey(key);
    _rememberKey(key);
    return key;
  }

  static void _validatePassphrase(String passphrase) {
    if (passphrase.runes.length < 8) throw const AppError('Mật khẩu cần ít nhất 8 ký tự.');
  }

  static Future<_Meta> _wrapKey(Uint8List key, String passphrase, int iterations) async {
    final salt = randomBytes(16);
    final derived = await pbkdf2Sha256(utf8.encode(passphrase), salt, iterations);
    final nonce = randomBytes(12);
    try {
      final cipher = aesGcmEncrypt(derived, nonce, key);
      return _Meta(
        iterations: iterations,
        salt: base64.encode(salt),
        nonce: base64.encode(nonce),
        wrappedKey: base64.encode(cipher),
      );
    } finally {
      zeroize(derived);
    }
  }

  static Future<Uint8List> _unwrapKey(_Meta meta, String passphrase) async {
    final salt = _b64(meta.salt);
    final nonce = _b64(meta.nonce);
    final wrapped = _b64(meta.wrappedKey);
    if (nonce.length != 12) throw const AppError('Tệp cấu hình két bị hỏng.');
    final derived = await pbkdf2Sha256(utf8.encode(passphrase), salt, meta.iterations);
    Uint8List plain;
    try {
      plain = aesGcmDecrypt(derived, nonce, wrapped);
    } on AuthenticationFailed {
      throw const AppError('Mật khẩu không đúng.');
    } finally {
      zeroize(derived);
    }
    if (plain.length != 32) throw const AppError('Tệp cấu hình két bị hỏng.');
    return plain;
  }

  static Uint8List _seal(Uint8List key, List<int> plaintext) {
    final nonce = randomBytes(12);
    final cipher = aesGcmEncrypt(key, nonce, Uint8List.fromList(plaintext));
    return Uint8List.fromList([..._magic, ...nonce, ...cipher]);
  }

  static Uint8List _openSealed(Uint8List key, Uint8List blob) {
    if (blob.length < 4 + 12 + 16 || !bytesEqual(blob.sublist(0, 4), _magic)) {
      throw const AppError('Dữ liệu két bị hỏng.');
    }
    try {
      return aesGcmDecrypt(key, Uint8List.sublistView(blob, 4, 16), Uint8List.sublistView(blob, 16));
    } on AuthenticationFailed {
      throw const AppError('Không giải mã được két. Khóa hệ thống có thể đã đổi.');
    }
  }

  static bool _keyOpens(Uint8List key, Uint8List blob) {
    try {
      _openSealed(key, blob);
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> _atomicWrite(File file, List<int> bytes) async {
    final ext = p.extension(file.path).replaceFirst('.', '');
    final tmp = File(p.setExtension(file.path, '.${ext.isEmpty ? 'dat' : ext}.tmp'));
    try {
      await tmp.writeAsBytes(bytes, flush: true);
      await tmp.rename(file.path);
    } catch (_) {
      throw const AppError('Không ghi được dữ liệu két.');
    }
  }

  Future<Uint8List> _ensureKey() async {
    final metaExists = await (await _metaFile()).exists();
    if (metaExists && _key == null) throw const AppError('Két đang khóa.');

    final vaultFile = await _vaultFile();
    Uint8List? blob;
    if (await vaultFile.exists()) {
      try {
        blob = await vaultFile.readAsBytes();
      } catch (_) {
        throw const AppError('Không đọc được két.');
      }
    }

    final current = _key;
    if (current != null) {
      final opens = blob == null || _keyOpens(current, blob);
      if (opens) {
        try {
          await _persistKey(current);
        } catch (_) {}
        return current;
      }
    }

    if (blob == null) {
      final fromFile = await _readKeyFile();
      if (fromFile != null) {
        _rememberKey(fromFile);
        return fromFile;
      }
      final fromKeyring = await _readKeyringKey();
      if (fromKeyring != null) {
        try {
          await _writeKeyFile(fromKeyring);
        } catch (_) {}
        _rememberKey(fromKeyring);
        return fromKeyring;
      }
      return _installNewKey();
    }

    final fromFile = await _readKeyFile();
    if (fromFile != null && _keyOpens(fromFile, blob)) {
      _rememberKey(fromFile);
      return fromFile;
    }
    final fromKeyring = await _readKeyringKey();
    if (fromKeyring != null && _keyOpens(fromKeyring, blob)) {
      try {
        await _writeKeyFile(fromKeyring);
      } catch (_) {}
      _rememberKey(fromKeyring);
      return fromKeyring;
    }
    throw const AppError('Không giải mã được két. Khóa hệ thống có thể đã đổi.');
  }

  void _checkRetry() {
    final until = _retryAt;
    if (until != null && DateTime.now().isBefore(until)) {
      throw const AppError('Thử lại sau vài giây.');
    }
  }

  // --- commands -----------------------------------------------------------------

  Future<VaultStatus> status() => _locked(() async {
    final hasPassphrase = await (await _metaFile()).exists();
    return VaultStatus(hasPassphrase: hasPassphrase, unlocked: _key != null || !hasPassphrase);
  });

  Future<String> load() => _locked(() async {
    final key = await _ensureKey();
    final file = await _vaultFile();
    if (!await file.exists()) {
      await _atomicWrite(file, _seal(key, utf8.encode(defaultVault)));
      return defaultVault;
    }
    Uint8List blob;
    try {
      blob = await file.readAsBytes();
    } catch (_) {
      throw const AppError('Không đọc được két.');
    }
    final plain = _openSealed(key, blob);
    try {
      return utf8.decode(plain);
    } catch (_) {
      throw const AppError('Dữ liệu két bị hỏng.');
    }
  });

  Future<void> save(String payload) => _locked(() async {
    if (payload.length > 2000000) throw const AppError('Dữ liệu két quá lớn.');
    try {
      jsonDecode(payload);
    } catch (_) {
      throw const AppError('Dữ liệu két không hợp lệ.');
    }
    final key = await _ensureKey();
    await _atomicWrite(await _vaultFile(), _seal(key, utf8.encode(payload)));
  });

  Future<void> unlock(String passphrase) => _locked(() async {
    _checkRetry();
    final meta = await _readMeta();
    if (meta == null) throw const AppError('Két không dùng mật khẩu.');
    try {
      final key = await _unwrapKey(meta, passphrase);
      _rememberKey(key);
      _failures = 0;
      _retryAt = null;
      await _forgetPlaintextKey();
    } catch (_) {
      _failures += 1;
      if (_failures >= 5) _retryAt = DateTime.now().add(const Duration(seconds: 3));
      rethrow;
    }
  });

  /// Confirms the passphrase without changing anything (before showing secrets
  /// as QR codes). Counts toward the same retry throttle as [unlock].
  Future<void> verifyPassphrase(String passphrase) => _locked(() async {
    _checkRetry();
    final meta = await _readMeta();
    if (meta == null) return;
    try {
      zeroize(await _unwrapKey(meta, passphrase));
      _failures = 0;
      _retryAt = null;
    } catch (_) {
      _failures += 1;
      if (_failures >= 5) _retryAt = DateTime.now().add(const Duration(seconds: 3));
      rethrow;
    }
  });

  Future<void> lock() => _locked(() async {
    zeroize(_key);
    _key = null;
  });

  Future<void> setPassphrase(String next, {String? current}) => _locked(() async {
    _validatePassphrase(next);
    final key = await _ensureKey();
    final meta = await _readMeta();
    if (meta != null) {
      if (current == null) throw const AppError('Nhập mật khẩu hiện tại.');
      final check = await _unwrapKey(meta, current);
      zeroize(check);
    }
    await _writeMeta(await _wrapKey(key, next, kdfIterations));
    await _forgetPlaintextKey();
  });

  Future<void> clearPassphrase(String current) => _locked(() async {
    final meta = await _readMeta();
    if (meta == null) throw const AppError('Chưa đặt mật khẩu.');
    final key = await _unwrapKey(meta, current);
    await _writeKeyFile(key);
    try {
      await _writeKeyring(key);
    } catch (_) {}
    final file = await _metaFile();
    if (await file.exists()) {
      try {
        await file.delete();
      } catch (_) {
        throw const AppError('Không gỡ được mật khẩu.');
      }
    }
    _rememberKey(key);
  });

  Future<String> reset() => _locked(() async {
    if (await (await _metaFile()).exists()) throw const AppError('Két đang khóa bằng mật khẩu.');
    final file = await _vaultFile();
    if (await file.exists()) {
      final stamp = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      try {
        await file.rename(p.join(p.dirname(file.path), 'vault-khong-mo-duoc-$stamp.bin'));
      } catch (_) {
        throw const AppError('Không lưu được bản két cũ.');
      }
    }
    zeroize(_key);
    _key = null;
    final key = await _installNewKey();
    await _atomicWrite(file, _seal(key, utf8.encode(defaultVault)));
    return defaultVault;
  });
}
