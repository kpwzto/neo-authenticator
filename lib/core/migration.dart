import 'dart:convert';
import 'dart:typed_data';

import 'crypto/aes_gcm.dart' show randomBytes;
import 'models.dart';
import 'otp.dart';
import '../l10n/l10n.dart';

/// One account from a Google Authenticator `otpauth-migration://` export.
class MigrationAccount {
  MigrationAccount({
    required this.secret,
    required this.name,
    required this.issuer,
    required this.algorithm,
    required this.digits,
    required this.type,
    required this.counter,
    this.period = 30,
  });

  final Uint8List secret;
  final String name;
  final String issuer;
  final Algorithm algorithm;
  final int digits;
  final OtpType type;
  final int counter;
  final int period;
}

// Google's format has no period field. An account whose period is not 30 s
// carries it here: Google Authenticator skips unknown fields, this app reads it back.
const _fieldPeriod = 101;

AppError get _broken => AppError(tr('Dữ liệu chuyển từ Google Authenticator bị hỏng.'));

(int, int) _readVarint(Uint8List buf, int offset) {
  var result = 0;
  var shift = 0;
  var pos = offset;
  while (pos < buf.length && shift <= 49) {
    final byte = buf[pos];
    pos += 1;
    result += (byte & 0x7f) * (1 << shift);
    if ((byte & 0x80) == 0) return (result, pos);
    shift += 7;
  }
  throw _broken;
}

class _Field {
  _Field(this.field, this.wire, this.value);
  final int field;
  final int wire;
  final Object value; // int or Uint8List
}

List<_Field> _readFields(Uint8List buf) {
  final fields = <_Field>[];
  var offset = 0;
  while (offset < buf.length) {
    final (key, next) = _readVarint(buf, offset);
    offset = next;
    final field = key >> 3;
    final wire = key & 7;
    if (wire == 0) {
      final (value, after) = _readVarint(buf, offset);
      offset = after;
      fields.add(_Field(field, wire, value));
    } else if (wire == 2) {
      final (length, after) = _readVarint(buf, offset);
      offset = after;
      if (offset + length > buf.length) throw _broken;
      fields.add(_Field(field, wire, Uint8List.fromList(buf.sublist(offset, offset + length))));
      offset += length;
    } else if (wire == 1) {
      offset += 8;
    } else if (wire == 5) {
      offset += 4;
    } else {
      throw _broken;
    }
  }
  return fields;
}

String _text(Object value) => value is Uint8List ? utf8.decode(value, allowMalformed: true) : '';

MigrationAccount? _decodeParameters(Uint8List buf) {
  var secret = Uint8List(0);
  var name = '';
  var issuer = '';
  var algorithm = 0;
  var digits = 0;
  var otpType = 0;
  var counter = 0;
  var period = 30;

  for (final field in _readFields(buf)) {
    final value = field.value;
    if (field.field == 1 && value is Uint8List) secret = Uint8List.fromList(value);
    if (field.field == 2) name = _text(value);
    if (field.field == 3) issuer = _text(value);
    if (field.field == 4 && value is int) algorithm = value;
    if (field.field == 5 && value is int) digits = value;
    if (field.field == 6 && value is int) otpType = value;
    if (field.field == 7 && value is int) counter = value;
    if (field.field == _fieldPeriod && value is int && value >= 1 && value <= 180) period = value;
  }

  if (secret.isEmpty) return null;
  if (issuer.isEmpty && name.contains(':')) {
    final split = name.indexOf(':');
    issuer = name.substring(0, split);
    name = name.substring(split + 1);
  }
  if (issuer.isNotEmpty && name.startsWith('$issuer:')) {
    name = name.substring(issuer.length + 1);
  }

  return MigrationAccount(
    secret: secret,
    name: name,
    issuer: issuer,
    algorithm: algorithm == 2
        ? Algorithm.sha256
        : algorithm == 3
        ? Algorithm.sha512
        : Algorithm.sha1,
    digits: digits == 2 ? 8 : 6,
    type: otpType == 1 ? OtpType.hotp : OtpType.totp,
    counter: counter,
    period: period,
  );
}

String _safeDecode(String value) {
  try {
    return Uri.decodeComponent(value);
  } catch (_) {
    return value;
  }
}

String? queryParam(String uri, String key) {
  final queryIndex = uri.indexOf('?');
  if (queryIndex < 0) return null;
  for (final part in uri.substring(queryIndex + 1).split('&')) {
    final eq = part.indexOf('=');
    if (eq < 0) continue;
    if (_safeDecode(part.substring(0, eq)) != key) continue;
    return _safeDecode(part.substring(eq + 1));
  }
  return null;
}

Uint8List base64UrlToBytes(String value) {
  final cleaned = value.replaceAll(RegExp(r'\s'), '').replaceAll('-', '+').replaceAll('_', '/');
  final pad = cleaned.length % 4 == 0 ? '' : '=' * (4 - cleaned.length % 4);
  return base64.decode(cleaned + pad);
}

List<MigrationAccount> parseMigrationUri(String uri) {
  final data = queryParam(uri.trim(), 'data');
  if (data == null || data.isEmpty) throw AppError(tr('Mã chuyển từ Google Authenticator thiếu dữ liệu.'));
  Uint8List bytes;
  try {
    bytes = base64UrlToBytes(data);
  } on FormatException {
    throw _broken;
  }
  final accounts = <MigrationAccount>[];
  for (final field in _readFields(bytes)) {
    final value = field.value;
    if (field.field == 1 && value is Uint8List) {
      final account = _decodeParameters(value);
      if (account != null) accounts.add(account);
    }
  }
  return accounts;
}

// --- export ------------------------------------------------------------------------

/// Where one QR code sits in a multi-part export (Google's batch fields).
typedef MigrationBatch = ({int size, int index, int id});

/// Batch fields of an `otpauth-migration://` link, or null when it is a single code.
MigrationBatch? migrationBatch(String uri) {
  final data = queryParam(uri.trim(), 'data');
  if (data == null || data.isEmpty) return null;
  var size = 1;
  var index = 0;
  var id = 0;
  try {
    for (final field in _readFields(base64UrlToBytes(data))) {
      final value = field.value;
      if (value is! int) continue;
      if (field.field == 3) size = value;
      if (field.field == 4) index = value;
      if (field.field == 5) id = value;
    }
  } catch (_) {
    return null;
  }
  if (size <= 1 || index < 0 || index >= size) return null;
  return (size: size, index: index, id: id);
}

void _writeVarint(BytesBuilder out, int value) {
  var rest = value;
  while (rest >= 0x80) {
    out.addByte((rest & 0x7f) | 0x80);
    rest >>= 7;
  }
  out.addByte(rest);
}

void _writeInt(BytesBuilder out, int field, int value) {
  _writeVarint(out, field << 3);
  _writeVarint(out, value);
}

void _writeBytes(BytesBuilder out, int field, List<int> value) {
  _writeVarint(out, (field << 3) | 2);
  _writeVarint(out, value.length);
  out.add(value);
}

Uint8List _encodeParameters(AccountDraft account) {
  final out = BytesBuilder();
  _writeBytes(out, 1, fromBase32(account.secret));
  _writeBytes(out, 2, utf8.encode(account.label));
  if (account.issuer.isNotEmpty) _writeBytes(out, 3, utf8.encode(account.issuer));
  _writeInt(out, 4, switch (account.algorithm) {
    Algorithm.sha1 => 1,
    Algorithm.sha256 => 2,
    Algorithm.sha512 => 3,
  });
  _writeInt(out, 5, account.digits == 8 ? 2 : 1);
  final hotp = account.type == OtpType.hotp;
  _writeInt(out, 6, hotp ? 1 : 2);
  if (hotp) _writeInt(out, 7, account.counter ?? 0);
  if (!hotp && account.period != 30) _writeInt(out, _fieldPeriod, account.period);
  return out.toBytes();
}

String _migrationUri(List<Uint8List> parameters, {required int size, required int index, required int id}) {
  final out = BytesBuilder();
  for (final item in parameters) {
    _writeBytes(out, 1, item);
  }
  _writeInt(out, 2, 1); // version
  _writeInt(out, 3, size);
  _writeInt(out, 4, index);
  _writeInt(out, 5, id);
  return 'otpauth-migration://offline?data=${Uri.encodeComponent(base64.encode(out.toBytes()))}';
}

/// Longest link put in one QR code: about version 30 at error correction M,
/// still easy for a phone camera to read off another screen.
const maxQrChars = 1600;

/// One QR code of an export: its link and the accounts it holds.
typedef MigrationPart = ({String uri, List<AccountDraft> accounts});

/// Google Authenticator export links for [accounts], [perCode] accounts per
/// QR code (0: as many as fit). A part is closed early when its link would
/// pass [maxChars]. Every part shares one batch id so the scanner can tell
/// the parts of this export apart from another.
List<MigrationPart> buildMigrationParts(
  List<AccountDraft> accounts, {
  int perCode = 0,
  int maxChars = maxQrChars,
  int? batchId,
}) {
  final id = batchId ?? (randomBytes(4).fold<int>(0, (acc, b) => (acc << 8) | b) & 0x7fffffff);
  final groups = <List<(AccountDraft, Uint8List)>>[];
  var current = <(AccountDraft, Uint8List)>[];
  for (final account in accounts) {
    final encoded = _encodeParameters(account);
    final candidate = [...current, (account, encoded)];
    final full = perCode > 0 && current.length >= perCode;
    // Measure with the widest batch fields this export could get.
    final tooLong =
        current.isNotEmpty &&
        _migrationUri([for (final (_, p) in candidate) p], size: 0x3fff, index: 0x3fff, id: 0x7fffffff).length >
            maxChars;
    if (full || tooLong) {
      groups.add(current);
      current = [(account, encoded)];
    } else {
      current = candidate;
    }
  }
  if (current.isNotEmpty) groups.add(current);
  return [
    for (var i = 0; i < groups.length; i++)
      (
        uri: _migrationUri([for (final (_, p) in groups[i]) p], size: groups.length, index: i, id: id),
        accounts: [for (final (a, _) in groups[i]) a],
      ),
  ];
}
