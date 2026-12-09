import 'package:fpdart/fpdart.dart';

import 'package:rawaj/core/error/failures.dart';
import 'package:rawaj/core/security/permission_guard.dart';
import 'package:rawaj/features/delivery_orders/domain/entities/delivery_order_entities.dart';

/// Delivery orders, the shipping companies they are handed to, and the daily
/// manifest per company.
///
/// Every method takes the caller's [AccessContext] and enforces the permission
/// in the data layer, not only in the screen.
abstract class IDeliveryOrdersRepository {
  /// Shipping companies, active ones first.
  Future<Either<Failure, List<ShippingCompanyEntity>>> listShippingCompanies({
    required AccessContext accessContext,
    required String companyId,
    bool includeInactive = false,
  });

  /// Creates a shipping company when [id] is null, otherwise updates it.
  Future<Either<Failure, ShippingCompanyEntity>> saveShippingCompany({
    required AccessContext accessContext,
    required String companyId,
    String? id,
    required String nameAr,
    String? phone,
    String? notes,
    String? trackingPrefix,
    bool isActive = true,
  });

  /// Catalogue items the order screen can add a line from.
  Future<Either<Failure, List<DeliveryCatalogueItem>>> listCatalogueItems({
    required AccessContext accessContext,
    required String companyId,
    String query = '',
    int limit = 100,
  });

  /// Creates an order and its lines in one transaction, allocating the order
  /// number and computing the totals inside it.
  Future<Either<Failure, DeliveryOrderEntity>> createOrder({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String customerName,
    required String customerPhone,
    required String deliveryAddress,
    required List<DeliveryOrderLineDraft> lines,
    int shippingMinor = 0,
    DeliveryPaymentMethod paymentMethod = DeliveryPaymentMethod.cashOnDelivery,
    String? notes,
  });

  Future<Either<Failure, List<DeliveryOrderEntity>>> listOrders({
    required AccessContext accessContext,
    required String companyId,
    DeliveryOrderStatus? status,
    String? shippingCompanyId,
    int? dayEpochMs,
    int limit = 200,
  });

  Future<Either<Failure, DeliveryOrderEntity>> getOrder({
    required AccessContext accessContext,
    required String companyId,
    required String orderId,
  });

  /// Hands the order to a shipping company: moves it to مسلّم لشركة الشحن and
  /// stores the tracking number.
  Future<Either<Failure, DeliveryOrderEntity>> assignToShippingCompany({
    required AccessContext accessContext,
    required String companyId,
    required String orderId,
    required String shippingCompanyId,
    String? trackingNumber,
  });

  /// Moves an order along its allowed status transitions.
  Future<Either<Failure, DeliveryOrderEntity>> changeStatus({
    required AccessContext accessContext,
    required String companyId,
    required String orderId,
    required DeliveryOrderStatus status,
    String? note,
  });

  /// The shop's own name and phone, printed at the top of the label and of the
  /// receipt the shipping company receives.
  Future<Either<Failure, ({String nameAr, String? phone})>> loadShopHeader({
    required AccessContext accessContext,
    required String companyId,
  });

  /// Every order one shipping company took on one day, with the cash to collect.
  Future<Either<Failure, DeliveryManifestEntity>> dailyManifest({
    required AccessContext accessContext,
    required String companyId,
    required String shippingCompanyId,
    required int dayEpochMs,
  });
}
