import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/error/failures.dart';

/// Represents the verified security context of the authenticated actor.
/// Passed into Domain UseCases and Repositories so authorization is enforced
/// in the Domain and Data layers—never relying solely on hidden UI controls.
class AccessContext {
  final String actorUserId;
  final String actorCompanyId;
  final String roleCode;
  final bool isActorActive;
  final Set<String> grantedPermissions;
  final Set<String> permittedBranchIds;

  const AccessContext({
    required this.actorUserId,
    required this.actorCompanyId,
    required this.roleCode,
    required this.isActorActive,
    required this.grantedPermissions,
    required this.permittedBranchIds,
  });

  /// Fail-closed security context used when no authenticated user session exists
  /// or when an actor attempts to access a different company tenant.
  const AccessContext.unauthenticated()
      : actorUserId = '',
        actorCompanyId = '',
        roleCode = 'UNAUTHENTICATED',
        isActorActive = false,
        grantedPermissions = const {},
        permittedBranchIds = const {};

  bool get isOwner => isActorActive && roleCode == RoleCodes.owner;

  bool hasPermission(String permissionKey) {
    if (!isActorActive) return false;
    if (isOwner) return true;
    return grantedPermissions.contains(permissionKey);
  }

  bool canAccessBranch(String branchId) {
    if (!isActorActive) return false;
    if (isOwner) return true;
    return permittedBranchIds.contains(branchId);
  }
}

/// Enforces company isolation, branch assignment boundaries, active user status,
/// and granular permissions inside Domain UseCases and Data Repositories.
abstract final class AuthorizationGuard {
  /// Default granular permissions assigned to the 5 initial roles when seeding a company.
  static List<String> defaultPermissionsForRole(String roleCode) {
    switch (roleCode) {
      case RoleCodes.owner:
        return PermissionKeys.allPermissions;
      case RoleCodes.manager:
        return const [
          PermissionKeys.branchManage,
          PermissionKeys.warehouseManage,
          PermissionKeys.userManage,
          PermissionKeys.catalogManage,
          PermissionKeys.posOperate,
          PermissionKeys.posCancelOrReturn,
          PermissionKeys.inventoryOperate,
          PermissionKeys.inventoryAdjust,
          PermissionKeys.purchasesManage,
          PermissionKeys.cashOperate,
          PermissionKeys.cashTreasuryManage,
          PermissionKeys.accountingViewReports,
          PermissionKeys.auditView,
          PermissionKeys.syncManage,
          PermissionKeys.restaurantOperate,
          PermissionKeys.restaurantManageRecipes,
          PermissionKeys.customersManage,
          PermissionKeys.customersOperate,
          PermissionKeys.employeesManage,
          PermissionKeys.employeesPayroll,
        ];
      case RoleCodes.cashier:
        return const [
          PermissionKeys.posOperate,
          PermissionKeys.cashOperate,
          PermissionKeys.restaurantOperate,
          PermissionKeys.customersOperate,
        ];
      case RoleCodes.warehouseKeeper:
        return const [
          PermissionKeys.warehouseManage,
          PermissionKeys.catalogManage,
          PermissionKeys.inventoryOperate,
          PermissionKeys.inventoryAdjust,
          PermissionKeys.purchasesManage,
          PermissionKeys.restaurantManageRecipes,
        ];
      case RoleCodes.accountant:
        return const [
          PermissionKeys.purchasesManage,
          PermissionKeys.cashOperate,
          PermissionKeys.cashTreasuryManage,
          PermissionKeys.accountingViewReports,
          PermissionKeys.auditView,
          PermissionKeys.customersManage,
          PermissionKeys.customersOperate,
          PermissionKeys.employeesPayroll,
        ];
      default:
        return const [];
    }
  }

  /// Validates that the actor is active, belongs to [targetCompanyId],
  /// and holds [requiredPermission].
  static Either<Failure, Unit> checkCompanyPermission({
    required AccessContext context,
    required String targetCompanyId,
    required String requiredPermission,
  }) {
    if (!context.isActorActive) {
      return const Left(
        AuthorizationFailure(
          requiredPermission: 'user.active',
          messageAr: 'تم تعطيل حساب المستخدم الحالي ولا يمكنه تنفيذ أي عملية.',
          messageEn: 'Current user account is disabled and cannot perform operations.',
        ),
      );
    }

    if (context.actorCompanyId != targetCompanyId) {
      return const Left(TenantIsolationFailure());
    }

    if (!context.hasPermission(requiredPermission)) {
      return Left(AuthorizationFailure(requiredPermission: requiredPermission));
    }

    return const Right(unit);
  }

  /// Validates that the actor is active, belongs to [targetCompanyId],
  /// holds [requiredPermission], and is assigned to [targetBranchId].
  static Either<Failure, Unit> checkBranchPermission({
    required AccessContext context,
    required String targetCompanyId,
    required String targetBranchId,
    required String requiredPermission,
  }) {
    final companyCheck = checkCompanyPermission(
      context: context,
      targetCompanyId: targetCompanyId,
      requiredPermission: requiredPermission,
    );
    if (companyCheck.isLeft()) {
      return companyCheck;
    }

    if (!context.canAccessBranch(targetBranchId)) {
      return const Left(
        TenantIsolationFailure(
          messageAr: 'المستخدم غير مصرح له بالعمل على هذا الفرع.',
          messageEn: 'User is not assigned to or authorized for this branch.',
        ),
      );
    }

    return const Right(unit);
  }
}
