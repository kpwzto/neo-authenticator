import 'package:flutter/material.dart';

import '../../app/controller.dart';
import '../../core/drive.dart';
import '../../core/files.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/sync.dart';
import '../../core/vault_codec.dart';
import '../theme.dart';
import '../widgets/dialog_shell.dart';
import '../widgets/neon.dart';
import 'account_dialog.dart' show ReviewRow;
import '../../l10n/l10n.dart';

String? _checkPair(String password, String again) {
  if (password.length < 8) return tr('Mật khẩu đồng bộ cần ít nhất 8 ký tự.');
  if (password != again) return tr('Mật khẩu nhập lại chưa khớp.');
  return null;
}

enum _Phase { idle, browser, syncing }

class SyncDialog extends StatefulWidget {
  const SyncDialog({super.key, required this.controller});
  final AppController controller;

  @override
  State<SyncDialog> createState() => _SyncDialogState();
}

class _SyncDialogState extends State<SyncDialog> {
  final _password = TextEditingController();
  final _again = TextEditingController();
  String? _error;
  _Phase _phase = _Phase.idle;
  DriveLink? _pending;
  late bool _changing = widget.controller.syncStatus.passwordProblem;
  bool _restoring = false;
  bool _deleting = false;
  String? _unreadable;
  bool _linked = false;
  bool _sawPasswordProblem = false;

  AppController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    c.addListener(_onController);
  }

  void _onController() {
    final problem = c.syncStatus.passwordProblem;
    if (problem && !_sawPasswordProblem) {
      setState(() {
        _changing = true;
        _restoring = false;
      });
    }
    _sawPasswordProblem = problem;
  }

  @override
  void dispose() {
    c.removeListener(_onController);
    // A sign-in that never got saved is revoked when the dialog closes.
    c.drive.cancelLogin();
    final orphan = _pending;
    if (orphan != null && !_linked) c.drive.disconnect(orphan.refreshToken).catchError((_) {});
    _password.dispose();
    _again.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    setState(() => _error = null);
    final problem = _checkPair(_password.text, _again.text);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    try {
      var link = _pending;
      if (link == null) {
        setState(() => _phase = _Phase.browser);
        link = await c.drive.connect();
        _pending = link;
      }
      if (mounted) setState(() => _phase = _Phase.syncing);
      await c.linkDrive(link, _password.text);
      _linked = true;
      _pending = null;
      _password.clear();
      _again.clear();
    } catch (error) {
      if (mounted) setState(() => _error = errorMessage(error));
    } finally {
      if (mounted) setState(() => _phase = _Phase.idle);
    }
  }

  Future<void> _changePassword() async {
    setState(() => _error = null);
    final problem = _checkPair(_password.text, _again.text);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() => _phase = _Phase.syncing);
    try {
      await c.changeSyncPassword(_password.text);
      _password.clear();
      _again.clear();
      if (mounted) setState(() => _changing = false);
    } catch (error) {
      if (mounted) setState(() => _error = errorMessage(error));
    } finally {
      if (mounted) setState(() => _phase = _Phase.idle);
    }
  }

  Future<void> _deleteCopy() async {
    final force = _unreadable != null;
    setState(() {
      _error = null;
      _phase = _Phase.syncing;
    });
    try {
      await c.deleteDriveCopy(force: force);
      if (mounted) Navigator.of(context).maybePop();
    } on DriveCopyUnreadable catch (error) {
      if (mounted) setState(() => _unreadable = error.message);
    } catch (error) {
      if (mounted) setState(() => _error = errorMessage(error));
    } finally {
      if (mounted) setState(() => _phase = _Phase.idle);
    }
  }

  Widget _deletePanel(Neon neon) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      NeonPanel(
        color: neon.danger,
        glow: 0.35,
        padding: const EdgeInsets.all(16),
        radius: 14,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              tr('Xóa bản sao trên Google Drive?'),
              style: TextStyle(color: neon.ink, fontWeight: FontWeight.w700, fontSize: 15),
            ),
            const Gap(8),
            HintText(
              tr(
                'Tệp {0} và mọi phiên bản Drive đang giữ bị xóa vĩnh viễn, không khôi phục được. Trước khi xóa, tài khoản chỉ có trên Drive được gộp vào két trên máy này.',
                [syncFileName],
              ),
            ),
            const Gap(6),
            HintText(
              tr(
                'Két trên máy này giữ nguyên, máy này ngắt kết nối Google Drive. Máy khác còn kết nối sẽ tải bản mới lên ở lần đồng bộ sau: ngắt kết nối ở các máy đó trước.',
              ),
            ),
          ],
        ),
      ),
      if (_unreadable != null) ...[
        const Gap(12),
        HintText(
          tr('Không mở được bản trên Drive ({0}). Vẫn xóa thì mất các tài khoản chỉ có trong bản đó.', [_unreadable]),
          error: true,
        ),
      ],
      if (_error != null) ...[const Gap(12), HintText(_error!, error: true)],
      const Gap(16),
      RowActions(
        children: [
          NeonButton(
            label: tr('Thôi'),
            onPressed: _phase != _Phase.idle
                ? null
                : () => setState(() {
                    _deleting = false;
                    _unreadable = null;
                    _error = null;
                  }),
          ),
          NeonButton(
            kind: NeonButtonKind.danger,
            label: _phase == _Phase.syncing
                ? tr('Đang xóa…')
                : _unreadable != null
                ? tr('Vẫn xóa')
                : tr('Xóa vĩnh viễn'),
            onPressed: _phase == _Phase.idle ? _deleteCopy : null,
          ),
        ],
      ),
    ],
  );

  Widget _passwordPair(String label) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      NeonField(label: label, controller: _password, obscure: true, autofocus: true),
      const Gap(),
      NeonField(label: tr('Nhập lại'), controller: _again, obscure: true),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final sync = c.syncLink;
        if (sync == null) {
          return DialogShell(
            title: 'Google Drive',
            eyebrow: tr('Đồng bộ'),
            color: neon.violet,
            subtitle: tr('Két được mã hóa bằng mật khẩu đồng bộ trước khi tải lên. Google chỉ thấy một tệp đã mã hóa.'),
            child: !c.driveReady
                ? HintText(
                    tr(
                      'Bản dựng này chưa có Google OAuth client. Đặt tệp google-oauth.json (hoặc client_secret_*.json) vào thư mục dự án rồi dựng lại ứng dụng bằng make.',
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _passwordPair(tr('Mật khẩu đồng bộ')),
                      const Gap(10),
                      HintText(
                        tr(
                          'Đã đồng bộ ở máy khác? Nhập đúng mật khẩu đồng bộ đã dùng ở máy đó. Quên mật khẩu này thì không mở được bản trên Drive.',
                        ),
                      ),
                      if (_error != null) ...[const Gap(12), HintText(_error!, error: true)],
                      const Gap(18),
                      RowActions(
                        children: [
                          if (_phase == _Phase.browser) NeonButton(label: tr('Hủy'), onPressed: c.drive.cancelLogin),
                          NeonButton(
                            kind: NeonButtonKind.primary,
                            color: neon.violet,
                            label: switch (_phase) {
                              _Phase.browser => tr('Đang chờ đăng nhập trong trình duyệt…'),
                              _Phase.syncing => tr('Đang đồng bộ…'),
                              _Phase.idle =>
                                _pending != null ? tr('Thử lại với mật khẩu này') : tr('Kết nối Google Drive'),
                            },
                            onPressed: _phase == _Phase.idle ? _connect : null,
                          ),
                        ],
                      ),
                    ],
                  ),
          );
        }

        final status = c.syncStatus;
        return DialogShell(
          title: 'Google Drive',
          eyebrow: tr('Đồng bộ'),
          color: neon.violet,
          width: 580,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              NeonPanel(
                color: status.state == SyncState.error ? neon.danger : neon.lime,
                glow: 0.4,
                padding: const EdgeInsets.all(16),
                radius: 14,
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            sync.email.isEmpty ? tr('Tài khoản Google') : sync.email,
                            style: TextStyle(color: neon.ink, fontWeight: FontWeight.w700, fontSize: 14.5),
                          ),
                          const Gap(4),
                          HintText(
                            status.state == SyncState.error && status.message != null ? status.message! : status.text,
                            error: status.state == SyncState.error,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    NeonButton(
                      label: tr('Đồng bộ ngay'),
                      small: true,
                      kind: NeonButtonKind.primary,
                      color: neon.lime,
                      onPressed: status.state == SyncState.syncing || _phase != _Phase.idle ? null : c.syncNow,
                    ),
                  ],
                ),
              ),
              const Gap(12),
              HintText(
                tr('Tự đồng bộ khi bạn thay đổi két, khi mở lại cửa sổ và mỗi 5 phút. Tệp trên Drive: {0}.', [
                  syncFileName,
                ]),
              ),
              const Gap(16),
              if (_restoring) ...[
                RestorePanel(controller: c, sync: sync),
                const Gap(10),
                Align(
                  alignment: Alignment.centerRight,
                  child: NeonButton(
                    label: tr('← Đóng phần khôi phục'),
                    kind: NeonButtonKind.text,
                    onPressed: () => setState(() => _restoring = false),
                  ),
                ),
              ] else if (_deleting) ...[
                _deletePanel(neon),
              ] else if (_changing) ...[
                _passwordPair(tr('Mật khẩu đồng bộ mới')),
                const Gap(10),
                HintText(
                  status.passwordProblem
                      ? tr('Nếu mật khẩu đã đổi ở máy khác, nhập mật khẩu đó tại đây.')
                      : tr('Bản trên Drive sẽ được mã hóa lại. Các máy khác cần nhập mật khẩu mới.'),
                ),
                if (_error != null) ...[const Gap(12), HintText(_error!, error: true)],
                const Gap(16),
                RowActions(
                  children: [
                    NeonButton(
                      label: tr('Thôi'),
                      onPressed: () => setState(() {
                        _changing = false;
                        _error = null;
                      }),
                    ),
                    NeonButton(
                      label: _phase == _Phase.syncing ? tr('Đang lưu…') : tr('Lưu mật khẩu đồng bộ'),
                      kind: NeonButtonKind.primary,
                      color: neon.violet,
                      onPressed: _phase == _Phase.idle ? _changePassword : null,
                    ),
                  ],
                ),
              ] else ...[
                if (_error != null) ...[HintText(_error!, error: true), const Gap(12)],
                RowActions(
                  end: false,
                  children: [
                    NeonButton(
                      label: tr('Khôi phục từ bản đã đồng bộ'),
                      onPressed: () => setState(() {
                        _restoring = true;
                        _error = null;
                      }),
                    ),
                    NeonButton(label: tr('Đổi mật khẩu đồng bộ'), onPressed: () => setState(() => _changing = true)),
                    NeonButton(
                      label: tr('Xóa bản trên Drive'),
                      kind: NeonButtonKind.danger,
                      onPressed: _phase != _Phase.idle
                          ? null
                          : () => setState(() {
                              _deleting = true;
                              _error = null;
                            }),
                    ),
                    NeonButton(
                      label: tr('Ngắt kết nối'),
                      kind: NeonButtonKind.danger,
                      onPressed: _phase != _Phase.idle
                          ? null
                          : () {
                              setState(() => _error = null);
                              c.unlinkDrive().catchError((Object error) {
                                if (mounted) setState(() => _error = errorMessage(error));
                              });
                            },
                    ),
                  ],
                ),
                const Gap(10),
                HintText(tr('Ngắt kết nối không xóa két trên máy này, cũng không xóa tệp trên Drive.')),
              ],
            ],
          ),
        );
      },
    );
  }
}

String _when(DriveRevision revision) {
  final raw = revision.modifiedTime;
  if (raw == null) return tr('Không rõ thời điểm');
  final date = DateTime.tryParse(raw)?.toLocal();
  if (date == null) return raw;
  return '${twoDigits(date.day)}/${twoDigits(date.month)}/${date.year} ${timeHm(date)}';
}

String _stampForFile(DriveRevision revision) {
  final date =
      (revision.modifiedTime == null ? null : DateTime.tryParse(revision.modifiedTime!)?.toLocal()) ?? DateTime.now();
  return '${date.year}${twoDigits(date.month)}${twoDigits(date.day)}-${twoDigits(date.hour)}${twoDigits(date.minute)}';
}

class _Opened {
  _Opened(this.revision, this.raw, this.total, this.missing);
  final DriveRevision revision;
  final String raw;
  final int total;
  final List<Account> missing;
}

const _shown = 30;

/// Lists the versions Drive keeps of the sync file and brings back accounts from one of them.
class RestorePanel extends StatefulWidget {
  const RestorePanel({super.key, required this.controller, required this.sync});
  final AppController controller;
  final SyncSettings sync;

  @override
  State<RestorePanel> createState() => _RestorePanelState();
}

class _RestorePanelState extends State<RestorePanel> {
  List<DriveRevision>? _revisions;
  String? _busy;
  String? _error;
  ({DriveRevision revision, String raw})? _locked;
  final _password = TextEditingController();
  _Opened? _opened;
  Set<String> _picked = {};
  String? _done;

  AppController get c => widget.controller;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _loadList() async {
    setState(() {
      _error = null;
      _done = null;
      _busy = 'list';
    });
    try {
      final list = await c.drive.revisions(widget.sync.refreshToken);
      if (mounted) setState(() => _revisions = list);
    } catch (error) {
      if (mounted) setState(() => _error = errorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _open(DriveRevision revision, String raw, List<String> passwords) async {
    final copy = await openRemote(raw, passwords);
    final missing = missingFrom(c.vault?.accounts ?? const [], copy);
    if (!mounted) return;
    setState(() {
      _opened = _Opened(revision, raw, copy.accounts.length, missing);
      _picked = {for (final account in missing) account.id};
      _locked = null;
      _password.clear();
    });
  }

  Future<void> _choose(DriveRevision revision) async {
    setState(() {
      _error = null;
      _done = null;
      _busy = revision.id;
    });
    String? raw;
    try {
      raw = await c.drive.readRevision(widget.sync.refreshToken, revision.id);
      await _open(revision, raw, [widget.sync.password]);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        if (error is SyncPasswordError && raw != null) {
          _locked = (revision: revision, raw: raw);
          _error = tr('Bản này được mã hóa bằng mật khẩu đồng bộ khác. Nhập mật khẩu đã dùng lúc đó.');
        } else {
          _error = errorMessage(error);
        }
      });
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _unlock() async {
    final locked = _locked;
    if (locked == null) return;
    setState(() {
      _error = null;
      _busy = locked.revision.id;
    });
    try {
      await _open(locked.revision, locked.raw, [_password.text]);
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is SyncPasswordError ? tr('Mật khẩu không mở được bản này.') : errorMessage(error),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _saveCopy() async {
    final opened = _opened;
    if (opened == null) return;
    setState(() => _error = null);
    try {
      await saveTextFile('authenticator-sync-${_stampForFile(opened.revision)}.json', opened.raw);
    } catch (error) {
      if (mounted) setState(() => _error = errorMessage(error));
    }
  }

  void _restore() {
    final opened = _opened;
    if (opened == null) return;
    final chosen = opened.missing.where((account) => _picked.contains(account.id)).toList();
    if (chosen.isEmpty) return;
    c.addDrafts([for (final account in chosen) toDraft(account)]);
    setState(() {
      _done = chosen.length == 1 ? tr('Đã thêm lại 1 tài khoản.') : tr('Đã thêm lại {0} tài khoản.', [chosen.length]);
      _opened = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    final opened = _opened;
    final body = <Widget>[];

    if (opened != null) {
      final count = opened.missing.where((account) => _picked.contains(account.id)).length;
      body.addAll([
        HintText(
          tr('Bản lúc {0} có {1} tài khoản{2}', [
            _when(opened.revision),
            opened.total,
            opened.missing.isNotEmpty
                ? tr(', {0} tài khoản chưa có trong két.', [opened.missing.length])
                : tr('. Mọi tài khoản trong bản này đều đã có trong két.'),
          ]),
        ),
        const Gap(12),
        for (final account in opened.missing)
          ReviewRow(
            title: account.issuer.isEmpty ? tr('Tài khoản') : account.issuer,
            subtitle: account.label,
            checked: _picked.contains(account.id),
            color: neon.amber,
            onChanged: (value) => setState(() {
              final next = {..._picked};
              value ? next.add(account.id) : next.remove(account.id);
              _picked = next;
            }),
          ),
        if (_error != null) ...[const Gap(8), HintText(_error!, error: true)],
        const Gap(12),
        RowActions(
          end: false,
          children: [
            if (opened.missing.isNotEmpty)
              NeonButton(
                label: count > 0 ? tr('Thêm lại {0} tài khoản', [count]) : tr('Chọn tài khoản để thêm'),
                kind: NeonButtonKind.primary,
                color: neon.amber,
                onPressed: count > 0 ? _restore : null,
              ),
            NeonButton(label: tr('Lưu tệp về máy'), onPressed: _saveCopy),
            NeonButton(
              label: tr('Quay lại'),
              onPressed: () => setState(() {
                _opened = null;
                _error = null;
              }),
            ),
          ],
        ),
        const Gap(10),
        HintText(tr('Tệp lưu về máy vẫn được mã hóa. Mở lại bằng "Nhập bản sao" với mật khẩu đồng bộ.')),
      ]);
    } else {
      final revisions = _revisions;
      body.addAll([
        HintText(
          tr(
            'Google Drive giữ các phiên bản trước của tệp đồng bộ trong khoảng 30 ngày. Mở một bản để thêm lại tài khoản đã xóa, hoặc lưu bản đó về máy.',
          ),
        ),
        const Gap(12),
        if (revisions == null)
          Align(
            alignment: Alignment.centerLeft,
            child: NeonButton(
              label: _busy == 'list' ? tr('Đang tải danh sách…') : tr('Xem các bản đã đồng bộ'),
              onPressed: _busy != null ? null : _loadList,
            ),
          )
        else if (revisions.isEmpty)
          HintText(tr('Chưa có bản nào trên Google Drive.'))
        else
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 260),
            child: ListView(
              shrinkWrap: true,
              children: [
                for (var i = 0; i < revisions.length && i < _shown; i++)
                  _RevisionRow(
                    when: _when(revisions[i]),
                    trailing: _busy == revisions[i].id ? tr('Đang mở…') : (i == 0 ? tr('Bản hiện tại') : tr('Mở')),
                    onTap: _busy != null ? null : () => _choose(revisions[i]),
                  ),
              ],
            ),
          ),
        if (_locked != null) ...[
          const Gap(12),
          NeonField(
            label: tr('Mật khẩu đồng bộ của bản lúc {0}', [_when(_locked!.revision)]),
            controller: _password,
            obscure: true,
            autofocus: true,
            onSubmitted: (_) => _unlock(),
            onChanged: (_) => setState(() {}),
          ),
          const Gap(10),
          Align(
            alignment: Alignment.centerRight,
            child: NeonButton(
              label: tr('Mở bản này'),
              kind: NeonButtonKind.primary,
              onPressed: _busy != null || _password.text.isEmpty ? null : _unlock,
            ),
          ),
        ],
        if (_error != null) ...[const Gap(10), HintText(_error!, error: true)],
        if (_done != null) ...[const Gap(10), HintText(_done!)],
      ]);
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: neon.amber.withValues(alpha: 0.4)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: body),
    );
  }
}

class _RevisionRow extends StatelessWidget {
  const _RevisionRow({required this.when, required this.trailing, required this.onTap});
  final String when;
  final String trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    return MouseRegion(
      cursor: onTap == null ? SystemMouseCursors.basic : SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: neon.cyan.withValues(alpha: 0.25)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  when,
                  style: TextStyle(fontFamily: monoFont, fontFamilyFallback: monoFallback, color: neon.inkSoft),
                ),
              ),
              Text(
                trailing,
                style: TextStyle(color: neon.cyan, fontStyle: FontStyle.italic, fontSize: 12.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
