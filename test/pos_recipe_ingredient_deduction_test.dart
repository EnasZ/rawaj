import 'package:flutter_test/flutter_test.dart';

import 'package:rawaj/core/config/app_constants.dart';
import 'package:rawaj/core/database/app_database.dart';
import 'package:rawaj/core/security/password_hasher.dart';
import 'package:rawaj/core/security/permission_guard.dart';
import 'package:rawaj/features/catalog_and_products/data/repositories/catalog_repository_impl.dart';
import 'package:rawaj/features/catalog_and_products/domain/entities/catalog_entities.dart';
import 'package:rawaj/features/catalog_and_products/domain/usecases/manage_catalog_usecases.dart';
import 'package:rawaj/features/company_and_branches/data/repositories/company_repository_impl.dart';
import 'package:rawaj/features/company_and_branches/domain/entities/company_entity.dart';
import 'package:rawaj/features/company_and_branches/domain/usecases/create_initial_company_usecase.dart';
import 'package:rawaj/features/inventory/data/repositories/inventory_repository_impl.dart';
import 'package:rawaj/features/inventory/domain/entities/inventory_entities.dart';
import 'package:rawaj/features/pos_and_sales/data/repositories/pos_repository_impl.dart';
import 'package:rawaj/features/pos_and_sales/domain/entities/pos_entities.dart';
import 'package:rawaj/features/restaurant_and_cafe/data/repositories/restaurant_repository_impl.dart';
import 'package:rawaj/features/restaurant_and_cafe/domain/entities/restaurant_entities.dart';

/// A drink sold on the POS must deduct its recipe ingredients from the branch
/// warehouse instead of the drink itself, exactly once, and put them back when
/// the sale is returned or voided. A product with no recipe keeps the old
/// behaviour untouched.
void main() {
  late AppDatabase db;
  late CompanyRepositoryImpl companyRepo;
  late CatalogRepositoryImpl catalogRepo;
  late ManageCatalogUseCases catalogUseCases;
  late InventoryRepositoryImpl inventoryRepo;
  late PosRepositoryImpl posRepo;
  late RestaurantRepositoryImpl restaurantRepo;

  late CompanyEntity company;
  late String branchId;
  late String warehouseId;
  late AccessContext ownerContext;

  late UnitOfMeasureEntity kgUnit;
  late UnitOfMeasureEntity grmUnit;
  late UnitOfMeasureEntity ltrUnit;
  late UnitOfMeasureEntity mlUnit;
  late UnitOfMeasureEntity pcsUnit;

  late ProductAggregate beans;
  late ProductAggregate milk;
  late ProductAggregate latte;
  late ProductAggregate water;

  const scale = AppConstants.quantityScaleFactor;

  Future<void> receiveStock(ProductAggregate product, UnitOfMeasureEntity unit, int qty) async {
    final res = await inventoryRepo.recordStockMovement(
      accessContext: ownerContext,
      companyId: company.id,
      branchId: branchId,
      warehouseId: warehouseId,
      productId: product.product.id,
      variantId: product.variants.first.id,
      unitId: unit.id,
      movementType: StockMovementType.receipt,
      conversionFactorScaled: scale,
      enteredQuantityScaled: qty * scale,
      unitCostMinor: product.variants.first.purchasePriceMinor,
      referenceType: 'OPENING_STOCK',
      idempotencyKey: 'open-${product.product.sku}',
    );
    expect(res.isRight(), isTrue, reason: res.toString());
  }

  Future<Map<String, int>> currentBalances() async {
    final res = await inventoryRepo.getStockBalances(
      accessContext: ownerContext,
      companyId: company.id,
      warehouseId: warehouseId,
    );
    final list = res.getOrElse((_) => const <WarehouseStockBalanceEntity>[]);
    return {for (final b in list) b.variantId: b.quantityOnHandScaled};
  }

  Future<void> defineLatteRecipe({int wastageBps = 0}) async {
    final res = await restaurantRepo.saveProductRecipe(
      accessContext: ownerContext,
      companyId: company.id,
      productId: latte.product.id,
      variantId: latte.variants.first.id,
      nameAr: 'توليفة سبانش لاتيه',
      yieldQuantityScaled: scale,
      ingredients: [
        RecipeIngredientInput(
          ingredientProductId: beans.product.id,
          ingredientVariantId: beans.variants.first.id,
          ingredientUnitId: grmUnit.id,
          conversionFactorScaled: 10, // 1 gram = 0.001 KG
          quantityScaled: 20 * scale,
          wastagePercentBps: wastageBps,
        ),
        RecipeIngredientInput(
          ingredientProductId: milk.product.id,
          ingredientVariantId: milk.variants.first.id,
          ingredientUnitId: mlUnit.id,
          conversionFactorScaled: 10, // 1 ml = 0.001 LTR
          quantityScaled: 250 * scale,
        ),
      ],
      warehouseIdForCosting: warehouseId,
    );
    expect(res.isRight(), isTrue, reason: res.toString());
  }

  Future<PosCartItem> latteLine(int qty) async => PosCartItem(
        cartLineKey: 'latte-${latte.variants.first.id}',
        product: latte.product,
        variant: latte.variants.first,
        unit: pcsUnit,
        conversionFactorScaled: scale,
        quantityScaled: qty * scale,
        unitPriceMinor: 2300,
      );

  setUp(() async {
    db = AppDatabase.forTesting();
    companyRepo = CompanyRepositoryImpl(db);
    catalogRepo = CatalogRepositoryImpl(db);
    catalogUseCases = ManageCatalogUseCases(catalogRepo);
    inventoryRepo = InventoryRepositoryImpl(db);
    posRepo = PosRepositoryImpl(db, inventoryRepo);
    restaurantRepo = RestaurantRepositoryImpl(db, inventoryRepo);

    final bundle = (await CreateInitialCompanyUseCase(companyRepo, const PasswordHasher()).execute(
      companyCode: 'COMP-RCP-A',
      companyNameAr: 'شركة كافيه التوليفات',
      baseCurrency: 'SAR',
      allowNegativeStock: false,
      mainBranchNameAr: 'فرع وسط البلد',
      invoicePrefix: 'RCP',
      defaultWarehouseNameAr: 'مخزن البار',
      adminUsername: 'owner_rcp',
      adminFullName: 'صاحبة الكافيه',
      adminPassword: 'Password123!',
    ))
        .getRight()
        .toNullable()!;

    company = bundle.company;
    branchId = bundle.mainBranch.id;
    warehouseId = bundle.defaultWarehouse.id;
    ownerContext = AccessContext(
      actorUserId: bundle.adminUser.id,
      actorCompanyId: company.id,
      roleCode: RoleCodes.owner,
      isActorActive: true,
      grantedPermissions: PermissionKeys.allPermissions.toSet(),
      permittedBranchIds: {branchId},
    );

    final units = (await catalogRepo.getUnits(
      accessContext: ownerContext,
      companyId: company.id,
    ))
        .getRight()
        .toNullable()!;
    kgUnit = units.firstWhere((u) => u.code == 'KG');
    grmUnit = units.firstWhere((u) => u.code == 'GRM');
    ltrUnit = units.firstWhere((u) => u.code == 'LTR');
    mlUnit = units.firstWhere((u) => u.code == 'ML');
    pcsUnit = units.firstWhere((u) => u.code == 'PCS');

    beans = (await catalogUseCases.createProduct(
      accessContext: ownerContext,
      companyId: company.id,
      baseUnitId: kgUnit.id,
      baseUnitAllowsDecimals: true,
      sku: 'ING-BEANS',
      nameAr: 'بن إثيوبي',
      purchasePriceMinor: 8000,
      salePriceMinor: 0,
      taxRateBps: 0,
    ))
        .getRight()
        .toNullable()!;

    milk = (await catalogUseCases.createProduct(
      accessContext: ownerContext,
      companyId: company.id,
      baseUnitId: ltrUnit.id,
      baseUnitAllowsDecimals: true,
      sku: 'ING-MILK',
      nameAr: 'حليب طازج',
      purchasePriceMinor: 600,
      salePriceMinor: 0,
      taxRateBps: 0,
    ))
        .getRight()
        .toNullable()!;

    // The finished drink does not track its own inventory: only its recipe does.
    latte = (await catalogUseCases.createProduct(
      accessContext: ownerContext,
      companyId: company.id,
      baseUnitId: pcsUnit.id,
      baseUnitAllowsDecimals: false,
      sku: 'MENU-LATTE',
      nameAr: 'سبانش لاتيه',
      purchasePriceMinor: 0,
      salePriceMinor: 2300,
      taxRateBps: 0,
      trackInventory: false,
    ))
        .getRight()
        .toNullable()!;

    // A plain product with no recipe that does track its own stock.
    water = (await catalogUseCases.createProduct(
      accessContext: ownerContext,
      companyId: company.id,
      baseUnitId: pcsUnit.id,
      baseUnitAllowsDecimals: false,
      sku: 'MENU-WATER',
      nameAr: 'مياه معدنية',
      purchasePriceMinor: 200,
      salePriceMinor: 500,
      taxRateBps: 0,
    ))
        .getRight()
        .toNullable()!;

    await receiveStock(beans, kgUnit, 10);
    await receiveStock(milk, ltrUnit, 50);
    await receiveStock(water, pcsUnit, 24);
  });

  tearDown(() async {
    await db.close();
  });

  test('1. A POS sale of a drink deducts its ingredients, not the drink', () async {
    await defineLatteRecipe();

    final sale = await posRepo.createCashSale(
      accessContext: ownerContext,
      companyId: company.id,
      branchId: branchId,
      warehouseId: warehouseId,
      cashierNameSnapshot: 'كاشير البار',
      currencyCode: 'SAR',
      cartItems: [await latteLine(2)],
      invoiceDiscountMinor: 0,
      paidCashMinor: 4600,
      idempotencyKey: 'sale-latte-1',
    );
    expect(sale.isRight(), isTrue, reason: sale.toString());

    final balances = await currentBalances();
    // 2 cups: 40 g of beans (0.040 KG = 400 scaled) and 500 ml of milk (0.5 LTR = 5000 scaled)
    expect(balances[beans.variants.first.id], equals(10 * scale - 400));
    expect(balances[milk.variants.first.id], equals(50 * scale - 5000));
    // The drink itself is never deducted and never appears as a balance.
    expect(balances.containsKey(latte.variants.first.id), isFalse);
  });

  test('2. Re-submitting the same sale never deducts twice', () async {
    await defineLatteRecipe();

    final first = await posRepo.createCashSale(
      accessContext: ownerContext,
      companyId: company.id,
      branchId: branchId,
      warehouseId: warehouseId,
      cashierNameSnapshot: 'كاشير البار',
      currencyCode: 'SAR',
      cartItems: [await latteLine(2)],
      invoiceDiscountMinor: 0,
      paidCashMinor: 4600,
      idempotencyKey: 'sale-latte-idem',
    );
    expect(first.isRight(), isTrue);
    final firstId = first.getRight().toNullable()!.id;

    final retry = await posRepo.createCashSale(
      accessContext: ownerContext,
      companyId: company.id,
      branchId: branchId,
      warehouseId: warehouseId,
      cashierNameSnapshot: 'كاشير البار',
      currencyCode: 'SAR',
      cartItems: [await latteLine(2)],
      invoiceDiscountMinor: 0,
      paidCashMinor: 4600,
      idempotencyKey: 'sale-latte-idem',
    );
    expect(retry.isRight(), isTrue);
    expect(retry.getRight().toNullable()!.id, equals(firstId));

    final balances = await currentBalances();
    expect(balances[beans.variants.first.id], equals(10 * scale - 400));
    expect(balances[milk.variants.first.id], equals(50 * scale - 5000));
  });

  test('3. A product with no recipe still deducts itself, exactly as before',
      () async {
    final sale = await posRepo.createCashSale(
      accessContext: ownerContext,
      companyId: company.id,
      branchId: branchId,
      warehouseId: warehouseId,
      cashierNameSnapshot: 'كاشير البار',
      currencyCode: 'SAR',
      cartItems: [
        PosCartItem(
          cartLineKey: 'water',
          product: water.product,
          variant: water.variants.first,
          unit: pcsUnit,
          conversionFactorScaled: scale,
          quantityScaled: 3 * scale,
          unitPriceMinor: 500,
        ),
      ],
      invoiceDiscountMinor: 0,
      paidCashMinor: 1500,
      idempotencyKey: 'sale-water-1',
    );
    expect(sale.isRight(), isTrue, reason: sale.toString());

    final balances = await currentBalances();
    expect(balances[water.variants.first.id], equals(24 * scale - 3 * scale));
    // The recipe ingredients of a different product are untouched.
    expect(balances[beans.variants.first.id], equals(10 * scale));
  });

  test('4. Returning one of two drinks puts its ingredients back, pro rata',
      () async {
    await defineLatteRecipe();

    final sale = await posRepo.createCashSale(
      accessContext: ownerContext,
      companyId: company.id,
      branchId: branchId,
      warehouseId: warehouseId,
      cashierNameSnapshot: 'كاشير البار',
      currencyCode: 'SAR',
      cartItems: [await latteLine(2)],
      invoiceDiscountMinor: 0,
      paidCashMinor: 4600,
      idempotencyKey: 'sale-latte-return',
    );
    final invoice = sale.getOrElse((_) => throw StateError('sale failed'));

    final ret = await posRepo.createSalesReturn(
      accessContext: ownerContext,
      companyId: company.id,
      originalInvoiceId: invoice.id,
      cashierNameSnapshot: 'كاشير البار',
      returnLines: [
        ReturnLineInput(
          originalLineId: invoice.lines.first.id,
          returnQuantityScaled: scale,
        ),
      ],
      idempotencyKey: 'ret-latte-1',
    );
    expect(ret.isRight(), isTrue, reason: ret.toString());

    final balances = await currentBalances();
    // Half came back: 20 g of beans and 250 ml of milk.
    expect(balances[beans.variants.first.id], equals(10 * scale - 200));
    expect(balances[milk.variants.first.id], equals(50 * scale - 2500));
    // The drink itself was never stocked, so the return must not create it.
    expect(balances.containsKey(latte.variants.first.id), isFalse);
  });

  test('5. Voiding the invoice restores every ingredient', () async {
    await defineLatteRecipe();

    final sale = await posRepo.createCashSale(
      accessContext: ownerContext,
      companyId: company.id,
      branchId: branchId,
      warehouseId: warehouseId,
      cashierNameSnapshot: 'كاشير البار',
      currencyCode: 'SAR',
      cartItems: [await latteLine(1)],
      invoiceDiscountMinor: 0,
      paidCashMinor: 2300,
      idempotencyKey: 'sale-latte-void',
    );
    final invoice = sale.getOrElse((_) => throw StateError('sale failed'));

    final voided = await posRepo.voidSalesInvoice(
      accessContext: ownerContext,
      companyId: company.id,
      invoiceId: invoice.id,
      voidReason: 'خطأ في الطلب',
      idempotencyKey: 'void-latte-1',
    );
    expect(voided.isRight(), isTrue, reason: voided.toString());

    final balances = await currentBalances();
    expect(balances[beans.variants.first.id], equals(10 * scale));
    expect(balances[milk.variants.first.id], equals(50 * scale));
  });

  test('6. Wastage on an ingredient is deducted with the sale', () async {
    await defineLatteRecipe(wastageBps: 1000); // +10% trim

    final sale = await posRepo.createCashSale(
      accessContext: ownerContext,
      companyId: company.id,
      branchId: branchId,
      warehouseId: warehouseId,
      cashierNameSnapshot: 'كاشير البار',
      currencyCode: 'SAR',
      cartItems: [await latteLine(1)],
      invoiceDiscountMinor: 0,
      paidCashMinor: 2300,
      idempotencyKey: 'sale-latte-waste',
    );
    expect(sale.isRight(), isTrue, reason: sale.toString());

    final balances = await currentBalances();
    // 20 g + 10% = 22 g of beans (220 scaled).
    expect(balances[beans.variants.first.id], equals(10 * scale - 220));
  });

  test('7. Deleting the recipe returns the product to its old behaviour',
      () async {
    await defineLatteRecipe();

    final recipes = await restaurantRepo.getRecipes(
      accessContext: ownerContext,
      companyId: company.id,
      warehouseIdForCosting: warehouseId,
    );
    final recipe = recipes.getOrElse((_) => const <ProductRecipeEntity>[]).first;

    final deleted = await restaurantRepo.deleteProductRecipe(
      accessContext: ownerContext,
      companyId: company.id,
      recipeId: recipe.id,
    );
    expect(deleted.isRight(), isTrue);

    final after = await restaurantRepo.getRecipes(
      accessContext: ownerContext,
      companyId: company.id,
      warehouseIdForCosting: warehouseId,
    );
    expect(after.getOrElse((_) => const <ProductRecipeEntity>[]), isEmpty);

    final sale = await posRepo.createCashSale(
      accessContext: ownerContext,
      companyId: company.id,
      branchId: branchId,
      warehouseId: warehouseId,
      cashierNameSnapshot: 'كاشير البار',
      currencyCode: 'SAR',
      cartItems: [await latteLine(1)],
      invoiceDiscountMinor: 0,
      paidCashMinor: 2300,
      idempotencyKey: 'sale-latte-after-delete',
    );
    expect(sale.isRight(), isTrue);

    final balances = await currentBalances();
    expect(balances[beans.variants.first.id], equals(10 * scale));
    expect(balances[milk.variants.first.id], equals(50 * scale));
  });

  test('8. An ingredient that is not a product of the company is refused',
      () async {
    final res = await restaurantRepo.saveProductRecipe(
      accessContext: ownerContext,
      companyId: company.id,
      productId: latte.product.id,
      variantId: latte.variants.first.id,
      nameAr: 'توليفة بمكون غريب',
      yieldQuantityScaled: scale,
      ingredients: [
        RecipeIngredientInput(
          ingredientProductId: 'prd-does-not-exist',
          ingredientVariantId: 'var-does-not-exist',
          ingredientUnitId: grmUnit.id,
          conversionFactorScaled: 10,
          quantityScaled: 10 * scale,
        ),
      ],
      warehouseIdForCosting: warehouseId,
    );
    expect(res.isLeft(), isTrue);
    final failure = res.getLeft().toNullable()!;
    expect(failure.code, equals('ERR_RECIPE_INGREDIENT_NOT_FOUND'));
  });
}
