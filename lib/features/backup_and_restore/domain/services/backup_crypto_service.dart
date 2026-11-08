import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/error/failures.dart';

/// Authenticated Encryption Envelope for BizFlow SQLite Backups.
///
/// Binary layout:
/// - Bytes 0..13 (14 bytes): ASCII Magic `"BIZFLOW_ENC_V1"`
/// - Bytes 14..17 (4 bytes, big-endian uint32): JSON Header length `H`
/// - Bytes 18..(18 + H): UTF-8 JSON Header (authenticated via AES-GCM AAD)
/// - Next 16 bytes: AES-GCM 128-bit Authentication Tag (MAC)
/// - Remaining bytes: AES-256-GCM Ciphertext
///
/// CRITICAL SECURITY INVARIANT:
/// Neither the user passphrase nor the derived 256-bit key is ever stored in
/// the header, payload, database, or uploaded to Google Drive.
class BackupCryptoService {
  static const String magicHeader = 'BIZFLOW_ENC_V1';
  static const String algorithmLabel = 'AES-256-GCM/PBKDF2-HMAC-SHA256';
  static const int minPassphraseLength = 8;

  final int pbkdf2Iterations;

  const BackupCryptoService({this.pbkdf2Iterations = 25000});

  /// Computes a lowercase hexadecimal SHA-256 digest of [bytes].
  Future<String> computeSha256Hex(List<int> bytes) async {
    final hash = await Sha256().hash(bytes);
    final buffer = StringBuffer();
    for (final b in hash.bytes) {
      buffer.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  /// Checks whether [fileBytes] begins with the `BIZFLOW_ENC_V1` magic header.
  bool isEncryptedBackupBytes(List<int> fileBytes) {
    final magicBytes = ascii.encode(magicHeader);
    if (fileBytes.length < magicBytes.length + 4 + 16) {
      return false;
    }
    for (var i = 0; i < magicBytes.length; i++) {
      if (fileBytes[i] != magicBytes[i]) {
        return false;
      }
    }
    return true;
  }

  /// Checks whether [fileBytes] begins with the standard 16-byte SQLite 3 file header
  /// (`"SQLite format 3\x00"`).
  bool hasValidSqlite3Header(List<int> fileBytes) {
    const sqliteHeader = 'SQLite format 3\x00';
    final headerBytes = ascii.encode(sqliteHeader);
    if (fileBytes.length < headerBytes.length) {
      return false;
    }
    for (var i = 0; i < headerBytes.length; i++) {
      if (fileBytes[i] != headerBytes[i]) {
        return false;
      }
    }
    return true;
  }

  Uint8List _randomBytes(int length) {
    final rng = Random.secure();
    final out = Uint8List(length);
    for (var i = 0; i < length; i++) {
      out[i] = rng.nextInt(256);
    }
    return out;
  }

  Future<SecretKey> _deriveKey({
    required String passphrase,
    required List<int> salt,
    required int iterations,
  }) async {
    final pbkdf2 = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: iterations,
      bits: 256,
    );
    return pbkdf2.deriveKeyFromPassword(
      password: passphrase,
      nonce: salt,
    );
  }

  /// Encrypts [plaintextSqliteBytes] using AES-256-GCM and a PBKDF2-derived key.
  Future<Either<Failure, Uint8List>> encryptSqliteBackup({
    required Uint8List plaintextSqliteBytes,
    required String passphrase,
    required String companyId,
    required int schemaVersion,
  }) async {
    final trimmedPass = passphrase.trim();
    if (trimmedPass.length < minPassphraseLength) {
      return const Left(
        ValidationFailure(
          code: 'ERR_WEAK_BACKUP_PASSPHRASE',
          messageAr:
              'كلمة مرور تشفير النسخة الاحتياطية يجب ألا تقل عن 8 خانات.',
          messageEn:
              'Backup encryption passphrase must be at least 8 characters.',
        ),
      );
    }

    try {
      final salt = _randomBytes(16);
      final nonce = _randomBytes(12);
      final plaintextSha256 = await computeSha256Hex(plaintextSqliteBytes);

      final headerMap = <String, Object>{
        'v': 1,
        'alg': algorithmLabel,
        'iter': pbkdf2Iterations,
        'salt': base64Encode(salt),
        'nonce': base64Encode(nonce),
        'plaintextSha256': plaintextSha256,
        'companyId': companyId,
        'schemaVersion': schemaVersion,
        'createdAt': DateTime.now().millisecondsSinceEpoch,
      };
      final headerBytes = utf8.encode(jsonEncode(headerMap));

      final secretKey = await _deriveKey(
        passphrase: trimmedPass,
        salt: salt,
        iterations: pbkdf2Iterations,
      );

      final cipher = AesGcm.with256bits();
      final secretBox = await cipher.encrypt(
        plaintextSqliteBytes,
        secretKey: secretKey,
        nonce: nonce,
        aad: headerBytes,
      );

      final magicBytes = ascii.encode(magicHeader);
      final macBytes = secretBox.mac.bytes;
      final cipherBytes = secretBox.cipherText;

      final totalLen =
          magicBytes.length + 4 + headerBytes.length + 16 + cipherBytes.length;
      final out = Uint8List(totalLen);
      var offset = 0;

      out.setRange(offset, offset + magicBytes.length, magicBytes);
      offset += magicBytes.length;

      final byteData = ByteData.sublistView(out, offset, offset + 4);
      byteData.setUint32(0, headerBytes.length, Endian.big);
      offset += 4;

      out.setRange(offset, offset + headerBytes.length, headerBytes);
      offset += headerBytes.length;

      out.setRange(offset, offset + 16, macBytes);
      offset += 16;

      out.setRange(offset, offset + cipherBytes.length, cipherBytes);
      return Right(out);
    } catch (e) {
      return Left(
        ValidationFailure(
          code: 'ERR_BACKUP_ENCRYPTION_FAILED',
          messageAr: 'تعذر تشفير ملف النسخة الاحتياطية: $e',
          messageEn: 'Failed to encrypt backup file: $e',
        ),
      );
    }
  }

  /// Decrypts an encrypted backup envelope and verifies both the AES-GCM tag
  /// and the inner SHA-256 checksum of the SQLite payload.
  Future<Either<Failure, Uint8List>> decryptSqliteBackup({
    required Uint8List encryptedEnvelopeBytes,
    required String? passphrase,
  }) async {
    if (!isEncryptedBackupBytes(encryptedEnvelopeBytes)) {
      return const Left(
        ValidationFailure(
          code: 'ERR_INVALID_ENCRYPTED_HEADER',
          messageAr: 'الملف لا يحتوي على ترويسة تشفير BizFlow صالحة.',
          messageEn: 'File does not contain a valid BizFlow encryption header.',
        ),
      );
    }

    if (passphrase == null || passphrase.trim().isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_MISSING_DECRYPTION_PASSPHRASE',
          messageAr:
              'هذه النسخة الاحتياطية مشفرة؛ يرجى إدخال كلمة مرور فك التشفير.',
          messageEn:
              'This backup file is encrypted; please provide the decryption passphrase.',
        ),
      );
    }

    try {
      final magicLen = ascii.encode(magicHeader).length;
      final headerLen = ByteData.sublistView(
        encryptedEnvelopeBytes,
        magicLen,
        magicLen + 4,
      ).getUint32(0, Endian.big);

      final headerStart = magicLen + 4;
      final headerEnd = headerStart + headerLen;
      if (headerLen <= 0 ||
          encryptedEnvelopeBytes.length < headerEnd + 16 + 16) {
        return const Left(
          ValidationFailure(
            code: 'ERR_CORRUPT_ENCRYPTED_ENVELOPE',
            messageAr: 'ملف النسخة الاحتياطية المشفرة تالف أو غير مكتمل.',
            messageEn: 'Encrypted backup file envelope is truncated or corrupt.',
          ),
        );
      }

      final headerBytes = encryptedEnvelopeBytes.sublist(
        headerStart,
        headerEnd,
      );
      final macBytes = encryptedEnvelopeBytes.sublist(
        headerEnd,
        headerEnd + 16,
      );
      final cipherBytes = encryptedEnvelopeBytes.sublist(headerEnd + 16);

      final headerJson =
          jsonDecode(utf8.decode(headerBytes)) as Map<String, dynamic>;
      final salt = base64Decode(headerJson['salt'] as String);
      final nonce = base64Decode(headerJson['nonce'] as String);
      final iterations = (headerJson['iter'] as num).toInt();
      final expectedPlaintextSha256 =
          headerJson['plaintextSha256'] as String? ?? '';

      final secretKey = await _deriveKey(
        passphrase: passphrase.trim(),
        salt: salt,
        iterations: iterations,
      );

      final cipher = AesGcm.with256bits();
      final secretBox = SecretBox(
        cipherBytes,
        nonce: nonce,
        mac: Mac(macBytes),
      );

      final decryptedBytes = await cipher.decrypt(
        secretBox,
        secretKey: secretKey,
        aad: headerBytes,
      );

      final actualSha256 = await computeSha256Hex(decryptedBytes);
      if (expectedPlaintextSha256.isNotEmpty &&
          actualSha256 != expectedPlaintextSha256) {
        return const Left(
          ValidationFailure(
            code: 'ERR_PLAINTEXT_CHECKSUM_MISMATCH',
            messageAr:
                'فشل التحقق من البصمة الرقمية SHA-256 بعد فك التشفير؛ الملف تالف.',
            messageEn: 'Plaintext SHA-256 checksum mismatch after decryption.',
          ),
        );
      }

      return Right(Uint8List.fromList(decryptedBytes));
    } on SecretBoxAuthenticationError {
      return const Left(
        ValidationFailure(
          code: 'ERR_BACKUP_DECRYPTION_AUTH_FAILED',
          messageAr:
              'فشل فك تشفير النسخة الاحتياطية: كلمة المرور غير صحيحة أو تم العبث بالملف.',
          messageEn:
              'Backup decryption failed: wrong passphrase or tampered ciphertext.',
        ),
      );
    } catch (e) {
      return Left(
        ValidationFailure(
          code: 'ERR_CORRUPT_ENCRYPTED_BACKUP',
          messageAr: 'تعذر قراءة أو فك تشفير ملف النسخة الاحتياطية: $e',
          messageEn: 'Failed to parse or decrypt backup file: $e',
        ),
      );
    }
  }
}
