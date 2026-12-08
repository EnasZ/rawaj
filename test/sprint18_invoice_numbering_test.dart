import 'package:flutter_test/flutter_test.dart';

import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/features/pos_and_sales/domain/services/invoice_numbering.dart';
import 'package:bizflow/features/sync_and_backend/domain/services/sync_alignment_policy.dart';

void main() {
  group('DeviceInvoiceNumbering.format', () {
    test('formats prefix and padded sequence', () {
      expect(DeviceInvoiceNumbering.format('DEV01', 1), 'DEV01-000001');
      expect(DeviceInvoiceNumbering.format('DEV01', 42), 'DEV01-000042');
      expect(DeviceInvoiceNumbering.format('DEV01', 1234567), 'DEV01-1234567');
    });

    test('a non positive sequence still produces a valid number', () {
      expect(DeviceInvoiceNumbering.format('DEV01', 0), 'DEV01-000001');
      expect(DeviceInvoiceNumbering.format('DEV01', -5), 'DEV01-000001');
    });

    test('an unusable prefix falls back instead of producing a bare number', () {
      expect(DeviceInvoiceNumbering.format('', 7), 'INV-000007');
      expect(DeviceInvoiceNumbering.format('***', 7), 'INV-000007');
    });
  });

  group('DeviceInvoiceNumbering.normalizePrefix', () {
    test('trims, upper-cases and strips unsafe characters', () {
      expect(DeviceInvoiceNumbering.normalizePrefix(' dev 01 '), 'DEV01');
      expect(DeviceInvoiceNumbering.normalizePrefix('dev/01#'), 'DEV01');
      expect(DeviceInvoiceNumbering.normalizePrefix('a--b'), 'A-B');
    });

    test('returns null when nothing usable is left', () {
      expect(DeviceInvoiceNumbering.normalizePrefix(null), isNull);
      expect(DeviceInvoiceNumbering.normalizePrefix('   '), isNull);
      expect(DeviceInvoiceNumbering.normalizePrefix('###'), isNull);
    });

    test('truncates an over-long prefix', () {
      final long = 'A' * 40;
      final normalized = DeviceInvoiceNumbering.normalizePrefix(long);
      expect(normalized, isNotNull);
      expect(normalized!.length, DeviceInvoiceNumbering.maxPrefixLength);
    });
  });

  group('DeviceInvoiceNumbering.resolvePrefix', () {
    test('the device prefix assigned at registration wins', () {
      expect(
        DeviceInvoiceNumbering.resolvePrefix(
          devicePrefix: 'D7',
          branchPrefix: 'CAI',
        ),
        'D7',
      );
    });

    test('an unregistered device falls back to the branch prefix', () {
      expect(
        DeviceInvoiceNumbering.resolvePrefix(branchPrefix: 'CAI'),
        'CAI',
      );
    });

    test('with no prefix at all the fallback prefix is used', () {
      expect(DeviceInvoiceNumbering.resolvePrefix(), 'INV');
    });
  });

  group('DeviceInvoiceNumbering.nextSequence', () {
    test('the counter only moves forward', () {
      expect(DeviceInvoiceNumbering.nextSequence(0), 1);
      expect(DeviceInvoiceNumbering.nextSequence(1), 2);
      expect(DeviceInvoiceNumbering.nextSequence(999999), 1000000);
    });

    test('a negative stored value restarts at one', () {
      expect(DeviceInvoiceNumbering.nextSequence(-4), 1);
    });
  });

  group('duplicate invoice number codes', () {
    test('known server and local aliases are recognised', () {
      for (final code in <String>[
        'ERR_DUPLICATE_INVOICE_NUMBER',
        'err_duplicate_invoice_number',
        'ERR_INVOICE_NUMBER_EXISTS',
        'ERR_INVOICE_NUMBER_DUPLICATE',
        'DUPLICATE_INVOICE_NUMBER',
      ]) {
        expect(
          DeviceInvoiceNumbering.isDuplicateInvoiceNumber(code),
          isTrue,
          reason: code,
        );
      }
    });

    test('other errors are not treated as duplicates', () {
      expect(DeviceInvoiceNumbering.isDuplicateInvoiceNumber(null), isFalse);
      expect(
        DeviceInvoiceNumbering.isDuplicateInvoiceNumber('ERR_HTTP_500'),
        isFalse,
      );
      expect(
        DeviceInvoiceNumbering.isDuplicateInvoiceNumber(
          BackendRuleCodes.saleTotalsMismatch,
        ),
        isFalse,
      );
    });

    test('the app and sync policy agree on the code string', () {
      expect(
        InvoiceNumberingCodes.duplicateInvoiceNumber,
        BackendRuleCodes.duplicateInvoiceNumber,
      );
    });
  });

  group('sync treatment of a duplicate invoice number', () {
    test('it is a permanent rejection, never an automatic retry', () {
      const failure = ConflictFailure(
        code: InvoiceNumberingCodes.duplicateInvoiceNumber,
        messageAr: 'x',
        messageEn: 'x',
      );
      final action = SyncFailurePolicy.classify(failure);
      expect(action, SyncFailureAction.rejectPermanent);
      expect(SyncFailurePolicy.pausesSync(action), isFalse);
      expect(SyncFailurePolicy.keepsOperationsPending(action), isFalse);
    });
  });
}
