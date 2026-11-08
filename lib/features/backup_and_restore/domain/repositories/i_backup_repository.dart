import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/backup_and_restore/domain/entities/backup_entities.dart';

/// Repository contract for Sprint 9 Local SQLite Backup, Encryption,
/// Integrity Validation, Safe Restore, Retention Policy, and Optional Google Drive Sync.
abstract class IBackupRepository {
  /// Creates a transactionally consistent SQLite backup (`VACUUM INTO`),
  /// validates its structural & foreign-key integrity, optionally encrypts it
  /// with AES-256-GCM, optionally uploads and verifies it on Google Drive,
  /// records the backup history, and applies the company's retention policy.
  Future<Either<Failure, BackupRecordEntity>> createBackup({
    required AccessContext accessContext,
    required CreateBackupInput input,
    void Function(BackupOperationProgress progress)? onProgress,
  });

  /// Validates a backup file on disk (encrypted or unencrypted) without altering
  /// active application data.
  Future<Either<Failure, BackupValidationReport>> validateBackupFile({
    required AccessContext accessContext,
    required String companyId,
    required String backupFilePath,
    String? decryptionPassphrase,
  });

  /// Restores the active database from a verified backup file.
  ///
  /// RESTORE RULES ENFORCED:
  /// 1. Requires `input.hasValidConfirmation == true` (`RESTORE-CONFIRM` or `تأكيد الاستعادة`).
  /// 2. Validates the backup file (and decrypts if encrypted) BEFORE touching active data.
  /// 3. Automatically creates a Pre-Restore Safety Backup of the current active database.
  /// 4. Executes the restoration inside an atomic SQLite transaction so any interruption
  ///    rolls back cleanly without corrupting active data.
  Future<Either<Failure, RestoreExecutionResult>> restoreFromBackup({
    required AccessContext accessContext,
    required RestoreBackupInput input,
    void Function(BackupOperationProgress progress)? onProgress,
    void Function()? onSimulatedInterruptionBeforeCommit,
  });

  /// Downloads a remote backup from Google Drive, validates its integrity,
  /// and restores it if requested (or saves it locally).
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
  });

  /// Lists backup history records for [companyId].
  Future<Either<Failure, List<BackupRecordEntity>>> getBackupHistory({
    required AccessContext accessContext,
    required String companyId,
  });

  /// Reads the current retention policy for [companyId].
  Future<Either<Failure, BackupRetentionPolicy>> getRetentionPolicy({
    required AccessContext accessContext,
    required String companyId,
  });

  /// Updates the retention policy for [companyId] and optionally prunes excess backups immediately.
  Future<Either<Failure, BackupRetentionPolicy>> updateRetentionPolicy({
    required AccessContext accessContext,
    required BackupRetentionPolicy policy,
  });

  /// Enforces the retention policy by deleting local backup files exceeding `maxRetainedLocalBackups`
  /// (while preserving pre-restore safety backups when configured).
  Future<Either<Failure, RetentionExecutionResult>> applyRetentionPolicy({
    required AccessContext accessContext,
    required String companyId,
  });

  /// Returns built-in recovery documentation explaining consistent SQLite backups,
  /// encryption key separation, and recovery from failed/interrupted restores.
  DisasterRecoveryDocumentation getRecoveryDocumentation();
}
