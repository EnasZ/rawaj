import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/database/app_database.dart';
import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/core/utils/id_generator.dart';
import 'package:bizflow/features/auth_and_users/domain/entities/user_entity.dart';
import 'package:bizflow/features/auth_and_users/domain/repositories/i_auth_repository.dart';

class AuthRepositoryImpl implements IAuthRepository {
  final AppDatabase _db;

  const AuthRepositoryImpl(this._db);

  @override
  Future<Either<Failure, StoredUserCredentials?>> findUserCredentials({
    required String companyId,
    required String username,
  }) async {
    try {
      final rows = await _db.customSelect(
        '''
        SELECT id, company_id, default_branch_id, role_code, username,
               full_name, password_hash, password_salt, is_active
        FROM users
        WHERE company_id = ? AND username = ? AND deleted_at IS NULL
        LIMIT 1;
        ''',
        variables: [
          Variable.withString(companyId),
          Variable.withString(username),
        ],
      ).get();

      if (rows.isEmpty) {
        return const Right(null);
      }

      final r = rows.first;
      final userId = r.read<String>('id');
      final roleCode = r.read<String>('role_code');

      final branchIds = await _loadUserPermittedBranchIds(
        companyId: companyId,
        userId: userId,
      );
      final permissions = await _loadRolePermissions(
        companyId: companyId,
        roleCode: roleCode,
      );

      final user = UserEntity(
        id: userId,
        companyId: r.read<String>('company_id'),
        defaultBranchId: r.readNullable<String>('default_branch_id'),
        roleCode: roleCode,
        username: r.read<String>('username'),
        fullName: r.read<String>('full_name'),
        isActive: r.read<int>('is_active') == 1,
        permittedBranchIds: branchIds,
        grantedPermissions: permissions,
      );

      return Right(
        StoredUserCredentials(
          user: user,
          passwordHash: r.read<String>('password_hash'),
          passwordSalt: r.read<String>('password_salt'),
        ),
      );
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_AUTH_QUERY',
          messageAr: 'حدث خطأ أثناء التحقق من بيانات المستخدم محلياً.',
          messageEn: 'Database error while verifying credentials: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, Unit>> updatePasswordHash({
    required String companyId,
    required String userId,
    required String passwordHash,
  }) async {
    try {
      await _db.customStatement(
        '''
        UPDATE users
        SET password_hash = ?, updated_at = ?
        WHERE company_id = ? AND id = ?;
        ''',
        [
          passwordHash,
          DateTime.now().millisecondsSinceEpoch,
          companyId,
          userId,
        ],
      );
      return const Right(unit);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_USER_PASSWORD_HASH_UPDATE',
          messageAr: 'تعذر تحديث بصمة كلمة المرور.',
          messageEn: 'Failed to update the stored password hash: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, UserEntity?>> getUserById({
    required String companyId,
    required String userId,
  }) async {
    try {
      final rows = await _db.customSelect(
        '''
        SELECT id, company_id, default_branch_id, role_code, username,
               full_name, is_active
        FROM users
        WHERE company_id = ? AND id = ? AND deleted_at IS NULL
        LIMIT 1;
        ''',
        variables: [
          Variable.withString(companyId),
          Variable.withString(userId),
        ],
      ).get();

      if (rows.isEmpty) {
        return const Right(null);
      }

      final r = rows.first;
      final roleCode = r.read<String>('role_code');
      final branchIds = await _loadUserPermittedBranchIds(
        companyId: companyId,
        userId: userId,
      );
      final permissions = await _loadRolePermissions(
        companyId: companyId,
        roleCode: roleCode,
      );

      return Right(
        UserEntity(
          id: userId,
          companyId: r.read<String>('company_id'),
          defaultBranchId: r.readNullable<String>('default_branch_id'),
          roleCode: roleCode,
          username: r.read<String>('username'),
          fullName: r.read<String>('full_name'),
          isActive: r.read<int>('is_active') == 1,
          permittedBranchIds: branchIds,
          grantedPermissions: permissions,
        ),
      );
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_USER_RELOAD',
          messageAr: 'تعذر تحديث صلاحيات وفروع المستخدم.',
          messageEn: 'Failed to reload user access context: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, List<UserEntity>>> getUsersByCompany({
    required AccessContext accessContext,
    required String companyId,
  }) async {
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }

    try {
      final rows = await _db.customSelect(
        '''
        SELECT id, company_id, default_branch_id, role_code, username,
               full_name, is_active
        FROM users
        WHERE company_id = ? AND deleted_at IS NULL
        ORDER BY created_at ASC;
        ''',
        variables: [Variable.withString(companyId)],
      ).get();

      final users = <UserEntity>[];
      for (final r in rows) {
        final userId = r.read<String>('id');
        final roleCode = r.read<String>('role_code');
        final branchIds = await _loadUserPermittedBranchIds(
          companyId: companyId,
          userId: userId,
        );
        final perms = await _loadRolePermissions(
          companyId: companyId,
          roleCode: roleCode,
        );
        users.add(
          UserEntity(
            id: userId,
            companyId: r.read<String>('company_id'),
            defaultBranchId: r.readNullable<String>('default_branch_id'),
            roleCode: roleCode,
            username: r.read<String>('username'),
            fullName: r.read<String>('full_name'),
            isActive: r.read<int>('is_active') == 1,
            permittedBranchIds: branchIds,
            grantedPermissions: perms,
          ),
        );
      }

      return Right(users);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_USERS_QUERY',
          messageAr: 'تعذر جلب قائمة المستخدمين.',
          messageEn: 'Failed to load company users: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, List<RoleEntity>>> getRolesByCompany({
    required AccessContext accessContext,
    required String companyId,
  }) async {
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }

    try {
      final rows = await _db.customSelect(
        '''
        SELECT id, company_id, code, name_ar, name_en, is_system_role
        FROM roles
        WHERE company_id = ? AND deleted_at IS NULL
        ORDER BY created_at ASC;
        ''',
        variables: [Variable.withString(companyId)],
      ).get();

      final roles = <RoleEntity>[];
      for (final r in rows) {
        final roleId = r.read<String>('id');
        final code = r.read<String>('code');
        final perms = await _loadRolePermissions(
          companyId: companyId,
          roleCode: code,
        );
        roles.add(
          RoleEntity(
            id: roleId,
            companyId: r.read<String>('company_id'),
            code: code,
            nameAr: r.read<String>('name_ar'),
            nameEn: r.read<String>('name_en'),
            isSystemRole: r.read<int>('is_system_role') == 1,
            permissions: perms,
          ),
        );
      }
      return Right(roles);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_ROLES_QUERY',
          messageAr: 'تعذر جلب الأدوار والصلاحيات.',
          messageEn: 'Failed to load roles: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, UserEntity>> createUser({
    required AccessContext accessContext,
    required UserEntity user,
    required String passwordHash,
    required String passwordSalt,
    required List<String> permittedBranchIds,
  }) async {
    final check = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: user.companyId,
      requiredPermission: PermissionKeys.userManage,
    );
    if (check.isLeft()) {
      return check.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.transaction(() async {
        await _db.customStatement(
          '''
          INSERT INTO users (
            id, company_id, default_branch_id, role_code, username,
            full_name, password_hash, password_salt, is_active, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
          ''',
          [
            user.id,
            user.companyId,
            user.defaultBranchId,
            user.roleCode,
            user.username,
            user.fullName,
            passwordHash,
            passwordSalt,
            user.isActive ? 1 : 0,
            now,
            now,
          ],
        );

        for (final branchId in permittedBranchIds.toSet()) {
          await _db.customStatement(
            '''
            INSERT INTO user_branch_assignments (
              id, company_id, user_id, branch_id, created_at
            ) VALUES (?, ?, ?, ?, ?);
            ''',
            [
              IdGenerator.newUuidV7(),
              user.companyId,
              user.id,
              branchId,
              now,
            ],
          );
        }

        await _insertAuditLog(
          companyId: user.companyId,
          branchId: user.defaultBranchId,
          actorUserId: accessContext.actorUserId,
          actionKey: 'USER_CREATED',
          entityType: 'USER',
          entityId: user.id,
          details: {
            'username': user.username,
            'roleCode': user.roleCode,
            'permittedBranchIds': permittedBranchIds,
          },
          timestamp: now,
        );
      });

      final perms = await _loadRolePermissions(
        companyId: user.companyId,
        roleCode: user.roleCode,
      );

      return Right(
        UserEntity(
          id: user.id,
          companyId: user.companyId,
          defaultBranchId: user.defaultBranchId,
          roleCode: user.roleCode,
          username: user.username,
          fullName: user.fullName,
          isActive: user.isActive,
          permittedBranchIds: permittedBranchIds.toSet(),
          grantedPermissions: perms,
        ),
      );
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_USER_CREATE',
          messageAr:
              'تعذر إنشاء المستخدم. تأكد من عدم تكرار اسم المستخدم وانتماء الفروع المختارة لنفس الشركة.',
          messageEn:
              'Failed to create user (check username uniqueness and branch foreign keys): $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, UserEntity>> setUserActiveStatus({
    required AccessContext accessContext,
    required String companyId,
    required String targetUserId,
    required bool isActive,
  }) async {
    final check = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: companyId,
      requiredPermission: PermissionKeys.userManage,
    );
    if (check.isLeft()) {
      return check.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.transaction(() async {
        await _db.customStatement(
          '''
          UPDATE users
          SET is_active = ?, updated_at = ?
          WHERE company_id = ? AND id = ?;
          ''',
          [isActive ? 1 : 0, now, companyId, targetUserId],
        );

        await _insertAuditLog(
          companyId: companyId,
          actorUserId: accessContext.actorUserId,
          actionKey: isActive ? 'USER_ACTIVATED' : 'USER_DISABLED',
          entityType: 'USER',
          entityId: targetUserId,
          details: {'isActive': isActive},
          timestamp: now,
        );
      });

      final usersRes = await getUsersByCompany(
        accessContext: accessContext,
        companyId: companyId,
      );
      final Either<Failure, UserEntity> result = usersRes.fold(
        Left.new,
        (users) {
          final found = users.where((u) => u.id == targetUserId).firstOrNull;
          if (found == null) {
            return const Left(
              DatabaseFailure(
                code: 'ERR_USER_NOT_FOUND',
                messageAr: 'المستخدم غير موجود في هذه الشركة.',
                messageEn: 'User not found in company.',
              ),
            );
          }
          return Right(found);
        },
      );
      return result;
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_USER_STATUS',
          messageAr: 'تعذر تحديث حالة المستخدم.',
          messageEn: 'Failed to update user active status: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, UserEntity>> assignUserBranches({
    required AccessContext accessContext,
    required String companyId,
    required String targetUserId,
    required List<String> branchIds,
  }) async {
    final check = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: companyId,
      requiredPermission: PermissionKeys.userManage,
    );
    if (check.isLeft()) {
      return check.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      final uniqueBranches = branchIds.toSet().toList();
      await _db.transaction(() async {
        await _db.customStatement(
          'DELETE FROM user_branch_assignments WHERE company_id = ? AND user_id = ?;',
          [companyId, targetUserId],
        );

        for (final branchId in uniqueBranches) {
          await _db.customStatement(
            '''
            INSERT INTO user_branch_assignments (
              id, company_id, user_id, branch_id, created_at
            ) VALUES (?, ?, ?, ?, ?);
            ''',
            [
              IdGenerator.newUuidV7(),
              companyId,
              targetUserId,
              branchId,
              now,
            ],
          );
        }

        await _db.customStatement(
          '''
          UPDATE users
          SET default_branch_id = ?, updated_at = ?
          WHERE company_id = ? AND id = ?;
          ''',
          [uniqueBranches.first, now, companyId, targetUserId],
        );

        await _insertAuditLog(
          companyId: companyId,
          actorUserId: accessContext.actorUserId,
          actionKey: 'USER_BRANCHES_ASSIGNED',
          entityType: 'USER',
          entityId: targetUserId,
          details: {'permittedBranchIds': uniqueBranches},
          timestamp: now,
        );
      });

      final usersRes = await getUsersByCompany(
        accessContext: accessContext,
        companyId: companyId,
      );
      final Either<Failure, UserEntity> result = usersRes.fold(
        Left.new,
        (users) {
          final found = users.where((u) => u.id == targetUserId).firstOrNull;
          if (found == null) {
            return const Left(
              DatabaseFailure(
                code: 'ERR_USER_NOT_FOUND',
                messageAr: 'المستخدم غير موجود.',
                messageEn: 'User not found.',
              ),
            );
          }
          return Right(found);
        },
      );
      return result;
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_ASSIGN_BRANCHES',
          messageAr:
              'تعذر ربط الفروع بالمستخدم. تأكد من انتماء جميع الفروع لنفس الشركة.',
          messageEn:
              'Failed to assign branches (foreign key constraint violation): $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, RoleEntity>> updateRolePermissions({
    required AccessContext accessContext,
    required String companyId,
    required String roleId,
    required Set<String> allowedPermissions,
  }) async {
    final check = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: companyId,
      requiredPermission: PermissionKeys.roleManage,
    );
    if (check.isLeft()) {
      return check.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.transaction(() async {
        await _db.customStatement(
          'DELETE FROM role_permissions WHERE company_id = ? AND role_id = ?;',
          [companyId, roleId],
        );

        for (final permKey in allowedPermissions) {
          await _db.customStatement(
            '''
            INSERT INTO role_permissions (
              id, company_id, role_id, permission_key, is_allowed, created_at
            ) VALUES (?, ?, ?, ?, 1, ?);
            ''',
            [
              IdGenerator.newUuidV7(),
              companyId,
              roleId,
              permKey,
              now,
            ],
          );
        }

        await _insertAuditLog(
          companyId: companyId,
          actorUserId: accessContext.actorUserId,
          actionKey: 'ROLE_PERMISSIONS_UPDATED',
          entityType: 'ROLE',
          entityId: roleId,
          details: {'permissions': allowedPermissions.toList()},
          timestamp: now,
        );
      });

      final rolesRes = await getRolesByCompany(
        accessContext: accessContext,
        companyId: companyId,
      );
      final Either<Failure, RoleEntity> result = rolesRes.fold(
        Left.new,
        (roles) {
          final updated = roles.where((r) => r.id == roleId).firstOrNull;
          if (updated == null) {
            return const Left(
              DatabaseFailure(
                code: 'ERR_ROLE_NOT_FOUND',
                messageAr: 'الدور الوظيفي غير موجود.',
                messageEn: 'Role not found.',
              ),
            );
          }
          return Right(updated);
        },
      );
      return result;
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_ROLE_PERMISSIONS_UPDATE',
          messageAr: 'تعذر تحديث صلاحيات الدور الوظيفي.',
          messageEn: 'Failed to update role permissions: $e',
        ),
      );
    }
  }

  Future<Set<String>> _loadUserPermittedBranchIds({
    required String companyId,
    required String userId,
  }) async {
    final rows = await _db.customSelect(
      '''
      SELECT branch_id
      FROM user_branch_assignments
      WHERE company_id = ? AND user_id = ?;
      ''',
      variables: [
        Variable.withString(companyId),
        Variable.withString(userId),
      ],
    ).get();
    return rows.map((r) => r.read<String>('branch_id')).toSet();
  }

  Future<Set<String>> _loadRolePermissions({
    required String companyId,
    required String roleCode,
  }) async {
    if (roleCode == RoleCodes.owner) {
      return PermissionKeys.allPermissions.toSet();
    }
    final rows = await _db.customSelect(
      '''
      SELECT rp.permission_key
      FROM role_permissions rp
      INNER JOIN roles r ON r.id = rp.role_id AND r.company_id = rp.company_id
      WHERE rp.company_id = ? AND r.code = ? AND rp.is_allowed = 1;
      ''',
      variables: [
        Variable.withString(companyId),
        Variable.withString(roleCode),
      ],
    ).get();

    if (rows.isEmpty) {
      return AuthorizationGuard.defaultPermissionsForRole(roleCode).toSet();
    }
    return rows.map((r) => r.read<String>('permission_key')).toSet();
  }

  Future<void> _insertAuditLog({
    required String companyId,
    String? branchId,
    required String actorUserId,
    required String actionKey,
    required String entityType,
    required String entityId,
    required Map<String, Object?> details,
    required int timestamp,
  }) async {
    await _db.customStatement(
      '''
      INSERT INTO audit_logs (
        id, company_id, branch_id, actor_user_id, action_key,
        entity_type, entity_id, details_json, created_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?);
      ''',
      [
        IdGenerator.newUuidV7(),
        companyId,
        branchId,
        actorUserId,
        actionKey,
        entityType,
        entityId,
        jsonEncode(details),
        timestamp,
      ],
    );
  }
}
