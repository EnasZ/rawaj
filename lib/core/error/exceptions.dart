/// Low-level exceptions thrown by Data Sources (SQLite, Secure Storage, Network).
class AppDatabaseException implements Exception {
  final String message;
  final Object? cause;

  const AppDatabaseException(this.message, [this.cause]);

  @override
  String toString() => 'AppDatabaseException: $message (${cause ?? ''})';
}

class AuthenticationException implements Exception {
  final String code;
  final String message;

  const AuthenticationException({required this.code, required this.message});
}

class BusinessRuleException implements Exception {
  final String message;
  final String? code;

  const BusinessRuleException(this.message, {this.code});

  @override
  String toString() => 'BusinessRuleException(${code ?? 'RULE'}): $message';
}

class UnauthorizedAccessException implements Exception {
  final String message;

  const UnauthorizedAccessException(this.message);

  @override
  String toString() => 'UnauthorizedAccessException: $message';
}

class DatabaseTransactionException implements Exception {
  final String message;
  final Object? cause;

  const DatabaseTransactionException(this.message, {this.cause});

  @override
  String toString() =>
      'DatabaseTransactionException: $message (${cause ?? ''})';
}
