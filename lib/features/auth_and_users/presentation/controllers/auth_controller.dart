import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:bizflow/core/database/database_provider.dart';
import 'package:bizflow/features/auth_and_users/data/repositories/auth_repository_impl.dart';
import 'package:bizflow/features/auth_and_users/domain/entities/user_entity.dart';
import 'package:bizflow/features/auth_and_users/domain/repositories/i_auth_repository.dart';
import 'package:bizflow/features/auth_and_users/domain/usecases/login_user_usecase.dart';
import 'package:bizflow/features/auth_and_users/domain/usecases/manage_users_and_roles_usecases.dart';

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
