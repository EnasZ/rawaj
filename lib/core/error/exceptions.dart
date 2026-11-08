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
