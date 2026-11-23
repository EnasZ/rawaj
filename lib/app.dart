import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:bizflow/core/router/app_router.dart';
import 'package:bizflow/core/theme/app_theme.dart';
import 'package:bizflow/features/settings/presentation/controllers/settings_controller.dart';

/// Root RAWAJ Application Widget.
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
      title: 'RAWAJ',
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
      builder: (context, child) {
        if (child == null) return const SizedBox.shrink();
        final mq = MediaQuery.of(context);
        final clampedScaler = mq.textScaler.clamp(
          minScaleFactor: 0.85,
          maxScaleFactor: 1.10,
        );
        return MediaQuery(
          data: mq.copyWith(textScaler: clampedScaler),
          child: LayoutBuilder(
            builder: (ctx, constraints) {
              final w = constraints.maxWidth;
              final h = constraints.maxHeight;
              if (!w.isFinite || !h.isFinite || w <= 0 || h <= 0) {
                return child;
              }
              const minSafeWidth = 480.0;
              const minSafeHeight = 460.0;
              if (w >= minSafeWidth && h >= minSafeHeight) {
                return child;
              }
              final scale = (w / minSafeWidth) < (h / minSafeHeight)
                  ? (w / minSafeWidth)
                  : (h / minSafeHeight);
              final effectiveScale = scale.clamp(0.25, 1.0);
              final virtualWidth = w / effectiveScale;
              final virtualHeight = h / effectiveScale;

              return FittedBox(
                fit: BoxFit.contain,
                alignment: Alignment.topCenter,
                child: SizedBox(
                  width: virtualWidth,
                  height: virtualHeight,
                  child: MediaQuery(
                    data: mq.copyWith(
                      size: Size(virtualWidth, virtualHeight),
                      textScaler: clampedScaler,
                    ),
                    child: child,
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}
