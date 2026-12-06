import 'dart:io';

/// Phones and tablets get the touch layout: one column of codes, settings in
/// their own screen, and a floating button that opens the QR scanner.
bool get isMobile => Platform.isIOS || Platform.isAndroid;
