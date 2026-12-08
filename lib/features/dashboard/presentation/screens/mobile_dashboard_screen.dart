import 'package:drift/drift.dart' show Variable;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/database/database_provider.dart';
import 'package:bizflow/core/localization/app_localizations.dart';
import 'package:bizflow/core/router/route_names.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/core/theme/rawaj_design_system.dart';
import 'package:bizflow/core/widgets/biz_state_views.dart';
import 'package:bizflow/features/auth_and_users/presentation/controllers/auth_controller.dart';
import 'package:bizflow/features/company_and_branches/presentation/controllers/company_controller.dart';

/// Compact KPI snapshot for the mobile dashboard. Kept as plain integers so the
/// widget layer never has to reason about formatting or scaling.
class MobileDashboardSnapshot {
  final int todaySalesMinor;
  final int todayInvoicesCount;
  final int todayProfitMinor;
  final int lowStockCount;
  final int pendingMenuOrders;
  final List<({String name, int quantityScaled, int reorderLevelScaled})>
      lowStockItems;

  const MobileDashboardSnapshot({
    this.todaySalesMinor = 0,
    this.todayInvoicesCount = 0,
    this.todayProfitMinor = 0,
    this.lowStockCount = 0,
    this.pendingMenuOrders = 0,
    this.lowStockItems = const [],
  });
}

final mobileDashboardProvider =
    FutureProvider<MobileDashboardSnapshot>((ref) async {
  final db = ref.watch(appDatabaseProvider);
  final workspace = await ref.watch(companyControllerProvider.future);
  final user = ref.watch(authControllerProvider).valueOrNull;
  final company = workspace.activeCompany;
  if (company == null || user == null) return const MobileDashboardSnapshot();
  final branchId =
      user.defaultBranchId ?? workspace.branches.firstOrNull?.id ?? '';

  final now = DateTime.now();
  final startOfDay =
      DateTime(now.year, now.month, now.day).millisecondsSinceEpoch;

  final salesRows = await db.customSelect(
    '''
    SELECT COUNT(*) AS invoice_count,
           COALESCE(SUM(total_amount_minor), 0) AS total_minor,
           COALESCE(SUM(gross_profit_minor), 0) AS profit_minor
    FROM sales_invoices
    WHERE company_id = ? AND invoice_date >= ? AND status != 'VOIDED'
      ${branchId.isEmpty ? '' : 'AND branch_id = ?'};
    ''',
    variables: [
      Variable.withString(company.id),
      Variable.withInt(startOfDay),
      if (branchId.isNotEmpty) Variable.withString(branchId),
    ],
  ).get();

  final lowStockRows = await db.customSelect(
    '''
    SELECT p.name_ar, sb.quantity_on_hand_scaled, p.reorder_level_scaled
    FROM stock_balances sb
    INNER JOIN products p ON p.company_id = sb.company_id AND p.id = sb.product_id
    WHERE sb.company_id = ?
      ${branchId.isEmpty ? '' : 'AND sb.branch_id = ?'}
      AND p.is_active = 1
      AND p.reorder_level_scaled > 0
      AND sb.quantity_on_hand_scaled <= p.reorder_level_scaled
    ORDER BY (sb.quantity_on_hand_scaled - p.reorder_level_scaled) ASC
    LIMIT 5;
    ''',
    variables: [
      Variable.withString(company.id),
      if (branchId.isNotEmpty) Variable.withString(branchId),
    ],
  ).get();

  final menuRows = await db.customSelect(
    '''
    SELECT COUNT(*) AS c FROM emenus_orders
    WHERE company_id = ? AND deleted_at IS NULL
      AND status IN ('NEW','ACCEPTED','PREPARING','READY')
      ${branchId.isEmpty ? '' : 'AND branch_id = ?'};
    ''',
    variables: [
      Variable.withString(company.id),
      if (branchId.isNotEmpty) Variable.withString(branchId),
    ],
  ).get();

  final sales = salesRows.isEmpty ? null : salesRows.first;
  return MobileDashboardSnapshot(
    todaySalesMinor: sales?.read<int>('total_minor') ?? 0,
    todayInvoicesCount: sales?.read<int>('invoice_count') ?? 0,
    todayProfitMinor: sales?.read<int>('profit_minor') ?? 0,
    lowStockCount: lowStockRows.length,
    pendingMenuOrders: menuRows.isEmpty ? 0 : menuRows.first.read<int>('c'),
    lowStockItems: [
      for (final row in lowStockRows)
        (
          name: row.read<String>('name_ar'),
          quantityScaled: row.read<int>('quantity_on_hand_scaled'),
          reorderLevelScaled: row.read<int>('reorder_level_scaled'),
        ),
    ],
  );
});

/// داشبورد الموبايل — a purpose-built phone layout.
///
/// The desktop dashboard is a wide grid that the shell used to shrink with a
/// FittedBox, which pushed text and touch targets below readable sizes. This
/// screen reflows instead: two KPI tiles per row, large 56dp touch targets for
/// the quick actions, and one scrolling column.
class MobileDashboardScreen extends ConsumerWidget {
  const MobileDashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = BizStrings.of(context);
    final isAr = strings.isAr;
    final snapshot = ref.watch(mobileDashboardProvider);
    final workspace = ref.watch(companyControllerProvider).valueOrNull;
    final user = ref.watch(authControllerProvider).valueOrNull;
    final currency = workspace?.activeCompany?.baseCurrency ?? 'SAR';
    final branchName = workspace?.branches
            .where((b) => b.id == user?.defaultBranchId)
            .firstOrNull
            ?.nameAr ??
        workspace?.branches.firstOrNull?.nameAr ??
        '';

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async => ref.invalidate(mobileDashboardProvider),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              RawajSpacing.md,
              RawajSpacing.md,
              RawajSpacing.md,
              96,
            ),
            children: [
              _GreetingHeader(
                isAr: isAr,
                userName: user?.fullName ?? '',
                companyName: workspace?.activeCompany?.nameAr ?? '',
                branchName: branchName,
              ),
              const SizedBox(height: RawajSpacing.md),
              snapshot.when(
                loading: () => const Padding(
                  padding: EdgeInsets.symmetric(vertical: RawajSpacing.xl),
                  child: BizLoadingView(),
                ),
                error: (err, _) => BizErrorView(
                  message: isAr
                      ? 'تعذر تحميل أرقام اليوم.'
                      : 'Could not load today numbers.',
                  onRetry: () => ref.invalidate(mobileDashboardProvider),
                ),
                data: (data) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _KpiGrid(
                      isAr: isAr,
                      currency: currency,
                      data: data,
                    ),
                    const SizedBox(height: RawajSpacing.md),
                    _QuickActions(
                      isAr: isAr,
                      accessContext: user?.toAccessContext(),
                      pendingMenuOrders: data.pendingMenuOrders,
                    ),
                    const SizedBox(height: RawajSpacing.md),
                    if (data.lowStockItems.isNotEmpty)
                      _AlertsCard(isAr: isAr, items: data.lowStockItems),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GreetingHeader extends StatelessWidget {
  final bool isAr;
  final String userName;
  final String companyName;
  final String branchName;

  const _GreetingHeader({
    required this.isAr,
    required this.userName,
    required this.companyName,
    required this.branchName,
  });

  @override
  Widget build(BuildContext context) {
    final hour = DateTime.now().hour;
    final greeting = isAr
        ? (hour < 12
            ? 'صباح الخير'
            : hour < 18
                ? 'مساء الخير'
                : 'مساء الخير')
        : (hour < 12 ? 'Good morning' : 'Good evening');
    return RawajGlassCard(
      child: Row(
        children: [
          const RawajLogo(size: 40),
          const SizedBox(width: RawajSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$greeting${userName.isEmpty ? '' : '، $userName'}',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  [companyName, branchName].where((e) => e.isNotEmpty).join(' • '),
                  style: const TextStyle(fontSize: 12),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _KpiGrid extends StatelessWidget {
  final bool isAr;
  final String currency;
  final MobileDashboardSnapshot data;

  const _KpiGrid({
    required this.isAr,
    required this.currency,
    required this.data,
  });

  @override
  Widget build(BuildContext context) {
    final tiles = <Widget>[
      _KpiTile(
        title: isAr ? 'مبيعات اليوم' : "Today's sales",
        value: '${(data.todaySalesMinor / 100).toStringAsFixed(2)} $currency',
        icon: Icons.payments_rounded,
        color: RawajColors.success,
      ),
      _KpiTile(
        title: isAr ? 'عدد الفواتير' : 'Invoices',
        value: '${data.todayInvoicesCount}',
        icon: Icons.receipt_rounded,
        color: RawajColors.blue,
      ),
      _KpiTile(
        title: isAr ? 'ربح اليوم' : "Today's profit",
        value: '${(data.todayProfitMinor / 100).toStringAsFixed(2)} $currency',
        icon: Icons.trending_up_rounded,
        color: RawajColors.cyan,
      ),
      _KpiTile(
        title: isAr ? 'أصناف تحت حد الطلب' : 'Below reorder level',
        value: '${data.lowStockCount}',
        icon: Icons.inventory_2_rounded,
        color: data.lowStockCount > 0
            ? RawajColors.warning
            : RawajColors.success,
      ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = (constraints.maxWidth - RawajSpacing.sm) / 2;
        return Wrap(
          spacing: RawajSpacing.sm,
          runSpacing: RawajSpacing.sm,
          children: [
            for (final tile in tiles) SizedBox(width: width, child: tile),
          ],
        );
      },
    );
  }
}

class _KpiTile extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final Color color;

  const _KpiTile({
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return RawajGlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(fontSize: 11.5),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: RawajSpacing.xs),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickActions extends StatelessWidget {
  final bool isAr;
  final AccessContext? accessContext;
  final int pendingMenuOrders;

  const _QuickActions({
    required this.isAr,
    required this.accessContext,
    required this.pendingMenuOrders,
  });

  bool _can(String permission) {
    final ctx = accessContext;
    if (ctx == null) return false;
    return ctx.isOwner || ctx.hasPermission(permission);
  }

  @override
  Widget build(BuildContext context) {
    final actions = <({String label, IconData icon, String route, String perm})>[
      (
        label: isAr ? 'بيع جديد' : 'New sale',
        icon: Icons.point_of_sale_rounded,
        route: RouteNames.pos,
        perm: PermissionKeys.posOperate,
      ),
      (
        label: isAr ? 'المخزون' : 'Inventory',
        icon: Icons.warehouse_rounded,
        route: RouteNames.inventory,
        perm: PermissionKeys.inventoryOperate,
      ),
      (
        label: isAr ? 'التحميص' : 'Roasting',
        icon: Icons.local_fire_department_rounded,
        route: RouteNames.roasting,
        perm: PermissionKeys.roastingOperate,
      ),
      (
        label: isAr ? 'طلبات المنيو' : 'Menu orders',
        icon: Icons.receipt_long_rounded,
        route: RouteNames.emenusOrders,
        perm: PermissionKeys.emenuOrdersOperate,
      ),
      (
        label: isAr ? 'التقارير' : 'Reports',
        icon: Icons.insights_rounded,
        route: RouteNames.reports,
        perm: PermissionKeys.accountingViewReports,
      ),
      (
        label: isAr ? 'الورديات' : 'Shifts',
        icon: Icons.calculate_rounded,
        route: RouteNames.cashShifts,
        perm: PermissionKeys.cashOperate,
      ),
    ].where((a) => _can(a.perm)).toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = (constraints.maxWidth - RawajSpacing.sm * 2) / 3;
        return Wrap(
          spacing: RawajSpacing.sm,
          runSpacing: RawajSpacing.sm,
          children: [
            for (final action in actions)
              SizedBox(
                width: width,
                child: InkWell(
                  borderRadius: BorderRadius.circular(RawajRadius.md),
                  onTap: () => context.go(action.route),
                  child: RawajGlassCard(
                    padding: const EdgeInsets.symmetric(
                      vertical: RawajSpacing.sm,
                      horizontal: RawajSpacing.xs,
                    ),
                    child: Column(
                      children: [
                        Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Icon(action.icon, size: 26, color: RawajColors.blue),
                            if (action.route == RouteNames.emenusOrders &&
                                pendingMenuOrders > 0)
                              Positioned(
                                right: -8,
                                top: -6,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: RawajColors.danger,
                                    borderRadius: BorderRadius.circular(
                                      RawajRadius.pill,
                                    ),
                                  ),
                                  child: Text(
                                    '$pendingMenuOrders',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          action.label,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 11.5),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _AlertsCard extends StatelessWidget {
  final bool isAr;
  final List<({String name, int quantityScaled, int reorderLevelScaled})> items;

  const _AlertsCard({required this.isAr, required this.items});

  @override
  Widget build(BuildContext context) {
    return RawajGlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.warning_amber_rounded,
                size: 18,
                color: RawajColors.warning,
              ),
              const SizedBox(width: 6),
              Text(
                isAr ? 'محتاجة طلب' : 'Needs reordering',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: RawajSpacing.xs),
          for (final item in items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      item.name,
                      style: const TextStyle(fontSize: 12.5),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(
                    '${(item.quantityScaled / AppConstants.quantityScaleFactor).toStringAsFixed(2)}'
                    ' / ${(item.reorderLevelScaled / AppConstants.quantityScaleFactor).toStringAsFixed(2)}',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
