import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/device_auth.dart';
import '../core/drive.dart';
import '../core/format.dart';
import '../core/merge.dart';
import '../core/models.dart';
import '../core/otp.dart';
import '../core/sync.dart';
import '../core/uptime.dart';
import '../core/vault_codec.dart';
import '../core/vault_store.dart';
import '../ui/theme.dart';
import '../l10n/l10n.dart';

enum SyncState { idle, syncing, error }

class SyncStatus {
  const SyncStatus({this.state = SyncState.idle, this.message, this.lastSync, this.passwordProblem = false});
  final SyncState state;
  final String? message;
  final DateTime? lastSync;

  /// The copy on Drive did not open with the saved password.
  final bool passwordProblem;

  SyncStatus copyWith({SyncState? state}) =>
      SyncStatus(state: state ?? this.state, message: message, lastSync: lastSync, passwordProblem: passwordProblem);

  String get text {
    if (state == SyncState.syncing) return tr('Đang đồng bộ…');
    if (state == SyncState.error) return tr('Lỗi đồng bộ');
    if (lastSync != null) return tr('Đã đồng bộ lúc {0}', [timeHm(lastSync!)]);
    return tr('Chờ đồng bộ');
  }
}

/// App state and behaviour shared by every screen.
class AppController extends ChangeNotifier {
  AppController({
    required this.store,
    required this.drive,
    required ThemeChoice theme,
    Skin skin = Skin.neon,
    DeviceAuth? deviceAuth,
    Duration? Function()? uptime,
    AppLanguage? language,
  }) : _theme = theme,
       _skin = skin,
       deviceAuth = deviceAuth ?? LocalDeviceAuth(),
       _uptime = uptime ?? timeSinceBoot,
       _language = language;

  final VaultStore store;
  final DriveClient drive;
  final DeviceAuth deviceAuth;

  /// Time since boot: the app-lock delay must not follow the wall clock, which
  /// anyone holding the unlocked phone can set back.
  final Duration? Function() _uptime;

  bool booting = true;
  String? bootError;
  bool locked = false;
  bool hasPassphrase = false;

  /// App lock (Face ID / fingerprint / device passcode): the vault is open but hidden.
  bool appLocked = false;
  DeviceAuthInfo? deviceAuthInfo;
  bool _authenticating = false;
  Duration? _backgroundAt;
  VaultData? vault;
  SyncStatus syncStatus = const SyncStatus();
  String? toast;
  ThemeChoice _theme;
  Skin _skin;
  AppLanguage? _language;

  final clock = ValueNotifier<int>(nowMs());
  Timer? _clockTimer;
  Timer? _toastTimer;
  Timer? _syncDebounce;
  Timer? _syncPeriodic;
  String? _periodicToken;
  (String?, String?, String?)? _syncDeps;

  bool _syncBusy = false;
  bool _syncAgain = false;

  /// Fingerprint of what Drive holds as of the last successful sync.
  String? _remotePrint;
  DateTime _lastSyncAt = DateTime.fromMillisecondsSinceEpoch(0);

  bool get driveReady => drive.configured;
  ThemeChoice get theme => _theme;
  Skin get skin => _skin;

  /// The language picked in settings; null follows the system.
  AppLanguage? get language => _language;
  SyncSettings? get syncLink => vault?.settings.sync;

  void start() {
    _clockTimer = Timer.periodic(const Duration(milliseconds: 100), (_) => clock.value = nowMs());
    boot();
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _toastTimer?.cancel();
    _syncDebounce?.cancel();
    _syncPeriodic?.cancel();
    clock.dispose();
    super.dispose();
  }

  void setTheme(ThemeChoice choice) {
    _theme = choice;
    writeThemeChoice(choice);
    notifyListeners();
  }

  void setSkin(Skin skin) {
    if (skin == _skin) return;
    _skin = skin;
    writeSkin(skin);
    notifyListeners();
  }

  void setLanguage(AppLanguage? language) {
    _language = language;
    writeLanguageChoice(language);
    applyLanguage();
  }

  /// Switches the interface to the picked language, or to the system's.
  void applyLanguage() {
    final next = resolveLanguage(_language, systemLanguageCodes());
    if (next == activeLanguage) {
      notifyListeners();
      return;
    }
    useLanguage(next);
    notifyListeners();
  }

  void notify(String message) {
    toast = message;
    notifyListeners();
    _toastTimer?.cancel();
    _toastTimer = Timer(const Duration(milliseconds: 2200), () {
      if (toast == message) {
        toast = null;
        notifyListeners();
      }
    });
  }

  void _setVault(VaultData? next) {
    vault = next;
    notifyListeners();
    _afterVaultChange();
  }

  // --- boot / lock --------------------------------------------------------------

  Future<void> boot() async {
    booting = true;
    bootError = null;
    notifyListeners();
    try {
      final status = await store.status();
      hasPassphrase = status.hasPassphrase;
      if (status.hasPassphrase && !status.unlocked) {
        locked = true;
        _setVault(null);
      } else {
        final loaded = parseVault(await store.load());
        appLocked = loaded.settings.appLock;
        _setVault(loaded);
        locked = false;
      }
    } catch (error) {
      bootError = errorMessage(error);
    } finally {
      booting = false;
      notifyListeners();
    }
  }

  Future<void> resetVault() async {
    booting = true;
    bootError = null;
    notifyListeners();
    try {
      appLocked = false;
      _setVault(parseVault(await store.reset()));
      locked = false;
      hasPassphrase = false;
    } catch (error) {
      bootError = errorMessage(error);
    } finally {
      booting = false;
      notifyListeners();
    }
  }

  Future<void> unlock(String passphrase) async {
    await store.unlock(passphrase);
    final loaded = parseVault(await store.load());
    locked = false;
    appLocked = false; // the passphrase is the stronger proof
    hasPassphrase = true;
    _setVault(loaded);
  }

  Future<void> verifyPassphrase(String passphrase) => store.verifyPassphrase(passphrase);

  Future<void> lock() async {
    try {
      await store.lock();
      _remotePrint = null;
      locked = true;
      appLocked = false;
      _setVault(null);
    } catch (error) {
      notify(errorMessage(error));
    }
  }

  Future<void> setPassphrase(String next, String? current) async {
    await store.setPassphrase(next, current: current);
    hasPassphrase = true;
    notify(tr('Đã đặt mật khẩu.'));
  }

  Future<void> clearPassphrase(String current) async {
    await store.clearPassphrase(current);
    hasPassphrase = false;
    notify(tr('Đã gỡ mật khẩu. Két dùng khóa của hệ điều hành.'));
  }

  // --- app lock -------------------------------------------------------------------

  bool get appLockOn => vault?.settings.appLock ?? false;

  /// Something can hide the codes right now: the vault passphrase or the app lock.
  bool get canLockNow => hasPassphrase || appLockOn;

  /// Header / shortcut lock: the passphrase when there is one, otherwise the app lock.
  void lockNow() {
    if (hasPassphrase) {
      lock();
    } else if (appLockOn && vault != null && !appLocked) {
      appLocked = true;
      notifyListeners();
    }
  }

  Future<DeviceAuthInfo> probeDeviceAuth() async {
    final info = await deviceAuth.probe();
    deviceAuthInfo = info;
    notifyListeners();
    return info;
  }

  Future<DeviceAuthResult> _confirmOwner(String reason) async {
    if (_authenticating) return const DeviceAuthResult(DeviceAuthOutcome.cancelled);
    _authenticating = true;
    try {
      return await deviceAuth.authenticate(reason);
    } finally {
      _authenticating = false;
    }
  }

  /// Asks for Face ID / fingerprint / the device passcode. Returns a message to
  /// show, or null when unlocked or the prompt was simply closed.
  Future<String?> unlockApp() async {
    if (!appLocked) return null;
    final result = await _confirmOwner(tr('Mở khóa để xem mã xác thực'));
    switch (result.outcome) {
      case DeviceAuthOutcome.success:
        _openApp();
        return null;
      case DeviceAuthOutcome.unavailable:
        // The owner removed the screen lock: there is nothing left to check against.
        final info = await probeDeviceAuth();
        if (info.available) return result.message ?? tr('Không xác thực được.');
        _openApp();
        notify(tr('Máy không còn khóa màn hình, khóa ứng dụng tạm bỏ qua.'));
        return null;
      case DeviceAuthOutcome.cancelled:
        return null;
      case DeviceAuthOutcome.lockedOut:
      case DeviceAuthOutcome.failed:
        return result.message ?? tr('Không xác thực được.');
    }
  }

  /// The vault passphrase also opens the app lock.
  Future<void> unlockAppWithPassphrase(String passphrase) async {
    await store.verifyPassphrase(passphrase);
    _openApp();
  }

  void _openApp() {
    appLocked = false;
    _backgroundAt = null;
    notifyListeners();
  }

  /// Turning the lock on or off takes the same proof as opening it.
  Future<String?> setAppLock(bool on) async {
    final current = vault;
    if (current == null || current.settings.appLock == on) return null;
    final info = await probeDeviceAuth();
    if (on && !info.available) {
      return tr('Máy chưa đặt mã khóa màn hình. Hãy đặt mã khóa (và Face ID / vân tay) trong cài đặt của máy trước.');
    }
    final result = await _confirmOwner(on ? tr('Bật khóa ứng dụng') : tr('Tắt khóa ứng dụng'));
    if (!result.ok) {
      if (result.outcome == DeviceAuthOutcome.cancelled) return null;
      if (!on && result.outcome == DeviceAuthOutcome.unavailable && !(await probeDeviceAuth()).available) {
        // No screen lock left: let the owner switch it off.
      } else {
        return result.message ?? tr('Không xác thực được.');
      }
    }
    final latest = vault;
    if (latest == null) return null;
    await persist(latest.copyWith(settings: latest.settings.copyWith(appLock: on)), latest);
    notify(on ? tr('Đã bật khóa ứng dụng bằng {0}.', [info.label]) : tr('Đã tắt khóa ứng dụng.'));
    return null;
  }

  Future<void> setLockAfter(int seconds) async {
    final current = vault;
    if (current == null || !Settings.lockAfterChoices.contains(seconds)) return;
    await persist(current.copyWith(settings: current.settings.copyWith(lockAfter: seconds)), current);
  }

  /// Extra proof before showing secrets (QR export) when the app lock is on.
  Future<bool> confirmOwner(String reason) async {
    if (!appLockOn) return true;
    final result = await _confirmOwner(reason);
    if (result.ok) return true;
    if (result.outcome == DeviceAuthOutcome.unavailable && !(await probeDeviceAuth()).available) return true;
    if (result.message != null) notify(result.message!);
    return false;
  }

  /// The app left the screen (home, app switcher, another app, minimised).
  void onAppHidden() {
    // The passcode screen on Android is another activity: not a real departure.
    if (_authenticating || !appLockOn || appLocked) return;
    if ((vault?.settings.lockAfter ?? 0) == 0) {
      appLocked = true;
      notifyListeners();
    } else {
      final now = _uptime();
      if (now == null) {
        // No trustworthy clock to measure the delay with: lock right away.
        appLocked = true;
        notifyListeners();
      } else {
        _backgroundAt ??= now;
      }
    }
  }

  void onAppResumed() {
    final since = _backgroundAt;
    _backgroundAt = null;
    if (since == null || !appLockOn || appLocked) return;
    final after = Duration(seconds: vault?.settings.lockAfter ?? 0);
    final now = _uptime();
    if (now == null || now < since || now - since >= after) {
      appLocked = true;
      notifyListeners();
    }
  }

  // --- vault edits ----------------------------------------------------------------

  Future<void> persist(VaultData next, VaultData previous) async {
    _setVault(next);
    try {
      await store.save(serializeVault(next));
    } catch (error) {
      if (identical(vault, next)) _setVault(previous);
      notify(errorMessage(error));
    }
  }

  /// Returns true when the add dialog should close.
  bool addDrafts(List<AccountDraft> drafts) {
    final current = vault;
    if (current == null) return false;
    final existing = {for (final account in current.accounts) account.secret};
    var skipped = 0;
    final fresh = <Account>[];
    for (final draft in drafts) {
      try {
        final account = createAccount(draft);
        if (existing.contains(account.secret)) {
          skipped += 1;
          continue;
        }
        existing.add(account.secret);
        fresh.add(account);
      } catch (error) {
        notify(errorMessage(error));
        return false;
      }
    }
    if (fresh.isEmpty) {
      notify(tr('Các tài khoản này đã có trong két.'));
      return true;
    }
    persist(current.copyWith(accounts: [...current.accounts, ...fresh]), current);
    notify(
      skipped > 0
          ? tr('Đã thêm {0}, bỏ qua {1} tài khoản trùng.', [fresh.length, skipped])
          : fresh.length == 1
          ? tr('Đã thêm tài khoản.')
          : tr('Đã thêm {0} tài khoản.', [fresh.length]),
    );
    return true;
  }

  /// Returns true when the edit dialog should close.
  bool editAccount(String id, AccountDraft draft) {
    final current = vault;
    if (current == null) return false;
    final secret = normalizeSecret(draft.secret);
    if (current.accounts.any((account) => account.id != id && account.secret == secret)) {
      notify(tr('Khóa này đã có trong một tài khoản khác.'));
      return false;
    }
    try {
      final next = createAccount(draft);
      persist(
        current.copyWith(
          accounts: [
            for (final account in current.accounts)
              account.id == id
                  ? Account(
                      id: account.id,
                      issuer: next.issuer,
                      label: next.label,
                      secret: next.secret,
                      algorithm: next.algorithm,
                      digits: next.digits,
                      period: next.period,
                      type: next.type,
                      counter: next.counter,
                      pinned: account.isPinned,
                      createdAt: account.createdAt,
                      updatedAt: nowMs(),
                    )
                  : account,
          ],
        ),
        current,
      );
      notify(tr('Đã lưu tài khoản.'));
      return true;
    } catch (error) {
      notify(errorMessage(error));
      return false;
    }
  }

  void togglePin(String id) {
    final current = vault;
    if (current == null) return;
    persist(
      current.copyWith(
        accounts: [
          for (final a in current.accounts) a.id == id ? a.copyAccount(pinned: !a.isPinned, updatedAt: nowMs()) : a,
        ],
      ),
      current,
    );
  }

  void deleteAccount(String id) {
    final current = vault;
    if (current == null) return;
    persist(
      current.copyWith(
        accounts: current.accounts.where((a) => a.id != id).toList(),
        deleted: {...current.deleted, id: nowMs()},
      ),
      current,
    );
  }

  void incrementCounter(String id) {
    final current = vault;
    if (current == null) return;
    persist(
      current.copyWith(
        accounts: [
          for (final a in current.accounts)
            a.id == id ? a.copyAccount(counter: (a.counter ?? 0) + 1, updatedAt: nowMs()) : a,
        ],
      ),
      current,
    );
  }

  void toggleHideCodes() {
    final current = vault;
    if (current == null) return;
    persist(current.copyWith(settings: current.settings.copyWith(hideCodes: !current.settings.hideCodes)), current);
  }

  Future<void> copyCode(String code) async {
    await Clipboard.setData(ClipboardData(text: code));
    HapticFeedback.selectionClick();
    notify(tr('Đã chép mã'));
  }

  // --- Google Drive sync ----------------------------------------------------------

  /// Merges a sync result into whatever the vault holds now, and saves it if anything changed.
  Future<void> _applyMerged(VaultData merged, {Settings? settings}) async {
    final latest = vault;
    if (latest == null) return;
    final combined = mergeVaults(latest, merged);
    final next = settings != null ? combined.copyWith(settings: settings) : combined;
    if (settings == null && fingerprint(next) == fingerprint(latest)) return;
    _setVault(next);
    await store.save(serializeVault(next));
  }

  /// Runs one Drive operation at a time; a request that arrives meanwhile runs right after.
  Future<void> _exclusiveSync(
    SyncOptions Function(SyncSettings link) options, {
    SyncSettings Function(SyncSettings link)? settingsFor,
  }) async {
    final current = vault;
    final link = current?.settings.sync;
    if (current == null || link == null) return;
    if (_syncBusy) {
      _syncAgain = true;
      return;
    }
    _syncBusy = true;
    syncStatus = syncStatus.copyWith(state: SyncState.syncing);
    notifyListeners();
    try {
      final result = await runSync(current, drive.transport(link.refreshToken), options(link));
      _remotePrint = result.remotePrint;
      final latest = vault;
      await _applyMerged(
        result.vault,
        settings: settingsFor != null && latest != null ? latest.settings.copyWith(sync: settingsFor(link)) : null,
      );
      syncStatus = SyncStatus(lastSync: DateTime.now());
      notifyListeners();
    } catch (error) {
      syncStatus = SyncStatus(
        state: SyncState.error,
        message: errorMessage(error),
        lastSync: syncStatus.lastSync,
        passwordProblem: error is SyncPasswordError,
      );
      notifyListeners();
      if (settingsFor != null) rethrow;
    } finally {
      _lastSyncAt = DateTime.now();
      _syncBusy = false;
      if (_syncAgain) {
        _syncAgain = false;
        syncNow();
      }
    }
  }

  Future<void> syncNow() => _exclusiveSync((link) => SyncOptions(password: link.password));

  Future<void> linkDrive(DriveLink link, String password) async {
    final current = vault;
    if (current == null) throw AppError(tr('Két đang khóa.'));
    if (_syncBusy) throw AppError(tr('Đang đồng bộ, thử lại sau giây lát.'));
    _syncBusy = true;
    try {
      final result = await runSync(current, drive.transport(link.refreshToken), SyncOptions(password: password));
      _remotePrint = result.remotePrint;
      final latest = vault ?? current;
      await _applyMerged(
        result.vault,
        settings: latest.settings.copyWith(
          sync: SyncSettings(refreshToken: link.refreshToken, email: link.email, password: password),
        ),
      );
      _lastSyncAt = DateTime.now();
      syncStatus = SyncStatus(lastSync: DateTime.now());
      notify(result.uploaded ? tr('Đã kết nối và đồng bộ Google Drive.') : tr('Đã kết nối Google Drive.'));
    } finally {
      _syncBusy = false;
    }
  }

  Future<void> changeSyncPassword(String next) async {
    if (_syncBusy) throw AppError(tr('Đang đồng bộ, thử lại sau giây lát.'));
    await _exclusiveSync(
      (link) => SyncOptions(password: next, readPasswords: [link.password, next], force: true),
      settingsFor: (link) => link.copyWith(password: next),
    );
    notify(tr('Đã đổi mật khẩu đồng bộ.'));
  }

  Future<void> unlinkDrive() async {
    if (await _dropLink()) notify(tr('Đã ngắt kết nối Google Drive.'));
  }

  /// Forgets the Drive link on this machine and revokes its token.
  Future<bool> _dropLink() async {
    final current = vault;
    final link = current?.settings.sync;
    if (current == null || link == null) return false;
    final next = current.copyWith(settings: current.settings.copyWith(clearSync: true));
    _setVault(next);
    await store.save(serializeVault(next));
    _remotePrint = null;
    syncStatus = const SyncStatus();
    unawaited(drive.disconnect(link.refreshToken).catchError((_) {}));
    return true;
  }

  /// Deletes the synced copy on Drive (every version of it) and unlinks this machine.
  ///
  /// First pulls the copy into the vault, so accounts that only another machine
  /// had pushed are not lost. When the copy cannot be opened this throws
  /// [DriveCopyUnreadable] and deletes nothing, unless [force] is set.
  Future<void> deleteDriveCopy({bool force = false}) async {
    final current = vault;
    final link = current?.settings.sync;
    if (current == null || link == null) throw AppError(tr('Chưa kết nối Google Drive.'));
    if (_syncBusy) throw AppError(tr('Đang đồng bộ, thử lại sau giây lát.'));
    _syncBusy = true;
    _syncDebounce?.cancel();
    final before = syncStatus;
    syncStatus = before.copyWith(state: SyncState.syncing);
    notifyListeners();
    try {
      final raw = await drive.read(link.refreshToken);
      if (raw != null && raw.isNotEmpty) {
        VaultData? remote;
        try {
          remote = await openRemote(raw, [link.password]);
        } on AppError catch (error) {
          if (!force) throw DriveCopyUnreadable(error.message);
        }
        if (remote != null) await _applyMerged(remote);
      }
      await drive.deleteSyncFiles(link.refreshToken);
      _syncAgain = false;
      await _dropLink();
      notify(tr('Đã xóa bản sao trên Google Drive và ngắt kết nối máy này.'));
    } catch (_) {
      syncStatus = before;
      notifyListeners();
      rethrow;
    } finally {
      _syncBusy = false;
      _lastSyncAt = DateTime.now();
      if (_syncAgain) {
        _syncAgain = false;
        syncNow(); // a no-op once the link is gone
      }
    }
  }

  /// Push local changes shortly after they happen; pull right away after opening the vault.
  void _afterVaultChange() {
    final current = vault;
    final link = current?.settings.sync;
    final print = current == null ? null : fingerprint(current);
    final deps = (print, link?.refreshToken, link?.password);
    if (deps != _syncDeps) {
      _syncDeps = deps;
      _syncDebounce?.cancel();
      if (link != null && print != null && print != _remotePrint) {
        _syncDebounce = Timer(Duration(milliseconds: _remotePrint == null ? 0 : 2500), syncNow);
      }
    }
    // Pick up changes from other machines every 5 minutes.
    final token = link?.refreshToken;
    if (token != _periodicToken) {
      _periodicToken = token;
      _syncPeriodic?.cancel();
      if (token != null) _syncPeriodic = Timer.periodic(const Duration(minutes: 5), (_) => syncNow());
    }
  }

  void onWindowFocus() {
    if (syncLink == null) return;
    if (DateTime.now().difference(_lastSyncAt) > const Duration(seconds: 60)) syncNow();
  }
}
