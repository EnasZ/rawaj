import 'package:flutter_test/flutter_test.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/database/app_database.dart';
import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/password_hasher.dart';
import 'package:bizflow/features/auth_and_users/data/repositories/auth_repository_impl.dart';
import 'package:bizflow/features/auth_and_users/domain/usecases/login_user_usecase.dart';
import 'package:bizflow/features/auth_and_users/domain/usecases/manage_users_and_roles_usecases.dart';
import 'package:bizflow/features/company_and_branches/data/repositories/company_repository_impl.dart';
import 'package:bizflow/features/company_and_branches/domain/entities/company_entity.dart';
import 'package:bizflow/features/company_and_branches/domain/usecases/manage_business_structure_usecases.dart';
import 'package:bizflow/features/company_and_branches/domain/usecases/setup_initial_company_usecase.dart';

void main() {
  group('Sprint 2 — Business Structure, Company/Branch Isolation, RBAC & Audit Logs', () {
    late AppDatabase db;
    late PasswordHasher hasher;
    late CompanyRepositoryImpl companyRepo;
    late AuthRepositoryImpl authRepo;
    late SetupInitialCompanyUseCase setupCompanyUseCase;
    late ManageBusinessStructureUseCases structureUseCases;
    late ManageUsersAndRolesUseCases usersUseCases;
    late LoginUserUseCase loginUseCase;

    setUp(() {
      db = AppDatabase.forTesting();
      hasher = const PasswordHasher(iterations: 1000);
      companyRepo = CompanyRepositoryImpl(db);
      authRepo = AuthRepositoryImpl(db);
      setupCompanyUseCase = SetupInitialCompanyUseCase(companyRepo, hasher);
      structureUseCases = ManageBusinessStructureUseCases(companyRepo);
      usersUseCases = ManageUsersAndRolesUseCases(authRepo, hasher);
      loginUseCase = LoginUserUseCase(authRepo, hasher);
    });

    tearDown(() async {
      await db.close();
    });

    test('Company setup seeds all 5 initial roles (Owner, Manager, Cashier, Warehouse Keeper, Accountant)', () async {
      final setupRes = await setupCompanyUseCase.execute(
        const SetupInitialCompanyParams(
          companyCode: 'COMP_A',
          companyNameAr: 'شركة الأفق للتجارة',
          baseCurrency: 'SAR',
          mainBranchNameAr: 'فرع الرياض 1',
          invoicePrefix: 'RYD1-',
          mainWarehouseNameAr: 'مستودع الرياض 1',
          adminUsername: 'owner_a',
          adminFullName: 'خالد المالك',
          adminPlaintextPassword: 'Password123!',
        ),
      );
      expect(setupRes.isRight(), isTrue);

      final loginRes = await loginUseCase.execute(
        companyId: setupRes.getRight().toNullable()!.company.id,
        username: 'owner_a',
        plaintextPassword: 'Password123!',
      );
      final ownerUser = loginRes.getRight().toNullable()!;

      final rolesRes = await authRepo.getRolesByCompany(
        accessContext: ownerUser.toAccessContext(),
        companyId: ownerUser.companyId,
      );
      final roles = rolesRes.getRight().toNullable()!;
      final codes = roles.map((r) => r.code).toSet();

      expect(
        codes,
        containsAll([
          RoleCodes.owner,
          RoleCodes.manager,
          RoleCodes.cashier,
          RoleCodes.warehouseKeeper,
          RoleCodes.accountant,
        ]),
      );
    });

    test('Enforces strict Company and Branch isolation and blocks cross-company / unauthorized cross-branch operations', () async {
      // Create Company A
      final bundleA = (await setupCompanyUseCase.execute(
        const SetupInitialCompanyParams(
          companyCode: 'COMP_A',
          companyNameAr: 'شركة أ',
          baseCurrency: 'SAR',
          mainBranchNameAr: 'فرع أ-1',
          invoicePrefix: 'A1-',
          mainWarehouseNameAr: 'مستودع أ-1',
          adminUsername: 'owner_a',
          adminFullName: 'مالك أ',
          adminPlaintextPassword: 'Password123!',
        ),
      ))
          .getRight()
          .toNullable()!;

      // Create Company B
      final bundleB = (await setupCompanyUseCase.execute(
        const SetupInitialCompanyParams(
          companyCode: 'COMP_B',
          companyNameAr: 'شركة ب',
          baseCurrency: 'SAR',
          mainBranchNameAr: 'فرع ب-1',
          invoicePrefix: 'B1-',
          mainWarehouseNameAr: 'مستودع ب-1',
          adminUsername: 'owner_b',
          adminFullName: 'مالك ب',
          adminPlaintextPassword: 'Password123!',
        ),
      ))
          .getRight()
          .toNullable()!;

      final ownerA = (await loginUseCase.execute(
        companyId: bundleA.company.id,
        username: 'owner_a',
        plaintextPassword: 'Password123!',
      ))
          .getRight()
          .toNullable()!;

      // 1. Owner of Company A attempting to create a branch inside Company B -> TenantIsolationFailure
      final crossCompanyBranch = await structureUseCases.createBranch(
        accessContext: ownerA.toAccessContext(),
        companyId: bundleB.company.id,
        code: 'BR_HACK',
        nameAr: 'فرع غير مصرح',
        invoicePrefix: 'HK-',
      );
      expect(crossCompanyBranch.isLeft(), isTrue);
      crossCompanyBranch.fold(
        (f) => expect(f, isA<TenantIsolationFailure>()),
        (_) => fail('Expected TenantIsolationFailure'),
      );

      // 2. Database constraint check: attempting to insert a warehouse for Company A pointing to Company B's branchId
      final crossCompanyWarehouse = await companyRepo.createWarehouse(
        accessContext: ownerA.toAccessContext(),
        warehouse: WarehouseEntity(
          id: '0192b1e0-0000-7000-8000-999999999999',
          companyId: bundleA.company.id,
          branchId: bundleB.mainBranch.id, // Belongs to Company B!
          code: 'WH_INVALID_FK',
          nameAr: 'مستودع مخالف للقيود',
          isDefaultPosWarehouse: false,
        ),
      );
      expect(crossCompanyWarehouse.isLeft(), isTrue);

      // 3. Create Branch A-2 in Company A
      final branchA2 = (await structureUseCases.createBranch(
        accessContext: ownerA.toAccessContext(),
        companyId: bundleA.company.id,
        code: 'BR02',
        nameAr: 'فرع جدة',
        invoicePrefix: 'JED-',
      ))
          .getRight()
          .toNullable()!;

      // 4. Create a Warehouse Keeper assigned ONLY to Branch A-1 (NOT Branch A-2)
      final keeperUser = (await usersUseCases.createUser(
        accessContext: ownerA.toAccessContext(),
        companyId: bundleA.company.id,
        username: 'keeper1',
        fullName: 'أمين مستودع 1',
        plaintextPassword: 'KeeperPassword123',
        roleCode: RoleCodes.warehouseKeeper,
        permittedBranchIds: [bundleA.mainBranch.id],
      ))
          .getRight()
          .toNullable()!;

      // Keeper can create a warehouse in permitted Branch A-1
      final validWh = await structureUseCases.createWarehouse(
        accessContext: keeperUser.toAccessContext(),
        companyId: bundleA.company.id,
        branchId: bundleA.mainBranch.id,
        code: 'WH_A1_SUB',
        nameAr: 'مستودع فرعي أ-1',
      );
      expect(validWh.isRight(), isTrue);

      // Keeper is BLOCKED from creating a warehouse in unassigned Branch A-2
      final unauthorizedBranchWh = await structureUseCases.createWarehouse(
        accessContext: keeperUser.toAccessContext(),
        companyId: bundleA.company.id,
        branchId: branchA2.id,
        code: 'WH_A2_UNAUTH',
        nameAr: 'مستودع غير مصرح',
      );
      expect(unauthorizedBranchWh.isLeft(), isTrue);
      unauthorizedBranchWh.fold(
        (f) => expect(f, isA<TenantIsolationFailure>()),
        (_) => fail('Expected TenantIsolationFailure for unassigned branch'),
      );
    });

    test('Enforces granular role permissions, disabled user state, and records administrative audit logs', () async {
      final bundle = (await setupCompanyUseCase.execute(
        const SetupInitialCompanyParams(
          companyCode: 'COMP_SEC',
          companyNameAr: 'شركة الأمان',
          baseCurrency: 'SAR',
          mainBranchNameAr: 'الفرع الأول',
          invoicePrefix: 'S1-',
          mainWarehouseNameAr: 'المستودع الأول',
          adminUsername: 'admin_sec',
          adminFullName: 'المدير العام',
          adminPlaintextPassword: 'AdminPassword123',
        ),
      ))
          .getRight()
          .toNullable()!;

      final owner = (await loginUseCase.execute(
        companyId: bundle.company.id,
        username: 'admin_sec',
        plaintextPassword: 'AdminPassword123',
      ))
          .getRight()
          .toNullable()!;

      // Create a Cashier user
      final cashier = (await usersUseCases.createUser(
        accessContext: owner.toAccessContext(),
        companyId: bundle.company.id,
        username: 'cashier_01',
        fullName: 'سعد الكاشير',
        plaintextPassword: 'CashierPassword123',
        roleCode: RoleCodes.cashier,
        permittedBranchIds: [bundle.mainBranch.id],
      ))
          .getRight()
          .toNullable()!;

      // Cashier cannot create branches (missing branch.manage)
      final cashierCreateBranch = await structureUseCases.createBranch(
        accessContext: cashier.toAccessContext(),
        companyId: bundle.company.id,
        code: 'BR09',
        nameAr: 'فرع محاولة الكاشير',
        invoicePrefix: 'C9-',
      );
      expect(cashierCreateBranch.isLeft(), isTrue);
      cashierCreateBranch.fold(
        (f) => expect(f, isA<AuthorizationFailure>()),
        (_) => fail('Expected AuthorizationFailure'),
      );

      // Disable the Cashier user (soft-deactivation, preserving record)
      final disableRes = await usersUseCases.setUserActiveStatus(
        accessContext: owner.toAccessContext(),
        companyId: bundle.company.id,
        targetUserId: cashier.id,
        isActive: false,
      );
      expect(disableRes.isRight(), isTrue);
      expect(disableRes.getRight().toNullable()!.isActive, isFalse);

      // Disabled Cashier cannot log in
      final disabledLogin = await loginUseCase.execute(
        companyId: bundle.company.id,
        username: 'cashier_01',
        plaintextPassword: 'CashierPassword123',
      );
      expect(disabledLogin.isLeft(), isTrue);

      // Verify administrative Audit Logs recorded all operations
      final auditLogsRes = await companyRepo.getAuditLogsByCompany(
        accessContext: owner.toAccessContext(),
        companyId: bundle.company.id,
      );
      final logs = auditLogsRes.getRight().toNullable()!;
      final actions = logs.map((l) => l.actionKey).toList();

      expect(
        actions,
        containsAll([
          'COMPANY_INITIALIZED',
          'USER_CREATED',
          'USER_DISABLED',
        ]),
      );
    });
  });
}
