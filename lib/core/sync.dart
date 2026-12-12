import 'dart:convert';

import 'backup.dart';
import 'merge.dart';
import 'models.dart';
import 'otp.dart';
import 'vault_codec.dart';
import '../l10n/l10n.dart';

/// The file on Drive could not be opened with the passwords tried.
class SyncPasswordError extends AppError {
  const SyncPasswordError(super.message);
}

/// The copy on Drive could not be opened, so nothing in it can be kept.
class DriveCopyUnreadable extends AppError {
  const DriveCopyUnreadable(super.message);
}

abstract class SyncTransport {
  Future<String?> read();
  Future<void> write(String contents);
}

class SyncOptions {
  const SyncOptions({required this.password, this.readPasswords, this.force = false});

  /// Encrypts what is uploaded.
  final String password;

  /// Tried in order to open the copy on Drive. Defaults to [password].
  final List<String>? readPasswords;

  /// Upload even when Drive already holds the same content (used to re-encrypt).
  final bool force;
}

class SyncResult {
  const SyncResult({required this.vault, required this.remotePrint, required this.uploaded});
  final VaultData vault;

  /// Fingerprint of what Drive now holds.
  final String remotePrint;
  final bool uploaded;
}

/// Opens a synced copy with the first password that works.
Future<VaultData> openRemote(String raw, List<String> passwords) async {
  for (final password in passwords) {
    try {
      return parseVault(await decryptBackup(raw, password));
    } on AppError catch (error) {
      if (error.message != tr('Mật khẩu không đúng hoặc tệp đã hỏng.')) rethrow;
    }
  }
  throw SyncPasswordError(
    tr('Mật khẩu đồng bộ không mở được bản trên Google Drive. Có thể mật khẩu đã được đổi ở máy khác.'),
  );
}

/// Pulls the copy on Drive, merges it into [local], and pushes the result back
/// when Drive is behind. Never overwrites a copy it could not open.
Future<SyncResult> runSync(VaultData local, SyncTransport transport, SyncOptions options) async {
  final raw = await transport.read();
  var merged = local;
  String? remotePrint;
  if (raw != null && raw.isNotEmpty) {
    final remote = await openRemote(raw, options.readPasswords ?? [options.password]);
    remotePrint = fingerprint(remote);
    merged = mergeVaults(local, remote);
  }
  final mergedPrint = fingerprint(merged);
  final uploaded = options.force || remotePrint != mergedPrint;
  if (uploaded) {
    await transport.write(await encryptBackup(jsonEncode(snapshot(merged)), options.password));
  }
  return SyncResult(vault: merged, remotePrint: mergedPrint, uploaded: uploaded);
}

/// Accounts in an older copy whose secret is no longer in the vault.
List<Account> missingFrom(List<Account> local, VaultData copy) {
  final have = {for (final account in local) account.secret};
  final seen = <String>{};
  return copy.accounts.where((account) {
    if (have.contains(account.secret) || seen.contains(account.secret)) return false;
    seen.add(account.secret);
    return true;
  }).toList();
}
