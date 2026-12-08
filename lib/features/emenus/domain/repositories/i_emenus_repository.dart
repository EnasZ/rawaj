import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/emenus/domain/entities/emenus_entities.dart';

/// Domain contract for the electronic menu and its order follow-up.
///
/// Two seams matter:
/// - [ingestExternalOrder] is the single entry point for an order that came
///   from outside the app (the hosted menu page or the backend). It is
///   idempotent on `(companyId, externalRef)`, so a replayed or duplicated
///   delivery never creates a second order.
/// - [changeOrderStatus] enforces the transition table in
///   [EMenuOrderStatus.allowedNext] and appends an immutable timeline row.
abstract interface class IEMenusRepository {
  Future<Either<Failure, List<EMenuEntity>>> getMenus({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
  });

  Future<Either<Failure, EMenuEntity>> createMenu({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String slug,
    required String nameAr,
    String? descriptionAr,
    int taxBps = 0,
    int serviceFeeBps = 0,
    bool requiresTableNumber = false,
    String? whatsappPhone,
  });

  Future<Either<Failure, EMenuEntity>> updateMenuSettings({
    required AccessContext accessContext,
    required String companyId,
    required String menuId,
    String? nameAr,
    String? descriptionAr,
    bool? isPublished,
    bool? acceptsOrders,
    bool? requiresTableNumber,
    String? whatsappPhone,
    int? taxBps,
    int? serviceFeeBps,
    int? minOrderMinor,
    String? publicUrl,
  });

  Future<Either<Failure, List<EMenuSectionEntity>>> getMenuSections({
    required AccessContext accessContext,
    required String companyId,
    required String menuId,
  });

  Future<Either<Failure, EMenuSectionEntity>> createSection({
    required AccessContext accessContext,
    required String companyId,
    required String menuId,
    required String nameAr,
  });

  Future<Either<Failure, EMenuItemEntity>> addItem({
    required AccessContext accessContext,
    required String companyId,
    required String menuId,
    String? sectionId,
    String? productId,
    required String nameAr,
    String? descriptionAr,
    required int priceMinor,
  });

  Future<Either<Failure, Unit>> setItemAvailability({
    required AccessContext accessContext,
    required String companyId,
    required String itemId,
    required bool isAvailable,
  });

  Future<Either<Failure, Unit>> deleteItem({
    required AccessContext accessContext,
    required String companyId,
    required String itemId,
  });

  Future<Either<Failure, List<EMenuOrderEntity>>> getOrders({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
    List<EMenuOrderStatus>? statuses,
    int limit = 100,
  });

  Future<Either<Failure, EMenuOrderEntity>> getOrderById({
    required AccessContext accessContext,
    required String companyId,
    required String orderId,
  });

  Future<Either<Failure, EMenuOrdersSummary>> getOrdersSummary({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
  });

  /// Accepts an order that was placed outside the app. Returns the created
  /// order, or the existing one when [EMenuOrderPayload.externalRef] was
  /// already ingested.
  Future<Either<Failure, EMenuOrderEntity>> ingestExternalOrder({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required EMenuOrderPayload payload,
  });

  Future<Either<Failure, EMenuOrderEntity>> changeOrderStatus({
    required AccessContext accessContext,
    required String companyId,
    required String orderId,
    required EMenuOrderStatus toStatus,
    String? note,
    String actorName,
  });
}
