import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:fpdart/fpdart.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:googleapis_auth/googleapis_auth.dart' as auth;

import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/features/backup_and_restore/domain/entities/backup_entities.dart';

/// Abstraction for optional Google Drive v3 off-site backup integration.
///
/// GOOGLE DRIVE RULES ENFORCED:
/// - Uses official Google Drive API v3 and OAuth2 Bearer credentials (`AuthClient`).
/// - Never accepts or stores Google account passwords.
/// - Never mandatory for local operation.
/// - Checks storage quota (`about.get`) before uploading; does not assume free storage.
/// - Never claims an upload succeeded unless verified (`driveFileId` non-empty and
///   remote `sizeBytes == localFileSizeBytes`).
abstract class IGoogleDriveBackupClient {
  /// Returns true if an authenticated OAuth2 session / token is currently configured.
  bool get isAuthenticated;

  /// Configures the client with an OAuth2 access token (never a raw password).
  void configureOAuthAccessToken({
    required String accessToken,
    required DateTime expiryUtc,
    String? accountEmail,
  });

  /// Clears the active OAuth2 token from memory.
  void disconnect();

  /// Queries Google Drive `about.get` for current storage quota and user email.
  Future<Either<Failure, GoogleDriveStorageQuota>> getStorageQuota();

  /// Uploads a verified local backup artifact to Google Drive with progress reporting
  /// and post-upload verification.
  Future<Either<Failure, GoogleDriveRemoteBackupFile>> uploadBackupFile({
    required File localBackupFile,
    required String remoteFileName,
    required String companyId,
    required String sha256Checksum,
    required bool isEncrypted,
    void Function(BackupOperationProgress progress)? onProgress,
  });

  /// Lists BizFlow backup files stored in the user's Google Drive for [companyId].
  Future<Either<Failure, List<GoogleDriveRemoteBackupFile>>> listRemoteBackups({
    required String companyId,
  });

  /// Downloads a remote backup file from Google Drive to [destinationFile] with progress reporting.
  Future<Either<Failure, File>> downloadBackupFile({
    required String driveFileId,
    required File destinationFile,
    void Function(BackupOperationProgress progress)? onProgress,
  });
}

/// Official Google Drive API v3 implementation using `package:googleapis/drive/v3.dart`
/// and `package:googleapis_auth/googleapis_auth.dart`.
class GoogleapisDriveBackupClientImpl implements IGoogleDriveBackupClient {
  static const String driveScope = drive.DriveApi.driveFileScope;
  static const String backupFolderName = 'BizFlow_ERP_Backups';

  auth.AccessCredentials? _credentials;
  String? _accountEmail;
  final auth.AuthClient Function(auth.AccessCredentials credentials)?
      _authClientFactory;

  GoogleapisDriveBackupClientImpl({
    auth.AuthClient Function(auth.AccessCredentials credentials)?
        authClientFactory,
  }) : _authClientFactory = authClientFactory;

  @override
  bool get isAuthenticated {
    if (_credentials == null) return false;
    final token = _credentials!.accessToken;
    if (token.data.trim().isEmpty) return false;
    return token.expiry.isAfter(DateTime.now().toUtc());
  }

  @override
  void configureOAuthAccessToken({
    required String accessToken,
    required DateTime expiryUtc,
    String? accountEmail,
  }) {
    final trimmed = accessToken.trim();
    if (trimmed.isEmpty) {
      _credentials = null;
      _accountEmail = null;
      return;
    }
    _credentials = auth.AccessCredentials(
      auth.AccessToken('Bearer', trimmed, expiryUtc.toUtc()),
      null,
      const [driveScope],
    );
    _accountEmail = accountEmail;
  }

  @override
  void disconnect() {
    _credentials = null;
    _accountEmail = null;
  }

  Either<Failure, auth.AccessCredentials> _requireValidCredentials() {
    if (_credentials == null || _credentials!.accessToken.data.trim().isEmpty) {
      return const Left(
        AuthenticationFailure(
          code: 'ERR_DRIVE_MISSING_CREDENTIALS',
          messageAr:
              'لم يتم ربط حساب Google Drive أو أن رمز المصادقة (OAuth2 Token) غير متوفر.',
          messageEn:
              'Google Drive OAuth2 credentials are missing. Connect Google Drive first.',
        ),
      );
    }
    if (!_credentials!.accessToken.expiry.isAfter(DateTime.now().toUtc())) {
      return const Left(
        AuthenticationFailure(
          code: 'ERR_DRIVE_TOKEN_EXPIRED',
          messageAr:
              'انتهت صلاحية جلسة مصادقة Google Drive؛ يرجى إعادة المصادقة.',
          messageEn: 'Google Drive OAuth2 token has expired; please re-authenticate.',
        ),
      );
    }
    return Right(_credentials!);
  }

  @override
  Future<Either<Failure, GoogleDriveStorageQuota>> getStorageQuota() async {
    final credCheck = _requireValidCredentials();
    if (credCheck.isLeft()) {
      return Left(credCheck.getLeft().toNullable()!);
    }
    final factory = _authClientFactory;
    if (factory == null) {
      return const Left(
        AuthenticationFailure(
          code: 'ERR_DRIVE_HTTP_CLIENT_UNAVAILABLE',
          messageAr:
              'عميل شبكة Google Drive OAuth2 غير مهيأ في هذه البيئة المحلية.',
          messageEn: 'Google Drive OAuth2 HTTP client is not initialized.',
        ),
      );
    }

    final client = factory(credCheck.getRight().toNullable()!);
    try {
      final api = drive.DriveApi(client);
      final about = await api.about.get($fields: 'user,storageQuota');
      final limitStr = about.storageQuota?.limit;
      final usageStr = about.storageQuota?.usage;
      final limitBytes = limitStr != null ? int.tryParse(limitStr) : null;
      final usageBytes = usageStr != null ? (int.tryParse(usageStr) ?? 0) : 0;

      return Right(
        GoogleDriveStorageQuota(
          accountEmail:
              about.user?.emailAddress ?? _accountEmail ?? 'unknown@google.com',
          limitBytes: limitBytes,
          usageBytes: usageBytes,
        ),
      );
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_DRIVE_API_QUOTA_CHECK_FAILED',
          messageAr: 'تعذر التحقق من مساحة التخزين في Google Drive: $e',
          messageEn: 'Failed to query Google Drive storage quota: $e',
        ),
      );
    } finally {
      client.close();
    }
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
    final credCheck = _requireValidCredentials();
    if (credCheck.isLeft()) {
      return Left(credCheck.getLeft().toNullable()!);
    }

    if (!await localBackupFile.exists()) {
      return const Left(
        ValidationFailure(
          code: 'ERR_LOCAL_BACKUP_FILE_MISSING',
          messageAr: 'ملف النسخة الاحتياطية المحلي غير موجود لرفعه إلى Google Drive.',
          messageEn: 'Local backup file does not exist for Google Drive upload.',
        ),
      );
    }

    final localBytesLength = await localBackupFile.length();
    if (localBytesLength <= 0) {
      return const Left(
        ValidationFailure(
          code: 'ERR_EMPTY_BACKUP_FILE',
          messageAr: 'لا يمكن رفع ملف نسخة احتياطية فارغ إلى Google Drive.',
          messageEn: 'Cannot upload an empty backup file to Google Drive.',
        ),
      );
    }

    // Check quota first — never assume every company has sufficient free storage
    final quotaRes = await getStorageQuota();
    if (quotaRes.isLeft()) {
      return Left(quotaRes.getLeft().toNullable()!);
    }
    final quota = quotaRes.getRight().toNullable()!;
    if (!quota.hasEnoughSpaceFor(localBytesLength)) {
      return Left(
        ValidationFailure(
          code: 'ERR_DRIVE_QUOTA_EXCEEDED',
          messageAr:
              'مساحة التخزين المتبقية في Google Drive (${quota.availableBytes ?? 0} بايت) غير كافية لحجم النسخة الاحتياطية ($localBytesLength بايت).',
          messageEn:
              'Insufficient free Google Drive storage for backup upload.',
        ),
      );
    }

    final factory = _authClientFactory;
    if (factory == null) {
      return const Left(
        AuthenticationFailure(
          code: 'ERR_DRIVE_HTTP_CLIENT_UNAVAILABLE',
          messageAr: 'عميل شبكة Google Drive غير مهيأ.',
          messageEn: 'Google Drive HTTP client is not initialized.',
        ),
      );
    }

    final client = factory(credCheck.getRight().toNullable()!);
    try {
      final api = drive.DriveApi(client);
      final fileMetadata = drive.File()
        ..name = remoteFileName
        ..description = 'BizFlow SQLite Consistent Backup'
        ..appProperties = {
          'companyId': companyId,
          'sha256': sha256Checksum,
          'isEncrypted': isEncrypted ? '1' : '0',
        };

      int sentBytes = 0;
      onProgress?.call(
        BackupOperationProgress(
          stageCode: 'DRIVE_UPLOAD_STARTING',
          stageDescriptionAr: 'جاري بدء رفع النسخة الاحتياطية إلى Google Drive...',
          bytesTransferred: 0,
          totalBytes: localBytesLength,
        ),
      );

      final byteStream = localBackupFile.openRead().transform<List<int>>(
        StreamTransformer<List<int>, List<int>>.fromHandlers(
          handleData: (chunk, sink) {
            sentBytes += chunk.length;
            onProgress?.call(
              BackupOperationProgress(
                stageCode: 'DRIVE_UPLOADING',
                stageDescriptionAr:
                    'جاري رفع النسخة الاحتياطية إلى Google Drive...',
                bytesTransferred: sentBytes,
                totalBytes: localBytesLength,
              ),
            );
            sink.add(chunk);
          },
        ),
      );

      final media = drive.Media(byteStream, localBytesLength);
      final uploaded = await api.files.create(
        fileMetadata,
        uploadMedia: media,
        $fields: 'id,name,size,md5Checksum,createdTime,appProperties',
      );

      final uploadedId = uploaded.id;
      final uploadedSize =
          uploaded.size != null ? int.tryParse(uploaded.size!) : null;

      // CRITICAL RULE: Do not claim that an upload succeeded unless it was verified.
      if (uploadedId == null ||
          uploadedId.trim().isEmpty ||
          uploadedSize == null ||
          uploadedSize != localBytesLength) {
        return const Left(
          DatabaseFailure(
            code: 'ERR_DRIVE_UPLOAD_UNVERIFIED',
            messageAr:
                'فشل التحقق من اكتمال رفع النسخة الاحتياطية إلى Google Drive (عدم تطابق الحجم أو المعرف).',
            messageEn:
                'Google Drive upload verification failed (missing file ID or size mismatch).',
          ),
        );
      }

      onProgress?.call(
        BackupOperationProgress(
          stageCode: 'DRIVE_UPLOAD_VERIFIED',
          stageDescriptionAr:
              'تم التحقق من اكتمال رفع النسخة الاحتياطية إلى Google Drive بنجاح.',
          bytesTransferred: localBytesLength,
          totalBytes: localBytesLength,
        ),
      );

      return Right(
        GoogleDriveRemoteBackupFile(
          driveFileId: uploadedId,
          fileName: uploaded.name ?? remoteFileName,
          sizeBytes: uploadedSize,
          md5Checksum: uploaded.md5Checksum,
          createdAtEpochMs: uploaded.createdTime?.millisecondsSinceEpoch ??
              DateTime.now().millisecondsSinceEpoch,
          appProperties: <String, String>{
            for (final e
                in (uploaded.appProperties ?? const <String, String?>{}).entries)
              if (e.value != null) e.key: e.value!,
          },
        ),
      );
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_DRIVE_UPLOAD_FAILED',
          messageAr: 'حدث خطأ أثناء رفع النسخة الاحتياطية إلى Google Drive: $e',
          messageEn: 'Google Drive backup upload failed: $e',
        ),
      );
    } finally {
      client.close();
    }
  }

  @override
  Future<Either<Failure, List<GoogleDriveRemoteBackupFile>>> listRemoteBackups({
    required String companyId,
  }) async {
    final credCheck = _requireValidCredentials();
    if (credCheck.isLeft()) {
      return Left(credCheck.getLeft().toNullable()!);
    }
    final factory = _authClientFactory;
    if (factory == null) {
      return const Left(
        AuthenticationFailure(
          code: 'ERR_DRIVE_HTTP_CLIENT_UNAVAILABLE',
          messageAr: 'عميل شبكة Google Drive غير مهيأ.',
          messageEn: 'Google Drive HTTP client is not initialized.',
        ),
      );
    }

    final client = factory(credCheck.getRight().toNullable()!);
    try {
      final api = drive.DriveApi(client);
      final fileList = await api.files.list(
        q: "trashed = false and appProperties has { key='companyId' and value='$companyId' }",
        orderBy: 'createdTime desc',
        $fields: 'files(id,name,size,md5Checksum,createdTime,appProperties)',
      );

      final items = <GoogleDriveRemoteBackupFile>[];
      for (final f in fileList.files ?? const <drive.File>[]) {
        if (f.id == null) continue;
        items.add(
          GoogleDriveRemoteBackupFile(
            driveFileId: f.id!,
            fileName: f.name ?? 'bizflow_backup.db',
            sizeBytes: f.size != null ? (int.tryParse(f.size!) ?? 0) : 0,
            md5Checksum: f.md5Checksum,
            createdAtEpochMs: f.createdTime?.millisecondsSinceEpoch ?? 0,
            appProperties: <String, String>{
              for (final e
                  in (f.appProperties ?? const <String, String?>{}).entries)
                if (e.value != null) e.key: e.value!,
            },
          ),
        );
      }
      return Right(items);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_DRIVE_LIST_FAILED',
          messageAr: 'تعذر جلب قائمة النسخ الاحتياطية من Google Drive: $e',
          messageEn: 'Failed to list remote backups from Google Drive: $e',
        ),
      );
    } finally {
      client.close();
    }
  }

  @override
  Future<Either<Failure, File>> downloadBackupFile({
    required String driveFileId,
    required File destinationFile,
    void Function(BackupOperationProgress progress)? onProgress,
  }) async {
    final credCheck = _requireValidCredentials();
    if (credCheck.isLeft()) {
      return Left(credCheck.getLeft().toNullable()!);
    }
    final factory = _authClientFactory;
    if (factory == null) {
      return const Left(
        AuthenticationFailure(
          code: 'ERR_DRIVE_HTTP_CLIENT_UNAVAILABLE',
          messageAr: 'عميل شبكة Google Drive غير مهيأ.',
          messageEn: 'Google Drive HTTP client is not initialized.',
        ),
      );
    }

    final client = factory(credCheck.getRight().toNullable()!);
    try {
      final api = drive.DriveApi(client);
      final meta = await api.files.get(
        driveFileId,
        $fields: 'id,name,size',
      ) as drive.File;
      final expectedBytes =
          meta.size != null ? (int.tryParse(meta.size!) ?? 0) : 0;

      final media = await api.files.get(
        driveFileId,
        downloadOptions: drive.DownloadOptions.fullMedia,
      ) as drive.Media;

      if (!await destinationFile.parent.exists()) {
        await destinationFile.parent.create(recursive: true);
      }

      final builder = BytesBuilder(copy: false);
      int received = 0;
      await for (final chunk in media.stream) {
        builder.add(chunk);
        received += chunk.length;
        onProgress?.call(
          BackupOperationProgress(
            stageCode: 'DRIVE_DOWNLOADING',
            stageDescriptionAr:
                'جاري تنزيل النسخة الاحتياطية من Google Drive...',
            bytesTransferred: received,
            totalBytes: expectedBytes > 0 ? expectedBytes : received,
          ),
        );
      }

      final bytes = builder.takeBytes();
      if (expectedBytes > 0 && bytes.length != expectedBytes) {
        return const Left(
          DatabaseFailure(
            code: 'ERR_DRIVE_DOWNLOAD_INCOMPLETE',
            messageAr:
                'لم يكتمل تنزيل ملف النسخة الاحتياطية من Google Drive بالكامل.',
            messageEn:
                'Downloaded backup file size does not match expected Drive file size.',
          ),
        );
      }

      await destinationFile.writeAsBytes(bytes, flush: true);
      return Right(destinationFile);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_DRIVE_DOWNLOAD_FAILED',
          messageAr: 'تعذر تنزيل النسخة الاحتياطية من Google Drive: $e',
          messageEn: 'Failed to download backup file from Google Drive: $e',
        ),
      );
    } finally {
      client.close();
    }
  }
}
