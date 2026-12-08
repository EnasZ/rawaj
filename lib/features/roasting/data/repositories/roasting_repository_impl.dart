import 'package:drift/drift.dart' show QueryRow, Variable;
import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/database/app_database.dart';
import 'package:bizflow/core/error/exceptions.dart';
import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/core/utils/id_generator.dart';
import 'package:bizflow/features/inventory/domain/entities/inventory_entities.dart';
import 'package:bizflow/features/inventory/domain/repositories/i_inventory_repository.dart';
import 'package:bizflow/features/roasting/domain/entities/roast_entities.dart';
import 'package:bizflow/features/roasting/domain/repositories/i_roasting_repository.dart';

/// SQLite implementation of the coffee roasting module.
///
/// Design notes:
/// - Quantities are stored as integers scaled by 1e4 (`AppConstants.quantityScaleFactor`),
///   money as integer minor units. No floating point is used anywhere in the
///   calculation path.
/// - Temperatures are stored in milli-degrees Celsius (integer).
/// - Weight loss and yield are stored in basis points, so `yield_bps + weight_loss_bps == 10000`
///   always holds for a completed batch.
/// - Stock is never written here directly. Completion delegates to
///   [IInventoryRepository.recordStockMovement] with deterministic idempotency
///   keys, which keeps the immutable stock ledger authoritative and makes the
///   operation safe to replay after a crash or an offline retry.
class RoastingRepositoryImpl implements IRoastingRepository {
  final AppDatabase _db;
  final IInventoryRepository _inventory;

  const RoastingRepositoryImpl(this._db, this._inventory);

  static const int _scale = AppConstants.quantityScaleFactor;

  // --------------------------------------------------------------- profiles

  @override
  Future<Either<Failure, List<RoastProfileEntity>>> getProfiles({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
  }) async {
    try {
      AuthorizationGuard.enforcePermission(
        accessContext,
        PermissionKeys.roastingOperate,
      );
      if (accessContext.actorCompanyId != companyId) {
        return const Left(TenantIsolationFailure());
      }
      final rows = await _db.customSelect(
        '''
        SELECT id, company_id, branch_id, code, name_ar, name_en, roast_level,
               charge_temp_c_milli, target_drop_temp_c_milli,
               target_duration_seconds, target_weight_loss_bps, notes, is_active
        FROM roast_profiles
        WHERE company_id = ? AND deleted_at IS NULL
          ${branchId != null ? 'AND branch_id = ?' : ''}
        ORDER BY is_active DESC, name_ar ASC;
        ''',
        variables: [
          Variable.withString(companyId),
          if (branchId != null) Variable.withString(branchId),
        ],
      ).get();
      return Right(rows.map(_profileFromRow).toList());
    } on UnauthorizedAccessException catch (e) {
      return Left(
        AuthorizationFailure(
          requiredPermission: PermissionKeys.roastingOperate,
          messageAr: e.message,
        ),
      );
    } catch (e) {
      return Left(_dbFailure('ERR_ROAST_PROFILES_LOAD', e));
    }
  }

  @override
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
  }) async {
    try {
      AuthorizationGuard.enforcePermission(
        accessContext,
        PermissionKeys.roastingManageProfiles,
      );
      final cleanCode = code.trim().toUpperCase();
      final cleanName = nameAr.trim();
      if (cleanCode.isEmpty || cleanName.isEmpty) {
        return const Left(
          ValidationFailure(
            code: 'ERR_ROAST_PROFILE_REQUIRED_FIELDS',
            messageAr: 'كود الوصفة واسمها مطلوبان.',
            messageEn: 'Profile code and name are required.',
          ),
        );
      }
      if (targetWeightLossBps < 0 || targetWeightLossBps >= 10000) {
        return const Left(
          ValidationFailure(
            code: 'ERR_ROAST_PROFILE_INVALID_LOSS',
            messageAr: 'نسبة الفقد المستهدفة يجب أن تكون بين 0% و100%.',
            messageEn: 'Target weight loss must be between 0% and 100%.',
          ),
        );
      }
      if (targetDropTempCMilli <= chargeTempCMilli) {
        return const Left(
          ValidationFailure(
            code: 'ERR_ROAST_PROFILE_INVALID_TEMP',
            messageAr: 'حرارة السحب يجب أن تكون أعلى من حرارة الشحن.',
            messageEn: 'Drop temperature must be higher than charge temperature.',
          ),
        );
      }

      final duplicate = await _db.customSelect(
        'SELECT id FROM roast_profiles WHERE company_id = ? AND code = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(cleanCode),
        ],
      ).get();
      if (duplicate.isNotEmpty) {
        return const Left(
          ConflictFailure(
            code: 'ERR_ROAST_PROFILE_DUPLICATE_CODE',
            messageAr: 'يوجد وصفة تحميص أخرى بنفس الكود.',
            messageEn: 'Another roast profile already uses this code.',
          ),
        );
      }

      final now = DateTime.now().millisecondsSinceEpoch;
      final id = IdGenerator.newUuidV7();
      await _db.customStatement(
        '''
        INSERT INTO roast_profiles (
          id, company_id, branch_id, code, name_ar, name_en, roast_level,
          charge_temp_c_milli, target_drop_temp_c_milli, target_duration_seconds,
          target_weight_loss_bps, notes, is_active, created_at, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1, ?, ?);
        ''',
        [
          id,
          companyId,
          branchId,
          cleanCode,
          cleanName,
          nameEn,
          roastLevel.code,
          chargeTempCMilli,
          targetDropTempCMilli,
          targetDurationSeconds,
          targetWeightLossBps,
          notes,
          now,
          now,
        ],
      );

      final created = await _db.customSelect(
        'SELECT * FROM roast_profiles WHERE company_id = ? AND id = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(id),
        ],
      ).get();
      return Right(_profileFromRow(created.first));
    } on UnauthorizedAccessException catch (e) {
      return Left(
        AuthorizationFailure(
          requiredPermission: PermissionKeys.roastingManageProfiles,
          messageAr: e.message,
        ),
      );
    } catch (e) {
      return Left(_dbFailure('ERR_ROAST_PROFILE_CREATE', e));
    }
  }

  // --------------------------------------------------------------- products

  @override
  Future<Either<Failure, List<RoastProductOption>>> getSelectableProducts({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String warehouseId,
    String? searchQuery,
  }) async {
    try {
      AuthorizationGuard.enforcePermission(
        accessContext,
        PermissionKeys.roastingOperate,
      );
      final query = (searchQuery ?? '').trim();
      final rows = await _db.customSelect(
        '''
        SELECT p.id AS product_id, p.name_ar, p.sku, p.base_unit_id,
               v.id AS variant_id,
               COALESCE(sb.quantity_on_hand_scaled, 0) AS quantity_on_hand_scaled,
               COALESCE(sb.weighted_avg_cost_scaled, 0) AS weighted_avg_cost_scaled
        FROM products p
        INNER JOIN product_variants v
          ON v.company_id = p.company_id AND v.product_id = p.id AND v.is_active = 1
        LEFT JOIN stock_balances sb
          ON sb.company_id = p.company_id AND sb.warehouse_id = ? AND sb.variant_id = v.id
        WHERE p.company_id = ? AND p.is_active = 1 AND p.deleted_at IS NULL
          ${query.isEmpty ? '' : 'AND (p.name_ar LIKE ? OR p.sku LIKE ?)'}
        ORDER BY v.variant_code = 'DEFAULT' DESC, p.name_ar ASC
        LIMIT 300;
        ''',
        variables: [
          Variable.withString(warehouseId),
          Variable.withString(companyId),
          if (query.isNotEmpty) Variable.withString('%$query%'),
          if (query.isNotEmpty) Variable.withString('%$query%'),
        ],
      ).get();

      // One row per product: the DEFAULT variant wins, then the oldest.
      final seen = <String>{};
      final options = <RoastProductOption>[];
      for (final row in rows) {
        final productId = row.read<String>('product_id');
        if (!seen.add(productId)) continue;
        options.add(
          RoastProductOption(
            productId: productId,
            variantId: row.read<String>('variant_id'),
            unitId: row.read<String>('base_unit_id'),
            nameAr: row.read<String>('name_ar'),
            sku: row.read<String>('sku'),
            availableScaled: row.read<int>('quantity_on_hand_scaled'),
            weightedAvgCostScaled: row.read<int>('weighted_avg_cost_scaled'),
          ),
        );
      }
      return Right(options);
    } on UnauthorizedAccessException catch (e) {
      return Left(
        AuthorizationFailure(
          requiredPermission: PermissionKeys.roastingOperate,
          messageAr: e.message,
        ),
      );
    } catch (e) {
      return Left(_dbFailure('ERR_ROAST_PRODUCTS_LOAD', e));
    }
  }

  // ----------------------------------------------------------------- batches

  @override
  Future<Either<Failure, List<RoastBatchEntity>>> getBatches({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
    RoastBatchStatus? statusFilter,
    int limit = 100,
  }) async {
    try {
      AuthorizationGuard.enforcePermission(
        accessContext,
        PermissionKeys.roastingOperate,
      );
      final rows = await _db.customSelect(
        '''
        SELECT b.*, gp.name_ar AS green_product_name_ar,
               rp.name_ar AS roasted_product_name_ar,
               pr.name_ar AS profile_name_ar
        FROM roast_batches b
        INNER JOIN products gp
          ON gp.company_id = b.company_id AND gp.id = b.green_product_id
        LEFT JOIN products rp
          ON rp.company_id = b.company_id AND rp.id = b.roasted_product_id
        LEFT JOIN roast_profiles pr
          ON pr.company_id = b.company_id AND pr.id = b.profile_id
        WHERE b.company_id = ? AND b.deleted_at IS NULL
          ${branchId != null ? 'AND b.branch_id = ?' : ''}
          ${statusFilter != null ? 'AND b.status = ?' : ''}
        ORDER BY b.created_at DESC
        LIMIT ?;
        ''',
        variables: [
          Variable.withString(companyId),
          if (branchId != null) Variable.withString(branchId),
          if (statusFilter != null) Variable.withString(statusFilter.code),
          Variable.withInt(limit.clamp(1, 500)),
        ],
      ).get();
      return Right(rows.map(_batchFromRow).toList());
    } on UnauthorizedAccessException catch (e) {
      return Left(
        AuthorizationFailure(
          requiredPermission: PermissionKeys.roastingOperate,
          messageAr: e.message,
        ),
      );
    } catch (e) {
      return Left(_dbFailure('ERR_ROAST_BATCHES_LOAD', e));
    }
  }

  @override
  Future<Either<Failure, RoastBatchEntity>> getBatchById({
    required AccessContext accessContext,
    required String companyId,
    required String batchId,
  }) async {
    try {
      AuthorizationGuard.enforcePermission(
        accessContext,
        PermissionKeys.roastingOperate,
      );
      final rows = await _db.customSelect(
        '''
        SELECT b.*, gp.name_ar AS green_product_name_ar,
               rp.name_ar AS roasted_product_name_ar,
               pr.name_ar AS profile_name_ar
        FROM roast_batches b
        INNER JOIN products gp
          ON gp.company_id = b.company_id AND gp.id = b.green_product_id
        LEFT JOIN products rp
          ON rp.company_id = b.company_id AND rp.id = b.roasted_product_id
        LEFT JOIN roast_profiles pr
          ON pr.company_id = b.company_id AND pr.id = b.profile_id
        WHERE b.company_id = ? AND b.id = ? LIMIT 1;
        ''',
        variables: [
          Variable.withString(companyId),
          Variable.withString(batchId),
        ],
      ).get();
      if (rows.isEmpty) {
        return const Left(
          DatabaseFailure(
            code: 'ERR_ROAST_BATCH_NOT_FOUND',
            messageAr: 'دفعة التحميص غير موجودة.',
            messageEn: 'Roast batch not found.',
          ),
        );
      }
      return Right(_batchFromRow(rows.first));
    } on UnauthorizedAccessException catch (e) {
      return Left(
        AuthorizationFailure(
          requiredPermission: PermissionKeys.roastingOperate,
          messageAr: e.message,
        ),
      );
    } catch (e) {
      return Left(_dbFailure('ERR_ROAST_BATCH_LOAD', e));
    }
  }

  @override
  Future<Either<Failure, List<RoastBatchInputEntity>>> getBatchInputs({
    required AccessContext accessContext,
    required String companyId,
    required String batchId,
  }) async {
    try {
      AuthorizationGuard.enforcePermission(
        accessContext,
        PermissionKeys.roastingOperate,
      );
      final rows = await _db.customSelect(
        '''
        SELECT i.id, i.product_id, p.name_ar, i.quantity_scaled,
               i.unit_cost_minor, i.total_cost_minor, i.notes
        FROM roast_batch_inputs i
        INNER JOIN products p
          ON p.company_id = i.company_id AND p.id = i.product_id
        WHERE i.company_id = ? AND i.batch_id = ?
        ORDER BY i.created_at ASC;
        ''',
        variables: [
          Variable.withString(companyId),
          Variable.withString(batchId),
        ],
      ).get();
      return Right(
        rows
            .map(
              (r) => RoastBatchInputEntity(
                id: r.read<String>('id'),
                productId: r.read<String>('product_id'),
                productNameAr: r.read<String>('name_ar'),
                quantityScaled: r.read<int>('quantity_scaled'),
                unitCostMinor: r.read<int>('unit_cost_minor'),
                totalCostMinor: r.read<int>('total_cost_minor'),
                notes: r.read<String?>('notes'),
              ),
            )
            .toList(),
      );
    } on UnauthorizedAccessException catch (e) {
      return Left(
        AuthorizationFailure(
          requiredPermission: PermissionKeys.roastingOperate,
          messageAr: e.message,
        ),
      );
    } catch (e) {
      return Left(_dbFailure('ERR_ROAST_INPUTS_LOAD', e));
    }
  }

  @override
  Future<Either<Failure, RoastSummaryEntity>> getSummary({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
  }) async {
    try {
      AuthorizationGuard.enforcePermission(
        accessContext,
        PermissionKeys.roastingOperate,
      );
      final monthStart = DateTime.now();
      final startOfMonth = DateTime(monthStart.year, monthStart.month)
          .millisecondsSinceEpoch;
      final rows = await _db.customSelect(
        '''
        SELECT
          SUM(CASE WHEN status = 'COMPLETED' AND started_at >= ? THEN 1 ELSE 0 END) AS batches_this_month,
          SUM(CASE WHEN status = 'COMPLETED' AND started_at >= ? THEN green_weight_scaled ELSE 0 END) AS green_this_month,
          SUM(CASE WHEN status = 'COMPLETED' AND started_at >= ? THEN roasted_weight_scaled ELSE 0 END) AS roasted_this_month,
          SUM(CASE WHEN status = 'COMPLETED' AND started_at >= ? THEN total_cost_minor ELSE 0 END) AS cost_this_month,
          SUM(CASE WHEN status IN ('DRAFT','ROASTING','COOLING') THEN 1 ELSE 0 END) AS open_batches,
          SUM(CASE WHEN status = 'COMPLETED' AND started_at >= ? AND ABS(yield_variance_bps) > 200 THEN 1 ELSE 0 END) AS out_of_target
        FROM roast_batches
        WHERE company_id = ? AND deleted_at IS NULL
          ${branchId != null ? 'AND branch_id = ?' : ''};
        ''',
        variables: [
          Variable.withInt(startOfMonth),
          Variable.withInt(startOfMonth),
          Variable.withInt(startOfMonth),
          Variable.withInt(startOfMonth),
          Variable.withInt(startOfMonth),
          Variable.withString(companyId),
          if (branchId != null) Variable.withString(branchId),
        ],
      ).get();
      if (rows.isEmpty) return const Right(RoastSummaryEntity());
      final r = rows.first;
      final green = r.read<int?>('green_this_month') ?? 0;
      final roasted = r.read<int?>('roasted_this_month') ?? 0;
      return Right(
        RoastSummaryEntity(
          batchesThisMonth: r.read<int?>('batches_this_month') ?? 0,
          greenWeightScaledThisMonth: green,
          roastedWeightScaledThisMonth: roasted,
          averageYieldBps: green > 0 ? (roasted * 10000) ~/ green : 0,
          totalCostMinorThisMonth: r.read<int?>('cost_this_month') ?? 0,
          openBatches: r.read<int?>('open_batches') ?? 0,
          outOfTargetBatches: r.read<int?>('out_of_target') ?? 0,
        ),
      );
    } on UnauthorizedAccessException catch (e) {
      return Left(
        AuthorizationFailure(
          requiredPermission: PermissionKeys.roastingOperate,
          messageAr: e.message,
        ),
      );
    } catch (e) {
      return Left(_dbFailure('ERR_ROAST_SUMMARY_LOAD', e));
    }
  }

  @override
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
    String operatorNameSnapshot = '',
    String? notes,
  }) async {
    try {
      AuthorizationGuard.enforcePermission(
        accessContext,
        PermissionKeys.roastingOperate,
      );
      if (greenWeightScaled <= 0) {
        return const Left(
          ValidationFailure(
            code: 'ERR_ROAST_GREEN_WEIGHT_REQUIRED',
            messageAr: 'وزن البن الأخضر يجب أن يكون أكبر من صفر.',
            messageEn: 'Green bean weight must be greater than zero.',
          ),
        );
      }

      final productRows = await _db.customSelect(
        '''
        SELECT p.base_unit_id, v.id AS variant_id,
               COALESCE(sb.weighted_avg_cost_scaled, 0) AS wac
        FROM products p
        INNER JOIN product_variants v
          ON v.company_id = p.company_id AND v.product_id = p.id AND v.is_active = 1
        LEFT JOIN stock_balances sb
          ON sb.company_id = p.company_id AND sb.warehouse_id = ? AND sb.variant_id = v.id
        WHERE p.company_id = ? AND p.id = ?
        ORDER BY v.variant_code = 'DEFAULT' DESC
        LIMIT 1;
        ''',
        variables: [
          Variable.withString(warehouseId),
          Variable.withString(companyId),
          Variable.withString(greenProductId),
        ],
      ).get();
      if (productRows.isEmpty) {
        return const Left(
          ValidationFailure(
            code: 'ERR_ROAST_GREEN_PRODUCT_INVALID',
            messageAr: 'المنتج المختار غير موجود أو ليس له وحدة صنف صالحة.',
            messageEn: 'The selected product is missing or has no active variant.',
          ),
        );
      }
      final unitCostMinor = productRows.first.read<int>('wac');
      final totalCostMinor = (greenWeightScaled * unitCostMinor) ~/ _scale;

      final now = DateTime.now().millisecondsSinceEpoch;
      final batchId = IdGenerator.newUuidV7();
      final batchNumber = await _nextBatchNumber(companyId, now);

      int plannedYieldBps = 0;
      if (profileId != null) {
        final profileRows = await _db.customSelect(
          'SELECT target_weight_loss_bps FROM roast_profiles WHERE company_id = ? AND id = ? LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(profileId),
          ],
        ).get();
        if (profileRows.isNotEmpty) {
          plannedYieldBps =
              10000 - profileRows.first.read<int>('target_weight_loss_bps');
        }
      }

      await _db.transaction(() async {
        await _db.customStatement(
          '''
          INSERT INTO roast_batches (
            id, company_id, branch_id, warehouse_id, batch_number, profile_id,
            green_product_id, roasted_product_id, machine_code, operator_user_id,
            operator_name_snapshot, status, charge_temp_c_milli,
            green_weight_scaled, planned_yield_bps, total_cost_minor,
            roast_notes, stock_applied, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'DRAFT', ?, ?, ?, ?, ?, 0, ?, ?);
          ''',
          [
            batchId,
            companyId,
            branchId,
            warehouseId,
            batchNumber,
            profileId,
            greenProductId,
            roastedProductId,
            machineCode,
            operatorUserId,
            operatorNameSnapshot,
            chargeTempCMilli,
            greenWeightScaled,
            plannedYieldBps,
            totalCostMinor,
            notes,
            now,
            now,
          ],
        );
        await _db.customStatement(
          '''
          INSERT INTO roast_batch_inputs (
            id, company_id, batch_id, product_id, quantity_scaled,
            unit_cost_minor, total_cost_minor, notes, created_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?);
          ''',
          [
            IdGenerator.newUuidV7(),
            companyId,
            batchId,
            greenProductId,
            greenWeightScaled,
            unitCostMinor,
            totalCostMinor,
            notes,
            now,
          ],
        );
      });

      return await getBatchById(
        accessContext: accessContext,
        companyId: companyId,
        batchId: batchId,
      );
    } on UnauthorizedAccessException catch (e) {
      return Left(
        AuthorizationFailure(
          requiredPermission: PermissionKeys.roastingOperate,
          messageAr: e.message,
        ),
      );
    } catch (e) {
      return Left(_dbFailure('ERR_ROAST_BATCH_CREATE', e));
    }
  }

  @override
  Future<Either<Failure, RoastBatchEntity>> startBatch({
    required AccessContext accessContext,
    required String companyId,
    required String batchId,
    int? chargeTempCMilli,
  }) async {
    return _transition(
      accessContext: accessContext,
      companyId: companyId,
      batchId: batchId,
      fromStatuses: const [RoastBatchStatus.draft],
      toStatus: RoastBatchStatus.roasting,
      extraSet: 'started_at = ?, charge_temp_c_milli = COALESCE(?, charge_temp_c_milli)',
      extraArgs: [DateTime.now().millisecondsSinceEpoch, chargeTempCMilli],
      errorCode: 'ERR_ROAST_BATCH_START_INVALID_STATE',
      errorAr: 'لا يمكن بدء التحميص إلا لدفعة في حالة مسودة.',
      errorEn: 'Only a DRAFT batch can be started.',
    );
  }

  @override
  Future<Either<Failure, RoastBatchEntity>> markCooling({
    required AccessContext accessContext,
    required String companyId,
    required String batchId,
    int? dropTempCMilli,
  }) async {
    return _transition(
      accessContext: accessContext,
      companyId: companyId,
      batchId: batchId,
      fromStatuses: const [RoastBatchStatus.roasting],
      toStatus: RoastBatchStatus.cooling,
      extraSet: 'drop_temp_c_milli = COALESCE(?, drop_temp_c_milli)',
      extraArgs: [dropTempCMilli],
      errorCode: 'ERR_ROAST_BATCH_COOLING_INVALID_STATE',
      errorAr: 'لا يمكن الانتقال للتبريد إلا من حالة جاري التحميص.',
      errorEn: 'Only a ROASTING batch can move to COOLING.',
    );
  }

  @override
  Future<Either<Failure, RoastBatchEntity>> completeBatch({
    required AccessContext accessContext,
    required String companyId,
    required String batchId,
    required int roastedWeightScaled,
    int? dropTempCMilli,
    String? roastedProductId,
    String? roastNotes,
    int? cuppingScoreBps,
  }) async {
    try {
      AuthorizationGuard.enforcePermission(
        accessContext,
        PermissionKeys.roastingOperate,
      );
      if (roastedWeightScaled <= 0) {
        return const Left(
          ValidationFailure(
            code: 'ERR_ROAST_ROASTED_WEIGHT_REQUIRED',
            messageAr: 'وزن البن المحمص الناتج يجب أن يكون أكبر من صفر.',
            messageEn: 'Roasted output weight must be greater than zero.',
          ),
        );
      }

      final batchRes = await getBatchById(
        accessContext: accessContext,
        companyId: companyId,
        batchId: batchId,
      );
      final batch = batchRes.fold<RoastBatchEntity?>((_) => null, (b) => b);
      if (batch == null) {
        return const Left(
          DatabaseFailure(
            code: 'ERR_ROAST_BATCH_NOT_FOUND',
            messageAr: 'دفعة التحميص غير موجودة.',
            messageEn: 'Roast batch not found.',
          ),
        );
      }
      if (batch.status == RoastBatchStatus.completed) {
        // Already completed: return it untouched. Completion is idempotent.
        return Right(batch);
      }
      if (batch.status == RoastBatchStatus.cancelled) {
        return const Left(
          ConflictFailure(
            code: 'ERR_ROAST_BATCH_CANCELLED',
            messageAr: 'لا يمكن إكمال دفعة ملغاة.',
            messageEn: 'A cancelled batch cannot be completed.',
          ),
        );
      }
      if (roastedWeightScaled > batch.greenWeightScaled) {
        return const Left(
          ValidationFailure(
            code: 'ERR_ROAST_OUTPUT_EXCEEDS_INPUT',
            messageAr:
                'وزن البن المحمص لا يمكن أن يتجاوز وزن البن الأخضر (فقد الوزن لا يكون سالباً).',
            messageEn: 'Roasted weight cannot exceed green weight.',
          ),
        );
      }

      final effectiveRoastedProductId =
          roastedProductId ?? batch.roastedProductId;
      if (effectiveRoastedProductId == null) {
        return const Left(
          ValidationFailure(
            code: 'ERR_ROAST_ROASTED_PRODUCT_REQUIRED',
            messageAr: 'اختاري المنتج الناتج (البن المحمص) قبل إكمال الدفعة.',
            messageEn: 'Select the roasted output product before completing.',
          ),
        );
      }

      final weightLossScaled = batch.greenWeightScaled - roastedWeightScaled;
      final weightLossBps =
          (weightLossScaled * 10000) ~/ batch.greenWeightScaled;
      final yieldBps = 10000 - weightLossBps;
      final costPerKgMinor = roastedWeightScaled > 0
          ? (batch.totalCostMinor * _scale) ~/ roastedWeightScaled
          : 0;

      // Resolve variant + unit for both legs before touching stock.
      final greenRef = await _resolveStockRef(
        companyId: companyId,
        warehouseId: batch.warehouseId,
        productId: batch.greenProductId,
      );
      final roastedRef = await _resolveStockRef(
        companyId: companyId,
        warehouseId: batch.warehouseId,
        productId: effectiveRoastedProductId,
      );
      if (greenRef == null || roastedRef == null) {
        return const Left(
          ValidationFailure(
            code: 'ERR_ROAST_STOCK_REF_MISSING',
            messageAr:
                'تعذر تحديد وحدة أو صنف للبن الأخضر أو المحمص. تأكدي أن لكل منتج وحدة صنف نشطة.',
            messageEn: 'Could not resolve an active variant/unit for the products.',
          ),
        );
      }

      final now = DateTime.now().millisecondsSinceEpoch;

      // 1. Consume green beans (ISSUE). Idempotency key is deterministic.
      final greenMove = await _inventory.recordStockMovement(
        accessContext: accessContext,
        companyId: companyId,
        branchId: batch.branchId,
        warehouseId: batch.warehouseId,
        productId: batch.greenProductId,
        variantId: greenRef.variantId,
        unitId: greenRef.unitId,
        movementType: StockMovementType.issue,
        conversionFactorScaled: _scale,
        enteredQuantityScaled: batch.greenWeightScaled,
        unitCostMinor: 0,
        referenceType: 'ROAST_BATCH',
        referenceId: batchId,
        idempotencyKey: 'roast-green-$batchId',
        reasonNote: 'استهلاك بن أخضر في دفعة تحميص ${batch.batchNumber}',
      );
      final greenFailure = greenMove.fold<Failure?>((f) => f, (_) => null);
      if (greenFailure != null) return Left(greenFailure);

      // 2. Receive roasted output (RECEIPT) at the computed cost per unit.
      final roastedMove = await _inventory.recordStockMovement(
        accessContext: accessContext,
        companyId: companyId,
        branchId: batch.branchId,
        warehouseId: batch.warehouseId,
        productId: effectiveRoastedProductId,
        variantId: roastedRef.variantId,
        unitId: roastedRef.unitId,
        movementType: StockMovementType.receipt,
        conversionFactorScaled: _scale,
        enteredQuantityScaled: roastedWeightScaled,
        unitCostMinor: costPerKgMinor,
        referenceType: 'ROAST_BATCH',
        referenceId: batchId,
        idempotencyKey: 'roast-roasted-$batchId',
        reasonNote: 'ناتج تحميص دفعة ${batch.batchNumber}',
      );
      final roastedFailure = roastedMove.fold<Failure?>((f) => f, (_) => null);
      if (roastedFailure != null) return Left(roastedFailure);

      // 3. Close the batch. Safe to replay: stock keys above are idempotent.
      await _db.customStatement(
        '''
        UPDATE roast_batches
        SET status = 'COMPLETED',
            roasted_product_id = ?,
            roasted_weight_scaled = ?,
            weight_loss_scaled = ?,
            weight_loss_bps = ?,
            yield_variance_bps = ?,
            cost_per_kg_minor = ?,
            drop_temp_c_milli = COALESCE(?, drop_temp_c_milli),
            finished_at = ?,
            duration_seconds = CASE
              WHEN started_at IS NULL THEN NULL
              ELSE (? - started_at) / 1000
            END,
            roast_notes = COALESCE(?, roast_notes),
            cupping_score_bps = COALESCE(?, cupping_score_bps),
            stock_applied = 1,
            updated_at = ?,
            sync_version = sync_version + 1
        WHERE company_id = ? AND id = ?;
        ''',
        [
          effectiveRoastedProductId,
          roastedWeightScaled,
          weightLossScaled,
          weightLossBps,
          yieldBps - batch.plannedYieldBps,
          costPerKgMinor,
          dropTempCMilli,
          now,
          now,
          roastNotes,
          cuppingScoreBps,
          now,
          companyId,
          batchId,
        ],
      );

      // 4. Record the output lot for traceability.
      final existingOutput = await _db.customSelect(
        'SELECT id FROM roast_batch_outputs WHERE company_id = ? AND batch_id = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(batchId),
        ],
      ).get();
      if (existingOutput.isEmpty) {
        await _db.customStatement(
          '''
          INSERT INTO roast_batch_outputs (
            id, company_id, batch_id, product_id, quantity_scaled,
            unit_cost_minor, created_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?);
          ''',
          [
            IdGenerator.newUuidV7(),
            companyId,
            batchId,
            effectiveRoastedProductId,
            roastedWeightScaled,
            costPerKgMinor,
            now,
          ],
        );
      }

      return await getBatchById(
        accessContext: accessContext,
        companyId: companyId,
        batchId: batchId,
      );
    } on UnauthorizedAccessException catch (e) {
      return Left(
        AuthorizationFailure(
          requiredPermission: PermissionKeys.roastingOperate,
          messageAr: e.message,
        ),
      );
    } catch (e) {
      return Left(_dbFailure('ERR_ROAST_BATCH_COMPLETE', e));
    }
  }

  @override
  Future<Either<Failure, RoastBatchEntity>> cancelBatch({
    required AccessContext accessContext,
    required String companyId,
    required String batchId,
    required String reason,
  }) async {
    try {
      AuthorizationGuard.enforcePermission(
        accessContext,
        PermissionKeys.roastingOperate,
      );
      final batchRes = await getBatchById(
        accessContext: accessContext,
        companyId: companyId,
        batchId: batchId,
      );
      final batch = batchRes.fold<RoastBatchEntity?>((_) => null, (b) => b);
      if (batch == null) {
        return const Left(
          DatabaseFailure(
            code: 'ERR_ROAST_BATCH_NOT_FOUND',
            messageAr: 'دفعة التحميص غير موجودة.',
            messageEn: 'Roast batch not found.',
          ),
        );
      }
      if (batch.status == RoastBatchStatus.completed) {
        return const Left(
          ConflictFailure(
            code: 'ERR_ROAST_BATCH_ALREADY_COMPLETED',
            messageAr:
                'الدفعة مكتملة وتمت على المخزون. لا يمكن إلغاؤها — استخدمي مرتجع مخزون بدلاً من ذلك.',
            messageEn:
                'The batch is completed and stock has been posted. Cancel is not allowed; use a stock adjustment instead.',
          ),
        );
      }
      if (batch.status == RoastBatchStatus.cancelled) return Right(batch);

      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.customStatement(
        '''
        UPDATE roast_batches
        SET status = 'CANCELLED',
            roast_notes = COALESCE(roast_notes || ' | ', '') || ?,
            updated_at = ?,
            sync_version = sync_version + 1
        WHERE company_id = ? AND id = ?;
        ''',
        ['سبب الإلغاء: ${reason.trim()}', now, companyId, batchId],
      );
      return await getBatchById(
        accessContext: accessContext,
        companyId: companyId,
        batchId: batchId,
      );
    } on UnauthorizedAccessException catch (e) {
      return Left(
        AuthorizationFailure(
          requiredPermission: PermissionKeys.roastingOperate,
          messageAr: e.message,
        ),
      );
    } catch (e) {
      return Left(_dbFailure('ERR_ROAST_BATCH_CANCEL', e));
    }
  }

  // ----------------------------------------------------------------- helpers

  Future<Either<Failure, RoastBatchEntity>> _transition({
    required AccessContext accessContext,
    required String companyId,
    required String batchId,
    required List<RoastBatchStatus> fromStatuses,
    required RoastBatchStatus toStatus,
    required String extraSet,
    required List<Object?> extraArgs,
    required String errorCode,
    required String errorAr,
    required String errorEn,
  }) async {
    try {
      AuthorizationGuard.enforcePermission(
        accessContext,
        PermissionKeys.roastingOperate,
      );
      final current = await _db.customSelect(
        'SELECT status FROM roast_batches WHERE company_id = ? AND id = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(batchId),
        ],
      ).get();
      if (current.isEmpty) {
        return const Left(
          DatabaseFailure(
            code: 'ERR_ROAST_BATCH_NOT_FOUND',
            messageAr: 'دفعة التحميص غير موجودة.',
            messageEn: 'Roast batch not found.',
          ),
        );
      }
      final currentStatus =
          RoastBatchStatus.fromCode(current.first.read<String>('status'));
      if (!fromStatuses.contains(currentStatus)) {
        return Left(
          ConflictFailure(
            code: errorCode,
            messageAr: errorAr,
            messageEn: errorEn,
          ),
        );
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.customStatement(
        '''
        UPDATE roast_batches
        SET status = ?, $extraSet, updated_at = ?, sync_version = sync_version + 1
        WHERE company_id = ? AND id = ?;
        ''',
        [
          toStatus.code,
          ...extraArgs,
          now,
          companyId,
          batchId,
        ],
      );
      return await getBatchById(
        accessContext: accessContext,
        companyId: companyId,
        batchId: batchId,
      );
    } on UnauthorizedAccessException catch (e) {
      return Left(
        AuthorizationFailure(
          requiredPermission: PermissionKeys.roastingOperate,
          messageAr: e.message,
        ),
      );
    } catch (e) {
      return Left(_dbFailure('ERR_ROAST_BATCH_TRANSITION', e));
    }
  }

  Future<({String variantId, String unitId})?> _resolveStockRef({
    required String companyId,
    required String warehouseId,
    required String productId,
  }) async {
    final rows = await _db.customSelect(
      '''
      SELECT v.id AS variant_id, p.base_unit_id
      FROM products p
      INNER JOIN product_variants v
        ON v.company_id = p.company_id AND v.product_id = p.id AND v.is_active = 1
      WHERE p.company_id = ? AND p.id = ?
      ORDER BY v.variant_code = 'DEFAULT' DESC, v.created_at ASC
      LIMIT 1;
      ''',
      variables: [
        Variable.withString(companyId),
        Variable.withString(productId),
      ],
    ).get();
    if (rows.isEmpty) return null;
    return (
      variantId: rows.first.read<String>('variant_id'),
      unitId: rows.first.read<String>('base_unit_id'),
    );
  }

  Future<String> _nextBatchNumber(String companyId, int nowMs) async {
    final d = DateTime.fromMillisecondsSinceEpoch(nowMs);
    final stamp =
        '${d.year % 100}${d.month.toString().padLeft(2, '0')}${d.day.toString().padLeft(2, '0')}';
    final rows = await _db.customSelect(
      'SELECT COUNT(*) AS c FROM roast_batches WHERE company_id = ? AND batch_number LIKE ?;',
      variables: [
        Variable.withString(companyId),
        Variable.withString('RST-$stamp-%'),
      ],
    ).get();
    final count = rows.isEmpty ? 0 : rows.first.read<int>('c');
    return 'RST-$stamp-${(count + 1).toString().padLeft(3, '0')}';
  }

  RoastProfileEntity _profileFromRow(QueryRow row) {
    return RoastProfileEntity(
      id: row.read<String>('id'),
      companyId: row.read<String>('company_id'),
      branchId: row.read<String>('branch_id'),
      code: row.read<String>('code'),
      nameAr: row.read<String>('name_ar'),
      nameEn: row.read<String?>('name_en'),
      roastLevel: RoastLevel.fromCode(row.read<String>('roast_level')),
      chargeTempCMilli: row.read<int>('charge_temp_c_milli'),
      targetDropTempCMilli: row.read<int>('target_drop_temp_c_milli'),
      targetDurationSeconds: row.read<int>('target_duration_seconds'),
      targetWeightLossBps: row.read<int>('target_weight_loss_bps'),
      notes: row.read<String?>('notes'),
      isActive: row.read<int>('is_active') == 1,
    );
  }

  RoastBatchEntity _batchFromRow(QueryRow row) {
    return RoastBatchEntity(
      id: row.read<String>('id'),
      companyId: row.read<String>('company_id'),
      branchId: row.read<String>('branch_id'),
      warehouseId: row.read<String>('warehouse_id'),
      batchNumber: row.read<String>('batch_number'),
      profileId: row.read<String?>('profile_id'),
      profileNameAr: row.read<String?>('profile_name_ar'),
      greenProductId: row.read<String>('green_product_id'),
      greenProductNameAr:
          row.read<String?>('green_product_name_ar') ?? '',
      roastedProductId: row.read<String?>('roasted_product_id'),
      roastedProductNameAr: row.read<String?>('roasted_product_name_ar'),
      machineCode: row.read<String?>('machine_code'),
      operatorUserId: row.read<String?>('operator_user_id'),
      operatorNameSnapshot:
          row.read<String?>('operator_name_snapshot') ?? '',
      status: RoastBatchStatus.fromCode(row.read<String>('status')),
      chargeTempCMilli: row.read<int?>('charge_temp_c_milli'),
      dropTempCMilli: row.read<int?>('drop_temp_c_milli'),
      startedAt: row.read<int?>('started_at'),
      finishedAt: row.read<int?>('finished_at'),
      durationSeconds: row.read<int?>('duration_seconds'),
      greenWeightScaled: row.read<int>('green_weight_scaled'),
      roastedWeightScaled: row.read<int>('roasted_weight_scaled'),
      weightLossScaled: row.read<int>('weight_loss_scaled'),
      weightLossBps: row.read<int>('weight_loss_bps'),
      plannedYieldBps: row.read<int>('planned_yield_bps'),
      yieldVarianceBps: row.read<int>('yield_variance_bps'),
      totalCostMinor: row.read<int>('total_cost_minor'),
      costPerKgMinor: row.read<int>('cost_per_kg_minor'),
      roastNotes: row.read<String?>('roast_notes'),
      cuppingScoreBps: row.read<int?>('cupping_score_bps'),
      stockApplied: row.read<int>('stock_applied') == 1,
      createdAt: row.read<int>('created_at'),
      updatedAt: row.read<int>('updated_at'),
    );
  }

  DatabaseFailure _dbFailure(String code, Object error) {
    return DatabaseFailure(
      code: code,
      messageAr: 'تعذر تنفيذ العملية على قاعدة البيانات المحلية.',
      messageEn: 'Local database operation failed: $error',
    );
  }
}
