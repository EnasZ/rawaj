import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:rawaj/core/config/app_constants.dart';
import 'package:rawaj/core/localization/app_localizations.dart';
import 'package:rawaj/core/router/route_names.dart';
import 'package:rawaj/core/security/permission_guard.dart';
import 'package:rawaj/core/theme/rawaj_design_system.dart';

/// Responsive & Permission-Aware Navigation Shell for رَواج | RAWAJ:
/// - Windows Desktop (>= 1100px): Collapsible RawajSidebar (expanded by default, user-collapsible).
/// - Android Tablet (680px - 1099px): Compact RawajSidebar rail.
/// - Android Phone (< 680px): 4-Icon Floating Bottom Dock (RawajFloatingDock) with zero overflow (Fixes DEF-06 & SEC-02).
class BizNavigationShell extends StatefulWidget {
  final Widget child;
  final String currentLocation;
  final String companyName;
  final String branchName;
  final String currentUsername;
  final AccessContext? accessContext;
  final VoidCallback onLogout;

  const BizNavigationShell({
    super.key,
    required this.child,
    required this.currentLocation,
    required this.companyName,
    this.branchName = '',
    this.currentUsername = '',
    this.accessContext,
    required this.onLogout,
  });

  @override
  State<BizNavigationShell> createState() => _BizNavigationShellState();
}

class _BizNavigationShellState extends State<BizNavigationShell> {
  bool _isSidebarCollapsed = false;

  List<({
    String route,
    IconData icon,
    IconData selectedIcon,
    String label,
  })> _visibleDestinations(BizStrings strings) {
    final ctx = widget.accessContext;
    bool can(String perm) =>
        ctx == null || ctx.isOwner || ctx.hasPermission(perm);

    return [
      (
        route: RouteNames.dashboard,
        icon: Icons.home_outlined,
        selectedIcon: Icons.home_rounded,
        label: strings.navDashboard,
      ),
      if (can(PermissionKeys.posOperate))
        (
          route: RouteNames.pos,
          icon: Icons.shopping_cart_outlined,
          selectedIcon: Icons.shopping_cart_rounded,
          label: strings.navPos,
        ),
      if (can(PermissionKeys.inventoryOperate))
        (
          route: RouteNames.inventory,
          icon: Icons.warehouse_outlined,
          selectedIcon: Icons.warehouse_rounded,
          label: strings.navInventory,
        ),
      if (can(PermissionKeys.catalogManage))
        (
          route: RouteNames.catalog,
          icon: Icons.storefront_outlined,
          selectedIcon: Icons.storefront_rounded,
          label: strings.navCatalog,
        ),
      if (can(PermissionKeys.restaurantOperate))
        (
          route: RouteNames.restaurant,
          icon: Icons.restaurant_outlined,
          selectedIcon: Icons.restaurant_rounded,
          label: strings.navRestaurant,
        ),
      if (can(PermissionKeys.restaurantManageRecipes))
        (
          route: RouteNames.recipes,
          icon: Icons.menu_book_outlined,
          selectedIcon: Icons.menu_book_rounded,
          label: strings.isAr ? 'التوليفات' : 'Recipes',
        ),
      if (can(PermissionKeys.purchasesManage))
        (
          route: RouteNames.purchases,
          icon: Icons.local_shipping_outlined,
          selectedIcon: Icons.local_shipping_rounded,
          label: strings.navPurchases,
        ),
      if (can(PermissionKeys.cashOperate))
        (
          route: RouteNames.cashShifts,
          icon: Icons.calculate_outlined,
          selectedIcon: Icons.calculate_rounded,
          label: strings.navCashShifts,
        ),
      if (can(PermissionKeys.customersOperate) ||
          can(PermissionKeys.customersManage))
        (
          route: RouteNames.customers,
          icon: Icons.people_alt_outlined,
          selectedIcon: Icons.people_alt_rounded,
          label: strings.isAr ? 'العملاء والآجل' : 'Customers & Credit',
        ),
      if (can(PermissionKeys.employeesManage) ||
          can(PermissionKeys.employeesPayroll))
        (
          route: RouteNames.employees,
          icon: Icons.badge_outlined,
          selectedIcon: Icons.badge_rounded,
          label: strings.isAr ? 'الموظفون والرواتب' : 'Employees & HR',
        ),
      if (can(PermissionKeys.posOperate))
        (
          route: RouteNames.delivery,
          icon: Icons.local_shipping_outlined,
          selectedIcon: Icons.local_shipping_rounded,
          label: strings.isAr ? 'مندوبو التوصيل' : 'Delivery Reps',
        ),
      if (can(PermissionKeys.posOperate))
        (
          route: RouteNames.deliveryOrders,
          icon: Icons.inventory_2_outlined,
          selectedIcon: Icons.inventory_2_rounded,
          label: strings.isAr ? 'طلبات التوصيل' : 'Delivery Orders',
        ),
      if (can(PermissionKeys.roastingOperate))
        (
          route: RouteNames.roasting,
          icon: Icons.local_fire_department_outlined,
          selectedIcon: Icons.local_fire_department_rounded,
          label: strings.isAr ? 'التحميص' : 'Roasting',
        ),
      if (can(PermissionKeys.emenuOrdersOperate) ||
          can(PermissionKeys.emenuManage))
        (
          route: RouteNames.emenus,
          icon: Icons.qr_code_2_outlined,
          selectedIcon: Icons.qr_code_2_rounded,
          label: strings.isAr ? 'المنيو الإلكتروني' : 'Electronic Menu',
        ),
      if (can(PermissionKeys.emenuOrdersOperate))
        (
          route: RouteNames.emenusOrders,
          icon: Icons.receipt_long_outlined,
          selectedIcon: Icons.receipt_long_rounded,
          label: strings.isAr ? 'طلبات المنيو' : 'Menu Orders',
        ),
      if (can(PermissionKeys.accountingViewReports))
        (
          route: RouteNames.reports,
          icon: Icons.trending_up_rounded,
          selectedIcon: Icons.trending_up_rounded,
          label: strings.navReports,
        ),
      if (can(PermissionKeys.branchManage) || can(PermissionKeys.companyManage))
        (
          route: RouteNames.branches,
          icon: Icons.apartment_outlined,
          selectedIcon: Icons.apartment_rounded,
          label: strings.navBranches,
        ),
      if (can(PermissionKeys.userManage))
        (
          route: RouteNames.usersAndRoles,
          icon: Icons.admin_panel_settings_outlined,
          selectedIcon: Icons.admin_panel_settings_rounded,
          label: strings.navUsersAndRoles,
        ),
      if (can(PermissionKeys.backupManage))
        (
          route: RouteNames.backupAndSync,
          icon: Icons.cloud_sync_outlined,
          selectedIcon: Icons.cloud_sync_rounded,
          label: strings.isAr ? 'النسخ الاحتياطي والمزامنة' : 'Backup & Sync',
        ),
      if (can(PermissionKeys.licenseManage))
        (
          route: RouteNames.licensing,
          icon: Icons.verified_user_outlined,
          selectedIcon: Icons.verified_user_rounded,
          label: strings.isAr ? 'الترخيص والأجهزة' : 'License & Devices',
        ),
      (
        route: RouteNames.settings,
        icon: Icons.settings_outlined,
        selectedIcon: Icons.settings_rounded,
        label: strings.navSettings,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final strings = BizStrings.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final destinations = _visibleDestinations(strings);

    int selectedSidebarIndex = destinations.indexWhere(
      (d) => widget.currentLocation.startsWith(d.route),
    );
    if (selectedSidebarIndex < 0) selectedSidebarIndex = 0;

    // 4-item mobile floating dock (Fixes DEF-06 10-item overflow)
    final dockRoutes = <({String route, IconData icon, String label})>[
      (
        route: RouteNames.dashboard,
        icon: Icons.home_rounded,
        label: strings.navDashboard,
      ),
      (
        route: RouteNames.pos,
        icon: Icons.description_outlined,
        label: strings.navPos,
      ),
      (
        route: RouteNames.reports,
        icon: Icons.check_circle_outline_rounded,
        label: strings.navReports,
      ),
      (
        route: RouteNames.settings,
        icon: Icons.person_outline_rounded,
        label: strings.navSettings,
      ),
    ];

    int selectedDockIndex = dockRoutes.indexWhere(
      (d) => widget.currentLocation.startsWith(d.route),
    );
    if (selectedDockIndex < 0) selectedDockIndex = 0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= AppConstants.tabletBreakpoint;
        final isDesktop =
            constraints.maxWidth >= AppConstants.desktopBreakpoint;

        return Scaffold(
          extendBody: !isWide,
          body: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: isDark
                    ? [
                        RawajColors.darkBackground,
                        const Color(0xFF142238),
                      ]
                    : [
                        RawajColors.lightBackground,
                        const Color(0xFFE4EDF8),
                      ],
              ),
            ),
            child: SafeArea(
              bottom: isWide,
              child: Row(
                children: [
                  if (isWide)
                    RawajSidebar(
                      selectedIndex: selectedSidebarIndex,
                      extended: isDesktop && !_isSidebarCollapsed,
                      companyName: widget.companyName,
                      branchName: widget.branchName,
                      onToggleExtended: isDesktop
                          ? () => setState(
                                () => _isSidebarCollapsed =
                                    !_isSidebarCollapsed,
                              )
                          : null,
                      items: [
                        for (final d in destinations)
                          (
                            icon: d.icon,
                            selectedIcon: d.selectedIcon,
                            label: d.label,
                          ),
                      ],
                      onSelect: (idx) {
                        if (idx >= 0 && idx < destinations.length) {
                          context.go(destinations[idx].route);
                        }
                      },
                    ),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (paneCtx, paneConstraints) {
                        final pw = paneConstraints.maxWidth;
                        final ph = paneConstraints.maxHeight;
                        if (!pw.isFinite ||
                            !ph.isFinite ||
                            pw <= 0 ||
                            ph <= 0) {
                          return widget.child;
                        }
                        const minPaneWidth = 720.0;
                        const minPaneHeight = 520.0;
                        if (pw >= minPaneWidth && ph >= minPaneHeight) {
                          return widget.child;
                        }
                        final scaleW =
                            pw < minPaneWidth ? (pw / minPaneWidth) : 1.0;
                        final scaleH =
                            ph < minPaneHeight ? (ph / minPaneHeight) : 1.0;
                        final scale =
                            (scaleW < scaleH ? scaleW : scaleH).clamp(0.3, 1.0);
                        final virtualW = pw / scale;
                        final virtualH = ph / scale;
                        final mq = MediaQuery.of(paneCtx);
                        return FittedBox(
                          fit: BoxFit.contain,
                          alignment: Alignment.topCenter,
                          child: SizedBox(
                            width: virtualW,
                            height: virtualH,
                            child: MediaQuery(
                              data: mq.copyWith(
                                size: Size(virtualW, virtualH),
                              ),
                              child: widget.child,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
          bottomNavigationBar: isWide
              ? null
              : RawajFloatingDock(
                  selectedIndex: selectedDockIndex,
                  items: [
                    for (final item in dockRoutes)
                      (icon: item.icon, label: item.label),
                  ],
                  onSelect: (idx) {
                    if (idx >= 0 && idx < dockRoutes.length) {
                      context.go(dockRoutes[idx].route);
                    }
                  },
                ),
        );
      },
    );
  }
}

