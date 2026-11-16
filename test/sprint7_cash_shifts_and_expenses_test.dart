import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sql;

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
import 'package:bizflow/features/pos_and_sales/data/repositories/pos_repository_impl.dart';
import 'package:bizflow/features/pos_and_sales/domain/entities/pos_entities.dart';

void main() {
  late AppDatabase db;
  late CompanyRepositoryImpl companyRepo;
  late CatalogRepositoryImpl catalogRepo;
  late ManageCatalogUseCases catalogUseCases;
  late InventoryRepositoryImpl inventoryRepo;
  late PosRepositoryImpl posRepo;
  late CashRepositoryImpl cashRepo;
  late ManageCashUseCases cashUseCases;

  late CompanyEntity companyA;
  late String branchAId;
  late String warehouseAId;
  late AccessContext ownerAContext;

  late UnitOfMeasureEntity pcsUnitA;
  late ProductAggregate productCoffeeA;
  late ExpenseCategoryEntity opsCategoryA;

  late CompanyEntity companyB;
  late String branchBId;
  late AccessContext ownerBContext;

  setUp(() async {
    db = AppDatabase.forTesting();
    companyRepo = CompanyRepositoryImpl(db);
    catalogRepo = CatalogRepositoryImpl(db);
    catalogUseCases = ManageCatalogUseCases(catalogRepo);
    inventoryRepo = InventoryRepositoryImpl(db);
    posRepo = PosRepositoryImpl(db, inventoryRepo);
    cashRepo = CashRepositoryImpl(db);
    cashUseCases = ManageCashUseCases(cashRepo);

    const hasher = PasswordHasher();
    final setupUseCase = CreateInitialCompanyUseCase(companyRepo, hasher);

    // Company A
    final bundleA = (await setupUseCase.execute(
      companyCode: 'COMP-CASH-A',
      companyNameAr: 'شركة الرواد للتجزئة',
      baseCurrency: 'SAR',
      allowNegativeStock: true,
      mainBranchNameAr: 'فرع العليا',
      invoicePrefix: 'OLY',
      defaultWarehouseNameAr: 'مستودع العليا',
      adminUsername: 'owner_cash_a',
      adminFullName: 'المدير العام - أ',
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

    productCoffeeA = (await catalogUseCases.createProduct(
      accessContext: ownerAContext,
      companyId: companyA.id,
      baseUnitId: pcsUnitA.id,
      baseUnitAllowsDecimals: false,
      sku: 'COF-250G',
      nameAr: 'قهوة عربية فاخرة 250 جرام',
      purchasePriceMinor: 2500,
      salePriceMinor: 5000, // 50.00 SAR
      taxRateBps: 0, // Tax-exempt for clear cash arithmetic checks
    ))
        .getRight()
        .toNullable()!;

    final categoriesA = (await cashRepo.getExpenseCategories(
      accessContext: ownerAContext,
      companyId: companyA.id,
    ))
        .getRight()
        .toNullable()!;
    expect(categoriesA, isNotEmpty);
    opsCategoryA = categoriesA.firstWhere((c) => c.code == 'EXP-OPS');

    // Company B for cross-company isolation
    final bundleB = (await setupUseCase.execute(
      companyCode: 'COMP-CASH-B',
      companyNameAr: 'شركة النخيل التجارية',
      baseCurrency: 'SAR',
      allowNegativeStock: true,
      mainBranchNameAr: 'فرع الخبر',
      invoicePrefix: 'KHB',
      defaultWarehouseNameAr: 'مستودع الخبر',
      adminUsername: 'owner_cash_b',
      adminFullName: 'المدير العام - ب',
      adminPassword: 'Password123!',
    ))
        .getRight()
        .toNullable()!;

    companyB = bundleB.company;
    branchBId = bundleB.mainBranch.id;
    ownerBContext = AccessContext(
      actorUserId: bundleB.adminUser.id,
      actorCompanyId: companyB.id,
      roleCode: RoleCodes.owner,
      isActorActive: true,
      grantedPermissions: PermissionKeys.allPermissions.toSet(),
      permittedBranchIds: {branchBId},
    );
  });

  tearDown(() async {
    await db.close();
  });

  group('Sprint 7 — Cash Management, Shifts, Expenses, Reconciliation & Hardening', () {
    test(
      '1. End-to-end cash reconciliation: opening float, POS cash sales, POS returns, cash expenses, deposits, withdrawals, and shift summary breakdown',
      () async {
        // 1. Open Cash Shift with 500.00 SAR (50000 minor) opening float
        final openRes = await cashUseCases.openCashShift(
          accessContext: ownerAContext,
          companyId: companyA.id,
          branchId: branchAId,
          cashierNameSnapshot: 'أحمد الصالح',
          currencyCode: 'SAR',
          openingCashMinor: 50000,
          idempotencyKey: 'shf-open-001',
          openingNotes: 'عهدة بداية الوردية الصباحية',
        );
        expect(openRes.isRight(), isTrue);
        final shift = openRes.getRight().toNullable()!;
        expect(shift.shiftNumber, 'OLY-SHF-000001');
        expect(shift.status, CashShiftStatus.open);
        expect(shift.openingCashMinor, 50000);
        expect(shift.expectedCashMinor, 50000);

        // 2. Complete a POS Cash Sale of 2 PCS Coffee @ 50.00 SAR = 100.00 SAR (10000 minor)
        //    (Customer hands 150.00 SAR cash, receives 50.00 SAR change => net drawer inflow = +10000 minor)
        final saleRes = await posRepo.createCashSale(
          accessContext: ownerAContext,
          companyId: companyA.id,
          branchId: branchAId,
          warehouseId: warehouseAId,
          cashierNameSnapshot: 'أحمد الصالح',
          currencyCode: 'SAR',
          cartItems: [
            PosCartItem(
              cartLineKey: 'cof_1',
              product: productCoffeeA.product,
              variant: productCoffeeA.variants.first,
              unit: pcsUnitA,
              quantityScaled: 2 * AppConstants.quantityScaleFactor,
              unitPriceMinor: 5000,
            ),
          ],
          invoiceDiscountMinor: 0,
          paidCashMinor: 15000,
          idempotencyKey: 'pos-sale-in-shift-001',
        );
        expect(saleRes.isRight(), isTrue);
        final saleInvoice = saleRes.getRight().toNullable()!;

        // 3. Process a partial POS Sales Return of 1 PCS Coffee = -50.00 SAR (-5000 minor)
        final returnRes = await posRepo.createSalesReturn(
          accessContext: ownerAContext,
          companyId: companyA.id,
          originalInvoiceId: saleInvoice.id,
          cashierNameSnapshot: 'أحمد الصالح',
          returnLines: [
            ReturnLineInput(
              originalLineId: saleInvoice.lines.first.id,
              returnQuantityScaled: 1 * AppConstants.quantityScaleFactor,
            ),
          ],
          idempotencyKey: 'pos-ret-in-shift-001',
        );
        expect(returnRes.isRight(), isTrue);

        // 4. Record a Cash Expense of 35.00 SAR (3500 minor)
        final expRes = await cashUseCases.recordCashExpense(
          accessContext: ownerAContext,
          companyId: companyA.id,
          branchId: branchAId,
          shiftId: shift.id,
          categoryId: opsCategoryA.id,
          amountMinor: 3500,
          beneficiaryName: 'مؤسسة المياه',
          referenceNumber: 'REC-771',
          idempotencyKey: 'exp-in-shift-001',
          notes: 'شراء مياه وضيافة للفرع',
        );
        expect(expRes.isRight(), isTrue);

        // 5. Record an Authorized Cash Deposit (+200.00 SAR = 20000 minor)
        //    and an Authorized Cash Withdrawal (-300.00 SAR = 30000 minor)
        final depRes = await cashUseCases.recordTreasuryCashMovement(
          accessContext: ownerAContext,
          companyId: companyA.id,
          branchId: branchAId,
          shiftId: shift.id,
          direction: TreasuryMovementDirection.depositIn,
          amountMinor: 20000,
          reasonNotes: 'تغذية الصندوق بفكة نقدية من الخزينة الرئيسية',
          idempotencyKey: 'treasury-dep-001',
        );
        expect(depRes.isRight(), isTrue);

        final wdRes = await cashUseCases.recordTreasuryCashMovement(
          accessContext: ownerAContext,
          companyId: companyA.id,
          branchId: branchAId,
          shiftId: shift.id,
          direction: TreasuryMovementDirection.withdrawalOut,
          amountMinor: 30000,
          reasonNotes: 'توريد نقدي جزئي للخزينة الرئيسية',
          idempotencyKey: 'treasury-wd-001',
        );
        expect(wdRes.isRight(), isTrue);

        // 6. Verify Employee Shift Summary & Reconciliation Equation:
        //    Expected = 50000 (Opening) + 10000 (Sale) - 5000 (Return) - 3500 (Expense) + 20000 (Deposit) - 30000 (Withdrawal)
        //             = 41500 minor (415.00 SAR)
        final summaryRes = await cashRepo.getShiftSummary(
          accessContext: ownerAContext,
          companyId: companyA.id,
          shiftId: shift.id,
        );
        expect(summaryRes.isRight(), isTrue);
        final summary = summaryRes.getRight().toNullable()!;

        expect(summary.openingCashMinor, 50000);
        expect(summary.cashSalesInMinor, 10000);
        expect(summary.cashReturnsOutMinor, 5000);
        expect(summary.cashVoidsOutMinor, 0);
        expect(summary.netPosCashSalesMinor, 5000);
        expect(summary.netExpensesOutMinor, 3500);
        expect(summary.depositsInMinor, 20000);
        expect(summary.withdrawalsOutMinor, 30000);
        expect(summary.expectedCashMinor, 41500);
        expect(summary.isReconciliationConsistent, isTrue);
      },
    );

    test(
      '2. Duplicate transaction prevention & concurrent open shift prevention',
      () async {
        // Idempotent openCashShift retry with same key
        final open1 = await cashUseCases.openCashShift(
          accessContext: ownerAContext,
          companyId: companyA.id,
          branchId: branchAId,
          cashierNameSnapshot: 'أحمد',
          openingCashMinor: 20000,
          idempotencyKey: 'idem-open-shift-key',
        );
        final open2 = await cashUseCases.openCashShift(
          accessContext: ownerAContext,
          companyId: companyA.id,
          branchId: branchAId,
          cashierNameSnapshot: 'أحمد',
          openingCashMinor: 20000,
          idempotencyKey: 'idem-open-shift-key',
        );
        expect(open1.isRight(), isTrue);
        expect(open2.isRight(), isTrue);
        final shift = open1.getRight().toNullable()!;
        expect(shift.id, open2.getRight().toNullable()!.id);

        // Attempting to open a SECOND concurrent shift for the same cashier in the same branch -> ConflictFailure!
        final secondOpenAttempt = await cashUseCases.openCashShift(
          accessContext: ownerAContext,
          companyId: companyA.id,
          branchId: branchAId,
          cashierNameSnapshot: 'أحمد',
          openingCashMinor: 10000,
          idempotencyKey: 'different-open-shift-key',
        );
        expect(secondOpenAttempt.isLeft(), isTrue);
        expect(
          secondOpenAttempt.getLeft().toNullable(),
          isA<ConflictFailure>(),
        );

        // Idempotent expense retry with same key -> deducted ONCE
        final exp1 = await cashUseCases.recordCashExpense(
          accessContext: ownerAContext,
          companyId: companyA.id,
          branchId: branchAId,
          shiftId: shift.id,
          categoryId: opsCategoryA.id,
          amountMinor: 2500,
          idempotencyKey: 'idem-exp-001',
        );
        final exp2 = await cashUseCases.recordCashExpense(
          accessContext: ownerAContext,
          companyId: companyA.id,
          branchId: branchAId,
          shiftId: shift.id,
          categoryId: opsCategoryA.id,
          amountMinor: 2500,
          idempotencyKey: 'idem-exp-001',
        );
        expect(exp1.isRight(), isTrue);
        expect(exp2.isRight(), isTrue);
        expect(exp1.getRight().toNullable()!.id, exp2.getRight().toNullable()!.id);

        // Idempotent treasury deposit retry with same key -> added ONCE
        final dep1 = await cashUseCases.recordTreasuryCashMovement(
          accessContext: ownerAContext,
          companyId: companyA.id,
          branchId: branchAId,
          shiftId: shift.id,
          direction: TreasuryMovementDirection.depositIn,
          amountMinor: 5000,
          reasonNotes: 'إيداع فكة',
          idempotencyKey: 'idem-dep-001',
        );
        final dep2 = await cashUseCases.recordTreasuryCashMovement(
          accessContext: ownerAContext,
          companyId: companyA.id,
          branchId: branchAId,
          shiftId: shift.id,
          direction: TreasuryMovementDirection.depositIn,
          amountMinor: 5000,
          reasonNotes: 'إيداع فكة',
          idempotencyKey: 'idem-dep-001',
        );
        expect(dep1.isRight(), isTrue);
        expect(dep2.isRight(), isTrue);
        expect(dep1.getRight().toNullable()!.id, dep2.getRight().toNullable()!.id);

        // Expected cash: 20000 - 2500 + 5000 = 22500
        final summary = (await cashRepo.getShiftSummary(
          accessContext: ownerAContext,
          companyId: companyA.id,
          shiftId: shift.id,
        ))
            .getRight()
            .toNullable()!;
        expect(summary.expectedCashMinor, 22500);
        expect(summary.isReconciliationConsistent, isTrue);
      },
    );

    test(
      '3. Shift closing rules, shortage/overage discrepancy calculation, discrepancy review, and closed-shift protection',
      () async {
        // Open shift with 300.00 SAR (30000 minor)
        final shift = (await cashUseCases.openCashShift(
          accessContext: ownerAContext,
          companyId: companyA.id,
          branchId: branchAId,
          cashierNameSnapshot: 'خالد',
          openingCashMinor: 30000,
          idempotencyKey: 'shf-close-test-001',
        ))
            .getRight()
            .toNullable()!;

        // Record expense of 50.00 SAR (5000 minor) -> expected cash = 25000
        final exp = (await cashUseCases.recordCashExpense(
          accessContext: ownerAContext,
          companyId: companyA.id,
          branchId: branchAId,
          shiftId: shift.id,
          categoryId: opsCategoryA.id,
          amountMinor: 5000,
          idempotencyKey: 'exp-before-close-001',
        ))
            .getRight()
            .toNullable()!;

        // Close shift with actual counted cash = 240.00 SAR (24000 minor) -> SHORTAGE of -10.00 SAR (-1000 minor)
        final close1 = await cashUseCases.closeCashShift(
          accessContext: ownerAContext,
          companyId: companyA.id,
          shiftId: shift.id,
          countedCashMinor: 24000,
          closeIdempotencyKey: 'close-key-001',
          closingNotes: 'عجز 10 ريال عند العد النهائي',
        );
        expect(close1.isRight(), isTrue);
        final closedShift = close1.getRight().toNullable()!;
        expect(closedShift.isClosed, isTrue);
        expect(closedShift.expectedCashMinor, 25000);
        expect(closedShift.countedCashMinor, 24000);
        expect(closedShift.discrepancyMinor, -1000);
        expect(closedShift.discrepancyStatus, DiscrepancyStatus.shortage);
        expect(closedShift.needsDiscrepancyReview, isTrue);

        // Idempotent close retry with same key succeeds
        final closeRetry = await cashUseCases.closeCashShift(
          accessContext: ownerAContext,
          companyId: companyA.id,
          shiftId: shift.id,
          countedCashMinor: 24000,
          closeIdempotencyKey: 'close-key-001',
        );
        expect(closeRetry.isRight(), isTrue);

        // Re-closing with a DIFFERENT key fails with ConflictFailure
        final closeDifferentKey = await cashUseCases.closeCashShift(
          accessContext: ownerAContext,
          companyId: companyA.id,
          shiftId: shift.id,
          countedCashMinor: 25000,
          closeIdempotencyKey: 'close-key-002',
        );
        expect(closeDifferentKey.isLeft(), isTrue);
        expect(
          closeDifferentKey.getLeft().toNullable(),
          isA<ConflictFailure>(),
        );

        // Attempting to record an expense, reverse an expense, or record a deposit on a CLOSED shift MUST FAIL!
        final expOnClosed = await cashUseCases.recordCashExpense(
          accessContext: ownerAContext,
          companyId: companyA.id,
          branchId: branchAId,
          shiftId: shift.id,
          categoryId: opsCategoryA.id,
          amountMinor: 1000,
          idempotencyKey: 'exp-on-closed-shift',
        );
        expect(expOnClosed.isLeft(), isTrue);
        expect(expOnClosed.getLeft().toNullable(), isA<ConflictFailure>());

        final revOnClosed = await cashUseCases.reverseCashExpense(
          accessContext: ownerAContext,
          companyId: companyA.id,
          expenseId: exp.id,
          reversalReason: 'محاولة عكس بعد الإغلاق',
          idempotencyKey: 'rev-on-closed-shift',
        );
        expect(revOnClosed.isLeft(), isTrue);
        expect(revOnClosed.getLeft().toNullable(), isA<ConflictFailure>());

        final depOnClosed = await cashUseCases.recordTreasuryCashMovement(
          accessContext: ownerAContext,
          companyId: companyA.id,
          branchId: branchAId,
          shiftId: shift.id,
          direction: TreasuryMovementDirection.depositIn,
          amountMinor: 1000,
          reasonNotes: 'محاولة إيداع بعد الإغلاق',
          idempotencyKey: 'dep-on-closed-shift',
        );
        expect(depOnClosed.isLeft(), isTrue);
        expect(depOnClosed.getLeft().toNullable(), isA<ConflictFailure>());

        // SQLite triggers block deleting or altering financial figures on closed shift
        await expectLater(
          () => db.customStatement(
            "DELETE FROM cash_shifts WHERE id = '${shift.id}';",
          ),
          throwsA(anything),
        );
        await expectLater(
          () => db.customStatement(
            "UPDATE cash_shifts SET counted_cash_minor = 25000 WHERE id = '${shift.id}';",
          ),
          throwsA(anything),
        );
        await expectLater(
          () => db.customStatement(
            "UPDATE cash_shifts SET status = 'OPEN' WHERE id = '${shift.id}';",
          ),
          throwsA(anything),
        );

        // Authorized Manager/Owner reviews and approves the discrepancy
        final reviewRes = await cashUseCases.reviewShiftDiscrepancy(
          accessContext: ownerAContext,
          companyId: companyA.id,
          shiftId: shift.id,
          reviewNote: 'تمت مراجعة العجز (10 ريال) وقيده على عهدة أمين الصندوق',
        );
        expect(reviewRes.isRight(), isTrue);
        final reviewedShift = reviewRes.getRight().toNullable()!;
        expect(reviewedShift.discrepancyStatus, DiscrepancyStatus.reviewed);
        expect(reviewedShift.needsDiscrepancyReview, isFalse);
      },
    );

    test(
      '4. Auditable expense reversal on open shift & role-based authorization (Cashier vs Manager/Accountant vs Warehouse Keeper)',
      () async {
        // Cashier context: has `cash.operate`, does NOT have `cash.treasury_manage`
        final cashierPerms =
            AuthorizationGuard.defaultPermissionsForRole(RoleCodes.cashier);
        expect(cashierPerms.contains(PermissionKeys.cashOperate), isTrue);
        expect(
          cashierPerms.contains(PermissionKeys.cashTreasuryManage),
          isFalse,
        );

        final cashierContext = AccessContext(
          actorUserId: 'cashier-u1',
          actorCompanyId: companyA.id,
          roleCode: RoleCodes.cashier,
          isActorActive: true,
          grantedPermissions: cashierPerms.toSet(),
          permittedBranchIds: {branchAId},
        );

        // Cashier opens shift and records a cash expense
        final shift = (await cashUseCases.openCashShift(
          accessContext: cashierContext,
          companyId: companyA.id,
          branchId: branchAId,
          cashierNameSnapshot: 'سعد الكاشير',
          openingCashMinor: 10000,
          idempotencyKey: 'cashier-shift-001',
        ))
            .getRight()
            .toNullable()!;

        final exp = (await cashUseCases.recordCashExpense(
          accessContext: cashierContext,
          companyId: companyA.id,
          branchId: branchAId,
          shiftId: shift.id,
          categoryId: opsCategoryA.id,
          amountMinor: 2000,
          idempotencyKey: 'cashier-exp-001',
        ))
            .getRight()
            .toNullable()!;

        // Cashier is DENIED when attempting to reverse an expense or record a treasury withdrawal
        final cashierRevAttempt = await cashUseCases.reverseCashExpense(
          accessContext: cashierContext,
          companyId: companyA.id,
          expenseId: exp.id,
          reversalReason: 'إدخال بالخطأ',
          idempotencyKey: 'cashier-rev-denied',
        );
        expect(cashierRevAttempt.isLeft(), isTrue);
        expect(
          cashierRevAttempt.getLeft().toNullable(),
          isA<PermissionDeniedFailure>(),
        );

        final cashierWithdrawalAttempt =
            await cashUseCases.recordTreasuryCashMovement(
          accessContext: cashierContext,
          companyId: companyA.id,
          branchId: branchAId,
          shiftId: shift.id,
          direction: TreasuryMovementDirection.withdrawalOut,
          amountMinor: 5000,
          reasonNotes: 'سحب غير مصرح',
          idempotencyKey: 'cashier-wd-denied',
        );
        expect(cashierWithdrawalAttempt.isLeft(), isTrue);
        expect(
          cashierWithdrawalAttempt.getLeft().toNullable(),
          isA<PermissionDeniedFailure>(),
        );

        // Owner/Manager/Accountant reverses the erroneous expense while shift is OPEN
        final ownerRev = await cashUseCases.reverseCashExpense(
          accessContext: ownerAContext,
          companyId: companyA.id,
          expenseId: exp.id,
          reversalReason: 'تم تسجيل المبلغ مرتين بالخطأ وتم إرفاق الإيصال الصحيح',
          idempotencyKey: 'owner-rev-approved-001',
        );
        expect(ownerRev.isRight(), isTrue);
        expect(ownerRev.getRight().toNullable()!.isReversed, isTrue);

        // Verify expected_cash_minor is restored to 10000 (10000 - 2000 + 2000)
        final summary = (await cashRepo.getShiftSummary(
          accessContext: ownerAContext,
          companyId: companyA.id,
          shiftId: shift.id,
        ))
            .getRight()
            .toNullable()!;
        expect(summary.grossExpensesOutMinor, 2000);
        expect(summary.reversedExpensesInMinor, 2000);
        expect(summary.netExpensesOutMinor, 0);
        expect(summary.expectedCashMinor, 10000);
        expect(summary.isReconciliationConsistent, isTrue);

        // Cross-company isolation: Company B actor cannot view Company A shifts
        final crossRead = await cashRepo.getShiftsHistory(
          accessContext: ownerBContext,
          companyId: companyA.id,
        );
        expect(crossRead.isLeft(), isTrue);
        expect(crossRead.getLeft().toNullable(), isA<TenantIsolationFailure>());
      },
    );

    test(
      '5. Database migration from Schema v6 to Schema v7 preserves existing cash_movements and seeds default expense categories',
      () async {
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
          CREATE TABLE sales_invoices (
            id TEXT PRIMARY KEY NOT NULL,
            company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
            branch_id TEXT NOT NULL,
            warehouse_id TEXT NOT NULL,
            invoice_number TEXT NOT NULL,
            invoice_type TEXT NOT NULL DEFAULT 'SALE',
            status TEXT NOT NULL DEFAULT 'COMPLETED',
            original_invoice_id TEXT,
            cashier_user_id TEXT NOT NULL,
            cashier_name_snapshot TEXT NOT NULL,
            voided_by_user_id TEXT,
            void_reason TEXT,
            currency_code TEXT NOT NULL DEFAULT 'SAR',
            subtotal_minor INTEGER NOT NULL DEFAULT 0,
            line_discounts_total_minor INTEGER NOT NULL DEFAULT 0,
            invoice_discount_minor INTEGER NOT NULL DEFAULT 0,
            tax_total_minor INTEGER NOT NULL DEFAULT 0,
            net_total_minor INTEGER NOT NULL DEFAULT 0,
            paid_cash_minor INTEGER NOT NULL DEFAULT 0,
            change_due_minor INTEGER NOT NULL DEFAULT 0,
            idempotency_key TEXT NOT NULL,
            notes TEXT,
            created_at INTEGER NOT NULL,
            voided_at INTEGER,
            updated_at INTEGER NOT NULL,
            sync_version INTEGER NOT NULL DEFAULT 1,
            sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
            UNIQUE(company_id, id),
            UNIQUE(company_id, invoice_number),
            UNIQUE(company_id, idempotency_key),
            FOREIGN KEY (company_id, branch_id) REFERENCES branches(company_id, id) ON DELETE RESTRICT,
            FOREIGN KEY (company_id, warehouse_id) REFERENCES warehouses(company_id, id) ON DELETE RESTRICT
          );
          -- Legacy Schema v5/v6 cash_movements table (without shift_id and with invoice_id NOT NULL)
          CREATE TABLE cash_movements (
            id TEXT PRIMARY KEY NOT NULL,
            company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
            branch_id TEXT NOT NULL,
            invoice_id TEXT NOT NULL,
            movement_type TEXT NOT NULL,
            amount_minor INTEGER NOT NULL,
            currency_code TEXT NOT NULL DEFAULT 'SAR',
            cashier_user_id TEXT NOT NULL,
            idempotency_key TEXT NOT NULL,
            notes TEXT,
            created_at INTEGER NOT NULL,
            sync_version INTEGER NOT NULL DEFAULT 1,
            sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
            UNIQUE(company_id, idempotency_key),
            FOREIGN KEY (company_id, branch_id) REFERENCES branches(company_id, id) ON DELETE RESTRICT,
            FOREIGN KEY (company_id, invoice_id) REFERENCES sales_invoices(company_id, id) ON DELETE RESTRICT
          );
          INSERT INTO companies (id, code, name_ar, created_at, updated_at)
          VALUES ('comp-v6-1', 'V6-CO', 'شركة النسخة السادسة', 1700000000000, 1700000000000);
          INSERT INTO branches (id, company_id, code, name_ar, invoice_prefix, is_main_branch, created_at, updated_at)
          VALUES ('br-v6-1', 'comp-v6-1', 'MAIN', 'الفرع الرئيسي', 'V6B', 1, 1700000000000, 1700000000000);
          INSERT INTO warehouses (id, company_id, branch_id, code, name_ar, is_default_for_branch, created_at, updated_at)
          VALUES ('wh-v6-1', 'comp-v6-1', 'br-v6-1', 'WH-MAIN', 'المستودع الرئيسي', 1, 1700000000000, 1700000000000);
          INSERT INTO sales_invoices (
            id, company_id, branch_id, warehouse_id, invoice_number,
            cashier_user_id, cashier_name_snapshot, net_total_minor, paid_cash_minor,
            idempotency_key, created_at, updated_at
          ) VALUES (
            'inv-v6-1', 'comp-v6-1', 'br-v6-1', 'wh-v6-1', 'V6B-INV-000001',
            'u-1', 'كاشير قديم', 7500, 7500, 'idem-inv-v6-1', 1700000000000, 1700000000000
          );
          INSERT INTO cash_movements (
            id, company_id, branch_id, invoice_id, movement_type,
            amount_minor, currency_code, cashier_user_id, idempotency_key, notes, created_at
          ) VALUES (
            'cm-v6-1', 'comp-v6-1', 'br-v6-1', 'inv-v6-1', 'CASH_SALE_IN',
            7500, 'SAR', 'u-1', 'idem-cm-v6-1', 'حركة نقدية من الإصدار السادس', 1700000000000
          );
          PRAGMA user_version = 6;
        ''');

        final migratedDb = AppDatabase(NativeDatabase.opened(rawSqlite));
        try {
          // Verify historical v6 cash_movement row was preserved during table rebuild
          final cmRows = await migratedDb
              .customSelect("SELECT * FROM cash_movements WHERE id = 'cm-v6-1';")
              .get();
          expect(cmRows.length, 1);
          expect(cmRows.first.read<int>('amount_minor'), 7500);
          expect(cmRows.first.read<String>('source_type'), 'POS_INVOICE');

          // Verify default expense categories were seeded for comp-v6-1
          final migCashRepo = CashRepositoryImpl(migratedDb);
          final v6OwnerCtx = AccessContext(
            actorUserId: 'u-1',
            actorCompanyId: 'comp-v6-1',
            roleCode: RoleCodes.owner,
            isActorActive: true,
            grantedPermissions: PermissionKeys.allPermissions.toSet(),
            permittedBranchIds: {'br-v6-1'},
          );

          final cats = (await migCashRepo.getExpenseCategories(
            accessContext: v6OwnerCtx,
            companyId: 'comp-v6-1',
          ))
              .getRight()
              .toNullable()!;
          expect(cats.length, greaterThanOrEqualTo(5));

          // Verify opening a shift on the migrated database works seamlessly
          final shiftRes = await migCashRepo.openCashShift(
            accessContext: v6OwnerCtx,
            companyId: 'comp-v6-1',
            branchId: 'br-v6-1',
            cashierNameSnapshot: 'كاشير النسخة السابعة',
            currencyCode: 'SAR',
            openingCashMinor: 15000,
            idempotencyKey: 'v7-shift-after-mig',
          );
          expect(shiftRes.isRight(), isTrue);
          expect(shiftRes.getRight().toNullable()!.expectedCashMinor, 15000);
        } finally {
          await migratedDb.close();
        }
      },
    );
  });
}
