import 'package:fpdart/fpdart.dart';
import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/features/auth_and_users/domain/entities/user_entity.dart';

/// Repository contract for local user authentication, user management,
/// branch assignment, and role/permission management.
abstract interface class IAuthRepository {
  Future<Either<Failure, StoredUserCredentials?>> findUserCredentials({
    required String companyId,
    required String username,
  });

  /// Rewrites a user's stored password hash, used to move a row from a legacy
  /// hashing scheme onto the canonical one after a successful login.
  Future<Either<Failure, Unit>> updatePasswordHash({
    required String companyId,
    required String userId,
    required String passwordHash,
  });

  Future<Either<Failure, UserEntity?>> getUserById({
    required String companyId,
    required String userId,
  });

  Future<Either<Failure, List<UserEntity>>> getUsersByCompany({
    required AccessContext accessContext,
    required String companyId,
  });

  Future<Either<Failure, List<RoleEntity>>> getRolesByCompany({
    required AccessContext accessContext,
    required String companyId,
  });

  Future<Either<Failure, UserEntity>> createUser({
    required AccessContext accessContext,
    required UserEntity user,
    required String passwordHash,
    required String passwordSalt,
    required List<String> permittedBranchIds,
  });

  Future<Either<Failure, UserEntity>> setUserActiveStatus({
    required AccessContext accessContext,
    required String companyId,
    required String targetUserId,
    required bool isActive,
  });

  Future<Either<Failure, UserEntity>> assignUserBranches({
    required AccessContext accessContext,
    required String companyId,
    required String targetUserId,
    required List<String> branchIds,
  });

  Future<Either<Failure, RoleEntity>> updateRolePermissions({
    required AccessContext accessContext,
    required String companyId,
    required String roleId,
    required Set<String> allowedPermissions,
  });
}
