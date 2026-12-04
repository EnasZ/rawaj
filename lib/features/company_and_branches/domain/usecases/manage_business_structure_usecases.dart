import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/core/utils/id_generator.dart';
import 'package:bizflow/features/company_and_branches/domain/entities/company_entity.dart';
import 'package:bizflow/features/company_and_branches/domain/repositories/i_company_repository.dart';

/// Domain UseCases for managing Companies, Branches, and Warehouses with
/// strict input validation, company isolation, and RBAC checks.
class ManageBusinessStructureUseCases {
  final ICompanyRepository _repository;

  const ManageBusinessStructureUseCases(this._repository);

  Future<Either<Failure, CompanyEntity>> updateCompany({
    required AccessContext accessContext,
    required CompanyEntity updatedCompany,
  }) async {
    final authCheck = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: updatedCompany.id,
      requiredPermission: PermissionKeys.companyManage,
    );
    if (authCheck.isLeft()) {
      return authCheck.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    if (updatedCompany.nameAr.trim().isEmpty ||
        updatedCompany.baseCurrency.trim().isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_INVALID_COMPANY_UPDATE',
          messageAr: 'اسم الشركة بالعربية والعملة الأساسية حقول إلزامية.',
          messageEn: 'Company Arabic name and base currency are required.',
        ),
      );
    }

    return _repository.updateCompany(
      accessContext: accessContext,
      company: updatedCompany,
    );
  }

  Future<Either<Failure, BranchEntity>> createBranch({
    required AccessContext accessContext,
    required String companyId,
    required String code,
    required String nameAr,
    String? nameEn,
    String? phone,
    String? address,
    required String invoicePrefix,
    bool createDefaultWarehouse = false,
    String? defaultWarehouseNameAr,
    bool linkWithMainBranch = false,
    bool shareBranchVisibilityWithStaff = false,
  }) async {
    final authCheck = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: companyId,
      requiredPermission: PermissionKeys.branchManage,
    );
    if (authCheck.isLeft()) {
      return authCheck.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    if (code.trim().isEmpty ||
        nameAr.trim().isEmpty ||
        invoicePrefix.trim().isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_INVALID_BRANCH_INPUT',
          messageAr: 'رمز الفرع، اسم الفرع، وبادئة الفواتير حقول إلزامية.',
          messageEn: 'Branch code, Arabic name, and invoice prefix are required.',
        ),
      );
    }

    final branch = BranchEntity(
      id: IdGenerator.newUuidV7(),
      companyId: companyId,
      code: code.trim().toUpperCase(),
      nameAr: nameAr.trim(),
      nameEn: nameEn?.trim(),
      phone: phone?.trim(),
      address: address?.trim(),
      invoicePrefix: invoicePrefix.trim().toUpperCase(),
      isMainBranch: false,
      isActive: true,
    );

    return _repository.createBranch(
      accessContext: accessContext,
      branch: branch,
      createDefaultWarehouse: createDefaultWarehouse,
      defaultWarehouseNameAr: defaultWarehouseNameAr,
      linkWithMainBranch: linkWithMainBranch,
      shareBranchVisibilityWithStaff: shareBranchVisibilityWithStaff,
    );
  }

  Future<Either<Failure, BranchLinkSummary>> linkAllBranchesWithMain({
    required AccessContext accessContext,
    required String companyId,
    bool createMissingWarehouses = true,
    bool includeAllActiveStaff = true,
    bool shareSuppliersFromMain = true,
  }) async {
    final authCheck = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: companyId,
      requiredPermission: PermissionKeys.branchManage,
    );
    if (authCheck.isLeft()) {
      return authCheck.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    return _repository.linkAllBranchesWithMain(
      accessContext: accessContext,
      companyId: companyId,
      createMissingWarehouses: createMissingWarehouses,
      includeAllActiveStaff: includeAllActiveStaff,
      shareSuppliersFromMain: shareSuppliersFromMain,
    );
  }

  Future<Either<Failure, BranchEntity>> updateBranch({
    required AccessContext accessContext,
    required BranchEntity updatedBranch,
  }) async {
    final authCheck = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: updatedBranch.companyId,
      requiredPermission: PermissionKeys.branchManage,
    );
    if (authCheck.isLeft()) {
      return authCheck.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    if (updatedBranch.nameAr.trim().isEmpty ||
        updatedBranch.invoicePrefix.trim().isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_INVALID_BRANCH_UPDATE',
          messageAr: 'اسم الفرع بالعربية وبادئة الفواتير حقول إلزامية.',
          messageEn: 'Branch Arabic name and invoice prefix are required.',
        ),
      );
    }

    return _repository.updateBranch(
      accessContext: accessContext,
      branch: updatedBranch,
    );
  }

  Future<Either<Failure, BranchEntity>> setBranchActiveStatus({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required bool isActive,
  }) async {
    final authCheck = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: companyId,
      requiredPermission: PermissionKeys.branchManage,
    );
    if (authCheck.isLeft()) {
      return authCheck.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    return _repository.setBranchActiveStatus(
      accessContext: accessContext,
      companyId: companyId,
      branchId: branchId,
      isActive: isActive,
    );
  }

  Future<Either<Failure, WarehouseEntity>> createWarehouse({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String code,
    required String nameAr,
    String? nameEn,
    bool isDefaultPosWarehouse = false,
  }) async {
    // Requires both warehouse.manage permission AND access to the target branch!
    final authCheck = AuthorizationGuard.checkBranchPermission(
      context: accessContext,
      targetCompanyId: companyId,
      targetBranchId: branchId,
      requiredPermission: PermissionKeys.warehouseManage,
    );
    if (authCheck.isLeft()) {
      return authCheck.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    if (code.trim().isEmpty || nameAr.trim().isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_INVALID_WAREHOUSE_INPUT',
          messageAr: 'رمز المستودع واسم المستودع بالعربية حقول إلزامية.',
          messageEn: 'Warehouse code and Arabic name are required.',
        ),
      );
    }

    final warehouse = WarehouseEntity(
      id: IdGenerator.newUuidV7(),
      companyId: companyId,
      branchId: branchId,
      code: code.trim().toUpperCase(),
      nameAr: nameAr.trim(),
      nameEn: nameEn?.trim(),
      isDefaultPosWarehouse: isDefaultPosWarehouse,
      isActive: true,
    );

    return _repository.createWarehouse(
      accessContext: accessContext,
      warehouse: warehouse,
    );
  }

  Future<Either<Failure, WarehouseEntity>> setWarehouseActiveStatus({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String warehouseId,
    required bool isActive,
  }) async {
    final authCheck = AuthorizationGuard.checkBranchPermission(
      context: accessContext,
      targetCompanyId: companyId,
      targetBranchId: branchId,
      requiredPermission: PermissionKeys.warehouseManage,
    );
    if (authCheck.isLeft()) {
      return authCheck.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    return _repository.setWarehouseActiveStatus(
      accessContext: accessContext,
      companyId: companyId,
      branchId: branchId,
      warehouseId: warehouseId,
      isActive: isActive,
    );
  }

  Future<Either<Failure, BranchCreditSettingsEntity>> updateBranchCreditSettings({
    required AccessContext accessContext,
    required BranchCreditSettingsEntity settings,
  }) async {
    final authCheck = AuthorizationGuard.checkBranchPermission(
      context: accessContext,
      targetCompanyId: settings.companyId,
      targetBranchId: settings.branchId,
      requiredPermission: PermissionKeys.branchManage,
    );
    if (authCheck.isLeft()) {
      return authCheck.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    if (settings.defaultDueDays < 0 || settings.defaultDueDays > 3650) {
      return const Left(
        ValidationFailure(
          code: 'ERR_INVALID_BRANCH_DUE_DAYS',
          messageAr: 'مدة الاستحقاق الافتراضية يجب أن تكون بين 0 و 3650 يوماً.',
          messageEn: 'Default due days must be between 0 and 3650.',
        ),
      );
    }

    return _repository.updateBranchCreditSettings(
      accessContext: accessContext,
      settings: settings,
    );
  }
}
