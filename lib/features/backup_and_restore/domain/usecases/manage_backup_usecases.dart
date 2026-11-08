import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/backup_and_restore/domain/entities/backup_entities.dart';
import 'package:bizflow/features/backup_and_restore/domain/repositories/i_backup_repository.dart';

class ManageBackupUseCases {
  final IBackupRepository _repository;

  const ManageBackupUseCases(this._repository);

  Future<Either<Failure, BackupRecordEntity>> createBackup({
    required AccessContext accessContext,
    required CreateBackupInput input,
    void Function(BackupOperationProgress progress)? onProgress,
  }) {
    return _repository.createBackup(
      accessContext: accessContext,
      input: input,
      onProgress: onProgress,
    );
  }

  Future<Either<Failure, BackupValidationReport>> validateBackupFile({
    required AccessContext accessContext,
    required String companyId,
    required String backupFilePath,
    String? decryptionPassphrase,
  }) {
    return _repository.validateBackupFile(
      accessContext: accessContext,
      companyId: companyId,
      backupFilePath: backupFilePath,
      decryptionPassphrase: decryptionPassphrase,
    );
  }

  Future<Either<Failure, RestoreExecutionResult>> restoreFromBackup({
    required AccessContext accessContext,
    required RestoreBackupInput input,
    void Function(BackupOperationProgress progress)? onProgress,
    void Function()? onSimulatedInterruptionBeforeCommit,
  }) {
    return _repository.restoreFromBackup(
      accessContext: accessContext,
      input: input,
      onProgress: onProgress,
      onSimulatedInterruptionBeforeCommit:
          onSimulatedInterruptionBeforeCommit,
    );
  }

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
  }) {
    return _repository.downloadAndRestoreFromDrive(
      accessContext: accessContext,
      companyId: companyId,
      driveFileId: driveFileId,
      remoteFileName: remoteFileName,
      decryptionPassphrase: decryptionPassphrase,
      explicitDestructiveConfirmation: explicitDestructiveConfirmation,
      confirmationPhrase: confirmationPhrase,
      downloadDirectoryPath: downloadDirectoryPath,
      onProgress: onProgress,
    );
  }

  Future<Either<Failure, List<BackupRecordEntity>>> getBackupHistory({
    required AccessContext accessContext,
    required String companyId,
  }) {
    return _repository.getBackupHistory(
      accessContext: accessContext,
      companyId: companyId,
    );
  }

  Future<Either<Failure, BackupRetentionPolicy>> getRetentionPolicy({
    required AccessContext accessContext,
    required String companyId,
  }) {
    return _repository.getRetentionPolicy(
      accessContext: accessContext,
      companyId: companyId,
    );
  }

  Future<Either<Failure, BackupRetentionPolicy>> updateRetentionPolicy({
    required AccessContext accessContext,
    required BackupRetentionPolicy policy,
  }) {
    return _repository.updateRetentionPolicy(
      accessContext: accessContext,
      policy: policy,
    );
  }

  Future<Either<Failure, RetentionExecutionResult>> applyRetentionPolicy({
    required AccessContext accessContext,
    required String companyId,
  }) {
    return _repository.applyRetentionPolicy(
      accessContext: accessContext,
      companyId: companyId,
    );
  }

  DisasterRecoveryDocumentation getRecoveryDocumentation() {
    return _repository.getRecoveryDocumentation();
  }
}
