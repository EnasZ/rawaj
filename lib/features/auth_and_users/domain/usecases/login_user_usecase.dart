import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/security/password_hasher.dart';
import 'package:bizflow/features/auth_and_users/domain/entities/user_entity.dart';
import 'package:bizflow/features/auth_and_users/domain/repositories/i_auth_repository.dart';

/// Authenticates a local user against SQLite credentials using salted PBKDF2-HMAC-SHA256.
/// Contains zero hardcoded production credentials.
class LoginUserUseCase {
  final IAuthRepository _repository;
  final PasswordHasher _passwordHasher;

  const LoginUserUseCase(this._repository, this._passwordHasher);

  Future<Either<Failure, UserEntity>> execute({
    required String companyId,
    required String username,
    required String plaintextPassword,
  }) async {
    if (companyId.trim().isEmpty ||
        username.trim().isEmpty ||
        plaintextPassword.isEmpty) {
      return const Left(
        ValidationFailure(
          code: 'ERR_EMPTY_LOGIN_FIELDS',
          messageAr: 'يرجى إدخال اسم المستخدم وكلمة المرور.',
          messageEn: 'Username and password are required.',
        ),
      );
    }

    final lookupResult = await _repository.findUserCredentials(
      companyId: companyId,
      username: username.trim().toLowerCase(),
    );

    return lookupResult.fold(
      Left.new,
      (stored) async {
        if (stored == null || !stored.user.isActive) {
          return const Left(
            AuthenticationFailure(
              code: 'ERR_INVALID_CREDENTIALS',
              messageAr: 'بيانات تسجيل الدخول غير صحيحة.',
              messageEn: 'Invalid username or password.',
            ),
          );
        }

        final isValid = await _passwordHasher.verifySecret(
          candidatePlaintext: plaintextPassword,
          storedHashHex: stored.passwordHash,
          storedSaltHex: stored.passwordSalt,
        );

        if (!isValid) {
          return const Left(
            AuthenticationFailure(
              code: 'ERR_INVALID_CREDENTIALS',
              messageAr: 'بيانات تسجيل الدخول غير صحيحة.',
              messageEn: 'Invalid username or password.',
            ),
          );
        }

        return Right(stored.user);
      },
    );
  }
}
