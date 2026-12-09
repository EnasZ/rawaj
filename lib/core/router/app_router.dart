import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:rawaj/core/config/app_constants.dart';
import 'package:rawaj/core/router/route_names.dart';
import 'package:rawaj/core/widgets/navigation_shell.dart';
import 'package:rawaj/features/auth_and_users/presentation/controllers/auth_controller.dart';
import 'package:rawaj/features/auth_and_users/presentation/screens/login_screen.dart';
import 'package:rawaj/features/auth_and_users/presentation/screens/splash_screen.dart';
import 'package:rawaj/features/auth_and_users/presentation/screens/users_and_roles_screen.dart';
import 'package:rawaj/features/cash_and_shifts/presentation/screens/cash_and_shifts_screen.dart';
import 'package:rawaj/features/catalog_and_products/presentation/screens/catalog_screen.dart';
import 'package:rawaj/features/company_and_branches/presentation/controllers/company_controller.dart';
import 'package:rawaj/features/company_and_branches/presentation/screens/branches_overview_screen.dart';
import 'package:rawaj/features/company_and_branches/presentation/screens/company_setup_screen.dart';
import 'package:rawaj/features/customers/presentation/screens/customers_screen.dart';
import 'package:rawaj/features/dashboard/presentation/screens/dashboard_host.dart';
import 'package:rawaj/features/emenus/presentation/screens/emenus_orders_screen.dart';
import 'package:rawaj/features/emenus/presentation/screens/emenus_screen.dart';
import 'package:rawaj/features/licensing/presentation/screens/licensing_screen.dart';
import 'package:rawaj/features/roasting/presentation/screens/roasting_screen.dart';
import 'package:rawaj/features/demo_data/presentation/screens/demo_data_manager_screen.dart';
import 'package:rawaj/features/electronic_scale/presentation/screens/scale_settings_screen.dart';
import 'package:rawaj/features/delivery/presentation/screens/delivery_screen.dart';
import 'package:rawaj/features/delivery_orders/presentation/screens/delivery_orders_screen.dart';
import 'package:rawaj/features/employees/presentation/screens/employees_screen.dart';
import 'package:rawaj/features/inventory/presentation/screens/inventory_screen.dart';
import 'package:rawaj/features/pos_and_sales/presentation/screens/pos_screen.dart';
import 'package:rawaj/features/pos_and_sales/presentation/screens/printer_settings_screen.dart';
import 'package:rawaj/features/purchases_and_suppliers/presentation/screens/purchases_screen.dart';
import 'package:rawaj/features/reports_and_dashboard/presentation/screens/reports_screen.dart';
import 'package:rawaj/features/restaurant_and_cafe/presentation/screens/restaurant_screen.dart';
import 'package:rawaj/features/restaurant_and_cafe/presentation/screens/recipes_screen.dart';
import 'package:rawaj/features/settings/presentation/screens/backup_and_sync_screen.dart';
import 'package:rawaj/features/settings/presentation/screens/settings_screen.dart';

/// Declarative GoRouter configuration with onboarding, authentication, and RBAC route guards (Fixes SEC-02).
final appRouterProvider = Provider<GoRouter>((ref) {
  final companiesAsync = ref.watch(companiesListProvider);
  final authAsync = ref.watch(authControllerProvider);

  return GoRouter(
    initialLocation: RouteNames.dashboard,
    redirect: (context, state) {
      final companies = companiesAsync.valueOrNull;
      final isSplashRoute = state.matchedLocation == RouteNames.splash;
      final isSetupRoute = state.matchedLocation == RouteNames.companySetup;
      final isLoginRoute = state.matchedLocation == RouteNames.login;

      if (companiesAsync.isLoading) {
        return isSplashRoute ? null : RouteNames.splash;
      }

      if (companies != null && companies.isEmpty) {
        return isSetupRoute ? null : RouteNames.companySetup;
      }

      final currentUser = authAsync.valueOrNull;
      if (companies != null && companies.isNotEmpty && currentUser == null) {
        return isLoginRoute ? null : RouteNames.login;
      }

      if (currentUser != null &&
          (isSplashRoute || isSetupRoute || isLoginRoute)) {
        return RouteNames.dashboard;
      }

      // Enforce route-level RBAC permission check (Fixes SEC-02)
      if (currentUser != null) {
        final ctx = currentUser.toAccessContext();
        if (!ctx.isOwner) {
          final loc = state.matchedLocation;
          final requiredPerm = switch (loc) {
            RouteNames.pos => PermissionKeys.posOperate,
            RouteNames.restaurant => PermissionKeys.restaurantOperate,
            RouteNames.recipes => PermissionKeys.restaurantManageRecipes,
            RouteNames.purchases => PermissionKeys.purchasesManage,
            RouteNames.cashShifts => PermissionKeys.cashOperate,
            RouteNames.catalog => PermissionKeys.catalogManage,
            RouteNames.inventory => PermissionKeys.inventoryOperate,
            RouteNames.customers => PermissionKeys.customersOperate,
            RouteNames.employees => PermissionKeys.employeesManage,
            RouteNames.delivery => PermissionKeys.posOperate,
            RouteNames.deliveryOrders => PermissionKeys.posOperate,
            RouteNames.reports => PermissionKeys.accountingViewReports,
            RouteNames.usersAndRoles => PermissionKeys.userManage,
            RouteNames.backupAndSync => PermissionKeys.backupManage,
            RouteNames.electronicScale => PermissionKeys.scaleConfigure,
            RouteNames.demoDataManager => PermissionKeys.demoDataManage,
            RouteNames.roasting => PermissionKeys.roastingOperate,
            RouteNames.emenus => PermissionKeys.emenuManage,
            RouteNames.emenusOrders => PermissionKeys.emenuOrdersOperate,
            RouteNames.licensing => PermissionKeys.licenseManage,
            _ => null,
          };
          if (requiredPerm != null && !ctx.hasPermission(requiredPerm)) {
            return RouteNames.dashboard;
          }
        }
      }

      return null;
    },
    routes: [
      GoRoute(
        path: RouteNames.splash,
        builder: (context, state) => const RawajSplashScreen(),
      ),
      GoRoute(
        path: RouteNames.companySetup,
        builder: (context, state) => const CompanySetupScreen(),
      ),
      GoRoute(
        path: RouteNames.login,
        builder: (context, state) => const LoginScreen(),
      ),
      ShellRoute(
        builder: (context, state, child) {
          final companies = companiesAsync.valueOrNull ?? const [];
          final user = authAsync.valueOrNull;
          final workspace = ref.watch(companyControllerProvider).valueOrNull;
          final activeCompany = workspace?.activeCompany ??
              companies.where((c) => c.id == user?.companyId).firstOrNull;
          final branches = workspace?.branches ?? const [];
          final activeBranch = branches
                  .where((b) => b.id == user?.defaultBranchId)
                  .firstOrNull ??
              branches.firstOrNull;

          return BizNavigationShell(
            currentLocation: state.matchedLocation,
            companyName: activeCompany?.nameAr ??
                (companies.isNotEmpty ? companies.first.nameAr : ''),
            branchName: activeBranch?.nameAr ?? '',
            accessContext: user?.toAccessContext(),
            onLogout: () {
              ref.read(authControllerProvider.notifier).logout();
              context.go(RouteNames.login);
            },
            child: child,
          );
        },
        routes: [
          GoRoute(
            path: RouteNames.dashboard,
            builder: (context, state) => const DashboardHost(),
          ),
          GoRoute(
            path: RouteNames.roasting,
            builder: (context, state) => const RoastingScreen(),
          ),
          GoRoute(
            path: RouteNames.emenus,
            builder: (context, state) => const EMenuScreen(),
          ),
          GoRoute(
            path: RouteNames.emenusOrders,
            builder: (context, state) => const EMenuOrdersScreen(),
          ),
          GoRoute(
            path: RouteNames.licensing,
            builder: (context, state) => const LicensingScreen(),
          ),
          GoRoute(
            path: RouteNames.pos,
            builder: (context, state) => const PosScreen(),
          ),
          GoRoute(
            path: RouteNames.restaurant,
            builder: (context, state) => const RestaurantScreen(),
          ),
          GoRoute(
            path: RouteNames.recipes,
            builder: (context, state) => RecipesScreen(
              initialProductId: state.uri.queryParameters['productId'],
            ),
          ),
          GoRoute(
            path: RouteNames.purchases,
            builder: (context, state) => const PurchasesScreen(),
          ),
          GoRoute(
            path: RouteNames.cashShifts,
            builder: (context, state) => const CashAndShiftsScreen(),
          ),
          GoRoute(
            path: RouteNames.catalog,
            builder: (context, state) => const CatalogScreen(),
          ),
          GoRoute(
            path: RouteNames.inventory,
            builder: (context, state) => const InventoryScreen(),
          ),
          GoRoute(
            path: RouteNames.customers,
            builder: (context, state) => const CustomersScreen(),
          ),
          GoRoute(
            path: RouteNames.employees,
            builder: (context, state) => const EmployeesScreen(),
          ),
          GoRoute(
            path: RouteNames.delivery,
            builder: (context, state) => const DeliveryScreen(),
          ),
          GoRoute(
            path: RouteNames.deliveryOrders,
            builder: (context, state) => const DeliveryOrdersScreen(),
          ),
          GoRoute(
            path: RouteNames.branches,
            builder: (context, state) => const BranchesOverviewScreen(),
          ),
          GoRoute(
            path: RouteNames.reports,
            builder: (context, state) => const ReportsScreen(),
          ),
          GoRoute(
            path: RouteNames.usersAndRoles,
            builder: (context, state) => const UsersAndRolesScreen(),
          ),
          GoRoute(
            path: RouteNames.backupAndSync,
            builder: (context, state) => const BackupAndSyncScreen(),
          ),
          GoRoute(
            path: RouteNames.electronicScale,
            builder: (context, state) => const ScaleSettingsScreen(),
          ),
          GoRoute(
            path: RouteNames.printerSettings,
            builder: (context, state) => const PrinterSettingsScreen(),
          ),
          GoRoute(
            path: RouteNames.demoDataManager,
            builder: (context, state) => const DemoDataManagerScreen(),
          ),
          GoRoute(
            path: RouteNames.settings,
            builder: (context, state) => const SettingsScreen(),
          ),
        ],
      ),
    ],
  );
});

