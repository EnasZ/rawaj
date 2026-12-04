import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:bizflow/core/database/database_provider.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/auth_and_users/presentation/controllers/auth_controller.dart';
import 'package:bizflow/features/company_and_branches/domain/entities/company_entity.dart';
import 'package:bizflow/features/company_and_branches/presentation/controllers/company_controller.dart';
import 'package:bizflow/features/purchases_and_suppliers/domain/entities/purchase_entities.dart';
import 'package:bizflow/features/purchases_and_suppliers/presentation/controllers/purchases_controller.dart';
import 'package:bizflow/features/reports_and_dashboard/data/repositories/reports_repository_impl.dart';
import 'package:bizflow/features/reports_and_dashboard/domain/entities/report_entities.dart';
import 'package:bizflow/features/reports_and_dashboard/domain/repositories/i_reports_repository.dart';
import 'package:bizflow/features/reports_and_dashboard/domain/services/i_report_export_service.dart';
import 'package:bizflow/features/reports_and_dashboard/domain/usecases/generate_reports_usecases.dart';

final reportsRepositoryProvider = Provider<IReportsRepository>((ref) {
  return ReportsRepositoryImpl(ref.watch(appDatabaseProvider));
});

final reportExportServiceProvider = Provider<IReportExportService>((ref) {
  return const ReportExportServiceImpl();
});

final generateComprehensiveReportBundleUseCaseProvider =
    Provider<GenerateComprehensiveReportBundleUseCase>((ref) {
  return GenerateComprehensiveReportBundleUseCase(
    ref.watch(reportsRepositoryProvider),
  );
});

enum ReportDatePreset {
  allTime,
  today,
  last7Days,
  thisMonth,
  custom,
}

class ReportsDashboardState {
  final String companyId;
  final String companyNameAr;
  final String currencyCode;
  final List<BranchEntity> branches;
  final List<SupplierEntity> suppliers;
  final ReportFilterQuery filter;
  final ReportDatePreset activeDatePreset;
  final ComprehensiveBusinessReportBundle? reportBundle;
  final bool isLoading;
  final String? errorMessage;

  const ReportsDashboardState({
    required this.companyId,
    this.companyNameAr = '',
    this.currencyCode = 'SAR',
    this.branches = const [],
    this.suppliers = const [],
    required this.filter,
    this.activeDatePreset = ReportDatePreset.allTime,
    this.reportBundle,
    this.isLoading = false,
    this.errorMessage,
  });

  ReportsDashboardState copyWith({
    String? companyId,
    String? companyNameAr,
    String? currencyCode,
    List<BranchEntity>? branches,
    List<SupplierEntity>? suppliers,
    ReportFilterQuery? filter,
    ReportDatePreset? activeDatePreset,
    ComprehensiveBusinessReportBundle? reportBundle,
    bool? isLoading,
    String? errorMessage,
    bool clearError = false,
  }) {
    return ReportsDashboardState(
      companyId: companyId ?? this.companyId,
      companyNameAr: companyNameAr ?? this.companyNameAr,
      currencyCode: currencyCode ?? this.currencyCode,
      branches: branches ?? this.branches,
      suppliers: suppliers ?? this.suppliers,
      filter: filter ?? this.filter,
      activeDatePreset: activeDatePreset ?? this.activeDatePreset,
      reportBundle: reportBundle ?? this.reportBundle,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

class ReportsDashboardController
    extends AsyncNotifier<ReportsDashboardState> {
  @override
  Future<ReportsDashboardState> build() async {
    final companiesState = await ref.watch(companyControllerProvider.future);
    final activeCompany = companiesState.activeCompany;
    if (activeCompany == null) {
      return const ReportsDashboardState(
        companyId: '',
        filter: ReportFilterQuery(companyId: ''),
      );
    }

    final initialFilter = ReportFilterQuery(companyId: activeCompany.id);
    return _fetchState(
      company: activeCompany,
      filter: initialFilter,
      preset: ReportDatePreset.allTime,
    );
  }

  AccessContext _resolveAccessContext(
    String companyId,
    List<BranchEntity> branches,
  ) {
    final session = ref.read(authControllerProvider).valueOrNull;
    if (session != null && session.companyId == companyId) {
      return session.toAccessContext();
    }
    return const AccessContext.unauthenticated();
  }

  Future<ReportsDashboardState> _fetchState({
    required CompanyEntity company,
    required ReportFilterQuery filter,
    required ReportDatePreset preset,
  }) async {
    final compRepo = ref.read(companyRepositoryProvider);
    final branchesRes = await compRepo.getBranchesForCompany(company.id);
    final allBranches =
        branchesRes.fold((_) => <BranchEntity>[], (list) => list);

    final accessContext = _resolveAccessContext(company.id, allBranches);
    final permittedBranches =
        allBranches.where((b) => accessContext.canAccessBranch(b.id)).toList();

    final purRepo = ref.read(purchasesRepositoryProvider);
    final suppliersRes = await purRepo.getSuppliers(
      accessContext: accessContext,
      companyId: company.id,
      branchId: filter.branchId,
      activeOnly: true,
    );
    final suppliers =
        suppliersRes.fold((_) => <SupplierEntity>[], (list) => list);

    final useCase = ref.read(generateComprehensiveReportBundleUseCaseProvider);
    final result = await useCase(
      accessContext: accessContext,
      filter: filter,
    );

    return result.fold(
      (failure) => ReportsDashboardState(
        companyId: company.id,
        companyNameAr: company.nameAr,
        currencyCode: company.baseCurrency,
        branches: permittedBranches,
        suppliers: suppliers,
        filter: filter,
        activeDatePreset: preset,
        reportBundle: null,
        isLoading: false,
        errorMessage: failure.messageAr,
      ),
      (bundle) => ReportsDashboardState(
        companyId: company.id,
        companyNameAr: company.nameAr,
        currencyCode: company.baseCurrency,
        branches: permittedBranches,
        suppliers: suppliers,
        filter: filter,
        activeDatePreset: preset,
        reportBundle: bundle,
        isLoading: false,
        errorMessage: null,
      ),
    );
  }

  Future<void> refreshReports() async {
    final current = state.valueOrNull;
    if (current == null || current.companyId.isEmpty) {
      ref.invalidateSelf();
      return;
    }
    state = AsyncData(current.copyWith(isLoading: true, clearError: true));
    final companiesState = await ref.read(companyControllerProvider.future);
    final activeCompany = companiesState.activeCompany;
    if (activeCompany == null) return;

    final updated = await _fetchState(
      company: activeCompany,
      filter: current.filter,
      preset: current.activeDatePreset,
    );
    state = AsyncData(updated);
  }

  Future<void> setBranchFilter(String? branchId) async {
    final current = state.valueOrNull;
    if (current == null || current.companyId.isEmpty) return;

    final nextFilter = branchId == null || branchId.isEmpty
        ? current.filter.copyWith(clearBranchId: true)
        : current.filter.copyWith(branchId: branchId);

    state = AsyncData(
      current.copyWith(
        filter: nextFilter,
        isLoading: true,
        clearError: true,
      ),
    );

    final companiesState = await ref.read(companyControllerProvider.future);
    final activeCompany = companiesState.activeCompany;
    if (activeCompany == null) return;

    final updated = await _fetchState(
      company: activeCompany,
      filter: nextFilter,
      preset: current.activeDatePreset,
    );
    state = AsyncData(updated);
  }

  Future<void> setSupplierFilter(String? supplierId) async {
    final current = state.valueOrNull;
    if (current == null || current.companyId.isEmpty) return;

    final nextFilter = supplierId == null || supplierId.isEmpty
        ? current.filter.copyWith(clearSupplierId: true)
        : current.filter.copyWith(supplierId: supplierId);

    state = AsyncData(
      current.copyWith(
        filter: nextFilter,
        isLoading: true,
        clearError: true,
      ),
    );

    final companiesState = await ref.read(companyControllerProvider.future);
    final activeCompany = companiesState.activeCompany;
    if (activeCompany == null) return;

    final updated = await _fetchState(
      company: activeCompany,
      filter: nextFilter,
      preset: current.activeDatePreset,
    );
    state = AsyncData(updated);
  }

  Future<void> setDatePreset(ReportDatePreset preset) async {
    final current = state.valueOrNull;
    if (current == null || current.companyId.isEmpty) return;

    final now = DateTime.now();
    int? fromMs;
    int? toMs;

    switch (preset) {
      case ReportDatePreset.allTime:
        fromMs = null;
        toMs = null;
      case ReportDatePreset.today:
        fromMs = DateTime(now.year, now.month, now.day).millisecondsSinceEpoch;
        toMs = DateTime(
          now.year,
          now.month,
          now.day,
          23,
          59,
          59,
          999,
        ).millisecondsSinceEpoch;
      case ReportDatePreset.last7Days:
        final start = DateTime(
          now.year,
          now.month,
          now.day,
        ).subtract(const Duration(days: 6));
        fromMs = start.millisecondsSinceEpoch;
        toMs = DateTime(
          now.year,
          now.month,
          now.day,
          23,
          59,
          59,
          999,
        ).millisecondsSinceEpoch;
      case ReportDatePreset.thisMonth:
        fromMs = DateTime(now.year, now.month, 1).millisecondsSinceEpoch;
        toMs = DateTime(
          now.year,
          now.month,
          now.day,
          23,
          59,
          59,
          999,
        ).millisecondsSinceEpoch;
      case ReportDatePreset.custom:
        fromMs = current.filter.fromEpochMs;
        toMs = current.filter.toEpochMs;
    }

    final nextFilter = current.filter.copyWith(
      fromEpochMs: fromMs,
      clearFromEpochMs: fromMs == null,
      toEpochMs: toMs,
      clearToEpochMs: toMs == null,
    );

    state = AsyncData(
      current.copyWith(
        filter: nextFilter,
        activeDatePreset: preset,
        isLoading: true,
        clearError: true,
      ),
    );

    final companiesState = await ref.read(companyControllerProvider.future);
    final activeCompany = companiesState.activeCompany;
    if (activeCompany == null) return;

    final updated = await _fetchState(
      company: activeCompany,
      filter: nextFilter,
      preset: preset,
    );
    state = AsyncData(updated);
  }

  Future<void> setCustomDateRange({
    required int? fromEpochMs,
    required int? toEpochMs,
  }) async {
    final current = state.valueOrNull;
    if (current == null || current.companyId.isEmpty) return;

    final nextFilter = current.filter.copyWith(
      fromEpochMs: fromEpochMs,
      clearFromEpochMs: fromEpochMs == null,
      toEpochMs: toEpochMs,
      clearToEpochMs: toEpochMs == null,
    );

    state = AsyncData(
      current.copyWith(
        filter: nextFilter,
        activeDatePreset: ReportDatePreset.custom,
        isLoading: true,
        clearError: true,
      ),
    );

    final companiesState = await ref.read(companyControllerProvider.future);
    final activeCompany = companiesState.activeCompany;
    if (activeCompany == null) return;

    final updated = await _fetchState(
      company: activeCompany,
      filter: nextFilter,
      preset: ReportDatePreset.custom,
    );
    state = AsyncData(updated);
  }
}

final reportsDashboardControllerProvider =
    AsyncNotifierProvider<ReportsDashboardController, ReportsDashboardState>(
  ReportsDashboardController.new,
);
