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
import 'package:bizflow/features/restaurant_and_cafe/domain/entities/restaurant_entities.dart';
import 'package:bizflow/features/restaurant_and_cafe/domain/repositories/i_restaurant_repository.dart';

class _RestaurantTxException implements Exception {
  final Failure failure;
  const _RestaurantTxException(this.failure);
}

class RestaurantRepositoryImpl implements IRestaurantRepository {
  final AppDatabase _db;
  final IInventoryRepository _inventoryRepository;

  const RestaurantRepositoryImpl(this._db, this._inventoryRepository);

  Either<Failure, Unit> _checkOperatePermission({
    required AccessContext context,
    required String companyId,
    String? branchId,
  }) {
    if (!context.isActorActive) {
      return const Left(
        AuthorizationFailure(
          requiredPermission: 'user.active',
          messageAr: 'تم تعطيل حساب المستخدم الحالي.',
          messageEn: 'Current user account is disabled.',
        ),
      );
    }
    if (context.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }
    final hasPerm = context.hasPermission(PermissionKeys.restaurantOperate) ||
        context.hasPermission(PermissionKeys.posOperate);
    if (!hasPerm) {
      return const Left(
        AuthorizationFailure(
          requiredPermission: PermissionKeys.restaurantOperate,
        ),
      );
    }
    if (branchId != null && !context.canAccessBranch(branchId)) {
      return const Left(TenantIsolationFailure());
    }
    return const Right(unit);
  }

  Either<Failure, Unit> _checkRecipePermission({
    required AccessContext context,
    required String companyId,
  }) {
    if (!context.isActorActive) {
      return const Left(
        AuthorizationFailure(requiredPermission: 'user.active'),
      );
    }
    if (context.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }
    final hasPerm =
        context.hasPermission(PermissionKeys.restaurantManageRecipes) ||
            context.hasPermission(PermissionKeys.catalogManage);
    if (!hasPerm) {
      return const Left(
        AuthorizationFailure(
          requiredPermission: PermissionKeys.restaurantManageRecipes,
        ),
      );
    }
    return const Right(unit);
  }

  // ===========================================================================
  // 1. DINING TABLE MANAGEMENT
  // ===========================================================================

  @override
  Future<Either<Failure, List<DiningTableEntity>>> getDiningTables({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
  }) async {
    final perm = _checkOperatePermission(
      context: accessContext,
      companyId: companyId,
      branchId: branchId,
    );
    if (perm.isLeft()) {
      return perm.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    try {
      final rows = await _db.customSelect(
        '''
        SELECT
          t.id, t.company_id, t.branch_id, t.code, t.name_ar, t.section_name_ar,
          t.capacity, t.status, t.active_order_id, t.is_active, t.created_at, t.updated_at,
          o.order_number AS active_order_number,
          o.net_total_minor AS active_order_net_minor
        FROM dining_tables t
        LEFT JOIN restaurant_orders o
          ON o.company_id = t.company_id AND o.id = t.active_order_id
        WHERE t.company_id = ? AND t.branch_id = ? AND t.deleted_at IS NULL
        ORDER BY t.section_name_ar ASC, t.code ASC;
        ''',
        variables: [
          Variable.withString(companyId),
          Variable.withString(branchId),
        ],
      ).get();

      return Right(
        rows
            .map(
              (r) => DiningTableEntity(
                id: r.read<String>('id'),
                companyId: r.read<String>('company_id'),
                branchId: r.read<String>('branch_id'),
                code: r.read<String>('code'),
                nameAr: r.read<String>('name_ar'),
                sectionNameAr: r.read<String>('section_name_ar'),
                capacity: r.read<int>('capacity'),
                status: DiningTableStatus.fromCode(r.read<String>('status')),
                activeOrderId: r.readNullable<String>('active_order_id'),
                activeOrderNumber: r.readNullable<String>('active_order_number'),
                activeOrderNetMinor: r.readNullable<int>('active_order_net_minor'),
                isActive: r.read<int>('is_active') == 1,
                createdAt: r.read<int>('created_at'),
                updatedAt: r.read<int>('updated_at'),
              ),
            )
            .toList(),
      );
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_GET_DINING_TABLES',
          messageAr: 'تعذر جلب قائمة طاولات المطعم.',
          messageEn: 'Failed to load dining tables: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, DiningTableEntity>> upsertDiningTable({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    String? tableId,
    required String code,
    required String nameAr,
    required String sectionNameAr,
    required int capacity,
  }) async {
    final perm = _checkOperatePermission(
      context: accessContext,
      companyId: companyId,
      branchId: branchId,
    );
    if (perm.isLeft()) {
      return perm.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    final cleanCode = code.trim().toUpperCase();
    final cleanName = nameAr.trim();
    final cleanSection =
        sectionNameAr.trim().isEmpty ? 'الصالة الرئيسية' : sectionNameAr.trim();

    if (cleanCode.isEmpty || cleanName.isEmpty || capacity <= 0) {
      return const Left(
        ValidationFailure(
          code: 'ERR_INVALID_DINING_TABLE_INPUT',
          messageAr: 'الرجاء إدخال رمز الطاولة واسمها وسعة المقاعد بشكل صحيح.',
          messageEn: 'Table code, Arabic name, and positive capacity are required.',
        ),
      );
    }

    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      final effectiveId =
          (tableId != null && tableId.trim().isNotEmpty)
              ? tableId.trim()
              : IdGenerator.newUuidV7();

      await _db.transaction(() async {
        await _db.customStatement(
          '''
          INSERT INTO dining_tables (
            id, company_id, branch_id, code, name_ar, section_name_ar,
            capacity, status, active_order_id, is_active, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, 'AVAILABLE', NULL, 1, ?, ?)
          ON CONFLICT(company_id, branch_id, code) DO UPDATE SET
            name_ar = excluded.name_ar,
            section_name_ar = excluded.section_name_ar,
            capacity = excluded.capacity,
            updated_at = excluded.updated_at;
          ''',
          [
            effectiveId,
            companyId,
            branchId,
            cleanCode,
            cleanName,
            cleanSection,
            capacity,
            now,
            now,
          ],
        );
      });

      final allRes = await getDiningTables(
        accessContext: accessContext,
        companyId: companyId,
        branchId: branchId,
      );
      final Either<Failure, DiningTableEntity> result = allRes.fold(
        Left.new,
        (tables) => Right(
          tables.firstWhere(
            (t) => t.code == cleanCode || t.id == effectiveId,
          ),
        ),
      );
      return result;
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_UPSERT_DINING_TABLE',
          messageAr: 'تعذر حفظ بيانات الطاولة.',
          messageEn: 'Failed to save dining table: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, RestaurantOrderEntity>> transferOrderTable({
    required AccessContext accessContext,
    required String companyId,
    required String orderId,
    required String targetTableId,
  }) async {
    final perm = _checkOperatePermission(
      context: accessContext,
      companyId: companyId,
    );
    if (perm.isLeft()) {
      return perm.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.transaction(() async {
        final orderRows = await _db.customSelect(
          '''
          SELECT id, branch_id, table_id, status
          FROM restaurant_orders
          WHERE company_id = ? AND id = ?
          LIMIT 1;
          ''',
          variables: [
            Variable.withString(companyId),
            Variable.withString(orderId),
          ],
        ).get();

        if (orderRows.isEmpty) {
          throw const _RestaurantTxException(
            ValidationFailure(
              code: 'ERR_ORDER_NOT_FOUND',
              messageAr: 'الطلب المراد نقله غير موجود.',
              messageEn: 'Order not found for table transfer.',
            ),
          );
        }

        final ord = orderRows.first;
        final branchId = ord.read<String>('branch_id');
        if (!accessContext.canAccessBranch(branchId)) {
          throw const _RestaurantTxException(TenantIsolationFailure());
        }

        final status = RestaurantOrderStatus.fromCode(ord.read<String>('status'));
        if (!status.isActive) {
          throw const _RestaurantTxException(
            ValidationFailure(
              code: 'ERR_ORDER_NOT_ACTIVE',
              messageAr: 'لا يمكن نقل طاولة لطلب غير نشط أو مكتمل.',
              messageEn: 'Cannot transfer table for a non-active order.',
            ),
          );
        }

        final oldTableId = ord.readNullable<String>('table_id');
        if (oldTableId == targetTableId) {
          return;
        }

        final targetRows = await _db.customSelect(
          '''
          SELECT id, status, active_order_id, is_active
          FROM dining_tables
          WHERE company_id = ? AND branch_id = ? AND id = ? AND deleted_at IS NULL
          LIMIT 1;
          ''',
          variables: [
            Variable.withString(companyId),
            Variable.withString(branchId),
            Variable.withString(targetTableId),
          ],
        ).get();

        if (targetRows.isEmpty || targetRows.first.read<int>('is_active') != 1) {
          throw const _RestaurantTxException(
            ValidationFailure(
              code: 'ERR_TARGET_TABLE_NOT_FOUND',
              messageAr: 'الطاولة الجديدة غير موجودة في نفس الفرع أو غير نشطة.',
              messageEn: 'Target dining table does not exist in branch or is inactive.',
            ),
          );
        }

        final targetStatus = targetRows.first.read<String>('status');
        final targetActiveOrd =
            targetRows.first.readNullable<String>('active_order_id');
        if (targetStatus == DiningTableStatus.occupied.code &&
            targetActiveOrd != null &&
            targetActiveOrd.isNotEmpty &&
            targetActiveOrd != orderId) {
          throw const _RestaurantTxException(
            ValidationFailure(
              code: 'ERR_TARGET_TABLE_OCCUPIED',
              messageAr: 'الطاولة الهدف مشغولة بطلب آخر. استخدم "دمج طلب" بدلاً من النقل.',
              messageEn: 'Target dining table is already occupied by another order.',
            ),
          );
        }

        if (oldTableId != null && oldTableId.isNotEmpty) {
          await _db.customStatement(
            '''
            UPDATE dining_tables
            SET status = 'AVAILABLE', active_order_id = NULL, updated_at = ?
            WHERE company_id = ? AND id = ?;
            ''',
            [now, companyId, oldTableId],
          );
        }

        await _db.customStatement(
          '''
          UPDATE dining_tables
          SET status = 'OCCUPIED', active_order_id = ?, updated_at = ?
          WHERE company_id = ? AND id = ?;
          ''',
          [orderId, now, companyId, targetTableId],
        );

        await _db.customStatement(
          '''
          UPDATE restaurant_orders
          SET table_id = ?, order_type = 'DINE_IN', updated_at = ?
          WHERE company_id = ? AND id = ?;
          ''',
          [targetTableId, now, companyId, orderId],
        );
      });

      return await getOrderById(
        accessContext: accessContext,
        companyId: companyId,
        orderId: orderId,
      );
    } on _RestaurantTxException catch (e) {
      return Left(e.failure);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_TRANSFER_ORDER_TABLE',
          messageAr: 'تعذر نقل الطلب إلى الطاولة المحددة.',
          messageEn: 'Failed to transfer order table: $e',
        ),
      );
    }
  }

  // ===========================================================================
  // 2. RECIPE & INGREDIENT DEFINITIONS (BOM, UNIT CONVERSIONS & FOOD COST)
  // ===========================================================================

  @override
  Future<Either<Failure, List<ProductRecipeEntity>>> getRecipes({
    required AccessContext accessContext,
    required String companyId,
    String? warehouseIdForCosting,
  }) async {
    if (!accessContext.isActorActive) {
      return const Left(
        AuthorizationFailure(requiredPermission: 'user.active'),
      );
    }
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }
    final canViewRecipes =
        accessContext.hasPermission(PermissionKeys.restaurantOperate) ||
            accessContext.hasPermission(PermissionKeys.posOperate) ||
            accessContext.hasPermission(PermissionKeys.restaurantManageRecipes) ||
            accessContext.hasPermission(PermissionKeys.catalogManage);
    if (!canViewRecipes) {
      return const Left(
        AuthorizationFailure(
          requiredPermission: PermissionKeys.restaurantOperate,
        ),
      );
    }

    try {
      final recipeRows = await _db.customSelect(
        '''
        SELECT
          r.id, r.company_id, r.product_id, p.sku AS product_sku, p.name_ar AS product_name_ar,
          r.variant_id, v.variant_code, v.name_ar AS variant_name_ar, v.sale_price_minor,
          r.name_ar, r.yield_quantity_scaled, r.prep_notes, r.is_active, r.created_at, r.updated_at
        FROM product_recipes r
        INNER JOIN products p ON p.company_id = r.company_id AND p.id = r.product_id
        INNER JOIN product_variants v ON v.company_id = r.company_id AND v.id = r.variant_id
        WHERE r.company_id = ? AND r.deleted_at IS NULL
        ORDER BY p.name_ar ASC;
        ''',
        variables: [Variable.withString(companyId)],
      ).get();

      final result = <ProductRecipeEntity>[];
      for (final r in recipeRows) {
        final recipeId = r.read<String>('id');
        final ingredients = await _loadRecipeIngredients(
          companyId: companyId,
          recipeId: recipeId,
          warehouseId: warehouseIdForCosting,
        );
        result.add(
          ProductRecipeEntity(
            id: recipeId,
            companyId: r.read<String>('company_id'),
            productId: r.read<String>('product_id'),
            productSku: r.read<String>('product_sku'),
            productNameAr: r.read<String>('product_name_ar'),
            variantId: r.read<String>('variant_id'),
            variantCode: r.read<String>('variant_code'),
            variantNameAr: r.read<String>('variant_name_ar'),
            salePriceMinor: r.read<int>('sale_price_minor'),
            nameAr: r.read<String>('name_ar'),
            yieldQuantityScaled: r.read<int>('yield_quantity_scaled'),
            prepNotes: r.readNullable<String>('prep_notes'),
            isActive: r.read<int>('is_active') == 1,
            ingredients: ingredients,
            createdAt: r.read<int>('created_at'),
            updatedAt: r.read<int>('updated_at'),
          ),
        );
      }

      return Right(result);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_GET_RECIPES',
          messageAr: 'تعذر جلب وصفات الأصناف والمكونات.',
          messageEn: 'Failed to load product recipes: $e',
        ),
      );
    }
  }

  Future<List<RecipeIngredientEntity>> _loadRecipeIngredients({
    required String companyId,
    required String recipeId,
    String? warehouseId,
  }) async {
    final rows = await _db.customSelect(
      '''
      SELECT
        ri.id, ri.company_id, ri.recipe_id,
        ri.ingredient_product_id, ip.sku AS ing_sku, ip.name_ar AS ing_name_ar,
        ri.ingredient_variant_id, iv.variant_code AS ing_var_code, iv.name_ar AS ing_var_name_ar,
        iv.purchase_price_minor AS fallback_cost_minor,
        ri.ingredient_unit_id, iu.code AS ing_unit_code, iu.name_ar AS ing_unit_name_ar,
        ri.conversion_factor_scaled, ri.quantity_scaled, ri.wastage_percent_bps, ri.notes
      FROM product_recipe_ingredients ri
      INNER JOIN products ip ON ip.company_id = ri.company_id AND ip.id = ri.ingredient_product_id
      INNER JOIN product_variants iv ON iv.company_id = ri.company_id AND iv.id = ri.ingredient_variant_id
      INNER JOIN units_of_measure iu ON iu.company_id = ri.company_id AND iu.id = ri.ingredient_unit_id
      WHERE ri.company_id = ? AND ri.recipe_id = ?
      ORDER BY ri.rowid ASC;
      ''',
      variables: [
        Variable.withString(companyId),
        Variable.withString(recipeId),
      ],
    ).get();

    final list = <RecipeIngredientEntity>[];
    for (final r in rows) {
      final ingVariantId = r.read<String>('ingredient_variant_id');
      final fallbackCost = r.read<int>('fallback_cost_minor');
      final avgCostMinor = await _resolveVariantBaseUnitCostMinor(
        companyId: companyId,
        variantId: ingVariantId,
        warehouseId: warehouseId,
        fallbackCostMinor: fallbackCost,
      );

      list.add(
        RecipeIngredientEntity(
          id: r.read<String>('id'),
          companyId: r.read<String>('company_id'),
          recipeId: r.read<String>('recipe_id'),
          ingredientProductId: r.read<String>('ingredient_product_id'),
          ingredientSku: r.read<String>('ing_sku'),
          ingredientNameAr: r.read<String>('ing_name_ar'),
          ingredientVariantId: ingVariantId,
          ingredientVariantCode: r.read<String>('ing_var_code'),
          ingredientVariantNameAr: r.read<String>('ing_var_name_ar'),
          ingredientUnitId: r.read<String>('ingredient_unit_id'),
          ingredientUnitCode: r.read<String>('ing_unit_code'),
          ingredientUnitNameAr: r.read<String>('ing_unit_name_ar'),
          conversionFactorScaled: r.read<int>('conversion_factor_scaled'),
          quantityScaled: r.read<int>('quantity_scaled'),
          wastagePercentBps: r.read<int>('wastage_percent_bps'),
          baseUnitAvgCostMinor: avgCostMinor,
          notes: r.readNullable<String>('notes'),
        ),
      );
    }
    return list;
  }

  Future<int> _resolveVariantBaseUnitCostMinor({
    required String companyId,
    required String variantId,
    String? warehouseId,
    required int fallbackCostMinor,
  }) async {
    if (warehouseId != null && warehouseId.isNotEmpty) {
      final sbRows = await _db.customSelect(
        '''
        SELECT weighted_avg_cost_scaled FROM stock_balances
        WHERE company_id = ? AND warehouse_id = ? AND variant_id = ?
        LIMIT 1;
        ''',
        variables: [
          Variable.withString(companyId),
          Variable.withString(warehouseId),
          Variable.withString(variantId),
        ],
      ).get();
      if (sbRows.isNotEmpty) {
        final wac = sbRows.first.read<int>('weighted_avg_cost_scaled');
        if (wac > 0) return wac;
      }
    }

    final anySbRows = await _db.customSelect(
      '''
      SELECT weighted_avg_cost_scaled FROM stock_balances
      WHERE company_id = ? AND variant_id = ? AND weighted_avg_cost_scaled > 0
      ORDER BY updated_at DESC LIMIT 1;
      ''',
      variables: [
        Variable.withString(companyId),
        Variable.withString(variantId),
      ],
    ).get();
    if (anySbRows.isNotEmpty) {
      return anySbRows.first.read<int>('weighted_avg_cost_scaled');
    }

    return fallbackCostMinor;
  }

  @override
  Future<Either<Failure, ProductRecipeEntity>> saveProductRecipe({
    required AccessContext accessContext,
    required String companyId,
    required String productId,
    required String variantId,
    required String nameAr,
    required int yieldQuantityScaled,
    String? prepNotes,
    required List<RecipeIngredientInput> ingredients,
    String? warehouseIdForCosting,
  }) async {
    final perm = _checkRecipePermission(
      context: accessContext,
      companyId: companyId,
    );
    if (perm.isLeft()) {
      return perm.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    if (nameAr.trim().isEmpty || ingredients.isEmpty || yieldQuantityScaled <= 0) {
      return const Left(
        ValidationFailure(
          code: 'ERR_EMPTY_RECIPE_INGREDIENTS',
          messageAr: 'يجب إدخال اسم الوصفة ومكون واحد على الأقل وكمية إنتاج موجبة.',
          messageEn: 'Recipe requires a name, at least one ingredient, and positive yield.',
        ),
      );
    }

    final seenIngredientVariants = <String>{};
    for (final ing in ingredients) {
      if (ing.ingredientVariantId == variantId) {
        return const Left(
          ValidationFailure(
            code: 'ERR_CIRCULAR_RECIPE_INGREDIENT',
            messageAr: 'لا يمكن إضافة الصنف نفسه كمكون داخل وصفته.',
            messageEn: 'A menu item cannot reference itself as an ingredient.',
          ),
        );
      }
      if (!seenIngredientVariants.add(ing.ingredientVariantId.trim())) {
        return const Left(
          ValidationFailure(
            code: 'ERR_DUPLICATE_RECIPE_INGREDIENT',
            messageAr: 'لا يمكن تكرار نفس المكون مرتين داخل الوصفة الواحدة؛ اجمع الكمية في سطر واحد.',
            messageEn: 'Duplicate ingredient variant in the same recipe is not allowed.',
          ),
        );
      }
      if (ing.quantityScaled <= 0 ||
          !UnitConversionCalculator.isValidConversionFactor(
            conversionFactorScaled: ing.conversionFactorScaled,
            baseUnitAllowsDecimals: true,
          )) {
        return const Left(
          ValidationFailure(
            code: 'ERR_INVALID_INGREDIENT_QUANTITY',
            messageAr: 'كمية المكون ومعامل تحويل الوحدة يجب أن تكون أكبر من الصفر.',
            messageEn: 'Ingredient quantity and conversion factor must be positive.',
          ),
        );
      }
      if (ing.wastagePercentBps < 0 || ing.wastagePercentBps > 100000) {
        return const Left(
          ValidationFailure(
            code: 'ERR_INVALID_WASTAGE_BPS',
            messageAr: 'نسبة الهدر المعياري يجب أن تكون بين 0% و 1000%.',
            messageEn: 'Wastage percentage bps must be between 0 and 100000.',
          ),
        );
      }
    }

    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      late String recipeId;

      await _db.transaction(() async {
        // Verify menu item (productId, variantId) belongs to companyId
        final menuCheck = await _db.customSelect(
          '''
          SELECT v.id FROM product_variants v
          INNER JOIN products p ON p.company_id = v.company_id AND p.id = v.product_id
          WHERE v.company_id = ? AND v.product_id = ? AND v.id = ? AND p.deleted_at IS NULL
          LIMIT 1;
          ''',
          variables: [
            Variable.withString(companyId),
            Variable.withString(productId),
            Variable.withString(variantId),
          ],
        ).get();
        if (menuCheck.isEmpty) {
          throw const _RestaurantTxException(
            ValidationFailure(
              code: 'ERR_RECIPE_MENU_ITEM_NOT_FOUND',
              messageAr: 'الصنف الرئيسي للوصفة غير موجود في دليل أصناف الشركة.',
              messageEn: 'Target menu product/variant does not belong to company.',
            ),
          );
        }

        // Verify each ingredient (product, variant, unit) belongs to companyId
        for (final ing in ingredients) {
          final ingCheck = await _db.customSelect(
            '''
            SELECT v.id FROM product_variants v
            INNER JOIN products p ON p.company_id = v.company_id AND p.id = v.product_id
            INNER JOIN units_of_measure u ON u.company_id = v.company_id AND u.id = ?
            WHERE v.company_id = ? AND v.product_id = ? AND v.id = ? AND p.deleted_at IS NULL
            LIMIT 1;
            ''',
            variables: [
              Variable.withString(ing.ingredientUnitId),
              Variable.withString(companyId),
              Variable.withString(ing.ingredientProductId),
              Variable.withString(ing.ingredientVariantId),
            ],
          ).get();
          if (ingCheck.isEmpty) {
            throw const _RestaurantTxException(
              ValidationFailure(
                code: 'ERR_RECIPE_INGREDIENT_NOT_FOUND',
                messageAr: 'أحد مكونات الوصفة أو وحدة قياسه غير صالح أو لا يتبع للشركة.',
                messageEn: 'One of the recipe ingredients or units does not belong to company.',
              ),
            );
          }
        }

        final existing = await _db.customSelect(
          'SELECT id FROM product_recipes WHERE company_id = ? AND variant_id = ? LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(variantId),
          ],
        ).get();

        if (existing.isEmpty) {
          recipeId = IdGenerator.newUuidV7();
          await _db.customStatement(
            '''
            INSERT INTO product_recipes (
              id, company_id, product_id, variant_id, name_ar,
              yield_quantity_scaled, prep_notes, is_active, created_at, updated_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, 1, ?, ?);
            ''',
            [
              recipeId,
              companyId,
              productId,
              variantId,
              nameAr.trim(),
              yieldQuantityScaled,
              prepNotes,
              now,
              now,
            ],
          );
        } else {
          recipeId = existing.first.read<String>('id');
          await _db.customStatement(
            '''
            UPDATE product_recipes
            SET name_ar = ?, yield_quantity_scaled = ?, prep_notes = ?,
                is_active = 1, deleted_at = NULL, updated_at = ?, sync_version = sync_version + 1
            WHERE company_id = ? AND id = ?;
            ''',
            [
              nameAr.trim(),
              yieldQuantityScaled,
              prepNotes,
              now,
              companyId,
              recipeId,
            ],
          );
          await _db.customStatement(
            'DELETE FROM product_recipe_ingredients WHERE company_id = ? AND recipe_id = ?;',
            [companyId, recipeId],
          );
        }

        for (final ing in ingredients) {
          await _db.customStatement(
            '''
            INSERT INTO product_recipe_ingredients (
              id, company_id, recipe_id,
              ingredient_product_id, ingredient_variant_id, ingredient_unit_id,
              conversion_factor_scaled, quantity_scaled, wastage_percent_bps,
              notes, created_at, updated_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            ''',
            [
              IdGenerator.newUuidV7(),
              companyId,
              recipeId,
              ing.ingredientProductId,
              ing.ingredientVariantId,
              ing.ingredientUnitId,
              ing.conversionFactorScaled,
              ing.quantityScaled,
              ing.wastagePercentBps,
              ing.notes,
              now,
              now,
            ],
          );
        }

        await _insertAuditLogInTx(
          companyId: companyId,
          branchId: null,
          actorUserId: accessContext.actorUserId,
          actionKey: 'RECIPE_SAVED',
          entityType: 'PRODUCT_RECIPE',
          entityId: recipeId,
          details: {
            'productId': productId,
            'variantId': variantId,
            'ingredientsCount': ingredients.length,
            'yieldQuantityScaled': yieldQuantityScaled,
          },
          timestamp: now,
        );
      });

      final allRecipes = await getRecipes(
        accessContext: accessContext,
        companyId: companyId,
        warehouseIdForCosting: warehouseIdForCosting,
      );
      final Either<Failure, ProductRecipeEntity> result = allRecipes.fold(
        Left.new,
        (list) => Right(list.firstWhere((r) => r.id == recipeId)),
      );
      return result;
    } on _RestaurantTxException catch (e) {
      return Left(e.failure);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_SAVE_RECIPE',
          messageAr: 'تعذر حفظ وصفة الصنف ومكوناتها.',
          messageEn: 'Failed to save product recipe: $e',
        ),
      );
    }
  }

  /// Calculates the estimated food cost per 1 base unit (`10000` scaled) of [variantId].
  /// If an active recipe exists, sums the weighted-average cost of its ingredients
  /// (including preparation wastage). Otherwise falls back to the variant's own cost.
  Future<int> _calculateEstimatedUnitFoodCostInTx({
    required String companyId,
    required String variantId,
    required String warehouseId,
    required int fallbackPurchasePriceMinor,
  }) async {
    final recipeRows = await _db.customSelect(
      '''
      SELECT id, yield_quantity_scaled
      FROM product_recipes
      WHERE company_id = ? AND variant_id = ? AND is_active = 1 AND deleted_at IS NULL
      LIMIT 1;
      ''',
      variables: [
        Variable.withString(companyId),
        Variable.withString(variantId),
      ],
    ).get();

    if (recipeRows.isEmpty) {
      return _resolveVariantBaseUnitCostMinor(
        companyId: companyId,
        variantId: variantId,
        warehouseId: warehouseId,
        fallbackCostMinor: fallbackPurchasePriceMinor,
      );
    }

    final recipeId = recipeRows.first.read<String>('id');
    final yieldScaled = recipeRows.first.read<int>('yield_quantity_scaled');
    final ingredients = await _loadRecipeIngredients(
      companyId: companyId,
      recipeId: recipeId,
      warehouseId: warehouseId,
    );
    final batchCostMinor = ingredients.fold<int>(
      0,
      (sum, ing) => sum + ing.effectiveLineCostMinor,
    );
    if (yieldScaled <= 0) return batchCostMinor;
    return ((batchCostMinor * AppConstants.quantityScaleFactor) / yieldScaled)
        .round();
  }

  // ===========================================================================
  // 3. OPEN ORDERS, ORDER ITEMS & MODIFIERS
  // ===========================================================================

  @override
  Future<Either<Failure, List<RestaurantOrderEntity>>> getOrders({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    bool onlyActive = false,
  }) async {
    final perm = _checkOperatePermission(
      context: accessContext,
      companyId: companyId,
      branchId: branchId,
    );
    if (perm.isLeft()) {
      return perm.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    try {
      final statusFilter = onlyActive
          ? "AND o.status IN ('OPEN', 'IN_KITCHEN', 'READY', 'SERVED', 'PARTIALLY_PAID')"
          : '';
      final rows = await _db.customSelect(
        '''
        SELECT o.id
        FROM restaurant_orders o
        WHERE o.company_id = ? AND o.branch_id = ? $statusFilter
        ORDER BY o.opened_at DESC, o.rowid DESC
        LIMIT 200;
        ''',
        variables: [
          Variable.withString(companyId),
          Variable.withString(branchId),
        ],
      ).get();

      final orders = <RestaurantOrderEntity>[];
      for (final r in rows) {
        final orderRes = await getOrderById(
          accessContext: accessContext,
          companyId: companyId,
          orderId: r.read<String>('id'),
        );
        orderRes.fold((_) {}, orders.add);
      }
      return Right(orders);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_GET_RESTAURANT_ORDERS',
          messageAr: 'تعذر جلب طلبات المطعم والكافيه.',
          messageEn: 'Failed to load restaurant orders: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, RestaurantOrderEntity>> getOrderById({
    required AccessContext accessContext,
    required String companyId,
    required String orderId,
  }) async {
    if (!accessContext.isActorActive) {
      return const Left(
        AuthorizationFailure(requiredPermission: 'user.active'),
      );
    }
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }
    final canViewOrder =
        accessContext.hasPermission(PermissionKeys.restaurantOperate) ||
            accessContext.hasPermission(PermissionKeys.posOperate) ||
            accessContext.hasPermission(PermissionKeys.posCancelOrReturn);
    if (!canViewOrder) {
      return const Left(
        AuthorizationFailure(
          requiredPermission: PermissionKeys.restaurantOperate,
        ),
      );
    }

    try {
      final headerRows = await _db.customSelect(
        '''
        SELECT
          o.*,
          t.code AS table_code,
          t.name_ar AS table_name_ar
        FROM restaurant_orders o
        LEFT JOIN dining_tables t
          ON t.company_id = o.company_id AND t.id = o.table_id
        WHERE o.company_id = ? AND o.id = ?
        LIMIT 1;
        ''',
        variables: [
          Variable.withString(companyId),
          Variable.withString(orderId),
        ],
      ).get();

      if (headerRows.isEmpty) {
        return const Left(
          ValidationFailure(
            code: 'ERR_RESTAURANT_ORDER_NOT_FOUND',
            messageAr: 'الطلب غير موجود.',
            messageEn: 'Restaurant order not found.',
          ),
        );
      }

      final h = headerRows.first;
      final branchId = h.read<String>('branch_id');
      if (!accessContext.canAccessBranch(branchId)) {
        return const Left(TenantIsolationFailure());
      }

      final itemRows = await _db.customSelect(
        '''
        SELECT * FROM restaurant_order_items
        WHERE company_id = ? AND order_id = ?
        ORDER BY created_at ASC, rowid ASC;
        ''',
        variables: [
          Variable.withString(companyId),
          Variable.withString(orderId),
        ],
      ).get();

      final modRows = await _db.customSelect(
        '''
        SELECT * FROM restaurant_order_item_modifiers
        WHERE company_id = ? AND order_id = ?
        ORDER BY created_at ASC, rowid ASC;
        ''',
        variables: [
          Variable.withString(companyId),
          Variable.withString(orderId),
        ],
      ).get();

      final modifiersByItem = <String, List<OrderItemModifierEntity>>{};
      for (final m in modRows) {
        final itemId = m.read<String>('order_item_id');
        modifiersByItem.putIfAbsent(itemId, () => []).add(
              OrderItemModifierEntity(
                id: m.read<String>('id'),
                companyId: m.read<String>('company_id'),
                orderId: m.read<String>('order_id'),
                orderItemId: itemId,
                modifierCode: m.read<String>('modifier_code'),
                modifierNameAr: m.read<String>('modifier_name_ar'),
                priceDeltaMinor: m.read<int>('price_delta_minor'),
                ingredientProductId:
                    m.readNullable<String>('ingredient_product_id'),
                ingredientVariantId:
                    m.readNullable<String>('ingredient_variant_id'),
                ingredientUnitId: m.readNullable<String>('ingredient_unit_id'),
                ingredientConversionFactorScaled:
                    m.read<int>('ingredient_conversion_factor_scaled'),
                ingredientQuantityScaled:
                    m.read<int>('ingredient_quantity_scaled'),
                estimatedModifierCostMinor:
                    m.read<int>('estimated_modifier_cost_minor'),
              ),
            );
      }

      final items = itemRows.map((ir) {
        final itemId = ir.read<String>('id');
        return RestaurantOrderItemEntity(
          id: itemId,
          companyId: ir.read<String>('company_id'),
          orderId: ir.read<String>('order_id'),
          productId: ir.read<String>('product_id'),
          variantId: ir.read<String>('variant_id'),
          unitId: ir.read<String>('unit_id'),
          productSkuSnapshot: ir.read<String>('product_sku_snapshot'),
          productNameArSnapshot: ir.read<String>('product_name_ar_snapshot'),
          variantNameArSnapshot: ir.read<String>('variant_name_ar_snapshot'),
          unitNameArSnapshot: ir.read<String>('unit_name_ar_snapshot'),
          conversionFactorScaled: ir.read<int>('conversion_factor_scaled'),
          quantityScaled: ir.read<int>('quantity_scaled'),
          billedQuantityScaled: ir.read<int>('billed_quantity_scaled'),
          unitPriceMinor: ir.read<int>('unit_price_minor'),
          modifiersUnitPriceMinor: ir.read<int>('modifiers_unit_price_minor'),
          lineDiscountMinor: ir.read<int>('line_discount_minor'),
          taxRateBpsSnapshot: ir.read<int>('tax_rate_bps_snapshot'),
          isTaxInclusiveSnapshot:
              ir.read<int>('is_tax_inclusive_snapshot') == 1,
          lineTaxMinor: ir.read<int>('line_tax_minor'),
          lineNetMinor: ir.read<int>('line_net_minor'),
          estimatedUnitFoodCostMinor:
              ir.read<int>('estimated_unit_food_cost_minor'),
          estimatedLineFoodCostMinor:
              ir.read<int>('estimated_line_food_cost_minor'),
          kitchenStatus:
              KitchenPrepStatus.fromCode(ir.read<String>('kitchen_status')),
          kitchenStation: ir.read<String>('kitchen_station'),
          specialNotes: ir.readNullable<String>('special_notes'),
          ingredientsDeducted: ir.read<int>('ingredients_deducted') == 1,
          deductionIdempotencyKey:
              ir.readNullable<String>('deduction_idempotency_key'),
          sentToKitchenAt: ir.readNullable<int>('sent_to_kitchen_at'),
          preparingStartedAt: ir.readNullable<int>('preparing_started_at'),
          readyAt: ir.readNullable<int>('ready_at'),
          servedAt: ir.readNullable<int>('served_at'),
          cancelledAt: ir.readNullable<int>('cancelled_at'),
          cancelledByUserId: ir.readNullable<String>('cancelled_by_user_id'),
          cancellationReason: ir.readNullable<String>('cancellation_reason'),
          wasWastedOnCancel: ir.read<int>('was_wasted_on_cancel') == 1,
          modifiers: modifiersByItem[itemId] ?? const [],
          createdAt: ir.read<int>('created_at'),
          updatedAt: ir.read<int>('updated_at'),
        );
      }).toList();

      final splitRows = await _db.customSelect(
        '''
        SELECT * FROM restaurant_bill_splits
        WHERE company_id = ? AND order_id = ?
        ORDER BY created_at ASC, rowid ASC;
        ''',
        variables: [
          Variable.withString(companyId),
          Variable.withString(orderId),
        ],
      ).get();

      final splits = splitRows
          .map(
            (sr) => RestaurantBillSplitEntity(
              id: sr.read<String>('id'),
              companyId: sr.read<String>('company_id'),
              branchId: sr.read<String>('branch_id'),
              orderId: sr.read<String>('order_id'),
              salesInvoiceId: sr.read<String>('sales_invoice_id'),
              splitNumber: sr.read<String>('split_number'),
              splitLabelAr: sr.read<String>('split_label_ar'),
              subtotalMinor: sr.read<int>('subtotal_minor'),
              discountMinor: sr.read<int>('discount_minor'),
              taxTotalMinor: sr.read<int>('tax_total_minor'),
              netTotalMinor: sr.read<int>('net_total_minor'),
              paidCashMinor: sr.read<int>('paid_cash_minor'),
              changeDueMinor: sr.read<int>('change_due_minor'),
              cashierUserId: sr.read<String>('cashier_user_id'),
              idempotencyKey: sr.read<String>('idempotency_key'),
              createdAt: sr.read<int>('created_at'),
            ),
          )
          .toList();

      return Right(
        RestaurantOrderEntity(
          id: h.read<String>('id'),
          companyId: h.read<String>('company_id'),
          branchId: branchId,
          warehouseId: h.read<String>('warehouse_id'),
          tableId: h.readNullable<String>('table_id'),
          tableCode: h.readNullable<String>('table_code'),
          tableNameAr: h.readNullable<String>('table_name_ar'),
          orderNumber: h.read<String>('order_number'),
          orderType: RestaurantOrderType.fromCode(h.read<String>('order_type')),
          status: RestaurantOrderStatus.fromCode(h.read<String>('status')),
          guestCount: h.read<int>('guest_count'),
          customerName: h.readNullable<String>('customer_name'),
          customerPhone: h.readNullable<String>('customer_phone'),
          waiterUserId: h.read<String>('waiter_user_id'),
          waiterNameSnapshot: h.read<String>('waiter_name_snapshot'),
          currencyCode: h.read<String>('currency_code'),
          subtotalMinor: h.read<int>('subtotal_minor'),
          modifiersTotalMinor: h.read<int>('modifiers_total_minor'),
          discountMinor: h.read<int>('discount_minor'),
          taxTotalMinor: h.read<int>('tax_total_minor'),
          netTotalMinor: h.read<int>('net_total_minor'),
          paidAmountMinor: h.read<int>('paid_amount_minor'),
          estimatedFoodCostMinor: h.read<int>('estimated_food_cost_minor'),
          mergedIntoOrderId: h.readNullable<String>('merged_into_order_id'),
          cancelledByUserId: h.readNullable<String>('cancelled_by_user_id'),
          cancellationReason: h.readNullable<String>('cancellation_reason'),
          idempotencyKey: h.read<String>('idempotency_key'),
          notes: h.readNullable<String>('notes'),
          openedAt: h.read<int>('opened_at'),
          completedAt: h.readNullable<int>('completed_at'),
          cancelledAt: h.readNullable<int>('cancelled_at'),
          updatedAt: h.read<int>('updated_at'),
          items: items,
          billSplits: splits,
        ),
      );
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_GET_ORDER_BY_ID',
          messageAr: 'تعذر قراءة تفاصيل طلب المطعم.',
          messageEn: 'Failed to load restaurant order details: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, RestaurantOrderEntity>> openOrder({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String warehouseId,
    required RestaurantOrderType orderType,
    String? tableId,
    int guestCount = 1,
    String? customerName,
    String? customerPhone,
    required String waiterNameSnapshot,
    required String currencyCode,
    required String idempotencyKey,
    String? notes,
  }) async {
    final perm = _checkOperatePermission(
      context: accessContext,
      companyId: companyId,
      branchId: branchId,
    );
    if (perm.isLeft()) {
      return perm.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    if (idempotencyKey.trim().isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_IDEMPOTENCY_KEY_REQUIRED',
          messageAr: 'مفتاح عدم التكرار مطلوب لفتح الطلب.',
          messageEn: 'Non-empty idempotencyKey is required to open an order.',
        ),
      );
    }

    try {
      // Idempotency check
      final existing = await _db.customSelect(
        'SELECT id FROM restaurant_orders WHERE company_id = ? AND idempotency_key = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(idempotencyKey.trim()),
        ],
      ).get();
      if (existing.isNotEmpty) {
        return await getOrderById(
          accessContext: accessContext,
          companyId: companyId,
          orderId: existing.first.read<String>('id'),
        );
      }

      final orderId = IdGenerator.newUuidV7();
      final now = DateTime.now().millisecondsSinceEpoch;

      await _db.transaction(() async {
        final txExisting = await _db.customSelect(
          'SELECT id FROM restaurant_orders WHERE company_id = ? AND idempotency_key = ? LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(idempotencyKey.trim()),
          ],
        ).get();
        if (txExisting.isNotEmpty) return;

        // Verify warehouse belongs to (companyId, branchId) and is active
        final whRows = await _db.customSelect(
          '''
          SELECT id FROM warehouses
          WHERE company_id = ? AND branch_id = ? AND id = ? AND is_active = 1 AND deleted_at IS NULL
          LIMIT 1;
          ''',
          variables: [
            Variable.withString(companyId),
            Variable.withString(branchId),
            Variable.withString(warehouseId),
          ],
        ).get();
        if (whRows.isEmpty) {
          throw const _RestaurantTxException(
            ValidationFailure(
              code: 'ERR_WAREHOUSE_BRANCH_MISMATCH',
              messageAr: 'المستودع المحدد لا يتبع لهذا الفرع أو غير نشط.',
              messageEn: 'Selected warehouse does not belong to this branch or is inactive.',
            ),
          );
        }

        // Validate table if DINE_IN or tableId provided
        if (orderType == RestaurantOrderType.dineIn &&
            (tableId == null || tableId.trim().isEmpty)) {
          throw const _RestaurantTxException(
            ValidationFailure(
              code: 'ERR_DINE_IN_REQUIRES_TABLE',
              messageAr: 'الرجاء اختيار طاولة للطلبات المحلية (داخل الصالة).',
              messageEn: 'Dine-in orders require selecting a dining table.',
            ),
          );
        }

        if (tableId != null && tableId.trim().isNotEmpty) {
          final tableRows = await _db.customSelect(
            '''
            SELECT status, active_order_id, is_active FROM dining_tables
            WHERE company_id = ? AND branch_id = ? AND id = ? AND deleted_at IS NULL
            LIMIT 1;
            ''',
            variables: [
              Variable.withString(companyId),
              Variable.withString(branchId),
              Variable.withString(tableId.trim()),
            ],
          ).get();

          if (tableRows.isEmpty || tableRows.first.read<int>('is_active') != 1) {
            throw const _RestaurantTxException(
              ValidationFailure(
                code: 'ERR_TABLE_NOT_FOUND',
                messageAr: 'الطاولة المحددة غير موجودة في هذا الفرع أو غير نشطة.',
                messageEn: 'Selected dining table does not exist in this branch or is inactive.',
              ),
            );
          }

          final currentStatus = tableRows.first.read<String>('status');
          final activeOrd = tableRows.first.readNullable<String>('active_order_id');
          if (currentStatus == DiningTableStatus.occupied.code &&
              activeOrd != null &&
              activeOrd.isNotEmpty) {
            throw const _RestaurantTxException(
              ValidationFailure(
                code: 'ERR_TABLE_ALREADY_OCCUPIED',
                messageAr: 'هذه الطاولة مشغولة حالياً بطلب نشط.',
                messageEn: 'Dining table is already occupied by an active order.',
              ),
            );
          }
        }

        final orderNumber = await _nextSequenceNumberInTx(
          companyId: companyId,
          branchId: branchId,
          docType: 'REST_ORDER',
          prefix: 'ORD',
          timestamp: now,
        );

        await _db.customStatement(
          '''
          INSERT INTO restaurant_orders (
            id, company_id, branch_id, warehouse_id, table_id,
            order_number, order_type, status, guest_count,
            customer_name, customer_phone, waiter_user_id, waiter_name_snapshot,
            currency_code, subtotal_minor, modifiers_total_minor, discount_minor,
            tax_total_minor, net_total_minor, paid_amount_minor, estimated_food_cost_minor,
            idempotency_key, notes, opened_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, 'OPEN', ?, ?, ?, ?, ?, ?, 0, 0, 0, 0, 0, 0, 0, ?, ?, ?, ?);
          ''',
          [
            orderId,
            companyId,
            branchId,
            warehouseId,
            tableId?.trim(),
            orderNumber,
            orderType.code,
            guestCount <= 0 ? 1 : guestCount,
            customerName,
            customerPhone,
            accessContext.actorUserId,
            waiterNameSnapshot,
            currencyCode,
            idempotencyKey.trim(),
            notes,
            now,
            now,
          ],
        );

        if (tableId != null && tableId.trim().isNotEmpty) {
          await _db.customStatement(
            '''
            UPDATE dining_tables
            SET status = 'OCCUPIED', active_order_id = ?, updated_at = ?, sync_version = sync_version + 1
            WHERE company_id = ? AND id = ?;
            ''',
            [orderId, now, companyId, tableId.trim()],
          );
        }

        await _insertAuditLogInTx(
          companyId: companyId,
          branchId: branchId,
          actorUserId: accessContext.actorUserId,
          actionKey: 'RESTAURANT_ORDER_OPENED',
          entityType: 'RESTAURANT_ORDER',
          entityId: orderId,
          details: {
            'orderNumber': orderNumber,
            'orderType': orderType.code,
            'tableId': tableId,
          },
          timestamp: now,
        );
      });

      return await getOrderById(
        accessContext: accessContext,
        companyId: companyId,
        orderId: orderId,
      );
    } on _RestaurantTxException catch (e) {
      return Left(e.failure);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_OPEN_RESTAURANT_ORDER',
          messageAr: 'تعذر فتح طلب جديد.',
          messageEn: 'Failed to open restaurant order: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, RestaurantOrderEntity>> addOrderItem({
    required AccessContext accessContext,
    required String companyId,
    required String orderId,
    required String productId,
    required String variantId,
    required String unitId,
    required int quantityScaled,
    int lineDiscountMinor = 0,
    String kitchenStation = 'MAIN_KITCHEN',
    String? specialNotes,
    List<OrderItemModifierInput> modifiers = const [],
  }) async {
    if (quantityScaled <= 0) {
      return const Left(
        ValidationFailure(
          code: 'ERR_INVALID_ORDER_ITEM_QTY',
          messageAr: 'كمية الصنف في الطلب يجب أن تكون أكبر من الصفر.',
          messageEn: 'Order item quantity must be greater than zero.',
        ),
      );
    }
    if (lineDiscountMinor < 0) {
      return const Left(
        ValidationFailure(
          code: 'ERR_NEGATIVE_LINE_DISCOUNT',
          messageAr: 'لا يمكن أن يكون خصم السطر بالسالب.',
          messageEn: 'Line discount cannot be negative.',
        ),
      );
    }

    for (final m in modifiers) {
      if (m.modifierCode.trim().isEmpty || m.modifierNameAr.trim().isEmpty) {
        return const Left(
          ValidationFailure(
            code: 'ERR_INVALID_MODIFIER_INPUT',
            messageAr: 'يجب إدخال رمز واسم الإضافة بشكل صحيح.',
            messageEn: 'Modifier code and Arabic name are required.',
          ),
        );
      }
      if (m.priceDeltaMinor < 0 || m.ingredientQuantityScaled < 0) {
        return const Left(
          ValidationFailure(
            code: 'ERR_NEGATIVE_MODIFIER_VALUES',
            messageAr: 'سعر الإضافة أو كمية المكون لا يمكن أن تكون بالسالب.',
            messageEn: 'Modifier price delta and ingredient quantity cannot be negative.',
          ),
        );
      }
      final hasAnyIngId = m.ingredientProductId != null ||
          m.ingredientVariantId != null ||
          m.ingredientUnitId != null ||
          m.ingredientQuantityScaled > 0;
      if (hasAnyIngId) {
        if (m.ingredientProductId == null ||
            m.ingredientVariantId == null ||
            m.ingredientUnitId == null ||
            m.ingredientQuantityScaled <= 0 ||
            !UnitConversionCalculator.isValidConversionFactor(
              conversionFactorScaled: m.ingredientConversionFactorScaled,
              baseUnitAllowsDecimals: true,
            )) {
          return const Left(
            ValidationFailure(
              code: 'ERR_INCOMPLETE_MODIFIER_INGREDIENT',
              messageAr: 'بيانات المكون المرتبط بالإضافة غير مكتملة أو غير صالحة.',
              messageEn: 'Modifier with linked ingredient requires valid productId, variantId, unitId, positive quantity, and conversion factor.',
            ),
          );
        }
      }
    }

    try {
      await _db.transaction(() async {
        final orderRows = await _db.customSelect(
          'SELECT branch_id, warehouse_id, status FROM restaurant_orders WHERE company_id = ? AND id = ? LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(orderId),
          ],
        ).get();

        if (orderRows.isEmpty) {
          throw const _RestaurantTxException(
            ValidationFailure(
              code: 'ERR_ORDER_NOT_FOUND',
              messageAr: 'الطلب غير موجود.',
              messageEn: 'Order not found.',
            ),
          );
        }

        final branchId = orderRows.first.read<String>('branch_id');
        final warehouseId = orderRows.first.read<String>('warehouse_id');
        final status =
            RestaurantOrderStatus.fromCode(orderRows.first.read<String>('status'));

        final perm = _checkOperatePermission(
          context: accessContext,
          companyId: companyId,
          branchId: branchId,
        );
        if (perm.isLeft()) {
          throw _RestaurantTxException(
            perm.fold((f) => f, (_) => throw StateError('Unreachable')),
          );
        }

        if (!status.isActive) {
          throw const _RestaurantTxException(
            ValidationFailure(
              code: 'ERR_ORDER_CLOSED_FOR_EDITING',
              messageAr: 'لا يمكن إضافة أصناف إلى طلب مكتمل أو ملغى أو مدمج.',
              messageEn: 'Cannot add items to a completed, cancelled, or merged order.',
            ),
          );
        }

        final prodRows = await _db.customSelect(
          '''
          SELECT
            p.sku, p.name_ar AS p_name_ar, p.tax_rate_bps, p.is_tax_inclusive,
            v.name_ar AS v_name_ar, v.sale_price_minor, v.purchase_price_minor,
            u.name_ar AS u_name_ar
          FROM products p
          INNER JOIN product_variants v ON v.company_id = p.company_id AND v.product_id = p.id
          INNER JOIN units_of_measure u ON u.company_id = p.company_id AND u.id = ?
          WHERE p.company_id = ? AND p.id = ? AND v.id = ? AND p.deleted_at IS NULL
          LIMIT 1;
          ''',
          variables: [
            Variable.withString(unitId),
            Variable.withString(companyId),
            Variable.withString(productId),
            Variable.withString(variantId),
          ],
        ).get();

        if (prodRows.isEmpty) {
          throw const _RestaurantTxException(
            ValidationFailure(
              code: 'ERR_MENU_PRODUCT_NOT_FOUND',
              messageAr: 'الصنف المحدد غير موجود في دليل الأصناف.',
              messageEn: 'Menu product not found.',
            ),
          );
        }

        final pr = prodRows.first;
        final unitPriceMinor = pr.read<int>('sale_price_minor');
        final fallbackCostMinor = pr.read<int>('purchase_price_minor');
        final taxRateBps = pr.read<int>('tax_rate_bps');
        final isTaxInclusive = pr.read<int>('is_tax_inclusive') == 1;

        final modifiersUnitPriceMinor = modifiers.fold<int>(
          0,
          (sum, m) => sum + m.priceDeltaMinor,
        );

        final maxGrossMinor = (((unitPriceMinor + modifiersUnitPriceMinor) *
                    quantityScaled) /
                AppConstants.quantityScaleFactor)
            .round();
        if (lineDiscountMinor > maxGrossMinor) {
          throw const _RestaurantTxException(
            ValidationFailure(
              code: 'ERR_EXCESSIVE_LINE_DISCOUNT',
              messageAr: 'قيمة خصم السطر تتجاوز إجمالي سعر الصنف والإضافات.',
              messageEn: 'Line discount cannot exceed line gross amount.',
            ),
          );
        }

        // Calculate estimated recipe food cost + modifier ingredient cost
        final baseRecipeUnitCostMinor =
            await _calculateEstimatedUnitFoodCostInTx(
          companyId: companyId,
          variantId: variantId,
          warehouseId: warehouseId,
          fallbackPurchasePriceMinor: fallbackCostMinor,
        );

        var modifiersUnitFoodCostMinor = 0;
        final resolvedModifierCosts = <int>[];
        for (final m in modifiers) {
          if (m.ingredientVariantId != null && m.ingredientQuantityScaled > 0) {
            final modIngCheck = await _db.customSelect(
              '''
              SELECT v.purchase_price_minor FROM product_variants v
              INNER JOIN products p ON p.company_id = v.company_id AND p.id = v.product_id
              INNER JOIN units_of_measure u ON u.company_id = v.company_id AND u.id = ?
              WHERE v.company_id = ? AND v.product_id = ? AND v.id = ? AND p.deleted_at IS NULL
              LIMIT 1;
              ''',
              variables: [
                Variable.withString(m.ingredientUnitId!),
                Variable.withString(companyId),
                Variable.withString(m.ingredientProductId!),
                Variable.withString(m.ingredientVariantId!),
              ],
            ).get();
            if (modIngCheck.isEmpty) {
              throw const _RestaurantTxException(
                ValidationFailure(
                  code: 'ERR_MODIFIER_INGREDIENT_NOT_FOUND',
                  messageAr: 'المكون المرتبط بالإضافة غير موجود في دليل أصناف الشركة.',
                  messageEn: 'Modifier ingredient product/variant/unit does not belong to company.',
                ),
              );
            }
            final modFallbackCost =
                modIngCheck.first.read<int>('purchase_price_minor');
            final ingUnitCost = await _resolveVariantBaseUnitCostMinor(
              companyId: companyId,
              variantId: m.ingredientVariantId!,
              warehouseId: warehouseId,
              fallbackCostMinor: modFallbackCost,
            );
            final baseQty = UnitConversionCalculator.toBaseQuantityScaled(
              enteredQuantityScaled: m.ingredientQuantityScaled,
              conversionFactorScaled: m.ingredientConversionFactorScaled,
            );
            final modCost =
                ((baseQty * ingUnitCost) / AppConstants.quantityScaleFactor)
                    .round();
            resolvedModifierCosts.add(modCost);
            modifiersUnitFoodCostMinor += modCost;
          } else {
            resolvedModifierCosts.add(0);
          }
        }

        final totalEstimatedUnitFoodCostMinor =
            baseRecipeUnitCostMinor + modifiersUnitFoodCostMinor;
        final estimatedLineFoodCostMinor = ((totalEstimatedUnitFoodCostMinor *
                    quantityScaled) /
                AppConstants.quantityScaleFactor)
            .round();

        final lineCalc = _computeLineTotals(
          quantityScaled: quantityScaled,
          unitPriceMinor: unitPriceMinor,
          modifiersUnitPriceMinor: modifiersUnitPriceMinor,
          lineDiscountMinor: lineDiscountMinor,
          taxRateBps: taxRateBps,
          isTaxInclusive: isTaxInclusive,
        );

        final itemId = IdGenerator.newUuidV7();
        final now = DateTime.now().millisecondsSinceEpoch;

        await _db.customStatement(
          '''
          INSERT INTO restaurant_order_items (
            id, company_id, order_id, product_id, variant_id, unit_id,
            product_sku_snapshot, product_name_ar_snapshot, variant_name_ar_snapshot, unit_name_ar_snapshot,
            conversion_factor_scaled, quantity_scaled, billed_quantity_scaled,
            unit_price_minor, modifiers_unit_price_minor, line_discount_minor,
            tax_rate_bps_snapshot, is_tax_inclusive_snapshot, line_tax_minor, line_net_minor,
            estimated_unit_food_cost_minor, estimated_line_food_cost_minor,
            kitchen_status, kitchen_station, special_notes,
            ingredients_deducted, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'PENDING', ?, ?, 0, ?, ?);
          ''',
          [
            itemId,
            companyId,
            orderId,
            productId,
            variantId,
            unitId,
            pr.read<String>('sku'),
            pr.read<String>('p_name_ar'),
            pr.read<String>('v_name_ar'),
            pr.read<String>('u_name_ar'),
            AppConstants.quantityScaleFactor,
            quantityScaled,
            unitPriceMinor,
            modifiersUnitPriceMinor,
            lineDiscountMinor,
            taxRateBps,
            isTaxInclusive ? 1 : 0,
            lineCalc.taxMinor,
            lineCalc.netMinor,
            totalEstimatedUnitFoodCostMinor,
            estimatedLineFoodCostMinor,
            kitchenStation,
            specialNotes,
            now,
            now,
          ],
        );

        for (var i = 0; i < modifiers.length; i++) {
          final m = modifiers[i];
          await _db.customStatement(
            '''
            INSERT INTO restaurant_order_item_modifiers (
              id, company_id, order_id, order_item_id,
              modifier_code, modifier_name_ar, price_delta_minor,
              ingredient_product_id, ingredient_variant_id, ingredient_unit_id,
              ingredient_conversion_factor_scaled, ingredient_quantity_scaled,
              estimated_modifier_cost_minor, created_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            ''',
            [
              IdGenerator.newUuidV7(),
              companyId,
              orderId,
              itemId,
              m.modifierCode.trim(),
              m.modifierNameAr.trim(),
              m.priceDeltaMinor,
              m.ingredientProductId,
              m.ingredientVariantId,
              m.ingredientUnitId,
              m.ingredientConversionFactorScaled,
              m.ingredientQuantityScaled,
              resolvedModifierCosts[i],
              now,
            ],
          );
        }

        await _recalculateOrderHeaderTotalsInTx(
          companyId: companyId,
          orderId: orderId,
          timestamp: now,
        );
      });

      return await getOrderById(
        accessContext: accessContext,
        companyId: companyId,
        orderId: orderId,
      );
    } on _RestaurantTxException catch (e) {
      return Left(e.failure);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_ADD_RESTAURANT_ORDER_ITEM',
          messageAr: 'تعذر إضافة الصنف إلى الطلب.',
          messageEn: 'Failed to add item to restaurant order: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, RestaurantOrderEntity>> updateOrderItemQuantity({
    required AccessContext accessContext,
    required String companyId,
    required String orderId,
    required String orderItemId,
    required int newQuantityScaled,
    int? newLineDiscountMinor,
    String? specialNotes,
  }) async {
    if (newQuantityScaled <= 0) {
      return const Left(
        ValidationFailure(
          code: 'ERR_INVALID_ORDER_ITEM_QTY',
          messageAr: 'الكمية الجديدة يجب أن تكون أكبر من الصفر. لإلغاء الصنف استخدم أمر الإلغاء المعتمد.',
          messageEn: 'New quantity must be positive. Use cancelOrderItem to cancel a line.',
        ),
      );
    }

    try {
      await _db.transaction(() async {
        final itemRows = await _db.customSelect(
          '''
          SELECT i.*, o.branch_id, o.status AS order_status
          FROM restaurant_order_items i
          INNER JOIN restaurant_orders o ON o.company_id = i.company_id AND o.id = i.order_id
          WHERE i.company_id = ? AND i.order_id = ? AND i.id = ?
          LIMIT 1;
          ''',
          variables: [
            Variable.withString(companyId),
            Variable.withString(orderId),
            Variable.withString(orderItemId),
          ],
        ).get();

        if (itemRows.isEmpty) {
          throw const _RestaurantTxException(
            ValidationFailure(
              code: 'ERR_ORDER_ITEM_NOT_FOUND',
              messageAr: 'بند الطلب غير موجود.',
              messageEn: 'Order item not found.',
            ),
          );
        }

        final ir = itemRows.first;
        final branchId = ir.read<String>('branch_id');
        final orderStatus =
            RestaurantOrderStatus.fromCode(ir.read<String>('order_status'));
        final perm = _checkOperatePermission(
          context: accessContext,
          companyId: companyId,
          branchId: branchId,
        );
        if (perm.isLeft()) {
          throw _RestaurantTxException(
            perm.fold((f) => f, (_) => throw StateError('Unreachable')),
          );
        }

        if (!orderStatus.isActive) {
          throw const _RestaurantTxException(
            ValidationFailure(
              code: 'ERR_ORDER_CLOSED_FOR_EDITING',
              messageAr: 'لا يمكن تعديل أصناف طلب مكتمل أو ملغى أو مدمج.',
              messageEn: 'Cannot edit items on a closed, cancelled, or merged order.',
            ),
          );
        }

        final kitchenStatus =
            KitchenPrepStatus.fromCode(ir.read<String>('kitchen_status'));
        final ingredientsDeducted = ir.read<int>('ingredients_deducted') == 1;
        final billedQtyScaled = ir.read<int>('billed_quantity_scaled');

        if (kitchenStatus != KitchenPrepStatus.pending ||
            ingredientsDeducted ||
            billedQtyScaled > 0) {
          throw const _RestaurantTxException(
            ValidationFailure(
              code: 'ERR_CANNOT_EDIT_QTY_AFTER_KITCHEN_FIRE',
              messageAr: 'لا يمكن تعديل كمية صنف تم إرساله للمطبخ وخصم مكوناته. أضف بنداً جديداً للكمية الإضافية أو قم بالإلغاء المعتمد.',
              messageEn: 'Cannot edit quantity of an item already sent to kitchen; add a new line or cancel with authorization.',
            ),
          );
        }

        final unitPriceMinor = ir.read<int>('unit_price_minor');
        final modifiersUnitPriceMinor =
            ir.read<int>('modifiers_unit_price_minor');
        final discountMinor =
            newLineDiscountMinor ?? ir.read<int>('line_discount_minor');
        final maxGrossMinor = (((unitPriceMinor + modifiersUnitPriceMinor) *
                    newQuantityScaled) /
                AppConstants.quantityScaleFactor)
            .round();
        if (discountMinor < 0 || discountMinor > maxGrossMinor) {
          throw const _RestaurantTxException(
            ValidationFailure(
              code: 'ERR_INVALID_LINE_DISCOUNT',
              messageAr: 'قيمة خصم السطر غير صالحة أو تتجاوز إجمالي السطر.',
              messageEn: 'Line discount must be between 0 and line gross amount.',
            ),
          );
        }
        final taxRateBps = ir.read<int>('tax_rate_bps_snapshot');
        final isTaxInclusive = ir.read<int>('is_tax_inclusive_snapshot') == 1;
        final estUnitFoodCost = ir.read<int>('estimated_unit_food_cost_minor');

        final lineCalc = _computeLineTotals(
          quantityScaled: newQuantityScaled,
          unitPriceMinor: unitPriceMinor,
          modifiersUnitPriceMinor: modifiersUnitPriceMinor,
          lineDiscountMinor: discountMinor,
          taxRateBps: taxRateBps,
          isTaxInclusive: isTaxInclusive,
        );
        final estLineFoodCost = ((estUnitFoodCost * newQuantityScaled) /
                AppConstants.quantityScaleFactor)
            .round();
        final now = DateTime.now().millisecondsSinceEpoch;

        await _db.customStatement(
          '''
          UPDATE restaurant_order_items
          SET quantity_scaled = ?, line_discount_minor = ?,
              line_tax_minor = ?, line_net_minor = ?,
              estimated_line_food_cost_minor = ?,
              special_notes = COALESCE(?, special_notes),
              updated_at = ?
          WHERE company_id = ? AND id = ?;
          ''',
          [
            newQuantityScaled,
            discountMinor,
            lineCalc.taxMinor,
            lineCalc.netMinor,
            estLineFoodCost,
            specialNotes,
            now,
            companyId,
            orderItemId,
          ],
        );

        await _recalculateOrderHeaderTotalsInTx(
          companyId: companyId,
          orderId: orderId,
          timestamp: now,
        );
      });

      return await getOrderById(
        accessContext: accessContext,
        companyId: companyId,
        orderId: orderId,
      );
    } on _RestaurantTxException catch (e) {
      return Left(e.failure);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_UPDATE_ORDER_ITEM_QTY',
          messageAr: 'تعذر تعديل كمية الصنف في الطلب.',
          messageEn: 'Failed to update order item quantity: $e',
        ),
      );
    }
  }

  // ===========================================================================
  // 4. KITCHEN PREPARATION (KDS) & INGREDIENT-LEVEL STOCK DEDUCTION
  // ===========================================================================

  @override
  Future<Either<Failure, RestaurantOrderEntity>> fireOrderToKitchen({
    required AccessContext accessContext,
    required String companyId,
    required String orderId,
    required String idempotencyKey,
  }) async {
    try {
      await _db.transaction(() async {
        final orderRes = await getOrderById(
          accessContext: accessContext,
          companyId: companyId,
          orderId: orderId,
        );
        final order = orderRes.fold(
          (f) => throw _RestaurantTxException(f),
          (o) => o,
        );

        final perm = _checkOperatePermission(
          context: accessContext,
          companyId: companyId,
          branchId: order.branchId,
        );
        if (perm.isLeft()) {
          throw _RestaurantTxException(
            perm.fold((f) => f, (_) => throw StateError('Unreachable')),
          );
        }

        if (!order.status.isActive) {
          throw const _RestaurantTxException(
            ValidationFailure(
              code: 'ERR_ORDER_NOT_ACTIVE_FOR_KDS',
              messageAr: 'لا يمكن إرسال طلب مكتمل أو ملغى أو مدمج إلى المطبخ.',
              messageEn: 'Cannot fire a completed, cancelled, or merged order to the kitchen.',
            ),
          );
        }

        final now = DateTime.now().millisecondsSinceEpoch;
        var anyItemFired = false;

        for (final item in order.items) {
          if (item.isCancelled) continue;

          if (!item.ingredientsDeducted) {
            await _deductIngredientsForOrderItemInTx(
              accessContext: accessContext,
              companyId: companyId,
              branchId: order.branchId,
              warehouseId: order.warehouseId,
              orderNumber: order.orderNumber,
              item: item,
              timestamp: now,
            );
          }

          if (item.kitchenStatus == KitchenPrepStatus.pending) {
            anyItemFired = true;
            await _db.customStatement(
              '''
              UPDATE restaurant_order_items
              SET kitchen_status = 'SENT_TO_KITCHEN',
                  sent_to_kitchen_at = ?,
                  updated_at = ?
              WHERE company_id = ? AND id = ?;
              ''',
              [now, now, companyId, item.id],
            );
          }
        }

        if (anyItemFired || order.status == RestaurantOrderStatus.open) {
          await _syncOrderKitchenStatusInTx(
            companyId: companyId,
            orderId: orderId,
            timestamp: now,
          );

          await _insertAuditLogInTx(
            companyId: companyId,
            branchId: order.branchId,
            actorUserId: accessContext.actorUserId,
            actionKey: 'ORDER_FIRED_TO_KITCHEN',
            entityType: 'RESTAURANT_ORDER',
            entityId: orderId,
            details: {
              'orderNumber': order.orderNumber,
              'idempotencyKey': idempotencyKey.trim(),
            },
            timestamp: now,
          );
        }
      });

      return await getOrderById(
        accessContext: accessContext,
        companyId: companyId,
        orderId: orderId,
      );
    } on _RestaurantTxException catch (e) {
      return Left(e.failure);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_FIRE_ORDER_TO_KITCHEN',
          messageAr: 'تعذر إرسال الطلب للمطبخ وخصم المكونات.',
          messageEn: 'Failed to fire order to kitchen: $e',
        ),
      );
    }
  }

  /// Atomically deducts recipe ingredients (and modifier linked ingredients)
  /// or the direct tracked item if no recipe exists.
  /// Marks `ingredients_deducted = 1` on `restaurant_order_items` and uses
  /// deterministic idempotency keys (`kds_deduct_${item.id}_...`) so retries
  /// never duplicate stock movements.
  Future<void> _deductIngredientsForOrderItemInTx({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String warehouseId,
    required String orderNumber,
    required RestaurantOrderItemEntity item,
    required int timestamp,
  }) async {
    // Re-read inside transaction to guarantee idempotency
    final checkRows = await _db.customSelect(
      'SELECT ingredients_deducted FROM restaurant_order_items WHERE company_id = ? AND id = ? LIMIT 1;',
      variables: [
        Variable.withString(companyId),
        Variable.withString(item.id),
      ],
    ).get();
    if (checkRows.isEmpty ||
        checkRows.first.read<int>('ingredients_deducted') == 1) {
      return;
    }

    final deductKeyPrefix = 'kds_deduct_${item.id}';

    // Check if an active recipe exists for item.variantId
    final recipeRows = await _db.customSelect(
      '''
      SELECT id, yield_quantity_scaled
      FROM product_recipes
      WHERE company_id = ? AND variant_id = ? AND is_active = 1 AND deleted_at IS NULL
      LIMIT 1;
      ''',
      variables: [
        Variable.withString(companyId),
        Variable.withString(item.variantId),
      ],
    ).get();

    if (recipeRows.isNotEmpty) {
      final recipeId = recipeRows.first.read<String>('id');
      final yieldScaled = recipeRows.first.read<int>('yield_quantity_scaled');
      final ingredients = await _loadRecipeIngredients(
        companyId: companyId,
        recipeId: recipeId,
        warehouseId: warehouseId,
      );

      for (final ing in ingredients) {
        // Calculate total ingredient quantity in recipe units for item.quantityScaled
        // accounting for recipe yield and preparation wastage
        final grossPerBatchScaled = ing.grossRecipeUnitQuantityScaled;
        final totalIngUnitQtyScaled = ((grossPerBatchScaled *
                    item.quantityScaled) /
                (yieldScaled <= 0
                    ? AppConstants.quantityScaleFactor
                    : yieldScaled))
            .round();

        final baseQtyToDeduct = UnitConversionCalculator.toBaseQuantityScaled(
          enteredQuantityScaled: totalIngUnitQtyScaled,
          conversionFactorScaled: ing.conversionFactorScaled,
        );
        if (totalIngUnitQtyScaled <= 0 || baseQtyToDeduct <= 0) continue;

        final moveRes = await _inventoryRepository.recordStockMovement(
          accessContext: accessContext,
          companyId: companyId,
          branchId: branchId,
          warehouseId: warehouseId,
          productId: ing.ingredientProductId,
          variantId: ing.ingredientVariantId,
          unitId: ing.ingredientUnitId,
          movementType: StockMovementType.kitchenConsumption,
          conversionFactorScaled: ing.conversionFactorScaled,
          enteredQuantityScaled: totalIngUnitQtyScaled,
          unitCostMinor: ing.baseUnitAvgCostMinor,
          referenceType: 'RESTAURANT_ORDER_ITEM',
          referenceId: item.id,
          idempotencyKey: '${deductKeyPrefix}_ing_${ing.ingredientVariantId}',
          reasonNote:
              'استهلاك وصفة (${item.productNameArSnapshot}) - طلب رقم $orderNumber',
        );

        moveRes.fold(
          (failure) => throw _RestaurantTxException(failure),
          (_) {},
        );
      }
    } else {
      // No recipe defined: check if the product itself tracks inventory directly
      final prodRows = await _db.customSelect(
        'SELECT track_inventory FROM products WHERE company_id = ? AND id = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(item.productId),
        ],
      ).get();

      final tracksInventory = prodRows.isNotEmpty &&
          prodRows.first.read<int>('track_inventory') == 1;

      if (tracksInventory) {
        final directBaseUnitCostMinor = await _resolveVariantBaseUnitCostMinor(
          companyId: companyId,
          variantId: item.variantId,
          warehouseId: warehouseId,
          fallbackCostMinor: item.estimatedUnitFoodCostMinor,
        );
        final moveRes = await _inventoryRepository.recordStockMovement(
          accessContext: accessContext,
          companyId: companyId,
          branchId: branchId,
          warehouseId: warehouseId,
          productId: item.productId,
          variantId: item.variantId,
          unitId: item.unitId,
          movementType: StockMovementType.kitchenConsumption,
          conversionFactorScaled: item.conversionFactorScaled,
          enteredQuantityScaled: item.quantityScaled,
          unitCostMinor: directBaseUnitCostMinor,
          referenceType: 'RESTAURANT_ORDER_ITEM',
          referenceId: item.id,
          idempotencyKey: '${deductKeyPrefix}_direct',
          reasonNote:
              'صرف مباشر لمبيعات المطعم (${item.productNameArSnapshot}) - طلب رقم $orderNumber',
        );

        moveRes.fold(
          (failure) => throw _RestaurantTxException(failure),
          (_) {},
        );
      }
    }

    // Deduct any modifier-linked extra ingredients
    for (final mod in item.modifiers) {
      if (mod.ingredientProductId != null &&
          mod.ingredientVariantId != null &&
          mod.ingredientUnitId != null &&
          mod.ingredientQuantityScaled > 0) {
        final totalModQtyScaled = ((mod.ingredientQuantityScaled *
                    item.quantityScaled) /
                AppConstants.quantityScaleFactor)
            .round();
        final modBaseQtyToDeduct = UnitConversionCalculator.toBaseQuantityScaled(
          enteredQuantityScaled: totalModQtyScaled,
          conversionFactorScaled: mod.ingredientConversionFactorScaled,
        );
        if (totalModQtyScaled <= 0 || modBaseQtyToDeduct <= 0) continue;

        final modBaseUnitCostMinor = await _resolveVariantBaseUnitCostMinor(
          companyId: companyId,
          variantId: mod.ingredientVariantId!,
          warehouseId: warehouseId,
          fallbackCostMinor: 0,
        );

        final moveRes = await _inventoryRepository.recordStockMovement(
          accessContext: accessContext,
          companyId: companyId,
          branchId: branchId,
          warehouseId: warehouseId,
          productId: mod.ingredientProductId!,
          variantId: mod.ingredientVariantId!,
          unitId: mod.ingredientUnitId!,
          movementType: StockMovementType.kitchenConsumption,
          conversionFactorScaled: mod.ingredientConversionFactorScaled,
          enteredQuantityScaled: totalModQtyScaled,
          unitCostMinor: modBaseUnitCostMinor,
          referenceType: 'RESTAURANT_ORDER_MODIFIER',
          referenceId: mod.id,
          idempotencyKey: '${deductKeyPrefix}_mod_${mod.id}',
          reasonNote:
              'إضافة (${mod.modifierNameAr}) على (${item.productNameArSnapshot}) - طلب رقم $orderNumber',
        );

        moveRes.fold(
          (failure) => throw _RestaurantTxException(failure),
          (_) {},
        );
      }
    }

    await _db.customStatement(
      '''
      UPDATE restaurant_order_items
      SET ingredients_deducted = 1,
          deduction_idempotency_key = ?,
          updated_at = ?
      WHERE company_id = ? AND id = ?;
      ''',
      [deductKeyPrefix, timestamp, companyId, item.id],
    );
  }

  @override
  Future<Either<Failure, RestaurantOrderEntity>> updateKitchenItemStatus({
    required AccessContext accessContext,
    required String companyId,
    required String orderId,
    required String orderItemId,
    required KitchenPrepStatus newStatus,
  }) async {
    if (newStatus == KitchenPrepStatus.cancelled) {
      return const Left(
        ValidationFailure(
          code: 'ERR_USE_CANCEL_ENDPOINT',
          messageAr: 'لإلغاء الصنف الرجاء استخدام وظيفة الإلغاء المعتمد مع تحديد مصير المكونات.',
          messageEn: 'Use cancelOrderItem for authorized item cancellation.',
        ),
      );
    }

    try {
      await _db.transaction(() async {
        final orderRes = await getOrderById(
          accessContext: accessContext,
          companyId: companyId,
          orderId: orderId,
        );
        final order = orderRes.fold(
          (f) => throw _RestaurantTxException(f),
          (o) => o,
        );

        final perm = _checkOperatePermission(
          context: accessContext,
          companyId: companyId,
          branchId: order.branchId,
        );
        if (perm.isLeft()) {
          throw _RestaurantTxException(
            perm.fold((f) => f, (_) => throw StateError('Unreachable')),
          );
        }

        if (!order.status.isActive) {
          throw const _RestaurantTxException(
            ValidationFailure(
              code: 'ERR_ORDER_NOT_ACTIVE_FOR_KDS',
              messageAr: 'لا يمكن تحديث حالة تحضير صنف في طلب مكتمل أو ملغى أو مدمج.',
              messageEn: 'Cannot update kitchen status on a closed, cancelled, or merged order.',
            ),
          );
        }

        final targetItem =
            order.items.where((i) => i.id == orderItemId).firstOrNull;
        if (targetItem == null) {
          throw const _RestaurantTxException(
            ValidationFailure(
              code: 'ERR_ORDER_ITEM_NOT_FOUND',
              messageAr: 'بند الطلب غير موجود.',
              messageEn: 'Order item not found.',
            ),
          );
        }

        if (targetItem.isCancelled) {
          throw const _RestaurantTxException(
            ValidationFailure(
              code: 'ERR_ITEM_ALREADY_CANCELLED',
              messageAr: 'لا يمكن تغيير حالة تحضير صنف ملغى.',
              messageEn: 'Cannot update kitchen status of a cancelled item.',
            ),
          );
        }

        final now = DateTime.now().millisecondsSinceEpoch;

        // Ensure ingredients are deducted if transitioning out of PENDING
        if (!targetItem.ingredientsDeducted &&
            newStatus != KitchenPrepStatus.pending) {
          await _deductIngredientsForOrderItemInTx(
            accessContext: accessContext,
            companyId: companyId,
            branchId: order.branchId,
            warehouseId: order.warehouseId,
            orderNumber: order.orderNumber,
            item: targetItem,
            timestamp: now,
          );
        }

        await _db.customStatement(
          '''
          UPDATE restaurant_order_items
          SET kitchen_status = ?,
              sent_to_kitchen_at = CASE WHEN ? = 'SENT_TO_KITCHEN' AND sent_to_kitchen_at IS NULL THEN ? ELSE sent_to_kitchen_at END,
              preparing_started_at = CASE WHEN ? = 'PREPARING' AND preparing_started_at IS NULL THEN ? ELSE preparing_started_at END,
              ready_at = CASE WHEN ? = 'READY' AND ready_at IS NULL THEN ? ELSE ready_at END,
              served_at = CASE WHEN ? = 'SERVED' AND served_at IS NULL THEN ? ELSE served_at END,
              updated_at = ?
          WHERE company_id = ? AND id = ?;
          ''',
          [
            newStatus.code,
            newStatus.code,
            now,
            newStatus.code,
            now,
            newStatus.code,
            now,
            newStatus.code,
            now,
            now,
            companyId,
            orderItemId,
          ],
        );

        await _syncOrderKitchenStatusInTx(
          companyId: companyId,
          orderId: orderId,
          timestamp: now,
        );
      });

      return await getOrderById(
        accessContext: accessContext,
        companyId: companyId,
        orderId: orderId,
      );
    } on _RestaurantTxException catch (e) {
      return Left(e.failure);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_UPDATE_KDS_STATUS',
          messageAr: 'تعذر تحديث حالة التحضير في شاشة المطبخ.',
          messageEn: 'Failed to update kitchen item status: $e',
        ),
      );
    }
  }

  // ===========================================================================
  // 5. BILL SPLITTING & SHARED POS SALES INVOICE SETTLEMENT
  // ===========================================================================

  @override
  Future<Either<Failure, RestaurantOrderEntity>> settleOrderBillSplit({
    required AccessContext accessContext,
    required String companyId,
    required String orderId,
    required String cashierNameSnapshot,
    required String splitLabelAr,
    required List<BillSplitItemInput> splitItems,
    int additionalDiscountMinor = 0,
    required int paidCashMinor,
    required String idempotencyKey,
  }) async {
    if (splitItems.isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_EMPTY_BILL_SPLIT_ITEMS',
          messageAr: 'الرجاء تحديد صنف واحد على الأقل لإصدار الفاتورة أو تقسيم الحساب.',
          messageEn: 'Select at least one order item to settle or split the bill.',
        ),
      );
    }
    if (idempotencyKey.trim().isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_IDEMPOTENCY_KEY_REQUIRED',
          messageAr: 'مفتاح عدم التكرار مطلوب لتسوية الفاتورة.',
          messageEn: 'Non-empty idempotencyKey is required to settle a bill split.',
        ),
      );
    }
    if (additionalDiscountMinor < 0) {
      return const Left(
        ValidationFailure(
          code: 'ERR_NEGATIVE_SPLIT_DISCOUNT',
          messageAr: 'لا يمكن أن يكون الخصم الإضافي على الفاتورة بالسالب.',
          messageEn: 'Additional split discount cannot be negative.',
        ),
      );
    }

    final seenOrderItemIds = <String>{};
    for (final req in splitItems) {
      if (req.quantityToBillScaled <= 0) continue;
      if (!seenOrderItemIds.add(req.orderItemId.trim())) {
        return const Left(
          ValidationFailure(
            code: 'ERR_DUPLICATE_SPLIT_ITEM',
            messageAr: 'لا يمكن تكرار نفس بند الطلب أكثر من مرة في دفعة التقسيم الواحدة.',
            messageEn: 'Duplicate orderItemId in splitItems is not allowed.',
          ),
        );
      }
    }

    try {
      // Fast idempotency check
      final existingSplit = await _db.customSelect(
        'SELECT id FROM restaurant_bill_splits WHERE company_id = ? AND idempotency_key = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(idempotencyKey.trim()),
        ],
      ).get();
      if (existingSplit.isNotEmpty) {
        return await getOrderById(
          accessContext: accessContext,
          companyId: companyId,
          orderId: orderId,
        );
      }

      await _db.transaction(() async {
        final txExisting = await _db.customSelect(
          'SELECT id FROM restaurant_bill_splits WHERE company_id = ? AND idempotency_key = ? LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(idempotencyKey.trim()),
          ],
        ).get();
        if (txExisting.isNotEmpty) return;

        final orderRes = await getOrderById(
          accessContext: accessContext,
          companyId: companyId,
          orderId: orderId,
        );
        final order = orderRes.fold(
          (f) => throw _RestaurantTxException(f),
          (o) => o,
        );

        final perm = _checkOperatePermission(
          context: accessContext,
          companyId: companyId,
          branchId: order.branchId,
        );
        if (perm.isLeft()) {
          throw _RestaurantTxException(
            perm.fold((f) => f, (_) => throw StateError('Unreachable')),
          );
        }

        if (!order.status.isActive) {
          throw const _RestaurantTxException(
            ValidationFailure(
              code: 'ERR_ORDER_NOT_PAYABLE',
              messageAr: 'هذا الطلب مسدد بالكامل أو ملغى أو مدمج.',
              messageEn: 'Order is already completed, cancelled, or merged.',
            ),
          );
        }

        final now = DateTime.now().millisecondsSinceEpoch;

        // Load previously billed per-item snapshots from prior splits on this order
        // so that when the final remaining fraction of an item is billed, any 1-halala
        // rounding remainder is reconciled exactly!
        final priorSplitRows = await _db.customSelect(
          '''
          SELECT items_snapshot_json FROM restaurant_bill_splits
          WHERE company_id = ? AND order_id = ?;
          ''',
          variables: [
            Variable.withString(companyId),
            Variable.withString(orderId),
          ],
        ).get();
        final priorGrossByItem = <String, int>{};
        final priorLineDiscountByItem = <String, int>{};
        final priorPreExtraTaxByItem = <String, int>{};
        final priorPreExtraNetByItem = <String, int>{};

        for (final psr in priorSplitRows) {
          final rawJson = psr.read<String>('items_snapshot_json');
          final decoded = jsonDecode(rawJson);
          if (decoded is List) {
            for (final entry in decoded) {
              if (entry is Map) {
                final oid = entry['orderItemId']?.toString() ?? '';
                if (oid.isEmpty) continue;
                priorGrossByItem[oid] =
                    (priorGrossByItem[oid] ?? 0) +
                        ((entry['grossMinor'] as num?)?.toInt() ?? 0);
                priorLineDiscountByItem[oid] =
                    (priorLineDiscountByItem[oid] ?? 0) +
                        ((entry['lineDiscountMinor'] as num?)?.toInt() ?? 0);
                priorPreExtraTaxByItem[oid] =
                    (priorPreExtraTaxByItem[oid] ?? 0) +
                        ((entry['preExtraTaxMinor'] as num?)?.toInt() ?? 0);
                priorPreExtraNetByItem[oid] =
                    (priorPreExtraNetByItem[oid] ?? 0) +
                        ((entry['preExtraNetMinor'] as num?)?.toInt() ??
                            ((entry['netMinor'] as num?)?.toInt() ?? 0));
              }
            }
          }
        }

        // Validate split quantities and ensure ingredients are deducted once
        var splitSubtotalMinor = 0;
        var splitLineDiscountsMinor = 0;
        var splitPreExtraNetMinor = 0;

        final preResolvedLines = <({
          RestaurantOrderItemEntity item,
          int qtyScaled,
          int grossMinor,
          int lineDiscountMinor,
          int preExtraTaxMinor,
          int preExtraNetMinor,
        })>[];

        for (final req in splitItems) {
          if (req.quantityToBillScaled <= 0) continue;
          final item =
              order.items.where((i) => i.id == req.orderItemId).firstOrNull;
          if (item == null || item.isCancelled) {
            throw const _RestaurantTxException(
              ValidationFailure(
                code: 'ERR_INVALID_SPLIT_ITEM',
                messageAr: 'أحد الأصناف المحددة للفاتورة غير صالح أو ملغى.',
                messageEn: 'One of the selected split items is invalid or cancelled.',
              ),
            );
          }

          if (req.quantityToBillScaled > item.remainingUnbilledQuantityScaled) {
            throw const _RestaurantTxException(
              ValidationFailure(
                code: 'ERR_SPLIT_QTY_EXCEEDS_UNBILLED',
                messageAr: 'الكمية المحددة للفوترة تتجاوز الكمية المتبقية غير المفوترة.',
                messageEn: 'Selected split quantity exceeds remaining unbilled quantity.',
              ),
            );
          }

          // Ensure ingredients are deducted if settling directly without prior KDS fire
          if (!item.ingredientsDeducted) {
            await _deductIngredientsForOrderItemInTx(
              accessContext: accessContext,
              companyId: companyId,
              branchId: order.branchId,
              warehouseId: order.warehouseId,
              orderNumber: order.orderNumber,
              item: item,
              timestamp: now,
            );
          }

          final fullItemGrossMinor =
              (((item.unitPriceMinor + item.modifiersUnitPriceMinor) *
                          item.quantityScaled) /
                      AppConstants.quantityScaleFactor)
                  .round();

          final isFinalRemainderOfItem =
              req.quantityToBillScaled == item.remainingUnbilledQuantityScaled;

          final int lineGrossMinor;
          final int proRatedLineDiscountMinor;
          final int preExtraTaxMinor;
          final int preExtraNetMinor;

          if (item.billedQuantityScaled == 0 && isFinalRemainderOfItem) {
            // Full item settled in a single split
            lineGrossMinor = fullItemGrossMinor;
            proRatedLineDiscountMinor = item.lineDiscountMinor;
            preExtraTaxMinor = item.lineTaxMinor;
            preExtraNetMinor = item.lineNetMinor;
          } else if (isFinalRemainderOfItem &&
              priorPreExtraNetByItem.containsKey(item.id)) {
            // Final split of a partially billed item: reconcile any 1-halala rounding remainder!
            lineGrossMinor =
                (fullItemGrossMinor - (priorGrossByItem[item.id] ?? 0))
                    .clamp(0, fullItemGrossMinor);
            proRatedLineDiscountMinor =
                (item.lineDiscountMinor -
                        (priorLineDiscountByItem[item.id] ?? 0))
                    .clamp(0, item.lineDiscountMinor);
            preExtraTaxMinor =
                (item.lineTaxMinor - (priorPreExtraTaxByItem[item.id] ?? 0))
                    .clamp(0, item.lineTaxMinor);
            preExtraNetMinor =
                (item.lineNetMinor - (priorPreExtraNetByItem[item.id] ?? 0))
                    .clamp(0, item.lineNetMinor);
          } else {
            proRatedLineDiscountMinor = ((item.lineDiscountMinor *
                        req.quantityToBillScaled) /
                    item.quantityScaled)
                .round();
            final calc = _computeLineTotals(
              quantityScaled: req.quantityToBillScaled,
              unitPriceMinor: item.unitPriceMinor,
              modifiersUnitPriceMinor: item.modifiersUnitPriceMinor,
              lineDiscountMinor: proRatedLineDiscountMinor,
              taxRateBps: item.taxRateBpsSnapshot,
              isTaxInclusive: item.isTaxInclusiveSnapshot,
            );
            lineGrossMinor = calc.grossMinor;
            preExtraTaxMinor = calc.taxMinor;
            preExtraNetMinor = calc.netMinor;
          }

          splitSubtotalMinor += lineGrossMinor;
          splitLineDiscountsMinor += proRatedLineDiscountMinor;
          splitPreExtraNetMinor += preExtraNetMinor;

          preResolvedLines.add((
            item: item,
            qtyScaled: req.quantityToBillScaled,
            grossMinor: lineGrossMinor,
            lineDiscountMinor: proRatedLineDiscountMinor,
            preExtraTaxMinor: preExtraTaxMinor,
            preExtraNetMinor: preExtraNetMinor,
          ));
        }

        if (preResolvedLines.isEmpty) {
          throw const _RestaurantTxException(
            ValidationFailure(
              code: 'ERR_EMPTY_BILL_SPLIT_ITEMS',
              messageAr: 'الرجاء تحديد كمية موجبة للفوترة.',
              messageEn: 'Split quantity must be greater than zero.',
            ),
          );
        }

        if (additionalDiscountMinor > splitPreExtraNetMinor) {
          throw const _RestaurantTxException(
            ValidationFailure(
              code: 'ERR_EXCESSIVE_SPLIT_DISCOUNT',
              messageAr: 'الخصم الإضافي يتجاوز إجمالي قيمة الفاتورة المقسمة.',
              messageEn: 'Additional split discount cannot exceed split subtotal before discount.',
            ),
          );
        }

        // Allocate additionalDiscountMinor pro-rata across lines (reconciling last-line remainder)
        var remainingExtraDiscountToAllocate = additionalDiscountMinor;
        var splitTaxMinor = 0;
        var splitNetTotalMinor = 0;
        final itemsSnapshot = <Map<String, dynamic>>[];
        final resolvedLines = <({
          RestaurantOrderItemEntity item,
          int qtyScaled,
          int grossMinor,
          int lineDiscountMinor,
          int allocatedInvoiceDiscountMinor,
          int taxMinor,
          int netMinor,
        })>[];

        for (var i = 0; i < preResolvedLines.length; i++) {
          final prl = preResolvedLines[i];
          final int allocatedExtra;
          if (additionalDiscountMinor == 0 || splitPreExtraNetMinor == 0) {
            allocatedExtra = 0;
          } else if (i == preResolvedLines.length - 1) {
            allocatedExtra = remainingExtraDiscountToAllocate;
          } else {
            final share = ((additionalDiscountMinor * prl.preExtraNetMinor) /
                    splitPreExtraNetMinor)
                .round()
                .clamp(0, remainingExtraDiscountToAllocate);
            allocatedExtra = share;
          }
          remainingExtraDiscountToAllocate -= allocatedExtra;

          final int finalLineTaxMinor;
          final int finalLineNetMinor;
          if (allocatedExtra == 0) {
            finalLineTaxMinor = prl.preExtraTaxMinor;
            finalLineNetMinor = prl.preExtraNetMinor;
          } else {
            final afterExtraCalc = _computeLineTotals(
              quantityScaled: prl.qtyScaled,
              unitPriceMinor: prl.item.unitPriceMinor,
              modifiersUnitPriceMinor: prl.item.modifiersUnitPriceMinor,
              lineDiscountMinor: prl.lineDiscountMinor + allocatedExtra,
              taxRateBps: prl.item.taxRateBpsSnapshot,
              isTaxInclusive: prl.item.isTaxInclusiveSnapshot,
            );
            finalLineTaxMinor = afterExtraCalc.taxMinor;
            finalLineNetMinor = afterExtraCalc.netMinor;
          }

          splitTaxMinor += finalLineTaxMinor;
          splitNetTotalMinor += finalLineNetMinor;

          resolvedLines.add((
            item: prl.item,
            qtyScaled: prl.qtyScaled,
            grossMinor: prl.grossMinor,
            lineDiscountMinor: prl.lineDiscountMinor,
            allocatedInvoiceDiscountMinor: allocatedExtra,
            taxMinor: finalLineTaxMinor,
            netMinor: finalLineNetMinor,
          ));

          itemsSnapshot.add({
            'orderItemId': prl.item.id,
            'productNameAr': prl.item.productNameArSnapshot,
            'quantityScaled': prl.qtyScaled,
            'grossMinor': prl.grossMinor,
            'lineDiscountMinor': prl.lineDiscountMinor,
            'allocatedInvoiceDiscountMinor': allocatedExtra,
            'preExtraTaxMinor': prl.preExtraTaxMinor,
            'preExtraNetMinor': prl.preExtraNetMinor,
            'taxMinor': finalLineTaxMinor,
            'netMinor': finalLineNetMinor,
          });
        }

        if (paidCashMinor < splitNetTotalMinor) {
          throw const _RestaurantTxException(
            ValidationFailure(
              code: 'ERR_INSUFFICIENT_CASH_PAYMENT',
              messageAr: 'المبلغ النقدي المستلم أقل من صافي الفاتورة المطلوب سداده.',
              messageEn: 'Paid cash amount is less than the split bill net total.',
            ),
          );
        }

        final changeDueMinor = paidCashMinor - splitNetTotalMinor;

        // Generate official POS Sales Invoice in shared `sales_invoices` & `sales_invoice_lines`
        // Note: We do NOT re-deduct stock here because kitchen ingredients (or direct stock)
        // were already deducted via `_deductIngredientsForOrderItemInTx`!
        // Instead, we snapshot `estimatedUnitFoodCostMinor` into `sales_invoice_lines.unit_cost_minor_snapshot`
        // so Sprint 8 Business Reports & COGS Gross Profit reconcile 100%!
        final branchRows = await _db.customSelect(
          'SELECT invoice_prefix FROM branches WHERE company_id = ? AND id = ? LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(order.branchId),
          ],
        ).get();
        final invoicePrefix = branchRows.isEmpty
            ? 'INV'
            : branchRows.first.read<String>('invoice_prefix');

        final invoiceNumber = await _nextSequenceNumberInTx(
          companyId: companyId,
          branchId: order.branchId,
          docType: 'SALE',
          prefix: invoicePrefix,
          timestamp: now,
        );

        final salesInvoiceId = IdGenerator.newUuidV7();
        await _db.customStatement(
          '''
          INSERT INTO sales_invoices (
            id, company_id, branch_id, warehouse_id, invoice_number,
            invoice_type, status, original_invoice_id,
            cashier_user_id, cashier_name_snapshot, currency_code,
            subtotal_minor, line_discounts_total_minor, invoice_discount_minor,
            tax_total_minor, net_total_minor, paid_cash_minor, change_due_minor,
            idempotency_key, notes, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, 'SALE', 'COMPLETED', NULL, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
          ''',
          [
            salesInvoiceId,
            companyId,
            order.branchId,
            order.warehouseId,
            invoiceNumber,
            accessContext.actorUserId,
            cashierNameSnapshot,
            order.currencyCode,
            splitSubtotalMinor,
            splitLineDiscountsMinor,
            additionalDiscountMinor,
            splitTaxMinor,
            splitNetTotalMinor,
            paidCashMinor,
            changeDueMinor,
            '${idempotencyKey.trim()}_pos_inv',
            'فاتورة مطعم (${order.orderNumber}) - $splitLabelAr',
            now,
            now,
          ],
        );

        for (final rl in resolvedLines) {
          final item = rl.item;
          final baseQtyScaled = UnitConversionCalculator.toBaseQuantityScaled(
            enteredQuantityScaled: rl.qtyScaled,
            conversionFactorScaled: item.conversionFactorScaled,
          );
          await _db.customStatement(
            '''
            INSERT INTO sales_invoice_lines (
              id, company_id, invoice_id, original_line_id,
              product_id, variant_id, unit_id,
              barcode_snapshot, product_sku_snapshot, product_name_ar_snapshot,
              variant_name_ar_snapshot, unit_name_ar_snapshot,
              conversion_factor_scaled, quantity_scaled, base_quantity_scaled,
              returned_quantity_scaled, unit_price_minor, unit_cost_minor_snapshot,
              line_gross_minor, line_discount_minor, allocated_invoice_discount_minor,
              tax_rate_bps_snapshot, is_tax_inclusive_snapshot,
              line_tax_minor, line_net_minor, created_at
            ) VALUES (?, ?, ?, NULL, ?, ?, ?, NULL, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            ''',
            [
              IdGenerator.newUuidV7(),
              companyId,
              salesInvoiceId,
              item.productId,
              item.variantId,
              item.unitId,
              item.productSkuSnapshot,
              item.productNameArSnapshot,
              item.variantNameArSnapshot,
              item.unitNameArSnapshot,
              item.conversionFactorScaled,
              rl.qtyScaled,
              baseQtyScaled,
              item.unitPriceMinor + item.modifiersUnitPriceMinor,
              item.estimatedUnitFoodCostMinor,
              rl.grossMinor,
              rl.lineDiscountMinor,
              rl.allocatedInvoiceDiscountMinor,
              item.taxRateBpsSnapshot,
              item.isTaxInclusiveSnapshot ? 1 : 0,
              rl.taxMinor,
              rl.netMinor,
              now,
            ],
          );

          await _db.customStatement(
            '''
            UPDATE restaurant_order_items
            SET billed_quantity_scaled = billed_quantity_scaled + ?,
                kitchen_status = CASE WHEN kitchen_status IN ('PENDING', 'SENT_TO_KITCHEN', 'PREPARING', 'READY') THEN 'SERVED' ELSE kitchen_status END,
                served_at = COALESCE(served_at, ?),
                updated_at = ?
            WHERE company_id = ? AND id = ?;
            ''',
            [rl.qtyScaled, now, now, companyId, item.id],
          );
        }

        // Record Cash Movement & attribute to active cash shift if open
        await _recordRestaurantCashMovementInTx(
          companyId: companyId,
          branchId: order.branchId,
          salesInvoiceId: salesInvoiceId,
          amountMinor: splitNetTotalMinor,
          currencyCode: order.currencyCode,
          cashierUserId: accessContext.actorUserId,
          idempotencyKey: '${idempotencyKey.trim()}_cash',
          notes:
              'تحصيل نقدي مطعم (${order.orderNumber} / $invoiceNumber) - $splitLabelAr',
          timestamp: now,
        );

        final splitId = IdGenerator.newUuidV7();
        final splitNumber =
            '${order.orderNumber}-S${order.billSplits.length + 1}';

        await _db.customStatement(
          '''
          INSERT INTO restaurant_bill_splits (
            id, company_id, branch_id, order_id, sales_invoice_id,
            split_number, split_label_ar, subtotal_minor, discount_minor,
            tax_total_minor, net_total_minor, paid_cash_minor, change_due_minor,
            items_snapshot_json, cashier_user_id, idempotency_key, created_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
          ''',
          [
            splitId,
            companyId,
            order.branchId,
            orderId,
            salesInvoiceId,
            splitNumber,
            splitLabelAr.trim().isEmpty ? 'فاتورة مطعم' : splitLabelAr.trim(),
            splitSubtotalMinor,
            splitLineDiscountsMinor + additionalDiscountMinor,
            splitTaxMinor,
            splitNetTotalMinor,
            paidCashMinor,
            changeDueMinor,
            jsonEncode(itemsSnapshot),
            accessContext.actorUserId,
            idempotencyKey.trim(),
            now,
          ],
        );

        // Update order paid amount and recalculate header totals (including split-level extra discounts)
        await _db.customStatement(
          '''
          UPDATE restaurant_orders
          SET paid_amount_minor = paid_amount_minor + ?,
              updated_at = ?
          WHERE company_id = ? AND id = ?;
          ''',
          [
            splitNetTotalMinor,
            now,
            companyId,
            orderId,
          ],
        );

        await _recalculateOrderHeaderTotalsInTx(
          companyId: companyId,
          orderId: orderId,
          timestamp: now,
        );

        final unbilledCheck = await _db.customSelect(
          '''
          SELECT COUNT(*) AS cnt
          FROM restaurant_order_items
          WHERE company_id = ? AND order_id = ?
            AND kitchen_status != 'CANCELLED'
            AND quantity_scaled > billed_quantity_scaled;
          ''',
          variables: [
            Variable.withString(companyId),
            Variable.withString(orderId),
          ],
        ).getSingle();

        final hasRemainingUnbilled = unbilledCheck.read<int>('cnt') > 0;
        final nextOrderStatus = hasRemainingUnbilled
            ? RestaurantOrderStatus.partiallyPaid.code
            : RestaurantOrderStatus.completed.code;

        await _db.customStatement(
          '''
          UPDATE restaurant_orders
          SET status = ?,
              completed_at = CASE WHEN ? = 'COMPLETED' THEN ? ELSE completed_at END,
              updated_at = ?,
              sync_version = sync_version + 1
          WHERE company_id = ? AND id = ?;
          ''',
          [
            nextOrderStatus,
            nextOrderStatus,
            now,
            now,
            companyId,
            orderId,
          ],
        );

        // If order is COMPLETED and linked to a dining table, release the table!
        if (!hasRemainingUnbilled && order.tableId != null) {
          await _db.customStatement(
            '''
            UPDATE dining_tables
            SET status = 'AVAILABLE', active_order_id = NULL, updated_at = ?, sync_version = sync_version + 1
            WHERE company_id = ? AND id = ? AND active_order_id = ?;
            ''',
            [now, companyId, order.tableId!, orderId],
          );
        }

        await _insertAuditLogInTx(
          companyId: companyId,
          branchId: order.branchId,
          actorUserId: accessContext.actorUserId,
          actionKey: hasRemainingUnbilled
              ? 'RESTAURANT_BILL_SPLIT_SETTLED'
              : 'RESTAURANT_ORDER_COMPLETED',
          entityType: 'RESTAURANT_ORDER',
          entityId: orderId,
          details: {
            'orderNumber': order.orderNumber,
            'salesInvoiceId': salesInvoiceId,
            'invoiceNumber': invoiceNumber,
            'splitNetTotalMinor': splitNetTotalMinor,
            'paidCashMinor': paidCashMinor,
          },
          timestamp: now,
        );
      });

      return await getOrderById(
        accessContext: accessContext,
        companyId: companyId,
        orderId: orderId,
      );
    } on _RestaurantTxException catch (e) {
      return Left(e.failure);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_SETTLE_BILL_SPLIT',
          messageAr: 'تعذر تسديد فاتورة الطلب أو تقسيم الفاتورة.',
          messageEn: 'Failed to settle restaurant bill split: $e',
        ),
      );
    }
  }

  // ===========================================================================
  // 6. MERGING ORDERS WHEN PERMITTED
  // ===========================================================================

  @override
  Future<Either<Failure, RestaurantOrderEntity>> mergeOrders({
    required AccessContext accessContext,
    required String companyId,
    required String sourceOrderId,
    required String targetOrderId,
    required String idempotencyKey,
  }) async {
    if (sourceOrderId.trim() == targetOrderId.trim()) {
      return const Left(
        ValidationFailure(
          code: 'ERR_MERGE_SAME_ORDER',
          messageAr: 'لا يمكن دمج الطلب مع نفسه.',
          messageEn: 'Cannot merge an order into itself.',
        ),
      );
    }

    try {
      await _db.transaction(() async {
        final sourceRes = await getOrderById(
          accessContext: accessContext,
          companyId: companyId,
          orderId: sourceOrderId,
        );
        final targetRes = await getOrderById(
          accessContext: accessContext,
          companyId: companyId,
          orderId: targetOrderId,
        );

        final source = sourceRes.fold(
          (f) => throw _RestaurantTxException(f),
          (o) => o,
        );
        final target = targetRes.fold(
          (f) => throw _RestaurantTxException(f),
          (o) => o,
        );

        // Idempotent replay check: if source was already merged into target, return!
        if (source.status == RestaurantOrderStatus.merged &&
            source.mergedIntoOrderId == target.id) {
          return;
        }

        if (source.branchId != target.branchId) {
          throw const _RestaurantTxException(
            ValidationFailure(
              code: 'ERR_MERGE_CROSS_BRANCH',
              messageAr: 'لا يمكن دمج طلبين من فرعين مختلفين.',
              messageEn: 'Cannot merge orders across different branches.',
            ),
          );
        }

        final perm = _checkOperatePermission(
          context: accessContext,
          companyId: companyId,
          branchId: target.branchId,
        );
        if (perm.isLeft()) {
          throw _RestaurantTxException(
            perm.fold((f) => f, (_) => throw StateError('Unreachable')),
          );
        }

        if (!source.status.canMerge || !target.status.canMerge) {
          throw const _RestaurantTxException(
            ValidationFailure(
              code: 'ERR_ORDER_MERGE_NOT_PERMITTED',
              messageAr: 'يُسمح بدمج الطلبات المفتوحة فقط قبل إصدار أي فواتير جزئية أو سداد.',
              messageEn: 'Only open unbilled orders can be merged.',
            ),
          );
        }

        if (source.paidAmountMinor > 0 || target.paidAmountMinor > 0) {
          throw const _RestaurantTxException(
            ValidationFailure(
              code: 'ERR_MERGE_PARTIALLY_PAID_ORDER',
              messageAr: 'لا يمكن دمج طلب تم سداد جزء من قيمته.',
              messageEn: 'Cannot merge an order that has partial payments.',
            ),
          );
        }

        final now = DateTime.now().millisecondsSinceEpoch;

        // Reassign items & modifiers from sourceOrderId to targetOrderId,
        // preserving `ingredients_deducted` and kitchen status so stock is never double-deducted!
        await _db.customStatement(
          '''
          UPDATE restaurant_order_items
          SET order_id = ?, updated_at = ?
          WHERE company_id = ? AND order_id = ?;
          ''',
          [target.id, now, companyId, source.id],
        );

        await _db.customStatement(
          '''
          UPDATE restaurant_order_item_modifiers
          SET order_id = ?
          WHERE company_id = ? AND order_id = ?;
          ''',
          [target.id, companyId, source.id],
        );

        // Mark source order as MERGED and zero its active totals
        await _db.customStatement(
          '''
          UPDATE restaurant_orders
          SET status = 'MERGED',
              merged_into_order_id = ?,
              subtotal_minor = 0,
              modifiers_total_minor = 0,
              tax_total_minor = 0,
              net_total_minor = 0,
              estimated_food_cost_minor = 0,
              updated_at = ?,
              sync_version = sync_version + 1
          WHERE company_id = ? AND id = ?;
          ''',
          [target.id, now, companyId, source.id],
        );

        // Release source dining table if assigned
        if (source.tableId != null) {
          await _db.customStatement(
            '''
            UPDATE dining_tables
            SET status = 'AVAILABLE', active_order_id = NULL, updated_at = ?, sync_version = sync_version + 1
            WHERE company_id = ? AND id = ? AND active_order_id = ?;
            ''',
            [now, companyId, source.tableId!, source.id],
          );
        }

        await _recalculateOrderHeaderTotalsInTx(
          companyId: companyId,
          orderId: target.id,
          timestamp: now,
        );
        await _syncOrderKitchenStatusInTx(
          companyId: companyId,
          orderId: target.id,
          timestamp: now,
        );

        await _insertAuditLogInTx(
          companyId: companyId,
          branchId: target.branchId,
          actorUserId: accessContext.actorUserId,
          actionKey: 'RESTAURANT_ORDERS_MERGED',
          entityType: 'RESTAURANT_ORDER',
          entityId: target.id,
          details: {
            'sourceOrderId': source.id,
            'sourceOrderNumber': source.orderNumber,
            'targetOrderId': target.id,
            'targetOrderNumber': target.orderNumber,
            'idempotencyKey': idempotencyKey.trim(),
          },
          timestamp: now,
        );
      });

      return await getOrderById(
        accessContext: accessContext,
        companyId: companyId,
        orderId: targetOrderId,
      );
    } on _RestaurantTxException catch (e) {
      return Left(e.failure);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_MERGE_ORDERS',
          messageAr: 'تعذر دمج الطلبين.',
          messageEn: 'Failed to merge restaurant orders: $e',
        ),
      );
    }
  }

  // ===========================================================================
  // 7. AUTHORIZED ORDER & LINE CANCELLATION (REVERSAL VS WASTE)
  // ===========================================================================

  @override
  Future<Either<Failure, RestaurantOrderEntity>> cancelOrderItem({
    required AccessContext accessContext,
    required String companyId,
    required String orderId,
    required String orderItemId,
    required String cancellationReason,
    required bool wasPreparedAndWasted,
    required String idempotencyKey,
  }) async {
    if (cancellationReason.trim().isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_CANCEL_REASON_REQUIRED',
          messageAr: 'يجب إدخال سبب إلغاء الصنف لأغراض التدقيق والرقابة.',
          messageEn: 'Cancellation reason is mandatory for audit logging.',
        ),
      );
    }

    try {
      await _db.transaction(() async {
        final orderRes = await getOrderById(
          accessContext: accessContext,
          companyId: companyId,
          orderId: orderId,
        );
        final order = orderRes.fold(
          (f) => throw _RestaurantTxException(f),
          (o) => o,
        );

        final authCheck = AuthorizationGuard.checkBranchPermission(
          context: accessContext,
          targetCompanyId: companyId,
          targetBranchId: order.branchId,
          requiredPermission: PermissionKeys.posCancelOrReturn,
        );
        if (authCheck.isLeft()) {
          throw _RestaurantTxException(
            authCheck.fold((f) => f, (_) => throw StateError('Unreachable')),
          );
        }

        final item = order.items.where((i) => i.id == orderItemId).firstOrNull;
        if (item == null) {
          throw const _RestaurantTxException(
            ValidationFailure(
              code: 'ERR_ORDER_ITEM_NOT_FOUND',
              messageAr: 'الصنف المحدد غير موجود في الطلب.',
              messageEn: 'Order item not found.',
            ),
          );
        }

        // Idempotent replay: if already cancelled, return cleanly
        if (item.isCancelled) return;

        if (!order.status.isActive) {
          throw const _RestaurantTxException(
            ValidationFailure(
              code: 'ERR_CANNOT_CANCEL_ITEM_ON_CLOSED_ORDER',
              messageAr: 'لا يمكن إلغاء صنف من طلب مكتمل أو ملغى أو مدمج.',
              messageEn: 'Cannot cancel an item on a completed, cancelled, or merged order.',
            ),
          );
        }

        if (item.billedQuantityScaled > 0) {
          throw const _RestaurantTxException(
            ValidationFailure(
              code: 'ERR_CANNOT_CANCEL_BILLED_ITEM',
              messageAr: 'لا يمكن إلغاء صنف تم إصدار فاتورة مبيعات له؛ استخدم مرتجع المبيعات.',
              messageEn: 'Cannot cancel an already billed item; use POS sales return.',
            ),
          );
        }

        final now = DateTime.now().millisecondsSinceEpoch;
        await _cancelSingleOrderItemInTx(
          accessContext: accessContext,
          order: order,
          item: item,
          cancellationReason: cancellationReason.trim(),
          wasPreparedAndWasted: wasPreparedAndWasted,
          idempotencyKey: idempotencyKey.trim(),
          timestamp: now,
        );

        await _recalculateOrderHeaderTotalsInTx(
          companyId: companyId,
          orderId: orderId,
          timestamp: now,
        );
        await _syncOrderKitchenStatusInTx(
          companyId: companyId,
          orderId: orderId,
          timestamp: now,
          actorUserId: accessContext.actorUserId,
          cancellationReason: cancellationReason.trim(),
        );
      });

      return await getOrderById(
        accessContext: accessContext,
        companyId: companyId,
        orderId: orderId,
      );
    } on _RestaurantTxException catch (e) {
      return Left(e.failure);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_CANCEL_ORDER_ITEM',
          messageAr: 'تعذر إلغاء الصنف من الطلب.',
          messageEn: 'Failed to cancel restaurant order item: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, RestaurantOrderEntity>> cancelEntireOrder({
    required AccessContext accessContext,
    required String companyId,
    required String orderId,
    required String cancellationReason,
    required bool wasPreparedAndWasted,
    required String idempotencyKey,
  }) async {
    if (cancellationReason.trim().isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_CANCEL_REASON_REQUIRED',
          messageAr: 'يجب إدخال سبب إلغاء الطلب لأغراض التدقيق والرقابة.',
          messageEn: 'Cancellation reason is mandatory for audit logging.',
        ),
      );
    }

    try {
      await _db.transaction(() async {
        final orderRes = await getOrderById(
          accessContext: accessContext,
          companyId: companyId,
          orderId: orderId,
        );
        final order = orderRes.fold(
          (f) => throw _RestaurantTxException(f),
          (o) => o,
        );

        final authCheck = AuthorizationGuard.checkBranchPermission(
          context: accessContext,
          targetCompanyId: companyId,
          targetBranchId: order.branchId,
          requiredPermission: PermissionKeys.posCancelOrReturn,
        );
        if (authCheck.isLeft()) {
          throw _RestaurantTxException(
            authCheck.fold((f) => f, (_) => throw StateError('Unreachable')),
          );
        }

        // Idempotent replay
        if (order.status == RestaurantOrderStatus.cancelled) return;

        if (order.status == RestaurantOrderStatus.merged) {
          throw const _RestaurantTxException(
            ValidationFailure(
              code: 'ERR_CANNOT_CANCEL_MERGED_ORDER',
              messageAr: 'لا يمكن إلغاء طلب تم دمجه في طلب آخر.',
              messageEn: 'Cannot cancel an order that has already been merged.',
            ),
          );
        }

        if (order.paidAmountMinor > 0 ||
            order.status == RestaurantOrderStatus.completed) {
          throw const _RestaurantTxException(
            ValidationFailure(
              code: 'ERR_CANNOT_CANCEL_PAID_ORDER',
              messageAr: 'لا يمكن إلغاء طلب تم تحصيل مبالغ مالية عليه؛ استخدم مرتجع المبيعات.',
              messageEn: 'Cannot cancel an order with collected payments; use POS sales return.',
            ),
          );
        }

        final now = DateTime.now().millisecondsSinceEpoch;
        for (final item in order.items) {
          if (item.isCancelled) continue;
          await _cancelSingleOrderItemInTx(
            accessContext: accessContext,
            order: order,
            item: item,
            cancellationReason: cancellationReason.trim(),
            wasPreparedAndWasted: wasPreparedAndWasted,
            idempotencyKey: '${idempotencyKey.trim()}_${item.id}',
            timestamp: now,
          );
        }

        await _db.customStatement(
          '''
          UPDATE restaurant_orders
          SET status = 'CANCELLED',
              cancelled_by_user_id = ?,
              cancellation_reason = ?,
              cancelled_at = ?,
              subtotal_minor = 0,
              modifiers_total_minor = 0,
              discount_minor = 0,
              tax_total_minor = 0,
              net_total_minor = 0,
              estimated_food_cost_minor = 0,
              updated_at = ?,
              sync_version = sync_version + 1
          WHERE company_id = ? AND id = ?;
          ''',
          [
            accessContext.actorUserId,
            cancellationReason.trim(),
            now,
            now,
            companyId,
            orderId,
          ],
        );

        if (order.tableId != null) {
          await _db.customStatement(
            '''
            UPDATE dining_tables
            SET status = 'AVAILABLE', active_order_id = NULL, updated_at = ?, sync_version = sync_version + 1
            WHERE company_id = ? AND id = ? AND active_order_id = ?;
            ''',
            [now, companyId, order.tableId!, orderId],
          );
        }

        await _insertAuditLogInTx(
          companyId: companyId,
          branchId: order.branchId,
          actorUserId: accessContext.actorUserId,
          actionKey: 'RESTAURANT_ORDER_CANCELLED',
          entityType: 'RESTAURANT_ORDER',
          entityId: orderId,
          details: {
            'orderNumber': order.orderNumber,
            'reason': cancellationReason.trim(),
            'wasPreparedAndWasted': wasPreparedAndWasted,
          },
          timestamp: now,
        );
      });

      return await getOrderById(
        accessContext: accessContext,
        companyId: companyId,
        orderId: orderId,
      );
    } on _RestaurantTxException catch (e) {
      return Left(e.failure);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_CANCEL_ENTIRE_ORDER',
          messageAr: 'تعذر إلغاء الطلب.',
          messageEn: 'Failed to cancel restaurant order: $e',
        ),
      );
    }
  }

  Future<void> _cancelSingleOrderItemInTx({
    required AccessContext accessContext,
    required RestaurantOrderEntity order,
    required RestaurantOrderItemEntity item,
    required String cancellationReason,
    required bool wasPreparedAndWasted,
    required String idempotencyKey,
    required int timestamp,
  }) async {
    final companyId = order.companyId;
    final effectiveWasWasted = item.ingredientsDeducted && wasPreparedAndWasted;

    // If ingredients were already deducted when sent to kitchen:
    // - If `wasPreparedAndWasted == false`: reverse the ingredient movements back into stock!
    // - If `wasPreparedAndWasted == true`: keep ingredients deducted and log a Kitchen Waste Record!
    if (item.ingredientsDeducted) {
      if (!wasPreparedAndWasted) {
        final origMoves = await _db.customSelect(
          '''
          SELECT * FROM stock_movements
          WHERE company_id = ? AND reference_id = ?
            AND movement_type = 'KITCHEN_CONSUMPTION';
          ''',
          variables: [
            Variable.withString(companyId),
            Variable.withString(item.id),
          ],
        ).get();

        for (final m in origMoves) {
          final movId = m.read<String>('id');
          final revRes = await _inventoryRepository.recordStockMovement(
            accessContext: accessContext,
            companyId: companyId,
            branchId: order.branchId,
            warehouseId: order.warehouseId,
            productId: m.read<String>('product_id'),
            variantId: m.read<String>('variant_id'),
            unitId: m.read<String>('unit_id'),
            movementType: StockMovementType.kitchenCancelReversal,
            conversionFactorScaled: m.read<int>('conversion_factor_scaled'),
            enteredQuantityScaled: m.read<int>('entered_quantity_scaled'),
            unitCostMinor: m.read<int>('unit_cost_minor'),
            referenceType: 'RESTAURANT_ORDER_CANCEL',
            referenceId: item.id,
            idempotencyKey: 'kds_cancel_rev_${item.id}_$movId',
            reasonNote:
                'استرداد مكونات طلب ملغى قبل الهدر (${item.productNameArSnapshot}) - $cancellationReason',
          );
          revRes.fold(
            (failure) => throw _RestaurantTxException(failure),
            (_) {},
          );
        }

        // Also reverse any modifier ingredient movements
        for (final mod in item.modifiers) {
          final modMoves = await _db.customSelect(
            '''
            SELECT * FROM stock_movements
            WHERE company_id = ? AND reference_id = ?
              AND movement_type = 'KITCHEN_CONSUMPTION';
            ''',
            variables: [
              Variable.withString(companyId),
              Variable.withString(mod.id),
            ],
          ).get();

          for (final mm in modMoves) {
            final movId = mm.read<String>('id');
            final revRes = await _inventoryRepository.recordStockMovement(
              accessContext: accessContext,
              companyId: companyId,
              branchId: order.branchId,
              warehouseId: order.warehouseId,
              productId: mm.read<String>('product_id'),
              variantId: mm.read<String>('variant_id'),
              unitId: mm.read<String>('unit_id'),
              movementType: StockMovementType.kitchenCancelReversal,
              conversionFactorScaled: mm.read<int>('conversion_factor_scaled'),
              enteredQuantityScaled: mm.read<int>('entered_quantity_scaled'),
              unitCostMinor: mm.read<int>('unit_cost_minor'),
              referenceType: 'RESTAURANT_MODIFIER_CANCEL',
              referenceId: mod.id,
              idempotencyKey: 'kds_cancel_rev_mod_${mod.id}_$movId',
              reasonNote:
                  'استرداد إضافة ملغاة (${mod.modifierNameAr}) - $cancellationReason',
            );
            revRes.fold(
              (failure) => throw _RestaurantTxException(failure),
              (_) {},
            );
          }
        }
      } else {
        // Food was already prepared and wasted! Record an immutable kitchen waste entry
        final wasteNumber = await _nextSequenceNumberInTx(
          companyId: companyId,
          branchId: order.branchId,
          docType: 'WASTE',
          prefix: 'WST',
          timestamp: timestamp,
        );

        await _db.customStatement(
          '''
          INSERT INTO kitchen_waste_records (
            id, company_id, branch_id, warehouse_id, waste_number,
            waste_type, order_id, order_item_id,
            product_id, variant_id, unit_id, product_name_ar_snapshot,
            conversion_factor_scaled, quantity_scaled, total_cost_minor,
            reason_code, reason_note, recorded_by_user_id, authorized_by_user_id,
            idempotency_key, created_at
          ) VALUES (?, ?, ?, ?, ?, 'CANCELLED_ORDER_ITEM', ?, ?, ?, ?, ?, ?, ?, ?, ?, 'CANCELLED_AFTER_PREP', ?, ?, ?, ?, ?)
          ON CONFLICT(company_id, idempotency_key) DO NOTHING;
          ''',
          [
            IdGenerator.newUuidV7(),
            companyId,
            order.branchId,
            order.warehouseId,
            wasteNumber,
            order.id,
            item.id,
            item.productId,
            item.variantId,
            item.unitId,
            item.productNameArSnapshot,
            item.conversionFactorScaled,
            item.quantityScaled,
            item.estimatedLineFoodCostMinor,
            cancellationReason,
            accessContext.actorUserId,
            accessContext.actorUserId,
            'waste_cancel_${item.id}',
            timestamp,
          ],
        );
      }
    }

    await _db.customStatement(
      '''
      UPDATE restaurant_order_items
      SET kitchen_status = 'CANCELLED',
          ingredients_deducted = CASE WHEN ? = 1 THEN 1 ELSE 0 END,
          cancelled_at = ?,
          cancelled_by_user_id = ?,
          cancellation_reason = ?,
          was_wasted_on_cancel = ?,
          updated_at = ?
      WHERE company_id = ? AND id = ?;
      ''',
      [
        effectiveWasWasted ? 1 : 0,
        timestamp,
        accessContext.actorUserId,
        cancellationReason,
        effectiveWasWasted ? 1 : 0,
        timestamp,
        companyId,
        item.id,
      ],
    );

    await _insertAuditLogInTx(
      companyId: companyId,
      branchId: order.branchId,
      actorUserId: accessContext.actorUserId,
      actionKey: 'RESTAURANT_ORDER_ITEM_CANCELLED',
      entityType: 'RESTAURANT_ORDER_ITEM',
      entityId: item.id,
      details: {
        'orderId': order.id,
        'orderNumber': order.orderNumber,
        'productNameAr': item.productNameArSnapshot,
        'reason': cancellationReason,
        'wasPreparedAndWasted': effectiveWasWasted,
      },
      timestamp: timestamp,
    );
  }

  // ===========================================================================
  // 8. STANDALONE KITCHEN WASTE RECORDING
  // ===========================================================================

  @override
  Future<Either<Failure, KitchenWasteRecordEntity>> recordKitchenWaste({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String warehouseId,
    required String wasteType,
    required String productId,
    required String variantId,
    required String unitId,
    required int conversionFactorScaled,
    required int quantityScaled,
    required String reasonCode,
    String? reasonNote,
    required String idempotencyKey,
  }) async {
    final perm = _checkOperatePermission(
      context: accessContext,
      companyId: companyId,
      branchId: branchId,
    );
    if (perm.isLeft()) {
      return perm.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    if (quantityScaled <= 0 ||
        !UnitConversionCalculator.isValidConversionFactor(
          conversionFactorScaled: conversionFactorScaled,
          baseUnitAllowsDecimals: true,
        )) {
      return const Left(
        ValidationFailure(
          code: 'ERR_INVALID_WASTE_QTY',
          messageAr: 'كمية الهدر ومعامل التحويل يجب أن تكون أكبر من الصفر.',
          messageEn: 'Waste quantity and conversion factor must be greater than zero.',
        ),
      );
    }
    if (reasonCode.trim().isEmpty || idempotencyKey.trim().isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_WASTE_REASON_REQUIRED',
          messageAr: 'رمز سبب الهدر ومفتاح عدم التكرار مطلوبان.',
          messageEn: 'Waste reason code and idempotencyKey are required.',
        ),
      );
    }

    try {
      final existing = await _db.customSelect(
        'SELECT * FROM kitchen_waste_records WHERE company_id = ? AND idempotency_key = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(idempotencyKey.trim()),
        ],
      ).get();
      if (existing.isNotEmpty) {
        return Right(_mapWasteRow(existing.first));
      }

      late KitchenWasteRecordEntity createdWaste;
      final now = DateTime.now().millisecondsSinceEpoch;

      await _db.transaction(() async {
        final txExisting = await _db.customSelect(
          'SELECT * FROM kitchen_waste_records WHERE company_id = ? AND idempotency_key = ? LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(idempotencyKey.trim()),
          ],
        ).get();
        if (txExisting.isNotEmpty) {
          createdWaste = _mapWasteRow(txExisting.first);
          return;
        }

        final prodRows = await _db.customSelect(
          '''
          SELECT p.name_ar, v.purchase_price_minor
          FROM products p
          INNER JOIN product_variants v ON v.company_id = p.company_id AND v.product_id = p.id
          INNER JOIN units_of_measure u ON u.company_id = p.company_id AND u.id = ?
          INNER JOIN warehouses w ON w.company_id = p.company_id AND w.branch_id = ? AND w.id = ? AND w.is_active = 1 AND w.deleted_at IS NULL
          WHERE p.company_id = ? AND p.id = ? AND v.id = ? AND p.deleted_at IS NULL
          LIMIT 1;
          ''',
          variables: [
            Variable.withString(unitId),
            Variable.withString(branchId),
            Variable.withString(warehouseId),
            Variable.withString(companyId),
            Variable.withString(productId),
            Variable.withString(variantId),
          ],
        ).get();

        if (prodRows.isEmpty) {
          throw const _RestaurantTxException(
            ValidationFailure(
              code: 'ERR_WASTE_PRODUCT_NOT_FOUND',
              messageAr: 'الصنف أو المكون أو المستودع المحدد غير صالح.',
              messageEn: 'Product, variant, unit, or branch warehouse not found.',
            ),
          );
        }

        final productNameAr = prodRows.first.read<String>('name_ar');
        final fallbackCost = prodRows.first.read<int>('purchase_price_minor');
        final unitCostMinor = await _calculateEstimatedUnitFoodCostInTx(
          companyId: companyId,
          variantId: variantId,
          warehouseId: warehouseId,
          fallbackPurchasePriceMinor: fallbackCost,
        );

        final baseQtyScaled = UnitConversionCalculator.toBaseQuantityScaled(
          enteredQuantityScaled: quantityScaled,
          conversionFactorScaled: conversionFactorScaled,
        );
        final totalCostMinor =
            ((baseQtyScaled * unitCostMinor) / AppConstants.quantityScaleFactor)
                .round();

        final wasteId = IdGenerator.newUuidV7();
        final wasteNumber = await _nextSequenceNumberInTx(
          companyId: companyId,
          branchId: branchId,
          docType: 'WASTE',
          prefix: 'WST',
          timestamp: now,
        );

        // Deduct from inventory using shared IInventoryRepository
        final moveRes = await _inventoryRepository.recordStockMovement(
          accessContext: accessContext,
          companyId: companyId,
          branchId: branchId,
          warehouseId: warehouseId,
          productId: productId,
          variantId: variantId,
          unitId: unitId,
          movementType: StockMovementType.kitchenWaste,
          conversionFactorScaled: conversionFactorScaled,
          enteredQuantityScaled: quantityScaled,
          unitCostMinor: unitCostMinor,
          referenceType: 'KITCHEN_WASTE',
          referenceId: wasteId,
          idempotencyKey: '${idempotencyKey.trim()}_move',
          reasonNote: 'هدر مطبخ رقم $wasteNumber ($reasonCode) - ${reasonNote ?? ''}',
        );
        moveRes.fold(
          (failure) => throw _RestaurantTxException(failure),
          (_) {},
        );

        await _db.customStatement(
          '''
          INSERT INTO kitchen_waste_records (
            id, company_id, branch_id, warehouse_id, waste_number,
            waste_type, order_id, order_item_id,
            product_id, variant_id, unit_id, product_name_ar_snapshot,
            conversion_factor_scaled, quantity_scaled, total_cost_minor,
            reason_code, reason_note, recorded_by_user_id, authorized_by_user_id,
            idempotency_key, created_at
          ) VALUES (?, ?, ?, ?, ?, ?, NULL, NULL, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
          ''',
          [
            wasteId,
            companyId,
            branchId,
            warehouseId,
            wasteNumber,
            wasteType,
            productId,
            variantId,
            unitId,
            productNameAr,
            conversionFactorScaled,
            quantityScaled,
            totalCostMinor,
            reasonCode,
            reasonNote,
            accessContext.actorUserId,
            accessContext.actorUserId,
            idempotencyKey.trim(),
            now,
          ],
        );

        await _insertAuditLogInTx(
          companyId: companyId,
          branchId: branchId,
          actorUserId: accessContext.actorUserId,
          actionKey: 'KITCHEN_WASTE_RECORDED',
          entityType: 'KITCHEN_WASTE',
          entityId: wasteId,
          details: {
            'wasteNumber': wasteNumber,
            'productNameAr': productNameAr,
            'quantityScaled': quantityScaled,
            'totalCostMinor': totalCostMinor,
            'reasonCode': reasonCode,
          },
          timestamp: now,
        );

        final createdRow = await _db.customSelect(
          'SELECT * FROM kitchen_waste_records WHERE company_id = ? AND id = ? LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(wasteId),
          ],
        ).getSingle();
        createdWaste = _mapWasteRow(createdRow);
      });

      return Right(createdWaste);
    } on _RestaurantTxException catch (e) {
      return Left(e.failure);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_RECORD_KITCHEN_WASTE',
          messageAr: 'تعذر تسجيل هدر المطبخ.',
          messageEn: 'Failed to record kitchen waste: $e',
        ),
      );
    }
  }

  KitchenWasteRecordEntity _mapWasteRow(QueryRow r) {
    return KitchenWasteRecordEntity(
      id: r.read<String>('id'),
      companyId: r.read<String>('company_id'),
      branchId: r.read<String>('branch_id'),
      warehouseId: r.read<String>('warehouse_id'),
      wasteNumber: r.read<String>('waste_number'),
      wasteType: r.read<String>('waste_type'),
      orderId: r.readNullable<String>('order_id'),
      orderItemId: r.readNullable<String>('order_item_id'),
      productId: r.read<String>('product_id'),
      variantId: r.read<String>('variant_id'),
      unitId: r.read<String>('unit_id'),
      productNameArSnapshot: r.read<String>('product_name_ar_snapshot'),
      conversionFactorScaled: r.read<int>('conversion_factor_scaled'),
      quantityScaled: r.read<int>('quantity_scaled'),
      totalCostMinor: r.read<int>('total_cost_minor'),
      reasonCode: r.read<String>('reason_code'),
      reasonNote: r.readNullable<String>('reason_note'),
      recordedByUserId: r.read<String>('recorded_by_user_id'),
      authorizedByUserId: r.readNullable<String>('authorized_by_user_id'),
      idempotencyKey: r.read<String>('idempotency_key'),
      createdAt: r.read<int>('created_at'),
    );
  }

  // ===========================================================================
  // 9. RESTAURANT-SPECIFIC REPORTS
  // ===========================================================================

  @override
  Future<Either<Failure, RestaurantOperationalReportEntity>>
      getRestaurantReport({
    required AccessContext accessContext,
    required String companyId,
    String? branchId,
    int? fromEpochMs,
    int? toEpochMs,
  }) async {
    if (!accessContext.isActorActive) {
      return const Left(
        AuthorizationFailure(requiredPermission: 'user.active'),
      );
    }
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }
    final canViewReport =
        accessContext.hasPermission(PermissionKeys.reportsView) ||
            accessContext.hasPermission(PermissionKeys.restaurantOperate) ||
            accessContext.hasPermission(PermissionKeys.posOperate);
    if (!canViewReport) {
      return const Left(
        AuthorizationFailure(
          requiredPermission: PermissionKeys.reportsView,
        ),
      );
    }
    if (branchId != null &&
        branchId.isNotEmpty &&
        !accessContext.canAccessBranch(branchId)) {
      return const Left(TenantIsolationFailure());
    }
    if ((branchId == null || branchId.isEmpty) &&
        !accessContext.isOwner &&
        accessContext.permittedBranchIds.isEmpty) {
      return const Left(TenantIsolationFailure());
    }

    try {
      void appendBranchScope(
        StringBuffer buf,
        List<Variable<Object>> vList,
        String colName,
      ) {
        if (branchId != null && branchId.isNotEmpty) {
          buf.write(' AND $colName = ?');
          vList.add(Variable.withString(branchId));
        } else if (!accessContext.isOwner) {
          final branches = accessContext.permittedBranchIds.toList();
          final placeholders = List.filled(branches.length, '?').join(', ');
          buf.write(' AND $colName IN ($placeholders)');
          for (final b in branches) {
            vList.add(Variable.withString(b));
          }
        }
      }

      final vars = <Variable<Object>>[Variable.withString(companyId)];
      final filter = StringBuffer('WHERE company_id = ?');
      appendBranchScope(filter, vars, 'branch_id');

      if (fromEpochMs != null) {
        filter.write(' AND opened_at >= ?');
        vars.add(Variable.withInt(fromEpochMs));
      }
      if (toEpochMs != null) {
        filter.write(' AND opened_at <= ?');
        vars.add(Variable.withInt(toEpochMs));
      }

      final orderAgg = await _db.customSelect(
        '''
        SELECT
          COUNT(*) AS total_orders,
          SUM(CASE WHEN status = 'COMPLETED' THEN 1 ELSE 0 END) AS completed_orders,
          SUM(CASE WHEN status IN ('OPEN', 'IN_KITCHEN', 'READY', 'SERVED', 'PARTIALLY_PAID') THEN 1 ELSE 0 END) AS active_orders,
          SUM(CASE WHEN status = 'CANCELLED' THEN 1 ELSE 0 END) AS cancelled_orders,
          SUM(CASE WHEN status = 'MERGED' THEN 1 ELSE 0 END) AS merged_orders,
          SUM(CASE WHEN order_type = 'DINE_IN' AND status != 'CANCELLED' AND status != 'MERGED' THEN 1 ELSE 0 END) AS dine_in_orders,
          SUM(CASE WHEN order_type = 'TAKEAWAY' AND status != 'CANCELLED' AND status != 'MERGED' THEN 1 ELSE 0 END) AS takeaway_orders,
          SUM(CASE WHEN order_type = 'DELIVERY' AND status != 'CANCELLED' AND status != 'MERGED' THEN 1 ELSE 0 END) AS delivery_orders,
          COALESCE(SUM(CASE WHEN status IN ('COMPLETED', 'PARTIALLY_PAID') THEN subtotal_minor + modifiers_total_minor ELSE 0 END), 0) AS gross_sales_minor,
          COALESCE(SUM(CASE WHEN status IN ('COMPLETED', 'PARTIALLY_PAID') THEN net_total_minor ELSE 0 END), 0) AS net_sales_minor,
          COALESCE(SUM(paid_amount_minor), 0) AS collected_cash_minor,
          COALESCE(SUM(CASE WHEN status IN ('COMPLETED', 'PARTIALLY_PAID') THEN estimated_food_cost_minor ELSE 0 END), 0) AS recipe_food_cost_minor
        FROM restaurant_orders
        $filter;
        ''',
        variables: vars,
      ).getSingle();

      // Kitchen preparation status counts
      final kdsVars = <Variable<Object>>[Variable.withString(companyId)];
      final kdsFilter = StringBuffer('WHERE i.company_id = ?');
      appendBranchScope(kdsFilter, kdsVars, 'o.branch_id');
      if (fromEpochMs != null) {
        kdsFilter.write(' AND o.opened_at >= ?');
        kdsVars.add(Variable.withInt(fromEpochMs));
      }
      if (toEpochMs != null) {
        kdsFilter.write(' AND o.opened_at <= ?');
        kdsVars.add(Variable.withInt(toEpochMs));
      }

      final kdsAgg = await _db.customSelect(
        '''
        SELECT
          COALESCE(SUM(CASE WHEN i.kitchen_status IN ('PENDING', 'SENT_TO_KITCHEN') THEN 1 ELSE 0 END), 0) AS pending_cnt,
          COALESCE(SUM(CASE WHEN i.kitchen_status = 'PREPARING' THEN 1 ELSE 0 END), 0) AS preparing_cnt,
          COALESCE(SUM(CASE WHEN i.kitchen_status = 'READY' THEN 1 ELSE 0 END), 0) AS ready_cnt,
          COALESCE(SUM(CASE WHEN i.kitchen_status = 'SERVED' THEN 1 ELSE 0 END), 0) AS served_cnt
        FROM restaurant_order_items i
        INNER JOIN restaurant_orders o ON o.company_id = i.company_id AND o.id = i.order_id
        $kdsFilter;
        ''',
        variables: kdsVars,
      ).getSingle();

      // Top menu items
      final topItemsRows = await _db.customSelect(
        '''
        SELECT
          i.product_id,
          i.variant_id,
          i.product_name_ar_snapshot AS item_name_ar,
          COALESCE(SUM(i.quantity_scaled), 0) AS qty_sold_scaled,
          COALESCE(SUM(i.line_net_minor), 0) AS net_revenue_minor,
          COALESCE(SUM(i.estimated_line_food_cost_minor), 0) AS est_food_cost_minor
        FROM restaurant_order_items i
        INNER JOIN restaurant_orders o ON o.company_id = i.company_id AND o.id = i.order_id
        $kdsFilter
          AND i.kitchen_status != 'CANCELLED'
          AND o.status NOT IN ('CANCELLED', 'MERGED')
        GROUP BY i.product_id, i.variant_id, i.product_name_ar_snapshot
        ORDER BY net_revenue_minor DESC
        LIMIT 15;
        ''',
        variables: kdsVars,
      ).get();

      final topMenuItems = topItemsRows
          .map(
            (r) => TopRestaurantMenuItemStat(
              productId: r.read<String>('product_id'),
              variantId: r.read<String>('variant_id'),
              itemNameAr: r.read<String>('item_name_ar'),
              quantitySoldScaled: r.read<int>('qty_sold_scaled'),
              netRevenueMinor: r.read<int>('net_revenue_minor'),
              estimatedFoodCostMinor: r.read<int>('est_food_cost_minor'),
            ),
          )
          .toList();

      // Kitchen waste records
      final wasteVars = <Variable<Object>>[Variable.withString(companyId)];
      final wasteFilter = StringBuffer('WHERE company_id = ?');
      appendBranchScope(wasteFilter, wasteVars, 'branch_id');
      if (fromEpochMs != null) {
        wasteFilter.write(' AND created_at >= ?');
        wasteVars.add(Variable.withInt(fromEpochMs));
      }
      if (toEpochMs != null) {
        wasteFilter.write(' AND created_at <= ?');
        wasteVars.add(Variable.withInt(toEpochMs));
      }

      final wasteCostRow = await _db.customSelect(
        '''
        SELECT COALESCE(SUM(total_cost_minor), 0) AS total_waste_cost_minor
        FROM kitchen_waste_records
        $wasteFilter;
        ''',
        variables: wasteVars,
      ).getSingle();

      final recentWasteRows = await _db.customSelect(
        '''
        SELECT * FROM kitchen_waste_records
        $wasteFilter
        ORDER BY created_at DESC
        LIMIT 30;
        ''',
        variables: wasteVars,
      ).get();

      final netSalesMinor = orderAgg.read<int>('net_sales_minor');
      final recipeCostMinor = orderAgg.read<int>('recipe_food_cost_minor');
      final wasteCostMinor = wasteCostRow.read<int>('total_waste_cost_minor');
      final totalFoodAndWasteMinor = recipeCostMinor + wasteCostMinor;
      final estProfitMinor = netSalesMinor - totalFoodAndWasteMinor;

      final theoreticalPct = netSalesMinor <= 0
          ? 0.0
          : (recipeCostMinor / netSalesMinor) * 100.0;
      final actualPct = netSalesMinor <= 0
          ? 0.0
          : (totalFoodAndWasteMinor / netSalesMinor) * 100.0;

      return Right(
        RestaurantOperationalReportEntity(
          companyId: companyId,
          branchId: branchId,
          totalOrdersCount: orderAgg.read<int>('total_orders'),
          completedOrdersCount: orderAgg.readNullable<int>('completed_orders') ?? 0,
          activeOpenOrdersCount: orderAgg.readNullable<int>('active_orders') ?? 0,
          cancelledOrdersCount: orderAgg.readNullable<int>('cancelled_orders') ?? 0,
          mergedOrdersCount: orderAgg.readNullable<int>('merged_orders') ?? 0,
          dineInOrdersCount: orderAgg.readNullable<int>('dine_in_orders') ?? 0,
          takeawayOrdersCount: orderAgg.readNullable<int>('takeaway_orders') ?? 0,
          deliveryOrdersCount: orderAgg.readNullable<int>('delivery_orders') ?? 0,
          grossRestaurantSalesMinor: orderAgg.read<int>('gross_sales_minor'),
          netRestaurantSalesMinor: netSalesMinor,
          totalCollectedCashMinor: orderAgg.read<int>('collected_cash_minor'),
          theoreticalRecipeFoodCostMinor: recipeCostMinor,
          recordedKitchenWasteCostMinor: wasteCostMinor,
          totalKitchenFoodAndWasteCostMinor: totalFoodAndWasteMinor,
          estimatedKitchenGrossProfitMinor: estProfitMinor,
          theoreticalFoodCostPercent: theoreticalPct,
          actualFoodAndWasteCostPercent: actualPct,
          pendingKitchenItemsCount: kdsAgg.read<int>('pending_cnt'),
          preparingKitchenItemsCount: kdsAgg.read<int>('preparing_cnt'),
          readyKitchenItemsCount: kdsAgg.read<int>('ready_cnt'),
          servedKitchenItemsCount: kdsAgg.read<int>('served_cnt'),
          topMenuItems: topMenuItems,
          recentWasteRecords: recentWasteRows.map(_mapWasteRow).toList(),
        ),
      );
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_RESTAURANT_REPORT_QUERY',
          messageAr: 'تعذر تجميع تقارير المطعم وتكلفة الأغذية والهدر.',
          messageEn: 'Failed to generate restaurant operational report: $e',
        ),
      );
    }
  }

  // ===========================================================================
  // INTERNAL HELPERS
  // ===========================================================================

  ({int grossMinor, int taxMinor, int netMinor}) _computeLineTotals({
    required int quantityScaled,
    required int unitPriceMinor,
    required int modifiersUnitPriceMinor,
    required int lineDiscountMinor,
    required int taxRateBps,
    required bool isTaxInclusive,
  }) {
    final effectiveUnitMinor = unitPriceMinor + modifiersUnitPriceMinor;
    final grossMinor = ((effectiveUnitMinor * quantityScaled) /
            AppConstants.quantityScaleFactor)
        .round();
    final discountedMinor =
        (grossMinor - lineDiscountMinor).clamp(0, grossMinor);

    if (taxRateBps <= 0) {
      return (grossMinor: grossMinor, taxMinor: 0, netMinor: discountedMinor);
    }

    if (isTaxInclusive) {
      final netExclTax =
          ((discountedMinor * 10000) / (10000 + taxRateBps)).round();
      final taxMinor = discountedMinor - netExclTax;
      return (
        grossMinor: grossMinor,
        taxMinor: taxMinor,
        netMinor: discountedMinor,
      );
    } else {
      final taxMinor = ((discountedMinor * taxRateBps) / 10000).round();
      return (
        grossMinor: grossMinor,
        taxMinor: taxMinor,
        netMinor: discountedMinor + taxMinor,
      );
    }
  }

  Future<void> _recalculateOrderHeaderTotalsInTx({
    required String companyId,
    required String orderId,
    required int timestamp,
  }) async {
    final agg = await _db.customSelect(
      '''
      SELECT
        COALESCE(SUM((unit_price_minor * quantity_scaled) / 10000), 0) AS subtotal_minor,
        COALESCE(SUM((modifiers_unit_price_minor * quantity_scaled) / 10000), 0) AS modifiers_minor,
        COALESCE(SUM(line_discount_minor), 0) AS line_discounts_minor,
        COALESCE(SUM(line_tax_minor), 0) AS tax_minor,
        COALESCE(SUM(line_net_minor), 0) AS net_minor,
        COALESCE(SUM(estimated_line_food_cost_minor), 0) AS food_cost_minor
      FROM restaurant_order_items
      WHERE company_id = ? AND order_id = ? AND kitchen_status != 'CANCELLED';
      ''',
      variables: [
        Variable.withString(companyId),
        Variable.withString(orderId),
      ],
    ).getSingle();

    final splitExtraAgg = await _db.customSelect(
      '''
      SELECT
        COALESCE(SUM(si.invoice_discount_minor), 0) AS extra_split_discounts_minor
      FROM restaurant_bill_splits rbs
      INNER JOIN sales_invoices si
        ON si.company_id = rbs.company_id AND si.id = rbs.sales_invoice_id
      WHERE rbs.company_id = ? AND rbs.order_id = ?;
      ''',
      variables: [
        Variable.withString(companyId),
        Variable.withString(orderId),
      ],
    ).getSingle();

    final lineDiscountsMinor = agg.read<int>('line_discounts_minor');
    final extraSplitDiscountsMinor =
        splitExtraAgg.read<int>('extra_split_discounts_minor');
    final lineNetMinor = agg.read<int>('net_minor');
    final effectiveNetMinor =
        (lineNetMinor - extraSplitDiscountsMinor).clamp(0, lineNetMinor);

    await _db.customStatement(
      '''
      UPDATE restaurant_orders
      SET subtotal_minor = ?,
          modifiers_total_minor = ?,
          discount_minor = ?,
          tax_total_minor = ?,
          net_total_minor = ?,
          estimated_food_cost_minor = ?,
          updated_at = ?,
          sync_version = sync_version + 1
      WHERE company_id = ? AND id = ?;
      ''',
      [
        agg.read<int>('subtotal_minor'),
        agg.read<int>('modifiers_minor'),
        lineDiscountsMinor + extraSplitDiscountsMinor,
        agg.read<int>('tax_minor'),
        effectiveNetMinor,
        agg.read<int>('food_cost_minor'),
        timestamp,
        companyId,
        orderId,
      ],
    );
  }

  Future<void> _syncOrderKitchenStatusInTx({
    required String companyId,
    required String orderId,
    required int timestamp,
    String? actorUserId,
    String? cancellationReason,
  }) async {
    final orderRow = await _db.customSelect(
      'SELECT status, table_id, paid_amount_minor FROM restaurant_orders WHERE company_id = ? AND id = ? LIMIT 1;',
      variables: [
        Variable.withString(companyId),
        Variable.withString(orderId),
      ],
    ).getSingle();

    final currentStatus =
        RestaurantOrderStatus.fromCode(orderRow.read<String>('status'));
    final tableId = orderRow.readNullable<String>('table_id');
    final paidAmountMinor = orderRow.read<int>('paid_amount_minor');

    if (currentStatus == RestaurantOrderStatus.completed ||
        currentStatus == RestaurantOrderStatus.cancelled ||
        currentStatus == RestaurantOrderStatus.merged) {
      return;
    }

    if (currentStatus == RestaurantOrderStatus.partiallyPaid) {
      final unbilledCheck = await _db.customSelect(
        '''
        SELECT COUNT(*) AS cnt
        FROM restaurant_order_items
        WHERE company_id = ? AND order_id = ?
          AND kitchen_status != 'CANCELLED'
          AND quantity_scaled > billed_quantity_scaled;
        ''',
        variables: [
          Variable.withString(companyId),
          Variable.withString(orderId),
        ],
      ).getSingle();

      if (unbilledCheck.read<int>('cnt') == 0) {
        await _db.customStatement(
          '''
          UPDATE restaurant_orders
          SET status = 'COMPLETED',
              completed_at = COALESCE(completed_at, ?),
              updated_at = ?,
              sync_version = sync_version + 1
          WHERE company_id = ? AND id = ?;
          ''',
          [timestamp, timestamp, companyId, orderId],
        );
        if (tableId != null) {
          await _db.customStatement(
            '''
            UPDATE dining_tables
            SET status = 'AVAILABLE', active_order_id = NULL, updated_at = ?, sync_version = sync_version + 1
            WHERE company_id = ? AND id = ? AND active_order_id = ?;
            ''',
            [timestamp, companyId, tableId, orderId],
          );
        }
      }
      return;
    }

    final itemRows = await _db.customSelect(
      '''
      SELECT kitchen_status FROM restaurant_order_items
      WHERE company_id = ? AND order_id = ? AND kitchen_status != 'CANCELLED';
      ''',
      variables: [
        Variable.withString(companyId),
        Variable.withString(orderId),
      ],
    ).get();

    if (itemRows.isEmpty) {
      final allItemCountRow = await _db.customSelect(
        'SELECT COUNT(*) AS total_cnt FROM restaurant_order_items WHERE company_id = ? AND order_id = ?;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(orderId),
        ],
      ).getSingle();
      if (allItemCountRow.read<int>('total_cnt') > 0 && paidAmountMinor == 0) {
        await _db.customStatement(
          '''
          UPDATE restaurant_orders
          SET status = 'CANCELLED',
              cancelled_by_user_id = COALESCE(cancelled_by_user_id, ?),
              cancellation_reason = COALESCE(cancellation_reason, ?),
              cancelled_at = COALESCE(cancelled_at, ?),
              subtotal_minor = 0,
              modifiers_total_minor = 0,
              discount_minor = 0,
              tax_total_minor = 0,
              net_total_minor = 0,
              estimated_food_cost_minor = 0,
              updated_at = ?,
              sync_version = sync_version + 1
          WHERE company_id = ? AND id = ?;
          ''',
          [
            actorUserId,
            cancellationReason ?? 'إلغاء جميع أصناف الطلب',
            timestamp,
            timestamp,
            companyId,
            orderId,
          ],
        );
        if (tableId != null) {
          await _db.customStatement(
            '''
            UPDATE dining_tables
            SET status = 'AVAILABLE', active_order_id = NULL, updated_at = ?, sync_version = sync_version + 1
            WHERE company_id = ? AND id = ? AND active_order_id = ?;
            ''',
            [timestamp, companyId, tableId, orderId],
          );
        }
      }
      return;
    }

    final statuses = itemRows
        .map((r) => KitchenPrepStatus.fromCode(r.read<String>('kitchen_status')))
        .toList();

    String nextStatus = RestaurantOrderStatus.open.code;
    if (statuses.every((s) => s == KitchenPrepStatus.served)) {
      nextStatus = RestaurantOrderStatus.served.code;
    } else if (statuses.every(
      (s) => s == KitchenPrepStatus.ready || s == KitchenPrepStatus.served,
    )) {
      nextStatus = RestaurantOrderStatus.ready.code;
    } else if (statuses.any(
      (s) =>
          s == KitchenPrepStatus.sentToKitchen ||
          s == KitchenPrepStatus.preparing ||
          s == KitchenPrepStatus.ready,
    )) {
      nextStatus = RestaurantOrderStatus.inKitchen.code;
    }

    await _db.customStatement(
      '''
      UPDATE restaurant_orders
      SET status = ?, updated_at = ?, sync_version = sync_version + 1
      WHERE company_id = ? AND id = ?;
      ''',
      [nextStatus, timestamp, companyId, orderId],
    );
  }

  Future<String> _nextSequenceNumberInTx({
    required String companyId,
    required String branchId,
    required String docType,
    required String prefix,
    required int timestamp,
  }) async {
    final rows = await _db.customSelect(
      '''
      SELECT id, last_number FROM branch_invoice_sequences
      WHERE company_id = ? AND branch_id = ? AND doc_type = ?
      LIMIT 1;
      ''',
      variables: [
        Variable.withString(companyId),
        Variable.withString(branchId),
        Variable.withString(docType),
      ],
    ).get();

    final int nextNum;
    if (rows.isEmpty) {
      nextNum = 1;
      await _db.customStatement(
        '''
        INSERT INTO branch_invoice_sequences (
          id, company_id, branch_id, doc_type, last_number, updated_at
        ) VALUES (?, ?, ?, ?, 1, ?);
        ''',
        [IdGenerator.newUuidV7(), companyId, branchId, docType, timestamp],
      );
    } else {
      nextNum = rows.first.read<int>('last_number') + 1;
      await _db.customStatement(
        '''
        UPDATE branch_invoice_sequences
        SET last_number = ?, updated_at = ?
        WHERE company_id = ? AND branch_id = ? AND doc_type = ?;
        ''',
        [nextNum, timestamp, companyId, branchId, docType],
      );
    }

    return '$prefix-${nextNum.toString().padLeft(5, '0')}';
  }

  Future<void> _recordRestaurantCashMovementInTx({
    required String companyId,
    required String branchId,
    required String salesInvoiceId,
    required int amountMinor,
    required String currencyCode,
    required String cashierUserId,
    required String idempotencyKey,
    required String notes,
    required int timestamp,
  }) async {
    final shiftRows = await _db.customSelect(
      '''
      SELECT id FROM cash_shifts
      WHERE company_id = ? AND branch_id = ? AND status = 'OPEN'
      ORDER BY opened_at DESC LIMIT 1;
      ''',
      variables: [
        Variable.withString(companyId),
        Variable.withString(branchId),
      ],
    ).get();

    final activeShiftId =
        shiftRows.isEmpty ? null : shiftRows.first.read<String>('id');

    await _db.customStatement(
      '''
      INSERT INTO cash_movements (
        id, company_id, branch_id, shift_id, invoice_id,
        source_type, source_id, movement_type, amount_minor,
        currency_code, cashier_user_id, idempotency_key, notes, created_at
      ) VALUES (?, ?, ?, ?, ?, 'POS_INVOICE', ?, 'CASH_SALE_IN', ?, ?, ?, ?, ?, ?)
      ON CONFLICT(company_id, idempotency_key) DO NOTHING;
      ''',
      [
        IdGenerator.newUuidV7(),
        companyId,
        branchId,
        activeShiftId,
        salesInvoiceId,
        salesInvoiceId,
        amountMinor,
        currencyCode,
        cashierUserId,
        idempotencyKey,
        notes,
        timestamp,
      ],
    );

    if (activeShiftId != null) {
      await _db.customStatement(
        '''
        UPDATE cash_shifts
        SET expected_cash_minor = expected_cash_minor + ?,
            updated_at = ?
        WHERE company_id = ? AND id = ? AND status = 'OPEN';
        ''',
        [amountMinor, timestamp, companyId, activeShiftId],
      );
    }
  }

  Future<void> _insertAuditLogInTx({
    required String companyId,
    required String? branchId,
    required String actorUserId,
    required String actionKey,
    required String entityType,
    required String entityId,
    required Map<String, dynamic> details,
    required int timestamp,
  }) async {
    await _db.customStatement(
      '''
      INSERT INTO audit_logs (
        id, company_id, branch_id, actor_user_id,
        action_key, entity_type, entity_id, details_json, created_at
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
