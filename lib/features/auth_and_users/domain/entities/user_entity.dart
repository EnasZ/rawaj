import 'package:bizflow/core/security/permission_guard.dart';

/// Domain Entity representing a Role and its granular permission keys within a Company.
class RoleEntity {
  final String id;
  final String companyId;
  final String code;
  final String nameAr;
  final String nameEn;
  final bool isSystemRole;
  final Set<String> permissions;

  const RoleEntity({
    required this.id,
    required this.companyId,
    required this.code,
    required this.nameAr,
    required this.nameEn,
    required this.isSystemRole,
    required this.permissions,
  });
}

/// Domain Entity representing an authenticated or managed User scoped to a Company.
class UserEntity {
  final String id;
  final String companyId;
  final String? defaultBranchId;
  final String roleCode;
  final String username;
  final String fullName;
  final bool isActive;
  final Set<String> permittedBranchIds;
  final Set<String> grantedPermissions;

  const UserEntity({
    required this.id,
    required this.companyId,
    this.defaultBranchId,
    required this.roleCode,
    required this.username,
    required this.fullName,
    required this.isActive,
    this.permittedBranchIds = const {},
    this.grantedPermissions = const {},
  });

  /// Builds an [AccessContext] for Domain and Data layer authorization checks.
  AccessContext toAccessContext() {
    return AccessContext(
      actorUserId: id,
      actorCompanyId: companyId,
      roleCode: roleCode,
      isActorActive: isActive,
      grantedPermissions: grantedPermissions,
      permittedBranchIds: permittedBranchIds,
    );
  }

  Set<String> get assignedBranchIds => permittedBranchIds;

  Set<String> get permissions => grantedPermissions;

  bool hasPermission(String permissionKey) =>
      toAccessContext().hasPermission(permissionKey);

  UserEntity copyWith({
    String? defaultBranchId,
    bool clearDefaultBranchId = false,
    Set<String>? permittedBranchIds,
    Set<String>? grantedPermissions,
    bool? isActive,
  }) {
    return UserEntity(
      id: id,
      companyId: companyId,
      defaultBranchId:
          clearDefaultBranchId ? null : (defaultBranchId ?? this.defaultBranchId),
      roleCode: roleCode,
      username: username,
      fullName: fullName,
      isActive: isActive ?? this.isActive,
      permittedBranchIds: permittedBranchIds ?? this.permittedBranchIds,
      grantedPermissions: grantedPermissions ?? this.grantedPermissions,
    );
  }
}

/// Internal record used strictly inside the Data/UseCase boundary for hash verification.
class StoredUserCredentials {
  final UserEntity user;
  final String passwordHash;
  final String passwordSalt;

  const StoredUserCredentials({
    required this.user,
    required this.passwordHash,
    required this.passwordSalt,
  });
}
