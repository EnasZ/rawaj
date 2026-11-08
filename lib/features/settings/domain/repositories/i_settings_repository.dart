import 'package:fpdart/fpdart.dart';
import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/features/settings/domain/entities/app_settings_entity.dart';

/// Domain repository contract for local application settings persistence.
abstract interface class ISettingsRepository {
  Future<Either<Failure, AppSettingsEntity>> loadSettings();
  Future<Either<Failure, AppSettingsEntity>> saveSettings(
    AppSettingsEntity settings,
  );
}
