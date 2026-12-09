import 'package:drift/drift.dart' show Variable;
import 'package:fpdart/fpdart.dart';

import 'package:rawaj/core/database/app_database.dart';
import 'package:rawaj/core/error/failures.dart';
import 'package:rawaj/features/pos_and_sales/domain/entities/printer_settings_entity.dart';
import 'package:rawaj/features/pos_and_sales/domain/repositories/i_printer_settings_repository.dart';

/// SQLite-backed printer settings, stored as `printer_*` keys in `app_settings`.
class PrinterSettingsRepositoryImpl implements IPrinterSettingsRepository {
  const PrinterSettingsRepositoryImpl(this._db);

  final AppDatabase _db;

  @override
  Future<Either<Failure, PrinterSettingsEntity>> loadPrinterSettings() async {
    try {
      const keys = PrinterSettingsEntity.allKeys;
      final placeholders = List<String>.filled(keys.length, '?').join(', ');
      final rows = await _db.customSelect(
        'SELECT key, value FROM app_settings WHERE key IN ($placeholders);',
        variables: [for (final key in keys) Variable.withString(key)],
      ).get();
      final map = <String, String>{
        for (final row in rows)
          row.read<String>('key'): row.read<String>('value'),
      };
      return Right(PrinterSettingsEntity.fromKeyValueMap(map));
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_PRINTER_SETTINGS_LOAD',
          messageAr: 'تعذر قراءة إعدادات الطابعة من قاعدة البيانات.',
          messageEn: 'Failed to load printer settings: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, Unit>> savePrinterSettings(
    PrinterSettingsEntity settings,
  ) async {
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      final values = settings.toKeyValueMap();
      await _db.transaction(() async {
        for (final entry in values.entries) {
          await _upsertKey(entry.key, entry.value, now);
        }
      });
      return const Right(unit);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_PRINTER_SETTINGS_SAVE',
          messageAr: 'تعذر حفظ إعدادات الطابعة في قاعدة البيانات.',
          messageEn: 'Failed to persist printer settings: $e',
        ),
      );
    }
  }

  Future<void> _upsertKey(String key, String value, int timestamp) async {
    await _db.customStatement(
      '''
      INSERT INTO app_settings (key, value, updated_at)
      VALUES (?, ?, ?)
      ON CONFLICT(key) DO UPDATE SET
        value = excluded.value,
        updated_at = excluded.updated_at;
      ''',
      [key, value, timestamp],
    );
  }
}
