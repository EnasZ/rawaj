import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/catalog_and_products/domain/entities/catalog_entities.dart';
import 'package:bizflow/features/inventory/domain/entities/inventory_entities.dart';
import 'package:bizflow/features/inventory/domain/repositories/i_inventory_repository.dart';

/// Domain UseCases for Sprint 4 Inventory Management:
/// - Stock Receipts & Issues
/// - Stock Adjustments & Authorized Corrections
/// - Stocktaking Sessions & Discrepancy Reconciliation
/// - Inter-Warehouse & Inter-Branch Stock Transfers
class ManageInventoryUseCases {
  final IInventoryRepository _repository;

  const ManageInventoryUseCases(this._repository);

  /// Records a stock receipt (`RECEIPT`) or stock issue (`ISSUE`).
  Future<Either<Failure, StockMovementEntity>> recordReceiptOrIssue({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String warehouseId,
    required String productId,
    required String variantId,
    required String unitId,
    required bool isReceipt,
    int conversionFactorScaled = AppConstants.quantityScaleFactor,
    required int enteredQuantityScaled,
    int unitCostMinor = 0,
    required String idempotencyKey,
    String? referenceId,
    String? reasonNote,
  }) async {
    final permCheck = AuthorizationGuard.checkBranchPermission(
      context: accessContext,
      targetCompanyId: companyId,
      targetBranchId: branchId,
      requiredPermission: PermissionKeys.inventoryOperate,
    );
    if (permCheck.isLeft()) {
      return permCheck.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    if (enteredQuantityScaled <= 0 || conversionFactorScaled <= 0) {
      return const Left(
        ValidationFailure(
          code: 'ERR_INVALID_MOVEMENT_QTY',
          messageAr: 'الكمية المدخلة ومعامل تحويل الوحدة يجب أن تكون أكبر من الصفر.',
          messageEn: 'Entered quantity and unit conversion factor must be greater than zero.',
        ),
      );
    }

    if (unitCostMinor < 0) {
      return const Left(
        ValidationFailure(
          code: 'ERR_NEGATIVE_COST',
          messageAr: 'تكلفة الوحدة لا يمكن أن تكون سالبة.',
          messageEn: 'Unit cost cannot be negative.',
        ),
      );
    }

    if (idempotencyKey.trim().isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_MISSING_IDEMPOTENCY_KEY',
          messageAr: 'مفتاح عدم تكرار العملية (Idempotency Key) إلزامي.',
          messageEn: 'Idempotency key is required to prevent duplicate stock updates.',
        ),
      );
    }

    return _repository.recordStockMovement(
      accessContext: accessContext,
      companyId: companyId,
      branchId: branchId,
      warehouseId: warehouseId,
      productId: productId,
      variantId: variantId,
      unitId: unitId,
      movementType:
          isReceipt ? StockMovementType.receipt : StockMovementType.issue,
      conversionFactorScaled: conversionFactorScaled,
      enteredQuantityScaled: enteredQuantityScaled,
      unitCostMinor: unitCostMinor,
      referenceType: isReceipt ? 'DIRECT_RECEIPT' : 'DIRECT_ISSUE',
      referenceId: referenceId,
      idempotencyKey: idempotencyKey.trim(),
      reasonNote: reasonNote?.trim(),
    );
  }

  /// Records a stock adjustment (`ADJUSTMENT_IN` / `ADJUSTMENT_OUT`) or an
  /// `AUTHORIZED_CORRECTION`. Requires `PermissionKeys.inventoryAdjust` and a mandatory reason note.
  Future<Either<Failure, StockMovementEntity>> recordAuthorizedAdjustment({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String warehouseId,
    required String productId,
    required String variantId,
    required String unitId,
    required bool isAddition,
    bool isAuthorizedCorrection = false,
    int conversionFactorScaled = AppConstants.quantityScaleFactor,
    required int enteredQuantityScaled,
    required String reasonNote,
    required String idempotencyKey,
  }) async {
    final permCheck = AuthorizationGuard.checkBranchPermission(
      context: accessContext,
      targetCompanyId: companyId,
      targetBranchId: branchId,
      requiredPermission: PermissionKeys.inventoryAdjust,
    );
    if (permCheck.isLeft()) {
      return permCheck.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    if (reasonNote.trim().length < 3) {
      return const Left(
        ValidationFailure(
          code: 'ERR_ADJUSTMENT_REASON_REQUIRED',
          messageAr: 'يجب كتابة سبب واضح للتسوية أو التصحيح المخزني لأغراض التدقيق.',
          messageEn: 'A clear reason note is required for stock adjustments and corrections.',
        ),
      );
    }

    if (enteredQuantityScaled <= 0 || conversionFactorScaled <= 0) {
      return const Left(
        ValidationFailure(
          code: 'ERR_INVALID_ADJUSTMENT_QTY',
          messageAr: 'كمية التسوية يجب أن تكون أكبر من الصفر.',
          messageEn: 'Adjustment quantity must be greater than zero.',
        ),
      );
    }

    final movementType = isAuthorizedCorrection
        ? (isAddition
            ? StockMovementType.authorizedCorrection
            : StockMovementType.adjustmentOut)
        : (isAddition
            ? StockMovementType.adjustmentIn
            : StockMovementType.adjustmentOut);

    return _repository.recordStockMovement(
      accessContext: accessContext,
      companyId: companyId,
      branchId: branchId,
      warehouseId: warehouseId,
      productId: productId,
      variantId: variantId,
      unitId: unitId,
      movementType: movementType,
      conversionFactorScaled: conversionFactorScaled,
      enteredQuantityScaled: enteredQuantityScaled,
      unitCostMinor: 0,
      referenceType:
          isAuthorizedCorrection ? 'AUTHORIZED_CORRECTION' : 'MANUAL_ADJUSTMENT',
      idempotencyKey: idempotencyKey.trim(),
      reasonNote: reasonNote.trim(),
    );
  }

  /// Starts a new Stocktaking Session for a warehouse.
  Future<Either<Failure, StocktakingSessionEntity>> startStocktakingSession({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String warehouseId,
    required String sessionNumber,
    String? notes,
  }) async {
    final permCheck = AuthorizationGuard.checkBranchPermission(
      context: accessContext,
      targetCompanyId: companyId,
      targetBranchId: branchId,
      requiredPermission: PermissionKeys.inventoryOperate,
    );
    if (permCheck.isLeft()) {
      return permCheck.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    if (sessionNumber.trim().isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_INVALID_SESSION_NUMBER',
          messageAr: 'رقم جلسة الجرد إلزامي.',
          messageEn: 'Stocktaking session number is required.',
        ),
      );
    }

    return _repository.createStocktakingSession(
      accessContext: accessContext,
      companyId: companyId,
      branchId: branchId,
      warehouseId: warehouseId,
      sessionNumber: sessionNumber.trim().toUpperCase(),
      notes: notes?.trim(),
    );
  }

  /// Updates the physical counted quantity for a variant inside a DRAFT stocktaking session.
  Future<Either<Failure, StocktakingSessionEntity>> recordStocktakingCount({
    required AccessContext accessContext,
    required String companyId,
    required String sessionId,
    required String variantId,
    required int countedQtyScaled,
    String? reasonNote,
  }) async {
    if (countedQtyScaled < 0) {
      return const Left(
        ValidationFailure(
          code: 'ERR_NEGATIVE_COUNTED_QTY',
          messageAr: 'الكمية الفعلية المعدودة في الجرد لا يمكن أن تكون سالبة.',
          messageEn: 'Physical counted quantity in stocktaking cannot be negative.',
        ),
      );
    }

    return _repository.updateStocktakingLineCount(
      accessContext: accessContext,
      companyId: companyId,
      sessionId: sessionId,
      variantId: variantId,
      countedQtyScaled: countedQtyScaled,
      reasonNote: reasonNote?.trim(),
    );
  }

  /// Finalizes a stocktaking session and posts adjustment movements (`STOCKTAKE_ADJUSTMENT`).
  /// Requires `PermissionKeys.inventoryAdjust`.
  Future<Either<Failure, StocktakingSessionEntity>> finalizeStocktakingSession({
    required AccessContext accessContext,
    required String companyId,
    required String sessionId,
    required String idempotencyKey,
  }) async {
    final permCheck = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: companyId,
      requiredPermission: PermissionKeys.inventoryAdjust,
    );
    if (permCheck.isLeft()) {
      return permCheck.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    return _repository.completeStocktakingSession(
      accessContext: accessContext,
      companyId: companyId,
      sessionId: sessionId,
      idempotencyKey: idempotencyKey.trim(),
    );
  }

  /// Creates an inter-warehouse or inter-branch transfer in `DRAFT` status.
  Future<Either<Failure, StockTransferEntity>> createTransferDraft({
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
  }) async {
    final permCheck = AuthorizationGuard.checkBranchPermission(
      context: accessContext,
      targetCompanyId: companyId,
      targetBranchId: sourceBranchId,
      requiredPermission: PermissionKeys.inventoryOperate,
    );
    if (permCheck.isLeft()) {
      return permCheck.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    if (sourceWarehouseId == destinationWarehouseId) {
      return const Left(
        ValidationFailure(
          code: 'ERR_SAME_SOURCE_AND_DEST_WAREHOUSE',
          messageAr: 'لا يمكن إنشاء تحويل مخزني من المستودع إلى نفس المستودع.',
          messageEn: 'Source warehouse and destination warehouse cannot be the same.',
        ),
      );
    }

    if (transferNumber.trim().isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_EMPTY_TRANSFER_NUMBER',
          messageAr: 'رقم مستند التحويل إلزامي.',
          messageEn: 'Transfer document number is required.',
        ),
      );
    }

    if (items.isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_EMPTY_TRANSFER_ITEMS',
          messageAr: 'يجب إضافة صنف واحد على الأقل إلى مستند التحويل.',
          messageEn: 'Transfer must contain at least one item.',
        ),
      );
    }

    for (final item in items) {
      if (item.unitQuantityScaled <= 0 || item.conversionFactorScaled <= 0) {
        return const Left(
          ValidationFailure(
            code: 'ERR_INVALID_TRANSFER_ITEM_QTY',
            messageAr: 'كميات أصناف التحويل ومعاملات التحويل يجب أن تكون أكبر من الصفر.',
            messageEn: 'Transfer item quantities and conversion factors must be > 0.',
          ),
        );
      }
      final baseQty = UnitConversionCalculator.toBaseQuantityScaled(
        unitQuantityScaled: item.unitQuantityScaled,
        conversionFactorScaled: item.conversionFactorScaled,
      );
      if (baseQty <= 0) {
        return const Left(
          ValidationFailure(
            code: 'ERR_ZERO_BASE_TRANSFER_QTY',
            messageAr: 'الكمية الأساسية المحولة غير صالحة.',
            messageEn: 'Converted base quantity must be > 0.',
          ),
        );
      }
    }

    return _repository.createStockTransferDraft(
      accessContext: accessContext,
      companyId: companyId,
      transferNumber: transferNumber.trim().toUpperCase(),
      sourceBranchId: sourceBranchId,
      sourceWarehouseId: sourceWarehouseId,
      destinationBranchId: destinationBranchId,
      destinationWarehouseId: destinationWarehouseId,
      items: items,
      idempotencyKey: idempotencyKey.trim(),
      notes: notes?.trim(),
    );
  }

  /// Dispatches a `DRAFT` transfer (`DRAFT -> DISPATCHED`).
  /// Deducts stock from the source warehouse only. Destination stock is NOT increased until receipt!
  Future<Either<Failure, StockTransferEntity>> dispatchTransfer({
    required AccessContext accessContext,
    required String companyId,
    required String transferId,
    required String idempotencyKey,
  }) {
    return _repository.dispatchStockTransfer(
      accessContext: accessContext,
      companyId: companyId,
      transferId: transferId,
      idempotencyKey: idempotencyKey.trim(),
    );
  }

  /// Confirms receipt of a `DISPATCHED` transfer (`DISPATCHED -> RECEIVED`).
  /// Increases stock in the destination warehouse inside an ACID transaction.
  Future<Either<Failure, StockTransferEntity>> confirmTransferReceipt({
    required AccessContext accessContext,
    required String companyId,
    required String transferId,
    required String idempotencyKey,
  }) {
    return _repository.receiveStockTransfer(
      accessContext: accessContext,
      companyId: companyId,
      transferId: transferId,
      idempotencyKey: idempotencyKey.trim(),
    );
  }

  /// Cancels a `DRAFT` or `DISPATCHED` transfer (`-> CANCELLED`).
  /// If `DISPATCHED`, restores stock to the source warehouse via `TRANSFER_CANCEL_RETURN`.
  Future<Either<Failure, StockTransferEntity>> cancelTransfer({
    required AccessContext accessContext,
    required String companyId,
    required String transferId,
    required String reasonNote,
    required String idempotencyKey,
  }) async {
    if (reasonNote.trim().isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_TRANSFER_CANCEL_REASON_REQUIRED',
          messageAr: 'يرجى تحديد سبب إلغاء التحويل المخزني.',
          messageEn: 'Cancellation reason is required.',
        ),
      );
    }

    return _repository.cancelStockTransfer(
      accessContext: accessContext,
      companyId: companyId,
      transferId: transferId,
      reasonNote: reasonNote.trim(),
      idempotencyKey: idempotencyKey.trim(),
    );
  }
}
