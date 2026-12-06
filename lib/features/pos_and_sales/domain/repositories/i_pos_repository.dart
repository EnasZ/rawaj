import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/pos_and_sales/domain/entities/pos_entities.dart';

/// Repository contract for Sprint 5 Point of Sale (POS), Sales Persistence,
/// Returns, Authorized Void/Cancellation, and Cash Drawer Movements.
abstract interface class IPosRepository {
  /// Atomically saves a POS Cash Sale:
  /// 1. Checks idempotency (`UNIQUE(company_id, idempotency_key)`) so double-tapping checkout never duplicates invoices.
  /// 2. Generates sequential per-branch invoice number (`<PREFIX>-INV-000001`).
  /// 3. Persists `sales_invoices` and historical snapshots in `sales_invoice_lines`.
  /// 4. Deducts stock for tracked items via `IInventoryRepository.recordStockMovement(movementType: StockMovementType.posSale)`.
  /// 5. Records cash inflow in `cash_movements` (`CASH_SALE_IN`).
  /// 6. Writes audit log.
  Future<Either<Failure, SalesInvoiceEntity>> createCashSale({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String warehouseId,
    required String cashierNameSnapshot,
    required String currencyCode,
    required List<PosCartItem> cartItems,
    required int invoiceDiscountMinor,
    required int paidCashMinor,
    required String idempotencyKey,
    String? customerId,
    PosPaymentMode paymentMode = PosPaymentMode.cash,
    int? dueDate,
    String? notes,
  });

  /// Atomically processes a Sales Return referencing an original `SALE` invoice:
  /// 1. Validates that the original invoice belongs to `companyId` and is not `VOIDED`.
  /// 2. Validates that each returned line belongs to the original invoice and that
  ///    `returnQuantityScaled <= remainingReturnableQtyScaled` (prevents returning more than sold!).
  /// 3. Updates `returned_quantity_scaled` on original invoice lines and updates original invoice status (`PARTIALLY_RETURNED` or `RETURNED`).
  /// 4. Creates a `RETURN` invoice with historical pro-rata price/discount/tax snapshots.
  /// 5. Restores inventory via `IInventoryRepository.recordStockMovement(movementType: StockMovementType.posReturn)`.
  /// 6. Records cash outflow in `cash_movements` (`CASH_RETURN_OUT`).
  Future<Either<Failure, SalesInvoiceEntity>> createSalesReturn({
    required AccessContext accessContext,
    required String companyId,
    required String originalInvoiceId,
    required String cashierNameSnapshot,
    required List<ReturnLineInput> returnLines,
    required String idempotencyKey,
    String? notes,
  });

  /// Authorized Cancellation / Reversal (`VOIDED`) of a completed sale invoice.
  /// Requires `PermissionKeys.posCancelOrReturn`.
  /// Reverses inventory (`POS_VOID_REVERSAL`) and cash (`CASH_VOID_OUT`) atomically.
  Future<Either<Failure, SalesInvoiceEntity>> voidSalesInvoice({
    required AccessContext accessContext,
    required String companyId,
    required String invoiceId,
    required String voidReason,
    required String idempotencyKey,
  });

  Future<Either<Failure, List<SalesInvoiceEntity>>> getSalesHistory({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
    String? warehouseId,
    int limit = 200,
  });

  Future<Either<Failure, SalesInvoiceEntity>> getInvoiceById({
    required AccessContext accessContext,
    required String companyId,
    required String invoiceId,
  });

  Future<Either<Failure, List<CashMovementEntity>>> getCashMovements({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
    int limit = 200,
  });
}
