import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:rawaj/core/database/database_provider.dart';
import 'package:rawaj/features/auth_and_users/data/repositories/auth_repository_impl.dart';
import 'package:rawaj/features/auth_and_users/domain/entities/user_entity.dart';
import 'package:rawaj/features/auth_and_users/domain/repositories/i_auth_repository.dart';
import 'package:rawaj/features/auth_and_users/domain/usecases/login_user_usecase.dart';
import 'package:rawaj/features/auth_and_users/domain/usecases/manage_users_and_roles_usecases.dart';
import 'package:rawaj/features/settings/presentation/controllers/settings_controller.dart';

final authRepositoryProvider = Provider<IAuthRepository>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return AuthRepositoryImpl(db);
});

final loginUserUseCaseProvider = Provider<LoginUserUseCase>((ref) {
  final repo = ref.watch(authRepositoryProvider);
  final hasher = ref.watch(passwordHasherProvider);
  return LoginUserUseCase(repo, hasher);
});

final manageUsersAndRolesUseCasesProvider =
    Provider<ManageUsersAndRolesUseCases>((ref) {
  final repo = ref.watch(authRepositoryProvider);
  final hasher = ref.watch(passwordHasherProvider);
  return ManageUsersAndRolesUseCases(repo, hasher);
});

final authControllerProvider =
    AsyncNotifierProvider<AuthController, UserEntity?>(
  AuthController.new,
);

class AuthController extends AsyncNotifier<UserEntity?> {
  @override
  Future<UserEntity?> build() async {
    // The app never resumes a session by itself. The stored company/branch
    // selection is dropped as the auth state is created, so a launch always
    // lands on the login screen and the employee picks the branch they are
    // working in instead of being dropped into whatever was used last.
    await ref.read(settingsControllerProvider.notifier).clearStoredSession();
    return null;
  }

  Future<bool> login({
    required String companyId,
    required String username,
    required String password,
  }) async {
    state = const AsyncLoading();
    final useCase = ref.read(loginUserUseCaseProvider);
    final result = await useCase.execute(
      companyId: companyId,
      username: username,
      plaintextPassword: password,
    );

    return result.fold(
      (failure) {
        state = AsyncError(failure, StackTrace.current);
        return false;
      },
      (user) {
        state = AsyncData(user);
        return true;
      },
    );
  }

  Future<void> refreshSessionAccess() async {
    final current = state.valueOrNull;
    if (current == null) return;
    final res = await ref.read(authRepositoryProvider).getUserById(
          companyId: current.companyId,
          userId: current.id,
        );
    res.fold(
      (_) {},
      (fresh) {
        if (fresh != null) {
          state = AsyncData(
            fresh.copyWith(
              defaultBranchId: current.defaultBranchId ?? fresh.defaultBranchId,
            ),
          );
        }
      },
    );
  }

  Future<void> switchActiveBranch(String branchId) async {
    final current = state.valueOrNull;
    if (current == null) return;
    if (!current.toAccessContext().canAccessBranch(branchId) &&
        !current.permittedBranchIds.contains(branchId)) {
      await refreshSessionAccess();
    }
    final latest = state.valueOrNull ?? current;
    state = AsyncData(
      latest.copyWith(
        defaultBranchId: branchId,
        permittedBranchIds: {...latest.permittedBranchIds, branchId},
      ),
    );
    await ref.read(settingsControllerProvider.notifier).setActiveTenant(
          companyId: latest.companyId,
          branchId: branchId,
        );
  }

  void logout() {
    state = const AsyncData(null);
  }
}

final companyUsersListProvider =
    FutureProvider.autoDispose<List<UserEntity>>((ref) async {
  final currentUser = ref.watch(authControllerProvider).valueOrNull;
  if (currentUser == null) return const [];
  final repo = ref.watch(authRepositoryProvider);
  final res = await repo.getUsersByCompany(
    accessContext: currentUser.toAccessContext(),
    companyId: currentUser.companyId,
  );
  return res.fold((l) => throw l, (r) => r);
});

final companyRolesListProvider =
    FutureProvider.autoDispose<List<RoleEntity>>((ref) async {
  final currentUser = ref.watch(authControllerProvider).valueOrNull;
  if (currentUser == null) return const [];
  final repo = ref.watch(authRepositoryProvider);
  final res = await repo.getRolesByCompany(
    accessContext: currentUser.toAccessContext(),
    companyId: currentUser.companyId,
  );
  return res.fold((l) => throw l, (r) => r);
});
