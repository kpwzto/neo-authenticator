// Writes build/oauth-defines.json for `--dart-define-from-file`. The Google
// OAuth desktop client is taken from MERIDIAN_GOOGLE_CLIENT_ID / _SECRET, or
// else from google-oauth.json or the client_secret_*.json file exactly as
// Google Cloud Console downloads it.
import 'dart:convert';
import 'dart:io';

File? _oauthFile() {
  final named = File('google-oauth.json');
  if (named.existsSync()) return named;
  final found = Directory.current.listSync().whereType<File>().where((f) {
    final name = f.uri.pathSegments.last;
    return name.startsWith('client_secret_') && name.endsWith('.json');
  }).toList()..sort((a, b) => a.path.compareTo(b.path));
  return found.isEmpty ? null : found.last;
}

void main() {
  const idKey = 'MERIDIAN_GOOGLE_CLIENT_ID';
  const secretKey = 'MERIDIAN_GOOGLE_CLIENT_SECRET';
  String? clean(String? v) => (v == null || v.trim().isEmpty) ? null : v.trim();
  var id = clean(Platform.environment[idKey]);
  var secret = clean(Platform.environment[secretKey]);

  if (id == null) {
    final file = _oauthFile();
    if (file != null) {
      final json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final client = (json['installed'] ?? json['web'] ?? json) as Map<String, dynamic>;
      id = clean(client['client_id'] as String?);
      secret ??= clean(client['client_secret'] as String?);
      if (id == null) stderr.writeln('${file.path} thiếu client_id');
    }
  }

  final out = File('build/oauth-defines.json')..createSync(recursive: true);
  out.writeAsStringSync(jsonEncode({if (id != null) idKey: id, if (secret != null) secretKey: secret}));
  stdout.writeln(
    id == null
        ? 'Không có Google OAuth client: đồng bộ Google Drive sẽ tắt.'
        : 'Đã nạp Google OAuth client cho đồng bộ Google Drive.',
  );
}
