import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

/// Outcome of checking a password against a stored hash.
///
/// `needsRehash` is true when the stored hash was produced by one of the older
/// schemes. The caller (login) can then store [upgradedHashHex] to move the row
/// onto the canonical scheme without asking the user to change anything.
class PasswordVerification {
  final bool isValid;
  final bool needsRehash;
  final String? upgradedHashHex;

  const PasswordVerification({
    required this.isValid,
    this.needsRehash = false,
    this.upgradedHashHex,
  });
}

/// Cryptographic password and PIN hashing utility using PBKDF2-HMAC-SHA256.
/// Strictly enforces Architectural Rule: Passwords must never be stored in plaintext.
///
/// ## The canonical scheme (must match `backend/app/security.py`)
///
/// * PBKDF2-HMAC-SHA256, 256-bit derived key.
/// * Salt: the raw bytes of the hex salt string (`bytes.fromhex`), **not** the
///   UTF-8 bytes of the hex text.
/// * Iterations: [canonicalIterations] (210,000).
///
/// The salt-as-text variant is what this app used to do, and the backend used
/// raw bytes with 100,000 iterations. Same password, different hash, so a user
/// created in the app could not log in to the server. Both legacy variants are
/// still accepted on verification (see [verifyWithUpgrade]) and upgraded on the
/// next successful login, so no existing account is locked out.
class PasswordHasher {
  /// Iterations used for every new hash. Agreed with the backend.
  static const int canonicalIterations = 210000;

  /// Iterations the app used before the canonical scheme.
  static const int legacyAppIterations = 120000;

  /// Iterations the backend used before the canonical scheme.
  static const int legacyBackendIterations = 100000;

  static const int canonicalBits = 256;

  final int iterations;
  final int bits;
  final Random? _secureRandom;

  const PasswordHasher({
    this.iterations = canonicalIterations,
    this.bits = canonicalBits,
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

  /// Derives the canonical PBKDF2-HMAC-SHA256 hex digest for [plaintext].
  Future<String> hashSecret({
    required String plaintext,
    required String saltHex,
  }) {
    return _derive(
      plaintext: plaintext,
      saltHex: saltHex,
      iterations: iterations,
      saltAsRawBytes: true,
    );
  }

  /// Constant-time comparison between a candidate plaintext secret and a stored hash.
  ///
  /// Accepts the canonical scheme and both legacy schemes.
  Future<bool> verifySecret({
    required String candidatePlaintext,
    required String storedHashHex,
    required String storedSaltHex,
  }) async {
    final result = await verifyWithUpgrade(
      candidatePlaintext: candidatePlaintext,
      storedHashHex: storedHashHex,
      storedSaltHex: storedSaltHex,
    );
    return result.isValid;
  }

  /// Same check as [verifySecret], plus whether the stored row should be
  /// rehashed and the value to store if so.
  Future<PasswordVerification> verifyWithUpgrade({
    required String candidatePlaintext,
    required String storedHashHex,
    required String storedSaltHex,
  }) async {
    if (candidatePlaintext.isEmpty ||
        storedHashHex.isEmpty ||
        storedSaltHex.isEmpty) {
      return const PasswordVerification(isValid: false);
    }

    // 1. Canonical scheme.
    final canonical = await _derive(
      plaintext: candidatePlaintext,
      saltHex: storedSaltHex,
      iterations: iterations,
      saltAsRawBytes: true,
    );
    if (_constantTimeEquals(canonical, storedHashHex)) {
      // A custom-iteration hasher (tests) is not asked to migrate itself.
      final needsRehash = iterations != canonicalIterations;
      return PasswordVerification(
        isValid: true,
        needsRehash: needsRehash,
        upgradedHashHex: needsRehash ? await hashSecret(plaintext: candidatePlaintext, saltHex: storedSaltHex) : null,
      );
    }

    // 2. Legacy app scheme: salt hex as UTF-8 text, 120k iterations.
    final legacyApp = await _derive(
      plaintext: candidatePlaintext,
      saltHex: storedSaltHex,
      iterations: legacyAppIterations,
      saltAsRawBytes: false,
    );
    if (_constantTimeEquals(legacyApp, storedHashHex)) {
      return PasswordVerification(
        isValid: true,
        needsRehash: true,
        upgradedHashHex: await hashSecret(
          plaintext: candidatePlaintext,
          saltHex: storedSaltHex,
        ),
      );
    }

    // 3. Legacy backend scheme: raw salt bytes, 100k iterations.
    final legacyBackend = await _derive(
      plaintext: candidatePlaintext,
      saltHex: storedSaltHex,
      iterations: legacyBackendIterations,
      saltAsRawBytes: true,
    );
    if (_constantTimeEquals(legacyBackend, storedHashHex)) {
      return PasswordVerification(
        isValid: true,
        needsRehash: true,
        upgradedHashHex: await hashSecret(
          plaintext: candidatePlaintext,
          saltHex: storedSaltHex,
        ),
      );
    }

    return const PasswordVerification(isValid: false);
  }

  Future<String> _derive({
    required String plaintext,
    required String saltHex,
    required int iterations,
    required bool saltAsRawBytes,
  }) async {
    final pbkdf2 = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: iterations,
      bits: bits,
    );
    final secretKey = await pbkdf2.deriveKey(
      secretKey: SecretKey(utf8.encode(plaintext)),
      nonce: _saltBytes(saltHex, asRawBytes: saltAsRawBytes),
    );
    final keyBytes = await secretKey.extractBytes();
    return keyBytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  /// Raw salt bytes when the salt is valid hex; falls back to the UTF-8 bytes
  /// of the string so a malformed stored salt can never throw at login time.
  List<int> _saltBytes(String saltHex, {required bool asRawBytes}) {
    if (!asRawBytes) return utf8.encode(saltHex);
    final clean = saltHex.trim();
    if (clean.isEmpty || clean.length.isOdd) return utf8.encode(saltHex);
    try {
      return [
        for (var i = 0; i < clean.length; i += 2)
          int.parse(clean.substring(i, i + 2), radix: 16),
      ];
    } on FormatException {
      return utf8.encode(saltHex);
    }
  }

  bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }
}
