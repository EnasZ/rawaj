import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:path/path.dart' as p;

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/database/app_database.dart';
import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/password_hasher.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/backup_and_restore/data/repositories/backup_repository_impl.dart';
import 'package:bizflow/features/backup_and_restore/domain/entities/backup_entities.dart';
import 'package:bizflow/features/backup_and_restore/domain/services/backup_crypto_service.dart';
import 'package:bizflow/features/backup_and_restore/domain/services/i_google_drive_backup_client.dart';
import 'package:bizflow/features/backup_and_restore/domain/usecases/manage_backup_usecases.dart';
import 'package:bizflow/features/catalog_and_products/data/repositories/catalog_repository_impl.dart';
import 'package:bizflow/features/catalog_and_products/domain/entities/catalog_entities.dart';
import 'package:bizflow/features/catalog_and_products/domain/usecases/manage_catalog_usecases.dart';
import 'package:bizflow/features/company_and_branches/data/repositories/company_repository_impl.dart';
import 'package:bizflow/features/company_and_branches/domain/entities/company_entity.dart';
import 'package:bizflow/features/company_and_branches/domain/usecases/create_initial_company_usecase.dart';

/// Configurable fake/test double for [IGoogleDriveBackupClient] to test
/// missing credentials, quota exhaustion, API errors, upload verification,
/// progress callbacks, and remote download/restore deterministically.
class FakeGoogleDriveBackupClient implements IGoogleDriveBackupClient {
  bool _authenticated = false;
  int? simulatedQuotaLimitBytes;
  int simulatedQuotaUsageBytes = 0;
  bool simulateApiErrorOnUpload = false;
  final Map<String, List<int>> remoteStoredBlobs = {};
  final Map<String, GoogleDriveRemoteBackupFile> remoteMetadata = {};

  @override
  bool get isAuthenticated => _authenticated;

  @override
  void configureOAuthAccessToken({
    required String accessToken,
    required DateTime expiryUtc,
    String? accountEmail,
  }) {
    _authenticated = accessToken.trim().isNotEmpty &&
        expiryUtc.isAfter(DateTime.now().toUtc());
  }

  @override
  void disconnect() {
    _authenticated = false;
  }

  @override
  Future<Either<Failure, GoogleDriveStorageQuota>> getStorageQuota() async {
    if (!_authenticated) {
      return const Left(
        AuthenticationFailure(
          code: 'ERR_DRIVE_MISSING_CREDENTIALS',
          messageAr: 'لم يتم ربط حساب Google Drive.',
          messageEn: 'Google Drive credentials missing.',
        ),
      );
    }
    return Right(
      GoogleDriveStorageQuota(
        accountEmail: 'backup-admin@company.sa',
        limitBytes: simulatedQuotaLimitBytes,
        usageBytes: simulatedQuotaUsageBytes,
      ),
    );
  }

  @override
  Future<Either<Failure, GoogleDriveRemoteBackupFile>> uploadBackupFile({
    required File localBackupFile,
    required String remoteFileName,
    required String companyId,
    required String sha256Checksum,
    required bool isEncrypted,
    void Function(BackupOperationProgress progress)? onProgress,
  }) async {
    if (!_authenticated) {
      return const Left(
        AuthenticationFailure(
          code: 'ERR_DRIVE_MISSING_CREDENTIALS',
          messageAr: 'لم يتم ربط حساب Google Drive.',
          messageEn: 'Google Drive credentials missing.',
        ),
      );
    }

    final bytes = await localBackupFile.readAsBytes();
    final quotaRes = await getStorageQuota();
    if (quotaRes.isLeft()) return Left(quotaRes.getLeft().toNullable()!);
    final quota = quotaRes.getRight().toNullable()!;

    if (!quota.hasEnoughSpaceFor(bytes.length)) {
      return const Left(
        ValidationFailure(
          code: 'ERR_DRIVE_QUOTA_EXCEEDED',
          messageAr: 'مساحة Google Drive غير كافية.',
          messageEn: 'Insufficient Google Drive storage quota.',
        ),
      );
    }

    if (simulateApiErrorOnUpload) {
      return const Left(
        DatabaseFailure(
          code: 'ERR_DRIVE_UPLOAD_FAILED',
          messageAr: 'انقطاع الاتصال بخادم Google Drive API أثناء الرفع.',
          messageEn: 'Simulated Google Drive API 503 error during upload.',
        ),
      );
    }

    onProgress?.call(
      BackupOperationProgress(
        stageCode: 'DRIVE_UPLOADING',
        stageDescriptionAr: 'جاري الرفع...',
        bytesTransferred: bytes.length ~/ 2,
        totalBytes: bytes.length,
      ),
    );

    final driveId = 'gdrive-file-${remoteMetadata.length + 1}';
    remoteStoredBlobs[driveId] = bytes;
    final meta = GoogleDriveRemoteBackupFile(
      driveFileId: driveId,
      fileName: remoteFileName,
      sizeBytes: bytes.length,
      createdAtEpochMs: DateTime.now().millisecondsSinceEpoch,
      appProperties: {
        'companyId': companyId,
        'sha256': sha256Checksum,
        'isEncrypted': isEncrypted ? '1' : '0',
      },
    );
    remoteMetadata[driveId] = meta;

    onProgress?.call(
      BackupOperationProgress(
        stageCode: 'DRIVE_UPLOAD_VERIFIED',
        stageDescriptionAr: 'تم التحقق من الرفع.',
        bytesTransferred: bytes.length,
        totalBytes: bytes.length,
      ),
    );

    return Right(meta);
  }

  @override
  Future<Either<Failure, List<GoogleDriveRemoteBackupFile>>> listRemoteBackups({
    required String companyId,
  }) async {
    if (!_authenticated) {
      return const Left(
        AuthenticationFailure(
          code: 'ERR_DRIVE_MISSING_CREDENTIALS',
          messageAr: 'غير مصرح.',
          messageEn: 'Unauthenticated.',
        ),
      );
    }
    return Right(
      remoteMetadata.values
          .where((m) => m.appProperties['companyId'] == companyId)
          .toList(),
    );
  }

  @override
  Future<Either<Failure, File>> downloadBackupFile({
    required String driveFileId,
    required File destinationFile,
    void Function(BackupOperationProgress progress)? onProgress,
  }) async {
    if (!_authenticated) {
      return const Left(
        AuthenticationFailure(
          code: 'ERR_DRIVE_MISSING_CREDENTIALS',
          messageAr: 'غير مصرح.',
          messageEn: 'Unauthenticated.',
        ),
      );
    }
    final blob = remoteStoredBlobs[driveFileId];
    if (blob == null) {
      return const Left(
        DatabaseFailure(
          code: 'ERR_DRIVE_FILE_NOT_FOUND',
          messageAr: 'الملف غير موجود على Google Drive.',
          messageEn: 'Remote file not found on Google Drive.',
        ),
      );
    }
    onProgress?.call(
      BackupOperationProgress(
        stageCode: 'DRIVE_DOWNLOADING',
        stageDescriptionAr: 'جاري التنزيل...',
        bytesTransferred: blob.length,
        totalBytes: blob.length,
      ),
    );
    await destinationFile.writeAsBytes(blob, flush: true);
    return Right(destinationFile);
  }
}

void main() {
  late Directory tempBackupDir;
  late AppDatabase db;
  late CompanyRepositoryImpl companyRepo;
  late CatalogRepositoryImpl catalogRepo;
  late ManageCatalogUseCases catalogUseCases;
  late FakeGoogleDriveBackupClient fakeDriveClient;
  late BackupCryptoService cryptoService;
  late BackupRepositoryImpl backupRepo;
  late ManageBackupUseCases backupUseCases;

  late CompanyEntity companyA;
  late AccessContext ownerAContext;
  late UnitOfMeasureEntity pcsUnit;

  setUp(() async {
    tempBackupDir = await Directory.systemTemp.createTemp('bizflow_sprint9_test_');
    db = AppDatabase.forTesting();
    companyRepo = CompanyRepositoryImpl(db);
    catalogRepo = CatalogRepositoryImpl(db);
    catalogUseCases = ManageCatalogUseCases(catalogRepo);
    fakeDriveClient = FakeGoogleDriveBackupClient();
    cryptoService = const BackupCryptoService(pbkdf2Iterations: 1000);

    backupRepo = BackupRepositoryImpl(
      db,
      crypto: cryptoService,
      driveClient: fakeDriveClient,
      defaultBackupDirectoryOverride: tempBackupDir.path,
    );
    backupUseCases = ManageBackupUseCases(backupRepo);

    const hasher = PasswordHasher();
    final setupUseCase = CreateInitialCompanyUseCase(companyRepo, hasher);

    final bundleA = (await setupUseCase.execute(
      companyCode: 'COMP-BKP-A',
      companyNameAr: 'شركة الأمان للنسخ الاحتياطي',
      baseCurrency: 'SAR',
      allowNegativeStock: false,
      mainBranchNameAr: 'الفرع الرئيسي',
      invoicePrefix: 'MAIN',
      defaultWarehouseNameAr: 'المستودع الرئيسي',
      adminUsername: 'owner_bkp',
      adminFullName: 'مدير النظام',
      adminPassword: 'Password123!',
    ))
        .getRight()
        .toNullable()!;

    companyA = bundleA.company;
    ownerAContext = AccessContext(
      actorUserId: bundleA.ownerUser.id,
      actorCompanyId: companyA.id,
      roleCode: RoleCodes.owner,
      isActorActive: true,
      grantedPermissions: PermissionKeys.allPermissions.toSet(),
      permittedBranchIds: {bundleA.mainBranch.id},
    );

    pcsUnit = (await catalogUseCases.createUnitOfMeasure(
      accessContext: ownerAContext,
      companyId: companyA.id,
      code: 'PCS-BKP',
      nameAr: 'حبة',
      allowDecimalQty: false,
    ))
        .getRight()
        .toNullable()!;

    await catalogUseCases.createProduct(
      accessContext: ownerAContext,
      input: CreateProductInput(
        companyId: companyA.id,
        baseUnitId: pcsUnit.id,
        sku: 'SKU-INITIAL-1',
        nameAr: 'صنف أساسي قبل النسخ',
        trackInventory: true,
        hasVariants: false,
        defaultPurchasePriceMinor: 10000,
        defaultSalePriceMinor: 15000,
      ),
    );
  });

  tearDown(() async {
    await db.close();
    if (await tempBackupDir.exists()) {
      await tempBackupDir.delete(recursive: true);
    }
  });

  test(
    '1. Offline Local Consistent Backup (VACUUM INTO), Confirmation Guard, Restore Workflow, and Pre-Restore Safety Backup',
    () async {
      // 1. Create offline local backup (Google Drive disconnected)
      final bkpRes = await backupUseCases.createBackup(
        accessContext: ownerAContext,
        input: CreateBackupInput(
          companyId: companyA.id,
          uploadToGoogleDrive: false,
          notes: 'نسخة محلية قبل إضافة أصناف جديدة',
        ),
      );
      expect(bkpRes.isRight(), isTrue);
      final backupRecord = bkpRes.getRight().toNullable()!;
      expect(backupRecord.isEncrypted, isFalse);
      expect(backupRecord.integrityVerified, isTrue);
      expect(await File(backupRecord.localFilePath).exists(), isTrue);

      // 2. Mutate active database by adding a second product
      await catalogUseCases.createProduct(
        accessContext: ownerAContext,
        input: CreateProductInput(
          companyId: companyA.id,
          baseUnitId: pcsUnit.id,
          sku: 'SKU-ADDED-AFTER-BACKUP',
          nameAr: 'صنف مضاف بعد النسخة الاحتياطية',
          trackInventory: true,
          hasVariants: false,
          defaultPurchasePriceMinor: 5000,
          defaultSalePriceMinor: 8000,
        ),
      );

      final productsBeforeRestore = (await catalogRepo.searchProducts(
        accessContext: ownerAContext,
        filter: ProductSearchFilter(companyId: companyA.id),
      ))
          .getRight()
          .toNullable()!;
      expect(productsBeforeRestore.length, 2);

      // 3. Attempt restore WITHOUT confirmation phrase -> must fail
      final unconfirmedRes = await backupUseCases.restoreFromBackup(
        accessContext: ownerAContext,
        input: RestoreBackupInput(
          companyId: companyA.id,
          backupFilePath: backupRecord.localFilePath,
          explicitDestructiveConfirmation: true,
          confirmationPhrase: 'WRONG-PHRASE',
        ),
      );
      expect(unconfirmedRes.isLeft(), isTrue);
      expect(
        unconfirmedRes.getLeft().toNullable()?.code,
        'ERR_RESTORE_CONFIRMATION_REQUIRED',
      );

      // 4. Execute confirmed restore
      final restoreRes = await backupUseCases.restoreFromBackup(
        accessContext: ownerAContext,
        input: RestoreBackupInput(
          companyId: companyA.id,
          backupFilePath: backupRecord.localFilePath,
          explicitDestructiveConfirmation: true,
          confirmationPhrase: 'تأكيد الاستعادة',
        ),
      );
      expect(restoreRes.isRight(), isTrue);
      final restoreSummary = restoreRes.getRight().toNullable()!;
      expect(
        restoreSummary.preRestoreSafetyBackup.isPreRestoreSafetyBackup,
        isTrue,
      );
      expect(
        await File(restoreSummary.preRestoreSafetyBackup.localFilePath).exists(),
        isTrue,
      );

      // Verify active database reverted to 1 product ('SKU-INITIAL-1')
      final productsAfterRestore = (await catalogRepo.searchProducts(
        accessContext: ownerAContext,
        filter: ProductSearchFilter(companyId: companyA.id),
      ))
          .getRight()
          .toNullable()!;
      expect(productsAfterRestore.length, 1);
      expect(productsAfterRestore.first.product.sku, 'SKU-INITIAL-1');
    },
  );

  test(
    '2. Encrypted Backup (AES-256-GCM): Key Separation, Wrong Passphrase, Tampered Ciphertext, and Valid Decryption Restore',
    () async {
      const secretPassphrase = 'SuperSecretBackupKey#2026';

      final encBkpRes = await backupUseCases.createBackup(
        accessContext: ownerAContext,
        input: CreateBackupInput(
          companyId: companyA.id,
          encryptionPassphrase: secretPassphrase,
          uploadToGoogleDrive: false,
        ),
      );
      expect(encBkpRes.isRight(), isTrue);
      final encRecord = encBkpRes.getRight().toNullable()!;
      expect(encRecord.isEncrypted, isTrue);
      expect(encRecord.fileName.endsWith('.sqlite.enc'), isTrue);

      final rawBytes = await File(encRecord.localFilePath).readAsBytes();
      final rawLatin1 = String.fromCharCodes(rawBytes);
      // Verify passphrase is NEVER stored inside the encrypted file
      expect(rawLatin1.contains(secretPassphrase), isFalse);
      // Verify plaintext SQLite header is NOT exposed
      expect(cryptoService.hasValidSqlite3Header(rawBytes), isFalse);
      expect(cryptoService.isEncryptedBackupBytes(rawBytes), isTrue);

      // 1. Validate with missing passphrase -> fails
      final noPassRes = await backupUseCases.validateBackupFile(
        accessContext: ownerAContext,
        companyId: companyA.id,
        backupFilePath: encRecord.localFilePath,
      );
      expect(noPassRes.isLeft(), isTrue);
      expect(
        noPassRes.getLeft().toNullable()?.code,
        'ERR_MISSING_DECRYPTION_PASSPHRASE',
      );

      // 2. Validate with wrong passphrase -> fails authentication
      final wrongPassRes = await backupUseCases.validateBackupFile(
        accessContext: ownerAContext,
        companyId: companyA.id,
        backupFilePath: encRecord.localFilePath,
        decryptionPassphrase: 'WrongPassword999!',
      );
      expect(wrongPassRes.isLeft(), isTrue);
      expect(
        wrongPassRes.getLeft().toNullable()?.code,
        'ERR_BACKUP_DECRYPTION_AUTH_FAILED',
      );

      // 3. Tamper with 1 byte of ciphertext -> fails AES-GCM MAC check
      final tamperedFile = File(p.join(tempBackupDir.path, 'tampered.sqlite.enc'));
      final tamperedBytes = List<int>.from(rawBytes);
      tamperedBytes[tamperedBytes.length - 5] ^= 0xFF;
      await tamperedFile.writeAsBytes(tamperedBytes, flush: true);

      final tamperedRes = await backupUseCases.validateBackupFile(
        accessContext: ownerAContext,
        companyId: companyA.id,
        backupFilePath: tamperedFile.path,
        decryptionPassphrase: secretPassphrase,
      );
      expect(tamperedRes.isLeft(), isTrue);
      expect(
        tamperedRes.getLeft().toNullable()?.code,
        'ERR_BACKUP_DECRYPTION_AUTH_FAILED',
      );

      // 4. Restore encrypted backup with the correct passphrase -> succeeds!
      final validRestoreRes = await backupUseCases.restoreFromBackup(
        accessContext: ownerAContext,
        input: RestoreBackupInput(
          companyId: companyA.id,
          backupFilePath: encRecord.localFilePath,
          decryptionPassphrase: secretPassphrase,
          explicitDestructiveConfirmation: true,
          confirmationPhrase: 'RESTORE-CONFIRM',
        ),
      );
      expect(validRestoreRes.isRight(), isTrue);
    },
  );

  test(
    '3. Corrupt Backup Handling and Interrupted Restore Rollback Safety',
    () async {
      // Create a valid backup of 1 product first
      final validBackup = (await backupUseCases.createBackup(
        accessContext: ownerAContext,
        input: CreateBackupInput(companyId: companyA.id),
      ))
          .getRight()
          .toNullable()!;

      // Add a 2nd product to the live database
      await catalogUseCases.createProduct(
        accessContext: ownerAContext,
        input: CreateProductInput(
          companyId: companyA.id,
          baseUnitId: pcsUnit.id,
          sku: 'SKU-MUST-SURVIVE-INTERRUPTION',
          nameAr: 'صنف يجب ألا يفقد عند انقطاع الاستعادة',
          trackInventory: true,
          hasVariants: false,
          defaultPurchasePriceMinor: 20000,
          defaultSalePriceMinor: 30000,
        ),
      );

      // A. Corrupt non-SQLite file restore attempt -> rejected before touching active data
      final corruptFile = File(p.join(tempBackupDir.path, 'corrupt.sqlite'));
      await corruptFile.writeAsString('NOT_A_VALID_SQLITE_DATABASE_FILE');

      final corruptRestoreRes = await backupUseCases.restoreFromBackup(
        accessContext: ownerAContext,
        input: RestoreBackupInput(
          companyId: companyA.id,
          backupFilePath: corruptFile.path,
          explicitDestructiveConfirmation: true,
          confirmationPhrase: 'RESTORE-CONFIRM',
        ),
      );
      expect(corruptRestoreRes.isLeft(), isTrue);
      expect(
        corruptRestoreRes.getLeft().toNullable()?.code,
        'ERR_INVALID_SQLITE_HEADER',
      );

      // B. Simulate power failure / crash mid-restore (after DELETE & INSERT, right before COMMIT)
      final interruptedRestoreRes = await backupUseCases.restoreFromBackup(
        accessContext: ownerAContext,
        input: RestoreBackupInput(
          companyId: companyA.id,
          backupFilePath: validBackup.localFilePath,
          explicitDestructiveConfirmation: true,
          confirmationPhrase: 'RESTORE-CONFIRM',
        ),
        onSimulatedInterruptionBeforeCommit: () {
          throw StateError('SIMULATED_POWER_LOSS_MID_RESTORE');
        },
      );
      expect(interruptedRestoreRes.isLeft(), isTrue);
      expect(
        interruptedRestoreRes.getLeft().toNullable()?.code,
        'ERR_RESTORE_INTERRUPTED_OR_FAILED',
      );

      // Verify that 'SKU-MUST-SURVIVE-INTERRUPTION' is STILL in the active database!
      final survivingProducts = (await catalogRepo.searchProducts(
        accessContext: ownerAContext,
        filter: ProductSearchFilter(companyId: companyA.id),
      ))
          .getRight()
          .toNullable()!;
      expect(survivingProducts.length, 2);
      expect(
        survivingProducts.any(
          (p) => p.product.sku == 'SKU-MUST-SURVIVE-INTERRUPTION',
        ),
        isTrue,
      );
    },
  );

  test(
    '4. Google Drive Integration: Missing Credentials, Quota Exhaustion, API Errors, Verified Upload, and Remote Download & Restore',
    () async {
      // A. Upload with missing credentials -> fails with ERR_DRIVE_MISSING_CREDENTIALS
      fakeDriveClient.disconnect();
      final missingCredRes = await backupUseCases.createBackup(
        accessContext: ownerAContext,
        input: CreateBackupInput(
          companyId: companyA.id,
          uploadToGoogleDrive: true,
        ),
      );
      expect(missingCredRes.isLeft(), isTrue);
      expect(
        missingCredRes.getLeft().toNullable()?.code,
        'ERR_DRIVE_MISSING_CREDENTIALS',
      );

      // Connect OAuth2 token
      fakeDriveClient.configureOAuthAccessToken(
        accessToken: 'ya29.valid_oauth_token',
        expiryUtc: DateTime.now().toUtc().add(const Duration(hours: 1)),
      );

      // B. Insufficient Google Drive quota -> fails with ERR_DRIVE_QUOTA_EXCEEDED
      fakeDriveClient.simulatedQuotaLimitBytes = 100; // Only 100 bytes available
      fakeDriveClient.simulatedQuotaUsageBytes = 50;
      final quotaFailRes = await backupUseCases.createBackup(
        accessContext: ownerAContext,
        input: CreateBackupInput(
          companyId: companyA.id,
          uploadToGoogleDrive: true,
        ),
      );
      expect(quotaFailRes.isLeft(), isTrue);
      expect(
        quotaFailRes.getLeft().toNullable()?.code,
        'ERR_DRIVE_QUOTA_EXCEEDED',
      );

      // C. Google Drive API error during upload -> fails with ERR_DRIVE_UPLOAD_FAILED
      fakeDriveClient.simulatedQuotaLimitBytes = 1024 * 1024 * 100; // 100 MB
      fakeDriveClient.simulateApiErrorOnUpload = true;
      final apiErrorRes = await backupUseCases.createBackup(
        accessContext: ownerAContext,
        input: CreateBackupInput(
          companyId: companyA.id,
          uploadToGoogleDrive: true,
        ),
      );
      expect(apiErrorRes.isLeft(), isTrue);
      expect(
        apiErrorRes.getLeft().toNullable()?.code,
        'ERR_DRIVE_UPLOAD_FAILED',
      );

      // D. Successful Encrypted Upload to Google Drive + Progress Reporting + Download & Restore
      fakeDriveClient.simulateApiErrorOnUpload = false;
      final progressEvents = <BackupOperationProgress>[];
      final uploadedRes = await backupUseCases.createBackup(
        accessContext: ownerAContext,
        input: CreateBackupInput(
          companyId: companyA.id,
          encryptionPassphrase: 'DriveEncryptedKey#2026',
          uploadToGoogleDrive: true,
        ),
        onProgress: progressEvents.add,
      );
      expect(uploadedRes.isRight(), isTrue);
      final uploadedRecord = uploadedRes.getRight().toNullable()!;
      expect(uploadedRecord.isUploadedAndVerified, isTrue);
      expect(uploadedRecord.driveFileId, isNotNull);
      expect(
        progressEvents.any((e) => e.stageCode == 'DRIVE_UPLOAD_VERIFIED'),
        isTrue,
      );

      // Download and restore from Google Drive
      final dlRestoreRes = await backupUseCases.downloadAndRestoreFromDrive(
        accessContext: ownerAContext,
        companyId: companyA.id,
        driveFileId: uploadedRecord.driveFileId!,
        remoteFileName: uploadedRecord.fileName,
        decryptionPassphrase: 'DriveEncryptedKey#2026',
        explicitDestructiveConfirmation: true,
        confirmationPhrase: 'RESTORE-CONFIRM',
        downloadDirectoryPath: tempBackupDir.path,
      );
      expect(dlRestoreRes.isRight(), isTrue);
    },
  );

  test(
    '5. Configurable Retention Policy Prunes Old Backups While Preserving Newest Backups',
    () async {
      // Configure retention to keep at most 2 local backups
      final policyRes = await backupUseCases.updateRetentionPolicy(
        accessContext: ownerAContext,
        policy: BackupRetentionPolicy(
          companyId: companyA.id,
          maxRetainedLocalBackups: 2,
        ),
      );
      expect(policyRes.isRight(), isTrue);

      // Create 4 sequential local backups
      final createdRecords = <BackupRecordEntity>[];
      for (var i = 1; i <= 4; i++) {
        final b = (await backupUseCases.createBackup(
          accessContext: ownerAContext,
          input: CreateBackupInput(
            companyId: companyA.id,
            notes: 'نسخة رقم $i',
          ),
        ))
            .getRight()
            .toNullable()!;
        createdRecords.add(b);
      }

      final history = (await backupUseCases.getBackupHistory(
        accessContext: ownerAContext,
        companyId: companyA.id,
      ))
          .getRight()
          .toNullable()!;

      final activeCompleted =
          history.where((h) => h.status == BackupStatus.completed).toList();
      final pruned = history
          .where((h) => h.status == BackupStatus.prunedByRetention)
          .toList();

      expect(activeCompleted.length, 2);
      expect(pruned.length, 2);

      // Verify pruned files were actually deleted from disk
      for (final pRec in pruned) {
        expect(await File(pRec.localFilePath).exists(), isFalse);
      }
      // Verify active retained files still exist on disk
      for (final aRec in activeCompleted) {
        expect(await File(aRec.localFilePath).exists(), isTrue);
      }
    },
  );
}
