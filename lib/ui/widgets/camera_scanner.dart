import 'dart:io';

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../theme.dart';
import '../../l10n/l10n.dart';

bool get cameraSupported => Platform.isMacOS || Platform.isIOS || Platform.isAndroid;

/// Live camera preview that reports the first QR code it reads.
class CameraScanner extends StatefulWidget {
  const CameraScanner({super.key, required this.onCode, required this.onError});
  final ValueChanged<String> onCode;
  final ValueChanged<String> onError;

  @override
  State<CameraScanner> createState() => _CameraScannerState();
}

class _CameraScannerState extends State<CameraScanner> {
  final _controller = MobileScannerController(formats: const [BarcodeFormat.qrCode], facing: CameraFacing.back);
  bool _done = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: AspectRatio(
        aspectRatio: 4 / 3,
        child: Stack(
          fit: StackFit.expand,
          children: [
            MobileScanner(
              controller: _controller,
              onDetect: (capture) {
                if (_done) return;
                for (final code in capture.barcodes) {
                  final value = code.rawValue;
                  if (value != null && value.isNotEmpty) {
                    _done = true;
                    widget.onCode(value);
                    return;
                  }
                }
              },
              errorBuilder: (context, error) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!_done) {
                    _done = true;
                    widget.onError(
                      error.errorCode == MobileScannerErrorCode.permissionDenied
                          ? tr('Không được phép dùng camera.')
                          : tr('Không phát được hình từ camera.'),
                    );
                  }
                });
                return ColoredBox(color: neon.bgDeep);
              },
            ),
            IgnorePointer(
              child: Center(
                child: FractionallySizedBox(
                  widthFactor: 0.62,
                  heightFactor: 0.8,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border.all(color: neon.cyan, width: 2),
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: neon.glow(neon.cyan, radius: 18),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
