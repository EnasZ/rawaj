import 'package:flutter_test/flutter_test.dart';

import 'package:bizflow/features/delivery/domain/entities/delivery_entities.dart';
import 'package:bizflow/features/delivery/domain/services/delivery_calculator.dart';

DeliveryAssignmentEntity _assignment({
  required String id,
  required String repId,
  DeliveryStatus status = DeliveryStatus.assigned,
  int fee = 0,
}) {
  return DeliveryAssignmentEntity(
    id: id,
    companyId: 'co-1',
    branchId: 'br-1',
    repId: repId,
    invoiceNumber: 'S-$id',
    deliveryFeeMinor: fee,
    status: status,
    assignedAtEpochMs: 1,
  );
}

void main() {
  group('DeliveryStatus.fromCode', () {
    test('round trips and defaults to assigned', () {
      for (final status in DeliveryStatus.values) {
        expect(DeliveryStatus.fromCode(status.code), status);
      }
      expect(DeliveryStatus.fromCode(null), DeliveryStatus.assigned);
      expect(DeliveryStatus.fromCode('NOPE'), DeliveryStatus.assigned);
    });
  });

  group('DeliveryCalculator.summarise', () {
    test('only delivered orders earn, and only their fees count', () {
      final assignments = [
        _assignment(
          id: '1',
          repId: 'rep-1',
          status: DeliveryStatus.delivered,
          fee: 1000,
        ),
        _assignment(
          id: '2',
          repId: 'rep-1',
          status: DeliveryStatus.delivered,
          fee: 1500,
        ),
        _assignment(id: '3', repId: 'rep-1', fee: 2000),
        _assignment(
          id: '4',
          repId: 'rep-1',
          status: DeliveryStatus.cancelled,
          fee: 3000,
        ),
      ];
      final summary = DeliveryCalculator.summarise(
        repId: 'rep-1',
        feePerDeliveryMinor: 500,
        assignments: assignments,
      );
      expect(summary.deliveredCount, 2);
      expect(summary.assignedCount, 1);
      expect(summary.cancelledCount, 1);
      expect(summary.feesCollectedMinor, 2500);
      expect(summary.earningsMinor, 1000);
    });

    test("another rep's orders are ignored", () {
      final summary = DeliveryCalculator.summarise(
        repId: 'rep-1',
        feePerDeliveryMinor: 500,
        assignments: [
          _assignment(
            id: '1',
            repId: 'rep-2',
            status: DeliveryStatus.delivered,
            fee: 1000,
          ),
        ],
      );
      expect(summary.deliveredCount, 0);
      expect(summary.earningsMinor, 0);
      expect(summary.feesCollectedMinor, 0);
    });

    test('a rep with no orders has an empty summary', () {
      final summary = DeliveryCalculator.summarise(
        repId: 'rep-9',
        feePerDeliveryMinor: 750,
        assignments: const [],
      );
      expect(summary.assignedCount, 0);
      expect(summary.deliveredCount, 0);
      expect(summary.cancelledCount, 0);
      expect(summary.earningsMinor, 0);
    });

    test('a negative fee never turns into a payout', () {
      final summary = DeliveryCalculator.summarise(
        repId: 'rep-1',
        feePerDeliveryMinor: -500,
        assignments: [
          _assignment(
            id: '1',
            repId: 'rep-1',
            status: DeliveryStatus.delivered,
          ),
        ],
      );
      expect(summary.deliveredCount, 1);
      expect(summary.earningsMinor, 0);
    });
  });

  group('DeliveryCalculator.openCountFor', () {
    test('counts only the orders still out for delivery', () {
      final assignments = [
        _assignment(id: '1', repId: 'rep-1'),
        _assignment(id: '2', repId: 'rep-1'),
        _assignment(
          id: '3',
          repId: 'rep-1',
          status: DeliveryStatus.delivered,
        ),
        _assignment(id: '4', repId: 'rep-2'),
      ];
      expect(
        DeliveryCalculator.openCountFor(repId: 'rep-1', assignments: assignments),
        2,
      );
    });
  });

  group('DeliveryCalculator.validateFee', () {
    test('rejects a negative fee and accepts zero', () {
      expect(DeliveryCalculator.validateFee(-1), isNotNull);
      expect(DeliveryCalculator.validateFee(0), isNull);
      expect(DeliveryCalculator.validateFee(1500), isNull);
    });

    test('describes the fee in Arabic', () {
      expect(DeliveryCalculator.describeFee(1500), contains('15.00'));
    });
  });
}
