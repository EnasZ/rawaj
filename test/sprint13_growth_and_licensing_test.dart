import 'package:flutter_test/flutter_test.dart';

import 'package:bizflow/features/emenus/domain/entities/emenus_entities.dart';
import 'package:bizflow/features/licensing/domain/entities/license_entities.dart';
import 'package:bizflow/features/roasting/domain/entities/roast_entities.dart';

/// Pure-logic tests for the modules added on top of the existing app:
/// roasting yield math, the e-menu order status machine, and the license
/// offline grace window. No database is opened here on purpose, so these run
/// everywhere.
void main() {
  group('Roasting — yield and cost math', () {
    test('profile target yield is the complement of weight loss', () {
      const profile = RoastProfileEntity(
        id: 'p1',
        companyId: 'c1',
        branchId: 'b1',
        code: 'ESP-01',
        nameAr: 'إسبريسو',
        roastLevel: RoastLevel.medium,
        chargeTempCMilli: 200000,
        targetDropTempCMilli: 205000,
        targetDurationSeconds: 720,
        targetWeightLossBps: 1500,
      );

      expect(profile.targetYieldBps, 8500);
      expect(profile.targetLossLabel, '15.00');
      expect(profile.chargeTempLabel, '200.0');
    });

    test('batch exposes green, roasted, loss and yield consistently', () {
      const batch = RoastBatchEntity(
        id: 'rb1',
        companyId: 'c1',
        branchId: 'b1',
        warehouseId: 'w1',
        batchNumber: 'R-0001',
        greenProductId: 'g1',
        greenProductNameAr: 'بن أخضر',
        status: RoastBatchStatus.completed,
        greenWeightScaled: 12000,
        roastedWeightScaled: 10200,
        weightLossScaled: 1800,
        weightLossBps: 1500,
        plannedYieldBps: 8500,
        yieldVarianceBps: 0,
        totalCostMinor: 60000,
        costPerKgMinor: 50000,
        createdAt: 0,
        updatedAt: 0,
      );

      expect(batch.greenWeightKg, closeTo(1.2, 1e-9));
      expect(batch.roastedWeightKg, closeTo(1.02, 1e-9));
      expect(batch.weightLossKg, closeTo(0.18, 1e-9));
      expect(batch.weightLossPercent, 15.0);
      expect(batch.yieldPercent, 85.0);
      // Loss + roasted must reconcile with green, or the batch is lying.
      expect(
        batch.roastedWeightScaled + batch.weightLossScaled,
        batch.greenWeightScaled,
      );
    });

    test('batch status machine: only pre-completion states are open', () {
      expect(RoastBatchStatus.draft.isOpen, isTrue);
      expect(RoastBatchStatus.roasting.isOpen, isTrue);
      expect(RoastBatchStatus.cooling.isOpen, isTrue);
      expect(RoastBatchStatus.completed.isOpen, isFalse);
      expect(RoastBatchStatus.cancelled.isOpen, isFalse);
      expect(RoastBatchStatus.fromCode('COOLING'), RoastBatchStatus.cooling);
      expect(RoastBatchStatus.fromCode('nonsense'), RoastBatchStatus.draft);
    });

    test('stock balance cost is passed through as minor units per unit', () {
      const option = RoastProductOption(
        productId: 'g1',
        variantId: 'v1',
        unitId: 'u1',
        nameAr: 'بن أخضر',
        sku: 'GRN-1',
        availableScaled: 25000,
        weightedAvgCostScaled: 48000,
      );

      expect(option.availableKg, closeTo(2.5, 1e-9));
      expect(option.unitCostMinor, 48000);
    });
  });

  group('E-menu — order status machine', () {
    test('a new order can only be accepted or rejected', () {
      expect(
        EMenuOrderStatus.newOrder.allowedNext,
        [EMenuOrderStatus.accepted, EMenuOrderStatus.rejected],
      );
      expect(
        EMenuOrderStatus.newOrder.allowedNext.contains(
          EMenuOrderStatus.fulfilled,
        ),
        isFalse,
      );
    });

    test('terminal statuses accept no further transitions', () {
      for (final status in [
        EMenuOrderStatus.fulfilled,
        EMenuOrderStatus.rejected,
        EMenuOrderStatus.cancelled,
      ]) {
        expect(status.isTerminal, isTrue, reason: status.code);
        expect(status.allowedNext, isEmpty, reason: status.code);
      }
    });

    test('no status can move to itself and every target is a real status', () {
      for (final status in EMenuOrderStatus.values) {
        expect(
          status.allowedNext.contains(status),
          isFalse,
          reason: '${status.code} lists itself as a transition',
        );
        for (final next in status.allowedNext) {
          expect(EMenuOrderStatus.values.contains(next), isTrue);
        }
      }
    });

    test('the happy path reaches fulfilled', () {
      var status = EMenuOrderStatus.newOrder;
      final path = [
        EMenuOrderStatus.accepted,
        EMenuOrderStatus.preparing,
        EMenuOrderStatus.ready,
        EMenuOrderStatus.fulfilled,
      ];
      for (final next in path) {
        expect(status.allowedNext.contains(next), isTrue,
            reason: '${status.code} -> ${next.code}');
        status = next;
      }
      expect(status, EMenuOrderStatus.fulfilled);
    });

    test('unknown status codes fall back to new instead of throwing', () {
      expect(EMenuOrderStatus.fromCode('WAT'), EMenuOrderStatus.newOrder);
    });
  });

  group('Licensing — offline grace window', () {
    final base = DateTime.utc(2026, 1, 1).millisecondsSinceEpoch;
    const day = 24 * 60 * 60 * 1000;

    LicenseStateEntity stateWith({
      LicenseStatus status = LicenseStatus.active,
      int? lastCheckInAt,
    }) {
      return LicenseStateEntity(
        companyId: 'c1',
        deviceFingerprint: 'fp',
        storedStatus: status,
        lastCheckInAt: lastCheckInAt,
        activatedAt: base,
        graceDays: 7,
      );
    }

    test('stays active inside the first half of the window', () {
      final state = stateWith(lastCheckInAt: base);
      expect(state.effectiveStatus(base), LicenseStatus.active);
      expect(state.effectiveStatus(base + 2 * day), LicenseStatus.active);
    });

    test('degrades to grace after half the window', () {
      final state = stateWith(lastCheckInAt: base);
      expect(state.effectiveStatus(base + 4 * day), LicenseStatus.grace);
      expect(state.daysLeft(base + 4 * day), 3);
    });

    test('expires when the window closes and stays expired', () {
      final state = stateWith(lastCheckInAt: base);
      expect(state.effectiveStatus(base + 7 * day), LicenseStatus.expired);
      expect(state.effectiveStatus(base + 30 * day), LicenseStatus.expired);
      expect(state.daysLeft(base + 30 * day), 0);
    });

    test('revoked beats a fresh check-in', () {
      final state = stateWith(
        status: LicenseStatus.revoked,
        lastCheckInAt: base + 6 * day,
      );
      expect(state.effectiveStatus(base + 6 * day), LicenseStatus.revoked);
    });

    test('unactivated never becomes active just by time passing', () {
      final state = stateWith(
        status: LicenseStatus.unactivated,
        lastCheckInAt: base,
      );
      expect(state.effectiveStatus(base), LicenseStatus.unactivated);
    });

    test('a clock that jumps backwards does not lock the app out', () {
      final state = stateWith(lastCheckInAt: base + day);
      expect(state.effectiveStatus(base), LicenseStatus.active);
    });

    test('only expired and revoked force read-only mode', () {
      expect(LicenseStatus.expired.isReadOnly, isTrue);
      expect(LicenseStatus.revoked.isReadOnly, isTrue);
      expect(LicenseStatus.grace.isReadOnly, isFalse);
      expect(LicenseStatus.active.isReadOnly, isFalse);
      expect(LicenseStatus.unactivated.isReadOnly, isFalse);
    });
  });
}
