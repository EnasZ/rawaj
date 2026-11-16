import 'package:drift/drift.dart' hide isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as raw_sqlite;

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/database/app_database.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/sync_and_backend/data/repositories/sync_repository_impl.dart';
import 'package:bizflow/features/sync_and_backend/domain/entities/sync_entities.dart';
import 'package:bizflow/features/sync_and_backend/domain/services/i_remote_sync_api_client.dart';

void main() {
  late AppDatabase dbBranch1;
  late AppDatabase dbBranch2;
  late InMemoryCentralSyncApiClient centralServer;
  late SyncRepositoryImpl syncRepoBranch1;
  late SyncRepositoryImpl syncRepoBranch2;

  const companyAId = 'comp-sync-a';
  const branchA1Id = 'branch-sync-a1';
  const branchA2Id = 'branch-sync-a2';
  const warehouseA1Id = 'wh-sync-a1';
  const warehouseA2Id = 'wh-sync-a2';

  const companyBId = 'comp-sync-b';
  const branchB1Id = 'branch-sync-b1';

  const ownerContextA = AccessContext(
    actorUserId: 'user-owner-a',
    actorCompanyId: companyAId,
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
    },
    permittedBranchIds: {branchA1Id, branchA2Id},
  );

  const cashierContextBranch1Only = AccessContext(
    actorUserId: 'user-cashier-a1',
    actorCompanyId: companyAId,
    roleCode: RoleCodes.cashier,
    isActorActive: true,
    grantedPermissions: {
      PermissionKeys.posOperate,
    },
    permittedBranchIds: {branchA1Id},
  );

  const ownerContextB = AccessContext(
    actorUserId: 'user-owner-b',
    actorCompanyId: companyBId,
    roleCode: RoleCodes.owner,
    isActorActive: true,
    grantedPermissions: {
      PermissionKeys.companyManage,
      PermissionKeys.catalogManage,
      PermissionKeys.posOperate,
      PermissionKeys.syncManage,
    },
    permittedBranchIds: {branchB1Id},
  );

  Future<void> seedLocalDatabase(AppDatabase db) async {
    const now = 1710000000000;
    await db.customStatement(
      '''
      INSERT INTO companies (
        id, code, name_ar, name_en, base_currency, allow_negative_stock, is_active, created_at, updated_at
      ) VALUES (?, 'COMP-A', 'شركة النور', 'AlNoor', 'SAR', 1, 1, ?, ?);
      ''',
      [companyAId, now, now],
    );
    await db.customStatement(
      '''
      INSERT INTO branches (
        id, company_id, code, name_ar, invoice_prefix, is_main_branch, is_active, created_at, updated_at
      ) VALUES (?, ?, 'BR-A1', 'فرع الرياض', 'RYD', 1, 1, ?, ?);
      ''',
      [branchA1Id, companyAId, now, now],
    );
    await db.customStatement(
      '''
      INSERT INTO branches (
        id, company_id, code, name_ar, invoice_prefix, is_main_branch, is_active, created_at, updated_at
      ) VALUES (?, ?, 'BR-A2', 'فرع جدة', 'JED', 0, 1, ?, ?);
      ''',
      [branchA2Id, companyAId, now, now],
    );
    await db.customStatement(
      '''
      INSERT INTO warehouses (
        id, company_id, branch_id, code, name_ar, is_default_pos_warehouse, is_active, created_at, updated_at
      ) VALUES (?, ?, ?, 'WH-A1', 'مستودع الرياض', 1, 1, ?, ?);
      ''',
      [warehouseA1Id, companyAId, branchA1Id, now, now],
    );
    await db.customStatement(
      '''
      INSERT INTO warehouses (
        id, company_id, branch_id, code, name_ar, is_default_pos_warehouse, is_active, created_at, updated_at
      ) VALUES (?, ?, ?, 'WH-A2', 'مستودع جدة', 1, 1, ?, ?);
      ''',
      [warehouseA2Id, companyAId, branchA2Id, now, now],
    );
    await db.seedSystemRolesForCompany(companyId: companyAId, timestamp: now);
  }

  setUp(() async {
    dbBranch1 = AppDatabase.forTesting();
    dbBranch2 = AppDatabase.forTesting();
    centralServer = InMemoryCentralSyncApiClient();
    syncRepoBranch1 = SyncRepositoryImpl(dbBranch1, centralServer);
    syncRepoBranch2 = SyncRepositoryImpl(dbBranch2, centralServer);

    await seedLocalDatabase(dbBranch1);
    await seedLocalDatabase(dbBranch2);
  });

  tearDown(() async {
    await dbBranch1.close();
    await dbBranch2.close();
  });

  group('Sprint 10 — Multi-Branch Synchronization & Central Backend', () {
    test('1. Offline sale followed by sync & repeated request idempotency & duplicate stock movement prevention', () async {
      // Register Device 1 on Branch A1
      final regRes = await syncRepoBranch1.registerDevice(
        actorContext: ownerContextA,
        companyId: companyAId,
        branchId: branchA1Id,
        deviceId: 'dev-a1-pos1',
        deviceName: 'POS Branch 1',
        platform: 'WINDOWS',
        serverBaseUrl: 'https://sync.bizflow.local',
      );
      expect(regRes.isRight(), isTrue);

      // Enqueue offline product + offline sale
      final enqProd = await syncRepoBranch1.enqueueOutboxOperation(
        actorContext: ownerContextA,
        companyId: companyAId,
        branchId: branchA1Id,
        sourceDeviceId: 'dev-a1-pos1',
        entityType: 'product',
        entityId: 'prod-101',
        operationType: SyncOperationType.productUpsert,
        baseSyncVersion: 1,
        idempotencyKey: 'idem-prod-101-v1',
        payload: {
          'sku': 'SKU-101',
          'name_ar': 'قهوة مختصة 250 جرام',
          'sale_price_minor': 4500,
          'cost_price_minor': 2500,
        },
      );
      expect(enqProd.isRight(), isTrue);

      final enqSale = await syncRepoBranch1.enqueueOutboxOperation(
        actorContext: ownerContextA,
        companyId: companyAId,
        branchId: branchA1Id,
        sourceDeviceId: 'dev-a1-pos1',
        entityType: 'sale',
        entityId: 'sale-inv-101',
        operationType: SyncOperationType.saleInvoice,
        baseSyncVersion: 1,
        idempotencyKey: 'idem-sale-101',
        payload: {
          'warehouse_id': warehouseA1Id,
          'invoice_number': 'RYD-00101',
          'invoice_type': 'SALE',
          'subtotal_minor': 9000,
          'net_total_minor': 9000,
          'paid_amount_minor': 9000,
          'lines': [
            {
              'product_id': 'prod-101',
              'quantity_scaled': 20000,
              'base_quantity_scaled': 20000,
              'movement_idempotency_key': 'idem-sale-101:line:0',
            },
          ],
        },
      );
      expect(enqSale.isRight(), isTrue);

      // Duplicate local enqueue with same idempotencyKey must NOT create a second outbox row
      final duplicateEnq = await syncRepoBranch1.enqueueOutboxOperation(
        actorContext: ownerContextA,
        companyId: companyAId,
        branchId: branchA1Id,
        sourceDeviceId: 'dev-a1-pos1',
        entityType: 'sale',
        entityId: 'sale-inv-101',
        operationType: SyncOperationType.saleInvoice,
        baseSyncVersion: 1,
        idempotencyKey: 'idem-sale-101',
        payload: {'warehouse_id': warehouseA1Id},
      );
      expect(duplicateEnq.isRight(), isTrue);
      expect(
        duplicateEnq.getRight().toNullable()!.operationId,
        equals(enqSale.getRight().toNullable()!.operationId),
      );

      // Synchronize Branch 1 -> Central Server
      final syncRes1 = await syncRepoBranch1.synchronizeNow(
        actorContext: ownerContextA,
        companyId: companyAId,
        branchId: branchA1Id,
        sourceDeviceId: 'dev-a1-pos1',
      );
      expect(syncRes1.isRight(), isTrue);
      final summary1 = syncRes1.getRight().toNullable()!;
      expect(summary1.pushedCount, equals(2));
      expect(summary1.ackedCount, equals(2));
      expect(centralServer.centralStockMovementCountForCompany(companyAId), equals(1));

      // Register Device 2 on Branch A2 and pull changes -> Branch 2 receives Product 101!
      await syncRepoBranch2.registerDevice(
        actorContext: ownerContextA,
        companyId: companyAId,
        branchId: branchA2Id,
        deviceId: 'dev-a2-pos1',
        deviceName: 'POS Branch 2',
        platform: 'ANDROID',
        serverBaseUrl: 'https://sync.bizflow.local',
      );
      final syncRes2 = await syncRepoBranch2.synchronizeNow(
        actorContext: ownerContextA,
        companyId: companyAId,
        branchId: branchA2Id,
        sourceDeviceId: 'dev-a2-pos1',
      );
      expect(syncRes2.isRight(), isTrue);
      expect(syncRes2.getRight().toNullable()!.pulledEventsAppliedCount, greaterThanOrEqualTo(1));

      final pulledProdRows = await dbBranch2.customSelect(
        'SELECT name_ar, sync_version, sync_status FROM products WHERE company_id = ? AND id = ?;',
        variables: [
          Variable.withString(companyAId),
          Variable.withString('prod-101'),
        ],
      ).get();
      expect(pulledProdRows.length, equals(1));
      expect(pulledProdRows.first.read<String>('name_ar'), equals('قهوة مختصة 250 جرام'));
      expect(pulledProdRows.first.read<String>('sync_status'), equals('SYNCED'));
    });

    test('2. Network failure schedules exponential retry & recovers interrupted IN_FLIGHT operations after restart', () async {
      await syncRepoBranch1.registerDevice(
        actorContext: ownerContextA,
        companyId: companyAId,
        branchId: branchA1Id,
        deviceId: 'dev-a1-retry',
        deviceName: 'POS Retry Test',
        platform: 'WINDOWS',
        serverBaseUrl: 'https://sync.bizflow.local',
      );

      await syncRepoBranch1.enqueueOutboxOperation(
        actorContext: ownerContextA,
        companyId: companyAId,
        branchId: branchA1Id,
        sourceDeviceId: 'dev-a1-retry',
        entityType: 'stock_movement',
        entityId: 'mov-501',
        operationType: SyncOperationType.stockMovement,
        baseSyncVersion: 1,
        idempotencyKey: 'idem-mov-501',
        payload: {
          'warehouse_id': warehouseA1Id,
          'product_id': 'prod-501',
          'quantity_delta_scaled': 50000,
        },
      );

      // Simulate network outage during push
      centralServer.simulateNetworkOutage = true;
      final failedSync = await syncRepoBranch1.synchronizeNow(
        actorContext: ownerContextA,
        companyId: companyAId,
        branchId: branchA1Id,
        sourceDeviceId: 'dev-a1-retry',
        currentTimeMs: 1710001000000,
      );
      expect(failedSync.isLeft(), isTrue);

      final diagAfterFail = (await syncRepoBranch1.getSyncDiagnostics(
        actorContext: ownerContextA,
        companyId: companyAId,
      ))
          .getRight()
          .toNullable()!;
      expect(diagAfterFail.retryScheduledCount, equals(1));
      expect(diagAfterFail.recentOutboxOperations.first.retryCount, equals(1));

      // Simulate an operation stuck in IN_FLIGHT due to an abrupt app crash mid-request
      await dbBranch1.customStatement(
        "UPDATE sync_outbox_operations SET status = 'IN_FLIGHT' WHERE company_id = ?;",
        [companyAId],
      );

      // Restore network connectivity and run synchronizeNow -> recovers IN_FLIGHT and completes!
      centralServer.simulateNetworkOutage = false;
      final recoveredSync = await syncRepoBranch1.synchronizeNow(
        actorContext: ownerContextA,
        companyId: companyAId,
        branchId: branchA1Id,
        sourceDeviceId: 'dev-a1-retry',
        currentTimeMs: 1710002000000,
      );
      expect(recoveredSync.isRight(), isTrue);
      final recSummary = recoveredSync.getRight().toNullable()!;
      expect(recSummary.recoveredInFlightCount, equals(1));
      expect(recSummary.ackedCount, equals(1));
      expect(centralServer.centralStockMovementCountForCompany(companyAId), equals(1));
    });

    test('3. Out-of-order operations (Return before parent Sale) are staged as retryable until parent arrives', () async {
      await syncRepoBranch1.registerDevice(
        actorContext: ownerContextA,
        companyId: companyAId,
        branchId: branchA1Id,
        deviceId: 'dev-a1-ooo',
        deviceName: 'POS OutOfOrder',
        platform: 'WINDOWS',
        serverBaseUrl: 'https://sync.bizflow.local',
      );

      // Enqueue SALE_RETURN referencing 'sale-parent-777' BEFORE 'sale-parent-777' exists
      await syncRepoBranch1.enqueueOutboxOperation(
        actorContext: ownerContextA,
        companyId: companyAId,
        branchId: branchA1Id,
        sourceDeviceId: 'dev-a1-ooo',
        entityType: 'sale',
        entityId: 'sale-ret-777',
        operationType: SyncOperationType.saleReturn,
        baseSyncVersion: 1,
        idempotencyKey: 'idem-ret-777',
        payload: {
          'warehouse_id': warehouseA1Id,
          'invoice_number': 'RYD-RET-777',
          'original_invoice_id': 'sale-parent-777',
          'net_total_minor': 2000,
          'lines': [
            {'product_id': 'prod-777', 'quantity_scaled': 10000},
          ],
        },
      );

      final firstSync = await syncRepoBranch1.synchronizeNow(
        actorContext: ownerContextA,
        companyId: companyAId,
        branchId: branchA1Id,
        sourceDeviceId: 'dev-a1-ooo',
        currentTimeMs: 1710003000000,
      );
      expect(firstSync.isRight(), isTrue);
      expect(firstSync.getRight().toNullable()!.retryScheduledCount, equals(1));

      // Now enqueue parent SALE_INVOICE 'sale-parent-777' and run sync after retry window
      await syncRepoBranch1.enqueueOutboxOperation(
        actorContext: ownerContextA,
        companyId: companyAId,
        branchId: branchA1Id,
        sourceDeviceId: 'dev-a1-ooo',
        entityType: 'sale',
        entityId: 'sale-parent-777',
        operationType: SyncOperationType.saleInvoice,
        baseSyncVersion: 1,
        idempotencyKey: 'idem-sale-777',
        payload: {
          'warehouse_id': warehouseA1Id,
          'invoice_number': 'RYD-SALE-777',
          'net_total_minor': 2000,
          'lines': [
            {'product_id': 'prod-777', 'quantity_scaled': 10000},
          ],
        },
      );

      final secondSync = await syncRepoBranch1.synchronizeNow(
        actorContext: ownerContextA,
        companyId: companyAId,
        branchId: branchA1Id,
        sourceDeviceId: 'dev-a1-ooo',
        currentTimeMs: 1710003010000,
      );
      expect(secondSync.isRight(), isTrue);
      // Causal priority sorting in the batch applies SALE_INVOICE before SALE_RETURN -> both ACKED!
      expect(secondSync.getRight().toNullable()!.ackedCount, equals(2));
    });

    test('4. Cross-company, unauthorized cross-branch, RBAC permission, and device revocation enforcement', () async {
      // 1. Cross-company registration attempt is rejected
      final crossCompReg = await syncRepoBranch1.registerDevice(
        actorContext: ownerContextB,
        companyId: companyAId,
        branchId: branchA1Id,
        deviceId: 'dev-evil',
        deviceName: 'Cross Tenant Device',
        platform: 'WINDOWS',
        serverBaseUrl: 'https://sync.bizflow.local',
      );
      expect(crossCompReg.isLeft(), isTrue);

      // 2. Cashier assigned only to Branch A1 cannot enqueue operations for Branch A2
      final crossBranchEnq = await syncRepoBranch1.enqueueOutboxOperation(
        actorContext: cashierContextBranch1Only,
        companyId: companyAId,
        branchId: branchA2Id,
        sourceDeviceId: 'dev-cashier-a1',
        entityType: 'sale',
        entityId: 'sale-unauth-br2',
        operationType: SyncOperationType.saleInvoice,
        baseSyncVersion: 1,
        idempotencyKey: 'idem-unauth-br2',
        payload: const {},
      );
      expect(crossBranchEnq.isLeft(), isTrue);

      // 3. Cashier (who lacks catalog.manage) cannot enqueue PRODUCT_UPSERT even on Branch A1
      final unauthRoleEnq = await syncRepoBranch1.enqueueOutboxOperation(
        actorContext: cashierContextBranch1Only,
        companyId: companyAId,
        branchId: branchA1Id,
        sourceDeviceId: 'dev-cashier-a1',
        entityType: 'product',
        entityId: 'prod-unauth',
        operationType: SyncOperationType.productUpsert,
        baseSyncVersion: 1,
        idempotencyKey: 'idem-unauth-role',
        payload: const {},
      );
      expect(unauthRoleEnq.isLeft(), isTrue);

      // 4. Register a device then revoke it -> revoked device is blocked from syncing
      await syncRepoBranch1.registerDevice(
        actorContext: ownerContextA,
        companyId: companyAId,
        branchId: branchA1Id,
        deviceId: 'dev-to-revoke',
        deviceName: 'Tablet POS 3',
        platform: 'ANDROID',
        serverBaseUrl: 'https://sync.bizflow.local',
      );
      final revokeRes = await syncRepoBranch1.revokeDevice(
        actorContext: ownerContextA,
        companyId: companyAId,
        targetDeviceId: 'dev-to-revoke',
        reason: 'Device decommissioned',
      );
      expect(revokeRes.isRight(), isTrue);
      expect(revokeRes.getRight().toNullable()!.isRevoked, isTrue);

      final syncAfterRevoke = await syncRepoBranch1.synchronizeNow(
        actorContext: ownerContextA,
        companyId: companyAId,
        branchId: branchA1Id,
        sourceDeviceId: 'dev-to-revoke',
      );
      expect(syncAfterRevoke.isLeft(), isTrue);
    });

    test('5. Conflicting product price changes between branches are detected and resolved with audit logging', () async {
      await syncRepoBranch1.registerDevice(
        actorContext: ownerContextA,
        companyId: companyAId,
        branchId: branchA1Id,
        deviceId: 'dev-br1',
        deviceName: 'Branch 1 Manager',
        platform: 'WINDOWS',
        serverBaseUrl: 'https://sync.bizflow.local',
      );
      await syncRepoBranch2.registerDevice(
        actorContext: ownerContextA,
        companyId: companyAId,
        branchId: branchA2Id,
        deviceId: 'dev-br2',
        deviceName: 'Branch 2 Manager',
        platform: 'WINDOWS',
        serverBaseUrl: 'https://sync.bizflow.local',
      );

      // Branch 1 creates Product v1 and updates it to v2 (price 3500)
      await syncRepoBranch1.enqueueOutboxOperation(
        actorContext: ownerContextA,
        companyId: companyAId,
        branchId: branchA1Id,
        sourceDeviceId: 'dev-br1',
        entityType: 'product',
        entityId: 'prod-conflict-1',
        operationType: SyncOperationType.productUpsert,
        baseSyncVersion: 1,
        idempotencyKey: 'idem-pc-v1',
        clientCreatedAtMs: 1710005000000,
        payload: {
          'sku': 'CONF-1',
          'name_ar': 'زيت زيتون بكر 1 لتر',
          'sale_price_minor': 3000,
        },
      );
      await syncRepoBranch1.enqueueOutboxOperation(
        actorContext: ownerContextA,
        companyId: companyAId,
        branchId: branchA1Id,
        sourceDeviceId: 'dev-br1',
        entityType: 'product',
        entityId: 'prod-conflict-1',
        operationType: SyncOperationType.priceUpdate,
        baseSyncVersion: 1,
        idempotencyKey: 'idem-pc-v2-br1',
        clientCreatedAtMs: 1710005010000,
        payload: {
          'sku': 'CONF-1',
          'name_ar': 'زيت زيتون بكر 1 لتر',
          'sale_price_minor': 3500,
        },
      );
      await syncRepoBranch1.synchronizeNow(
        actorContext: ownerContextA,
        companyId: companyAId,
        branchId: branchA1Id,
        sourceDeviceId: 'dev-br1',
      );

      // Branch 2 (offline, still at baseSyncVersion: 1) modifies price to 3800 -> CONFLICT!
      await syncRepoBranch2.enqueueOutboxOperation(
        actorContext: ownerContextA,
        companyId: companyAId,
        branchId: branchA2Id,
        sourceDeviceId: 'dev-br2',
        entityType: 'product',
        entityId: 'prod-conflict-1',
        operationType: SyncOperationType.priceUpdate,
        baseSyncVersion: 1,
        idempotencyKey: 'idem-pc-v2-br2',
        clientCreatedAtMs: 1710005020000,
        payload: {
          'sku': 'CONF-1',
          'name_ar': 'زيت زيتون بكر 1 لتر',
          'sale_price_minor': 3800,
        },
      );

      final br2Sync = await syncRepoBranch2.synchronizeNow(
        actorContext: ownerContextA,
        companyId: companyAId,
        branchId: branchA2Id,
        sourceDeviceId: 'dev-br2',
      );
      expect(br2Sync.isRight(), isTrue);
      expect(br2Sync.getRight().toNullable()!.conflictCount, equals(1));

      final diagBr2 = (await syncRepoBranch2.getSyncDiagnostics(
        actorContext: ownerContextA,
        companyId: companyAId,
      ))
          .getRight()
          .toNullable()!;
      expect(diagBr2.openConflictsCount, equals(1));
      final openConflict = diagBr2.openConflicts.first;
      expect(openConflict.conflictCode, equals('STALE_PRODUCT_VERSION_CONFLICT'));

      // Resolve conflict using APPLY_CLIENT_OVERRIDE -> advances version to 3 and writes audit log
      final resolveRes = await syncRepoBranch2.resolveConflict(
        actorContext: ownerContextA,
        companyId: companyAId,
        sourceDeviceId: 'dev-br2',
        conflictId: openConflict.id,
        strategy: SyncConflictResolutionStrategy.applyClientOverride,
        notes: 'Approved Branch 2 price update to 38.00 SAR',
      );
      expect(resolveRes.isRight(), isTrue);
      expect(resolveRes.getRight().toNullable()!.status, equals('RESOLVED'));

      final auditLogs = await dbBranch2.customSelect(
        "SELECT * FROM audit_logs WHERE company_id = ? AND action_key = 'SYNC_CONFLICT_RESOLVED';",
        variables: [Variable.withString(companyAId)],
      ).get();
      expect(auditLogs.length, equals(1));
    });

    test('6. Database schema v8 -> v9 migration preserves existing data and creates Sprint 10 tables', () async {
      final rawDb = raw_sqlite.sqlite3.openInMemory();
      rawDb.execute('PRAGMA foreign_keys = ON;');
      rawDb.execute('PRAGMA user_version = 8;');
      rawDb.execute('''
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
      ''');
      rawDb.execute('''
        INSERT INTO companies (id, code, name_ar, created_at, updated_at)
        VALUES ('comp-mig-v8', 'MIG8', 'شركة الترقية للنسخة 9', 1700000000000, 1700000000000);
      ''');

      final migratedDb = AppDatabase(NativeDatabase.opened(rawDb));
      expect(migratedDb.schemaVersion, equals(9));

      final companies = await migratedDb.customSelect(
        'SELECT id, name_ar FROM companies WHERE id = ?;',
        variables: [Variable.withString('comp-mig-v8')],
      ).get();
      expect(companies.length, equals(1));

      final syncTables = await migratedDb.customSelect(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name IN ('registered_devices', 'sync_outbox_operations', 'sync_inbox_applied_events', 'sync_conflicts_local');",
      ).get();
      expect(syncTables.length, equals(4));

      await migratedDb.close();
    });
  });
}
