import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:rawaj/core/error/failures.dart';
import 'package:rawaj/core/localization/app_localizations.dart';
import 'package:rawaj/core/router/route_names.dart';
import 'package:rawaj/core/theme/rawaj_design_system.dart';
import 'package:rawaj/core/widgets/biz_state_views.dart';
import 'package:rawaj/core/widgets/biz_text_field.dart';
import 'package:rawaj/features/auth_and_users/application/login_branch_selection.dart';
import 'package:rawaj/features/auth_and_users/presentation/controllers/auth_controller.dart';
import 'package:rawaj/features/auth_and_users/presentation/widgets/login_branch_picker_dialog.dart';
import 'package:rawaj/features/company_and_branches/domain/entities/company_entity.dart';
import 'package:rawaj/features/company_and_branches/presentation/controllers/company_controller.dart';
import 'package:rawaj/features/settings/presentation/controllers/settings_controller.dart';

/// Redesigned RAWAJ Glassmorphic Login Screen scoped to the selected Company.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _usernameCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  String? _selectedCompanyId;

  @override
  void dispose() {
    _usernameCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _onSignIn(String companyId) async {
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    final ok = await ref.read(authControllerProvider.notifier).login(
          companyId: companyId,
          username: _usernameCtrl.text,
          password: _passwordCtrl.text,
        );
    if (!ok || !mounted) return;
    await _completeBranchStep();
  }

  /// Branch step of the login. An employee assigned to more than one branch says
  /// which one they are working in now, and the app opens scoped to it; an
  /// employee with a single branch goes straight through.
  Future<void> _completeBranchStep() async {
    final user = ref.read(authControllerProvider).valueOrNull;
    if (user == null) return;

    final branchesResult = await ref
        .read(companyRepositoryProvider)
        .getBranchesByCompany(
          user.companyId,
          accessContext: user.toAccessContext(),
        );
    if (!mounted) return;
    final branches = branchesResult.fold(
      (_) => const <BranchEntity>[],
      (list) => list,
    );

    final selection = resolveLoginBranchSelection(
      branches: branches,
      preferredBranchId: user.defaultBranchId,
    );

    var chosen = selection.branch;
    if (selection.needsChoice) {
      chosen = await showLoginBranchPicker(
        context,
        employeeName: user.fullName,
        branches: selection.choices,
      );
      if (!mounted) return;
      if (chosen == null) {
        // Dismissed without choosing: stay on the login screen rather than open
        // the app on a branch the employee did not pick.
        ref.read(authControllerProvider.notifier).logout();
        return;
      }
    }

    if (chosen != null) {
      await ref
          .read(authControllerProvider.notifier)
          .switchActiveBranch(chosen.id);
    }
    if (mounted) context.go(RouteNames.dashboard);
  }

  @override
  Widget build(BuildContext context) {
    final strings = BizStrings.of(context);
    final companiesAsync = ref.watch(companiesListProvider);
    final settingsAsync = ref.watch(settingsControllerProvider);
    final authState = ref.watch(authControllerProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final errorObj = authState.error;
    final errorMessage = errorObj is Failure
        ? errorObj.localizedMessage(strings.locale.languageCode)
        : errorObj?.toString();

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
                    const Color(0xFF0E223D),
                  ]
                : [
                    RawajColors.iceWhite,
                    const Color(0xFFE3ECF7),
                    RawajColors.silverBlue.withValues(alpha: 0.45),
                  ],
          ),
        ),
        child: SafeArea(
          child: companiesAsync.when(
            loading: () => const BizLoadingView(),
            error: (err, _) => BizErrorView(
              title: strings.loginTitle,
              message: err.toString(),
            ),
            data: (companies) {
              if (companies.isEmpty) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) {
                    context.go(RouteNames.companySetup);
                  }
                });
                return const BizLoadingView();
              }

              final activeCompanyId = _selectedCompanyId ??
                  settingsAsync.valueOrNull?.activeCompanyId ??
                  companies.first.id;

              return Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(RawajSpacing.lg),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 460),
                    child: RawajGlassCard(
                      useBlur: true,
                      borderRadius: RawajRadius.xl,
                      padding: const EdgeInsets.all(RawajSpacing.xl),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Center(
                              child: RawajLogo(
                                size: 72,
                                showWordmark: true,
                                showTagline: true,
                                horizontal: false,
                              ),
                            ),
                            const SizedBox(height: RawajSpacing.lg),
                            Text(
                              strings.loginTitle,
                              textAlign: TextAlign.center,
                              style: Theme.of(context)
                                  .textTheme
                                  .headlineSmall
                                  ?.copyWith(fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(height: RawajSpacing.md),
                            RawajDropdown<String>(
                              label: strings.isAr ? 'الشركة' : 'Company',
                              value: activeCompanyId,
                              prefixIcon: Icons.business_rounded,
                              items: [
                                for (final c in companies)
                                  DropdownMenuItem(
                                    value: c.id,
                                    child: Text('${c.nameAr} (${c.code})'),
                                  ),
                              ],
                              onChanged: (val) {
                                setState(() {
                                  _selectedCompanyId = val;
                                });
                              },
                            ),
                            if (errorMessage != null) ...[
                              const SizedBox(height: RawajSpacing.md),
                              Container(
                                padding:
                                    const EdgeInsets.all(RawajSpacing.sm),
                                decoration: BoxDecoration(
                                  color: RawajColors.dangerSoft,
                                  borderRadius: RawajRadius.circularSm,
                                  border: Border.all(
                                    color: RawajColors.danger.withValues(alpha: 0.4),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.error_outline_rounded,
                                      color: RawajColors.danger,
                                      size: 18,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        errorMessage,
                                        style: const TextStyle(
                                          color: RawajColors.danger,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            const SizedBox(height: RawajSpacing.md),
                            BizTextField(
                              controller: _usernameCtrl,
                              label: strings.usernameLabel,
                              prefixIcon: Icons.person_outline_rounded,
                              textDirection: TextDirection.ltr,
                              validator: (v) =>
                                  (v == null || v.trim().isEmpty) ? '*' : null,
                            ),
                            const SizedBox(height: RawajSpacing.md),
                            BizTextField(
                              controller: _passwordCtrl,
                              label: strings.passwordLabel,
                              prefixIcon: Icons.lock_outline_rounded,
                              obscureText: true,
                              textDirection: TextDirection.ltr,
                              onSubmitted: (_) => _onSignIn(activeCompanyId),
                              validator: (v) =>
                                  (v == null || v.isEmpty) ? '*' : null,
                            ),
                            const SizedBox(height: RawajSpacing.lg),
                            RawajPrimaryButton(
                              label: strings.signInButton,
                              icon: Icons.login_rounded,
                              isLoading: authState.isLoading,
                              isExpanded: true,
                              onPressed: () => _onSignIn(activeCompanyId),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
