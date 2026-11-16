/// Sealed Failure hierarchy for Clean Architecture Domain & Data layers.
/// Wrapped in `Either<Failure, T>` via `fpdart` to prevent unhandled exceptions.
sealed class Failure {
  final String code;
  final String messageAr;
  final String messageEn;

  const Failure({
    required this.code,
    required this.messageAr,
    required this.messageEn,
  });

  String localizedMessage(String languageCode) =>
      languageCode == 'ar' ? messageAr : messageEn;
}

final class DatabaseFailure extends Failure {
  const DatabaseFailure({
    required super.code,
    required super.messageAr,
    required super.messageEn,
  });
}

final class ValidationFailure extends Failure {
  const ValidationFailure({
    required super.code,
    required super.messageAr,
    required super.messageEn,
  });
}

final class AuthenticationFailure extends Failure {
  const AuthenticationFailure({
    required super.code,
    required super.messageAr,
    required super.messageEn,
  });
}

final class AuthorizationFailure extends Failure {
  final String requiredPermission;

  const AuthorizationFailure({
    required this.requiredPermission,
    String? messageAr,
    String? messageEn,
  }) : super(
          code: 'ERR_FORBIDDEN',
          messageAr: messageAr ??
              'ليس لديك الصلاحية اللازمة لتنفيذ هذه العملية ($requiredPermission).',
          messageEn: messageEn ??
              'You do not have permission to perform this operation ($requiredPermission).',
        );
}

final class TenantIsolationFailure extends Failure {
  const TenantIsolationFailure({
    String? messageAr,
    String? messageEn,
  }) : super(
          code: 'ERR_TENANT_ISOLATION_VIOLATION',
          messageAr: messageAr ??
              'تم رفض العملية: لا يُسمح بالوصول إلى بيانات شركة أو فرع غير مصرح به.',
          messageEn: messageEn ??
              'Operation rejected: Cross-company or unauthorized cross-branch access is prohibited.',
        );
}

final class InsufficientStockFailure extends Failure {
  final String productId;
  final int requestedScaled;
  final int availableScaled;

  const InsufficientStockFailure({
    required this.productId,
    required this.requestedScaled,
    required this.availableScaled,
  }) : super(
          code: 'ERR_INSUFFICIENT_STOCK',
          messageAr: 'الكمية المتوفرة في المستودع غير كافية لإتمام العملية.',
          messageEn: 'Available warehouse stock is insufficient for this operation.',
        );
}

final class ConflictFailure extends Failure {
  const ConflictFailure({
    required super.code,
    required super.messageAr,
    required super.messageEn,
  });
}

typedef BranchAccessDeniedFailure = TenantIsolationFailure;
typedef PermissionDeniedFailure = AuthorizationFailure;
typedef PermissionFailure = AuthorizationFailure;

