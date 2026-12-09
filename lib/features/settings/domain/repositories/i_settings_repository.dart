import 'package:fpdart/fpdart.dart';
import 'package:rawaj/core/error/failures.dart';
import 'package:rawaj/features/settings/domain/entities/app_settings_entity.dart';

/// Domain repository contract for local application settings persistence.
abstract interface class ISettingsRepository {
  Future<Either<Failure, AppSettingsEntity>> loadSettings();
  Future<Either<Failure, AppSettingsEntity>> saveSettings(
    AppSettingsEntity settings,
  );

  /// Forgets the stored session selection (the active company and the active
  /// branch) so the app never resumes the last tenant on its own.
  ///
  /// Only those two keys are removed: language, theme, the licence/install keys
  /// in `app_settings` and every business table are left untouched.
  Future<Either<Failure, Unit>> clearSessionSelection();
}
