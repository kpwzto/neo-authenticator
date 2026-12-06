import 'dart:typed_data';

import 'package:authenticator_app/core/import_payload.dart';
import 'package:authenticator_app/core/migration.dart';
import 'package:authenticator_app/core/models.dart';
import 'package:authenticator_app/core/qr.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:zxing2/qrcode.dart';

AccountDraft account(int i, {Algorithm algorithm = Algorithm.sha1, int digits = 6, int period = 30}) => AccountDraft(
  issuer: 'Dịch vụ $i',
  label: 'nguoi.dung$i@example.com',
  secret: ('ABCDEFGHIJKLMNOPQRSTUVWXYZ234567' * 2).substring(i % 32, i % 32 + (i.isEven ? 32 : 16)),
  algorithm: algorithm,
  digits: digits,
  period: period,
);

void main() {
  test('xuất rồi nhập lại giữ nguyên tài khoản, kể cả HOTP và chu kỳ khác 30', () {
    final accounts = [
      account(1),
      account(2, algorithm: Algorithm.sha256, digits: 8),
      account(3, algorithm: Algorithm.sha512, period: 60),
      const AccountDraft(issuer: '', label: 'hotp', secret: 'GEZDGNBVGY3TQOJQ', type: OtpType.hotp, counter: 42),
    ];
    final parts = buildMigrationParts(accounts);
    expect(parts, hasLength(1));
    expect(migrationBatch(parts.single.uri), isNull);
    final back = parsePayload(parts.single.uri);
    expect(back, hasLength(4));
    for (var i = 0; i < accounts.length; i++) {
      expect(back[i].issuer, accounts[i].issuer);
      expect(back[i].label, accounts[i].label);
      expect(back[i].secret, accounts[i].secret);
      expect(back[i].algorithm, accounts[i].algorithm);
      expect(back[i].digits, accounts[i].digits);
      expect(back[i].type, accounts[i].type);
    }
    expect(back[2].period, 60);
    expect(back[3].counter, 42);
  });

  test('chia theo số tài khoản mỗi mã, đánh số phần và chung một batch id', () {
    final accounts = [for (var i = 0; i < 7; i++) account(i)];
    final parts = buildMigrationParts(accounts, perCode: 3, batchId: 1234);
    expect(parts.map((p) => p.accounts.length), [3, 3, 1]);
    for (var i = 0; i < parts.length; i++) {
      expect(migrationBatch(parts[i].uri), (size: 3, index: i, id: 1234));
    }
    final back = [for (final part in parts) ...parsePayload(part.uri)];
    expect(back.map((d) => d.label), accounts.map((a) => a.label));
  });

  test('tự tách khi một mã quá dài', () {
    final accounts = [for (var i = 0; i < 40; i++) account(i)];
    final parts = buildMigrationParts(accounts);
    expect(parts.length, greaterThan(1));
    for (final part in parts) {
      expect(part.uri.length, lessThanOrEqualTo(maxQrChars));
    }
    expect(parts.fold<int>(0, (n, p) => n + p.accounts.length), 40);
  });

  test('mã QR dựng ra đọc lại được', () async {
    final parts = buildMigrationParts([for (var i = 0; i < 12; i++) account(i)]);
    final uri = parts.first.uri;
    final matrix = Encoder.encode(uri, ErrorCorrectionLevel.m).matrix!;
    const scale = 4, quiet = 4;
    final dim = (matrix.width + quiet * 2) * scale;
    final image = img.Image(width: dim, height: dim);
    for (var y = 0; y < dim; y++) {
      for (var x = 0; x < dim; x++) {
        final mx = x ~/ scale - quiet, my = y ~/ scale - quiet;
        final dark = mx >= 0 && my >= 0 && mx < matrix.width && my < matrix.height && matrix.get(mx, my) == 1;
        final tone = dark ? 0 : 255;
        image.setPixelRgb(x, y, tone, tone, tone);
      }
    }
    expect(await decodeQrFile(Uint8List.fromList(img.encodePng(image))), uri);
  });
}
