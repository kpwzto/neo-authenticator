import 'dart:io';

import 'package:flutter/material.dart';

import '../../app/controller.dart';
import '../actions.dart';
import '../theme.dart';
import '../widgets/app_lock_controls.dart';
import '../widgets/dialog_shell.dart';
import '../widgets/neon.dart';

/// Everything the desktop rail holds, minus the codes: display, adding,
/// security, backups and Google Drive.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.controller});
  final AppController controller;

  static Route<void> route(AppController controller) => PageRouteBuilder(
    transitionDuration: const Duration(milliseconds: 260),
    reverseTransitionDuration: const Duration(milliseconds: 200),
    pageBuilder: (context, _, _) => SettingsScreen(controller: controller),
    transitionsBuilder: (context, animation, _, child) {
      final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
      return SlideTransition(
        position: Tween(begin: const Offset(1, 0), end: Offset.zero).animate(curved),
        child: child,
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    final actions = AppActions(controller);
    return Material(
      color: neon.bg,
      child: NeonBackdrop(
        child: SafeArea(
          bottom: false,
          child: ListenableBuilder(
            listenable: controller,
            builder: (context, _) {
              final vault = controller.vault;
              if (vault == null) return const SizedBox.shrink();
              final link = vault.settings.sync;
              final status = controller.syncStatus;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(6, 6, 16, 4),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: 'Quay lại',
                          onPressed: () => Navigator.of(context).pop(),
                          icon: Icon(
                            Platform.isIOS ? Icons.arrow_back_ios_new_rounded : Icons.arrow_back_rounded,
                            color: neon.cyan,
                            shadows: neon.textGlow(neon.cyan, radius: 10),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Cài đặt',
                          style: TextStyle(
                            fontFamily: displayFont,
                            fontSize: 28,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.8,
                            color: neon.ink,
                            shadows: neon.textGlow(neon.cyan, radius: 18, intensity: 0.55),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      padding: EdgeInsets.fromLTRB(16, 8, 16, 24 + MediaQuery.paddingOf(context).bottom),
                      children: [
                        _Section(
                          title: 'Hiển thị',
                          color: neon.violet,
                          children: [
                            Text('Giao diện', style: TextStyle(color: neon.inkDim, fontSize: 12)),
                            const Gap(8),
                            SkinPicker(value: controller.skin, onChanged: controller.setSkin),
                            const Gap(12),
                            if (controller.skin == Skin.neon) ...[
                              ThemeSwitch(value: controller.theme, onChanged: controller.setTheme),
                              const Gap(10),
                            ],
                            NeonSwitch(
                              value: vault.settings.hideCodes,
                              onChanged: (_) => controller.toggleHideCodes(),
                              label: 'Ẩn mã cho đến khi chạm',
                            ),
                          ],
                        ),
                        _Section(
                          title: 'Thêm tài khoản',
                          color: neon.cyan,
                          children: [
                            _Tile(
                              icon: Icons.qr_code_scanner_rounded,
                              color: neon.cyan,
                              title: 'Quét mã QR',
                              subtitle: 'Dùng camera, thêm ngay một tài khoản',
                              onTap: () => actions.openScanner(context),
                            ),
                            _Tile(
                              icon: Icons.photo_library_outlined,
                              color: neon.cyan,
                              title: 'Chọn ảnh mã QR',
                              subtitle: 'Ảnh chụp màn hình, cả mã xuất của Google Authenticator',
                              onTap: () => actions.addFromImages(context),
                            ),
                            _Tile(
                              icon: Icons.keyboard_alt_outlined,
                              color: neon.cyan,
                              title: 'Nhập tay hoặc dán liên kết',
                              subtitle: 'Khóa bí mật hoặc otpauth://',
                              onTap: () => actions.openAccount(context),
                            ),
                          ],
                        ),
                        _Section(
                          title: 'Bảo mật',
                          color: neon.amber,
                          children: [
                            AppLockControls(controller: controller),
                            const Gap(6),
                            _Tile(
                              icon: Icons.key_rounded,
                              color: neon.amber,
                              title: controller.hasPassphrase ? 'Đổi hoặc gỡ mật khẩu' : 'Đặt mật khẩu',
                              subtitle: controller.hasPassphrase
                                  ? 'Két được mở bằng mật khẩu của bạn'
                                  : 'Chưa có mật khẩu: khóa két nằm trong ${Platform.isIOS ? 'Keychain' : 'kho khóa'} của máy',
                              onTap: () => actions.openPassphrase(context),
                            ),
                            if (controller.canLockNow)
                              _Tile(
                                icon: Icons.lock_outline_rounded,
                                color: neon.amber,
                                title: controller.hasPassphrase ? 'Khóa két ngay' : 'Khóa ứng dụng ngay',
                                subtitle: controller.hasPassphrase
                                    ? 'Cần mật khẩu để xem lại mã'
                                    : 'Cần ${controller.deviceAuthInfo?.label ?? 'Face ID'} để xem lại mã',
                                onTap: () {
                                  Navigator.of(context).pop();
                                  controller.lockNow();
                                },
                              ),
                          ],
                        ),
                        _Section(
                          title: 'Bản sao',
                          color: neon.lime,
                          children: [
                            _Tile(
                              icon: Icons.ios_share_rounded,
                              color: neon.lime,
                              title: 'Xuất bản sao',
                              subtitle: 'Vài tài khoản: mã QR cho máy khác quét. Toàn bộ: tệp mã hóa bằng mật khẩu',
                              onTap: () => actions.openBackup(context, export: true),
                            ),
                            _Tile(
                              icon: Icons.file_open_outlined,
                              color: neon.lime,
                              title: 'Nhập bản sao',
                              subtitle: 'Bản sao Authenticator hoặc tệp liên kết otpauth',
                              onTap: () => actions.openBackup(context, export: false),
                            ),
                          ],
                        ),
                        _Section(
                          title: 'Đồng bộ',
                          color: neon.magenta,
                          children: [
                            _Tile(
                              icon: Icons.cloud_sync_outlined,
                              color: neon.magenta,
                              title: link != null ? 'Google Drive' : 'Đồng bộ Google Drive',
                              subtitle: link == null
                                  ? 'Mã hóa trước khi tải lên, dùng chung với máy tính'
                                  : [if (link.email.isNotEmpty) link.email, status.text].join(' · '),
                              subtitleColor: link != null && status.state == SyncState.error ? neon.danger : null,
                              onTap: () => actions.openSync(context),
                            ),
                            if (link != null)
                              _Tile(
                                icon: Icons.sync_rounded,
                                color: neon.magenta,
                                title: 'Đồng bộ ngay',
                                subtitle: 'Lấy thay đổi từ các máy khác',
                                onTap: status.state == SyncState.syncing ? null : controller.syncNow,
                              ),
                          ],
                        ),
                        const Gap(18),
                        const Center(child: Brand(size: 18)),
                        const Gap(8),
                        HintText(
                          link != null
                              ? 'Mã một lần, theo nhịp đồng hồ. Mã hóa trước khi lên Google Drive.'
                              : 'Mã một lần, theo nhịp đồng hồ. Chỉ nằm trên máy này.',
                          center: true,
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.color, required this.children});
  final String title;
  final Color color;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: NeonPanel(
        color: color,
        glow: 0.35,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Eyebrow(title, color: color),
            const Gap(8),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.subtitleColor,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final Color? subtitleColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    final enabled = onTap != null;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color.withValues(alpha: 0.08),
                border: Border.all(color: color.withValues(alpha: enabled ? 0.6 : 0.2)),
                boxShadow: enabled ? neon.glow(color, radius: 10, intensity: 0.45) : null,
              ),
              child: Icon(icon, size: 19, color: enabled ? color : neon.inkFaint),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: enabled ? neon.ink : neon.inkFaint,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(subtitle, style: TextStyle(color: subtitleColor ?? neon.inkDim, fontSize: 12.5, height: 1.3)),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: neon.inkFaint),
          ],
        ),
      ),
    );
  }
}
