import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:url_launcher/url_launcher.dart';

import 'crypto/aes_gcm.dart';
import 'otp.dart' show AppError;
import 'sync.dart';
import '../l10n/l10n.dart';

/// Google Drive sync transport — port of `gdrive.rs`.
///
/// Sign-in follows Google's flow for installed apps: the system browser opens
/// the consent page, Google redirects to a loopback listener on 127.0.0.1, and
/// the code is exchanged with PKCE. Only the `drive.file` scope is requested,
/// so the app sees nothing in Drive except the file it created itself.
/// The file content is already encrypted with the sync password.

const _authUrl = 'https://accounts.google.com/o/oauth2/v2/auth';
const _tokenUrl = 'https://oauth2.googleapis.com/token';
const _revokeUrl = 'https://oauth2.googleapis.com/revoke';
const _filesUrl = 'https://www.googleapis.com/drive/v3/files';
const _uploadUrl = 'https://www.googleapis.com/upload/drive/v3/files';
const _aboutUrl = 'https://www.googleapis.com/drive/v3/about';
const _scope = 'https://www.googleapis.com/auth/drive.file';
const syncFileName = 'authenticator-sync.json';
const _loginTimeout = Duration(seconds: 300);
const _maxFile = 5000000;

String get _expired => tr('Phiên Google Drive đã hết hạn hoặc bị thu hồi. Hãy ngắt kết nối rồi kết nối lại.');

class DriveLink {
  const DriveLink({required this.refreshToken, required this.email});
  final String refreshToken;
  final String email;
}

class DriveRevision {
  const DriveRevision({required this.id, this.modifiedTime, this.size});
  final String id;
  final String? modifiedTime;
  final String? size;
}

class _Credentials {
  const _Credentials(this.id, this.secret);
  final String id;
  final String? secret;
}

String? _pick(String runtime, String built) {
  final value = (Platform.environment[runtime] ?? built).trim();
  return value.isEmpty ? null : value;
}

/// Baked in at build time with `--dart-define` (see Makefile), or set at runtime
/// with the environment variables below.
_Credentials? _credentials() {
  final id = _pick('MERIDIAN_GOOGLE_CLIENT_ID', const String.fromEnvironment('MERIDIAN_GOOGLE_CLIENT_ID'));
  if (id == null) return null;
  final secret = _pick('MERIDIAN_GOOGLE_CLIENT_SECRET', const String.fromEnvironment('MERIDIAN_GOOGLE_CLIENT_SECRET'));
  return _Credentials(id, secret);
}

_Credentials _requireCredentials([String? testClientId]) {
  final creds = testClientId != null ? _Credentials(testClientId, null) : _credentials();
  if (creds == null) {
    throw AppError(tr('Bản dựng này chưa có Google OAuth client. Đặt tệp google-oauth.json rồi dựng lại ứng dụng.'));
  }
  return creds;
}

String _b64url(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');
String _randomToken(int length) => _b64url(randomBytes(length));
List<int> _digest(String value) => crypto.sha256.convert(utf8.encode(value)).bytes;

class _CachedToken {
  _CachedToken(this.refreshDigest, this.access, this.expires);
  final List<int> refreshDigest;
  final String access;
  final DateTime expires;
}

class DriveClient {
  DriveClient({http.Client? client, @visibleForTesting this.testClientId}) : _http = client ?? http.Client();

  final http.Client _http;

  /// Stands in for the OAuth client baked into the build.
  final String? testClientId;
  _CachedToken? _token;
  Completer<void>? _loginCancel;

  static const _headers = {'User-Agent': 'Authenticator/1.0'};
  static const _timeout = Duration(seconds: 30);

  bool get configured => testClientId != null || _credentials() != null;

  String? _cached(String refresh) {
    final token = _token;
    if (token == null) return null;
    if (bytesEqual(token.refreshDigest, _digest(refresh)) &&
        token.expires.isAfter(DateTime.now().add(const Duration(seconds: 60)))) {
      return token.access;
    }
    return null;
  }

  void _remember(String refresh, String access, int expiresIn) {
    _token = _CachedToken(
      _digest(refresh),
      access,
      DateTime.now().add(Duration(seconds: expiresIn < 60 ? 60 : expiresIn)),
    );
  }

  void _forget() => _token = null;

  Future<http.Response> _send(Future<http.Response> Function() request) async {
    try {
      return await request().timeout(_timeout);
    } catch (_) {
      throw AppError(tr('Không kết nối được Google Drive. Kiểm tra mạng rồi thử lại.'));
    }
  }

  http.Response _ensureOk(http.Response response) {
    final status = response.statusCode;
    if (status >= 200 && status < 300) return response;
    final body = response.body;
    String? detail;
    try {
      final value = jsonDecode(body);
      if (value is Map) {
        final error = value['error'];
        if (error is Map && error['message'] is String) {
          detail = error['message'] as String;
        } else if (value['error_description'] is String) {
          detail = value['error_description'] as String;
        } else if (error is String) {
          detail = error;
        }
      }
    } catch (_) {}
    detail ??= response.reasonPhrase ?? tr('lỗi không rõ');
    if (status == 401 || body.contains('invalid_grant')) throw AppError(_expired);
    throw AppError(tr('Google Drive trả lỗi {0}: {1}', [status, detail]));
  }

  Map<String, Object?> _json(http.Response response, String error) {
    try {
      final value = jsonDecode(utf8.decode(response.bodyBytes));
      if (value is Map<String, Object?>) return value;
    } catch (_) {}
    throw AppError(error);
  }

  Future<String> _accessToken(String refresh) async {
    final cached = _cached(refresh);
    if (cached != null) return cached;
    if (refresh.trim().isEmpty) throw AppError(_expired);
    final creds = _requireCredentials(testClientId);
    final form = {
      'client_id': creds.id,
      'refresh_token': refresh,
      'grant_type': 'refresh_token',
      if (creds.secret != null) 'client_secret': creds.secret!,
    };
    final response = _ensureOk(await _send(() => _http.post(Uri.parse(_tokenUrl), headers: _headers, body: form)));
    final token = _json(response, tr('Phản hồi đăng nhập Google không hợp lệ.'));
    final access = token['access_token'];
    if (access is! String) throw AppError(tr('Phản hồi đăng nhập Google không hợp lệ.'));
    _remember(refresh, access, (token['expires_in'] as num?)?.toInt() ?? 3600);
    return access;
  }

  Map<String, String> _auth(String access) => {..._headers, 'Authorization': 'Bearer $access'};

  Future<String?> _findFile(String access) async {
    final uri = Uri.parse(_filesUrl).replace(
      queryParameters: {
        'q': "name = '$syncFileName' and trashed = false",
        'spaces': 'drive',
        'fields': 'files(id)',
        'orderBy': 'modifiedTime desc',
        'pageSize': '1',
      },
    );
    final response = _ensureOk(await _send(() => _http.get(uri, headers: _auth(access))));
    final list = _json(response, tr('Danh sách tệp Google Drive không hợp lệ.'));
    final files = list['files'];
    if (files is! List) throw AppError(tr('Danh sách tệp Google Drive không hợp lệ.'));
    if (files.isEmpty) return null;
    final id = (files.first as Map)['id'];
    if (id is! String) throw AppError(tr('Danh sách tệp Google Drive không hợp lệ.'));
    return id;
  }

  /// Path segments are percent-encoded, so an id can never escape its segment.
  static Uri fileUrl(String base, List<String> segments, [Map<String, String>? query]) {
    final uri = Uri.parse(base);
    return uri.replace(pathSegments: [...uri.pathSegments, ...segments], queryParameters: query);
  }

  Future<String> _downloadText(String access, Uri url) async {
    final response = _ensureOk(
      await _send(
        () => _http.get(url.replace(queryParameters: {...url.queryParameters, 'alt': 'media'}), headers: _auth(access)),
      ),
    );
    final bytes = response.bodyBytes;
    if (bytes.length > _maxFile) throw AppError(tr('Tệp đồng bộ trên Google Drive quá lớn.'));
    try {
      return utf8.decode(bytes);
    } catch (_) {
      throw AppError(tr('Tệp đồng bộ trên Google Drive bị hỏng.'));
    }
  }

  /// Retries once with a fresh access token when the cached one was rejected.
  Future<T> _withToken<T>(String refresh, Future<T> Function(String access) op) async {
    final hadCache = _cached(refresh) != null;
    final access = await _accessToken(refresh);
    try {
      return await op(access);
    } on AppError catch (error) {
      if (error.message == _expired && hadCache) {
        _forget();
        return op(await _accessToken(refresh));
      }
      rethrow;
    }
  }

  // --- OAuth loopback ----------------------------------------------------------

  static String get _pageOk => tr('Đã kết nối Google Drive. Bạn có thể đóng thẻ này và quay lại Neo Authenticator.');
  static String get _pageDenied => tr('Chưa cấp quyền Google Drive. Bạn có thể đóng thẻ này.');

  static Future<void> _respond(HttpRequest request, int status, String message) async {
    final body =
        '<!doctype html><html lang="vi"><meta charset="utf-8"><title>Neo Authenticator</title>'
        '<body style="font-family:system-ui,sans-serif;display:grid;place-items:center;height:90vh;margin:0;'
        'background:#05030d;color:#e9fbff">'
        '<p style="font-size:18px;max-width:28em;text-align:center;text-shadow:0 0 12px #00f0ff">'
        '${const HtmlEscape().convert(message)}</p></body></html>';
    final response = request.response
      ..statusCode = status
      ..headers.contentType = ContentType.html
      ..headers.set('Connection', 'close')
      ..write(body);
    try {
      await response.close();
    } catch (_) {}
  }

  /// Waits until Google redirects back with a code, the user cancels, or the timeout passes.
  static Future<String> waitForCode(HttpServer server, String expectedState, Future<void> cancelled) {
    final result = Completer<String>();
    void finish(Object outcome) {
      if (result.isCompleted) return;
      if (outcome is String) {
        result.complete(outcome);
      } else {
        result.completeError(outcome);
      }
    }

    final timer = Timer(_loginTimeout, () => finish(AppError(tr('Hết thời gian chờ đăng nhập Google. Hãy thử lại.'))));
    cancelled.then((_) => finish(AppError(tr('Đã hủy đăng nhập Google.'))));

    server.listen((request) async {
      if (result.isCompleted) {
        await _respond(request, 404, '');
        return;
      }
      if (request.method != 'GET') {
        await _respond(request, 404, '');
        return;
      }
      final params = request.uri.queryParameters;
      if (params['state'] != expectedState) {
        // Favicon requests and stray hits: ignore and keep waiting.
        await _respond(request, 404, '');
        return;
      }
      final error = params['error'];
      if (error != null) {
        await _respond(request, 200, _pageDenied);
        finish(
          AppError(
            error == 'access_denied'
                ? tr('Bạn chưa cấp quyền truy cập Google Drive.')
                : tr('Google từ chối đăng nhập: {0}', [error]),
          ),
        );
        return;
      }
      final code = params['code'];
      if (code != null) {
        await _respond(request, 200, _pageOk);
        finish(code);
        return;
      }
      await _respond(request, 400, _pageDenied);
    }, onError: (_) => finish(AppError(tr('Không nhận được phản hồi đăng nhập.'))));

    return result.future.whenComplete(() {
      timer.cancel();
      server.close(force: true);
    });
  }

  Future<String> _fetchEmail(String access) async {
    try {
      final uri = Uri.parse(_aboutUrl).replace(queryParameters: {'fields': 'user(emailAddress,displayName)'});
      final response = await _http.get(uri, headers: _auth(access)).timeout(_timeout);
      final user = (jsonDecode(response.body) as Map)['user'] as Map?;
      return (user?['emailAddress'] ?? user?['displayName'] ?? '') as String;
    } catch (_) {
      return '';
    }
  }

  /// Opens the browser for Google sign-in and resolves once the user grants access.
  Future<DriveLink> connect() async {
    final creds = _requireCredentials(testClientId);
    HttpServer server;
    try {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    } catch (_) {
      throw AppError(tr('Không mở được cổng nhận phản hồi đăng nhập.'));
    }
    final redirect = 'http://127.0.0.1:${server.port}';
    final verifier = _randomToken(48);
    final challenge = _b64url(crypto.sha256.convert(ascii.encode(verifier)).bytes);
    final csrf = _randomToken(18);

    final auth = Uri.parse(_authUrl).replace(
      queryParameters: {
        'client_id': creds.id,
        'redirect_uri': redirect,
        'response_type': 'code',
        'scope': _scope,
        'code_challenge': challenge,
        'code_challenge_method': 'S256',
        'state': csrf,
        'access_type': 'offline',
        'prompt': 'consent',
      },
    );

    final cancel = Completer<void>();
    final previous = _loginCancel;
    _loginCancel = cancel;
    if (previous != null && !previous.isCompleted) previous.complete();

    final codeFuture = waitForCode(server, csrf, cancel.future);
    // Phones: an in-app Safari / Custom Tab, so the app (and its loopback listener)
    // stays alive while the user signs in. Desktop: the system browser.
    final mobile = Platform.isIOS || Platform.isAndroid;
    var opened = false;
    try {
      opened = await launchUrl(auth, mode: mobile ? LaunchMode.inAppBrowserView : LaunchMode.externalApplication);
    } catch (_) {}
    if (!opened) {
      if (!cancel.isCompleted) cancel.complete();
      unawaited(codeFuture.catchError((_) => ''));
      throw AppError(tr('Không mở được trình duyệt để đăng nhập Google.'));
    }
    String code;
    try {
      code = await codeFuture;
    } finally {
      if (Platform.isIOS) {
        try {
          await closeInAppWebView();
        } catch (_) {}
      }
    }

    final form = {
      'client_id': creds.id,
      'code': code,
      'code_verifier': verifier,
      'redirect_uri': redirect,
      'grant_type': 'authorization_code',
      if (creds.secret != null) 'client_secret': creds.secret!,
    };
    final response = _ensureOk(await _send(() => _http.post(Uri.parse(_tokenUrl), headers: _headers, body: form)));
    final token = _json(response, tr('Phản hồi đăng nhập Google không hợp lệ.'));
    final access = token['access_token'];
    if (access is! String) throw AppError(tr('Phản hồi đăng nhập Google không hợp lệ.'));
    final refresh = token['refresh_token'];
    if (refresh is! String) {
      throw AppError(tr('Google không cấp quyền dùng lâu dài. Hãy thử kết nối lại.'));
    }
    _remember(refresh, access, (token['expires_in'] as num?)?.toInt() ?? 3600);
    final email = await _fetchEmail(access);
    return DriveLink(refreshToken: refresh, email: email);
  }

  void cancelLogin() {
    final flag = _loginCancel;
    _loginCancel = null;
    if (flag != null && !flag.isCompleted) flag.complete();
  }

  Future<String?> read(String refreshToken) => _withToken(refreshToken, (access) async {
    final id = await _findFile(access);
    if (id == null) return null;
    return _downloadText(access, fileUrl(_filesUrl, [id]));
  });

  /// Versions of the sync file that Drive still keeps, newest first.
  Future<List<DriveRevision>> revisions(String refreshToken) => _withToken(refreshToken, (access) async {
    final id = await _findFile(access);
    if (id == null) return <DriveRevision>[];
    final all = <DriveRevision>[];
    String? page;
    while (true) {
      final url = fileUrl(
        _filesUrl,
        [id, 'revisions'],
        {
          'fields': 'nextPageToken,revisions(id,modifiedTime,size)',
          'pageSize': '200',
          if (page != null) 'pageToken': page,
        },
      );
      final response = _ensureOk(await _send(() => _http.get(url, headers: _auth(access))));
      final list = _json(response, tr('Danh sách phiên bản trên Google Drive không hợp lệ.'));
      final items = list['revisions'] ?? const [];
      if (items is! List) throw AppError(tr('Danh sách phiên bản trên Google Drive không hợp lệ.'));
      for (final item in items) {
        if (item is Map && item['id'] is String) {
          all.add(
            DriveRevision(
              id: item['id'] as String,
              modifiedTime: item['modifiedTime'] as String?,
              size: item['size'] as String?,
            ),
          );
        }
      }
      final next = list['nextPageToken'];
      if (next is String && all.length < 2000) {
        page = next;
      } else {
        break;
      }
    }
    return all.reversed.toList();
  });

  Future<String> readRevision(String refreshToken, String revisionId) async {
    if (revisionId.trim().isEmpty || revisionId.length > 200) throw AppError(tr('Phiên bản không hợp lệ.'));
    return _withToken(refreshToken, (access) async {
      final id = await _findFile(access);
      if (id == null) throw AppError(tr('Không còn tệp đồng bộ trên Google Drive.'));
      return _downloadText(access, fileUrl(_filesUrl, [id, 'revisions', revisionId]));
    });
  }

  Future<void> write(String refreshToken, String contents) async {
    if (contents.length > _maxFile) throw AppError(tr('Dữ liệu đồng bộ quá lớn.'));
    await _withToken(refreshToken, (access) async {
      final id = await _findFile(access);
      http.Response response;
      if (id != null) {
        final url = fileUrl(_uploadUrl, [id], {'uploadType': 'media'});
        response = await _send(
          () => _http.patch(
            url,
            headers: {..._auth(access), 'Content-Type': 'application/json'},
            body: utf8.encode(contents),
          ),
        );
      } else {
        final boundary = 'meridian-${_randomToken(12)}';
        final metadata = jsonEncode({'name': syncFileName, 'mimeType': 'application/json'});
        final body =
            '--$boundary\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n$metadata\r\n'
            '--$boundary\r\nContent-Type: application/json\r\n\r\n$contents\r\n--$boundary--\r\n';
        final url = Uri.parse(_uploadUrl).replace(queryParameters: {'uploadType': 'multipart', 'fields': 'id'});
        response = await _send(
          () => _http.post(
            url,
            headers: {..._auth(access), 'Content-Type': 'multipart/related; boundary=$boundary'},
            body: Uint8List.fromList(utf8.encode(body)),
          ),
        );
      }
      _ensureOk(response);
    });
  }

  /// Deletes the sync file for good, and with it every version Drive kept.
  /// Duplicates left by an older race are removed too. Returns how many went.
  Future<int> deleteSyncFiles(String refreshToken) => _withToken(refreshToken, (access) async {
    var removed = 0;
    for (var i = 0; i < 20; i++) {
      final id = await _findFile(access);
      if (id == null) break;
      final response = await _send(() => _http.delete(fileUrl(_filesUrl, [id]), headers: _auth(access)));
      // Already gone (another machine got there first) counts as done.
      if (response.statusCode != 404) _ensureOk(response);
      removed++;
    }
    return removed;
  });

  Future<void> disconnect(String refreshToken) async {
    _forget();
    if (refreshToken.trim().isEmpty) return;
    // Best effort: the link is dropped locally even if Google cannot be reached.
    try {
      await _http.post(Uri.parse(_revokeUrl), headers: _headers, body: {'token': refreshToken}).timeout(_timeout);
    } catch (_) {}
  }

  SyncTransport transport(String refreshToken) => _DriveTransport(this, refreshToken);
}

class _DriveTransport implements SyncTransport {
  _DriveTransport(this.client, this.refreshToken);
  final DriveClient client;
  final String refreshToken;

  @override
  Future<String?> read() => client.read(refreshToken);

  @override
  Future<void> write(String contents) => client.write(refreshToken, contents);
}
