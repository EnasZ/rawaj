import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:fpdart/fpdart.dart';

import 'package:bizflow/core/database/app_database.dart';
import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/features/settings/domain/entities/app_settings_entity.dart';
import 'package:bizflow/features/settings/domain/repositories/i_settings_repository.dart';

/// SQLite-backed implementation of [ISettingsRepository].
/// Persists key/value settings in `app_settings` so settings survive app restarts.
class SettingsRepositoryImpl implements ISettingsRepository {
  final AppDatabase _db;

  const SettingsRepositoryImpl(this._db);

  @override
  Future<Either<Failure, AppSettingsEntity>> loadSettings() async {
    try {
      final rows = await _db
          .customSelect('SELECT key, value FROM app_settings')
          .get();

      final map = <String, String>{
        for (final row in rows)
          row.read<String>('key'): row.read<String>('value'),
      };

      final languageCode = map['language_code'] ?? 'ar';
      final themeModeStr = map['theme_mode'] ?? 'light';
      final themeMode = switch (themeModeStr) {
        'dark' => ThemeMode.dark,
        'system' => ThemeMode.system,
        _ => ThemeMode.light,
      };

      return Right(
        AppSettingsEntity(
          languageCode: languageCode,
          themeMode: themeMode,
          activeCompanyId: map['active_company_id'],
          activeBranchId: map['active_branch_id'],
        ),
      );
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_SETTINGS_LOAD',
          messageAr: 'تعذر قراءة الإعدادات المحلية من قاعدة البيانات.',
          messageEn: 'Failed to load local settings from SQLite: $e',
        ),
      );
    }
  }

  @override
  Future<Either<Failure, AppSettingsEntity>> saveSettings(
    AppSettingsEntity settings,
  ) async {
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      final themeStr = switch (settings.themeMode) {
        ThemeMode.dark => 'dark',
        ThemeMode.system => 'system',
        ThemeMode.light => 'light',
      };
      await _db.transaction(() async {
        await _upsertKey('language_code', settings.languageCode, now);
        await _upsertKey('theme_mode', themeStr, now);
        if (settings.activeCompanyId != null) {
          await _upsertKey(
            'active_company_id',
            settings.activeCompanyId!,
            now,
          );
        }
        if (settings.activeBranchId != null) {
          await _upsertKey('active_branch_id', settings.activeBranchId!, now);
        }
      });
      return Right(settings);
    } catch (e) {
      return Left(
        DatabaseFailure(
          code: 'ERR_SETTINGS_SAVE',
          messageAr: 'تعذر حفظ الإعدادات المحلية في قاعدة البيانات.',
          messageEn: 'Failed to persist local settings in SQLite: $e',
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
