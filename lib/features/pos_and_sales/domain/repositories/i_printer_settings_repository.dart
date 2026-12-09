import 'package:fpdart/fpdart.dart';

import 'package:rawaj/core/error/failures.dart';
import 'package:rawaj/features/pos_and_sales/domain/entities/printer_settings_entity.dart';

/// Local persistence contract for the receipt printer configuration.
///
/// The settings live in the app's own SQLite `app_settings` table, next to the
/// language and theme keys, so they survive restarts and app upgrades without a
/// schema change.
abstract interface class IPrinterSettingsRepository {
  Future<Either<Failure, PrinterSettingsEntity>> loadPrinterSettings();

  Future<Either<Failure, Unit>> savePrinterSettings(
    PrinterSettingsEntity settings,
  );
}
