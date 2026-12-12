import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/controller.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/qr.dart';
import '../actions.dart';
import '../theme.dart';
import '../widgets/account_card.dart';
import '../widgets/app_lock_controls.dart';
import '../widgets/dialog_shell.dart';
import '../widgets/language_picker.dart';
import '../widgets/neon.dart';
import '../../l10n/l10n.dart';

List<Account> sortAccounts(Iterable<Account> accounts) {
  final list = [...accounts];
  list.sort((a, b) {
    if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
    final issuer = fold(a.issuer).compareTo(fold(b.issuer));
    if (issuer != 0) return issuer;
    return fold(a.label).compareTo(fold(b.label));
  });
  return list;
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.controller});
  final AppController controller;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _query = TextEditingController();
  final _searchFocus = FocusNode();
  bool _dragging = false;

  AppController get c => widget.controller;

  @override
  void dispose() {
    _query.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  AppActions get _actions => AppActions(c);

  Future<void> openAccount({Account? editing, List<String>? incoming}) =>
      _actions.openAccount(context, editing: editing, incoming: incoming);

  void focusSearch() {
    _searchFocus.requestFocus();
    _query.selection = TextSelection(baseOffset: 0, extentOffset: _query.text.length);
  }

  Future<void> _openBackup(bool export) => _actions.openBackup(context, export: export);

  Future<void> _openPassphrase() => _actions.openPassphrase(context);

  Future<void> _openSync() => _actions.openSync(context);

  Future<void> _onDrop(DropDoneDetails details) async {
    setState(() => _dragging = false);
    final files = details.files;
    if (files.isEmpty || c.vault == null || c.locked) return;
    final payloads = <String>[];
    var failed = 0;
    for (final file in files) {
      try {
        payloads.add(await decodeQrFile(await file.readAsBytes()));
      } catch (_) {
        failed += 1;
      }
    }
    if (payloads.isEmpty) {
      c.notify(
        files.length == 1
            ? tr('Không tìm thấy mã QR trong ảnh.')
            : tr('Không tìm thấy mã QR trong {0} ảnh.', [files.length]),
      );
      return;
    }
    if (failed > 0) c.notify(tr('Bỏ qua {0} ảnh không có mã QR.', [failed]));
    if (mounted) await openAccount(incoming: payloads);
  }

  @override
  Widget build(BuildContext context) {
    return DropTarget(
      onDragEntered: (_) => setState(() => _dragging = true),
      onDragExited: (_) => setState(() => _dragging = false),
      onDragDone: _onDrop,
      child: Stack(
        children: [
          ListenableBuilder(
            listenable: c,
            builder: (context, _) => Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(width: 300, child: _rail()),
                Expanded(child: _stage()),
              ],
            ),
          ),
          if (_dragging) const _DropVeil(),
        ],
      ),
    );
  }

  Widget _rail() {
    final neon = context.neon;
    final vault = c.vault!;
    final syncLink = vault.settings.sync;
    final mod = Platform.isMacOS ? '⌘' : 'Ctrl+';
    final periods = [
      for (final a in vault.accounts)
        if (a.type == OtpType.totp) a.period,
    ];
    final period = periods.isNotEmpty && periods.every((p) => p == periods.first) ? periods.first : 30;
    final mixed = periods.toSet().length > 1;

    return Container(
      decoration: BoxDecoration(
        color: neon.bgDeep.withValues(alpha: neon.dark ? 0.55 : 0.5),
        border: Border(right: BorderSide(color: neon.cyan.withValues(alpha: 0.18))),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 26, 24, 22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Eyebrow(tr('Tương thích Google Authenticator')),
            const Gap(12),
            const FittedBox(alignment: Alignment.centerLeft, fit: BoxFit.scaleDown, child: Brand(size: 24)),
            const Gap(10),
            HintText(
              syncLink != null
                  ? tr('Mã một lần, theo nhịp đồng hồ. Mã hóa trước khi lên Google Drive.')
                  : tr('Mã một lần, theo nhịp đồng hồ. Chỉ nằm trên máy này.'),
            ),
            const Gap(22),
            Center(
              child: ValueListenableBuilder<int>(
                valueListenable: c.clock,
                builder: (context, now, _) {
                  final left = secondsLeft(period, now);
                  final low = left <= 5;
                  final tone = low ? neon.magenta : neon.cyan;
                  return TimerRing(
                    progress: elapsedFraction(period, now),
                    low: low,
                    size: 172,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '$left',
                          style: TextStyle(
                            fontFamily: displayFont,
                            fontSize: 52,
                            fontWeight: FontWeight.w700,
                            height: 1,
                            color: Color.lerp(tone, Colors.white, neon.dark ? 0.35 : 0),
                            shadows: neon.textGlow(tone, radius: 22),
                          ),
                        ),
                        Text(tr('giây'), style: TextStyle(color: neon.inkDim, letterSpacing: 2, fontSize: 12)),
                      ],
                    ),
                  );
                },
              ),
            ),
            const Gap(8),
            Center(
              child: Text(
                mixed ? tr('Nhiều chu kỳ trong két') : tr('Chu kỳ {0} giây', [period]),
                style: TextStyle(color: neon.inkDim, fontSize: 12, letterSpacing: 1),
              ),
            ),
            const Gap(22),
            SkinPicker(value: c.skin, onChanged: c.setSkin),
            if (c.skin == Skin.neon) ...[const Gap(8), ThemeSwitch(value: c.theme, onChanged: c.setTheme)],
            const Gap(8),
            LanguagePicker(value: c.language, onChanged: c.setLanguage),
            const Gap(12),
            NeonButton(
              label: tr('Thêm tài khoản'),
              kind: NeonButtonKind.primary,
              icon: Icons.add_rounded,
              expand: true,
              onPressed: () => openAccount(),
            ),
            const Gap(10),
            NeonButton(label: tr('Nhập bản sao'), expand: true, onPressed: () => _openBackup(false)),
            const Gap(10),
            NeonButton(label: tr('Xuất bản sao'), expand: true, onPressed: () => _openBackup(true)),
            const Gap(10),
            NeonButton(
              label: syncLink != null ? 'Google Drive' : tr('Đồng bộ Google Drive'),
              expand: true,
              color: neon.violet,
              icon: Icons.cloud_sync_outlined,
              onPressed: _openSync,
            ),
            if (syncLink != null) ...[
              const Gap(8),
              Text(
                c.syncStatus.text,
                textAlign: TextAlign.center,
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
            const Gap(10),
            NeonSwitch(
              value: vault.settings.hideCodes,
              onChanged: (_) => c.toggleHideCodes(),
              label: tr('Ẩn mã cho đến khi bấm'),
            ),
            const Gap(4),
            AppLockControls(controller: c),
            const Gap(8),
            NeonButton(
              label: c.hasPassphrase ? tr('Đổi mật khẩu') : tr('Đặt mật khẩu'),
              expand: true,
              icon: Icons.key_rounded,
              onPressed: _openPassphrase,
            ),
            if (c.canLockNow) ...[
              const Gap(10),
              NeonButton(
                label: c.hasPassphrase ? tr('Khóa két') : tr('Khóa ứng dụng'),
                expand: true,
                color: neon.amber,
                icon: Icons.lock_outline_rounded,
                onPressed: c.lockNow,
              ),
            ],
            const Gap(16),
            Text(
              tr('{0}N thêm · {1}F tìm{2}', [
                mod,
                mod,
                c.canLockNow ? tr(' · {0}L khóa', [mod]) : '',
              ]),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: neon.inkFaint,
                fontSize: 11.5,
                fontFamily: monoFont,
                fontFamilyFallback: monoFallback,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _stage() {
    final neon = context.neon;
    final vault = c.vault!;
    final accounts = vault.accounts;
    final syncLink = vault.settings.sync;

    return Stack(
      children: [
        Positioned(
          right: -10,
          bottom: -40,
          child: IgnorePointer(
            child: ValueListenableBuilder<int>(
              valueListenable: c.clock,
              builder: (context, now, _) {
                final left = secondsLeft(30, now);
                return Text(
                  twoDigits(left),
                  style: TextStyle(
                    fontFamily: displayFont,
                    fontSize: 300,
                    fontWeight: FontWeight.w800,
                    height: 1,
                    color: neon.cyan.withValues(alpha: neon.dark ? 0.05 : 0.06),
                    shadows: [Shadow(color: neon.cyan.withValues(alpha: 0.08), blurRadius: 40)],
                  ),
                );
              },
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(32, 28, 32, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Eyebrow(tr('Trong két'), color: neon.cyan),
                        const Gap(6),
                        Text(
                          accounts.isEmpty ? tr('Chưa có mã') : tr('{0} tài khoản', [accounts.length]),
                          style: TextStyle(
                            fontFamily: displayFont,
                            fontSize: 34,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.8,
                            color: neon.ink,
                            shadows: neon.textGlow(neon.cyan, radius: 18, intensity: 0.55),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  SizedBox(
                    width: 300,
                    child: SearchBox(controller: _query, focusNode: _searchFocus, onChanged: () => setState(() {})),
                  ),
                ],
              ),
              const Gap(22),
              Expanded(child: _list(accounts, vault.settings.hideCodes, syncLink != null)),
            ],
          ),
        ),
        if (c.toast != null) Positioned(left: 0, right: 0, bottom: 26, child: Center(child: NeonToast(c.toast!))),
      ],
    );
  }

  Widget _list(List<Account> accounts, bool hideCodes, bool synced) {
    final neon = context.neon;
    if (accounts.isEmpty) {
      return Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: NeonPanel(
            color: neon.magenta,
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Eyebrow(tr('Két trống'), color: neon.magenta),
                const Gap(10),
                Text(
                  tr('Thêm mã đầu tiên.'),
                  style: TextStyle(
                    fontFamily: displayFont,
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                    color: neon.ink,
                    shadows: neon.textGlow(neon.magenta, radius: 16, intensity: 0.6),
                  ),
                ),
                const Gap(8),
                HintText(
                  tr('Quét mã QR, dán liên kết otpauth, hoặc nhập khóa bí mật từ trang bật xác thực hai lớp. {0}', [
                    synced
                        ? tr('Dữ liệu được mã hóa trước khi đồng bộ lên Google Drive.')
                        : tr('Dữ liệu được mã hóa và không rời khỏi máy.'),
                  ]),
                ),
                const Gap(20),
                RowActions(
                  end: false,
                  children: [
                    NeonButton(
                      label: tr('Thêm tài khoản'),
                      kind: NeonButtonKind.primary,
                      onPressed: () => openAccount(),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }

    final needle = fold(_query.text.trim());
    final visible = sortAccounts(
      needle.isEmpty ? accounts : accounts.where((a) => fold('${a.issuer} ${a.label}').contains(needle)),
    );
    if (visible.isEmpty) {
      return Align(
        alignment: Alignment.topLeft,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr('Không có tài khoản khớp.'),
              style: TextStyle(fontFamily: displayFont, fontSize: 22, fontWeight: FontWeight.w700, color: neon.ink),
            ),
            const Gap(6),
            HintText(tr('Thử tên nhà phát hành hoặc địa chỉ tài khoản.')),
          ],
        ),
      );
    }

    return ValueListenableBuilder<int>(
      valueListenable: c.clock,
      builder: (context, now, _) => ListView.separated(
        padding: const EdgeInsets.only(bottom: 90, top: 4, right: 4),
        itemCount: visible.length,
        separatorBuilder: (_, _) => const Gap(12),
        itemBuilder: (context, index) {
          final account = visible[index];
          return AccountCard(
            key: ValueKey(account.id),
            account: account,
            index: index + 1,
            now: now,
            hideCodes: hideCodes,
            onCopy: c.copyCode,
            onTogglePin: () => c.togglePin(account.id),
            onEdit: () => openAccount(editing: account),
            onDelete: () => c.deleteAccount(account.id),
            onIncrement: () => c.incrementCounter(account.id),
          );
        },
      ),
    );
  }
}

class SearchBox extends StatelessWidget {
  const SearchBox({super.key, required this.controller, required this.focusNode, required this.onChanged});
  final TextEditingController controller;
  final FocusNode focusNode;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    return ListenableBuilder(
      listenable: Listenable.merge([focusNode, controller]),
      builder: (context, _) => AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        decoration: BoxDecoration(
          color: neon.field,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: focusNode.hasFocus ? neon.cyan : neon.cyan.withValues(alpha: 0.3), width: 1.2),
          boxShadow: focusNode.hasFocus ? neon.glow(neon.cyan, radius: 16, intensity: 0.7) : null,
        ),
        child: TextField(
          controller: controller,
          focusNode: focusNode,
          onChanged: (_) => onChanged(),
          style: TextStyle(color: neon.ink, fontSize: 13.5),
          cursorColor: neon.cyan,
          decoration: InputDecoration(
            isDense: true,
            border: InputBorder.none,
            prefixIcon: Icon(Icons.search_rounded, size: 18, color: neon.cyan),
            suffixIcon: controller.text.isEmpty
                ? null
                : IconButton(
                    tooltip: tr('Xóa tìm kiếm'),
                    iconSize: 18,
                    visualDensity: VisualDensity.compact,
                    icon: Icon(Icons.cancel_rounded, color: neon.inkFaint),
                    onPressed: () {
                      controller.clear();
                      onChanged();
                    },
                  ),
            hintText: tr('Tìm nhà phát hành hoặc tài khoản'),
            hintStyle: TextStyle(color: neon.inkFaint, fontSize: 13),
            contentPadding: const EdgeInsets.symmetric(vertical: 12),
          ),
        ),
      ),
    );
  }
}

class NeonToast extends StatelessWidget {
  const NeonToast(this.message, {super.key});
  final String message;

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    return TweenAnimationBuilder<double>(
      key: ValueKey(message),
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 220),
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, (1 - t) * 10), child: child),
      ),
      child: Semantics(
        liveRegion: true,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
          decoration: BoxDecoration(
            color: neon.panel,
            borderRadius: BorderRadius.circular(30),
            border: Border.all(color: neon.lime, width: 1.2),
            boxShadow: neon.glow(neon.lime, radius: 20),
          ),
          child: Text(
            message,
            style: TextStyle(color: neon.ink, fontWeight: FontWeight.w600, fontSize: 13),
          ),
        ),
      ),
    );
  }
}

class _DropVeil extends StatelessWidget {
  const _DropVeil();

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    return Positioned.fill(
      child: IgnorePointer(
        child: Container(
          color: neon.veil,
          alignment: Alignment.center,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 30),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: neon.magenta, width: 2),
              boxShadow: neon.glow(neon.magenta, radius: 30),
            ),
            child: Text(
              tr('Thả một hoặc nhiều ảnh mã QR'),
              style: TextStyle(
                fontFamily: displayFont,
                fontSize: 26,
                fontWeight: FontWeight.w700,
                color: neon.ink,
                shadows: neon.textGlow(neon.magenta, radius: 18),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Keyboard shortcuts: ⌘/Ctrl+N add, +F search, +L lock; Esc closes dialogs (handled by routes).
class HomeShortcuts extends StatelessWidget {
  const HomeShortcuts({super.key, required this.child, required this.homeKey, required this.controller});
  final Widget child;
  final GlobalKey<State<HomeScreen>> homeKey;
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final meta = Platform.isMacOS;
    SingleActivator key(LogicalKeyboardKey k) => SingleActivator(k, meta: meta, control: !meta);
    _HomeScreenState? home() => homeKey.currentState as _HomeScreenState?;
    return CallbackShortcuts(
      bindings: {
        key(LogicalKeyboardKey.keyN): () {
          if (controller.locked || controller.vault == null) return;
          home()?.openAccount();
        },
        key(LogicalKeyboardKey.keyF): () {
          if (controller.locked || controller.vault == null) return;
          home()?.focusSearch();
        },
        key(LogicalKeyboardKey.keyL): () {
          if (controller.locked || controller.vault == null || !controller.canLockNow) return;
          controller.lockNow();
        },
      },
      child: Focus(autofocus: true, child: child),
    );
  }
}
