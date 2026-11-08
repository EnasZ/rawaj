import 'package:flutter_test/flutter_test.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/database/app_database.dart';
import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/password_hasher.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/core/utils/id_generator.dart';
import 'package:bizflow/features/catalog_and_products/data/repositories/catalog_repository_impl.dart';
import 'package:bizflow/features/catalog_and_products/domain/entities/catalog_entities.dart';
import 'package:bizflow/features/catalog_and_products/domain/usecases/manage_catalog_usecases.dart';
import 'package:bizflow/features/company_and_branches/data/repositories/company_repository_impl.dart';
import 'package:bizflow/features/company_and_branches/domain/entities/company_entity.dart';
import 'package:bizflow/features/company_and_branches/domain/usecases/create_initial_company_usecase.dart';
import 'package:bizflow/features/inventory/data/repositories/inventory_repository_impl.dart';
import 'package:bizflow/features/inventory/domain/usecases/manage_inventory_usecases.dart';
import 'package:bizflow/features/pos_and_sales/data/repositories/pos_repository_impl.dart';
import 'package:bizflow/features/pos_and_sales/domain/entities/pos_entities.dart';
import 'package:bizflow/features/pos_and_sales/domain/services/i_receipt_printer_service.dart';
import 'package:bizflow/features/pos_and_sales/domain/usecases/manage_pos_usecases.dart';

void main() {
  late AppDatabase db;
  late CompanyRepositoryImpl companyRepo;
  late CatalogRepositoryImpl catalogRepo;
  late ManageCatalogUseCases catalogUseCases;
  late InventoryRepositoryImpl inventoryRepo;
  late ManageInventoryUseCases inventoryUseCases;
  late PosRepositoryImpl posRepo;
  late LocalThermalReceiptPrinterService printerService;
  late ManagePosUseCases posUseCases;

  late CompanyEntity companyA;
  late String branchAId;
  late String warehouseAId;
  late AccessContext ownerContext;
  late AccessContext cashierContext;

  late UnitOfMeasureEntity pcsUnit;
  late UnitOfMeasureEntity boxUnit;
  late ProductAggregate productCoffee;
  late ProductAggregate productMilk;

  setUp(() async {
    db = AppDatabase.forTesting();
    companyRepo = CompanyRepositoryImpl(db);
    catalogRepo = CatalogRepositoryImpl(db);
    catalogUseCases = ManageCatalogUseCases(catalogRepo);
    inventoryRepo = InventoryRepositoryImpl(db);
    inventoryUseCases = ManageInventoryUseCases(inventoryRepo);
    posRepo = PosRepositoryImpl(db, inventoryRepo);
    printerService = LocalThermalReceiptPrinterService();
    posUseCases = ManagePosUseCases(posRepo, printerService);

    const hasher = PasswordHasher();
    final setupUseCase = CreateInitialCompanyUseCase(companyRepo, hasher);

    final bundle = (await setupUseCase.execute(
      companyCode: 'COMP-POS-A',
      companyNameAr: 'أسواق النخبة التجارية',
      baseCurrency: 'SAR',
      allowNegativeStock: false,
      mainBranchNameAr: 'فرع الرياض الرئيسي',
      invoicePrefix: 'RYD',
      defaultWarehouseNameAr: 'مستودع صالة المبيعات',
      adminUsername: 'owner_pos',
      adminFullName: 'المدير العام',
      adminPassword: 'Password123!',
    ))
        .getRight()
        .toNullable()!;

    companyA = bundle.company;
    branchAId = bundle.mainBranch.id;
    warehouseAId = bundle.defaultWarehouse.id;

    ownerContext = AccessContext(
      actorUserId: bundle.adminUser.id,
      actorCompanyId: companyA.id,
      roleCode: RoleCodes.owner,
      isActorActive: true,
      grantedPermissions: PermissionKeys.allPermissions.toSet(),
      permittedBranchIds: {branchAId},
    );

    cashierContext = AccessContext(
      actorUserId: bundle.adminUser.id,
      actorCompanyId: companyA.id,
      roleCode: RoleCodes.cashier,
      isActorActive: true,
      grantedPermissions: {
        PermissionKeys.catalogView,
        PermissionKeys.posOperate,
      },
      permittedBranchIds: {branchAId},
    );

    final units = (await catalogRepo.getUnits(
      accessContext: ownerContext,
      companyId: companyA.id,
    ))
        .getRight()
        .toNullable()!;
    pcsUnit = units.firstWhere((u) => u.code == 'PCS');
    boxUnit = units.firstWhere((u) => u.code == 'BOX');

    productCoffee = (await catalogUseCases.createProduct(
      accessContext: ownerContext,
      companyId: companyA.id,
      baseUnitId: pcsUnit.id,
      baseUnitAllowsDecimals: pcsUnit.allowDecimalQty,
      sku: 'COF-250G',
      nameAr: 'بن عربي فاخر 250 جرام',
      purchasePriceMinor: 1500, // 15.00 SAR
      salePriceMinor: 2500, // 25.00 SAR
      primaryBarcode: '6281000000111',
      reorderLevelScaled: 5 * AppConstants.quantityScaleFactor,
    ))
        .getRight()
        .toNullable()!;

    productMilk = (await catalogUseCases.createProduct(
      accessContext: ownerContext,
      companyId: companyA.id,
      baseUnitId: pcsUnit.id,
      baseUnitAllowsDecimals: pcsUnit.allowDecimalQty,
      sku: 'MLK-1L',
      nameAr: 'حليب طازج كامل الدسم 1 لتر',
      purchasePriceMinor: 500, // 5.00 SAR
      salePriceMinor: 800, // 8.00 SAR
      primaryBarcode: '6281000000222',
      reorderLevelScaled: 10 * AppConstants.quantityScaleFactor,
      additionalBarcodes: [
        BarcodeInputSpec(
          unitId: boxUnit.id,
          barcode: '6281000000229',
          conversionFactorScaled: 12 * AppConstants.quantityScaleFactor,
          unitPurchasePriceMinor: 5500,
          unitSalePriceMinor: 9000, // 90.00 SAR per box of 12
        ),
      ],
    ))
        .getRight()
        .toNullable()!;

    // Seed initial stock: 50 PCS Coffee, 100 PCS Milk
    await inventoryUseCases.recordReceiptOrIssue(
      accessContext: ownerContext,
      companyId: companyA.id,
      branchId: branchAId,
      warehouseId: warehouseAId,
      productId: productCoffee.product.id,
      variantId: productCoffee.variants.first.id,
      unitId: pcsUnit.id,
      isReceipt: true,
      conversionFactorScaled: AppConstants.quantityScaleFactor,
      enteredQuantityScaled: 50 * AppConstants.quantityScaleFactor,
      unitCostMinor: 1500,
      idempotencyKey: 'seed-coffee-50',
    );

    await inventoryUseCases.recordReceiptOrIssue(
      accessContext: ownerContext,
      companyId: companyA.id,
      branchId: branchAId,
      warehouseId: warehouseAId,
      productId: productMilk.product.id,
      variantId: productMilk.variants.first.id,
      unitId: pcsUnit.id,
      isReceipt: true,
      conversionFactorScaled: AppConstants.quantityScaleFactor,
      enteredQuantityScaled: 100 * AppConstants.quantityScaleFactor,
      unitCostMinor: 500,
      idempotencyKey: 'seed-milk-100',
    );
  });

  tearDown(() async {
    await db.close();
  });

  group('Sprint 5 — POS, Sales, Returns, Idempotency & Receipts', () {
    test(
      '1. Correct cart totals calculation with line-level discounts, pro-rata invoice discount, and cash change due',
      () async {
        // 2x Coffee @ 25.00 = 50.00 SAR, line discount = 5.00 SAR -> 45.00 SAR
        // 5x Milk   @ 8.00  = 40.00 SAR, line discount = 0.00 SAR -> 40.00 SAR
        // Subtotal = 90.00 (9000), Line Discounts = 5.00 (500), After Line Disc = 85.00 (8500)
        // Invoice Discount = 5.00 (500) -> Net Total (Tax Inclusive 15%) = 80.00 (8000)
        final cart = [
          PosCartItem(
            cartLineKey: '${productCoffee.variants.first.id}_${pcsUnit.id}',
            product: productCoffee.product,
            variant: productCoffee.variants.first,
            unit: pcsUnit,
            barcode: '6281000000111',
            quantityScaled: 2 * AppConstants.quantityScaleFactor,
            unitPriceMinor: 2500,
            lineDiscountMinor: 500,
          ),
          PosCartItem(
            cartLineKey: '${productMilk.variants.first.id}_${pcsUnit.id}',
            product: productMilk.product,
            variant: productMilk.variants.first,
            unit: pcsUnit,
            barcode: '6281000000222',
            quantityScaled: 5 * AppConstants.quantityScaleFactor,
            unitPriceMinor: 800,
            lineDiscountMinor: 0,
          ),
        ];

        final totals = PosCartTotals.calculate(
          items: cart,
          invoiceDiscountMinor: 500,
        );

        expect(totals.subtotalMinor, 9000);
        expect(totals.lineDiscountsTotalMinor, 500);
        expect(totals.invoiceDiscountMinor, 500);
        expect(totals.netTotalMinor, 8000);
        expect(
          totals.calculatedLines[0].allocatedInvoiceDiscountMinor +
              totals.calculatedLines[1].allocatedInvoiceDiscountMinor,
          500,
        );

        final checkoutRes = await posUseCases.checkoutCashSale(
          accessContext: cashierContext,
          companyId: companyA.id,
          companyNameAr: companyA.nameAr,
          companyTaxNumber: companyA.taxNumber,
          branchId: branchAId,
          warehouseId: warehouseAId,
          cashierNameSnapshot: 'أحمد الكاشير',
          currencyCode: 'SAR',
          cartItems: cart,
          invoiceDiscountMinor: 500,
          paidCashMinor: 10000, // Paid 100.00 SAR
          idempotencyKey: 'pos-checkout-001',
        );

        expect(checkoutRes.isRight(), isTrue);
        final outcome = checkoutRes.getRight().toNullable()!;
        expect(outcome.invoice.invoiceNumber, 'RYD-INV-000001');
        expect(outcome.invoice.subtotalMinor, 9000);
        expect(outcome.invoice.lineDiscountsTotalMinor, 500);
        expect(outcome.invoice.invoiceDiscountMinor, 500);
        expect(outcome.invoice.netTotalMinor, 8000);
        expect(outcome.invoice.paidCashMinor, 10000);
        expect(outcome.invoice.changeDueMinor, 2000); // 20.00 SAR change due
        expect(outcome.receipt, isNotNull);
      },
    );

    test(
      '2. Duplicate checkout prevention: double-tapping checkout with same idempotencyKey creates exactly 1 invoice, 1 stock deduction, and 1 cash movement',
      () async {
        final cart = [
          PosCartItem(
            cartLineKey: '${productCoffee.variants.first.id}_${pcsUnit.id}',
            product: productCoffee.product,
            variant: productCoffee.variants.first,
            unit: pcsUnit,
            quantityScaled: 3 * AppConstants.quantityScaleFactor,
            unitPriceMinor: 2500,
          ),
        ];

        final firstTap = await posUseCases.checkoutCashSale(
          accessContext: cashierContext,
          companyId: companyA.id,
          companyNameAr: companyA.nameAr,
          branchId: branchAId,
          warehouseId: warehouseAId,
          cashierNameSnapshot: 'أحمد الكاشير',
          currencyCode: 'SAR',
          cartItems: cart,
          invoiceDiscountMinor: 0,
          paidCashMinor: 7500,
          idempotencyKey: 'double-tap-idem-key-99',
        );

        final secondTap = await posUseCases.checkoutCashSale(
          accessContext: cashierContext,
          companyId: companyA.id,
          companyNameAr: companyA.nameAr,
          branchId: branchAId,
          warehouseId: warehouseAId,
          cashierNameSnapshot: 'أحمد الكاشير',
          currencyCode: 'SAR',
          cartItems: cart,
          invoiceDiscountMinor: 0,
          paidCashMinor: 7500,
          idempotencyKey: 'double-tap-idem-key-99',
        );

        expect(firstTap.isRight(), isTrue);
        expect(secondTap.isRight(), isTrue);

        final inv1 = firstTap.getRight().toNullable()!.invoice;
        final inv2 = secondTap.getRight().toNullable()!.invoice;
        expect(inv1.id, inv2.id);
        expect(inv1.invoiceNumber, inv2.invoiceNumber);

        // Verify inventory was deducted only once: 50 - 3 = 47 PCS
        final balances = (await inventoryRepo.getStockBalances(
          accessContext: ownerContext,
          companyId: companyA.id,
          warehouseId: warehouseAId,
          productId: productCoffee.product.id,
        ))
            .getRight()
            .toNullable()!;
        expect(
          balances.first.onHandScaled,
          47 * AppConstants.quantityScaleFactor,
        );

        // Verify only 1 cash movement exists
        final cashMovements = (await posRepo.getCashMovements(
          accessContext: ownerContext,
          companyId: companyA.id,
          branchId: branchAId,
        ))
            .getRight()
            .toNullable()!;
        expect(cashMovements.length, 1);
        expect(cashMovements.first.amountMinor, 7500);
      },
    );

    test(
      '3. Transaction rollback on insufficient stock: multi-line sale where line 2 exceeds stock rolls back line 1 stock, invoice, and cash movement completely',
      () async {
        // Line 1: 2 PCS Coffee (Available: 50 PCS - valid)
        // Line 2: 500 PCS Milk (Available: 100 PCS - insufficient!)
        final cart = [
          PosCartItem(
            cartLineKey: '${productCoffee.variants.first.id}_${pcsUnit.id}',
            product: productCoffee.product,
            variant: productCoffee.variants.first,
            unit: pcsUnit,
            quantityScaled: 2 * AppConstants.quantityScaleFactor,
            unitPriceMinor: 2500,
          ),
          PosCartItem(
            cartLineKey: '${productMilk.variants.first.id}_${pcsUnit.id}',
            product: productMilk.product,
            variant: productMilk.variants.first,
            unit: pcsUnit,
            quantityScaled: 500 * AppConstants.quantityScaleFactor,
            unitPriceMinor: 800,
          ),
        ];

        final res = await posUseCases.checkoutCashSale(
          accessContext: cashierContext,
          companyId: companyA.id,
          companyNameAr: companyA.nameAr,
          branchId: branchAId,
          warehouseId: warehouseAId,
          cashierNameSnapshot: 'أحمد الكاشير',
          currencyCode: 'SAR',
          cartItems: cart,
          invoiceDiscountMinor: 0,
          paidCashMinor: 500000,
          idempotencyKey: 'rollback-test-key',
        );

        expect(res.isLeft(), isTrue);
        final failure = res.getLeft().toNullable()!;
        expect(failure, isA<InsufficientStockFailure>());

        // Verify Coffee stock was NOT deducted (still 50 PCS)
        final balances = (await inventoryRepo.getStockBalances(
          accessContext: ownerContext,
          companyId: companyA.id,
          warehouseId: warehouseAId,
          productId: productCoffee.product.id,
        ))
            .getRight()
            .toNullable()!;
        expect(
          balances.first.onHandScaled,
          50 * AppConstants.quantityScaleFactor,
        );

        // Verify NO sales invoice and NO cash movement were saved
        final history = (await posRepo.getSalesHistory(
          accessContext: ownerContext,
          companyId: companyA.id,
        ))
            .getRight()
            .toNullable()!;
        expect(history, isEmpty);

        final cash = (await posRepo.getCashMovements(
          accessContext: ownerContext,
          companyId: companyA.id,
        ))
            .getRight()
            .toNullable()!;
        expect(cash, isEmpty);
      },
    );

    test(
      '4. Barcode pack conversion & historical snapshot preservation after product catalog edits',
      () async {
        // Resolve Milk Box barcode (1 Box = 12 PCS, 90.00 SAR)
        final resolved = (await catalogRepo.resolveBarcode(
          accessContext: cashierContext,
          companyId: companyA.id,
          barcode: '6281000000229',
        ))
            .getRight()
            .toNullable()!;

        final cart = [
          PosCartItem(
            cartLineKey: '${resolved.variant.id}_${resolved.unit.id}',
            product: resolved.product,
            variant: resolved.variant,
            unit: resolved.unit,
            barcode: resolved.barcodeEntry.barcode,
            conversionFactorScaled:
                resolved.barcodeEntry.conversionFactorScaled,
            quantityScaled: 2 * AppConstants.quantityScaleFactor, // 2 Boxes = 24 PCS
            unitPriceMinor: resolved.barcodeEntry.unitSalePriceMinor, // 9000
          ),
        ];

        final saleRes = await posUseCases.checkoutCashSale(
          accessContext: cashierContext,
          companyId: companyA.id,
          companyNameAr: companyA.nameAr,
          branchId: branchAId,
          warehouseId: warehouseAId,
          cashierNameSnapshot: 'خالد الكاشير',
          currencyCode: 'SAR',
          cartItems: cart,
          invoiceDiscountMinor: 0,
          paidCashMinor: 18000,
          idempotencyKey: 'pack-sale-001',
        );
        expect(saleRes.isRight(), isTrue);
        final savedInv = saleRes.getRight().toNullable()!.invoice;

        // Verify 24 base units (PCS) were deducted: 100 - 24 = 76 PCS
        final milkBal = (await inventoryRepo.getStockBalances(
          accessContext: ownerContext,
          companyId: companyA.id,
          warehouseId: warehouseAId,
          productId: productMilk.product.id,
        ))
            .getRight()
            .toNullable()!;
        expect(
          milkBal.first.onHandScaled,
          76 * AppConstants.quantityScaleFactor,
        );

        // Now rename product and change price in Catalog
        await catalogRepo.updateProduct(
          accessContext: ownerContext,
          product: productMilk.product.copyWith(
            nameAr: 'حليب معدل الاسم الجديد',
          ),
          defaultVariantPriceUpdate: ProductVariantEntity(
            id: productMilk.variants.first.id,
            companyId: companyA.id,
            productId: productMilk.product.id,
            variantCode: productMilk.variants.first.variantCode,
            nameAr: productMilk.variants.first.nameAr,
            purchasePriceMinor: 700,
            salePriceMinor: 1200,
          ),
        );

        // Re-fetch historical invoice from SQLite and verify snapshot is untouched
        final reloaded = (await posRepo.getInvoiceById(
          accessContext: ownerContext,
          companyId: companyA.id,
          invoiceId: savedInv.id,
        ))
            .getRight()
            .toNullable()!;

        expect(
          reloaded.lines.first.productNameArSnapshot,
          'حليب طازج كامل الدسم 1 لتر',
        );
        expect(reloaded.lines.first.unitPriceMinor, 9000);
        expect(reloaded.lines.first.lineNetMinor, 18000);
      },
    );

    test(
      '5. Return workflows: partial return, full return, and strict rejection of returns exceeding sold quantity',
      () async {
        // Sell 5 PCS Coffee @ 25.00 SAR = 125.00 SAR (stock becomes 50 - 5 = 45 PCS)
        final cart = [
          PosCartItem(
            cartLineKey: '${productCoffee.variants.first.id}_${pcsUnit.id}',
            product: productCoffee.product,
            variant: productCoffee.variants.first,
            unit: pcsUnit,
            quantityScaled: 5 * AppConstants.quantityScaleFactor,
            unitPriceMinor: 2500,
          ),
        ];

        final saleOutcome = (await posUseCases.checkoutCashSale(
          accessContext: ownerContext,
          companyId: companyA.id,
          companyNameAr: companyA.nameAr,
          branchId: branchAId,
          warehouseId: warehouseAId,
          cashierNameSnapshot: 'المدير العام',
          currencyCode: 'SAR',
          cartItems: cart,
          invoiceDiscountMinor: 0,
          paidCashMinor: 12500,
          idempotencyKey: 'sale-for-return-001',
        ))
            .getRight()
            .toNullable()!;

        final origLineId = saleOutcome.invoice.lines.first.id;

        // Step A: Partial return of 2 PCS
        final partialReturnRes = await posUseCases.processSalesReturn(
          accessContext: ownerContext,
          companyId: companyA.id,
          companyNameAr: companyA.nameAr,
          originalInvoiceId: saleOutcome.invoice.id,
          cashierNameSnapshot: 'المدير العام',
          returnLines: [
            ReturnLineInput(
              originalLineId: origLineId,
              returnQuantityScaled: 2 * AppConstants.quantityScaleFactor,
            ),
          ],
          idempotencyKey: 'ret-partial-001',
          notes: 'إرجاع جزئي 2 حبة',
        );
        expect(partialReturnRes.isRight(), isTrue);
        final retInv1 = partialReturnRes.getRight().toNullable()!.invoice;
        expect(retInv1.invoiceNumber, 'RYD-RET-000001');
        expect(retInv1.invoiceType, SalesInvoiceType.salesReturn);
        expect(retInv1.netTotalMinor, 5000); // 2 * 25.00 SAR = 50.00 SAR

        // Stock restored by 2 PCS -> 45 + 2 = 47 PCS
        final balAfterPartial = (await inventoryRepo.getStockBalances(
          accessContext: ownerContext,
          companyId: companyA.id,
          warehouseId: warehouseAId,
          productId: productCoffee.product.id,
        ))
            .getRight()
            .toNullable()!;
        expect(
          balAfterPartial.first.onHandScaled,
          47 * AppConstants.quantityScaleFactor,
        );

        // Original invoice status is now PARTIALLY_RETURNED with 3 PCS remaining returnable
        final updatedOrig = (await posRepo.getInvoiceById(
          accessContext: ownerContext,
          companyId: companyA.id,
          invoiceId: saleOutcome.invoice.id,
        ))
            .getRight()
            .toNullable()!;
        expect(updatedOrig.status, SalesInvoiceStatus.partiallyReturned);
        expect(
          updatedOrig.lines.first.remainingReturnableQtyScaled,
          3 * AppConstants.quantityScaleFactor,
        );

        // Step B: Attempt to return 4 PCS (exceeds remaining 3 PCS!) -> MUST FAIL
        final excessiveReturnRes = await posUseCases.processSalesReturn(
          accessContext: ownerContext,
          companyId: companyA.id,
          companyNameAr: companyA.nameAr,
          originalInvoiceId: saleOutcome.invoice.id,
          cashierNameSnapshot: 'المدير العام',
          returnLines: [
            ReturnLineInput(
              originalLineId: origLineId,
              returnQuantityScaled: 4 * AppConstants.quantityScaleFactor,
            ),
          ],
          idempotencyKey: 'ret-excessive-002',
        );
        expect(excessiveReturnRes.isLeft(), isTrue);
        expect(
          excessiveReturnRes.getLeft().toNullable()!.code,
          'ERR_RETURN_QTY_EXCEEDS_SOLD',
        );

        // Step C: Return remaining 3 PCS -> Original invoice becomes RETURNED, stock back to 50 PCS
        final finalReturnRes = await posUseCases.processSalesReturn(
          accessContext: ownerContext,
          companyId: companyA.id,
          companyNameAr: companyA.nameAr,
          originalInvoiceId: saleOutcome.invoice.id,
          cashierNameSnapshot: 'المدير العام',
          returnLines: [
            ReturnLineInput(
              originalLineId: origLineId,
              returnQuantityScaled: 3 * AppConstants.quantityScaleFactor,
            ),
          ],
          idempotencyKey: 'ret-final-003',
        );
        expect(finalReturnRes.isRight(), isTrue);

        final fullyReturnedOrig = (await posRepo.getInvoiceById(
          accessContext: ownerContext,
          companyId: companyA.id,
          invoiceId: saleOutcome.invoice.id,
        ))
            .getRight()
            .toNullable()!;
        expect(fullyReturnedOrig.status, SalesInvoiceStatus.returned);
        expect(fullyReturnedOrig.canReturn, isFalse);

        final balAfterFull = (await inventoryRepo.getStockBalances(
          accessContext: ownerContext,
          companyId: companyA.id,
          warehouseId: warehouseAId,
          productId: productCoffee.product.id,
        ))
            .getRight()
            .toNullable()!;
        expect(
          balAfterFull.first.onHandScaled,
          50 * AppConstants.quantityScaleFactor,
        );
      },
    );

    test(
      '6. Non-destructive printer failure handling, authorized voiding, and SQLite immutability triggers',
      () async {
        // Simulate printer hardware failure
        printerService.simulateHardwareFailure = true;

        final cart = [
          PosCartItem(
            cartLineKey: '${productCoffee.variants.first.id}_${pcsUnit.id}',
            product: productCoffee.product,
            variant: productCoffee.variants.first,
            unit: pcsUnit,
            quantityScaled: 4 * AppConstants.quantityScaleFactor,
            unitPriceMinor: 2500,
          ),
        ];

        final checkoutRes = await posUseCases.checkoutCashSale(
          accessContext: cashierContext,
          companyId: companyA.id,
          companyNameAr: companyA.nameAr,
          branchId: branchAId,
          warehouseId: warehouseAId,
          cashierNameSnapshot: 'أحمد الكاشير',
          currencyCode: 'SAR',
          cartItems: cart,
          invoiceDiscountMinor: 0,
          paidCashMinor: 10000,
          idempotencyKey: 'printer-offline-sale-001',
        );

        // Even though printer failed, checkout succeeds with printWarningAr and saves the sale!
        expect(checkoutRes.isRight(), isTrue);
        final outcome = checkoutRes.getRight().toNullable()!;
        expect(outcome.receipt, isNull);
        expect(outcome.printWarningAr, isNotNull);

        // Restore printer and reprint receipt
        printerService.simulateHardwareFailure = false;
        final reprintRes = await posUseCases.reprintReceipt(
          invoice: outcome.invoice,
          companyNameAr: companyA.nameAr,
        );
        expect(reprintRes.isRight(), isTrue);
        expect(reprintRes.getRight().toNullable()!.isReprint, isTrue);

        // Unauthorized Cashier attempting to void invoice -> blocked!
        final unauthorizedVoid = await posUseCases.voidSalesInvoice(
          accessContext: cashierContext,
          companyId: companyA.id,
          invoiceId: outcome.invoice.id,
          voidReason: 'محاولة إلغاء بدون صلاحية مدير',
          idempotencyKey: 'void-unauth-001',
        );
        expect(unauthorizedVoid.isLeft(), isTrue);
        expect(unauthorizedVoid.getLeft().toNullable(), isA<PermissionFailure>());

        // Authorized Owner voids invoice -> reverses inventory (46 + 4 = 50) and cash (+10000 / -10000)
        final authorizedVoid = await posUseCases.voidSalesInvoice(
          accessContext: ownerContext,
          companyId: companyA.id,
          invoiceId: outcome.invoice.id,
          voidReason: 'إلغاء فاتورة تجريبية بموافقة الإدارة',
          idempotencyKey: 'void-auth-001',
        );
        expect(authorizedVoid.isRight(), isTrue);
        expect(
          authorizedVoid.getRight().toNullable()!.status,
          SalesInvoiceStatus.voided,
        );

        // Verify SQLite BEFORE DELETE trigger blocks deleting sales_invoices
        await expectLater(
          () => db.customStatement(
            "DELETE FROM sales_invoices WHERE id = '${outcome.invoice.id}';",
          ),
          throwsA(anything),
        );
      },
    );
  });
}
