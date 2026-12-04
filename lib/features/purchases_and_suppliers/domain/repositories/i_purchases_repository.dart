import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/purchases_and_suppliers/domain/entities/purchase_entities.dart';

/// Repository contract for Sprint 6 Purchases, Suppliers, Stock Receiving,
/// Purchase Returns, and Supplier Payments/Balances.
abstract interface class IPurchasesRepository {
  // ===========================================================================
  // 1. SUPPLIER MANAGEMENT & BALANCES
  // ===========================================================================

  Future<Either<Failure, List<SupplierEntity>>> getSuppliers({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
    bool activeOnly = false,
    String searchQuery = '',
  });

  Future<Either<Failure, SupplierEntity>> getSupplierById({
    required AccessContext accessContext,
    required String companyId,
    required String supplierId,
    String? branchId,
  });

  Future<Either<Failure, SupplierEntity>> createSupplier({
    required AccessContext accessContext,
    required String companyId,
    required String code,
    required String nameAr,
    String? nameEn,
    String? phone,
    String? email,
    String? taxNumber,
    String? address,
    String currencyCode = 'SAR',
    int openingBalanceMinor = 0,
    String? notes,
    List<String>? branchIds,
  });

  Future<Either<Failure, SupplierEntity>> updateSupplier({
    required AccessContext accessContext,
    required String companyId,
    required String supplierId,
    required String nameAr,
    String? nameEn,
    String? phone,
    String? email,
    String? taxNumber,
    String? address,
    String? notes,
    required bool isActive,
    List<String>? branchIds,
  });

  Future<Either<Failure, SupplierEntity>> setSupplierBranches({
    required AccessContext accessContext,
    required String companyId,
    required String supplierId,
    required List<String> branchIds,
  });

  // ===========================================================================
  // 2. PURCHASE INVOICES & STOCK RECEIVING
  // ===========================================================================

  /// Creates a Purchase Invoice (either as `DRAFT` or immediately `RECEIVED` into warehouse).
  /// - Enforces idempotency via `UNIQUE(company_id, idempotency_key)` so repeated submissions
  ///   never duplicate purchase invoices, stock receipts, or supplier balance updates.
  /// - Preserves historical purchase prices, allocated discounts, and allocated landed costs.
  /// - When `receiveImmediately == true`, atomically receives stock via
  ///   `IInventoryRepository.recordStockMovement(movementType: StockMovementType.purchaseReceipt)`
  ///   and updates supplier `total_invoiced_minor`, `total_paid_minor`, and `current_balance_minor`.
  Future<Either<Failure, PurchaseInvoiceEntity>> createPurchaseInvoice({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String warehouseId,
    required String supplierId,
    String? supplierReferenceNumber,
    required String currencyCode,
    required List<PurchaseLineDraft> lines,
    int invoiceDiscountMinor = 0,
    int additionalCostsMinor = 0,
    int paidAmountMinor = 0,
    SupplierPaymentMethod paymentMethod = SupplierPaymentMethod.cash,
    required bool receiveImmediately,
    required String idempotencyKey,
    String? notes,
  });

  /// Receives a previously saved `DRAFT` purchase invoice into its target warehouse.
  /// - Guarantees that receiving a purchase updates inventory and supplier balance **exactly once**,
  ///   even if retried with the same or a different idempotency key after status is `RECEIVED`.
  Future<Either<Failure, PurchaseInvoiceEntity>> receivePurchaseInvoice({
    required AccessContext accessContext,
    required String companyId,
    required String invoiceId,
    required String receiveIdempotencyKey,
    int initialPaidAmountMinor = 0,
    String? notes,
  });

  // ===========================================================================
  // 3. PURCHASE RETURNS
  // ===========================================================================

  /// Atomically processes a Purchase Return referencing a received purchase invoice:
  /// - Validates that the original purchase belongs to `companyId` and is `RECEIVED` or `PARTIALLY_RETURNED`.
  /// - Validates `returnQuantityScaled <= remainingReturnableQtyScaled` for every line.
  /// - Deducts stock from the receiving warehouse via `StockMovementType.purchaseReturn`.
  /// - Decreases the supplier's `current_balance_minor` (and increases `total_returned_minor`)
  ///   by the pro-rata historical net value of the returned items.
  Future<Either<Failure, PurchaseInvoiceEntity>> createPurchaseReturn({
    required AccessContext accessContext,
    required String companyId,
    required String originalInvoiceId,
    required List<PurchaseReturnLineInput> returnLines,
    required String idempotencyKey,
    String? notes,
  });

  // ===========================================================================
  // 4. SUPPLIER PAYMENTS & QUERIES
  // ===========================================================================

  /// Records a payment to a supplier (optionally linked to a specific purchase invoice)
  /// and atomically updates the supplier's `total_paid_minor` and `current_balance_minor`.
  Future<Either<Failure, SupplierPaymentEntity>> recordSupplierPayment({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String supplierId,
    String? purchaseInvoiceId,
    required int amountMinor,
    SupplierPaymentMethod paymentMethod = SupplierPaymentMethod.cash,
    String? referenceNumber,
    required String idempotencyKey,
    String? notes,
  });

  Future<Either<Failure, List<PurchaseInvoiceEntity>>> getPurchaseInvoices({
    required AccessContext accessContext,
    required String companyId,
    PurchaseFilterQuery filter = const PurchaseFilterQuery(),
    int limit = 200,
  });

  Future<Either<Failure, PurchaseInvoiceEntity>> getPurchaseInvoiceById({
    required AccessContext accessContext,
    required String companyId,
    required String invoiceId,
  });

  Future<Either<Failure, List<SupplierPaymentEntity>>> getSupplierPayments({
    required AccessContext accessContext,
    required String companyId,
    String? supplierId,
    int limit = 200,
  });
}
