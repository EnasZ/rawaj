import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rawaj/core/database/app_database.dart';
import 'package:rawaj/core/security/password_hasher.dart';

/// Provides the singleton Drift [AppDatabase] instance.
/// Can be overridden in unit/widget tests with `AppDatabase.forTesting()`.
final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

/// Provides the cryptographic [PasswordHasher] service.
final passwordHasherProvider = Provider<PasswordHasher>((ref) {
  return const PasswordHasher();
});
