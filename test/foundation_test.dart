import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bizflow/core/database/app_database.dart';
import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/password_hasher.dart';
import 'package:bizflow/features/auth_and_users/data/repositories/auth_repository_impl.dart';
import 'package:bizflow/features/auth_and_users/domain/usecases/login_user_usecase.dart';
import 'package:bizflow/features/company_and_branches/data/repositories/company_repository_impl.dart';
import 'package:bizflow/features/company_and_branches/domain/usecases/setup_initial_company_usecase.dart';
import 'package:bizflow/features/settings/data/repositories/settings_repository_impl.dart';
import 'package:bizflow/features/settings/domain/entities/app_settings_entity.dart';

void main() {
  group('Sprint 1 Foundation — Security, Settings & Multi-Company SQLite Tests', () {
    late AppDatabase db;
    late PasswordHasher passwordHasher;
    late SettingsRepositoryImpl settingsRepo;
    late CompanyRepositoryImpl companyRepo;
    late AuthRepositoryImpl authRepo;
    late SetupInitialCompanyUseCase setupUseCase;
    late LoginUserUseCase loginUseCase;

    setUp(() {
      db = AppDatabase.forTesting();
      // Use reduced PBKDF2 iterations in unit tests for fast execution while testing identical logic
      passwordHasher = const PasswordHasher(iterations: 1000);
      settingsRepo = SettingsRepositoryImpl(db);
      companyRepo = CompanyRepositoryImpl(db);
      authRepo = AuthRepositoryImpl(db);
      setupUseCase = SetupInitialCompanyUseCase(companyRepo, passwordHasher);
      loginUseCase = LoginUserUseCase(authRepo, passwordHasher);
    });

    tearDown(() async {
      await db.close();
    });

    test('PasswordHasher generates unique salts and verifies PBKDF2-HMAC-SHA256 hashes', () async {
      final salt1 = passwordHasher.generateSalt();
      final salt2 = passwordHasher.generateSalt();
      expect(salt1, isNot(equals(salt2)));

      final hash = await passwordHasher.hashSecret(
        plaintext: 'StrongAdminPass#2026',
        saltHex: salt1,
      );
      expect(hash, isNot(equals('StrongAdminPass#2026')));

      final isValid = await passwordHasher.verifySecret(
        candidatePlaintext: 'StrongAdminPass#2026',
        storedHashHex: hash,
        storedSaltHex: salt1,
      );
      expect(isValid, isTrue);

      final isInvalid = await passwordHasher.verifySecret(
        candidatePlaintext: 'WrongPass',
        storedHashHex: hash,
        storedSaltHex: salt1,
      );
      expect(isInvalid, isFalse);
    });

    test('SettingsRepositoryImpl defaults to Arabic RTL and persists changes in SQLite', () async {
      final initialLoad = await settingsRepo.loadSettings();
      expect(initialLoad.isRight(), isTrue);
      initialLoad.fold(
        (_) => fail('Expected Right'),
        (settings) {
          expect(settings.languageCode, equals('ar'));
          expect(settings.themeMode, equals(ThemeMode.light));
        },
      );

      const updated = AppSettingsEntity(
        languageCode: 'en',
        themeMode: ThemeMode.dark,
        activeCompanyId: 'comp-01',
        activeBranchId: 'branch-01',
      );
      final saveRes = await settingsRepo.saveSettings(updated);
      expect(saveRes.isRight(), isTrue);

      final reload = await settingsRepo.loadSettings();
      reload.fold(
        (_) => fail('Expected Right on reload'),
        (persisted) {
          expect(persisted.languageCode, equals('en'));
          expect(persisted.themeMode, equals(ThemeMode.dark));
          expect(persisted.activeCompanyId, equals('comp-01'));
          expect(persisted.activeBranchId, equals('branch-01'));
        },
      );
    });

    test('SetupInitialCompanyUseCase atomically creates Company, Branch, Warehouse & hashed User, and LoginUserUseCase authenticates', () async {
      const params = SetupInitialCompanyParams(
        companyCode: 'alnoor',
        companyNameAr: 'شركة النور للتجارة',
        companyNameEn: 'Al Noor Trading Co.',
        taxNumber: '300012345600003',
        baseCurrency: 'SAR',
        mainBranchNameAr: 'فرع الرياض الرئيسي',
        invoicePrefix: 'RYD01-',
        mainWarehouseNameAr: 'المستودع المركزي',
        adminUsername: 'OwnerAdmin',
        adminFullName: 'أحمد العتيبي',
        adminPlaintextPassword: 'MySecurePassword123',
      );

      final setupResult = await setupUseCase.execute(params);
      expect(setupResult.isRight(), isTrue);

      late final String companyId;
      setupResult.fold(
        (_) => fail('Setup should succeed'),
        (bundle) {
          companyId = bundle.company.id;
          expect(bundle.company.code, equals('ALNOOR'));
          expect(bundle.mainBranch.invoicePrefix, equals('RYD01-'));
          expect(bundle.defaultWarehouse.isDefaultPosWarehouse, isTrue);
        },
      );

      // Verify password is NOT stored in plaintext in SQLite
      final storedCredsResult = await authRepo.findUserCredentials(
        companyId: companyId,
        username: 'owneradmin',
      );
      storedCredsResult.fold(
        (_) => fail('Expected user credentials in SQLite'),
        (stored) {
          expect(stored, isNotNull);
          expect(stored!.passwordHash, isNot(equals('MySecurePassword123')));
          expect(stored.passwordSalt, isNotEmpty);
        },
      );

      // Verify LoginUserUseCase succeeds with valid password
      final validLogin = await loginUseCase.execute(
        companyId: companyId,
        username: 'OwnerAdmin',
        plaintextPassword: 'MySecurePassword123',
      );
      expect(validLogin.isRight(), isTrue);

      // Verify LoginUserUseCase fails with wrong password
      final invalidLogin = await loginUseCase.execute(
        companyId: companyId,
        username: 'OwnerAdmin',
        plaintextPassword: 'WrongPassword999',
      );
      expect(invalidLogin.isLeft(), isTrue);
      invalidLogin.fold(
        (failure) => expect(failure, isA<AuthenticationFailure>()),
        (_) => fail('Expected AuthenticationFailure'),
      );
    });
  });
}
