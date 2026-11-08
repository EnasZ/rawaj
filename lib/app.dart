import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:bizflow/core/router/app_router.dart';
import 'package:bizflow/core/theme/app_theme.dart';
import 'package:bizflow/features/settings/presentation/controllers/settings_controller.dart';

/// Root رَواج | RAWAJ Application Widget.
/// Reacts to persisted [AppSettingsEntity] for Arabic RTL (default) / English LTR
/// and Material 3 Light / Dark / System themes.
class BizFlowApp extends ConsumerWidget {
  const BizFlowApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);
    final settingsAsync = ref.watch(settingsControllerProvider);

    final locale = settingsAsync.valueOrNull?.locale ?? const Locale('ar');
    final isAr = locale.languageCode == 'ar';
    final themeMode =
        settingsAsync.valueOrNull?.themeMode ?? ThemeMode.light;

    return MaterialApp.router(
      title: 'رَواج | RAWAJ',
      debugShowCheckedModeBanner: false,
      routerConfig: router,
      locale: locale,
      supportedLocales: const [
        Locale('ar'), // Default Arabic RTL
        Locale('en'), // Optional English LTR
      ],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: BizAppTheme.lightTheme(isAr: isAr),
      darkTheme: BizAppTheme.darkTheme(isAr: isAr),
      themeMode: themeMode,
    );
  }
}
