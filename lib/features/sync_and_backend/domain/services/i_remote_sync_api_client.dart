import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/core/utils/id_generator.dart';
import 'package:bizflow/features/pos_and_sales/domain/services/invoice_numbering.dart';
import 'package:bizflow/features/sync_and_backend/domain/services/sync_alignment_policy.dart';

/// Remote payload returned when registering a device with the central server.
class RemoteDeviceAuthSession {
  final String accessToken;
  final String companyId;
  final String branchId;
  final String deviceId;
  final String userId;
  final String roleCode;
  final int serverTimeMs;

  /// Prefix the server assigned to this device for offline invoice numbering.
  /// Null when the server did not send one, in which case the app falls back to
  /// the branch prefix.
  final String? invoicePrefix;

  const RemoteDeviceAuthSession({
    required this.accessToken,
    required this.companyId,
    required this.branchId,
    required this.deviceId,
    required this.userId,
    required this.roleCode,
    required this.serverTimeMs,
    this.invoicePrefix,
  });
}

/// Result for an individual operation pushed to the central server.
class RemoteOperationPushResult {
  final String operationId;
  final String idempotencyKey;
  final String status; // 'ACKED', 'CONFLICT', 'DEPENDENCY_MISSING_RETRYABLE', 'REJECTED_FORBIDDEN', 'REJECTED_VALIDATION'
  final int appliedSyncVersion;
  final int? serverSequence;
  final int serverReceivedAtMs;
  final bool idempotentReplay;
  final String? conflictId;
  final String? conflictCode;
  final Map<String, dynamic>? serverSnapshot;
  final String? errorCode;
  final String? errorMessage;

  const RemoteOperationPushResult({
    required this.operationId,
    required this.idempotencyKey,
    required this.status,
    required this.appliedSyncVersion,
    this.serverSequence,
    required this.serverReceivedAtMs,
    this.idempotentReplay = false,
    this.conflictId,
    this.conflictCode,
    this.serverSnapshot,
    this.errorCode,
    this.errorMessage,
  });
}

class RemotePushBatchResponse {
  final String companyId;
  final String deviceId;
  final int serverReceivedAtMs;
  final int serverWatermarkSequence;
  final List<RemoteOperationPushResult> results;

  const RemotePushBatchResponse({
    required this.companyId,
    required this.deviceId,
    required this.serverReceivedAtMs,
    required this.serverWatermarkSequence,
    required this.results,
  });
}

class RemotePulledEvent {
  final int serverSequence;
  final String operationId;
  final String idempotencyKey;
  final String companyId;
  final String branchId;
  final String sourceDeviceId;
  final String actorUserId;
  final String entityType;
  final String entityId;
  final String operationType;
  final int appliedSyncVersion;
  final Map<String, dynamic> payload;
  final int clientCreatedAtMs;
  final int serverReceivedAtMs;

  const RemotePulledEvent({
    required this.serverSequence,
    required this.operationId,
    required this.idempotencyKey,
    required this.companyId,
    required this.branchId,
    required this.sourceDeviceId,
    required this.actorUserId,
    required this.entityType,
    required this.entityId,
    required this.operationType,
    required this.appliedSyncVersion,
    required this.payload,
    required this.clientCreatedAtMs,
    required this.serverReceivedAtMs,
  });
}

class RemotePullDeltaResponse {
  final String companyId;
  final int sinceSequence;
  final int nextCursorSequence;
  final List<RemotePulledEvent> events;
  final List<Map<String, dynamic>> openConflicts;
  final int serverTimeMs;

  const RemotePullDeltaResponse({
    required this.companyId,
    required this.sinceSequence,
    required this.nextCursorSequence,
    required this.events,
    required this.openConflicts,
    required this.serverTimeMs,
  });
}

/// Abstraction for communicating with the Central Multi-Branch Synchronization API.
abstract interface class IRemoteSyncApiClient {
  Future<Either<Failure, RemoteDeviceAuthSession>> registerDevice({
    required AccessContext actorContext,
    required String serverBaseUrl,
    required String deviceId,
    required String branchId,
    required String deviceName,
    required String platform,
    required String appVersion,
  });

  Future<Either<Failure, Unit>> revokeDevice({
    required AccessContext actorContext,
    required String targetDeviceId,
    required String reason,
  });

  Future<Either<Failure, RemotePushBatchResponse>> pushOperations({
    required AccessContext actorContext,
    required String sourceDeviceId,
    required List<Map<String, dynamic>> operations,
  });

  Future<Either<Failure, RemotePullDeltaResponse>> pullEvents({
    required AccessContext actorContext,
    required String sourceDeviceId,
    required int sinceSequence,
    String? branchId,
  });

  Future<Either<Failure, Map<String, dynamic>>> resolveConflictOnServer({
    required AccessContext actorContext,
    required String sourceDeviceId,
    required String conflictId,
    required String resolutionStrategy,
    Map<String, dynamic>? mergedPayload,
    required String notes,
  });
}

/// Production Dio HTTP client for communicating with the Python/FastAPI Central Backend over HTTPS.
/// Implements Dio Interceptors for HTTPS verification, Bearer token management, and safe Failure mapping.
class DioRemoteSyncApiClient implements IRemoteSyncApiClient {
  final Dio _dio;
  final bool enforceHttps;
  String? _activeBearerToken;
  String? _activeDeviceId;

  DioRemoteSyncApiClient({
    Dio? dio,
    String baseUrl = 'https://sync.bizflow.local',
    this.enforceHttps = true,
  }) : _dio = dio ??
            Dio(
              BaseOptions(
                baseUrl: baseUrl,
                connectTimeout: const Duration(seconds: 15),
                receiveTimeout: const Duration(seconds: 30),
                headers: {'Content-Type': 'application/json'},
              ),
            ) {
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (enforceHttps && !options.uri.isScheme('HTTPS')) {
            return handler.reject(
              DioException(
                requestOptions: options,
                type: DioExceptionType.badCertificate,
                error: 'ERR_HTTPS_REQUIRED: Remote synchronization requires HTTPS.',
              ),
            );
          }
          if (_activeBearerToken != null && _activeBearerToken!.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $_activeBearerToken';
          }
          if (_activeDeviceId != null && _activeDeviceId!.isNotEmpty) {
            options.headers['X-BizFlow-Device-Id'] = _activeDeviceId;
          }
          handler.next(options);
        },
      ),
    );
  }

  void setSessionCredentials({
    required String bearerToken,
    required String deviceId,
  }) {
    _activeBearerToken = bearerToken;
    _activeDeviceId = deviceId;
  }

  Failure _mapDioException(DioException e) {
    if (e.error.toString().contains('ERR_HTTPS_REQUIRED')) {
      return const ValidationFailure(
        code: 'ERR_HTTPS_REQUIRED',
        messageAr: 'يجب استخدام اتصال آمن ومشفر (HTTPS) للمزامنة مع الخادم المركزي.',
        messageEn: 'HTTPS transport is mandatory for central server synchronization.',
      );
    }
    final statusCode = e.response?.statusCode;
    final data = e.response?.data;
    final errCode = data is Map ? (data['error_code']?.toString() ?? 'ERR_HTTP_$statusCode') : 'ERR_NETWORK_TIMEOUT';
    final errMsg = data is Map ? (data['message']?.toString() ?? e.message ?? 'Network error') : (e.message ?? 'Network error');

    if (DeviceInvoiceNumbering.isDuplicateInvoiceNumber(errCode)) {
      // The invoice data is fine; only its number is already taken (another
      // device used it). This is reported as a conflict with its own code so it
      // is never mistaken for a validation failure.
      return ConflictFailure(
        code: InvoiceNumberingCodes.duplicateInvoiceNumber,
        messageAr:
            'رقم الفاتورة مستخدم بالفعل على الخادم ($errMsg). لم تُحذف الفاتورة، ولم يُعد ترقيمها تلقائيًا. '
            'راجعي الرقم في شاشة المزامنة ثم أعيدي إرسالها برقم جديد.',
        messageEn:
            'The invoice number is already taken on the server ($errMsg). The invoice was kept and '
            'was not renumbered automatically. Check it in the sync screen and resend it with a new number.',
      );
    }
    if (errCode == BackendRuleCodes.saleTotalsMismatch) {
      return const ValidationFailure(
        code: BackendRuleCodes.saleTotalsMismatch,
        messageAr:
            'رفض الخادم الفاتورة: إجمالي الفاتورة لا يطابق مجموع بنودها (الفارق أكبر من وحدة نقدية صغرى لكل بند). '
            'الفاتورة محفوظة محليًا ولم تُحذف؛ راجعي الخصم والضريبة ثم أعيدي إرسالها.',
        messageEn:
            'The server rejected the invoice: the header totals do not match the invoice lines '
            '(tolerance is one minor unit per line). The invoice is kept locally; review its discount '
            'and tax, then resend it.',
      );
    }
    if (statusCode == 401) {
      return AuthenticationFailure(
        code: errCode,
        messageAr: 'فشل المصادقة مع الخادم المركزي: $errMsg',
        messageEn: 'Central server authentication failed: $errMsg',
      );
    }
    if (statusCode == 403) {
      final isDeviceRevoked = errCode.toUpperCase().contains('DEVICE');
      // A permission rejection is a normal answer from the server, not a
      // transport problem: the operation stays queued and goes out again once
      // the permission is restored. Signing in again does not help and must not
      // be suggested.
      return AuthorizationFailure(
        requiredPermission: errCode,
        messageAr: isDeviceRevoked
            ? 'ألغى الخادم صلاحية هذا الجهاز. أعد تسجيل الجهاز ثم شغّلي المزامنة مرة أخرى.'
            : 'رفض الخادم العملية لأن الصلاحية ($errCode) غير موجودة لهذا المستخدم على الخادم. '
                'العملية محفوظة ولم تُحذف وستُرفع بعد إعادة منح الصلاحية. لا حاجة لتسجيل الدخول من جديد.',
        messageEn: isDeviceRevoked
            ? 'The server revoked this device. Register the device again, then run the sync.'
            : 'The server rejected the operation because permission ($errCode) is no longer granted '
                'to this user on the server. The operation is kept and will be pushed once the '
                'permission is restored. Signing in again is not required.',
      );
    }
    return DatabaseFailure(
      code: errCode,
      messageAr: 'تعذر الاتصال بالخادم المركزي للمزامنة: $errMsg',
      messageEn: 'Central sync server communication error: $errMsg',
    );
  }

  @override
  Future<Either<Failure, RemoteDeviceAuthSession>> registerDevice({
    required AccessContext actorContext,
    required String serverBaseUrl,
    required String deviceId,
    required String branchId,
    required String deviceName,
    required String platform,
    required String appVersion,
  }) async {
    try {
      if (enforceHttps && !Uri.parse(serverBaseUrl).isScheme('HTTPS')) {
        return const Left(
          ValidationFailure(
            code: 'ERR_HTTPS_REQUIRED',
            messageAr: 'عنوان الخادم المركزي يجب أن يبدأ بـ https://',
            messageEn: 'Central server URL must use https://',
          ),
        );
      }
      _dio.options.baseUrl = serverBaseUrl;
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/v1/devices/register',
        data: {
          'company_id': actorContext.actorCompanyId,
          'user_id': actorContext.actorUserId,
          'device_id': deviceId,
          'branch_id': branchId,
          'device_name': deviceName,
          'platform': platform,
          'app_version': appVersion,
        },
      );
      final body = response.data ?? {};
      final token = body['access_token']?.toString() ?? '';
      setSessionCredentials(bearerToken: token, deviceId: deviceId);
      return Right(
        RemoteDeviceAuthSession(
          accessToken: token,
          companyId: body['company_id']?.toString() ?? actorContext.actorCompanyId,
          branchId: body['branch_id']?.toString() ?? branchId,
          deviceId: deviceId,
          userId: actorContext.actorUserId,
          roleCode: actorContext.roleCode,
          serverTimeMs: (body['server_time_ms'] as num?)?.toInt() ??
              DateTime.now().millisecondsSinceEpoch,
          invoicePrefix: body['invoice_prefix']?.toString(),
        ),
      );
    } on DioException catch (e) {
      return Left(_mapDioException(e));
    }
  }

  @override
  Future<Either<Failure, Unit>> revokeDevice({
    required AccessContext actorContext,
    required String targetDeviceId,
    required String reason,
  }) async {
    try {
      await _dio.post<Map<String, dynamic>>(
        '/api/v1/devices/$targetDeviceId/revoke',
        data: {'reason': reason},
      );
      return const Right(unit);
    } on DioException catch (e) {
      return Left(_mapDioException(e));
    }
  }

  @override
  Future<Either<Failure, RemotePushBatchResponse>> pushOperations({
    required AccessContext actorContext,
    required String sourceDeviceId,
    required List<Map<String, dynamic>> operations,
  }) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/v1/sync/push',
        data: {'operations': operations},
      );
      final body = response.data ?? {};
      final rawList = (body['results'] as List?) ?? const [];
      final parsedResults = rawList.map((item) {
        final m = Map<String, dynamic>.from(item as Map);
        return RemoteOperationPushResult(
          operationId: m['operation_id']?.toString() ?? '',
          idempotencyKey: m['idempotency_key']?.toString() ?? '',
          status: m['status']?.toString() ?? 'ACKED',
          appliedSyncVersion: (m['applied_sync_version'] as num?)?.toInt() ?? 1,
          serverSequence: (m['server_sequence'] as num?)?.toInt(),
          serverReceivedAtMs: (m['server_received_at_ms'] as num?)?.toInt() ??
              DateTime.now().millisecondsSinceEpoch,
          idempotentReplay: m['idempotent_replay'] == true,
          conflictId: m['conflict_id']?.toString(),
          conflictCode: m['conflict_code']?.toString(),
          serverSnapshot: m['server_snapshot'] is Map
              ? Map<String, dynamic>.from(m['server_snapshot'] as Map)
              : null,
          errorCode: m['error_code']?.toString(),
          errorMessage: m['message']?.toString(),
        );
      }).toList();

      return Right(
        RemotePushBatchResponse(
          companyId: body['company_id']?.toString() ?? actorContext.actorCompanyId,
          deviceId: body['device_id']?.toString() ?? sourceDeviceId,
          serverReceivedAtMs: (body['server_received_at_ms'] as num?)?.toInt() ??
              DateTime.now().millisecondsSinceEpoch,
          serverWatermarkSequence:
              (body['server_watermark_sequence'] as num?)?.toInt() ?? 0,
          results: parsedResults,
        ),
      );
    } on DioException catch (e) {
      return Left(_mapDioException(e));
    }
  }

  @override
  Future<Either<Failure, RemotePullDeltaResponse>> pullEvents({
    required AccessContext actorContext,
    required String sourceDeviceId,
    required int sinceSequence,
    String? branchId,
  }) async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '/api/v1/sync/pull',
        queryParameters: {
          'since_sequence': sinceSequence,
          if (branchId != null) 'branch_id': branchId,
        },
      );
      final body = response.data ?? {};
      final rawEvents = (body['events'] as List?) ?? const [];
      final events = rawEvents.map((item) {
        final m = Map<String, dynamic>.from(item as Map);
        return RemotePulledEvent(
          serverSequence: (m['server_sequence'] as num).toInt(),
          operationId: m['operation_id'].toString(),
          idempotencyKey: m['idempotency_key'].toString(),
          companyId: m['company_id'].toString(),
          branchId: m['branch_id'].toString(),
          sourceDeviceId: m['source_device_id'].toString(),
          actorUserId: m['actor_user_id'].toString(),
          entityType: m['entity_type'].toString(),
          entityId: m['entity_id'].toString(),
          operationType: m['operation_type'].toString(),
          appliedSyncVersion: (m['applied_sync_version'] as num?)?.toInt() ?? 1,
          payload: Map<String, dynamic>.from(m['payload'] as Map),
          clientCreatedAtMs: (m['client_created_at_ms'] as num).toInt(),
          serverReceivedAtMs: (m['server_received_at_ms'] as num).toInt(),
        );
      }).toList();

      final rawConflicts = (body['open_conflicts'] as List?) ?? const [];
      final conflicts = rawConflicts
          .map((c) => Map<String, dynamic>.from(c as Map))
          .toList();

      return Right(
        RemotePullDeltaResponse(
          companyId: body['company_id']?.toString() ?? actorContext.actorCompanyId,
          sinceSequence: sinceSequence,
          nextCursorSequence:
              (body['next_cursor_sequence'] as num?)?.toInt() ?? sinceSequence,
          events: events,
          openConflicts: conflicts,
          serverTimeMs: (body['server_time_ms'] as num?)?.toInt() ??
              DateTime.now().millisecondsSinceEpoch,
        ),
      );
    } on DioException catch (e) {
      return Left(_mapDioException(e));
    }
  }

  @override
  Future<Either<Failure, Map<String, dynamic>>> resolveConflictOnServer({
    required AccessContext actorContext,
    required String sourceDeviceId,
    required String conflictId,
    required String resolutionStrategy,
    Map<String, dynamic>? mergedPayload,
    required String notes,
  }) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/v1/sync/conflicts/$conflictId/resolve',
        data: {
          'resolution_strategy': resolutionStrategy,
          if (mergedPayload != null) 'merged_payload': mergedPayload,
          'notes': notes,
        },
      );
      return Right(response.data ?? const {});
    } on DioException catch (e) {
      return Left(_mapDioException(e));
    }
  }
}

/// Deterministic Central Server Engine for Multi-Branch Integration Testing & Local Loopback.
/// Enforces the exact same server-side tenant isolation, RBAC, device revocation, idempotency,
/// causal dependency ordering, and conflict detection rules as the Python/FastAPI service.
class InMemoryCentralSyncApiClient implements IRemoteSyncApiClient {
  bool simulateNetworkOutage = false;
  bool enforceHttps = true;
  int _sequenceCounter = 0;

  // Key: "$companyId:$deviceId" -> status ('ACTIVE' | 'REVOKED')
  final Map<String, String> _deviceStatuses = {};
  final Map<String, String> _deviceCompanyOwner = {};

  // Key: "$companyId:$idempotencyKey" -> RemoteOperationPushResult
  final Map<String, RemoteOperationPushResult> _idempotencyLog = {};

  // Key: "$companyId:$productId" -> Map<String, dynamic> (server product state + sync_version)
  final Map<String, Map<String, dynamic>> _centralProducts = {};

  // Key: "$companyId:$saleId" -> sha256 of completed sale payload
  final Map<String, String> _centralCompletedSalesHash = {};

  // Key: "$companyId:$transferId" -> status ('DISPATCHED' | 'RECEIVED')
  final Map<String, String> _centralTransfersStatus = {};

  // Key: "$companyId:$movementIdempotencyKey" -> int quantityDeltaScaled
  final Map<String, int> _centralStockMovements = {};

  // Ordered log of ACKED events per company
  final List<RemotePulledEvent> _centralEventsLog = [];

  // Key: conflictId -> Map<String, dynamic>
  final Map<String, Map<String, dynamic>> _centralConflicts = {};

  static const Map<String, String> _operationPermissions = {
    'PRODUCT_UPSERT': 'catalog.manage',
    'PRICE_UPDATE': 'catalog.manage',
    'SALE_INVOICE': 'pos.operate',
    'SALE_RETURN': 'pos.cancel_or_return',
    'STOCK_MOVEMENT': 'inventory.operate',
    'PURCHASE_RECEIPT': 'purchases.manage',
    'PURCHASE_RETURN': 'purchases.manage',
    'TRANSFER_DISPATCH': 'inventory.operate',
    'TRANSFER_RECEIVE': 'inventory.operate',
  };

  static const Map<String, int> _causalPriority = {
    'PRODUCT_UPSERT': 10,
    'PRICE_UPDATE': 20,
    'PURCHASE_RECEIPT': 30,
    'SALE_INVOICE': 40,
    'SALE_RETURN': 50,
    'TRANSFER_DISPATCH': 60,
    'TRANSFER_RECEIVE': 70,
    'PURCHASE_RETURN': 80,
    'STOCK_MOVEMENT': 90,
  };

  int centralStockMovementCountForCompany(String companyId) {
    return _centralStockMovements.keys
        .where((k) => k.startsWith('$companyId:'))
        .length;
  }

  @override
  Future<Either<Failure, RemoteDeviceAuthSession>> registerDevice({
    required AccessContext actorContext,
    required String serverBaseUrl,
    required String deviceId,
    required String branchId,
    required String deviceName,
    required String platform,
    required String appVersion,
  }) async {
    if (simulateNetworkOutage) {
      return const Left(
        DatabaseFailure(
          code: 'ERR_NETWORK_UNREACHABLE',
          messageAr: 'تعذر الاتصال بالخادم المركزي بسبب انقطاع الشبكة.',
          messageEn: 'Central server unreachable due to network outage.',
        ),
      );
    }
    if (enforceHttps && !serverBaseUrl.toLowerCase().startsWith('https://')) {
      return const Left(
        ValidationFailure(
          code: 'ERR_HTTPS_REQUIRED',
          messageAr: 'يجب استخدام بروتوكول HTTPS الآمن للاتصال بالخادم المركزي.',
          messageEn: 'HTTPS is required for central server communication.',
        ),
      );
    }
    if (!actorContext.isActorActive) {
      return const Left(
        AuthenticationFailure(
          code: 'ERR_USER_INACTIVE',
          messageAr: 'حساب المستخدم غير نشط.',
          messageEn: 'User account is inactive.',
        ),
      );
    }
    if (!actorContext.canAccessBranch(branchId)) {
      return const Left(TenantIsolationFailure());
    }

    final existingCompany = _deviceCompanyOwner[deviceId];
    if (existingCompany != null && existingCompany != actorContext.actorCompanyId) {
      return const Left(TenantIsolationFailure());
    }

    final key = '${actorContext.actorCompanyId}:$deviceId';
    if (_deviceStatuses[key] == 'REVOKED') {
      return const Left(
        AuthorizationFailure(
          requiredPermission: 'device.active',
          messageAr: 'تم إلغاء صلاحية هذا الجهاز من قبل الإدارة ولا يمكنه المزامنة.',
          messageEn: 'This device has been revoked and cannot synchronize.',
        ),
      );
    }

    _deviceCompanyOwner[deviceId] = actorContext.actorCompanyId;
    _deviceStatuses[key] = 'ACTIVE';
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    return Right(
      RemoteDeviceAuthSession(
        accessToken: 'jwt-${actorContext.actorCompanyId}-$deviceId-$nowMs',
        companyId: actorContext.actorCompanyId,
        branchId: branchId,
        deviceId: deviceId,
        userId: actorContext.actorUserId,
        roleCode: actorContext.roleCode,
        serverTimeMs: nowMs,
        invoicePrefix:
            'DEV${(deviceId.hashCode.abs() % 10000).toString().padLeft(4, '0')}',
      ),
    );
  }

  @override
  Future<Either<Failure, Unit>> revokeDevice({
    required AccessContext actorContext,
    required String targetDeviceId,
    required String reason,
  }) async {
    if (simulateNetworkOutage) {
      return const Left(
        DatabaseFailure(
          code: 'ERR_NETWORK_UNREACHABLE',
          messageAr: 'تعذر الاتصال بالخادم المركزي.',
          messageEn: 'Central server unreachable.',
        ),
      );
    }
    if (!(actorContext.isOwner ||
        actorContext.hasPermission('sync.manage') ||
        actorContext.hasPermission('company.manage'))) {
      return const Left(
        AuthorizationFailure(requiredPermission: 'sync.manage'),
      );
    }
    final ownerComp = _deviceCompanyOwner[targetDeviceId];
    if (ownerComp != null && ownerComp != actorContext.actorCompanyId) {
      return const Left(TenantIsolationFailure());
    }
    _deviceStatuses['${actorContext.actorCompanyId}:$targetDeviceId'] = 'REVOKED';
    return const Right(unit);
  }

  @override
  Future<Either<Failure, RemotePushBatchResponse>> pushOperations({
    required AccessContext actorContext,
    required String sourceDeviceId,
    required List<Map<String, dynamic>> operations,
  }) async {
    if (simulateNetworkOutage) {
      return const Left(
        DatabaseFailure(
          code: 'ERR_NETWORK_UNREACHABLE',
          messageAr: 'انقطاع الاتصال بالخادم المركزي أثناء دفع العمليات.',
          messageEn: 'Network connection failed during sync push.',
        ),
      );
    }

    final devKey = '${actorContext.actorCompanyId}:$sourceDeviceId';
    final devStatus = _deviceStatuses[devKey];
    if (devStatus == null) {
      return const Left(
        AuthorizationFailure(
          requiredPermission: 'device.registered',
          messageAr: 'الجهاز غير مسجل لدى الخادم المركزي.',
          messageEn: 'Device is not registered with central server.',
        ),
      );
    }
    if (devStatus == 'REVOKED') {
      return const Left(
        AuthorizationFailure(
          requiredPermission: 'device.active',
          messageAr: 'تم إلغاء تفويض هذا الجهاز من الخادم المركزي.',
          messageEn: 'Device has been revoked on central server.',
        ),
      );
    }

    final serverNowMs = DateTime.now().millisecondsSinceEpoch;
    final indexed = operations.asMap().entries.toList();
    indexed.sort((a, b) {
      final prioA = _causalPriority[a.value['operation_type']?.toString() ?? ''] ?? 100;
      final prioB = _causalPriority[b.value['operation_type']?.toString() ?? ''] ?? 100;
      if (prioA != prioB) return prioA.compareTo(prioB);
      final tsA = (a.value['client_created_at_ms'] as num?)?.toInt() ?? 0;
      final tsB = (b.value['client_created_at_ms'] as num?)?.toInt() ?? 0;
      if (tsA != tsB) return tsA.compareTo(tsB);
      return a.key.compareTo(b.key);
    });

    final Map<int, RemoteOperationPushResult> resultsByIndex = {};
    for (final entry in indexed) {
      resultsByIndex[entry.key] = _processSingleOp(
        actorContext: actorContext,
        authenticatedDeviceId: sourceDeviceId,
        op: entry.value,
        serverNowMs: serverNowMs,
      );
    }

    final ordered = List<RemoteOperationPushResult>.generate(
      operations.length,
      (i) => resultsByIndex[i]!,
    );

    return Right(
      RemotePushBatchResponse(
        companyId: actorContext.actorCompanyId,
        deviceId: sourceDeviceId,
        serverReceivedAtMs: serverNowMs,
        serverWatermarkSequence: _sequenceCounter,
        results: ordered,
      ),
    );
  }

  RemoteOperationPushResult _processSingleOp({
    required AccessContext actorContext,
    required String authenticatedDeviceId,
    required Map<String, dynamic> op,
    required int serverNowMs,
  }) {
    final operationId = op['operation_id']?.toString() ?? '';
    final idempotencyKey = op['idempotency_key']?.toString() ?? '';
    final claimedCompanyId = op['company_id']?.toString() ?? '';
    final branchId = op['branch_id']?.toString() ?? '';
    final opDeviceId = op['source_device_id']?.toString() ?? '';
    final entityType = op['entity_type']?.toString() ?? '';
    final entityId = op['entity_id']?.toString() ?? '';
    final operationType = op['operation_type']?.toString() ?? '';
    final baseSyncVersion = (op['base_sync_version'] as num?)?.toInt() ?? 1;
    final clientCreatedAtMs =
        (op['client_created_at_ms'] as num?)?.toInt() ?? serverNowMs;
    final payload = Map<String, dynamic>.from((op['payload'] as Map?) ?? const {});

    // 1. Server-side Tenant & Branch & Device checks
    if (claimedCompanyId != actorContext.actorCompanyId) {
      return RemoteOperationPushResult(
        operationId: operationId,
        idempotencyKey: idempotencyKey,
        status: 'REJECTED_FORBIDDEN',
        appliedSyncVersion: baseSyncVersion,
        serverReceivedAtMs: serverNowMs,
        errorCode: 'ERR_TENANT_ISOLATION_VIOLATION',
        errorMessage: 'Cross-company operation rejected by central server.',
      );
    }
    if (opDeviceId != authenticatedDeviceId) {
      return RemoteOperationPushResult(
        operationId: operationId,
        idempotencyKey: idempotencyKey,
        status: 'REJECTED_FORBIDDEN',
        appliedSyncVersion: baseSyncVersion,
        serverReceivedAtMs: serverNowMs,
        errorCode: 'ERR_DEVICE_MISMATCH',
        errorMessage: 'Operation source_device_id does not match authenticated device.',
      );
    }
    if (!actorContext.canAccessBranch(branchId)) {
      return RemoteOperationPushResult(
        operationId: operationId,
        idempotencyKey: idempotencyKey,
        status: 'REJECTED_FORBIDDEN',
        appliedSyncVersion: baseSyncVersion,
        serverReceivedAtMs: serverNowMs,
        errorCode: 'ERR_BRANCH_FORBIDDEN',
        errorMessage: 'Actor is not authorized for target branch.',
      );
    }
    final reqPerm = _operationPermissions[operationType];
    if (reqPerm == null || !actorContext.hasPermission(reqPerm)) {
      return RemoteOperationPushResult(
        operationId: operationId,
        idempotencyKey: idempotencyKey,
        status: 'REJECTED_FORBIDDEN',
        appliedSyncVersion: baseSyncVersion,
        serverReceivedAtMs: serverNowMs,
        errorCode: 'ERR_FORBIDDEN',
        errorMessage: 'Actor lacks required permission $reqPerm for $operationType.',
      );
    }

    // 2. Idempotency deduplication check
    final idemKey = '${actorContext.actorCompanyId}:$idempotencyKey';
    final existingResult = _idempotencyLog[idemKey];
    if (existingResult != null) {
      return RemoteOperationPushResult(
        operationId: existingResult.operationId,
        idempotencyKey: existingResult.idempotencyKey,
        status: existingResult.status,
        appliedSyncVersion: existingResult.appliedSyncVersion,
        serverSequence: existingResult.serverSequence,
        serverReceivedAtMs: existingResult.serverReceivedAtMs,
        idempotentReplay: true,
        conflictId: existingResult.conflictId,
        conflictCode: existingResult.conflictCode,
        serverSnapshot: existingResult.serverSnapshot,
      );
    }

    // 3. Entity-specific validation, causal ordering, and conflict detection
    if (operationType == 'PRODUCT_UPSERT' || operationType == 'PRICE_UPDATE') {
      final prodKey = '${actorContext.actorCompanyId}:$entityId';
      final existingProd = _centralProducts[prodKey];
      if (existingProd != null) {
        final serverVer = (existingProd['sync_version'] as num).toInt();
        if (baseSyncVersion < serverVer) {
          final isDiff = existingProd['sale_price_minor'] != payload['sale_price_minor'] ||
              existingProd['name_ar'] != payload['name_ar'] ||
              existingProd['sku'] != payload['sku'];
          if (isDiff) {
            final conflictId = IdGenerator.newUuidV7();
            _centralConflicts[conflictId] = {
              'id': conflictId,
              'company_id': actorContext.actorCompanyId,
              'branch_id': branchId,
              'source_device_id': authenticatedDeviceId,
              'operation_id': operationId,
              'entity_type': 'product',
              'entity_id': entityId,
              'conflict_code': 'STALE_PRODUCT_VERSION_CONFLICT',
              'base_sync_version': baseSyncVersion,
              'server_sync_version': serverVer,
              'client_payload': payload,
              'server_payload': Map<String, dynamic>.from(existingProd),
              'status': 'OPEN',
              'client_created_at_ms': clientCreatedAtMs,
              'detected_at_ms': serverNowMs,
            };
            final conflictRes = RemoteOperationPushResult(
              operationId: operationId,
              idempotencyKey: idempotencyKey,
              status: 'CONFLICT',
              appliedSyncVersion: serverVer,
              serverReceivedAtMs: serverNowMs,
              conflictId: conflictId,
              conflictCode: 'STALE_PRODUCT_VERSION_CONFLICT',
              serverSnapshot: Map<String, dynamic>.from(existingProd),
            );
            _idempotencyLog[idemKey] = conflictRes;
            return conflictRes;
          }
        }
        final nextVer = serverVer + 1;
        final updated = {
          ...existingProd,
          ...payload,
          'id': entityId,
          'sync_version': nextVer,
          'last_modified_by_device_id': authenticatedDeviceId,
        };
        _centralProducts[prodKey] = updated;
        return _recordAckedEvent(
          idemKey: idemKey,
          companyId: actorContext.actorCompanyId,
          branchId: branchId,
          sourceDeviceId: authenticatedDeviceId,
          actorUserId: actorContext.actorUserId,
          operationId: operationId,
          idempotencyKey: idempotencyKey,
          entityType: entityType,
          entityId: entityId,
          operationType: operationType,
          appliedSyncVersion: nextVer,
          payload: updated,
          clientCreatedAtMs: clientCreatedAtMs,
          serverNowMs: serverNowMs,
        );
      } else {
        final created = {
          ...payload,
          'id': entityId,
          'sync_version': 1,
          'last_modified_by_device_id': authenticatedDeviceId,
        };
        _centralProducts[prodKey] = created;
        return _recordAckedEvent(
          idemKey: idemKey,
          companyId: actorContext.actorCompanyId,
          branchId: branchId,
          sourceDeviceId: authenticatedDeviceId,
          actorUserId: actorContext.actorUserId,
          operationId: operationId,
          idempotencyKey: idempotencyKey,
          entityType: entityType,
          entityId: entityId,
          operationType: operationType,
          appliedSyncVersion: 1,
          payload: created,
          clientCreatedAtMs: clientCreatedAtMs,
          serverNowMs: serverNowMs,
        );
      }
    }

    if (operationType == 'SALE_INVOICE' || operationType == 'SALE_RETURN') {
      if (operationType == 'SALE_RETURN') {
        final origId = payload['original_invoice_id']?.toString() ?? '';
        final origKey = '${actorContext.actorCompanyId}:$origId';
        if (origId.isEmpty || !_centralCompletedSalesHash.containsKey(origKey)) {
          return RemoteOperationPushResult(
            operationId: operationId,
            idempotencyKey: idempotencyKey,
            status: 'DEPENDENCY_MISSING_RETRYABLE',
            appliedSyncVersion: baseSyncVersion,
            serverReceivedAtMs: serverNowMs,
            errorCode: 'ERR_PARENT_SALE_NOT_YET_SYNCED',
            errorMessage: 'Parent sale $origId has not been synchronized yet.',
          );
        }
      }

      final payloadHash = sha256
          .convert(utf8.encode(jsonEncode(payload)))
          .toString();
      final saleKey = '${actorContext.actorCompanyId}:$entityId';
      final existingHash = _centralCompletedSalesHash[saleKey];
      if (existingHash != null && existingHash != payloadHash) {
        final conflictId = IdGenerator.newUuidV7();
        _centralConflicts[conflictId] = {
          'id': conflictId,
          'company_id': actorContext.actorCompanyId,
          'branch_id': branchId,
          'source_device_id': authenticatedDeviceId,
          'operation_id': operationId,
          'entity_type': 'sale',
          'entity_id': entityId,
          'conflict_code': 'IMMUTABLE_COMPLETED_SALE_CONFLICT',
          'base_sync_version': 1,
          'server_sync_version': 1,
          'client_payload': payload,
          'server_payload': {'id': entityId, 'payload_sha256': existingHash},
          'status': 'OPEN',
          'client_created_at_ms': clientCreatedAtMs,
          'detected_at_ms': serverNowMs,
        };
        final conflictRes = RemoteOperationPushResult(
          operationId: operationId,
          idempotencyKey: idempotencyKey,
          status: 'CONFLICT',
          appliedSyncVersion: 1,
          serverReceivedAtMs: serverNowMs,
          conflictId: conflictId,
          conflictCode: 'IMMUTABLE_COMPLETED_SALE_CONFLICT',
        );
        _idempotencyLog[idemKey] = conflictRes;
        return conflictRes;
      }

      _centralCompletedSalesHash[saleKey] = payloadHash;
      final lines = (payload['lines'] as List?) ?? const [];
      for (var i = 0; i < lines.length; i++) {
        final line = Map<String, dynamic>.from(lines[i] as Map);
        final movKey =
            '${actorContext.actorCompanyId}:${line['movement_idempotency_key'] ?? '$idempotencyKey:line:$i'}';
        final qty = (line['base_quantity_scaled'] as num?)?.toInt() ??
            (line['quantity_scaled'] as num?)?.toInt() ??
            0;
        _centralStockMovements.putIfAbsent(
          movKey,
          () => operationType == 'SALE_RETURN' ? qty : -qty,
        );
      }

      return _recordAckedEvent(
        idemKey: idemKey,
        companyId: actorContext.actorCompanyId,
        branchId: branchId,
        sourceDeviceId: authenticatedDeviceId,
        actorUserId: actorContext.actorUserId,
        operationId: operationId,
        idempotencyKey: idempotencyKey,
        entityType: entityType,
        entityId: entityId,
        operationType: operationType,
        appliedSyncVersion: 1,
        payload: payload,
        clientCreatedAtMs: clientCreatedAtMs,
        serverNowMs: serverNowMs,
      );
    }

    if (operationType == 'STOCK_MOVEMENT') {
      final movKey = '${actorContext.actorCompanyId}:$idempotencyKey';
      final delta = (payload['quantity_delta_scaled'] as num?)?.toInt() ?? 0;
      _centralStockMovements.putIfAbsent(movKey, () => delta);
      return _recordAckedEvent(
        idemKey: idemKey,
        companyId: actorContext.actorCompanyId,
        branchId: branchId,
        sourceDeviceId: authenticatedDeviceId,
        actorUserId: actorContext.actorUserId,
        operationId: operationId,
        idempotencyKey: idempotencyKey,
        entityType: entityType,
        entityId: entityId,
        operationType: operationType,
        appliedSyncVersion: 1,
        payload: payload,
        clientCreatedAtMs: clientCreatedAtMs,
        serverNowMs: serverNowMs,
      );
    }

    if (operationType == 'TRANSFER_RECEIVE') {
      final tfKey = '${actorContext.actorCompanyId}:$entityId';
      if (!_centralTransfersStatus.containsKey(tfKey)) {
        return RemoteOperationPushResult(
          operationId: operationId,
          idempotencyKey: idempotencyKey,
          status: 'DEPENDENCY_MISSING_RETRYABLE',
          appliedSyncVersion: baseSyncVersion,
          serverReceivedAtMs: serverNowMs,
          errorCode: 'ERR_TRANSFER_DISPATCH_NOT_YET_SYNCED',
          errorMessage: 'Transfer $entityId has not been dispatched yet.',
        );
      }
      _centralTransfersStatus[tfKey] = 'RECEIVED';
    } else if (operationType == 'TRANSFER_DISPATCH') {
      final tfKey = '${actorContext.actorCompanyId}:$entityId';
      _centralTransfersStatus[tfKey] = 'DISPATCHED';
    }

    return _recordAckedEvent(
      idemKey: idemKey,
      companyId: actorContext.actorCompanyId,
      branchId: branchId,
      sourceDeviceId: authenticatedDeviceId,
      actorUserId: actorContext.actorUserId,
      operationId: operationId,
      idempotencyKey: idempotencyKey,
      entityType: entityType,
      entityId: entityId,
      operationType: operationType,
      appliedSyncVersion: baseSyncVersion,
      payload: payload,
      clientCreatedAtMs: clientCreatedAtMs,
      serverNowMs: serverNowMs,
    );
  }

  RemoteOperationPushResult _recordAckedEvent({
    required String idemKey,
    required String companyId,
    required String branchId,
    required String sourceDeviceId,
    required String actorUserId,
    required String operationId,
    required String idempotencyKey,
    required String entityType,
    required String entityId,
    required String operationType,
    required int appliedSyncVersion,
    required Map<String, dynamic> payload,
    required int clientCreatedAtMs,
    required int serverNowMs,
  }) {
    _sequenceCounter += 1;
    final seq = _sequenceCounter;
    final event = RemotePulledEvent(
      serverSequence: seq,
      operationId: operationId,
      idempotencyKey: idempotencyKey,
      companyId: companyId,
      branchId: branchId,
      sourceDeviceId: sourceDeviceId,
      actorUserId: actorUserId,
      entityType: entityType,
      entityId: entityId,
      operationType: operationType,
      appliedSyncVersion: appliedSyncVersion,
      payload: payload,
      clientCreatedAtMs: clientCreatedAtMs,
      serverReceivedAtMs: serverNowMs,
    );
    _centralEventsLog.add(event);

    final result = RemoteOperationPushResult(
      operationId: operationId,
      idempotencyKey: idempotencyKey,
      status: 'ACKED',
      appliedSyncVersion: appliedSyncVersion,
      serverSequence: seq,
      serverReceivedAtMs: serverNowMs,
      idempotentReplay: false,
    );
    _idempotencyLog[idemKey] = result;
    return result;
  }

  @override
  Future<Either<Failure, RemotePullDeltaResponse>> pullEvents({
    required AccessContext actorContext,
    required String sourceDeviceId,
    required int sinceSequence,
    String? branchId,
  }) async {
    if (simulateNetworkOutage) {
      return const Left(
        DatabaseFailure(
          code: 'ERR_NETWORK_UNREACHABLE',
          messageAr: 'انقطاع الشبكة أثناء سحب التحديثات من الخادم المركزي.',
          messageEn: 'Network outage during sync pull.',
        ),
      );
    }

    final devKey = '${actorContext.actorCompanyId}:$sourceDeviceId';
    if (_deviceStatuses[devKey] == 'REVOKED') {
      return const Left(
        AuthorizationFailure(
          requiredPermission: 'device.active',
          messageAr: 'تم إلغاء صلاحية هذا الجهاز ولا يمكنه سحب التحديثات.',
          messageEn: 'Revoked device cannot pull updates.',
        ),
      );
    }

    if (branchId != null && !actorContext.canAccessBranch(branchId)) {
      return const Left(TenantIsolationFailure());
    }

    final matchingEvents = <RemotePulledEvent>[];
    var nextCursor = sinceSequence;

    for (final ev in _centralEventsLog) {
      if (ev.companyId != actorContext.actorCompanyId) continue;
      if (ev.serverSequence <= sinceSequence) continue;
      if (ev.serverSequence > nextCursor) {
        nextCursor = ev.serverSequence;
      }

      final isCompanyWide = ev.operationType == 'PRODUCT_UPSERT' ||
          ev.operationType == 'PRICE_UPDATE';
      final isTransferForBranch = (ev.operationType == 'TRANSFER_DISPATCH' ||
              ev.operationType == 'TRANSFER_RECEIVE') &&
          (branchId == null ||
              ev.payload['destination_branch_id'] == branchId ||
              ev.payload['source_branch_id'] == branchId);

      if (!isCompanyWide && !isTransferForBranch) {
        if (branchId != null && ev.branchId != branchId) continue;
        if (!actorContext.canAccessBranch(ev.branchId)) continue;
      }

      matchingEvents.add(ev);
    }

    final companyConflicts = _centralConflicts.values
        .where(
          (c) =>
              c['company_id'] == actorContext.actorCompanyId &&
              c['status'] == 'OPEN',
        )
        .toList();

    return Right(
      RemotePullDeltaResponse(
        companyId: actorContext.actorCompanyId,
        sinceSequence: sinceSequence,
        nextCursorSequence: nextCursor,
        events: matchingEvents,
        openConflicts: companyConflicts,
        serverTimeMs: DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

  @override
  Future<Either<Failure, Map<String, dynamic>>> resolveConflictOnServer({
    required AccessContext actorContext,
    required String sourceDeviceId,
    required String conflictId,
    required String resolutionStrategy,
    Map<String, dynamic>? mergedPayload,
    required String notes,
  }) async {
    if (simulateNetworkOutage) {
      return const Left(
        DatabaseFailure(
          code: 'ERR_NETWORK_UNREACHABLE',
          messageAr: 'انقطاع الشبكة أثناء معالجة التعارض.',
          messageEn: 'Network outage while resolving conflict.',
        ),
      );
    }
    if (!(actorContext.isOwner ||
        actorContext.hasPermission('sync.manage') ||
        actorContext.hasPermission('catalog.manage'))) {
      return const Left(
        AuthorizationFailure(requiredPermission: 'sync.manage'),
      );
    }

    final conflict = _centralConflicts[conflictId];
    if (conflict == null) {
      return const Left(
        ValidationFailure(
          code: 'ERR_CONFLICT_NOT_FOUND',
          messageAr: 'سجل التعارض غير موجود.',
          messageEn: 'Conflict record not found.',
        ),
      );
    }
    if (conflict['company_id'] != actorContext.actorCompanyId) {
      return const Left(TenantIsolationFailure());
    }
    if (conflict['conflict_code'] == 'IMMUTABLE_COMPLETED_SALE_CONFLICT' &&
        resolutionStrategy != 'ACCEPT_SERVER') {
      return const Left(
        ValidationFailure(
          code: 'ERR_IMMUTABLE_SALE',
          messageAr: 'الفواتير المكتملة غير قابلة للاستبدال؛ يُسمح فقط بقبول نسخة الخادم.',
          messageEn: 'Completed sales cannot be overwritten; only ACCEPT_SERVER is permitted.',
        ),
      );
    }

    final entityId = conflict['entity_id'].toString();
    final branchId = conflict['branch_id'].toString();
    final prodKey = '${actorContext.actorCompanyId}:$entityId';
    var appliedVersion = (conflict['server_sync_version'] as num).toInt();

    if (conflict['entity_type'] == 'product' &&
        (resolutionStrategy == 'APPLY_CLIENT_OVERRIDE' ||
            resolutionStrategy == 'MERGED_VALUES')) {
      final chosen = resolutionStrategy == 'MERGED_VALUES' && mergedPayload != null
          ? mergedPayload
          : Map<String, dynamic>.from(conflict['client_payload'] as Map);
      final currentProd = _centralProducts[prodKey] ?? {};
      final currentVer = (currentProd['sync_version'] as num?)?.toInt() ?? appliedVersion;
      appliedVersion = currentVer + 1;
      final updated = {
        ...currentProd,
        ...chosen,
        'id': entityId,
        'sync_version': appliedVersion,
        'last_modified_by_device_id': sourceDeviceId,
      };
      _centralProducts[prodKey] = updated;
      _recordAckedEvent(
        idemKey: '${actorContext.actorCompanyId}:conflict-resolve:$conflictId',
        companyId: actorContext.actorCompanyId,
        branchId: branchId,
        sourceDeviceId: sourceDeviceId,
        actorUserId: actorContext.actorUserId,
        operationId: IdGenerator.newUuidV7(),
        idempotencyKey: 'conflict-resolve:$conflictId',
        entityType: 'product',
        entityId: entityId,
        operationType: 'PRODUCT_UPSERT',
        appliedSyncVersion: appliedVersion,
        payload: updated,
        clientCreatedAtMs: DateTime.now().millisecondsSinceEpoch,
        serverNowMs: DateTime.now().millisecondsSinceEpoch,
      );
    }

    conflict['status'] = 'RESOLVED';
    conflict['resolution_strategy'] = resolutionStrategy;
    conflict['resolved_by_user_id'] = actorContext.actorUserId;
    conflict['resolution_notes'] = notes;
    conflict['resolved_at_ms'] = DateTime.now().millisecondsSinceEpoch;

    return Right({
      'conflict_id': conflictId,
      'status': 'RESOLVED',
      'resolution_strategy': resolutionStrategy,
      'applied_sync_version': appliedVersion,
    });
  }
}
