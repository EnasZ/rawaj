import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/localization/app_localizations.dart';
import 'package:bizflow/core/router/route_names.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/core/services/refresh_connectivity_helper.dart';
import 'package:bizflow/core/theme/rawaj_design_system.dart';
import 'package:bizflow/core/widgets/biz_state_views.dart';
import 'package:bizflow/features/auth_and_users/presentation/controllers/auth_controller.dart';
import 'package:bizflow/features/reports_and_dashboard/domain/entities/report_entities.dart';
import 'package:bizflow/features/reports_and_dashboard/domain/services/i_report_export_service.dart';
import 'package:bizflow/features/reports_and_dashboard/presentation/controllers/reports_controller.dart';

/// Official رَواج | RAWAJ Home Dashboard (`/dashboard`) matching the reference visual design:
/// - Top glass header with authenticated user, role, live date/time, and active company/branch.
/// - 8 permission-aware module launcher cards (المخازن، المبيعات، الحسابات، التقارير، الفروع، الشركات، المحلات، المطاعم والكافيهات).
/// - Bottom performance strip with real Monthly Performance Chart, Total Sales KPI, Total Profits KPI, and Operational Alerts.
class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  String _fmtMoney(int minor, String currency) {
    return ReportExportServiceImpl.formatMinorCurrency(minor, currency);
  }

  String _roleLabelAr(String roleCode, bool isAr) {
    return switch (roleCode) {
      RoleCodes.owner => isAr ? 'مدير النظام / المالك' : 'System Owner',
      RoleCodes.manager => isAr ? 'مدير الفرع' : 'Branch Manager',
      RoleCodes.cashier => isAr ? 'أمين صندوق (كاشير)' : 'Cashier',
      RoleCodes.warehouseKeeper => isAr ? 'أمين مخزن' : 'Warehouse Keeper',
      RoleCodes.accountant => isAr ? 'محاسب مالي' : 'Accountant',
      _ => roleCode,
    };
  }

  String _formatLiveDate(DateTime now, bool isAr) {
    if (!isAr) {
      return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    }
    const weekdaysAr = [
      'الإثنين',
      'الثلاثاء',
      'الأربعاء',
      'الخميس',
      'الجمعة',
      'السبت',
      'الأحد',
    ];
    const monthsAr = [
      'يناير',
      'فبراير',
      'مارس',
      'أبريل',
      'مايو',
      'يونيو',
      'يوليو',
      'أغسطس',
      'سبتمبر',
      'أكتوبر',
      'نوفمبر',
      'ديسمبر',
    ];
    final dayName = weekdaysAr[(now.weekday - 1).clamp(0, 6)];
    final monthName = monthsAr[(now.month - 1).clamp(0, 11)];
    final isAm = now.hour < 12;
    final hour12 = now.hour % 12 == 0 ? 12 : now.hour % 12;
    final minStr = now.minute.toString().padLeft(2, '0');
    return '$dayName، ${now.day} $monthName ${now.year}  |  $hour12:$minStr ${isAm ? 'ص' : 'م'}';
  }

  List<({String title, String subtitle, IconData icon, String route, RawajModule module})>
      _primaryEightModules(AccessContext? ctx, BizStrings strings) {
    final isAr = strings.isAr;
    final all = <({
      String title,
      String subtitle,
      IconData icon,
      String route,
      RawajModule module,
      String? requiredPerm,
    })>[
      (
        title: isAr ? 'المخازن' : 'Warehouses',
        subtitle: isAr ? 'الأرصدة والجرد والتحويلات' : 'Balances & Transfers',
        icon: Icons.warehouse_rounded,
        route: RouteNames.inventory,
        module: RawajModule.warehouses,
        requiredPerm: PermissionKeys.inventoryOperate,
      ),
      (
        title: isAr ? 'المبيعات' : 'Sales & POS',
        subtitle: isAr ? 'نقطة البيع والفواتير' : 'POS & Invoices',
        icon: Icons.shopping_cart_rounded,
        route: RouteNames.pos,
        module: RawajModule.sales,
        requiredPerm: PermissionKeys.posOperate,
      ),
      (
        title: isAr ? 'الحسابات' : 'Accounting',
        subtitle: isAr ? 'الخزينة والورديات والمصروفات' : 'Cash & Shifts',
        icon: Icons.calculate_rounded,
        route: RouteNames.cashShifts,
        module: RawajModule.finance,
        requiredPerm: PermissionKeys.cashOperate,
      ),
      (
        title: isAr ? 'التقارير' : 'Reports',
        subtitle: isAr ? 'تحليلات الأداء والأرباح' : 'Analytics & Profits',
        icon: Icons.trending_up_rounded,
        route: RouteNames.reports,
        module: RawajModule.reports,
        requiredPerm: PermissionKeys.accountingViewReports,
      ),
      (
        title: isAr ? 'الفروع' : 'Branches',
        subtitle: isAr ? 'إدارة الفروع والمواقع' : 'Branch Locations',
        icon: Icons.groups_rounded,
        route: RouteNames.branches,
        module: RawajModule.branches,
        requiredPerm: PermissionKeys.branchManage,
      ),
      (
        title: isAr ? 'الشركات' : 'Companies',
        subtitle: isAr ? 'الهيكل المؤسسي والضريبي' : 'Corporate Profile',
        icon: Icons.apartment_rounded,
        route: RouteNames.branches,
        module: RawajModule.settings,
        requiredPerm: PermissionKeys.companyManage,
      ),
      (
        title: isAr ? 'المحلات' : 'Shops & Catalog',
        subtitle: isAr ? 'الأصناف والباركود والوحدات' : 'Products & Barcodes',
        icon: Icons.storefront_rounded,
        route: RouteNames.catalog,
        module: RawajModule.inventory,
        requiredPerm: PermissionKeys.catalogManage,
      ),
      (
        title: isAr ? 'المطاعم والكافيهات' : 'Restaurants & Cafes',
        subtitle: isAr ? 'الطاولات والطلبات والمطبخ' : 'Tables, Orders & KDS',
        icon: Icons.restaurant_rounded,
        route: RouteNames.restaurant,
        module: RawajModule.restaurant,
        requiredPerm: PermissionKeys.restaurantOperate,
      ),
    ];

    return [
      for (final m in all)
        if (ctx == null ||
            ctx.isOwner ||
            m.requiredPerm == null ||
            ctx.hasPermission(m.requiredPerm!))
          (
            title: m.title,
            subtitle: m.subtitle,
            icon: m.icon,
            route: m.route,
            module: m.module,
          ),
    ];
  }

  List<({String title, IconData icon, String route})> _secondaryModules(
    AccessContext? ctx,
    BizStrings strings,
  ) {
    final isAr = strings.isAr;
    final all = <({
      String title,
      IconData icon,
      String route,
      String? requiredPerm,
    })>[
      (
        title: isAr ? 'العملاء والبيع الآجل' : 'Customers & Credit',
        icon: Icons.people_alt_rounded,
        route: RouteNames.customers,
        requiredPerm: PermissionKeys.customersOperate,
      ),
      (
        title: isAr ? 'الموظفون والرواتب' : 'Employees & Payroll',
        icon: Icons.badge_rounded,
        route: RouteNames.employees,
        requiredPerm: PermissionKeys.employeesManage,
      ),
      (
        title: isAr ? 'المشتريات والموردون' : 'Purchases & Suppliers',
        icon: Icons.local_shipping_rounded,
        route: RouteNames.purchases,
        requiredPerm: PermissionKeys.purchasesManage,
      ),
      (
        title: isAr ? 'المستخدمون والصلاحيات' : 'Users & Roles',
        icon: Icons.admin_panel_settings_rounded,
        route: RouteNames.usersAndRoles,
        requiredPerm: PermissionKeys.userManage,
      ),
      (
        title: isAr ? 'النسخ الاحتياطي والمزامنة' : 'Backup & Sync',
        icon: Icons.cloud_sync_rounded,
        route: RouteNames.backupAndSync,
        requiredPerm: PermissionKeys.backupManage,
      ),
      (
        title: isAr ? 'الإعدادات' : 'Settings',
        icon: Icons.settings_rounded,
        route: RouteNames.settings,
        requiredPerm: null,
      ),
    ];

    return [
      for (final m in all)
        if (ctx == null ||
            ctx.isOwner ||
            m.requiredPerm == null ||
            ctx.hasPermission(m.requiredPerm!))
          (title: m.title, icon: m.icon, route: m.route),
    ];
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = BizStrings.of(context);
    final isAr = strings.isAr;
    final user = ref.watch(authControllerProvider).valueOrNull;
    final accessContext = user?.toAccessContext();
    final reportsAsync = ref.watch(reportsDashboardControllerProvider);

    final primaryModules = _primaryEightModules(accessContext, strings);
    final secondaryModules = _secondaryModules(accessContext, strings);
    final nowFormatted = _formatLiveDate(DateTime.now(), isAr);

    return reportsAsync.when(
      loading: () => const BizLoadingView(),
      error: (err, _) => BizErrorView(
        title: strings.navDashboard,
        message: err.toString(),
        onRetry: () => ref.invalidate(reportsDashboardControllerProvider),
      ),
      data: (dashboardState) {
        final bundle = dashboardState.reportBundle;
        final currency = dashboardState.currencyCode.isEmpty
            ? 'ر.س'
            : dashboardState.currencyCode;
        final netSalesMinor =
            bundle?.estimatedProfitReport.netSalesRevenueInclTaxMinor ?? 0;
        final netProfitMinor =
            bundle?.estimatedProfitReport.estimatedOperatingProfitMinor ?? 0;
        final netPurchasesMinor =
            bundle?.purchasesReport.netPurchasesInclTaxMinor ?? 0;
        final purchasesInvoicesCount =
            bundle?.purchasesReport.receivedPurchaseInvoicesCount ?? 0;
        final productsCount =
            bundle?.inventoryStockReport.totalSkuVariantsTracked ?? 0;
        final customersCount =
            bundle?.customersReport.totalActiveCustomersCount ?? 0;
        final openShiftsCount = bundle?.shiftsReport.openShiftsCount ?? 0;
        final expectedCashMinor =
            bundle?.shiftsReport.totalExpectedCashMinor ?? 0;
        final invoicesCount = bundle?.dailySales.fold<int>(
              0,
              (sum, b) => sum + b.salesInvoicesCount,
            ) ??
            0;
        final lowStockCount =
            bundle?.inventoryStockReport.lowStockItems.length ?? 0;
        final selectedBranchId = dashboardState.filter.branchId;
        final activeBranchName = selectedBranchId != null
            ? (dashboardState.branches
                    .where((b) => b.id == selectedBranchId)
                    .map((b) => b.nameAr)
                    .firstOrNull ??
                (isAr ? 'كل الفروع' : 'All Branches'))
            : (dashboardState.branches.isNotEmpty
                ? dashboardState.branches.first.nameAr
                : (isAr ? 'الفرع الرئيسي' : 'Main Branch'));

        return SingleChildScrollView(
          padding: const EdgeInsets.all(RawajSpacing.lg),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1320),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 1. Top RAWAJ Glass Header with Company, Branch Selector & Real Refresh
                  RawajGlassHeader(
                    roleLabel: _roleLabelAr(user?.roleCode ?? '', isAr),
                    companyName: dashboardState.companyNameAr,
                    branchName: activeBranchName,
                    formattedDateTime: nowFormatted,
                    onHomeTap: () => context.go(RouteNames.dashboard),
                    trailingAction: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        RawajRefreshButton(
                          compact: true,
                          tooltip: isAr ? 'تحديث لوحة التحكم' : 'Refresh Dashboard',
                          onRefreshWithOutcome: () => ref
                              .read(refreshConnectivityHelperProvider)
                              .runCheckedRefresh(
                                localReload: () => ref
                                    .read(reportsDashboardControllerProvider.notifier)
                                    .refreshReports(),
                              ),
                        ),
                        const SizedBox(width: 8),
                        PopupMenuButton<String?>(
                          tooltip: isAr
                              ? 'تحديد الشركة والفرع'
                              : 'Select Company & Branch',
                          onSelected: (branchId) {
                            if (branchId == '__MANAGE_COMPANIES__') {
                              context.go(RouteNames.branches);
                            } else {
                              if (branchId != null) {
                                ref
                                    .read(authControllerProvider.notifier)
                                    .switchActiveBranch(branchId);
                              }
                              ref
                                  .read(reportsDashboardControllerProvider.notifier)
                                  .setBranchFilter(branchId);
                            }
                          },
                          itemBuilder: (ctx) => [
                            PopupMenuItem<String?>(
                              value: null,
                              child: Row(
                                children: [
                                  const Icon(Icons.layers_rounded, size: 18),
                                  const SizedBox(width: 8),
                                  Text(
                                    isAr
                                        ? 'كل الفروع (${dashboardState.companyNameAr})'
                                        : 'All Branches (${dashboardState.companyNameAr})',
                                  ),
                                ],
                              ),
                            ),
                            for (final b in dashboardState.branches)
                              PopupMenuItem<String?>(
                                value: b.id,
                                child: Row(
                                  children: [
                                    const Icon(Icons.store_rounded, size: 18),
                                    const SizedBox(width: 8),
                                    Text(b.nameAr),
                                  ],
                                ),
                              ),
                            const PopupMenuDivider(),
                            PopupMenuItem<String?>(
                              value: '__MANAGE_COMPANIES__',
                              child: Row(
                                children: [
                                  const Icon(Icons.apartment_rounded, size: 18),
                                  const SizedBox(width: 8),
                                  Text(
                                    isAr
                                        ? 'إدارة الشركات والفروع...'
                                        : 'Manage Companies & Branches...',
                                  ),
                                ],
                              ),
                            ),
                          ],
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: RawajColors.blue.withValues(alpha: 0.12),
                              borderRadius: RawajRadius.circularSm,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.apartment_rounded,
                                  size: 16,
                                  color: RawajColors.blue,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  activeBranchName,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                const Icon(Icons.arrow_drop_down_rounded, size: 18),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    onLogoutTap: () {
                      ref.read(authControllerProvider.notifier).logout();
                      context.go(RouteNames.login);
                    },
                  ),
                  const SizedBox(height: RawajSpacing.lg),

                  // 2. Main 8-Module Launcher Grid + Side Operational Status Panel
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final isDesktop = constraints.maxWidth >= 920;
                      final crossAxisCount = constraints.maxWidth >= 820
                          ? 4
                          : (constraints.maxWidth >= 420 ? 2 : 1);

                      final grid = GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: crossAxisCount,
                          mainAxisSpacing: RawajSpacing.md,
                          crossAxisSpacing: RawajSpacing.md,
                          mainAxisExtent: 148,
                        ),
                        itemCount: primaryModules.length,
                        itemBuilder: (context, index) {
                          final item = primaryModules[index];
                          return RawajDashboardCard(
                            title: item.title,
                            subtitle: item.subtitle,
                            icon: item.icon,
                            module: item.module,
                            onTap: () => context.go(item.route),
                          );
                        },
                      );

                      if (!isDesktop) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            grid,
                            const SizedBox(height: RawajSpacing.md),
                            _buildSmartManagementSideBanner(
                              context,
                              isAr: isAr,
                              currency: currency,
                              lowStockCount: lowStockCount,
                              invoicesCount: invoicesCount,
                              openShiftsCount: openShiftsCount,
                              expectedCashMinor: expectedCashMinor,
                              productsCount: productsCount,
                              customersCount: customersCount,
                            ),
                          ],
                        );
                      }

                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 4, child: grid),
                          const SizedBox(width: RawajSpacing.md),
                          Expanded(
                            flex: 1,
                            child: _buildSmartManagementSideBanner(
                              context,
                              isAr: isAr,
                              currency: currency,
                              lowStockCount: lowStockCount,
                              invoicesCount: invoicesCount,
                              openShiftsCount: openShiftsCount,
                              expectedCashMinor: expectedCashMinor,
                              productsCount: productsCount,
                              customersCount: customersCount,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: RawajSpacing.md),

                  // Secondary Quick-Access Strip for remaining ERP modules
                  if (secondaryModules.isNotEmpty) ...[
                    Wrap(
                      spacing: RawajSpacing.sm,
                      runSpacing: RawajSpacing.xs,
                      children: [
                        for (final sec in secondaryModules)
                          RawajCategoryPill(
                            label: sec.title,
                            icon: sec.icon,
                            isSelected: false,
                            onTap: () => context.go(sec.route),
                          ),
                      ],
                    ),
                    const SizedBox(height: RawajSpacing.md),
                  ],

                  // 3. Bottom Analytics & Real-Data KPI Strip (Monthly Chart + Total Sales + Total Profits + Purchases Summary)
                  _buildAnalyticsAndKpiStrip(
                    context,
                    isAr: isAr,
                    currency: currency,
                    netSalesMinor: netSalesMinor,
                    netProfitMinor: netProfitMinor,
                    netPurchasesMinor: netPurchasesMinor,
                    purchasesInvoicesCount: purchasesInvoicesCount,
                    productsCount: productsCount,
                    customersCount: customersCount,
                    invoicesCount: invoicesCount,
                    lowStockCount: lowStockCount,
                    bundle: bundle,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildSmartManagementSideBanner(
    BuildContext context, {
    required bool isAr,
    required String currency,
    required int lowStockCount,
    required int invoicesCount,
    required int openShiftsCount,
    required int expectedCashMinor,
    required int productsCount,
    required int customersCount,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return RawajGlassCard(
      borderRadius: RawajRadius.lg,
      tintColor: isDark
          ? RawajColors.navy.withValues(alpha: 0.72)
          : RawajColors.navy.withValues(alpha: 0.90),
      padding: const EdgeInsets.all(RawajSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          const RawajLogo(size: 46, showWordmark: false),
          const SizedBox(height: RawajSpacing.md),
          Text(
            isAr
                ? 'إدارة أذكى ..\nلنجاح أكبر ..'
                : 'Smarter Control..\nGreater Growth..',
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w900,
              color: Colors.white,
              height: 1.35,
            ),
          ),
          const SizedBox(height: RawajSpacing.xs),
          Text(
            isAr
                ? 'كل أعمالك في مكان واحد: مخازن، مبيعات، مطاعم، وحسابات مترابطة لحظياً.'
                : 'All your operations connected in one unified local-first workspace.',
            style: TextStyle(
              fontSize: 12,
              color: Colors.white.withValues(alpha: 0.85),
              height: 1.4,
            ),
          ),
          const SizedBox(height: RawajSpacing.md),
          Container(
            padding: const EdgeInsets.all(RawajSpacing.sm),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.12),
              borderRadius: RawajRadius.circularSm,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isAr
                      ? 'المنتجات: $productsCount  |  العملاء: $customersCount'
                      : 'Products: $productsCount  |  Customers: $customersCount',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  isAr
                      ? 'حالة الوردية: ${openShiftsCount > 0 ? 'مفتوحة ($openShiftsCount)' : 'مغلقة'}'
                      : 'Shift Status: ${openShiftsCount > 0 ? 'Open ($openShiftsCount)' : 'Closed'}',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: openShiftsCount > 0
                        ? const Color(0xFF6EE7B7)
                        : Colors.white,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  isAr
                      ? 'رصيد الخزينة المتوقع: ${_fmtMoney(expectedCashMinor, currency)}'
                      : 'Expected Cashbox: ${_fmtMoney(expectedCashMinor, currency)}',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  isAr
                      ? 'تنبيهات نقص المخزون: $lowStockCount'
                      : 'Low Stock Alerts: $lowStockCount',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: lowStockCount > 0
                        ? const Color(0xFFFCD34D)
                        : Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAnalyticsAndKpiStrip(
    BuildContext context, {
    required bool isAr,
    required String currency,
    required int netSalesMinor,
    required int netProfitMinor,
    required int netPurchasesMinor,
    required int purchasesInvoicesCount,
    required int productsCount,
    required int customersCount,
    required int invoicesCount,
    required int lowStockCount,
    required ComprehensiveBusinessReportBundle? bundle,
  }) {
    final chartPoints = _extractPerformanceSeries(bundle);

    return RawajGlassCard(
      module: RawajModule.reports,
      borderRadius: RawajRadius.lg,
      padding: const EdgeInsets.all(RawajSpacing.lg),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 1020;

          final chartSection = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  Text(
                    isAr
                        ? 'أداء الأعمال هذا الشهر'
                        : 'Monthly Business Performance',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                  ),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                    ),
                    onPressed: () => context.go(RouteNames.reports),
                    icon: const Icon(Icons.open_in_new_rounded, size: 15),
                    label: Text(isAr ? 'التقارير التفصيلية' : 'Full Reports'),
                  ),
                ],
              ),
              const SizedBox(height: RawajSpacing.sm),
              SizedBox(
                height: 110,
                width: double.infinity,
                child: CustomPaint(
                  painter: _PerformanceChartPainter(
                    points: chartPoints,
                    lineColor: RawajColors.blue,
                    fillColor: RawajColors.cyan.withValues(alpha: 0.18),
                  ),
                ),
              ),
            ],
          );

          final salesKpi = _buildKpiMetricColumn(
            context,
            title: isAr ? 'إجمالي المبيعات' : 'Total Net Sales',
            formattedValue: _fmtMoney(netSalesMinor, currency),
            subtitle: isAr
                ? '$invoicesCount فاتورة مبيعات'
                : '$invoicesCount sales invoices',
            icon: Icons.shopping_bag_outlined,
            accentColor: RawajColors.blue,
          );

          final profitKpi = _buildKpiMetricColumn(
            context,
            title: isAr ? 'إجمالي الأرباح' : 'Estimated Net Profit',
            formattedValue: _fmtMoney(netProfitMinor, currency),
            subtitle: isAr
                ? 'صافي الربح بعد التكلفة والمصروفات'
                : 'Net profit after WAC COGS & expenses',
            icon: Icons.insights_rounded,
            accentColor:
                netProfitMinor >= 0 ? RawajColors.success : RawajColors.danger,
          );

          final purchasesKpi = _buildKpiMetricColumn(
            context,
            title: isAr ? 'ملخص المشتريات' : 'Purchases Summary',
            formattedValue: _fmtMoney(netPurchasesMinor, currency),
            subtitle: isAr
                ? '$purchasesInvoicesCount فاتورة توريد  •  $productsCount صنف  •  $customersCount عميل'
                : '$purchasesInvoicesCount purchase bills  •  $productsCount SKUs  •  $customersCount customers',
            icon: Icons.local_shipping_outlined,
            accentColor: RawajColors.cyan,
          );

          if (!isWide) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                chartSection,
                const Divider(height: RawajSpacing.xl),
                Row(
                  children: [
                    Expanded(child: salesKpi),
                    const SizedBox(width: RawajSpacing.md),
                    Expanded(child: profitKpi),
                  ],
                ),
                const SizedBox(height: RawajSpacing.md),
                purchasesKpi,
              ],
            );
          }

          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(flex: 4, child: chartSection),
                const VerticalDivider(width: RawajSpacing.xl, thickness: 1),
                Expanded(flex: 3, child: salesKpi),
                const VerticalDivider(width: RawajSpacing.xl, thickness: 1),
                Expanded(flex: 3, child: profitKpi),
                const VerticalDivider(width: RawajSpacing.xl, thickness: 1),
                Expanded(flex: 3, child: purchasesKpi),
              ],
            ),
          );
        },
      ),
    );
  }

  List<double> _extractPerformanceSeries(
    ComprehensiveBusinessReportBundle? bundle,
  ) {
    final topItems = bundle?.bestSellingProducts ?? const [];
    if (topItems.isEmpty) {
      return const [0, 0, 0, 0, 0, 0];
    }
    return topItems
        .take(8)
        .map((item) => item.netRevenueInclTaxMinor / 100.0)
        .toList();
  }

  Widget _buildKpiMetricColumn(
    BuildContext context, {
    required String title,
    required String formattedValue,
    required String subtitle,
    required IconData icon,
    required Color accentColor,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Icon(icon, color: accentColor, size: 24),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                formattedValue,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: RawajTypography.tabularNumber(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          subtitle,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: accentColor,
                fontWeight: FontWeight.w700,
              ),
        ),
      ],
    );
  }
}


class _PerformanceChartPainter extends CustomPainter {
  final List<double> points;
  final Color lineColor;
  final Color fillColor;

  const _PerformanceChartPainter({
    required this.points,
    required this.lineColor,
    required this.fillColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = lineColor.withValues(alpha: 0.12)
      ..strokeWidth = 1;

    for (int i = 1; i <= 3; i++) {
      final y = size.height * (i / 4);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    if (points.isEmpty) return;

    final maxVal = points.reduce((a, b) => a > b ? a : b);
    final effectiveMax = maxVal <= 0 ? 1.0 : maxVal * 1.15;

    final coords = <Offset>[];
    final count = points.length;
    for (int i = 0; i < count; i++) {
      final x = count == 1 ? size.width / 2 : (i / (count - 1)) * size.width;
      final normalized = (points[i] / effectiveMax).clamp(0.0, 1.0);
      final y = size.height - (normalized * (size.height - 16)) - 8;
      coords.add(Offset(x, y));
    }

    final linePath = Path()..moveTo(coords.first.dx, coords.first.dy);
    for (int i = 1; i < coords.length; i++) {
      linePath.lineTo(coords[i].dx, coords[i].dy);
    }

    final fillPath = Path.from(linePath)
      ..lineTo(coords.last.dx, size.height)
      ..lineTo(coords.first.dx, size.height)
      ..close();

    canvas.drawPath(fillPath, Paint()..color = fillColor);
    canvas.drawPath(
      linePath,
      Paint()
        ..color = lineColor
        ..strokeWidth = 2.6
        ..style = PaintingStyle.stroke,
    );

    final dotPaint = Paint()..color = lineColor;
    final centerPaint = Paint()..color = Colors.white;
    for (final pt in coords) {
      canvas.drawCircle(pt, 4.5, dotPaint);
      canvas.drawCircle(pt, 2.2, centerPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _PerformanceChartPainter oldDelegate) =>
      oldDelegate.points != points;
}
