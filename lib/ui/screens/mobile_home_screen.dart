import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/controller.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../actions.dart';
import '../theme.dart';
import '../widgets/account_card.dart';
import '../widgets/dialog_shell.dart';
import '../widgets/neon.dart';
import 'home_screen.dart' show NeonToast, SearchBox, sortAccounts;
import 'settings_screen.dart';
import '../../l10n/l10n.dart';

/// Phone layout: the codes take the whole screen, settings live behind the
/// gear, and the floating button opens the camera for a quick add.
class MobileHomeScreen extends StatefulWidget {
  const MobileHomeScreen({super.key, required this.controller});
  final AppController controller;

  @override
  State<MobileHomeScreen> createState() => _MobileHomeScreenState();
}

class _MobileHomeScreenState extends State<MobileHomeScreen> {
  final _query = TextEditingController();
  final _searchFocus = FocusNode();

  AppController get c => widget.controller;
  AppActions get _actions => AppActions(c);

  @override
  void dispose() {
    _query.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _openSettings() {
    _searchFocus.unfocus();
    Navigator.of(context).push(SettingsScreen.route(c));
  }

  void _scan() {
    _searchFocus.unfocus();
    HapticFeedback.selectionClick();
    _actions.openScanner(context);
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final vault = c.vault!;
        return Stack(
          children: [
            SafeArea(
              bottom: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _header(vault),
                  if (vault.accounts.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                      child: SearchBox(controller: _query, focusNode: _searchFocus, onChanged: () => setState(() {})),
                    ),
                  Expanded(child: _list(vault)),
                ],
              ),
            ),
            Positioned(
              right: 20,
              bottom: 20 + bottom,
              child: _ScanFab(onPressed: _scan),
            ),
            if (c.toast != null)
              Positioned(
                left: 16,
                right: 16,
                bottom: 100 + bottom,
                child: Center(child: NeonToast(c.toast!)),
              ),
          ],
        );
      },
    );
  }

  Widget _header(VaultData vault) {
    final neon = context.neon;
    final link = vault.settings.sync;
    final count = vault.accounts.length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 8, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Eyebrow(tr('Trong két'), color: neon.cyan),
                const Gap(6),
                Text(
                  count == 0 ? tr('Chưa có mã') : tr('{0} tài khoản', [count]),
                  style: TextStyle(
                    fontFamily: displayFont,
                    fontSize: 30,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                    color: neon.ink,
                    shadows: neon.textGlow(neon.cyan, radius: 18, intensity: 0.55),
                  ),
                ),
                if (link != null) ...[
                  const Gap(2),
                  Text(
                    c.syncStatus.text,
                    style: TextStyle(
                      fontSize: 12,
                      color: c.syncStatus.state == SyncState.error ? neon.danger : neon.lime,
                      shadows: neon.textGlow(
                        c.syncStatus.state == SyncState.error ? neon.danger : neon.lime,
                        radius: 8,
                        intensity: 0.5,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (c.canLockNow)
            _HeaderButton(
              icon: Icons.lock_outline_rounded,
              tooltip: c.hasPassphrase ? tr('Khóa két') : tr('Khóa ứng dụng'),
              color: neon.amber,
              onPressed: c.lockNow,
            ),
          _HeaderButton(
            icon: Icons.settings_rounded,
            tooltip: tr('Cài đặt'),
            color: neon.cyan,
            onPressed: _openSettings,
          ),
        ],
      ),
    );
  }

  Widget _list(VaultData vault) {
    final neon = context.neon;
    final accounts = vault.accounts;
    final bottom = MediaQuery.paddingOf(context).bottom;
    if (accounts.isEmpty) {
      return ListView(
        padding: EdgeInsets.fromLTRB(16, 20, 16, 120 + bottom),
        children: [
          NeonPanel(
            color: neon.magenta,
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Eyebrow(tr('Két trống'), color: neon.magenta),
                const Gap(10),
                Text(
                  tr('Thêm mã đầu tiên.'),
                  style: TextStyle(
                    fontFamily: displayFont,
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                    color: neon.ink,
                    shadows: neon.textGlow(neon.magenta, radius: 16, intensity: 0.6),
                  ),
                ),
                const Gap(8),
                HintText(
                  tr('Quét mã QR trên trang bật xác thực hai lớp, chọn ảnh chụp mã, hoặc nhập khóa bí mật. {0}', [
                    vault.settings.sync != null
                        ? tr('Dữ liệu được mã hóa trước khi đồng bộ lên Google Drive.')
                        : tr('Dữ liệu được mã hóa và không rời khỏi máy.'),
                  ]),
                ),
                const Gap(20),
                NeonButton(
                  label: tr('Quét mã QR'),
                  icon: Icons.qr_code_scanner_rounded,
                  kind: NeonButtonKind.primary,
                  expand: true,
                  onPressed: _scan,
                ),
                const Gap(10),
                NeonButton(
                  label: tr('Nhập tay hoặc dán liên kết'),
                  expand: true,
                  onPressed: () => _actions.openAccount(context),
                ),
              ],
            ),
          ),
        ],
      );
    }

    final needle = fold(_query.text.trim());
    final visible = sortAccounts(
      needle.isEmpty ? accounts : accounts.where((a) => fold('${a.issuer} ${a.label}').contains(needle)),
    );
    final synced = vault.settings.sync != null;

    Widget list = ValueListenableBuilder<int>(
      valueListenable: c.clock,
      builder: (context, now, _) => ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.fromLTRB(16, 4, 16, 110 + bottom),
        itemCount: visible.isEmpty ? 1 : visible.length,
        separatorBuilder: (_, _) => const Gap(12),
        itemBuilder: (context, index) {
          if (visible.isEmpty) {
            return Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('Không có tài khoản khớp.'),
                    style: TextStyle(
                      fontFamily: displayFont,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: neon.ink,
                    ),
                  ),
                  const Gap(6),
                  HintText(tr('Thử tên nhà phát hành hoặc địa chỉ tài khoản.')),
                ],
              ),
            );
          }
          final account = visible[index];
          return AccountCard(
            key: ValueKey(account.id),
            compact: true,
            account: account,
            index: index + 1,
            now: now,
            hideCodes: vault.settings.hideCodes,
            onCopy: c.copyCode,
            onTogglePin: () => c.togglePin(account.id),
            onEdit: () => _actions.openAccount(context, editing: account),
            onDelete: () => c.deleteAccount(account.id),
            onIncrement: () => c.incrementCounter(account.id),
          );
        },
      ),
    );

    // Pull down to fetch changes from the other machines.
    if (synced) {
      list = RefreshIndicator(color: neon.magenta, backgroundColor: neon.panel, onRefresh: c.syncNow, child: list);
    }
    return list;
  }
}

class _HeaderButton extends StatelessWidget {
  const _HeaderButton({required this.icon, required this.tooltip, required this.color, required this.onPressed});
  final IconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    if (neon.glass) {
      return Padding(
        padding: const EdgeInsets.only(left: 8),
        child: Tooltip(
          message: tooltip,
          child: Semantics(
            button: true,
            label: tooltip,
            child: GestureDetector(
              onTap: onPressed,
              child: GlassBox(
                radius: 22,
                blur: 12,
                child: SizedBox(width: 44, height: 44, child: Icon(icon, size: 22, color: Colors.white)),
              ),
            ),
          ),
        ),
      );
    }
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      iconSize: 26,
      icon: Icon(icon, color: color, shadows: neon.textGlow(color, radius: 12)),
    );
  }
}

/// The quick-add button: straight into the camera.
class _ScanFab extends StatefulWidget {
  const _ScanFab({required this.onPressed});
  final VoidCallback onPressed;

  @override
  State<_ScanFab> createState() => _ScanFabState();
}

class _ScanFabState extends State<_ScanFab> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    return Semantics(
      button: true,
      label: tr('Quét mã QR để thêm tài khoản'),
      child: Tooltip(
        message: tr('Quét mã QR'),
        child: GestureDetector(
          onTapDown: (_) => setState(() => _down = true),
          onTapCancel: () => setState(() => _down = false),
          onTapUp: (_) => setState(() => _down = false),
          onTap: widget.onPressed,
          child: AnimatedScale(
            duration: const Duration(milliseconds: 120),
            scale: _down ? 0.92 : 1,
            child: neon.glass
                ? GlassBox(
                    radius: 33,
                    blur: 14,
                    fill: Color.fromRGBO(255, 255, 255, _down ? 0.22 : 0.14),
                    edge: const Color(0x52FFFFFF),
                    child: const SizedBox(
                      width: 66,
                      height: 66,
                      child: Icon(Icons.qr_code_scanner_rounded, size: 30, color: Colors.white),
                    ),
                  )
                : Container(
                    width: 66,
                    height: 66,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [neon.cyan, Color.lerp(neon.cyan, neon.violet, 0.65)!],
                      ),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.65), width: 1.4),
                      boxShadow: [
                        ...neon.glow(neon.cyan, radius: _down ? 30 : 22, intensity: 1),
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.45),
                          blurRadius: 14,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Icon(Icons.qr_code_scanner_rounded, size: 30, color: neon.dark ? neon.bgDeep : Colors.white),
                  ),
          ),
        ),
      ),
    );
  }
}
