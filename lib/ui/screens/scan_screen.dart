import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../app/controller.dart';
import '../../core/files.dart';
import '../../core/format.dart';
import '../../core/import_payload.dart';
import '../../core/migration.dart';
import '../../core/models.dart';
import '../../core/qr.dart';
import '../theme.dart';
import '../widgets/dialog_shell.dart';
import '../widgets/neon.dart';
import '../../l10n/l10n.dart';

/// What the scanner hands back when it cannot finish on its own.
sealed class ScanOutcome {
  const ScanOutcome();
}

/// Several accounts (a Google Authenticator export) or images: review before adding.
class ScanReview extends ScanOutcome {
  const ScanReview(this.payloads);
  final List<String> payloads;
}

/// The user would rather type the secret or paste a link.
class ScanManual extends ScanOutcome {
  const ScanManual();
}

/// Full-screen camera for the quick-add button.
///
/// One otpauth code is added to the vault right away (through the same
/// [AppController.addDrafts] as every other path, so duplicates and invalid
/// secrets are handled identically) and the screen closes.
class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key, required this.controller});
  final AppController controller;

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  final _camera = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    facing: CameraFacing.back,
    detectionSpeed: DetectionSpeed.noDuplicates,
    autoStart: false,
  );
  late final _sweep = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200))..repeat();
  StreamSubscription<BarcodeCapture>? _codes;
  bool _busy = false;
  bool _torch = false;
  String? _error;
  String? _cameraError;
  Timer? _errorTimer;

  // A multi-part export: the parts read so far, by index, and their batch.
  final Map<int, String> _parts = {};
  MigrationBatch? _batch;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _codes = _camera.barcodes.listen(_onCapture);
    unawaited(_start());
  }

  Future<void> _start() async {
    try {
      await _camera.start();
    } catch (_) {
      // Reported through errorBuilder.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_camera.value.hasCameraPermission) return;
    switch (state) {
      case AppLifecycleState.resumed:
        unawaited(_start());
      case AppLifecycleState.inactive:
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        unawaited(_camera.stop());
      case AppLifecycleState.detached:
        break;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _errorTimer?.cancel();
    _codes?.cancel();
    _sweep.dispose();
    unawaited(_camera.dispose());
    super.dispose();
  }

  void _showError(String message) {
    HapticFeedback.heavyImpact();
    setState(() => _error = message);
    _errorTimer?.cancel();
    // Let the user point at another code after reading the message.
    _errorTimer = Timer(const Duration(milliseconds: 2600), () {
      if (!mounted) return;
      setState(() {
        _error = null;
        _busy = false;
      });
    });
  }

  void _onCapture(BarcodeCapture capture) {
    if (_busy) return;
    for (final code in capture.barcodes) {
      final value = code.rawValue;
      if (value == null || value.isEmpty) continue;
      _busy = true;
      _accept([value]);
      return;
    }
  }

  /// One part of a multi-part export: keep it and wait for the rest.
  /// Returns false when [payload] is not such a part.
  bool _collectPart(String payload) {
    final batch = migrationBatch(payload);
    if (batch == null) return false;
    final current = _batch;
    if (current != null && (current.id != batch.id || current.size != batch.size)) {
      _showError(tr('Mã này thuộc một lần xuất khác. Quét tiếp phần còn thiếu, hoặc bấm "Thêm phần đã quét".'));
      return true;
    }
    try {
      parsePayload(payload);
    } catch (error) {
      _showError(errorMessage(error));
      return true;
    }
    final isNew = !_parts.containsKey(batch.index);
    setState(() {
      _batch = batch;
      _parts[batch.index] = payload;
    });
    if (_parts.length == batch.size) {
      HapticFeedback.mediumImpact();
      _finishParts();
      return true;
    }
    if (isNew) HapticFeedback.mediumImpact();
    // Same code still in view is filtered by the scanner; move on to the next.
    Timer(const Duration(milliseconds: 700), () {
      if (mounted) setState(() => _busy = false);
    });
    return true;
  }

  void _finishParts() {
    if (_parts.isEmpty) return;
    final ordered = [for (final key in _parts.keys.toList()..sort()) _parts[key]!];
    Navigator.of(context).pop(ScanReview(ordered));
  }

  String _partsCaption() {
    final batch = _batch!;
    final missing = [
      for (var i = 0; i < batch.size; i++)
        if (!_parts.containsKey(i)) '${i + 1}',
    ];
    return tr('Đã quét {0} / {1} phần. Đưa mã phần {2} vào khung.', [_parts.length, batch.size, missing.first]);
  }

  /// One account: add and close. More (or a batch of images): hand over to the review dialog.
  void _accept(List<String> payloads) {
    if (payloads.length == 1 && _collectPart(payloads.single)) return;
    if (payloads.length > 1) {
      Navigator.of(context).pop(ScanReview(payloads));
      return;
    }
    List<AccountDraft> drafts;
    try {
      drafts = parsePayload(payloads.single);
    } catch (error) {
      _showError(errorMessage(error));
      return;
    }
    if (drafts.length != 1) {
      Navigator.of(context).pop(ScanReview(payloads));
      return;
    }
    final c = widget.controller;
    if (c.addDrafts(drafts)) {
      HapticFeedback.mediumImpact();
      Navigator.of(context).pop();
    } else {
      _showError(c.toast ?? tr('Không thêm được tài khoản này.'));
    }
  }

  Future<void> _fromImages() async {
    if (_busy) return;
    _busy = true;
    try {
      final files = await pickQrImages();
      if (!mounted) return;
      if (files.isEmpty) {
        _busy = false;
        return;
      }
      final payloads = <String>[];
      for (final file in files) {
        try {
          payloads.add(await decodeQrFile(await file.bytes()));
        } catch (_) {}
      }
      if (!mounted) return;
      if (payloads.isEmpty) {
        _showError(
          files.length == 1
              ? tr('Không tìm thấy mã QR trong ảnh.')
              : tr('Không tìm thấy mã QR trong {0} ảnh.', [files.length]),
        );
        return;
      }
      _accept(payloads);
    } catch (error) {
      if (mounted) _showError(errorMessage(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Material(
        color: Colors.black,
        child: Stack(
          fit: StackFit.expand,
          children: [
            MobileScanner(
              controller: _camera,
              fit: BoxFit.cover,
              errorBuilder: (context, error) {
                final message = error.errorCode == MobileScannerErrorCode.permissionDenied
                    ? tr(
                        'Authenticator chưa được phép dùng camera. Bật quyền Camera trong Cài đặt của máy, hoặc chọn ảnh mã QR từ thư viện.',
                      )
                    : tr('Không mở được camera. Bạn vẫn có thể chọn ảnh mã QR hoặc nhập tay.');
                if (_cameraError != message) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) setState(() => _cameraError = message);
                  });
                }
                return ColoredBox(color: neon.bgDeep);
              },
            ),
            if (_cameraError == null)
              IgnorePointer(
                child: AnimatedBuilder(
                  animation: _sweep,
                  builder: (context, _) => CustomPaint(
                    painter: _FramePainter(
                      neon: neon,
                      sweep: _sweep.value,
                      tone: _error != null ? neon.danger : neon.cyan,
                    ),
                  ),
                ),
              ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        _RoundButton(
                          icon: Icons.close_rounded,
                          tooltip: tr('Đóng'),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                        Expanded(
                          child: Text(
                            tr('Quét mã QR'),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: displayFont,
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1,
                              color: Colors.white,
                              shadows: neon.textGlow(neon.cyan, radius: 14),
                            ),
                          ),
                        ),
                        _RoundButton(
                          icon: _torch ? Icons.flashlight_on_rounded : Icons.flashlight_off_rounded,
                          tooltip: _torch ? tr('Tắt đèn') : tr('Bật đèn'),
                          lit: _torch,
                          onPressed: _cameraError != null
                              ? null
                              : () async {
                                  try {
                                    await _camera.toggleTorch();
                                    if (mounted) setState(() => _torch = !_torch);
                                  } catch (_) {}
                                },
                        ),
                      ],
                    ),
                    const Spacer(),
                    if (_batch != null && _error == null) ...[
                      _PartsBar(batch: _batch!, done: _parts.keys.toSet()),
                      const Gap(10),
                    ],
                    _Caption(
                      text:
                          _error ??
                          _cameraError ??
                          (_batch != null ? _partsCaption() : tr('Đưa mã QR từ trang bật xác thực hai lớp vào khung.')),
                      error: _error != null || _cameraError != null,
                    ),
                    const Gap(16),
                    if (_parts.isNotEmpty) ...[
                      NeonButton(
                        label: tr('Thêm phần đã quét ({0}/{1})', [_parts.length, _batch!.size]),
                        icon: Icons.check_rounded,
                        kind: NeonButtonKind.primary,
                        color: neon.lime,
                        expand: true,
                        onPressed: _finishParts,
                      ),
                      const Gap(12),
                    ],
                    Row(
                      children: [
                        Expanded(
                          child: NeonButton(
                            label: tr('Chọn ảnh'),
                            icon: Icons.photo_library_outlined,
                            expand: true,
                            onPressed: _fromImages,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: NeonButton(
                            label: tr('Nhập tay'),
                            icon: Icons.keyboard_alt_outlined,
                            expand: true,
                            color: neon.cyan,
                            onPressed: () => Navigator.of(context).pop(const ScanManual()),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Which parts of a multi-part export have been read.
class _PartsBar extends StatelessWidget {
  const _PartsBar({required this.batch, required this.done});
  final MigrationBatch batch;
  final Set<int> done;

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 8,
      runSpacing: 8,
      children: [
        for (var i = 0; i < batch.size; i++)
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: done.contains(i) ? neon.lime : Colors.black.withValues(alpha: 0.6),
              border: Border.all(color: done.contains(i) ? neon.lime : Colors.white38, width: 1.4),
              boxShadow: done.contains(i) ? neon.glow(neon.lime, radius: 10, intensity: 0.7) : null,
            ),
            child: done.contains(i)
                ? Icon(Icons.check_rounded, size: 18, color: neon.bgDeep)
                : Text(
                    '${i + 1}',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                  ),
          ),
      ],
    );
  }
}

class _Caption extends StatelessWidget {
  const _Caption({required this.text, required this.error});
  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    final tone = error ? neon.danger : neon.cyan;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: tone.withValues(alpha: 0.6)),
          boxShadow: neon.glow(tone, radius: 14, intensity: 0.5),
        ),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.4, fontWeight: FontWeight.w500),
        ),
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.tooltip, required this.onPressed, this.lit = false});
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool lit;

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    final tone = lit ? neon.amber : neon.cyan;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.black.withValues(alpha: 0.55),
        shape: CircleBorder(
          side: BorderSide(color: tone.withValues(alpha: onPressed == null ? 0.2 : 0.7)),
        ),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Icon(
              icon,
              color: onPressed == null ? Colors.white38 : Colors.white,
              size: 24,
              shadows: neon.textGlow(tone, radius: 10),
            ),
          ),
        ),
      ),
    );
  }
}

/// Dims everything outside a square window, draws neon corners and a sweeping line.
class _FramePainter extends CustomPainter {
  _FramePainter({required this.neon, required this.sweep, required this.tone});
  final Neon neon;
  final double sweep;
  final Color tone;

  @override
  void paint(Canvas canvas, Size size) {
    final side = (size.shortestSide * 0.7).clamp(180.0, 340.0);
    final window = Rect.fromCenter(center: size.center(Offset(0, -size.height * 0.06)), width: side, height: side);
    final rounded = RRect.fromRectAndRadius(window, const Radius.circular(22));

    canvas.drawPath(
      Path.combine(PathOperation.difference, Path()..addRect(Offset.zero & size), Path()..addRRect(rounded)),
      Paint()..color = Colors.black.withValues(alpha: 0.55),
    );

    final corner = side * 0.16;
    final corners = Path();
    void l(Offset a, Offset b, Offset c) => corners
      ..moveTo(a.dx, a.dy)
      ..lineTo(b.dx, b.dy)
      ..lineTo(c.dx, c.dy);
    l(window.topLeft.translate(0, corner), window.topLeft, window.topLeft.translate(corner, 0));
    l(window.topRight.translate(-corner, 0), window.topRight, window.topRight.translate(0, corner));
    l(window.bottomRight.translate(0, -corner), window.bottomRight, window.bottomRight.translate(-corner, 0));
    l(window.bottomLeft.translate(corner, 0), window.bottomLeft, window.bottomLeft.translate(0, -corner));
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(
      corners,
      stroke
        ..strokeWidth = 12
        ..color = tone.withValues(alpha: 0.45)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
    );
    canvas.drawPath(
      corners,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 4.5
        ..color = Color.lerp(tone, Colors.white, 0.35)!,
    );

    // Sweep: down and back up, eased at the ends.
    final t = Curves.easeInOut.transform(sweep < 0.5 ? sweep * 2 : (1 - sweep) * 2);
    final y = window.top + 14 + (window.height - 28) * t;
    final line = Rect.fromLTRB(window.left + 16, y - 1.5, window.right - 16, y + 1.5);
    canvas.drawRect(
      line.inflate(6),
      Paint()
        ..color = neon.magenta.withValues(alpha: 0.35)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
    );
    canvas.drawRect(line, Paint()..color = Color.lerp(neon.magenta, Colors.white, 0.3)!);
  }

  @override
  bool shouldRepaint(covariant _FramePainter old) => old.sweep != sweep || old.tone != tone || old.neon != neon;
}
