import 'dart:convert';
import 'dart:math' as math;

import 'package:drift/drift.dart';
import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/database/app_database.dart';
import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/core/utils/id_generator.dart';
import 'package:bizflow/features/pos_and_sales/domain/services/invoice_numbering.dart';
import 'package:bizflow/features/pos_and_sales/domain/services/sale_sync_totals.dart';
import 'package:bizflow/features/sync_and_backend/domain/entities/sync_entities.dart';
import 'package:bizflow/features/sync_and_backend/domain/repositories/i_sync_repository.dart';
import 'package:bizflow/features/sync_and_backend/domain/services/i_remote_sync_api_client.dart';
import 'package:bizflow/features/sync_and_backend/domain/services/sync_alignment_policy.dart';

/// Concrete SQLite + Drift implementation of [ISyncRepository].
///
/// Guarantees:
/// - Durable local outbox queue (`sync_outbox_operations`) surviving app restarts.
/// - Strict company and branch tenant isolation (`AuthorizationGuard`).
/// - Idempotency keys per operation (`(company_id, idempotency_key)`).
/// - Clear separation between `client_created_at_ms` and `server_received_at_ms`.
/// - Exponential backoff retry scheduling on network failures.
/// - Safe conflict detection and auditable conflict resolution without silent data loss.
class SyncRepositoryImpl implements ISyncRepository {
  final AppDatabase _db;
  final IRemoteSyncApiClient _remoteApiClient;

  const SyncRepositoryImpl(this._db, this._remoteApiClient);

  static String _requiredPermissionForOperation(SyncOperationType type) {
    switch (type) {
      case SyncOperationType.productUpsert:
      case SyncOperationType.priceUpdate:
        return PermissionKeys.catalogManage;
      case SyncOperationType.saleInvoice:
        return PermissionKeys.posOperate;
      case SyncOperationType.saleReturn:
        return PermissionKeys.posCancelOrReturn;
      case SyncOperationType.stockMovement:
      case SyncOperationType.transferDispatch:
      case SyncOperationType.transferReceive:
        return PermissionKeys.inventoryOperate;
      case SyncOperationType.purchaseReceipt:
      case SyncOperationType.purchaseReturn:
        return PermissionKeys.purchasesManage;
      case SyncOperationType.customerUpsert:
      case SyncOperationType.customerReceipt:
        return PermissionKeys.customersOperate;
      case SyncOperationType.employeeUpsert:
      case SyncOperationType.employeeAttendance:
        return PermissionKeys.employeesManage;
      case SyncOperationType.employeeTransaction:
        return PermissionKeys.employeesPayroll;
      case SyncOperationType.employeeCommissionUpsert:
      case SyncOperationType.loyaltyPointsUpsert:
      case SyncOperationType.deliveryRepUpsert:
      case SyncOperationType.deliveryAssignmentUpsert:
        return PermissionKeys.posOperate;
    }
  }

  RegisteredDeviceEntity _mapDeviceRow(QueryRow row) {
    return RegisteredDeviceEntity(
      deviceId: row.read<String>('device_id'),
      companyId: row.read<String>('company_id'),
      branchId: row.read<String>('branch_id'),
      deviceName: row.read<String>('device_name'),
      platform: row.read<String>('platform'),
      appVersion: row.read<String>('app_version'),
      serverBaseUrl: row.read<String>('server_base_url'),
      status: row.read<String>('status'),
      registeredByUserId: row.read<String>('registered_by_user_id'),
      revokedByUserId: row.readNullable<String>('revoked_by_user_id'),
      revocationReason: row.readNullable<String>('revocation_reason'),
      revokedAtMs: row.readNullable<int>('revoked_at'),
      lastPullSequence: row.read<int>('last_pull_sequence'),
      lastSyncAtMs: row.readNullable<int>('last_sync_at'),
      createdAtMs: row.read<int>('created_at'),
      updatedAtMs: row.read<int>('updated_at'),
    );
  }

  SyncOutboxOperationEntity _mapOutboxRow(QueryRow row) {
    final rawPayload = row.read<String>('payload_json');
    final decoded = jsonDecode(rawPayload);
    return SyncOutboxOperationEntity(
      operationId: row.read<String>('operation_id'),
      idempotencyKey: row.read<String>('idempotency_key'),
      companyId: row.read<String>('company_id'),
      branchId: row.read<String>('branch_id'),
      sourceDeviceId: row.read<String>('source_device_id'),
      actorUserId: row.read<String>('actor_user_id'),
      entityType: row.read<String>('entity_type'),
      entityId: row.read<String>('entity_id'),
      operationType:
          SyncOperationType.fromCode(row.read<String>('operation_type')),
      baseSyncVersion: row.read<int>('base_sync_version'),
      appliedSyncVersion: row.readNullable<int>('applied_sync_version'),
      payload: decoded is Map
          ? Map<String, dynamic>.from(decoded)
          : const <String, dynamic>{},
      status: SyncOutboxStatus.fromCode(row.read<String>('status')),
      retryCount: row.read<int>('retry_count'),
      nextRetryAtMs: row.readNullable<int>('next_retry_at_ms'),
      clientCreatedAtMs: row.read<int>('client_created_at_ms'),
      serverReceivedAtMs: row.readNullable<int>('server_received_at_ms'),
      serverSequence: row.readNullable<int>('server_sequence'),
      lastErrorCode: row.readNullable<String>('last_error_code'),
      lastErrorMessage: row.readNullable<String>('last_error_message'),
      updatedAtMs: row.read<int>('updated_at_ms'),
    );
  }

  SyncConflictEntity _mapConflictRow(QueryRow row) {
    final clientDecoded = jsonDecode(row.read<String>('client_payload_json'));
    final serverDecoded = jsonDecode(row.read<String>('server_payload_json'));
    return SyncConflictEntity(
      id: row.read<String>('id'),
      companyId: row.read<String>('company_id'),
      branchId: row.read<String>('branch_id'),
      sourceDeviceId: row.read<String>('source_device_id'),
      operationId: row.read<String>('operation_id'),
      entityType: row.read<String>('entity_type'),
      entityId: row.read<String>('entity_id'),
      conflictCode: row.read<String>('conflict_code'),
      baseSyncVersion: row.read<int>('base_sync_version'),
      serverSyncVersion: row.read<int>('server_sync_version'),
      clientPayload: clientDecoded is Map
          ? Map<String, dynamic>.from(clientDecoded)
          : const <String, dynamic>{},
      serverPayload: serverDecoded is Map
          ? Map<String, dynamic>.from(serverDecoded)
          : const <String, dynamic>{},
      status: row.read<String>('status'),
      resolutionStrategy: row.readNullable<String>('resolution_strategy'),
      resolvedByUserId: row.readNullable<String>('resolved_by_user_id'),
      resolutionNotes: row.readNullable<String>('resolution_notes'),
      clientCreatedAtMs: row.read<int>('client_created_at_ms'),
      detectedAtMs: row.read<int>('detected_at_ms'),
      resolvedAtMs: row.readNullable<int>('resolved_at_ms'),
    );
  }

  @override
  Future<Either<Failure, RegisteredDeviceEntity>> registerDevice({
    required AccessContext actorContext,
    required String companyId,
    required String branchId,
    required String deviceId,
    required String deviceName,
    required String platform,
    required String serverBaseUrl,
  }) async {
    if (actorContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }
    if (!actorContext.canAccessBranch(branchId)) {
      return const Left(
        TenantIsolationFailure(
          messageAr: 'المستخدم غير مصرح له بتسجيل جهاز لهذا الفرع.',
          messageEn: 'User is not authorized to register a device for this branch.',
        ),
      );
    }
    final cleanDeviceId = deviceId.trim();
    final cleanName = deviceName.trim();
    final cleanUrl = serverBaseUrl.trim();
    if (cleanDeviceId.isEmpty || cleanName.isEmpty || cleanUrl.isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_INVALID_DEVICE_INFO',
          messageAr: 'يرجى إدخال معرف الجهاز واسمه وعنوان الخادم المركزي.',
          messageEn: 'Device ID, device name, and server URL are required.',
        ),
      );
    }

    // Verify branch belongs to company in local SQLite
    final branchRows = await _db.customSelect(
      'SELECT id FROM branches WHERE company_id = ? AND id = ? AND deleted_at IS NULL LIMIT 1;',
      variables: [
        Variable.withString(companyId),
        Variable.withString(branchId),
      ],
    ).get();
    if (branchRows.isEmpty) {
      return const Left(TenantIsolationFailure());
    }

    // Authenticate & register on the central server
    final remoteResult = await _remoteApiClient.registerDevice(
      actorContext: actorContext,
      serverBaseUrl: cleanUrl,
      deviceId: cleanDeviceId,
      branchId: branchId,
      deviceName: cleanName,
      platform: platform.trim().isEmpty ? 'WINDOWS' : platform.trim(),
      appVersion: AppConstants.appVersion,
    );
    if (remoteResult.isLeft()) {
      return Left(remoteResult.getLeft().toNullable()!);
    }

    // The registration response is the only place the server assigns an invoice
    // prefix. It is stored on the device row so offline numbering keeps the
    // same prefix across restarts.
    final remoteSession = remoteResult.getRight().toNullable();
    final assignedInvoicePrefix =
        DeviceInvoiceNumbering.normalizePrefix(remoteSession?.invoicePrefix);

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    try {
      return await _db.transaction(() async {
        final existing = await _db.customSelect(
          'SELECT * FROM registered_devices WHERE device_id = ? LIMIT 1;',
          variables: [Variable.withString(cleanDeviceId)],
        ).get();

        if (existing.isNotEmpty) {
          final existingComp = existing.first.read<String>('company_id');
          if (existingComp != companyId) {
            return const Left(TenantIsolationFailure());
          }
          final existingStatus = existing.first.read<String>('status');
          if (existingStatus == 'REVOKED') {
            return const Left(
              AuthorizationFailure(
                requiredPermission: 'device.active',
                messageAr: 'هذا الجهاز ملغى ولا يمكن إعادة تفعيله بدون تفويض جديد.',
                messageEn: 'This device has been revoked.',
              ),
            );
          }
          await _db.customStatement(
            '''
            UPDATE registered_devices
            SET branch_id = ?, device_name = ?, platform = ?, server_base_url = ?,
                invoice_prefix = COALESCE(?, invoice_prefix), updated_at = ?
            WHERE company_id = ? AND device_id = ?;
            ''',
            [
              branchId,
              cleanName,
              platform.trim().isEmpty ? 'WINDOWS' : platform.trim(),
              cleanUrl,
              assignedInvoicePrefix,
              nowMs,
              companyId,
              cleanDeviceId,
            ],
          );
        } else {
          await _db.customStatement(
            '''
            INSERT INTO registered_devices (
              device_id, company_id, branch_id, device_name, platform,
              app_version, server_base_url, invoice_prefix, status, registered_by_user_id,
              last_pull_sequence, created_at, updated_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'ACTIVE', ?, 0, ?, ?);
            ''',
            [
              cleanDeviceId,
              companyId,
              branchId,
              cleanName,
              platform.trim().isEmpty ? 'WINDOWS' : platform.trim(),
              AppConstants.appVersion,
              cleanUrl,
              assignedInvoicePrefix,
              actorContext.actorUserId,
              nowMs,
              nowMs,
            ],
          );
        }

        await _db.customStatement(
          '''
          INSERT INTO audit_logs (
            id, company_id, branch_id, actor_user_id, action_key, entity_type, entity_id, details_json, created_at
          ) VALUES (?, ?, ?, ?, 'SYNC_DEVICE_REGISTERED', 'registered_device', ?, ?, ?);
          ''',
          [
            IdGenerator.newUuidV7(),
            companyId,
            branchId,
            actorContext.actorUserId,
            cleanDeviceId,
            jsonEncode({
              'device_name': cleanName,
              'server_base_url': cleanUrl,
              'platform': platform,
              'invoice_prefix': assignedInvoicePrefix,
            }),
            nowMs,
          ],
        );

        final row = (await _db.customSelect(
          'SELECT * FROM registered_devices WHERE company_id = ? AND device_id = ? LIMIT 1;',
          variables: [
            Variable.withString(companyId),
            Variable.withString(cleanDeviceId),
          ],
        ).get())
            .first;

        return Right(_mapDeviceRow(row));
      });
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_REGISTER_DEVICE_DB',
          messageAr: 'تعذر حفظ بيانات الجهاز المسجل محلياً: $e',
          messageEn: 'Failed to persist registered device locally: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, RegisteredDeviceEntity>> revokeDevice({
    required AccessContext actorContext,
    required String companyId,
    required String targetDeviceId,
    required String reason,
  }) async {
    final permCheck = AuthorizationGuard.checkCompanyPermission(
      context: actorContext,
      targetCompanyId: companyId,
      requiredPermission: PermissionKeys.syncManage,
    );
    if (permCheck.isLeft()) {
      return Left(permCheck.getLeft().toNullable()!);
    }

    final remoteRevoke = await _remoteApiClient.revokeDevice(
      actorContext: actorContext,
      targetDeviceId: targetDeviceId,
      reason: reason,
    );
    if (remoteRevoke.isLeft()) {
      return Left(remoteRevoke.getLeft().toNullable()!);
    }

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    return _db.transaction(() async {
      final rows = await _db.customSelect(
        'SELECT * FROM registered_devices WHERE company_id = ? AND device_id = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(targetDeviceId),
        ],
      ).get();
      if (rows.isEmpty) {
        return const Left(
          ValidationFailure(
            code: 'ERR_DEVICE_NOT_FOUND',
            messageAr: 'الجهاز المطلوب إلغاؤه غير موجود في سجل الشركة.',
            messageEn: 'Target device not found in company registry.',
          ),
        );
      }

      final branchId = rows.first.read<String>('branch_id');
      await _db.customStatement(
        '''
        UPDATE registered_devices
        SET status = 'REVOKED',
            revoked_by_user_id = ?,
            revocation_reason = ?,
            revoked_at = ?,
            updated_at = ?
        WHERE company_id = ? AND device_id = ?;
        ''',
        [
          actorContext.actorUserId,
          reason.trim().isEmpty ? 'Administrative revocation' : reason.trim(),
          nowMs,
          nowMs,
          companyId,
          targetDeviceId,
        ],
      );

      await _db.customStatement(
        '''
        INSERT INTO audit_logs (
          id, company_id, branch_id, actor_user_id, action_key, entity_type, entity_id, details_json, created_at
        ) VALUES (?, ?, ?, ?, 'SYNC_DEVICE_REVOKED', 'registered_device', ?, ?, ?);
        ''',
        [
          IdGenerator.newUuidV7(),
          companyId,
          branchId,
          actorContext.actorUserId,
          targetDeviceId,
          jsonEncode({'reason': reason}),
          nowMs,
        ],
      );

      final updated = (await _db.customSelect(
        'SELECT * FROM registered_devices WHERE company_id = ? AND device_id = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(targetDeviceId),
        ],
      ).get())
          .first;

      return Right(_mapDeviceRow(updated));
    });
  }

  @override
  Future<Either<Failure, SyncOutboxOperationEntity>> enqueueOutboxOperation({
    required AccessContext actorContext,
    required String companyId,
    required String branchId,
    required String sourceDeviceId,
    required String entityType,
    required String entityId,
    required SyncOperationType operationType,
    required int baseSyncVersion,
    required Map<String, dynamic> payload,
    required String idempotencyKey,
    String? operationId,
    int? clientCreatedAtMs,
  }) async {
    final reqPerm = _requiredPermissionForOperation(operationType);
    final authCheck = AuthorizationGuard.checkBranchPermission(
      context: actorContext,
      targetCompanyId: companyId,
      targetBranchId: branchId,
      requiredPermission: reqPerm,
    );
    if (authCheck.isLeft()) {
      return Left(authCheck.getLeft().toNullable()!);
    }

    final cleanIdemKey = idempotencyKey.trim();
    if (cleanIdemKey.isEmpty || entityId.trim().isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_MISSING_IDEMPOTENCY_KEY',
          messageAr: 'مفتاح عدم التكرار ومعرّف السجل إلزاميان لإدراج العملية في طابور المزامنة.',
          messageEn: 'Idempotency key and entity ID are required for outbox operations.',
        ),
      );
    }

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final createdMs = clientCreatedAtMs ?? nowMs;
    final opId = operationId?.trim().isNotEmpty == true
        ? operationId!.trim()
        : IdGenerator.newUuidV7();

    return _db.transaction(() async {
      // Verify device belongs to company and is ACTIVE
      final devRows = await _db.customSelect(
        'SELECT status FROM registered_devices WHERE company_id = ? AND device_id = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(sourceDeviceId),
        ],
      ).get();
      if (devRows.isNotEmpty && devRows.first.read<String>('status') == 'REVOKED') {
        return const Left(
          AuthorizationFailure(
            requiredPermission: 'device.active',
            messageAr: 'تم إلغاء صلاحية هذا الجهاز ولا يمكنه جدولة عمليات مزامنة.',
            messageEn: 'Revoked device cannot enqueue synchronization operations.',
          ),
        );
      }

      // Idempotency check in local outbox
      final existing = await _db.customSelect(
        'SELECT * FROM sync_outbox_operations WHERE company_id = ? AND idempotency_key = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(cleanIdemKey),
        ],
      ).get();
      if (existing.isNotEmpty) {
        return Right(_mapOutboxRow(existing.first));
      }

      await _db.customStatement(
        '''
        INSERT INTO sync_outbox_operations (
          operation_id, idempotency_key, company_id, branch_id,
          source_device_id, actor_user_id, entity_type, entity_id,
          operation_type, base_sync_version, payload_json, status,
          retry_count, client_created_at_ms, updated_at_ms
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'PENDING', 0, ?, ?);
        ''',
        [
          opId,
          cleanIdemKey,
          companyId,
          branchId,
          sourceDeviceId,
          actorContext.actorUserId,
          entityType.trim(),
          entityId.trim(),
          operationType.code,
          baseSyncVersion,
          jsonEncode(payload),
          createdMs,
          nowMs,
        ],
      );

      final inserted = (await _db.customSelect(
        'SELECT * FROM sync_outbox_operations WHERE company_id = ? AND operation_id = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(opId),
        ],
      ).get())
          .first;

      return Right(_mapOutboxRow(inserted));
    });
  }

  @override
  Future<Either<Failure, int>> enqueueUnsyncedLocalRecords({
    required AccessContext actorContext,
    required String companyId,
    required String branchId,
    required String sourceDeviceId,
  }) async {
    if (actorContext.actorCompanyId != companyId ||
        !actorContext.canAccessBranch(branchId)) {
      return const Left(TenantIsolationFailure());
    }

    var enqueuedCount = 0;
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    return _db.transaction(() async {
      // 1. Products with sync_status = 'LOCAL_ONLY'
      if (actorContext.hasPermission(PermissionKeys.catalogManage)) {
        final products = await _db.customSelect(
          '''
          SELECT p.id, p.sku, p.name_ar, p.name_en, p.tax_rate_bps, p.sync_version, p.updated_at,
                 COALESCE((SELECT v.sale_price_minor FROM product_variants v WHERE v.company_id = p.company_id AND v.product_id = p.id AND v.deleted_at IS NULL ORDER BY v.created_at ASC LIMIT 1), 0) AS sale_price_minor,
                 COALESCE((SELECT v.purchase_price_minor FROM product_variants v WHERE v.company_id = p.company_id AND v.product_id = p.id AND v.deleted_at IS NULL ORDER BY v.created_at ASC LIMIT 1), 0) AS cost_price_minor,
                 b.barcode
          FROM products p
          LEFT JOIN product_barcodes b ON b.company_id = p.company_id AND b.product_id = p.id AND b.is_primary = 1
          WHERE p.company_id = ? AND p.sync_status = 'LOCAL_ONLY' AND p.deleted_at IS NULL;
          ''',
          variables: [Variable.withString(companyId)],
        ).get();

        for (final p in products) {
          final prodId = p.read<String>('id');
          final syncVer = p.read<int>('sync_version');
          final idemKey = 'local-product:$prodId:v$syncVer';
          final exists = await _db.customSelect(
            'SELECT operation_id FROM sync_outbox_operations WHERE company_id = ? AND idempotency_key = ? LIMIT 1;',
            variables: [
              Variable.withString(companyId),
              Variable.withString(idemKey),
            ],
          ).get();
          if (exists.isEmpty) {
            await _db.customStatement(
              '''
              INSERT INTO sync_outbox_operations (
                operation_id, idempotency_key, company_id, branch_id,
                source_device_id, actor_user_id, entity_type, entity_id,
                operation_type, base_sync_version, payload_json, status,
                retry_count, client_created_at_ms, updated_at_ms
              ) VALUES (?, ?, ?, ?, ?, ?, 'product', ?, 'PRODUCT_UPSERT', ?, ?, 'PENDING', 0, ?, ?);
              ''',
              [
                IdGenerator.newUuidV7(),
                idemKey,
                companyId,
                branchId,
                sourceDeviceId,
                actorContext.actorUserId,
                prodId,
                syncVer,
                jsonEncode({
                  'sku': p.read<String>('sku'),
                  'barcode': p.readNullable<String>('barcode'),
                  'name_ar': p.read<String>('name_ar'),
                  'name_en': p.readNullable<String>('name_en'),
                  'sale_price_minor': p.read<int>('sale_price_minor'),
                  'cost_price_minor': p.read<int>('cost_price_minor'),
                  'tax_rate_bps': p.read<int>('tax_rate_bps'),
                }),
                p.read<int>('updated_at'),
                nowMs,
              ],
            );
            enqueuedCount += 1;
          }
        }
      }

      // 2. Completed Sales & Returns in this branch with sync_status = 'LOCAL_ONLY'
      if (actorContext.hasPermission(PermissionKeys.posOperate) ||
          actorContext.hasPermission(PermissionKeys.restaurantOperate)) {
        final sales = await _db.customSelect(
          '''
          SELECT s.id, s.warehouse_id, s.invoice_number, s.invoice_type, s.original_invoice_id,
                 s.customer_id, s.customer_name_snapshot, s.payment_status,
                 s.subtotal_minor, s.line_discounts_total_minor, s.invoice_discount_minor,
                 s.tax_total_minor, s.net_total_minor, s.paid_cash_minor, s.paid_amount_minor,
                 s.remaining_amount_minor, s.due_date, s.idempotency_key, s.created_at,
                 EXISTS (
                   SELECT 1 FROM restaurant_bill_splits rbs
                   WHERE rbs.company_id = s.company_id AND rbs.sales_invoice_id = s.id
                 ) AS is_restaurant_split_sale
          FROM sales_invoices s
          WHERE s.company_id = ? AND s.branch_id = ? AND s.status = 'COMPLETED' AND s.sync_status = 'LOCAL_ONLY'
          ORDER BY s.created_at ASC;
          ''',
          variables: [
            Variable.withString(companyId),
            Variable.withString(branchId),
          ],
        ).get();

        for (final s in sales) {
          final saleId = s.read<String>('id');
          final idemKey = 'local-sale:${s.read<String>('idempotency_key')}';
          final exists = await _db.customSelect(
            'SELECT operation_id FROM sync_outbox_operations WHERE company_id = ? AND idempotency_key = ? LIMIT 1;',
            variables: [
              Variable.withString(companyId),
              Variable.withString(idemKey),
            ],
          ).get();
          if (exists.isEmpty) {
            final linesRows = await _db.customSelect(
              '''
              SELECT id, product_id, variant_id, unit_id, quantity_scaled, base_quantity_scaled,
                     unit_price_minor, unit_cost_minor_snapshot, line_net_minor
              FROM sales_invoice_lines
              WHERE company_id = ? AND invoice_id = ?;
              ''',
              variables: [
                Variable.withString(companyId),
                Variable.withString(saleId),
              ],
            ).get();

            final linesList = linesRows
                .map(
                  (l) => {
                    'line_id': l.read<String>('id'),
                    'product_id': l.read<String>('product_id'),
                    'variant_id': l.read<String>('variant_id'),
                    'unit_id': l.read<String>('unit_id'),
                    'quantity_scaled': l.read<int>('quantity_scaled'),
                    'base_quantity_scaled': l.read<int>('base_quantity_scaled'),
                    'unit_price_minor': l.read<int>('unit_price_minor'),
                    'unit_cost_minor': l.read<int>('unit_cost_minor_snapshot'),
                    'line_net_minor': l.read<int>('line_net_minor'),
                    'movement_idempotency_key':
                        '$idemKey:line:${l.read<String>('id')}',
                  },
                )
                .toList();

            final invType = s.read<String>('invoice_type');
            final isRestSplit = s.read<int>('is_restaurant_split_sale') == 1;
            final opType = invType == 'RETURN'
                ? SyncOperationType.saleReturn.code
                : SyncOperationType.saleInvoice.code;

            // The backend recomputes the totals from the lines it receives and
            // rejects a mismatch, so the invoice is reconciled here first. The
            // guard never changes a stored amount; it only reports whether the
            // invoice is internally consistent.
            final totals = SaleSyncTotalsGuard.reconcile(
              lineNetMinor: linesList
                  .map((l) => (l['line_net_minor'] as num).toInt())
                  .toList(growable: false),
              subtotalMinor: s.read<int>('subtotal_minor'),
              lineDiscountsTotalMinor:
                  s.read<int>('line_discounts_total_minor'),
              invoiceDiscountMinor: s.read<int>('invoice_discount_minor'),
              taxTotalMinor: s.read<int>('tax_total_minor'),
              netTotalMinor: s.read<int>('net_total_minor'),
              paidAmountMinor: s.read<int>('paid_amount_minor'),
            );

            // Stock deduction may only be skipped by an actor holding
            // restaurant.operate or pos.cancel_or_return, and never for a
            // return invoice.
            final skipStockDeduction =
                SaleSyncTotalsGuard.canSkipStockDeduction(
              isRestaurantSplitSale: isRestSplit,
              invoiceType: invType,
              hasRestaurantOperate:
                  actorContext.hasPermission(PermissionKeys.restaurantOperate),
              hasPosCancelOrReturn:
                  actorContext.hasPermission(PermissionKeys.posCancelOrReturn),
            );

            if (!totals.isConsistent) {
              await _db.customStatement(
                '''
                INSERT INTO audit_logs (
                  id, company_id, branch_id, actor_user_id, action_key,
                  entity_type, entity_id, details_json, created_at
                ) VALUES (?, ?, ?, ?, 'SYNC_SALE_TOTALS_MISMATCH', 'sale', ?, ?, ?);
                ''',
                [
                  IdGenerator.newUuidV7(),
                  companyId,
                  branchId,
                  actorContext.actorUserId,
                  saleId,
                  jsonEncode({
                    'invoice_number': s.read<String>('invoice_number'),
                    'net_total_minor': totals.netTotalMinor,
                    'net_from_lines_minor': totals.netFromLinesMinor,
                    'tolerance_minor': totals.toleranceMinor,
                    'deviation_minor': totals.deviationMinor,
                    'problem_ar': totals.problemAr,
                  }),
                  nowMs,
                ],
              );
            }

            await _db.customStatement(
              '''
              INSERT INTO sync_outbox_operations (
                operation_id, idempotency_key, company_id, branch_id,
                source_device_id, actor_user_id, entity_type, entity_id,
                operation_type, base_sync_version, payload_json, status,
                retry_count, client_created_at_ms, updated_at_ms
              ) VALUES (?, ?, ?, ?, ?, ?, 'sale', ?, ?, 1, ?, 'PENDING', 0, ?, ?);
              ''',
              [
                IdGenerator.newUuidV7(),
                idemKey,
                companyId,
                branchId,
                sourceDeviceId,
                actorContext.actorUserId,
                saleId,
                opType,
                jsonEncode({
                  'warehouse_id': s.read<String>('warehouse_id'),
                  'invoice_number': s.read<String>('invoice_number'),
                  'invoice_type': invType,
                  'original_invoice_id':
                      s.readNullable<String>('original_invoice_id'),
                  'customer_id': s.readNullable<String>('customer_id'),
                  'customer_name_snapshot':
                      s.readNullable<String>('customer_name_snapshot'),
                  // payment_status and remaining_amount_minor are derived by the
                  // server and ignored from the device, so they are not sent.
                  ...totals.toPayloadTotals(),
                  'due_date': s.readNullable<int>('due_date'),
                  'skip_stock_deduction': skipStockDeduction,
                  'lines': linesList,
                }),
                s.read<int>('created_at'),
                nowMs,
              ],
            );
            enqueuedCount += 1;
          }
        }
      }

      // 3. Kitchen Consumption, Reversal, Waste & Inventory Adjustments with sync_status = 'LOCAL_ONLY'
      if (actorContext.hasPermission(PermissionKeys.restaurantOperate) ||
          actorContext.hasPermission(PermissionKeys.posOperate) ||
          actorContext.hasPermission(PermissionKeys.inventoryOperate) ||
          actorContext.hasPermission(PermissionKeys.inventoryAdjust)) {
        final stockMoves = await _db.customSelect(
          '''
          SELECT id, warehouse_id, product_id, variant_id, unit_id,
                 movement_type, reference_type, reference_id,
                 quantity_delta_scaled, unit_cost_minor,
                 idempotency_key, created_at
          FROM stock_movements
          WHERE company_id = ? AND branch_id = ?
            AND sync_status = 'LOCAL_ONLY'
            AND movement_type IN (
              'KITCHEN_CONSUMPTION',
              'KITCHEN_CANCEL_REVERSAL',
              'KITCHEN_WASTE',
              'ADJUSTMENT_IN',
              'ADJUSTMENT_OUT',
              'AUTHORIZED_CORRECTION',
              'STOCKTAKE_ADJUSTMENT'
            )
          ORDER BY created_at ASC, rowid ASC;
          ''',
          variables: [
            Variable.withString(companyId),
            Variable.withString(branchId),
          ],
        ).get();

        for (final m in stockMoves) {
          final movId = m.read<String>('id');
          final idemKey =
              'local-stock-mov:${m.read<String>('idempotency_key')}';
          final exists = await _db.customSelect(
            'SELECT operation_id FROM sync_outbox_operations WHERE company_id = ? AND idempotency_key = ? LIMIT 1;',
            variables: [
              Variable.withString(companyId),
              Variable.withString(idemKey),
            ],
          ).get();
          if (exists.isEmpty) {
            await _db.customStatement(
              '''
              INSERT INTO sync_outbox_operations (
                operation_id, idempotency_key, company_id, branch_id,
                source_device_id, actor_user_id, entity_type, entity_id,
                operation_type, base_sync_version, payload_json, status,
                retry_count, client_created_at_ms, updated_at_ms
              ) VALUES (?, ?, ?, ?, ?, ?, 'stock_movement', ?, 'STOCK_MOVEMENT', 1, ?, 'PENDING', 0, ?, ?);
              ''',
              [
                IdGenerator.newUuidV7(),
                idemKey,
                companyId,
                branchId,
                sourceDeviceId,
                actorContext.actorUserId,
                movId,
                jsonEncode({
                  'warehouse_id': m.read<String>('warehouse_id'),
                  'product_id': m.read<String>('product_id'),
                  'variant_id': m.read<String>('variant_id'),
                  'unit_id': m.read<String>('unit_id'),
                  'movement_type': m.read<String>('movement_type'),
                  'reference_type': m.read<String>('reference_type'),
                  'reference_id': m.readNullable<String>('reference_id') ?? movId,
                  'quantity_delta_scaled':
                      m.read<int>('quantity_delta_scaled'),
                  'unit_cost_minor': m.read<int>('unit_cost_minor'),
                }),
                m.read<int>('created_at'),
                nowMs,
              ],
            );
            enqueuedCount += 1;
          }
        }
      }

      // 4. Customers & Customer Receipts with sync_status = 'LOCAL_ONLY'
      if (actorContext.hasPermission(PermissionKeys.customersOperate) ||
          actorContext.hasPermission(PermissionKeys.customersManage) ||
          actorContext.hasPermission(PermissionKeys.posOperate)) {
        final customersRows = await _db.customSelect(
          '''
          SELECT id, branch_id, code, name_ar, name_en, phone, email, national_address,
                 tax_number, credit_limit_minor, current_balance_minor, notes,
                 is_active, sync_version, updated_at
          FROM customers
          WHERE company_id = ? AND sync_status = 'LOCAL_ONLY' AND deleted_at IS NULL;
          ''',
          variables: [Variable.withString(companyId)],
        ).get();

        for (final c in customersRows) {
          final custId = c.read<String>('id');
          final syncVer = c.read<int>('sync_version');
          final idemKey = 'local-customer:$custId:v$syncVer';
          final exists = await _db.customSelect(
            'SELECT operation_id FROM sync_outbox_operations WHERE company_id = ? AND idempotency_key = ? LIMIT 1;',
            variables: [
              Variable.withString(companyId),
              Variable.withString(idemKey),
            ],
          ).get();
          if (exists.isEmpty) {
            await _db.customStatement(
              '''
              INSERT INTO sync_outbox_operations (
                operation_id, idempotency_key, company_id, branch_id,
                source_device_id, actor_user_id, entity_type, entity_id,
                operation_type, base_sync_version, payload_json, status,
                retry_count, client_created_at_ms, updated_at_ms
              ) VALUES (?, ?, ?, ?, ?, ?, 'customer', ?, 'CUSTOMER_UPSERT', ?, ?, 'PENDING', 0, ?, ?);
              ''',
              [
                IdGenerator.newUuidV7(),
                idemKey,
                companyId,
                c.readNullable<String>('branch_id') ?? branchId,
                sourceDeviceId,
                actorContext.actorUserId,
                custId,
                syncVer,
                jsonEncode({
                  'code': c.read<String>('code'),
                  'name_ar': c.read<String>('name_ar'),
                  'name_en': c.readNullable<String>('name_en'),
                  'phone': c.readNullable<String>('phone'),
                  'email': c.readNullable<String>('email'),
                  'address': c.readNullable<String>('national_address'),
                  'tax_number': c.readNullable<String>('tax_number'),
                  'credit_limit_minor': c.read<int>('credit_limit_minor'),
                  'current_balance_minor': c.read<int>('current_balance_minor'),
                  'notes': c.readNullable<String>('notes'),
                  'is_active': c.read<int>('is_active'),
                }),
                c.read<int>('updated_at'),
                nowMs,
              ],
            );
            enqueuedCount += 1;
          }
        }

        final receiptsRows = await _db.customSelect(
          '''
          SELECT id, customer_id, receipt_number, amount_minor,
                 payment_method, reference_number, notes, shift_id,
                 cash_movement_id, idempotency_key, created_at
          FROM customer_receipts
          WHERE company_id = ? AND branch_id = ? AND sync_status = 'LOCAL_ONLY' AND is_reversed = 0
          ORDER BY created_at ASC;
          ''',
          variables: [
            Variable.withString(companyId),
            Variable.withString(branchId),
          ],
        ).get();

        for (final r in receiptsRows) {
          final recId = r.read<String>('id');
          final idemKey = 'local-cust-rec:${r.read<String>('idempotency_key')}';
          final exists = await _db.customSelect(
            'SELECT operation_id FROM sync_outbox_operations WHERE company_id = ? AND idempotency_key = ? LIMIT 1;',
            variables: [
              Variable.withString(companyId),
              Variable.withString(idemKey),
            ],
          ).get();
          if (exists.isEmpty) {
            await _db.customStatement(
              '''
              INSERT INTO sync_outbox_operations (
                operation_id, idempotency_key, company_id, branch_id,
                source_device_id, actor_user_id, entity_type, entity_id,
                operation_type, base_sync_version, payload_json, status,
                retry_count, client_created_at_ms, updated_at_ms
              ) VALUES (?, ?, ?, ?, ?, ?, 'customer_receipt', ?, 'CUSTOMER_RECEIPT', 1, ?, 'PENDING', 0, ?, ?);
              ''',
              [
                IdGenerator.newUuidV7(),
                idemKey,
                companyId,
                branchId,
                sourceDeviceId,
                actorContext.actorUserId,
                recId,
                jsonEncode({
                  'customer_id': r.read<String>('customer_id'),
                  'receipt_number': r.read<String>('receipt_number'),
                  'receipt_date': r.read<int>('created_at'),
                  'amount_minor': r.read<int>('amount_minor'),
                  'payment_method': r.read<String>('payment_method'),
                  'reference_number': r.readNullable<String>('reference_number'),
                  'notes': r.readNullable<String>('notes'),
                  'cash_shift_id': r.readNullable<String>('shift_id'),
                  'cash_movement_id': r.readNullable<String>('cash_movement_id'),
                }),
                r.read<int>('created_at'),
                nowMs,
              ],
            );
            enqueuedCount += 1;
          }
        }
      }

      // 5. Employees, Attendance & Financial Transactions with sync_status = 'LOCAL_ONLY'
      if (actorContext.hasPermission(PermissionKeys.employeesManage) ||
          actorContext.hasPermission(PermissionKeys.employeesPayroll)) {
        final employeesRows = await _db.customSelect(
          '''
          SELECT id, branch_id, code, full_name_ar, full_name_en, phone, national_id,
                 job_title_ar, department_ar, employment_type, hire_date,
                 base_salary_minor, outstanding_advances_minor, is_active,
                 notes, sync_version, updated_at
          FROM employees
          WHERE company_id = ? AND sync_status = 'LOCAL_ONLY' AND deleted_at IS NULL;
          ''',
          variables: [Variable.withString(companyId)],
        ).get();

        for (final e in employeesRows) {
          final empId = e.read<String>('id');
          final syncVer = e.read<int>('sync_version');
          final idemKey = 'local-employee:$empId:v$syncVer';
          final exists = await _db.customSelect(
            'SELECT operation_id FROM sync_outbox_operations WHERE company_id = ? AND idempotency_key = ? LIMIT 1;',
            variables: [
              Variable.withString(companyId),
              Variable.withString(idemKey),
            ],
          ).get();
          if (exists.isEmpty) {
            await _db.customStatement(
              '''
              INSERT INTO sync_outbox_operations (
                operation_id, idempotency_key, company_id, branch_id,
                source_device_id, actor_user_id, entity_type, entity_id,
                operation_type, base_sync_version, payload_json, status,
                retry_count, client_created_at_ms, updated_at_ms
              ) VALUES (?, ?, ?, ?, ?, ?, 'employee', ?, 'EMPLOYEE_UPSERT', ?, ?, 'PENDING', 0, ?, ?);
              ''',
              [
                IdGenerator.newUuidV7(),
                idemKey,
                companyId,
                e.read<String>('branch_id'),
                sourceDeviceId,
                actorContext.actorUserId,
                empId,
                syncVer,
                jsonEncode({
                  'branch_id': e.read<String>('branch_id'),
                  'code': e.read<String>('code'),
                  'full_name': e.read<String>('full_name_ar'),
                  'full_name_ar': e.read<String>('full_name_ar'),
                  'full_name_en': e.readNullable<String>('full_name_en'),
                  'linked_user_id': e.readNullable<String>('linked_user_id'),
                  'commission_type': e.read<String>('commission_type'),
                  'commission_rate_bps': e.read<int>('commission_rate_bps'),
                  'commission_fixed_minor': e.read<int>('commission_fixed_minor'),
                  'phone': e.readNullable<String>('phone'),
                  'national_id': e.readNullable<String>('national_id'),
                  'job_title': e.read<String>('job_title_ar'),
                  'job_title_ar': e.read<String>('job_title_ar'),
                  'department_ar': e.readNullable<String>('department_ar'),
                  'hire_date': e.read<int>('hire_date'),
                  'salary_type': e.read<String>('employment_type'),
                  'salary_amount_minor': e.read<int>('base_salary_minor'),
                  'base_salary_minor': e.read<int>('base_salary_minor'),
                  'current_advance_balance_minor':
                      e.read<int>('outstanding_advances_minor'),
                  'status': e.read<int>('is_active') == 1 ? 'ACTIVE' : 'INACTIVE',
                  'notes': e.readNullable<String>('notes'),
                }),
                e.read<int>('updated_at'),
                nowMs,
              ],
            );
            enqueuedCount += 1;
          }
        }

        final repRows = await _db.customSelect(
          '''
          SELECT id, branch_id, code, name_ar, phone, vehicle_type,
                 fee_per_delivery_minor, is_active, notes, created_at,
                 sync_version
          FROM delivery_reps
          WHERE company_id = ? AND sync_status = 'LOCAL_ONLY';
          ''',
          variables: [Variable.withString(companyId)],
        ).get();

        for (final r in repRows) {
          final repId = r.read<String>('id');
          final syncVer = r.read<int>('sync_version');
          final idemKey = 'local-delivery-rep:$repId:v$syncVer';
          final exists = await _db.customSelect(
            'SELECT operation_id FROM sync_outbox_operations WHERE company_id = ? AND idempotency_key = ? LIMIT 1;',
            variables: [
              Variable.withString(companyId),
              Variable.withString(idemKey),
            ],
          ).get();
          if (exists.isEmpty) {
            await _db.customStatement(
              '''
              INSERT INTO sync_outbox_operations (
                operation_id, idempotency_key, company_id, branch_id,
                source_device_id, actor_user_id, entity_type, entity_id,
                operation_type, base_sync_version, payload_json, status,
                retry_count, client_created_at_ms, updated_at_ms
              ) VALUES (?, ?, ?, ?, ?, ?, 'delivery_rep', ?, 'DELIVERY_REP_UPSERT', ?, ?, 'PENDING', 0, ?, ?);
              ''',
              [
                IdGenerator.newUuidV7(),
                idemKey,
                companyId,
                r.readNullable<String>('branch_id') ?? branchId,
                sourceDeviceId,
                actorContext.actorUserId,
                repId,
                syncVer,
                jsonEncode({
                  'id': repId,
                  'company_id': companyId,
                  'branch_id': r.readNullable<String>('branch_id'),
                  'code': r.read<String>('code'),
                  'name_ar': r.read<String>('name_ar'),
                  'phone': r.readNullable<String>('phone'),
                  'vehicle_type': r.readNullable<String>('vehicle_type'),
                  'fee_per_delivery_minor':
                      r.read<int>('fee_per_delivery_minor'),
                  'is_active': r.read<int>('is_active'),
                  'notes': r.readNullable<String>('notes'),
                }),
                r.read<int>('created_at'),
                DateTime.now().millisecondsSinceEpoch,
              ],
            );
          }
        }

        final deliveryRows = await _db.customSelect(
          '''
          SELECT id, branch_id, rep_id, invoice_id, invoice_number,
                 customer_name, delivery_address, delivery_fee_minor, status,
                 assigned_at, delivered_at, note, idempotency_key, created_at,
                 sync_version
          FROM delivery_assignments
          WHERE company_id = ? AND sync_status = 'LOCAL_ONLY';
          ''',
          variables: [Variable.withString(companyId)],
        ).get();

        for (final d in deliveryRows) {
          final assignmentId = d.read<String>('id');
          final syncVer = d.read<int>('sync_version');
          final idemKey = 'local-delivery:$assignmentId:v$syncVer';
          final exists = await _db.customSelect(
            'SELECT operation_id FROM sync_outbox_operations WHERE company_id = ? AND idempotency_key = ? LIMIT 1;',
            variables: [
              Variable.withString(companyId),
              Variable.withString(idemKey),
            ],
          ).get();
          if (exists.isEmpty) {
            await _db.customStatement(
              '''
              INSERT INTO sync_outbox_operations (
                operation_id, idempotency_key, company_id, branch_id,
                source_device_id, actor_user_id, entity_type, entity_id,
                operation_type, base_sync_version, payload_json, status,
                retry_count, client_created_at_ms, updated_at_ms
              ) VALUES (?, ?, ?, ?, ?, ?, 'delivery_assignment', ?, 'DELIVERY_ASSIGNMENT_UPSERT', ?, ?, 'PENDING', 0, ?, ?);
              ''',
              [
                IdGenerator.newUuidV7(),
                idemKey,
                companyId,
                d.read<String>('branch_id'),
                sourceDeviceId,
                actorContext.actorUserId,
                assignmentId,
                syncVer,
                jsonEncode({
                  'id': assignmentId,
                  'company_id': companyId,
                  'branch_id': d.read<String>('branch_id'),
                  'rep_id': d.read<String>('rep_id'),
                  'invoice_id': d.readNullable<String>('invoice_id'),
                  'invoice_number': d.read<String>('invoice_number'),
                  'customer_name': d.readNullable<String>('customer_name'),
                  'delivery_address':
                      d.readNullable<String>('delivery_address'),
                  'delivery_fee_minor': d.read<int>('delivery_fee_minor'),
                  'status': d.read<String>('status'),
                  'assigned_at': d.read<int>('assigned_at'),
                  'delivered_at': d.readNullable<int>('delivered_at'),
                  'note': d.readNullable<String>('note'),
                  'idempotency_key': d.read<String>('idempotency_key'),
                }),
                d.read<int>('created_at'),
                DateTime.now().millisecondsSinceEpoch,
              ],
            );
          }
        }

        final loyaltyRows = await _db.customSelect(
          '''
          SELECT id, branch_id, customer_id, invoice_id, invoice_number,
                 transaction_type, points_delta, balance_after, net_total_minor,
                 note, computed_at, idempotency_key, created_at, sync_version
          FROM loyalty_point_transactions
          WHERE company_id = ? AND sync_status = 'LOCAL_ONLY';
          ''',
          variables: [Variable.withString(companyId)],
        ).get();

        for (final l in loyaltyRows) {
          final loyaltyId = l.read<String>('id');
          final syncVer = l.read<int>('sync_version');
          final idemKey = 'local-loyalty:$loyaltyId:v$syncVer';
          final exists = await _db.customSelect(
            'SELECT operation_id FROM sync_outbox_operations WHERE company_id = ? AND idempotency_key = ? LIMIT 1;',
            variables: [
              Variable.withString(companyId),
              Variable.withString(idemKey),
            ],
          ).get();
          if (exists.isEmpty) {
            await _db.customStatement(
              '''
              INSERT INTO sync_outbox_operations (
                operation_id, idempotency_key, company_id, branch_id,
                source_device_id, actor_user_id, entity_type, entity_id,
                operation_type, base_sync_version, payload_json, status,
                retry_count, client_created_at_ms, updated_at_ms
              ) VALUES (?, ?, ?, ?, ?, ?, 'loyalty_points', ?, 'LOYALTY_POINTS_UPSERT', ?, ?, 'PENDING', 0, ?, ?);
              ''',
              [
                IdGenerator.newUuidV7(),
                idemKey,
                companyId,
                l.readNullable<String>('branch_id') ?? branchId,
                sourceDeviceId,
                actorContext.actorUserId,
                loyaltyId,
                syncVer,
                jsonEncode({
                  'id': loyaltyId,
                  'company_id': companyId,
                  'branch_id': l.readNullable<String>('branch_id'),
                  'customer_id': l.read<String>('customer_id'),
                  'invoice_id': l.readNullable<String>('invoice_id'),
                  'invoice_number': l.readNullable<String>('invoice_number'),
                  'transaction_type': l.read<String>('transaction_type'),
                  'points_delta': l.read<int>('points_delta'),
                  'balance_after': l.read<int>('balance_after'),
                  'net_total_minor': l.read<int>('net_total_minor'),
                  'note': l.readNullable<String>('note'),
                  'computed_at': l.read<int>('computed_at'),
                  'idempotency_key': l.read<String>('idempotency_key'),
                }),
                l.read<int>('created_at'),
                DateTime.now().millisecondsSinceEpoch,
              ],
            );
          }
        }

        final commissionRows = await _db.customSelect(
          '''
          SELECT id, branch_id, employee_id, invoice_id, invoice_number,
                 commission_type, rate_bps, fixed_minor, base_amount_minor,
                 item_count, commission_minor, computed_at, idempotency_key,
                 created_at, sync_version
          FROM employee_commissions
          WHERE company_id = ? AND sync_status = 'LOCAL_ONLY';
          ''',
          variables: [Variable.withString(companyId)],
        ).get();

        for (final c in commissionRows) {
          final commissionId = c.read<String>('id');
          final syncVer = c.read<int>('sync_version');
          final idemKey = 'local-emp-comm:$commissionId:v$syncVer';
          final exists = await _db.customSelect(
            'SELECT operation_id FROM sync_outbox_operations WHERE company_id = ? AND idempotency_key = ? LIMIT 1;',
            variables: [
              Variable.withString(companyId),
              Variable.withString(idemKey),
            ],
          ).get();
          if (exists.isEmpty) {
            await _db.customStatement(
              '''
              INSERT INTO sync_outbox_operations (
                operation_id, idempotency_key, company_id, branch_id,
                source_device_id, actor_user_id, entity_type, entity_id,
                operation_type, base_sync_version, payload_json, status,
                retry_count, client_created_at_ms, updated_at_ms
              ) VALUES (?, ?, ?, ?, ?, ?, 'employee_commission', ?, 'EMPLOYEE_COMMISSION_UPSERT', ?, ?, 'PENDING', 0, ?, ?);
              ''',
              [
                IdGenerator.newUuidV7(),
                idemKey,
                companyId,
                c.read<String>('branch_id'),
                sourceDeviceId,
                actorContext.actorUserId,
                commissionId,
                syncVer,
                jsonEncode({
                  'id': commissionId,
                  'company_id': companyId,
                  'branch_id': c.read<String>('branch_id'),
                  'employee_id': c.read<String>('employee_id'),
                  'invoice_id': c.read<String>('invoice_id'),
                  'invoice_number': c.read<String>('invoice_number'),
                  'commission_type': c.read<String>('commission_type'),
                  'rate_bps': c.read<int>('rate_bps'),
                  'fixed_minor': c.read<int>('fixed_minor'),
                  'base_amount_minor': c.read<int>('base_amount_minor'),
                  'item_count': c.read<int>('item_count'),
                  'commission_minor': c.read<int>('commission_minor'),
                  'computed_at': c.read<int>('computed_at'),
                  'idempotency_key': c.read<String>('idempotency_key'),
                }),
                c.read<int>('created_at'),
                DateTime.now().millisecondsSinceEpoch,
              ],
            );
          }
        }

        final attRows = await _db.customSelect(
          '''
          SELECT id, employee_id, attendance_date, check_in_at, check_out_at,
                 worked_minutes, overtime_minutes, status, notes, sync_version, updated_at
          FROM employee_attendance
          WHERE company_id = ? AND branch_id = ? AND sync_status = 'LOCAL_ONLY';
          ''',
          variables: [
            Variable.withString(companyId),
            Variable.withString(branchId),
          ],
        ).get();

        for (final a in attRows) {
          final attId = a.read<String>('id');
          final syncVer = a.read<int>('sync_version');
          final idemKey = 'local-emp-att:$attId:v$syncVer';
          final exists = await _db.customSelect(
            'SELECT operation_id FROM sync_outbox_operations WHERE company_id = ? AND idempotency_key = ? LIMIT 1;',
            variables: [
              Variable.withString(companyId),
              Variable.withString(idemKey),
            ],
          ).get();
          if (exists.isEmpty) {
            await _db.customStatement(
              '''
              INSERT INTO sync_outbox_operations (
                operation_id, idempotency_key, company_id, branch_id,
                source_device_id, actor_user_id, entity_type, entity_id,
                operation_type, base_sync_version, payload_json, status,
                retry_count, client_created_at_ms, updated_at_ms
              ) VALUES (?, ?, ?, ?, ?, ?, 'employee_attendance', ?, 'EMPLOYEE_ATTENDANCE', ?, ?, 'PENDING', 0, ?, ?);
              ''',
              [
                IdGenerator.newUuidV7(),
                idemKey,
                companyId,
                branchId,
                sourceDeviceId,
                actorContext.actorUserId,
                attId,
                syncVer,
                jsonEncode({
                  'employee_id': a.read<String>('employee_id'),
                  'attendance_date': a.read<String>('attendance_date'),
                  'check_in_at': a.readNullable<int>('check_in_at'),
                  'check_out_at': a.readNullable<int>('check_out_at'),
                  'worked_minutes': a.read<int>('worked_minutes'),
                  'overtime_minutes': a.read<int>('overtime_minutes'),
                  'status': a.read<String>('status'),
                  'notes': a.readNullable<String>('notes'),
                }),
                a.read<int>('updated_at'),
                nowMs,
              ],
            );
            enqueuedCount += 1;
          }
        }

        final empTxRows = await _db.customSelect(
          '''
          SELECT id, employee_id, transaction_number, transaction_type,
                 amount_minor, advance_deducted_minor,
                 period_month, payment_method, shift_id, cash_movement_id,
                 notes, idempotency_key, created_at
          FROM employee_financial_transactions
          WHERE company_id = ? AND branch_id = ? AND sync_status = 'LOCAL_ONLY' AND is_reversed = 0
          ORDER BY created_at ASC;
          ''',
          variables: [
            Variable.withString(companyId),
            Variable.withString(branchId),
          ],
        ).get();

        for (final t in empTxRows) {
          final txId = t.read<String>('id');
          final idemKey = 'local-emp-tx:${t.read<String>('idempotency_key')}';
          final exists = await _db.customSelect(
            'SELECT operation_id FROM sync_outbox_operations WHERE company_id = ? AND idempotency_key = ? LIMIT 1;',
            variables: [
              Variable.withString(companyId),
              Variable.withString(idemKey),
            ],
          ).get();
          if (exists.isEmpty) {
            await _db.customStatement(
              '''
              INSERT INTO sync_outbox_operations (
                operation_id, idempotency_key, company_id, branch_id,
                source_device_id, actor_user_id, entity_type, entity_id,
                operation_type, base_sync_version, payload_json, status,
                retry_count, client_created_at_ms, updated_at_ms
              ) VALUES (?, ?, ?, ?, ?, ?, 'employee_transaction', ?, 'EMPLOYEE_TRANSACTION', 1, ?, 'PENDING', 0, ?, ?);
              ''',
              [
                IdGenerator.newUuidV7(),
                idemKey,
                companyId,
                branchId,
                sourceDeviceId,
                actorContext.actorUserId,
                txId,
                jsonEncode({
                  'employee_id': t.read<String>('employee_id'),
                  'transaction_number': t.read<String>('transaction_number'),
                  'transaction_type': t.read<String>('transaction_type'),
                  'transaction_date': t.read<int>('created_at'),
                  'amount_minor': t.read<int>('amount_minor'),
                  'advance_deducted_minor':
                      t.read<int>('advance_deducted_minor'),
                  'period_label': t.readNullable<String>('period_month'),
                  'payment_method': t.read<String>('payment_method'),
                  'cash_shift_id': t.readNullable<String>('shift_id'),
                  'cash_movement_id': t.readNullable<String>('cash_movement_id'),
                  'notes': t.readNullable<String>('notes'),
                }),
                t.read<int>('created_at'),
                nowMs,
              ],
            );
            enqueuedCount += 1;
          }
        }
      }

      return Right(enqueuedCount);
    });
  }

  @override
  Future<Either<Failure, int>> recoverInterruptedInFlightOperations({
    required AccessContext actorContext,
    required String companyId,
    required String sourceDeviceId,
  }) async {
    if (actorContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    return _db.transaction(() async {
      final inFlightRows = await _db.customSelect(
        '''
        SELECT operation_id FROM sync_outbox_operations
        WHERE company_id = ? AND source_device_id = ? AND status = 'IN_FLIGHT';
        ''',
        variables: [
          Variable.withString(companyId),
          Variable.withString(sourceDeviceId),
        ],
      ).get();

      if (inFlightRows.isNotEmpty) {
        await _db.customStatement(
          '''
          UPDATE sync_outbox_operations
          SET status = 'PENDING', updated_at_ms = ?
          WHERE company_id = ? AND source_device_id = ? AND status = 'IN_FLIGHT';
          ''',
          [nowMs, companyId, sourceDeviceId],
        );
      }
      return Right(inFlightRows.length);
    });
  }

  @override
  Future<Either<Failure, SyncCycleSummary>> synchronizeNow({
    required AccessContext actorContext,
    required String companyId,
    required String branchId,
    required String sourceDeviceId,
    int? currentTimeMs,
  }) async {
    if (actorContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }
    if (!actorContext.canAccessBranch(branchId)) {
      return const Left(TenantIsolationFailure());
    }

    final nowMs = currentTimeMs ?? DateTime.now().millisecondsSinceEpoch;

    // 1. Verify device is registered and ACTIVE locally
    final devRows = await _db.customSelect(
      'SELECT * FROM registered_devices WHERE company_id = ? AND device_id = ? LIMIT 1;',
      variables: [
        Variable.withString(companyId),
        Variable.withString(sourceDeviceId),
      ],
    ).get();
    if (devRows.isEmpty) {
      return const Left(
        AuthorizationFailure(
          requiredPermission: 'device.registered',
          messageAr: 'يجب تسجيل هذا الجهاز لدى الخادم المركزي أولاً قبل بدء المزامنة.',
          messageEn: 'Device must be registered before synchronizing.',
        ),
      );
    }
    final device = _mapDeviceRow(devRows.first);
    if (device.isRevoked) {
      return const Left(
        AuthorizationFailure(
          requiredPermission: 'device.active',
          messageAr: 'تم إلغاء صلاحية هذا الجهاز من الخادم المركزي ولا يمكنه المزامنة.',
          messageEn: 'This device has been revoked and cannot synchronize.',
        ),
      );
    }

    // 2. Recover any IN_FLIGHT operations interrupted by a prior crash/restart
    final recoveredEither = await recoverInterruptedInFlightOperations(
      actorContext: actorContext,
      companyId: companyId,
      sourceDeviceId: sourceDeviceId,
    );
    final recoveredCount = recoveredEither.getRight().getOrElse(() => 0);

    // 3. Select eligible PENDING and due RETRY_SCHEDULED operations
    final eligibleRows = await _db.customSelect(
      '''
      SELECT * FROM sync_outbox_operations
      WHERE company_id = ?
        AND source_device_id = ?
        AND (
          status = 'PENDING'
          OR (status = 'RETRY_SCHEDULED' AND COALESCE(next_retry_at_ms, 0) <= ?)
        )
      ORDER BY client_created_at_ms ASC
      LIMIT 100;
      ''',
      variables: [
        Variable.withString(companyId),
        Variable.withString(sourceDeviceId),
        Variable.withInt(nowMs),
      ],
    ).get();

    final candidateOps = eligibleRows.map(_mapOutboxRow).toList();

    var ackedCount = 0;
    var idempotentReplayCount = 0;
    var conflictCount = 0;
    var retryScheduledCount = 0;
    var rejectedPermanentCount = 0;
    var newWatermark = device.lastPullSequence;

    if (candidateOps.isNotEmpty) {
      // Mark candidates as IN_FLIGHT durably before sending over the network
      await _db.transaction(() async {
        for (final op in candidateOps) {
          await _db.customStatement(
            '''
            UPDATE sync_outbox_operations
            SET status = 'IN_FLIGHT', updated_at_ms = ?
            WHERE company_id = ? AND operation_id = ?;
            ''',
            [nowMs, companyId, op.operationId],
          );
        }
      });

      final wireOps = candidateOps
          .map(
            (op) => {
              'operation_id': op.operationId,
              'idempotency_key': op.idempotencyKey,
              'company_id': op.companyId,
              'branch_id': op.branchId,
              'source_device_id': op.sourceDeviceId,
              'entity_type': op.entityType,
              'entity_id': op.entityId,
              'operation_type': op.operationType.code,
              'base_sync_version': op.baseSyncVersion,
              'client_created_at_ms': op.clientCreatedAtMs,
              'payload': op.payload,
            },
          )
          .toList();

      final pushEither = await _remoteApiClient.pushOperations(
        actorContext: actorContext,
        sourceDeviceId: sourceDeviceId,
        operations: wireOps,
      );

      if (pushEither.isLeft()) {
        final failure = pushEither.getLeft().toNullable()!;
        final action = SyncFailurePolicy.classify(failure);
        await _db.transaction(() async {
          for (final op in candidateOps) {
            if (SyncFailurePolicy.keepsOperationsPending(action)) {
              // The block is not the operation's fault (device credentials are
              // stale, or the permission was revoked on the server). The
              // operations go back to PENDING with no retry time, so the app
              // stops polling instead of retrying a rejection forever.
              await _db.customStatement(
                '''
                UPDATE sync_outbox_operations
                SET status = 'PENDING',
                    next_retry_at_ms = NULL,
                    last_error_code = ?,
                    last_error_message = ?,
                    updated_at_ms = ?
                WHERE company_id = ? AND operation_id = ?;
                ''',
                [
                  failure.code,
                  failure.messageAr,
                  nowMs,
                  companyId,
                  op.operationId,
                ],
              );
              continue;
            }
            final nextRetryCount = op.retryCount + 1;
            final backoffMs = math.min(300000, 2000 * (1 << math.min(nextRetryCount, 7)));
            final nextRetryAt = nowMs + backoffMs;
            await _db.customStatement(
              '''
              UPDATE sync_outbox_operations
              SET status = 'RETRY_SCHEDULED',
                  retry_count = ?,
                  next_retry_at_ms = ?,
                  last_error_code = ?,
                  last_error_message = ?,
                  updated_at_ms = ?
              WHERE company_id = ? AND operation_id = ?;
              ''',
              [
                nextRetryCount,
                nextRetryAt,
                failure.code,
                failure.messageAr,
                nowMs,
                companyId,
                op.operationId,
              ],
            );
          }
        });
        return Left(failure);
      }

      final pushResp = pushEither.getRight().toNullable()!;
      if (pushResp.serverWatermarkSequence > newWatermark) {
        newWatermark = pushResp.serverWatermarkSequence;
      }

      final Map<String, SyncOutboxOperationEntity> opById = {
        for (final op in candidateOps) op.operationId: op,
      };

      await _db.transaction(() async {
        for (final res in pushResp.results) {
          final origOp = opById[res.operationId];
          if (origOp == null) continue;

          if (res.status == 'ACKED') {
            ackedCount += 1;
            if (res.idempotentReplay) {
              idempotentReplayCount += 1;
            }
            await _db.customStatement(
              '''
              UPDATE sync_outbox_operations
              SET status = 'ACKED',
                  applied_sync_version = ?,
                  server_received_at_ms = ?,
                  server_sequence = ?,
                  last_error_code = NULL,
                  last_error_message = NULL,
                  updated_at_ms = ?
              WHERE company_id = ? AND operation_id = ?;
              ''',
              [
                res.appliedSyncVersion,
                res.serverReceivedAtMs,
                res.serverSequence,
                nowMs,
                companyId,
                origOp.operationId,
              ],
            );

            if (origOp.entityType == 'product') {
              await _db.customStatement(
                '''
                UPDATE products
                SET sync_version = ?, sync_status = 'SYNCED', updated_at = ?
                WHERE company_id = ? AND id = ?;
                ''',
                [res.appliedSyncVersion, nowMs, companyId, origOp.entityId],
              );
            } else if (origOp.entityType == 'sale') {
              await _db.customStatement(
                '''
                UPDATE sales_invoices
                SET sync_status = 'SYNCED'
                WHERE company_id = ? AND id = ?;
                ''',
                [companyId, origOp.entityId],
              );
            } else if (origOp.entityType == 'stock_movement') {
              await _db.customStatement(
                '''
                UPDATE stock_movements
                SET sync_status = 'SYNCED'
                WHERE company_id = ? AND id = ?;
                ''',
                [companyId, origOp.entityId],
              );
            } else if (origOp.entityType == 'customer') {
              await _db.customStatement(
                '''
                UPDATE customers
                SET sync_version = ?, sync_status = 'SYNCED', updated_at = ?
                WHERE company_id = ? AND id = ?;
                ''',
                [res.appliedSyncVersion, nowMs, companyId, origOp.entityId],
              );
            } else if (origOp.entityType == 'customer_receipt') {
              await _db.customStatement(
                '''
                UPDATE customer_receipts
                SET sync_status = 'SYNCED'
                WHERE company_id = ? AND id = ?;
                ''',
                [companyId, origOp.entityId],
              );
            } else if (origOp.entityType == 'employee') {
              await _db.customStatement(
                '''
                UPDATE employees
                SET sync_version = ?, sync_status = 'SYNCED', updated_at = ?
                WHERE company_id = ? AND id = ?;
                ''',
                [res.appliedSyncVersion, nowMs, companyId, origOp.entityId],
              );
            } else if (origOp.entityType == 'employee_attendance') {
              await _db.customStatement(
                '''
                UPDATE employee_attendance
                SET sync_version = ?, sync_status = 'SYNCED', updated_at = ?
                WHERE company_id = ? AND id = ?;
                ''',
                [res.appliedSyncVersion, nowMs, companyId, origOp.entityId],
              );
            } else if (origOp.entityType == 'employee_transaction') {
              await _db.customStatement(
                '''
                UPDATE employee_financial_transactions
                SET sync_status = 'SYNCED'
                WHERE company_id = ? AND id = ?;
                ''',
                [companyId, origOp.entityId],
              );
            }
          } else if (res.status == 'DEPENDENCY_MISSING_RETRYABLE') {
            retryScheduledCount += 1;
            final nextRetryCount = origOp.retryCount + 1;
            final nextRetryAt = nowMs + 2000;
            await _db.customStatement(
              '''
              UPDATE sync_outbox_operations
              SET status = 'RETRY_SCHEDULED',
                  retry_count = ?,
                  next_retry_at_ms = ?,
                  last_error_code = ?,
                  last_error_message = ?,
                  updated_at_ms = ?
              WHERE company_id = ? AND operation_id = ?;
              ''',
              [
                nextRetryCount,
                nextRetryAt,
                res.errorCode ?? 'ERR_DEPENDENCY_MISSING',
                res.errorMessage ?? 'Waiting for parent dependency to sync.',
                nowMs,
                companyId,
                origOp.operationId,
              ],
            );
          } else if (res.status == 'CONFLICT') {
            conflictCount += 1;
            final conflictId = res.conflictId ?? IdGenerator.newUuidV7();
            await _db.customStatement(
              '''
              UPDATE sync_outbox_operations
              SET status = 'CONFLICT',
                  applied_sync_version = ?,
                  server_received_at_ms = ?,
                  last_error_code = ?,
                  last_error_message = 'تم اكتشاف تعارض يحتاج إلى مراجعة واعتماد.',
                  updated_at_ms = ?
              WHERE company_id = ? AND operation_id = ?;
              ''',
              [
                res.appliedSyncVersion,
                res.serverReceivedAtMs,
                res.conflictCode ?? 'ERR_SYNC_CONFLICT',
                nowMs,
                companyId,
                origOp.operationId,
              ],
            );

            await _db.customStatement(
              '''
              INSERT INTO sync_conflicts_local (
                id, company_id, branch_id, source_device_id, operation_id,
                entity_type, entity_id, conflict_code, base_sync_version,
                server_sync_version, client_payload_json, server_payload_json,
                status, client_created_at_ms, detected_at_ms
              ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'OPEN', ?, ?)
              ON CONFLICT(id) DO NOTHING;
              ''',
              [
                conflictId,
                companyId,
                origOp.branchId,
                origOp.sourceDeviceId,
                origOp.operationId,
                origOp.entityType,
                origOp.entityId,
                res.conflictCode ?? 'STALE_VERSION_CONFLICT',
                origOp.baseSyncVersion,
                res.appliedSyncVersion,
                jsonEncode(origOp.payload),
                jsonEncode(res.serverSnapshot ?? const <String, dynamic>{}),
                origOp.clientCreatedAtMs,
                res.serverReceivedAtMs,
              ],
            );
          } else {
            rejectedPermanentCount += 1;
            await _db.customStatement(
              '''
              UPDATE sync_outbox_operations
              SET status = 'REJECTED_PERMANENT',
                  server_received_at_ms = ?,
                  last_error_code = ?,
                  last_error_message = ?,
                  updated_at_ms = ?
              WHERE company_id = ? AND operation_id = ?;
              ''',
              [
                res.serverReceivedAtMs,
                res.errorCode ?? 'ERR_REJECTED',
                res.errorMessage ?? 'Rejected by central server.',
                nowMs,
                companyId,
                origOp.operationId,
              ],
            );
            if (DeviceInvoiceNumbering.isDuplicateInvoiceNumber(res.errorCode)) {
              // Surface the duplicate number as its own audit entry so the sale
              // is visible in the sync screen with a reason, not retried and not
              // silently renumbered.
              await _db.customStatement(
                '''
                INSERT INTO audit_logs (
                  id, company_id, branch_id, actor_user_id, action_key,
                  entity_type, entity_id, details_json, created_at
                ) VALUES (?, ?, ?, ?, 'SYNC_DUPLICATE_INVOICE_NUMBER', ?, ?, ?, ?);
                ''',
                [
                  IdGenerator.newUuidV7(),
                  companyId,
                  branchId,
                  actorContext.actorUserId,
                  origOp.entityType,
                  origOp.entityId,
                  jsonEncode({
                    'operation_id': origOp.operationId,
                    'error_code': res.errorCode,
                    'error_message': res.errorMessage,
                    'invoice_number':
                        (origOp.payload['invoice_number'] as Object?)?.toString(),
                  }),
                  nowMs,
                ],
              );
            }
          }
        }
      });
    }

    // 4. Pull remote delta events from central server
    final pullEither = await _remoteApiClient.pullEvents(
      actorContext: actorContext,
      sourceDeviceId: sourceDeviceId,
      sinceSequence: device.lastPullSequence,
      branchId: branchId,
    );
    if (pullEither.isLeft()) {
      return Left(pullEither.getLeft().toNullable()!);
    }

    final pullResp = pullEither.getRight().toNullable()!;
    var pulledAppliedCount = 0;

    await _db.transaction(() async {
      for (final ev in pullResp.events) {
        if (ev.companyId != companyId) continue;

        final alreadyApplied = await _db.customSelect(
          '''
          SELECT id FROM sync_inbox_applied_events
          WHERE company_id = ? AND (server_sequence = ? OR idempotency_key = ?)
          LIMIT 1;
          ''',
          variables: [
            Variable.withString(companyId),
            Variable.withInt(ev.serverSequence),
            Variable.withString(ev.idempotencyKey),
          ],
        ).get();

        if (alreadyApplied.isNotEmpty) {
          continue;
        }

        // Apply remote master catalog changes to local SQLite
        if (ev.operationType == 'PRODUCT_UPSERT' ||
            ev.operationType == 'PRICE_UPDATE') {
          final existingProd = await _db.customSelect(
            'SELECT id FROM products WHERE company_id = ? AND id = ? LIMIT 1;',
            variables: [
              Variable.withString(companyId),
              Variable.withString(ev.entityId),
            ],
          ).get();

          final sku = ev.payload['sku']?.toString() ?? 'SKU-${ev.entityId}';
          final nameAr = ev.payload['name_ar']?.toString() ?? sku;
          final nameEn = ev.payload['name_en']?.toString();
          final salePriceMinor =
              (ev.payload['sale_price_minor'] as num?)?.toInt() ?? 0;
          final costPriceMinor =
              (ev.payload['cost_price_minor'] as num?)?.toInt() ?? 0;
          final taxRateBps =
              (ev.payload['tax_rate_bps'] as num?)?.toInt() ?? 1500;

          if (existingProd.isNotEmpty) {
            await _db.customStatement(
              '''
              UPDATE products
              SET sku = ?, name_ar = ?, name_en = ?, tax_rate_bps = ?,
                  sync_version = ?, sync_status = 'SYNCED', updated_at = ?
              WHERE company_id = ? AND id = ?;
              ''',
              [
                sku,
                nameAr,
                nameEn,
                taxRateBps,
                ev.appliedSyncVersion,
                nowMs,
                companyId,
                ev.entityId,
              ],
            );
            await _db.customStatement(
              '''
              UPDATE product_variants
              SET sale_price_minor = ?, purchase_price_minor = ?,
                  sync_version = ?, sync_status = 'SYNCED', updated_at = ?
              WHERE company_id = ? AND product_id = ?;
              ''',
              [
                salePriceMinor,
                costPriceMinor,
                ev.appliedSyncVersion,
                nowMs,
                companyId,
                ev.entityId,
              ],
            );
          } else {
            // Ensure default unit exists so foreign keys pass
            final unitRows = await _db.customSelect(
              'SELECT id FROM units_of_measure WHERE company_id = ? ORDER BY created_at ASC LIMIT 1;',
              variables: [Variable.withString(companyId)],
            ).get();
            if (unitRows.isNotEmpty) {
              final baseUnitId = unitRows.first.read<String>('id');
              await _db.customStatement(
                '''
                INSERT INTO products (
                  id, company_id, base_unit_id, sku, name_ar, name_en,
                  tax_rate_bps, is_active, created_at, updated_at, sync_version, sync_status
                ) VALUES (?, ?, ?, ?, ?, ?, ?, 1, ?, ?, ?, 'SYNCED');
                ''',
                [
                  ev.entityId,
                  companyId,
                  baseUnitId,
                  sku,
                  nameAr,
                  nameEn,
                  taxRateBps,
                  ev.clientCreatedAtMs,
                  nowMs,
                  ev.appliedSyncVersion,
                ],
              );
              await _db.customStatement(
                '''
                INSERT INTO product_variants (
                  id, company_id, product_id, variant_code, name_ar,
                  sale_price_minor, purchase_price_minor, is_active,
                  created_at, updated_at, sync_version, sync_status
                ) VALUES (?, ?, ?, ?, 'افتراضي', ?, ?, 1, ?, ?, ?, 'SYNCED');
                ''',
                [
                  IdGenerator.newUuidV7(),
                  companyId,
                  ev.entityId,
                  sku,
                  salePriceMinor,
                  costPriceMinor,
                  ev.clientCreatedAtMs,
                  nowMs,
                  ev.appliedSyncVersion,
                ],
              );
            }
          }
        } else if (ev.operationType == 'CUSTOMER_UPSERT') {
          final existingCust = await _db.customSelect(
            'SELECT id FROM customers WHERE company_id = ? AND id = ? LIMIT 1;',
            variables: [
              Variable.withString(companyId),
              Variable.withString(ev.entityId),
            ],
          ).get();
          // Opening balances are local-only. The hardened backend creates a
          // customer with a zero opening balance, so inbound balance fields are
          // stripped before they can overwrite the ledger this branch keeps.
          final inboundCustomer = SyncLocalOnlyBalanceFields.strip(ev.payload);
          final code =
              inboundCustomer['code']?.toString() ?? 'CUST-${ev.entityId}';
          final nameAr = inboundCustomer['name_ar']?.toString() ?? code;
          final creditLimitMinor =
              (inboundCustomer['credit_limit_minor'] as num?)?.toInt() ?? 0;
          final currentBalMinor = SyncLocalOnlyBalanceFields.readLocal(
            ev.payload,
            'current_balance_minor',
          );

          if (existingCust.isNotEmpty) {
            await _db.customStatement(
              '''
              UPDATE customers
              SET code = ?, name_ar = ?, name_en = ?, phone = ?, email = ?,
                  national_address = ?, tax_number = ?, credit_limit_minor = ?,
                  sync_version = ?, sync_status = 'SYNCED', updated_at = ?
              WHERE company_id = ? AND id = ?;
              ''',
              [
                code,
                nameAr,
                ev.payload['name_en']?.toString(),
                ev.payload['phone']?.toString(),
                ev.payload['email']?.toString(),
                (ev.payload['national_address'] ?? ev.payload['address'])?.toString(),
                ev.payload['tax_number']?.toString(),
                creditLimitMinor,
                ev.appliedSyncVersion,
                nowMs,
                companyId,
                ev.entityId,
              ],
            );
          } else {
            await _db.customStatement(
              '''
              INSERT INTO customers (
                id, company_id, branch_id, code, name_ar, name_en, phone,
                email, national_address, tax_number, credit_limit_minor, current_balance_minor,
                notes, is_active, created_at, updated_at, sync_version, sync_status
              ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1, ?, ?, ?, 'SYNCED');
              ''',
              [
                ev.entityId,
                companyId,
                ev.branchId,
                code,
                nameAr,
                ev.payload['name_en']?.toString(),
                ev.payload['phone']?.toString(),
                ev.payload['email']?.toString(),
                (ev.payload['national_address'] ?? ev.payload['address'])?.toString(),
                ev.payload['tax_number']?.toString(),
                creditLimitMinor,
                currentBalMinor,
                ev.payload['notes']?.toString(),
                ev.clientCreatedAtMs,
                nowMs,
                ev.appliedSyncVersion,
              ],
            );
          }
        } else if (ev.operationType == 'DELIVERY_REP_UPSERT') {
          final existingRep = await _db.customSelect(
            'SELECT id FROM delivery_reps WHERE company_id = ? AND id = ? LIMIT 1;',
            variables: [
              Variable.withString(companyId),
              Variable.withString(ev.entityId),
            ],
          ).get();
          final values = [
            ev.payload['code']?.toString() ?? 'REP-${ev.entityId}',
            ev.payload['name_ar']?.toString() ?? '',
            ev.payload['phone']?.toString(),
            ev.payload['vehicle_type']?.toString(),
            (ev.payload['fee_per_delivery_minor'] as num?)?.toInt() ?? 0,
            (ev.payload['is_active'] as num?)?.toInt() ?? 1,
            ev.payload['notes']?.toString(),
            ev.appliedSyncVersion,
          ];
          if (existingRep.isEmpty) {
            await _db.customStatement(
              '''
              INSERT INTO delivery_reps (
                id, company_id, branch_id, code, name_ar, phone, vehicle_type,
                fee_per_delivery_minor, is_active, notes, created_at,
                updated_at, sync_version, sync_status
              ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'SYNCED');
              ''',
              [
                ev.entityId,
                companyId,
                ev.payload['branch_id']?.toString(),
                ...values.sublist(0, 7),
                ev.clientCreatedAtMs,
                ev.clientCreatedAtMs,
                ev.appliedSyncVersion,
              ],
            );
          } else {
            await _db.customStatement(
              '''
              UPDATE delivery_reps
              SET code = ?, name_ar = ?, phone = ?, vehicle_type = ?,
                  fee_per_delivery_minor = ?, is_active = ?, notes = ?,
                  sync_version = ?, sync_status = 'SYNCED'
              WHERE company_id = ? AND id = ?;
              ''',
              [...values, companyId, ev.entityId],
            );
          }
        } else if (ev.operationType == 'DELIVERY_ASSIGNMENT_UPSERT') {
          await _db.customStatement(
            '''
            INSERT INTO delivery_assignments (
              id, company_id, branch_id, rep_id, invoice_id, invoice_number,
              customer_name, delivery_address, delivery_fee_minor, status,
              assigned_at, delivered_at, note, idempotency_key, created_at,
              updated_at, sync_version, sync_status
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'SYNCED')
            ON CONFLICT(company_id, id) DO UPDATE SET
              status = excluded.status,
              delivered_at = excluded.delivered_at,
              note = excluded.note,
              delivery_fee_minor = excluded.delivery_fee_minor,
              sync_version = excluded.sync_version,
              sync_status = 'SYNCED';
            ''',
            [
              ev.payload['id']?.toString() ?? ev.entityId,
              companyId,
              ev.payload['branch_id']?.toString() ?? '',
              ev.payload['rep_id']?.toString() ?? '',
              ev.payload['invoice_id']?.toString(),
              ev.payload['invoice_number']?.toString() ?? '',
              ev.payload['customer_name']?.toString(),
              ev.payload['delivery_address']?.toString(),
              (ev.payload['delivery_fee_minor'] as num?)?.toInt() ?? 0,
              ev.payload['status']?.toString() ?? 'ASSIGNED',
              (ev.payload['assigned_at'] as num?)?.toInt() ?? ev.clientCreatedAtMs,
              (ev.payload['delivered_at'] as num?)?.toInt(),
              ev.payload['note']?.toString(),
              ev.payload['idempotency_key']?.toString() ??
                  'server-delivery-${ev.entityId}',
              ev.clientCreatedAtMs,
              DateTime.now().millisecondsSinceEpoch,
              ev.appliedSyncVersion,
            ],
          );
        } else if (ev.operationType == 'LOYALTY_POINTS_UPSERT') {
          await _db.customStatement(
            '''
            INSERT INTO loyalty_point_transactions (
              id, company_id, branch_id, customer_id, invoice_id, invoice_number,
              transaction_type, points_delta, balance_after, net_total_minor,
              note, computed_at, idempotency_key, created_at,
              sync_version, sync_status
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'SYNCED')
            ON CONFLICT(company_id, idempotency_key) DO NOTHING;
            ''',
            [
              ev.payload['id']?.toString() ?? ev.entityId,
              companyId,
              ev.payload['branch_id']?.toString(),
              ev.payload['customer_id']?.toString() ?? '',
              ev.payload['invoice_id']?.toString(),
              ev.payload['invoice_number']?.toString(),
              ev.payload['transaction_type']?.toString() ?? 'EARN',
              (ev.payload['points_delta'] as num?)?.toInt() ?? 0,
              (ev.payload['balance_after'] as num?)?.toInt() ?? 0,
              (ev.payload['net_total_minor'] as num?)?.toInt() ?? 0,
              ev.payload['note']?.toString(),
              (ev.payload['computed_at'] as num?)?.toInt() ?? ev.clientCreatedAtMs,
              ev.payload['idempotency_key']?.toString() ??
                  'server-loyalty-${ev.entityId}',
              ev.clientCreatedAtMs,
              ev.appliedSyncVersion,
            ],
          );
        } else if (ev.operationType == 'EMPLOYEE_COMMISSION_UPSERT') {
          await _db.customStatement(
            '''
            INSERT INTO employee_commissions (
              id, company_id, branch_id, employee_id, invoice_id, invoice_number,
              commission_type, rate_bps, fixed_minor, base_amount_minor,
              item_count, commission_minor, computed_at, idempotency_key,
              created_at, sync_version, sync_status
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'SYNCED')
            ON CONFLICT(company_id, idempotency_key) DO NOTHING;
            ''',
            [
              ev.payload['id']?.toString() ?? ev.entityId,
              companyId,
              ev.payload['branch_id']?.toString() ?? '',
              ev.payload['employee_id']?.toString() ?? '',
              ev.payload['invoice_id']?.toString() ?? '',
              ev.payload['invoice_number']?.toString() ?? '',
              ev.payload['commission_type']?.toString() ?? 'NONE',
              (ev.payload['rate_bps'] as num?)?.toInt() ?? 0,
              (ev.payload['fixed_minor'] as num?)?.toInt() ?? 0,
              (ev.payload['base_amount_minor'] as num?)?.toInt() ?? 0,
              (ev.payload['item_count'] as num?)?.toInt() ?? 0,
              (ev.payload['commission_minor'] as num?)?.toInt() ?? 0,
              (ev.payload['computed_at'] as num?)?.toInt() ?? ev.clientCreatedAtMs,
              ev.payload['idempotency_key']?.toString() ??
                  'server-emp-comm-${ev.entityId}',
              ev.clientCreatedAtMs,
              ev.appliedSyncVersion,
            ],
          );
        } else if (ev.operationType == 'EMPLOYEE_UPSERT') {
          final existingEmp = await _db.customSelect(
            'SELECT id FROM employees WHERE company_id = ? AND id = ? LIMIT 1;',
            variables: [
              Variable.withString(companyId),
              Variable.withString(ev.entityId),
            ],
          ).get();
          final code = ev.payload['code']?.toString() ?? 'EMP-${ev.entityId}';
          final fullNameAr = (ev.payload['full_name_ar'] ?? ev.payload['full_name'])?.toString() ?? code;
          final jobTitleAr = (ev.payload['job_title_ar'] ?? ev.payload['job_title'])?.toString() ?? 'موظف';
          final salaryMinor =
              ((ev.payload['base_salary_minor'] ?? ev.payload['salary_amount_minor']) as num?)?.toInt() ?? 0;

          if (existingEmp.isNotEmpty) {
            await _db.customStatement(
              '''
              UPDATE employees
              SET code = ?, full_name_ar = ?, phone = ?, national_id = ?,
                  job_title_ar = ?, base_salary_minor = ?, is_active = ?,
                  sync_version = ?, sync_status = 'SYNCED', updated_at = ?
              WHERE company_id = ? AND id = ?;
              ''',
              [
                code,
                fullNameAr,
                ev.payload['phone']?.toString(),
                ev.payload['national_id']?.toString(),
                jobTitleAr,
                salaryMinor,
                (ev.payload['status']?.toString() ?? 'ACTIVE') == 'ACTIVE' ? 1 : 0,
                ev.appliedSyncVersion,
                nowMs,
                companyId,
                ev.entityId,
              ],
            );
          } else {
            await _db.customStatement(
              '''
              INSERT INTO employees (
                id, company_id, branch_id, code, full_name_ar, full_name_en, phone, national_id,
                job_title_ar, department_ar, employment_type, hire_date, base_salary_minor,
                outstanding_advances_minor, is_active,
                notes, created_at, updated_at, sync_version, sync_status
              ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'SYNCED');
              ''',
              [
                ev.entityId,
                companyId,
                ev.branchId,
                code,
                fullNameAr,
                ev.payload['full_name_en']?.toString(),
                ev.payload['phone']?.toString(),
                ev.payload['national_id']?.toString(),
                jobTitleAr,
                ev.payload['department_ar']?.toString(),
                (ev.payload['employment_type'] ?? ev.payload['salary_type'])?.toString() ?? 'FULL_TIME',
                (ev.payload['hire_date'] as num?)?.toInt() ?? ev.clientCreatedAtMs,
                salaryMinor,
                (ev.payload['current_advance_balance_minor'] as num?)?.toInt() ?? 0,
                (ev.payload['status']?.toString() ?? 'ACTIVE') == 'ACTIVE' ? 1 : 0,
                ev.payload['notes']?.toString(),
                ev.clientCreatedAtMs,
                nowMs,
                ev.appliedSyncVersion,
              ],
            );
          }
        }

        await _db.customStatement(
          '''
          INSERT INTO sync_inbox_applied_events (
            id, company_id, branch_id, server_sequence, operation_id,
            idempotency_key, source_device_id, entity_type, entity_id,
            operation_type, applied_sync_version, client_created_at_ms,
            server_received_at_ms, applied_locally_at_ms
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
          ''',
          [
            IdGenerator.newUuidV7(),
            companyId,
            ev.branchId,
            ev.serverSequence,
            ev.operationId,
            ev.idempotencyKey,
            ev.sourceDeviceId,
            ev.entityType,
            ev.entityId,
            ev.operationType,
            ev.appliedSyncVersion,
            ev.clientCreatedAtMs,
            ev.serverReceivedAtMs,
            nowMs,
          ],
        );
        pulledAppliedCount += 1;
      }

      if (pullResp.nextCursorSequence > newWatermark) {
        newWatermark = pullResp.nextCursorSequence;
      }

      await _db.customStatement(
        '''
        UPDATE registered_devices
        SET last_pull_sequence = ?, last_sync_at = ?, updated_at = ?
        WHERE company_id = ? AND device_id = ?;
        ''',
        [newWatermark, nowMs, nowMs, companyId, sourceDeviceId],
      );
    });

    return Right(
      SyncCycleSummary(
        companyId: companyId,
        deviceId: sourceDeviceId,
        recoveredInFlightCount: recoveredCount,
        pushedCount: candidateOps.length,
        ackedCount: ackedCount,
        idempotentReplayCount: idempotentReplayCount,
        conflictCount: conflictCount,
        retryScheduledCount: retryScheduledCount,
        rejectedPermanentCount: rejectedPermanentCount,
        pulledEventsAppliedCount: pulledAppliedCount,
        newServerWatermark: newWatermark,
        completedAtMs: nowMs,
      ),
    );
  }

  @override
  Future<Either<Failure, SyncConflictEntity>> resolveConflict({
    required AccessContext actorContext,
    required String companyId,
    required String sourceDeviceId,
    required String conflictId,
    required SyncConflictResolutionStrategy strategy,
    Map<String, dynamic>? mergedPayload,
    required String notes,
  }) async {
    final permCheck = AuthorizationGuard.checkCompanyPermission(
      context: actorContext,
      targetCompanyId: companyId,
      requiredPermission: PermissionKeys.syncManage,
    );
    if (permCheck.isLeft()) {
      return Left(permCheck.getLeft().toNullable()!);
    }

    final rows = await _db.customSelect(
      'SELECT * FROM sync_conflicts_local WHERE company_id = ? AND id = ? LIMIT 1;',
      variables: [
        Variable.withString(companyId),
        Variable.withString(conflictId),
      ],
    ).get();
    if (rows.isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_CONFLICT_NOT_FOUND',
          messageAr: 'سجل التعارض المطلوب غير موجود.',
          messageEn: 'Conflict record not found.',
        ),
      );
    }

    final conflict = _mapConflictRow(rows.first);
    if (conflict.conflictCode == 'IMMUTABLE_COMPLETED_SALE_CONFLICT' &&
        strategy != SyncConflictResolutionStrategy.acceptServer) {
      return const Left(
        ValidationFailure(
          code: 'ERR_IMMUTABLE_SALE',
          messageAr: 'الفواتير المكتملة محمية ولا يمكن استبدالها؛ يُسمح فقط بقبول نسخة الخادم.',
          messageEn: 'Completed sales cannot be overwritten; only ACCEPT_SERVER is permitted.',
        ),
      );
    }

    final serverResolve = await _remoteApiClient.resolveConflictOnServer(
      actorContext: actorContext,
      sourceDeviceId: sourceDeviceId,
      conflictId: conflictId,
      resolutionStrategy: strategy.code,
      mergedPayload: mergedPayload,
      notes: notes,
    );
    if (serverResolve.isLeft()) {
      return Left(serverResolve.getLeft().toNullable()!);
    }

    final serverData = serverResolve.getRight().toNullable()!;
    final appliedVersion = (serverData['applied_sync_version'] as num?)?.toInt() ??
        conflict.serverSyncVersion;
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    return _db.transaction(() async {
      await _db.customStatement(
        '''
        UPDATE sync_conflicts_local
        SET status = 'RESOLVED',
            resolution_strategy = ?,
            resolved_by_user_id = ?,
            resolution_notes = ?,
            resolved_at_ms = ?
        WHERE company_id = ? AND id = ?;
        ''',
        [
          strategy.code,
          actorContext.actorUserId,
          notes.trim(),
          nowMs,
          companyId,
          conflictId,
        ],
      );

      await _db.customStatement(
        '''
        UPDATE sync_outbox_operations
        SET status = 'ACKED',
            applied_sync_version = ?,
            last_error_code = NULL,
            last_error_message = NULL,
            updated_at_ms = ?
        WHERE company_id = ? AND operation_id = ?;
        ''',
        [appliedVersion, nowMs, companyId, conflict.operationId],
      );

      if (conflict.entityType == 'product') {
        final chosenPayload = strategy == SyncConflictResolutionStrategy.acceptServer
            ? conflict.serverPayload
            : (strategy == SyncConflictResolutionStrategy.mergedValues &&
                    mergedPayload != null
                ? mergedPayload
                : conflict.clientPayload);

        final sku = chosenPayload['sku']?.toString();
        final nameAr = chosenPayload['name_ar']?.toString();
        final salePriceMinor =
            (chosenPayload['sale_price_minor'] as num?)?.toInt();

        if (sku != null && nameAr != null) {
          await _db.customStatement(
            '''
            UPDATE products
            SET sku = ?, name_ar = ?, sync_version = ?, sync_status = 'SYNCED', updated_at = ?
            WHERE company_id = ? AND id = ?;
            ''',
            [sku, nameAr, appliedVersion, nowMs, companyId, conflict.entityId],
          );
        }
        if (salePriceMinor != null) {
          await _db.customStatement(
            '''
            UPDATE product_variants
            SET sale_price_minor = ?, sync_version = ?, sync_status = 'SYNCED', updated_at = ?
            WHERE company_id = ? AND product_id = ?;
            ''',
            [salePriceMinor, appliedVersion, nowMs, companyId, conflict.entityId],
          );
        }
      }

      await _db.customStatement(
        '''
        INSERT INTO audit_logs (
          id, company_id, branch_id, actor_user_id, action_key, entity_type, entity_id, details_json, created_at
        ) VALUES (?, ?, ?, ?, 'SYNC_CONFLICT_RESOLVED', ?, ?, ?, ?);
        ''',
        [
          IdGenerator.newUuidV7(),
          companyId,
          conflict.branchId,
          actorContext.actorUserId,
          conflict.entityType,
          conflict.entityId,
          jsonEncode({
            'conflict_id': conflictId,
            'strategy': strategy.code,
            'applied_sync_version': appliedVersion,
            'notes': notes,
          }),
          nowMs,
        ],
      );

      final updatedRow = (await _db.customSelect(
        'SELECT * FROM sync_conflicts_local WHERE company_id = ? AND id = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(conflictId),
        ],
      ).get())
          .first;

      return Right(_mapConflictRow(updatedRow));
    });
  }

  @override
  Future<Either<Failure, SyncDiagnosticsSummary>> getSyncDiagnostics({
    required AccessContext actorContext,
    required String companyId,
    String? activeDeviceId,
  }) async {
    if (actorContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }

    final devRows = await _db.customSelect(
      'SELECT * FROM registered_devices WHERE company_id = ? ORDER BY updated_at DESC;',
      variables: [Variable.withString(companyId)],
    ).get();
    final devices = devRows.map(_mapDeviceRow).toList();

    RegisteredDeviceEntity? activeDevice;
    if (activeDeviceId != null) {
      for (final d in devices) {
        if (d.deviceId == activeDeviceId) {
          activeDevice = d;
          break;
        }
      }
    }
    activeDevice ??= devices.isNotEmpty ? devices.first : null;

    Future<int> countByStatus(String status) async {
      final r = await _db.customSelect(
        'SELECT COUNT(*) AS cnt FROM sync_outbox_operations WHERE company_id = ? AND status = ?;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(status),
        ],
      ).getSingle();
      return r.read<int>('cnt');
    }

    final pendingCount = await countByStatus('PENDING');
    final retryCount = await countByStatus('RETRY_SCHEDULED');
    final inFlightCount = await countByStatus('IN_FLIGHT');
    final ackedCount = await countByStatus('ACKED');
    final rejectedCount = await countByStatus('REJECTED_PERMANENT');

    final recentRows = await _db.customSelect(
      '''
      SELECT * FROM sync_outbox_operations
      WHERE company_id = ?
      ORDER BY client_created_at_ms DESC
      LIMIT 30;
      ''',
      variables: [Variable.withString(companyId)],
    ).get();

    final conflictRows = await _db.customSelect(
      '''
      SELECT * FROM sync_conflicts_local
      WHERE company_id = ? AND status = 'OPEN'
      ORDER BY detected_at_ms DESC;
      ''',
      variables: [Variable.withString(companyId)],
    ).get();
    final openConflicts = conflictRows.map(_mapConflictRow).toList();

    return Right(
      SyncDiagnosticsSummary(
        companyId: companyId,
        activeDevice: activeDevice,
        registeredDevices: devices,
        pendingOutboxCount: pendingCount,
        retryScheduledCount: retryCount,
        inFlightCount: inFlightCount,
        ackedOutboxCount: ackedCount,
        openConflictsCount: openConflicts.length,
        rejectedPermanentCount: rejectedCount,
        lastPullSequenceWatermark: activeDevice?.lastPullSequence ?? 0,
        lastSuccessfulSyncAtMs: activeDevice?.lastSyncAtMs,
        recentOutboxOperations: recentRows.map(_mapOutboxRow).toList(),
        openConflicts: openConflicts,
      ),
    );
  }
}
