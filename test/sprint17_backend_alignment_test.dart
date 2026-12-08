import 'package:flutter_test/flutter_test.dart';

import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/features/emenus/domain/services/emenus_slug_policy.dart';
import 'package:bizflow/features/pos_and_sales/domain/services/sale_sync_totals.dart';
import 'package:bizflow/features/sync_and_backend/domain/services/sync_alignment_policy.dart';

void main() {
  group('SyncCadencePolicy', () {
    test('default auto sync interval is five minutes', () {
      expect(SyncCadencePolicy.defaultAutoSyncInterval, const Duration(minutes: 5));
      expect(SyncCadencePolicy.minimumAutoSyncInterval, const Duration(minutes: 5));
    });

    test('a thirty second interval is clamped up to five minutes', () {
      expect(
        SyncCadencePolicy.clamp(const Duration(seconds: 30)),
        const Duration(minutes: 5),
      );
      expect(
        SyncCadencePolicy.clamp(const Duration(minutes: 1)),
        const Duration(minutes: 5),
      );
    });

    test('a longer interval is kept as requested', () {
      expect(
        SyncCadencePolicy.clamp(const Duration(minutes: 15)),
        const Duration(minutes: 15),
      );
      expect(SyncCadencePolicy.isAllowed(const Duration(minutes: 15)), isTrue);
    });

    test('a zero or negative interval falls back to the default', () {
      expect(
        SyncCadencePolicy.clamp(Duration.zero),
        SyncCadencePolicy.defaultAutoSyncInterval,
      );
      expect(
        SyncCadencePolicy.clamp(const Duration(minutes: -10)),
        SyncCadencePolicy.defaultAutoSyncInterval,
      );
    });

    test('settings minutes are clamped too', () {
      expect(SyncCadencePolicy.fromMinutes(1), const Duration(minutes: 5));
      expect(SyncCadencePolicy.fromMinutes(null), const Duration(minutes: 5));
      expect(SyncCadencePolicy.fromMinutes(30), const Duration(minutes: 30));
      expect(SyncCadencePolicy.toMinutes(const Duration(seconds: 45)), 5);
    });
  });

  group('SyncFailurePolicy', () {
    test('401 pauses sync and needs a person', () {
      const failure = AuthenticationFailure(
        code: 'ERR_HTTP_401',
        messageAr: 'x',
        messageEn: 'x',
      );
      final action = SyncFailurePolicy.classify(failure);
      expect(action, SyncFailureAction.pauseAuthRequired);
      expect(SyncFailurePolicy.pausesSync(action), isTrue);
      expect(SyncFailurePolicy.keepsOperationsPending(action), isTrue);
      expect(SyncFailurePolicy.requiresUserAction(action), isTrue);
    });

    test('403 is a permission rejection, not a transport error', () {
      const failure = AuthorizationFailure(requiredPermission: 'pos.operate');
      final action = SyncFailurePolicy.classify(failure);
      expect(action, SyncFailureAction.pausePermissionRevoked);
      expect(SyncFailurePolicy.pausesSync(action), isTrue);
      expect(
        SyncFailurePolicy.userMessageAr(action),
        contains('صلاحية'),
      );
    });

    test('sale totals mismatch is a permanent rejection of that operation', () {
      const failure = ValidationFailure(
        code: BackendRuleCodes.saleTotalsMismatch,
        messageAr: 'x',
        messageEn: 'x',
      );
      final action = SyncFailurePolicy.classify(failure);
      expect(action, SyncFailureAction.rejectPermanent);
      expect(SyncFailurePolicy.pausesSync(action), isFalse);
      expect(SyncFailurePolicy.keepsOperationsPending(action), isFalse);
    });

    test('a revoked device needs a new registration', () {
      const failure = DatabaseFailure(
        code: BackendRuleCodes.deviceRevoked,
        messageAr: 'x',
        messageEn: 'x',
      );
      expect(
        SyncFailurePolicy.classify(failure),
        SyncFailureAction.pauseAuthRequired,
      );
    });

    test('a network failure still retries with backoff', () {
      const failure = DatabaseFailure(
        code: 'ERR_NETWORK_TIMEOUT',
        messageAr: 'x',
        messageEn: 'x',
      );
      final action = SyncFailurePolicy.classify(failure);
      expect(action, SyncFailureAction.retryWithBackoff);
      expect(SyncFailurePolicy.pausesSync(action), isFalse);
      expect(SyncFailurePolicy.keepsOperationsPending(action), isFalse);
    });
  });

  group('SyncLocalOnlyBalanceFields', () {
    test('opening and advance balances are stripped from inbound payloads', () {
      final stripped = SyncLocalOnlyBalanceFields.strip(<String, dynamic>{
        'code': 'CUST-1',
        'name_ar': 'عميل',
        'opening_balance_minor': 50000,
        'current_balance_minor': 50000,
        'current_advance_balance_minor': 20000,
        'outstanding_advances_minor': 20000,
        'advance_balance_minor': 20000,
      });
      expect(stripped, <String, dynamic>{
        'code': 'CUST-1',
        'name_ar': 'عميل',
      });
    });

    test('a payload without balance fields is returned unchanged', () {
      final payload = <String, dynamic>{'code': 'CUST-2'};
      expect(identical(SyncLocalOnlyBalanceFields.strip(payload), payload), isTrue);
    });

    test('readLocal falls back when the field is absent', () {
      expect(
        SyncLocalOnlyBalanceFields.readLocal(<String, dynamic>{}, 'x', fallback: 7),
        7,
      );
      expect(
        SyncLocalOnlyBalanceFields.readLocal(<String, dynamic>{'x': 12}, 'x'),
        12,
      );
    });
  });

  group('SaleSyncTotalsGuard.reconcile', () {
    test('tax exclusive invoice is consistent', () {
      final totals = SaleSyncTotalsGuard.reconcile(
        lineNetMinor: <int>[6000, 4900],
        subtotalMinor: 10000,
        lineDiscountsTotalMinor: 500,
        invoiceDiscountMinor: 0,
        taxTotalMinor: 1400,
        netTotalMinor: 10900,
        paidAmountMinor: 4000,
      );
      expect(totals.isConsistent, isTrue);
      expect(totals.taxInclusive, isFalse);
      expect(totals.netFromLinesMinor, 10900);
      expect(totals.toleranceMinor, 2);
      expect(totals.localRemainingAmountMinor, 6900);
      expect(totals.localPaymentStatus, 'PARTIALLY_PAID');
      expect(totals.problemAr, isNull);
    });

    test('tax inclusive invoice is consistent', () {
      final totals = SaleSyncTotalsGuard.reconcile(
        lineNetMinor: <int>[6000, 4000],
        subtotalMinor: 10000,
        lineDiscountsTotalMinor: 0,
        invoiceDiscountMinor: 0,
        taxTotalMinor: 1228,
        netTotalMinor: 10000,
        paidAmountMinor: 10000,
      );
      expect(totals.isConsistent, isTrue);
      expect(totals.taxInclusive, isTrue);
      expect(totals.localRemainingAmountMinor, 0);
      expect(totals.localPaymentStatus, 'PAID');
    });

    test('lines that already carry the invoice discount allocation match', () {
      final totals = SaleSyncTotalsGuard.reconcile(
        lineNetMinor: <int>[5500, 4500],
        subtotalMinor: 10000,
        lineDiscountsTotalMinor: 0,
        invoiceDiscountMinor: 500,
        taxTotalMinor: 0,
        netTotalMinor: 9500,
        paidAmountMinor: 0,
      );
      expect(totals.netFromLinesMinor, 10000);
      expect(totals.linesMatchHeader, isTrue);
      expect(totals.isConsistent, isTrue);
      expect(totals.localPaymentStatus, 'UNPAID');
    });

    test('a deviation larger than one minor unit per line is flagged', () {
      final totals = SaleSyncTotalsGuard.reconcile(
        lineNetMinor: <int>[5000, 5000, 1000],
        subtotalMinor: 12000,
        lineDiscountsTotalMinor: 0,
        invoiceDiscountMinor: 0,
        taxTotalMinor: 0,
        netTotalMinor: 12000,
        paidAmountMinor: 0,
      );
      expect(totals.linesMatchHeader, isFalse);
      expect(totals.isConsistent, isFalse);
      expect(totals.deviationMinor, 1000);
      expect(totals.problemAr, isNotNull);
      // The guard never rewrites money: the stored net is what gets sent.
      expect(totals.toPayloadTotals()['net_total_minor'], 12000);
    });

    test('a deviation inside the tolerance passes', () {
      final totals = SaleSyncTotalsGuard.reconcile(
        lineNetMinor: <int>[5001, 5000],
        subtotalMinor: 10000,
        lineDiscountsTotalMinor: 0,
        invoiceDiscountMinor: 0,
        taxTotalMinor: 0,
        netTotalMinor: 10000,
        paidAmountMinor: 0,
      );
      expect(totals.linesMatchHeader, isTrue);
      expect(totals.isConsistent, isTrue);
    });

    test('a header that fits neither tax shape is flagged', () {
      final totals = SaleSyncTotalsGuard.reconcile(
        lineNetMinor: <int>[9000],
        subtotalMinor: 10000,
        lineDiscountsTotalMinor: 0,
        invoiceDiscountMinor: 0,
        taxTotalMinor: 1400,
        netTotalMinor: 9000,
        paidAmountMinor: 0,
      );
      expect(totals.linesMatchHeader, isTrue);
      expect(totals.totalsShapeValid, isFalse);
      expect(totals.isConsistent, isFalse);
      expect(totals.problemAr, isNotNull);
    });

    test('payload totals exclude the server derived fields', () {
      final totals = SaleSyncTotalsGuard.reconcile(
        lineNetMinor: <int>[10000],
        subtotalMinor: 10000,
        lineDiscountsTotalMinor: 200,
        invoiceDiscountMinor: 300,
        taxTotalMinor: 0,
        netTotalMinor: 9500,
        paidAmountMinor: 1500,
      );
      final payload = totals.toPayloadTotals();
      expect(payload.containsKey('payment_status'), isFalse);
      expect(payload.containsKey('remaining_amount_minor'), isFalse);
      expect(payload['discount_total_minor'], 500);
      expect(payload['net_total_minor'], 9500);
      expect(payload['paid_amount_minor'], 1500);
    });
  });

  group('SaleSyncTotalsGuard.canSkipStockDeduction', () {
    test('restaurant split sale with restaurant.operate may skip stock', () {
      expect(
        SaleSyncTotalsGuard.canSkipStockDeduction(
          isRestaurantSplitSale: true,
          invoiceType: 'SALE',
          hasRestaurantOperate: true,
          hasPosCancelOrReturn: false,
        ),
        isTrue,
      );
    });

    test('pos.cancel_or_return also allows skipping stock', () {
      expect(
        SaleSyncTotalsGuard.canSkipStockDeduction(
          isRestaurantSplitSale: true,
          invoiceType: 'SALE',
          hasRestaurantOperate: false,
          hasPosCancelOrReturn: true,
        ),
        isTrue,
      );
    });

    test('without either permission stock is deducted', () {
      expect(
        SaleSyncTotalsGuard.canSkipStockDeduction(
          isRestaurantSplitSale: true,
          invoiceType: 'SALE',
          hasRestaurantOperate: false,
          hasPosCancelOrReturn: false,
        ),
        isFalse,
      );
    });

    test('a return never skips stock deduction', () {
      expect(
        SaleSyncTotalsGuard.canSkipStockDeduction(
          isRestaurantSplitSale: true,
          invoiceType: 'RETURN',
          hasRestaurantOperate: true,
          hasPosCancelOrReturn: true,
        ),
        isFalse,
      );
    });

    test('a non split sale never skips stock deduction', () {
      expect(
        SaleSyncTotalsGuard.canSkipStockDeduction(
          isRestaurantSplitSale: false,
          invoiceType: 'SALE',
          hasRestaurantOperate: true,
          hasPosCancelOrReturn: true,
        ),
        isFalse,
      );
    });
  });

  group('EMenuSlugPolicy', () {
    test('normalises case, spaces and separators', () {
      expect(EMenuSlugPolicy.normalize('  Cafe  Rawaj!! '), 'cafe-rawaj');
    });

    test('accepts a normal slug', () {
      final result = EMenuSlugPolicy.validate('cafe-rawaj');
      expect(result.isValid, isTrue);
      expect(result.normalized, 'cafe-rawaj');
    });

    test('keeps an Arabic slug, which is percent-encoded in the public URL', () {
      final result = EMenuSlugPolicy.validate('مقهى رواج');
      expect(result.isValid, isTrue);
      expect(result.normalized, 'مقهى-رواج');
    });

    test('rejects a slug that is too short', () {
      final result = EMenuSlugPolicy.validate('ab');
      expect(result.isValid, isFalse);
      expect(result.code, 'ERR_EMENU_SLUG_TOO_SHORT');
    });

    test('rejects a reserved slug', () {
      final result = EMenuSlugPolicy.validate('API');
      expect(result.isValid, isFalse);
      expect(result.code, 'ERR_EMENU_SLUG_RESERVED');
    });

    test('rejects a slug that is too long', () {
      final result = EMenuSlugPolicy.validate('a' * 60);
      expect(result.isValid, isFalse);
      expect(result.code, 'ERR_EMENU_SLUG_TOO_LONG');
    });

    test('rejects an empty slug', () {
      final result = EMenuSlugPolicy.validate('!!!');
      expect(result.isValid, isFalse);
      expect(result.code, 'ERR_EMENU_REQUIRED_FIELDS');
    });

    test('the taken message mentions global uniqueness', () {
      expect(EMenuSlugPolicy.takenMessageAr, contains('كل الشركات'));
    });
  });
}
