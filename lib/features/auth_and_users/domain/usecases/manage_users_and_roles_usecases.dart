import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/password_hasher.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/core/utils/id_generator.dart';
import 'package:bizflow/features/auth_and_users/domain/entities/user_entity.dart';
import 'package:bizflow/features/auth_and_users/domain/repositories/i_auth_repository.dart';

/// Domain UseCases for User Management, Active/Disabled States, Permitted Branch
/// Assignments, and Granular Role Permissions.
class ManageUsersAndRolesUseCases {
  final IAuthRepository _repository;
  final PasswordHasher _passwordHasher;

  const ManageUsersAndRolesUseCases(this._repository, this._passwordHasher);

  Future<Either<Failure, UserEntity>> createUser({
    required AccessContext accessContext,
    required String companyId,
    required String username,
    required String fullName,
    required String plaintextPassword,
    required String roleCode,
    required List<String> permittedBranchIds,
    String? defaultBranchId,
  }) async {
    final authCheck = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: companyId,
      requiredPermission: PermissionKeys.userManage,
    );
    if (authCheck.isLeft()) {
      return authCheck.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    if (username.trim().length < 3 ||
        fullName.trim().isEmpty ||
        plaintextPassword.length < 8) {
      return const Left(
        ValidationFailure(
          code: 'ERR_INVALID_USER_INPUT',
          messageAr:
              'يرجى إدخال اسم مستخدم (3 أحرف+)، الاسم الكامل، وكلمة مرور (8 أحرف+).',
          messageEn:
              'Username (3+ chars), full name, and password (8+ chars) are required.',
        ),
      );
    }

    if (permittedBranchIds.isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_NO_BRANCH_ASSIGNED',
          messageAr: 'يجب ربط المستخدم بفرع واحد مسموح على الأقل.',
          messageEn: 'User must be assigned to at least one permitted branch.',
        ),
      );
    }

    final salt = _passwordHasher.generateSalt();
    final passwordHash = await _passwordHasher.hashSecret(
      plaintext: plaintextPassword,
      saltHex: salt,
    );

    final effectiveDefaultBranch = defaultBranchId ?? permittedBranchIds.first;
    final user = UserEntity(
      id: IdGenerator.newUuidV7(),
      companyId: companyId,
      defaultBranchId: effectiveDefaultBranch,
      roleCode: roleCode,
      username: username.trim().toLowerCase(),
      fullName: fullName.trim(),
      isActive: true,
      permittedBranchIds: permittedBranchIds.toSet(),
      grantedPermissions:
          AuthorizationGuard.defaultPermissionsForRole(roleCode).toSet(),
    );

    return _repository.createUser(
      accessContext: accessContext,
      user: user,
      passwordHash: passwordHash,
      passwordSalt: salt,
      permittedBranchIds: permittedBranchIds,
    );
  }

  Future<Either<Failure, UserEntity>> setUserActiveStatus({
    required AccessContext accessContext,
    required String companyId,
    required String targetUserId,
    required bool isActive,
  }) async {
    final authCheck = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: companyId,
      requiredPermission: PermissionKeys.userManage,
    );
    if (authCheck.isLeft()) {
      return authCheck.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    if (!isActive && accessContext.actorUserId == targetUserId) {
      return const Left(
        ValidationFailure(
          code: 'ERR_SELF_DISABLE_PROHIBITED',
          messageAr: 'لا يمكن للمستخدم تعطيل حسابه الشخصي أثناء الجلسة.',
          messageEn: 'You cannot disable your own active user account.',
        ),
      );
    }

    return _repository.setUserActiveStatus(
      accessContext: accessContext,
      companyId: companyId,
      targetUserId: targetUserId,
      isActive: isActive,
    );
  }

  Future<Either<Failure, UserEntity>> assignUserBranches({
    required AccessContext accessContext,
    required String companyId,
    required String targetUserId,
    required List<String> branchIds,
  }) async {
    final authCheck = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: companyId,
      requiredPermission: PermissionKeys.userManage,
    );
    if (authCheck.isLeft()) {
      return authCheck.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    if (branchIds.isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_EMPTY_BRANCH_ASSIGNMENT',
          messageAr: 'يجب تعيين فرع واحد على الأقل للمستخدم.',
          messageEn: 'At least one permitted branch must be assigned.',
        ),
      );
    }

    return _repository.assignUserBranches(
      accessContext: accessContext,
      companyId: companyId,
      targetUserId: targetUserId,
      branchIds: branchIds,
    );
  }

  Future<Either<Failure, RoleEntity>> updateRolePermissions({
    required AccessContext accessContext,
    required String companyId,
    required String roleId,
    required Set<String> allowedPermissions,
  }) async {
    final authCheck = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: companyId,
      requiredPermission: PermissionKeys.roleManage,
    );
    if (authCheck.isLeft()) {
      return authCheck.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    return _repository.updateRolePermissions(
      accessContext: accessContext,
      companyId: companyId,
      roleId: roleId,
      allowedPermissions: allowedPermissions,
    );
  }
}
