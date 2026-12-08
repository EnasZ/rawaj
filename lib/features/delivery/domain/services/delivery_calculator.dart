import 'package:bizflow/features/delivery/domain/entities/delivery_entities.dart';

/// Delivery arithmetic: counts per status, the delivery fees collected, and
/// what the rep earned. Kept apart from the screens and the database so the
/// numbers can be checked on their own.
abstract final class DeliveryCalculator {
  /// Summarises one rep's assignments. Only a DELIVERED order earns, and only a
  /// delivered order's fee counts as collected.
  static DeliveryRepSummary summarise({
    required String repId,
    required int feePerDeliveryMinor,
    required Iterable<DeliveryAssignmentEntity> assignments,
  }) {
    var assigned = 0;
    var delivered = 0;
    var cancelled = 0;
    var feesCollected = 0;
    for (final assignment in assignments) {
      if (assignment.repId != repId) continue;
      switch (assignment.status) {
        case DeliveryStatus.assigned:
          assigned++;
          break;
        case DeliveryStatus.delivered:
          delivered++;
          feesCollected += assignment.deliveryFeeMinor;
          break;
        case DeliveryStatus.cancelled:
          cancelled++;
          break;
      }
    }
    final fee = feePerDeliveryMinor < 0 ? 0 : feePerDeliveryMinor;
    return DeliveryRepSummary(
      repId: repId,
      assignedCount: assigned,
      deliveredCount: delivered,
      cancelledCount: cancelled,
      feesCollectedMinor: feesCollected,
      earningsMinor: delivered * fee,
    );
  }

  /// How many orders one rep still has to deliver.
  static int openCountFor({
    required String repId,
    required Iterable<DeliveryAssignmentEntity> assignments,
  }) {
    var open = 0;
    for (final assignment in assignments) {
      if (assignment.repId == repId && assignment.isOpen) open++;
    }
    return open;
  }

  /// Rejects a fee that is negative, so a typo cannot turn a payout into a debt.
  static String? validateFee(int feePerDeliveryMinor) {
    if (feePerDeliveryMinor < 0) {
      return 'قيمة أجر التوصيل لا يمكن أن تكون بالسالب.';
    }
    return null;
  }

  static String describeFee(int feePerDeliveryMinor) {
    final value = (feePerDeliveryMinor / 100).toStringAsFixed(2);
    return '$value لكل طلب مُسلَّم';
  }
}
