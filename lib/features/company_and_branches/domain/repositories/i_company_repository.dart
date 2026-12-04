import 'package:fpdart/fpdart.dart';
import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/company_and_branches/domain/entities/company_entity.dart';

/// Repository contract for managing Companies, Branches, Warehouses, and Audit Logs.
/// Enforces tenant isolation and RBAC via [AccessContext].
abstract interface class ICompanyRepository {
  Future<Either<Failure, List<CompanyEntity>>> getAllCompanies();

  Future<Either<Failure, List<BranchEntity>>> getBranchesByCompany(
    String companyId, {
    AccessContext? accessContext,
  });

  Future<Either<Failure, List<BranchEntity>>> getBranchesForCompany(
    String companyId, {
    AccessContext? accessContext,
  });

  Future<Either<Failure, List<WarehouseEntity>>> getWarehousesByCompany(
    String companyId, {
    String? branchId,
    AccessContext? accessContext,
  });

  Future<Either<Failure, List<AuditLogEntity>>> getAuditLogsByCompany({
    required AccessContext accessContext,
    required String companyId,
  });

  /// Atomically creates a Company, seeds its 5 Initial Roles + Permissions,
  /// creates its Main Branch, Default Warehouse, Owner User, and Branch Assignment.
  Future<Either<Failure, CompanySetupBundle>> createInitialCompanyAtomically({
    required CompanyEntity company,
    required BranchEntity mainBranch,
    required WarehouseEntity defaultWarehouse,
    required String adminUserId,
    required String adminUsername,
    required String adminFullName,
    required String passwordHash,
    required String passwordSalt,
  });

  Future<Either<Failure, CompanyEntity>> updateCompany({
    required AccessContext accessContext,
    required CompanyEntity company,
  });

  Future<Either<Failure, BranchEntity>> createBranch({
    required AccessContext accessContext,
    BranchEntity? branch,
    String? companyId,
    String? code,
    String? nameAr,
    String? nameEn,
    String? phone,
    String? address,
    String? invoicePrefix,
    bool isMainBranch = false,
    bool createDefaultWarehouse = false,
    String? defaultWarehouseNameAr,
    bool linkWithMainBranch = false,
    bool shareBranchVisibilityWithStaff = false,
  });

  /// Links all active branches in the company with the Main Branch so every
  /// branch has a default POS warehouse, synced credit/supplier policies,
  /// and mutual cross-branch visibility across active users.
  Future<Either<Failure, BranchLinkSummary>> linkAllBranchesWithMain({
    required AccessContext accessContext,
    required String companyId,
    bool createMissingWarehouses = true,
    bool includeAllActiveStaff = true,
    bool shareSuppliersFromMain = true,
  });

  Future<Either<Failure, BranchEntity>> updateBranch({
    required AccessContext accessContext,
    required BranchEntity branch,
  });

  Future<Either<Failure, BranchEntity>> setBranchActiveStatus({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required bool isActive,
  });

  Future<Either<Failure, WarehouseEntity>> createWarehouse({
    required AccessContext accessContext,
    WarehouseEntity? warehouse,
    String? companyId,
    String? branchId,
    String? code,
    String? nameAr,
    String? nameEn,
    bool? isDefaultPosWarehouse,
    bool? isDefaultForBranch,
  });

  Future<Either<Failure, WarehouseEntity>> setWarehouseActiveStatus({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String warehouseId,
    required bool isActive,
  });

  Future<Either<Failure, BranchCreditSettingsEntity>> getBranchCreditSettings({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
  });

  Future<Either<Failure, List<BranchCreditSettingsEntity>>>
      listCompanyBranchCreditSettings({
    required AccessContext accessContext,
    required String companyId,
  });

  Future<Either<Failure, BranchCreditSettingsEntity>> updateBranchCreditSettings({
    required AccessContext accessContext,
    required BranchCreditSettingsEntity settings,
  });
}
