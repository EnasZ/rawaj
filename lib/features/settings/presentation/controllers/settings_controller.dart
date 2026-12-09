import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:rawaj/core/database/database_provider.dart';
import 'package:rawaj/features/settings/data/repositories/settings_repository_impl.dart';
import 'package:rawaj/features/settings/domain/entities/app_settings_entity.dart';
import 'package:rawaj/features/settings/domain/repositories/i_settings_repository.dart';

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

  /// Drops the stored company/branch selection and re-reads the settings row
  /// set, so the in-memory state matches the database exactly.
  ///
  /// Language, theme and every licence/install key stay as they are: this clears
  /// session state, never business data. A failed clear is swallowed on purpose,
  /// because it must not stop the app from reaching the login screen.
  Future<void> clearStoredSession() async {
    final repo = ref.read(settingsRepositoryProvider);
    final cleared = await repo.clearSessionSelection();
    if (cleared.isLeft()) return;
    final reloaded = await repo.loadSettings();
    reloaded.fold(
      (_) {},
      (fresh) => state = AsyncData(fresh),
    );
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
