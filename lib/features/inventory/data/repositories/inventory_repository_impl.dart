import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/database/app_database.dart';
import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/core/utils/id_generator.dart';
import 'package:bizflow/features/catalog_and_products/domain/entities/catalog_entities.dart';
import 'package:bizflow/features/inventory/domain/entities/inventory_entities.dart';
import 'package:bizflow/features/inventory/domain/repositories/i_inventory_repository.dart';

class _DomainTxException implements Exception {
  final Failure failure;
  const _DomainTxException(this.failure);
}

class InventoryRepositoryImpl implements IInventoryRepository {
  final AppDatabase _db;

  const InventoryRepositoryImpl(this._db);

  @override
  Future<Either<Failure, List<WarehouseStockBalanceEntity>>> getStockBalances({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
    String? warehouseId,
    String? productId,
    String? variantId,
    bool onlyLowStock = false,
  }) async {
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }
    if (branchId != null && !accessContext.canAccessBranch(branchId)) {
      return const Left(TenantIsolationFailure());
    }

    try {
      final variables = <Variable<Object>>[Variable.withString(companyId)];
      final whereBuffer = StringBuffer('WHERE w.company_id = ? AND w.deleted_at IS NULL AND p.deleted_at IS NULL AND v.deleted_at IS NULL');

      if (branchId != null && branchId.isNotEmpty) {
        whereBuffer.write(' AND w.branch_id = ?');
        variables.add(Variable.withString(branchId));
      }
      if (warehouseId != null && warehouseId.isNotEmpty) {
        whereBuffer.write(' AND w.id = ?');
        variables.add(Variable.withString(warehouseId));
      }
      if (productId != null && productId.isNotEmpty) {
        whereBuffer.write(' AND p.id = ?');
        variables.add(Variable.withString(productId));
      }
      if (variantId != null && variantId.isNotEmpty) {
        whereBuffer.write(' AND v.id = ?');
        variables.add(Variable.withString(variantId));
      }

      // Join warehouses x active tracked variants with left join on stock_balances
      // so every tracked product/variant shows its current balance (including 0) and reorder status.
      final rows = await _db.customSelect(
        '''
        SELECT
          COALESCE(sb.id, '') AS sb_id,
          w.company_id,
          w.branch_id,
          b.name_ar AS branch_name_ar,
          w.id AS warehouse_id,
          w.name_ar AS warehouse_name_ar,
          p.id AS product_id,
          p.sku AS product_sku,
          p.name_ar AS product_name_ar,
          v.id AS variant_id,
          v.variant_code,
          v.name_ar AS variant_name_ar,
          u.id AS base_unit_id,
          u.code AS base_unit_code,
          u.name_ar AS base_unit_name_ar,
          COALESCE(sb.quantity_on_hand_scaled, 0) AS quantity_on_hand_scaled,
          COALESCE(sb.reserved_quantity_scaled, 0) AS reserved_quantity_scaled,
          COALESCE(sb.weighted_avg_cost_scaled, v.purchase_price_minor) AS weighted_avg_cost_scaled,
          CASE WHEN v.reorder_level_scaled > 0 THEN v.reorder_level_scaled ELSE p.reorder_level_scaled END AS effective_reorder_scaled,
          COALESCE(sb.last_movement_at, p.created_at) AS last_movement_at
        FROM warehouses w
        INNER JOIN branches b ON b.company_id = w.company_id AND b.id = w.branch_id
        INNER JOIN products p ON p.company_id = w.company_id AND p.track_inventory = 1 AND p.is_active = 1
        INNER JOIN product_variants v ON v.company_id = p.company_id AND v.product_id = p.id AND v.is_active = 1
        INNER JOIN units_of_measure u ON u.company_id = p.company_id AND u.id = p.base_unit_id
        LEFT JOIN stock_balances sb
          ON sb.company_id = w.company_id AND sb.warehouse_id = w.id AND sb.variant_id = v.id
        $whereBuffer
        ORDER BY w.name_ar ASC, p.name_ar ASC, v.variant_code ASC;
        ''',
        variables: variables,
      ).get();

      final list = <WarehouseStockBalanceEntity>[];
      for (final r in rows) {
        final bId = r.read<String>('branch_id');
        if (!accessContext.canAccessBranch(bId)) {
          continue;
        }

        final entity = WarehouseStockBalanceEntity(
          id: r.read<String>('sb_id').isEmpty
              ? '${r.read<String>('warehouse_id')}_${r.read<String>('variant_id')}'
              : r.read<String>('sb_id'),
          companyId: r.read<String>('company_id'),
          branchId: bId,
          branchNameAr: r.read<String>('branch_name_ar'),
          warehouseId: r.read<String>('warehouse_id'),
          warehouseNameAr: r.read<String>('warehouse_name_ar'),
          productId: r.read<String>('product_id'),
          productSku: r.read<String>('product_sku'),
          productNameAr: r.read<String>('product_name_ar'),
          variantId: r.read<String>('variant_id'),
          variantCode: r.read<String>('variant_code'),
          variantNameAr: r.read<String>('variant_name_ar'),
          baseUnitId: r.read<String>('base_unit_id'),
          baseUnitCode: r.read<String>('base_unit_code'),
          baseUnitNameAr: r.read<String>('base_unit_name_ar'),
          quantityOnHandScaled: r.read<int>('quantity_on_hand_scaled'),
          reservedQuantityScaled: r.read<int>('reserved_quantity_scaled'),
          weightedAvgCostScaled: r.read<int>('weighted_avg_cost_scaled'),
          reorderLevelScaled: r.read<int>('effective_reorder_scaled'),
          lastMovementAt: r.read<int>('last_movement_at'),
        );

        if (onlyLowStock && !entity.isBelowReorderThreshold) {
          continue;
        }
        list.add(entity);
      }

      return Right(list);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_STOCK_BALANCES_QUERY',
          messageAr: 'تعذر جلب أرصدة المخزون.',
          messageEn: 'Failed to query stock balances: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, List<StockMovementEntity>>> getStockMovements({
    required AccessContext accessContext,
    required String companyId,
    String? warehouseId,
    String? variantId,
    int limit = 200,
  }) async {
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }

    try {
      final variables = <Variable<Object>>[Variable.withString(companyId)];
      final filterBuffer = StringBuffer('WHERE m.company_id = ?');

      if (warehouseId != null && warehouseId.isNotEmpty) {
        filterBuffer.write(' AND m.warehouse_id = ?');
        variables.add(Variable.withString(warehouseId));
      }
      if (variantId != null && variantId.isNotEmpty) {
        filterBuffer.write(' AND m.variant_id = ?');
        variables.add(Variable.withString(variantId));
      }

      variables.add(Variable.withInt(limit));

      final rows = await _db.customSelect(
        '''
        SELECT
          m.id, m.company_id, m.branch_id, m.warehouse_id,
          w.name_ar AS warehouse_name_ar,
          m.product_id, p.sku AS product_sku, p.name_ar AS product_name_ar,
          m.variant_id, v.variant_code, v.name_ar AS variant_name_ar,
          m.unit_id, u.code AS unit_code,
          m.movement_type, m.conversion_factor_scaled, m.entered_quantity_scaled,
          m.quantity_delta_scaled, m.balance_before_scaled, m.balance_after_scaled,
          m.unit_cost_minor, m.reference_type, m.reference_id,
          m.idempotency_key, m.reason_note, m.actor_user_id, m.created_at
        FROM stock_movements m
        INNER JOIN warehouses w ON w.company_id = m.company_id AND w.id = m.warehouse_id
        INNER JOIN products p ON p.company_id = m.company_id AND p.id = m.product_id
        INNER JOIN product_variants v ON v.company_id = m.company_id AND v.id = m.variant_id
        INNER JOIN units_of_measure u ON u.company_id = m.company_id AND u.id = m.unit_id
        $filterBuffer
        ORDER BY m.created_at DESC, m.rowid DESC
        LIMIT ?;
        ''',
        variables: variables,
      ).get();

      final list = <StockMovementEntity>[];
      for (final r in rows) {
        final bId = r.read<String>('branch_id');
        if (!accessContext.canAccessBranch(bId)) {
          continue;
        }
        list.add(_mapMovementRow(r));
      }

      return Right(list);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_STOCK_MOVEMENTS_QUERY',
          messageAr: 'تعذر جلب سجل حركات المخزون.',
          messageEn: 'Failed to load stock movements: $e',
        ),
      );
    }
  }

  @override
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
  }) async {
    final effectiveCompanyId = input?.companyId ?? companyId ?? accessContext.actorCompanyId;
    final effectiveBranchId = input?.branchId ?? branchId ?? '';
    final effectiveWarehouseId = input?.warehouseId ?? warehouseId ?? '';
    final effectiveProductId = input?.productId ?? productId ?? '';
    final effectiveVariantId = input?.variantId ?? variantId ?? '';
    final effectiveUnitId = input?.unitId ?? unitId ?? '';
    final effectiveMovementType = input?.movementType ?? movementType ?? StockMovementType.receipt;
    final effectiveConversionFactorScaled =
        input?.conversionFactorScaled ?? conversionFactorScaled ?? AppConstants.quantityScaleFactor;
    final effectiveEnteredQuantityScaled =
        input?.enteredQuantityScaled ?? enteredQuantityScaled ?? 0;
    final effectiveUnitCostMinor = input?.unitCostMinor ?? unitCostMinor;
    final effectiveReferenceType = input?.referenceType ?? referenceType;
    final effectiveReferenceId = input?.referenceId ?? referenceId;
    final effectiveIdempotencyKey = input?.idempotencyKey ?? idempotencyKey ?? '';
    final effectiveReasonNote = input?.reasonNote ?? reasonNote;

    if (effectiveMovementType == StockMovementType.kitchenConsumption ||
        effectiveMovementType == StockMovementType.kitchenWaste) {
      if (!accessContext.isActorActive) {
        return const Left(
          AuthorizationFailure(
            requiredPermission: 'user.active',
            messageAr: 'تم تعطيل حساب المستخدم الحالي.',
            messageEn: 'Current user account is disabled.',
          ),
        );
      }
      if (accessContext.actorCompanyId != effectiveCompanyId ||
          !accessContext.canAccessBranch(effectiveBranchId)) {
        return const Left(TenantIsolationFailure());
      }
      if (!accessContext.hasPermission(PermissionKeys.restaurantOperate) &&
          !accessContext.hasPermission(PermissionKeys.posOperate)) {
        return const Left(
          AuthorizationFailure(
            requiredPermission: PermissionKeys.restaurantOperate,
          ),
        );
      }
    } else {
      final String requiredPerm;
      if (effectiveMovementType == StockMovementType.posSale ||
          effectiveMovementType == StockMovementType.posReturn) {
        requiredPerm = PermissionKeys.posOperate;
      } else if (effectiveMovementType == StockMovementType.posVoidReversal ||
          effectiveMovementType == StockMovementType.kitchenCancelReversal) {
        requiredPerm = PermissionKeys.posCancelOrReturn;
      } else if (effectiveMovementType == StockMovementType.purchaseReceipt ||
          effectiveMovementType == StockMovementType.purchaseReturn) {
        requiredPerm = PermissionKeys.purchasesManage;
      } else if (effectiveMovementType == StockMovementType.adjustmentIn ||
          effectiveMovementType == StockMovementType.adjustmentOut ||
          effectiveMovementType == StockMovementType.authorizedCorrection ||
          effectiveMovementType == StockMovementType.stocktakeAdjustment) {
        requiredPerm = PermissionKeys.inventoryAdjust;
      } else {
        requiredPerm = PermissionKeys.inventoryOperate;
      }

      final permCheck = AuthorizationGuard.checkBranchPermission(
        context: accessContext,
        targetCompanyId: effectiveCompanyId,
        targetBranchId: effectiveBranchId,
        requiredPermission: requiredPerm,
      );
      if (permCheck.isLeft()) {
        return permCheck.fold(Left.new, (_) => throw StateError('Unreachable'));
      }
    }

    try {
      late StockMovementEntity recordedMovement;
      await _db.transaction(() async {
        recordedMovement = await _applyStockDeltaInTx(
          companyId: effectiveCompanyId,
          branchId: effectiveBranchId,
          warehouseId: effectiveWarehouseId,
          productId: effectiveProductId,
          variantId: effectiveVariantId,
          unitId: effectiveUnitId,
          movementType: effectiveMovementType,
          conversionFactorScaled: effectiveConversionFactorScaled,
          enteredQuantityScaled: effectiveEnteredQuantityScaled,
          unitCostMinor: effectiveUnitCostMinor,
          referenceType: effectiveReferenceType,
          referenceId: effectiveReferenceId,
          idempotencyKey: effectiveIdempotencyKey.trim(),
          reasonNote: effectiveReasonNote,
          actorUserId: accessContext.actorUserId,
        );
      });
      return Right(recordedMovement);
    } on _DomainTxException catch (e) {
      return Left(e.failure);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_RECORD_MOVEMENT_TX',
          messageAr: 'فشل تسجيل حركة المخزون داخل قاعدة البيانات.',
          messageEn: 'Failed to record stock movement: $e',
        ),
      );
    }
  }

  /// Internal transactional helper that validates relational integrity, checks idempotency,
  /// enforces company `allow_negative_stock` rule, updates `stock_balances`, inserts into
  /// immutable `stock_movements`, and writes an `audit_logs` record.
  Future<StockMovementEntity> _applyStockDeltaInTx({
    required String companyId,
    required String branchId,
    required String warehouseId,
    required String productId,
    required String variantId,
    required String unitId,
    required StockMovementType movementType,
    required int conversionFactorScaled,
    required int enteredQuantityScaled,
    required int unitCostMinor,
    required String referenceType,
    String? referenceId,
    required String idempotencyKey,
    String? reasonNote,
    required String actorUserId,
  }) async {
    // 1. Idempotency check: if movement with (company_id, idempotency_key) already exists, return it!
    final existingMoveRows = await _db.customSelect(
      '''
      SELECT
        m.id, m.company_id, m.branch_id, m.warehouse_id,
        w.name_ar AS warehouse_name_ar,
        m.product_id, p.sku AS product_sku, p.name_ar AS product_name_ar,
        m.variant_id, v.variant_code, v.name_ar AS variant_name_ar,
        m.unit_id, u.code AS unit_code,
        m.movement_type, m.conversion_factor_scaled, m.entered_quantity_scaled,
        m.quantity_delta_scaled, m.balance_before_scaled, m.balance_after_scaled,
        m.unit_cost_minor, m.reference_type, m.reference_id,
        m.idempotency_key, m.reason_note, m.actor_user_id, m.created_at
      FROM stock_movements m
      INNER JOIN warehouses w ON w.company_id = m.company_id AND w.id = m.warehouse_id
      INNER JOIN products p ON p.company_id = m.company_id AND p.id = m.product_id
      INNER JOIN product_variants v ON v.company_id = m.company_id AND v.id = m.variant_id
      INNER JOIN units_of_measure u ON u.company_id = m.company_id AND u.id = m.unit_id
      WHERE m.company_id = ? AND m.idempotency_key = ?
      LIMIT 1;
      ''',
      variables: [
        Variable.withString(companyId),
        Variable.withString(idempotencyKey),
      ],
    ).get();

    if (existingMoveRows.isNotEmpty) {
      return _mapMovementRow(existingMoveRows.first);
    }

    // 2. Validate company & allow_negative_stock setting
    final companyRows = await _db.customSelect(
      'SELECT allow_negative_stock, is_active FROM companies WHERE id = ? AND deleted_at IS NULL LIMIT 1;',
      variables: [Variable.withString(companyId)],
    ).get();

    if (companyRows.isEmpty || companyRows.first.read<int>('is_active') != 1) {
      throw const _DomainTxException(
        ValidationFailure(
          code: 'ERR_INACTIVE_OR_MISSING_COMPANY',
          messageAr: 'الشركة غير موجودة أو غير نشطة.',
          messageEn: 'Company is missing or inactive.',
        ),
      );
    }
    final allowNegativeStock =
        companyRows.first.read<int>('allow_negative_stock') == 1;

    // 3. Validate warehouse belongs to (companyId, branchId) and is active
    final whRows = await _db.customSelect(
      '''
      SELECT name_ar, is_active FROM warehouses
      WHERE company_id = ? AND branch_id = ? AND id = ? AND deleted_at IS NULL
      LIMIT 1;
      ''',
      variables: [
        Variable.withString(companyId),
        Variable.withString(branchId),
        Variable.withString(warehouseId),
      ],
    ).get();

    if (whRows.isEmpty || whRows.first.read<int>('is_active') != 1) {
      throw const _DomainTxException(
        ValidationFailure(
          code: 'ERR_INVALID_WAREHOUSE_BRANCH_RELATION',
          messageAr: 'المستودع المحدد لا ينتمي إلى الفرع أو الشركة أو أنه غير نشط.',
          messageEn: 'Warehouse does not belong to the specified branch/company or is inactive.',
        ),
      );
    }
    final warehouseNameAr = whRows.first.read<String>('name_ar');

    // 4. Validate product, variant, and unit belong to companyId
    final itemRows = await _db.customSelect(
      '''
      SELECT
        p.sku AS product_sku, p.name_ar AS product_name_ar, p.track_inventory, p.is_active AS p_active,
        p.base_unit_id,
        v.variant_code, v.name_ar AS variant_name_ar, v.is_active AS v_active,
        u.code AS unit_code, bu.allow_decimal_qty AS base_allow_decimal
      FROM products p
      INNER JOIN product_variants v ON v.company_id = p.company_id AND v.product_id = p.id
      INNER JOIN units_of_measure u ON u.company_id = p.company_id AND u.id = ?
      INNER JOIN units_of_measure bu ON bu.company_id = p.company_id AND bu.id = p.base_unit_id
      WHERE p.company_id = ? AND p.id = ? AND v.id = ? AND p.deleted_at IS NULL AND v.deleted_at IS NULL
      LIMIT 1;
      ''',
      variables: [
        Variable.withString(unitId),
        Variable.withString(companyId),
        Variable.withString(productId),
        Variable.withString(variantId),
      ],
    ).get();

    if (itemRows.isEmpty) {
      throw const _DomainTxException(
        ValidationFailure(
          code: 'ERR_INVALID_PRODUCT_VARIANT_UNIT_RELATION',
          messageAr: 'الصنف أو المتغير أو وحدة القياس لا تنتمي إلى هذه الشركة.',
          messageEn: 'Product, variant, or unit of measure does not belong to this company.',
        ),
      );
    }

    final itemMeta = itemRows.first;
    // Allow historical returns/voids even if a product was later deactivated, but require active for new outflows
    final isReturnOrVoid = movementType == StockMovementType.posReturn ||
        movementType == StockMovementType.posVoidReversal ||
        movementType == StockMovementType.kitchenCancelReversal ||
        movementType == StockMovementType.transferCancelReturn ||
        movementType == StockMovementType.purchaseReturn;
    if (!isReturnOrVoid &&
        (itemMeta.read<int>('p_active') != 1 ||
            itemMeta.read<int>('v_active') != 1)) {
      throw const _DomainTxException(
        ValidationFailure(
          code: 'ERR_INACTIVE_PRODUCT_OR_VARIANT',
          messageAr: 'لا يمكن إجراء حركة مخزنية على صنف أو متغير معطل.',
          messageEn: 'Cannot perform inventory movement on an inactive product or variant.',
        ),
      );
    }

    final baseAllowDecimal = itemMeta.read<int>('base_allow_decimal') == 1;
    if (!UnitConversionCalculator.isValidConversionFactor(
      conversionFactorScaled: conversionFactorScaled,
      baseUnitAllowsDecimals: baseAllowDecimal,
    )) {
      throw const _DomainTxException(
        ValidationFailure(
          code: 'ERR_INVALID_MOVEMENT_CONVERSION_FACTOR',
          messageAr: 'معامل تحويل الوحدة غير متوافق مع الوحدة الأساسية للصنف.',
          messageEn: 'Unit conversion factor is incompatible with the product base unit.',
        ),
      );
    }

    final absBaseQtyScaled = UnitConversionCalculator.toBaseQuantityScaled(
      unitQuantityScaled: enteredQuantityScaled,
      conversionFactorScaled: conversionFactorScaled,
    );

    final isOutflow = movementType == StockMovementType.issue ||
        movementType == StockMovementType.adjustmentOut ||
        movementType == StockMovementType.transferOut ||
        movementType == StockMovementType.posSale ||
        movementType == StockMovementType.purchaseReturn ||
        movementType == StockMovementType.kitchenConsumption ||
        movementType == StockMovementType.kitchenWaste;

    final quantityDeltaScaled =
        isOutflow ? -absBaseQtyScaled : absBaseQtyScaled;

    // 5. Read current stock balance for (companyId, warehouseId, variantId)
    final balanceRows = await _db.customSelect(
      '''
      SELECT id, quantity_on_hand_scaled, weighted_avg_cost_scaled
      FROM stock_balances
      WHERE company_id = ? AND warehouse_id = ? AND variant_id = ?
      LIMIT 1;
      ''',
      variables: [
        Variable.withString(companyId),
        Variable.withString(warehouseId),
        Variable.withString(variantId),
      ],
    ).get();

    final balanceBeforeScaled = balanceRows.isEmpty
        ? 0
        : balanceRows.first.read<int>('quantity_on_hand_scaled');
    final currentAvgCost = balanceRows.isEmpty
        ? unitCostMinor
        : balanceRows.first.read<int>('weighted_avg_cost_scaled');

    final balanceAfterScaled = balanceBeforeScaled + quantityDeltaScaled;

    // 6. Enforce configurable negative inventory rule
    if (balanceAfterScaled < 0 && !allowNegativeStock) {
      throw _DomainTxException(
        InsufficientStockFailure(
          productId: productId,
          requestedScaled: absBaseQtyScaled,
          availableScaled: balanceBeforeScaled,
        ),
      );
    }

    // 7. Compute updated weighted average cost on positive receipts
    int newAvgCost = currentAvgCost;
    if (!isOutflow && unitCostMinor > 0 && balanceAfterScaled > 0) {
      if (balanceBeforeScaled <= 0) {
        newAvgCost = unitCostMinor;
      } else {
        final totalOldValue = balanceBeforeScaled * currentAvgCost;
        final totalNewValue = absBaseQtyScaled * unitCostMinor;
        newAvgCost =
            (totalOldValue + totalNewValue) ~/ balanceAfterScaled;
      }
    }

    final now = DateTime.now().millisecondsSinceEpoch;

    if (balanceRows.isEmpty) {
      await _db.customStatement(
        '''
        INSERT INTO stock_balances (
          id, company_id, branch_id, warehouse_id, product_id, variant_id,
          quantity_on_hand_scaled, reserved_quantity_scaled, weighted_avg_cost_scaled,
          last_movement_at, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, 0, ?, ?, ?);
        ''',
        [
          IdGenerator.newUuidV7(),
          companyId,
          branchId,
          warehouseId,
          productId,
          variantId,
          balanceAfterScaled,
          newAvgCost,
          now,
          now,
        ],
      );
    } else {
      final balanceId = balanceRows.first.read<String>('id');
      await _db.customStatement(
        '''
        UPDATE stock_balances
        SET quantity_on_hand_scaled = ?,
            weighted_avg_cost_scaled = ?,
            last_movement_at = ?,
            updated_at = ?,
            sync_version = sync_version + 1
        WHERE id = ? AND company_id = ?;
        ''',
        [
          balanceAfterScaled,
          newAvgCost,
          now,
          now,
          balanceId,
          companyId,
        ],
      );
    }

    // 8. Insert immutable stock movement record
    final movementId = IdGenerator.newUuidV7();
    await _db.customStatement(
      '''
      INSERT INTO stock_movements (
        id, company_id, branch_id, warehouse_id, product_id, variant_id, unit_id,
        movement_type, conversion_factor_scaled, entered_quantity_scaled,
        quantity_delta_scaled, balance_before_scaled, balance_after_scaled,
        unit_cost_minor, reference_type, reference_id, idempotency_key,
        reason_note, actor_user_id, created_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
      ''',
      [
        movementId,
        companyId,
        branchId,
        warehouseId,
        productId,
        variantId,
        unitId,
        movementType.code,
        conversionFactorScaled,
        enteredQuantityScaled,
        quantityDeltaScaled,
        balanceBeforeScaled,
        balanceAfterScaled,
        unitCostMinor,
        referenceType,
        referenceId,
        idempotencyKey,
        reasonNote,
        actorUserId,
        now,
      ],
    );

    // 9. Audit Log
    await _insertAuditLog(
      companyId: companyId,
      branchId: branchId,
      actorUserId: actorUserId,
      actionKey: 'STOCK_MOVEMENT_${movementType.code}',
      entityType: 'STOCK_MOVEMENT',
      entityId: movementId,
      details: {
        'warehouseId': warehouseId,
        'productId': productId,
        'variantId': variantId,
        'deltaScaled': quantityDeltaScaled,
        'balanceBeforeScaled': balanceBeforeScaled,
        'balanceAfterScaled': balanceAfterScaled,
        'idempotencyKey': idempotencyKey,
        if (reasonNote != null) 'reasonNote': reasonNote,
      },
      timestamp: now,
    );

    return StockMovementEntity(
      id: movementId,
      companyId: companyId,
      branchId: branchId,
      warehouseId: warehouseId,
      warehouseNameAr: warehouseNameAr,
      productId: productId,
      productSku: itemMeta.read<String>('product_sku'),
      productNameAr: itemMeta.read<String>('product_name_ar'),
      variantId: variantId,
      variantCode: itemMeta.read<String>('variant_code'),
      variantNameAr: itemMeta.read<String>('variant_name_ar'),
      unitId: unitId,
      unitCode: itemMeta.read<String>('unit_code'),
      movementType: movementType,
      conversionFactorScaled: conversionFactorScaled,
      enteredQuantityScaled: enteredQuantityScaled,
      quantityDeltaScaled: quantityDeltaScaled,
      balanceBeforeScaled: balanceBeforeScaled,
      balanceAfterScaled: balanceAfterScaled,
      unitCostMinor: unitCostMinor,
      referenceType: referenceType,
      referenceId: referenceId,
      idempotencyKey: idempotencyKey,
      reasonNote: reasonNote,
      actorUserId: actorUserId,
      createdAt: now,
    );
  }

  // ---------------------------------------------------------------------------
  // STOCKTAKING SESSIONS
  // ---------------------------------------------------------------------------

  @override
  Future<Either<Failure, List<StocktakingSessionEntity>>>
      getStocktakingSessions({
    required AccessContext accessContext,
    required String companyId,
    String? warehouseId,
  }) async {
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }

    try {
      final variables = <Variable<Object>>[Variable.withString(companyId)];
      final filter = StringBuffer('WHERE s.company_id = ?');
      if (warehouseId != null && warehouseId.isNotEmpty) {
        filter.write(' AND s.warehouse_id = ?');
        variables.add(Variable.withString(warehouseId));
      }

      final rows = await _db.customSelect(
        '''
        SELECT
          s.id, s.company_id, s.branch_id, s.warehouse_id,
          w.name_ar AS warehouse_name_ar,
          s.session_number, s.status, s.notes,
          s.created_by_user_id, s.completed_by_user_id,
          s.created_at, s.completed_at
        FROM stocktaking_sessions s
        INNER JOIN warehouses w ON w.company_id = s.company_id AND w.id = s.warehouse_id
        $filter
        ORDER BY s.created_at DESC;
        ''',
        variables: variables,
      ).get();

      final sessions = <StocktakingSessionEntity>[];
      for (final r in rows) {
        final bId = r.read<String>('branch_id');
        if (!accessContext.canAccessBranch(bId)) continue;
        final sId = r.read<String>('id');
        final lines = await _loadStocktakingLines(companyId, sId);
        sessions.add(
          StocktakingSessionEntity(
            id: sId,
            companyId: r.read<String>('company_id'),
            branchId: bId,
            warehouseId: r.read<String>('warehouse_id'),
            warehouseNameAr: r.read<String>('warehouse_name_ar'),
            sessionNumber: r.read<String>('session_number'),
            status: StocktakingStatus.fromCode(r.read<String>('status')),
            notes: r.readNullable<String>('notes'),
            createdByUserId: r.read<String>('created_by_user_id'),
            completedByUserId: r.readNullable<String>('completed_by_user_id'),
            createdAt: r.read<int>('created_at'),
            completedAt: r.readNullable<int>('completed_at'),
            lines: lines,
          ),
        );
      }
      return Right(sessions);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_STOCKTAKING_QUERY',
          messageAr: 'تعذر جلب جلسات الجرد المخزني.',
          messageEn: 'Failed to load stocktaking sessions: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, StocktakingSessionEntity>> getStocktakingSessionById({
    required AccessContext accessContext,
    required String companyId,
    required String sessionId,
  }) async {
    final allRes = await getStocktakingSessions(
      accessContext: accessContext,
      companyId: companyId,
    );
    return allRes.fold(
      Left.new,
      (list) {
        final found = list.where((s) => s.id == sessionId).firstOrNull;
        if (found == null) {
          return const Left(
            ValidationFailure(
              code: 'ERR_STOCKTAKING_SESSION_NOT_FOUND',
              messageAr: 'جلسة الجرد المطلوبة غير موجودة.',
              messageEn: 'Stocktaking session not found.',
            ),
          );
        }
        return Right(found);
      },
    );
  }

  @override
  Future<Either<Failure, StocktakingSessionEntity>> createStocktakingSession({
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

    try {
      final sessionId = IdGenerator.newUuidV7();
      final now = DateTime.now().millisecondsSinceEpoch;

      await _db.transaction(() async {
        // Verify warehouse belongs to (companyId, branchId)
        final whCheck = await _db.customSelect(
          'SELECT id FROM warehouses WHERE company_id = ? AND branch_id = ? AND id = ? AND is_active = 1 LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(branchId),
            Variable.withString(warehouseId),
          ],
        ).get();
        if (whCheck.isEmpty) {
          throw const _DomainTxException(
            ValidationFailure(
              code: 'ERR_INVALID_STOCKTAKE_WAREHOUSE',
              messageAr: 'المستودع المحدد غير صالح أو لا ينتمي لهذا الفرع.',
              messageEn: 'Warehouse does not belong to branch/company.',
            ),
          );
        }

        await _db.customStatement(
          '''
          INSERT INTO stocktaking_sessions (
            id, company_id, branch_id, warehouse_id, session_number, status,
            notes, created_by_user_id, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, 'DRAFT', ?, ?, ?, ?);
          ''',
          [
            sessionId,
            companyId,
            branchId,
            warehouseId,
            sessionNumber.trim().toUpperCase(),
            notes,
            accessContext.actorUserId,
            now,
            now,
          ],
        );

        // Snapshot all active tracked variants for this warehouse
        final variantRows = await _db.customSelect(
          '''
          SELECT
            p.id AS product_id,
            v.id AS variant_id,
            COALESCE(sb.quantity_on_hand_scaled, 0) AS expected_qty_scaled
          FROM products p
          INNER JOIN product_variants v ON v.company_id = p.company_id AND v.product_id = p.id
          LEFT JOIN stock_balances sb
            ON sb.company_id = p.company_id AND sb.warehouse_id = ? AND sb.variant_id = v.id
          WHERE p.company_id = ? AND p.track_inventory = 1 AND p.is_active = 1 AND v.is_active = 1
            AND p.deleted_at IS NULL AND v.deleted_at IS NULL;
          ''',
          variables: [
            Variable.withString(warehouseId),
            Variable.withString(companyId),
          ],
        ).get();

        for (final vr in variantRows) {
          final expectedQty = vr.read<int>('expected_qty_scaled');
          await _db.customStatement(
            '''
            INSERT INTO stocktaking_lines (
              id, company_id, session_id, product_id, variant_id,
              expected_qty_scaled, counted_qty_scaled, discrepancy_qty_scaled,
              updated_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, 0, ?);
            ''',
            [
              IdGenerator.newUuidV7(),
              companyId,
              sessionId,
              vr.read<String>('product_id'),
              vr.read<String>('variant_id'),
              expectedQty,
              expectedQty,
              now,
            ],
          );
        }

        await _insertAuditLog(
          companyId: companyId,
          branchId: branchId,
          actorUserId: accessContext.actorUserId,
          actionKey: 'STOCKTAKING_SESSION_CREATED',
          entityType: 'STOCKTAKING_SESSION',
          entityId: sessionId,
          details: {
            'sessionNumber': sessionNumber,
            'warehouseId': warehouseId,
            'lineCount': variantRows.length,
          },
          timestamp: now,
        );
      });

      return await getStocktakingSessionById(
        accessContext: accessContext,
        companyId: companyId,
        sessionId: sessionId,
      );
    } on _DomainTxException catch (e) {
      return Left(e.failure);
    } catch (e) {
      return Left(
        ValidationFailure(
          code: 'ERR_STOCKTAKING_CREATE',
          messageAr: 'تعذر إنشاء جلسة الجرد (تأكد من عدم تكرار رقم الجلسة).',
          messageEn: 'Failed to create stocktaking session: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, StocktakingSessionEntity>> updateStocktakingLineCount({
    required AccessContext accessContext,
    required String companyId,
    required String sessionId,
    required String variantId,
    required int countedQtyScaled,
    String? reasonNote,
  }) async {
    try {
      final sessionRes = await getStocktakingSessionById(
        accessContext: accessContext,
        companyId: companyId,
        sessionId: sessionId,
      );
      if (sessionRes.isLeft()) return sessionRes;
      final session = sessionRes.getRight().toNullable()!;

      final permCheck = AuthorizationGuard.checkBranchPermission(
        context: accessContext,
        targetCompanyId: companyId,
        targetBranchId: session.branchId,
        requiredPermission: PermissionKeys.inventoryOperate,
      );
      final permFailure = permCheck.getLeft().toNullable();
      if (permFailure != null) {
        return Left(permFailure);
      }

      if (session.status != StocktakingStatus.draft) {
        return const Left(
          ValidationFailure(
            code: 'ERR_STOCKTAKE_NOT_DRAFT',
            messageAr: 'لا يمكن تعديل كميات الجرد بعد اعتماد الجلسة أو إلغائها.',
            messageEn: 'Cannot modify counts on a completed or cancelled stocktaking session.',
          ),
        );
      }

      final line =
          session.lines.where((l) => l.variantId == variantId).firstOrNull;
      if (line == null) {
        return const Left(
          ValidationFailure(
            code: 'ERR_STOCKTAKE_LINE_NOT_FOUND',
            messageAr: 'الصنف غير موجود ضمن جلسة الجرد الحالية.',
            messageEn: 'Variant line not found in this stocktaking session.',
          ),
        );
      }

      final discrepancy = countedQtyScaled - line.expectedQtyScaled;
      final now = DateTime.now().millisecondsSinceEpoch;

      await _db.customStatement(
        '''
        UPDATE stocktaking_lines
        SET counted_qty_scaled = ?,
            discrepancy_qty_scaled = ?,
            reason_note = ?,
            updated_at = ?
        WHERE company_id = ? AND session_id = ? AND variant_id = ?;
        ''',
        [
          countedQtyScaled,
          discrepancy,
          reasonNote,
          now,
          companyId,
          sessionId,
          variantId,
        ],
      );

      return await getStocktakingSessionById(
        accessContext: accessContext,
        companyId: companyId,
        sessionId: sessionId,
      );
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_STOCKTAKE_UPDATE_LINE',
          messageAr: 'تعذر تحديث الكمية المعدودة.',
          messageEn: 'Failed to update stocktaking line count: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, StocktakingSessionEntity>> completeStocktakingSession({
    required AccessContext accessContext,
    required String companyId,
    required String sessionId,
    required String idempotencyKey,
  }) async {
    try {
      final sessionRes = await getStocktakingSessionById(
        accessContext: accessContext,
        companyId: companyId,
        sessionId: sessionId,
      );
      if (sessionRes.isLeft()) return sessionRes;
      final session = sessionRes.getRight().toNullable()!;

      final permCheck = AuthorizationGuard.checkBranchPermission(
        context: accessContext,
        targetCompanyId: companyId,
        targetBranchId: session.branchId,
        requiredPermission: PermissionKeys.inventoryAdjust,
      );
      final permFailure = permCheck.getLeft().toNullable();
      if (permFailure != null) {
        return Left(permFailure);
      }

      // Idempotent return if already completed
      if (session.status == StocktakingStatus.completed) {
        return Right(session);
      }

      if (session.status == StocktakingStatus.cancelled) {
        return const Left(
          ValidationFailure(
            code: 'ERR_STOCKTAKE_CANCELLED',
            messageAr: 'لا يمكن اعتماد جلسة جرد ملغاة.',
            messageEn: 'Cannot complete a cancelled stocktaking session.',
          ),
        );
      }

      await _db.transaction(() async {
        final now = DateTime.now().millisecondsSinceEpoch;

        // Re-read current balances for each line with discrepancy and apply adjustment movement
        for (final line in session.lines) {
          // Fetch current live balance in case movements happened since snapshot
          final balRows = await _db.customSelect(
            '''
            SELECT COALESCE(sb.quantity_on_hand_scaled, 0) AS current_qty,
                   p.base_unit_id
            FROM products p
            LEFT JOIN stock_balances sb
              ON sb.company_id = p.company_id AND sb.warehouse_id = ? AND sb.variant_id = ?
            WHERE p.company_id = ? AND p.id = ?
            LIMIT 1;
            ''',
            variables: [
              Variable.withString(session.warehouseId),
              Variable.withString(line.variantId),
              Variable.withString(companyId),
              Variable.withString(line.productId),
            ],
          ).get();

          if (balRows.isEmpty) continue;
          final currentLiveQty = balRows.first.read<int>('current_qty');
          final baseUnitId = balRows.first.read<String>('base_unit_id');
          final liveDiscrepancy = line.countedQtyScaled - currentLiveQty;

          // Update line snapshot so discrepancy reflects exact reconciliation delta
          await _db.customStatement(
            '''
            UPDATE stocktaking_lines
            SET expected_qty_scaled = ?, discrepancy_qty_scaled = ?, updated_at = ?
            WHERE company_id = ? AND session_id = ? AND variant_id = ?;
            ''',
            [
              currentLiveQty,
              liveDiscrepancy,
              now,
              companyId,
              sessionId,
              line.variantId,
            ],
          );

          if (liveDiscrepancy == 0) continue;

          final isShortage = liveDiscrepancy < 0;
          await _applyStockDeltaInTx(
            companyId: companyId,
            branchId: session.branchId,
            warehouseId: session.warehouseId,
            productId: line.productId,
            variantId: line.variantId,
            unitId: baseUnitId,
            movementType: isShortage
                ? StockMovementType.adjustmentOut
                : StockMovementType.stocktakeAdjustment,
            conversionFactorScaled: AppConstants.quantityScaleFactor,
            enteredQuantityScaled: liveDiscrepancy.abs(),
            unitCostMinor: 0,
            referenceType: 'STOCKTAKING_SESSION',
            referenceId: sessionId,
            idempotencyKey: '${idempotencyKey}_${sessionId}_${line.variantId}',
            reasonNote: line.reasonNote ??
                'تسوية جرد فعلي جلسة رقم ${session.sessionNumber}',
            actorUserId: accessContext.actorUserId,
          );
        }

        await _db.customStatement(
          '''
          UPDATE stocktaking_sessions
          SET status = 'COMPLETED',
              completed_by_user_id = ?,
              completed_at = ?,
              updated_at = ?,
              sync_version = sync_version + 1
          WHERE company_id = ? AND id = ?;
          ''',
          [
            accessContext.actorUserId,
            now,
            now,
            companyId,
            sessionId,
          ],
        );

        await _insertAuditLog(
          companyId: companyId,
          branchId: session.branchId,
          actorUserId: accessContext.actorUserId,
          actionKey: 'STOCKTAKING_SESSION_COMPLETED',
          entityType: 'STOCKTAKING_SESSION',
          entityId: sessionId,
          details: {
            'sessionNumber': session.sessionNumber,
            'warehouseId': session.warehouseId,
          },
          timestamp: now,
        );
      });

      return await getStocktakingSessionById(
        accessContext: accessContext,
        companyId: companyId,
        sessionId: sessionId,
      );
    } on _DomainTxException catch (e) {
      return Left(e.failure);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_STOCKTAKE_COMPLETE_TX',
          messageAr: 'فشل اعتماد جلسة الجرد المخزني.',
          messageEn: 'Failed to complete stocktaking session: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, StocktakingSessionEntity>> cancelStocktakingSession({
    required AccessContext accessContext,
    required String companyId,
    required String sessionId,
    required String reasonNote,
  }) async {
    final sessionRes = await getStocktakingSessionById(
      accessContext: accessContext,
      companyId: companyId,
      sessionId: sessionId,
    );
    if (sessionRes.isLeft()) return sessionRes;
    final session = sessionRes.getRight().toNullable()!;

    if (session.status == StocktakingStatus.completed) {
      return const Left(
        ValidationFailure(
          code: 'ERR_CANNOT_CANCEL_COMPLETED_STOCKTAKE',
          messageAr: 'لا يمكن إلغاء جلسة جرد تم اعتمادها وترحيلها للمخزون.',
          messageEn: 'Cannot cancel an already completed stocktaking session.',
        ),
      );
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.customStatement(
      '''
      UPDATE stocktaking_sessions
      SET status = 'CANCELLED', notes = ?, updated_at = ?
      WHERE company_id = ? AND id = ?;
      ''',
      [reasonNote, now, companyId, sessionId],
    );

    return getStocktakingSessionById(
      accessContext: accessContext,
      companyId: companyId,
      sessionId: sessionId,
    );
  }

  Future<List<StocktakingLineEntity>> _loadStocktakingLines(
    String companyId,
    String sessionId,
  ) async {
    final rows = await _db.customSelect(
      '''
      SELECT
        l.id, l.company_id, l.session_id, l.product_id,
        p.sku AS product_sku, p.name_ar AS product_name_ar,
        l.variant_id, v.variant_code, v.name_ar AS variant_name_ar,
        u.name_ar AS base_unit_name_ar,
        l.expected_qty_scaled, l.counted_qty_scaled, l.discrepancy_qty_scaled,
        l.reason_note, l.updated_at
      FROM stocktaking_lines l
      INNER JOIN products p ON p.company_id = l.company_id AND p.id = l.product_id
      INNER JOIN product_variants v ON v.company_id = l.company_id AND v.id = l.variant_id
      INNER JOIN units_of_measure u ON u.company_id = p.company_id AND u.id = p.base_unit_id
      WHERE l.company_id = ? AND l.session_id = ?
      ORDER BY p.name_ar ASC, v.variant_code ASC;
      ''',
      variables: [
        Variable.withString(companyId),
        Variable.withString(sessionId),
      ],
    ).get();

    return rows
        .map(
          (r) => StocktakingLineEntity(
            id: r.read<String>('id'),
            companyId: r.read<String>('company_id'),
            sessionId: r.read<String>('session_id'),
            productId: r.read<String>('product_id'),
            productSku: r.read<String>('product_sku'),
            productNameAr: r.read<String>('product_name_ar'),
            variantId: r.read<String>('variant_id'),
            variantCode: r.read<String>('variant_code'),
            variantNameAr: r.read<String>('variant_name_ar'),
            baseUnitNameAr: r.read<String>('base_unit_name_ar'),
            expectedQtyScaled: r.read<int>('expected_qty_scaled'),
            countedQtyScaled: r.read<int>('counted_qty_scaled'),
            discrepancyQtyScaled: r.read<int>('discrepancy_qty_scaled'),
            reasonNote: r.readNullable<String>('reason_note'),
            updatedAt: r.read<int>('updated_at'),
          ),
        )
        .toList();
  }

  // ---------------------------------------------------------------------------
  // INTER-WAREHOUSE & INTER-BRANCH STOCK TRANSFERS
  // ---------------------------------------------------------------------------

  @override
  Future<Either<Failure, List<StockTransferEntity>>> getStockTransfers({
    required AccessContext accessContext,
    required String companyId,
    String? warehouseId,
    StockTransferStatus? statusFilter,
  }) async {
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }

    try {
      final variables = <Variable<Object>>[Variable.withString(companyId)];
      final filter = StringBuffer('WHERE t.company_id = ?');

      if (warehouseId != null && warehouseId.isNotEmpty) {
        filter.write(
          ' AND (t.source_warehouse_id = ? OR t.destination_warehouse_id = ?)',
        );
        variables.add(Variable.withString(warehouseId));
        variables.add(Variable.withString(warehouseId));
      }
      if (statusFilter != null) {
        filter.write(' AND t.status = ?');
        variables.add(Variable.withString(statusFilter.code));
      }

      final rows = await _db.customSelect(
        '''
        SELECT
          t.id, t.company_id, t.transfer_number,
          t.source_branch_id, sb.name_ar AS source_branch_name_ar,
          t.source_warehouse_id, sw.name_ar AS source_warehouse_name_ar,
          t.destination_branch_id, db.name_ar AS destination_branch_name_ar,
          t.destination_warehouse_id, dw.name_ar AS destination_warehouse_name_ar,
          t.status, t.notes, t.idempotency_key,
          t.created_by_user_id, t.dispatched_by_user_id,
          t.received_by_user_id, t.cancelled_by_user_id,
          t.created_at, t.dispatched_at, t.received_at, t.cancelled_at
        FROM stock_transfers t
        INNER JOIN branches sb ON sb.company_id = t.company_id AND sb.id = t.source_branch_id
        INNER JOIN warehouses sw ON sw.company_id = t.company_id AND sw.id = t.source_warehouse_id
        INNER JOIN branches db ON db.company_id = t.company_id AND db.id = t.destination_branch_id
        INNER JOIN warehouses dw ON dw.company_id = t.company_id AND dw.id = t.destination_warehouse_id
        $filter
        ORDER BY t.created_at DESC;
        ''',
        variables: variables,
      ).get();

      final list = <StockTransferEntity>[];
      for (final r in rows) {
        final srcBranch = r.read<String>('source_branch_id');
        final dstBranch = r.read<String>('destination_branch_id');
        if (!accessContext.canAccessBranch(srcBranch) &&
            !accessContext.canAccessBranch(dstBranch)) {
          continue;
        }

        final transferId = r.read<String>('id');
        final items = await _loadTransferItems(companyId, transferId);
        list.add(
          StockTransferEntity(
            id: transferId,
            companyId: r.read<String>('company_id'),
            transferNumber: r.read<String>('transfer_number'),
            sourceBranchId: srcBranch,
            sourceBranchNameAr: r.read<String>('source_branch_name_ar'),
            sourceWarehouseId: r.read<String>('source_warehouse_id'),
            sourceWarehouseNameAr: r.read<String>('source_warehouse_name_ar'),
            destinationBranchId: dstBranch,
            destinationBranchNameAr:
                r.read<String>('destination_branch_name_ar'),
            destinationWarehouseId: r.read<String>('destination_warehouse_id'),
            destinationWarehouseNameAr:
                r.read<String>('destination_warehouse_name_ar'),
            status: StockTransferStatus.fromCode(r.read<String>('status')),
            notes: r.readNullable<String>('notes'),
            idempotencyKey: r.read<String>('idempotency_key'),
            createdByUserId: r.read<String>('created_by_user_id'),
            dispatchedByUserId: r.readNullable<String>('dispatched_by_user_id'),
            receivedByUserId: r.readNullable<String>('received_by_user_id'),
            cancelledByUserId: r.readNullable<String>('cancelled_by_user_id'),
            createdAt: r.read<int>('created_at'),
            dispatchedAt: r.readNullable<int>('dispatched_at'),
            receivedAt: r.readNullable<int>('received_at'),
            cancelledAt: r.readNullable<int>('cancelled_at'),
            items: items,
          ),
        );
      }

      return Right(list);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_TRANSFERS_QUERY',
          messageAr: 'تعذر جلب مستندات التحويل المخزني.',
          messageEn: 'Failed to load stock transfers: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, StockTransferEntity>> getStockTransferById({
    required AccessContext accessContext,
    required String companyId,
    required String transferId,
  }) async {
    final allRes = await getStockTransfers(
      accessContext: accessContext,
      companyId: companyId,
    );
    return allRes.fold(
      Left.new,
      (list) {
        final found = list.where((t) => t.id == transferId).firstOrNull;
        if (found == null) {
          return const Left(
            ValidationFailure(
              code: 'ERR_TRANSFER_NOT_FOUND',
              messageAr: 'مستند التحويل المطلوب غير موجود.',
              messageEn: 'Stock transfer not found.',
            ),
          );
        }
        return Right(found);
      },
    );
  }

  Future<Either<Failure, StockTransferEntity>> createTransferDraft({
    required AccessContext accessContext,
    required CreateStockTransferInput input,
  }) {
    return createStockTransferDraft(
      accessContext: accessContext,
      companyId: input.companyId,
      transferNumber: input.transferNumber ?? 'TRF-${input.idempotencyKey}',
      sourceBranchId: input.sourceBranchId,
      sourceWarehouseId: input.sourceWarehouseId,
      destinationBranchId: input.destinationBranchId,
      destinationWarehouseId: input.destinationWarehouseId,
      items: input.items,
      idempotencyKey: input.idempotencyKey,
      notes: input.notes,
    );
  }

  Future<Either<Failure, StockTransferEntity>> dispatchTransfer({
    required AccessContext accessContext,
    required String companyId,
    required String transferId,
    required String idempotencyKey,
  }) {
    return dispatchStockTransfer(
      accessContext: accessContext,
      companyId: companyId,
      transferId: transferId,
      idempotencyKey: idempotencyKey,
    );
  }

  Future<Either<Failure, StockTransferEntity>> receiveTransfer({
    required AccessContext accessContext,
    required String companyId,
    required String transferId,
    required String idempotencyKey,
  }) {
    return receiveStockTransfer(
      accessContext: accessContext,
      companyId: companyId,
      transferId: transferId,
      idempotencyKey: idempotencyKey,
    );
  }

  @override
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
          code: 'ERR_SAME_WAREHOUSE_TRANSFER',
          messageAr: 'لا يمكن التحويل من المستودع إلى نفسه.',
          messageEn: 'Cannot transfer from a warehouse to itself.',
        ),
      );
    }

    try {
      // Idempotency check: if transfer with (companyId, idempotencyKey) already exists, return it
      final existingRows = await _db.customSelect(
        'SELECT id FROM stock_transfers WHERE company_id = ? AND idempotency_key = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(idempotencyKey.trim()),
        ],
      ).get();

      if (existingRows.isNotEmpty) {
        return await getStockTransferById(
          accessContext: accessContext,
          companyId: companyId,
          transferId: existingRows.first.read<String>('id'),
        );
      }

      final transferId = IdGenerator.newUuidV7();
      final now = DateTime.now().millisecondsSinceEpoch;

      await _db.transaction(() async {
        // Validate both source and destination warehouses belong to companyId and their respective branches
        final srcWh = await _db.customSelect(
          'SELECT id FROM warehouses WHERE company_id = ? AND branch_id = ? AND id = ? AND is_active = 1 AND deleted_at IS NULL LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(sourceBranchId),
            Variable.withString(sourceWarehouseId),
          ],
        ).get();
        final dstWh = await _db.customSelect(
          'SELECT id FROM warehouses WHERE company_id = ? AND branch_id = ? AND id = ? AND is_active = 1 AND deleted_at IS NULL LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(destinationBranchId),
            Variable.withString(destinationWarehouseId),
          ],
        ).get();

        if (srcWh.isEmpty || dstWh.isEmpty) {
          throw const _DomainTxException(
            ValidationFailure(
              code: 'ERR_INVALID_TRANSFER_WAREHOUSES',
              messageAr:
                  'المستودع المصدر أو المستودع الوجهة غير صالح أو لا ينتمي للفرع/الشركة المحددة.',
              messageEn:
                  'Source or destination warehouse is invalid or does not belong to the specified branch/company.',
            ),
          );
        }

        await _db.customStatement(
          '''
          INSERT INTO stock_transfers (
            id, company_id, transfer_number, source_branch_id, source_warehouse_id,
            destination_branch_id, destination_warehouse_id, status, notes,
            idempotency_key, created_by_user_id, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, 'DRAFT', ?, ?, ?, ?, ?);
          ''',
          [
            transferId,
            companyId,
            transferNumber.trim().toUpperCase(),
            sourceBranchId,
            sourceWarehouseId,
            destinationBranchId,
            destinationWarehouseId,
            notes,
            idempotencyKey.trim(),
            accessContext.actorUserId,
            now,
            now,
          ],
        );

        for (final item in items) {
          final baseQtyScaled = UnitConversionCalculator.toBaseQuantityScaled(
            unitQuantityScaled: item.unitQuantityScaled,
            conversionFactorScaled: item.conversionFactorScaled,
          );

          await _db.customStatement(
            '''
            INSERT INTO stock_transfer_items (
              id, company_id, transfer_id, product_id, variant_id, unit_id,
              conversion_factor_scaled, unit_quantity_scaled, base_quantity_scaled,
              unit_cost_minor, notes
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            ''',
            [
              IdGenerator.newUuidV7(),
              companyId,
              transferId,
              item.productId,
              item.variantId,
              item.unitId,
              item.conversionFactorScaled,
              item.unitQuantityScaled,
              baseQtyScaled,
              item.unitCostMinor,
              item.notes,
            ],
          );
        }

        await _insertAuditLog(
          companyId: companyId,
          branchId: sourceBranchId,
          actorUserId: accessContext.actorUserId,
          actionKey: 'STOCK_TRANSFER_DRAFT_CREATED',
          entityType: 'STOCK_TRANSFER',
          entityId: transferId,
          details: {
            'transferNumber': transferNumber,
            'sourceWarehouseId': sourceWarehouseId,
            'destinationWarehouseId': destinationWarehouseId,
            'itemCount': items.length,
          },
          timestamp: now,
        );
      });

      return await getStockTransferById(
        accessContext: accessContext,
        companyId: companyId,
        transferId: transferId,
      );
    } on _DomainTxException catch (e) {
      return Left(e.failure);
    } catch (e) {
      return Left(
        ValidationFailure(
          code: 'ERR_TRANSFER_DRAFT_CREATE',
          messageAr: 'تعذر إنشاء مستند التحويل (تأكد من عدم تكرار رقم التحويل أو الأصناف).',
          messageEn: 'Failed to create stock transfer draft: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, StockTransferEntity>> dispatchStockTransfer({
    required AccessContext accessContext,
    required String companyId,
    required String transferId,
    required String idempotencyKey,
  }) async {
    try {
      final transferRes = await getStockTransferById(
        accessContext: accessContext,
        companyId: companyId,
        transferId: transferId,
      );
      if (transferRes.isLeft()) return transferRes;
      final transfer = transferRes.getRight().toNullable()!;

      final permCheck = AuthorizationGuard.checkBranchPermission(
        context: accessContext,
        targetCompanyId: companyId,
        targetBranchId: transfer.sourceBranchId,
        requiredPermission: PermissionKeys.inventoryOperate,
      );
      final permFailure = permCheck.getLeft().toNullable();
      if (permFailure != null) {
        return Left(permFailure);
      }

      if (transfer.status != StockTransferStatus.draft) {
        return Left(
          ValidationFailure(
            code: 'ERR_TRANSFER_ALREADY_PROCESSED',
            messageAr:
                'لا يمكن إرسال هذا التحويل لأن حالته الحالية هي (${transfer.status.labelAr()}).',
            messageEn:
                'Transfer cannot be dispatched from current status (${transfer.status.code}).',
          ),
        );
      }

      await _db.transaction(() async {
        final now = DateTime.now().millisecondsSinceEpoch;

        // Deduct each item from the SOURCE warehouse ONLY.
        // CRITICAL: Destination warehouse stock is NOT increased until receiveStockTransfer() is called!
        for (final item in transfer.items) {
          await _applyStockDeltaInTx(
            companyId: companyId,
            branchId: transfer.sourceBranchId,
            warehouseId: transfer.sourceWarehouseId,
            productId: item.productId,
            variantId: item.variantId,
            unitId: item.unitId,
            movementType: StockMovementType.transferOut,
            conversionFactorScaled: item.conversionFactorScaled,
            enteredQuantityScaled: item.unitQuantityScaled,
            unitCostMinor: item.unitCostMinor,
            referenceType: 'STOCK_TRANSFER_DISPATCH',
            referenceId: transfer.id,
            idempotencyKey:
                '${idempotencyKey}_dispatch_${transfer.id}_${item.id}',
            reasonNote:
                'إرسال تحويل مخزني رقم ${transfer.transferNumber} إلى ${transfer.destinationWarehouseNameAr}',
            actorUserId: accessContext.actorUserId,
          );
        }

        await _db.customStatement(
          '''
          UPDATE stock_transfers
          SET status = 'DISPATCHED',
              dispatched_by_user_id = ?,
              dispatched_at = ?,
              updated_at = ?,
              sync_version = sync_version + 1
          WHERE company_id = ? AND id = ?;
          ''',
          [
            accessContext.actorUserId,
            now,
            now,
            companyId,
            transfer.id,
          ],
        );

        await _insertAuditLog(
          companyId: companyId,
          branchId: transfer.sourceBranchId,
          actorUserId: accessContext.actorUserId,
          actionKey: 'STOCK_TRANSFER_DISPATCHED',
          entityType: 'STOCK_TRANSFER',
          entityId: transfer.id,
          details: {
            'transferNumber': transfer.transferNumber,
            'sourceWarehouseId': transfer.sourceWarehouseId,
            'destinationWarehouseId': transfer.destinationWarehouseId,
          },
          timestamp: now,
        );
      });

      return await getStockTransferById(
        accessContext: accessContext,
        companyId: companyId,
        transferId: transferId,
      );
    } on _DomainTxException catch (e) {
      return Left(e.failure);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_TRANSFER_DISPATCH_TX',
          messageAr: 'تعذر إرسال التحويل المخزني.',
          messageEn: 'Failed to dispatch stock transfer: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, StockTransferEntity>> receiveStockTransfer({
    required AccessContext accessContext,
    required String companyId,
    required String transferId,
    required String idempotencyKey,
  }) async {
    try {
      final transferRes = await getStockTransferById(
        accessContext: accessContext,
        companyId: companyId,
        transferId: transferId,
      );
      if (transferRes.isLeft()) return transferRes;
      final transfer = transferRes.getRight().toNullable()!;

      final permCheck = AuthorizationGuard.checkBranchPermission(
        context: accessContext,
        targetCompanyId: companyId,
        targetBranchId: transfer.destinationBranchId,
        requiredPermission: PermissionKeys.inventoryOperate,
      );
      final permFailure = permCheck.getLeft().toNullable();
      if (permFailure != null) {
        return Left(permFailure);
      }

      if (transfer.status != StockTransferStatus.dispatched) {
        return Left(
          ValidationFailure(
            code: 'ERR_TRANSFER_NOT_DISPATCHED',
            messageAr:
                'لا يمكن تأكيد استلام التحويل إلا إذا كانت حالته (تم الإرسال / بالطريق). الحالة الحالية: ${transfer.status.labelAr()}.',
            messageEn:
                'Only DISPATCHED transfers can be received. Current status: ${transfer.status.code}.',
          ),
        );
      }

      await _db.transaction(() async {
        final now = DateTime.now().millisecondsSinceEpoch;

        // Add each item into the DESTINATION warehouse now that receipt is confirmed.
        for (final item in transfer.items) {
          await _applyStockDeltaInTx(
            companyId: companyId,
            branchId: transfer.destinationBranchId,
            warehouseId: transfer.destinationWarehouseId,
            productId: item.productId,
            variantId: item.variantId,
            unitId: item.unitId,
            movementType: StockMovementType.transferIn,
            conversionFactorScaled: item.conversionFactorScaled,
            enteredQuantityScaled: item.unitQuantityScaled,
            unitCostMinor: item.unitCostMinor,
            referenceType: 'STOCK_TRANSFER_RECEIPT',
            referenceId: transfer.id,
            idempotencyKey:
                '${idempotencyKey}_receive_${transfer.id}_${item.id}',
            reasonNote:
                'استلام تحويل مخزني رقم ${transfer.transferNumber} من ${transfer.sourceWarehouseNameAr}',
            actorUserId: accessContext.actorUserId,
          );
        }

        await _db.customStatement(
          '''
          UPDATE stock_transfers
          SET status = 'RECEIVED',
              received_by_user_id = ?,
              received_at = ?,
              updated_at = ?,
              sync_version = sync_version + 1
          WHERE company_id = ? AND id = ?;
          ''',
          [
            accessContext.actorUserId,
            now,
            now,
            companyId,
            transfer.id,
          ],
        );

        await _insertAuditLog(
          companyId: companyId,
          branchId: transfer.destinationBranchId,
          actorUserId: accessContext.actorUserId,
          actionKey: 'STOCK_TRANSFER_RECEIVED',
          entityType: 'STOCK_TRANSFER',
          entityId: transfer.id,
          details: {
            'transferNumber': transfer.transferNumber,
            'destinationWarehouseId': transfer.destinationWarehouseId,
          },
          timestamp: now,
        );
      });

      return await getStockTransferById(
        accessContext: accessContext,
        companyId: companyId,
        transferId: transferId,
      );
    } on _DomainTxException catch (e) {
      return Left(e.failure);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_TRANSFER_RECEIVE_TX',
          messageAr: 'تعذر تأكيد استلام التحويل المخزني.',
          messageEn: 'Failed to receive stock transfer: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, StockTransferEntity>> cancelStockTransfer({
    required AccessContext accessContext,
    required String companyId,
    required String transferId,
    required String reasonNote,
    required String idempotencyKey,
  }) async {
    try {
      final transferRes = await getStockTransferById(
        accessContext: accessContext,
        companyId: companyId,
        transferId: transferId,
      );
      if (transferRes.isLeft()) return transferRes;
      final transfer = transferRes.getRight().toNullable()!;

      final permCheck = AuthorizationGuard.checkBranchPermission(
        context: accessContext,
        targetCompanyId: companyId,
        targetBranchId: transfer.sourceBranchId,
        requiredPermission: PermissionKeys.inventoryOperate,
      );
      final permFailure = permCheck.getLeft().toNullable();
      if (permFailure != null) {
        return Left(permFailure);
      }

      if (transfer.status == StockTransferStatus.received) {
        return const Left(
          ValidationFailure(
            code: 'ERR_CANNOT_CANCEL_RECEIVED_TRANSFER',
            messageAr: 'لا يمكن إلغاء تحويل مخزني بعد تأكيد استلامه في المستودع الوجهة.',
            messageEn: 'Cannot cancel a stock transfer that has already been received.',
          ),
        );
      }

      if (transfer.status == StockTransferStatus.cancelled) {
        return Right(transfer);
      }

      await _db.transaction(() async {
        final now = DateTime.now().millisecondsSinceEpoch;

        // If the transfer was already DISPATCHED, restore the deducted quantities back
        // to the source warehouse via traceable TRANSFER_CANCEL_RETURN movements.
        if (transfer.status == StockTransferStatus.dispatched) {
          for (final item in transfer.items) {
            await _applyStockDeltaInTx(
              companyId: companyId,
              branchId: transfer.sourceBranchId,
              warehouseId: transfer.sourceWarehouseId,
              productId: item.productId,
              variantId: item.variantId,
              unitId: item.unitId,
              movementType: StockMovementType.transferCancelReturn,
              conversionFactorScaled: item.conversionFactorScaled,
              enteredQuantityScaled: item.unitQuantityScaled,
              unitCostMinor: item.unitCostMinor,
              referenceType: 'STOCK_TRANSFER_CANCEL',
              referenceId: transfer.id,
              idempotencyKey:
                  '${idempotencyKey}_cancel_${transfer.id}_${item.id}',
              reasonNote:
                  'استرداد مخزون لإلغاء التحويل رقم ${transfer.transferNumber}: $reasonNote',
              actorUserId: accessContext.actorUserId,
            );
          }
        }

        await _db.customStatement(
          '''
          UPDATE stock_transfers
          SET status = 'CANCELLED',
              cancelled_by_user_id = ?,
              cancelled_at = ?,
              notes = ?,
              updated_at = ?,
              sync_version = sync_version + 1
          WHERE company_id = ? AND id = ?;
          ''',
          [
            accessContext.actorUserId,
            now,
            reasonNote,
            now,
            companyId,
            transfer.id,
          ],
        );

        await _insertAuditLog(
          companyId: companyId,
          branchId: transfer.sourceBranchId,
          actorUserId: accessContext.actorUserId,
          actionKey: 'STOCK_TRANSFER_CANCELLED',
          entityType: 'STOCK_TRANSFER',
          entityId: transfer.id,
          details: {
            'transferNumber': transfer.transferNumber,
            'previousStatus': transfer.status.code,
            'reasonNote': reasonNote,
          },
          timestamp: now,
        );
      });

      return await getStockTransferById(
        accessContext: accessContext,
        companyId: companyId,
        transferId: transferId,
      );
    } on _DomainTxException catch (e) {
      return Left(e.failure);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_TRANSFER_CANCEL_TX',
          messageAr: 'تعذر إلغاء التحويل المخزني.',
          messageEn: 'Failed to cancel stock transfer: $e',
        ),
      );
    }
  }

  Future<List<StockTransferItemEntity>> _loadTransferItems(
    String companyId,
    String transferId,
  ) async {
    final rows = await _db.customSelect(
      '''
      SELECT
        i.id, i.company_id, i.transfer_id, i.product_id,
        p.sku AS product_sku, p.name_ar AS product_name_ar,
        i.variant_id, v.variant_code, v.name_ar AS variant_name_ar,
        i.unit_id, u.name_ar AS unit_name_ar,
        i.conversion_factor_scaled, i.unit_quantity_scaled, i.base_quantity_scaled,
        i.unit_cost_minor, i.notes
      FROM stock_transfer_items i
      INNER JOIN products p ON p.company_id = i.company_id AND p.id = i.product_id
      INNER JOIN product_variants v ON v.company_id = i.company_id AND v.id = i.variant_id
      INNER JOIN units_of_measure u ON u.company_id = i.company_id AND u.id = i.unit_id
      WHERE i.company_id = ? AND i.transfer_id = ?
      ORDER BY p.name_ar ASC;
      ''',
      variables: [
        Variable.withString(companyId),
        Variable.withString(transferId),
      ],
    ).get();

    return rows
        .map(
          (r) => StockTransferItemEntity(
            id: r.read<String>('id'),
            companyId: r.read<String>('company_id'),
            transferId: r.read<String>('transfer_id'),
            productId: r.read<String>('product_id'),
            productSku: r.read<String>('product_sku'),
            productNameAr: r.read<String>('product_name_ar'),
            variantId: r.read<String>('variant_id'),
            variantCode: r.read<String>('variant_code'),
            variantNameAr: r.read<String>('variant_name_ar'),
            unitId: r.read<String>('unit_id'),
            unitNameAr: r.read<String>('unit_name_ar'),
            conversionFactorScaled: r.read<int>('conversion_factor_scaled'),
            unitQuantityScaled: r.read<int>('unit_quantity_scaled'),
            baseQuantityScaled: r.read<int>('base_quantity_scaled'),
            unitCostMinor: r.read<int>('unit_cost_minor'),
            notes: r.readNullable<String>('notes'),
          ),
        )
        .toList();
  }

  // ---------------------------------------------------------------------------
  // STOCK BALANCE RECONCILIATION
  // ---------------------------------------------------------------------------

  @override
  Future<Either<Failure, WarehouseReconciliationReport>>
      reconcileWarehouseStockBalances({
    required AccessContext accessContext,
    required String companyId,
    required String warehouseId,
  }) async {
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }

    try {
      final rows = await _db.customSelect(
        '''
        SELECT
          sb.variant_id,
          sb.quantity_on_hand_scaled AS balance_qty,
          COALESCE(SUM(m.quantity_delta_scaled), 0) AS ledger_sum_qty
        FROM stock_balances sb
        LEFT JOIN stock_movements m
          ON m.company_id = sb.company_id
         AND m.warehouse_id = sb.warehouse_id
         AND m.variant_id = sb.variant_id
        WHERE sb.company_id = ? AND sb.warehouse_id = ?
        GROUP BY sb.variant_id, sb.quantity_on_hand_scaled;
        ''',
        variables: [
          Variable.withString(companyId),
          Variable.withString(warehouseId),
        ],
      ).get();

      final mismatched = <String>[];
      for (final r in rows) {
        final balanceQty = r.read<int>('balance_qty');
        final ledgerSumQty = r.read<int>('ledger_sum_qty');
        if (balanceQty != ledgerSumQty) {
          mismatched.add(r.read<String>('variant_id'));
        }
      }

      return Right(
        WarehouseReconciliationReport(
          companyId: companyId,
          warehouseId: warehouseId,
          checkedVariantsCount: rows.length,
          isConsistent: mismatched.isEmpty,
          mismatchedVariantIds: mismatched,
        ),
      );
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_STOCK_RECONCILIATION',
          messageAr: 'تعذر إجراء مطابقة أرصدة المستودع مع دفتر الحركات.',
          messageEn: 'Failed to reconcile warehouse stock balances: $e',
        ),
      );
    }
  }

  StockMovementEntity _mapMovementRow(QueryRow r) {
    return StockMovementEntity(
      id: r.read<String>('id'),
      companyId: r.read<String>('company_id'),
      branchId: r.read<String>('branch_id'),
      warehouseId: r.read<String>('warehouse_id'),
      warehouseNameAr: r.read<String>('warehouse_name_ar'),
      productId: r.read<String>('product_id'),
      productSku: r.read<String>('product_sku'),
      productNameAr: r.read<String>('product_name_ar'),
      variantId: r.read<String>('variant_id'),
      variantCode: r.read<String>('variant_code'),
      variantNameAr: r.read<String>('variant_name_ar'),
      unitId: r.read<String>('unit_id'),
      unitCode: r.read<String>('unit_code'),
      movementType: StockMovementType.fromCode(r.read<String>('movement_type')),
      conversionFactorScaled: r.read<int>('conversion_factor_scaled'),
      enteredQuantityScaled: r.read<int>('entered_quantity_scaled'),
      quantityDeltaScaled: r.read<int>('quantity_delta_scaled'),
      balanceBeforeScaled: r.read<int>('balance_before_scaled'),
      balanceAfterScaled: r.read<int>('balance_after_scaled'),
      unitCostMinor: r.read<int>('unit_cost_minor'),
      referenceType: r.read<String>('reference_type'),
      referenceId: r.readNullable<String>('reference_id'),
      idempotencyKey: r.read<String>('idempotency_key'),
      reasonNote: r.readNullable<String>('reason_note'),
      actorUserId: r.read<String>('actor_user_id'),
      createdAt: r.read<int>('created_at'),
    );
  }

  Future<void> _insertAuditLog({
    required String companyId,
    String? branchId,
    required String actorUserId,
    required String actionKey,
    required String entityType,
    required String entityId,
    required Map<String, Object?> details,
    required int timestamp,
  }) async {
    await _db.customStatement(
      '''
      INSERT INTO audit_logs (
        id, company_id, branch_id, actor_user_id, action_key,
        entity_type, entity_id, details_json, created_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?);
      ''',
      [
        IdGenerator.newUuidV7(),
        companyId,
        branchId,
        actorUserId,
        actionKey,
        entityType,
        entityId,
        jsonEncode(details),
        timestamp,
      ],
    );
  }
}
