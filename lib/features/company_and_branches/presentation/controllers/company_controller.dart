import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:bizflow/core/database/database_provider.dart';
import 'package:bizflow/features/auth_and_users/presentation/controllers/auth_controller.dart';
import 'package:bizflow/features/company_and_branches/data/repositories/company_repository_impl.dart';
import 'package:bizflow/features/company_and_branches/domain/entities/company_entity.dart';
import 'package:bizflow/features/company_and_branches/domain/repositories/i_company_repository.dart';
import 'package:bizflow/features/company_and_branches/domain/usecases/manage_business_structure_usecases.dart';
import 'package:bizflow/features/company_and_branches/domain/usecases/setup_initial_company_usecase.dart';
import 'package:bizflow/features/settings/presentation/controllers/settings_controller.dart';

final companyRepositoryProvider = Provider<ICompanyRepository>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return CompanyRepositoryImpl(db);
});

final setupInitialCompanyUseCaseProvider =
    Provider<SetupInitialCompanyUseCase>((ref) {
  final repo = ref.watch(companyRepositoryProvider);
  final hasher = ref.watch(passwordHasherProvider);
  return SetupInitialCompanyUseCase(repo, hasher);
});

final manageBusinessStructureUseCasesProvider =
    Provider<ManageBusinessStructureUseCases>((ref) {
  final repo = ref.watch(companyRepositoryProvider);
  return ManageBusinessStructureUseCases(repo);
});

final companiesListProvider =
    AsyncNotifierProvider<CompaniesController, List<CompanyEntity>>(
  CompaniesController.new,
);

/// Aggregated active company, branch, and warehouse workspace state consumed by Cash, Reports, Backup, Sync, and Restaurant controllers.
class CompanyWorkspaceState {
  final List<CompanyEntity> companies;
  final CompanyEntity? activeCompany;
  final List<BranchEntity> branches;
  final List<WarehouseEntity> warehouses;
  final List<BranchCreditSettingsEntity> branchCreditSettings;

  const CompanyWorkspaceState({
    this.companies = const [],
    this.activeCompany,
    this.branches = const [],
    this.warehouses = const [],
    this.branchCreditSettings = const [],
  });

  BranchCreditSettingsEntity creditSettingsForBranch(String branchId) {
    return branchCreditSettings
            .where((s) => s.branchId == branchId)
            .firstOrNull ??
        BranchCreditSettingsEntity(
          branchId: branchId,
          companyId: activeCompany?.id ?? '',
        );
  }
}

final companyControllerProvider =
    FutureProvider<CompanyWorkspaceState>((ref) async {
  final companies = await ref.watch(companiesListProvider.future);
  final authUser = ref.watch(authControllerProvider).valueOrNull;
  final settings = ref.watch(settingsControllerProvider).valueOrNull;

  CompanyEntity? activeCompany;
  if (authUser != null) {
    activeCompany =
        companies.where((c) => c.id == authUser.companyId).firstOrNull;
  }
  if (activeCompany == null && settings?.activeCompanyId != null) {
    activeCompany =
        companies.where((c) => c.id == settings!.activeCompanyId).firstOrNull;
  }
  activeCompany ??= companies.isNotEmpty ? companies.first : null;

  if (activeCompany == null) {
    return const CompanyWorkspaceState();
  }

  final repo = ref.watch(companyRepositoryProvider);
  final branchesRes = await repo.getBranchesByCompany(
    activeCompany.id,
    accessContext: authUser?.toAccessContext(),
  );
  final branches = branchesRes.fold((_) => const <BranchEntity>[], (b) => b);

  final warehousesRes = await repo.getWarehousesByCompany(
    activeCompany.id,
    accessContext: authUser?.toAccessContext(),
  );
  final warehouses =
      warehousesRes.fold((_) => const <WarehouseEntity>[], (w) => w);

  final creditSettingsRes = authUser != null
      ? await repo.listCompanyBranchCreditSettings(
          accessContext: authUser.toAccessContext(),
          companyId: activeCompany.id,
        )
      : null;
  final creditSettings = creditSettingsRes?.fold(
        (_) => const <BranchCreditSettingsEntity>[],
        (s) => s,
      ) ??
      const <BranchCreditSettingsEntity>[];

  return CompanyWorkspaceState(
    companies: companies,
    activeCompany: activeCompany,
    branches: branches,
    warehouses: warehouses,
    branchCreditSettings: creditSettings,
  );
});

class CompaniesController extends AsyncNotifier<List<CompanyEntity>> {
  @override
  Future<List<CompanyEntity>> build() async {
    final repo = ref.watch(companyRepositoryProvider);
    final result = await repo.getAllCompanies();
    return result.fold((l) => throw l, (r) => r);
  }

  Future<bool> setupInitialCompany(SetupInitialCompanyParams params) async {
    state = const AsyncLoading();
    final useCase = ref.read(setupInitialCompanyUseCaseProvider);
    final result = await useCase.execute(params);

    return result.fold(
      (failure) {
        state = AsyncError(failure, StackTrace.current);
        return false;
      },
      (bundle) async {
        await ref.read(settingsControllerProvider.notifier).setActiveTenant(
              companyId: bundle.company.id,
              branchId: bundle.mainBranch.id,
            );
        ref.invalidateSelf();
        return true;
      },
    );
  }

  Future<String?> updateCompany(CompanyEntity updatedCompany) async {
    final currentUser = ref.read(authControllerProvider).valueOrNull;
    if (currentUser == null) {
      return 'Unauthenticated';
    }
    final useCases = ref.read(manageBusinessStructureUseCasesProvider);
    final result = await useCases.updateCompany(
      accessContext: currentUser.toAccessContext(),
      updatedCompany: updatedCompany,
    );
    return result.fold(
      (failure) => failure.messageAr,
      (_) {
        ref.invalidateSelf();
        return null;
      },
    );
  }

  Future<String?> createBranch({
    required String companyId,
    required String code,
    required String nameAr,
    String? nameEn,
    String? phone,
    String? address,
    required String invoicePrefix,
  }) async {
    final currentUser = ref.read(authControllerProvider).valueOrNull;
    if (currentUser == null) {
      return 'Unauthenticated';
    }
    final useCases = ref.read(manageBusinessStructureUseCasesProvider);
    final result = await useCases.createBranch(
      accessContext: currentUser.toAccessContext(),
      companyId: companyId,
      code: code,
      nameAr: nameAr,
      nameEn: nameEn,
      phone: phone,
      address: address,
      invoicePrefix: invoicePrefix,
    );
    return result.fold(
      (failure) => failure.messageAr,
      (_) {
        ref.invalidateSelf();
        return null;
      },
    );
  }

  Future<String?> updateBranch(BranchEntity updatedBranch) async {
    final currentUser = ref.read(authControllerProvider).valueOrNull;
    if (currentUser == null) {
      return 'Unauthenticated';
    }
    final useCases = ref.read(manageBusinessStructureUseCasesProvider);
    final result = await useCases.updateBranch(
      accessContext: currentUser.toAccessContext(),
      updatedBranch: updatedBranch,
    );
    return result.fold(
      (failure) => failure.messageAr,
      (_) {
        ref.invalidateSelf();
        return null;
      },
    );
  }

  Future<String?> toggleBranchStatus({
    required String companyId,
    required String branchId,
    required bool isActive,
  }) async {
    final currentUser = ref.read(authControllerProvider).valueOrNull;
    if (currentUser == null) return 'Unauthenticated';

    final useCases = ref.read(manageBusinessStructureUseCasesProvider);
    final res = await useCases.setBranchActiveStatus(
      accessContext: currentUser.toAccessContext(),
      companyId: companyId,
      branchId: branchId,
      isActive: isActive,
    );
    return res.fold(
      (f) => f.messageAr,
      (_) {
        ref.invalidateSelf();
        return null;
      },
    );
  }

  Future<String?> createWarehouse({
    required String companyId,
    required String branchId,
    required String code,
    required String nameAr,
    String? nameEn,
    bool isDefaultPosWarehouse = false,
  }) async {
    final currentUser = ref.read(authControllerProvider).valueOrNull;
    if (currentUser == null) return 'Unauthenticated';

    final useCases = ref.read(manageBusinessStructureUseCasesProvider);
    final res = await useCases.createWarehouse(
      accessContext: currentUser.toAccessContext(),
      companyId: companyId,
      branchId: branchId,
      code: code,
      nameAr: nameAr,
      nameEn: nameEn,
      isDefaultPosWarehouse: isDefaultPosWarehouse,
    );
    return res.fold(
      (f) => f.messageAr,
      (_) {
        ref.invalidateSelf();
        return null;
      },
    );
  }

  Future<String?> toggleWarehouseStatus({
    required String companyId,
    required String branchId,
    required String warehouseId,
    required bool isActive,
  }) async {
    final currentUser = ref.read(authControllerProvider).valueOrNull;
    if (currentUser == null) return 'Unauthenticated';

    final useCases = ref.read(manageBusinessStructureUseCasesProvider);
    final res = await useCases.setWarehouseActiveStatus(
      accessContext: currentUser.toAccessContext(),
      companyId: companyId,
      branchId: branchId,
      warehouseId: warehouseId,
      isActive: isActive,
    );
    return res.fold(
      (f) => f.messageAr,
      (_) {
        ref.invalidateSelf();
        return null;
      },
    );
  }

  Future<String?> updateBranchCreditSettings(
    BranchCreditSettingsEntity settings,
  ) async {
    final currentUser = ref.read(authControllerProvider).valueOrNull;
    if (currentUser == null) return 'Unauthenticated';

    final useCases = ref.read(manageBusinessStructureUseCasesProvider);
    final res = await useCases.updateBranchCreditSettings(
      accessContext: currentUser.toAccessContext(),
      settings: settings,
    );
    return res.fold(
      (f) => f.messageAr,
      (_) {
        ref.invalidateSelf();
        ref.invalidate(companyControllerProvider);
        return null;
      },
    );
  }
}
