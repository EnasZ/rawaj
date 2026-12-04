import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/localization/app_localizations.dart';
import 'package:bizflow/core/router/route_names.dart';
import 'package:bizflow/core/services/refresh_connectivity_helper.dart';
import 'package:bizflow/core/theme/design_tokens.dart';
import 'package:bizflow/core/theme/rawaj_design_system.dart';
import 'package:bizflow/core/widgets/biz_button.dart';
import 'package:bizflow/core/widgets/biz_state_views.dart';
import 'package:bizflow/core/widgets/biz_text_field.dart';
import 'package:bizflow/features/auth_and_users/domain/entities/user_entity.dart';
import 'package:bizflow/features/auth_and_users/presentation/controllers/auth_controller.dart';
import 'package:bizflow/features/company_and_branches/domain/entities/company_entity.dart';
import 'package:bizflow/features/company_and_branches/presentation/controllers/company_controller.dart';
import 'package:bizflow/features/company_and_branches/presentation/screens/branches_overview_screen.dart';

final companyAuditLogsProvider =
    FutureProvider.autoDispose<List<AuditLogEntity>>((ref) async {
  final currentUser = ref.watch(authControllerProvider).valueOrNull;
  if (currentUser == null) return const [];
  final repo = ref.watch(companyRepositoryProvider);
  final res = await repo.getAuditLogsByCompany(
    accessContext: currentUser.toAccessContext(),
    companyId: currentUser.companyId,
  );
  return res.fold((_) => const [], (r) => r);
});

/// Sprint 2 Screen: User Management, Permitted Branch Assignment,
/// Active/Disabled States, Role & Granular Permission Management, and Audit Logs.
class UsersAndRolesScreen extends ConsumerStatefulWidget {
  const UsersAndRolesScreen({super.key});

  @override
  ConsumerState<UsersAndRolesScreen> createState() =>
      _UsersAndRolesScreenState();
}

class _UsersAndRolesScreenState extends ConsumerState<UsersAndRolesScreen> {
  String? _statusMessage;

  Future<void> _showCreateUserDialog(
    BuildContext context,
    UserEntity actor,
    List<BranchEntity> branches,
  ) async {
    final strings = BizStrings.of(context);
    final usernameCtrl = TextEditingController();
    final fullNameCtrl = TextEditingController();
    final passwordCtrl = TextEditingController();
    String selectedRoleCode = RoleCodes.cashier;
    final selectedBranchIds = <String>{
      if (branches.isNotEmpty) branches.first.id,
    };

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: Text(strings.addUserButton),
          content: SingleChildScrollView(
            child: SizedBox(
              width: 460,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  BizTextField(
                    controller: fullNameCtrl,
                    label: strings.adminFullNameLabel,
                  ),
                  const SizedBox(height: BizDesignTokens.spaceSm),
                  BizTextField(
                    controller: usernameCtrl,
                    label: strings.usernameLabel,
                    textDirection: TextDirection.ltr,
                  ),
                  const SizedBox(height: BizDesignTokens.spaceSm),
                  BizTextField(
                    controller: passwordCtrl,
                    label: strings.adminPasswordLabel,
                    obscureText: true,
                    textDirection: TextDirection.ltr,
                  ),
                  const SizedBox(height: BizDesignTokens.spaceSm),
                  Text(
                    strings.roleLabel,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: selectedRoleCode,
                    items: [
                      for (final code in RoleCodes.systemRoleCodes)
                        DropdownMenuItem(
                          value: code,
                          child: Text(code, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (val) {
                      if (val != null) {
                        setModalState(() => selectedRoleCode = val);
                      }
                    },
                  ),
                  const SizedBox(height: BizDesignTokens.spaceMd),
                  Text(
                    strings.permittedBranchesLabel,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                  for (final b in branches)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: selectedBranchIds.contains(b.id),
                      title: Text('${b.nameAr} (${b.code})'),
                      onChanged: (checked) {
                        setModalState(() {
                          if (checked == true) {
                            selectedBranchIds.add(b.id);
                          } else {
                            selectedBranchIds.remove(b.id);
                          }
                        });
                      },
                    ),
                ],
              ),
            ),
          ),
          actions: [
            BizButton(
              label: strings.isAr ? 'إلغاء' : 'Cancel',
              variant: BizButtonVariant.secondary,
              onPressed: () => Navigator.of(ctx).pop(),
            ),
            BizButton(
              label: strings.addUserButton,
              onPressed: () async {
                final useCases = ref.read(manageUsersAndRolesUseCasesProvider);
                final res = await useCases.createUser(
                  accessContext: actor.toAccessContext(),
                  companyId: actor.companyId,
                  username: usernameCtrl.text,
                  fullName: fullNameCtrl.text,
                  plaintextPassword: passwordCtrl.text,
                  roleCode: selectedRoleCode,
                  permittedBranchIds: selectedBranchIds.toList(),
                );
                res.fold(
                  (failure) {
                    if (mounted) {
                      setState(() => _statusMessage = failure.messageAr);
                    }
                  },
                  (_) {
                    ref.invalidate(companyUsersListProvider);
                    ref.invalidate(companyAuditLogsProvider);
                    if (mounted) {
                      setState(() => _statusMessage = null);
                    }
                    if (ctx.mounted) {
                      Navigator.of(ctx).pop();
                    }
                  },
                );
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
    final currentUser = ref.watch(authControllerProvider).valueOrNull;
    final usersAsync = ref.watch(companyUsersListProvider);
    final rolesAsync = ref.watch(companyRolesListProvider);
    final branchesAsync = ref.watch(activeCompanyBranchesProvider);
    final auditAsync = ref.watch(companyAuditLogsProvider);

    if (currentUser == null) {
      return const BizLoadingView();
    }

    final accessContext = currentUser.toAccessContext();
    final canManageUsers = accessContext.hasPermission(PermissionKeys.userManage);
    final canManageRoles = accessContext.hasPermission(PermissionKeys.roleManage);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(BizDesignTokens.spaceLg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RawajAppBar(
            title: strings.navUsersAndRoles,
            icon: Icons.admin_panel_settings_rounded,
            module: RawajModule.settings,
            onHomeTap: () => context.go(RouteNames.dashboard),
            onRefreshWithOutcome: () => ref
                .read(refreshConnectivityHelperProvider)
                .runCheckedRefresh(
                  localReload: () async {
                    ref.invalidate(companyUsersListProvider);
                    ref.invalidate(companyRolesListProvider);
                    ref.invalidate(activeCompanyBranchesProvider);
                    ref.invalidate(companyAuditLogsProvider);
                  },
                ),
          ),
          if (_statusMessage != null) ...[
            const SizedBox(height: BizDesignTokens.spaceMd),
            Text(
              _statusMessage!,
              style: const TextStyle(
                color: BizDesignTokens.dangerCrimson,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: BizDesignTokens.spaceLg),
          // 1. Users & Permitted Branches Section
          usersAsync.when(
            loading: () => const BizLoadingView(),
            error: (e, _) => BizErrorView(
              title: strings.usersSectionTitle,
              message: e.toString(),
            ),
            data: (users) {
              final branches = branchesAsync.valueOrNull ?? const [];
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(BizDesignTokens.spaceLg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '${strings.usersSectionTitle} (${users.length})',
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          if (canManageUsers && branches.isNotEmpty)
                            BizButton(
                              label: strings.addUserButton,
                              icon: Icons.person_add_alt_1,
                              onPressed: () => _showCreateUserDialog(
                                context,
                                currentUser,
                                branches,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: BizDesignTokens.spaceMd),
                      for (final u in users)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(u.fullName),
                          subtitle: Text(
                            '${u.roleCode} · Branches: ${u.permittedBranchIds.length} · ${u.isActive ? strings.activeStatusLabel : strings.disabledStatusLabel}',
                          ),
                          trailing: canManageUsers && u.id != currentUser.id
                              ? Switch(
                                  value: u.isActive,
                                  onChanged: (val) async {
                                    final useCases = ref.read(
                                      manageUsersAndRolesUseCasesProvider,
                                    );
                                    final res =
                                        await useCases.setUserActiveStatus(
                                      accessContext: accessContext,
                                      companyId: currentUser.companyId,
                                      targetUserId: u.id,
                                      isActive: val,
                                    );
                                    res.fold(
                                      (f) => setState(
                                        () => _statusMessage = f.messageAr,
                                      ),
                                      (_) {
                                        ref.invalidate(companyUsersListProvider);
                                        ref.invalidate(companyAuditLogsProvider);
                                      },
                                    );
                                  },
                                )
                              : null,
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: BizDesignTokens.spaceLg),
          // 2. Roles & Granular Permissions Section
          rolesAsync.when(
            loading: () => const BizLoadingView(),
            error: (e, _) => BizErrorView(
              title: strings.rolesSectionTitle,
              message: e.toString(),
            ),
            data: (roles) => Card(
              child: Padding(
                padding: const EdgeInsets.all(BizDesignTokens.spaceLg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      strings.rolesSectionTitle,
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: BizDesignTokens.spaceMd),
                    for (final role in roles) ...[
                      Text(
                        '${role.nameAr} (${role.code})',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final permKey in PermissionKeys.allPermissions)
                            FilterChip(
                              label: Text(_permissionLabel(permKey, strings.isAr)),
                              selected: role.permissions.contains(permKey),
                              onSelected: canManageRoles &&
                                      role.code != RoleCodes.owner
                                  ? (selected) async {
                                      final updated = Set<String>.from(
                                        role.permissions,
                                      );
                                      if (selected) {
                                        updated.add(permKey);
                                      } else {
                                        updated.remove(permKey);
                                      }
                                      final useCases = ref.read(
                                        manageUsersAndRolesUseCasesProvider,
                                      );
                                      await useCases.updateRolePermissions(
                                        accessContext: accessContext,
                                        companyId: currentUser.companyId,
                                        roleId: role.id,
                                        allowedPermissions: updated,
                                      );
                                      ref.invalidate(companyRolesListProvider);
                                      ref.invalidate(companyAuditLogsProvider);
                                    }
                                  : null,
                            ),
                        ],
                      ),
                      const Divider(height: BizDesignTokens.spaceLg),
                    ],
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: BizDesignTokens.spaceLg),
          // 3. Administrative Audit Logs Section
          auditAsync.when(
            loading: () => const BizLoadingView(),
            error: (_, __) => const SizedBox.shrink(),
            data: (logs) => Card(
              child: Padding(
                padding: const EdgeInsets.all(BizDesignTokens.spaceLg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${strings.auditLogSectionTitle} (${logs.length})',
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: BizDesignTokens.spaceMd),
                    for (final log in logs.take(15))
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text('${log.actionKey} · ${log.entityType}'),
                        subtitle: Text(log.detailsJson),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _permissionLabel(String permKey, bool isAr) {
    if (!isAr) return permKey;
    return switch (permKey) {
      PermissionKeys.posOperate => 'تشغيل نقطة البيع ($permKey)',
      PermissionKeys.posCreditSale => 'البيع الآجل بالفرع ($permKey)',
      PermissionKeys.posCancelOrReturn => 'مرتجعات وإلغاء الفواتير ($permKey)',
      PermissionKeys.posManualScaleWeight => 'إدخال وزن الميزان يدوياً ($permKey)',
      PermissionKeys.cashOperate => 'الورديات والصندوق والمصروفات ($permKey)',
      PermissionKeys.cashTreasuryManage => 'إدارة الخزينة ومراجعة ملاحظات وفروقات الوردية ($permKey)',
      PermissionKeys.customersOperate => 'العملاء وتحصيل الذمم ($permKey)',
      PermissionKeys.customersManage => 'إدارة العملاء وحدود الائتمان ($permKey)',
      PermissionKeys.purchasesManage => 'المشتريات والموردون ($permKey)',
      PermissionKeys.catalogManage => 'إدارة الأصناف والمنتجات ($permKey)',
      PermissionKeys.inventoryOperate => 'عمليات المخزون ($permKey)',
      PermissionKeys.inventoryAdjust => 'تسويات المخزون المعتمدة ($permKey)',
      PermissionKeys.accountingViewReports => 'عرض التقارير المالية ($permKey)',
      PermissionKeys.branchManage => 'إدارة الفروع ($permKey)',
      PermissionKeys.warehouseManage => 'إدارة المستودعات ($permKey)',
      PermissionKeys.employeesManage => 'إدارة الموظفين ($permKey)',
      PermissionKeys.employeesPayroll => 'الرواتب والسلفيات ($permKey)',
      PermissionKeys.userManage => 'إدارة المستخدمين ($permKey)',
      PermissionKeys.roleManage => 'إدارة الأدوار والصلاحيات ($permKey)',
      _ => permKey,
    };
  }
}
