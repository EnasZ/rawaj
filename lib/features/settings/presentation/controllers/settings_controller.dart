import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:bizflow/core/database/database_provider.dart';
import 'package:bizflow/features/settings/data/repositories/settings_repository_impl.dart';
import 'package:bizflow/features/settings/domain/entities/app_settings_entity.dart';
import 'package:bizflow/features/settings/domain/repositories/i_settings_repository.dart';

final settingsRepositoryProvider = Provider<ISettingsRepository>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return SettingsRepositoryImpl(db);
});

final settingsControllerProvider =
    AsyncNotifierProvider<SettingsController, AppSettingsEntity>(
  SettingsController.new,
);

class SettingsController extends AsyncNotifier<AppSettingsEntity> {
  @override
  Future<AppSettingsEntity> build() async {
    final repo = ref.watch(settingsRepositoryProvider);
    final result = await repo.loadSettings();
    return result.fold(
      (_) => const AppSettingsEntity(),
      (settings) => settings,
    );
  }

  Future<void> updateLanguage(String languageCode) async {
    final current = state.valueOrNull ?? const AppSettingsEntity();
    final updated = current.copyWith(languageCode: languageCode);
    await _persist(updated);
  }

  Future<void> updateThemeMode(ThemeMode themeMode) async {
    final current = state.valueOrNull ?? const AppSettingsEntity();
    final updated = current.copyWith(themeMode: themeMode);
    await _persist(updated);
  }

  Future<void> setActiveTenant({
    required String companyId,
    required String branchId,
  }) async {
    final current = state.valueOrNull ?? const AppSettingsEntity();
    final updated = current.copyWith(
      activeCompanyId: companyId,
      activeBranchId: branchId,
    );
    await _persist(updated);
  }

  Future<void> _persist(AppSettingsEntity updated) async {
    final repo = ref.read(settingsRepositoryProvider);
    final result = await repo.saveSettings(updated);
    result.fold(
      (failure) => state = AsyncError(failure, StackTrace.current),
      (saved) => state = AsyncData(saved),
    );
  }
}
