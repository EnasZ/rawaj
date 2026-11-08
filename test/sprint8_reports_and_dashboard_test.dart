import 'package:flutter_test/flutter_test.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/database/app_database.dart';
import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/password_hasher.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/cash_and_shifts/data/repositories/cash_repository_impl.dart';
import 'package:bizflow/features/cash_and_shifts/domain/entities/cash_entities.dart';
import 'package:bizflow/features/cash_and_shifts/domain/usecases/manage_cash_usecases.dart';
import 'package:bizflow/features/catalog_and_products/data/repositories/catalog_repository_impl.dart';
import 'package:bizflow/features/catalog_and_products/domain/entities/catalog_entities.dart';
import 'package:bizflow/features/catalog_and_products/domain/usecases/manage_catalog_usecases.dart';
import 'package:bizflow/features/company_and_branches/data/repositories/company_repository_impl.dart';
import 'package:bizflow/features/company_and_branches/domain/entities/company_entity.dart';
import 'package:bizflow/features/company_and_branches/domain/usecases/create_initial_company_usecase.dart';
import 'package:bizflow/features/inventory/data/repositories/inventory_repository_impl.dart';
import 'package:bizflow/features/inventory/domain/entities/inventory_entities.dart';
import 'package:bizflow/features/pos_and_sales/data/repositories/pos_repository_impl.dart';
import 'package:bizflow/features/pos_and_sales/domain/entities/pos_entities.dart';
import 'package:bizflow/features/purchases_and_suppliers/data/repositories/purchases_repository_impl.dart';
import 'package:bizflow/features/purchases_and_suppliers/domain/entities/purchase_entities.dart';
import 'package:bizflow/features/reports_and_dashboard/data/repositories/reports_repository_impl.dart';
import 'package:bizflow/features/reports_and_dashboard/domain/entities/report_entities.dart';
import 'package:bizflow/features/reports_and_dashboard/domain/services/i_report_export_service.dart';
import 'package:bizflow/features/reports_and_dashboard/domain/usecases/generate_reports_usecases.dart';

void main() {
  late AppDatabase db;
  late CompanyRepositoryImpl companyRepo;
  late CatalogRepositoryImpl catalogRepo;
  late ManageCatalogUseCases catalogUseCases;
  late InventoryRepositoryImpl inventoryRepo;
  late PosRepositoryImpl posRepo;
  late PurchasesRepositoryImpl purchasesRepo;
  late CashRepositoryImpl cashRepo;
  late ManageCashUseCases cashUseCases;
  late ReportsRepositoryImpl reportsRepo;
  late GenerateComprehensiveReportBundleUseCase generateReportsUseCase;
  late ReportExportServiceImpl exportService;

  late CompanyEntity companyA;
  late String branch1Id;
  late String warehouse1Id;
  late String branch2Id;
  late String warehouse2Id;
  late AccessContext ownerAContext;

  late UnitOfMeasureEntity pcsUnit;
  late ProductAggregate productLaptop;
  late ProductAggregate productMouse;
  late SupplierEntity supplierTech;
  late ExpenseCategoryEntity expenseCategoryOps;

  late CompanyEntity companyB;
  late AccessContext ownerBContext;

  setUp(() async {
    db = AppDatabase.forTesting();
    companyRepo = CompanyRepositoryImpl(db);
    catalogRepo = CatalogRepositoryImpl(db);
    catalogUseCases = ManageCatalogUseCases(catalogRepo);
    inventoryRepo = InventoryRepositoryImpl(db);
    posRepo = PosRepositoryImpl(db, inventoryRepo);
    purchasesRepo = PurchasesRepositoryImpl(db);
    cashRepo = CashRepositoryImpl(db);
    cashUseCases = ManageCashUseCases(cashRepo);
    reportsRepo = ReportsRepositoryImpl(db);
    generateReportsUseCase = GenerateComprehensiveReportBundleUseCase(
      reportsRepo,
    );
    exportService = const ReportExportServiceImpl();

    const hasher = PasswordHasher();
    final setupUseCase = CreateInitialCompanyUseCase(companyRepo, hasher);

    // 1. Setup Company A with Branch 1 & Warehouse 1
    final bundleA = (await setupUseCase.execute(
      companyCode: 'COMP-REP-A',
      companyNameAr: 'شركة التقارير المتقدمة للتجارة',
      baseCurrency: 'SAR',
      allowNegativeStock: false,
      mainBranchNameAr: 'فرع الرياض الرئيسي',
      invoicePrefix: 'RYD',
      defaultWarehouseNameAr: 'مستودع الرياض الرئيسي',
      adminUsername: 'owner_rep_a',
      adminFullName: 'المدير التنفيذي',
      adminPassword: 'Password123!',
    ))
        .getRight()
        .toNullable()!;

    companyA = bundleA.company;
    branch1Id = bundleA.mainBranch.id;
    warehouse1Id = bundleA.defaultWarehouse.id;

    ownerAContext = AccessContext(
      actorUserId: bundleA.ownerUser.id,
      actorCompanyId: companyA.id,
      roleCode: RoleCodes.owner,
      isActorActive: true,
      grantedPermissions: PermissionKeys.allPermissions.toSet(),
      permittedBranchIds: {branch1Id},
    );

    // Create Branch 2 & Warehouse 2 for multi-branch & transfer reporting
    final branch2 = (await companyRepo.createBranch(
      accessContext: ownerAContext,
      companyId: companyA.id,
      code: 'BR-JED',
      nameAr: 'فرع جدة',
      invoicePrefix: 'JED',
      isMainBranch: false,
    ))
        .getRight()
        .toNullable()!;
    branch2Id = branch2.id;

    ownerAContext = AccessContext(
      actorUserId: bundleA.ownerUser.id,
      actorCompanyId: companyA.id,
      roleCode: RoleCodes.owner,
      isActorActive: true,
      grantedPermissions: PermissionKeys.allPermissions.toSet(),
      permittedBranchIds: {branch1Id, branch2Id},
    );

    final wh2 = (await companyRepo.createWarehouse(
      accessContext: ownerAContext,
      companyId: companyA.id,
      branchId: branch2Id,
      code: 'WH-JED',
      nameAr: 'مستودع جدة',
      isDefaultForBranch: true,
    ))
        .getRight()
        .toNullable()!;
    warehouse2Id = wh2.id;

    // 2. Setup Catalog (Units & 2 Products with Tax Exclusive 15% for crisp math verification)
    pcsUnit = (await catalogUseCases.createUnitOfMeasure(
      accessContext: ownerAContext,
      companyId: companyA.id,
      code: 'PCS',
      nameAr: 'قطعة',
      allowDecimalQty: false,
    ))
        .getRight()
        .toNullable()!;

    // Product 1: Laptop (Purchase cost = 2000.00 SAR = 200000 minor, Sale price = 3000.00 SAR = 300000 minor, Reorder = 5)
    productLaptop = (await catalogUseCases.createProduct(
      accessContext: ownerAContext,
      input: CreateProductInput(
        companyId: companyA.id,
        baseUnitId: pcsUnit.id,
        sku: 'SKU-LAPTOP',
        nameAr: 'حاسب محمول احترافي',
        trackInventory: true,
        hasVariants: false,
        taxRateBps: 1500, // 15%
        isTaxInclusive: false, // Exclusive of tax for crystal-clear test math
        reorderLevelScaled: 5 * AppConstants.quantityScale, // 5 units
        defaultPurchasePriceMinor: 200000, // 2,000.00 SAR
        defaultSalePriceMinor: 300000, // 3,000.00 SAR
        primaryBarcode: '6281000000001',
      ),
    ))
        .getRight()
        .toNullable()!;

    // Product 2: Mouse (Purchase cost = 50.00 SAR = 5000 minor, Sale price = 100.00 SAR = 10000 minor, Reorder = 20)
    productMouse = (await catalogUseCases.createProduct(
      accessContext: ownerAContext,
      input: CreateProductInput(
        companyId: companyA.id,
        baseUnitId: pcsUnit.id,
        sku: 'SKU-MOUSE',
        nameAr: 'فأرة لاسلكية',
        trackInventory: true,
        hasVariants: false,
        taxRateBps: 1500, // 15%
        isTaxInclusive: false,
        reorderLevelScaled: 20 * AppConstants.quantityScale, // 20 units
        defaultPurchasePriceMinor: 5000, // 50.00 SAR
        defaultSalePriceMinor: 10000, // 100.00 SAR
        primaryBarcode: '6281000000002',
      ),
    ))
        .getRight()
        .toNullable()!;

    // 3. Supplier & Expense Category
    supplierTech = (await purchasesRepo.createSupplier(
      accessContext: ownerAContext,
      companyId: companyA.id,
      code: 'SUP-TECH',
      nameAr: 'شركة التقنية الموردة',
      openingBalanceMinor: 0,
    ))
        .getRight()
        .toNullable()!;

    final categories = (await cashUseCases.getExpenseCategories(
      accessContext: ownerAContext,
      companyId: companyA.id,
    ))
        .getRight()
        .toNullable()!;
    expenseCategoryOps = categories.first;

    // 4. Setup Company B for Tenant Isolation tests
    final bundleB = (await setupUseCase.execute(
      companyCode: 'COMP-REP-B',
      companyNameAr: 'شركة منافسة ب',
      baseCurrency: 'SAR',
      allowNegativeStock: true,
      mainBranchNameAr: 'فرع ب',
      invoicePrefix: 'CMPB',
      defaultWarehouseNameAr: 'مستودع ب',
      adminUsername: 'owner_rep_b',
      adminFullName: 'مالك ب',
      adminPassword: 'Password123!',
    ))
        .getRight()
        .toNullable()!;
    companyB = bundleB.company;
    ownerBContext = AccessContext(
      actorUserId: bundleB.ownerUser.id,
      actorCompanyId: companyB.id,
      roleCode: RoleCodes.owner,
      isActorActive: true,
      grantedPermissions: PermissionKeys.allPermissions.toSet(),
      permittedBranchIds: {bundleB.mainBranch.id},
    );
  });

  tearDown(() async {
    await db.close();
  });

  test(
    '1. End-to-End 12 Reports Calculation, Profit Separation (Gross Sales, Discounts, Returns, COGS, Expenses), and 100% Source Reconciliation',
    () async {
      final laptopVariant = productLaptop.variants.first;
      final mouseVariant = productMouse.variants.first;

      // -----------------------------------------------------------------------
      // STEP A: Create & Receive Purchase Invoice in Branch 1 (plus 1 Draft Purchase)
      // -----------------------------------------------------------------------
      // Draft purchase invoice (must NOT affect financial purchase totals or stock)
      await purchasesRepo.createDraftPurchaseInvoice(
        accessContext: ownerAContext,
        input: CreatePurchaseInvoiceInput(
          companyId: companyA.id,
          branchId: branch1Id,
          warehouseId: warehouse1Id,
          supplierId: supplierTech.id,
          idempotencyKey: 'draft-pur-1',
          lines: [
            CreatePurchaseLineInput(
              productId: productLaptop.product.id,
              variantId: laptopVariant.id,
              unitId: pcsUnit.id,
              conversionFactorScaled: AppConstants.quantityScale,
              quantityScaled: 100 * AppConstants.quantityScale,
              unitCostMinor: 200000,
              taxRateBps: 1500,
              isTaxInclusive: false,
            ),
          ],
        ),
      );

      // Received Purchase Invoice:
      // 20 Laptops @ 2000.00 SAR = 40,000.00 SAR (4,000,000 minor)
      // 15 Mice @ 50.00 SAR = 750.00 SAR (75,000 minor)
      // Subtotal = 4,075,000 minor, Tax 15% = 611,250 minor, Net = 4,686,250 minor
      final receivedDraft = (await purchasesRepo.createDraftPurchaseInvoice(
        accessContext: ownerAContext,
        input: CreatePurchaseInvoiceInput(
          companyId: companyA.id,
          branchId: branch1Id,
          warehouseId: warehouse1Id,
          supplierId: supplierTech.id,
          idempotencyKey: 'rec-pur-1',
          lines: [
            CreatePurchaseLineInput(
              productId: productLaptop.product.id,
              variantId: laptopVariant.id,
              unitId: pcsUnit.id,
              conversionFactorScaled: AppConstants.quantityScale,
              quantityScaled: 20 * AppConstants.quantityScale,
              unitCostMinor: 200000,
              taxRateBps: 1500,
              isTaxInclusive: false,
            ),
            CreatePurchaseLineInput(
              productId: productMouse.product.id,
              variantId: mouseVariant.id,
              unitId: pcsUnit.id,
              conversionFactorScaled: AppConstants.quantityScale,
              quantityScaled: 15 * AppConstants.quantityScale,
              unitCostMinor: 5000,
              taxRateBps: 1500,
              isTaxInclusive: false,
            ),
          ],
        ),
      ))
          .getRight()
          .toNullable()!;

      final receivedPurchase = (await purchasesRepo.receivePurchaseInvoice(
        accessContext: ownerAContext,
        companyId: companyA.id,
        invoiceId: receivedDraft.invoice.id,
        receiveIdempotencyKey: 'rec-pur-confirm-1',
        initialPaidAmountMinor: 1000000, // 10,000.00 SAR paid
      ))
          .getRight()
          .toNullable()!;

      // Purchase Return: return 2 Laptops (2 * 2000.00 = 4000.00 SAR + 600.00 Tax = 4600.00 SAR)
      final laptopPurchaseLine = receivedPurchase.lines.firstWhere(
        (l) => l.variantId == laptopVariant.id,
      );
      await purchasesRepo.submitPurchaseReturn(
        accessContext: ownerAContext,
        input: SubmitPurchaseReturnInput(
          companyId: companyA.id,
          originalInvoiceId: receivedPurchase.invoice.id,
          idempotencyKey: 'pur-ret-1',
          lines: [
            PurchaseReturnLineInput(
              originalLineId: laptopPurchaseLine.id,
              returnQuantityScaled: 2 * AppConstants.quantityScale,
            ),
          ],
        ),
      );
      // Stock in Warehouse 1 now: 18 Laptops, 15 Mice.

      // -----------------------------------------------------------------------
      // STEP B: Inter-Branch Stock Transfer (Transfer 3 Laptops from Branch 1 to Branch 2)
      // -----------------------------------------------------------------------
      final transferDraft = (await inventoryRepo.createTransferDraft(
        accessContext: ownerAContext,
        input: CreateStockTransferInput(
          companyId: companyA.id,
          sourceBranchId: branch1Id,
          sourceWarehouseId: warehouse1Id,
          destinationBranchId: branch2Id,
          destinationWarehouseId: warehouse2Id,
          idempotencyKey: 'tr-1',
          items: [
            StockTransferItemInput(
              productId: productLaptop.product.id,
              variantId: laptopVariant.id,
              unitId: pcsUnit.id,
              conversionFactorScaled: AppConstants.quantityScale,
              unitQuantityScaled: 3 * AppConstants.quantityScale,
              unitCostMinor: 200000,
            ),
          ],
        ),
      ))
          .getRight()
          .toNullable()!;

      await inventoryRepo.dispatchTransfer(
        accessContext: ownerAContext,
        companyId: companyA.id,
        transferId: transferDraft.transfer.id,
        idempotencyKey: 'tr-1-dispatch',
      );

      await inventoryRepo.receiveTransfer(
        accessContext: ownerAContext,
        companyId: companyA.id,
        transferId: transferDraft.transfer.id,
        idempotencyKey: 'tr-1-receive',
      );
      // Stock now:
      // Warehouse 1: 15 Laptops, 15 Mice.
      // Warehouse 2: 3 Laptops (below reorder level of 5!).

      // -----------------------------------------------------------------------
      // STEP C: Open Cash Shift in Branch 1, Execute POS Sale, Return, & Expenses
      // -----------------------------------------------------------------------
      final shift1 = (await cashUseCases.openShift(
        accessContext: ownerAContext,
        input: OpenCashShiftInput(
          companyId: companyA.id,
          branchId: branch1Id,
          cashierUserId: ownerAContext.actorUserId,
          cashierNameSnapshot: 'المدير التنفيذي',
          openingCashMinor: 50000, // 500.00 SAR
          idempotencyKey: 'shift-1-open',
        ),
      ))
          .getRight()
          .toNullable()!;

      // POS Sale 1 in Branch 1:
      // - 4 Laptops @ 3,000.00 SAR = 12,000.00 SAR (1,200,000 minor), Line discount = 500.00 SAR (50,000 minor)
      // - 5 Mice @ 100.00 SAR = 500.00 SAR (50,000 minor), Line discount = 0
      // Invoice discount = 0
      // Subtotal = 1,250,000 minor
      // Discount = 50,000 minor
      // Taxable Excl Tax = 1,200,000 minor (12,000.00 SAR)
      // Tax 15% = 180,000 minor (1,800.00 SAR)
      // Net Total Incl Tax = 1,380,000 minor (13,800.00 SAR)
      // COGS = (4 * 200,000) + (5 * 5,000) = 800,000 + 25,000 = 825,000 minor
      final sale1 = (await posRepo.submitSaleCheckout(
        accessContext: ownerAContext,
        input: SubmitPosCheckoutInput(
          companyId: companyA.id,
          branchId: branch1Id,
          warehouseId: warehouse1Id,
          cashierUserId: ownerAContext.actorUserId,
          cashierNameSnapshot: 'المدير التنفيذي',
          paidCashMinor: 1380000,
          idempotencyKey: 'pos-sale-1',
          cartLines: [
            PosCartLineDraft(
              lineKey: 'l1',
              product: productLaptop.product,
              variant: laptopVariant,
              unit: pcsUnit,
              conversionFactorScaled: AppConstants.quantityScale,
              quantityScaled: 4 * AppConstants.quantityScale,
              unitPriceMinor: 300000,
              lineDiscountMinor: 50000,
            ),
            PosCartLineDraft(
              lineKey: 'l2',
              product: productMouse.product,
              variant: mouseVariant,
              unit: pcsUnit,
              conversionFactorScaled: AppConstants.quantityScale,
              quantityScaled: 5 * AppConstants.quantityScale,
              unitPriceMinor: 10000,
              lineDiscountMinor: 0,
            ),
          ],
        ),
      ))
          .getRight()
          .toNullable()!;

      // POS Sales Return in Branch 1:
      // Return 1 Mouse from Sale 1 (Price = 10,000 minor, Tax = 1,500 minor, Net = 11,500 minor, COGS = 5,000 minor)
      final mouseSaleLine = sale1.lines.firstWhere(
        (l) => l.variantId == mouseVariant.id,
      );
      await posRepo.submitSalesReturn(
        accessContext: ownerAContext,
        input: SubmitSalesReturnInput(
          companyId: companyA.id,
          originalInvoiceId: sale1.invoice.id,
          cashierUserId: ownerAContext.actorUserId,
          cashierNameSnapshot: 'المدير التنفيذي',
          idempotencyKey: 'pos-return-1',
          lines: [
            SalesReturnLineRequest(
              originalLineId: mouseSaleLine.id,
              returnQuantityScaled: 1 * AppConstants.quantityScale,
            ),
          ],
        ),
      );

      // POS Sale 2 in Branch 2:
      // Sell 1 Laptop @ 3,000.00 SAR (300,000 minor + 45,000 tax = 345,000 minor, COGS = 200,000 minor)
      await posRepo.submitSaleCheckout(
        accessContext: ownerAContext,
        input: SubmitPosCheckoutInput(
          companyId: companyA.id,
          branchId: branch2Id,
          warehouseId: warehouse2Id,
          cashierUserId: ownerAContext.actorUserId,
          cashierNameSnapshot: 'المدير التنفيذي',
          paidCashMinor: 345000,
          idempotencyKey: 'pos-sale-branch2',
          cartLines: [
            PosCartLineDraft(
              lineKey: 'b2-l1',
              product: productLaptop.product,
              variant: laptopVariant,
              unit: pcsUnit,
              conversionFactorScaled: AppConstants.quantityScale,
              quantityScaled: 1 * AppConstants.quantityScale,
              unitPriceMinor: 300000,
              lineDiscountMinor: 0,
            ),
          ],
        ),
      );

      // Record 2 Cash Expenses in Shift 1, and reverse 1 of them:
      // Expense 1 (Active): 15,000 minor (150.00 SAR)
      await cashUseCases.recordExpense(
        accessContext: ownerAContext,
        input: RecordCashExpenseInput(
          companyId: companyA.id,
          branchId: branch1Id,
          shiftId: shift1.id,
          categoryId: expenseCategoryOps.id,
          amountMinor: 15000,
          beneficiaryName: 'شركة الكهرباء',
          idempotencyKey: 'exp-active-1',
        ),
      );

      // Expense 2 (Reversed): 8,000 minor (80.00 SAR) -> must be excluded from operating profit subtraction
      final exp2 = (await cashUseCases.recordExpense(
        accessContext: ownerAContext,
        input: RecordCashExpenseInput(
          companyId: companyA.id,
          branchId: branch1Id,
          shiftId: shift1.id,
          categoryId: expenseCategoryOps.id,
          amountMinor: 8000,
          beneficiaryName: 'مصروف بالخطأ',
          idempotencyKey: 'exp-rev-2',
        ),
      ))
          .getRight()
          .toNullable()!;

      await cashUseCases.reverseExpense(
        accessContext: ownerAContext,
        input: ReverseCashExpenseInput(
          companyId: companyA.id,
          expenseId: exp2.id,
          reversalReason: 'إدخال مكرر بالخطأ',
          idempotencyKey: 'exp-rev-2-confirm',
        ),
      );

      // Close Shift 1 with a deliberate 1,000 minor (10.00 SAR) shortage to test Shift Discrepancy report
      final refreshedShift = (await cashUseCases.getShiftSummary(
        accessContext: ownerAContext,
        companyId: companyA.id,
        shiftId: shift1.id,
      ))
          .getRight()
          .toNullable()!;

      await cashUseCases.closeShift(
        accessContext: ownerAContext,
        input: CloseCashShiftInput(
          companyId: companyA.id,
          shiftId: shift1.id,
          countedCashMinor: refreshedShift.expectedCashMinor - 1000,
          closingNotes: 'عجز صندوق 10 ريال',
          closeIdempotencyKey: 'shift-1-close',
        ),
      );

      // -----------------------------------------------------------------------
      // STEP D: Generate Comprehensive Report Bundle & Verify All 12 Reports
      // -----------------------------------------------------------------------
      final reportRes = await generateReportsUseCase(
        accessContext: ownerAContext,
        filter: ReportFilterQuery(companyId: companyA.id),
      );
      expect(reportRes.isRight(), isTrue);
      final bundle = reportRes.getRight().toNullable()!;

      // Verify 100% cross-report reconciliation
      expect(bundle.reconciliationCheck.isFullyReconciled, isTrue);

      // Verify Report 12: Estimated Gross Profit & Operating Profit
      final profit = bundle.estimatedProfitReport;
      // Gross Sales Subtotal = Sale 1 (1,250,000) + Sale 2 (300,000) = 1,550,000 minor
      expect(profit.grossSalesSubtotalMinor, 1550000);
      // Total Discounts = 50,000 minor
      expect(profit.totalSalesDiscountsMinor, 50000);
      // Gross Sales Excl Tax = 1,200,000 + 300,000 = 1,500,000 minor
      expect(profit.grossSalesNetExclTaxMinor, 1500000);
      // Sales Returns Excl Tax = 1 Mouse @ 10,000 minor
      expect(profit.salesReturnsNetExclTaxMinor, 10000);
      // Net Sales Revenue Excl Tax = 1,500,000 - 10,000 = 1,490,000 minor
      expect(profit.netSalesRevenueExclTaxMinor, 1490000);
      // Net Tax Payable = (180,000 + 45,000) - 1,500 = 223,500 minor
      expect(profit.netTaxPayableOnSalesMinor, 223500);
      // Gross COGS = Sale 1 (825,000) + Sale 2 (200,000) = 1,025,000 minor
      expect(profit.grossCogsMinor, 1025000);
      // Returned Merchandise COGS = 1 Mouse (5,000 minor)
      expect(profit.returnedMerchandiseCogsMinor, 5000);
      // Net COGS = 1,025,000 - 5,000 = 1,020,000 minor
      expect(profit.netCogsMinor, 1020000);
      // Estimated Gross Profit = 1,490,000 - 1,020,000 = 470,000 minor (4,700.00 SAR)
      expect(profit.estimatedGrossProfitMinor, 470000);
      // Operating Cash Expenses (only active exp1 = 15,000; reversed exp2 = 8,000 is excluded!)
      expect(profit.operatingCashExpensesMinor, 15000);
      // Estimated Operating Profit = 470,000 - 15,000 = 455,000 minor
      expect(profit.estimatedOperatingProfitMinor, 455000);

      // Verify Report 1: Daily & Monthly Sales
      expect(bundle.dailySales.length, 1);
      expect(bundle.dailySales.first.salesInvoicesCount, 2);
      expect(bundle.dailySales.first.returnInvoicesCount, 1);
      expect(bundle.dailySales.first.netSalesExclTaxMinor, 1490000);
      expect(bundle.dailySales.first.estimatedGrossProfitMinor, 470000);
      expect(bundle.monthlySales.length, 1);
      expect(bundle.monthlySales.first.netSalesExclTaxMinor, 1490000);

      // Verify Report 2: Sales by Branch
      expect(bundle.salesByBranch.length, 2);
      final br1Sales = bundle.salesByBranch.firstWhere(
        (b) => b.branchId == branch1Id,
      );
      final br2Sales = bundle.salesByBranch.firstWhere(
        (b) => b.branchId == branch2Id,
      );
      expect(br1Sales.netSalesExclTaxMinor, 1190000); // 1,200,000 - 10,000
      expect(br1Sales.estimatedGrossProfitMinor, 370000); // 1,190,000 - 820,000
      expect(br2Sales.netSalesExclTaxMinor, 300000);
      expect(br2Sales.estimatedGrossProfitMinor, 100000); // 300,000 - 200,000

      // Verify Report 3: Sales by Cashier
      expect(bundle.salesByCashier.length, 1);
      expect(bundle.salesByCashier.first.salesCount, 2);
      expect(bundle.salesByCashier.first.returnsCount, 1);
      expect(bundle.salesByCashier.first.netSalesExclTaxMinor, 1490000);

      // Verify Report 4: Best-Selling Products
      expect(bundle.bestSellingProducts.length, 2);
      final bestLaptop = bundle.bestSellingProducts.firstWhere(
        (p) => p.sku == 'SKU-LAPTOP',
      );
      final bestMouse = bundle.bestSellingProducts.firstWhere(
        (p) => p.sku == 'SKU-MOUSE',
      );
      // 4 sold in Br1 + 1 sold in Br2 = 5 Laptops
      expect(bestLaptop.netSoldBaseQtyScaled, 5 * AppConstants.quantityScale);
      expect(bestLaptop.netCogsMinor, 1000000);
      // 5 sold in Br1 - 1 returned = 4 Mice
      expect(bestMouse.netSoldBaseQtyScaled, 4 * AppConstants.quantityScale);
      expect(bestMouse.netCogsMinor, 20000);

      // Verify Reports 5 & 6: Current Stock & Low-Stock Products
      // Warehouse 1 has:
      // - 11 Laptops (20 bought - 2 returned - 3 transferred - 4 sold = 11) @ 200,000 = 2,200,000 minor (reorder 5 -> OK)
      // - 11 Mice (15 bought - 5 sold + 1 returned = 11) @ 5,000 = 55,000 minor (reorder 20 -> LOW STOCK!)
      // Warehouse 2 has:
      // - 2 Laptops (3 transferred - 1 sold = 2) @ 200,000 = 400,000 minor (reorder 5 -> LOW STOCK!)
      expect(
        bundle.inventoryStockReport.totalInventoryValuationMinor,
        2200000 + 55000 + 400000,
      );
      expect(bundle.inventoryStockReport.lowStockItemsCount, 2);

      // Verify Report 7: Purchases Report (excludes Draft, includes Received & Purchase Return)
      expect(bundle.purchasesReport.draftPurchaseInvoicesCount, 1);
      expect(bundle.purchasesReport.receivedPurchaseInvoicesCount, 1);
      expect(bundle.purchasesReport.purchaseReturnInvoicesCount, 1);
      expect(bundle.purchasesReport.grossReceivedSubtotalMinor, 4075000);
      expect(bundle.purchasesReport.purchaseReturnsNetTotalMinor, 460000);

      // Verify Report 8: Expenses Report
      expect(bundle.expensesReport.activeExpensesCount, 1);
      expect(bundle.expensesReport.reversedExpensesCount, 1);
      expect(bundle.expensesReport.totalActiveExpensesMinor, 15000);
      expect(bundle.expensesReport.totalReversedExpensesMinor, 8000);

      // Verify Report 9: Shift Summaries Report
      expect(bundle.shiftsReport.totalShiftsCount, 1);
      expect(bundle.shiftsReport.closedShiftsCount, 1);
      expect(bundle.shiftsReport.totalShortageMinor, 1000);
      expect(bundle.shiftsReport.netDiscrepancyMinor, -1000);

      // Verify Report 10: Inventory Transfers Report
      expect(bundle.transfersReport.totalTransfersCount, 1);
      expect(bundle.transfersReport.receivedCompletedCount, 1);
      expect(bundle.transfersReport.totalTransferredValueMinor, 600000);

      // Verify Report 11: Returns Report (both Sales Return and Purchase Return)
      expect(bundle.returnsReport.salesReturnsCount, 1);
      expect(bundle.returnsReport.purchaseReturnsCount, 1);
      expect(bundle.returnsReport.returnTransactions.length, 2);

      // Verify Print & Export Service
      final printable = exportService.buildPrintableReportDocument(bundle);
      expect(printable.sections.length, 4);
      final csv = exportService.exportBundleToCsv(bundle);
      expect(csv.contains('مجمل الربح التقديري'), isTrue);
      final jsonStr = exportService.exportBundleToJson(bundle);
      expect(jsonStr.contains('"estimatedGrossProfitMinor": 470000'), isTrue);
    },
  );

  test(
    '2. Branch Filter & Date Range Filter Accuracy and Validation',
    () async {
      final laptopVariant = productLaptop.variants.first;

      // Seed stock in Branch 1 and Branch 2
      await inventoryRepo.recordStockMovement(
        accessContext: ownerAContext,
        input: RecordStockMovementInput(
          companyId: companyA.id,
          branchId: branch1Id,
          warehouseId: warehouse1Id,
          productId: productLaptop.product.id,
          variantId: laptopVariant.id,
          unitId: pcsUnit.id,
          movementType: StockMovementType.openingBalance,
          enteredQuantityScaled: 10 * AppConstants.quantityScale,
          conversionFactorScaled: AppConstants.quantityScale,
          unitCostMinor: 200000,
          referenceType: 'OPENING',
          idempotencyKey: 'open-br1',
        ),
      );
      await inventoryRepo.recordStockMovement(
        accessContext: ownerAContext,
        input: RecordStockMovementInput(
          companyId: companyA.id,
          branchId: branch2Id,
          warehouseId: warehouse2Id,
          productId: productLaptop.product.id,
          variantId: laptopVariant.id,
          unitId: pcsUnit.id,
          movementType: StockMovementType.openingBalance,
          enteredQuantityScaled: 10 * AppConstants.quantityScale,
          conversionFactorScaled: AppConstants.quantityScale,
          unitCostMinor: 200000,
          referenceType: 'OPENING',
          idempotencyKey: 'open-br2',
        ),
      );

      // Sale in Branch 1
      await posRepo.submitSaleCheckout(
        accessContext: ownerAContext,
        input: SubmitPosCheckoutInput(
          companyId: companyA.id,
          branchId: branch1Id,
          warehouseId: warehouse1Id,
          cashierUserId: ownerAContext.actorUserId,
          cashierNameSnapshot: 'كاشير الرياض',
          paidCashMinor: 345000,
          idempotencyKey: 'sale-br1-filter',
          cartLines: [
            PosCartLineDraft(
              lineKey: '1',
              product: productLaptop.product,
              variant: laptopVariant,
              unit: pcsUnit,
              conversionFactorScaled: AppConstants.quantityScale,
              quantityScaled: 1 * AppConstants.quantityScale,
              unitPriceMinor: 300000,
              lineDiscountMinor: 0,
            ),
          ],
        ),
      );

      // Sale in Branch 2 (2 units)
      await posRepo.submitSaleCheckout(
        accessContext: ownerAContext,
        input: SubmitPosCheckoutInput(
          companyId: companyA.id,
          branchId: branch2Id,
          warehouseId: warehouse2Id,
          cashierUserId: ownerAContext.actorUserId,
          cashierNameSnapshot: 'كاشير جدة',
          paidCashMinor: 690000,
          idempotencyKey: 'sale-br2-filter',
          cartLines: [
            PosCartLineDraft(
              lineKey: '1',
              product: productLaptop.product,
              variant: laptopVariant,
              unit: pcsUnit,
              conversionFactorScaled: AppConstants.quantityScale,
              quantityScaled: 2 * AppConstants.quantityScale,
              unitPriceMinor: 300000,
              lineDiscountMinor: 0,
            ),
          ],
        ),
      );

      // Filter by Branch 1 only
      final br1Bundle = (await generateReportsUseCase(
        accessContext: ownerAContext,
        filter: ReportFilterQuery(companyId: companyA.id, branchId: branch1Id),
      ))
          .getRight()
          .toNullable()!;
      expect(
        br1Bundle.estimatedProfitReport.netSalesRevenueExclTaxMinor,
        300000,
      );
      expect(br1Bundle.salesByBranch.length, 1);
      expect(br1Bundle.salesByBranch.first.branchId, branch1Id);

      // Filter by Branch 2 only
      final br2Bundle = (await generateReportsUseCase(
        accessContext: ownerAContext,
        filter: ReportFilterQuery(companyId: companyA.id, branchId: branch2Id),
      ))
          .getRight()
          .toNullable()!;
      expect(
        br2Bundle.estimatedProfitReport.netSalesRevenueExclTaxMinor,
        600000,
      );

      // Filter by future date range -> 0 sales
      final futureMs =
          DateTime.now().add(const Duration(days: 10)).millisecondsSinceEpoch;
      final futureBundle = (await generateReportsUseCase(
        accessContext: ownerAContext,
        filter: ReportFilterQuery(
          companyId: companyA.id,
          fromEpochMs: futureMs,
          toEpochMs: futureMs + 86400000,
        ),
      ))
          .getRight()
          .toNullable()!;
      expect(
        futureBundle.estimatedProfitReport.netSalesRevenueExclTaxMinor,
        0,
      );
      expect(futureBundle.dailySales, isEmpty);

      // Invalid Date Range (from > to) -> ValidationFailure
      final invalidDateRes = await generateReportsUseCase(
        accessContext: ownerAContext,
        filter: ReportFilterQuery(
          companyId: companyA.id,
          fromEpochMs: futureMs + 50000,
          toEpochMs: futureMs,
        ),
      );
      expect(invalidDateRes.isLeft(), isTrue);
      expect(invalidDateRes.getLeft().toNullable(), isA<ValidationFailure>());
    },
  );

  test(
    '3. Access Control: Cross-Company Isolation, Branch Assignment Restriction, and Missing Permission Rejection',
    () async {
      // 1. Cross-company attempt by Owner B on Company A
      final crossCompanyRes = await generateReportsUseCase(
        accessContext: ownerBContext,
        filter: ReportFilterQuery(companyId: companyA.id),
      );
      expect(crossCompanyRes.isLeft(), isTrue);
      expect(
        crossCompanyRes.getLeft().toNullable(),
        isA<TenantIsolationFailure>(),
      );

      // 2. Cashier without `accounting.view_reports` permission
      final cashierContext = AccessContext(
        actorUserId: 'cashier-1',
        actorCompanyId: companyA.id,
        roleCode: RoleCodes.cashier,
        isActorActive: true,
        grantedPermissions:
            AuthorizationGuard.defaultPermissionsForRole(RoleCodes.cashier)
                .toSet(),
        permittedBranchIds: {branch1Id},
      );
      final cashierRes = await generateReportsUseCase(
        accessContext: cashierContext,
        filter: ReportFilterQuery(companyId: companyA.id, branchId: branch1Id),
      );
      expect(cashierRes.isLeft(), isTrue);
      expect(cashierRes.getLeft().toNullable(), isA<AuthorizationFailure>());

      // 3. Branch Manager assigned ONLY to Branch 1 trying to query Branch 2
      final managerBranch1Only = AccessContext(
        actorUserId: 'mgr-br1',
        actorCompanyId: companyA.id,
        roleCode: RoleCodes.manager,
        isActorActive: true,
        grantedPermissions:
            AuthorizationGuard.defaultPermissionsForRole(RoleCodes.manager)
                .toSet(),
        permittedBranchIds: {branch1Id},
      );
      final unauthorizedBranchRes = await generateReportsUseCase(
        accessContext: managerBranch1Only,
        filter: ReportFilterQuery(companyId: companyA.id, branchId: branch2Id),
      );
      expect(unauthorizedBranchRes.isLeft(), isTrue);
      expect(
        unauthorizedBranchRes.getLeft().toNullable(),
        isA<TenantIsolationFailure>(),
      );

      // 4. Branch Manager assigned ONLY to Branch 1 querying with branchId == null
      // succeeds and automatically scopes results strictly to Branch 1
      final scopedRes = await generateReportsUseCase(
        accessContext: managerBranch1Only,
        filter: ReportFilterQuery(companyId: companyA.id),
      );
      expect(scopedRes.isRight(), isTrue);
    },
  );
}
