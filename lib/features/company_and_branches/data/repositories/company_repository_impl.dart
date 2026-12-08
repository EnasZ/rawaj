import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/database/app_database.dart';
import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/core/utils/id_generator.dart';
import 'package:bizflow/features/auth_and_users/domain/entities/user_entity.dart';
import 'package:bizflow/features/company_and_branches/domain/entities/company_entity.dart';
import 'package:bizflow/features/company_and_branches/domain/repositories/i_company_repository.dart';

class CompanyRepositoryImpl implements ICompanyRepository {
  final AppDatabase _db;

  const CompanyRepositoryImpl(this._db);

  @override
  Future<Either<Failure, List<CompanyEntity>>> getAllCompanies() async {
    try {
      final rows = await _db.customSelect('''
        SELECT id, code, name_ar, name_en, tax_number, base_currency,
               allow_negative_stock, is_active, created_at
        FROM companies
        WHERE deleted_at IS NULL
        ORDER BY created_at ASC;
      ''').get();

      final list = rows
          .map(
            (r) => CompanyEntity(
              id: r.read<String>('id'),
              code: r.read<String>('code'),
              nameAr: r.read<String>('name_ar'),
              nameEn: r.readNullable<String>('name_en'),
              taxNumber: r.readNullable<String>('tax_number'),
              baseCurrency: r.read<String>('base_currency'),
              allowNegativeStock: r.read<int>('allow_negative_stock') == 1,
              isActive: r.read<int>('is_active') == 1,
              createdAt: r.read<int>('created_at'),
            ),
          )
          .toList();
      return Right(list);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_COMPANIES_QUERY',
          messageAr: 'تعذر جلب قائمة الشركات من قاعدة البيانات.',
          messageEn: 'Failed to query companies: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, List<BranchEntity>>> getBranchesByCompany(
    String companyId, {
    AccessContext? accessContext,
  }) async {
    if (accessContext != null && accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }

    try {
      final rows = await _db.customSelect(
        '''
        SELECT id, company_id, code, name_ar, name_en, phone, address,
               invoice_prefix, is_main_branch, is_active
        FROM branches
        WHERE company_id = ? AND deleted_at IS NULL
        ORDER BY is_main_branch DESC, created_at ASC;
        ''',
        variables: [Variable.withString(companyId)],
      ).get();

      final allBranches = rows
          .map(
            (r) => BranchEntity(
              id: r.read<String>('id'),
              companyId: r.read<String>('company_id'),
              code: r.read<String>('code'),
              nameAr: r.read<String>('name_ar'),
              nameEn: r.readNullable<String>('name_en'),
              phone: r.readNullable<String>('phone'),
              address: r.readNullable<String>('address'),
              invoicePrefix: r.read<String>('invoice_prefix'),
              isMainBranch: r.read<int>('is_main_branch') == 1,
              isActive: r.read<int>('is_active') == 1,
            ),
          )
          .toList();

      if (accessContext != null && !accessContext.isOwner) {
        return Right(
          allBranches
              .where((b) => accessContext.canAccessBranch(b.id))
              .toList(),
        );
      }

      return Right(allBranches);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_BRANCHES_QUERY',
          messageAr: 'تعذر جلب فروع الشركة.',
          messageEn: 'Failed to query branches: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, List<BranchEntity>>> getBranchesForCompany(
    String companyId, {
    AccessContext? accessContext,
  }) {
    return getBranchesByCompany(companyId, accessContext: accessContext);
  }

  @override
  Future<Either<Failure, List<WarehouseEntity>>> getWarehousesByCompany(
    String companyId, {
    String? branchId,
    AccessContext? accessContext,
  }) async {
    if (accessContext != null && accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }
    if (accessContext != null &&
        branchId != null &&
        !accessContext.canAccessBranch(branchId)) {
      return const Left(TenantIsolationFailure());
    }

    try {
      final rows = await _db.customSelect(
        '''
        SELECT id, company_id, branch_id, code, name_ar, name_en,
               is_default_pos_warehouse, is_active
        FROM warehouses
        WHERE company_id = ? AND deleted_at IS NULL
        ${branchId != null ? 'AND branch_id = ?' : ''}
        ORDER BY created_at ASC;
        ''',
        variables: [
          Variable.withString(companyId),
          if (branchId != null) Variable.withString(branchId),
        ],
      ).get();

      final list = rows
          .map(
            (r) => WarehouseEntity(
              id: r.read<String>('id'),
              companyId: r.read<String>('company_id'),
              branchId: r.read<String>('branch_id'),
              code: r.read<String>('code'),
              nameAr: r.read<String>('name_ar'),
              nameEn: r.readNullable<String>('name_en'),
              isDefaultPosWarehouse:
                  r.read<int>('is_default_pos_warehouse') == 1,
              isActive: r.read<int>('is_active') == 1,
            ),
          )
          .toList();

      if (accessContext != null && !accessContext.isOwner) {
        return Right(
          list
              .where((w) => accessContext.canAccessBranch(w.branchId))
              .toList(),
        );
      }
      return Right(list);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_WAREHOUSES_QUERY',
          messageAr: 'تعذر جلب مستودعات الشركة.',
          messageEn: 'Failed to query warehouses: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, List<AuditLogEntity>>> getAuditLogsByCompany({
    required AccessContext accessContext,
    required String companyId,
  }) async {
    final check = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: companyId,
      requiredPermission: PermissionKeys.auditView,
    );
    if (check.isLeft()) {
      return check.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    try {
      final rows = await _db.customSelect(
        '''
        SELECT id, company_id, branch_id, actor_user_id, action_key,
               entity_type, entity_id, details_json, created_at
        FROM audit_logs
        WHERE company_id = ?
        ORDER BY created_at DESC
        LIMIT 200;
        ''',
        variables: [Variable.withString(companyId)],
      ).get();

      return Right(
        rows
            .map(
              (r) => AuditLogEntity(
                id: r.read<String>('id'),
                companyId: r.read<String>('company_id'),
                branchId: r.readNullable<String>('branch_id'),
                actorUserId: r.read<String>('actor_user_id'),
                actionKey: r.read<String>('action_key'),
                entityType: r.read<String>('entity_type'),
                entityId: r.read<String>('entity_id'),
                detailsJson: r.read<String>('details_json'),
                createdAt: r.read<int>('created_at'),
              ),
            )
            .toList(),
      );
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_AUDIT_QUERY',
          messageAr: 'تعذر قراءة سجل التدقيق الأمني.',
          messageEn: 'Failed to query audit logs: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, CompanySetupBundle>> createInitialCompanyAtomically({
    required CompanyEntity company,
    required BranchEntity mainBranch,
    required WarehouseEntity defaultWarehouse,
    required String adminUserId,
    required String adminUsername,
    required String adminFullName,
    required String passwordHash,
    required String passwordSalt,
  }) async {
    try {
      final now = company.createdAt;
      await _db.transaction(() async {
        await _db.customStatement(
          '''
          INSERT INTO companies (
            id, code, name_ar, name_en, tax_number, base_currency,
            allow_negative_stock, is_active, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, 1, ?, ?);
          ''',
          [
            company.id,
            company.code,
            company.nameAr,
            company.nameEn,
            company.taxNumber,
            company.baseCurrency,
            company.allowNegativeStock ? 1 : 0,
            now,
            now,
          ],
        );

        // Seed the 5 mandatory initial roles and default permissions for this company
        await _db.seedSystemRolesForCompany(
          companyId: company.id,
          timestamp: now,
        );

        await _db.customStatement(
          '''
          INSERT INTO branches (
            id, company_id, code, name_ar, name_en, phone, address, invoice_prefix,
            is_main_branch, is_active, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 1, ?, ?);
          ''',
          [
            mainBranch.id,
            company.id,
            mainBranch.code,
            mainBranch.nameAr,
            mainBranch.nameEn,
            mainBranch.phone,
            mainBranch.address,
            mainBranch.invoicePrefix,
            mainBranch.isMainBranch ? 1 : 0,
            now,
            now,
          ],
        );

        await _db.customStatement(
          '''
          INSERT INTO branch_credit_settings (
            branch_id, company_id, credit_enabled, default_due_days,
            require_manager_approval_over_limit, updated_at
          ) VALUES (?, ?, 1, 30, 0, ?)
          ON CONFLICT(branch_id) DO NOTHING;
          ''',
          [mainBranch.id, company.id, now],
        );

        await _db.customStatement(
          '''
          INSERT INTO warehouses (
            id, company_id, branch_id, code, name_ar, name_en,
            is_default_pos_warehouse, is_active, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, 1, ?, ?);
          ''',
          [
            defaultWarehouse.id,
            company.id,
            mainBranch.id,
            defaultWarehouse.code,
            defaultWarehouse.nameAr,
            defaultWarehouse.nameEn,
            defaultWarehouse.isDefaultPosWarehouse ? 1 : 0,
            now,
            now,
          ],
        );

        await _db.customStatement(
          '''
          INSERT INTO users (
            id, company_id, default_branch_id, role_code, username,
            full_name, password_hash, password_salt, is_active, created_at, updated_at
          ) VALUES (?, ?, ?, 'OWNER', ?, ?, ?, ?, 1, ?, ?);
          ''',
          [
            adminUserId,
            company.id,
            mainBranch.id,
            adminUsername,
            adminFullName,
            passwordHash,
            passwordSalt,
            now,
            now,
          ],
        );

        await _db.customStatement(
          '''
          INSERT INTO user_branch_assignments (
            id, company_id, user_id, branch_id, created_at
          ) VALUES (?, ?, ?, ?, ?);
          ''',
          [
            IdGenerator.newUuidV7(),
            company.id,
            adminUserId,
            mainBranch.id,
            now,
          ],
        );

        await _insertAuditLog(
          companyId: company.id,
          branchId: mainBranch.id,
          actorUserId: adminUserId,
          actionKey: 'COMPANY_INITIALIZED',
          entityType: 'COMPANY',
          entityId: company.id,
          details: {
            'companyCode': company.code,
            'mainBranchCode': mainBranch.code,
            'defaultWarehouseCode': defaultWarehouse.code,
          },
          timestamp: now,
        );
      });

      return Right(
        CompanySetupBundle(
          company: company,
          mainBranch: mainBranch,
          defaultWarehouse: defaultWarehouse,
          adminUser: UserEntity(
            id: adminUserId,
            companyId: company.id,
            defaultBranchId: mainBranch.id,
            roleCode: RoleCodes.owner,
            username: adminUsername,
            fullName: adminFullName,
            isActive: true,
            permittedBranchIds: {mainBranch.id},
            grantedPermissions: PermissionKeys.allPermissions.toSet(),
          ),
        ),
      );
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_COMPANY_SETUP_TX',
          messageAr:
              'فشل إنشاء الشركة والفرع الرئيسي. تأكد من عدم تكرار رمز الشركة.',
          messageEn: 'Failed to create company in SQLite transaction: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, CompanyEntity>> updateCompany({
    required AccessContext accessContext,
    required CompanyEntity company,
  }) async {
    final check = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: company.id,
      requiredPermission: PermissionKeys.companyManage,
    );
    if (check.isLeft()) {
      return check.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.transaction(() async {
        await _db.customStatement(
          '''
          UPDATE companies
          SET name_ar = ?, name_en = ?, tax_number = ?, base_currency = ?,
              allow_negative_stock = ?, is_active = ?, updated_at = ?,
              sync_version = sync_version + 1
          WHERE id = ?;
          ''',
          [
            company.nameAr,
            company.nameEn,
            company.taxNumber,
            company.baseCurrency,
            company.allowNegativeStock ? 1 : 0,
            company.isActive ? 1 : 0,
            now,
            company.id,
          ],
        );

        await _insertAuditLog(
          companyId: company.id,
          actorUserId: accessContext.actorUserId,
          actionKey: 'COMPANY_UPDATED',
          entityType: 'COMPANY',
          entityId: company.id,
          details: {
            'nameAr': company.nameAr,
            'baseCurrency': company.baseCurrency,
            'allowNegativeStock': company.allowNegativeStock,
            'isActive': company.isActive,
          },
          timestamp: now,
        );
      });
      return Right(company);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_COMPANY_UPDATE',
          messageAr: 'تعذر تحديث بيانات الشركة.',
          messageEn: 'Failed to update company: $e',
        ),
      );
    }
  }

  @override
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
  }) async {
    final effectiveBranch = branch ??
        BranchEntity(
          id: IdGenerator.newUuidV7(),
          companyId: companyId ?? accessContext.actorCompanyId,
          code: (code ?? 'BR-NEW').trim().toUpperCase(),
          nameAr: (nameAr ?? '').trim(),
          nameEn: nameEn?.trim(),
          phone: phone?.trim(),
          address: address?.trim(),
          invoicePrefix: (invoicePrefix ?? 'INV').trim().toUpperCase(),
          isMainBranch: isMainBranch,
          isActive: true,
        );

    final check = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: effectiveBranch.companyId,
      requiredPermission: PermissionKeys.branchManage,
    );
    if (check.isLeft()) {
      return check.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.transaction(() async {
        await _db.customStatement(
          '''
          INSERT INTO branches (
            id, company_id, code, name_ar, name_en, phone, address,
            invoice_prefix, is_main_branch, is_active, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
          ''',
          [
            effectiveBranch.id,
            effectiveBranch.companyId,
            effectiveBranch.code,
            effectiveBranch.nameAr,
            effectiveBranch.nameEn,
            effectiveBranch.phone,
            effectiveBranch.address,
            effectiveBranch.invoicePrefix,
            effectiveBranch.isMainBranch ? 1 : 0,
            effectiveBranch.isActive ? 1 : 0,
            now,
            now,
          ],
        );

        String? mainBranchId;
        int creditEnabled = 1;
        int defaultDueDays = 30;
        int requireApprovalOverLimit = 0;

        if (linkWithMainBranch) {
          final mainRows = await _db.customSelect(
            '''
            SELECT id
            FROM branches
            WHERE company_id = ? AND deleted_at IS NULL AND id != ?
            ORDER BY is_main_branch DESC, created_at ASC
            LIMIT 1;
            ''',
            variables: [
              Variable.withString(effectiveBranch.companyId),
              Variable.withString(effectiveBranch.id),
            ],
          ).get();
          if (mainRows.isNotEmpty) {
            mainBranchId = mainRows.first.read<String>('id');
            final mainCreditRows = await _db.customSelect(
              '''
              SELECT credit_enabled, default_due_days,
                     require_manager_approval_over_limit
              FROM branch_credit_settings
              WHERE company_id = ? AND branch_id = ?
              LIMIT 1;
              ''',
              variables: [
                Variable.withString(effectiveBranch.companyId),
                Variable.withString(mainBranchId),
              ],
            ).get();
            if (mainCreditRows.isNotEmpty) {
              creditEnabled =
                  mainCreditRows.first.read<int>('credit_enabled');
              defaultDueDays =
                  mainCreditRows.first.read<int>('default_due_days');
              requireApprovalOverLimit = mainCreditRows.first
                  .read<int>('require_manager_approval_over_limit');
            }
          }
        }

        await _db.customStatement(
          '''
          INSERT INTO branch_credit_settings (
            branch_id, company_id, credit_enabled, default_due_days,
            require_manager_approval_over_limit, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?)
          ON CONFLICT(branch_id) DO NOTHING;
          ''',
          [
            effectiveBranch.id,
            effectiveBranch.companyId,
            creditEnabled,
            defaultDueDays,
            requireApprovalOverLimit,
            now,
          ],
        );

        if (linkWithMainBranch && mainBranchId != null) {
          await _copySuppliersBetweenBranches(
            companyId: effectiveBranch.companyId,
            sourceBranchId: mainBranchId,
            targetBranchId: effectiveBranch.id,
            timestamp: now,
          );
        }

        // Automatically grant the creator access to the newly created branch.
        await _db.customStatement(
          '''
          INSERT INTO user_branch_assignments (
            id, company_id, user_id, branch_id, created_at
          ) VALUES (?, ?, ?, ?, ?)
          ON CONFLICT(company_id, user_id, branch_id) DO NOTHING;
          ''',
          [
            IdGenerator.newUuidV7(),
            effectiveBranch.companyId,
            accessContext.actorUserId,
            effectiveBranch.id,
            now,
          ],
        );

        if (shareBranchVisibilityWithStaff || linkWithMainBranch) {
          final usersRows = await _db.customSelect(
            '''
            SELECT id, role_code
            FROM users
            WHERE company_id = ? AND is_active = 1 AND deleted_at IS NULL;
            ''',
            variables: [Variable.withString(effectiveBranch.companyId)],
          ).get();

          final activeBranchRows = shareBranchVisibilityWithStaff
              ? await _db.customSelect(
                  '''
                  SELECT id
                  FROM branches
                  WHERE company_id = ? AND is_active = 1 AND deleted_at IS NULL;
                  ''',
                  variables: [Variable.withString(effectiveBranch.companyId)],
                ).get()
              : const [];

          for (final u in usersRows) {
            final userId = u.read<String>('id');
            final roleCode = u.read<String>('role_code');
            final isPrivileged =
                roleCode == RoleCodes.owner || roleCode == RoleCodes.manager;
            if (!shareBranchVisibilityWithStaff && !isPrivileged) {
              continue;
            }
            if (shareBranchVisibilityWithStaff) {
              for (final b in activeBranchRows) {
                final bId = b.read<String>('id');
                await _db.customStatement(
                  '''
                  INSERT INTO user_branch_assignments (
                    id, company_id, user_id, branch_id, created_at
                  ) VALUES (?, ?, ?, ?, ?)
                  ON CONFLICT(company_id, user_id, branch_id) DO NOTHING;
                  ''',
                  [
                    IdGenerator.newUuidV7(),
                    effectiveBranch.companyId,
                    userId,
                    bId,
                    now,
                  ],
                );
              }
            } else {
              await _db.customStatement(
                '''
                INSERT INTO user_branch_assignments (
                  id, company_id, user_id, branch_id, created_at
                ) VALUES (?, ?, ?, ?, ?)
                ON CONFLICT(company_id, user_id, branch_id) DO NOTHING;
                ''',
                [
                  IdGenerator.newUuidV7(),
                  effectiveBranch.companyId,
                  userId,
                  effectiveBranch.id,
                  now,
                ],
              );
            }
          }
        }

        if (createDefaultWarehouse) {
          final whId = IdGenerator.newUuidV7();
          final customWhName = defaultWarehouseNameAr?.trim();
          final whName = (customWhName != null && customWhName.isNotEmpty)
              ? customWhName
              : 'مستودع ${effectiveBranch.nameAr}'.trim();
          await _db.customStatement(
            '''
            INSERT INTO warehouses (
              id, company_id, branch_id, code, name_ar,
              is_default_pos_warehouse, is_active, created_at, updated_at
            ) VALUES (?, ?, ?, ?, ?, 1, 1, ?, ?);
            ''',
            [
              whId,
              effectiveBranch.companyId,
              effectiveBranch.id,
              'WH-${effectiveBranch.code}',
              whName,
              now,
              now,
            ],
          );
        }

        await _insertAuditLog(
          companyId: effectiveBranch.companyId,
          branchId: effectiveBranch.id,
          actorUserId: accessContext.actorUserId,
          actionKey: 'BRANCH_CREATED',
          entityType: 'BRANCH',
          entityId: effectiveBranch.id,
          details: {
            'code': effectiveBranch.code,
            'nameAr': effectiveBranch.nameAr,
            'invoicePrefix': effectiveBranch.invoicePrefix,
            'linkedToMainBranchId': mainBranchId,
            'sharedVisibilityWithStaff': shareBranchVisibilityWithStaff,
          },
          timestamp: now,
        );
      });

      return Right(effectiveBranch);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_BRANCH_CREATE',
          messageAr:
              'تعذر إنشاء الفرع. تأكد من عدم تكرار رمز الفرع أو بادئة الفواتير داخل نفس الشركة.',
          messageEn: 'Failed to create branch (check unique code/prefix): $e',
        ),
      );
    }
  }

  Future<int> _copySuppliersBetweenBranches({
    required String companyId,
    required String sourceBranchId,
    required String targetBranchId,
    required int timestamp,
  }) async {
    final supplierRows = await _db.customSelect(
      '''
      SELECT DISTINCT supplier_id
      FROM branch_suppliers
      WHERE company_id = ? AND branch_id = ? AND is_active = 1;
      ''',
      variables: [
        Variable.withString(companyId),
        Variable.withString(sourceBranchId),
      ],
    ).get();

    int linked = 0;
    for (final r in supplierRows) {
      final supplierId = r.read<String>('supplier_id');
      await _db.customStatement(
        '''
        INSERT INTO branch_suppliers (
          id, company_id, branch_id, supplier_id, is_active, created_at, updated_at
        ) VALUES (?, ?, ?, ?, 1, ?, ?)
        ON CONFLICT(company_id, branch_id, supplier_id) DO NOTHING;
        ''',
        [
          IdGenerator.newUuidV7(),
          companyId,
          targetBranchId,
          supplierId,
          timestamp,
          timestamp,
        ],
      );
      linked++;
    }
    return linked;
  }

  @override
  Future<Either<Failure, BranchLinkSummary>> linkAllBranchesWithMain({
    required AccessContext accessContext,
    required String companyId,
    bool createMissingWarehouses = true,
    bool includeAllActiveStaff = true,
    bool shareSuppliersFromMain = true,
  }) async {
    final check = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: companyId,
      requiredPermission: PermissionKeys.branchManage,
    );
    if (check.isLeft()) {
      return check.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      late BranchLinkSummary summary;

      await _db.transaction(() async {
        final branchRows = await _db.customSelect(
          '''
          SELECT id, code, name_ar, is_main_branch
          FROM branches
          WHERE company_id = ? AND is_active = 1 AND deleted_at IS NULL
          ORDER BY is_main_branch DESC, created_at ASC;
          ''',
          variables: [Variable.withString(companyId)],
        ).get();

        if (branchRows.isEmpty) {
          summary = const BranchLinkSummary(
            linkedBranchesCount: 0,
            createdWarehousesCount: 0,
            linkedSuppliersCount: 0,
            assignedStaffCount: 0,
            mainBranchNameAr: 'الفرع الرئيسي',
          );
          return;
        }

        final mainRow = branchRows.first;
        final mainBranchId = mainRow.read<String>('id');
        final mainBranchNameAr = mainRow.read<String>('name_ar');
        if (mainRow.read<int>('is_main_branch') == 0) {
          await _db.customStatement(
            '''
            UPDATE branches
            SET is_main_branch = 1, updated_at = ?
            WHERE company_id = ? AND id = ?;
            ''',
            [now, companyId, mainBranchId],
          );
        }

        // Read main branch credit policy to propagate defaults to branches missing config
        final mainCreditRows = await _db.customSelect(
          '''
          SELECT credit_enabled, default_due_days, require_manager_approval_over_limit
          FROM branch_credit_settings
          WHERE company_id = ? AND branch_id = ?
          LIMIT 1;
          ''',
          variables: [
            Variable.withString(companyId),
            Variable.withString(mainBranchId),
          ],
        ).get();
        final mainCreditEnabled = mainCreditRows.isNotEmpty
            ? mainCreditRows.first.read<int>('credit_enabled')
            : 1;
        final mainDefaultDueDays = mainCreditRows.isNotEmpty
            ? mainCreditRows.first.read<int>('default_due_days')
            : 30;
        final mainRequireApproval = mainCreditRows.isNotEmpty
            ? mainCreditRows.first
                .read<int>('require_manager_approval_over_limit')
            : 0;

        int createdWarehouses = 0;
        int linkedSuppliers = 0;

        for (final b in branchRows) {
          final bId = b.read<String>('id');
          final bCode = b.read<String>('code');
          final bNameAr = b.read<String>('name_ar');

          await _db.customStatement(
            '''
            INSERT INTO branch_credit_settings (
              branch_id, company_id, credit_enabled, default_due_days,
              require_manager_approval_over_limit, updated_at
            ) VALUES (?, ?, ?, ?, ?, ?)
            ON CONFLICT(branch_id) DO NOTHING;
            ''',
            [
              bId,
              companyId,
              mainCreditEnabled,
              mainDefaultDueDays,
              mainRequireApproval,
              now,
            ],
          );

          if (createMissingWarehouses) {
            final whCountRows = await _db.customSelect(
              '''
              SELECT COUNT(*) AS cnt
              FROM warehouses
              WHERE company_id = ? AND branch_id = ? AND deleted_at IS NULL AND is_active = 1;
              ''',
              variables: [
                Variable.withString(companyId),
                Variable.withString(bId),
              ],
            ).get();
            final whCount = whCountRows.first.read<int>('cnt');
            if (whCount == 0) {
              // The backend seeds every tenant with a warehouse coded `main`, so a
              // freshly created branch uses the same code and the two sides line up
              // instead of each keeping its own default warehouse.
              var whCode = 'main';
              for (var attempt = 0; attempt < 6; attempt++) {
                final dupCodeRows = await _db.customSelect(
                  '''
                  SELECT COUNT(*) AS cnt
                  FROM warehouses
                  WHERE company_id = ? AND code = ?;
                  ''',
                  variables: [
                    Variable.withString(companyId),
                    Variable.withString(whCode),
                  ],
                ).get();
                if (dupCodeRows.first.read<int>('cnt') == 0) break;
                whCode = attempt == 0
                    ? 'main-$bCode'
                    : 'main-$bCode-${now % 1000}-$attempt';
              }
              await _db.customStatement(
                '''
                INSERT INTO warehouses (
                  id, company_id, branch_id, code, name_ar,
                  is_default_pos_warehouse, is_active, created_at, updated_at
                ) VALUES (?, ?, ?, ?, ?, 1, 1, ?, ?);
                ''',
                [
                  IdGenerator.newUuidV7(),
                  companyId,
                  bId,
                  whCode,
                  'مستودع $bNameAr',
                  now,
                  now,
                ],
              );
              createdWarehouses++;
            }
          }

          if (shareSuppliersFromMain && bId != mainBranchId) {
            linkedSuppliers += await _copySuppliersBetweenBranches(
              companyId: companyId,
              sourceBranchId: mainBranchId,
              targetBranchId: bId,
              timestamp: now,
            );
          }
        }

        // Also seed all company suppliers into mainBranchId if mainBranchId had none
        if (shareSuppliersFromMain) {
          final existingMainSupRows = await _db.customSelect(
            '''
            SELECT COUNT(*) AS cnt
            FROM branch_suppliers
            WHERE company_id = ? AND branch_id = ?;
            ''',
            variables: [
              Variable.withString(companyId),
              Variable.withString(mainBranchId),
            ],
          ).get();
          if (existingMainSupRows.first.read<int>('cnt') == 0) {
            final allSuppliers = await _db.customSelect(
              '''
              SELECT id
              FROM suppliers
              WHERE company_id = ? AND deleted_at IS NULL AND is_active = 1;
              ''',
              variables: [Variable.withString(companyId)],
            ).get();
            for (final s in allSuppliers) {
              final supId = s.read<String>('id');
              for (final b in branchRows) {
                final bId = b.read<String>('id');
                await _db.customStatement(
                  '''
                  INSERT INTO branch_suppliers (
                    id, company_id, branch_id, supplier_id, is_active, created_at, updated_at
                  ) VALUES (?, ?, ?, ?, 1, ?, ?)
                  ON CONFLICT(company_id, branch_id, supplier_id) DO NOTHING;
                  ''',
                  [
                    IdGenerator.newUuidV7(),
                    companyId,
                    bId,
                    supId,
                    now,
                    now,
                  ],
                );
                linkedSuppliers++;
              }
            }
          }
        }

        final userRows = await _db.customSelect(
          '''
          SELECT id, role_code
          FROM users
          WHERE company_id = ? AND is_active = 1 AND deleted_at IS NULL;
          ''',
          variables: [Variable.withString(companyId)],
        ).get();

        int assignedStaff = 0;
        for (final u in userRows) {
          final userId = u.read<String>('id');
          final roleCode = u.read<String>('role_code');
          if (!includeAllActiveStaff &&
              roleCode != RoleCodes.owner &&
              roleCode != RoleCodes.manager) {
            continue;
          }
          assignedStaff++;
          for (final b in branchRows) {
            final bId = b.read<String>('id');
            await _db.customStatement(
              '''
              INSERT INTO user_branch_assignments (
                id, company_id, user_id, branch_id, created_at
              ) VALUES (?, ?, ?, ?, ?)
              ON CONFLICT(company_id, user_id, branch_id) DO NOTHING;
              ''',
              [
                IdGenerator.newUuidV7(),
                companyId,
                userId,
                bId,
                now,
              ],
            );
          }
        }

        await _insertAuditLog(
          companyId: companyId,
          branchId: mainBranchId,
          actorUserId: accessContext.actorUserId,
          actionKey: 'BRANCHES_NETWORK_LINKED',
          entityType: 'BRANCH',
          entityId: mainBranchId,
          details: {
            'linkedBranchesCount': branchRows.length,
            'createdWarehousesCount': createdWarehouses,
            'linkedSuppliersCount': linkedSuppliers,
            'assignedStaffCount': assignedStaff,
          },
          timestamp: now,
        );

        summary = BranchLinkSummary(
          linkedBranchesCount: branchRows.length,
          createdWarehousesCount: createdWarehouses,
          linkedSuppliersCount: linkedSuppliers,
          assignedStaffCount: assignedStaff,
          mainBranchNameAr: mainBranchNameAr,
        );
      });

      return Right(summary);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_BRANCHES_NETWORK_LINK',
          messageAr: 'تعذر ربط الفروع ببعضها وبالفرع الرئيسي.',
          messageEn: 'Failed to link branches with main branch: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, BranchEntity>> updateBranch({
    required AccessContext accessContext,
    required BranchEntity branch,
  }) async {
    final check = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: branch.companyId,
      requiredPermission: PermissionKeys.branchManage,
    );
    if (check.isLeft()) {
      return check.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.transaction(() async {
        await _db.customStatement(
          '''
          UPDATE branches
          SET name_ar = ?, name_en = ?, phone = ?, address = ?, invoice_prefix = ?,
              updated_at = ?, sync_version = sync_version + 1
          WHERE company_id = ? AND id = ?;
          ''',
          [
            branch.nameAr,
            branch.nameEn,
            branch.phone,
            branch.address,
            branch.invoicePrefix,
            now,
            branch.companyId,
            branch.id,
          ],
        );

        await _insertAuditLog(
          companyId: branch.companyId,
          branchId: branch.id,
          actorUserId: accessContext.actorUserId,
          actionKey: 'BRANCH_UPDATED',
          entityType: 'BRANCH',
          entityId: branch.id,
          details: {
            'nameAr': branch.nameAr,
            'invoicePrefix': branch.invoicePrefix,
            'phone': branch.phone,
          },
          timestamp: now,
        );
      });

      return Right(branch);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_BRANCH_UPDATE',
          messageAr: 'تعذر تحديث بيانات الفرع.',
          messageEn: 'Failed to update branch: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, BranchEntity>> setBranchActiveStatus({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required bool isActive,
  }) async {
    final check = AuthorizationGuard.checkCompanyPermission(
      context: accessContext,
      targetCompanyId: companyId,
      requiredPermission: PermissionKeys.branchManage,
    );
    if (check.isLeft()) {
      return check.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.transaction(() async {
        await _db.customStatement(
          '''
          UPDATE branches
          SET is_active = ?, updated_at = ?, sync_version = sync_version + 1
          WHERE company_id = ? AND id = ?;
          ''',
          [isActive ? 1 : 0, now, companyId, branchId],
        );

        await _insertAuditLog(
          companyId: companyId,
          branchId: branchId,
          actorUserId: accessContext.actorUserId,
          actionKey: isActive ? 'BRANCH_ACTIVATED' : 'BRANCH_DEACTIVATED',
          entityType: 'BRANCH',
          entityId: branchId,
          details: {'isActive': isActive},
          timestamp: now,
        );
      });

      final branchesRes = await getBranchesByCompany(companyId);
      final Either<Failure, BranchEntity> result = branchesRes.fold(
        Left.new,
        (list) {
          final updated = list.where((b) => b.id == branchId).firstOrNull;
          if (updated == null) {
            return const Left(
              DatabaseFailure(
                code: 'ERR_BRANCH_NOT_FOUND',
                messageAr: 'الفرع المطلوب غير موجود.',
                messageEn: 'Branch not found.',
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
          code: 'ERR_BRANCH_STATUS',
          messageAr: 'تعذر تغيير حالة الفرع.',
          messageEn: 'Failed to update branch active state: $e',
        ),
      );
    }
  }

  @override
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
  }) async {
    final effectiveWarehouse = warehouse ??
        WarehouseEntity(
          id: IdGenerator.newUuidV7(),
          companyId: companyId ?? accessContext.actorCompanyId,
          branchId: branchId ?? '',
          code: (code ?? 'WH-NEW').trim().toUpperCase(),
          nameAr: (nameAr ?? '').trim(),
          nameEn: nameEn?.trim(),
          isDefaultPosWarehouse:
              isDefaultPosWarehouse ?? isDefaultForBranch ?? true,
          isActive: true,
        );

    final check = AuthorizationGuard.checkBranchPermission(
      context: accessContext,
      targetCompanyId: effectiveWarehouse.companyId,
      targetBranchId: effectiveWarehouse.branchId,
      requiredPermission: PermissionKeys.warehouseManage,
    );
    if (check.isLeft()) {
      return check.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.transaction(() async {
        await _db.customStatement(
          '''
          INSERT INTO warehouses (
            id, company_id, branch_id, code, name_ar, name_en,
            is_default_pos_warehouse, is_active, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
          ''',
          [
            effectiveWarehouse.id,
            effectiveWarehouse.companyId,
            effectiveWarehouse.branchId,
            effectiveWarehouse.code,
            effectiveWarehouse.nameAr,
            effectiveWarehouse.nameEn,
            effectiveWarehouse.isDefaultPosWarehouse ? 1 : 0,
            effectiveWarehouse.isActive ? 1 : 0,
            now,
            now,
          ],
        );

        await _insertAuditLog(
          companyId: effectiveWarehouse.companyId,
          branchId: effectiveWarehouse.branchId,
          actorUserId: accessContext.actorUserId,
          actionKey: 'WAREHOUSE_CREATED',
          entityType: 'WAREHOUSE',
          entityId: effectiveWarehouse.id,
          details: {
            'code': effectiveWarehouse.code,
            'nameAr': effectiveWarehouse.nameAr,
            'branchId': effectiveWarehouse.branchId,
          },
          timestamp: now,
        );
      });

      return Right(effectiveWarehouse);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_WAREHOUSE_CREATE',
          messageAr:
              'تعذر إنشاء المستودع. تأكد من انتماء الفرع لنفس الشركة وعدم تكرار رمز المستودع.',
          messageEn:
              'Failed to create warehouse (foreign key or unique constraint): $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, WarehouseEntity>> setWarehouseActiveStatus({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
    required String warehouseId,
    required bool isActive,
  }) async {
    final check = AuthorizationGuard.checkBranchPermission(
      context: accessContext,
      targetCompanyId: companyId,
      targetBranchId: branchId,
      requiredPermission: PermissionKeys.warehouseManage,
    );
    if (check.isLeft()) {
      return check.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.transaction(() async {
        await _db.customStatement(
          '''
          UPDATE warehouses
          SET is_active = ?, updated_at = ?, sync_version = sync_version + 1
          WHERE company_id = ? AND branch_id = ? AND id = ?;
          ''',
          [isActive ? 1 : 0, now, companyId, branchId, warehouseId],
        );

        await _insertAuditLog(
          companyId: companyId,
          branchId: branchId,
          actorUserId: accessContext.actorUserId,
          actionKey: isActive ? 'WAREHOUSE_ACTIVATED' : 'WAREHOUSE_DEACTIVATED',
          entityType: 'WAREHOUSE',
          entityId: warehouseId,
          details: {'isActive': isActive},
          timestamp: now,
        );
      });

      final whRes = await getWarehousesByCompany(companyId, branchId: branchId);
      final Either<Failure, WarehouseEntity> result = whRes.fold(
        Left.new,
        (list) {
          final updated = list.where((w) => w.id == warehouseId).firstOrNull;
          if (updated == null) {
            return const Left(
              DatabaseFailure(
                code: 'ERR_WAREHOUSE_NOT_FOUND',
                messageAr: 'المستودع المطلوب غير موجود.',
                messageEn: 'Warehouse not found.',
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
          code: 'ERR_WAREHOUSE_STATUS',
          messageAr: 'تعذر تحديث حالة المستودع.',
          messageEn: 'Failed to update warehouse status: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, BranchCreditSettingsEntity>> getBranchCreditSettings({
    required AccessContext accessContext,
    required String companyId,
    required String branchId,
  }) async {
    if (accessContext.actorCompanyId != companyId ||
        !accessContext.canAccessBranch(branchId)) {
      return const Left(TenantIsolationFailure());
    }
    try {
      final rows = await _db.customSelect(
        '''
        SELECT branch_id, company_id, credit_enabled, default_due_days,
               require_manager_approval_over_limit, updated_at
        FROM branch_credit_settings
        WHERE company_id = ? AND branch_id = ?
        LIMIT 1;
        ''',
        variables: [
          Variable.withString(companyId),
          Variable.withString(branchId),
        ],
      ).get();

      if (rows.isEmpty) {
        return Right(
          BranchCreditSettingsEntity(
            branchId: branchId,
            companyId: companyId,
            creditEnabled: true,
            defaultDueDays: 30,
            requireManagerApprovalOverLimit: false,
            updatedAt: 0,
          ),
        );
      }

      final r = rows.first;
      return Right(
        BranchCreditSettingsEntity(
          branchId: r.read<String>('branch_id'),
          companyId: r.read<String>('company_id'),
          creditEnabled: r.read<int>('credit_enabled') == 1,
          defaultDueDays: r.read<int>('default_due_days'),
          requireManagerApprovalOverLimit:
              r.read<int>('require_manager_approval_over_limit') == 1,
          updatedAt: r.read<int>('updated_at'),
        ),
      );
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_GET_BRANCH_CREDIT_SETTINGS',
          messageAr: 'تعذر جلب إعدادات البيع الآجل للفرع.',
          messageEn: 'Failed to query branch credit settings: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, List<BranchCreditSettingsEntity>>>
      listCompanyBranchCreditSettings({
    required AccessContext accessContext,
    required String companyId,
  }) async {
    if (accessContext.actorCompanyId != companyId) {
      return const Left(TenantIsolationFailure());
    }
    try {
      final rows = await _db.customSelect(
        '''
        SELECT b.id AS branch_id, b.company_id,
               COALESCE(bcs.credit_enabled, 1) AS credit_enabled,
               COALESCE(bcs.default_due_days, 30) AS default_due_days,
               COALESCE(bcs.require_manager_approval_over_limit, 0) AS require_manager_approval_over_limit,
               COALESCE(bcs.updated_at, b.updated_at) AS updated_at
        FROM branches b
        LEFT JOIN branch_credit_settings bcs
          ON bcs.company_id = b.company_id AND bcs.branch_id = b.id
        WHERE b.company_id = ? AND b.deleted_at IS NULL
        ORDER BY b.is_main_branch DESC, b.created_at ASC;
        ''',
        variables: [Variable.withString(companyId)],
      ).get();

      final list = <BranchCreditSettingsEntity>[];
      for (final r in rows) {
        final branchId = r.read<String>('branch_id');
        if (!accessContext.canAccessBranch(branchId)) continue;
        list.add(
          BranchCreditSettingsEntity(
            branchId: branchId,
            companyId: r.read<String>('company_id'),
            creditEnabled: r.read<int>('credit_enabled') == 1,
            defaultDueDays: r.read<int>('default_due_days'),
            requireManagerApprovalOverLimit:
                r.read<int>('require_manager_approval_over_limit') == 1,
            updatedAt: r.read<int>('updated_at'),
          ),
        );
      }
      return Right(list);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_LIST_BRANCH_CREDIT_SETTINGS',
          messageAr: 'تعذر جلب إعدادات الآجل للفروع.',
          messageEn: 'Failed to list branch credit settings: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, BranchCreditSettingsEntity>> updateBranchCreditSettings({
    required AccessContext accessContext,
    required BranchCreditSettingsEntity settings,
  }) async {
    final check = AuthorizationGuard.checkBranchPermission(
      context: accessContext,
      targetCompanyId: settings.companyId,
      targetBranchId: settings.branchId,
      requiredPermission: PermissionKeys.branchManage,
    );
    if (check.isLeft()) {
      return check.fold(Left.new, (_) => throw StateError('Unreachable'));
    }

    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.transaction(() async {
        await _db.customStatement(
          '''
          INSERT INTO branch_credit_settings (
            branch_id, company_id, credit_enabled, default_due_days,
            require_manager_approval_over_limit, updated_at, sync_version, sync_status
          ) VALUES (?, ?, ?, ?, ?, ?, 1, 'PENDING_PUSH')
          ON CONFLICT(branch_id) DO UPDATE SET
            credit_enabled = excluded.credit_enabled,
            default_due_days = excluded.default_due_days,
            require_manager_approval_over_limit = excluded.require_manager_approval_over_limit,
            updated_at = excluded.updated_at,
            sync_version = sync_version + 1,
            sync_status = 'PENDING_PUSH';
          ''',
          [
            settings.branchId,
            settings.companyId,
            settings.creditEnabled ? 1 : 0,
            settings.defaultDueDays,
            settings.requireManagerApprovalOverLimit ? 1 : 0,
            now,
          ],
        );

        await _insertAuditLog(
          companyId: settings.companyId,
          branchId: settings.branchId,
          actorUserId: accessContext.actorUserId,
          actionKey: 'BRANCH_CREDIT_SETTINGS_UPDATED',
          entityType: 'BRANCH_CREDIT_SETTINGS',
          entityId: settings.branchId,
          details: {
            'creditEnabled': settings.creditEnabled,
            'defaultDueDays': settings.defaultDueDays,
            'requireManagerApprovalOverLimit':
                settings.requireManagerApprovalOverLimit,
          },
          timestamp: now,
        );
      });

      return Right(settings.copyWith(updatedAt: now));
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_UPDATE_BRANCH_CREDIT_SETTINGS',
          messageAr: 'تعذر حفظ إعدادات البيع الآجل للفرع.',
          messageEn: 'Failed to save branch credit settings: $e',
        ),
      );
    }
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
