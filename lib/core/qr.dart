import 'dart:isolate';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:zxing2/qrcode.dart';

import 'otp.dart' show AppError;
import '../l10n/l10n.dart';

/// Decodes a QR code from packed 0xAARRGGBB pixels, trying normal and inverted
/// images (like jsQR's `inversionAttempts: "attemptBoth"`).
String? decodePixels(Int32List pixels, int width, int height) {
  final source = RGBLuminanceSource(width, height, pixels);
  final reader = QRCodeReader();
  final hints = DecodeHints()..put(DecodeHintType.tryHarder);
  final attempts = <BinaryBitmap Function()>[
    () => BinaryBitmap(HybridBinarizer(source)),
    () => BinaryBitmap(GlobalHistogramBinarizer(source)),
    () => BinaryBitmap(HybridBinarizer(InvertedLuminanceSource(source))),
  ];
  for (final attempt in attempts) {
    try {
      return reader.decode(attempt(), hints: hints).text;
    } catch (_) {
      reader.reset();
    }
  }
  return null;
}

Int32List _pixelsOf(img.Image image) {
  final out = Int32List(image.width * image.height);
  var i = 0;
  for (final pixel in image) {
    final a = pixel.aNormalized;
    // Composite transparent pixels over white, as a browser canvas shows them.
    final r = (pixel.rNormalized * a + (1 - a)) * 255;
    final g = (pixel.gNormalized * a + (1 - a)) * 255;
    final b = (pixel.bNormalized * a + (1 - a)) * 255;
    out[i++] = (0xFF << 24) | (r.round() << 16) | (g.round() << 8) | b.round();
  }
  return out;
}

String _decodeFileSync(Uint8List bytes) {
  img.Image? decoded;
  try {
    decoded = img.decodeImage(bytes);
  } catch (_) {
    decoded = null;
  }
  if (decoded == null) throw AppError(tr('Không đọc được ảnh. Hãy dùng PNG hoặc JPEG.'));
  final image = decoded.numChannels == 4 || decoded.hasPalette ? decoded.convert(numChannels: 4) : decoded;
  final longest = image.width > image.height ? image.width : image.height;
  final targets = <int>[longest];
  for (final size in [1400, 900, 600]) {
    if (size < longest && !targets.contains(size)) targets.add(size);
  }
  for (final target in targets) {
    final scaled = target == longest
        ? image
        : img.copyResize(
            image,
            width: (image.width * target / longest).round().clamp(1, 1 << 20),
            height: (image.height * target / longest).round().clamp(1, 1 << 20),
            interpolation: img.Interpolation.average,
          );
    final text = decodePixels(_pixelsOf(scaled), scaled.width, scaled.height);
    if (text != null) return text;
  }
  throw AppError(tr('Không tìm thấy mã QR trong ảnh.'));
}

/// Reads a QR code from an image file's bytes (PNG, JPEG, WebP, GIF…), off the UI isolate.
Future<String> decodeQrFile(Uint8List bytes) => Isolate.run(() => _decodeFileSync(bytes));
