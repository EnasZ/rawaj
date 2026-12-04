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
  bool _isLinkingBranches = false;

  Future<void> _handleLinkAllBranchesWithMain(String companyId) async {
    if (_isLinkingBranches || companyId.isEmpty) return;
    setState(() {
      _isLinkingBranches = true;
      _feedbackError = null;
      _feedbackSuccess = null;
    });
    final res = await ref
        .read(companiesListProvider.notifier)
        .linkAllBranchesWithMain(companyId: companyId);

    ref.invalidate(activeCompanyBranchesProvider);
    ref.invalidate(activeCompanyWarehousesProvider);
    ref.invalidate(companyControllerProvider);

    if (!mounted) return;
    setState(() {
      _isLinkingBranches = false;
      if (res.error != null) {
        _feedbackError = res.error;
      } else if (res.summary != null) {
        final s = res.summary!;
        _feedbackSuccess =
            'تم ربط ${s.linkedBranchesCount} فروع بالفرع الرئيسي (${s.mainBranchNameAr}) بنجاح: '
            'تم إنشاء ${s.createdWarehousesCount} مستودع افتراضي، '
            'ومزامنة ${s.linkedSuppliersCount} ربط موردين، '
            'وتفعيل رؤية الفروع المتبادلة لـ ${s.assignedStaffCount} مستخدم.';
      }
    });
  }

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
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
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
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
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
    List<BranchEntity> existingBranches = const [],
  }) async {
    final strings = BizStrings.of(context);
    final isEdit = existingBranch != null;
    final mainBranch = existingBranches
            .where((b) => b.isMainBranch)
            .firstOrNull ??
        existingBranches.firstOrNull;

    var nextIdx = existingBranches.length + 1;
    final existingCodes = existingBranches.map((b) => b.code.toUpperCase()).toSet();
    final existingPrefixes =
        existingBranches.map((b) => b.invoicePrefix.toUpperCase()).toSet();
    String suggestedCode = 'BR-${nextIdx.toString().padLeft(2, '0')}';
    String suggestedPrefix = 'B$nextIdx-';
    while (existingCodes.contains(suggestedCode) ||
        existingPrefixes.contains(suggestedPrefix)) {
      nextIdx++;
      suggestedCode = 'BR-${nextIdx.toString().padLeft(2, '0')}';
      suggestedPrefix = 'B$nextIdx-';
    }

    final codeCtrl = TextEditingController(
      text: existingBranch?.code ?? suggestedCode,
    );
    final nameArCtrl =
        TextEditingController(text: existingBranch?.nameAr ?? '');
    final prefixCtrl = TextEditingController(
      text: existingBranch?.invoicePrefix ?? suggestedPrefix,
    );
    final phoneCtrl = TextEditingController(text: existingBranch?.phone ?? '');
    final addressCtrl =
        TextEditingController(text: existingBranch?.address ?? '');

    bool createDefaultWarehouse = true;
    bool linkWithMainBranch = true;
    bool shareBranchVisibilityWithStaff = true;
    bool switchToCreatedBranch = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: Text(
            isEdit ? strings.editBranchButton : 'إضافة فرع جديد وربطه بالرئيسي',
          ),
          content: SingleChildScrollView(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!isEdit && mainBranch != null) ...[
                    Container(
                      padding: const EdgeInsets.all(RawajSpacing.sm),
                      decoration: BoxDecoration(
                        color: RawajColors.blueSoft,
                        borderRadius: RawajRadius.circularSm,
                        border: Border.all(
                          color: RawajColors.blue.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.hub_rounded,
                            color: RawajColors.blue,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'سيتم ربط الفرع الجديد تلقائياً بالفرع الرئيسي (${mainBranch.nameAr}) لتبادل الأرصدة والتحويلات.',
                              style: Theme.of(ctx)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: RawajSpacing.sm),
                  ],
                  BizTextField(
                    controller: nameArCtrl,
                    label: strings.branchNameArLabel,
                    hint: isEdit ? null : 'مثال: فرع المعادي / فرع التجمع',
                  ),
                  const SizedBox(height: RawajSpacing.sm),
                  Row(
                    children: [
                      Expanded(
                        child: BizTextField(
                          controller: codeCtrl,
                          label: strings.branchCodeLabel,
                          textDirection: TextDirection.ltr,
                          readOnly: isEdit,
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
                    controller: phoneCtrl,
                    label: strings.branchPhoneLabel,
                    textDirection: TextDirection.ltr,
                  ),
                  const SizedBox(height: RawajSpacing.sm),
                  BizTextField(
                    controller: addressCtrl,
                    label: strings.branchAddressLabel,
                  ),
                  if (!isEdit) ...[
                    const Divider(height: RawajSpacing.lg),
                    SwitchListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: createDefaultWarehouse,
                      title: const Text('إنشاء مستودع افتراضي للفرع تلقائياً'),
                      subtitle: const Text(
                        'يسمح بالبيع من POS والتحويل المخزني بين الفروع فوراً.',
                      ),
                      onChanged: (v) =>
                          setModalState(() => createDefaultWarehouse = v),
                    ),
                    SwitchListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: linkWithMainBranch,
                      title: const Text('ربط بالفرع الرئيسي (الموردون والآجل)'),
                      subtitle: const Text(
                        'يرث إعدادات البيع الآجل والموردين من الفرع الرئيسي تلقائياً.',
                      ),
                      onChanged: (v) =>
                          setModalState(() => linkWithMainBranch = v),
                    ),
                    SwitchListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: shareBranchVisibilityWithStaff,
                      title: const Text('جعل الفروع تشوف بعضها فوراً'),
                      subtitle: const Text(
                        'إتاحة الرؤية المتبادلة للفروع والمخازن لجميع الموظفين النشطين.',
                      ),
                      onChanged: (v) => setModalState(
                        () => shareBranchVisibilityWithStaff = v,
                      ),
                    ),
                    SwitchListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: switchToCreatedBranch,
                      title: const Text('التبديل للعمل على هذا الفرع فوراً'),
                      onChanged: (v) =>
                          setModalState(() => switchToCreatedBranch = v),
                    ),
                  ],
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
                  : 'حفظ وربط الفرع',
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
                        createDefaultWarehouse: createDefaultWarehouse,
                        linkWithMainBranch: linkWithMainBranch,
                        shareBranchVisibilityWithStaff:
                            shareBranchVisibilityWithStaff,
                        switchToCreatedBranch: switchToCreatedBranch,
                      );
                }
                ref.invalidate(activeCompanyBranchesProvider);
                ref.invalidate(activeCompanyWarehousesProvider);
                ref.invalidate(companyControllerProvider);
                if (mounted) {
                  setState(() {
                    _feedbackError = err;
                    _feedbackSuccess = err == null
                        ? (isEdit
                            ? 'تم تحديث بيانات الفرع بنجاح.'
                            : 'تم إنشاء الفرع وربطه بالفرع الرئيسي وتفعيل الرؤية المتبادلة بنجاح.')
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
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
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
                        Wrap(
                          spacing: RawajSpacing.sm,
                          runSpacing: RawajSpacing.sm,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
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

              // 2. Branches Network, Quick Linking & Branches List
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
                  final warehouses = warehousesAsync.valueOrNull ?? const [];
                  final mainBranch =
                      branches.where((b) => b.isMainBranch).firstOrNull ??
                          branches.firstOrNull;
                  final activeBranchId = currentUser?.defaultBranchId ??
                      ref.watch(settingsControllerProvider).valueOrNull?.activeBranchId ??
                      mainBranch?.id;
                  final activeBranch = branches
                      .where((b) => b.id == activeBranchId)
                      .firstOrNull;

                  return RawajGlassCard(
                    module: RawajModule.branches,
                    padding: const EdgeInsets.all(RawajSpacing.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          spacing: RawajSpacing.sm,
                          runSpacing: RawajSpacing.sm,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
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
                              Wrap(
                                spacing: RawajSpacing.sm,
                                runSpacing: RawajSpacing.xs,
                                children: [
                                  RawajSecondaryButton(
                                    label: 'ربط الفروع ببعضها الآن',
                                    icon: Icons.hub_rounded,
                                    isLoading: _isLinkingBranches,
                                    onPressed: () =>
                                        _handleLinkAllBranchesWithMain(
                                      companyId,
                                    ),
                                  ),
                                  RawajPrimaryButton(
                                    label: 'إضافة فرع وربطه بالرئيسي',
                                    icon: Icons.add_business_rounded,
                                    onPressed: () =>
                                        _showCreateOrEditBranchDialog(
                                      context,
                                      companyId,
                                      existingBranches: branches,
                                    ),
                                  ),
                                ],
                              ),
                          ],
                        ),
                        const SizedBox(height: RawajSpacing.md),
                        // Branch-to-Main Visual Network Strip
                        Container(
                          padding: const EdgeInsets.all(RawajSpacing.md),
                          decoration: BoxDecoration(
                            color: RawajColors.blueSoft.withValues(alpha: 0.65),
                            borderRadius: RawajRadius.circularSm,
                            border: Border.all(
                              color: RawajColors.blue.withValues(alpha: 0.25),
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.account_tree_rounded,
                                color: RawajColors.blue,
                                size: 22,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'الفرع الرئيسي: ${mainBranch?.nameAr ?? '—'}  •  '
                                  'الفرع النشط حالياً: ${activeBranch?.nameAr ?? '—'}  •  '
                                  'جميع الفروع ترى بعضها في المخازن والتحويلات والمبيعات',
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(
                                        fontWeight: FontWeight.w700,
                                        color: RawajColors.navy,
                                      ),
                                ),
                              ),
                            ],
                          ),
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
                              final isCurrentActive = b.id == activeBranchId;
                              final whCountForBranch = warehouses
                                  .where((w) => w.branchId == b.id && w.isActive)
                                  .length;

                              return Container(
                                margin: const EdgeInsets.only(
                                    bottom: RawajSpacing.sm),
                                padding: const EdgeInsets.all(RawajSpacing.md),
                                decoration: BoxDecoration(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .surface
                                      .withValues(alpha: 0.78),
                                  borderRadius: RawajRadius.circularSm,
                                  border: Border.all(
                                    color: isCurrentActive
                                        ? RawajColors.blue
                                        : Theme.of(context).dividerColor,
                                    width: isCurrentActive ? 1.6 : 1,
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Wrap(
                                      spacing: RawajSpacing.sm,
                                      runSpacing: RawajSpacing.xs,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        Icon(
                                          b.isMainBranch
                                              ? Icons.star_rounded
                                              : Icons
                                                  .store_mall_directory_outlined,
                                          color: b.isMainBranch
                                              ? RawajColors.warning
                                              : RawajColors.blue,
                                        ),
                                        Text(
                                          '${b.nameAr} (${b.code})',
                                          style: Theme.of(context)
                                              .textTheme
                                              .titleSmall
                                              ?.copyWith(
                                                fontWeight: FontWeight.w800,
                                              ),
                                        ),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: b.isMainBranch
                                                ? RawajColors.warningSoft
                                                : RawajColors.blueSoft,
                                            borderRadius:
                                                RawajRadius.circularSm,
                                          ),
                                          child: Text(
                                            b.isMainBranch
                                                ? 'الفرع الرئيسي'
                                                : 'مرتبط بالرئيسي${mainBranch != null ? ': ${mainBranch.nameAr}' : ''}',
                                            style: const TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                              color: RawajColors.navy,
                                            ),
                                          ),
                                        ),
                                        if (isCurrentActive)
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 3,
                                            ),
                                            decoration: BoxDecoration(
                                              color: RawajColors.successSoft,
                                              borderRadius:
                                                  RawajRadius.circularSm,
                                            ),
                                            child: const Text(
                                              'الفرع النشط الآن',
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w800,
                                                color: RawajColors.success,
                                              ),
                                            ),
                                          ),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Theme.of(context)
                                                .colorScheme
                                                .surfaceContainerHighest,
                                            borderRadius:
                                                RawajRadius.circularSm,
                                          ),
                                          child: Text(
                                            'المستودعات: $whCountForBranch',
                                            style: const TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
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
                                      style:
                                          Theme.of(context).textTheme.bodySmall,
                                    ),
                                    const SizedBox(height: RawajSpacing.sm),
                                    Wrap(
                                      spacing: RawajSpacing.xs,
                                      runSpacing: RawajSpacing.xs,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        if (!isCurrentActive && b.isActive)
                                          OutlinedButton.icon(
                                            onPressed: () async {
                                              await ref
                                                  .read(authControllerProvider
                                                      .notifier)
                                                  .switchActiveBranch(b.id);
                                              if (!mounted) return;
                                              setState(() {
                                                _feedbackError = null;
                                                _feedbackSuccess =
                                                    'تم التبديل للعمل على "${b.nameAr}" الآن.';
                                              });
                                            },
                                            icon: const Icon(
                                              Icons.login_rounded,
                                              size: 16,
                                            ),
                                            label:
                                                const Text('العمل على هذا الفرع'),
                                          ),
                                        OutlinedButton.icon(
                                          onPressed: () =>
                                              context.go(RouteNames.inventory),
                                          icon: const Icon(
                                            Icons.swap_horiz_rounded,
                                            size: 16,
                                          ),
                                          label: const Text('تحويل مخزون'),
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
                                          IconButton(
                                            tooltip: strings.editBranchButton,
                                            onPressed: () =>
                                                _showCreateOrEditBranchDialog(
                                              context,
                                              b.companyId,
                                              existingBranch: b,
                                              existingBranches: branches,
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
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          spacing: RawajSpacing.sm,
                          runSpacing: RawajSpacing.sm,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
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
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 430),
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
