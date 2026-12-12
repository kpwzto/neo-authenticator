import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'otp.dart' show AppError;
import '../l10n/l10n.dart';

const _maxText = 5000000;

bool get _mobile => Platform.isIOS || Platform.isAndroid;

/// A picked file whose bytes are read on demand.
typedef PickedFile = ({String name, Future<Uint8List> Function() bytes});

XTypeGroup get imageTypes => XTypeGroup(
  label: tr('Ảnh mã QR'),
  extensions: ['png', 'jpg', 'jpeg', 'webp', 'gif'],
  mimeTypes: ['image/png', 'image/jpeg', 'image/webp', 'image/gif'],
  uniformTypeIdentifiers: ['public.png', 'public.jpeg', 'org.webmproject.webp', 'com.compuserve.gif'],
);

/// Native "open" dialog for a backup or a text file of otpauth links.
Future<({String name, String text})?> pickAndReadText() async {
  final file = await openFile(
    acceptedTypeGroups: [
      XTypeGroup(
        label: tr('Bản sao hoặc liên kết'),
        extensions: ['json', 'txt'],
        mimeTypes: ['application/json', 'text/plain', 'application/octet-stream'],
        uniformTypeIdentifiers: ['public.json', 'public.plain-text'],
      ),
    ],
    confirmButtonText: tr('Mở'),
  );
  if (file == null) return null;
  // Read through XFile: on Android the picker hands back a content URI, not a path.
  int length;
  try {
    length = await file.length();
  } catch (_) {
    throw AppError(tr('Không đọc được tệp.'));
  }
  if (length > _maxText) throw AppError(tr('Tệp quá lớn.'));
  try {
    return (name: file.name.isNotEmpty ? file.name : p.basename(file.path), text: await file.readAsString());
  } catch (_) {
    throw AppError(tr('Không đọc được tệp.'));
  }
}

Future<String> readTextFile(String path) async {
  if (path.trim().isEmpty) throw AppError(tr('Chưa chọn tệp.'));
  final file = File(path);
  int length;
  try {
    length = await file.length();
  } catch (_) {
    throw AppError(tr('Không đọc được tệp.'));
  }
  if (length > _maxText) throw AppError(tr('Tệp quá lớn.'));
  try {
    return await file.readAsString();
  } catch (_) {
    throw AppError(tr('Không đọc được tệp.'));
  }
}

/// Images that may hold QR codes: the photo library on phones, a file dialog on desktop.
Future<List<PickedFile>> pickQrImages() async {
  if (_mobile) {
    // Re-encoding through the picker turns HEIC photos into JPEG the decoder can read.
    final images = await ImagePicker().pickMultiImage(maxWidth: 2400, maxHeight: 2400, imageQuality: 95);
    return [for (final image in images) (name: image.name, bytes: image.readAsBytes)];
  }
  final files = await openFiles(acceptedTypeGroups: [imageTypes]);
  return [for (final f in files) (name: p.basename(f.path), bytes: f.readAsBytes)];
}

/// Native "save" dialog on desktop, the share sheet (Save to Files, Drive, …) on phones.
/// Returns false when the user cancels.
Future<bool> saveTextFile(String defaultName, String contents) async {
  if (contents.length > _maxText) throw AppError(tr('Tệp quá lớn.'));
  if (_mobile) return _shareTextFile(defaultName, contents);

  final location = await getSaveLocation(
    suggestedName: defaultName,
    acceptedTypeGroups: [
      XTypeGroup(label: tr('Bản sao Authenticator'), extensions: ['json'], uniformTypeIdentifiers: ['public.json']),
    ],
    confirmButtonText: tr('Lưu'),
  );
  if (location == null) return false;
  if (location.path.trim().isEmpty) throw AppError(tr('Chưa chọn nơi lưu.'));
  try {
    await File(location.path).writeAsString(contents, flush: true);
  } catch (_) {
    throw AppError(tr('Không ghi được tệp.'));
  }
  return true;
}

Future<bool> _shareTextFile(String name, String contents) async {
  final dir = Directory(p.join((await getTemporaryDirectory()).path, 'share'));
  final file = File(p.join(dir.path, name));
  try {
    await dir.create(recursive: true);
    await file.writeAsString(contents, flush: true);
  } catch (_) {
    throw AppError(tr('Không ghi được tệp.'));
  }
  try {
    final result = await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'application/json', name: name)],
        sharePositionOrigin: _screenCentre(),
      ),
    );
    return result.status != ShareResultStatus.dismissed;
  } catch (_) {
    throw AppError(tr('Không mở được bảng chia sẻ.'));
  } finally {
    // The share sheet has copied the file by now; do not leave it in the cache.
    try {
      await file.delete();
    } catch (_) {}
  }
}

/// iPad presents the share sheet as a popover and needs an anchor.
ui.Rect _screenCentre() {
  final view = ui.PlatformDispatcher.instance.views.first;
  final size = view.physicalSize / view.devicePixelRatio;
  return ui.Rect.fromCenter(center: ui.Offset(size.width / 2, size.height / 2), width: 1, height: 1);
}
