import 'package:drift/drift.dart';

import 'package:rawaj/core/config/app_constants.dart';
import 'package:rawaj/core/database/app_database.dart';
import 'package:rawaj/core/security/permission_guard.dart';
import 'package:rawaj/features/catalog_and_products/domain/entities/catalog_entities.dart';
import 'package:rawaj/features/inventory/domain/entities/inventory_entities.dart';
import 'package:rawaj/features/inventory/domain/repositories/i_inventory_repository.dart';
import 'package:rawaj/features/restaurant_and_cafe/domain/entities/restaurant_entities.dart';

/// Thrown when a stock movement for a recipe ingredient is refused by the
/// inventory ledger. Callers convert it into their own transaction failure.
class RecipeDeductionFailure implements Exception {
  final Object failure;
  const RecipeDeductionFailure(this.failure);
}

/// One ingredient stock movement recorded for a sale line, used to restore
/// exactly what was taken when that line is returned or its invoice is voided.
class SaleIngredientMovement {
  final String productId;
  final String variantId;
  final String unitId;
  final int conversionFactorScaled;
  final int enteredQuantityScaled;
  final int unitCostMinor;

  const SaleIngredientMovement({
    required this.productId,
    required this.variantId,
    required this.unitId,
    required this.conversionFactorScaled,
    required this.enteredQuantityScaled,
    required this.unitCostMinor,
  });
}

/// Single place where a product variant's recipe (توليفة) is turned into real
/// stock movements.
///
/// Both the restaurant KDS flow and the POS sale flow call this service, so a
/// recipe is expanded, costed, deducted and restored by exactly one
/// implementation. Every movement carries a deterministic idempotency key
/// derived from the document that caused it, which is what makes retries,
/// duplicate taps and re-fired orders safe: the inventory ledger returns the
/// existing movement instead of applying the quantity twice.
abstract final class RecipeDeductionService {
  /// Active recipe header for [variantId], or null when the variant has none.
  static Future<({String id, int yieldQuantityScaled})?> findActiveRecipe({
    required AppDatabase db,
    required String companyId,
    required String variantId,
  }) async {
    final rows = await db.customSelect(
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
    if (rows.isEmpty) return null;
    return (
      id: rows.first.read<String>('id'),
      yieldQuantityScaled: rows.first.read<int>('yield_quantity_scaled'),
    );
  }

  /// Loads the ingredients of [recipeId] with their weighted-average unit cost
  /// resolved from [warehouseId] (falling back to any warehouse, then to the
  /// variant purchase price).
  static Future<List<RecipeIngredientEntity>> loadIngredients({
    required AppDatabase db,
    required String companyId,
    required String recipeId,
    String? warehouseId,
  }) async {
    final rows = await db.customSelect(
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
      final avgCostMinor = await resolveVariantBaseUnitCostMinor(
        db: db,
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

  /// Weighted-average cost of one base unit of [variantId] in [warehouseId].
  static Future<int> resolveVariantBaseUnitCostMinor({
    required AppDatabase db,
    required String companyId,
    required String variantId,
    String? warehouseId,
    required int fallbackCostMinor,
  }) async {
    if (warehouseId != null && warehouseId.isNotEmpty) {
      final sbRows = await db.customSelect(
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

    final anySbRows = await db.customSelect(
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

  /// Expands the recipe of [variantId] and deducts every ingredient from
  /// [warehouseId] for [soldQuantityBaseScaled] base units of the finished item.
  ///
  /// Returns `false` when the variant has no active recipe, which tells the
  /// caller to fall back to deducting the item itself exactly as before.
  /// Returns `true` when the recipe was expanded and its movements recorded.
  ///
  /// [idempotencyKeyPrefix] must be stable for the document that owns the
  /// deduction (a sale line, an order item). Each ingredient movement key is
  /// `<prefix>_ing_<ingredientVariantId>`.
  static Future<bool> deductForSoldQuantity({
    required AppDatabase db,
    required IInventoryRepository inventoryRepository,
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String warehouseId,
    required String variantId,
    required int soldQuantityBaseScaled,
    required StockMovementType movementType,
    required String referenceType,
    required String referenceId,
    required String idempotencyKeyPrefix,
    required String reasonNote,
  }) async {
    final recipe = await findActiveRecipe(
      db: db,
      companyId: companyId,
      variantId: variantId,
    );
    if (recipe == null) return false;
    if (soldQuantityBaseScaled <= 0) return true;

    final ingredients = await loadIngredients(
      db: db,
      companyId: companyId,
      recipeId: recipe.id,
      warehouseId: warehouseId,
    );

    final yieldScaled = recipe.yieldQuantityScaled <= 0
        ? AppConstants.quantityScaleFactor
        : recipe.yieldQuantityScaled;

    for (final ing in ingredients) {
      final grossPerBatchScaled = ing.grossRecipeUnitQuantityScaled;
      final totalIngUnitQtyScaled =
          ((grossPerBatchScaled * soldQuantityBaseScaled) / yieldScaled).round();

      final baseQtyToDeduct = UnitConversionCalculator.toBaseQuantityScaled(
        enteredQuantityScaled: totalIngUnitQtyScaled,
        conversionFactorScaled: ing.conversionFactorScaled,
      );
      if (totalIngUnitQtyScaled <= 0 || baseQtyToDeduct <= 0) continue;

      final moveRes = await inventoryRepository.recordStockMovement(
        accessContext: accessContext,
        companyId: companyId,
        branchId: branchId,
        warehouseId: warehouseId,
        productId: ing.ingredientProductId,
        variantId: ing.ingredientVariantId,
        unitId: ing.ingredientUnitId,
        movementType: movementType,
        conversionFactorScaled: ing.conversionFactorScaled,
        enteredQuantityScaled: totalIngUnitQtyScaled,
        unitCostMinor: ing.baseUnitAvgCostMinor,
        referenceType: referenceType,
        referenceId: referenceId,
        idempotencyKey: '${idempotencyKeyPrefix}_ing_${ing.ingredientVariantId}',
        reasonNote: reasonNote,
      );

      moveRes.fold(
        (failure) => throw RecipeDeductionFailure(failure),
        (_) {},
      );
    }

    return true;
  }

  /// Reads back the ingredient movements a POS sale line actually created, so a
  /// return or a void restores what was taken rather than the current recipe.
  static Future<List<SaleIngredientMovement>> loadSaleLineIngredientMovements({
    required AppDatabase db,
    required String companyId,
    required String invoiceId,
    required String saleLineId,
  }) async {
    final rows = await db.customSelect(
      '''
      SELECT product_id, variant_id, unit_id, conversion_factor_scaled,
             entered_quantity_scaled, unit_cost_minor, idempotency_key
      FROM stock_movements
      WHERE company_id = ? AND reference_type = 'POS_SALE_INVOICE' AND reference_id = ?
      ORDER BY created_at ASC;
      ''',
      variables: [
        Variable.withString(companyId),
        Variable.withString(invoiceId),
      ],
    ).get();

    final marker = '_line_${saleLineId}_ing_';
    final result = <SaleIngredientMovement>[];
    for (final r in rows) {
      final key = r.read<String>('idempotency_key');
      if (!key.contains(marker)) continue;
      result.add(
        SaleIngredientMovement(
          productId: r.read<String>('product_id'),
          variantId: r.read<String>('variant_id'),
          unitId: r.read<String>('unit_id'),
          conversionFactorScaled: r.read<int>('conversion_factor_scaled'),
          enteredQuantityScaled: r.read<int>('entered_quantity_scaled'),
          unitCostMinor: r.read<int>('unit_cost_minor'),
        ),
      );
    }
    return result;
  }

  /// Restores [ratioNumerator]/[ratioDenominator] of the ingredients a sale line
  /// deducted. Returns `false` when the line was not ingredient-deducted, which
  /// tells the caller to fall back to restoring the item itself.
  static Future<bool> restoreForReturnedQuantity({
    required AppDatabase db,
    required IInventoryRepository inventoryRepository,
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String warehouseId,
    required String invoiceId,
    required String saleLineId,
    required int ratioNumerator,
    required int ratioDenominator,
    required StockMovementType movementType,
    required String referenceType,
    required String referenceId,
    required String idempotencyKeyPrefix,
    required String reasonNote,
  }) async {
    if (ratioDenominator <= 0 || ratioNumerator <= 0) return false;

    final movements = await loadSaleLineIngredientMovements(
      db: db,
      companyId: companyId,
      invoiceId: invoiceId,
      saleLineId: saleLineId,
    );
    if (movements.isEmpty) return false;

    for (final m in movements) {
      final restoreQty =
          ((m.enteredQuantityScaled * ratioNumerator) / ratioDenominator).round();
      if (restoreQty <= 0) continue;

      final moveRes = await inventoryRepository.recordStockMovement(
        accessContext: accessContext,
        companyId: companyId,
        branchId: branchId,
        warehouseId: warehouseId,
        productId: m.productId,
        variantId: m.variantId,
        unitId: m.unitId,
        movementType: movementType,
        conversionFactorScaled: m.conversionFactorScaled,
        enteredQuantityScaled: restoreQty,
        unitCostMinor: m.unitCostMinor,
        referenceType: referenceType,
        referenceId: referenceId,
        idempotencyKey: '${idempotencyKeyPrefix}_ing_${m.variantId}',
        reasonNote: reasonNote,
      );

      moveRes.fold(
        (failure) => throw RecipeDeductionFailure(failure),
        (_) {},
      );
    }

    return true;
  }
}
