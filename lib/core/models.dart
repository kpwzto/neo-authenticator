enum Algorithm {
  sha1('SHA1', 'SHA-1'),
  sha256('SHA256', 'SHA-256'),
  sha512('SHA512', 'SHA-512');

  const Algorithm(this.id, this.display);
  final String id;
  final String display;

  static Algorithm? parse(Object? value) {
    for (final item in values) {
      if (item.id == value) return item;
    }
    return null;
  }
}

enum OtpType {
  totp('totp'),
  hotp('hotp');

  const OtpType(this.id);
  final String id;

  static OtpType? parse(Object? value) {
    for (final item in values) {
      if (item.id == value) return item;
    }
    return null;
  }
}

class AccountDraft {
  const AccountDraft({
    required this.issuer,
    required this.label,
    required this.secret,
    this.algorithm = Algorithm.sha1,
    this.digits = 6,
    this.period = 30,
    this.type = OtpType.totp,
    this.counter,
    this.pinned,
  });

  final String issuer;
  final String label;
  final String secret;
  final Algorithm algorithm;
  final int digits;
  final int period;
  final OtpType type;
  final int? counter;
  final bool? pinned;

  static const empty = AccountDraft(issuer: '', label: '', secret: '');

  AccountDraft copyWith({
    String? issuer,
    String? label,
    String? secret,
    Algorithm? algorithm,
    int? digits,
    int? period,
    OtpType? type,
    int? counter,
    bool clearCounter = false,
  }) {
    return AccountDraft(
      issuer: issuer ?? this.issuer,
      label: label ?? this.label,
      secret: secret ?? this.secret,
      algorithm: algorithm ?? this.algorithm,
      digits: digits ?? this.digits,
      period: period ?? this.period,
      type: type ?? this.type,
      counter: clearCounter ? null : (counter ?? this.counter),
      pinned: pinned,
    );
  }
}

class Account extends AccountDraft {
  const Account({
    required this.id,
    required super.issuer,
    required super.label,
    required super.secret,
    required super.algorithm,
    required super.digits,
    required super.period,
    required super.type,
    super.counter,
    required bool pinned,
    required this.createdAt,
    this.updatedAt,
  }) : isPinned = pinned,
       super(pinned: pinned);

  final String id;
  final bool isPinned;
  final int createdAt;

  /// Last local change; drives conflict resolution when syncing.
  final int? updatedAt;

  Account copyAccount({
    String? issuer,
    String? label,
    String? secret,
    Algorithm? algorithm,
    int? digits,
    int? period,
    OtpType? type,
    int? counter,
    bool clearCounter = false,
    bool? pinned,
    int? updatedAt,
  }) {
    return Account(
      id: id,
      issuer: issuer ?? this.issuer,
      label: label ?? this.label,
      secret: secret ?? this.secret,
      algorithm: algorithm ?? this.algorithm,
      digits: digits ?? this.digits,
      period: period ?? this.period,
      type: type ?? this.type,
      counter: clearCounter ? null : (counter ?? this.counter),
      pinned: pinned ?? isPinned,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  /// Key order matches the canonical form used for fingerprints and merges.
  Map<String, Object?> toJson() => {
    'id': id,
    'issuer': issuer,
    'label': label,
    'secret': secret,
    'algorithm': algorithm.id,
    'digits': digits,
    'period': period,
    'type': type.id,
    if (counter != null) 'counter': counter,
    'pinned': isPinned,
    'createdAt': createdAt,
    if (updatedAt != null) 'updatedAt': updatedAt,
  };
}

/// Link to Google Drive. Lives inside the encrypted vault, never in the synced file.
class SyncSettings {
  const SyncSettings({required this.refreshToken, required this.email, required this.password});

  final String refreshToken;
  final String email;

  /// Encrypts the copy uploaded to Drive. The same password opens it on other machines.
  final String password;

  SyncSettings copyWith({String? password}) =>
      SyncSettings(refreshToken: refreshToken, email: email, password: password ?? this.password);

  Map<String, Object?> toJson() => {'refreshToken': refreshToken, 'email': email, 'password': password};
}

class Settings {
  const Settings({this.hideCodes = false, this.sync, this.appLock = false, this.lockAfter = 0});

  final bool hideCodes;
  final SyncSettings? sync;

  /// Ask for Face ID / fingerprint / the device passcode before showing codes.
  final bool appLock;

  /// Seconds the app may stay in the background before it locks again.
  final int lockAfter;

  static const lockAfterChoices = [0, 60, 300];

  Settings copyWith({bool? hideCodes, SyncSettings? sync, bool clearSync = false, bool? appLock, int? lockAfter}) =>
      Settings(
        hideCodes: hideCodes ?? this.hideCodes,
        sync: clearSync ? null : (sync ?? this.sync),
        appLock: appLock ?? this.appLock,
        lockAfter: lockAfter ?? this.lockAfter,
      );

  Map<String, Object?> toJson() => {
    'hideCodes': hideCodes,
    if (sync != null) 'sync': sync!.toJson(),
    if (appLock) 'appLock': true,
    if (lockAfter != 0) 'lockAfter': lockAfter,
  };
}

class VaultData {
  const VaultData({required this.accounts, this.settings = const Settings(), this.deleted = const {}});

  static const version = 1;
  final List<Account> accounts;
  final Settings settings;

  /// Tombstones: account id -> time it was deleted, so deletions propagate.
  final Map<String, int> deleted;

  static const empty = VaultData(accounts: []);

  VaultData copyWith({List<Account>? accounts, Settings? settings, Map<String, int>? deleted}) => VaultData(
    accounts: accounts ?? this.accounts,
    settings: settings ?? this.settings,
    deleted: deleted ?? this.deleted,
  );

  Map<String, Object?> toJson() => {
    'version': version,
    'accounts': [for (final account in accounts) account.toJson()],
    'settings': settings.toJson(),
    if (deleted.isNotEmpty) 'deleted': deleted,
  };
}
