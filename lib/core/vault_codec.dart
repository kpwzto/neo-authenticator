import 'dart:convert';

import 'models.dart';
import 'otp.dart';
import '../l10n/l10n.dart';

int? _finiteInt(Object? value) {
  if (value is int) return value;
  if (value is double && value.isFinite) return value.floor();
  return null;
}

Account? _normalizeAccount(Object? value) {
  if (value is! Map) return null;
  final id = value['id'];
  final secret = value['secret'];
  final algorithm = Algorithm.parse(value['algorithm']);
  final type = OtpType.parse(value['type']);
  final digits = value['digits'];
  final period = value['period'];
  final label = value['label'];
  if (id is! String || secret is! String) return null;
  if (algorithm == null || type == null) return null;
  if (digits != 6 && digits != 8) return null;
  if (period is! num || label is! String) return null;
  final counter = _finiteInt(value['counter']) ?? 0;
  return Account(
    id: id,
    issuer: value['issuer']?.toString() ?? '',
    label: label,
    secret: normalizeSecret(secret),
    algorithm: algorithm,
    digits: digits as int,
    period: period.toInt(),
    type: type,
    counter: type == OtpType.hotp ? (counter < 0 ? 0 : counter) : null,
    pinned: value['pinned'] == true,
    createdAt: _finiteInt(value['createdAt']) ?? nowMs(),
    updatedAt: _finiteInt(value['updatedAt']),
  );
}

SyncSettings? _parseSync(Object? value) {
  if (value is! Map) return null;
  final refresh = value['refreshToken'];
  final password = value['password'];
  if (refresh is! String || refresh.isEmpty) return null;
  if (password is! String || password.isEmpty) return null;
  return SyncSettings(refreshToken: refresh, password: password, email: value['email']?.toString() ?? '');
}

Map<String, int> _parseDeleted(Object? value) {
  final out = <String, int>{};
  if (value is! Map) return out;
  value.forEach((id, stamp) {
    final parsed = _finiteInt(stamp);
    if (id is String && parsed != null) out[id] = parsed;
  });
  return out;
}

/// Reads a vault, a backup body or a sync snapshot; drops anything malformed.
VaultData parseVault(String text) {
  final Object? decoded = jsonDecode(text);
  final value = decoded is Map ? decoded : const {};
  final version = value['version'];
  if (version is num && version > 1) {
    throw AppError(tr('Dữ liệu này thuộc phiên bản mới hơn của Authenticator.'));
  }
  final rawAccounts = value['accounts'];
  final accounts = <Account>[
    if (rawAccounts is List)
      for (final item in rawAccounts) ?_normalizeAccount(item),
  ];
  final settings = value['settings'] is Map ? value['settings'] as Map : const {};
  return VaultData(
    accounts: accounts,
    settings: Settings(
      hideCodes: settings['hideCodes'] == true,
      sync: _parseSync(settings['sync']),
      appLock: settings['appLock'] == true,
      lockAfter: Settings.lockAfterChoices.contains(settings['lockAfter']) ? settings['lockAfter'] as int : 0,
    ),
    deleted: _parseDeleted(value['deleted']),
  );
}

String serializeVault(VaultData data) => jsonEncode(data.toJson());

AccountDraft toDraft(Account account) => AccountDraft(
  issuer: account.issuer,
  label: account.label,
  secret: account.secret,
  algorithm: account.algorithm,
  digits: account.digits,
  period: account.period,
  type: account.type,
  counter: account.counter,
  pinned: account.isPinned,
);
