/// Application-wide constants, schema version, and RBAC permission keys for RAWAJ.
abstract final class AppConstants {
  static const String appName = 'RAWAJ';
  static const String appVersion = '2.5.0';

  /// Incremented to 13 for:
  /// Coffee Roasting (roast profiles, batches, yield & green-bean consumption),
  /// Electronic Menu (menus, sections, items, orders, order timeline) and
  /// License / Device Binding (license state and activated device registry).
  ///
  /// Incremented to 18 for Delivery Orders: shipping companies, the orders
  /// handed to them and the order lines. Additive only; see `_migrateToV18`.
  static const int schemaVersion = 18;

  /// Default currency code for new companies (can be changed during setup).
  static const String defaultCurrency = 'SAR';

  /// Fixed-point scaling factor for quantities and unit costs (4 decimal places).
  static const int quantityScaleFactor = 10000;
  static const int quantityScale = 10000;

  /// Base address of the public e-menu page (the static site in `web_menu/`).
  ///
  /// The app appends the menu slug to this. Override it at build time when the
  /// page lives on another domain:
  ///   flutter build windows --dart-define=PUBLIC_MENU_BASE_URL=https://menu.shop.com/?m=
  static const String publicMenuBaseUrl = String.fromEnvironment(
    'PUBLIC_MENU_BASE_URL',
    defaultValue: 'https://menu.rawaj.app/?m=',
  );

  /// Where the backend's public e-menu API lives. Used to tell the owner which
  /// URL to test, and by nothing else: the page calls the API itself.
  static const String publicMenuApiBaseUrl = String.fromEnvironment(
    'PUBLIC_MENU_API_BASE_URL',
    defaultValue: 'https://api.rawaj.app',
  );

  /// Responsive layout breakpoints (Windows Desktop vs Android Tablet vs Mobile).
  static const double desktopBreakpoint = 1024.0;
  static const double tabletBreakpoint = 680.0;
}

/// Canonical Initial Role Codes required across Sprints 2–13.
abstract final class RoleCodes {
  static const String owner = 'OWNER';
  static const String manager = 'MANAGER';
  static const String cashier = 'CASHIER';
  static const String warehouseKeeper = 'WAREHOUSE_KEEPER';
  static const String accountant = 'ACCOUNTANT';

  static const List<String> systemRoleCodes = [
    owner,
    manager,
    cashier,
    warehouseKeeper,
    accountant,
  ];
}

/// Granular Permission Keys enforced in Domain & Data layers.
abstract final class PermissionKeys {
  static const String companyManage = 'company.manage';
  static const String branchManage = 'branch.manage';
  static const String warehouseManage = 'warehouse.manage';
  static const String userManage = 'user.manage';
  static const String roleManage = 'role.manage';
  static const String catalogManage = 'catalog.manage';
  static const String catalogView = catalogManage;
  static const String posOperate = 'pos.operate';
  static const String posCreditSale = 'pos.credit_sale';
  static const String posCancelOrReturn = 'pos.cancel_or_return';
  static const String posManualScaleWeight = 'pos.manual_scale_weight';
  static const String scaleConfigure = 'scale.configure';
  static const String demoDataManage = 'demo_data.manage';
  static const String inventoryOperate = 'inventory.operate';
  static const String inventoryAdjust = 'inventory.adjust';
  static const String purchasesManage = 'purchases.manage';
  static const String cashOperate = 'cash.operate';
  static const String cashTreasuryManage = 'cash.treasury_manage';
  static const String accountingViewReports = 'accounting.view_reports';
  static const String auditView = 'audit.view';
  static const String backupManage = 'backup.manage';
  static const String syncManage = 'sync.manage';
  static const String restaurantOperate = 'restaurant.operate';
  static const String restaurantManageRecipes = 'restaurant.manage_recipes';
  static const String customersManage = 'customers.manage';
  static const String customersOperate = 'customers.operate';
  static const String employeesManage = 'employees.manage';
  static const String employeesPayroll = 'employees.payroll';
  static const String roastingOperate = 'roasting.operate';
  static const String roastingManageProfiles = 'roasting.manage_profiles';
  static const String emenuManage = 'emenus.manage';
  static const String emenuOrdersOperate = 'emenus.orders_operate';
  static const String licenseManage = 'license.manage';
  static const String reportsView = accountingViewReports;

  static const List<String> allPermissions = [
    companyManage,
    branchManage,
    warehouseManage,
    userManage,
    roleManage,
    catalogManage,
    posOperate,
    posCreditSale,
    posCancelOrReturn,
    posManualScaleWeight,
    scaleConfigure,
    demoDataManage,
    inventoryOperate,
    inventoryAdjust,
    purchasesManage,
    cashOperate,
    cashTreasuryManage,
    accountingViewReports,
    auditView,
    backupManage,
    syncManage,
    restaurantOperate,
    restaurantManageRecipes,
    customersManage,
    customersOperate,
    employeesManage,
    employeesPayroll,
    roastingOperate,
    roastingManageProfiles,
    emenuManage,
    emenuOrdersOperate,
    licenseManage,
  ];
}
