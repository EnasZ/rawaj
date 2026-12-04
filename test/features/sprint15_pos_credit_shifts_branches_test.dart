import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/database/app_database.dart';
import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/core/services/product_image_storage_service.dart';
import 'package:bizflow/features/auth_and_users/data/repositories/auth_repository_impl.dart';
import 'package:bizflow/features/cash_and_shifts/data/repositories/cash_repository_impl.dart';
import 'package:bizflow/features/catalog_and_products/domain/entities/catalog_entities.dart';
import 'package:bizflow/features/company_and_branches/data/repositories/company_repository_impl.dart';
import 'package:bizflow/features/company_and_branches/domain/entities/company_entity.dart';
import 'package:bizflow/features/company_and_branches/domain/usecases/manage_business_structure_usecases.dart';
import 'package:bizflow/features/customers/data/repositories/customers_repository_impl.dart';
import 'package:bizflow/features/inventory/data/repositories/inventory_repository_impl.dart';
import 'package:bizflow/features/inventory/domain/entities/inventory_entities.dart';
import 'package:bizflow/features/pos_and_sales/data/repositories/pos_repository_impl.dart';
import 'package:bizflow/features/pos_and_sales/domain/entities/pos_entities.dart';
import 'package:bizflow/features/purchases_and_suppliers/data/repositories/purchases_repository_impl.dart';
import 'package:bizflow/features/purchases_and_suppliers/domain/entities/purchase_entities.dart';

void main() {
  late AppDatabase db;
  late CompanyRepositoryImpl companyRepo;
  late InventoryRepositoryImpl inventoryRepo;
  late PosRepositoryImpl posRepo;
  late CustomersRepositoryImpl customersRepo;
  late CashRepositoryImpl cashRepo;
  late PurchasesRepositoryImpl purchasesRepo;

  const companyId = 'comp-rawaj-v12';
  const branchMainId = 'br-v12-main';
  const branchNorthId = 'br-v12-north';
  const whMainId = 'wh-v12-main';
  const whNorthId = 'wh-v12-north';
  const ownerId = 'usr-v12-owner';
  const cashierId = 'usr-v12-cashier';
  const productId = 'prod-v12-coffee';
  const variantId = 'var-v12-coffee';
  const unitKgId = 'unit-v12-kg';

  final ownerCtx = AccessContext(
    actorUserId: ownerId,
    actorCompanyId: companyId,
    roleCode: RoleCodes.owner,
    isActorActive: true,
    grantedPermissions:
        AuthorizationGuard.defaultPermissionsForRole(RoleCodes.owner).toSet(),
    permittedBranchIds: const {branchMainId, branchNorthId},
  );

  const restrictedCashierCtx = AccessContext(
    actorUserId: cashierId,
    actorCompanyId: companyId,
    roleCode: RoleCodes.cashier,
    isActorActive: true,
    grantedPermissions: {
      PermissionKeys.posOperate,
      PermissionKeys.cashOperate,
    },
    permittedBranchIds: {branchMainId},
  );

  const creditCashierCtx = AccessContext(
    actorUserId: cashierId,
    actorCompanyId: companyId,
    roleCode: RoleCodes.cashier,
    isActorActive: true,
    grantedPermissions: {
      PermissionKeys.posOperate,
      PermissionKeys.posCreditSale,
      PermissionKeys.cashOperate,
    },
    permittedBranchIds: {branchMainId},
  );

  late ProductEntity coffeeProduct;
  late ProductVariantEntity coffeeVariant;
  late UnitOfMeasureEntity kgUnit;

  setUp(() async {
    db = AppDatabase.forTesting();
    companyRepo = CompanyRepositoryImpl(db);
    inventoryRepo = InventoryRepositoryImpl(db);
    posRepo = PosRepositoryImpl(db, inventoryRepo);
    customersRepo = CustomersRepositoryImpl(db);
    cashRepo = CashRepositoryImpl(db);
    purchasesRepo = PurchasesRepositoryImpl(db, inventoryRepo);

    final now = DateTime.now().millisecondsSinceEpoch;
    await db.customStatement(
      '''
      INSERT INTO companies (id, code, name_ar, base_currency, is_active, created_at, updated_at)
      VALUES (?, 'RAWAJ-V12', 'شركة رواج التوسعية', 'SAR', 1, ?, ?);
      ''',
      [companyId, now, now],
    );
    await db.customStatement(
      '''
      INSERT INTO branches (id, company_id, code, name_ar, invoice_prefix, is_main_branch, is_active, created_at, updated_at)
      VALUES
        (?, ?, 'BR-HQ', 'الفرع الرئيسي', 'HQ', 1, 1, ?, ?),
        (?, ?, 'BR-NR', 'فرع الشمال', 'NR', 0, 1, ?, ?);
      ''',
      [branchMainId, companyId, now, now, branchNorthId, companyId, now, now],
    );
    await db.customStatement(
      '''
      INSERT INTO warehouses (id, company_id, branch_id, code, name_ar, is_default_pos_warehouse, is_active, created_at, updated_at)
      VALUES
        (?, ?, ?, 'WH-HQ', 'مستودع الرئيسي', 1, 1, ?, ?),
        (?, ?, ?, 'WH-NR', 'مستودع الشمال', 1, 1, ?, ?);
      ''',
      [
        whMainId,
        companyId,
        branchMainId,
        now,
        now,
        whNorthId,
        companyId,
        branchNorthId,
        now,
        now,
      ],
    );
    await db.customStatement(
      '''
      INSERT INTO users (id, company_id, default_branch_id, username, full_name, password_hash, password_salt, is_active, created_at, updated_at)
      VALUES
        (?, ?, ?, 'owner_v12', 'المالك العام', 'h', 's', 1, ?, ?),
        (?, ?, ?, 'cashier_v12', 'كاشير الفرع الرئيسي', 'h', 's', 1, ?, ?);
      ''',
      [ownerId, companyId, branchMainId, now, now, cashierId, companyId, branchMainId, now, now],
    );
    await db.customStatement(
      '''
      INSERT INTO units_of_measure (id, company_id, code, name_ar, allow_decimal_qty, is_active, created_at, updated_at)
      VALUES (?, ?, 'KG', 'كيلوجرام', 1, 1, ?, ?);
      ''',
      [unitKgId, companyId, now, now],
    );
    await db.customStatement(
      '''
      INSERT INTO products (id, company_id, base_unit_id, sku, name_ar, tax_rate_bps, track_inventory, is_active, created_at, updated_at)
      VALUES (?, ?, ?, 'SKU-BN-V12', 'بن عربي محمص', 0, 1, 1, ?, ?);
      ''',
      [productId, companyId, unitKgId, now, now],
    );
    await db.customStatement(
      '''
      INSERT INTO product_variants (id, company_id, product_id, variant_code, name_ar, sale_price_minor, cost_price_minor, is_default_variant, is_active, created_at, updated_at)
      VALUES (?, ?, ?, 'VAR-BN', 'افتراضي', 10000, 6000, 1, 1, ?, ?);
      ''',
      [variantId, companyId, productId, now, now],
    );
    await db.customStatement(
      '''
      INSERT INTO stock_balances (id, company_id, branch_id, warehouse_id, product_id, variant_id, quantity_on_hand_scaled, reserved_quantity_scaled, in_transit_quantity_scaled, weighted_avg_cost_scaled, updated_at)
      VALUES
        ('sb-hq', ?, ?, ?, ?, ?, 1000000, 0, 0, 60000000, ?),
        ('sb-nr', ?, ?, ?, ?, ?, 1000000, 0, 0, 60000000, ?);
      ''',
      [
        companyId,
        branchMainId,
        whMainId,
        productId,
        variantId,
        now,
        companyId,
        branchNorthId,
        whNorthId,
        productId,
        variantId,
        now,
      ],
    );

    kgUnit = const UnitOfMeasureEntity(
      id: unitKgId,
      companyId: companyId,
      code: 'KG',
      nameAr: 'كيلوجرام',
      allowDecimalQty: true,
      isActive: true,
    );
    coffeeVariant = const ProductVariantEntity(
      id: variantId,
      companyId: companyId,
      productId: productId,
      variantCode: 'VAR-BN',
      nameAr: 'افتراضي',
      purchasePriceMinor: 6000,
      salePriceMinor: 10000,
      minSalePriceMinor: 0,
      reorderLevelScaled: 0,
      isActive: true,
    );
    coffeeProduct = ProductEntity(
      id: productId,
      companyId: companyId,
      baseUnitId: unitKgId,
      sku: 'SKU-BN-V12',
      nameAr: 'بن عربي محمص',
      trackInventory: true,
      taxRateBps: 0,
      isTaxInclusive: false,
      isActive: true,
      createdAt: now,
    );
  });

  tearDown(() async {
    await db.close();
  });

  test(
    'Schema v12: tables, triggers, branch credit policies, credit due dates, partial settlement & consolidated summary',
    () async {
      expect(db.schemaVersion, equals(12));

      // Verify schema v12 tables exist
      final tables = await db
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'table' AND name IN ('branch_credit_settings', 'customer_branch_credit_limits', 'branch_suppliers', 'shift_notes', 'shift_note_audit_logs');",
          )
          .get();
      expect(tables.length, equals(5));

      // Verify products.image_path and sales_invoices.due_date columns exist
      final prodCols =
          await db.customSelect('PRAGMA table_info(products);').get();
      expect(
        prodCols.any((r) => r.read<String>('name') == 'image_path'),
        isTrue,
      );
      final invCols =
          await db.customSelect('PRAGMA table_info(sales_invoices);').get();
      expect(
        invCols.any((r) => r.read<String>('name') == 'due_date'),
        isTrue,
      );

      // Open cash shift for receipt settlement
      final openShift = (await cashRepo.openCashShift(
        accessContext: ownerCtx,
        companyId: companyId,
        branchId: branchMainId,
        cashierNameSnapshot: 'المالك العام',
        currencyCode: 'SAR',
        openingCashMinor: 50000,
        idempotencyKey: 'shift-v12-open-1',
        openingNotes: 'بداية الوردية الصباحية',
      ))
          .getRight()
          .toNullable()!;

      // Create customer
      final customer = (await customersRepo.createCustomer(
        accessContext: ownerCtx,
        companyId: companyId,
        branchId: branchMainId,
        code: 'CUST-V12',
        nameAr: 'محمصة الواحة',
        creditLimitMinor: 100000,
        paymentTermsDays: 14,
      ))
          .getRight()
          .toNullable()!;

      // Configure branchMainId: credit enabled, defaultDueDays = 10
      final settingsUpdate = await companyRepo.updateBranchCreditSettings(
        accessContext: ownerCtx,
        settings: const BranchCreditSettingsEntity(
          branchId: branchMainId,
          companyId: companyId,
          creditEnabled: true,
          defaultDueDays: 10,
        ),
      );
      expect(settingsUpdate.isRight(), isTrue);

      // Configure branchNorthId: credit DISABLED
      final northDisabled = await companyRepo.updateBranchCreditSettings(
        accessContext: ownerCtx,
        settings: const BranchCreditSettingsEntity(
          branchId: branchNorthId,
          companyId: companyId,
          creditEnabled: false,
          defaultDueDays: 30,
        ),
      );
      expect(northDisabled.isRight(), isTrue);

      final cartLine = [
        PosCartItem(
          cartLineKey: '${variantId}_$unitKgId',
          product: coffeeProduct,
          variant: coffeeVariant,
          unit: kgUnit,
          quantityScaled: 20000, // 2 KG * 100.00 = 200.00 SAR (20000 minor)
          unitPriceMinor: 10000,
        ),
      ];

      // 1. Cashier without posCreditSale permission must be blocked
      final deniedNoPerm = await posRepo.createCashSale(
        accessContext: restrictedCashierCtx,
        companyId: companyId,
        branchId: branchMainId,
        warehouseId: whMainId,
        cashierNameSnapshot: 'كاشير الفرع الرئيسي',
        currencyCode: 'SAR',
        cartItems: cartLine,
        invoiceDiscountMinor: 0,
        paidCashMinor: 0,
        paymentMode: PosPaymentMode.credit,
        customerId: customer.id,
        idempotencyKey: 'sale-denied-perm',
      );
      expect(deniedNoPerm.isLeft(), isTrue);
      expect(deniedNoPerm.getLeft().toNullable(), isA<AuthorizationFailure>());

      // 2. Credit sale on credit-disabled North branch must be rejected
      final deniedBranch = await posRepo.createCashSale(
        accessContext: ownerCtx,
        companyId: companyId,
        branchId: branchNorthId,
        warehouseId: whNorthId,
        cashierNameSnapshot: 'المالك العام',
        currencyCode: 'SAR',
        cartItems: cartLine,
        invoiceDiscountMinor: 0,
        paidCashMinor: 0,
        paymentMode: PosPaymentMode.credit,
        customerId: customer.id,
        idempotencyKey: 'sale-denied-branch',
      );
      expect(deniedBranch.isLeft(), isTrue);
      expect(deniedBranch.getLeft().toNullable(), isA<ValidationFailure>());

      // 3. Per-branch customer credit limit restriction
      final limitEither = await customersRepo.upsertCustomerBranchCreditLimit(
        accessContext: ownerCtx,
        companyId: companyId,
        branchId: branchMainId,
        customerId: customer.id,
        isCreditAllowed: true,
        creditLimitMinor: 15000, // lower than 20000
        paymentTermsDays: 7,
      );
      expect(limitEither.isRight(), isTrue);

      final overLimitRes = await posRepo.createCashSale(
        accessContext: creditCashierCtx,
        companyId: companyId,
        branchId: branchMainId,
        warehouseId: whMainId,
        cashierNameSnapshot: 'كاشير الفرع الرئيسي',
        currencyCode: 'SAR',
        cartItems: cartLine,
        invoiceDiscountMinor: 0,
        paidCashMinor: 0,
        paymentMode: PosPaymentMode.credit,
        customerId: customer.id,
        idempotencyKey: 'sale-over-branch-limit',
      );
      expect(overLimitRes.isLeft(), isTrue);
      expect(overLimitRes.getLeft().toNullable(), isA<ValidationFailure>());

      // Raise branch credit limit and create credit sale with explicit past due date (overdue check)
      await customersRepo.upsertCustomerBranchCreditLimit(
        accessContext: ownerCtx,
        companyId: companyId,
        branchId: branchMainId,
        customerId: customer.id,
        isCreditAllowed: true,
        creditLimitMinor: 50000,
        paymentTermsDays: 7,
      );

      final threeDaysAgoMs = DateTime.now()
          .subtract(const Duration(days: 3))
          .millisecondsSinceEpoch;

      final creditRes = await posRepo.createCashSale(
        accessContext: creditCashierCtx,
        companyId: companyId,
        branchId: branchMainId,
        warehouseId: whMainId,
        cashierNameSnapshot: 'كاشير الفرع الرئيسي',
        currencyCode: 'SAR',
        cartItems: cartLine,
        invoiceDiscountMinor: 0,
        paidCashMinor: 0,
        paymentMode: PosPaymentMode.credit,
        customerId: customer.id,
        dueDate: threeDaysAgoMs,
        idempotencyKey: 'sale-credit-ok-1',
      );
      expect(creditRes.isRight(), isTrue);
      final savedCredit = creditRes.getRight().toNullable()!;
      expect(savedCredit.dueDate, equals(threeDaysAgoMs));
      expect(savedCredit.remainingAmountMinor, equals(20000));

      // Verify dueDate persists on reopen (getInvoiceById)
      final reopened = (await posRepo.getInvoiceById(
        accessContext: ownerCtx,
        companyId: companyId,
        invoiceId: savedCredit.id,
      ))
          .getRight()
          .toNullable()!;
      expect(reopened.dueDate, equals(threeDaysAgoMs));

      // Verify auto-calculated default due date when omitted (should be > createdAt)
      final autoDueRes = await posRepo.createCashSale(
        accessContext: creditCashierCtx,
        companyId: companyId,
        branchId: branchMainId,
        warehouseId: whMainId,
        cashierNameSnapshot: 'كاشير الفرع الرئيسي',
        currencyCode: 'SAR',
        cartItems: cartLine,
        invoiceDiscountMinor: 0,
        paidCashMinor: 10000, // partial: 100 paid, 100 credit
        paymentMode: PosPaymentMode.partial,
        customerId: customer.id,
        idempotencyKey: 'sale-partial-autodue',
      );
      expect(autoDueRes.isRight(), isTrue);
      final partialInv = autoDueRes.getRight().toNullable()!;
      expect(partialInv.dueDate, isNotNull);
      expect(partialInv.dueDate!, greaterThan(partialInv.createdAt));

      // Verify overdue filtering & consolidated owner receivables summary
      final overdueList = (await customersRepo.listCreditInvoices(
        accessContext: ownerCtx,
        companyId: companyId,
        overdueOnly: true,
      ))
          .getRight()
          .toNullable()!;
      expect(overdueList.length, equals(1));
      expect(overdueList.first.invoiceId, equals(savedCredit.id));
      expect(overdueList.first.isOverdue, isTrue);

      final summaryBeforePay = (await customersRepo.getConsolidatedReceivablesSummary(
        accessContext: ownerCtx,
        companyId: companyId,
      ))
          .getRight()
          .toNullable()!;
      expect(summaryBeforePay.totalOpenMinor, equals(30000));
      expect(summaryBeforePay.overdueInvoicesCount, equals(1));
      expect(summaryBeforePay.overdueAmountMinor, equals(20000));

      // Partial invoice settlement (pay 80.00 SAR toward savedCredit, leaving 120.00)
      final receiptRes = await customersRepo.recordCustomerReceipt(
        accessContext: ownerCtx,
        companyId: companyId,
        branchId: branchMainId,
        shiftId: openShift.id,
        customerId: customer.id,
        salesInvoiceId: savedCredit.id,
        amountMinor: 8000,
        paymentMethod: 'CASH',
        idempotencyKey: 'rcpt-partial-inv-1',
      );
      expect(receiptRes.isRight(), isTrue);

      final afterPartialSettle = (await posRepo.getInvoiceById(
        accessContext: ownerCtx,
        companyId: companyId,
        invoiceId: savedCredit.id,
      ))
          .getRight()
          .toNullable()!;
      expect(afterPartialSettle.paymentStatus, equals('PARTIALLY_PAID'));
      expect(afterPartialSettle.paidAmountMinor, equals(8000));
      expect(afterPartialSettle.remainingAmountMinor, equals(12000));
      expect(afterPartialSettle.dueDate, equals(threeDaysAgoMs));
    },
  );

  test(
    'Shift Notes: create, edit, soft-delete with immutable shift_note_audit_logs & RBAC enforcement',
    () async {
      final openShift = (await cashRepo.openCashShift(
        accessContext: creditCashierCtx,
        companyId: companyId,
        branchId: branchMainId,
        cashierNameSnapshot: 'كاشير الفرع الرئيسي',
        currencyCode: 'SAR',
        openingCashMinor: 25000,
        idempotencyKey: 'shift-notes-open-1',
        openingNotes: 'تأكد من فئة الخمسين ريال',
      ))
          .getRight()
          .toNullable()!;
      expect(openShift.openingNotes, equals('تأكد من فئة الخمسين ريال'));

      // Add shift note
      final addedEither = await cashRepo.addShiftNote(
        accessContext: creditCashierCtx,
        companyId: companyId,
        shiftId: openShift.id,
        authorNameSnapshot: 'كاشير الفرع الرئيسي',
        noteText: 'ملاحظة مبدئية: تم استبدال لفافة الطابعة',
      );
      expect(addedEither.isRight(), isTrue);
      final note = addedEither.getRight().toNullable()!;

      // Restricted cashier cannot edit/delete without cashTreasuryManage permission
      final editDenied = await cashRepo.updateShiftNote(
        accessContext: restrictedCashierCtx,
        companyId: companyId,
        noteId: note.id,
        actorNameSnapshot: 'كاشير الفرع الرئيسي',
        newNoteText: 'تعديل غير مصرح به',
      );
      expect(editDenied.isLeft(), isTrue);
      expect(editDenied.getLeft().toNullable(), isA<AuthorizationFailure>());

      // Owner edits note, then deletes note
      final editedEither = await cashRepo.updateShiftNote(
        accessContext: ownerCtx,
        companyId: companyId,
        noteId: note.id,
        actorNameSnapshot: 'المالك العام',
        newNoteText: 'ملاحظة محدثة: تم استبدال لفافتي طباعة',
      );
      expect(editedEither.isRight(), isTrue);

      final deletedEither = await cashRepo.deleteShiftNote(
        accessContext: ownerCtx,
        companyId: companyId,
        noteId: note.id,
        actorNameSnapshot: 'المالك العام',
      );
      expect(deletedEither.isRight(), isTrue);

      // Active notes list hides soft-deleted note, while includeDeleted preserves it
      final activeNotes = (await cashRepo.getShiftNotes(
        accessContext: ownerCtx,
        companyId: companyId,
        shiftId: openShift.id,
      ))
          .getRight()
          .toNullable()!;
      expect(activeNotes, isEmpty);

      final allNotes = (await cashRepo.getShiftNotes(
        accessContext: ownerCtx,
        companyId: companyId,
        shiftId: openShift.id,
        includeDeleted: true,
      ))
          .getRight()
          .toNullable()!;
      expect(allNotes.length, equals(1));
      expect(allNotes.first.isDeleted, isTrue);

      // Immutable audit log contains CREATE, UPDATE, DELETE entries for manager review
      final auditLogs = (await cashRepo.getShiftNoteAuditLogs(
        accessContext: ownerCtx,
        companyId: companyId,
        shiftId: openShift.id,
      ))
          .getRight()
          .toNullable()!;
      expect(auditLogs.length, greaterThanOrEqualTo(3));
      expect(auditLogs.any((a) => a.actionType == 'CREATE'), isTrue);
      expect(
        auditLogs.any(
          (a) =>
              a.actionType == 'UPDATE' &&
              a.previousText == 'ملاحظة مبدئية: تم استبدال لفافة الطابعة' &&
              a.newText == 'ملاحظة محدثة: تم استبدال لفافتي طباعة',
        ),
        isTrue,
      );
      expect(auditLogs.any((a) => a.actionType == 'DELETE'), isTrue);
    },
  );

  test(
    'Per-branch supplier assignment, branch filtering, branch-scoped balances vs company total',
    () async {
      // Create supplier assigned ONLY to Main Branch
      final supMainOnly = (await purchasesRepo.createSupplier(
        accessContext: ownerCtx,
        companyId: companyId,
        code: 'SUP-MAIN',
        nameAr: 'مورد البن المركزي',
        branchIds: const [branchMainId],
      ))
          .getRight()
          .toNullable()!;

      // Create supplier assigned to BOTH Main & North branches
      final supBoth = (await purchasesRepo.createSupplier(
        accessContext: ownerCtx,
        companyId: companyId,
        code: 'SUP-BOTH',
        nameAr: 'مورد التغليف العام',
        branchIds: const [branchMainId, branchNorthId],
      ))
          .getRight()
          .toNullable()!;

      final northSuppliers = (await purchasesRepo.getSuppliers(
        accessContext: ownerCtx,
        companyId: companyId,
        branchId: branchNorthId,
      ))
          .getRight()
          .toNullable()!;
      expect(northSuppliers.map((s) => s.id), contains(supBoth.id));
      expect(northSuppliers.map((s) => s.id), isNot(contains(supMainOnly.id)));

      // Record a purchase invoice on Main branch (1000 minor) and one on North branch (2500 minor) for supBoth
      final draftLine1000 = PurchaseLineDraft(
        draftLineKey: 'l1',
        product: coffeeProduct,
        variant: coffeeVariant,
        unit: kgUnit,
        quantityScaled: 10000, // 1 KG
        unitCostMinor: 1000,
        taxRateBps: 0,
      );
      final draftLine2500 = PurchaseLineDraft(
        draftLineKey: 'l2',
        product: coffeeProduct,
        variant: coffeeVariant,
        unit: kgUnit,
        quantityScaled: 10000, // 1 KG
        unitCostMinor: 2500,
        taxRateBps: 0,
      );

      final piMain = await purchasesRepo.createPurchaseInvoice(
        accessContext: ownerCtx,
        companyId: companyId,
        branchId: branchMainId,
        warehouseId: whMainId,
        supplierId: supBoth.id,
        currencyCode: 'SAR',
        lines: [draftLine1000],
        paidAmountMinor: 200, // main branch unpaid = 800
        receiveImmediately: true,
        idempotencyKey: 'pi-branch-main-1',
      );
      expect(piMain.isRight(), isTrue);

      final piNorth = await purchasesRepo.createPurchaseInvoice(
        accessContext: ownerCtx,
        companyId: companyId,
        branchId: branchNorthId,
        warehouseId: whNorthId,
        supplierId: supBoth.id,
        currencyCode: 'SAR',
        lines: [draftLine2500],
        paidAmountMinor: 500, // north branch unpaid = 2000
        receiveImmediately: true,
        idempotencyKey: 'pi-branch-north-1',
      );
      expect(piNorth.isRight(), isTrue);

      // Query supBoth scoped to North branch -> branchBalanceMinor = 2000, currentBalanceMinor = 2800
      final supNorthView = (await purchasesRepo.getSuppliers(
        accessContext: ownerCtx,
        companyId: companyId,
        branchId: branchNorthId,
      ))
          .getRight()
          .toNullable()!
          .firstWhere((s) => s.id == supBoth.id);
      expect(supNorthView.branchBalanceMinor, equals(2000));
      expect(supNorthView.currentBalanceMinor, equals(2800));

      // Filter purchase invoices by North branch
      final northInvoices = (await purchasesRepo.getPurchaseInvoices(
        accessContext: ownerCtx,
        companyId: companyId,
        filter: const PurchaseFilterQuery(branchId: branchNorthId),
      ))
          .getRight()
          .toNullable()!;
      expect(northInvoices.length, equals(1));
      expect(northInvoices.first.branchId, equals(branchNorthId));
    },
  );

  test(
    'ProductImageStorageService: resizes/compresses into managed product_images folder and safely handles missing files',
    () async {
      final tempRoot = Directory.systemTemp.createTempSync('rawaj_img_test_');
      try {
        final srcFile = File('${tempRoot.path}/large_coffee.png');
        final bigImg = img.Image(width: 1400, height: 1000);
        img.fill(bigImg, color: img.ColorRgb8(120, 72, 40));
        await srcFile.writeAsBytes(img.encodePng(bigImg), flush: true);

        final docDir = Directory('${tempRoot.path}/docs')..createSync();
        final service = ProductImageStorageService(
          documentsDirectoryProvider: () async => docDir,
        );

        final savedPath = await service.importImageFile(
          sourcePath: srcFile.path,
          productHintId: 'prod-coffee-01',
        );
        expect(savedPath, isNotNull);
        expect(savedPath!.endsWith('.jpg'), isTrue);
        expect(savedPath.contains('product_images'), isTrue);
        expect(ProductImageStorageService.fileExistsSync(savedPath), isTrue);

        final decodedSaved =
            img.decodeImage(await File(savedPath).readAsBytes())!;
        expect(decodedSaved.width, lessThanOrEqualTo(720));
        expect(decodedSaved.height, lessThanOrEqualTo(720));

        // Delete managed file & confirm safe missing-file fallback
        await service.deleteManagedImage(savedPath);
        expect(ProductImageStorageService.fileExistsSync(savedPath), isFalse);
        expect(ProductImageStorageService.fileExistsSync(null), isFalse);
        expect(ProductImageStorageService.fileExistsSync('/nonexistent/x.jpg'),
            isFalse);
      } finally {
        if (tempRoot.existsSync()) {
          tempRoot.deleteSync(recursive: true);
        }
      }
    },
  );

  test(
    'Branch creation linked to Main Branch + mutual cross-branch visibility + linkAllBranchesWithMain',
    () async {
      final authRepo = AuthRepositoryImpl(db);
      final structureUseCases = ManageBusinessStructureUseCases(companyRepo);

      // Seed Main Branch custom credit settings (14 days) and Main Branch supplier
      await companyRepo.updateBranchCreditSettings(
        accessContext: ownerCtx,
        settings: const BranchCreditSettingsEntity(
          branchId: branchMainId,
          companyId: companyId,
          creditEnabled: true,
          defaultDueDays: 14,
          requireManagerApprovalOverLimit: true,
        ),
      );
      final mainSupplier = (await purchasesRepo.createSupplier(
        accessContext: ownerCtx,
        companyId: companyId,
        code: 'SUP-LINK-HQ',
        nameAr: 'مورد البن المركزي المشترك',
        branchIds: const [branchMainId],
      ))
          .getRight()
          .toNullable()!;

      // Create new branch linked with Main Branch + default warehouse + mutual staff visibility
      final newBranchRes = await structureUseCases.createBranch(
        accessContext: ownerCtx,
        companyId: companyId,
        code: 'BR-MAADI',
        nameAr: 'فرع المعادي',
        invoicePrefix: 'MD-',
        createDefaultWarehouse: true,
        linkWithMainBranch: true,
        shareBranchVisibilityWithStaff: true,
      );
      expect(newBranchRes.isRight(), isTrue);
      final newBranch = newBranchRes.getRight().toNullable()!;

      // 1. Default POS warehouse was created automatically for the new branch
      final newBranchWarehouses = (await companyRepo.getWarehousesByCompany(
        companyId,
        branchId: newBranch.id,
        accessContext: ownerCtx,
      ))
          .getRight()
          .toNullable()!;
      expect(newBranchWarehouses.length, equals(1));
      expect(newBranchWarehouses.first.isDefaultPosWarehouse, isTrue);

      // 2. Credit policy inherited from Main Branch
      final inheritedCredit = (await companyRepo.getBranchCreditSettings(
        accessContext: ownerCtx,
        companyId: companyId,
        branchId: newBranch.id,
      ))
          .getRight()
          .toNullable()!;
      expect(inheritedCredit.defaultDueDays, equals(14));
      expect(inheritedCredit.requireManagerApprovalOverLimit, isTrue);

      // 3. Supplier linked automatically from Main Branch
      final newBranchSuppliers = (await purchasesRepo.getSuppliers(
        accessContext: ownerCtx,
        companyId: companyId,
        branchId: newBranch.id,
      ))
          .getRight()
          .toNullable()!;
      expect(
        newBranchSuppliers.any((s) => s.id == mainSupplier.id),
        isTrue,
      );

      // 4. Cashier user immediately gains mutual visibility to all branches
      final freshCashier = (await authRepo.getUserById(
        companyId: companyId,
        userId: cashierId,
      ))
          .getRight()
          .toNullable()!;
      expect(freshCashier.permittedBranchIds, contains(branchMainId));
      expect(freshCashier.permittedBranchIds, contains(branchNorthId));
      expect(freshCashier.permittedBranchIds, contains(newBranch.id));

      // 5. Stock transfer from Main Branch to newly linked branch succeeds immediately
      final transferCtx = AccessContext(
        actorUserId: freshCashier.id,
        actorCompanyId: companyId,
        roleCode: RoleCodes.manager,
        isActorActive: true,
        grantedPermissions: ownerCtx.grantedPermissions,
        permittedBranchIds: freshCashier.permittedBranchIds,
      );
      final transferRes = await inventoryRepo.createStockTransferDraft(
        accessContext: transferCtx,
        companyId: companyId,
        transferNumber: 'TRF-HQ-MD-01',
        sourceBranchId: branchMainId,
        sourceWarehouseId: whMainId,
        destinationBranchId: newBranch.id,
        destinationWarehouseId: newBranchWarehouses.first.id,
        items: const [
          StockTransferDraftItemInput(
            productId: productId,
            variantId: variantId,
            unitId: unitKgId,
            unitQuantityScaled: 10000,
          ),
        ],
        idempotencyKey: 'trf-link-test-1',
      );
      expect(transferRes.isRight(), isTrue);

      // 6. Create an isolated branch without a warehouse and verify linkAllBranchesWithMain backfills it
      final unlinkedBranch = (await structureUseCases.createBranch(
        accessContext: ownerCtx,
        companyId: companyId,
        code: 'BR-GIZA',
        nameAr: 'فرع الجيزة',
        invoicePrefix: 'GZ-',
      ))
          .getRight()
          .toNullable()!;

      final networkRes = await structureUseCases.linkAllBranchesWithMain(
        accessContext: ownerCtx,
        companyId: companyId,
      );
      expect(networkRes.isRight(), isTrue);
      final summary = networkRes.getRight().toNullable()!;
      expect(summary.linkedBranchesCount, equals(4));
      expect(summary.createdWarehousesCount, equals(1));
      expect(summary.assignedStaffCount, equals(2));

      final gizaWarehouses = (await companyRepo.getWarehousesByCompany(
        companyId,
        branchId: unlinkedBranch.id,
        accessContext: ownerCtx,
      ))
          .getRight()
          .toNullable()!;
      expect(gizaWarehouses.length, equals(1));
    },
  );
}
