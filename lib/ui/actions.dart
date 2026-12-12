import 'package:flutter/material.dart';

import '../app/controller.dart';
import '../core/files.dart';
import '../core/import_payload.dart';
import '../core/models.dart';
import '../core/qr.dart';
import 'dialogs/account_dialog.dart';
import 'dialogs/export_dialog.dart';
import 'dialogs/secret_dialogs.dart';
import 'dialogs/sync_dialog.dart';
import 'screens/scan_screen.dart';
import 'widgets/dialog_shell.dart';
import '../l10n/l10n.dart';

/// The dialogs every layout opens, in one place so desktop and mobile behave alike.
class AppActions {
  const AppActions(this.controller);
  final AppController controller;

  Future<void> openAccount(BuildContext context, {Account? editing, List<String>? incoming}) {
    final c = controller;
    return showNeonDialog<void>(
      context,
      (context) => AccountDialog(
        editing: editing != null,
        initial: editing,
        incoming: incoming,
        clock: c.clock,
        hasPassphrase: c.hasPassphrase,
        verifyPassphrase: c.verifyPassphrase,
        confirmOwner: () => c.confirmOwner(tr('Xác nhận để hiện khóa bí mật')),
        onSubmit: (drafts) {
          if (editing != null) {
            if (drafts.isEmpty) return false;
            return c.editAccount(editing.id, drafts.first);
          }
          return c.addDrafts(drafts);
        },
      ),
    );
  }

  Future<void> openBackup(BuildContext context, {required bool export}) => showNeonDialog<void>(
    context,
    (context) => export
        ? ExportDialog(
            accounts: controller.vault?.accounts ?? const [],
            hasPassphrase: controller.hasPassphrase,
            verifyPassphrase: controller.verifyPassphrase,
            confirmOwner: () => controller.confirmOwner(tr('Xác nhận để hiện mã QR chứa khóa bí mật')),
          )
        : ImportDialog(onImport: controller.addDrafts),
  );

  Future<void> openPassphrase(BuildContext context) => showNeonDialog<void>(
    context,
    (context) => PassphraseDialog(
      hasPassphrase: controller.hasPassphrase,
      onSet: controller.setPassphrase,
      onClear: controller.clearPassphrase,
    ),
  );

  Future<void> openSync(BuildContext context) =>
      showNeonDialog<void>(context, (context) => SyncDialog(controller: controller));

  /// Full-screen camera. A single account is added straight away; a Google
  /// Authenticator export (several accounts) opens the review list first.
  Future<void> openScanner(BuildContext context) async {
    final outcome = await Navigator.of(context).push<ScanOutcome>(
      PageRouteBuilder(
        opaque: true,
        transitionDuration: const Duration(milliseconds: 220),
        reverseTransitionDuration: const Duration(milliseconds: 180),
        pageBuilder: (context, _, _) => ScanScreen(controller: controller),
        transitionsBuilder: (context, animation, _, child) => FadeTransition(
          opacity: CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
          child: child,
        ),
      ),
    );
    if (!context.mounted || outcome == null) return;
    switch (outcome) {
      case ScanReview(:final payloads):
        await openAccount(context, incoming: payloads);
      case ScanManual():
        await openAccount(context);
    }
  }

  /// QR images from the photo library (phone) or a file dialog (desktop).
  Future<void> addFromImages(BuildContext context) async {
    final files = await pickQrImages();
    if (files.isEmpty || !context.mounted) return;
    final payloads = <String>[];
    for (final file in files) {
      try {
        payloads.add(await decodeQrFile(await file.bytes()));
      } catch (_) {}
    }
    if (!context.mounted) return;
    if (payloads.isEmpty) {
      controller.notify(
        files.length == 1
            ? tr('Không tìm thấy mã QR trong ảnh.')
            : tr('Không tìm thấy mã QR trong {0} ảnh.', [files.length]),
      );
      return;
    }
    if (payloads.length < files.length) {
      controller.notify(tr('Bỏ qua {0} ảnh không có mã QR.', [files.length - payloads.length]));
    }
    await addPayloads(context, payloads);
  }

  /// Quick add for one account; anything larger (or unreadable) goes through the review dialog.
  Future<void> addPayloads(BuildContext context, List<String> payloads) async {
    if (payloads.length == 1) {
      try {
        final drafts = parsePayload(payloads.single);
        if (drafts.length == 1) {
          controller.addDrafts(drafts);
          return;
        }
      } catch (_) {}
    }
    await openAccount(context, incoming: payloads);
  }
}
