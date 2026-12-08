import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:bizflow/core/database/database_provider.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/auth_and_users/presentation/controllers/auth_controller.dart';
import 'package:bizflow/features/company_and_branches/presentation/controllers/company_controller.dart';
import 'package:bizflow/features/sync_and_backend/data/repositories/sync_repository_impl.dart';
import 'package:bizflow/features/sync_and_backend/domain/entities/sync_entities.dart';
import 'package:bizflow/features/sync_and_backend/domain/repositories/i_sync_repository.dart';
import 'package:bizflow/features/sync_and_backend/domain/services/i_remote_sync_api_client.dart';
import 'package:bizflow/features/sync_and_backend/domain/services/sync_alignment_policy.dart';

class MultiBranchSyncState {
  final SyncDiagnosticsSummary diagnostics;
  final SyncCycleSummary? lastCycleSummary;
  final bool isSyncing;
  final String? errorMessage;
  final String? successMessage;

  const MultiBranchSyncState({
    required this.diagnostics,
    this.lastCycleSummary,
    this.isSyncing = false,
    this.errorMessage,
    this.successMessage,
  });

  MultiBranchSyncState copyWith({
    SyncDiagnosticsSummary? diagnostics,
    SyncCycleSummary? lastCycleSummary,
    bool? isSyncing,
    String? errorMessage,
    String? successMessage,
    bool clearMessages = false,
  }) {
    return MultiBranchSyncState(
      diagnostics: diagnostics ?? this.diagnostics,
      lastCycleSummary: lastCycleSummary ?? this.lastCycleSummary,
      isSyncing: isSyncing ?? this.isSyncing,
      errorMessage: clearMessages ? null : (errorMessage ?? this.errorMessage),
      successMessage:
          clearMessages ? null : (successMessage ?? this.successMessage),
    );
  }
}

final remoteSyncApiClientProvider = Provider<IRemoteSyncApiClient>((ref) {
  return InMemoryCentralSyncApiClient();
});

final syncRepositoryProvider = Provider<ISyncRepository>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final apiClient = ref.watch(remoteSyncApiClientProvider);
  return SyncRepositoryImpl(db, apiClient);
});

final syncControllerProvider =
    AsyncNotifierProvider<SyncController, MultiBranchSyncState>(
  SyncController.new,
);

class SyncController extends AsyncNotifier<MultiBranchSyncState> {
  Timer? _autoSyncTimer;
  Duration _autoSyncInterval = SyncCadencePolicy.defaultAutoSyncInterval;
  SyncFailureAction? _pausedBy;

  /// The interval the automatic sync actually runs at. Never shorter than
  /// [SyncCadencePolicy.minimumAutoSyncInterval].
  Duration get autoSyncInterval => _autoSyncInterval;

  bool get isAutoSyncRunning => _autoSyncTimer != null;

  /// Set when the sync stopped itself because only a person can clear the block
  /// (device credentials, or a permission revoked on the server).
  SyncFailureAction? get pausedBy => _pausedBy;
  AccessContext _resolveAccessContext(CompanyWorkspaceState org) {
    final company = org.activeCompany;
    final user = ref.read(authControllerProvider).valueOrNull;
    if (user != null && company != null && user.companyId == company.id) {
      return user.toAccessContext();
    }
    return const AccessContext.unauthenticated();
  }

  @override
  Future<MultiBranchSyncState> build() async {
    ref.onDispose(() {
      _autoSyncTimer?.cancel();
      _autoSyncTimer = null;
    });
    final orgState = await ref.watch(companyControllerProvider.future);
    final company = orgState.activeCompany;
    if (company == null) {
      return const MultiBranchSyncState(
        diagnostics: SyncDiagnosticsSummary(
          companyId: '',
          registeredDevices: [],
          pendingOutboxCount: 0,
          retryScheduledCount: 0,
          inFlightCount: 0,
          ackedOutboxCount: 0,
          openConflictsCount: 0,
          rejectedPermanentCount: 0,
          lastPullSequenceWatermark: 0,
          recentOutboxOperations: [],
          openConflicts: [],
        ),
      );
    }

    final repo = ref.watch(syncRepositoryProvider);
    final ctx = _resolveAccessContext(orgState);
    final diagEither = await repo.getSyncDiagnostics(
      actorContext: ctx,
      companyId: company.id,
    );
    return diagEither.fold(
      (f) => MultiBranchSyncState(
        diagnostics: SyncDiagnosticsSummary(
          companyId: company.id,
          registeredDevices: const [],
          pendingOutboxCount: 0,
          retryScheduledCount: 0,
          inFlightCount: 0,
          ackedOutboxCount: 0,
          openConflictsCount: 0,
          rejectedPermanentCount: 0,
          lastPullSequenceWatermark: 0,
          recentOutboxOperations: const [],
          openConflicts: const [],
        ),
        errorMessage: f.messageAr,
      ),
      (diag) => MultiBranchSyncState(diagnostics: diag),
    );
  }

  Future<void> registerCurrentDevice({
    required String deviceId,
    required String deviceName,
    required String platform,
    required String serverBaseUrl,
  }) async {
    final current = state.valueOrNull;
    if (current == null) return;
    state = AsyncData(current.copyWith(isSyncing: true, clearMessages: true));

    final orgState = await ref.read(companyControllerProvider.future);
    final company = orgState.activeCompany;
    final branch = orgState.branches.isNotEmpty ? orgState.branches.first : null;
    if (company == null || branch == null) {
      state = AsyncData(
        current.copyWith(
          isSyncing: false,
          errorMessage: 'يرجى إعداد الشركة والفرع أولاً قبل تسجيل الجهاز.',
        ),
      );
      return;
    }

    final repo = ref.read(syncRepositoryProvider);
    final ctx = _resolveAccessContext(orgState);

    final res = await repo.registerDevice(
      actorContext: ctx,
      companyId: company.id,
      branchId: branch.id,
      deviceId: deviceId,
      deviceName: deviceName,
      platform: platform,
      serverBaseUrl: serverBaseUrl,
    );

    final diagEither = await repo.getSyncDiagnostics(
      actorContext: ctx,
      companyId: company.id,
      activeDeviceId: deviceId,
    );

    res.fold(
      (f) {
        state = AsyncData(
          current.copyWith(isSyncing: false, errorMessage: f.messageAr),
        );
      },
      (dev) {
        final diag = diagEither.getRight().toNullable() ?? current.diagnostics;
        state = AsyncData(
          current.copyWith(
            diagnostics: diag,
            isSyncing: false,
            successMessage:
                'تم تسجيل الجهاز (${dev.deviceName}) بنجاح وربطه بالخادم المركزي.',
          ),
        );
      },
    );
  }

  Future<void> revokeRegisteredDevice({
    required String targetDeviceId,
    required String reason,
  }) async {
    final current = state.valueOrNull;
    if (current == null) return;
    state = AsyncData(current.copyWith(isSyncing: true, clearMessages: true));

    final orgState = await ref.read(companyControllerProvider.future);
    final company = orgState.activeCompany;
    if (company == null) return;

    final repo = ref.read(syncRepositoryProvider);
    final ctx = _resolveAccessContext(orgState);

    final res = await repo.revokeDevice(
      actorContext: ctx,
      companyId: company.id,
      targetDeviceId: targetDeviceId,
      reason: reason,
    );

    final diagEither = await repo.getSyncDiagnostics(
      actorContext: ctx,
      companyId: company.id,
    );

    res.fold(
      (f) => state = AsyncData(
        current.copyWith(isSyncing: false, errorMessage: f.messageAr),
      ),
      (_) {
        final diag = diagEither.getRight().toNullable() ?? current.diagnostics;
        state = AsyncData(
          current.copyWith(
            diagnostics: diag,
            isSyncing: false,
            successMessage: 'تم إلغاء صلاحية الجهاز ($targetDeviceId) بنجاح.',
          ),
        );
      },
    );
  }

  Future<void> enqueueLocalChangesAndSyncNow() async {
    final current = state.valueOrNull;
    if (current == null) return;
    final activeDevice = current.diagnostics.activeDevice;
    if (activeDevice == null) {
      state = AsyncData(
        current.copyWith(
          errorMessage: 'يرجى تسجيل هذا الجهاز أولاً قبل تشغيل المزامنة.',
        ),
      );
      return;
    }

    state = AsyncData(current.copyWith(isSyncing: true, clearMessages: true));
    final orgState = await ref.read(companyControllerProvider.future);
    final company = orgState.activeCompany;
    if (company == null) return;

    final repo = ref.read(syncRepositoryProvider);
    final ctx = _resolveAccessContext(orgState);

    await repo.enqueueUnsyncedLocalRecords(
      actorContext: ctx,
      companyId: company.id,
      branchId: activeDevice.branchId,
      sourceDeviceId: activeDevice.deviceId,
    );

    final syncEither = await repo.synchronizeNow(
      actorContext: ctx,
      companyId: company.id,
      branchId: activeDevice.branchId,
      sourceDeviceId: activeDevice.deviceId,
    );

    final diagEither = await repo.getSyncDiagnostics(
      actorContext: ctx,
      companyId: company.id,
      activeDeviceId: activeDevice.deviceId,
    );
    final diag = diagEither.getRight().toNullable() ?? current.diagnostics;

    syncEither.fold(
      (f) {
        final action = SyncFailurePolicy.classify(f);
        if (SyncFailurePolicy.pausesSync(action)) {
          // A revoked permission or stale device credentials are not worth
          // retrying: stop the automatic loop and keep the queued operations
          // pending until a person clears the block.
          _pausedBy = action;
          stopAutoSync();
        }
        state = AsyncData(
          current.copyWith(
            diagnostics: diag,
            isSyncing: false,
            errorMessage: SyncFailurePolicy.requiresUserAction(action)
                ? SyncFailurePolicy.userMessageAr(action)
                : f.messageAr,
          ),
        );
      },
      (summary) {
        _pausedBy = null;
        state = AsyncData(
          current.copyWith(
            diagnostics: diag,
            lastCycleSummary: summary,
            isSyncing: false,
            successMessage:
                'اكتملت دورة المزامنة: تم تأكيد ${summary.ackedCount} عملية وسحب ${summary.pulledEventsAppliedCount} تحديث (العلامة المائية #${summary.newServerWatermark}).',
          ),
        );
      },
    );
  }

  /// Starts the periodic sync.
  ///
  /// The interval is clamped to [SyncCadencePolicy.minimumAutoSyncInterval]:
  /// the backend runs on a free managed Postgres plan whose compute budget is
  /// consumed by polling, so anything faster than five minutes is refused even
  /// when a caller asks for it.
  void startAutoSync({Duration? interval}) {
    _autoSyncInterval =
        SyncCadencePolicy.clamp(interval ?? _autoSyncInterval);
    _autoSyncTimer?.cancel();
    _autoSyncTimer = Timer.periodic(_autoSyncInterval, (_) {
      if (_pausedBy != null) return;
      unawaited(enqueueLocalChangesAndSyncNow());
    });
  }

  void stopAutoSync() {
    _autoSyncTimer?.cancel();
    _autoSyncTimer = null;
  }

  /// Clears a block after the device was registered again or the permission was
  /// restored, and restarts the loop when it was running before.
  void clearBlock({bool restartAutoSync = false}) {
    _pausedBy = null;
    if (restartAutoSync) startAutoSync();
  }

  Future<void> resolveSyncConflict({
    required String conflictId,
    required SyncConflictResolutionStrategy strategy,
    required String notes,
  }) async {
    final current = state.valueOrNull;
    if (current == null) return;
    final activeDevice = current.diagnostics.activeDevice;
    if (activeDevice == null) return;

    state = AsyncData(current.copyWith(isSyncing: true, clearMessages: true));
    final orgState = await ref.read(companyControllerProvider.future);
    final company = orgState.activeCompany;
    if (company == null) return;

    final repo = ref.read(syncRepositoryProvider);
    final ctx = _resolveAccessContext(orgState);

    final res = await repo.resolveConflict(
      actorContext: ctx,
      companyId: company.id,
      sourceDeviceId: activeDevice.deviceId,
      conflictId: conflictId,
      strategy: strategy,
      notes: notes,
    );

    final diagEither = await repo.getSyncDiagnostics(
      actorContext: ctx,
      companyId: company.id,
      activeDeviceId: activeDevice.deviceId,
    );
    final diag = diagEither.getRight().toNullable() ?? current.diagnostics;

    res.fold(
      (f) => state = AsyncData(
        current.copyWith(
          diagnostics: diag,
          isSyncing: false,
          errorMessage: f.messageAr,
        ),
      ),
      (_) => state = AsyncData(
        current.copyWith(
          diagnostics: diag,
          isSyncing: false,
          successMessage: 'تمت معالجة التعارض وتسجيل القرار في سجل التدقيق.',
        ),
      ),
    );
  }
}
