import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/backup.dart';
import '../../core/crypto/aes_gcm.dart' show randomBytes;
import '../../core/files.dart';
import '../../core/format.dart';
import '../../core/migration.dart';
import '../../core/models.dart';
import '../../core/vault_codec.dart';
import '../screens/home_screen.dart' show SearchBox, sortAccounts;
import '../theme.dart';
import '../widgets/account_card.dart' show accentFor;
import '../widgets/dialog_shell.dart';
import '../widgets/neon.dart';
import '../widgets/qr_code_view.dart';
import '../../l10n/l10n.dart';

enum _Stage { pick, file, gate, qr }

/// Export: choose the accounts, then either an encrypted backup file (the whole
/// vault, as before) or QR codes another phone scans, one part at a time.
class ExportDialog extends StatefulWidget {
  const ExportDialog({
    super.key,
    required this.accounts,
    required this.hasPassphrase,
    required this.verifyPassphrase,
    this.confirmOwner,
  });

  final List<Account> accounts;
  final bool hasPassphrase;
  final Future<void> Function(String passphrase) verifyPassphrase;

  /// Face ID / fingerprint before the QR codes when the app lock is on and there is no passphrase.
  final Future<bool> Function()? confirmOwner;

  @override
  State<ExportDialog> createState() => _ExportDialogState();
}

class _ExportDialogState extends State<ExportDialog> {
  late final List<Account> _all = sortAccounts(widget.accounts);
  late final Set<String> _selected = {for (final a in _all) a.id};
  final _query = TextEditingController();
  final _queryFocus = FocusNode();
  final _password = TextEditingController();
  final _again = TextEditingController();

  _Stage _stage = _Stage.pick;
  String? _error;
  bool _busy = false;

  // QR stage.
  final int _batchId = randomBytes(4).fold<int>(0, (acc, b) => (acc << 8) | b) & 0x7fffffff;
  int _perCode = 0;
  int _part = 0;
  List<MigrationPart> _parts = const [];

  @override
  void dispose() {
    _query.dispose();
    _queryFocus.dispose();
    _password.dispose();
    _again.dispose();
    super.dispose();
  }

  List<Account> get _chosen => [
    for (final a in _all)
      if (_selected.contains(a.id)) a,
  ];
  bool get _allChosen => _selected.length == _all.length;

  void _go(_Stage stage) => setState(() {
    _stage = stage;
    _error = null;
    _password.clear();
    _again.clear();
  });

  Future<void> _showQr() async {
    if (widget.hasPassphrase) {
      _go(_Stage.gate);
    } else if (widget.confirmOwner == null || await widget.confirmOwner!()) {
      if (mounted) _openQr();
    }
  }

  void _openQr() {
    setState(() {
      _stage = _Stage.qr;
      _error = null;
      _password.clear();
      _part = 0;
      _rebuildParts();
    });
  }

  void _rebuildParts() {
    _parts = buildMigrationParts([for (final a in _chosen) toDraft(a)], perCode: _perCode, batchId: _batchId);
    _part = _part.clamp(0, _parts.length - 1);
  }

  Future<void> _checkPassphrase() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.verifyPassphrase(_password.text);
      if (mounted) _openQr();
    } catch (error) {
      if (mounted) setState(() => _error = errorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportFile() async {
    setState(() => _error = null);
    if (_password.text.length < 8) {
      setState(() => _error = tr('Mật khẩu bản sao cần ít nhất 8 ký tự.'));
      return;
    }
    if (_password.text != _again.text) {
      setState(() => _error = tr('Mật khẩu nhập lại chưa khớp.'));
      return;
    }
    setState(() => _busy = true);
    try {
      final body = await encryptBackup(exportBody(_chosen), _password.text);
      final saved = await saveTextFile('authenticator-backup.json', body);
      if (saved && mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) setState(() => _error = errorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _step(int delta) {
    final next = _part + delta;
    if (next < 0 || next >= _parts.length) return;
    HapticFeedback.selectionClick();
    setState(() => _part = next);
  }

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    return switch (_stage) {
      _Stage.pick => DialogShell(
        title: tr('Xuất bản sao'),
        subtitle: tr(
          'Chọn tài khoản cần xuất. Vài tài khoản: hiện mã QR để máy khác quét ngay. Toàn bộ két: lưu tệp mã hóa bằng mật khẩu.',
        ),
        color: neon.lime,
        child: _pick(neon),
      ),
      _Stage.file => DialogShell(
        title: tr('Lưu tệp mã hóa'),
        subtitle: tr('Tệp được mã hóa bằng mật khẩu bạn đặt. Dùng mật khẩu đó khi nhập lại trên máy khác.'),
        color: neon.lime,
        child: _file(neon),
      ),
      _Stage.gate => DialogShell(
        eyebrow: tr('Bảo mật'),
        title: tr('Xác nhận mật khẩu'),
        subtitle: tr('Mã QR chứa khóa bí mật chưa mã hóa. Nhập mật khẩu két để hiện mã.'),
        color: neon.amber,
        child: _gate(neon),
      ),
      _Stage.qr => DialogShell(
        title: tr('Mã QR chuyển tài khoản'),
        subtitle: tr(
          'Trên máy kia, mở Neo Authenticator (hoặc Google Authenticator) và quét lần lượt từng mã. Mã chứa khóa bí mật chưa mã hóa: không chụp màn hình gửi đi.',
        ),
        color: neon.cyan,
        child: _qr(neon),
      ),
    };
  }

  // --- choose ------------------------------------------------------------------------

  Widget _pick(Neon neon) {
    if (_all.isEmpty) return HintText(tr('Két đang trống, chưa có gì để xuất.'));
    final needle = fold(_query.text.trim());
    final visible = needle.isEmpty ? _all : _all.where((a) => fold('${a.issuer} ${a.label}').contains(needle)).toList();
    final count = _selected.length;
    final rowHeight = 58.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                tr('Đã chọn {0} / {1}', [count, _all.length]),
                style: TextStyle(color: neon.ink, fontSize: 15, fontWeight: FontWeight.w600),
              ),
            ),
            NeonButton(
              label: _allChosen ? tr('Bỏ chọn tất cả') : tr('Chọn tất cả'),
              small: true,
              color: neon.lime,
              onPressed: () => setState(() {
                if (_allChosen) {
                  _selected.clear();
                } else {
                  _selected.addAll(_all.map((a) => a.id));
                }
              }),
            ),
          ],
        ),
        if (_all.length > 6) ...[
          const Gap(12),
          SearchBox(controller: _query, focusNode: _queryFocus, onChanged: () => setState(() {})),
        ],
        const Gap(10),
        Container(
          height: (visible.isEmpty ? rowHeight : visible.length * rowHeight).clamp(rowHeight, 300),
          decoration: BoxDecoration(
            color: neon.field,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: neon.panelEdge),
          ),
          child: visible.isEmpty
              ? Center(child: HintText(tr('Không có tài khoản khớp.')))
              : ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: ListView.builder(
                    padding: EdgeInsets.zero,
                    itemExtent: rowHeight,
                    itemCount: visible.length,
                    itemBuilder: (context, i) {
                      final account = visible[i];
                      final index = _all.indexOf(account) + 1;
                      return _PickRow(
                        account: account,
                        tone: account.isPinned ? neon.amber : accentFor(neon, index),
                        checked: _selected.contains(account.id),
                        onTap: () => setState(() {
                          if (!_selected.remove(account.id)) _selected.add(account.id);
                        }),
                      );
                    },
                  ),
                ),
        ),
        const Gap(16),
        RowActions(
          children: _allChosen
              ? [
                  NeonButton(label: tr('Mã QR'), icon: Icons.qr_code_2_rounded, onPressed: _showQr),
                  NeonButton(
                    label: tr('Lưu tệp mã hóa'),
                    kind: NeonButtonKind.primary,
                    color: neon.lime,
                    onPressed: () => _go(_Stage.file),
                  ),
                ]
              : [
                  NeonButton(label: tr('Lưu tệp'), onPressed: count == 0 ? null : () => _go(_Stage.file)),
                  NeonButton(
                    label: tr('Hiện mã QR'),
                    icon: Icons.qr_code_2_rounded,
                    kind: NeonButtonKind.primary,
                    color: neon.cyan,
                    onPressed: count == 0 ? null : _showQr,
                  ),
                ],
        ),
      ],
    );
  }

  // --- encrypted file ------------------------------------------------------------------

  Widget _file(Neon neon) {
    final count = _selected.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HintText(
          _allChosen ? tr('Toàn bộ {0} tài khoản.', [count]) : tr('{0} / {1} tài khoản đã chọn.', [count, _all.length]),
        ),
        const Gap(14),
        NeonField(label: tr('Mật khẩu tệp'), controller: _password, obscure: true, autofocus: true),
        const Gap(),
        NeonField(label: tr('Nhập lại'), controller: _again, obscure: true, onSubmitted: (_) => _exportFile()),
        if (_error != null) ...[const Gap(12), HintText(_error!, error: true)],
        const Gap(18),
        RowActions(
          children: [
            NeonButton(
              label: tr('Quay lại'),
              kind: NeonButtonKind.text,
              onPressed: _busy ? null : () => _go(_Stage.pick),
            ),
            NeonButton(
              label: _busy ? tr('Đang mã hóa…') : tr('Lưu tệp'),
              kind: NeonButtonKind.primary,
              color: neon.lime,
              onPressed: _busy ? null : _exportFile,
            ),
          ],
        ),
      ],
    );
  }

  // --- passphrase before secrets are shown -----------------------------------------------

  Widget _gate(Neon neon) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NeonField(
          label: tr('Mật khẩu két'),
          controller: _password,
          obscure: true,
          autofocus: true,
          onSubmitted: (_) => _busy ? null : _checkPassphrase(),
        ),
        if (_error != null) ...[const Gap(12), HintText(_error!, error: true)],
        const Gap(18),
        RowActions(
          children: [
            NeonButton(
              label: tr('Quay lại'),
              kind: NeonButtonKind.text,
              onPressed: _busy ? null : () => _go(_Stage.pick),
            ),
            NeonButton(
              label: _busy ? tr('Đang kiểm tra…') : tr('Hiện mã QR'),
              kind: NeonButtonKind.primary,
              color: neon.amber,
              onPressed: _busy ? null : _checkPassphrase,
            ),
          ],
        ),
      ],
    );
  }

  // --- QR codes ------------------------------------------------------------------------

  Widget _qr(Neon neon) {
    final count = _selected.length;
    final total = _parts.length;
    final part = _parts[_part];
    final sizes = [10, 5, 3, 1].where((n) => n < count).toList();
    final last = _part == total - 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (sizes.isNotEmpty) ...[
          NeonLabel(tr('Số tài khoản mỗi mã QR')),
          const Gap(8),
          NeonSegmented<int>(
            value: _perCode,
            dense: true,
            color: neon.cyan,
            options: [(0, tr('Một mã')), for (final n in sizes) (n, '$n')],
            onChanged: (value) => setState(() {
              _perCode = value;
              _part = 0;
              _rebuildParts();
            }),
          ),
          if (_perCode == 0 && total > 1) ...[
            const Gap(8),
            HintText(tr('{0} tài khoản quá nhiều cho một mã, đã chia thành {1} phần.', [count, total])),
          ],
          const Gap(16),
        ],
        if (total > 1) ...[
          Row(
            children: [
              Eyebrow(tr('Phần {0} / {1}', [_part + 1, total]), color: neon.magenta),
              const Spacer(),
              _Dots(count: total, current: _part, color: neon.magenta),
            ],
          ),
          const Gap(12),
        ],
        GestureDetector(
          onHorizontalDragEnd: (details) {
            final v = details.primaryVelocity ?? 0;
            if (v < -200) _step(1);
            if (v > 200) _step(-1);
          },
          child: QrCodeView(
            key: ValueKey(part.uri),
            data: part.uri,
            color: total > 1 ? neon.magenta : neon.cyan,
            maxSize: _qrSize(context),
          ),
        ),
        const Gap(12),
        Text(
          _names(part.accounts),
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: neon.inkSoft, fontSize: 13, height: 1.4),
        ),
        const Gap(16),
        if (total > 1)
          Row(
            children: [
              Expanded(
                child: NeonButton(
                  label: _part == 0 ? tr('Chọn lại') : tr('Phần trước'),
                  icon: Icons.chevron_left_rounded,
                  expand: true,
                  onPressed: _part == 0 ? () => _go(_Stage.pick) : () => _step(-1),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: last
                    ? NeonButton(
                        label: tr('Xong'),
                        kind: NeonButtonKind.primary,
                        color: neon.cyan,
                        expand: true,
                        onPressed: () => Navigator.of(context).pop(),
                      )
                    : NeonButton(
                        label: tr('Phần tiếp'),
                        icon: Icons.chevron_right_rounded,
                        kind: NeonButtonKind.primary,
                        color: neon.magenta,
                        expand: true,
                        onPressed: () => _step(1),
                      ),
              ),
            ],
          )
        else
          RowActions(
            children: [
              NeonButton(label: tr('Chọn lại'), kind: NeonButtonKind.text, onPressed: () => _go(_Stage.pick)),
              NeonButton(
                label: tr('Xong'),
                kind: NeonButtonKind.primary,
                color: neon.cyan,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
      ],
    );
  }
}

/// Leaves room for the header, the size choice and the step buttons, so the
/// whole step fits on a phone screen without scrolling.
double _qrSize(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  final pad = MediaQuery.paddingOf(context);
  return (size.height - pad.vertical - 470).clamp(200.0, 360.0);
}

/// "Binance · GitHub · Facebook (Facebook 2)": the issuer, plus the label
/// where two accounts in the part share an issuer.
String _names(List<AccountDraft> accounts) {
  final counts = <String, int>{};
  for (final a in accounts) {
    counts[a.issuer] = (counts[a.issuer] ?? 0) + 1;
  }
  return [
    for (final a in accounts)
      a.issuer.isEmpty
          ? a.label
          : (counts[a.issuer]! > 1 && a.label.isNotEmpty ? '${a.issuer} (${a.label})' : a.issuer),
  ].join('  ·  ');
}

class _PickRow extends StatelessWidget {
  const _PickRow({required this.account, required this.tone, required this.checked, required this.onTap});
  final Account account;
  final Color tone;
  final bool checked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    return Semantics(
      checked: checked,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(7),
                  color: checked ? tone : Colors.transparent,
                  border: Border.all(color: checked ? tone : neon.inkFaint, width: 1.6),
                  boxShadow: checked ? neon.glow(tone, radius: 10, intensity: 0.6) : null,
                ),
                child: checked ? Icon(Icons.check_rounded, size: 16, color: neon.bgDeep) : null,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      account.issuer.isEmpty ? account.label : account.issuer,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: tone, fontSize: 14, fontWeight: FontWeight.w700, letterSpacing: 0.6),
                    ),
                    if (account.issuer.isNotEmpty)
                      Text(
                        account.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: neon.inkDim, fontSize: 12.5),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Dots extends StatelessWidget {
  const _Dots({required this.count, required this.current, required this.color});
  final int count;
  final int current;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    if (count > 12) return const SizedBox.shrink();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < count; i++)
          AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            margin: const EdgeInsets.only(left: 5),
            width: i == current ? 16 : 7,
            height: 7,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(4),
              color: i <= current ? color : neon.inkFaint.withValues(alpha: 0.5),
              boxShadow: i == current ? neon.glow(color, radius: 8, intensity: 0.6) : null,
            ),
          ),
      ],
    );
  }
}
