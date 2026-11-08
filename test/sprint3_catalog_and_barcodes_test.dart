import 'package:drift/drift.dart' hide isNotNull;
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

void main() {
  late AppDatabase db;
  late CompanyRepositoryImpl companyRepository;
  late CatalogRepositoryImpl catalogRepository;
  late ManageCatalogUseCases catalogUseCases;

  late String companyAId;
  late String branchAId;
  late String warehouseAId;
  late AccessContext ownerAContext;

  late String companyBId;
  late AccessContext ownerBContext;

  setUp(() async {
    db = AppDatabase.forTesting();
    companyRepository = CompanyRepositoryImpl(db);
    catalogRepository = CatalogRepositoryImpl(db);
    catalogUseCases = ManageCatalogUseCases(catalogRepository);
    const hasher = PasswordHasher();

    final setupUseCase = CreateInitialCompanyUseCase(companyRepository, hasher);

    final bundleA = (await setupUseCase.execute(
      companyCode: 'COMP-A',
      companyNameAr: 'شركة النور للتجارة',
      baseCurrency: 'SAR',
      mainBranchNameAr: 'الفرع الرئيسي - الرياض',
      invoicePrefix: 'RYD',
      defaultWarehouseNameAr: 'المستودع المركزي',
      adminUsername: 'admin_a',
      adminFullName: 'مدير شركة النور',
      adminPassword: 'Password123!',
    ))
        .getRight()
        .toNullable()!;

    companyAId = bundleA.company.id;
    branchAId = bundleA.mainBranch.id;
    warehouseAId = bundleA.defaultWarehouse.id;
    ownerAContext = AccessContext(
      actorUserId: 'admin_a_id',
      actorCompanyId: companyAId,
      roleCode: RoleCodes.owner,
      isActorActive: true,
      grantedPermissions: PermissionKeys.allPermissions.toSet(),
      permittedBranchIds: {branchAId},
    );

    final bundleB = (await setupUseCase.execute(
      companyCode: 'COMP-B',
      companyNameAr: 'شركة الأفق للملابس',
      baseCurrency: 'SAR',
      mainBranchNameAr: 'فرع جدة',
      invoicePrefix: 'JED',
      defaultWarehouseNameAr: 'مستودع جدة',
      adminUsername: 'admin_b',
      adminFullName: 'مدير شركة الأفق',
      adminPassword: 'Password123!',
    ))
        .getRight()
        .toNullable()!;

    companyBId = bundleB.company.id;
    ownerBContext = AccessContext(
      actorUserId: 'admin_b_id',
      actorCompanyId: companyBId,
      roleCode: RoleCodes.owner,
      isActorActive: true,
      grantedPermissions: PermissionKeys.allPermissions.toSet(),
      permittedBranchIds: {bundleB.mainBranch.id},
    );
  });

  tearDown(() async {
    await db.close();
  });

  group('Sprint 3 — Product Catalog, Barcodes, Units & Company Isolation', () {
    test('1. Default units (PCS, BOX, CTN, KG) are seeded per company', () async {
      final unitsA = (await catalogRepository.getUnits(
        accessContext: ownerAContext,
        companyId: companyAId,
      ))
          .getRight()
          .toNullable()!;
      expect(unitsA.map((u) => u.code), containsAll(['PCS', 'BOX', 'CTN', 'KG']));
    });

    test('2. Duplicate internal product code (SKU) within the same company is rejected', () async {
      final units = (await catalogRepository.getUnits(
        accessContext: ownerAContext,
        companyId: companyAId,
      ))
          .getRight()
          .toNullable()!;
      final pcsUnit = units.firstWhere((u) => u.code == 'PCS');

      final first = await catalogUseCases.createProduct(
        accessContext: ownerAContext,
        companyId: companyAId,
        baseUnitId: pcsUnit.id,
        baseUnitAllowsDecimals: pcsUnit.allowDecimalQty,
        sku: 'milk-001',
        nameAr: 'حليب طازج 1 لتر',
        purchasePriceMinor: 450,
        salePriceMinor: 600,
        minSalePriceMinor: 550,
        reorderLevelScaled: 100000,
      );
      expect(first.isRight(), isTrue);

      final duplicate = await catalogUseCases.createProduct(
        accessContext: ownerAContext,
        companyId: companyAId,
        baseUnitId: pcsUnit.id,
        baseUnitAllowsDecimals: pcsUnit.allowDecimalQty,
        sku: 'MILK-001',
        nameAr: 'حليب مكرر',
        purchasePriceMinor: 400,
        salePriceMinor: 550,
        minSalePriceMinor: 500,
        reorderLevelScaled: 50000,
      );
      expect(duplicate.isLeft(), isTrue);
    });

    test('3. Barcode validation, uniqueness within company, and multi-barcode per product', () async {
      final units = (await catalogRepository.getUnits(
        accessContext: ownerAContext,
        companyId: companyAId,
      ))
          .getRight()
          .toNullable()!;
      final pcsUnit = units.firstWhere((u) => u.code == 'PCS');
      final boxUnit = units.firstWhere((u) => u.code == 'BOX');

      final created = (await catalogUseCases.createProduct(
        accessContext: ownerAContext,
        companyId: companyAId,
        baseUnitId: pcsUnit.id,
        baseUnitAllowsDecimals: pcsUnit.allowDecimalQty,
        sku: 'JUICE-100',
        nameAr: 'عصير برتقال طبيعي',
        purchasePriceMinor: 200,
        salePriceMinor: 300,
        minSalePriceMinor: 250,
        reorderLevelScaled: 200000,
        primaryBarcode: '6281000000101',
      ))
          .getRight()
          .toNullable()!;

      // Add a second barcode on the same product for a 12-pack BOX
      final secondBarcode = await catalogUseCases.addBarcode(
        accessContext: ownerAContext,
        companyId: companyAId,
        productId: created.product.id,
        variantId: created.variants.first.id,
        unitId: boxUnit.id,
        baseUnitAllowsDecimals: pcsUnit.allowDecimalQty,
        rawBarcode: '6281000000102',
        conversionFactorScaled: 12 * AppConstants.quantityScaleFactor,
        unitPurchasePriceMinor: 2200,
        unitSalePriceMinor: 3400,
      );
      expect(secondBarcode.isRight(), isTrue);

      // Reject duplicate barcode inside the same company
      final dupBarcode = await catalogUseCases.addBarcode(
        accessContext: ownerAContext,
        companyId: companyAId,
        productId: created.product.id,
        variantId: created.variants.first.id,
        unitId: pcsUnit.id,
        baseUnitAllowsDecimals: pcsUnit.allowDecimalQty,
        rawBarcode: '6281000000101',
        conversionFactorScaled: AppConstants.quantityScaleFactor,
        unitPurchasePriceMinor: 200,
        unitSalePriceMinor: 300,
      );
      expect(dupBarcode.isLeft(), isTrue);

      // Resolve both barcodes and verify unit conversion & effective price
      final resolvedPiece = (await catalogRepository.resolveBarcode(
        accessContext: ownerAContext,
        companyId: companyAId,
        scannedBarcode: '6281000000101',
      ))
          .getRight()
          .toNullable();
      expect(resolvedPiece, isNotNull);
      expect(resolvedPiece!.barcodeEntry.unitSalePriceMinor, 300);
      expect(resolvedPiece.toBaseQuantityScaled(20000), 20000);

      final resolvedBox = (await catalogRepository.resolveBarcode(
        accessContext: ownerAContext,
        companyId: companyAId,
        scannedBarcode: '6281000000102',
      ))
          .getRight()
          .toNullable();
      expect(resolvedBox, isNotNull);
      expect(resolvedBox!.barcodeEntry.unitSalePriceMinor, 3400);
      expect(resolvedBox.toBaseQuantityScaled(20000), 240000);
    });

    test('4. Editing product metadata does NOT silently alter stock_balances', () async {
      final units = (await catalogRepository.getUnits(
        accessContext: ownerAContext,
        companyId: companyAId,
      ))
          .getRight()
          .toNullable()!;
      final pcsUnit = units.firstWhere((u) => u.code == 'PCS');

      final created = (await catalogUseCases.createProduct(
        accessContext: ownerAContext,
        companyId: companyAId,
        baseUnitId: pcsUnit.id,
        baseUnitAllowsDecimals: pcsUnit.allowDecimalQty,
        sku: 'COFFEE-250G',
        nameAr: 'قهوة عربية فاخرة 250 جرام',
        purchasePriceMinor: 1500,
        salePriceMinor: 2200,
        minSalePriceMinor: 2000,
        reorderLevelScaled: 50000,
      ))
          .getRight()
          .toNullable()!;

      final now = DateTime.now().millisecondsSinceEpoch;
      await db.customStatement(
        '''
        INSERT INTO stock_balances (
          id, company_id, branch_id, warehouse_id, product_id, variant_id,
          quantity_on_hand_scaled, reserved_quantity_scaled, weighted_avg_cost_scaled,
          last_movement_at, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, 0, 1500, ?, ?);
        ''',
        [
          'sb_test_000000000000000000000000001',
          companyAId,
          branchAId,
          warehouseAId,
          created.product.id,
          created.variants.first.id,
          500000,
          now,
          now,
        ],
      );

      final updateRes = await catalogUseCases.updateProductMetadata(
        accessContext: ownerAContext,
        updatedProduct: created.product.copyWith(
          nameAr: 'قهوة عربية ملكية 250 جرام (تحديث)',
          reorderLevelScaled: 80000,
        ),
      );
      expect(updateRes.isRight(), isTrue);

      final stockRows = await db.customSelect(
        'SELECT quantity_on_hand_scaled FROM stock_balances WHERE id = ?',
        variables: [Variable.withString('sb_test_000000000000000000000000001')],
      ).get();
      expect(stockRows.single.read<int>('quantity_on_hand_scaled'), 500000);
    });

    test('5. Company isolation prevents cross-company catalog leakage', () async {
      final unitsA = (await catalogRepository.getUnits(
        accessContext: ownerAContext,
        companyId: companyAId,
      ))
          .getRight()
          .toNullable()!;
      final unitsB = (await catalogRepository.getUnits(
        accessContext: ownerBContext,
        companyId: companyBId,
      ))
          .getRight()
          .toNullable()!;

      const sharedBarcode = '6289999999999';

      await catalogUseCases.createProduct(
        accessContext: ownerAContext,
        companyId: companyAId,
        baseUnitId: unitsA.first.id,
        baseUnitAllowsDecimals: false,
        sku: 'WATER-330',
        nameAr: 'مياه صحية - شركة النور',
        purchasePriceMinor: 50,
        salePriceMinor: 100,
        primaryBarcode: sharedBarcode,
      );

      await catalogUseCases.createProduct(
        accessContext: ownerBContext,
        companyId: companyBId,
        baseUnitId: unitsB.first.id,
        baseUnitAllowsDecimals: false,
        sku: 'WATER-330',
        nameAr: 'مياه صحية - شركة الأفق',
        purchasePriceMinor: 60,
        salePriceMinor: 120,
        primaryBarcode: sharedBarcode,
      );

      final crossQueryAttempt = await catalogRepository.searchProducts(
        accessContext: ownerAContext,
        companyId: companyBId,
      );
      expect(crossQueryAttempt.isLeft(), isTrue);
    });
  });
}
