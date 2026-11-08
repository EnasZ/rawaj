import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:bizflow/core/error/failures.dart';
import 'package:bizflow/core/localization/app_localizations.dart';
import 'package:bizflow/core/router/route_names.dart';
import 'package:bizflow/core/theme/rawaj_design_system.dart';
import 'package:bizflow/core/widgets/biz_text_field.dart';
import 'package:bizflow/features/company_and_branches/domain/usecases/setup_initial_company_usecase.dart';
import 'package:bizflow/features/company_and_branches/presentation/controllers/company_controller.dart';

/// Initial Company Setup Screen (First-Run Onboarding) styled with RAWAJ Glassmorphism.
/// Creates the Company, Main Branch, Default Warehouse, and Owner account atomically.
class CompanySetupScreen extends ConsumerStatefulWidget {
  const CompanySetupScreen({super.key});

  @override
  ConsumerState<CompanySetupScreen> createState() => _CompanySetupScreenState();
}

class _CompanySetupScreenState extends ConsumerState<CompanySetupScreen> {
  final _formKey = GlobalKey<FormState>();
  final _companyCodeCtrl = TextEditingController(text: 'COMP01');
  final _companyNameArCtrl = TextEditingController();
  final _companyNameEnCtrl = TextEditingController();
  final _taxNumberCtrl = TextEditingController();
  final _currencyCtrl = TextEditingController(text: 'SAR');
  final _branchNameArCtrl = TextEditingController(text: 'الفرع الرئيسي');
  final _invoicePrefixCtrl = TextEditingController(text: 'BR01-');
  final _warehouseNameArCtrl = TextEditingController(text: 'المستودع الرئيسي');
  final _adminUsernameCtrl = TextEditingController();
  final _adminFullNameCtrl = TextEditingController();
  final _adminPasswordCtrl = TextEditingController();

  @override
  void dispose() {
    _companyCodeCtrl.dispose();
    _companyNameArCtrl.dispose();
    _companyNameEnCtrl.dispose();
    _taxNumberCtrl.dispose();
    _currencyCtrl.dispose();
    _branchNameArCtrl.dispose();
    _invoicePrefixCtrl.dispose();
    _warehouseNameArCtrl.dispose();
    _adminUsernameCtrl.dispose();
    _adminFullNameCtrl.dispose();
    _adminPasswordCtrl.dispose();
    super.dispose();
  }

  Future<void> _onSubmit() async {
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    final params = SetupInitialCompanyParams(
      companyCode: _companyCodeCtrl.text,
      companyNameAr: _companyNameArCtrl.text,
      companyNameEn:
          _companyNameEnCtrl.text.isEmpty ? null : _companyNameEnCtrl.text,
      taxNumber: _taxNumberCtrl.text.isEmpty ? null : _taxNumberCtrl.text,
      baseCurrency: _currencyCtrl.text,
      mainBranchNameAr: _branchNameArCtrl.text,
      invoicePrefix: _invoicePrefixCtrl.text,
      mainWarehouseNameAr: _warehouseNameArCtrl.text,
      adminUsername: _adminUsernameCtrl.text,
      adminFullName: _adminFullNameCtrl.text,
      adminPlaintextPassword: _adminPasswordCtrl.text,
    );

    final ok = await ref
        .read(companiesListProvider.notifier)
        .setupInitialCompany(params);

    if (ok && mounted) {
      context.go(RouteNames.login);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = BizStrings.of(context);
    final companiesState = ref.watch(companiesListProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final errorObj = companiesState.error;
    final errorText = errorObj is Failure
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
                  ]
                : [
                    RawajColors.iceWhite,
                    const Color(0xFFE2ECF7),
                  ],
          ),
        ),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(RawajSpacing.lg),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 780),
                child: RawajGlassCard(
                  useBlur: true,
                  borderRadius: RawajRadius.xl,
                  padding: const EdgeInsets.all(RawajSpacing.xl),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const RawajLogo(size: 52, showWordmark: true),
                            const SizedBox(width: RawajSpacing.md),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    strings.setupTitle,
                                    style: Theme.of(context)
                                        .textTheme
                                        .headlineSmall
                                        ?.copyWith(fontWeight: FontWeight.w800),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    strings.setupSubtitle,
                                    style:
                                        Theme.of(context).textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        if (errorText != null) ...[
                          const SizedBox(height: RawajSpacing.md),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(RawajSpacing.md),
                            decoration: BoxDecoration(
                              color: RawajColors.dangerSoft,
                              borderRadius: RawajRadius.circularSm,
                              border: Border.all(color: RawajColors.danger),
                            ),
                            child: Text(
                              errorText,
                              style: const TextStyle(
                                color: RawajColors.danger,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: RawajSpacing.lg),
                        Row(
                          children: [
                            Expanded(
                              child: BizTextField(
                                controller: _companyCodeCtrl,
                                label: strings.companyCodeLabel,
                                prefixIcon: Icons.tag_rounded,
                                textDirection: TextDirection.ltr,
                                validator: (v) =>
                                    (v == null || v.trim().isEmpty) ? '*' : null,
                              ),
                            ),
                            const SizedBox(width: RawajSpacing.md),
                            Expanded(
                              child: BizTextField(
                                controller: _currencyCtrl,
                                label: strings.currencyLabel,
                                prefixIcon: Icons.payments_outlined,
                                textDirection: TextDirection.ltr,
                                validator: (v) =>
                                    (v == null || v.trim().isEmpty) ? '*' : null,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: RawajSpacing.md),
                        BizTextField(
                          controller: _companyNameArCtrl,
                          label: strings.companyNameArLabel,
                          prefixIcon: Icons.business_rounded,
                          validator: (v) =>
                              (v == null || v.trim().isEmpty) ? '*' : null,
                        ),
                        const SizedBox(height: RawajSpacing.md),
                        Row(
                          children: [
                            Expanded(
                              child: BizTextField(
                                controller: _companyNameEnCtrl,
                                label: strings.companyNameEnLabel,
                                textDirection: TextDirection.ltr,
                              ),
                            ),
                            const SizedBox(width: RawajSpacing.md),
                            Expanded(
                              child: BizTextField(
                                controller: _taxNumberCtrl,
                                label: strings.taxNumberLabel,
                                textDirection: TextDirection.ltr,
                              ),
                            ),
                          ],
                        ),
                        const Divider(height: RawajSpacing.xl),
                        Row(
                          children: [
                            Expanded(
                              child: BizTextField(
                                controller: _branchNameArCtrl,
                                label: strings.mainBranchNameLabel,
                                prefixIcon: Icons.storefront_outlined,
                                validator: (v) =>
                                    (v == null || v.trim().isEmpty) ? '*' : null,
                              ),
                            ),
                            const SizedBox(width: RawajSpacing.md),
                            Expanded(
                              child: BizTextField(
                                controller: _invoicePrefixCtrl,
                                label: strings.invoicePrefixLabel,
                                textDirection: TextDirection.ltr,
                                validator: (v) =>
                                    (v == null || v.trim().isEmpty) ? '*' : null,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: RawajSpacing.md),
                        BizTextField(
                          controller: _warehouseNameArCtrl,
                          label: strings.mainWarehouseNameLabel,
                          prefixIcon: Icons.warehouse_outlined,
                          validator: (v) =>
                              (v == null || v.trim().isEmpty) ? '*' : null,
                        ),
                        const Divider(height: RawajSpacing.xl),
                        Row(
                          children: [
                            Expanded(
                              child: BizTextField(
                                controller: _adminFullNameCtrl,
                                label: strings.adminFullNameLabel,
                                prefixIcon: Icons.badge_outlined,
                                validator: (v) =>
                                    (v == null || v.trim().isEmpty) ? '*' : null,
                              ),
                            ),
                            const SizedBox(width: RawajSpacing.md),
                            Expanded(
                              child: BizTextField(
                                controller: _adminUsernameCtrl,
                                label: strings.adminUsernameLabel,
                                prefixIcon: Icons.person_outline_rounded,
                                textDirection: TextDirection.ltr,
                                validator: (v) =>
                                    (v == null || v.trim().length < 3)
                                        ? '*'
                                        : null,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: RawajSpacing.md),
                        BizTextField(
                          controller: _adminPasswordCtrl,
                          label: strings.adminPasswordLabel,
                          prefixIcon: Icons.lock_outline_rounded,
                          obscureText: true,
                          textDirection: TextDirection.ltr,
                          validator: (v) =>
                              (v == null || v.length < 8) ? '*' : null,
                        ),
                        const SizedBox(height: RawajSpacing.lg),
                        RawajPrimaryButton(
                          label: strings.completeSetupButton,
                          icon: Icons.rocket_launch_rounded,
                          isLoading: companiesState.isLoading,
                          isExpanded: true,
                          onPressed: _onSubmit,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
