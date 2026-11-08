/// Sprint 9 Domain Entities for Local SQLite Backup, AES-256-GCM Encryption,
/// Integrity Validation, Safe Restore, Retention Policy, and Optional Google Drive Integration.
library;

enum BackupStorageTarget {
  local('LOCAL'),
  googleDrive('GOOGLE_DRIVE'),
  localAndGoogleDrive('LOCAL_AND_GOOGLE_DRIVE');

  final String code;
  const BackupStorageTarget(this.code);

  static BackupStorageTarget fromCode(String code) {
    return BackupStorageTarget.values.firstWhere(
      (e) => e.code == code,
      orElse: () => BackupStorageTarget.local,
    );
  }
}

enum BackupStatus {
  inProgress('IN_PROGRESS'),
  completed('COMPLETED'),
  uploadedVerified('UPLOADED_VERIFIED'),
  failed('FAILED'),
  prunedByRetention('PRUNED_BY_RETENTION');

  final String code;
  const BackupStatus(this.code);

  static BackupStatus fromCode(String code) {
    return BackupStatus.values.firstWhere(
      (e) => e.code == code,
      orElse: () => BackupStatus.completed,
    );
  }
}

/// Progress update emitted during local backup creation, Google Drive upload,
/// Google Drive download, or database restoration.
class BackupOperationProgress {
  final String stageCode;
  final String stageDescriptionAr;
  final int bytesTransferred;
  final int totalBytes;

  const BackupOperationProgress({
    required this.stageCode,
    required this.stageDescriptionAr,
    required this.bytesTransferred,
    required this.totalBytes,
  });

  double get fraction =>
      totalBytes > 0 ? (bytesTransferred / totalBytes).clamp(0.0, 1.0) : 0.0;
  int get percentage => (fraction * 100).round();
}

/// Immutable record of a backup operation stored in `backup_records`.
class BackupRecordEntity {
  final String id;
  final String companyId;
  final String backupNumber;
  final String fileName;
  final String localFilePath;
  final BackupStorageTarget storageTarget;
  final BackupStatus status;
  final bool isEncrypted;
  final String? encryptionAlgorithm;
  final String sha256Checksum;
  final String plaintextSha256Checksum;
  final int fileSizeBytes;
  final int schemaVersion;
  final String? driveFileId;
  final String? driveFolderName;
  final int? driveUploadedAtEpochMs;
  final bool integrityVerified;
  final bool isPreRestoreSafetyBackup;
  final String? errorMessage;
  final String? notes;
  final String createdByUserId;
  final int createdAtEpochMs;
  final int updatedAtEpochMs;

  const BackupRecordEntity({
    required this.id,
    required this.companyId,
    required this.backupNumber,
    required this.fileName,
    required this.localFilePath,
    required this.storageTarget,
    required this.status,
    required this.isEncrypted,
    this.encryptionAlgorithm,
    required this.sha256Checksum,
    required this.plaintextSha256Checksum,
    required this.fileSizeBytes,
    required this.schemaVersion,
    this.driveFileId,
    this.driveFolderName,
    this.driveUploadedAtEpochMs,
    required this.integrityVerified,
    required this.isPreRestoreSafetyBackup,
    this.errorMessage,
    this.notes,
    required this.createdByUserId,
    required this.createdAtEpochMs,
    required this.updatedAtEpochMs,
  });

  bool get isUploadedAndVerified =>
      status == BackupStatus.uploadedVerified &&
      driveFileId != null &&
      driveFileId!.isNotEmpty;
}

/// Result of running integrity and structural validation on a local or downloaded backup file.
class BackupValidationReport {
  final bool isValid;
  final bool isEncrypted;
  final bool sqliteIntegrityOk;
  final bool foreignKeyCheckOk;
  final bool requiredTablesPresent;
  final int detectedSchemaVersion;
  final String fileSha256Checksum;
  final String? plaintextSha256Checksum;
  final int fileSizeBytes;
  final Map<String, int> tableRowCounts;
  final String? failureReasonAr;
  final String? failureCode;

  const BackupValidationReport({
    required this.isValid,
    required this.isEncrypted,
    required this.sqliteIntegrityOk,
    required this.foreignKeyCheckOk,
    required this.requiredTablesPresent,
    required this.detectedSchemaVersion,
    required this.fileSha256Checksum,
    this.plaintextSha256Checksum,
    required this.fileSizeBytes,
    this.tableRowCounts = const {},
    this.failureReasonAr,
    this.failureCode,
  });
}

/// Configurable backup retention policy per company.
class BackupRetentionPolicy {
  final String companyId;
  final int maxRetainedLocalBackups;
  final bool preservePreRestoreSafetyBackups;

  const BackupRetentionPolicy({
    required this.companyId,
    this.maxRetainedLocalBackups = 10,
    this.preservePreRestoreSafetyBackups = true,
  });
}

/// Summary of a retention cleanup execution.
class RetentionExecutionResult {
  final int evaluatedCount;
  final int prunedCount;
  final List<String> prunedBackupIds;

  const RetentionExecutionResult({
    required this.evaluatedCount,
    required this.prunedCount,
    required this.prunedBackupIds,
  });
}

/// Metadata for a remote backup file stored in Google Drive.
class GoogleDriveRemoteBackupFile {
  final String driveFileId;
  final String fileName;
  final int sizeBytes;
  final String? md5Checksum;
  final int createdAtEpochMs;
  final Map<String, String> appProperties;

  const GoogleDriveRemoteBackupFile({
    required this.driveFileId,
    required this.fileName,
    required this.sizeBytes,
    this.md5Checksum,
    required this.createdAtEpochMs,
    this.appProperties = const {},
  });
}

/// Quota information returned from the official Google Drive v3 About resource.
class GoogleDriveStorageQuota {
  final String accountEmail;
  final int? limitBytes;
  final int usageBytes;

  const GoogleDriveStorageQuota({
    required this.accountEmail,
    this.limitBytes,
    required this.usageBytes,
  });

  int? get availableBytes =>
      limitBytes != null ? (limitBytes! - usageBytes) : null;

  bool hasEnoughSpaceFor(int requiredBytes) {
    final avail = availableBytes;
    if (avail == null) return true; // Unlimited enterprise Drive
    return avail >= requiredBytes;
  }
}

/// Input parameters for creating a consistent local backup (and optional Drive upload).
class CreateBackupInput {
  final String companyId;
  final String? encryptionPassphrase;
  final bool uploadToGoogleDrive;
  final String? notes;
  final String? customOutputDirectoryPath;

  const CreateBackupInput({
    required this.companyId,
    this.encryptionPassphrase,
    this.uploadToGoogleDrive = false,
    this.notes,
    this.customOutputDirectoryPath,
  });

  bool get shouldEncrypt =>
      encryptionPassphrase != null && encryptionPassphrase!.trim().isNotEmpty;
}

/// Input parameters for executing a verified, destructive database restore.
class RestoreBackupInput {
  static const String requiredConfirmationPhraseAr = 'تأكيد الاستعادة';
  static const String requiredConfirmationPhraseEn = 'RESTORE-CONFIRM';

  final String companyId;
  final String backupFilePath;
  final String? decryptionPassphrase;
  final bool explicitDestructiveConfirmation;
  final String confirmationPhrase;
  final String? safetyBackupDirectoryPath;

  const RestoreBackupInput({
    required this.companyId,
    required this.backupFilePath,
    this.decryptionPassphrase,
    required this.explicitDestructiveConfirmation,
    required this.confirmationPhrase,
    this.safetyBackupDirectoryPath,
  });

  bool get hasValidConfirmation {
    if (!explicitDestructiveConfirmation) return false;
    final normalized = confirmationPhrase.trim();
    return normalized == requiredConfirmationPhraseAr ||
        normalized.toUpperCase() == requiredConfirmationPhraseEn;
  }
}

/// Output summary after a successful database restore.
class RestoreExecutionResult {
  final String restoredFromFilePath;
  final BackupRecordEntity preRestoreSafetyBackup;
  final BackupValidationReport validationReport;
  final int restoredTablesCount;
  final int completedAtEpochMs;

  const RestoreExecutionResult({
    required this.restoredFromFilePath,
    required this.preRestoreSafetyBackup,
    required this.validationReport,
    required this.restoredTablesCount,
    required this.completedAtEpochMs,
  });
}

/// Built-in Disaster Recovery & Backup Architecture Documentation.
class DisasterRecoveryDocumentation {
  final String titleAr;
  final String consistentSqliteBackupRuleAr;
  final String encryptionAndKeySeparationRuleAr;
  final String googleDriveUsageBoundaryRuleAr;
  final List<String> failedRestoreRecoveryStepsAr;

  const DisasterRecoveryDocumentation({
    this.titleAr = 'دليل النسخ الاحتياطي الآمن وخطة التعافي من الكوارث (BizFlow)',
    this.consistentSqliteBackupRuleAr =
        'يعتمد النظام على أمر SQLite المتسق (VACUUM INTO) لإنشاء لقطة قاعدة بيانات مكتملة ومتسقة مع سجل المعاملات (WAL) دون نسخ ملفات مفتوحة بطريقة غير آمنة.',
    this.encryptionAndKeySeparationRuleAr =
        'عند تفعيل التشفير، يتم تشفير النسخة الاحتياطية محلياً بخوارزمية AES-256-GCM مع اشتقاق المفتاح عبر PBKDF2-HMAC-SHA256 (100,000 دورة). لا يتم أبداً تخزين كلمة المرور أو مفتاح التشفير داخل الملف أو رفعه إلى Google Drive.',
    this.googleDriveUsageBoundaryRuleAr =
        'الربط مع Google Drive اختياري بالكامل لحفظ نسخ احتياطية خارجية فقط، ولا يُستخدم كقاعدة بيانات لحظية متعددة الفروع، كما يعمل النظام محلياً دون الحاجة لأي اتصال سحابي.',
    this.failedRestoreRecoveryStepsAr = const [
      '1. قبل أي عملية استعادة، يقوم النظام تلقائياً بإنشاء نسخة أمان احتياطية كاملة (Pre-Restore Safety Backup) من قاعدة البيانات الحالية.',
      '2. تتم عملية الاستعادة داخل معاملة قاعدة بيانات ذرية (Atomic Transaction)؛ وفي حال انقطاع الطاقة أو حدوث خطأ أثناء الاستعادة، يتم التراجع التلقائي (Rollback) للحفاظ على البيانات النشطة.',
      '3. إذا رغبت في العودة إلى حالة النظام التي سبقت الاستعادة مباشرة، انتقل إلى سجل النسخ الاحتياطية واختر النسخة الموسومة بـ (نسخة أمان تلقائية قبل الاستعادة) واضغط على استعادة.',
      '4. في حال تلف ملف النسخة الاحتياطية أو إدخال كلمة مرور تشفير خاطئة، يكتشف فاحص السلامة (PRAGMA integrity_check & AES-GCM MAC) المشكلة قبل المساس بقاعدة البيانات الحالية.',
    ],
  });
}
