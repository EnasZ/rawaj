import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/localization/app_localizations.dart';
import 'package:bizflow/core/router/route_names.dart';
import 'package:bizflow/core/services/refresh_connectivity_helper.dart';
import 'package:bizflow/core/theme/rawaj_design_system.dart';
import 'package:bizflow/core/widgets/biz_state_views.dart';
import 'package:bizflow/core/widgets/biz_text_field.dart';
import 'package:bizflow/features/auth_and_users/presentation/controllers/auth_controller.dart';
import 'package:bizflow/features/company_and_branches/domain/entities/company_entity.dart';
import 'package:bizflow/features/company_and_branches/domain/usecases/setup_initial_company_usecase.dart';
import 'package:bizflow/features/company_and_branches/presentation/controllers/company_controller.dart';
import 'package:bizflow/features/settings/presentation/controllers/settings_controller.dart';

final activeCompanyBranchesProvider =
    FutureProvider<List<BranchEntity>>((ref) async {
  final settings = await ref.watch(settingsControllerProvider.future);
  final currentUser = ref.watch(authControllerProvider).valueOrNull;
  ref.watch(companiesListProvider);

  final companyId = currentUser?.companyId ?? settings.activeCompanyId;
  if (companyId == null) {
    return const [];
  }
  final repo = ref.watch(companyRepositoryProvider);
  final result = await repo.getBranchesByCompany(
    companyId,
    accessContext: currentUser?.toAccessContext(),
  );
  return result.fold((l) => throw l, (r) => r);
});

final activeCompanyWarehousesProvider =
    FutureProvider<List<WarehouseEntity>>((ref) async {
  final settings = await ref.watch(settingsControllerProvider.future);
  final currentUser = ref.watch(authControllerProvider).valueOrNull;
  ref.watch(companiesListProvider);

  final companyId = currentUser?.companyId ?? settings.activeCompanyId;
  if (companyId == null) {
    return const [];
  }
  final repo = ref.watch(companyRepositoryProvider);
  final result = await repo.getWarehousesByCompany(
    companyId,
    accessContext: currentUser?.toAccessContext(),
  );
  return result.fold((l) => throw l, (r) => r);
});

/// Redesigned RAWAJ Companies, Branches, and Warehouses Management Screen.
/// Supports:
/// - Companies Overview & Active Company details.
/// - Create Additional Company atomically.
/// - Edit Company profile (Arabic/English name, tax number, currency, negative stock policy).
/// - Create & Edit Branches + active status toggle.
/// - Create & Manage Warehouses per branch.
class BranchesOverviewScreen extends ConsumerStatefulWidget {
  const BranchesOverviewScreen({super.key});

  @override
  ConsumerState<BranchesOverviewScreen> createState() =>
      _BranchesOverviewScreenState();
}

class _BranchesOverviewScreenState
    extends ConsumerState<BranchesOverviewScreen> {
  String? _feedbackError;
  String? _feedbackSuccess;

  Future<void> _showEditCompanyDialog(
    BuildContext context,
    CompanyEntity company,
  ) async {
    final strings = BizStrings.of(context);
    final nameArCtrl = TextEditingController(text: company.nameAr);
    final nameEnCtrl = TextEditingController(text: company.nameEn ?? '');
    final taxCtrl = TextEditingController(text: company.taxNumber ?? '');
    final currencyCtrl = TextEditingController(text: company.baseCurrency);
    bool allowNegative = company.allowNegativeStock;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: Text(strings.editCompanyButton),
          content: SingleChildScrollView(
            child: SizedBox(
              width: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  BizTextField(
                    controller: nameArCtrl,
                    label: strings.companyNameArLabel,
                  ),
                  const SizedBox(height: RawajSpacing.sm),
                  BizTextField(
                    controller: nameEnCtrl,
                    label: strings.companyNameEnLabel,
                    textDirection: TextDirection.ltr,
                  ),
                  const SizedBox(height: RawajSpacing.sm),
                  BizTextField(
                    controller: taxCtrl,
                    label: strings.taxNumberLabel,
                    textDirection: TextDirection.ltr,
                  ),
                  const SizedBox(height: RawajSpacing.sm),
                  BizTextField(
                    controller: currencyCtrl,
                    label: strings.currencyLabel,
                    textDirection: TextDirection.ltr,
                  ),
                  const SizedBox(height: RawajSpacing.sm),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: allowNegative,
                    title: Text(
                      strings.isAr
                          ? 'السماح بالبيع بالسالب عند نفاد المخزون'
                          : 'Allow Negative Stock Sales',
                    ),
                    onChanged: (v) => setModalState(() => allowNegative = v),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            RawajSecondaryButton(
              label: strings.isAr ? 'إلغاء' : 'Cancel',
              onPressed: () => Navigator.of(ctx).pop(),
            ),
            RawajPrimaryButton(
              label: strings.isAr ? 'حفظ التعديلات' : 'Save Changes',
              onPressed: () async {
                final updated = CompanyEntity(
                  id: company.id,
                  code: company.code,
                  nameAr: nameArCtrl.text.trim(),
                  nameEn: nameEnCtrl.text.trim().isEmpty
                      ? null
                      : nameEnCtrl.text.trim(),
                  taxNumber:
                      taxCtrl.text.trim().isEmpty ? null : taxCtrl.text.trim(),
                  baseCurrency: currencyCtrl.text.trim().toUpperCase(),
                  allowNegativeStock: allowNegative,
                  isActive: company.isActive,
                  createdAt: company.createdAt,
                );
                final err = await ref
                    .read(companiesListProvider.notifier)
                    .updateCompany(updated);
                if (mounted) {
                  setState(() {
                    _feedbackError = err;
                    _feedbackSuccess =
                        err == null ? 'تم تحديث بيانات الشركة بنجاح.' : null;
                  });
                }
                if (err == null && ctx.mounted) {
                  Navigator.of(ctx).pop();
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showCreateAdditionalCompanyDialog(BuildContext context) async {
    final strings = BizStrings.of(context);
    final codeCtrl = TextEditingController();
    final nameArCtrl = TextEditingController();
    final taxCtrl = TextEditingController();
    final currencyCtrl = TextEditingController(text: 'SAR');
    final branchNameCtrl = TextEditingController(text: 'الفرع الرئيسي');
    final prefixCtrl = TextEditingController(text: 'BR01-');
    final warehouseNameCtrl = TextEditingController(text: 'المستودع الرئيسي');
    final adminUserCtrl = TextEditingController();
    final adminFullNameCtrl = TextEditingController();
    final adminPassCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(strings.addCompanyButton),
        content: SingleChildScrollView(
          child: SizedBox(
            width: 480,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: BizTextField(
                        controller: codeCtrl,
                        label: strings.companyCodeLabel,
                        textDirection: TextDirection.ltr,
                      ),
                    ),
                    const SizedBox(width: RawajSpacing.sm),
                    Expanded(
                      child: BizTextField(
                        controller: currencyCtrl,
                        label: strings.currencyLabel,
                        textDirection: TextDirection.ltr,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: RawajSpacing.sm),
                BizTextField(
                  controller: nameArCtrl,
                  label: strings.companyNameArLabel,
                ),
                const SizedBox(height: RawajSpacing.sm),
                BizTextField(
                  controller: taxCtrl,
                  label: strings.taxNumberLabel,
                  textDirection: TextDirection.ltr,
                ),
                const Divider(height: RawajSpacing.lg),
                Row(
                  children: [
                    Expanded(
                      child: BizTextField(
                        controller: branchNameCtrl,
                        label: strings.mainBranchNameLabel,
                      ),
                    ),
                    const SizedBox(width: RawajSpacing.sm),
                    Expanded(
                      child: BizTextField(
                        controller: prefixCtrl,
                        label: strings.invoicePrefixLabel,
                        textDirection: TextDirection.ltr,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: RawajSpacing.sm),
                BizTextField(
                  controller: warehouseNameCtrl,
                  label: strings.mainWarehouseNameLabel,
                ),
                const Divider(height: RawajSpacing.lg),
                BizTextField(
                  controller: adminFullNameCtrl,
                  label: strings.adminFullNameLabel,
                ),
                const SizedBox(height: RawajSpacing.sm),
                Row(
                  children: [
                    Expanded(
                      child: BizTextField(
                        controller: adminUserCtrl,
                        label: strings.adminUsernameLabel,
                        textDirection: TextDirection.ltr,
                      ),
                    ),
                    const SizedBox(width: RawajSpacing.sm),
                    Expanded(
                      child: BizTextField(
                        controller: adminPassCtrl,
                        label: strings.adminPasswordLabel,
                        obscureText: true,
                        textDirection: TextDirection.ltr,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        actions: [
          RawajSecondaryButton(
            label: strings.isAr ? 'إلغاء' : 'Cancel',
            onPressed: () => Navigator.of(ctx).pop(),
          ),
          RawajPrimaryButton(
            label: strings.addCompanyButton,
            onPressed: () async {
              final ok = await ref
                  .read(companiesListProvider.notifier)
                  .setupInitialCompany(
                    SetupInitialCompanyParams(
                      companyCode: codeCtrl.text,
                      companyNameAr: nameArCtrl.text,
                      taxNumber:
                          taxCtrl.text.trim().isEmpty ? null : taxCtrl.text,
                      baseCurrency: currencyCtrl.text,
                      mainBranchNameAr: branchNameCtrl.text,
                      invoicePrefix: prefixCtrl.text,
                      mainWarehouseNameAr: warehouseNameCtrl.text,
                      adminUsername: adminUserCtrl.text,
                      adminFullName: adminFullNameCtrl.text,
                      adminPlaintextPassword: adminPassCtrl.text,
                    ),
                  );
              if (ok && ctx.mounted) {
                Navigator.of(ctx).pop();
                if (mounted) {
                  setState(() {
                    _feedbackError = null;
                    _feedbackSuccess = 'تم تأسيس الشركة الجديدة بنجاح.';
                  });
                }
              }
            },
          ),
        ],
      ),
    );
  }

  Future<void> _showCreateOrEditBranchDialog(
    BuildContext context,
    String companyId, {
    BranchEntity? existingBranch,
  }) async {
    final strings = BizStrings.of(context);
    final isEdit = existingBranch != null;
    final codeCtrl = TextEditingController(text: existingBranch?.code ?? '');
    final nameArCtrl =
        TextEditingController(text: existingBranch?.nameAr ?? '');
    final prefixCtrl =
        TextEditingController(text: existingBranch?.invoicePrefix ?? '');
    final phoneCtrl = TextEditingController(text: existingBranch?.phone ?? '');
    final addressCtrl =
        TextEditingController(text: existingBranch?.address ?? '');

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isEdit ? strings.editBranchButton : strings.addBranchButton),
        content: SingleChildScrollView(
          child: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                BizTextField(
                  controller: codeCtrl,
                  label: strings.branchCodeLabel,
                  textDirection: TextDirection.ltr,
                  readOnly: isEdit,
                ),
                const SizedBox(height: RawajSpacing.sm),
                BizTextField(
                  controller: nameArCtrl,
                  label: strings.branchNameArLabel,
                ),
                const SizedBox(height: RawajSpacing.sm),
                BizTextField(
                  controller: prefixCtrl,
                  label: strings.invoicePrefixLabel,
                  textDirection: TextDirection.ltr,
                ),
                const SizedBox(height: RawajSpacing.sm),
                BizTextField(
                  controller: phoneCtrl,
                  label: strings.branchPhoneLabel,
                  textDirection: TextDirection.ltr,
                ),
                const SizedBox(height: RawajSpacing.sm),
                BizTextField(
                  controller: addressCtrl,
                  label: strings.branchAddressLabel,
                ),
              ],
            ),
          ),
        ),
        actions: [
          RawajSecondaryButton(
            label: strings.isAr ? 'إلغاء' : 'Cancel',
            onPressed: () => Navigator.of(ctx).pop(),
          ),
          RawajPrimaryButton(
            label: isEdit
                ? (strings.isAr ? 'حفظ التعديلات' : 'Save Changes')
                : strings.addBranchButton,
            onPressed: () async {
              String? err;
              if (isEdit) {
                err = await ref
                    .read(companiesListProvider.notifier)
                    .updateBranch(
                      BranchEntity(
                        id: existingBranch.id,
                        companyId: existingBranch.companyId,
                        code: existingBranch.code,
                        nameAr: nameArCtrl.text.trim(),
                        nameEn: existingBranch.nameEn,
                        phone: phoneCtrl.text.trim().isEmpty
                            ? null
                            : phoneCtrl.text.trim(),
                        address: addressCtrl.text.trim().isEmpty
                            ? null
                            : addressCtrl.text.trim(),
                        invoicePrefix: prefixCtrl.text.trim().toUpperCase(),
                        isMainBranch: existingBranch.isMainBranch,
                        isActive: existingBranch.isActive,
                      ),
                    );
              } else {
                err = await ref
                    .read(companiesListProvider.notifier)
                    .createBranch(
                      companyId: companyId,
                      code: codeCtrl.text,
                      nameAr: nameArCtrl.text,
                      invoicePrefix: prefixCtrl.text,
                      phone: phoneCtrl.text.isEmpty ? null : phoneCtrl.text,
                      address:
                          addressCtrl.text.isEmpty ? null : addressCtrl.text,
                    );
              }
              if (mounted) {
                setState(() {
                  _feedbackError = err;
                  _feedbackSuccess = err == null
                      ? (isEdit
                          ? 'تم تحديث بيانات الفرع بنجاح.'
                          : 'تم إنشاء الفرع بنجاح.')
                      : null;
                });
              }
              if (err == null && ctx.mounted) {
                Navigator.of(ctx).pop();
              }
            },
          ),
        ],
      ),
    );
  }

  Future<void> _showCreateWarehouseDialog(
    BuildContext context,
    String companyId,
    List<BranchEntity> branches,
  ) async {
    if (branches.isEmpty) return;
    final strings = BizStrings.of(context);
    final codeCtrl = TextEditingController();
    final nameArCtrl = TextEditingController();
    String selectedBranchId = branches.first.id;
    bool isDefaultPos = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: Text(strings.addWarehouseButton),
          content: SingleChildScrollView(
            child: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  RawajDropdown<String>(
                    label: strings.selectBranchLabel,
                    value: selectedBranchId,
                    items: [
                      for (final b in branches)
                        DropdownMenuItem(
                          value: b.id,
                          child: Text('${b.nameAr} (${b.code})'),
                        ),
                    ],
                    onChanged: (val) {
                      if (val != null) {
                        setModalState(() => selectedBranchId = val);
                      }
                    },
                  ),
                  const SizedBox(height: RawajSpacing.sm),
                  BizTextField(
                    controller: codeCtrl,
                    label: strings.warehouseCodeLabel,
                    textDirection: TextDirection.ltr,
                  ),
                  const SizedBox(height: RawajSpacing.sm),
                  BizTextField(
                    controller: nameArCtrl,
                    label: strings.warehouseNameArLabel,
                  ),
                  const SizedBox(height: RawajSpacing.sm),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: isDefaultPos,
                    title: Text(
                      strings.isAr
                          ? 'مخزن افتراضي لنقطة البيع (POS)'
                          : 'Default POS Warehouse',
                    ),
                    onChanged: (v) =>
                        setModalState(() => isDefaultPos = v ?? false),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            RawajSecondaryButton(
              label: strings.isAr ? 'إلغاء' : 'Cancel',
              onPressed: () => Navigator.of(ctx).pop(),
            ),
            RawajPrimaryButton(
              label: strings.addWarehouseButton,
              onPressed: () async {
                final err = await ref
                    .read(companiesListProvider.notifier)
                    .createWarehouse(
                      companyId: companyId,
                      branchId: selectedBranchId,
                      code: codeCtrl.text,
                      nameAr: nameArCtrl.text,
                      isDefaultPosWarehouse: isDefaultPos,
                    );
                if (mounted) {
                  setState(() {
                    _feedbackError = err;
                    _feedbackSuccess =
                        err == null ? 'تم إضافة المخزن بنجاح.' : null;
                  });
                }
                if (err == null && ctx.mounted) {
                  Navigator.of(ctx).pop();
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = BizStrings.of(context);
    final companiesAsync = ref.watch(companiesListProvider);
    final branchesAsync = ref.watch(activeCompanyBranchesProvider);
    final warehousesAsync = ref.watch(activeCompanyWarehousesProvider);
    final currentUser = ref.watch(authControllerProvider).valueOrNull;
    final accessContext = currentUser?.toAccessContext();

    final canManageCompany =
        accessContext?.hasPermission(PermissionKeys.companyManage) ?? false;
    final canManageBranch =
        accessContext?.hasPermission(PermissionKeys.branchManage) ?? false;
    final canManageWarehouse =
        accessContext?.hasPermission(PermissionKeys.warehouseManage) ?? false;

    final workspaceState = ref.watch(companyControllerProvider).valueOrNull;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(RawajSpacing.lg),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              RawajAppBar(
                title: strings.navBranches,
                icon: Icons.apartment_rounded,
                module: RawajModule.branches,
                onHomeTap: () => context.go(RouteNames.dashboard),
                onRefreshWithOutcome: () => ref
                    .read(refreshConnectivityHelperProvider)
                    .runCheckedRefresh(
                      localReload: () async {
                        ref.invalidate(companiesListProvider);
                        ref.invalidate(activeCompanyBranchesProvider);
                        ref.invalidate(activeCompanyWarehousesProvider);
                        ref.invalidate(companyControllerProvider);
                      },
                    ),
                actions: [
                  if (canManageCompany)
                    RawajPrimaryButton(
                      label: strings.addCompanyButton,
                      icon: Icons.domain_add_rounded,
                      onPressed: () =>
                          _showCreateAdditionalCompanyDialog(context),
                    ),
                ],
              ),
              if (_feedbackError != null) ...[
                const SizedBox(height: RawajSpacing.md),
                Container(
                  padding: const EdgeInsets.all(RawajSpacing.md),
                  decoration: BoxDecoration(
                    color: RawajColors.dangerSoft,
                    borderRadius: RawajRadius.circularSm,
                    border: Border.all(color: RawajColors.danger),
                  ),
                  child: Text(
                    _feedbackError!,
                    style: const TextStyle(
                      color: RawajColors.danger,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
              if (_feedbackSuccess != null) ...[
                const SizedBox(height: RawajSpacing.md),
                Container(
                  padding: const EdgeInsets.all(RawajSpacing.md),
                  decoration: BoxDecoration(
                    color: RawajColors.successSoft,
                    borderRadius: RawajRadius.circularSm,
                    border: Border.all(color: RawajColors.success),
                  ),
                  child: Text(
                    _feedbackSuccess!,
                    style: const TextStyle(
                      color: RawajColors.success,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: RawajSpacing.lg),

              // 1. Companies Overview & Active Company Card
              companiesAsync.when(
                loading: () => const BizLoadingView(),
                error: (e, _) => BizErrorView(
                  title: strings.companyDetailsTitle,
                  message: e.toString(),
                ),
                data: (companies) {
                  final active = companies
                          .where((c) => c.id == currentUser?.companyId)
                          .firstOrNull ??
                      companies.firstOrNull;
                  if (active == null) return const SizedBox.shrink();

                  return RawajGlassCard(
                    module: RawajModule.branches,
                    padding: const EdgeInsets.all(RawajSpacing.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                const Icon(
                                  Icons.business_rounded,
                                  color: RawajColors.navy,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  strings.companyDetailsTitle,
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium
                                      ?.copyWith(fontWeight: FontWeight.w800),
                                ),
                              ],
                            ),
                            if (canManageCompany)
                              RawajSecondaryButton(
                                label: strings.editCompanyButton,
                                icon: Icons.edit_outlined,
                                onPressed: () =>
                                    _showEditCompanyDialog(context, active),
                              ),
                          ],
                        ),
                        const SizedBox(height: RawajSpacing.md),
                        Wrap(
                          spacing: RawajSpacing.xl,
                          runSpacing: RawajSpacing.sm,
                          children: [
                            _buildDetailItem(
                              context,
                              label: strings.companyNameArLabel,
                              value: active.nameAr,
                            ),
                            _buildDetailItem(
                              context,
                              label: strings.companyCodeLabel,
                              value: active.code,
                            ),
                            _buildDetailItem(
                              context,
                              label: strings.currencyLabel,
                              value: active.baseCurrency,
                            ),
                            _buildDetailItem(
                              context,
                              label: strings.taxNumberLabel,
                              value: active.taxNumber ?? '—',
                            ),
                            _buildDetailItem(
                              context,
                              label: strings.isAr
                                  ? 'سياسة المخزون السالب'
                                  : 'Negative Stock Policy',
                              value: active.allowNegativeStock
                                  ? (strings.isAr ? 'مسموح' : 'Allowed')
                                  : (strings.isAr ? 'ممنوع' : 'Strict Check'),
                            ),
                          ],
                        ),
                        if (companies.length > 1) ...[
                          const Divider(height: RawajSpacing.xl),
                          Text(
                            strings.isAr
                                ? 'الشركات المسجلة على الجهاز (${companies.length}):'
                                : 'Registered Companies (${companies.length}):',
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: RawajSpacing.xs),
                          Wrap(
                            spacing: RawajSpacing.sm,
                            runSpacing: RawajSpacing.xs,
                            children: [
                              for (final comp in companies)
                                Text(
                                  '${comp.nameAr} (${comp.code}) · ${comp.baseCurrency}',
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodyMedium
                                      ?.copyWith(
                                        fontWeight: comp.id == active.id
                                            ? FontWeight.w800
                                            : FontWeight.w500,
                                        color: comp.id == active.id
                                            ? RawajColors.blue
                                            : null,
                                      ),
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: RawajSpacing.lg),

              // 2. Branches List & Management
              branchesAsync.when(
                loading: () => const BizLoadingView(),
                error: (e, _) => BizErrorView(
                  title: strings.navBranches,
                  message: e.toString(),
                ),
                data: (branches) {
                  final companyId = currentUser?.companyId ??
                      companiesAsync.valueOrNull?.firstOrNull?.id ??
                      '';
                  return RawajGlassCard(
                    module: RawajModule.branches,
                    padding: const EdgeInsets.all(RawajSpacing.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                const Icon(
                                  Icons.groups_rounded,
                                  color: RawajColors.navy,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  strings.isAr
                                      ? 'الفروع المسجلة (${branches.length})'
                                      : 'Branches (${branches.length})',
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium
                                      ?.copyWith(fontWeight: FontWeight.w800),
                                ),
                              ],
                            ),
                            if (canManageBranch && companyId.isNotEmpty)
                              RawajPrimaryButton(
                                label: strings.addBranchButton,
                                icon: Icons.add_rounded,
                                onPressed: () => _showCreateOrEditBranchDialog(
                                  context,
                                  companyId,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: RawajSpacing.md),
                        for (final b in branches)
                          Builder(
                            builder: (context) {
                              final creditCfg = workspaceState
                                      ?.creditSettingsForBranch(b.id) ??
                                  BranchCreditSettingsEntity(
                                    branchId: b.id,
                                    companyId: b.companyId,
                                  );
                              return Container(
                                margin: const EdgeInsets.only(
                                    bottom: RawajSpacing.sm),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: RawajSpacing.md,
                                  vertical: RawajSpacing.sm,
                                ),
                                decoration: BoxDecoration(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .surface
                                      .withValues(alpha: 0.7),
                                  borderRadius: RawajRadius.circularSm,
                                  border: Border.all(
                                    color: Theme.of(context).dividerColor,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.store_mall_directory_outlined,
                                      color: RawajColors.blue,
                                    ),
                                    const SizedBox(width: RawajSpacing.sm),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '${b.nameAr} (${b.code})',
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleSmall
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w800,
                                                ),
                                          ),
                                          Text(
                                            [
                                              'بادئة الفواتير: ${b.invoicePrefix}',
                                              if (b.phone != null &&
                                                  b.phone!.isNotEmpty)
                                                'هاتف: ${b.phone}',
                                              if (b.address != null &&
                                                  b.address!.isNotEmpty)
                                                b.address!,
                                              creditCfg.creditEnabled
                                                  ? 'الآجل: مفعل (${creditCfg.defaultDueDays} يوم)'
                                                  : 'الآجل: معطل',
                                              b.isActive
                                                  ? strings.activeStatusLabel
                                                  : strings.disabledStatusLabel,
                                            ].join(' · '),
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodySmall,
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (canManageBranch) ...[
                                      OutlinedButton.icon(
                                        onPressed: () =>
                                            _showBranchCreditSettingsDialog(
                                          context,
                                          b,
                                          creditCfg,
                                        ),
                                        icon: const Icon(
                                          Icons.credit_score_outlined,
                                          size: 16,
                                        ),
                                        label: const Text('إعدادات الآجل'),
                                      ),
                                      const SizedBox(width: 4),
                                      IconButton(
                                        tooltip: strings.editBranchButton,
                                        onPressed: () =>
                                            _showCreateOrEditBranchDialog(
                                          context,
                                          b.companyId,
                                          existingBranch: b,
                                        ),
                                        icon: const Icon(
                                          Icons.edit_outlined,
                                          size: 19,
                                        ),
                                      ),
                                      if (!b.isMainBranch)
                                        Switch(
                                          value: b.isActive,
                                          onChanged: (val) {
                                            ref
                                                .read(
                                                  companiesListProvider
                                                      .notifier,
                                                )
                                                .toggleBranchStatus(
                                                  companyId: b.companyId,
                                                  branchId: b.id,
                                                  isActive: val,
                                                );
                                          },
                                        ),
                                    ],
                                  ],
                                ),
                              );
                            },
                          ),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: RawajSpacing.lg),

              // 3. Warehouses List & Management
              warehousesAsync.when(
                loading: () => const BizLoadingView(),
                error: (e, _) => BizErrorView(
                  title: strings.navBranches,
                  message: e.toString(),
                ),
                data: (warehouses) {
                  final branches = branchesAsync.valueOrNull ?? const [];
                  final companyId = currentUser?.companyId ??
                      companiesAsync.valueOrNull?.firstOrNull?.id ??
                      '';
                  return RawajGlassCard(
                    module: RawajModule.warehouses,
                    padding: const EdgeInsets.all(RawajSpacing.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                const Icon(
                                  Icons.warehouse_rounded,
                                  color: RawajColors.navy,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  strings.isAr
                                      ? 'المخازن المرتبطة بالفروع (${warehouses.length})'
                                      : 'Warehouses (${warehouses.length})',
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium
                                      ?.copyWith(fontWeight: FontWeight.w800),
                                ),
                              ],
                            ),
                            if (canManageWarehouse &&
                                companyId.isNotEmpty &&
                                branches.isNotEmpty)
                              RawajPrimaryButton(
                                label: strings.addWarehouseButton,
                                icon: Icons.add_rounded,
                                onPressed: () => _showCreateWarehouseDialog(
                                  context,
                                  companyId,
                                  branches,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: RawajSpacing.md),
                        for (final w in warehouses)
                          Container(
                            margin:
                                const EdgeInsets.only(bottom: RawajSpacing.sm),
                            padding: const EdgeInsets.symmetric(
                              horizontal: RawajSpacing.md,
                              vertical: RawajSpacing.sm,
                            ),
                            decoration: BoxDecoration(
                              color: Theme.of(context)
                                  .colorScheme
                                  .surface
                                  .withValues(alpha: 0.7),
                              borderRadius: RawajRadius.circularSm,
                              border: Border.all(
                                color: Theme.of(context).dividerColor,
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.inventory_2_outlined,
                                  color: RawajColors.cyan,
                                ),
                                const SizedBox(width: RawajSpacing.sm),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${w.nameAr} (${w.code})',
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleSmall
                                            ?.copyWith(
                                              fontWeight: FontWeight.w800,
                                            ),
                                      ),
                                      Text(
                                        [
                                          branches
                                                  .where(
                                                    (b) => b.id == w.branchId,
                                                  )
                                                  .firstOrNull
                                                  ?.nameAr ??
                                              w.branchId,
                                          if (w.isDefaultPosWarehouse)
                                            strings.isAr
                                                ? 'مخزن نقطة البيع الافتراضي'
                                                : 'Default POS Warehouse',
                                          w.isActive
                                              ? strings.activeStatusLabel
                                              : strings.disabledStatusLabel,
                                        ].join(' · '),
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall,
                                      ),
                                    ],
                                  ),
                                ),
                                if (canManageWarehouse)
                                  Switch(
                                    value: w.isActive,
                                    onChanged: (val) {
                                      ref
                                          .read(companiesListProvider.notifier)
                                          .toggleWarehouseStatus(
                                            companyId: w.companyId,
                                            branchId: w.branchId,
                                            warehouseId: w.id,
                                            isActive: val,
                                          );
                                    },
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDetailItem(
    BuildContext context, {
    required String label,
    required String value,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
        ),
      ],
    );
  }

  Future<void> _showBranchCreditSettingsDialog(
    BuildContext context,
    BranchEntity branch,
    BranchCreditSettingsEntity currentSettings,
  ) async {
    bool creditEnabled = currentSettings.creditEnabled;
    bool requireApproval = currentSettings.requireManagerApprovalOverLimit;
    final dueDaysCtrl = TextEditingController(
      text: '${currentSettings.defaultDueDays}',
    );

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('إعدادات البيع الآجل للفرع: ${branch.nameAr}'),
          content: SizedBox(
            width: 430,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: creditEnabled,
                  title: const Text('تفعيل البيع الآجل في هذا الفرع'),
                  subtitle: const Text(
                    'عند التعطيل يتم منع المبيعات الآجلة داخل الفرع من شاشة POS وفي قاعدة البيانات.',
                  ),
                  onChanged: (v) => setDialogState(() => creditEnabled = v),
                ),
                const SizedBox(height: 8),
                BizTextField(
                  controller: dueDaysCtrl,
                  label: 'مدة الاستحقاق الافتراضية (بالأيام)',
                  keyboardType: TextInputType.number,
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: requireApproval,
                  title: const Text('تشديد الرقابة عند تجاوز الحد الائتماني'),
                  onChanged: (v) => setDialogState(() => requireApproval = v),
                ),
              ],
            ),
          ),
          actions: [
            RawajSecondaryButton(
              label: 'إلغاء',
              onPressed: () => Navigator.of(ctx).pop(),
            ),
            RawajPrimaryButton(
              label: 'حفظ إعدادات الآجل',
              onPressed: () async {
                final dueDays = int.tryParse(dueDaysCtrl.text.trim()) ?? 30;
                final updated = BranchCreditSettingsEntity(
                  branchId: branch.id,
                  companyId: branch.companyId,
                  creditEnabled: creditEnabled,
                  defaultDueDays: dueDays < 0 ? 0 : dueDays,
                  requireManagerApprovalOverLimit: requireApproval,
                  updatedAt: DateTime.now().millisecondsSinceEpoch,
                );
                final err = await ref
                    .read(companiesListProvider.notifier)
                    .updateBranchCreditSettings(updated);
                if (mounted) {
                  setState(() {
                    _feedbackError = err;
                    _feedbackSuccess = err == null
                        ? 'تم تحديث إعدادات البيع الآجل لفرع "${branch.nameAr}" بنجاح.'
                        : null;
                  });
                }
                if (err == null && ctx.mounted) {
                  Navigator.of(ctx).pop();
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}
