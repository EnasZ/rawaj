import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/roasting/domain/entities/roast_entities.dart';

/// Domain contract for the coffee roasting module.
///
/// The module owns roast profiles and roast batches. It never writes stock
/// balances directly: completing a batch posts two inventory movements
/// (`ISSUE` for green beans, `RECEIPT` for roasted output) through
/// `IInventoryRepository.recordStockMovement`, so the immutable stock ledger
/// stays the single source of truth for quantities and weighted average cost.
abstract interface class IRoastingRepository {
  Future<Either<Failure, List<RoastProfileEntity>>> getProfiles({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
  });

  Future<Either<Failure, RoastProfileEntity>> createProfile({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String code,
    required String nameAr,
    String? nameEn,
    required RoastLevel roastLevel,
    required int chargeTempCMilli,
    required int targetDropTempCMilli,
    required int targetDurationSeconds,
    required int targetWeightLossBps,
    String? notes,
  });

  /// Products that can be selected as green beans or roasted output, with their
  /// resolved default variant, base unit and current warehouse balance.
  Future<Either<Failure, List<RoastProductOption>>> getSelectableProducts({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String warehouseId,
    String? searchQuery,
  });

  Future<Either<Failure, List<RoastBatchEntity>>> getBatches({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
    RoastBatchStatus? statusFilter,
    int limit = 100,
  });

  Future<Either<Failure, RoastBatchEntity>> getBatchById({
    required AccessContext accessContext,
    required String companyId,
    required String batchId,
  });

  Future<Either<Failure, List<RoastBatchInputEntity>>> getBatchInputs({
    required AccessContext accessContext,
    required String companyId,
    required String batchId,
  });

  Future<Either<Failure, RoastSummaryEntity>> getSummary({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
  });

  /// Creates a DRAFT batch with its green-bean inputs. No stock is moved yet.
  Future<Either<Failure, RoastBatchEntity>> createDraftBatch({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String warehouseId,
    required String greenProductId,
    String? roastedProductId,
    String? profileId,
    required int greenWeightScaled,
    int? chargeTempCMilli,
    String? machineCode,
    String? operatorUserId,
    String operatorNameSnapshot,
    String? notes,
  });

  Future<Either<Failure, RoastBatchEntity>> startBatch({
    required AccessContext accessContext,
    required String companyId,
    required String batchId,
    int? chargeTempCMilli,
  });

  Future<Either<Failure, RoastBatchEntity>> markCooling({
    required AccessContext accessContext,
    required String companyId,
    required String batchId,
    int? dropTempCMilli,
  });

  /// Finishes the batch: computes weight loss and yield against the profile
  /// target, posts the two stock movements, and marks the batch COMPLETED.
  ///
  /// Idempotent: the stock movements carry deterministic idempotency keys
  /// (`roast-green-<batchId>` / `roast-roasted-<batchId>`), so calling this
  /// twice — or replaying after a crash — never moves stock twice.
  Future<Either<Failure, RoastBatchEntity>> completeBatch({
    required AccessContext accessContext,
    required String companyId,
    required String batchId,
    required int roastedWeightScaled,
    int? dropTempCMilli,
    String? roastedProductId,
    String? roastNotes,
    int? cuppingScoreBps,
  });

  Future<Either<Failure, RoastBatchEntity>> cancelBatch({
    required AccessContext accessContext,
    required String companyId,
    required String batchId,
    required String reason,
  });
}
