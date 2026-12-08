import 'package:flutter_test/flutter_test.dart';

import 'package:bizflow/core/security/password_hasher.dart';
import 'package:bizflow/features/pos_and_sales/domain/services/return_allocation.dart';

/// Cross-checks the two things the app and the backend had to agree on:
/// the password hashing scheme, and exact refund allocation on partial returns.
void main() {
  const saltHex = '00112233445566778899aabbccddeeff';
  const password = 'BizFlow#2026';

  // Produced by Python's hashlib.pbkdf2_hmac on the same inputs; see
  // backend/tests/test_sprint14_password_and_licensing.py which asserts the
  // same three constants. If either side drifts, one of the two tests fails.
  const canonicalHash =
      '3455aa64677c51e0f132c2bf2db775ab50cb31cad7c719a3f4dfae4fd2ba8d6f';
  const legacyAppHash =
      '7fb4dd75251ff46c3a05c0d8cf16a4d1f3c7ac75f1c07822d5488b68c7438235';
  const legacyBackendHash =
      'a7339c30f66596df2f598cefdcfc874c5035d9223ce4a8f4b0b97a1c6be42137';

  group('Password hashing — canonical scheme', () {
    test('produces the same hash as the Python backend for the same input',
        () async {
      const hasher = PasswordHasher();
      final hash = await hasher.hashSecret(
        plaintext: password,
        saltHex: saltHex,
      );
      expect(hash, canonicalHash);
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('verifies a canonical hash', () async {
      const hasher = PasswordHasher();
      final result = await hasher.verifyWithUpgrade(
        candidatePlaintext: password,
        storedHashHex: canonicalHash,
        storedSaltHex: saltHex,
      );
      expect(result.isValid, isTrue);
      expect(result.needsRehash, isFalse);
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('rejects a wrong password', () async {
      const hasher = PasswordHasher();
      final result = await hasher.verifyWithUpgrade(
        candidatePlaintext: 'BizFlow#2027',
        storedHashHex: canonicalHash,
        storedSaltHex: saltHex,
      );
      expect(result.isValid, isFalse);
      expect(result.needsRehash, isFalse);
    }, timeout: const Timeout(Duration(minutes: 2)));
  });

  group('Password hashing — legacy rows still log in and get upgraded', () {
    test('old app hash (salt as text, 120k) verifies and asks for a rehash',
        () async {
      const hasher = PasswordHasher();
      final result = await hasher.verifyWithUpgrade(
        candidatePlaintext: password,
        storedHashHex: legacyAppHash,
        storedSaltHex: saltHex,
      );
      expect(result.isValid, isTrue);
      expect(result.needsRehash, isTrue);
      expect(result.upgradedHashHex, canonicalHash);
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('old backend hash (raw salt, 100k) verifies and asks for a rehash',
        () async {
      const hasher = PasswordHasher();
      final result = await hasher.verifyWithUpgrade(
        candidatePlaintext: password,
        storedHashHex: legacyBackendHash,
        storedSaltHex: saltHex,
      );
      expect(result.isValid, isTrue);
      expect(result.needsRehash, isTrue);
      expect(result.upgradedHashHex, canonicalHash);
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('a malformed stored salt cannot throw at login', () async {
      const hasher = PasswordHasher(iterations: 1000);
      final result = await hasher.verifyWithUpgrade(
        candidatePlaintext: password,
        storedHashHex: 'deadbeef',
        storedSaltHex: 'not-hex-at-all',
      );
      expect(result.isValid, isFalse);
    });

    test('custom iterations round-trip (used by the test suite)', () async {
      const hasher = PasswordHasher(iterations: 1000);
      final hash = await hasher.hashSecret(
        plaintext: password,
        saltHex: saltHex,
      );
      expect(
        await hasher.verifySecret(
          candidatePlaintext: password,
          storedHashHex: hash,
          storedSaltHex: saltHex,
        ),
        isTrue,
      );
    });
  });

  group('Partial returns — refunds add up to what was charged', () {
    const unitQty = 10000; // one unit at the app's ×1e4 scaling
    const threeUnits = 3 * unitQty;

    test('a 100-minor line returned one unit at a time refunds 100', () {
      var refunded = 0;
      for (var i = 0; i < 3; i++) {
        refunded += ReturnAllocation.amountForStep(
          totalMinor: 100,
          originalQtyScaled: threeUnits,
          alreadyReturnedScaled: i * unitQty,
          newlyReturnedScaled: unitQty,
        );
      }
      expect(refunded, 100);
    });

    test('the same line returned all at once refunds the whole amount', () {
      expect(
        ReturnAllocation.amountForStep(
          totalMinor: 100,
          originalQtyScaled: threeUnits,
          alreadyReturnedScaled: 0,
          newlyReturnedScaled: threeUnits,
        ),
        100,
      );
    });

    test('tax and discount components also reconcile to the cent', () {
      // gross 100, discount 10, tax 14 on three units
      var gross = 0, disc = 0, tax = 0;
      for (var i = 0; i < 3; i++) {
        final already = i * unitQty;
        gross += ReturnAllocation.amountForStep(
          totalMinor: 100,
          originalQtyScaled: threeUnits,
          alreadyReturnedScaled: already,
          newlyReturnedScaled: unitQty,
        );
        disc += ReturnAllocation.amountForStep(
          totalMinor: 10,
          originalQtyScaled: threeUnits,
          alreadyReturnedScaled: already,
          newlyReturnedScaled: unitQty,
        );
        tax += ReturnAllocation.amountForStep(
          totalMinor: 14,
          originalQtyScaled: threeUnits,
          alreadyReturnedScaled: already,
          newlyReturnedScaled: unitQty,
        );
      }
      expect(gross, 100);
      expect(disc, 10);
      expect(tax, 14);
    });

    test('a negative line amount (discount) is refunded exactly too', () {
      var refunded = 0;
      for (var i = 0; i < 3; i++) {
        refunded += ReturnAllocation.amountForStep(
          totalMinor: -100,
          originalQtyScaled: threeUnits,
          alreadyReturnedScaled: i * unitQty,
          newlyReturnedScaled: unitQty,
        );
      }
      expect(refunded, -100);
    });

    test('a partial step never refunds more than the line is worth', () {
      final first = ReturnAllocation.amountForStep(
        totalMinor: 100,
        originalQtyScaled: threeUnits,
        alreadyReturnedScaled: 0,
        newlyReturnedScaled: unitQty,
      );
      expect(first, inInclusiveRange(33, 34));
    });

    test('zero quantity and zero-length lines are no-ops', () {
      expect(
        ReturnAllocation.amountForStep(
          totalMinor: 100,
          originalQtyScaled: threeUnits,
          alreadyReturnedScaled: 0,
          newlyReturnedScaled: 0,
        ),
        0,
      );
      expect(
        ReturnAllocation.amountForStep(
          totalMinor: 100,
          originalQtyScaled: 0,
          alreadyReturnedScaled: 0,
          newlyReturnedScaled: unitQty,
        ),
        0,
      );
    });
  });
}
