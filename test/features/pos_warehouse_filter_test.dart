import 'package:flutter_test/flutter_test.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/database/app_database.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/core/security/password_hasher.dart';
import 'package:bizflow/features/catalog_and_products/data/repositories/catalog_repository_impl.dart';
import 'package:bizflow/features/catalog_and_products/domain/entities/catalog_entities.dart';
import 'package:bizflow/features/catalog_and_products/domain/usecases/manage_catalog_usecases.dart';
import 'package:bizflow/features/company_and_branches/data/repositories/company_repository_impl.dart';
import 'package:bizflow/features/company_and_branches/domain/usecases/create_initial_company_usecase.dart';
import 'package:bizflow/features/pos_and_sales/presentation/controllers/pos_controller.dart';

/// Proves the POS warehouse filter: a product is sellable from a warehouse only
/// when it holds a stock balance row in that warehouse, sold-out rows still show,
/// and a product that is not stocked anywhere in the selected warehouse is
/// reachable through the explicit "show unstocked" path instead of vanishing.
void main() {
  late AppDatabase db;
  late CompanyRepositoryImpl companyRepository;
  late CatalogRepositoryImpl catalogRepository;
  late ManageCatalogUseCases catalogUseCases;

  late String companyId;
  late String mainBranchId;
  late String mainWarehouseId;
  late String northBranchId;
  late String northWarehouseId;
  late AccessContext ownerContext;
  late String pcsUnitId;
  final variantByProduct = <String, String>{};

  Future<String> createProduct(String sku, String nameAr) async {
    final res = await catalogUseCases.createProduct(
      accessContext: ownerContext,
      companyId: companyId,
      baseUnitId: pcsUnitId,
      baseUnitAllowsDecimals: false,
      sku: sku,
      nameAr: nameAr,
      purchasePriceMinor: 700,
      salePriceMinor: 1000,
      minSalePriceMinor: 900,
    );
    final aggregate = res.getRight().toNullable()!;
    variantByProduct[aggregate.product.id] = aggregate.variants.first.id;
    return aggregate.product.id;
  }

  void stock(String productId, String branchId, String warehouseId, int qtyScaled) {
    db.rawDb.execute(
      '''
      INSERT INTO stock_balances (
        id, company_id, branch_id, warehouse_id, product_id, variant_id,
        quantity_on_hand_scaled, last_movement_at, updated_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?);
      ''',
      [
        'sb-$warehouseId-$productId',
        companyId,
        branchId,
        warehouseId,
        productId,
        variantByProduct[productId] ?? '$productId-var',
        qtyScaled,
        DateTime.now().millisecondsSinceEpoch,
        DateTime.now().millisecondsSinceEpoch,
      ],
    );
  }

  Future<List<String>> namesInWarehouse(String? warehouseId) async {
    final res = await catalogRepository.searchProducts(
      accessContext: ownerContext,
      companyId: companyId,
      filter: ProductFilterQuery(activeOnly: true, warehouseId: warehouseId),
    );
    return res.getRight().toNullable()!.map((a) => a.product.nameAr).toList()
      ..sort();
  }

  setUp(() async {
    db = AppDatabase.forTesting();
    companyRepository = CompanyRepositoryImpl(db);
    catalogRepository = CatalogRepositoryImpl(db);
    catalogUseCases = ManageCatalogUseCases(catalogRepository);
    await db.initializeDatabase();

    final bundle = (await CreateInitialCompanyUseCase(
      companyRepository,
      const PasswordHasher(),
    ).execute(
      companyCode: 'POS-WH',
      companyNameAr: 'شركة رواج',
      baseCurrency: 'SAR',
      mainBranchNameAr: 'الفرع الرئيسي',
      invoicePrefix: 'RAW',
      defaultWarehouseNameAr: 'المستودع الرئيسي',
      adminUsername: 'owner_wh',
      adminFullName: 'مالك الشركة',
      adminPassword: 'Password123!',
    ))
        .getRight()
        .toNullable()!;

    companyId = bundle.company.id;
    mainBranchId = bundle.mainBranch.id;
    mainWarehouseId = bundle.defaultWarehouse.id;
    ownerContext = AccessContext(
      actorUserId: 'owner-wh-id',
      actorCompanyId: companyId,
      roleCode: RoleCodes.owner,
      isActorActive: true,
      grantedPermissions: PermissionKeys.allPermissions.toSet(),
      permittedBranchIds: {mainBranchId},
    );

    // Second branch + its own warehouse, inserted the way the branch screen does.
    northBranchId = 'br-north';
    northWarehouseId = 'wh-north';
    final now = DateTime.now().millisecondsSinceEpoch;
    db.rawDb.execute(
      '''
      INSERT INTO branches (
        id, company_id, code, name_ar, name_en, invoice_prefix,
        is_main_branch, is_active, created_at, updated_at
      ) VALUES (?, ?, 'BR-NORTH', 'فرع الشمال', 'North', 'NTH', 0, 1, ?, ?);
      ''',
      [northBranchId, companyId, now, now],
    );
    db.rawDb.execute(
      '''
      INSERT INTO warehouses (
        id, company_id, branch_id, code, name_ar, name_en,
        is_default_pos_warehouse, is_active, created_at, updated_at
      ) VALUES (?, ?, ?, 'WH-NORTH', 'مستودع الشمال', 'North WH', 1, 1, ?, ?);
      ''',
      [northWarehouseId, companyId, northBranchId, now, now],
    );

    final units = (await catalogRepository.getUnits(
      accessContext: ownerContext,
      companyId: companyId,
    ))
        .getRight()
        .toNullable()!;
    pcsUnitId = units.firstWhere((u) => u.code == 'PCS').id;
  });

  tearDown(() async {
    await db.close();
  });

  test('main warehouse shows only its own stocked products, another warehouse shows only its own',
      () async {
    final coffee = await createProduct('WH-COF-1', 'قهوة هرري');
    final cardamom = await createProduct('WH-CARD-2', 'هيل جامبو');
    final northOnly = await createProduct('WH-NORTH-3', 'تمر سكري');
    await createProduct('WH-NONE-4', 'صنف بدون رصيد');

    stock(coffee, mainBranchId, mainWarehouseId, 30000);
    stock(cardamom, mainBranchId, mainWarehouseId, 12000);
    stock(northOnly, northBranchId, northWarehouseId, 5000);

    expect(await namesInWarehouse(mainWarehouseId), ['قهوة هرري', 'هيل جامبو']);
    expect(await namesInWarehouse(northWarehouseId), ['تمر سكري']);
  });

  test('a sold-out product (zero balance) still appears in its warehouse', () async {
    final coffee = await createProduct('WH-COF-1', 'قهوة هرري');
    stock(coffee, mainBranchId, mainWarehouseId, 0);

    expect(await namesInWarehouse(mainWarehouseId), ['قهوة هرري']);
  });

  test('a product with no stock row in any warehouse is hidden by default and reachable unfiltered',
      () async {
    final coffee = await createProduct('WH-COF-1', 'قهوة هرري');
    await createProduct('WH-NONE-4', 'صنف بدون رصيد');
    stock(coffee, mainBranchId, mainWarehouseId, 30000);

    // Default POS behaviour: only what this warehouse can sell.
    expect(await namesInWarehouse(mainWarehouseId), ['قهوة هرري']);
    // Explicit "show every product" path (the POS toggle passes warehouseId: null).
    expect(await namesInWarehouse(null), ['صنف بدون رصيد', 'قهوة هرري']);
  });

  test('stock in one warehouse never leaks into another warehouse of the same company', () async {
    final coffee = await createProduct('WH-COF-1', 'قهوة هرري');
    stock(coffee, mainBranchId, mainWarehouseId, 30000);

    expect(await namesInWarehouse(northWarehouseId), isEmpty);
  });

  test('warehouse list for a branch returns only that branch warehouses', () async {
    final all = (await companyRepository.getWarehousesByCompany(
      companyId,
      accessContext: ownerContext,
    ))
        .getRight()
        .toNullable()!;
    expect(all.map((w) => w.id).toSet(), {mainWarehouseId, northWarehouseId});

    final mainOnly = (await companyRepository.getWarehousesByCompany(
      companyId,
      branchId: mainBranchId,
      accessContext: ownerContext,
    ))
        .getRight()
        .toNullable()!;
    expect(mainOnly.map((w) => w.id).toList(), [mainWarehouseId]);
  });

  test('POS opens on the default POS warehouse of the user branch, not on an arbitrary one',
      () async {
    final warehouses = (await companyRepository.getWarehousesByCompany(
      companyId,
      accessContext: ownerContext,
    ))
        .getRight()
        .toNullable()!;

    final resolved = resolvePosWarehouseId(
      warehouses: warehouses,
      preferredBranchId: northBranchId,
      previousWarehouseId: null,
    );
    expect(resolved, northWarehouseId);

    // A still-valid previous choice wins over the branch default.
    expect(
      resolvePosWarehouseId(
        warehouses: warehouses,
        preferredBranchId: northBranchId,
        previousWarehouseId: mainWarehouseId,
      ),
      mainWarehouseId,
    );
  });
}
