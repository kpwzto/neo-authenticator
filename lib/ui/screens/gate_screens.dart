import 'package:flutter/material.dart';

import '../../app/controller.dart';
import '../../core/device_auth.dart';
import '../../core/format.dart';
import '../theme.dart';
import '../widgets/dialog_shell.dart';
import '../widgets/neon.dart';
import '../../l10n/l10n.dart';

class BootScreen extends StatelessWidget {
  const BootScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Brand(size: 34),
          const Gap(18),
          Text(tr('Đang mở két…'), style: TextStyle(color: neon.inkDim, letterSpacing: 1.2)),
        ],
      ),
    );
  }
}

class BootErrorScreen extends StatelessWidget {
  const BootErrorScreen({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    final error = controller.bootError ?? '';
    final unreadable = error == tr('Không giải mã được két. Khóa hệ thống có thể đã đổi.');
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: NeonPanel(
          color: neon.danger,
          glow: 0.8,
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Align(alignment: Alignment.centerLeft, child: Brand(size: 22)),
              const Gap(20),
              Text(
                unreadable ? tr('Không mở được két') : tr('Không khởi động được'),
                style: TextStyle(
                  fontFamily: displayFont,
                  fontSize: 28,
                  fontWeight: FontWeight.w700,
                  color: neon.ink,
                  shadows: neon.textGlow(neon.danger, radius: 16, intensity: 0.6),
                ),
              ),
              const Gap(10),
              HintText(error, error: true),
              if (unreadable) ...[
                const Gap(10),
                HintText(
                  tr(
                    'Khóa trên máy không khớp với két này. Bấm tạo két mới để dùng tiếp. Két cũ được đổi tên và giữ trong thư mục dữ liệu của ứng dụng.',
                  ),
                ),
              ],
              const Gap(20),
              RowActions(
                children: [
                  NeonButton(label: tr('Thử lại'), onPressed: controller.boot),
                  if (unreadable)
                    NeonButton(label: tr('Tạo két mới'), kind: NeonButtonKind.danger, onPressed: controller.resetVault),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class LockScreen extends StatefulWidget {
  const LockScreen({super.key, required this.controller});
  final AppController controller;

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  final _passphrase = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _passphrase.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || _passphrase.text.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.controller.unlock(_passphrase.text);
    } catch (error) {
      if (mounted) setState(() => _error = errorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: NeonPanel(
            color: neon.magenta,
            glow: 0.9,
            padding: const EdgeInsets.fromLTRB(30, 30, 30, 26),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: TimerRing(
                    progress: 0.28,
                    size: 120,
                    low: true,
                    child: Icon(
                      Icons.lock_rounded,
                      size: 34,
                      color: neon.magenta,
                      shadows: neon.textGlow(neon.magenta),
                    ),
                  ),
                ),
                const Gap(16),
                const Center(child: Brand(size: 22)),
                const Gap(18),
                Text(
                  tr('Két đang khóa'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: displayFont,
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1,
                    color: neon.ink,
                    shadows: neon.textGlow(neon.magenta, radius: 18, intensity: 0.6),
                  ),
                ),
                const Gap(6),
                HintText(tr('Nhập mật khẩu để xem mã xác thực.'), center: true),
                const Gap(20),
                NeonField(
                  label: tr('Mật khẩu'),
                  controller: _passphrase,
                  obscure: true,
                  autofocus: true,
                  autofillHints: const [AutofillHints.password],
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _submit(),
                ),
                if (_error != null) ...[const Gap(10), HintText(_error!, error: true)],
                const Gap(18),
                NeonButton(
                  label: _busy ? tr('Đang mở…') : tr('Mở két'),
                  kind: NeonButtonKind.primary,
                  color: neon.magenta,
                  expand: true,
                  onPressed: _busy || _passphrase.text.isEmpty ? null : _submit,
                ),
                const Gap(18),
                ListenableBuilder(
                  listenable: widget.controller,
                  builder: (context, _) => widget.controller.skin == Skin.glass
                      ? const SizedBox.shrink()
                      : ThemeSwitch(value: widget.controller.theme, onChanged: widget.controller.setTheme),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Face ID / fingerprint / device passcode gate. Sits above every route (see
/// `main.dart`), so it brings its own Material and Overlay.
class AppLockScreen extends StatefulWidget {
  const AppLockScreen({super.key, required this.controller});
  final AppController controller;

  @override
  State<AppLockScreen> createState() => _AppLockScreenState();
}

class _AppLockScreenState extends State<AppLockScreen> {
  late final _entry = OverlayEntry(builder: (context) => _AppLockBody(controller: widget.controller));

  @override
  void dispose() {
    _entry.remove();
    _entry.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.neon.bg,
      child: NeonBackdrop(child: Overlay(initialEntries: [_entry])),
    );
  }
}

class _AppLockBody extends StatefulWidget {
  const _AppLockBody({required this.controller});
  final AppController controller;

  @override
  State<_AppLockBody> createState() => _AppLockBodyState();
}

class _AppLockBodyState extends State<_AppLockBody> with WidgetsBindingObserver {
  final _passphrase = TextEditingController();
  String? _error;
  bool _busy = false;
  bool _usePassphrase = false;

  /// Prompt again only after a real trip away, not after the system prompt itself.
  bool _wasAway = false;

  AppController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    c.probeDeviceAuth(); // Face ID may have been set up or removed since last time.
    // Locked while leaving (Android keeps building frames in the background):
    // ask when the app comes back, not now.
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) _wasAway = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_wasAway && WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) _unlock();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _passphrase.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden || state == AppLifecycleState.paused) {
      if (!_busy) _wasAway = true;
    } else if (state == AppLifecycleState.resumed && _wasAway) {
      _wasAway = false;
      if (!_usePassphrase) _unlock();
    }
  }

  Future<void> _unlock() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final message = await c.unlockApp();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = message;
    });
  }

  Future<void> _submitPassphrase() async {
    if (_busy || _passphrase.text.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await c.unlockAppWithPassphrase(_passphrase.text);
    } catch (error) {
      if (mounted) setState(() => _error = errorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final info = c.deviceAuthInfo;
        final label = info?.label ?? 'Face ID';
        final icon = switch (info?.method) {
          DeviceAuthMethod.faceId || DeviceAuthMethod.face => Icons.face_retouching_natural_rounded,
          DeviceAuthMethod.touchId || DeviceAuthMethod.fingerprint => Icons.fingerprint_rounded,
          DeviceAuthMethod.windowsHello => Icons.verified_user_outlined,
          _ => Icons.lock_rounded,
        };
        return SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: NeonPanel(
                  color: neon.cyan,
                  glow: 0.9,
                  padding: const EdgeInsets.fromLTRB(30, 30, 30, 26),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: GestureDetector(
                          onTap: _usePassphrase ? null : _unlock,
                          child: TimerRing(
                            progress: 0.72,
                            size: 120,
                            child: Icon(icon, size: 40, color: neon.cyan, shadows: neon.textGlow(neon.cyan)),
                          ),
                        ),
                      ),
                      const Gap(16),
                      const Center(child: Brand(size: 22)),
                      const Gap(18),
                      Text(
                        tr('Ứng dụng đang khóa'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: displayFont,
                          fontSize: 26,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1,
                          color: neon.ink,
                          shadows: neon.textGlow(neon.cyan, radius: 18, intensity: 0.6),
                        ),
                      ),
                      const Gap(6),
                      HintText(
                        _usePassphrase
                            ? tr('Nhập mật khẩu két để mở.')
                            : info?.method == DeviceAuthMethod.passcode
                            ? tr('Dùng mã khóa của máy để xem mã xác thực.')
                            : tr('Dùng {0} hoặc mã khóa của máy để xem mã xác thực.', [label]),
                        center: true,
                      ),
                      const Gap(20),
                      if (_usePassphrase) ...[
                        NeonField(
                          label: tr('Mật khẩu két'),
                          controller: _passphrase,
                          obscure: true,
                          autofocus: true,
                          autofillHints: const [AutofillHints.password],
                          onChanged: (_) => setState(() {}),
                          onSubmitted: (_) => _submitPassphrase(),
                        ),
                        const Gap(14),
                      ],
                      if (_error != null) ...[HintText(_error!, error: true, center: true), const Gap(14)],
                      if (_usePassphrase)
                        NeonButton(
                          label: _busy ? tr('Đang mở…') : tr('Mở khóa'),
                          kind: NeonButtonKind.primary,
                          expand: true,
                          onPressed: _busy || _passphrase.text.isEmpty ? null : _submitPassphrase,
                        )
                      else
                        NeonButton(
                          label: _busy ? tr('Đang chờ xác thực…') : tr('Mở khóa bằng {0}', [label]),
                          kind: NeonButtonKind.primary,
                          icon: icon,
                          expand: true,
                          onPressed: _busy ? null : _unlock,
                        ),
                      if (c.hasPassphrase) ...[
                        const Gap(10),
                        NeonButton(
                          label: _usePassphrase ? tr('Dùng {0}', [label]) : tr('Dùng mật khẩu két'),
                          expand: true,
                          onPressed: _busy
                              ? null
                              : () => setState(() {
                                  _usePassphrase = !_usePassphrase;
                                  _error = null;
                                  _passphrase.clear();
                                }),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
