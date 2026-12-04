import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/features/auth_and_users/domain/entities/user_entity.dart';

/// Domain Entities for Company, Branch, Warehouse, and Audit Logs.
class CompanyEntity {
  final String id;
  final String code;
  final String nameAr;
  final String? nameEn;
  final String? taxNumber;
  final String baseCurrency;
  final bool allowNegativeStock;
  final bool isActive;
  final int createdAt;

  const CompanyEntity({
    required this.id,
    required this.code,
    required this.nameAr,
    this.nameEn,
    this.taxNumber,
    required this.baseCurrency,
    required this.allowNegativeStock,
    this.isActive = true,
    required this.createdAt,
  });

  String get currencyCode => baseCurrency;

  CompanyEntity copyWith({
    String? nameAr,
    String? nameEn,
    String? taxNumber,
    String? baseCurrency,
    bool? allowNegativeStock,
    bool? isActive,
  }) {
    return CompanyEntity(
      id: id,
      code: code,
      nameAr: nameAr ?? this.nameAr,
      nameEn: nameEn ?? this.nameEn,
      taxNumber: taxNumber ?? this.taxNumber,
      baseCurrency: baseCurrency ?? this.baseCurrency,
      allowNegativeStock: allowNegativeStock ?? this.allowNegativeStock,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt,
    );
  }
}

class BranchEntity {
  final String id;
  final String companyId;
  final String code;
  final String nameAr;
  final String? nameEn;
  final String? phone;
  final String? address;
  final String invoicePrefix;
  final bool isMainBranch;
  final bool isActive;

  const BranchEntity({
    required this.id,
    required this.companyId,
    required this.code,
    required this.nameAr,
    this.nameEn,
    this.phone,
    this.address,
    required this.invoicePrefix,
    required this.isMainBranch,
    this.isActive = true,
  });
}

class WarehouseEntity {
  final String id;
  final String companyId;
  final String branchId;
  final String code;
  final String nameAr;
  final String? nameEn;
  final bool isDefaultPosWarehouse;
  final bool isActive;

  const WarehouseEntity({
    required this.id,
    required this.companyId,
    required this.branchId,
    required this.code,
    required this.nameAr,
    this.nameEn,
    required this.isDefaultPosWarehouse,
    this.isActive = true,
  });
}

class CompanySetupBundle {
  final CompanyEntity company;
  final BranchEntity mainBranch;
  final WarehouseEntity defaultWarehouse;
  final UserEntity? _adminUser;

  const CompanySetupBundle({
    required this.company,
    required this.mainBranch,
    required this.defaultWarehouse,
    UserEntity? adminUser,
  }) : _adminUser = adminUser;

  UserEntity get adminUser =>
      _adminUser ??
      UserEntity(
        id: 'owner-${company.id}',
        companyId: company.id,
        defaultBranchId: mainBranch.id,
        roleCode: RoleCodes.owner,
        username: 'owner',
        fullName: 'Owner',
        isActive: true,
        permittedBranchIds: {mainBranch.id},
        grantedPermissions: PermissionKeys.allPermissions.toSet(),
      );

  UserEntity get ownerUser => adminUser;
}

class AuditLogEntity {
  final String id;
  final String companyId;
  final String? branchId;
  final String actorUserId;
  final String actionKey;
  final String entityType;
  final String entityId;
  final String detailsJson;
  final int createdAt;

  const AuditLogEntity({
    required this.id,
    required this.companyId,
    this.branchId,
    required this.actorUserId,
    required this.actionKey,
    required this.entityType,
    required this.entityId,
    required this.detailsJson,
    required this.createdAt,
  });
}

/// Per-branch configuration governing Credit / Partial payment sales,
/// default due-term days, and manager approval policies.
class BranchCreditSettingsEntity {
  final String branchId;
  final String companyId;
  final bool creditEnabled;
  final int defaultDueDays;
  final bool requireManagerApprovalOverLimit;
  final int updatedAt;

  const BranchCreditSettingsEntity({
    required this.branchId,
    required this.companyId,
    this.creditEnabled = true,
    this.defaultDueDays = 30,
    this.requireManagerApprovalOverLimit = false,
    this.updatedAt = 0,
  });

  BranchCreditSettingsEntity copyWith({
    bool? creditEnabled,
    int? defaultDueDays,
    bool? requireManagerApprovalOverLimit,
    int? updatedAt,
  }) {
    return BranchCreditSettingsEntity(
      branchId: branchId,
      companyId: companyId,
      creditEnabled: creditEnabled ?? this.creditEnabled,
      defaultDueDays: defaultDueDays ?? this.defaultDueDays,
      requireManagerApprovalOverLimit:
          requireManagerApprovalOverLimit ?? this.requireManagerApprovalOverLimit,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

/// Summary returned after linking company branches with the Main Branch
/// (warehouses, credit policy, suppliers, and cross-branch user visibility).
class BranchLinkSummary {
  final int linkedBranchesCount;
  final int createdWarehousesCount;
  final int linkedSuppliersCount;
  final int assignedStaffCount;
  final String mainBranchNameAr;

  const BranchLinkSummary({
    required this.linkedBranchesCount,
    required this.createdWarehousesCount,
    required this.linkedSuppliersCount,
    required this.assignedStaffCount,
    required this.mainBranchNameAr,
  });
}
