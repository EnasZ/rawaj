import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/password_hasher.dart';
import 'package:bizflow/core/utils/id_generator.dart';
import 'package:bizflow/features/company_and_branches/domain/entities/company_entity.dart';
import 'package:bizflow/features/company_and_branches/domain/repositories/i_company_repository.dart';

class SetupInitialCompanyParams {
  final String companyCode;
  final String companyNameAr;
  final String? companyNameEn;
  final String? taxNumber;
  final String baseCurrency;
  final String mainBranchNameAr;
  final String invoicePrefix;
  final String mainWarehouseNameAr;
  final String adminUsername;
  final String adminFullName;
  final String adminPlaintextPassword;

  const SetupInitialCompanyParams({
    required this.companyCode,
    required this.companyNameAr,
    this.companyNameEn,
    this.taxNumber,
    required this.baseCurrency,
    required this.mainBranchNameAr,
    required this.invoicePrefix,
    required this.mainWarehouseNameAr,
    required this.adminUsername,
    required this.adminFullName,
    required this.adminPlaintextPassword,
  });
}

/// Domain UseCase that validates onboarding input, hashes the administrator
/// password using PBKDF2-HMAC-SHA256, and delegates atomic persistence to [ICompanyRepository].
class SetupInitialCompanyUseCase {
  final ICompanyRepository _repository;
  final PasswordHasher _passwordHasher;

  const SetupInitialCompanyUseCase(this._repository, this._passwordHasher);

  Future<Either<Failure, CompanySetupBundle>> execute(
    SetupInitialCompanyParams params,
  ) async {
    if (params.companyCode.trim().isEmpty ||
        params.companyNameAr.trim().isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_INVALID_COMPANY_DATA',
          messageAr: 'يرجى إدخال رمز الشركة واسم الشركة بالعربية.',
          messageEn: 'Company code and Arabic company name are required.',
        ),
      );
    }

    if (params.adminUsername.trim().length < 3 ||
        params.adminPlaintextPassword.length < 8) {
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
      plaintext: params.adminPlaintextPassword,
      saltHex: salt,
    );

    final company = CompanyEntity(
      id: companyId,
      code: params.companyCode.trim().toUpperCase(),
      nameAr: params.companyNameAr.trim(),
      nameEn: params.companyNameEn?.trim(),
      taxNumber: params.taxNumber?.trim(),
      baseCurrency: params.baseCurrency.trim().toUpperCase(),
      allowNegativeStock: true,
      createdAt: now,
    );

    final mainBranch = BranchEntity(
      id: branchId,
      companyId: companyId,
      code: 'BR01',
      nameAr: params.mainBranchNameAr.trim(),
      invoicePrefix: params.invoicePrefix.trim().toUpperCase(),
      isMainBranch: true,
    );

    final defaultWarehouse = WarehouseEntity(
      id: warehouseId,
      companyId: companyId,
      branchId: branchId,
      code: 'WH01',
      nameAr: params.mainWarehouseNameAr.trim(),
      isDefaultPosWarehouse: true,
    );

    return _repository.createInitialCompanyAtomically(
      company: company,
      mainBranch: mainBranch,
      defaultWarehouse: defaultWarehouse,
      adminUserId: adminUserId,
      adminUsername: params.adminUsername.trim().toLowerCase(),
      adminFullName: params.adminFullName.trim(),
      passwordHash: passwordHash,
      passwordSalt: salt,
    );
  }
}
