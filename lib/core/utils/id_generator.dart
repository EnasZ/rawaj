import 'package:uuid/uuid.dart';

/// Generates time-ordered UUIDv7 identifiers for offline-first records
/// so records sort chronologically and never collide across branches.
abstract final class IdGenerator {
  static const Uuid _uuid = Uuid();

  static String newUuidV7() => _uuid.v7();
}
