import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/delivery/domain/entities/delivery_entities.dart';

abstract class IDeliveryRepository {
  Future<Either<Failure, List<DeliveryRepEntity>>> listReps({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
    bool includeInactive = false,
  });

  /// Creates a rep when [id] is null, otherwise updates that rep.
  Future<Either<Failure, DeliveryRepEntity>> saveRep({
    required AccessContext accessContext,
    required String companyId,
    String? id,
    required String code,
    required String nameAr,
    String? branchId,
    String? phone,
    String? vehicleType,
    int feePerDeliveryMinor = 0,
    bool isActive = true,
    String? notes,
  });

  Future<Either<Failure, DeliveryAssignmentEntity>> assignInvoice({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String repId,
    required String invoiceNumber,
    String? invoiceId,
    String? customerName,
    String? deliveryAddress,
    int deliveryFeeMinor = 0,
    String? note,
  });

  Future<Either<Failure, DeliveryAssignmentEntity>> markDelivered({
    required AccessContext accessContext,
    required String companyId,
    required String assignmentId,
  });

  Future<Either<Failure, DeliveryAssignmentEntity>> cancelAssignment({
    required AccessContext accessContext,
    required String companyId,
    required String assignmentId,
    String? reason,
  });

  Future<Either<Failure, List<DeliveryAssignmentEntity>>> listAssignments({
    required AccessContext accessContext,
    required String companyId,
    String? repId,
    DeliveryStatus? status,
    int limit = 200,
  });
}
