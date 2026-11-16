import 'package:drift/drift.dart' hide isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sql;

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/database/app_database.dart';
import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/password_hasher.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/catalog_and_products/data/repositories/catalog_repository_impl.dart';
import 'package:bizflow/features/catalog_and_products/domain/entities/catalog_entities.dart';
import 'package:bizflow/features/catalog_and_products/domain/usecases/manage_catalog_usecases.dart';
import 'package:bizflow/features/company_and_branches/data/repositories/company_repository_impl.dart';
import 'package:bizflow/features/company_and_branches/domain/entities/company_entity.dart';
import 'package:bizflow/features/company_and_branches/domain/usecases/create_initial_company_usecase.dart';
import 'package:bizflow/features/inventory/data/repositories/inventory_repository_impl.dart';
import 'package:bizflow/features/inventory/domain/entities/inventory_entities.dart';
import 'package:bizflow/features/purchases_and_suppliers/data/repositories/purchases_repository_impl.dart';
import 'package:bizflow/features/purchases_and_suppliers/domain/entities/purchase_entities.dart';
import 'package:bizflow/features/purchases_and_suppliers/domain/usecases/manage_purchases_usecases.dart';

void main() {
  late AppDatabase db;
  late CompanyRepositoryImpl companyRepo;
  late CatalogRepositoryImpl catalogRepo;
  late ManageCatalogUseCases catalogUseCases;
  late InventoryRepositoryImpl inventoryRepo;
  late PurchasesRepositoryImpl purchasesRepo;
  late ManagePurchasesUseCases purchasesUseCases;

  late CompanyEntity companyA;
  late String branchAId;
  late String warehouseAId;
  late AccessContext ownerAContext;

  late UnitOfMeasureEntity pcsUnitA;
  late UnitOfMeasureEntity boxUnitA;
  late ProductAggregate productTeaA;
  late ProductAggregate productSugarA;
  late SupplierEntity supplierA;

  late CompanyEntity companyB;
  late String branchBId;
  late String warehouseBId;
  late AccessContext ownerBContext;
  late SupplierEntity supplierB;

  setUp(() async {
    db = AppDatabase.forTesting();
    companyRepo = CompanyRepositoryImpl(db);
    catalogRepo = CatalogRepositoryImpl(db);
    catalogUseCases = ManageCatalogUseCases(catalogRepo);
    inventoryRepo = InventoryRepositoryImpl(db);
    purchasesRepo = PurchasesRepositoryImpl(db, inventoryRepo);
    purchasesUseCases = ManagePurchasesUseCases(purchasesRepo);

    const hasher = PasswordHasher();
    final setupUseCase = CreateInitialCompanyUseCase(companyRepo, hasher);

    // Company A (allowNegativeStock: false to verify strict stock checks on purchase returns)
    final bundleA = (await setupUseCase.execute(
      companyCode: 'COMP-PUR-A',
      companyNameAr: 'شركة التموين الحديثة',
      baseCurrency: 'SAR',
      allowNegativeStock: false,
      mainBranchNameAr: 'فرع الرياض الرئيسي',
      invoicePrefix: 'RYD',
      defaultWarehouseNameAr: 'المستودع المركزي بالرياض',
      adminUsername: 'owner_pur_a',
      adminFullName: 'مدير المشتريات - أ',
      adminPassword: 'Password123!',
    ))
        .getRight()
        .toNullable()!;

    companyA = bundleA.company;
    branchAId = bundleA.mainBranch.id;
    warehouseAId = bundleA.defaultWarehouse.id;
    ownerAContext = AccessContext(
      actorUserId: bundleA.adminUser.id,
      actorCompanyId: companyA.id,
      roleCode: RoleCodes.owner,
      isActorActive: true,
      grantedPermissions: PermissionKeys.allPermissions.toSet(),
      permittedBranchIds: {branchAId},
    );

    final unitsA = (await catalogRepo.getUnits(
      accessContext: ownerAContext,
      companyId: companyA.id,
    ))
        .getRight()
        .toNullable()!;
    pcsUnitA = unitsA.firstWhere((u) => u.code == 'PCS');
    boxUnitA = unitsA.firstWhere((u) => u.code == 'BOX');

    productTeaA = (await catalogUseCases.createProduct(
      accessContext: ownerAContext,
      companyId: companyA.id,
      baseUnitId: pcsUnitA.id,
      baseUnitAllowsDecimals: pcsUnitA.allowDecimalQty,
      sku: 'TEA-500G',
      nameAr: 'شاي سيلاني فاخر 500 جرام',
      purchasePriceMinor: 1000, // 10.00 SAR
      salePriceMinor: 1600,
      taxRateBps: 1500, // 15%
      reorderLevelScaled: 10 * AppConstants.quantityScaleFactor,
    ))
        .getRight()
        .toNullable()!;

    productSugarA = (await catalogUseCases.createProduct(
      accessContext: ownerAContext,
      companyId: companyA.id,
      baseUnitId: pcsUnitA.id,
      baseUnitAllowsDecimals: pcsUnitA.allowDecimalQty,
      sku: 'SUG-2KG',
      nameAr: 'سكر أبيض ناعم 2 كجم',
      purchasePriceMinor: 600, // 6.00 SAR
      salePriceMinor: 900,
      taxRateBps: 1500, // 15%
      reorderLevelScaled: 15 * AppConstants.quantityScaleFactor,
    ))
        .getRight()
        .toNullable()!;

    supplierA = (await purchasesUseCases.createSupplier(
      accessContext: ownerAContext,
      companyId: companyA.id,
      code: 'SUP-001',
      nameAr: 'مؤسسة القافلة للتوريدات الغذائية',
      phone: '0501112233',
      taxNumber: '300011112200003',
      openingBalanceMinor: 10000, // 100.00 SAR opening balance
    ))
        .getRight()
        .toNullable()!;

    // Company B for cross-company isolation tests
    final bundleB = (await setupUseCase.execute(
      companyCode: 'COMP-PUR-B',
      companyNameAr: 'شركة الخليج للتجارة',
      baseCurrency: 'SAR',
      allowNegativeStock: false,
      mainBranchNameAr: 'فرع جدة',
      invoicePrefix: 'JED',
      defaultWarehouseNameAr: 'مستودع جدة',
      adminUsername: 'owner_pur_b',
      adminFullName: 'مدير الخليج - ب',
      adminPassword: 'Password123!',
    ))
        .getRight()
        .toNullable()!;

    companyB = bundleB.company;
    branchBId = bundleB.mainBranch.id;
    warehouseBId = bundleB.defaultWarehouse.id;
    ownerBContext = AccessContext(
      actorUserId: bundleB.adminUser.id,
      actorCompanyId: companyB.id,
      roleCode: RoleCodes.owner,
      isActorActive: true,
      grantedPermissions: PermissionKeys.allPermissions.toSet(),
      permittedBranchIds: {branchBId},
    );

    supplierB = (await purchasesUseCases.createSupplier(
      accessContext: ownerBContext,
      companyId: companyB.id,
      code: 'SUP-001', // Same code allowed in different company
      nameAr: 'مورد شركة الخليج',
      openingBalanceMinor: 0,
    ))
        .getRight()
        .toNullable()!;
  });

  tearDown(() async {
    await db.close();
  });

  group('Sprint 6 — Purchases, Suppliers, Stock Receiving, Returns & Hardening', () {
    test(
      '1. Purchase totals, landed costs & odd-remainder allocation determinism',
      () {
        final lines = [
          PurchaseLineDraft(
            draftLineKey: 'tea_pcs',
            product: productTeaA.product,
            variant: productTeaA.variants.first,
            unit: pcsUnitA,
            quantityScaled: 10 * AppConstants.quantityScaleFactor,
            unitCostMinor: 1000,
            lineDiscountMinor: 1000,
            taxRateBps: 1500,
            isTaxInclusive: false,
          ),
          PurchaseLineDraft(
            draftLineKey: 'sugar_pcs',
            product: productSugarA.product,
            variant: productSugarA.variants.first,
            unit: pcsUnitA,
            quantityScaled: 10 * AppConstants.quantityScaleFactor,
            unitCostMinor: 600,
            lineDiscountMinor: 0,
            taxRateBps: 1500,
            isTaxInclusive: false,
          ),
        ];

        final totals = PurchaseTotals.calculate(
          items: lines,
          invoiceDiscountMinor: 1500,
          additionalCostsMinor: 1500,
        );

        expect(totals.subtotalMinor, 16000);
        expect(totals.lineDiscountsTotalMinor, 1000);
        expect(totals.invoiceDiscountMinor, 1500);
        expect(totals.additionalCostsMinor, 1500);
        expect(totals.taxTotalMinor, 2025);
        expect(totals.netTotalMinor, 17025);
        expect(totals.calculatedLines[0].effectiveBaseUnitCostMinor, 900);
        expect(totals.calculatedLines[1].effectiveBaseUnitCostMinor, 600);

        // Verify deterministic remainder reconciliation when dividing 100 minor units across 3 equal lines
        final threeEqualLines = List.generate(
          3,
          (i) => PurchaseLineDraft(
            draftLineKey: 'line_$i',
            product: productTeaA.product,
            variant: productTeaA.variants.first,
            unit: pcsUnitA,
            quantityScaled: 1 * AppConstants.quantityScaleFactor,
            unitCostMinor: 1000,
            taxRateBps: 0,
            isTaxInclusive: false,
          ),
        );
        final oddTotals = PurchaseTotals.calculate(
          items: threeEqualLines,
          invoiceDiscountMinor: 100, // 33 + 33 + 34 = 100
          additionalCostsMinor: 100, // 33 + 33 + 34 = 100
        );
        final sumAllocatedDisc = oddTotals.calculatedLines
            .fold<int>(0, (s, l) => s + l.allocatedInvoiceDiscountMinor);
        final sumAllocatedLanded = oddTotals.calculatedLines
            .fold<int>(0, (s, l) => s + l.allocatedLandedCostMinor);
        expect(sumAllocatedDisc, 100);
        expect(sumAllocatedLanded, 100);
        expect(oddTotals.netTotalMinor, 3000 - 100 + 100);
      },
    );

    test(
      '2. Stock receipt workflow & duplicate submission/receiving prevention: receiving updates stock and supplier balance exactly once',
      () async {
        final draftLines = [
          PurchaseLineDraft(
            draftLineKey: 'tea_box',
            product: productTeaA.product,
            variant: productTeaA.variants.first,
            unit: boxUnitA,
            conversionFactorScaled: 12 * AppConstants.quantityScaleFactor,
            quantityScaled: 2 * AppConstants.quantityScaleFactor, // 2 Boxes = 24 PCS
            unitCostMinor: 12000, // 120.00 SAR per box
            taxRateBps: 0,
            isTaxInclusive: false,
          ),
        ];

        // Step A: Submit DRAFT purchase (and retry with same idempotencyKey)
        final createRes1 = await purchasesUseCases.createPurchaseInvoice(
          accessContext: ownerAContext,
          companyId: companyA.id,
          branchId: branchAId,
          warehouseId: warehouseAId,
          supplierId: supplierA.id,
          supplierReferenceNumber: 'VEND-BILL-77',
          currencyCode: 'SAR',
          lines: draftLines,
          receiveImmediately: false,
          idempotencyKey: 'pur-draft-idem-001',
        );
        final createRes2 = await purchasesUseCases.createPurchaseInvoice(
          accessContext: ownerAContext,
          companyId: companyA.id,
          branchId: branchAId,
          warehouseId: warehouseAId,
          supplierId: supplierA.id,
          supplierReferenceNumber: 'VEND-BILL-77',
          currencyCode: 'SAR',
          lines: draftLines,
          receiveImmediately: false,
          idempotencyKey: 'pur-draft-idem-001',
        );

        expect(createRes1.isRight(), isTrue);
        expect(createRes2.isRight(), isTrue);
        final draftInv = createRes1.getRight().toNullable()!;
        expect(draftInv.id, createRes2.getRight().toNullable()!.id);
        expect(draftInv.status, PurchaseInvoiceStatus.draft);
        expect(draftInv.invoiceNumber, 'RYD-PUR-000001');
        expect(draftInv.netTotalMinor, 24000); // 240.00 SAR

        // While in DRAFT: warehouse stock is still 0, and supplier balance is still opening balance (10000)
        final stockBefore = (await inventoryRepo.getStockBalances(
          accessContext: ownerAContext,
          companyId: companyA.id,
          warehouseId: warehouseAId,
          productId: productTeaA.product.id,
        ))
            .getRight()
            .toNullable()!;
        expect(stockBefore.first.onHandScaled, 0);

        final supBefore = (await purchasesRepo.getSupplierById(
          accessContext: ownerAContext,
          companyId: companyA.id,
          supplierId: supplierA.id,
        ))
            .getRight()
            .toNullable()!;
        expect(supBefore.currentBalanceMinor, 10000);

        // Step B: Receive the DRAFT purchase into warehouse
        final rxRes1 = await purchasesUseCases.receivePurchaseInvoice(
          accessContext: ownerAContext,
          companyId: companyA.id,
          invoiceId: draftInv.id,
          receiveIdempotencyKey: 'rx-idem-key-001',
        );
        expect(rxRes1.isRight(), isTrue);
        expect(
          rxRes1.getRight().toNullable()!.status,
          PurchaseInvoiceStatus.received,
        );

        // Retry with same receiveIdempotencyKey -> returns Right without duplicating stock!
        final rxRetrySameKey = await purchasesUseCases.receivePurchaseInvoice(
          accessContext: ownerAContext,
          companyId: companyA.id,
          invoiceId: draftInv.id,
          receiveIdempotencyKey: 'rx-idem-key-001',
        );
        expect(rxRetrySameKey.isRight(), isTrue);

        // Attempt to receive again with a DIFFERENT key -> rejected with ConflictFailure!
        final rxSecondAttempt = await purchasesUseCases.receivePurchaseInvoice(
          accessContext: ownerAContext,
          companyId: companyA.id,
          invoiceId: draftInv.id,
          receiveIdempotencyKey: 'rx-different-key-002',
        );
        expect(rxSecondAttempt.isLeft(), isTrue);
        expect(rxSecondAttempt.getLeft().toNullable(), isA<ConflictFailure>());

        // Verify inventory was updated EXACTLY ONCE: 24 PCS (2 Boxes * 12 PCS)
        final stockAfter = (await inventoryRepo.getStockBalances(
          accessContext: ownerAContext,
          companyId: companyA.id,
          warehouseId: warehouseAId,
          productId: productTeaA.product.id,
        ))
            .getRight()
            .toNullable()!;
        expect(
          stockAfter.first.onHandScaled,
          24 * AppConstants.quantityScaleFactor,
        );
        expect(stockAfter.first.weightedAvgCostScaled, 1000);

        // Verify supplier balance was updated EXACTLY ONCE: 10000 + 24000 = 34000
        final supAfter = (await purchasesRepo.getSupplierById(
          accessContext: ownerAContext,
          companyId: companyA.id,
          supplierId: supplierA.id,
        ))
            .getRight()
            .toNullable()!;
        expect(supAfter.totalInvoicedMinor, 24000);
        expect(supAfter.currentBalanceMinor, 34000);
        expect(supAfter.isBalanceConsistent, isTrue);
      },
    );

    test(
      '3. Multi-step partial returns remainder reconciliation & supplier payment idempotency',
      () async {
        // Purchase 3 PCS Tea with odd net total: 3 PCS @ 100 minor = 300 minor, minus 200 minor discount = 100 minor net (not divisible by 3!)
        final purchaseRes = await purchasesUseCases.createPurchaseInvoice(
          accessContext: ownerAContext,
          companyId: companyA.id,
          branchId: branchAId,
          warehouseId: warehouseAId,
          supplierId: supplierA.id,
          currencyCode: 'SAR',
          lines: [
            PurchaseLineDraft(
              draftLineKey: 'tea_3_odd',
              product: productTeaA.product,
              variant: productTeaA.variants.first,
              unit: pcsUnitA,
              quantityScaled: 3 * AppConstants.quantityScaleFactor,
              unitCostMinor: 100, // 3 * 100 = 300 gross
              lineDiscountMinor: 200, // 300 - 200 = 100 net across 3 units
              taxRateBps: 0,
            ),
          ],
          paidAmountMinor: 30,
          receiveImmediately: true,
          idempotencyKey: 'pur-odd-3pcs-001',
        );

        expect(purchaseRes.isRight(), isTrue);
        final purInv = purchaseRes.getRight().toNullable()!;
        expect(purInv.netTotalMinor, 100);
        final origLineId = purInv.lines.first.id;

        // Return #1: 1 PCS out of 3 -> floor(100 * 1 / 3) = 33 minor
        final ret1Res = await purchasesUseCases.createPurchaseReturn(
          accessContext: ownerAContext,
          companyId: companyA.id,
          originalInvoiceId: purInv.id,
          returnLines: [
            PurchaseReturnLineInput(
              originalLineId: origLineId,
              returnQuantityScaled: 1 * AppConstants.quantityScaleFactor,
            ),
          ],
          idempotencyKey: 'pur-ret-odd-1',
        );
        expect(ret1Res.isRight(), isTrue);
        expect(ret1Res.getRight().toNullable()!.netTotalMinor, 33);

        // Return #2 (final remaining 2 PCS): reconciles exact remainder -> 100 - 33 = 67 minor (NOT 66!)
        final ret2Res = await purchasesUseCases.createPurchaseReturn(
          accessContext: ownerAContext,
          companyId: companyA.id,
          originalInvoiceId: purInv.id,
          returnLines: [
            PurchaseReturnLineInput(
              originalLineId: origLineId,
              returnQuantityScaled: 2 * AppConstants.quantityScaleFactor,
            ),
          ],
          idempotencyKey: 'pur-ret-odd-2',
        );
        expect(ret2Res.isRight(), isTrue);
        expect(ret2Res.getRight().toNullable()!.netTotalMinor, 67);

        // Original invoice is now fully RETURNED and cumulative returned == 100% of invoiced (100 minor)
        final updatedPur = (await purchasesRepo.getPurchaseInvoiceById(
          accessContext: ownerAContext,
          companyId: companyA.id,
          invoiceId: purInv.id,
        ))
            .getRight()
            .toNullable()!;
        expect(updatedPur.status, PurchaseInvoiceStatus.returned);

        var sup = (await purchasesRepo.getSupplierById(
          accessContext: ownerAContext,
          companyId: companyA.id,
          supplierId: supplierA.id,
        ))
            .getRight()
            .toNullable()!;
        expect(sup.totalInvoicedMinor, 100);
        expect(sup.totalReturnedMinor, 100); // 33 + 67 = 100 exact!
        expect(sup.totalPaidMinor, 30);
        expect(sup.currentBalanceMinor, 10000 + 100 - 100 - 30);
        expect(sup.isBalanceConsistent, isTrue);

        // Record standalone supplier payment with idempotency retry
        final pay1 = await purchasesUseCases.recordSupplierPayment(
          accessContext: ownerAContext,
          companyId: companyA.id,
          branchId: branchAId,
          supplierId: supplierA.id,
          amountMinor: 5000,
          paymentMethod: SupplierPaymentMethod.bankTransfer,
          referenceNumber: 'TR-998877',
          idempotencyKey: 'sup-pay-idem-001',
        );
        final pay2 = await purchasesUseCases.recordSupplierPayment(
          accessContext: ownerAContext,
          companyId: companyA.id,
          branchId: branchAId,
          supplierId: supplierA.id,
          amountMinor: 5000,
          paymentMethod: SupplierPaymentMethod.bankTransfer,
          referenceNumber: 'TR-998877',
          idempotencyKey: 'sup-pay-idem-001',
        );
        expect(pay1.isRight(), isTrue);
        expect(pay2.isRight(), isTrue);
        expect(pay1.getRight().toNullable()!.id, pay2.getRight().toNullable()!.id);

        sup = (await purchasesRepo.getSupplierById(
          accessContext: ownerAContext,
          companyId: companyA.id,
          supplierId: supplierA.id,
        ))
            .getRight()
            .toNullable()!;
        expect(sup.totalPaidMinor, 5030);
        expect(sup.isBalanceConsistent, isTrue);
      },
    );

    test(
      '4. Transaction rollback atomicity when a multi-line purchase return fails mid-transaction',
      () async {
        // Receive 5 PCS of Tea and 5 PCS of Sugar
        final pur = (await purchasesUseCases.createPurchaseInvoice(
          accessContext: ownerAContext,
          companyId: companyA.id,
          branchId: branchAId,
          warehouseId: warehouseAId,
          supplierId: supplierA.id,
          currencyCode: 'SAR',
          lines: [
            PurchaseLineDraft(
              draftLineKey: 'tea_5',
              product: productTeaA.product,
              variant: productTeaA.variants.first,
              unit: pcsUnitA,
              quantityScaled: 5 * AppConstants.quantityScaleFactor,
              unitCostMinor: 1000,
              taxRateBps: 0,
            ),
            PurchaseLineDraft(
              draftLineKey: 'sugar_5',
              product: productSugarA.product,
              variant: productSugarA.variants.first,
              unit: pcsUnitA,
              quantityScaled: 5 * AppConstants.quantityScaleFactor,
              unitCostMinor: 600,
              taxRateBps: 0,
            ),
          ],
          receiveImmediately: true,
          idempotencyKey: 'pur-tx-rollback-test',
        ))
            .getRight()
            .toNullable()!;

        // Issue 4 PCS of Sugar out of the warehouse so only 1 PCS of Sugar remains on hand
        final issueSugar = await inventoryRepo.recordStockMovement(
          accessContext: ownerAContext,
          companyId: companyA.id,
          branchId: branchAId,
          warehouseId: warehouseAId,
          productId: productSugarA.product.id,
          variantId: productSugarA.variants.first.id,
          unitId: pcsUnitA.id,
          movementType: StockMovementType.manualIssue,
          conversionFactorScaled: AppConstants.quantityScaleFactor,
          enteredQuantityScaled: 4 * AppConstants.quantityScaleFactor,
          unitCostMinor: 600,
          idempotencyKey: 'issue-sugar-4pcs',
          reasonNote: 'صرف 4 أكياس سكر للاستهلاك',
        );
        expect(issueSugar.isRight(), isTrue);

        // Now attempt a single multi-line Purchase Return of:
        // - Line 1 (Tea): 3 PCS (valid, 5 PCS in stock)
        // - Line 2 (Sugar): 3 PCS (valid on invoice, but ONLY 1 PCS left in warehouse & allowNegativeStock == false!)
        final teaLineId = pur.lines[0].id;
        final sugarLineId = pur.lines[1].id;

        final failedReturn = await purchasesUseCases.createPurchaseReturn(
          accessContext: ownerAContext,
          companyId: companyA.id,
          originalInvoiceId: pur.id,
          returnLines: [
            PurchaseReturnLineInput(
              originalLineId: teaLineId,
              returnQuantityScaled: 3 * AppConstants.quantityScaleFactor,
            ),
            PurchaseReturnLineInput(
              originalLineId: sugarLineId,
              returnQuantityScaled: 3 * AppConstants.quantityScaleFactor,
            ),
          ],
          idempotencyKey: 'ret-tx-should-rollback',
        );

        expect(failedReturn.isLeft(), isTrue);
        expect(
          failedReturn.getLeft().toNullable(),
          isA<InsufficientStockFailure>(),
        );

        // Verify FULL ROLLBACK:
        // 1. Tea stock in warehouse must STILL be 5 PCS (Line 1 deduction rolled back!)
        final teaStock = (await inventoryRepo.getStockBalances(
          accessContext: ownerAContext,
          companyId: companyA.id,
          warehouseId: warehouseAId,
          productId: productTeaA.product.id,
        ))
            .getRight()
            .toNullable()!;
        expect(
          teaStock.first.onHandScaled,
          5 * AppConstants.quantityScaleFactor,
        );

        // 2. Original invoice status is still RECEIVED and returnedQuantityScaled on Line 1 is still 0
        final reloadedPur = (await purchasesRepo.getPurchaseInvoiceById(
          accessContext: ownerAContext,
          companyId: companyA.id,
          invoiceId: pur.id,
        ))
            .getRight()
            .toNullable()!;
        expect(reloadedPur.status, PurchaseInvoiceStatus.received);
        expect(reloadedPur.lines[0].returnedQuantityScaled, 0);
        expect(reloadedPur.lines[1].returnedQuantityScaled, 0);

        // 3. Supplier totalReturnedMinor is still 0
        final sup = (await purchasesRepo.getSupplierById(
          accessContext: ownerAContext,
          companyId: companyA.id,
          supplierId: supplierA.id,
        ))
            .getRight()
            .toNullable()!;
        expect(sup.totalReturnedMinor, 0);
        expect(sup.isBalanceConsistent, isTrue);
      },
    );

    test(
      '5. Role-based authorization (Cashier vs Warehouse Keeper/Accountant) and cross-company / cross-branch isolation',
      () async {
        // Create a second branch in Company A that the Warehouse Keeper is NOT assigned to
        final branchA2 = (await companyRepo.createBranch(
          accessContext: ownerAContext,
          companyId: companyA.id,
          code: 'BR-DAM',
          nameAr: 'فرع الدمام',
          invoicePrefix: 'DAM',
          createDefaultWarehouse: true,
          defaultWarehouseNameAr: 'مستودع الدمام',
        ))
            .getRight()
            .toNullable()!;

        // 1. Cashier context (does NOT have PermissionKeys.purchasesManage)
        final cashierPerms =
            AuthorizationGuard.defaultPermissionsForRole(RoleCodes.cashier);
        expect(cashierPerms.contains(PermissionKeys.purchasesManage), isFalse);

        final cashierContext = AccessContext(
          actorUserId: 'cashier-user-1',
          actorCompanyId: companyA.id,
          roleCode: RoleCodes.cashier,
          isActorActive: true,
          grantedPermissions: cashierPerms.toSet(),
          permittedBranchIds: {branchAId},
        );

        final cashierSupplierAttempt = await purchasesUseCases.createSupplier(
          accessContext: cashierContext,
          companyId: companyA.id,
          code: 'SUP-CASHIER',
          nameAr: 'مورد غير مصرح',
        );
        expect(cashierSupplierAttempt.isLeft(), isTrue);
        expect(
          cashierSupplierAttempt.getLeft().toNullable(),
          isA<PermissionDeniedFailure>(),
        );

        final cashierPayAttempt = await purchasesUseCases.recordSupplierPayment(
          accessContext: cashierContext,
          companyId: companyA.id,
          branchId: branchAId,
          supplierId: supplierA.id,
          amountMinor: 1000,
          idempotencyKey: 'cashier-pay-blocked',
        );
        expect(cashierPayAttempt.isLeft(), isTrue);
        expect(
          cashierPayAttempt.getLeft().toNullable(),
          isA<PermissionDeniedFailure>(),
        );

        // 2. Warehouse Keeper context permitted ONLY on branchAId (blocked on branchA2.id)
        final keeperPerms = AuthorizationGuard.defaultPermissionsForRole(
          RoleCodes.warehouseKeeper,
        );
        expect(keeperPerms.contains(PermissionKeys.purchasesManage), isTrue);

        final keeperContext = AccessContext(
          actorUserId: 'keeper-user-1',
          actorCompanyId: companyA.id,
          roleCode: RoleCodes.warehouseKeeper,
          isActorActive: true,
          grantedPermissions: keeperPerms.toSet(),
          permittedBranchIds: {branchAId}, // NOT permitted on branchA2.id!
        );

        final unauthorizedBranchAttempt =
            await purchasesUseCases.recordSupplierPayment(
          accessContext: keeperContext,
          companyId: companyA.id,
          branchId: branchA2.id,
          supplierId: supplierA.id,
          amountMinor: 1000,
          idempotencyKey: 'keeper-unauth-branch-pay',
        );
        expect(unauthorizedBranchAttempt.isLeft(), isTrue);
        expect(
          unauthorizedBranchAttempt.getLeft().toNullable(),
          isA<BranchAccessDeniedFailure>(),
        );

        // 3. Cross-company isolation: Company A actor attempting to use Company B supplier or warehouse
        final crossSupplierAttempt =
            await purchasesUseCases.createPurchaseInvoice(
          accessContext: ownerAContext,
          companyId: companyA.id,
          branchId: branchAId,
          warehouseId: warehouseAId,
          supplierId: supplierB.id, // Belongs to Company B
          currencyCode: 'SAR',
          lines: [
            PurchaseLineDraft(
              draftLineKey: 'tea_cross',
              product: productTeaA.product,
              variant: productTeaA.variants.first,
              unit: pcsUnitA,
              quantityScaled: 1 * AppConstants.quantityScaleFactor,
              unitCostMinor: 1000,
            ),
          ],
          receiveImmediately: true,
          idempotencyKey: 'cross-sup-001',
        );
        expect(crossSupplierAttempt.isLeft(), isTrue);

        final crossWarehouseAttempt =
            await purchasesUseCases.createPurchaseInvoice(
          accessContext: ownerAContext,
          companyId: companyA.id,
          branchId: branchAId,
          warehouseId: warehouseBId, // Belongs to Company B
          supplierId: supplierA.id,
          currencyCode: 'SAR',
          lines: [
            PurchaseLineDraft(
              draftLineKey: 'tea_cross_wh',
              product: productTeaA.product,
              variant: productTeaA.variants.first,
              unit: pcsUnitA,
              quantityScaled: 1 * AppConstants.quantityScaleFactor,
              unitCostMinor: 1000,
            ),
          ],
          receiveImmediately: true,
          idempotencyKey: 'cross-wh-001',
        );
        expect(crossWarehouseAttempt.isLeft(), isTrue);

        final crossReadAttempt = await purchasesRepo.getPurchaseInvoices(
          accessContext: ownerBContext,
          companyId: companyA.id,
        );
        expect(crossReadAttempt.isLeft(), isTrue);
        expect(
          crossReadAttempt.getLeft().toNullable(),
          isA<TenantIsolationFailure>(),
        );
      },
    );

    test(
      '6. SQLite foreign-key enforcement & immutability triggers on purchase_invoices, purchase_invoice_lines, and supplier_payments',
      () async {
        // Verify PRAGMA foreign_keys = ON
        final fkRow =
            await db.customSelect('PRAGMA foreign_keys;').getSingle();
        expect(fkRow.read<int>('foreign_keys'), 1);

        final validPur = (await purchasesUseCases.createPurchaseInvoice(
          accessContext: ownerAContext,
          companyId: companyA.id,
          branchId: branchAId,
          warehouseId: warehouseAId,
          supplierId: supplierA.id,
          currencyCode: 'SAR',
          lines: [
            PurchaseLineDraft(
              draftLineKey: 'tea_imm',
              product: productTeaA.product,
              variant: productTeaA.variants.first,
              unit: pcsUnitA,
              quantityScaled: 2 * AppConstants.quantityScaleFactor,
              unitCostMinor: 1000,
            ),
          ],
          paidAmountMinor: 500,
          receiveImmediately: true,
          idempotencyKey: 'pur-imm-001',
        ))
            .getRight()
            .toNullable()!;

        final lineId = validPur.lines.first.id;

        // 1. Trigger blocks DELETE on received purchase_invoices
        await expectLater(
          () => db.customStatement(
            "DELETE FROM purchase_invoices WHERE id = '${validPur.id}';",
          ),
          throwsA(anything),
        );

        // 2. Trigger blocks tampering with net_total_minor or reverting status to DRAFT on received purchase_invoices
        await expectLater(
          () => db.customStatement(
            "UPDATE purchase_invoices SET net_total_minor = 1 WHERE id = '${validPur.id}';",
          ),
          throwsA(anything),
        );
        await expectLater(
          () => db.customStatement(
            "UPDATE purchase_invoices SET status = 'DRAFT' WHERE id = '${validPur.id}';",
          ),
          throwsA(anything),
        );

        // 3. Trigger blocks DELETE and financial tampering UPDATE on purchase_invoice_lines
        await expectLater(
          () => db.customStatement(
            "DELETE FROM purchase_invoice_lines WHERE id = '$lineId';",
          ),
          throwsA(anything),
        );
        await expectLater(
          () => db.customStatement(
            "UPDATE purchase_invoice_lines SET unit_cost_minor = 1 WHERE id = '$lineId';",
          ),
          throwsA(anything),
        );

        // 4. Trigger blocks DELETE and amount_minor UPDATE on supplier_payments
        final payments = (await purchasesRepo.getSupplierPayments(
          accessContext: ownerAContext,
          companyId: companyA.id,
          supplierId: supplierA.id,
        ))
            .getRight()
            .toNullable()!;
        expect(payments, isNotEmpty);
        final paymentId = payments.first.id;

        await expectLater(
          () => db.customStatement(
            "DELETE FROM supplier_payments WHERE id = '$paymentId';",
          ),
          throwsA(anything),
        );
        await expectLater(
          () => db.customStatement(
            "UPDATE supplier_payments SET amount_minor = 1 WHERE id = '$paymentId';",
          ),
          throwsA(anything),
        );
      },
    );

    test(
      '7. Database migration from Schema v5 to Schema v6 preserves all existing data and seeds purchases.manage permissions',
      () async {
        // Create an in-memory raw SQLite3 database initialized at Schema v5
        final rawSqlite = sql.sqlite3.openInMemory();
        rawSqlite.execute('PRAGMA foreign_keys = ON;');
        rawSqlite.execute('''
          CREATE TABLE companies (
            id TEXT PRIMARY KEY NOT NULL,
            code TEXT NOT NULL UNIQUE,
            name_ar TEXT NOT NULL,
            name_en TEXT,
            tax_number TEXT,
            base_currency TEXT NOT NULL DEFAULT 'SAR',
            allow_negative_stock INTEGER NOT NULL DEFAULT 1,
            is_active INTEGER NOT NULL DEFAULT 1,
            created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL,
            deleted_at INTEGER,
            sync_version INTEGER NOT NULL DEFAULT 1,
            sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY'
          );
          CREATE TABLE branches (
            id TEXT PRIMARY KEY NOT NULL,
            company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
            code TEXT NOT NULL,
            name_ar TEXT NOT NULL,
            name_en TEXT,
            phone TEXT,
            address_ar TEXT,
            invoice_prefix TEXT NOT NULL DEFAULT 'INV',
            is_main_branch INTEGER NOT NULL DEFAULT 0,
            is_active INTEGER NOT NULL DEFAULT 1,
            created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL,
            deleted_at INTEGER,
            sync_version INTEGER NOT NULL DEFAULT 1,
            sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
            UNIQUE(company_id, id),
            UNIQUE(company_id, code)
          );
          CREATE TABLE warehouses (
            id TEXT PRIMARY KEY NOT NULL,
            company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
            branch_id TEXT NOT NULL,
            code TEXT NOT NULL,
            name_ar TEXT NOT NULL,
            name_en TEXT,
            is_default_for_branch INTEGER NOT NULL DEFAULT 0,
            is_active INTEGER NOT NULL DEFAULT 1,
            created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL,
            deleted_at INTEGER,
            sync_version INTEGER NOT NULL DEFAULT 1,
            sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
            UNIQUE(company_id, id),
            UNIQUE(company_id, code),
            FOREIGN KEY (company_id, branch_id) REFERENCES branches(company_id, id) ON DELETE RESTRICT
          );
          INSERT INTO companies (id, code, name_ar, created_at, updated_at)
          VALUES ('comp-v5-1', 'V5-CO', 'شركة النسخة الخامسة', 1700000000000, 1700000000000);
          INSERT INTO branches (id, company_id, code, name_ar, invoice_prefix, is_main_branch, created_at, updated_at)
          VALUES ('br-v5-1', 'comp-v5-1', 'MAIN', 'الفرع الرئيسي', 'V5B', 1, 1700000000000, 1700000000000);
          INSERT INTO warehouses (id, company_id, branch_id, code, name_ar, is_default_for_branch, created_at, updated_at)
          VALUES ('wh-v5-1', 'comp-v5-1', 'br-v5-1', 'WH-MAIN', 'المستودع الرئيسي', 1, 1700000000000, 1700000000000);
          PRAGMA user_version = 5;
        ''');

        final migratedDb = AppDatabase(NativeDatabase.opened(rawSqlite));
        try {
          // Trigger database open & migration v5 -> v6
          final compRows = await migratedDb
              .customSelect("SELECT * FROM companies WHERE id = 'comp-v5-1';")
              .get();
          expect(compRows.length, 1);
          expect(compRows.first.read<String>('name_ar'), 'شركة النسخة الخامسة');

          // Verify purchases.manage permission was automatically seeded for comp-v5-1 roles during _migrateToV6
          final permRows = await migratedDb.customSelect(
            '''
            SELECT rp.permission_key, r.code
            FROM role_permissions rp
            INNER JOIN roles r ON r.id = rp.role_id
            WHERE rp.company_id = 'comp-v5-1' AND rp.permission_key = ?;
            ''',
            variables: [Variable.withString(PermissionKeys.purchasesManage)],
          ).get();
          final roleCodesWithPurchasePerm =
              permRows.map((r) => r.read<String>('code')).toSet();
          expect(
            roleCodesWithPurchasePerm,
            containsAll([
              RoleCodes.owner,
              RoleCodes.manager,
              RoleCodes.warehouseKeeper,
              RoleCodes.accountant,
            ]),
          );
          expect(roleCodesWithPurchasePerm.contains(RoleCodes.cashier), isFalse);

          // Verify Sprint 6 tables exist and accept data on the migrated database
          final migInvRepo = InventoryRepositoryImpl(migratedDb);
          final migPurRepo = PurchasesRepositoryImpl(migratedDb, migInvRepo);
          final v5OwnerCtx = AccessContext(
            actorUserId: 'v5-owner',
            actorCompanyId: 'comp-v5-1',
            roleCode: RoleCodes.owner,
            isActorActive: true,
            grantedPermissions: PermissionKeys.allPermissions.toSet(),
            permittedBranchIds: {'br-v5-1'},
          );

          final supRes = await migPurRepo.createSupplier(
            accessContext: v5OwnerCtx,
            companyId: 'comp-v5-1',
            code: 'SUP-V6-MIG',
            nameAr: 'مورد بعد الترقية للإصدار السادس',
            openingBalanceMinor: 5000,
          );
          expect(supRes.isRight(), isTrue);
          expect(supRes.getRight().toNullable()!.currentBalanceMinor, 5000);
        } finally {
          await migratedDb.close();
        }
      },
    );
  });
}
