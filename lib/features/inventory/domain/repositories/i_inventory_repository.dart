import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/inventory/domain/entities/inventory_entities.dart';

/// Domain repository interface for Sprint 4 Inventory, Stock Movements,
/// Stocktaking Sessions, Stock Adjustments, and Inter-Warehouse/Branch Transfers.
abstract interface class IInventoryRepository {
  Future<Either<Failure, List<WarehouseStockBalanceEntity>>> getStockBalances({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
    String? warehouseId,
    String? productId,
    String? variantId,
    bool onlyLowStock = false,
    bool onlyRegisteredInWarehouse = false,
  });

  Future<Either<Failure, List<StockMovementEntity>>> getStockMovements({
    required AccessContext accessContext,
    required String companyId,
    String? warehouseId,
    String? variantId,
    int limit = 200,
  });

  /// Atomically records an inventory movement (`RECEIPT`, `ISSUE`, `ADJUSTMENT_IN`,
  /// `ADJUSTMENT_OUT`, `AUTHORIZED_CORRECTION`) and updates `stock_balances`.
  /// Enforces idempotency via `idempotencyKey`, unit conversion rules,
  /// and company `allow_negative_stock` rules.
  Future<Either<Failure, StockMovementEntity>> recordStockMovement({
    required AccessContext accessContext,
    RecordStockMovementInput? input,
    String? companyId,
    String? branchId,
    String? warehouseId,
    String? productId,
    String? variantId,
    String? unitId,
    StockMovementType? movementType,
    int? conversionFactorScaled,
    int? enteredQuantityScaled,
    int unitCostMinor = 0,
    String referenceType = 'MANUAL',
    String? referenceId,
    String? idempotencyKey,
    String? reasonNote,
  });

  Future<Either<Failure, List<StocktakingSessionEntity>>> getStocktakingSessions({
    required AccessContext accessContext,
    required String companyId,
    String? warehouseId,
  });

  Future<Either<Failure, StocktakingSessionEntity>> getStocktakingSessionById({
    required AccessContext accessContext,
    required String companyId,
    required String sessionId,
  });

  /// Creates a new Stocktaking Session for a warehouse, snapshotting current
  /// expected balances for all active tracked variants in the company.
  Future<Either<Failure, StocktakingSessionEntity>> createStocktakingSession({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String warehouseId,
    required String sessionNumber,
    String? notes,
  });

  /// Updates the physical counted quantity and discrepancy for a line in a DRAFT session.
  Future<Either<Failure, StocktakingSessionEntity>> updateStocktakingLineCount({
    required AccessContext accessContext,
    required String companyId,
    required String sessionId,
    required String variantId,
    required int countedQtyScaled,
    String? reasonNote,
  });

  /// Approves and finalizes a DRAFT Stocktaking Session, atomically generating
  /// `STOCKTAKE_ADJUSTMENT` movements for all lines with a non-zero discrepancy.
  Future<Either<Failure, StocktakingSessionEntity>> completeStocktakingSession({
    required AccessContext accessContext,
    required String companyId,
    required String sessionId,
    required String idempotencyKey,
  });

  Future<Either<Failure, StocktakingSessionEntity>> cancelStocktakingSession({
    required AccessContext accessContext,
    required String companyId,
    required String sessionId,
    required String reasonNote,
  });

  Future<Either<Failure, List<StockTransferEntity>>> getStockTransfers({
    required AccessContext accessContext,
    required String companyId,
    String? warehouseId,
    StockTransferStatus? statusFilter,
  });

  Future<Either<Failure, StockTransferEntity>> getStockTransferById({
    required AccessContext accessContext,
    required String companyId,
    required String transferId,
  });

  /// Creates a `DRAFT` transfer between two warehouses (inter-warehouse or inter-branch)
  /// within the same company. Does NOT modify stock balances until dispatched.
  Future<Either<Failure, StockTransferEntity>> createStockTransferDraft({
    required AccessContext accessContext,
    required String companyId,
    required String transferNumber,
    required String sourceBranchId,
    required String sourceWarehouseId,
    required String destinationBranchId,
    required String destinationWarehouseId,
    required List<StockTransferDraftItemInput> items,
    required String idempotencyKey,
    String? notes,
  });

  /// Transitions a transfer from `DRAFT` -> `DISPATCHED`, deducting stock from
  /// the source warehouse (`TRANSFER_OUT`).
  /// CRITICAL RULE: Does NOT add stock to the destination warehouse before receipt is confirmed.
  Future<Either<Failure, StockTransferEntity>> dispatchStockTransfer({
    required AccessContext accessContext,
    required String companyId,
    required String transferId,
    required String idempotencyKey,
  });

  /// Transitions a transfer from `DISPATCHED` -> `RECEIVED`, adding stock to
  /// the destination warehouse (`TRANSFER_IN`) inside an ACID transaction.
  Future<Either<Failure, StockTransferEntity>> receiveStockTransfer({
    required AccessContext accessContext,
    required String companyId,
    required String transferId,
    required String idempotencyKey,
  });

  /// Cancels a `DRAFT` or `DISPATCHED` transfer when permitted.
  /// If `DISPATCHED`, atomically returns the deducted stock back to the source warehouse
  /// via a `TRANSFER_CANCEL_RETURN` movement. Cannot cancel an already `RECEIVED` transfer.
  Future<Either<Failure, StockTransferEntity>> cancelStockTransfer({
    required AccessContext accessContext,
    required String companyId,
    required String transferId,
    required String reasonNote,
    required String idempotencyKey,
  });

  /// Reconciles `stock_balances` against the immutable `stock_movements` ledger
  /// for a warehouse to verify 100% mathematical consistency.
  Future<Either<Failure, WarehouseReconciliationReport>>
      reconcileWarehouseStockBalances({
    required AccessContext accessContext,
    required String companyId,
    required String warehouseId,
  });
}
