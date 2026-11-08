import 'package:flutter/material.dart';

/// Immutable Domain Entity representing persisted application settings.
class AppSettingsEntity {
  final String languageCode; // 'ar' (default RTL) or 'en' (LTR)
  final ThemeMode themeMode;
  final String? activeCompanyId;
  final String? activeBranchId;

  const AppSettingsEntity({
    this.languageCode = 'ar',
    this.themeMode = ThemeMode.light,
    this.activeCompanyId,
    this.activeBranchId,
  });

  Locale get locale => Locale(languageCode);

  AppSettingsEntity copyWith({
    String? languageCode,
    ThemeMode? themeMode,
    String? activeCompanyId,
    String? activeBranchId,
  }) {
    return AppSettingsEntity(
      languageCode: languageCode ?? this.languageCode,
      themeMode: themeMode ?? this.themeMode,
      activeCompanyId: activeCompanyId ?? this.activeCompanyId,
      activeBranchId: activeBranchId ?? this.activeBranchId,
    );
  }
}
