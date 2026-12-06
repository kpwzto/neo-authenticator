import 'package:authenticator_app/core/models.dart';
import 'package:authenticator_app/core/otp.dart';
import 'package:flutter_test/flutter_test.dart';

const secret = 'GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ';

void main() {
  group('TOTP RFC 6238', () {
    const account = AccountDraft(issuer: 'RFC', label: 'sha1', secret: secret, digits: 8);
    const cases = {
      59000: '94287082',
      1111111109000: '07081804',
      1111111111000: '14050471',
      1234567890000: '89005924',
      2000000000000: '69279037',
      20000000000000: '65353130',
    };
    cases.forEach((timestamp, code) {
      test('tại $timestamp cho ra $code', () => expect(generateCode(account, timestamp), code));
    });
    test('SHA-256 / SHA-512 vectors', () {
      const s256 = AccountDraft(
        issuer: '',
        label: 'x',
        secret: 'GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZA',
        algorithm: Algorithm.sha256,
        digits: 8,
      );
      expect(generateCode(s256, 59000), '46119246');
      const s512 = AccountDraft(
        issuer: '',
        label: 'x',
        secret:
            'GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZDGNA',
        algorithm: Algorithm.sha512,
        digits: 8,
      );
      expect(generateCode(s512, 59000), '90693936');
    });
    test('giữ nguyên mã trong cùng một chu kỳ', () {
      const start = 1700000010000;
      expect(generateCode(account, start), generateCode(account, start + 5000));
    });
  });

  test('HOTP RFC 4226', () {
    const expected = ['755224', '287082', '359152'];
    for (var counter = 0; counter < expected.length; counter++) {
      expect(
        generateCode(AccountDraft(issuer: '', label: 'hotp', secret: secret, type: OtpType.hotp, counter: counter)),
        expected[counter],
      );
    }
  });

  group('otpauth', () {
    test('đọc liên kết TOTP', () {
      final draft = draftFromOtpauth(
        'otpauth://totp/GitHub:ada@studio?secret=JBSWY3DPEHPK3PXP&issuer=GitHub&algorithm=SHA1&digits=6&period=30',
      );
      expect(draft.issuer, 'GitHub');
      expect(draft.label, 'ada@studio');
      expect(draft.secret, 'JBSWY3DPEHPK3PXP');
      expect(draft.type, OtpType.totp);
    });
    test('HOTP cần counter, nhãn có %3A', () {
      final draft = draftFromOtpauth('otpauth://hotp/ACME%3A%20bob?secret=JBSWY3DPEHPK3PXP&counter=7&digits=8');
      expect(draft.issuer, 'ACME');
      expect(draft.label, 'bob');
      expect(draft.counter, 7);
      expect(draft.digits, 8);
      expect(() => draftFromOtpauth('otpauth://hotp/x?secret=JBSWY3DPEHPK3PXP'), throwsA(isA<AppError>()));
    });
    test('báo lỗi đúng thông điệp', () {
      Matcher says(String message) => throwsA(predicate((e) => '$e' == message));
      expect(() => draftFromOtpauth('nope'), says('Liên kết otpauth không hợp lệ.'));
      expect(
        () => draftFromOtpauth('otpauth://totp/x?secret=JBSWY3DPEHPK3PXP&digits=7'),
        says('Số chữ số không được hỗ trợ.'),
      );
      expect(
        () => draftFromOtpauth('otpauth://totp/x?secret=JBSWY3DPEHPK3PXP&algorithm=SHA384'),
        says('Thuật toán không được hỗ trợ.'),
      );
      expect(() => draftFromOtpauth('otpauth://totp/x?secret=JBSW'), says('Khóa bí mật quá ngắn.'));
      expect(
        () => draftFromOtpauth('otpauth://totp/x?secret=JBSWY3DPEHPK3PXP&period=500'),
        says('Chu kỳ phải từ 1 đến 180 giây.'),
      );
    });
    test('toOtpauth khứ hồi', () {
      const draft = AccountDraft(issuer: 'Git Hub', label: 'ada@studio', secret: 'JBSWY3DPEHPK3PXP');
      final uri = toOtpauth(draft);
      expect(
        uri,
        'otpauth://totp/Git%20Hub:ada%40studio?issuer=Git%20Hub&secret=JBSWY3DPEHPK3PXP&algorithm=SHA1&digits=6&period=30',
      );
      final back = draftFromOtpauth(uri);
      expect(back.issuer, 'Git Hub');
      expect(back.label, 'ada@studio');
    });
  });

  test('buildDraft kiểm tra dữ liệu', () {
    expect(() => buildDraft(const AccountDraft(issuer: '', label: ' ', secret: secret)), throwsA(isA<AppError>()));
    expect(() => buildDraft(const AccountDraft(issuer: '', label: 'a', secret: 'abc!defgh')), throwsA(isA<AppError>()));
    expect(
      buildDraft(const AccountDraft(issuer: ' x ', label: 'a', secret: 'jbsw y3dp-ehpk 3pxp==')).secret,
      'JBSWY3DPEHPK3PXP',
    );
  });
}
