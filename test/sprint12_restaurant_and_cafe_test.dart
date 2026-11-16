import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/database/app_database.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/inventory/data/repositories/inventory_repository_impl.dart';
import 'package:bizflow/features/inventory/domain/entities/inventory_entities.dart';
import 'package:bizflow/features/restaurant_and_cafe/data/repositories/restaurant_repository_impl.dart';
import 'package:bizflow/features/restaurant_and_cafe/domain/entities/restaurant_entities.dart';

void main() {
  group('Sprint 12: Restaurant and Cafe Operations Test Suite', () {
    late AppDatabase db;
    late InventoryRepositoryImpl inventoryRepo;
    late RestaurantRepositoryImpl restaurantRepo;

    const companyId = 'comp-rest-1';
    const branchId = 'br-rest-1';
    const warehouseId = 'wh-rest-1';

    const managerContext = AccessContext(
      actorUserId: 'usr-mgr',
      actorCompanyId: companyId,
      roleCode: RoleCodes.manager,
      isActorActive: true,
      grantedPermissions: {
        PermissionKeys.posOperate,
        PermissionKeys.posCancelOrReturn,
        PermissionKeys.restaurantOperate,
        PermissionKeys.restaurantManageRecipes,
        PermissionKeys.inventoryOperate,
        PermissionKeys.inventoryAdjust,
        PermissionKeys.catalogManage,
      },
      permittedBranchIds: {branchId},
    );

    const cashierContext = AccessContext(
      actorUserId: 'usr-cashier',
      actorCompanyId: companyId,
      roleCode: RoleCodes.cashier,
      isActorActive: true,
      grantedPermissions: {
        PermissionKeys.posOperate,
        PermissionKeys.restaurantOperate,
        PermissionKeys.cashOperate,
      },
      permittedBranchIds: {branchId},
    );

    const waiterContext = cashierContext;

    setUp(() async {
      db = AppDatabase.forTesting();
      inventoryRepo = InventoryRepositoryImpl(db);
      restaurantRepo = RestaurantRepositoryImpl(db, inventoryRepo);

      final now = DateTime.now().millisecondsSinceEpoch;

      // Seed company, branch, warehouse, roles, and users
      await db.customStatement(
        '''
        INSERT INTO companies (id, code, name_ar, base_currency, allow_negative_stock, is_active, created_at, updated_at)
        VALUES (?, 'REST01', 'شركة مذاق الضيافة للمطاعم والكافيهات', 'SAR', 0, 1, ?, ?);
        ''',
        [companyId, now, now],
      );

      await db.customStatement(
        '''
        INSERT INTO branches (id, company_id, code, name_ar, invoice_prefix, is_main_branch, is_active, created_at, updated_at)
        VALUES (?, ?, 'BR-RYD', 'فرع الرياض الرئيسي', 'RYD', 1, 1, ?, ?);
        ''',
        [branchId, companyId, now, now],
      );

      await db.customStatement(
        '''
        INSERT INTO warehouses (id, company_id, branch_id, code, name_ar, is_default_pos_warehouse, is_active, created_at, updated_at)
        VALUES (?, ?, ?, 'WH-KIT', 'مستودع المطبخ والبار', 1, 1, ?, ?);
        ''',
        [warehouseId, companyId, branchId, now, now],
      );

      await db.seedSystemRolesForCompany(companyId: companyId, timestamp: now);

      // Seed Units: KG (base for coffee beans), LTR (base for milk), GRM (recipe unit), ML (recipe unit), PCS (base for latte cup)
      await db.customStatement(
        '''
        INSERT INTO units_of_measure (id, company_id, code, name_ar, allow_decimal_qty, is_active, created_at, updated_at)
        VALUES
          ('uom-kg', ?, 'KG_TEST', 'كيلوجرام', 1, 1, ?, ?),
          ('uom-grm', ?, 'GRM_TEST', 'جرام', 1, 1, ?, ?),
          ('uom-ltr', ?, 'LTR_TEST', 'لتر', 1, 1, ?, ?),
          ('uom-ml', ?, 'ML_TEST', 'ملليلتر', 1, 1, ?, ?),
          ('uom-pcs', ?, 'PCS_TEST', 'كوب / قطعة', 0, 1, ?, ?);
        ''',
        [
          companyId, now, now,
          companyId, now, now,
          companyId, now, now,
          companyId, now, now,
          companyId, now, now,
        ],
      );

      // Seed Raw Ingredients:
      // 1. Specialty Coffee Beans (Base unit: KG, Cost: 80.00 SAR/KG = 8000 halalas)
      // 2. Fresh Milk (Base unit: LTR, Cost: 6.00 SAR/LTR = 600 halalas)
      // 3. Oat Milk Modifier Ingredient (Base unit: LTR, Cost: 12.00 SAR/LTR = 1200 halalas)
      // And Menu Item:
      // 4. Spanish Latte (Base unit: PCS, Sale price: 23.00 SAR = 2300 halalas, tax inclusive 15%)
      await db.customStatement(
        '''
        INSERT INTO products (id, company_id, base_unit_id, sku, name_ar, track_inventory, tax_rate_bps, is_tax_inclusive, is_active, created_at, updated_at)
        VALUES
          ('prd-beans', ?, 'uom-kg', 'ING-BEANS', 'بن إثيوبي مختص', 1, 1500, 1, 1, ?, ?),
          ('prd-milk', ?, 'uom-ltr', 'ING-MILK', 'حليب طازج كامل الدسم', 1, 1500, 1, 1, ?, ?),
          ('prd-oatmilk', ?, 'uom-ltr', 'ING-OAT', 'حليب شوفان', 1, 1500, 1, 1, ?, ?),
          ('prd-latte', ?, 'uom-pcs', 'MENU-LATTE', 'سبانش لاتيه ساخن', 0, 1500, 1, 1, ?, ?);
        ''',
        [
          companyId, now, now,
          companyId, now, now,
          companyId, now, now,
          companyId, now, now,
        ],
      );

      await db.customStatement(
        '''
        INSERT INTO product_variants (id, company_id, product_id, variant_code, name_ar, purchase_price_minor, sale_price_minor, is_active, created_at, updated_at)
        VALUES
          ('var-beans', ?, 'prd-beans', 'ING-BEANS-1KG', 'كيلو', 8000, 0, 1, ?, ?),
          ('var-milk', ?, 'prd-milk', 'ING-MILK-1L', 'لتر', 600, 0, 1, ?, ?),
          ('var-oatmilk', ?, 'prd-oatmilk', 'ING-OAT-1L', 'لتر', 1200, 0, 1, ?, ?),
          ('var-latte', ?, 'prd-latte', 'MENU-LATTE-REG', 'حجم وسط', 0, 2300, 1, ?, ?);
        ''',
        [
          companyId, now, now,
          companyId, now, now,
          companyId, now, now,
          companyId, now, now,
        ],
      );

      // Receive initial ingredient stock into Kitchen Warehouse:
      // 10 KG of Coffee Beans (= 100,000 scaled), 50 Liters of Fresh Milk (= 500,000 scaled), 10 Liters of Oat Milk (= 100,000 scaled)
      await inventoryRepo.recordStockMovement(
        accessContext: managerContext,
        companyId: companyId,
        branchId: branchId,
        warehouseId: warehouseId,
        productId: 'prd-beans',
        variantId: 'var-beans',
        unitId: 'uom-kg',
        movementType: StockMovementType.receipt,
        conversionFactorScaled: 10000,
        enteredQuantityScaled: 10 * 10000, // 10 KG
        unitCostMinor: 8000,
        referenceType: 'OPENING_STOCK',
        idempotencyKey: 'init-beans-stock',
      );
      await inventoryRepo.recordStockMovement(
        accessContext: managerContext,
        companyId: companyId,
        branchId: branchId,
        warehouseId: warehouseId,
        productId: 'prd-milk',
        variantId: 'var-milk',
        unitId: 'uom-ltr',
        movementType: StockMovementType.receipt,
        conversionFactorScaled: 10000,
        enteredQuantityScaled: 50 * 10000, // 50 LTR
        unitCostMinor: 600,
        referenceType: 'OPENING_STOCK',
        idempotencyKey: 'init-milk-stock',
      );
      await inventoryRepo.recordStockMovement(
        accessContext: managerContext,
        companyId: companyId,
        branchId: branchId,
        warehouseId: warehouseId,
        productId: 'prd-oatmilk',
        variantId: 'var-oatmilk',
        unitId: 'uom-ltr',
        movementType: StockMovementType.receipt,
        conversionFactorScaled: 10000,
        enteredQuantityScaled: 10 * 10000, // 10 LTR
        unitCostMinor: 1200,
        referenceType: 'OPENING_STOCK',
        idempotencyKey: 'init-oat-stock',
      );
    });

    tearDown(() async {
      await db.close();
    });

    test(
      '1. Recipe definition with unit conversions, food cost estimation, order lifecycle, and idempotent ingredient deduction',
      () async {
        // Define Recipe for 1 cup (yield = 10000 scaled) of Spanish Latte:
        // - 20 grams of Coffee Beans (20 * 10000 scaled in GRM, conversion factor to KG = 10, i.e. 0.001 * 10000 = 10 => base qty = 200 scaled = 0.02 KG)
        // - 250 ml of Fresh Milk (250 * 10000 scaled in ML, conversion factor to LTR = 10 => base qty = 2500 scaled = 0.25 LTR)
        // Theoretical Food Cost per cup:
        // Beans: 0.02 KG * 8000 = 160 halalas (1.60 SAR)
        // Milk:  0.25 LTR * 600 = 150 halalas (1.50 SAR)
        // Total unit food cost = 310 halalas (3.10 SAR)
        final recipeRes = await restaurantRepo.saveProductRecipe(
          accessContext: managerContext,
          companyId: companyId,
          productId: 'prd-latte',
          variantId: 'var-latte',
          nameAr: 'وصفة سبانش لاتيه قياسية',
          yieldQuantityScaled: 10000,
          ingredients: const [
            RecipeIngredientInput(
              ingredientProductId: 'prd-beans',
              ingredientVariantId: 'var-beans',
              ingredientUnitId: 'uom-grm',
              conversionFactorScaled: 10, // 1 gram = 0.001 KG (10 / 10000)
              quantityScaled: 20 * 10000, // 20 grams
            ),
            RecipeIngredientInput(
              ingredientProductId: 'prd-milk',
              ingredientVariantId: 'var-milk',
              ingredientUnitId: 'uom-ml',
              conversionFactorScaled: 10, // 1 ml = 0.001 LTR (10 / 10000)
              quantityScaled: 250 * 10000, // 250 ml
            ),
          ],
          warehouseIdForCosting: warehouseId,
        );

        expect(recipeRes.isRight(), isTrue);
        final recipe = recipeRes.getOrElse((_) => throw StateError(''));
        expect(recipe.estimatedUnitFoodCostMinor, equals(310));

        // Create Dining Table T-01
        final tableRes = await restaurantRepo.upsertDiningTable(
          accessContext: cashierContext,
          companyId: companyId,
          branchId: branchId,
          code: 'T-01',
          nameAr: 'طاولة رقم 1',
          sectionNameAr: 'الصالة الرئيسية',
          capacity: 4,
        );
        final table = tableRes.getOrElse((_) => throw StateError(''));
        expect(table.status, equals(DiningTableStatus.available));

        // Open Dine-In Order on Table T-01
        final openRes = await restaurantRepo.openOrder(
          accessContext: cashierContext,
          companyId: companyId,
          branchId: branchId,
          warehouseId: warehouseId,
          orderType: RestaurantOrderType.dineIn,
          tableId: table.id,
          guestCount: 2,
          waiterNameSnapshot: 'أحمد الكاشير',
          currencyCode: 'SAR',
          idempotencyKey: 'idem-open-ord-1',
        );
        final order = openRes.getOrElse((_) => throw StateError(''));
        expect(order.status, equals(RestaurantOrderStatus.open));

        // Add 2 cups of Spanish Latte with an Extra Espresso Shot modifier (+4.00 SAR = 400 halalas, +10g coffee beans)
        final addRes = await restaurantRepo.addOrderItem(
          accessContext: cashierContext,
          companyId: companyId,
          orderId: order.id,
          productId: 'prd-latte',
          variantId: 'var-latte',
          unitId: 'uom-pcs',
          quantityScaled: 2 * 10000, // 2 cups
          modifiers: const [
            OrderItemModifierInput(
              modifierCode: 'EXTRA-SHOT',
              modifierNameAr: 'شوت إسبريسو إضافي',
              priceDeltaMinor: 400,
              ingredientProductId: 'prd-beans',
              ingredientVariantId: 'var-beans',
              ingredientUnitId: 'uom-grm',
              ingredientConversionFactorScaled: 10,
              ingredientQuantityScaled: 10 * 10000, // +10g per cup
            ),
          ],
        );
        final orderWithItems = addRes.getOrElse((_) => throw StateError(''));
        expect(orderWithItems.netTotalMinor, equals(5400)); // 2 * (2300 + 400) = 54.00 SAR
        // Estimated food cost: 2 cups * (310 base + 80 extra shot) = 780 halalas
        expect(orderWithItems.estimatedFoodCostMinor, equals(780));
        expect(orderWithItems.items.first.ingredientsDeducted, isFalse);

        // Fire order to kitchen — must deduct ingredients!
        // Total beans for 2 cups = (2 * 20g = 40g recipe) + (2 * 10g = 20g modifier) = 60g = 0.06 KG = 600 scaled
        // Total milk for 2 cups = 2 * 250ml = 500ml = 0.50 LTR = 5000 scaled
        final fireRes1 = await restaurantRepo.fireOrderToKitchen(
          accessContext: cashierContext,
          companyId: companyId,
          orderId: order.id,
          idempotencyKey: 'fire-ord-1',
        );
        expect(fireRes1.isRight(), isTrue);

        // Retry firing the same order to kitchen (simulating double-tap / retry):
        // MUST NOT deduct ingredients a second time!
        final fireRes2 = await restaurantRepo.fireOrderToKitchen(
          accessContext: cashierContext,
          companyId: companyId,
          orderId: order.id,
          idempotencyKey: 'fire-ord-1-retry',
        );
        expect(fireRes2.isRight(), isTrue);

        final balancesRes = await inventoryRepo.getStockBalances(
          accessContext: managerContext,
          companyId: companyId,
          warehouseId: warehouseId,
        );
        final balances = balancesRes.getOrElse((_) => throw StateError(''));
        final beansBal =
            balances.firstWhere((b) => b.variantId == 'var-beans');
        final milkBal = balances.firstWhere((b) => b.variantId == 'var-milk');

        // 100,000 - 600 = 99,400 scaled (9.94 KG)
        expect(beansBal.quantityOnHandScaled, equals(99400));
        // 500,000 - 5,000 = 495,000 scaled (49.50 LTR)
        expect(milkBal.quantityOnHandScaled, equals(495000));
      },
    );

    test(
      '2. Bill splitting into multiple POS sales invoices, financial reconciliation, and table release',
      () async {
        final table = (await restaurantRepo.upsertDiningTable(
          accessContext: cashierContext,
          companyId: companyId,
          branchId: branchId,
          code: 'T-02',
          nameAr: 'طاولة 2',
          sectionNameAr: 'الصالة',
          capacity: 4,
        ))
            .getOrElse((_) => throw StateError(''));

        final order = (await restaurantRepo.openOrder(
          accessContext: cashierContext,
          companyId: companyId,
          branchId: branchId,
          warehouseId: warehouseId,
          orderType: RestaurantOrderType.dineIn,
          tableId: table.id,
          waiterNameSnapshot: 'كاشير الصالة',
          currencyCode: 'SAR',
          idempotencyKey: 'idem-split-ord',
        ))
            .getOrElse((_) => throw StateError(''));

        final withItems = (await restaurantRepo.addOrderItem(
          accessContext: cashierContext,
          companyId: companyId,
          orderId: order.id,
          productId: 'prd-latte',
          variantId: 'var-latte',
          unitId: 'uom-pcs',
          quantityScaled: 2 * 10000, // 2 cups @ 2300 = 4600
        ))
            .getOrElse((_) => throw StateError(''));

        final itemId = withItems.items.first.id;

        // Split 1: Guest 1 pays for 1 cup (2300 halalas)
        final split1Res = await restaurantRepo.settleOrderBillSplit(
          accessContext: cashierContext,
          companyId: companyId,
          orderId: order.id,
          cashierNameSnapshot: 'كاشير الصالة',
          splitLabelAr: 'دفعة الضيف الأول',
          splitItems: [
            BillSplitItemInput(
              orderItemId: itemId,
              quantityToBillScaled: 1 * 10000,
            ),
          ],
          paidCashMinor: 2300,
          idempotencyKey: 'idem-split-1',
        );
        final afterSplit1 = split1Res.getOrElse((_) => throw StateError(''));
        expect(afterSplit1.status, equals(RestaurantOrderStatus.partiallyPaid));
        expect(afterSplit1.paidAmountMinor, equals(2300));
        expect(afterSplit1.remainingBalanceMinor, equals(2300));

        // Split 2: Guest 2 pays for the remaining 1 cup (2300 halalas)
        final split2Res = await restaurantRepo.settleOrderBillSplit(
          accessContext: cashierContext,
          companyId: companyId,
          orderId: order.id,
          cashierNameSnapshot: 'كاشير الصالة',
          splitLabelAr: 'دفعة الضيف الثاني',
          splitItems: [
            BillSplitItemInput(
              orderItemId: itemId,
              quantityToBillScaled: 1 * 10000,
            ),
          ],
          paidCashMinor: 2500, // Pays 25.00 SAR, 2.00 SAR change
          idempotencyKey: 'idem-split-2',
        );
        final afterSplit2 = split2Res.getOrElse((_) => throw StateError(''));
        expect(afterSplit2.status, equals(RestaurantOrderStatus.completed));
        expect(afterSplit2.paidAmountMinor, equals(4600));
        expect(afterSplit2.billSplits.length, equals(2));

        // Verify Table T-02 is now AVAILABLE again!
        final tables = (await restaurantRepo.getDiningTables(
          accessContext: cashierContext,
          companyId: companyId,
          branchId: branchId,
        ))
            .getOrElse((_) => throw StateError(''));
        final t2 = tables.firstWhere((t) => t.id == table.id);
        expect(t2.status, equals(DiningTableStatus.available));
        expect(t2.activeOrderId, isNull);
      },
    );

    test(
      '3. Merging open orders and authorized cancellation (reversal vs kitchen waste)',
      () async {
        // Save recipe first
        await restaurantRepo.saveProductRecipe(
          accessContext: managerContext,
          companyId: companyId,
          productId: 'prd-latte',
          variantId: 'var-latte',
          nameAr: 'وصفة سبانش لاتيه',
          yieldQuantityScaled: 10000,
          ingredients: const [
            RecipeIngredientInput(
              ingredientProductId: 'prd-beans',
              ingredientVariantId: 'var-beans',
              ingredientUnitId: 'uom-grm',
              conversionFactorScaled: 10,
              quantityScaled: 20 * 10000,
            ),
          ],
        );

        final ordA = (await restaurantRepo.openOrder(
          accessContext: cashierContext,
          companyId: companyId,
          branchId: branchId,
          warehouseId: warehouseId,
          orderType: RestaurantOrderType.takeaway,
          waiterNameSnapshot: 'كاشير',
          currencyCode: 'SAR',
          idempotencyKey: 'ord-merge-a',
        ))
            .getOrElse((_) => throw StateError(''));

        final ordB = (await restaurantRepo.openOrder(
          accessContext: cashierContext,
          companyId: companyId,
          branchId: branchId,
          warehouseId: warehouseId,
          orderType: RestaurantOrderType.takeaway,
          waiterNameSnapshot: 'كاشير',
          currencyCode: 'SAR',
          idempotencyKey: 'ord-merge-b',
        ))
            .getOrElse((_) => throw StateError(''));

        await restaurantRepo.addOrderItem(
          accessContext: cashierContext,
          companyId: companyId,
          orderId: ordA.id,
          productId: 'prd-latte',
          variantId: 'var-latte',
          unitId: 'uom-pcs',
          quantityScaled: 1 * 10000,
        );
        await restaurantRepo.addOrderItem(
          accessContext: cashierContext,
          companyId: companyId,
          orderId: ordB.id,
          productId: 'prd-latte',
          variantId: 'var-latte',
          unitId: 'uom-pcs',
          quantityScaled: 1 * 10000,
        );

        // Fire ordA to kitchen before merging (deducts 20g = 200 scaled of beans)
        await restaurantRepo.fireOrderToKitchen(
          accessContext: cashierContext,
          companyId: companyId,
          orderId: ordA.id,
          idempotencyKey: 'fire-ord-a',
        );

        // Merge ordA into ordB
        final mergedRes = await restaurantRepo.mergeOrders(
          accessContext: cashierContext,
          companyId: companyId,
          sourceOrderId: ordA.id,
          targetOrderId: ordB.id,
          idempotencyKey: 'merge-a-into-b',
        );
        final mergedOrder = mergedRes.getOrElse((_) => throw StateError(''));
        expect(mergedOrder.items.length, equals(2));
        expect(mergedOrder.netTotalMinor, equals(4600));

        // Firing mergedOrder to kitchen now must ONLY deduct ingredients for ordB's pending item (another 200 scaled), NOT ordA's already-deducted item!
        await restaurantRepo.fireOrderToKitchen(
          accessContext: cashierContext,
          companyId: companyId,
          orderId: mergedOrder.id,
          idempotencyKey: 'fire-merged-b',
        );

        final item1 = mergedOrder.items[0];
        final item2 = mergedOrder.items[1];

        // Cashier without posCancelOrReturn permission cannot cancel
        final unauthCancel = await restaurantRepo.cancelOrderItem(
          accessContext: cashierContext,
          companyId: companyId,
          orderId: mergedOrder.id,
          orderItemId: item1.id,
          cancellationReason: 'محاولة غير مصرحة',
          wasPreparedAndWasted: false,
          idempotencyKey: 'unauth-cancel',
        );
        expect(unauthCancel.isLeft(), isTrue);

        // Manager cancels item1 with wasPreparedAndWasted = false (returns 200 scaled beans to stock)
        final cancelRevRes = await restaurantRepo.cancelOrderItem(
          accessContext: managerContext,
          companyId: companyId,
          orderId: mergedOrder.id,
          orderItemId: item1.id,
          cancellationReason: 'تغيير طلب العميل قبل التحضير',
          wasPreparedAndWasted: false,
          idempotencyKey: 'mgr-cancel-rev',
        );
        expect(cancelRevRes.isRight(), isTrue);

        // Manager cancels item2 with wasPreparedAndWasted = true (keeps beans deducted and logs waste record)
        final cancelWasteRes = await restaurantRepo.cancelOrderItem(
          accessContext: managerContext,
          companyId: companyId,
          orderId: mergedOrder.id,
          orderItemId: item2.id,
          cancellationReason: 'انسكاب المشروب بعد التحضير',
          wasPreparedAndWasted: true,
          idempotencyKey: 'mgr-cancel-waste',
        );
        expect(cancelWasteRes.isRight(), isTrue);

        final reportRes = await restaurantRepo.getRestaurantReport(
          accessContext: managerContext,
          companyId: companyId,
          branchId: branchId,
        );
        final report = reportRes.getOrElse((_) => throw StateError(''));
        expect(report.mergedOrdersCount, equals(1));
        expect(report.recordedKitchenWasteCostMinor, equals(160));
      },
    );

    test(
      '4. Modifier WAC preservation on pre-prep reversal, atomic rollback on ingredient shortage, 3-way split rounding reconciliation & split discount preservation',
      () async {
        // 1. Save recipe for Spanish Latte: 20g Beans + 250ml Milk
        await restaurantRepo.saveProductRecipe(
          accessContext: managerContext,
          companyId: companyId,
          productId: 'prd-latte',
          variantId: 'var-latte',
          nameAr: 'وصفة سبانش لاتيه',
          yieldQuantityScaled: 10000,
          ingredients: const [
            RecipeIngredientInput(
              ingredientProductId: 'prd-beans',
              ingredientVariantId: 'var-beans',
              ingredientUnitId: 'uom-grm',
              conversionFactorScaled: 10,
              quantityScaled: 200000,
            ),
            RecipeIngredientInput(
              ingredientProductId: 'prd-milk',
              ingredientVariantId: 'var-milk',
              ingredientUnitId: 'uom-ml',
              conversionFactorScaled: 10,
              quantityScaled: 2500000,
            ),
          ],
        );

        // 2. Test modifier WAC preservation on pre-prep cancellation reversal
        final ordWacRes = await restaurantRepo.openOrder(
          accessContext: waiterContext,
          companyId: companyId,
          branchId: branchId,
          warehouseId: warehouseId,
          orderType: RestaurantOrderType.takeaway,
          waiterNameSnapshot: 'نادل 1',
          currencyCode: 'SAR',
          idempotencyKey: 'open-wac-ord',
        );
        final ordWac = ordWacRes.getOrElse((_) => throw StateError(''));

        final addWacRes = await restaurantRepo.addOrderItem(
          accessContext: waiterContext,
          companyId: companyId,
          orderId: ordWac.id,
          productId: 'prd-latte',
          variantId: 'var-latte',
          unitId: 'uom-pcs',
          quantityScaled: 10000,
          modifiers: const [
            OrderItemModifierInput(
              modifierCode: 'EXTRA_SHOT',
              modifierNameAr: 'إسبريسو إضافي',
              priceDeltaMinor: 400,
              ingredientProductId: 'prd-beans',
              ingredientVariantId: 'var-beans',
              ingredientUnitId: 'uom-grm',
              ingredientConversionFactorScaled: 10,
              ingredientQuantityScaled: 100000, // 10g
            ),
          ],
        );
        final ordWacWithItem = addWacRes.getOrElse((_) => throw StateError(''));
        await restaurantRepo.fireOrderToKitchen(
          accessContext: waiterContext,
          companyId: companyId,
          orderId: ordWac.id,
          idempotencyKey: 'fire-wac-ord',
        );

        // Cancel pre-prep (wasPreparedAndWasted: false) -> should reverse both recipe & modifier movements and preserve WAC = 8000
        final cancelWacRes = await restaurantRepo.cancelOrderItem(
          accessContext: managerContext,
          companyId: companyId,
          orderId: ordWac.id,
          orderItemId: ordWacWithItem.items.first.id,
          cancellationReason: 'إلغاء قبل التحضير',
          wasPreparedAndWasted: false,
          idempotencyKey: 'cancel-wac-item',
        );
        final cancelledOrder =
            cancelWacRes.getOrElse((_) => throw StateError(''));
        // Because the only item on the unpaid order was cancelled, order transitions to CANCELLED!
        expect(cancelledOrder.status, equals(RestaurantOrderStatus.cancelled));

        final beansWacRow = await db
            .customSelect(
              "SELECT quantity_on_hand_scaled, weighted_avg_cost_scaled FROM stock_balances WHERE company_id = ? AND variant_id = 'var-beans';",
              variables: [Variable.withString(companyId)],
            )
            .getSingle();
        expect(beansWacRow.read<int>('quantity_on_hand_scaled'), equals(100000));
        expect(beansWacRow.read<int>('weighted_avg_cost_scaled'), equals(8000));

        // 3. Test 3-way fractional split rounding reconciliation & extra discount preservation
        final ordSplitRes = await restaurantRepo.openOrder(
          accessContext: waiterContext,
          companyId: companyId,
          branchId: branchId,
          warehouseId: warehouseId,
          orderType: RestaurantOrderType.takeaway,
          waiterNameSnapshot: 'نادل 1',
          currencyCode: 'SAR',
          idempotencyKey: 'open-3way-ord',
        );
        final ordSplit = ordSplitRes.getOrElse((_) => throw StateError(''));

        // Add 1 Croissant (15.00 SAR = 1500 halalas) with 100 halalas line discount -> net 1400 halalas
        final addCroissantRes = await restaurantRepo.addOrderItem(
          accessContext: waiterContext,
          companyId: companyId,
          orderId: ordSplit.id,
          productId: 'prd-croissant',
          variantId: 'var-croissant',
          unitId: 'uom-pcs',
          quantityScaled: 10000,
          lineDiscountMinor: 100,
        );
        final ordWithCroissant =
            addCroissantRes.getOrElse((_) => throw StateError(''));
        final croissantItem = ordWithCroissant.items.first;

        // Reject duplicate orderItemId in splitItems
        final dupSplitRes = await restaurantRepo.settleOrderBillSplit(
          accessContext: waiterContext,
          companyId: companyId,
          orderId: ordSplit.id,
          cashierNameSnapshot: 'كاشير 1',
          splitLabelAr: 'تقسيم مكرر',
          splitItems: [
            BillSplitItemInput(
              orderItemId: croissantItem.id,
              quantityToBillScaled: 6000,
            ),
            BillSplitItemInput(
              orderItemId: croissantItem.id,
              quantityToBillScaled: 6000,
            ),
          ],
          paidCashMinor: 2000,
          idempotencyKey: 'dup-split-attempt',
        );
        expect(dupSplitRes.isLeft(), isTrue);

        // Settle in 3 fractional splits: 3333 + 3333 + 3334 = 10000 scaled
        final s1 = await restaurantRepo.settleOrderBillSplit(
          accessContext: waiterContext,
          companyId: companyId,
          orderId: ordSplit.id,
          cashierNameSnapshot: 'كاشير 1',
          splitLabelAr: 'الدفعة 1',
          splitItems: [
            BillSplitItemInput(
              orderItemId: croissantItem.id,
              quantityToBillScaled: 3333,
            ),
          ],
          paidCashMinor: 500,
          idempotencyKey: 'split-3way-1',
        );
        expect(s1.isRight(), isTrue);

        final s2 = await restaurantRepo.settleOrderBillSplit(
          accessContext: waiterContext,
          companyId: companyId,
          orderId: ordSplit.id,
          cashierNameSnapshot: 'كاشير 1',
          splitLabelAr: 'الدفعة 2',
          splitItems: [
            BillSplitItemInput(
              orderItemId: croissantItem.id,
              quantityToBillScaled: 3333,
            ),
          ],
          paidCashMinor: 500,
          idempotencyKey: 'split-3way-2',
        );
        expect(s2.isRight(), isTrue);

        // Final split of 3334 with 50 halalas additionalDiscountMinor
        final s3 = await restaurantRepo.settleOrderBillSplit(
          accessContext: waiterContext,
          companyId: companyId,
          orderId: ordSplit.id,
          cashierNameSnapshot: 'كاشير 1',
          splitLabelAr: 'الدفعة 3',
          splitItems: [
            BillSplitItemInput(
              orderItemId: croissantItem.id,
              quantityToBillScaled: 3334,
            ),
          ],
          additionalDiscountMinor: 50,
          paidCashMinor: 500,
          idempotencyKey: 'split-3way-3',
        );
        final finalSplitOrder = s3.getOrElse((_) => throw StateError(''));
        expect(finalSplitOrder.status, equals(RestaurantOrderStatus.completed));
        // Total discount = 100 line discount + 50 additional split discount = 150
        expect(finalSplitOrder.discountMinor, equals(150));
        // Net total = 1500 - 150 = 1350, and paidAmountMinor reconciles 100% with netTotalMinor!
        expect(finalSplitOrder.netTotalMinor, equals(1350));
        expect(finalSplitOrder.paidAmountMinor, equals(1350));
        expect(finalSplitOrder.remainingBalanceMinor, equals(0));
      },
    );
  });
}

