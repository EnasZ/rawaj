import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as raw_sql;
import 'package:bizflow_erp/core/config/app_constants.dart';
import 'package:bizflow_erp/core/database/app_database.dart';
import 'package:bizflow_erp/features/company_and_branches/data/repositories/company_repository_impl.dart';
import 'package:bizflow_erp/features/backup_and_restore/data/repositories/backup_repository_impl.dart';
import 'package:bizflow_erp/features/backup_and_restore/data/services/backup_crypto_service.dart';
import 'package:bizflow_erp/features/backup_and_restore/data/services/google_drive_backup_service.dart';
import 'package:bizflow_erp/features/sync_and_backend/data/repositories/sync_repository_impl.dart';
import 'package:bizflow_erp/features/sync_and_backend/domain/entities/sync_entities.dart';
import 'package:bizflow_erp/features/sync_and_backend/domain/repositories/i_sync_repository.dart';

class _InMemoryCentralBackendClient implements ICentralBackendClient {
  final List<Map<String, dynamic>> serverEvents = [];
  bool isOnline = true;

  @override
  Future<Map<String, dynamic>> registerDevice({
    required String serverBaseUrl,
    required String companyId,
    required String branchId,
    required String userId,
    required String deviceCode,
    required String deviceName,
    required String platform,
    required String appVersion,
    required String adminUsername,
    required String adminPassword,
  }) async {
    return {
      'device_id': 'dev-$branchId',
      'company_id': companyId,
      'branch_id': branchId,
      'device_token': 'tok-$companyId-$branchId',
      'status': 'ACTIVE',
    };
  }

  @override
  Future<SyncPushBatchResponse> pushOperations({
    required String serverBaseUrl,
    required String deviceToken,
    required String companyId,
    required String branchId,
    required String deviceId,
    required List<SyncOutboxOperationEntity> operations,
  }) async {
    if (!isOnline) {
      throw const SocketException('Simulated offline network disconnection');
    }
    final results = <SyncPushItemResult>[];
    for (final op in operations) {
      final existingIdx = serverEvents.indexWhere(
        (e) =>
            e['company_id'] == companyId &&
            e['idempotency_key'] == op.idempotencyKey,
      );
      if (existingIdx >= 0) {
        results.add(
          SyncPushItemResult(
            operationId: op.id,
            idempotencyKey: op.idempotencyKey,
            status: 'DUPLICATE_IGNORED',
            serverSequence: serverEvents[existingIdx]['server_sequence'] as int,
            message: 'Idempotent duplicate ignored',
          ),
        );
        continue;
      }
      final seq = serverEvents.length + 1;
      serverEvents.add({
        'server_sequence': seq,
        'event_id': 'evt-$seq',
        'company_id': companyId,
        'origin_branch_id': branchId,
        'origin_device_id': deviceId,
        'entity_type': op.entityType,
        'entity_id': op.entityId,
        'operation_type': op.operationType,
        'idempotency_key': op.idempotencyKey,
        'entity_version': op.entityVersion,
        'payload': op.payload,
        'occurred_at': DateTime.now().toUtc().toIso8601String(),
      });
      results.add(
        SyncPushItemResult(
          operationId: op.id,
          idempotencyKey: op.idempotencyKey,
          status: 'APPLIED',
          serverSequence: seq,
          message: 'Applied cleanly',
        ),
      );
    }
    return SyncPushBatchResponse(
      serverTimestamp: DateTime.now().toUtc(),
      latestServerSequence: serverEvents.length,
      results: results,
    );
  }

  @override
  Future<SyncPullBatchResponse> pullEvents({
    required String serverBaseUrl,
    required String deviceToken,
    required String companyId,
    required String branchId,
    required int sinceSequence,
    int limit = 100,
  }) async {
    if (!isOnline) {
      throw const SocketException('Simulated offline network disconnection');
    }
    final matching = serverEvents
        .where(
          (e) =>
              e['company_id'] == companyId &&
              (e['server_sequence'] as int) > sinceSequence,
        )
        .take(limit)
        .map(
          (e) => SyncPulledEvent(
            serverSequence: e['server_sequence'] as int,
            eventId: e['event_id'] as String,
            companyId: e['company_id'] as String,
            originBranchId: e['origin_branch_id'] as String,
            originDeviceId: e['origin_device_id'] as String,
            entityType: e['entity_type'] as String,
            entityId: e['entity_id'] as String,
            operationType: e['operation_type'] as String,
            idempotencyKey: e['idempotency_key'] as String,
            entityVersion: e['entity_version'] as int,
            payload: Map<String, dynamic>.from(e['payload'] as Map),
            occurredAt: DateTime.parse(e['occurred_at'] as String),
          ),
        )
        .toList();
    return SyncPullBatchResponse(
      latestServerSequence: serverEvents.length,
      hasMore: false,
      events: matching,
    );
  }
}

void main() {
  group('Sprint 11 MVP Release Candidate Validation Suite', () {
    late Directory tempDir;
    late String dbFilePath;
    late AppDatabase db;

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
      '1. Schema v9 initialization, getBranchesForCompany compatibility, and SQLite foreign keys',
      () async {
        expect(AppConstants.schemaVersion, equals(9));

        final fkRow = await db.customSelect('PRAGMA foreign_keys;').getSingle();
        expect(fkRow.read<int>('foreign_keys'), equals(1));

        final compRepo = CompanyRepositoryImpl(db);
        await db.customStatement('''
          INSERT INTO companies (id, code, name_ar, base_currency, is_active, created_at)
          VALUES ('comp-rc', 'RC01', 'شركة الإصدار المرشح', 'EGP', 1, CURRENT_TIMESTAMP);
        ''');
        await db.customStatement('''
          INSERT INTO branches (id, company_id, code, name_ar, is_main_branch, is_active, created_at)
          VALUES
            ('br-main', 'comp-rc', 'BR-01', 'الفرع الرئيسي', 1, 1, CURRENT_TIMESTAMP),
            ('br-alex', 'comp-rc', 'BR-02', 'فرع الإسكندرية', 0, 1, CURRENT_TIMESTAMP);
        ''');

        final branchesBy = await compRepo.getBranchesByCompany('comp-rc');
        final branchesFor = await compRepo.getBranchesForCompany('comp-rc');
        expect(branchesBy.length, equals(2));
        expect(branchesFor.length, equals(2));
        expect(branchesFor.first.id, equals('br-main'));
      },
    );

    test(
      '2. End-to-end offline POS sale, purchase receipt, sync enqueue, and atomic restore over purchase lines & sync tables',
      () async {
        // Seed company, branch, warehouse, user, supplier, product
        await db.customStatement('''
          INSERT INTO companies (id, code, name_ar, base_currency, is_active, created_at)
          VALUES ('comp-1', 'C01', 'شركة النور للتجارة', 'EGP', 1, CURRENT_TIMESTAMP);

          INSERT INTO branches (id, company_id, code, name_ar, is_main_branch, is_active, created_at)
          VALUES ('br-1', 'comp-1', 'B01', 'فرع القاهرة', 1, 1, CURRENT_TIMESTAMP);

          INSERT INTO warehouses (id, company_id, branch_id, code, name_ar, is_primary_for_branch, is_active, created_at)
          VALUES ('wh-1', 'comp-1', 'br-1', 'W01', 'مخزن القاهرة', 1, 1, CURRENT_TIMESTAMP);

          INSERT INTO users (id, username, full_name, password_hash, password_salt, is_active, created_at)
          VALUES ('usr-1', 'admin', 'مدير النظام', 'hash', 'salt', 1, CURRENT_TIMESTAMP);

          INSERT INTO units_of_measure (id, company_id, code, name_ar, conversion_factor)
          VALUES ('uom-1', 'comp-1', 'PCS', 'قطعة', 1.0);

          INSERT INTO products (id, company_id, sku, name_ar, base_unit_id, track_inventory, is_active, created_at)
          VALUES ('prd-1', 'comp-1', 'SKU-100', 'شاشة عرض صناعية', 'uom-1', 1, 1, CURRENT_TIMESTAMP);

          INSERT INTO product_variants (id, company_id, product_id, variant_code, name_ar, purchase_price_minor, sale_price_minor, is_active)
          VALUES ('var-1', 'comp-1', 'prd-1', 'VAR-100', 'الافتراضي', 100000, 145000, 1);

          INSERT INTO suppliers (id, company_id, code, name_ar, current_balance_minor, is_active, created_at)
          VALUES ('sup-1', 'comp-1', 'SUP-01', 'المورد المتحد', 1000000, 1, CURRENT_TIMESTAMP);
        ''');

        // Insert a RECEIVED purchase invoice with purchase_invoice_lines to verify immutability triggers
        await db.customStatement('''
          INSERT INTO purchase_invoices (
            id, company_id, branch_id, warehouse_id, supplier_id,
            invoice_number, status, currency_code,
            subtotal_minor, net_total_minor, paid_amount_minor, balance_due_minor,
            idempotency_key, created_by_user_id, received_by_user_id,
            invoice_date, received_at, created_at
          ) VALUES (
            'pinv-1', 'comp-1', 'br-1', 'wh-1', 'sup-1',
            'PUR-0001', 'RECEIVED', 'EGP',
            1000000, 1000000, 0, 1000000,
            'idem-pur-1', 'usr-1', 'usr-1',
            CURRENT_TIMESTAMP, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
          );

          INSERT INTO purchase_invoice_lines (
            id, purchase_invoice_id, company_id, product_id, variant_id, unit_id,
            line_number, item_name_snapshot_ar, item_sku_snapshot,
            ordered_qty, received_qty, returned_qty,
            unit_cost_minor, line_total_minor, created_at
          ) VALUES (
            'pline-1', 'pinv-1', 'comp-1', 'prd-1', 'var-1', 'uom-1',
            1, 'شاشة عرض صناعية', 'SKU-100',
            10, 10, 0,
            100000, 1000000, CURRENT_TIMESTAMP
          );
        ''');

        // Insert a COMPLETED sale invoice and stock movement
        await db.customStatement('''
          INSERT INTO sales_invoices (
            id, company_id, branch_id, warehouse_id, invoice_number, status,
            currency_code, subtotal_minor, net_total_minor, paid_cash_minor,
            cashier_user_id, idempotency_key, completed_at, created_at
          ) VALUES (
            'sinv-1', 'comp-1', 'br-1', 'wh-1', 'INV-0001', 'COMPLETED',
            'EGP', 290000, 290000, 290000,
            'usr-1', 'idem-sale-1', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
          );

          INSERT INTO sales_invoice_lines (
            id, sales_invoice_id, company_id, product_id, variant_id, unit_id,
            line_number, item_name_snapshot_ar, item_sku_snapshot,
            quantity, returned_qty, unit_price_minor, unit_cost_minor_snapshot,
            line_total_minor, created_at
          ) VALUES (
            'sline-1', 'sinv-1', 'comp-1', 'prd-1', 'var-1', 'uom-1',
            1, 'شاشة عرض صناعية', 'SKU-100',
            2, 0, 145000, 100000,
            290000, CURRENT_TIMESTAMP
          );

          INSERT INTO stock_movements (
            id, company_id, branch_id, warehouse_id, product_id, variant_id,
            movement_type, reference_type, reference_id, quantity_delta,
            unit_cost_minor, running_qty_after, idempotency_key,
            performed_by_user_id, created_at
          ) VALUES (
            'mov-sale-1', 'comp-1', 'br-1', 'wh-1', 'prd-1', 'var-1',
            'SALE_OUT', 'SALES_INVOICE', 'sinv-1', -2,
            100000, 8, 'idem-mov-sale-1',
            'usr-1', CURRENT_TIMESTAMP
          );
        ''');

        // Verify SyncRepositoryImpl.enqueueUnsyncedLocalRecords works with the real schema columns
        final backendClient = _InMemoryCentralBackendClient();
        final syncRepo = SyncRepositoryImpl(db, backendClient: backendClient);

        await syncRepo.registerBranchDevice(
          companyId: 'comp-1',
          branchId: 'br-1',
          userId: 'usr-1',
          serverBaseUrl: 'https://sync.bizflow.local',
          deviceCode: 'POS-CAIRO-01',
          deviceName: 'Cairo Main POS',
          adminUsername: 'admin',
          adminPassword: 'secret',
        );

        final enqueueRes = await syncRepo.enqueueUnsyncedLocalRecords(
          companyId: 'comp-1',
          branchId: 'br-1',
          userId: 'usr-1',
        );
        expect(enqueueRes.isRight(), isTrue);
        final enqueuedCount = enqueueRes.fold((_) => 0, (c) => c);
        expect(enqueuedCount, greaterThanOrEqualTo(3)); // Product + Sale + Movement

        // Create a local backup before modifying state
        final backupRepo = BackupRepositoryImpl(
          db: db,
          cryptoService: BackupCryptoService(),
          driveService: GoogleDriveBackupService(),
          backupRootDirectoryOverride: '${tempDir.path}/backups',
        );

        final backupRes = await backupRepo.createLocalBackup(
          companyId: 'comp-1',
          branchId: 'br-1',
          userId: 'usr-1',
          backupScope: 'PRE_RELEASE_CANDIDATE',
        );
        expect(backupRes.isRight(), isTrue);
        final backupRecord = backupRes.fold((f) => throw Exception(f.message), (r) => r);

        // Sync while online so sync_inbox_applied_events and outbox state change
        final syncRes = await syncRepo.synchronizeNow(
          companyId: 'comp-1',
          branchId: 'br-1',
          userId: 'usr-1',
        );
        expect(syncRes.isRight(), isTrue);

        // Now test atomic restore over a database that contains purchase_invoice_lines
        // AND registered_devices / sync_outbox_operations!
        final restoreRes = await backupRepo.restoreFromLocalBackup(
          companyId: 'comp-1',
          userId: 'usr-1',
          sourceFilePath: backupRecord.localFilePath,
          confirmationPhrase: BackupRepositoryImpl.mandatoryRestoreConfirmationPhrase,
        );
        expect(
          restoreRes.isRight(),
          isTrue,
          reason: restoreRes.fold((f) => f.message, (_) => 'OK'),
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
