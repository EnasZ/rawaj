import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show QueryRow, Variable;
import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/database/app_database.dart';
import 'package:bizflow/core/error/exceptions.dart';
import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/licensing/domain/entities/license_entities.dart';
import 'package:bizflow/features/licensing/domain/repositories/i_licensing_repository.dart';

/// SQLite + HTTP implementation of the licensing module.
///
/// The local `license_state` row is the source of truth for what the app is
/// allowed to do right now; the server is the source of truth for who is
/// allowed to be active at all. That split is what makes the grace window work
/// when a shop loses internet.
class LicensingRepositoryImpl implements ILicensingRepository {
  final AppDatabase _db;
  final Dio _dio;

  LicensingRepositoryImpl(this._db, {Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 12),
                receiveTimeout: const Duration(seconds: 20),
                headers: {'Content-Type': 'application/json'},
              ),
            );

  @override
  Future<Either<Failure, LicenseStateEntity>> loadState({
    required AccessContext accessContext,
    required String companyId,
  }) async {
    try {
      AuthorizationGuard.enforcePermission(
        accessContext,
        PermissionKeys.licenseManage,
      );
      return Right(await _readState(companyId));
    } on UnauthorizedAccessException catch (e) {
      return Left(
        AuthorizationFailure(
          requiredPermission: PermissionKeys.licenseManage,
          messageAr: e.message,
        ),
      );
    } catch (e) {
      return Left(_dbFailure('ERR_LICENSE_LOAD', e));
    }
  }

  @override
  Future<Either<Failure, LicenseStateEntity>> activate({
    required AccessContext accessContext,
    required String companyId,
    required String licenseKey,
    required String deviceName,
    String? serverBaseUrl,
    int seats = 1,
  }) async {
    try {
      AuthorizationGuard.enforcePermission(
        accessContext,
        PermissionKeys.licenseManage,
      );
      final cleanKey = licenseKey.trim();
      if (cleanKey.isEmpty) {
        return const Left(
          ValidationFailure(
            code: 'ERR_LICENSE_KEY_REQUIRED',
            messageAr: 'كود الترخيص مطلوب.',
            messageEn: 'A license key is required.',
          ),
        );
      }
      final fingerprint = await DeviceFingerprintService.compute(_db);
      final platform = Platform.operatingSystem.toUpperCase();
      final now = DateTime.now().millisecondsSinceEpoch;
      final baseUrl = (serverBaseUrl ?? '').trim();

      if (baseUrl.isEmpty) {
        // Self-hosted activation: no server to verify against, recorded as such.
        await _writeState(
          companyId: companyId,
          licenseKey: cleanKey,
          fingerprint: fingerprint,
          deviceName: deviceName,
          platform: platform,
          status: LicenseStatus.active,
          seatsTotal: seats,
          seatsUsed: 1,
          activatedAt: now,
          lastCheckInAt: now,
          serverVerified: false,
        );
        await _upsertDevice(
          companyId: companyId,
          fingerprint: fingerprint,
          deviceName: deviceName,
          platform: platform,
          status: 'ACTIVE',
          lastSeenAt: now,
          activatedAt: now,
        );
        return Right(await _readState(companyId));
      }

      final response = await _dio.post<Map<String, dynamic>>(
        '$baseUrl/api/v1/licensing/activate',
        data: {
          'company_id': companyId,
          'license_key': cleanKey,
          'device_fingerprint': fingerprint,
          'device_name': deviceName,
          'platform': platform,
          'app_version': '1.0.0',
        },
      );
      final body = response.data ?? const <String, dynamic>{};
      final status = LicenseStatus.fromCode(
        (body['status'] as String?) ?? 'ACTIVE',
      );
      if (status == LicenseStatus.revoked) {
        return const Left(
          ConflictFailure(
            code: 'ERR_LICENSE_REVOKED',
            messageAr: 'هذا الجهاز ملغي على السيرفر ولا يمكن تفعيله.',
            messageEn: 'This device is revoked on the server.',
          ),
        );
      }
      await _writeState(
        companyId: companyId,
        licenseKey: cleanKey,
        fingerprint: fingerprint,
        deviceName: deviceName,
        platform: platform,
        status: status,
        seatsTotal: (body['seats_total'] as num?)?.toInt() ?? seats,
        seatsUsed: (body['seats_used'] as num?)?.toInt() ?? 1,
        activatedAt: now,
        lastCheckInAt: now,
        serverVerified: true,
      );
      await _upsertDevice(
        companyId: companyId,
        fingerprint: fingerprint,
        deviceName: deviceName,
        platform: platform,
        status: 'ACTIVE',
        lastSeenAt: now,
        activatedAt: now,
      );
      await _syncDevicesFromServer(companyId, body['devices']);
      return Right(await _readState(companyId));
    } on UnauthorizedAccessException catch (e) {
      return Left(
        AuthorizationFailure(
          requiredPermission: PermissionKeys.licenseManage,
          messageAr: e.message,
        ),
      );
    } on DioException catch (e) {
      return Left(_networkFailure('ERR_LICENSE_ACTIVATE_NETWORK', e));
    } catch (e) {
      return Left(_dbFailure('ERR_LICENSE_ACTIVATE', e));
    }
  }

  @override
  Future<Either<Failure, LicenseStateEntity>> checkIn({
    required AccessContext accessContext,
    required String companyId,
    String? serverBaseUrl,
  }) async {
    try {
      AuthorizationGuard.enforcePermission(
        accessContext,
        PermissionKeys.licenseManage,
      );
      final current = await _readState(companyId);
      final baseUrl = (serverBaseUrl ?? '').trim();
      if (baseUrl.isEmpty || !current.serverVerified) {
        // Nothing to check in against; the local grace window keeps applying.
        return Right(current);
      }
      final fingerprint = await DeviceFingerprintService.compute(_db);
      final response = await _dio.post<Map<String, dynamic>>(
        '$baseUrl/api/v1/licensing/check-in',
        data: {
          'company_id': companyId,
          'device_fingerprint': fingerprint,
        },
      );
      final body = response.data ?? const <String, dynamic>{};
      final status = LicenseStatus.fromCode(
        (body['status'] as String?) ?? 'ACTIVE',
      );
      final now = DateTime.now().millisecondsSinceEpoch;
      await _writeState(
        companyId: companyId,
        licenseKey: current.licenseKey,
        fingerprint: fingerprint,
        deviceName: current.deviceName ?? '',
        platform: current.devicePlatform ?? '',
        status: status,
        seatsTotal: (body['seats_total'] as num?)?.toInt() ?? current.seatsTotal,
        seatsUsed: (body['seats_used'] as num?)?.toInt() ?? current.seatsUsed,
        activatedAt: current.activatedAt,
        lastCheckInAt: status == LicenseStatus.revoked ? current.lastCheckInAt : now,
        serverVerified: true,
        lastError: null,
      );
      await _syncDevicesFromServer(companyId, body['devices']);
      return Right(await _readState(companyId));
    } on UnauthorizedAccessException catch (e) {
      return Left(
        AuthorizationFailure(
          requiredPermission: PermissionKeys.licenseManage,
          messageAr: e.message,
        ),
      );
    } on DioException catch (e) {
      // Offline is not a failure of the license: keep the local state and let
      // the grace window decide. The error is surfaced for the UI only.
      final current = await _readState(companyId);
      await _writeState(
        companyId: companyId,
        licenseKey: current.licenseKey,
        fingerprint: current.deviceFingerprint,
        deviceName: current.deviceName ?? '',
        platform: current.devicePlatform ?? '',
        status: current.storedStatus,
        seatsTotal: current.seatsTotal,
        seatsUsed: current.seatsUsed,
        activatedAt: current.activatedAt,
        lastCheckInAt: current.lastCheckInAt,
        serverVerified: current.serverVerified,
        lastError: _networkFailure('ERR_LICENSE_CHECKIN_NETWORK', e).messageAr,
      );
      return Right(await _readState(companyId));
    } catch (e) {
      return Left(_dbFailure('ERR_LICENSE_CHECKIN', e));
    }
  }

  @override
  Future<Either<Failure, List<LicenseDeviceEntity>>> listDevices({
    required AccessContext accessContext,
    required String companyId,
  }) async {
    try {
      AuthorizationGuard.enforcePermission(
        accessContext,
        PermissionKeys.licenseManage,
      );
      final rows = await _db.customSelect(
        '''
        SELECT * FROM license_devices
        WHERE company_id = ?
        ORDER BY last_seen_at DESC;
        ''',
        variables: [Variable.withString(companyId)],
      ).get();
      return Right([
        for (final row in rows)
          LicenseDeviceEntity(
            deviceFingerprint: row.read<String>('device_fingerprint'),
            deviceName: row.read<String>('device_name'),
            platform: row.read<String>('device_platform'),
            appVersion: row.read<String>('app_version'),
            status: row.read<String>('status'),
            lastSeenAt: row.read<int?>('last_seen_at'),
            activatedAt: row.read<int?>('activated_at'),
            revokedAt: row.read<int?>('revoked_at'),
            revocationReason: row.read<String?>('revocation_reason'),
          ),
      ]);
    } on UnauthorizedAccessException catch (e) {
      return Left(
        AuthorizationFailure(
          requiredPermission: PermissionKeys.licenseManage,
          messageAr: e.message,
        ),
      );
    } catch (e) {
      return Left(_dbFailure('ERR_LICENSE_DEVICES_LOAD', e));
    }
  }

  @override
  Future<Either<Failure, Unit>> revokeDevice({
    required AccessContext accessContext,
    required String companyId,
    required String deviceFingerprint,
    String? serverBaseUrl,
    String? reason,
  }) async {
    try {
      AuthorizationGuard.enforcePermission(
        accessContext,
        PermissionKeys.licenseManage,
      );
      final baseUrl = (serverBaseUrl ?? '').trim();
      if (baseUrl.isNotEmpty) {
        await _dio.post<Map<String, dynamic>>(
          '$baseUrl/api/v1/licensing/devices/revoke',
          data: {
            'company_id': companyId,
            'device_fingerprint': deviceFingerprint,
            'reason': reason ?? 'Revoked by owner',
          },
        );
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.customStatement(
        '''
        UPDATE license_devices
        SET status = 'REVOKED', revoked_at = ?, revocation_reason = ?, updated_at = ?
        WHERE company_id = ? AND device_fingerprint = ?;
        ''',
        [now, reason ?? 'Revoked by owner', now, companyId, deviceFingerprint],
      );
      return const Right(unit);
    } on UnauthorizedAccessException catch (e) {
      return Left(
        AuthorizationFailure(
          requiredPermission: PermissionKeys.licenseManage,
          messageAr: e.message,
        ),
      );
    } on DioException catch (e) {
      return Left(_networkFailure('ERR_LICENSE_REVOKE_NETWORK', e));
    } catch (e) {
      return Left(_dbFailure('ERR_LICENSE_REVOKE', e));
    }
  }

  // ----------------------------------------------------------------- helpers

  Future<LicenseStateEntity> _readState(String companyId) async {
    final rows = await _db.customSelect(
      'SELECT * FROM license_state WHERE company_id = ? LIMIT 1;',
      variables: [Variable.withString(companyId)],
    ).get();
    if (rows.isEmpty) {
      final fingerprint = await DeviceFingerprintService.compute(_db);
      return LicenseStateEntity(
        companyId: companyId,
        deviceFingerprint: fingerprint,
      );
    }
    final row = rows.first;
    return LicenseStateEntity(
      companyId: row.read<String>('company_id'),
      licenseKey: row.read<String?>('license_key'),
      deviceFingerprint: row.read<String>('device_fingerprint'),
      deviceName: row.read<String?>('device_name'),
      devicePlatform: row.read<String?>('device_platform'),
      storedStatus: LicenseStatus.fromCode(row.read<String>('status')),
      seatsTotal: row.read<int>('seats_total'),
      seatsUsed: row.read<int>('seats_used'),
      activatedAt: row.read<int?>('activated_at'),
      lastCheckInAt: row.read<int?>('last_check_in_at'),
      graceDays: row.read<int>('grace_days'),
      lastError: row.read<String?>('last_error'),
      serverVerified: (row.read<String?>('server_signature') ?? '').isNotEmpty,
    );
  }

  Future<void> _writeState({
    required String companyId,
    String? licenseKey,
    required String fingerprint,
    required String deviceName,
    required String platform,
    required LicenseStatus status,
    required int seatsTotal,
    required int seatsUsed,
    int? activatedAt,
    int? lastCheckInAt,
    required bool serverVerified,
    String? lastError,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.customStatement(
      '''
      INSERT INTO license_state (
        id, company_id, license_key, device_fingerprint, device_name, device_platform,
        status, seats_total, seats_used, activated_at, last_check_in_at,
        grace_days, last_error, server_signature, created_at, updated_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 7, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        license_key = excluded.license_key,
        device_fingerprint = excluded.device_fingerprint,
        device_name = excluded.device_name,
        device_platform = excluded.device_platform,
        status = excluded.status,
        seats_total = excluded.seats_total,
        seats_used = excluded.seats_used,
        activated_at = COALESCE(excluded.activated_at, license_state.activated_at),
        last_check_in_at = COALESCE(excluded.last_check_in_at, license_state.last_check_in_at),
        last_error = excluded.last_error,
        server_signature = excluded.server_signature,
        updated_at = excluded.updated_at;
      ''',
      [
        companyId,
        companyId,
        licenseKey,
        fingerprint,
        deviceName,
        platform,
        status.code,
        seatsTotal,
        seatsUsed,
        activatedAt,
        lastCheckInAt,
        lastError,
        serverVerified ? 'VERIFIED' : '',
        now,
        now,
      ],
    );
  }

  Future<void> _upsertDevice({
    required String companyId,
    required String fingerprint,
    required String deviceName,
    required String platform,
    required String status,
    int? lastSeenAt,
    int? activatedAt,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.customStatement(
      '''
      INSERT INTO license_devices (
        id, company_id, device_fingerprint, device_name, device_platform,
        app_version, status, activated_at, last_seen_at, created_at, updated_at
      ) VALUES (?, ?, ?, ?, ?, '1.0.0', ?, ?, ?, ?, ?)
      ON CONFLICT(company_id, device_fingerprint) DO UPDATE SET
        device_name = excluded.device_name,
        device_platform = excluded.device_platform,
        status = excluded.status,
        last_seen_at = COALESCE(excluded.last_seen_at, license_devices.last_seen_at),
        updated_at = excluded.updated_at;
      ''',
      [
        '$companyId:$fingerprint',
        companyId,
        fingerprint,
        deviceName,
        platform,
        status,
        activatedAt,
        lastSeenAt,
        now,
        now,
      ],
    );
  }

  Future<void> _syncDevicesFromServer(String companyId, Object? devices) async {
    if (devices is! List) return;
    for (final entry in devices) {
      if (entry is! Map) continue;
      final fingerprint = entry['device_fingerprint']?.toString() ?? '';
      if (fingerprint.isEmpty) continue;
      await _upsertDevice(
        companyId: companyId,
        fingerprint: fingerprint,
        deviceName: entry['device_name']?.toString() ?? '',
        platform: entry['platform']?.toString() ?? '',
        status: entry['status']?.toString() ?? 'ACTIVE',
        lastSeenAt: (entry['last_seen_at_ms'] as num?)?.toInt(),
        activatedAt: (entry['activated_at_ms'] as num?)?.toInt(),
      );
    }
  }

  DatabaseFailure _dbFailure(String code, Object error) {
    return DatabaseFailure(
      code: code,
      messageAr: 'تعذر تنفيذ عملية الترخيص على قاعدة البيانات المحلية.',
      messageEn: 'Local license operation failed: $error',
    );
  }

  Failure _networkFailure(String code, DioException error) {
    final isOffline = error.type == DioExceptionType.connectionError ||
        error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.receiveTimeout;
    return ConflictFailure(
      code: code,
      messageAr: isOffline
          ? 'مفيش اتصال بسيرفر الترخيص. التطبيق شغال بفترة السماح لحد ما الاتصال يرجع.'
          : 'سيرفر الترخيص رفض الطلب: ${error.response?.statusCode ?? error.message}',
      messageEn: 'Licensing server call failed: ${error.message}',
    );
  }
}

/// Small helper so callers can read a row without importing drift.
typedef LicenseRow = QueryRow;
