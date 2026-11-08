import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/sync_and_backend/domain/entities/sync_entities.dart';
import 'package:bizflow/features/sync_and_backend/domain/repositories/i_sync_repository.dart';

class RegisterSyncDeviceUseCase {
  final ISyncRepository _repository;
  const RegisterSyncDeviceUseCase(this._repository);

  Future<Either<Failure, RegisteredDeviceEntity>> call({
    required AccessContext actorContext,
    required String companyId,
    required String branchId,
    required String deviceId,
    required String deviceName,
    required String platform,
    required String serverBaseUrl,
  }) {
    return _repository.registerDevice(
      actorContext: actorContext,
      companyId: companyId,
      branchId: branchId,
      deviceId: deviceId,
      deviceName: deviceName,
      platform: platform,
      serverBaseUrl: serverBaseUrl,
    );
  }
}

class RevokeSyncDeviceUseCase {
  final ISyncRepository _repository;
  const RevokeSyncDeviceUseCase(this._repository);

  Future<Either<Failure, RegisteredDeviceEntity>> call({
    required AccessContext actorContext,
    required String companyId,
    required String targetDeviceId,
    required String reason,
  }) {
    return _repository.revokeDevice(
      actorContext: actorContext,
      companyId: companyId,
      targetDeviceId: targetDeviceId,
      reason: reason,
    );
  }
}

class EnqueueSyncOperationUseCase {
  final ISyncRepository _repository;
  const EnqueueSyncOperationUseCase(this._repository);

  Future<Either<Failure, SyncOutboxOperationEntity>> call({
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
  }) {
    return _repository.enqueueOutboxOperation(
      actorContext: actorContext,
      companyId: companyId,
      branchId: branchId,
      sourceDeviceId: sourceDeviceId,
      entityType: entityType,
      entityId: entityId,
      operationType: operationType,
      baseSyncVersion: baseSyncVersion,
      payload: payload,
      idempotencyKey: idempotencyKey,
      operationId: operationId,
      clientCreatedAtMs: clientCreatedAtMs,
    );
  }
}

class RunSyncCycleUseCase {
  final ISyncRepository _repository;
  const RunSyncCycleUseCase(this._repository);

  Future<Either<Failure, SyncCycleSummary>> call({
    required AccessContext actorContext,
    required String companyId,
    required String branchId,
    required String sourceDeviceId,
    int? currentTimeMs,
  }) {
    return _repository.synchronizeNow(
      actorContext: actorContext,
      companyId: companyId,
      branchId: branchId,
      sourceDeviceId: sourceDeviceId,
      currentTimeMs: currentTimeMs,
    );
  }
}

class ResolveSyncConflictUseCase {
  final ISyncRepository _repository;
  const ResolveSyncConflictUseCase(this._repository);

  Future<Either<Failure, SyncConflictEntity>> call({
    required AccessContext actorContext,
    required String companyId,
    required String sourceDeviceId,
    required String conflictId,
    required SyncConflictResolutionStrategy strategy,
    Map<String, dynamic>? mergedPayload,
    required String notes,
  }) {
    return _repository.resolveConflict(
      actorContext: actorContext,
      companyId: companyId,
      sourceDeviceId: sourceDeviceId,
      conflictId: conflictId,
      strategy: strategy,
      mergedPayload: mergedPayload,
      notes: notes,
    );
  }
}

class GetSyncDiagnosticsUseCase {
  final ISyncRepository _repository;
  const GetSyncDiagnosticsUseCase(this._repository);

  Future<Either<Failure, SyncDiagnosticsSummary>> call({
    required AccessContext actorContext,
    required String companyId,
    String? activeDeviceId,
  }) {
    return _repository.getSyncDiagnostics(
      actorContext: actorContext,
      companyId: companyId,
      activeDeviceId: activeDeviceId,
    );
  }
}
