import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/database/database_provider.dart';
import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/auth_and_users/presentation/controllers/auth_controller.dart';
import 'package:bizflow/features/company_and_branches/presentation/controllers/company_controller.dart';
import 'package:bizflow/features/inventory/presentation/controllers/inventory_controller.dart';
import 'package:bizflow/features/roasting/data/repositories/roasting_repository_impl.dart';
import 'package:bizflow/features/roasting/domain/entities/roast_entities.dart';
import 'package:bizflow/features/roasting/domain/repositories/i_roasting_repository.dart';

final roastingRepositoryProvider = Provider<IRoastingRepository>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final inventory = ref.watch(inventoryRepositoryProvider);
  return RoastingRepositoryImpl(db, inventory);
});

/// Everything the roasting page needs in one immutable snapshot.
class RoastingState {
  final List<RoastProfileEntity> profiles;
  final List<RoastBatchEntity> batches;
  final List<RoastProductOption> products;
  final RoastSummaryEntity summary;
  final RoastBatchStatus? statusFilter;
  final String searchQuery;
  final String? errorMessageAr;
  final String? successMessageAr;

  const RoastingState({
    this.profiles = const [],
    this.batches = const [],
    this.products = const [],
    this.summary = const RoastSummaryEntity(),
    this.statusFilter,
    this.searchQuery = '',
    this.errorMessageAr,
    this.successMessageAr,
  });

  List<RoastBatchEntity> get visibleBatches {
    final q = searchQuery.trim();
    if (q.isEmpty) return batches;
    return batches
        .where(
          (b) =>
              b.batchNumber.contains(q) ||
              b.greenProductNameAr.contains(q) ||
              (b.profileNameAr ?? '').contains(q),
        )
        .toList();
  }

  RoastingState copyWith({
    List<RoastProfileEntity>? profiles,
    List<RoastBatchEntity>? batches,
    List<RoastProductOption>? products,
    RoastSummaryEntity? summary,
    RoastBatchStatus? statusFilter,
    bool clearStatusFilter = false,
    String? searchQuery,
    String? errorMessageAr,
    String? successMessageAr,
  }) {
    return RoastingState(
      profiles: profiles ?? this.profiles,
      batches: batches ?? this.batches,
      products: products ?? this.products,
      summary: summary ?? this.summary,
      statusFilter:
          clearStatusFilter ? null : (statusFilter ?? this.statusFilter),
      searchQuery: searchQuery ?? this.searchQuery,
      errorMessageAr: errorMessageAr,
      successMessageAr: successMessageAr,
    );
  }
}

final roastingControllerProvider =
    AsyncNotifierProvider<RoastingController, RoastingState>(
  RoastingController.new,
);

class RoastingController extends AsyncNotifier<RoastingState> {
  String _companyId = '';
  String _branchId = '';
  String _warehouseId = '';

  AccessContext get _accessContext {
    final user = ref.read(authControllerProvider).valueOrNull;
    return user?.toAccessContext() ?? const AccessContext.unauthenticated();
  }

  @override
  Future<RoastingState> build() async {
    final workspace = await ref.watch(companyControllerProvider.future);
    final user = ref.watch(authControllerProvider).valueOrNull;
    final company = workspace.activeCompany;
    if (company == null || user == null) {
      return const RoastingState();
    }
    _companyId = company.id;
    _branchId =
        user.defaultBranchId ?? workspace.branches.firstOrNull?.id ?? '';
    _warehouseId = workspace.warehouses
            .where((w) => w.branchId == _branchId)
            .firstOrNull
            ?.id ??
        workspace.warehouses.firstOrNull?.id ??
        '';

    final repo = ref.watch(roastingRepositoryProvider);
    final ctx = user.toAccessContext();

    final profilesRes = await repo.getProfiles(
      accessContext: ctx,
      companyId: _companyId,
      branchId: _branchId.isEmpty ? null : _branchId,
    );
    final batchesRes = await repo.getBatches(
      accessContext: ctx,
      companyId: _companyId,
      branchId: _branchId.isEmpty ? null : _branchId,
    );
    final summaryRes = await repo.getSummary(
      accessContext: ctx,
      companyId: _companyId,
      branchId: _branchId.isEmpty ? null : _branchId,
    );
    final productsRes = _warehouseId.isEmpty
        ? null
        : await repo.getSelectableProducts(
            accessContext: ctx,
            companyId: _companyId,
            branchId: _branchId,
            warehouseId: _warehouseId,
          );

    final failures = <Failure?>[
      profilesRes.fold<Failure?>((f) => f, (_) => null),
      batchesRes.fold<Failure?>((f) => f, (_) => null),
      summaryRes.fold<Failure?>((f) => f, (_) => null),
      productsRes?.fold<Failure?>((f) => f, (_) => null),
    ];
    final firstError = failures.firstWhere((f) => f != null, orElse: () => null);

    return RoastingState(
      profiles: profilesRes.fold((_) => const [], (p) => p),
      batches: batchesRes.fold((_) => const [], (b) => b),
      summary: summaryRes.fold((_) => const RoastSummaryEntity(), (s) => s),
      products: productsRes?.fold((_) => const [], (p) => p) ?? const [],
      errorMessageAr: firstError?.messageAr,
    );
  }

  void setStatusFilter(RoastBatchStatus? status) {
    final current = state.valueOrNull;
    if (current == null) return;
    state = AsyncData(
      status == null
          ? current.copyWith(clearStatusFilter: true)
          : current.copyWith(statusFilter: status),
    );
  }

  void setSearchQuery(String query) {
    final current = state.valueOrNull;
    if (current == null) return;
    state = AsyncData(current.copyWith(searchQuery: query));
  }

  Future<void> refresh() async {
    ref.invalidateSelf();
    await future;
  }

  Future<bool> createProfile({
    required String code,
    required String nameAr,
    required RoastLevel roastLevel,
    required int chargeTempCMilli,
    required int targetDropTempCMilli,
    required int targetDurationSeconds,
    required int targetWeightLossBps,
    String? notes,
  }) async {
    final result =
        await ref.read(roastingRepositoryProvider).createProfile(
              accessContext: _accessContext,
              companyId: _companyId,
              branchId: _branchId,
              code: code,
              nameAr: nameAr,
              roastLevel: roastLevel,
              chargeTempCMilli: chargeTempCMilli,
              targetDropTempCMilli: targetDropTempCMilli,
              targetDurationSeconds: targetDurationSeconds,
              targetWeightLossBps: targetWeightLossBps,
              notes: notes,
            );
    return _handleMutation(result, successAr: 'تم إنشاء وصفة التحميص.');
  }

  Future<bool> createBatch({
    required String greenProductId,
    String? roastedProductId,
    String? profileId,
    required int greenWeightScaled,
    int? chargeTempCMilli,
    String? machineCode,
    String? notes,
  }) async {
    final user = ref.read(authControllerProvider).valueOrNull;
    final result =
        await ref.read(roastingRepositoryProvider).createDraftBatch(
              accessContext: _accessContext,
              companyId: _companyId,
              branchId: _branchId,
              warehouseId: _warehouseId,
              greenProductId: greenProductId,
              roastedProductId: roastedProductId,
              profileId: profileId,
              greenWeightScaled: greenWeightScaled,
              chargeTempCMilli: chargeTempCMilli,
              machineCode: machineCode,
              operatorUserId: user?.id,
              operatorNameSnapshot: user?.fullName ?? '',
              notes: notes,
            );
    return _handleMutation(result, successAr: 'تم إنشاء دفعة التحميص كمسودة.');
  }

  Future<bool> startBatch(String batchId) async {
    final result = await ref.read(roastingRepositoryProvider).startBatch(
          accessContext: _accessContext,
          companyId: _companyId,
          batchId: batchId,
        );
    return _handleMutation(result, successAr: 'بدأ التحميص.');
  }

  Future<bool> markCooling(String batchId, {int? dropTempCMilli}) async {
    final result = await ref.read(roastingRepositoryProvider).markCooling(
          accessContext: _accessContext,
          companyId: _companyId,
          batchId: batchId,
          dropTempCMilli: dropTempCMilli,
        );
    return _handleMutation(result, successAr: 'الدفعة في مرحلة التبريد.');
  }

  Future<bool> completeBatch({
    required String batchId,
    required int roastedWeightScaled,
    String? roastedProductId,
    int? dropTempCMilli,
    String? roastNotes,
    int? cuppingScoreBps,
  }) async {
    final result = await ref.read(roastingRepositoryProvider).completeBatch(
          accessContext: _accessContext,
          companyId: _companyId,
          batchId: batchId,
          roastedWeightScaled: roastedWeightScaled,
          roastedProductId: roastedProductId,
          dropTempCMilli: dropTempCMilli,
          roastNotes: roastNotes,
          cuppingScoreBps: cuppingScoreBps,
        );
    return _handleMutation(result, successAr: 'تم إكمال الدفعة وتحديث المخزون.');
  }

  Future<bool> cancelBatch(String batchId, String reason) async {
    final result = await ref.read(roastingRepositoryProvider).cancelBatch(
          accessContext: _accessContext,
          companyId: _companyId,
          batchId: batchId,
          reason: reason,
        );
    return _handleMutation(result, successAr: 'تم إلغاء الدفعة.');
  }

  bool _handleMutation(
    Either<Failure, Object?> result, {
    required String successAr,
  }) {
    final current = state.valueOrNull ?? const RoastingState();
    return result.fold(
      (failure) {
        state = AsyncData(current.copyWith(errorMessageAr: failure.messageAr));
        return false;
      },
      (_) {
        state = AsyncData(
          current.copyWith(successMessageAr: successAr, errorMessageAr: null),
        );
        refresh();
        return true;
      },
    );
  }
}
