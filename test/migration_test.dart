import 'dart:convert';

import 'package:authenticator_app/core/import_payload.dart';
import 'package:authenticator_app/core/migration.dart';
import 'package:authenticator_app/core/models.dart';
import 'package:authenticator_app/core/otp.dart';
import 'package:flutter_test/flutter_test.dart';

List<int> varint(int value) {
  final out = <int>[];
  var rest = value;
  while (rest > 127) {
    out.add((rest & 0x7f) | 0x80);
    rest ~/= 128;
  }
  out.add(rest);
  return out;
}

List<int> key(int field, int wire) => varint((field << 3) | wire);
List<int> lengthDelimited(int field, List<int> data) => [...key(field, 2), ...varint(data.length), ...data];

void main() {
  test('đọc tài khoản từ protobuf', () {
    const secret = [0x48, 0x65, 0x6c, 0x6c, 0x6f, 0x21, 0xde, 0xad];
    final otp = [
      ...lengthDelimited(1, secret),
      ...lengthDelimited(2, utf8.encode('GitHub:ada@studio')),
      ...lengthDelimited(3, utf8.encode('GitHub')),
      ...key(4, 0),
      ...varint(1),
      ...key(5, 0),
      ...varint(1),
      ...key(6, 0),
      ...varint(2),
    ];
    final payload = [...lengthDelimited(1, otp), ...key(2, 0), ...varint(1)];
    final data = base64.encode(payload).replaceAll('+', '-').replaceAll('/', '_');
    final uri = 'otpauth-migration://offline?data=${Uri.encodeComponent(data)}';
    final account = parseMigrationUri(uri).single;
    expect(account.issuer, 'GitHub');
    expect(account.name, 'ada@studio');
    expect(account.algorithm, Algorithm.sha1);
    expect(account.digits, 6);
    expect(account.type, OtpType.totp);
    expect(toBase32(account.secret), toBase32(secret));

    final drafts = parsePayload(uri);
    expect(drafts.first.label, 'ada@studio');
    expect(drafts.first.secret, toBase32(secret));
  });

  test('giữ dấu cộng trong base64', () {
    const secret = [0xfb, 0xff, 0x00, 0x11, 0x22, 0x33, 0x44, 0x55];
    final otp = [...lengthDelimited(1, secret), ...lengthDelimited(2, utf8.encode('mail@box'))];
    final b64 = base64.encode(lengthDelimited(1, otp));
    expect(b64.contains('+') || b64.contains('/'), isTrue);
    final account = parseMigrationUri('otpauth-migration://offline?data=$b64').single;
    expect(account.secret, secret);
  });

  test('parsePayload: khóa Base32 trần và nhiều liên kết', () {
    final bare = parsePayload('jbsw y3dp ehpk 3pxp');
    expect(bare.single.secret, 'JBSWY3DPEHPK3PXP');
    expect(bare.single.label, '');
    final many = parsePayload('otpauth://totp/A:a?secret=JBSWY3DPEHPK3PXP\notpauth://totp/B:b?secret=GEZDGNBVGY3TQOJQ');
    expect(many.map((d) => d.issuer), ['A', 'B']);
    expect(() => parsePayload('xin chào'), throwsA(isA<AppError>()));
  });
}
