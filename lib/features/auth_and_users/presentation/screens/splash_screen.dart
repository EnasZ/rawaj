import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:bizflow/core/localization/app_localizations.dart';
import 'package:bizflow/core/router/route_names.dart';
import 'package:bizflow/core/theme/rawaj_design_system.dart';
import 'package:bizflow/features/auth_and_users/presentation/controllers/auth_controller.dart';
import 'package:bizflow/features/company_and_branches/presentation/controllers/company_controller.dart';

/// Official RAWAJ Splash Screen matching the top-left reference panel:
/// Soft silver-blue & ice-white wave backdrop, centered R monogram,
/// رَواج | RAWAJ wordmark, tagline "كل أعمالك في مكان واحد", and loading indicator.
class RawajSplashScreen extends ConsumerWidget {
  const RawajSplashScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = BizStrings.of(context);
    final companiesAsync = ref.watch(companiesListProvider);
    final authAsync = ref.watch(authControllerProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    companiesAsync.whenData((companies) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        if (companies.isEmpty) {
          context.go(RouteNames.companySetup);
        } else if (authAsync.valueOrNull == null) {
          context.go(RouteNames.login);
        } else {
          context.go(RouteNames.dashboard);
        }
      });
    });

    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isDark
                ? [
                    RawajColors.darkBackground,
                    RawajColors.darkSurface,
                    RawajColors.navy,
                  ]
                : [
                    RawajColors.iceWhite,
                    const Color(0xFFDCE7F5),
                    RawajColors.silverBlue.withValues(alpha: 0.65),
                  ],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(RawajSpacing.xl),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Spacer(flex: 2),
                  const RawajLogo(
                    size: 96,
                    showWordmark: true,
                    showTagline: true,
                    horizontal: false,
                  ),
                  const Spacer(flex: 2),
                  SizedBox(
                    width: 34,
                    height: 34,
                    child: CircularProgressIndicator(
                      strokeWidth: 3,
                      color: isDark ? RawajColors.cyan : RawajColors.blue,
                    ),
                  ),
                  const SizedBox(height: RawajSpacing.sm),
                  Text(
                    strings.isAr ? 'جاري التحميل ...' : 'Loading workspace...',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: isDark
                              ? RawajColors.silverBlue
                              : RawajColors.navy,
                        ),
                  ),
                  const Spacer(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
