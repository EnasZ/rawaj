import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/database/database_provider.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/auth_and_users/presentation/controllers/auth_controller.dart';
import 'package:bizflow/features/backup_and_restore/data/repositories/backup_repository_impl.dart';
import 'package:bizflow/features/backup_and_restore/domain/entities/backup_entities.dart';
import 'package:bizflow/features/backup_and_restore/domain/repositories/i_backup_repository.dart';
import 'package:bizflow/features/backup_and_restore/domain/services/backup_crypto_service.dart';
import 'package:bizflow/features/backup_and_restore/domain/services/i_google_drive_backup_client.dart';
import 'package:bizflow/features/backup_and_restore/domain/usecases/manage_backup_usecases.dart';
import 'package:bizflow/features/company_and_branches/domain/entities/company_entity.dart';
import 'package:bizflow/features/company_and_branches/presentation/controllers/company_controller.dart';
import 'package:bizflow/features/reports_and_dashboard/presentation/controllers/reports_controller.dart';

final backupCryptoServiceProvider = Provider<BackupCryptoService>((ref) {
  return const BackupCryptoService();
});

final googleDriveBackupClientProvider =
    Provider<IGoogleDriveBackupClient>((ref) {
  return GoogleapisDriveBackupClientImpl();
});

final backupRepositoryProvider = Provider<IBackupRepository>((ref) {
  return BackupRepositoryImpl(
    ref.watch(appDatabaseProvider),
    crypto: ref.watch(backupCryptoServiceProvider),
    driveClient: ref.watch(googleDriveBackupClientProvider),
  );
});

final manageBackupUseCasesProvider = Provider<ManageBackupUseCases>((ref) {
  return ManageBackupUseCases(ref.watch(backupRepositoryProvider));
});

class BackupAndRestoreState {
  final String companyId;
  final String companyNameAr;
  final List<BackupRecordEntity> backupHistory;
  final BackupRetentionPolicy retentionPolicy;
  final DisasterRecoveryDocumentation recoveryDocumentation;
  final bool isGoogleDriveConnected;
  final GoogleDriveStorageQuota? driveQuota;
  final List<GoogleDriveRemoteBackupFile> remoteDriveBackups;
  final BackupOperationProgress? activeProgress;
  final BackupValidationReport? lastValidationReport;
  final bool isBusy;
  final String? errorMessage;
  final String? successMessage;

  const BackupAndRestoreState({
    required this.companyId,
    this.companyNameAr = '',
    this.backupHistory = const [],
    required this.retentionPolicy,
    this.recoveryDocumentation = const DisasterRecoveryDocumentation(),
    this.isGoogleDriveConnected = false,
    this.driveQuota,
    this.remoteDriveBackups = const [],
    this.activeProgress,
    this.lastValidationReport,
    this.isBusy = false,
    this.errorMessage,
    this.successMessage,
  });

  BackupAndRestoreState copyWith({
    String? companyId,
    String? companyNameAr,
    List<BackupRecordEntity>? backupHistory,
    BackupRetentionPolicy? retentionPolicy,
    DisasterRecoveryDocumentation? recoveryDocumentation,
    bool? isGoogleDriveConnected,
    GoogleDriveStorageQuota? driveQuota,
    bool clearDriveQuota = false,
    List<GoogleDriveRemoteBackupFile>? remoteDriveBackups,
    BackupOperationProgress? activeProgress,
    bool clearProgress = false,
    BackupValidationReport? lastValidationReport,
    bool? isBusy,
    String? errorMessage,
    String? successMessage,
    bool clearMessages = false,
  }) {
    return BackupAndRestoreState(
      companyId: companyId ?? this.companyId,
      companyNameAr: companyNameAr ?? this.companyNameAr,
      backupHistory: backupHistory ?? this.backupHistory,
      retentionPolicy: retentionPolicy ?? this.retentionPolicy,
      recoveryDocumentation:
          recoveryDocumentation ?? this.recoveryDocumentation,
      isGoogleDriveConnected:
          isGoogleDriveConnected ?? this.isGoogleDriveConnected,
      driveQuota: clearDriveQuota ? null : (driveQuota ?? this.driveQuota),
      remoteDriveBackups: remoteDriveBackups ?? this.remoteDriveBackups,
      activeProgress:
          clearProgress ? null : (activeProgress ?? this.activeProgress),
      lastValidationReport: lastValidationReport ?? this.lastValidationReport,
      isBusy: isBusy ?? this.isBusy,
      errorMessage: clearMessages ? null : (errorMessage ?? this.errorMessage),
      successMessage:
          clearMessages ? null : (successMessage ?? this.successMessage),
    );
  }
}

class BackupController extends AsyncNotifier<BackupAndRestoreState> {
  @override
  Future<BackupAndRestoreState> build() async {
    final companiesState = await ref.watch(companyControllerProvider.future);
    final activeCompany = companiesState.activeCompany;
    if (activeCompany == null) {
      return const BackupAndRestoreState(
        companyId: '',
        retentionPolicy: BackupRetentionPolicy(companyId: ''),
      );
    }

    return _loadWorkspace(activeCompany);
  }

  AccessContext _resolveAccessContext(String companyId) {
    final session = ref.read(authControllerProvider).valueOrNull;
    if (session != null && session.companyId == companyId) {
      return session.toAccessContext();
    }
    return const AccessContext.unauthenticated();
  }

  Future<BackupAndRestoreState> _loadWorkspace(CompanyEntity company) async {
    final accessContext = _resolveAccessContext(company.id);
    final useCases = ref.read(manageBackupUseCasesProvider);
    final driveClient = ref.read(googleDriveBackupClientProvider);

    final historyRes = await useCases.getBackupHistory(
      accessContext: accessContext,
      companyId: company.id,
    );
    final policyRes = await useCases.getRetentionPolicy(
      accessContext: accessContext,
      companyId: company.id,
    );

    return BackupAndRestoreState(
      companyId: company.id,
      companyNameAr: company.nameAr,
      backupHistory: historyRes.fold((_) => const [], (list) => list),
      retentionPolicy: policyRes.fold(
        (_) => BackupRetentionPolicy(companyId: company.id),
        (p) => p,
      ),
      recoveryDocumentation: useCases.getRecoveryDocumentation(),
      isGoogleDriveConnected: driveClient.isAuthenticated,
    );
  }

  Future<void> createBackup({
    String? encryptionPassphrase,
    bool uploadToGoogleDrive = false,
    String? notes,
  }) async {
    final current = state.valueOrNull;
    if (current == null || current.companyId.isEmpty) return;

    state = AsyncData(
      current.copyWith(
        isBusy: true,
        clearMessages: true,
      ),
    );

    final accessContext = _resolveAccessContext(current.companyId);
    final useCases = ref.read(manageBackupUseCasesProvider);

    final res = await useCases.createBackup(
      accessContext: accessContext,
      input: CreateBackupInput(
        companyId: current.companyId,
        encryptionPassphrase: encryptionPassphrase,
        uploadToGoogleDrive: uploadToGoogleDrive,
        notes: notes,
      ),
      onProgress: (prog) {
        final s = state.valueOrNull;
        if (s != null) {
          state = AsyncData(s.copyWith(activeProgress: prog));
        }
      },
    );

    final historyRes = await useCases.getBackupHistory(
      accessContext: accessContext,
      companyId: current.companyId,
    );
    final updatedHistory =
        historyRes.fold((_) => current.backupHistory, (l) => l);

    state = AsyncData(
      res.fold(
        (failure) => current.copyWith(
          backupHistory: updatedHistory,
          isBusy: false,
          clearProgress: true,
          errorMessage: failure.messageAr,
        ),
        (record) => current.copyWith(
          backupHistory: updatedHistory,
          isBusy: false,
          clearProgress: true,
          successMessage: record.isUploadedAndVerified
              ? 'تم إنشاء النسخة الاحتياطية (${record.fileName}) ورفعها والتحقق منها في Google Drive بنجاح.'
              : 'تم إنشاء النسخة الاحتياطية المحلية (${record.fileName}) والتحقق من سلامتها بنجاح.',
        ),
      ),
    );
  }

  Future<void> validateBackup({
    required String backupFilePath,
    String? decryptionPassphrase,
  }) async {
    final current = state.valueOrNull;
    if (current == null || current.companyId.isEmpty) return;

    state = AsyncData(current.copyWith(isBusy: true, clearMessages: true));
    final accessContext = _resolveAccessContext(current.companyId);
    final useCases = ref.read(manageBackupUseCasesProvider);

    final res = await useCases.validateBackupFile(
      accessContext: accessContext,
      companyId: current.companyId,
      backupFilePath: backupFilePath,
      decryptionPassphrase: decryptionPassphrase,
    );

    state = AsyncData(
      res.fold(
        (failure) => current.copyWith(
          isBusy: false,
          errorMessage: failure.messageAr,
        ),
        (report) => current.copyWith(
          isBusy: false,
          lastValidationReport: report,
          errorMessage: report.isValid ? null : report.failureReasonAr,
          successMessage: report.isValid
              ? 'فحص سلامة النسخة الاحتياطية سليم 100% (SQLite Integrity OK & SHA-256: ${report.fileSha256Checksum.substring(0, 12)}...).'
              : null,
        ),
      ),
    );
  }

  Future<void> restoreFromBackup({
    required String backupFilePath,
    String? decryptionPassphrase,
    required bool explicitDestructiveConfirmation,
    required String confirmationPhrase,
  }) async {
    final current = state.valueOrNull;
    if (current == null || current.companyId.isEmpty) return;

    state = AsyncData(current.copyWith(isBusy: true, clearMessages: true));
    final accessContext = _resolveAccessContext(current.companyId);
    final useCases = ref.read(manageBackupUseCasesProvider);

    final res = await useCases.restoreFromBackup(
      accessContext: accessContext,
      input: RestoreBackupInput(
        companyId: current.companyId,
        backupFilePath: backupFilePath,
        decryptionPassphrase: decryptionPassphrase,
        explicitDestructiveConfirmation: explicitDestructiveConfirmation,
        confirmationPhrase: confirmationPhrase,
      ),
      onProgress: (prog) {
        final s = state.valueOrNull;
        if (s != null) {
          state = AsyncData(s.copyWith(activeProgress: prog));
        }
      },
    );

    final historyRes = await useCases.getBackupHistory(
      accessContext: accessContext,
      companyId: current.companyId,
    );
    final updatedHistory =
        historyRes.fold((_) => current.backupHistory, (l) => l);

    if (res.isRight()) {
      ref.invalidate(companyControllerProvider);
      ref.invalidate(reportsDashboardControllerProvider);
    }

    state = AsyncData(
      res.fold(
        (failure) => current.copyWith(
          backupHistory: updatedHistory,
          isBusy: false,
          clearProgress: true,
          errorMessage: failure.messageAr,
        ),
        (restoreResult) => current.copyWith(
          backupHistory: updatedHistory,
          isBusy: false,
          clearProgress: true,
          successMessage:
              'تمت استعادة قاعدة البيانات بنجاح (${restoreResult.restoredTablesCount} جدول). نسخة الأمان التلقائية المحفوظة: ${restoreResult.preRestoreSafetyBackup.fileName}',
        ),
      ),
    );
  }

  Future<void> updateRetentionMaxCount(int maxCount) async {
    final current = state.valueOrNull;
    if (current == null || current.companyId.isEmpty) return;

    final accessContext = _resolveAccessContext(current.companyId);
    final useCases = ref.read(manageBackupUseCasesProvider);

    final res = await useCases.updateRetentionPolicy(
      accessContext: accessContext,
      policy: BackupRetentionPolicy(
        companyId: current.companyId,
        maxRetainedLocalBackups: maxCount,
        preservePreRestoreSafetyBackups:
            current.retentionPolicy.preservePreRestoreSafetyBackups,
      ),
    );

    final historyRes = await useCases.getBackupHistory(
      accessContext: accessContext,
      companyId: current.companyId,
    );
    final updatedHistory =
        historyRes.fold((_) => current.backupHistory, (l) => l);

    state = AsyncData(
      res.fold(
        (failure) => current.copyWith(errorMessage: failure.messageAr),
        (policy) => current.copyWith(
          retentionPolicy: policy,
          backupHistory: updatedHistory,
          successMessage:
              'تم تحديث سياسة الاحتفاظ بالنسخ الاحتياطية إلى (${policy.maxRetainedLocalBackups}) نسخ.',
        ),
      ),
    );
  }

  void configureGoogleDriveOAuthToken({
    required String accessToken,
    String? accountEmail,
  }) {
    final current = state.valueOrNull;
    if (current == null) return;

    final driveClient = ref.read(googleDriveBackupClientProvider);
    driveClient.configureOAuthAccessToken(
      accessToken: accessToken,
      expiryUtc: DateTime.now().toUtc().add(const Duration(hours: 1)),
      accountEmail: accountEmail,
    );

    state = AsyncData(
      current.copyWith(
        isGoogleDriveConnected: driveClient.isAuthenticated,
        successMessage: driveClient.isAuthenticated
            ? 'تم تفعيل رمز مصادقة OAuth2 لخدمة Google Drive بنجاح.'
            : null,
      ),
    );
  }

  void disconnectGoogleDrive() {
    final current = state.valueOrNull;
    if (current == null) return;

    ref.read(googleDriveBackupClientProvider).disconnect();
    state = AsyncData(
      current.copyWith(
        isGoogleDriveConnected: false,
        clearDriveQuota: true,
        remoteDriveBackups: const [],
        successMessage: 'تم فصل ارتباط Google Drive؛ يعمل النظام محلياً بالكامل.',
      ),
    );
  }
}

final backupControllerProvider =
    AsyncNotifierProvider<BackupController, BackupAndRestoreState>(
  BackupController.new,
);
