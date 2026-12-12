import 'migration.dart';
import 'models.dart';
import 'otp.dart';
import '../l10n/l10n.dart';

/// Reads an otpauth link (one or more), a Google Authenticator export, or a bare Base32 secret.
List<AccountDraft> parsePayload(String raw) {
  final text = raw.trim();
  if (text.isEmpty) throw AppError(tr('Chưa có dữ liệu.'));

  if (text.startsWith('otpauth-migration://')) {
    final drafts = [
      for (final item in parseMigrationUri(text))
        AccountDraft(
          issuer: item.issuer.trim(),
          label: item.name.trim().isEmpty ? tr('tài khoản') : item.name.trim(),
          secret: assertSecret(toBase32(item.secret)),
          algorithm: item.algorithm,
          digits: item.digits,
          period: item.period,
          type: item.type,
          counter: item.type == OtpType.hotp ? item.counter : null,
        ),
    ];
    if (drafts.isEmpty) throw AppError(tr('Không có tài khoản trong mã này.'));
    return drafts;
  }

  final uris = text.split(RegExp(r'\s+')).where((part) => part.startsWith('otpauth://')).toList();
  if (uris.isNotEmpty) return [for (final uri in uris) draftFromOtpauth(uri)];

  final compact = text.replaceAll(RegExp(r'[\s-]'), '');
  if (RegExp(r'^[A-Za-z2-7]+=*$').hasMatch(compact) && compact.replaceAll(RegExp(r'=+$'), '').length >= 8) {
    return [AccountDraft(issuer: '', label: '', secret: assertSecret(compact))];
  }

  throw AppError(tr('Không nhận ra liên kết otpauth hoặc mã xuất từ Google Authenticator.'));
}
