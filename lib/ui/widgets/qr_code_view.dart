import 'package:flutter/material.dart';
import 'package:zxing2/qrcode.dart';

import '../theme.dart';
import '../../l10n/l10n.dart';

/// A QR code on a white card with a neon rim. Dark modules on white with a
/// quiet zone, so any camera app (Google Authenticator too) can read it.
class QrCodeView extends StatefulWidget {
  const QrCodeView({super.key, required this.data, this.color, this.maxSize = 360});
  final String data;
  final Color? color;
  final double maxSize;

  @override
  State<QrCodeView> createState() => _QrCodeViewState();
}

class _QrCodeViewState extends State<QrCodeView> {
  late List<List<bool>> _modules = _encode(widget.data);

  static List<List<bool>> _encode(String data) {
    final matrix = Encoder.encode(data, ErrorCorrectionLevel.m).matrix!;
    return [
      for (var y = 0; y < matrix.height; y++) [for (var x = 0; x < matrix.width; x++) matrix.get(x, y) == 1],
    ];
  }

  @override
  void didUpdateWidget(QrCodeView old) {
    super.didUpdateWidget(old);
    if (old.data != widget.data) _modules = _encode(widget.data);
  }

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    final tone = widget.color ?? neon.cyan;
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: widget.maxSize),
        child: AspectRatio(
          aspectRatio: 1,
          child: Semantics(
            image: true,
            label: tr('Mã QR'),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: tone, width: 2),
                boxShadow: neon.glow(tone, radius: 22, intensity: 0.8),
              ),
              child: CustomPaint(painter: _QrPainter(_modules, MediaQuery.devicePixelRatioOf(context))),
            ),
          ),
        ),
      ),
    );
  }
}

class _QrPainter extends CustomPainter {
  _QrPainter(this.modules, this.pixelRatio);
  final List<List<bool>> modules;
  final double pixelRatio;

  @override
  void paint(Canvas canvas, Size size) {
    final count = modules.length;
    // Whole device pixels per module keep the edges crisp for the camera.
    final cell = ((size.shortestSide * pixelRatio / count).floorToDouble().clamp(1.0, double.infinity)) / pixelRatio;
    final offset = Offset((size.width - cell * count) / 2, (size.height - cell * count) / 2);
    final path = Path();
    for (var y = 0; y < count; y++) {
      for (var x = 0; x < count; x++) {
        if (modules[y][x]) path.addRect(Rect.fromLTWH(offset.dx + x * cell, offset.dy + y * cell, cell, cell));
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.black
        ..isAntiAlias = false,
    );
  }

  @override
  bool shouldRepaint(covariant _QrPainter old) => !identical(old.modules, modules) || old.pixelRatio != pixelRatio;
}
