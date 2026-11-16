import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

/// Cryptographic password and PIN hashing utility using PBKDF2-HMAC-SHA256.
/// Strictly enforces Architectural Rule: Passwords must never be stored in plaintext.
class PasswordHasher {
  final int iterations;
  final int bits;
  final Random? _secureRandom;

  const PasswordHasher({
    this.iterations = 120000,
    this.bits = 256,
    Random? secureRandom,
  }) : _secureRandom = secureRandom;

  /// Generates a 16-byte cryptographically random salt encoded as hexadecimal.
  String generateSalt({int lengthBytes = 16}) {
    final rng = _secureRandom ?? Random.secure();
    final bytes = List<int>.generate(
      lengthBytes,
      (_) => rng.nextInt(256),
    );
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  /// Derives a salted PBKDF2-HMAC-SHA256 hex digest from a plaintext secret.
  Future<String> hashSecret({
    required String plaintext,
    required String saltHex,
  }) async {
    final pbkdf2 = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: iterations,
      bits: bits,
    );
    final secretKey = await pbkdf2.deriveKey(
      secretKey: SecretKey(utf8.encode(plaintext)),
      nonce: utf8.encode(saltHex),
    );
    final keyBytes = await secretKey.extractBytes();
    return keyBytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  /// Constant-time comparison between a candidate plaintext secret and a stored hash.
  Future<bool> verifySecret({
    required String candidatePlaintext,
    required String storedHashHex,
    required String storedSaltHex,
  }) async {
    if (candidatePlaintext.isEmpty ||
        storedHashHex.isEmpty ||
        storedSaltHex.isEmpty) {
      return false;
    }
    final computed = await hashSecret(
      plaintext: candidatePlaintext,
      saltHex: storedSaltHex,
    );
    if (computed.length != storedHashHex.length) {
      return false;
    }
    var diff = 0;
    for (var i = 0; i < computed.length; i++) {
      diff |= computed.codeUnitAt(i) ^ storedHashHex.codeUnitAt(i);
    }
    return diff == 0;
  }
}
