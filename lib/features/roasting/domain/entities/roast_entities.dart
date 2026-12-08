import 'package:bizflow/core/config/app_constants.dart';

/// Lifecycle of a coffee roast batch.
/// DRAFT -> ROASTING -> COOLING -> COMPLETED, or CANCELLED from any
/// pre-completion state. Stock is only touched on COMPLETED.
enum RoastBatchStatus {
  draft('DRAFT'),
  roasting('ROASTING'),
  cooling('COOLING'),
  completed('COMPLETED'),
  cancelled('CANCELLED');

  final String code;
  const RoastBatchStatus(this.code);

  static RoastBatchStatus fromCode(String code) {
    return RoastBatchStatus.values.firstWhere(
      (s) => s.code == code,
      orElse: () => RoastBatchStatus.draft,
    );
  }

  bool get isOpen =>
      this == RoastBatchStatus.draft ||
      this == RoastBatchStatus.roasting ||
      this == RoastBatchStatus.cooling;

  String labelAr() {
    switch (this) {
      case RoastBatchStatus.draft:
        return 'مسودة';
      case RoastBatchStatus.roasting:
        return 'جاري التحميص';
      case RoastBatchStatus.cooling:
        return 'تبريد';
      case RoastBatchStatus.completed:
        return 'مكتمل';
      case RoastBatchStatus.cancelled:
        return 'ملغي';
    }
  }
}

/// Roast level on the profile. Purely descriptive; the target drop temperature
/// and weight-loss target carry the real control values.
enum RoastLevel {
  light('LIGHT'),
  medium('MEDIUM'),
  mediumDark('MEDIUM_DARK'),
  dark('DARK');

  final String code;
  const RoastLevel(this.code);

  static RoastLevel fromCode(String code) {
    return RoastLevel.values.firstWhere(
      (l) => l.code == code,
      orElse: () => RoastLevel.medium,
    );
  }

  String labelAr() {
    switch (this) {
      case RoastLevel.light:
        return 'فاتح';
      case RoastLevel.medium:
        return 'وسط';
      case RoastLevel.mediumDark:
        return 'وسط غامق';
      case RoastLevel.dark:
        return 'غامق';
    }
  }
}

/// A reusable roast recipe: charge temperature, target drop temperature,
/// target duration and the expected weight loss (the yield benchmark).
class RoastProfileEntity {
  final String id;
  final String companyId;
  final String branchId;
  final String code;
  final String nameAr;
  final String? nameEn;
  final RoastLevel roastLevel;
  final int chargeTempCMilli;
  final int targetDropTempCMilli;
  final int targetDurationSeconds;
  final int targetWeightLossBps;
  final String? notes;
  final bool isActive;

  const RoastProfileEntity({
    required this.id,
    required this.companyId,
    required this.branchId,
    required this.code,
    required this.nameAr,
    this.nameEn,
    required this.roastLevel,
    required this.chargeTempCMilli,
    required this.targetDropTempCMilli,
    required this.targetDurationSeconds,
    required this.targetWeightLossBps,
    this.notes,
    this.isActive = true,
  });

  /// Target roasted weight as a fraction of green weight, in basis points.
  int get targetYieldBps => 10000 - targetWeightLossBps;

  String get chargeTempLabel => (chargeTempCMilli / 1000).toStringAsFixed(1);
  String get dropTempLabel => (targetDropTempCMilli / 1000).toStringAsFixed(1);
  String get targetLossLabel => (targetWeightLossBps / 100).toStringAsFixed(2);
}

/// One green-bean lot consumed by a batch.
class RoastBatchInputEntity {
  final String id;
  final String productId;
  final String productNameAr;
  final int quantityScaled;
  final int unitCostMinor;
  final int totalCostMinor;
  final String? notes;

  const RoastBatchInputEntity({
    required this.id,
    required this.productId,
    required this.productNameAr,
    required this.quantityScaled,
    required this.unitCostMinor,
    required this.totalCostMinor,
    this.notes,
  });

  double get quantityKg => quantityScaled / AppConstants.quantityScaleFactor;
}

/// One roasted output lot produced by a batch.
class RoastBatchOutputEntity {
  final String id;
  final String productId;
  final String productNameAr;
  final int quantityScaled;
  final int unitCostMinor;

  const RoastBatchOutputEntity({
    required this.id,
    required this.productId,
    required this.productNameAr,
    required this.quantityScaled,
    required this.unitCostMinor,
  });

  double get quantityKg => quantityScaled / AppConstants.quantityScaleFactor;
}

/// A single roast run: what went in, what came out, how much was lost and what
/// it cost. Yield is derived, never stored as a float.
class RoastBatchEntity {
  final String id;
  final String companyId;
  final String branchId;
  final String warehouseId;
  final String batchNumber;
  final String? profileId;
  final String? profileNameAr;
  final String greenProductId;
  final String greenProductNameAr;
  final String? roastedProductId;
  final String? roastedProductNameAr;
  final String? machineCode;
  final String? operatorUserId;
  final String operatorNameSnapshot;
  final RoastBatchStatus status;
  final int? chargeTempCMilli;
  final int? dropTempCMilli;
  final int? startedAt;
  final int? finishedAt;
  final int? durationSeconds;
  final int greenWeightScaled;
  final int roastedWeightScaled;
  final int weightLossScaled;
  final int weightLossBps;
  final int plannedYieldBps;
  final int yieldVarianceBps;
  final int totalCostMinor;
  final int costPerKgMinor;
  final String? roastNotes;
  final int? cuppingScoreBps;
  final bool stockApplied;
  final int createdAt;
  final int updatedAt;

  const RoastBatchEntity({
    required this.id,
    required this.companyId,
    required this.branchId,
    required this.warehouseId,
    required this.batchNumber,
    this.profileId,
    this.profileNameAr,
    required this.greenProductId,
    required this.greenProductNameAr,
    this.roastedProductId,
    this.roastedProductNameAr,
    this.machineCode,
    this.operatorUserId,
    this.operatorNameSnapshot = '',
    required this.status,
    this.chargeTempCMilli,
    this.dropTempCMilli,
    this.startedAt,
    this.finishedAt,
    this.durationSeconds,
    this.greenWeightScaled = 0,
    this.roastedWeightScaled = 0,
    this.weightLossScaled = 0,
    this.weightLossBps = 0,
    this.plannedYieldBps = 0,
    this.yieldVarianceBps = 0,
    this.totalCostMinor = 0,
    this.costPerKgMinor = 0,
    this.roastNotes,
    this.cuppingScoreBps,
    this.stockApplied = false,
    required this.createdAt,
    required this.updatedAt,
  });

  double get greenWeightKg =>
      greenWeightScaled / AppConstants.quantityScaleFactor;
  double get roastedWeightKg =>
      roastedWeightScaled / AppConstants.quantityScaleFactor;
  double get weightLossKg => weightLossScaled / AppConstants.quantityScaleFactor;
  double get weightLossPercent => weightLossBps / 100;
  double get yieldPercent => (10000 - weightLossBps) / 100;
  double get plannedYieldPercent => plannedYieldBps / 100;

  /// Positive when the batch yielded more than the profile planned.
  double get yieldVariancePercent => yieldVarianceBps / 100;
}

/// Aggregated numbers for the roasting page header.
class RoastSummaryEntity {
  final int batchesThisMonth;
  final int greenWeightScaledThisMonth;
  final int roastedWeightScaledThisMonth;
  final int averageYieldBps;
  final int totalCostMinorThisMonth;
  final int openBatches;
  final int outOfTargetBatches;

  const RoastSummaryEntity({
    this.batchesThisMonth = 0,
    this.greenWeightScaledThisMonth = 0,
    this.roastedWeightScaledThisMonth = 0,
    this.averageYieldBps = 0,
    this.totalCostMinorThisMonth = 0,
    this.openBatches = 0,
    this.outOfTargetBatches = 0,
  });

  double get averageYieldPercent => averageYieldBps / 100;
  double get greenWeightKgThisMonth =>
      greenWeightScaledThisMonth / AppConstants.quantityScaleFactor;
  double get roastedWeightKgThisMonth =>
      roastedWeightScaledThisMonth / AppConstants.quantityScaleFactor;
}

/// A selectable inventory product with its resolved default variant and unit,
/// so the roasting screen can post stock movements without asking the user for
/// variant and unit ids.
class RoastProductOption {
  final String productId;
  final String variantId;
  final String unitId;
  final String nameAr;
  final String sku;
  final int availableScaled;
  final int weightedAvgCostScaled;

  const RoastProductOption({
    required this.productId,
    required this.variantId,
    required this.unitId,
    required this.nameAr,
    required this.sku,
    this.availableScaled = 0,
    this.weightedAvgCostScaled = 0,
  });

  double get availableKg => availableScaled / AppConstants.quantityScaleFactor;

  /// Weighted average cost per base unit, in minor currency units.
  /// `stock_balances.weighted_avg_cost_scaled` is stored in minor units per base
  /// unit (not scaled by 1e4) — see `InventoryRepositoryImpl.recordStockMovement`.
  int get unitCostMinor => weightedAvgCostScaled;
}
