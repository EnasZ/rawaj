/// Delivery reps: the drivers an invoice is handed to, and what happened to
/// each delivery.
///
/// Money stays in integer minor units like the rest of the app. A rep's pay is
/// a fee per delivered order, so only a delivery marked DELIVERED earns.
library;

enum DeliveryStatus {
  assigned('ASSIGNED', 'قيد التوصيل'),
  delivered('DELIVERED', 'تم التسليم'),
  cancelled('CANCELLED', 'ملغي');

  const DeliveryStatus(this.code, this.labelAr);

  final String code;
  final String labelAr;

  static DeliveryStatus fromCode(String? raw) {
    if (raw == null) return DeliveryStatus.assigned;
    for (final status in DeliveryStatus.values) {
      if (status.code == raw) return status;
    }
    return DeliveryStatus.assigned;
  }
}

class DeliveryRepEntity {
  final String id;
  final String companyId;
  final String? branchId;
  final String code;
  final String nameAr;
  final String? phone;
  final String? vehicleType;

  /// What the rep is paid for one delivered order.
  final int feePerDeliveryMinor;
  final bool isActive;
  final String? notes;

  const DeliveryRepEntity({
    required this.id,
    required this.companyId,
    this.branchId,
    required this.code,
    required this.nameAr,
    this.phone,
    this.vehicleType,
    this.feePerDeliveryMinor = 0,
    this.isActive = true,
    this.notes,
  });

  DeliveryRepEntity copyWith({
    String? code,
    String? nameAr,
    String? phone,
    String? vehicleType,
    int? feePerDeliveryMinor,
    bool? isActive,
    String? notes,
  }) {
    return DeliveryRepEntity(
      id: id,
      companyId: companyId,
      branchId: branchId,
      code: code ?? this.code,
      nameAr: nameAr ?? this.nameAr,
      phone: phone ?? this.phone,
      vehicleType: vehicleType ?? this.vehicleType,
      feePerDeliveryMinor: feePerDeliveryMinor ?? this.feePerDeliveryMinor,
      isActive: isActive ?? this.isActive,
      notes: notes ?? this.notes,
    );
  }
}

class DeliveryAssignmentEntity {
  final String id;
  final String companyId;
  final String branchId;
  final String repId;
  final String? invoiceId;
  final String invoiceNumber;
  final String? customerName;
  final String? deliveryAddress;
  final int deliveryFeeMinor;
  final DeliveryStatus status;
  final int assignedAtEpochMs;
  final int? deliveredAtEpochMs;
  final String? note;

  const DeliveryAssignmentEntity({
    required this.id,
    required this.companyId,
    required this.branchId,
    required this.repId,
    this.invoiceId,
    required this.invoiceNumber,
    this.customerName,
    this.deliveryAddress,
    this.deliveryFeeMinor = 0,
    this.status = DeliveryStatus.assigned,
    required this.assignedAtEpochMs,
    this.deliveredAtEpochMs,
    this.note,
  });

  bool get isOpen => status == DeliveryStatus.assigned;
  bool get isDelivered => status == DeliveryStatus.delivered;
}

/// What one rep did over a period, for the reps screen and payroll.
class DeliveryRepSummary {
  final String repId;
  final int assignedCount;
  final int deliveredCount;
  final int cancelledCount;
  final int feesCollectedMinor;
  final int earningsMinor;

  const DeliveryRepSummary({
    required this.repId,
    required this.assignedCount,
    required this.deliveredCount,
    required this.cancelledCount,
    required this.feesCollectedMinor,
    required this.earningsMinor,
  });
}
