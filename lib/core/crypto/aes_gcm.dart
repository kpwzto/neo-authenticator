import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart' as pc;

final Random _rng = Random.secure();

/// Bytes from the OS CSPRNG.
Uint8List randomBytes(int length) {
  final out = Uint8List(length);
  for (var i = 0; i < length; i++) {
    out[i] = _rng.nextInt(256);
  }
  return out;
}

/// Thrown when the tag does not verify (wrong key / tampered data).
class AuthenticationFailed implements Exception {
  const AuthenticationFailed();
}

/// AES-256-GCM, 96-bit nonce, 128-bit tag appended to the ciphertext
/// (same layout as Rust `aes-gcm` and WebCrypto).
Uint8List aesGcmEncrypt(Uint8List key, Uint8List nonce, Uint8List plaintext) {
  _check(key, nonce);
  final cipher = pc.GCMBlockCipher(pc.AESEngine())
    ..init(true, pc.AEADParameters(pc.KeyParameter(key), 128, nonce, Uint8List(0)));
  return cipher.process(plaintext);
}

Uint8List aesGcmDecrypt(Uint8List key, Uint8List nonce, Uint8List ciphertext) {
  _check(key, nonce);
  if (ciphertext.length < 16) throw const AuthenticationFailed();
  final cipher = pc.GCMBlockCipher(pc.AESEngine())
    ..init(false, pc.AEADParameters(pc.KeyParameter(key), 128, nonce, Uint8List(0)));
  try {
    return cipher.process(ciphertext);
  } on pc.InvalidCipherTextException {
    throw const AuthenticationFailed();
  } on ArgumentError {
    throw const AuthenticationFailed();
  }
}

void _check(Uint8List key, Uint8List nonce) {
  if (key.length != 32) throw ArgumentError('AES-256 needs a 32-byte key');
  if (nonce.length != 12) throw ArgumentError('GCM nonce must be 12 bytes');
}

/// Overwrites key material in place.
void zeroize(Uint8List? bytes) {
  if (bytes == null) return;
  bytes.fillRange(0, bytes.length, 0);
}

/// Constant-time comparison.
bool bytesEqual(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff == 0;
}
