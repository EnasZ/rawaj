import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/sync_and_backend/domain/entities/sync_entities.dart';

/// Repository contract for Sprint 10: Multi-Branch Synchronization and Backend.
abstract interface class ISyncRepository {
  /// Registers or updates the current device with the central synchronization server.
  Future<Either<Failure, RegisteredDeviceEntity>> registerDevice({
    required AccessContext actorContext,
    required String companyId,
    required String branchId,
    required String deviceId,
    required String deviceName,
    required String platform,
    required String serverBaseUrl,
  });

  /// Revokes a registered device so it can no longer push or pull synchronization data.
  Future<Either<Failure, RegisteredDeviceEntity>> revokeDevice({
    required AccessContext actorContext,
    required String companyId,
    required String targetDeviceId,
    required String reason,
  });

  /// Enqueues an operation into the durable local SQLite outbox queue.
  /// Idempotent by (companyId, idempotencyKey).
  Future<Either<Failure, SyncOutboxOperationEntity>> enqueueOutboxOperation({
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
  });

  /// Scans local unsynced records (products, completed sales, inventory movements,
  /// received purchases, and transfers) for [branchId] and enqueues them into the durable outbox.
  Future<Either<Failure, int>> enqueueUnsyncedLocalRecords({
    required AccessContext actorContext,
    required String companyId,
    required String branchId,
    required String sourceDeviceId,
  });

  /// Recovers any operations left in `IN_FLIGHT` state after an unexpected app restart or crash
  /// back to `PENDING` so they are safely retried using their original idempotency keys.
  Future<Either<Failure, int>> recoverInterruptedInFlightOperations({
    required AccessContext actorContext,
    required String companyId,
    required String sourceDeviceId,
  });

  /// Executes a full Push + Pull synchronization cycle with the central server.
  Future<Either<Failure, SyncCycleSummary>> synchronizeNow({
    required AccessContext actorContext,
    required String companyId,
    required String branchId,
    required String sourceDeviceId,
    int? currentTimeMs,
  });

  /// Resolves an open synchronization conflict and records an audit log entry.
  Future<Either<Failure, SyncConflictEntity>> resolveConflict({
    required AccessContext actorContext,
    required String companyId,
    required String sourceDeviceId,
    required String conflictId,
    required SyncConflictResolutionStrategy strategy,
    Map<String, dynamic>? mergedPayload,
    required String notes,
  });

  /// Returns operational diagnostics, queue counts, registered devices, open conflicts,
  /// and entity synchronization policies for [companyId].
  Future<Either<Failure, SyncDiagnosticsSummary>> getSyncDiagnostics({
    required AccessContext actorContext,
    required String companyId,
    String? activeDeviceId,
  });
}
