import 'dart:async';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/files.dart';
import '../../core/format.dart';
import '../../core/import_payload.dart';
import '../../core/models.dart';
import '../../core/otp.dart';
import '../../core/qr.dart';
import '../platform.dart';
import '../theme.dart';
import '../widgets/camera_scanner.dart';
import '../widgets/dialog_shell.dart';
import '../widgets/neon.dart';
import '../../l10n/l10n.dart';

enum _Tab { manual, link, qr }

/// Returns true when the dialog should close.
typedef SubmitDrafts = bool Function(List<AccountDraft> drafts);

class AccountDialog extends StatefulWidget {
  const AccountDialog({
    super.key,
    required this.editing,
    required this.clock,
    required this.onSubmit,
    this.initial,
    this.incoming,
    this.hasPassphrase = false,
    this.verifyPassphrase,
    this.confirmOwner,
  });

  final bool editing;
  final Account? initial;

  /// Text read from QR images dropped on the window.
  final List<String>? incoming;
  final ValueNotifier<int> clock;
  final SubmitDrafts onSubmit;

  /// Editing keeps the secret hidden until the owner proves who they are, the
  /// same way the QR export does: the vault passphrase when there is one,
  /// otherwise Face ID / fingerprint when the app lock is on.
  final bool hasPassphrase;
  final Future<void> Function(String passphrase)? verifyPassphrase;
  final Future<bool> Function()? confirmOwner;

  @override
  State<AccountDialog> createState() => _AccountDialogState();
}

class _AccountDialogState extends State<AccountDialog> {
  _Tab _tab = _Tab.manual;
  late AccountDraft _form = widget.initial ?? AccountDraft.empty;
  late final _issuer = TextEditingController(text: _form.issuer);
  late final _label = TextEditingController(text: _form.label);
  late final _secret = TextEditingController(text: _form.secret);
  late final _period = TextEditingController(text: '${_form.period}');
  late final _counter = TextEditingController(text: '${_form.counter ?? 0}');
  final _link = TextEditingController();
  final _gatePassword = TextEditingController();
  final _gateFocus = FocusNode();

  /// The secret of an existing account stays masked until [_requestSecret] succeeds.
  late bool _secretShown = !widget.editing;
  bool _asking = false;
  bool _gateBusy = false;
  String? _gateError;
  VoidCallback? _afterReveal;
  List<AccountDraft>? _found;
  List<bool> _picked = [];
  String? _error;
  bool _cameraOn = false;
  bool _copiedLink = false;
  bool _reading = false;
  bool _dragOver = false;
  late bool _showAdvanced =
      _form.algorithm != Algorithm.sha1 || _form.digits != 6 || _form.period != 30 || _form.type != OtpType.totp;

  @override
  void initState() {
    super.initState();
    final incoming = widget.incoming;
    if (incoming != null && incoming.isNotEmpty) {
      final drafts = <AccountDraft>[];
      final failed = <String>[];
      for (final raw in incoming) {
        try {
          drafts.addAll(parsePayload(raw));
        } catch (error) {
          failed.add(errorMessage(error));
        }
      }
      if (drafts.isNotEmpty) {
        _showFound(drafts, failed.isNotEmpty ? tr('Không đọc được {0} ảnh.', [failed.length]) : null);
      } else if (failed.isNotEmpty) {
        _error = failed.first;
      }
      if (_found != null || _error != null) _tab = _Tab.qr;
    }
  }

  @override
  void dispose() {
    for (final c in [_issuer, _label, _secret, _period, _counter, _link, _gatePassword]) {
      c.dispose();
    }
    _gateFocus.dispose();
    super.dispose();
  }

  /// Runs [then] once the secret may be shown, asking for proof first if needed.
  Future<void> _requestSecret({VoidCallback? then}) async {
    if (_secretShown) {
      then?.call();
      return;
    }
    if (widget.hasPassphrase && widget.verifyPassphrase != null) {
      setState(() {
        _asking = true;
        _gateError = null;
        _afterReveal = then;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _gateFocus.requestFocus();
      });
      return;
    }
    final confirm = widget.confirmOwner;
    if (confirm != null && !await confirm()) return;
    if (!mounted) return;
    setState(() => _secretShown = true);
    then?.call();
  }

  Future<void> _checkGate() async {
    setState(() {
      _gateBusy = true;
      _gateError = null;
    });
    try {
      await widget.verifyPassphrase!(_gatePassword.text);
      if (!mounted) return;
      final then = _afterReveal;
      setState(() {
        _secretShown = true;
        _asking = false;
        _afterReveal = null;
      });
      then?.call();
    } catch (error) {
      if (mounted) setState(() => _gateError = errorMessage(error));
    } finally {
      _gatePassword.clear();
      if (mounted) setState(() => _gateBusy = false);
    }
  }

  Widget _hiddenSecret(Neon neon) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NeonLabel(tr('Khóa bí mật')),
        const Gap(6),
        Row(
          children: [
            Expanded(
              child: Text(
                '••••  ••••  ••••  ••••',
                style: TextStyle(color: neon.inkDim, fontSize: 16, letterSpacing: 2),
              ),
            ),
            if (!_asking)
              NeonButton(
                label: tr('Hiện'),
                kind: NeonButtonKind.text,
                color: neon.violet,
                onPressed: () => _requestSecret(),
              ),
          ],
        ),
        if (_asking) ...[
          const Gap(8),
          NeonField(
            label: tr('Mật khẩu két'),
            controller: _gatePassword,
            focusNode: _gateFocus,
            obscure: true,
            onSubmitted: (_) => _gateBusy ? null : _checkGate(),
          ),
          if (_gateError != null) ...[const Gap(8), HintText(_gateError!, error: true)],
          const Gap(8),
          Align(
            alignment: Alignment.centerRight,
            child: NeonButton(
              label: _gateBusy ? tr('Đang kiểm tra…') : tr('Xác nhận'),
              color: neon.amber,
              onPressed: _gateBusy ? null : _checkGate,
            ),
          ),
        ],
      ],
    );
  }

  void _sync() {
    _form = AccountDraft(
      issuer: _issuer.text,
      label: _label.text,
      secret: _secret.text,
      algorithm: _form.algorithm,
      digits: _form.digits,
      period: int.tryParse(_period.text) ?? 0,
      type: _form.type,
      counter: int.tryParse(_counter.text) ?? 0,
    );
  }

  void _setForm(AccountDraft draft) {
    _form = draft;
    _issuer.text = draft.issuer;
    _label.text = draft.label;
    _secret.text = draft.secret;
    _period.text = '${draft.period}';
    _counter.text = '${draft.counter ?? 0}';
  }

  void _showFound(List<AccountDraft> drafts, [String? warning]) {
    if (drafts.length == 1 && drafts.first.label.isEmpty) {
      _setForm(drafts.first);
      _found = null;
      _tab = _Tab.manual;
      _error = warning;
      return;
    }
    _found = drafts;
    _picked = List.filled(drafts.length, true);
    _error = warning;
  }

  void _acceptRaw(String raw) {
    setState(() {
      try {
        _showFound(parsePayload(raw));
      } catch (error) {
        _error = errorMessage(error);
      }
    });
  }

  AccountDraft? get _preview {
    try {
      return buildDraft(_form);
    } catch (_) {
      return null;
    }
  }

  void _submit(List<AccountDraft> drafts) {
    if (widget.onSubmit(drafts) && mounted) Navigator.of(context).pop();
  }

  void _saveManual() {
    _sync();
    try {
      _submit([buildDraft(_form)]);
    } catch (error) {
      setState(() => _error = errorMessage(error));
    }
  }

  Future<void> _onFiles(List<PickedFile> files) async {
    if (files.isEmpty || _reading) return;
    setState(() {
      _reading = true;
      _error = null;
    });
    final drafts = <AccountDraft>[];
    final failed = <String>[];
    String? singleError;
    try {
      for (final file in files) {
        try {
          drafts.addAll(parsePayload(await decodeQrFile(await file.bytes())));
        } catch (error) {
          failed.add(file.name);
          singleError = errorMessage(error);
        }
      }
      if (!mounted) return;
      setState(() {
        if (drafts.isEmpty) {
          _error = files.length == 1 && singleError != null
              ? singleError
              : tr('Không tìm thấy mã QR trong {0} ảnh.', [files.length]);
          return;
        }
        final warning = failed.isEmpty
            ? null
            : failed.length == 1
            ? tr('Không đọc được ảnh {0}.', [failed.first])
            : tr('Không đọc được {0} ảnh.', [failed.length]);
        _showFound(drafts, warning);
      });
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  Future<void> _chooseImages() async {
    await _onFiles(await pickQrImages());
  }

  void _startCamera() {
    setState(() {
      _error = null;
      if (!cameraSupported) {
        _error = tr('Thiết bị này không mở được camera.');
        return;
      }
      _cameraOn = true;
    });
  }

  Future<void> _copySetupLink() async {
    final preview = _preview;
    if (preview == null) return;
    await Clipboard.setData(ClipboardData(text: toOtpauth(preview)));
    setState(() => _copiedLink = true);
    Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _copiedLink = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    final found = _found;
    return DialogShell(
      eyebrow: tr('Két'),
      title: widget.editing ? tr('Sửa tài khoản') : tr('Thêm tài khoản'),
      color: neon.cyan,
      width: 560,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!widget.editing && found == null) ...[
            NeonSegmented<_Tab>(
              value: _tab,
              color: neon.magenta,
              options: [(_Tab.manual, tr('Nhập tay')), (_Tab.link, tr('Liên kết')), (_Tab.qr, tr('Mã QR'))],
              onChanged: (tab) => setState(() {
                _tab = tab;
                _error = null;
                if (tab != _Tab.qr) _cameraOn = false;
              }),
            ),
            const Gap(18),
          ],
          if (found != null) _review(found),
          if (found == null && (widget.editing || _tab == _Tab.manual)) _manual(),
          if (found == null && !widget.editing && _tab == _Tab.link) _linkTab(),
          if (found == null && !widget.editing && _tab == _Tab.qr) _qrTab(),
          if (_error != null) ...[const Gap(12), HintText(_error!, error: true)],
        ],
      ),
    );
  }

  Widget _review(List<AccountDraft> found) {
    final neon = context.neon;
    final selected = [
      for (var i = 0; i < found.length; i++)
        if (_picked[i]) found[i],
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HintText(tr('Chọn tài khoản muốn đưa vào két. Mã bên dưới là mã đang có hiệu lực.')),
        const Gap(12),
        ValueListenableBuilder<int>(
          valueListenable: widget.clock,
          builder: (context, now, _) => Column(
            children: [
              for (var i = 0; i < found.length; i++)
                ReviewRow(
                  title: found[i].issuer.isEmpty ? tr('Tài khoản') : found[i].issuer,
                  subtitle: found[i].label,
                  trailing: tryGenerate(found[i], now) ?? '—',
                  checked: _picked[i],
                  onChanged: (value) => setState(() => _picked[i] = value),
                  color: neon.cyan,
                ),
            ],
          ),
        ),
        const Gap(14),
        RowActions(
          children: [
            NeonButton(label: tr('Quay lại'), onPressed: () => setState(() => _found = null)),
            NeonButton(
              label: tr('Thêm {0} tài khoản', [selected.length]),
              kind: NeonButtonKind.primary,
              onPressed: selected.isEmpty ? null : () => _submit(selected),
            ),
          ],
        ),
      ],
    );
  }

  Widget _manual() {
    final neon = context.neon;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NeonField(
          label: tr('Nhà phát hành'),
          controller: _issuer,
          autofocus: true,
          hint: 'GitHub, Google, Microsoft…',
          onChanged: (_) => setState(_sync),
          onSubmitted: (_) => _saveManual(),
        ),
        const Gap(),
        NeonField(
          label: tr('Tên tài khoản'),
          controller: _label,
          hint: 'ada@studio',
          onChanged: (_) => setState(_sync),
          onSubmitted: (_) => _saveManual(),
        ),
        const Gap(),
        if (_secretShown)
          NeonField(
            label: tr('Khóa bí mật'),
            controller: _secret,
            mono: true,
            hint: 'JBSWY3DPEHPK3PXP',
            textCapitalization: TextCapitalization.characters,
            onChanged: (_) => setState(_sync),
            onSubmitted: (_) => _saveManual(),
          )
        else
          _hiddenSecret(neon),
        const Gap(),
        _Advanced(
          open: _showAdvanced,
          onToggle: () => setState(() => _showAdvanced = !_showAdvanced),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              NeonLabel(tr('Loại')),
              const Gap(7),
              NeonSegmented<OtpType>(
                value: _form.type,
                options: [(OtpType.totp, tr('TOTP — theo thời gian')), (OtpType.hotp, tr('HOTP — theo lượt'))],
                onChanged: (type) => setState(() {
                  _sync();
                  _form = _form.copyWith(type: type);
                }),
              ),
              const Gap(),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    flex: 3,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        NeonLabel(tr('Thuật toán')),
                        const Gap(7),
                        NeonSegmented<Algorithm>(
                          value: _form.algorithm,
                          dense: true,
                          options: [for (final a in Algorithm.values) (a, a.display)],
                          onChanged: (algorithm) => setState(() {
                            _sync();
                            _form = _form.copyWith(algorithm: algorithm);
                          }),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        NeonLabel(tr('Số chữ số')),
                        const Gap(7),
                        NeonSegmented<int>(
                          value: _form.digits,
                          dense: true,
                          options: const [(6, '6'), (8, '8')],
                          onChanged: (digits) => setState(() {
                            _sync();
                            _form = _form.copyWith(digits: digits);
                          }),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const Gap(),
              if (_form.type == OtpType.totp)
                NeonField(
                  label: tr('Chu kỳ (giây)'),
                  controller: _period,
                  mono: true,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(3)],
                  onChanged: (_) => setState(_sync),
                )
              else
                NeonField(
                  label: tr('Bộ đếm'),
                  controller: _counter,
                  mono: true,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(15)],
                  onChanged: (_) => setState(_sync),
                ),
              const Gap(10),
              HintText(tr('Google Authenticator dùng SHA-1, 6 chữ số, chu kỳ 30 giây.')),
            ],
          ),
        ),
        const Gap(),
        ValueListenableBuilder<int>(
          valueListenable: widget.clock,
          builder: (context, now, _) {
            final preview = _preview;
            final code = preview == null ? null : tryGenerate(preview, now);
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: neon.lime.withValues(alpha: 0.45)),
                color: neon.lime.withValues(alpha: 0.05),
              ),
              child: Row(
                children: [
                  NeonLabel(tr('Mã hiện tại'), color: neon.inkDim),
                  const Spacer(),
                  Text(
                    code ?? '— — —',
                    style: TextStyle(
                      fontFamily: monoFont,
                      fontFamilyFallback: monoFallback,
                      fontSize: 22,
                      letterSpacing: 4,
                      color: code == null ? neon.inkFaint : neon.lime,
                      shadows: code == null ? null : neon.textGlow(neon.lime, radius: 14),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        if (widget.editing && _preview != null) ...[
          const Gap(8),
          Align(
            alignment: Alignment.centerLeft,
            child: NeonButton(
              label: _copiedLink ? tr('Đã chép liên kết thiết lập') : tr('Chép liên kết thiết lập'),
              kind: NeonButtonKind.text,
              color: neon.violet,
              onPressed: () => _requestSecret(then: _copySetupLink),
            ),
          ),
        ],
        const Gap(18),
        RowActions(
          children: [
            NeonButton(label: tr('Hủy'), onPressed: () => Navigator.of(context).pop()),
            NeonButton(
              label: widget.editing ? tr('Lưu thay đổi') : tr('Lưu tài khoản'),
              kind: NeonButtonKind.primary,
              onPressed: _saveManual,
            ),
          ],
        ),
      ],
    );
  }

  Widget _linkTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NeonField(
          label: tr('Liên kết otpauth hoặc mã xuất'),
          controller: _link,
          maxLines: 5,
          mono: true,
          autofocus: true,
          hint: 'otpauth://totp/...',
        ),
        const Gap(10),
        HintText(tr('Dán một hoặc nhiều liên kết. Mã xuất của Google Authenticator cũng dùng được.')),
        const Gap(16),
        RowActions(
          children: [
            NeonButton(
              label: tr('Đọc liên kết'),
              kind: NeonButtonKind.primary,
              onPressed: () => _acceptRaw(_link.text),
            ),
          ],
        ),
      ],
    );
  }

  Widget _qrTab() {
    final neon = context.neon;
    final tone = _dragOver ? neon.magenta : neon.cyan;
    Widget dropZone(Widget child) => isMobile
        ? child
        : DropTarget(
            onDragEntered: (_) => setState(() => _dragOver = true),
            onDragExited: (_) => setState(() => _dragOver = false),
            onDragDone: (detail) {
              setState(() => _dragOver = false);
              _onFiles([for (final f in detail.files) (name: f.name, bytes: f.readAsBytes)]);
            },
            child: child,
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        dropZone(
          MouseRegion(
            cursor: _reading ? SystemMouseCursors.basic : SystemMouseCursors.click,
            child: GestureDetector(
              onTap: _reading ? null : _chooseImages,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding: const EdgeInsets.symmetric(vertical: 34, horizontal: 20),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  color: tone.withValues(alpha: _dragOver ? 0.1 : 0.04),
                  border: Border.all(color: tone.withValues(alpha: _dragOver ? 1 : 0.5), width: 1.4),
                  boxShadow: neon.glow(tone, radius: _dragOver ? 26 : 10, intensity: _dragOver ? 1 : 0.4),
                ),
                child: Column(
                  children: [
                    Icon(Icons.qr_code_scanner_rounded, size: 34, color: tone, shadows: neon.textGlow(tone)),
                    const Gap(10),
                    Text(
                      _reading
                          ? tr('Đang đọc ảnh…')
                          : isMobile
                          ? tr('Chọn ảnh mã QR trong thư viện')
                          : tr('Thả ảnh mã QR vào đây'),
                      style: TextStyle(color: neon.ink, fontWeight: FontWeight.w700, fontSize: 15),
                    ),
                    const Gap(4),
                    HintText(
                      isMobile
                          ? tr('Có thể chọn nhiều ảnh chụp màn hình cùng lúc')
                          : tr('Có thể thả hoặc chọn nhiều ảnh PNG, JPEG cùng lúc'),
                      center: true,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (_cameraOn) ...[
          const Gap(),
          CameraScanner(
            onCode: (text) {
              setState(() => _cameraOn = false);
              _acceptRaw(text);
            },
            onError: (message) => setState(() {
              _cameraOn = false;
              _error = message;
            }),
          ),
        ],
        const Gap(16),
        RowActions(
          children: [
            NeonButton(label: tr('Chọn ảnh'), onPressed: _reading ? null : _chooseImages),
            if (_cameraOn)
              NeonButton(label: tr('Đóng camera'), onPressed: () => setState(() => _cameraOn = false))
            else
              NeonButton(label: tr('Quét bằng camera'), kind: NeonButtonKind.primary, onPressed: _startCamera),
          ],
        ),
      ],
    );
  }
}

class _Advanced extends StatelessWidget {
  const _Advanced({required this.open, required this.onToggle, required this.child});
  final bool open;
  final VoidCallback onToggle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: neon.violet.withValues(alpha: open ? 0.5 : 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: onToggle,
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                child: Row(
                  children: [
                    AnimatedRotation(
                      turns: open ? 0.25 : 0,
                      duration: const Duration(milliseconds: 160),
                      child: Icon(Icons.chevron_right_rounded, size: 18, color: neon.violet),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      tr('Tùy chọn nâng cao'),
                      style: TextStyle(color: neon.inkSoft, fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (open) Padding(padding: const EdgeInsets.fromLTRB(14, 0, 14, 14), child: child),
        ],
      ),
    );
  }
}

class ReviewRow extends StatelessWidget {
  const ReviewRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.checked,
    required this.onChanged,
    required this.color,
    this.trailing = '',
  });

  final String title;
  final String subtitle;
  final String trailing;
  final bool checked;
  final ValueChanged<bool> onChanged;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: () => onChanged(!checked),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: color.withValues(alpha: checked ? 0.6 : 0.2)),
              color: checked ? color.withValues(alpha: 0.06) : null,
            ),
            child: Row(
              children: [
                Checkbox(value: checked, onChanged: (value) => onChanged(value ?? false)),
                const SizedBox(width: 4),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(color: neon.ink, fontWeight: FontWeight.w700),
                      ),
                      if (subtitle.isNotEmpty)
                        Text(
                          subtitle,
                          style: TextStyle(color: neon.inkDim, fontSize: 12.5, fontStyle: FontStyle.italic),
                        ),
                    ],
                  ),
                ),
                if (trailing.isNotEmpty)
                  Text(
                    trailing,
                    style: TextStyle(
                      fontFamily: monoFont,
                      fontFamilyFallback: monoFallback,
                      color: neon.lime,
                      fontSize: 15,
                      letterSpacing: 2,
                      shadows: neon.textGlow(neon.lime, radius: 10, intensity: 0.6),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
