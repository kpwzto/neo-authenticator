import 'package:flutter/material.dart';

import '../../core/backup.dart';
import '../../core/files.dart';
import '../../core/format.dart';
import '../../core/import_payload.dart';
import '../../core/models.dart';
import '../../core/otp.dart';
import '../../core/vault_codec.dart';
import '../theme.dart';
import '../widgets/dialog_shell.dart';
import '../widgets/neon.dart';
import '../../l10n/l10n.dart';

class PassphraseDialog extends StatefulWidget {
  const PassphraseDialog({super.key, required this.hasPassphrase, required this.onSet, required this.onClear});

  final bool hasPassphrase;
  final Future<void> Function(String next, String? current) onSet;
  final Future<void> Function(String current) onClear;

  @override
  State<PassphraseDialog> createState() => _PassphraseDialogState();
}

class _PassphraseDialogState extends State<PassphraseDialog> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _again = TextEditingController();
  String? _error;
  bool _busy = false;
  bool _removing = false;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _again.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _error = null);
    if (_next.text.length < 8) {
      setState(() => _error = tr('Mật khẩu cần ít nhất 8 ký tự.'));
      return;
    }
    if (_next.text != _again.text) {
      setState(() => _error = tr('Mật khẩu nhập lại chưa khớp.'));
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.onSet(_next.text, widget.hasPassphrase ? _current.text : null);
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) setState(() => _error = errorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _clear() async {
    setState(() => _busy = true);
    try {
      await widget.onClear(_current.text);
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) setState(() => _error = errorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    return DialogShell(
      eyebrow: tr('Bảo mật'),
      title: widget.hasPassphrase ? tr('Đổi mật khẩu') : tr('Đặt mật khẩu'),
      subtitle: tr('Nếu quên mật khẩu này, các mã trong két không thể khôi phục. Hãy xuất bản sao lưu trước.'),
      color: neon.violet,
      child: AutofillGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.hasPassphrase) ...[
              NeonField(label: tr('Mật khẩu hiện tại'), controller: _current, obscure: true, autofocus: true),
              const Gap(),
            ],
            NeonField(
              label: tr('Mật khẩu mới'),
              controller: _next,
              obscure: true,
              autofocus: !widget.hasPassphrase,
              onSubmitted: (_) => _submit(),
            ),
            const Gap(),
            NeonField(label: tr('Nhập lại'), controller: _again, obscure: true, onSubmitted: (_) => _submit()),
            if (_error != null) ...[const Gap(12), HintText(_error!, error: true)],
            const Gap(18),
            Row(
              children: [
                if (widget.hasPassphrase)
                  NeonButton(
                    label: tr('Gỡ mật khẩu'),
                    kind: NeonButtonKind.danger,
                    onPressed: () => setState(() {
                      _removing = true;
                      _error = null;
                    }),
                  ),
                const Spacer(),
                NeonButton(
                  label: _busy ? tr('Đang lưu…') : tr('Lưu mật khẩu'),
                  kind: NeonButtonKind.primary,
                  color: neon.violet,
                  onPressed: _busy ? null : _submit,
                ),
              ],
            ),
            if (_removing) ...[
              const Gap(18),
              NeonField(label: tr('Nhập mật khẩu hiện tại để gỡ'), controller: _current, obscure: true),
              const Gap(10),
              Align(
                alignment: Alignment.centerLeft,
                child: NeonButton(
                  label: tr('Xác nhận gỡ'),
                  kind: NeonButtonKind.danger,
                  onPressed: _busy ? null : _clear,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Import an encrypted backup file or a text file of otpauth links.
/// (Export lives in export_dialog.dart.)
class ImportDialog extends StatefulWidget {
  const ImportDialog({super.key, required this.onImport});

  final void Function(List<AccountDraft> drafts) onImport;

  @override
  State<ImportDialog> createState() => _ImportDialogState();
}

class _ImportDialogState extends State<ImportDialog> {
  final _password = TextEditingController();
  String? _error;
  bool _busy = false;
  String? _fileText;
  String _fileName = '';
  bool _needsPassword = false;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _chooseFile() async {
    setState(() => _error = null);
    try {
      final file = await pickAndReadText();
      if (file == null) return;
      setState(() {
        _fileName = file.name;
        _fileText = file.text;
      });
      if (isBackupFile(file.text)) {
        setState(() => _needsPassword = true);
        return;
      }
      final drafts = parsePayload(file.text);
      widget.onImport(drafts);
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) setState(() => _error = errorMessage(error));
    }
  }

  Future<void> _openBackup() async {
    final text = _fileText;
    if (text == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final plain = await decryptBackup(text, _password.text);
      final vault = parseVault(plain);
      if (vault.accounts.isEmpty) throw AppError(tr('Bản sao không có tài khoản.'));
      widget.onImport([for (final account in vault.accounts) toDraft(account)]);
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) setState(() => _error = errorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    return DialogShell(
      title: tr('Nhập bản sao'),
      subtitle: tr('Chọn tệp Authenticator đã mã hóa, hoặc một tệp văn bản chứa liên kết otpauth.'),
      color: neon.lime,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NeonButton(label: tr('Chọn tệp'), kind: NeonButtonKind.primary, color: neon.lime, onPressed: _chooseFile),
          if (_fileName.isNotEmpty) ...[const Gap(10), HintText(_fileName)],
          if (_needsPassword) ...[
            const Gap(),
            NeonField(
              label: tr('Mật khẩu tệp'),
              controller: _password,
              obscure: true,
              autofocus: true,
              onSubmitted: (_) => _openBackup(),
            ),
            const Gap(14),
            NeonButton(
              label: _busy ? tr('Đang mở…') : tr('Thêm vào két'),
              kind: NeonButtonKind.primary,
              onPressed: _busy ? null : _openBackup,
            ),
          ],
          if (_error != null) ...[const Gap(12), HintText(_error!, error: true)],
        ],
      ),
    );
  }
}
