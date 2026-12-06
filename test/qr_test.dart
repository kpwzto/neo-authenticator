import 'dart:typed_data';

import 'package:authenticator_app/core/qr.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:zxing2/qrcode.dart';

void main() {
  const uri = 'otpauth://totp/GitHub:ada?secret=JBSWY3DPEHPK3PXP&issuer=GitHub';

  img.Image render({bool inverted = false}) {
    final qr = Encoder.encode(uri, ErrorCorrectionLevel.m);
    final matrix = qr.matrix!;
    const scale = 8, quiet = 4;
    final dim = (matrix.width + quiet * 2) * scale;
    final image = img.Image(width: dim, height: dim);
    for (var y = 0; y < dim; y++) {
      for (var x = 0; x < dim; x++) {
        final mx = x ~/ scale - quiet, my = y ~/ scale - quiet;
        final dark = mx >= 0 && my >= 0 && mx < matrix.width && my < matrix.height && matrix.get(mx, my) == 1;
        final tone = (dark != inverted) ? 0 : 255;
        image.setPixelRgb(x, y, tone, tone, tone);
      }
    }
    return image;
  }

  test('đọc liên kết otpauth từ ảnh PNG', () async {
    expect(await decodeQrFile(Uint8List.fromList(img.encodePng(render()))), uri);
  });

  test('đọc mã QR đảo màu', () async {
    expect(await decodeQrFile(Uint8List.fromList(img.encodePng(render(inverted: true)))), uri);
  });

  test('báo lỗi khi không phải ảnh', () async {
    expect(decodeQrFile(Uint8List.fromList([1, 2, 3])), throwsA(anything));
  });
}
