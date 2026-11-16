import 'package:bizflow/core/config/app_constants.dart';

/// Canonical Stock Movement Types for BizFlow's immutable inventory ledger.
enum StockMovementType {
  receipt('RECEIPT'),
  issue('ISSUE'),
  adjustmentIn('ADJUSTMENT_IN'),
  adjustmentOut('ADJUSTMENT_OUT'),
  stocktakeAdjustment('STOCKTAKE_ADJUSTMENT'),
  transferOut('TRANSFER_OUT'),
  transferIn('TRANSFER_IN'),
  transferCancelReturn('TRANSFER_CANCEL_RETURN'),
  authorizedCorrection('AUTHORIZED_CORRECTION'),
  posSale('POS_SALE'),
  posReturn('POS_RETURN'),
  posVoidReversal('POS_VOID_REVERSAL'),
  purchaseReceipt('PURCHASE_RECEIPT'),
  purchaseReturn('PURCHASE_RETURN'),
  kitchenConsumption('KITCHEN_CONSUMPTION'),
  kitchenCancelReversal('KITCHEN_CANCEL_REVERSAL'),
  kitchenWaste('KITCHEN_WASTE');

  static const StockMovementType manualIssue = issue;
  static const StockMovementType openingBalance = receipt;

  final String code;
  const StockMovementType(this.code);

  static StockMovementType fromCode(String raw) {
    return StockMovementType.values.firstWhere(
      (e) => e.code == raw,
      orElse: () => StockMovementType.adjustmentIn,
    );
  }

  String labelAr() {
    switch (this) {
      case StockMovementType.receipt:
        return 'توريد / استلام مخزني';
      case StockMovementType.issue:
        return 'صرف مخزني';
      case StockMovementType.adjustmentIn:
        return 'تسوية زيادة';
      case StockMovementType.adjustmentOut:
        return 'تسوية عجز';
      case StockMovementType.stocktakeAdjustment:
        return 'تسوية جرد فعلي';
      case StockMovementType.transferOut:
        return 'صرف تحويل بين المستودعات';
      case StockMovementType.transferIn:
        return 'استلام تحويل مخزني';
      case StockMovementType.transferCancelReturn:
        return 'استرداد تحويل ملغى';
      case StockMovementType.authorizedCorrection:
        return 'تصحيح مخزني معتمد';
      case StockMovementType.posSale:
        return 'مبيعات نقطة البيع (POS)';
      case StockMovementType.posReturn:
        return 'مرتجع مبيعات نقطة البيع';
      case StockMovementType.posVoidReversal:
        return 'إلغاء / عكس فاتورة مبيعات';
      case StockMovementType.purchaseReceipt:
        return 'استلام فاتورة مشتريات';
      case StockMovementType.purchaseReturn:
        return 'مرتجع مشتريات للمورد';
      case StockMovementType.kitchenConsumption:
        return 'استهلاك مكونات تحضير مطبخ / كافيه';
      case StockMovementType.kitchenCancelReversal:
        return 'استرداد مكونات طلب مطبخ ملغى';
      case StockMovementType.kitchenWaste:
        return 'إتلاف / هدر مطبخ ومكونات';
    }
  }
}

/// Lifecycle statuses for Inter-Warehouse and Inter-Branch Transfers.
enum StockTransferStatus {
  draft('DRAFT'),
  dispatched('DISPATCHED'),
  received('RECEIVED'),
  cancelled('CANCELLED');

  final String code;
  const StockTransferStatus(this.code);

  static StockTransferStatus fromCode(String raw) {
    return StockTransferStatus.values.firstWhere(
      (e) => e.code == raw,
      orElse: () => StockTransferStatus.draft,
    );
  }

  String labelAr() {
    switch (this) {
      case StockTransferStatus.draft:
        return 'مسودة (Draft)';
      case StockTransferStatus.dispatched:
        return 'تم الإرسال / بالطريق (Dispatched)';
      case StockTransferStatus.received:
        return 'تم الاستلام (Received)';
      case StockTransferStatus.cancelled:
        return 'ملغى (Cancelled)';
    }
  }
}

/// Lifecycle statuses for Stocktaking (Physical Inventory Count) sessions.
enum StocktakingStatus {
  draft('DRAFT'),
  completed('COMPLETED'),
  cancelled('CANCELLED');

  final String code;
  const StocktakingStatus(this.code);

  static StocktakingStatus fromCode(String raw) {
    return StocktakingStatus.values.firstWhere(
      (e) => e.code == raw,
      orElse: () => StocktakingStatus.draft,
    );
  }

  String labelAr() {
    switch (this) {
      case StocktakingStatus.draft:
        return 'قيد الجرد والمراجعة';
      case StocktakingStatus.completed:
        return 'معتمد ومطابق للمخزون';
      case StocktakingStatus.cancelled:
        return 'ملغى';
    }
  }
}

/// Enriched stock balance record by Company, Branch, Warehouse, Product, and Variant.
class WarehouseStockBalanceEntity {
  final String id;
  final String companyId;
  final String branchId;
  final String branchNameAr;
  final String warehouseId;
  final String warehouseNameAr;
  final String productId;
  final String productSku;
  final String productNameAr;
  final String variantId;
  final String variantCode;
  final String variantNameAr;
  final String baseUnitId;
  final String baseUnitCode;
  final String baseUnitNameAr;
  final int quantityOnHandScaled;
  final int reservedQuantityScaled;
  final int weightedAvgCostScaled;
  final int reorderLevelScaled;
  final int lastMovementAt;

  const WarehouseStockBalanceEntity({
    required this.id,
    required this.companyId,
    required this.branchId,
    required this.branchNameAr,
    required this.warehouseId,
    required this.warehouseNameAr,
    required this.productId,
    required this.productSku,
    required this.productNameAr,
    required this.variantId,
    required this.variantCode,
    required this.variantNameAr,
    required this.baseUnitId,
    required this.baseUnitCode,
    required this.baseUnitNameAr,
    required this.quantityOnHandScaled,
    required this.reservedQuantityScaled,
    required this.weightedAvgCostScaled,
    required this.reorderLevelScaled,
    required this.lastMovementAt,
  });

  int get onHandScaled => quantityOnHandScaled;

  int get availableQuantityScaled =>
      quantityOnHandScaled - reservedQuantityScaled;

  double get quantityOnHandDouble =>
      quantityOnHandScaled / AppConstants.quantityScaleFactor;

  double get reorderLevelDouble =>
      reorderLevelScaled / AppConstants.quantityScaleFactor;

  bool get isBelowReorderThreshold =>
      reorderLevelScaled > 0 && quantityOnHandScaled <= reorderLevelScaled;

  int get reorderShortageScaled => isBelowReorderThreshold
      ? (reorderLevelScaled - quantityOnHandScaled)
      : 0;
}

/// Immutable stock movement record linking every balance change to an auditable cause.
class StockMovementEntity {
  final String id;
  final String companyId;
  final String branchId;
  final String warehouseId;
  final String warehouseNameAr;
  final String productId;
  final String productSku;
  final String productNameAr;
  final String variantId;
  final String variantCode;
  final String variantNameAr;
  final String unitId;
  final String unitCode;
  final StockMovementType movementType;
  final int conversionFactorScaled;
  final int enteredQuantityScaled;
  final int quantityDeltaScaled;
  final int balanceBeforeScaled;
  final int balanceAfterScaled;
  final int unitCostMinor;
  final String referenceType;
  final String? referenceId;
  final String idempotencyKey;
  final String? reasonNote;
  final String actorUserId;
  final int createdAt;

  const StockMovementEntity({
    required this.id,
    required this.companyId,
    required this.branchId,
    required this.warehouseId,
    required this.warehouseNameAr,
    required this.productId,
    required this.productSku,
    required this.productNameAr,
    required this.variantId,
    required this.variantCode,
    required this.variantNameAr,
    required this.unitId,
    required this.unitCode,
    required this.movementType,
    required this.conversionFactorScaled,
    required this.enteredQuantityScaled,
    required this.quantityDeltaScaled,
    required this.balanceBeforeScaled,
    required this.balanceAfterScaled,
    required this.unitCostMinor,
    required this.referenceType,
    this.referenceId,
    required this.idempotencyKey,
    this.reasonNote,
    required this.actorUserId,
    required this.createdAt,
  });

  bool get isInflow => quantityDeltaScaled > 0;
}

/// Stocktaking session header and line items with clear discrepancy indicators.
class StocktakingSessionEntity {
  final String id;
  final String companyId;
  final String branchId;
  final String warehouseId;
  final String warehouseNameAr;
  final String sessionNumber;
  final StocktakingStatus status;
  final String? notes;
  final String createdByUserId;
  final String? completedByUserId;
  final int createdAt;
  final int? completedAt;
  final List<StocktakingLineEntity> lines;

  const StocktakingSessionEntity({
    required this.id,
    required this.companyId,
    required this.branchId,
    required this.warehouseId,
    required this.warehouseNameAr,
    required this.sessionNumber,
    required this.status,
    this.notes,
    required this.createdByUserId,
    this.completedByUserId,
    required this.createdAt,
    this.completedAt,
    this.lines = const [],
  });

  int get discrepancyLineCount =>
      lines.where((l) => l.discrepancyQtyScaled != 0).length;
}

class StocktakingLineEntity {
  final String id;
  final String companyId;
  final String sessionId;
  final String productId;
  final String productSku;
  final String productNameAr;
  final String variantId;
  final String variantCode;
  final String variantNameAr;
  final String baseUnitNameAr;
  final int expectedQtyScaled;
  final int countedQtyScaled;
  final int discrepancyQtyScaled;
  final String? reasonNote;
  final int updatedAt;

  const StocktakingLineEntity({
    required this.id,
    required this.companyId,
    required this.sessionId,
    required this.productId,
    required this.productSku,
    required this.productNameAr,
    required this.variantId,
    required this.variantCode,
    required this.variantNameAr,
    required this.baseUnitNameAr,
    required this.expectedQtyScaled,
    required this.countedQtyScaled,
    required this.discrepancyQtyScaled,
    this.reasonNote,
    required this.updatedAt,
  });

  bool get hasDiscrepancy => discrepancyQtyScaled != 0;
  bool get isSurplus => discrepancyQtyScaled > 0;
  bool get isShortage => discrepancyQtyScaled < 0;
}

/// Inter-warehouse or Inter-branch Stock Transfer aggregate.
class StockTransferEntity {
  final String id;
  final String companyId;
  final String transferNumber;
  final String sourceBranchId;
  final String sourceBranchNameAr;
  final String sourceWarehouseId;
  final String sourceWarehouseNameAr;
  final String destinationBranchId;
  final String destinationBranchNameAr;
  final String destinationWarehouseId;
  final String destinationWarehouseNameAr;
  final StockTransferStatus status;
  final String? notes;
  final String idempotencyKey;
  final String createdByUserId;
  final String? dispatchedByUserId;
  final String? receivedByUserId;
  final String? cancelledByUserId;
  final int createdAt;
  final int? dispatchedAt;
  final int? receivedAt;
  final int? cancelledAt;
  final List<StockTransferItemEntity> items;

  const StockTransferEntity({
    required this.id,
    required this.companyId,
    required this.transferNumber,
    required this.sourceBranchId,
    required this.sourceBranchNameAr,
    required this.sourceWarehouseId,
    required this.sourceWarehouseNameAr,
    required this.destinationBranchId,
    required this.destinationBranchNameAr,
    required this.destinationWarehouseId,
    required this.destinationWarehouseNameAr,
    required this.status,
    this.notes,
    required this.idempotencyKey,
    required this.createdByUserId,
    this.dispatchedByUserId,
    this.receivedByUserId,
    this.cancelledByUserId,
    required this.createdAt,
    this.dispatchedAt,
    this.receivedAt,
    this.cancelledAt,
    this.items = const [],
  });

  StockTransferEntity get transfer => this;

  bool get isInterBranch => sourceBranchId != destinationBranchId;
}

class StockTransferItemEntity {
  final String id;
  final String companyId;
  final String transferId;
  final String productId;
  final String productSku;
  final String productNameAr;
  final String variantId;
  final String variantCode;
  final String variantNameAr;
  final String unitId;
  final String unitNameAr;
  final int conversionFactorScaled;
  final int unitQuantityScaled;
  final int baseQuantityScaled;
  final int unitCostMinor;
  final String? notes;

  const StockTransferItemEntity({
    required this.id,
    required this.companyId,
    required this.transferId,
    required this.productId,
    required this.productSku,
    required this.productNameAr,
    required this.variantId,
    required this.variantCode,
    required this.variantNameAr,
    required this.unitId,
    required this.unitNameAr,
    required this.conversionFactorScaled,
    required this.unitQuantityScaled,
    required this.baseQuantityScaled,
    this.unitCostMinor = 0,
    this.notes,
  });
}

class StockTransferDraftItemInput {
  final String productId;
  final String variantId;
  final String unitId;
  final int conversionFactorScaled;
  final int unitQuantityScaled;
  final int unitCostMinor;
  final String? notes;

  const StockTransferDraftItemInput({
    required this.productId,
    required this.variantId,
    required this.unitId,
    this.conversionFactorScaled = AppConstants.quantityScaleFactor,
    required this.unitQuantityScaled,
    this.unitCostMinor = 0,
    this.notes,
  });
}

typedef StockTransferItemInput = StockTransferDraftItemInput;

class CreateStockTransferInput {
  final String companyId;
  final String? transferNumber;
  final String sourceBranchId;
  final String sourceWarehouseId;
  final String destinationBranchId;
  final String destinationWarehouseId;
  final List<StockTransferDraftItemInput> items;
  final String idempotencyKey;
  final String? notes;

  const CreateStockTransferInput({
    required this.companyId,
    this.transferNumber,
    required this.sourceBranchId,
    required this.sourceWarehouseId,
    required this.destinationBranchId,
    required this.destinationWarehouseId,
    required this.items,
    required this.idempotencyKey,
    this.notes,
  });
}

class RecordStockMovementInput {
  final String companyId;
  final String branchId;
  final String warehouseId;
  final String productId;
  final String variantId;
  final String unitId;
  final StockMovementType movementType;
  final int conversionFactorScaled;
  final int enteredQuantityScaled;
  final int unitCostMinor;
  final String referenceType;
  final String? referenceId;
  final String idempotencyKey;
  final String? reasonNote;

  const RecordStockMovementInput({
    required this.companyId,
    required this.branchId,
    required this.warehouseId,
    required this.productId,
    required this.variantId,
    required this.unitId,
    required this.movementType,
    this.conversionFactorScaled = AppConstants.quantityScaleFactor,
    required this.enteredQuantityScaled,
    this.unitCostMinor = 0,
    this.referenceType = 'MANUAL',
    this.referenceId,
    required this.idempotencyKey,
    this.reasonNote,
  });
}

/// Reconciliation report verifying that stock_balances match the sum of stock_movements.
class WarehouseReconciliationReport {
  final String companyId;
  final String warehouseId;
  final int checkedVariantsCount;
  final bool isConsistent;
  final List<String> mismatchedVariantIds;

  const WarehouseReconciliationReport({
    required this.companyId,
    required this.warehouseId,
    required this.checkedVariantsCount,
    required this.isConsistent,
    required this.mismatchedVariantIds,
  });
}
