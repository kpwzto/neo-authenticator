import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'vault_store.dart';

/// Keychain (macOS, iOS) / Credential Manager (Windows) / Keystore-backed storage
/// (Android) entry holding the vault key while no passphrase is set. Same role as
/// the `keyring` crate in the Rust core.
class SystemKeyring implements Keyring {
  SystemKeyring({this.service = 'app.meridian.authenticator.neon', this.account = 'vault-key'})
    : _storage = FlutterSecureStorage(
        // Legacy file-based keychain: works without a signing team / keychain-access-groups.
        mOptions: MacOsOptions(accountName: service, usesDataProtectionKeychain: false),
        // Never synced to iCloud Keychain nor restored onto another phone.
        iOptions: IOSOptions(accountName: service, accessibility: KeychainAccessibility.first_unlock_this_device),
        wOptions: const WindowsOptions(useBackwardCompatibility: false),
      );

  final String service;
  final String account;
  final FlutterSecureStorage _storage;

  @override
  Future<String?> read() async {
    try {
      return await _storage.read(key: account);
    } on PlatformException catch (error) {
      throw KeyringError(error.message ?? error.code);
    }
  }

  @override
  Future<void> write(String value) async {
    try {
      await _storage.write(key: account, value: value);
    } on PlatformException catch (error) {
      throw KeyringError(error.message ?? error.code);
    }
  }

  @override
  Future<void> delete() async {
    try {
      await _storage.delete(key: account);
    } on PlatformException catch (error) {
      throw KeyringError(error.message ?? error.code);
    }
  }
}

/// In-memory keyring for tests.
class MemoryKeyring implements Keyring {
  String? value;
  bool broken = false;

  @override
  Future<String?> read() async {
    if (broken) throw KeyringError('broken');
    return value;
  }

  @override
  Future<void> write(String value) async {
    if (broken) throw KeyringError('broken');
    this.value = value;
  }

  @override
  Future<void> delete() async {
    if (broken) throw KeyringError('broken');
    value = null;
  }
}
