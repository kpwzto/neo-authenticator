import 'package:authenticator_app/core/models.dart';
import 'package:authenticator_app/core/otp.dart';
import 'package:authenticator_app/ui/dialogs/account_dialog.dart';
import 'package:authenticator_app/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _secret = 'JBSWY3DPEHPK3PXP';

const _account = Account(
  id: 'a1',
  issuer: 'GitHub',
  label: 'ada@studio',
  secret: _secret,
  algorithm: Algorithm.sha1,
  digits: 6,
  period: 30,
  type: OtpType.totp,
  pinned: false,
  createdAt: 0,
);

void main() {
  String? clipboard;

  setUp(() {
    clipboard = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') clipboard = (call.arguments as Map)['text'] as String?;
        return null;
      },
    );
  });

  Future<void> pump(
    WidgetTester tester, {
    bool editing = true,
    bool hasPassphrase = false,
    Future<void> Function(String)? verifyPassphrase,
    Future<bool> Function()? confirmOwner,
  }) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Neon.night),
        home: Scaffold(
          body: AccountDialog(
            editing: editing,
            initial: editing ? _account : null,
            clock: ValueNotifier<int>(nowMs()),
            onSubmit: (_) => true,
            hasPassphrase: hasPassphrase,
            verifyPassphrase: verifyPassphrase,
            confirmOwner: confirmOwner,
          ),
        ),
      ),
    );
    await tester.pump();
  }

  bool secretVisible(WidgetTester tester) =>
      tester.widgetList<EditableText>(find.byType(EditableText)).any((field) => field.controller.text == _secret);

  testWidgets('sửa tài khoản: khóa bí mật bị che cho tới khi xác nhận', (tester) async {
    var allow = false;
    var asked = 0;
    await pump(
      tester,
      confirmOwner: () async {
        asked++;
        return allow;
      },
    );
    expect(secretVisible(tester), isFalse);

    // Refused: neither shown nor copied.
    await tester.tap(find.text('Chép liên kết thiết lập'));
    await tester.pump();
    expect(asked, 1);
    expect(clipboard, isNull);
    expect(secretVisible(tester), isFalse);

    allow = true;
    await tester.tap(find.text('Hiện'));
    await tester.pump();
    expect(asked, 2);
    expect(secretVisible(tester), isTrue);

    // Already proven: copying does not ask again.
    await tester.tap(find.text('Chép liên kết thiết lập'));
    await tester.pump();
    expect(asked, 2);
    expect(clipboard, contains(_secret));
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('có mật khẩu két: phải nhập đúng mới hiện khóa bí mật', (tester) async {
    await pump(
      tester,
      hasPassphrase: true,
      verifyPassphrase: (value) async {
        if (value != 'correct horse') throw const AppError('Mật khẩu không đúng.');
      },
      confirmOwner: () async => true,
    );
    await tester.tap(find.text('Hiện'));
    await tester.pump();
    expect(secretVisible(tester), isFalse, reason: 'the app lock alone is not enough when a passphrase exists');

    final field = find.byWidgetPredicate((w) => w is EditableText && w.obscureText);
    await tester.enterText(field, 'wrong');
    await tester.tap(find.text('Xác nhận'));
    await tester.pump();
    expect(find.text('Mật khẩu không đúng.'), findsOneWidget);
    expect(secretVisible(tester), isFalse);

    await tester.enterText(field, 'correct horse');
    await tester.tap(find.text('Xác nhận'));
    await tester.pump();
    expect(secretVisible(tester), isTrue);
  });

  testWidgets('thêm tài khoản mới: ô khóa bí mật hiện như cũ', (tester) async {
    await pump(tester, editing: false, confirmOwner: () async => false);
    expect(find.text('Hiện'), findsNothing);
    expect(find.text('Khóa bí mật'.toUpperCase()), findsOneWidget);
  });
}
