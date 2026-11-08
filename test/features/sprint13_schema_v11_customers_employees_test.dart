import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/database/app_database.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/cash_and_shifts/data/repositories/cash_and_shifts_repository_impl.dart';
import 'package:bizflow/features/customers/data/repositories/customers_repository_impl.dart';
import 'package:bizflow/features/customers/domain/entities/customer_entities.dart';
import 'package:bizflow/features/employees/data/repositories/employees_repository_impl.dart';
import 'package:bizflow/features/employees/domain/entities/employee_entities.dart';
import 'package:bizflow/features/pos_and_sales/data/repositories/pos_repository_impl.dart';
import 'package:bizflow/features/pos_and_sales/domain/entities/pos_entities.dart';
import 'package:bizflow/features/pos_and_sales/domain/repositories/i_pos_repository.dart';
import 'package:bizflow/features/reports_and_dashboard/data/repositories/reports_repository_impl.dart';
import 'package:bizflow/features/reports_and_dashboard/domain/entities/report_entities.dart';

void main() {
  late AppDatabase db;
  late CustomersRepositoryImpl customersRepo;
  late EmployeesRepositoryImpl employeesRepo;
  late PosRepositoryImpl posRepo;
  late CashAndShiftsRepositoryImpl cashRepo;
  late ReportsRepositoryImpl reportsRepo;

  const companyId = 'comp-rawaj-v11';
  const branchId = 'branch-main';
  const warehouseId = 'wh-main';
  const userId = 'user-owner';
  const productId = 'prod-coffee';
  const variantId = 'var-coffee';
  const unitId = 'unit-cup';

  const ownerCtx = AccessContext(
    actorUserId: userId,
    actorCompanyId: companyId,
    activeRoleCodes: {'owner'},
    grantedPermissions: PermissionKeys.allPermissions,
    assignedBranchIds: {branchId},
    isSuperAdminOrOwner: true,
  );

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    customersRepo = CustomersRepositoryImpl(db);
    employeesRepo = EmployeesRepositoryImpl(db);
    posRepo = PosRepositoryImpl(db);
    cashRepo = CashAndShiftsRepositoryImpl(db);
    reportsRepo = ReportsRepositoryImpl(db);

    final now = DateTime.now().millisecondsSinceEpoch;
    await db.customStatement(
      '''
      INSERT INTO companies (id, code, name_ar, base_currency, is_active, created_at, updated_at)
      VALUES (?, 'RAWAJ-01', 'شركة رواج للأعمال', 'SAR', 1, ?, ?);
      ''',
      [companyId, now, now],
    );
    await db.customStatement(
      '''
      INSERT INTO branches (id, company_id, code, name_ar, invoice_prefix, is_active, created_at, updated_at)
      VALUES (?, ?, 'BR-01', 'الفرع الرئيسي', 'INV', 1, ?, ?);
      ''',
      [branchId, companyId, now, now],
    );
    await db.customStatement(
      '''
      INSERT INTO warehouses (id, company_id, branch_id, code, name_ar, is_default_for_branch, is_active, created_at, updated_at)
      VALUES (?, ?, ?, 'WH-01', 'المستودع الرئيسي', 1, 1, ?, ?);
      ''',
      [warehouseId, companyId, branchId, now, now],
    );
    await db.customStatement(
      '''
      INSERT INTO users (id, company_id, default_branch_id, username, full_name, password_hash, password_salt, is_active, created_at, updated_at)
      VALUES (?, ?, ?, 'owner', 'د. أحمد محمد', 'hash', 'salt', 1, ?, ?);
      ''',
      [userId, companyId, branchId, now, now],
    );
    await db.customStatement(
      '''
      INSERT INTO units_of_measure (id, company_id, code, name_ar, is_active, created_at, updated_at)
      VALUES (?, ?, 'CUP', 'كوب', 1, ?, ?);
      ''',
      [unitId, companyId, now, now],
    );
    await db.customStatement(
      '''
      INSERT INTO products (id, company_id, base_unit_id, sku, name_ar, tax_rate_bps, track_inventory, is_active, created_at, updated_at)
      VALUES (?, ?, ?, 'SKU-COF', 'قهوة مختصة', 0, 1, 1, ?, ?);
      ''',
      [productId, companyId, unitId, now, now],
    );
    await db.customStatement(
      '''
      INSERT INTO product_variants (id, company_id, product_id, variant_code, name_ar, sale_price_minor, purchase_price_minor, average_cost_minor, is_default, is_active, created_at, updated_at)
      VALUES (?, ?, ?, 'VAR-COF', 'افتراضي', 5000, 2000, 2000, 1, 1, ?, ?);
      ''',
      [variantId, companyId, productId, now, now],
    );
    await db.customStatement(
      '''
      INSERT INTO stock_balances (id, company_id, branch_id, warehouse_id, product_id, variant_id, on_hand_scaled, reserved_scaled, in_transit_scaled, updated_at)
      VALUES ('sb-1', ?, ?, ?, ?, ?, 1000000, 0, 0, ?);
      ''',
      [companyId, branchId, warehouseId, productId, variantId, now],
    );
  });

  tearDown(() async {
    await db.close();
  });

  test('Unified Schema v11: Customers, Credit/Partial Sales, Receipts, Returns, Employees, Payroll & Reports', () async {
    expect(db.schemaVersion, equals(11));

    // 1. Open Cash Shift (1000.00 SAR = 100000 minor)
    final shiftEither = await cashRepo.openCashShift(
      actorContext: ownerCtx,
      companyId: companyId,
      branchId: branchId,
      openingCashMinor: 100000,
    );
    expect(shiftEither.isRight(), isTrue);
    final openShift = shiftEither.getRight().toNullable()!;

    // 2. Create Customer with credit limit 500.00 SAR (50000 minor)
    final custEither = await customersRepo.createCustomer(
      actorContext: ownerCtx,
      companyId: companyId,
      branchId: branchId,
      code: 'CUST-001',
      nameAr: 'شركة الأفق للتجارة',
      creditLimitMinor: 50000,
      openingBalanceMinor: 0,
    );
    expect(custEither.isRight(), isTrue);
    final customer = custEither.getRight().toNullable()!;
    expect(customer.currentBalanceMinor, equals(0));

    // 3. Complete Credit Sale (UNPAID) for 200.00 SAR (4 cups * 50.00)
    final creditSaleEither = await posRepo.completeSaleInvoice(
      actorContext: ownerCtx,
      companyId: companyId,
      branchId: branchId,
      warehouseId: warehouseId,
      idempotencyKey: 'idem-credit-sale-1',
      paymentMode: PosPaymentMode.credit,
      customerId: customer.id,
      paidCashMinor: 0,
      lines: const [
        PosCartLineDraft(
          productId: productId,
          variantId: variantId,
          unitId: unitId,
          quantityScaled: 40000,
          unitPriceMinor: 5000,
        ),
      ],
    );
    expect(creditSaleEither.isRight(), isTrue);
    final creditSale = creditSaleEither.getRight().toNullable()!;
    expect(creditSale.paymentStatus, equals('UNPAID'));
    expect(creditSale.paidAmountMinor, equals(0));
    expect(creditSale.remainingAmountMinor, equals(20000));

    // 4. Complete Partial Payment Sale (PARTIALLY_PAID) for 150.00 SAR (paid 50.00 cash, 100.00 credit)
    final partialSaleEither = await posRepo.completeSaleInvoice(
      actorContext: ownerCtx,
      companyId: companyId,
      branchId: branchId,
      warehouseId: warehouseId,
      idempotencyKey: 'idem-partial-sale-1',
      paymentMode: PosPaymentMode.partial,
      customerId: customer.id,
      paidCashMinor: 5000,
      lines: const [
        PosCartLineDraft(
          productId: productId,
          variantId: variantId,
          unitId: unitId,
          quantityScaled: 30000,
          unitPriceMinor: 5000,
        ),
      ],
    );
    expect(partialSaleEither.isRight(), isTrue);
    final partialSale = partialSaleEither.getRight().toNullable()!;
    expect(partialSale.paymentStatus, equals('PARTIALLY_PAID'));
    expect(partialSale.paidAmountMinor, equals(5000));
    expect(partialSale.remainingAmountMinor, equals(10000));

    // Verify customer balance is now 300.00 SAR (30000 minor)
    final custAfterSales = (await customersRepo.getCustomerById(
      actorContext: ownerCtx,
      companyId: companyId,
      customerId: customer.id,
    ))
        .getRight()
        .toNullable()!;
    expect(custAfterSales.currentBalanceMinor, equals(30000));

    // 5. Collect Customer Receipt of 120.00 SAR (12000 minor)
    final receiptEither = await customersRepo.collectCustomerReceipt(
      actorContext: ownerCtx,
      companyId: companyId,
      branchId: branchId,
      customerId: customer.id,
      amountMinor: 12000,
      paymentMethod: CustomerPaymentMethod.cash,
      idempotencyKey: 'idem-cust-rec-1',
      cashShiftId: openShift.id,
    );
    expect(receiptEither.isRight(), isTrue);

    final custAfterReceipt = (await customersRepo.getCustomerById(
      actorContext: ownerCtx,
      companyId: companyId,
      customerId: customer.id,
    ))
        .getRight()
        .toNullable()!;
    expect(custAfterReceipt.currentBalanceMinor, equals(18000));

    // 6. Partial return on Credit Sale (return 1 cup = 50.00 SAR -> reduces customer receivable by 5000)
    final returnEither = await posRepo.processSalesReturn(
      actorContext: ownerCtx,
      companyId: companyId,
      branchId: branchId,
      originalInvoiceId: creditSale.id,
      idempotencyKey: 'idem-credit-return-1',
      reason: 'إرجاع كوب واحد من فاتورة الآجل',
      returnLines: [
        SalesReturnLineRequest(
          originalLineId: creditSale.lines.first.id,
          returnQuantityScaled: 10000,
        ),
      ],
    );
    expect(returnEither.isRight(), isTrue);

    final custAfterReturn = (await customersRepo.getCustomerById(
      actorContext: ownerCtx,
      companyId: companyId,
      customerId: customer.id,
    ))
        .getRight()
        .toNullable()!;
    expect(custAfterReturn.currentBalanceMinor, equals(13000));

    // 7. Create Employee, Record Attendance, Issue Advance, Disburse Salary
    final empEither = await employeesRepo.createEmployee(
      actorContext: ownerCtx,
      companyId: companyId,
      branchId: branchId,
      code: 'EMP-101',
      fullName: 'خالد عبد الرحمن',
      jobTitle: 'كاشير أول',
      hireDateMs: DateTime.now().millisecondsSinceEpoch,
      salaryType: EmployeeSalaryType.monthly,
      salaryAmountMinor: 60000,
    );
    expect(empEither.isRight(), isTrue);
    final emp = empEither.getRight().toNullable()!;

    final attEither = await employeesRepo.recordAttendance(
      actorContext: ownerCtx,
      companyId: companyId,
      branchId: branchId,
      employeeId: emp.id,
      attendanceDate: '2025-11-01',
      status: AttendanceStatus.present,
      checkInAtMs: 1730444400000,
      checkOutAtMs: 1730473200000,
    );
    expect(attEither.isRight(), isTrue);

    final advEither = await employeesRepo.recordEmployeeAdvance(
      actorContext: ownerCtx,
      companyId: companyId,
      branchId: branchId,
      employeeId: emp.id,
      amountMinor: 10000,
      paymentMethod: 'CASH',
      idempotencyKey: 'idem-emp-adv-1',
      cashShiftId: openShift.id,
    );
    expect(advEither.isRight(), isTrue);

    final salEither = await employeesRepo.disburseEmployeeSalary(
      actorContext: ownerCtx,
      companyId: companyId,
      branchId: branchId,
      employeeId: emp.id,
      netCashPaidMinor: 50000,
      advanceDeductedMinor: 10000,
      periodLabel: '2025-11',
      paymentMethod: 'CASH',
      idempotencyKey: 'idem-emp-sal-1',
      cashShiftId: openShift.id,
    );
    expect(salEither.isRight(), isTrue);

    // 8. Verify Comprehensive Business Report Bundle includes Reports 13 & 14
    final reportEither = await reportsRepo.generateComprehensiveReportBundle(
      actorContext: ownerCtx,
      filter: const ReportFilterQuery(companyId: companyId),
    );
    expect(reportEither.isRight(), isTrue);
    final bundle = reportEither.getRight().toNullable()!;
    expect(bundle.customersReport.totalActiveCustomersCount, equals(1));
    expect(bundle.customersReport.totalOutstandingReceivablesMinor, equals(13000));
    expect(bundle.employeesReport.totalActiveEmployeesCount, equals(1));
    expect(bundle.employeesReport.totalSalariesPaidMinor, equals(50000));
    expect(bundle.employeesReport.totalOutstandingAdvancesMinor, equals(0));
  });
}
