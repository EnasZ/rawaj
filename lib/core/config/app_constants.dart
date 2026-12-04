/// Application-wide constants, schema version, and RBAC permission keys for RAWAJ.
abstract final class AppConstants {
  static const String appName = 'RAWAJ';
  static const String appVersion = '2.5.0';

  /// Incremented to 12 in Sprint 15 (RAWAJ ERP Phase 3) for:
  /// Product Image Storage, Per-Branch Credit Settings, Per-Branch Customer Limits,
  /// Multi-Branch Supplier Assignments, and Audited Shift Notes.
  static const int schemaVersion = 12;

  /// Default currency code for new companies (can be changed during setup).
  static const String defaultCurrency = 'SAR';

  /// Fixed-point scaling factor for quantities and unit costs (4 decimal places).
  static const int quantityScaleFactor = 10000;
  static const int quantityScale = 10000;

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
  ];
}
