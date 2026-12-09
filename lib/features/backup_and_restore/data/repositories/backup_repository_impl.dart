import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:fpdart/fpdart.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart' as sql;

import 'package:rawaj/core/config/app_constants.dart';
import 'package:rawaj/core/database/app_database.dart';
import 'package:rawaj/core/error/failures.dart';
import 'package:rawaj/core/security/permission_guard.dart';
import 'package:rawaj/core/utils/id_generator.dart';
import 'package:rawaj/features/backup_and_restore/domain/entities/backup_entities.dart';
import 'package:rawaj/features/backup_and_restore/domain/repositories/i_backup_repository.dart';
import 'package:rawaj/features/backup_and_restore/domain/services/backup_crypto_service.dart';
import 'package:rawaj/features/backup_and_restore/domain/services/i_google_drive_backup_client.dart';

class BackupRepositoryImpl implements IBackupRepository {
  static const List<String> _requiredCoreTables = [
    'companies',
    'branches',
    'warehouses',
    'roles',
    'users',
    'units_of_measure',
    'products',
    'product_variants',
    'stock_balances',
    'stock_movements',
    'sales_invoices',
    'sales_invoice_lines',
    'purchase_invoices',
    'cash_shifts',
    'cash_movements',
  ];

  /// Ordered list of all business tables for deterministic transactional restoration.
  static const List<String> _restorableTablesOrder = [
    'app_settings',
    'companies',
    'branches',
    'warehouses',
    'roles',
    'role_permissions',
    'users',
    'user_branch_assignments',
    'audit_logs',
    'categories',
    'units_of_measure',
    'products',
    'product_variants',
    'product_barcodes',
    'stock_balances',
    'stock_movements',
    'stocktaking_sessions',
    'stocktaking_lines',
    'stock_transfers',
    'stock_transfer_items',
    'branch_invoice_sequences',
    'customers',
    'sales_invoices',
    'sales_invoice_lines',
    'cash_shifts',
    'expense_categories',
    'cash_expenses',
    'cash_movements',
    'customer_receipts',
    'customer_ledger_entries',
    'employees',
    'employee_attendance',
    'employee_financial_transactions',
    'suppliers',
    'branch_suppliers',
    'branch_credit_settings',
    'customer_branch_credit_limits',
    'shift_notes',
    'shift_note_audit_logs',
    'purchase_invoices',
    'purchase_invoice_lines',
    'supplier_payments',
    'shipping_companies',
    'delivery_orders',
    'delivery_order_lines',
    'dining_tables',
    'product_recipes',
    'product_recipe_ingredients',
    'restaurant_orders',
    'restaurant_order_items',
    'restaurant_order_item_modifiers',
    'restaurant_bill_splits',
    'kitchen_waste_records',
    'backup_records',
    'registered_devices',
    'sync_outbox_operations',
    'sync_inbox_applied_events',
    'sync_conflicts_local',
  ];

  static const List<String> _immutabilityTriggersToSuspendDuringRestore = [
    'trg_prevent_stock_movements_delete',
    'trg_prevent_stock_movements_update',
    'trg_prevent_sales_invoices_delete',
    'trg_prevent_sales_invoice_lines_delete',
    'trg_prevent_cash_shifts_delete',
    'trg_prevent_closed_shift_tamper',
    'trg_prevent_cash_expenses_delete',
    'trg_prevent_cash_expenses_tamper',
    'trg_prevent_cash_movements_delete',
    'trg_prevent_cash_movements_update',
    'trg_prevent_customer_receipts_delete',
    'trg_prevent_customer_receipts_tamper',
    'trg_prevent_customer_ledger_delete',
    'trg_prevent_customer_ledger_update',
    'trg_prevent_employee_fin_tx_delete',
    'trg_prevent_employee_fin_tx_tamper',
    'trg_prevent_received_purchase_delete',
    'trg_prevent_received_purchase_tamper',
    'trg_prevent_received_purchase_financial_tamper',
    'trg_prevent_purchase_lines_delete',
    'trg_prevent_purchase_lines_update',
    'trg_prevent_purchase_invoice_lines_delete',
    'trg_prevent_purchase_invoice_lines_tamper',
    'trg_prevent_supplier_payments_delete',
    'trg_prevent_supplier_payments_update',
    'trg_prevent_restaurant_orders_delete',
    'trg_prevent_restaurant_order_items_delete',
    'trg_prevent_restaurant_bill_splits_delete',
    'trg_prevent_kitchen_waste_delete',
    'trg_prevent_shift_note_audit_delete',
    'trg_prevent_shift_note_audit_update',
  ];

  final AppDatabase _db;
  final BackupCryptoService _crypto;
  final IGoogleDriveBackupClient? _driveClient;
  final String? _defaultBackupDirectoryOverride;

  const BackupRepositoryImpl(
    this._db, {
    BackupCryptoService crypto = const BackupCryptoService(),
    IGoogleDriveBackupClient? driveClient,
    String? defaultBackupDirectoryOverride,
  })  : _crypto = crypto,
        _driveClient = driveClient,
        _defaultBackupDirectoryOverride = defaultBackupDirectoryOverride;

  @override
  DisasterRecoveryDocumentation getRecoveryDocumentation() {
    return const DisasterRecoveryDocumentation();
  }

  Either<Failure, Unit> _checkBackupPermission(
    AccessContext accessContext,
    String companyId,
  ) {
    return AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: companyId,
      requiredPermission: PermissionKeys.backupManage,
    );
  }

  Future<Directory> _resolveBackupDirectory(String? customDirPath) async {
    if (customDirPath != null && customDirPath.trim().isNotEmpty) {
      final dir = Directory(customDirPath.trim());
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      return dir;
    }
    final defaultOverride = _defaultBackupDirectoryOverride;
    if (defaultOverride != null && defaultOverride.trim().isNotEmpty) {
      final dir = Directory(defaultOverride.trim());
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      return dir;
    }
    Directory supportDir;
    try {
      supportDir = await getApplicationSupportDirectory();
    } catch (_) {
      final fallbackBase = Platform.environment['LOCALAPPDATA'] ??
          Platform.environment['APPDATA'] ??
          Platform.environment['USERPROFILE'] ??
          Directory.current.path;
      supportDir = Directory(p.join(fallbackBase, 'RAWAJ'));
    }
    final dir = Directory(p.join(supportDir.path, 'BizFlow', 'backups'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  String _retentionSettingKey(String companyId) =>
      'backup_retention_max_count_$companyId';

  Future<void> _recordAuditLog({
    required String companyId,
    required String actorUserId,
    required String action,
    required String entityType,
    required String entityId,
    required Map<String, Object?> details,
  }) async {
    await _db.customStatement(
      '''
      INSERT INTO audit_logs (
        id, company_id, branch_id, actor_user_id, action_key, entity_type, entity_id, details_json, created_at
      ) VALUES (?, ?, NULL, ?, ?, ?, ?, ?, ?);
      ''',
      [
        IdGenerator.newUuidV7(),
        companyId,
        actorUserId,
        action,
        entityType,
        entityId,
        jsonEncode(details),
        DateTime.now().millisecondsSinceEpoch,
      ],
    );
  }

  Future<void> _insertBackupRecordRow(BackupRecordEntity record) async {
    await _db.customStatement(
      '''
      INSERT OR REPLACE INTO backup_records (
        id, company_id, backup_number, file_name, local_file_path,
        storage_target, status, is_encrypted, encryption_algorithm,
        sha256_checksum, plaintext_sha256_checksum, file_size_bytes,
        schema_version, drive_file_id, drive_folder_name, drive_uploaded_at,
        integrity_verified, is_pre_restore_safety_backup, error_message,
        notes, created_by_user_id, created_at, updated_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
      ''',
      [
        record.id,
        record.companyId,
        record.backupNumber,
        record.fileName,
        record.localFilePath,
        record.storageTarget.code,
        record.status.code,
        record.isEncrypted ? 1 : 0,
        record.encryptionAlgorithm,
        record.sha256Checksum,
        record.plaintextSha256Checksum,
        record.fileSizeBytes,
        record.schemaVersion,
        record.driveFileId,
        record.driveFolderName,
        record.driveUploadedAtEpochMs,
        record.integrityVerified ? 1 : 0,
        record.isPreRestoreSafetyBackup ? 1 : 0,
        record.errorMessage,
        record.notes,
        record.createdByUserId,
        record.createdAtEpochMs,
        record.updatedAtEpochMs,
      ],
    );
  }

  BackupRecordEntity _mapRowToBackupRecord(QueryRow row) {
    return BackupRecordEntity(
      id: row.read<String>('id'),
      companyId: row.read<String>('company_id'),
      backupNumber: row.read<String>('backup_number'),
      fileName: row.read<String>('file_name'),
      localFilePath: row.read<String>('local_file_path'),
      storageTarget: BackupStorageTarget.fromCode(
        row.read<String>('storage_target'),
      ),
      status: BackupStatus.fromCode(row.read<String>('status')),
      isEncrypted: row.read<int>('is_encrypted') == 1,
      encryptionAlgorithm: row.readNullable<String>('encryption_algorithm'),
      sha256Checksum: row.read<String>('sha256_checksum'),
      plaintextSha256Checksum: row.read<String>('plaintext_sha256_checksum'),
      fileSizeBytes: row.read<int>('file_size_bytes'),
      schemaVersion: row.read<int>('schema_version'),
      driveFileId: row.readNullable<String>('drive_file_id'),
      driveFolderName: row.readNullable<String>('drive_folder_name'),
      driveUploadedAtEpochMs: row.readNullable<int>('drive_uploaded_at'),
      integrityVerified: row.read<int>('integrity_verified') == 1,
      isPreRestoreSafetyBackup:
          row.read<int>('is_pre_restore_safety_backup') == 1,
      errorMessage: row.readNullable<String>('error_message'),
      notes: row.readNullable<String>('notes'),
      createdByUserId: row.read<String>('created_by_user_id'),
      createdAtEpochMs: row.read<int>('created_at'),
      updatedAtEpochMs: row.read<int>('updated_at'),
    );
  }

  /// Internal helper that runs `PRAGMA integrity_check`, `PRAGMA foreign_key_check`,
  /// and required table checks on an unencrypted SQLite file on disk.
  Future<BackupValidationReport> _inspectPlaintextSqliteFile({
    required File sqliteFile,
    required bool wasEncrypted,
    required String outerFileSha256,
    required int outerFileSizeBytes,
  }) async {
    final plaintextBytes = await sqliteFile.readAsBytes();
    if (!_crypto.hasValidSqlite3Header(plaintextBytes)) {
      return BackupValidationReport(
        isValid: false,
        isEncrypted: wasEncrypted,
        sqliteIntegrityOk: false,
        foreignKeyCheckOk: false,
        requiredTablesPresent: false,
        detectedSchemaVersion: 0,
        fileSha256Checksum: outerFileSha256,
        fileSizeBytes: outerFileSizeBytes,
        failureCode: 'ERR_INVALID_SQLITE_HEADER',
        failureReasonAr:
            'الملف لا يمتلك ترويسة قاعدة بيانات SQLite 3 صالحة (تالف أو بصيغة غير مدعومة).',
      );
    }

    final plaintextSha256 = await _crypto.computeSha256Hex(plaintextBytes);
    sql.Database? rawDb;
    try {
      rawDb = sql.sqlite3.open(
        sqliteFile.path,
        mode: sql.OpenMode.readOnly,
      );

      // 1. PRAGMA integrity_check
      final integrityRes = rawDb.select('PRAGMA integrity_check;');
      final integrityOk = integrityRes.isNotEmpty &&
          integrityRes.length == 1 &&
          (integrityRes.first.values.first?.toString().toLowerCase() == 'ok');

      if (!integrityOk) {
        return BackupValidationReport(
          isValid: false,
          isEncrypted: wasEncrypted,
          sqliteIntegrityOk: false,
          foreignKeyCheckOk: false,
          requiredTablesPresent: false,
          detectedSchemaVersion: 0,
          fileSha256Checksum: outerFileSha256,
          plaintextSha256Checksum: plaintextSha256,
          fileSizeBytes: outerFileSizeBytes,
          failureCode: 'ERR_SQLITE_INTEGRITY_CHECK_FAILED',
          failureReasonAr:
              'فشل فحص سلامة صفحات SQLite (PRAGMA integrity_check).',
        );
      }

      // 2. PRAGMA foreign_key_check
      final fkRes = rawDb.select('PRAGMA foreign_key_check;');
      final fkOk = fkRes.isEmpty;
      if (!fkOk) {
        return BackupValidationReport(
          isValid: false,
          isEncrypted: wasEncrypted,
          sqliteIntegrityOk: true,
          foreignKeyCheckOk: false,
          requiredTablesPresent: false,
          detectedSchemaVersion: 0,
          fileSha256Checksum: outerFileSha256,
          plaintextSha256Checksum: plaintextSha256,
          fileSizeBytes: outerFileSizeBytes,
          failureCode: 'ERR_SQLITE_FOREIGN_KEY_VIOLATION',
          failureReasonAr:
              'تحتوي النسخة الاحتياطية على تعارضات في المفاتيح المرجعية (PRAGMA foreign_key_check).',
        );
      }

      // 3. Check required tables exist
      final masterRows = rawDb.select(
        "SELECT name FROM sqlite_master WHERE type = 'table';",
      );
      final existingTables =
          masterRows.map((r) => r['name'] as String).toSet();

      final missingTables = _requiredCoreTables
          .where((t) => !existingTables.contains(t))
          .toList();
      if (missingTables.isNotEmpty) {
        return BackupValidationReport(
          isValid: false,
          isEncrypted: wasEncrypted,
          sqliteIntegrityOk: true,
          foreignKeyCheckOk: true,
          requiredTablesPresent: false,
          detectedSchemaVersion: 0,
          fileSha256Checksum: outerFileSha256,
          plaintextSha256Checksum: plaintextSha256,
          fileSizeBytes: outerFileSizeBytes,
          failureCode: 'ERR_MISSING_REQUIRED_TABLES',
          failureReasonAr:
              'النسخة الاحتياطية تفتقد جداول أساسية مطلوبة: ${missingTables.join(", ")}',
        );
      }

      // 4. Read schema version & row counts
      final uvRes = rawDb.select('PRAGMA user_version;');
      final userVersion = uvRes.isNotEmpty
          ? ((uvRes.first.values.first as int?) ?? AppConstants.schemaVersion)
          : AppConstants.schemaVersion;

      final counts = <String, int>{};
      for (final table in const [
        'companies',
        'branches',
        'warehouses',
        'users',
        'products',
        'sales_invoices',
        'purchase_invoices',
        'cash_shifts',
      ]) {
        if (existingTables.contains(table)) {
          final cRow = rawDb.select('SELECT COUNT(*) AS cnt FROM $table;');
          counts[table] = (cRow.first['cnt'] as int?) ?? 0;
        }
      }

      return BackupValidationReport(
        isValid: true,
        isEncrypted: wasEncrypted,
        sqliteIntegrityOk: true,
        foreignKeyCheckOk: true,
        requiredTablesPresent: true,
        detectedSchemaVersion:
            userVersion > 0 ? userVersion : AppConstants.schemaVersion,
        fileSha256Checksum: outerFileSha256,
        plaintextSha256Checksum: plaintextSha256,
        fileSizeBytes: outerFileSizeBytes,
        tableRowCounts: counts,
      );
    } catch (e) {
      return BackupValidationReport(
        isValid: false,
        isEncrypted: wasEncrypted,
        sqliteIntegrityOk: false,
        foreignKeyCheckOk: false,
        requiredTablesPresent: false,
        detectedSchemaVersion: 0,
        fileSha256Checksum: outerFileSha256,
        plaintextSha256Checksum: plaintextSha256,
        fileSizeBytes: outerFileSizeBytes,
        failureCode: 'ERR_SQLITE_OPEN_OR_CORRUPT',
        failureReasonAr: 'ملف قاعدة البيانات تالف ولا يمكن قراءته: $e',
      );
    } finally {
      rawDb?.dispose();
    }
  }

  /// Internal helper to create a consistent SQLite snapshot using `VACUUM INTO`.
  Future<Either<Failure, BackupRecordEntity>> _createConsistentBackupInternal({
    required AccessContext accessContext,
    required CreateBackupInput input,
    required bool isPreRestoreSafetyBackup,
    void Function(BackupOperationProgress progress)? onProgress,
  }) async {
    final backupDir = await _resolveBackupDirectory(
      input.customOutputDirectoryPath,
    );
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final backupId = IdGenerator.newUuidV7();
    final shortId = backupId.substring(0, 8).toUpperCase();
    final prefix = isPreRestoreSafetyBackup ? 'SAFETY-BKP' : 'BKP';
    final backupNumber = '$prefix-$nowMs-$shortId';

    final stagingSnapshotFile = File(
      p.join(backupDir.path, '.staging_${backupId}_snapshot.sqlite'),
    );
    if (await stagingSnapshotFile.exists()) {
      await stagingSnapshotFile.delete();
    }

    try {
      onProgress?.call(
        const BackupOperationProgress(
          stageCode: 'SQLITE_VACUUM_INTO',
          stageDescriptionAr:
              'جاري إنشاء لقطة متسقة لقاعدة البيانات عبر (SQLite VACUUM INTO)...',
          bytesTransferred: 10,
          totalBytes: 100,
        ),
      );

      // 1. Execute consistent SQLite snapshot via VACUUM INTO (never raw file copy)
      await _db.customStatement(
        'VACUUM INTO ?;',
        [stagingSnapshotFile.path],
      );

      if (!await stagingSnapshotFile.exists()) {
        return const Left(
          DatabaseFailure(
            code: 'ERR_VACUUM_INTO_NO_OUTPUT',
            messageAr: 'تعذر إنشاء ملف اللقطة المتسقة لقاعدة البيانات.',
            messageEn: 'VACUUM INTO did not produce a snapshot file.',
          ),
        );
      }

      final plaintextBytes = await stagingSnapshotFile.readAsBytes();
      final plaintextSha256 = await _crypto.computeSha256Hex(plaintextBytes);

      onProgress?.call(
        const BackupOperationProgress(
          stageCode: 'VERIFYING_SNAPSHOT_INTEGRITY',
          stageDescriptionAr:
              'جاري التحقق من سلامة النسخة الاحتياطية (PRAGMA integrity_check)...',
          bytesTransferred: 40,
          totalBytes: 100,
        ),
      );

      // 2. Verify snapshot integrity before finalizing or encrypting
      final snapshotValidation = await _inspectPlaintextSqliteFile(
        sqliteFile: stagingSnapshotFile,
        wasEncrypted: false,
        outerFileSha256: plaintextSha256,
        outerFileSizeBytes: plaintextBytes.length,
      );

      if (!snapshotValidation.isValid) {
        return Left(
          DatabaseFailure(
            code: snapshotValidation.failureCode ?? 'ERR_SNAPSHOT_INVALID',
            messageAr: snapshotValidation.failureReasonAr ??
                'فشل التحقق من سلامة اللقطة الاحتياطية.',
            messageEn: 'Generated backup snapshot failed integrity verification.',
          ),
        );
      }

      // 3. Optionally encrypt with AES-256-GCM (never storing key/passphrase)
      final bool isEncrypted = input.shouldEncrypt;
      final baseFileName = isPreRestoreSafetyBackup
          ? 'rawaj_pre_restore_safety_${nowMs}_$shortId'
          : 'rawaj_backup_${nowMs}_$shortId';
      final finalFileName =
          isEncrypted ? '$baseFileName.sqlite.enc' : '$baseFileName.sqlite';
      final finalBackupFile = File(p.join(backupDir.path, finalFileName));

      late final String finalSha256;
      late final int finalSizeBytes;

      if (isEncrypted) {
        onProgress?.call(
          const BackupOperationProgress(
            stageCode: 'ENCRYPTING_AES_256_GCM',
            stageDescriptionAr:
                'جاري تشفير النسخة الاحتياطية بخوارزمية AES-256-GCM...',
            bytesTransferred: 65,
            totalBytes: 100,
          ),
        );

        final encRes = await _crypto.encryptSqliteBackup(
          plaintextSqliteBytes: Uint8List.fromList(plaintextBytes),
          passphrase: input.encryptionPassphrase!,
          companyId: input.companyId,
          schemaVersion: AppConstants.schemaVersion,
        );
        if (encRes.isLeft()) {
          return Left(encRes.getLeft().toNullable()!);
        }

        final encryptedBytes = encRes.getRight().toNullable()!;
        await finalBackupFile.writeAsBytes(encryptedBytes, flush: true);
        await stagingSnapshotFile.delete();

        finalSha256 = await _crypto.computeSha256Hex(encryptedBytes);
        finalSizeBytes = encryptedBytes.length;
      } else {
        await stagingSnapshotFile.rename(finalBackupFile.path);
        finalSha256 = plaintextSha256;
        finalSizeBytes = plaintextBytes.length;
      }

      // 4. Optional Google Drive Upload & Verification
      String? driveFileId;
      String? driveFolderName;
      int? driveUploadedAt;
      var storageTarget = BackupStorageTarget.local;
      var status = BackupStatus.completed;

      if (input.uploadToGoogleDrive) {
        final driveClient = _driveClient;
        if (driveClient == null) {
          return const Left(
            AuthenticationFailure(
              code: 'ERR_DRIVE_CLIENT_NOT_CONFIGURED',
              messageAr:
                  'خدمة Google Drive غير مهيأة؛ يرجى ربط حساب Google Drive أولاً.',
              messageEn: 'Google Drive client is not configured.',
            ),
          );
        }

        final uploadRes = await driveClient.uploadBackupFile(
          localBackupFile: finalBackupFile,
          remoteFileName: finalFileName,
          companyId: input.companyId,
          sha256Checksum: finalSha256,
          isEncrypted: isEncrypted,
          onProgress: onProgress,
        );

        if (uploadRes.isLeft()) {
          final failure = uploadRes.getLeft().toNullable()!;
          // Record the failed cloud upload attempt in backup_records while keeping the valid local file
          final failedRecord = BackupRecordEntity(
            id: backupId,
            companyId: input.companyId,
            backupNumber: backupNumber,
            fileName: finalFileName,
            localFilePath: finalBackupFile.path,
            storageTarget: BackupStorageTarget.local,
            status: BackupStatus.failed,
            isEncrypted: isEncrypted,
            encryptionAlgorithm:
                isEncrypted ? BackupCryptoService.algorithmLabel : null,
            sha256Checksum: finalSha256,
            plaintextSha256Checksum: plaintextSha256,
            fileSizeBytes: finalSizeBytes,
            schemaVersion: AppConstants.schemaVersion,
            integrityVerified: true,
            isPreRestoreSafetyBackup: isPreRestoreSafetyBackup,
            errorMessage: failure.messageAr,
            notes: input.notes,
            createdByUserId: accessContext.actorUserId,
            createdAtEpochMs: nowMs,
            updatedAtEpochMs: nowMs,
          );
          await _insertBackupRecordRow(failedRecord);
          return Left(failure);
        }

        final remoteMeta = uploadRes.getRight().toNullable()!;
        driveFileId = remoteMeta.driveFileId;
        driveFolderName = GoogleapisDriveBackupClientImpl.backupFolderName;
        driveUploadedAt = DateTime.now().millisecondsSinceEpoch;
        storageTarget = BackupStorageTarget.localAndGoogleDrive;
        status = BackupStatus.uploadedVerified;
      }

      final record = BackupRecordEntity(
        id: backupId,
        companyId: input.companyId,
        backupNumber: backupNumber,
        fileName: finalFileName,
        localFilePath: finalBackupFile.path,
        storageTarget: storageTarget,
        status: status,
        isEncrypted: isEncrypted,
        encryptionAlgorithm:
            isEncrypted ? BackupCryptoService.algorithmLabel : null,
        sha256Checksum: finalSha256,
        plaintextSha256Checksum: plaintextSha256,
        fileSizeBytes: finalSizeBytes,
        schemaVersion: AppConstants.schemaVersion,
        driveFileId: driveFileId,
        driveFolderName: driveFolderName,
        driveUploadedAtEpochMs: driveUploadedAt,
        integrityVerified: true,
        isPreRestoreSafetyBackup: isPreRestoreSafetyBackup,
        notes: input.notes,
        createdByUserId: accessContext.actorUserId,
        createdAtEpochMs: nowMs,
        updatedAtEpochMs: nowMs,
      );

      await _insertBackupRecordRow(record);
      await _recordAuditLog(
        companyId: input.companyId,
        actorUserId: accessContext.actorUserId,
        action: isPreRestoreSafetyBackup
            ? 'PRE_RESTORE_SAFETY_BACKUP_CREATED'
            : (input.uploadToGoogleDrive
                ? 'BACKUP_CREATED_AND_UPLOADED_DRIVE'
                : 'BACKUP_CREATED_LOCAL'),
        entityType: 'BACKUP_RECORD',
        entityId: record.id,
        details: {
          'backupNumber': record.backupNumber,
          'fileName': record.fileName,
          'isEncrypted': record.isEncrypted,
          'sha256': record.sha256Checksum,
          'fileSizeBytes': record.fileSizeBytes,
          'driveFileId': record.driveFileId,
        },
      );

      onProgress?.call(
        const BackupOperationProgress(
          stageCode: 'BACKUP_COMPLETED',
          stageDescriptionAr:
              'اكتمل إنشاء النسخة الاحتياطية والتحقق من سلامتها بنجاح.',
          bytesTransferred: 100,
          totalBytes: 100,
        ),
      );

      return Right(record);
    } catch (e) {
      if (await stagingSnapshotFile.exists()) {
        await stagingSnapshotFile.delete();
      }
      return Left(
        DatabaseFailure(
          code: 'ERR_CREATE_BACKUP_FAILED',
          messageAr: 'تعذر إنشاء النسخة الاحتياطية: $e',
          messageEn: 'Failed to create database backup: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, BackupRecordEntity>> createBackup({
    required AccessContext accessContext,
    required CreateBackupInput input,
    void Function(BackupOperationProgress progress)? onProgress,
  }) async {
    final permCheck = _checkBackupPermission(accessContext, input.companyId);
    if (permCheck.isLeft()) {
      return Left(permCheck.getLeft().toNullable()!);
    }

    final result = await _createConsistentBackupInternal(
      accessContext: accessContext,
      input: input,
      isPreRestoreSafetyBackup: false,
      onProgress: onProgress,
    );

    if (result.isRight()) {
      await applyRetentionPolicy(
        accessContext: accessContext,
        companyId: input.companyId,
      );
    }

    return result;
  }

  @override
  Future<Either<Failure, BackupValidationReport>> validateBackupFile({
    required AccessContext accessContext,
    required String companyId,
    required String backupFilePath,
    String? decryptionPassphrase,
  }) async {
    final permCheck = _checkBackupPermission(accessContext, companyId);
    if (permCheck.isLeft()) {
      return Left(permCheck.getLeft().toNullable()!);
    }

    final file = File(backupFilePath);
    if (!await file.exists()) {
      return const Left(
        ValidationFailure(
          code: 'ERR_BACKUP_FILE_NOT_FOUND',
          messageAr: 'ملف النسخة الاحتياطية المطلوب فحصه غير موجود.',
          messageEn: 'Backup file does not exist at the specified path.',
        ),
      );
    }

    final rawBytes = await file.readAsBytes();
    if (rawBytes.isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_BACKUP_FILE_EMPTY',
          messageAr: 'ملف النسخة الاحتياطية فارغ تماماً وتالف.',
          messageEn: 'Backup file is empty and corrupt.',
        ),
      );
    }

    final outerSha256 = await _crypto.computeSha256Hex(rawBytes);
    final isEncrypted = _crypto.isEncryptedBackupBytes(rawBytes);

    if (isEncrypted) {
      final decRes = await _crypto.decryptSqliteBackup(
        encryptedEnvelopeBytes: Uint8List.fromList(rawBytes),
        passphrase: decryptionPassphrase,
      );
      if (decRes.isLeft()) {
        return Left(decRes.getLeft().toNullable()!);
      }

      final decryptedBytes = decRes.getRight().toNullable()!;
      final tempFile = File(
        p.join(
          file.parent.path,
          '.tmp_validate_${IdGenerator.newUuidV7()}.sqlite',
        ),
      );
      try {
        await tempFile.writeAsBytes(decryptedBytes, flush: true);
        final report = await _inspectPlaintextSqliteFile(
          sqliteFile: tempFile,
          wasEncrypted: true,
          outerFileSha256: outerSha256,
          outerFileSizeBytes: rawBytes.length,
        );
        return Right(report);
      } finally {
        if (await tempFile.exists()) {
          await tempFile.delete();
        }
      }
    } else {
      final report = await _inspectPlaintextSqliteFile(
        sqliteFile: file,
        wasEncrypted: false,
        outerFileSha256: outerSha256,
        outerFileSizeBytes: rawBytes.length,
      );
      return Right(report);
    }
  }

  @override
  Future<Either<Failure, RestoreExecutionResult>> restoreFromBackup({
    required AccessContext accessContext,
    required RestoreBackupInput input,
    void Function(BackupOperationProgress progress)? onProgress,
    void Function()? onSimulatedInterruptionBeforeCommit,
  }) async {
    final permCheck = _checkBackupPermission(accessContext, input.companyId);
    if (permCheck.isLeft()) {
      return Left(permCheck.getLeft().toNullable()!);
    }

    // 1. Require explicit destructive confirmation phrase
    if (!input.hasValidConfirmation) {
      return const Left(
        ValidationFailure(
          code: 'ERR_RESTORE_CONFIRMATION_REQUIRED',
          messageAr:
              'يجب تأكيد عملية الاستعادة كتابياً بكتابة (${RestoreBackupInput.requiredConfirmationPhraseAr}) أو (${RestoreBackupInput.requiredConfirmationPhraseEn}) والموافقة على التحذير قبل استبدال البيانات الحالية.',
          messageEn:
              'Explicit confirmation phrase (RESTORE-CONFIRM) is required before destructive restore.',
        ),
      );
    }

    // 2. Validate (and decrypt if encrypted) BEFORE touching active database
    onProgress?.call(
      const BackupOperationProgress(
        stageCode: 'VALIDATING_BACKUP_BEFORE_RESTORE',
        stageDescriptionAr:
            'جاري التحقق من سلامة النسخة الاحتياطية قبل المساس بالبيانات النشطة...',
        bytesTransferred: 15,
        totalBytes: 100,
      ),
    );

    final validationRes = await validateBackupFile(
      accessContext: accessContext,
      companyId: input.companyId,
      backupFilePath: input.backupFilePath,
      decryptionPassphrase: input.decryptionPassphrase,
    );
    if (validationRes.isLeft()) {
      return Left(validationRes.getLeft().toNullable()!);
    }

    final validationReport = validationRes.getRight().toNullable()!;
    if (!validationReport.isValid) {
      return Left(
        ValidationFailure(
          code: validationReport.failureCode ?? 'ERR_CORRUPT_BACKUP',
          messageAr: validationReport.failureReasonAr ??
              'ملف النسخة الاحتياطية غير صالح أو تالف؛ تم إلغاء الاستعادة للحفاظ على البيانات الحالية.',
          messageEn:
              'Backup file failed integrity validation; restore aborted safely.',
        ),
      );
    }

    // 3. Create Pre-Restore Safety Backup of current active database
    onProgress?.call(
      const BackupOperationProgress(
        stageCode: 'CREATING_PRE_RESTORE_SAFETY_BACKUP',
        stageDescriptionAr:
            'جاري إنشاء نسخة أمان احتياطية تلقائية للبيانات الحالية قبل الاستعادة...',
        bytesTransferred: 40,
        totalBytes: 100,
      ),
    );

    final safetyRes = await _createConsistentBackupInternal(
      accessContext: accessContext,
      input: CreateBackupInput(
        companyId: input.companyId,
        customOutputDirectoryPath: input.safetyBackupDirectoryPath ??
            File(input.backupFilePath).parent.path,
        notes: 'نسخة أمان تلقائية قبل استعادة ${p.basename(input.backupFilePath)}',
      ),
      isPreRestoreSafetyBackup: true,
    );
    if (safetyRes.isLeft()) {
      return Left(safetyRes.getLeft().toNullable()!);
    }
    final safetyBackupRecord = safetyRes.getRight().toNullable()!;

    // 4. Prepare plaintext staging SQLite file for ATTACH DATABASE
    final sourceFile = File(input.backupFilePath);
    final rawSourceBytes = await sourceFile.readAsBytes();
    File? tempDecryptedStagingFile;
    late final String attachSqlitePath;

    try {
      if (_crypto.isEncryptedBackupBytes(rawSourceBytes)) {
        final decRes = await _crypto.decryptSqliteBackup(
          encryptedEnvelopeBytes: Uint8List.fromList(rawSourceBytes),
          passphrase: input.decryptionPassphrase,
        );
        if (decRes.isLeft()) {
          return Left(decRes.getLeft().toNullable()!);
        }
        tempDecryptedStagingFile = File(
          p.join(
            sourceFile.parent.path,
            '.staging_restore_${IdGenerator.newUuidV7()}.sqlite',
          ),
        );
        await tempDecryptedStagingFile.writeAsBytes(
          decRes.getRight().toNullable()!,
          flush: true,
        );
        attachSqlitePath = tempDecryptedStagingFile.path;
      } else {
        attachSqlitePath = sourceFile.path;
      }

      onProgress?.call(
        const BackupOperationProgress(
          stageCode: 'EXECUTING_ATOMIC_RESTORE',
          stageDescriptionAr:
              'جاري استعادة الجداول داخل معاملة ذرية محمية (Atomic Transaction)...',
          bytesTransferred: 75,
          totalBytes: 100,
        ),
      );

      // 5. Attach source database and perform atomic transactional replacement
      await _db.customStatement(
        'ATTACH DATABASE ? AS restore_src;',
        [attachSqlitePath],
      );

      int restoredTablesCount = 0;
      try {
        await _db.transaction(() async {
          await _db.customStatement('PRAGMA defer_foreign_keys = ON;');

          // Temporarily drop immutability triggers inside the transaction
          for (final trg in _immutabilityTriggersToSuspendDuringRestore) {
            await _db.customStatement('DROP TRIGGER IF EXISTS main.$trg;');
          }

          // Discover tables present in main and restore_src
          final mainTablesRows = await _db.customSelect(
            "SELECT name FROM main.sqlite_master WHERE type = 'table';",
          ).get();
          final mainTables =
              mainTablesRows.map((r) => r.read<String>('name')).toSet();

          final srcTablesRows = await _db.customSelect(
            "SELECT name FROM restore_src.sqlite_master WHERE type = 'table';",
          ).get();
          final srcTables =
              srcTablesRows.map((r) => r.read<String>('name')).toSet();

          // Clear main tables in reverse dependency order
          for (final table in _restorableTablesOrder.reversed) {
            if (!mainTables.contains(table)) continue;
            await _db.customStatement('DELETE FROM main.$table;');
          }

          // Copy data from restore_src into main in forward dependency order
          for (final table in _restorableTablesOrder) {
            if (!srcTables.contains(table)) continue;

            final mainColsRows = await _db
                .customSelect('PRAGMA main.table_info($table);')
                .get();
            final srcColsRows = await _db
                .customSelect('PRAGMA restore_src.table_info($table);')
                .get();

            final mainCols =
                mainColsRows.map((r) => r.read<String>('name')).toList();
            final srcColsSet =
                srcColsRows.map((r) => r.read<String>('name')).toSet();

            final commonCols =
                mainCols.where((c) => srcColsSet.contains(c)).toList();
            if (commonCols.isEmpty) continue;

            final colListSql = commonCols.join(', ');
            await _db.customStatement(
              'INSERT INTO main.$table ($colListSql) SELECT $colListSql FROM restore_src.$table;',
            );
            restoredTablesCount++;
          }

          // Re-create all triggers and schema objects inside the transaction
          await _db.customStatement('PRAGMA foreign_keys = ON;');

          // Allow test suite to simulate a power loss / crash right before commit
          if (onSimulatedInterruptionBeforeCommit != null) {
            onSimulatedInterruptionBeforeCommit();
          }
        });
      } finally {
        await _db.customStatement('DETACH DATABASE restore_src;');
      }

      // Ensure all immutability triggers are active and record the safety backup + audit log
      await _db.migration.beforeOpen?.call(
        const OpeningDetails(
          AppConstants.schemaVersion,
          AppConstants.schemaVersion,
        ),
      );
      await _insertBackupRecordRow(safetyBackupRecord);
      await _recordAuditLog(
        companyId: input.companyId,
        actorUserId: accessContext.actorUserId,
        action: 'DATABASE_RESTORED_FROM_BACKUP',
        entityType: 'BACKUP_RECORD',
        entityId: safetyBackupRecord.id,
        details: {
          'restoredFromFile': p.basename(input.backupFilePath),
          'preRestoreSafetyBackupId': safetyBackupRecord.id,
          'restoredTablesCount': restoredTablesCount,
          'fileSha256': validationReport.fileSha256Checksum,
        },
      );

      onProgress?.call(
        const BackupOperationProgress(
          stageCode: 'RESTORE_COMPLETED',
          stageDescriptionAr: 'تمت استعادة قاعدة البيانات والتحقق منها بنجاح.',
          bytesTransferred: 100,
          totalBytes: 100,
        ),
      );

      return Right(
        RestoreExecutionResult(
          restoredFromFilePath: input.backupFilePath,
          preRestoreSafetyBackup: safetyBackupRecord,
          validationReport: validationReport,
          restoredTablesCount: restoredTablesCount,
          completedAtEpochMs: DateTime.now().millisecondsSinceEpoch,
        ),
      );
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_RESTORE_INTERRUPTED_OR_FAILED',
          messageAr:
              'توقفت عملية الاستعادة وتم التراجع التلقائي (Rollback) للحفاظ على البيانات الحالية دون أي تلف: $e',
          messageEn:
              'Restore operation was interrupted or failed; transaction rolled back safely: $e',
        ),
      );
    } finally {
      if (tempDecryptedStagingFile != null &&
          await tempDecryptedStagingFile.exists()) {
        await tempDecryptedStagingFile.delete();
      }
    }
  }

  @override
  Future<Either<Failure, RestoreExecutionResult>> downloadAndRestoreFromDrive({
    required AccessContext accessContext,
    required String companyId,
    required String driveFileId,
    required String remoteFileName,
    String? decryptionPassphrase,
    required bool explicitDestructiveConfirmation,
    required String confirmationPhrase,
    String? downloadDirectoryPath,
    void Function(BackupOperationProgress progress)? onProgress,
  }) async {
    final permCheck = _checkBackupPermission(accessContext, companyId);
    if (permCheck.isLeft()) {
      return Left(permCheck.getLeft().toNullable()!);
    }

    final driveClient = _driveClient;
    if (driveClient == null) {
      return const Left(
        AuthenticationFailure(
          code: 'ERR_DRIVE_CLIENT_NOT_CONFIGURED',
          messageAr: 'خدمة Google Drive غير مهيأة.',
          messageEn: 'Google Drive client is not configured.',
        ),
      );
    }

    final downloadDir = await _resolveBackupDirectory(downloadDirectoryPath);
    final sanitizedName = p.basename(remoteFileName);
    final destFile = File(
      p.join(
        downloadDir.path,
        'drive_dl_${DateTime.now().millisecondsSinceEpoch}_$sanitizedName',
      ),
    );

    final dlRes = await driveClient.downloadBackupFile(
      driveFileId: driveFileId,
      destinationFile: destFile,
      onProgress: onProgress,
    );
    if (dlRes.isLeft()) {
      return Left(dlRes.getLeft().toNullable()!);
    }

    return restoreFromBackup(
      accessContext: accessContext,
      input: RestoreBackupInput(
        companyId: companyId,
        backupFilePath: destFile.path,
        decryptionPassphrase: decryptionPassphrase,
        explicitDestructiveConfirmation: explicitDestructiveConfirmation,
        confirmationPhrase: confirmationPhrase,
        safetyBackupDirectoryPath: downloadDir.path,
      ),
      onProgress: onProgress,
    );
  }

  @override
  Future<Either<Failure, List<BackupRecordEntity>>> getBackupHistory({
    required AccessContext accessContext,
    required String companyId,
  }) async {
    final permCheck = _checkBackupPermission(accessContext, companyId);
    if (permCheck.isLeft()) {
      return Left(permCheck.getLeft().toNullable()!);
    }

    try {
      final rows = await _db.customSelect(
        '''
        SELECT *
        FROM backup_records
        WHERE company_id = ?
        ORDER BY created_at DESC, id DESC;
        ''',
        variables: [Variable<String>(companyId)],
      ).get();

      return Right(rows.map(_mapRowToBackupRecord).toList());
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_FETCH_BACKUP_HISTORY_FAILED',
          messageAr: 'تعذر جلب سجل النسخ الاحتياطية: $e',
          messageEn: 'Failed to load backup history: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, BackupRetentionPolicy>> getRetentionPolicy({
    required AccessContext accessContext,
    required String companyId,
  }) async {
    final permCheck = _checkBackupPermission(accessContext, companyId);
    if (permCheck.isLeft()) {
      return Left(permCheck.getLeft().toNullable()!);
    }

    try {
      final rows = await _db.customSelect(
        'SELECT value FROM app_settings WHERE key = ? LIMIT 1;',
        variables: [Variable<String>(_retentionSettingKey(companyId))],
      ).get();

      if (rows.isEmpty) {
        return Right(BackupRetentionPolicy(companyId: companyId));
      }

      final parsed = int.tryParse(rows.first.read<String>('value')) ?? 10;
      return Right(
        BackupRetentionPolicy(
          companyId: companyId,
          maxRetainedLocalBackups: parsed < 1 ? 1 : parsed,
        ),
      );
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_GET_RETENTION_POLICY_FAILED',
          messageAr: 'تعذر قراءة سياسة الاحتفاظ بالنسخ الاحتياطية: $e',
          messageEn: 'Failed to read backup retention policy: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, BackupRetentionPolicy>> updateRetentionPolicy({
    required AccessContext accessContext,
    required BackupRetentionPolicy policy,
  }) async {
    final permCheck = _checkBackupPermission(accessContext, policy.companyId);
    if (permCheck.isLeft()) {
      return Left(permCheck.getLeft().toNullable()!);
    }

    if (policy.maxRetainedLocalBackups < 1) {
      return const Left(
        ValidationFailure(
          code: 'ERR_INVALID_RETENTION_COUNT',
          messageAr:
              'الحد الأدنى لعدد النسخ الاحتياطية المحتفظ بها محلياً هو نسخة واحدة على الأقل.',
          messageEn: 'Minimum retained local backups count must be at least 1.',
        ),
      );
    }

    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.customStatement(
        '''
        INSERT INTO app_settings (key, value, updated_at)
        VALUES (?, ?, ?)
        ON CONFLICT(key) DO UPDATE SET value = excluded.value, updated_at = excluded.updated_at;
        ''',
        [
          _retentionSettingKey(policy.companyId),
          policy.maxRetainedLocalBackups.toString(),
          now,
        ],
      );

      await _recordAuditLog(
        companyId: policy.companyId,
        actorUserId: accessContext.actorUserId,
        action: 'BACKUP_RETENTION_POLICY_UPDATED',
        entityType: 'APP_SETTINGS',
        entityId: _retentionSettingKey(policy.companyId),
        details: {
          'maxRetainedLocalBackups': policy.maxRetainedLocalBackups,
          'preservePreRestoreSafetyBackups':
              policy.preservePreRestoreSafetyBackups,
        },
      );

      await applyRetentionPolicy(
        accessContext: accessContext,
        companyId: policy.companyId,
      );

      return Right(policy);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_UPDATE_RETENTION_POLICY_FAILED',
          messageAr: 'تعذر تحديث سياسة الاحتفاظ بالنسخ الاحتياطية: $e',
          messageEn: 'Failed to update backup retention policy: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, RetentionExecutionResult>> applyRetentionPolicy({
    required AccessContext accessContext,
    required String companyId,
  }) async {
    final permCheck = _checkBackupPermission(accessContext, companyId);
    if (permCheck.isLeft()) {
      return Left(permCheck.getLeft().toNullable()!);
    }

    final policyRes = await getRetentionPolicy(
      accessContext: accessContext,
      companyId: companyId,
    );
    if (policyRes.isLeft()) {
      return Left(policyRes.getLeft().toNullable()!);
    }
    final policy = policyRes.getRight().toNullable()!;

    try {
      // Select active completed local backups (excluding pre-restore safety backups when configured)
      final safetyClause = policy.preservePreRestoreSafetyBackups
          ? ' AND is_pre_restore_safety_backup = 0 '
          : '';

      final rows = await _db.customSelect(
        '''
        SELECT *
        FROM backup_records
        WHERE company_id = ?
          AND status IN ('COMPLETED', 'UPLOADED_VERIFIED')
          $safetyClause
        ORDER BY created_at DESC, id DESC;
        ''',
        variables: [Variable<String>(companyId)],
      ).get();

      final records = rows.map(_mapRowToBackupRecord).toList();
      if (records.length <= policy.maxRetainedLocalBackups) {
        return Right(
          RetentionExecutionResult(
            evaluatedCount: records.length,
            prunedCount: 0,
            prunedBackupIds: const [],
          ),
        );
      }

      final toPrune = records.sublist(policy.maxRetainedLocalBackups);
      final prunedIds = <String>[];
      final now = DateTime.now().millisecondsSinceEpoch;

      for (final oldBackup in toPrune) {
        final localFile = File(oldBackup.localFilePath);
        if (await localFile.exists()) {
          await localFile.delete();
        }
        await _db.customStatement(
          '''
          UPDATE backup_records
          SET status = 'PRUNED_BY_RETENTION', updated_at = ?
          WHERE company_id = ? AND id = ?;
          ''',
          [now, companyId, oldBackup.id],
        );
        prunedIds.add(oldBackup.id);
      }

      return Right(
        RetentionExecutionResult(
          evaluatedCount: records.length,
          prunedCount: prunedIds.length,
          prunedBackupIds: prunedIds,
        ),
      );
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_APPLY_RETENTION_FAILED',
          messageAr: 'تعذر تطبيق سياسة الاحتفاظ بالنسخ الاحتياطية: $e',
          messageEn: 'Failed to apply backup retention policy: $e',
        ),
      );
    }
  }
}
