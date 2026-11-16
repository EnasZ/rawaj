import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/password_hasher.dart';
import 'package:bizflow/core/utils/id_generator.dart';
import 'package:bizflow/features/company_and_branches/domain/entities/company_entity.dart';
import 'package:bizflow/features/company_and_branches/domain/repositories/i_company_repository.dart';

/// UseCase for atomically bootstrapping a new Company, Main Branch, Default Warehouse,
/// System Roles, and Owner User account.
class CreateInitialCompanyUseCase {
  final ICompanyRepository _repository;
  final PasswordHasher _passwordHasher;

  const CreateInitialCompanyUseCase(this._repository, this._passwordHasher);

  Future<Either<Failure, CompanySetupBundle>> execute({
    required String companyCode,
    required String companyNameAr,
    String? companyNameEn,
    String? taxNumber,
    required String baseCurrency,
    bool allowNegativeStock = true,
    required String mainBranchNameAr,
    required String invoicePrefix,
    required String defaultWarehouseNameAr,
    required String adminUsername,
    required String adminFullName,
    required String adminPassword,
  }) async {
    if (companyCode.trim().isEmpty || companyNameAr.trim().isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_INVALID_COMPANY_DATA',
          messageAr: 'يرجى إدخال رمز الشركة واسم الشركة بالعربية.',
          messageEn: 'Company code and Arabic company name are required.',
        ),
      );
    }

    if (adminUsername.trim().length < 3 || adminPassword.length < 8) {
      return const Left(
        ValidationFailure(
          code: 'ERR_WEAK_ADMIN_CREDENTIALS',
          messageAr:
              'يجب أن يتكون اسم المستخدم من 3 أحرف على الأقل وكلمة المرور من 8 أحرف على الأقل.',
          messageEn:
              'Username must be at least 3 characters and password at least 8 characters.',
        ),
      );
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    final companyId = IdGenerator.newUuidV7();
    final branchId = IdGenerator.newUuidV7();
    final warehouseId = IdGenerator.newUuidV7();
    final adminUserId = IdGenerator.newUuidV7();

    final salt = _passwordHasher.generateSalt();
    final passwordHash = await _passwordHasher.hashSecret(
      plaintext: adminPassword,
      saltHex: salt,
    );

    final company = CompanyEntity(
      id: companyId,
      code: companyCode.trim().toUpperCase(),
      nameAr: companyNameAr.trim(),
      nameEn: companyNameEn?.trim(),
      taxNumber: taxNumber?.trim(),
      baseCurrency: baseCurrency.trim().toUpperCase(),
      allowNegativeStock: allowNegativeStock,
      createdAt: now,
    );

    final mainBranch = BranchEntity(
      id: branchId,
      companyId: companyId,
      code: 'BR01',
      nameAr: mainBranchNameAr.trim(),
      invoicePrefix: invoicePrefix.trim().toUpperCase(),
      isMainBranch: true,
    );

    final defaultWarehouse = WarehouseEntity(
      id: warehouseId,
      companyId: companyId,
      branchId: branchId,
      code: 'WH01',
      nameAr: defaultWarehouseNameAr.trim(),
      isDefaultPosWarehouse: true,
    );

    return _repository.createInitialCompanyAtomically(
      company: company,
      mainBranch: mainBranch,
      defaultWarehouse: defaultWarehouse,
      adminUserId: adminUserId,
      adminUsername: adminUsername.trim().toLowerCase(),
      adminFullName: adminFullName.trim(),
      passwordHash: passwordHash,
      passwordSalt: salt,
    );
  }
}
