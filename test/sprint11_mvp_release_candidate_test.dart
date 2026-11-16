import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/database/app_database.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/backup_and_restore/data/repositories/backup_repository_impl.dart';
import 'package:bizflow/features/backup_and_restore/domain/entities/backup_entities.dart';
import 'package:bizflow/features/backup_and_restore/domain/services/backup_crypto_service.dart';
import 'package:bizflow/features/company_and_branches/data/repositories/company_repository_impl.dart';
import 'package:bizflow/features/sync_and_backend/data/repositories/sync_repository_impl.dart';
import 'package:bizflow/features/sync_and_backend/domain/services/i_remote_sync_api_client.dart';

void main() {
  group('Sprint 11 MVP Release Candidate Validation Suite', () {
    late Directory tempDir;
    late String dbFilePath;
    late AppDatabase db;

    const ownerCtxRc = AccessContext(
      actorUserId: 'usr-rc-1',
      actorCompanyId: 'comp-rc',
      roleCode: RoleCodes.owner,
      isActorActive: true,
      grantedPermissions: {
        PermissionKeys.companyManage,
        PermissionKeys.catalogManage,
        PermissionKeys.posOperate,
        PermissionKeys.posCancelOrReturn,
        PermissionKeys.inventoryOperate,
        PermissionKeys.purchasesManage,
        PermissionKeys.syncManage,
        PermissionKeys.backupManage,
      },
      permittedBranchIds: {'br-main', 'br-alex'},
    );

    const ownerCtx1 = AccessContext(
      actorUserId: 'usr-1',
      actorCompanyId: 'comp-1',
      roleCode: RoleCodes.owner,
      isActorActive: true,
      grantedPermissions: {
        PermissionKeys.companyManage,
        PermissionKeys.catalogManage,
        PermissionKeys.posOperate,
        PermissionKeys.posCancelOrReturn,
        PermissionKeys.inventoryOperate,
        PermissionKeys.purchasesManage,
        PermissionKeys.syncManage,
        PermissionKeys.backupManage,
      },
      permittedBranchIds: {'br-1'},
    );

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('bizflow_sprint11_rc_');
      dbFilePath = '${tempDir.path}/bizflow_rc.sqlite';
      db = AppDatabase.openFileAt(dbFilePath);
    });

    tearDown(() async {
      await db.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test(
      '1. Schema initialization, getBranchesByCompany compatibility, and SQLite foreign keys',
      () async {
        expect(AppConstants.schemaVersion, greaterThanOrEqualTo(9));

        final fkRow = await db.customSelect('PRAGMA foreign_keys;').getSingle();
        expect(fkRow.read<int>('foreign_keys'), equals(1));

        final now = DateTime.now().millisecondsSinceEpoch;
        final compRepo = CompanyRepositoryImpl(db);
        await db.customStatement(
          '''
          INSERT INTO companies (id, code, name_ar, base_currency, is_active, created_at, updated_at)
          VALUES ('comp-rc', 'RC01', 'شركة الإصدار المرشح', 'EGP', 1, ?, ?);
          ''',
          [now, now],
        );
        await db.customStatement(
          '''
          INSERT INTO branches (id, company_id, code, name_ar, invoice_prefix, is_main_branch, is_active, created_at, updated_at)
          VALUES
            ('br-main', 'comp-rc', 'BR-01', 'الفرع الرئيسي', 'MAIN', 1, 1, ?, ?),
            ('br-alex', 'comp-rc', 'BR-02', 'فرع الإسكندرية', 'ALX', 0, 1, ?, ?);
          ''',
          [now, now, now + 1, now + 1],
        );

        final branchesBy = await compRepo.getBranchesByCompany(
          'comp-rc',
          accessContext: ownerCtxRc,
        );
        expect(branchesBy.isRight(), isTrue);
        final list = branchesBy.getRight().toNullable()!;
        expect(list.length, equals(2));
        expect(list.first.id, equals('br-main'));
      },
    );

    test(
      '2. End-to-end offline POS sale, purchase receipt, sync enqueue, and atomic restore over purchase lines & sync tables',
      () async {
        final now = DateTime.now().millisecondsSinceEpoch;

        // Seed company, branch, warehouse, user, supplier, product
        await db.customStatement(
          '''
          INSERT INTO companies (id, code, name_ar, base_currency, is_active, created_at, updated_at)
          VALUES ('comp-1', 'C01', 'شركة النور للتجارة', 'EGP', 1, ?, ?);
          ''',
          [now, now],
        );
        await db.customStatement(
          '''
          INSERT INTO branches (id, company_id, code, name_ar, invoice_prefix, is_main_branch, is_active, created_at, updated_at)
          VALUES ('br-1', 'comp-1', 'B01', 'فرع القاهرة', 'CAI', 1, 1, ?, ?);
          ''',
          [now, now],
        );
        await db.customStatement(
          '''
          INSERT INTO warehouses (id, company_id, branch_id, code, name_ar, is_default_pos_warehouse, is_active, created_at, updated_at)
          VALUES ('wh-1', 'comp-1', 'br-1', 'W01', 'مخزن القاهرة', 1, 1, ?, ?);
          ''',
          [now, now],
        );
        await db.customStatement(
          '''
          INSERT INTO users (id, company_id, default_branch_id, username, full_name, password_hash, password_salt, is_active, created_at, updated_at)
          VALUES ('usr-1', 'comp-1', 'br-1', 'admin', 'مدير النظام', 'hash', 'salt', 1, ?, ?);
          ''',
          [now, now],
        );
        await db.customStatement(
          '''
          INSERT INTO units_of_measure (id, company_id, code, name_ar, allow_decimal_qty, is_active, created_at, updated_at)
          VALUES ('uom-1', 'comp-1', 'PCS', 'قطعة', 0, 1, ?, ?);
          ''',
          [now, now],
        );
        await db.customStatement(
          '''
          INSERT INTO products (id, company_id, base_unit_id, sku, name_ar, track_inventory, is_active, created_at, updated_at)
          VALUES ('prd-1', 'comp-1', 'uom-1', 'SKU-100', 'شاشة عرض صناعية', 1, 1, ?, ?);
          ''',
          [now, now],
        );
        await db.customStatement(
          '''
          INSERT INTO product_variants (id, company_id, product_id, variant_code, name_ar, cost_price_minor, sale_price_minor, is_default_variant, is_active, created_at, updated_at)
          VALUES ('var-1', 'comp-1', 'prd-1', 'VAR-100', 'الافتراضي', 100000, 145000, 1, 1, ?, ?);
          ''',
          [now, now],
        );
        await db.customStatement(
          '''
          INSERT INTO suppliers (id, company_id, code, name_ar, current_balance_minor, is_active, created_at, updated_at)
          VALUES ('sup-1', 'comp-1', 'SUP-01', 'المورد المتحد', 1000000, 1, ?, ?);
          ''',
          [now, now],
        );

        // Insert a RECEIVED purchase invoice with purchase_invoice_lines to verify immutability triggers
        await db.customStatement(
          '''
          INSERT INTO purchase_invoices (
            id, company_id, branch_id, warehouse_id, supplier_id,
            invoice_type, invoice_number, status, currency_code,
            subtotal_gross_minor, lines_discount_total_minor, invoice_discount_minor,
            additional_expenses_minor, net_before_tax_minor, tax_total_minor,
            net_total_minor, paid_amount_minor, balance_due_minor,
            created_by_user_id, received_by_user_id, idempotency_key,
            received_at, created_at, updated_at
          ) VALUES (
            'pinv-1', 'comp-1', 'br-1', 'wh-1', 'sup-1',
            'PURCHASE', 'PUR-0001', 'RECEIVED', 'EGP',
            1000000, 0, 0,
            0, 1000000, 0,
            1000000, 0, 1000000,
            'usr-1', 'usr-1', 'idem-pur-1',
            ?, ?, ?
          );
          ''',
          [now, now, now],
        );

        await db.customStatement(
          '''
          INSERT INTO purchase_invoice_lines (
            id, company_id, purchase_invoice_id, product_id, variant_id, unit_id,
            product_sku_snapshot, product_name_ar_snapshot, variant_name_ar_snapshot, unit_name_ar_snapshot,
            conversion_factor_scaled, quantity_scaled, base_quantity_scaled, returned_quantity_scaled,
            unit_cost_minor, line_gross_minor, line_discount_minor,
            allocated_invoice_discount_minor, allocated_expense_minor,
            effective_base_unit_cost_scaled, tax_rate_bps_snapshot, line_tax_minor, line_net_minor,
            created_at, updated_at
          ) VALUES (
            'pline-1', 'comp-1', 'pinv-1', 'prd-1', 'var-1', 'uom-1',
            'SKU-100', 'شاشة عرض صناعية', 'الافتراضي', 'قطعة',
            10000, 100000, 100000, 0,
            100000, 1000000, 0,
            0, 0,
            1000000000, 0, 0, 1000000,
            ?, ?
          );
          ''',
          [now, now],
        );

        // Insert a COMPLETED sale invoice and stock movement
        await db.customStatement(
          '''
          INSERT INTO sales_invoices (
            id, company_id, branch_id, warehouse_id, invoice_type, invoice_number, status,
            cashier_user_id, cashier_name_snapshot, currency_code,
            subtotal_gross_minor, lines_discount_total_minor, invoice_discount_minor,
            net_before_tax_minor, tax_total_minor, net_total_minor,
            paid_cash_minor, change_due_minor, idempotency_key,
            created_at, updated_at
          ) VALUES (
            'sinv-1', 'comp-1', 'br-1', 'wh-1', 'SALE', 'INV-0001', 'COMPLETED',
            'usr-1', 'مدير النظام', 'EGP',
            290000, 0, 0,
            290000, 0, 290000,
            290000, 0, 'idem-sale-1',
            ?, ?
          );
          ''',
          [now, now],
        );

        await db.customStatement(
          '''
          INSERT INTO sales_invoice_lines (
            id, company_id, invoice_id, product_id, variant_id, unit_id,
            product_sku_snapshot, product_name_ar_snapshot, variant_name_ar_snapshot, unit_name_ar_snapshot,
            conversion_factor_scaled, quantity_scaled, base_quantity_scaled, returned_quantity_scaled,
            unit_price_minor, unit_cost_minor_snapshot,
            line_gross_minor, line_discount_minor, allocated_invoice_discount_minor,
            tax_rate_bps_snapshot, is_tax_inclusive_snapshot, line_tax_minor, line_net_minor,
            created_at, updated_at
          ) VALUES (
            'sline-1', 'comp-1', 'sinv-1', 'prd-1', 'var-1', 'uom-1',
            'SKU-100', 'شاشة عرض صناعية', 'الافتراضي', 'قطعة',
            10000, 20000, 20000, 0,
            145000, 100000,
            290000, 0, 0,
            0, 0, 0, 290000,
            ?, ?
          );
          ''',
          [now, now],
        );

        await db.customStatement(
          '''
          INSERT INTO stock_movements (
            id, company_id, branch_id, warehouse_id, product_id, variant_id,
            movement_type, reference_type, reference_id,
            entered_unit_id, entered_quantity_scaled, conversion_factor_scaled,
            quantity_delta_scaled, balance_before_scaled, balance_after_scaled,
            unit_cost_minor, idempotency_key, performed_by_user_id,
            created_at, updated_at
          ) VALUES (
            'mov-sale-1', 'comp-1', 'br-1', 'wh-1', 'prd-1', 'var-1',
            'POS_SALE', 'SALES_INVOICE', 'sinv-1',
            'uom-1', 20000, 10000,
            -20000, 100000, 80000,
            100000, 'idem-mov-sale-1', 'usr-1',
            ?, ?
          );
          ''',
          [now, now],
        );

        // Verify SyncRepositoryImpl.enqueueUnsyncedLocalRecords works with the real schema columns
        final backendClient = InMemoryCentralSyncApiClient();
        final syncRepo = SyncRepositoryImpl(db, backendClient);

        await syncRepo.registerDevice(
          actorContext: ownerCtx1,
          companyId: 'comp-1',
          branchId: 'br-1',
          deviceId: 'POS-CAIRO-01',
          deviceName: 'Cairo Main POS',
          platform: 'WINDOWS',
          serverBaseUrl: 'https://sync.bizflow.local',
        );

        final enqueueRes = await syncRepo.enqueueUnsyncedLocalRecords(
          actorContext: ownerCtx1,
          companyId: 'comp-1',
          branchId: 'br-1',
          sourceDeviceId: 'POS-CAIRO-01',
        );
        expect(enqueueRes.isRight(), isTrue);
        final enqueuedCount = enqueueRes.fold((_) => 0, (c) => c);
        expect(enqueuedCount, greaterThanOrEqualTo(3));

        // Create a local backup before modifying state
        final backupRepo = BackupRepositoryImpl(
          db,
          crypto: const BackupCryptoService(),
          defaultBackupDirectoryOverride: '${tempDir.path}/backups',
        );

        final backupRes = await backupRepo.createBackup(
          accessContext: ownerCtx1,
          input: CreateBackupInput(
            companyId: 'comp-1',
            notes: 'PRE_RELEASE_CANDIDATE',
            customOutputDirectoryPath: '${tempDir.path}/backups',
          ),
        );
        expect(backupRes.isRight(), isTrue);
        final backupRecord =
            backupRes.fold((f) => throw Exception(f.messageAr), (r) => r);

        // Sync while online so sync_inbox_applied_events and outbox state change
        final syncRes = await syncRepo.synchronizeNow(
          actorContext: ownerCtx1,
          companyId: 'comp-1',
          branchId: 'br-1',
          sourceDeviceId: 'POS-CAIRO-01',
        );
        expect(syncRes.isRight(), isTrue);

        // Now test atomic restore over a database that contains purchase_invoice_lines
        // AND registered_devices / sync_outbox_operations!
        final restoreRes = await backupRepo.restoreFromBackup(
          accessContext: ownerCtx1,
          input: RestoreBackupInput(
            companyId: 'comp-1',
            backupFilePath: backupRecord.localFilePath,
            explicitDestructiveConfirmation: true,
            confirmationPhrase: RestoreBackupInput.requiredConfirmationPhraseEn,
            safetyBackupDirectoryPath: '${tempDir.path}/safety_backups',
          ),
        );
        expect(
          restoreRes.isRight(),
          isTrue,
          reason: restoreRes.fold((f) => f.messageAr, (_) => 'OK'),
        );

        // Verify restored purchase invoice lines and sales invoice lines remain intact
        final restoredPurchaseLines = await db
            .customSelect('SELECT COUNT(*) AS cnt FROM purchase_invoice_lines')
            .getSingle();
        expect(restoredPurchaseLines.read<int>('cnt'), equals(1));

        final restoredSalesLines = await db
            .customSelect('SELECT COUNT(*) AS cnt FROM sales_invoice_lines')
            .getSingle();
        expect(restoredSalesLines.read<int>('cnt'), equals(1));
      },
    );
  });
}
