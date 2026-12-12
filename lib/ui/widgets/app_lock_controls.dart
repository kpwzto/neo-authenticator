import 'package:flutter/material.dart';

import '../../app/controller.dart';
import '../../core/device_auth.dart';
import '../../core/models.dart';
import '../theme.dart';
import 'dialog_shell.dart';
import 'neon.dart';
import '../../l10n/l10n.dart';

/// "Khóa ứng dụng bằng Face ID" switch and the relock delay.
class AppLockControls extends StatefulWidget {
  const AppLockControls({super.key, required this.controller});
  final AppController controller;

  @override
  State<AppLockControls> createState() => _AppLockControlsState();
}

class _AppLockControlsState extends State<AppLockControls> {
  bool _busy = false;
  String? _error;

  AppController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    c.probeDeviceAuth();
  }

  Future<void> _toggle(bool on) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final message = await c.setAppLock(on);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final settings = c.vault?.settings ?? const Settings();
        final info = c.deviceAuthInfo;
        final label = info == null || !info.available ? tr('Face ID / vân tay') : info.label;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            NeonSwitch(value: settings.appLock, onChanged: _toggle, label: tr('Khóa ứng dụng bằng {0}', [label])),
            if (info != null && !info.available && !settings.appLock)
              HintText(tr('Máy chưa đặt mã khóa màn hình nên chưa bật được.'))
            else if (!settings.appLock)
              HintText(
                info?.method == DeviceAuthMethod.passcode
                    ? tr('Mở ứng dụng phải qua mã khóa máy.')
                    : tr('Mở ứng dụng phải qua {0} hoặc mã khóa máy.', [label]),
              ),
            if (_error != null) ...[const Gap(4), HintText(_error!, error: true)],
            if (settings.appLock) ...[
              const Gap(6),
              Text(tr('Khóa lại khi rời ứng dụng'), style: TextStyle(color: neon.inkDim, fontSize: 12)),
              const Gap(6),
              NeonSegmented<int>(
                value: settings.lockAfter,
                dense: true,
                color: neon.amber,
                options: [(0, tr('Ngay')), (60, tr('Sau 1 phút')), (300, tr('Sau 5 phút'))],
                onChanged: c.setLockAfter,
              ),
            ],
          ],
        );
      },
    );
  }
}
