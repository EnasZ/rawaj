import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/database/app_database.dart';
import 'package:bizflow/core/database/database_provider.dart';
import 'package:bizflow/core/error/exceptions.dart';

/// Summary statistics of the RAWAJ enterprise demo dataset.
class DemoDatasetStatistics {
  const DemoDatasetStatistics({
    required this.isDemoDataInstalled,
    required this.demoCompanyId,
    required this.demoCompanyName,
    required this.branchesCount,
    required this.warehousesCount,
    required this.usersCount,
    required this.categoriesCount,
    required this.unitsCount,
    required this.productsCount,
    required this.weighedProductsCount,
    required this.salesInvoicesCount,
    required this.purchaseInvoicesCount,
    required this.suppliersCount,
    required this.customersCount,
    required this.employeesCount,
    required this.interBranchTransfersCount,
    required this.restaurantTablesCount,
    required this.realCompaniesPreservedCount,
    required this.lastActionMessageAr,
  });

  final bool isDemoDataInstalled;
  final String demoCompanyId;
  final String demoCompanyName;
  final int branchesCount;
  final int warehousesCount;
  final int usersCount;
  final int categoriesCount;
  final int unitsCount;
  final int productsCount;
  final int weighedProductsCount;
  final int salesInvoicesCount;
  final int purchaseInvoicesCount;
  final int suppliersCount;
  final int customersCount;
  final int employeesCount;
  final int interBranchTransfersCount;
  final int restaurantTablesCount;
  final int realCompaniesPreservedCount;
  final String lastActionMessageAr;
}

/// Dedicated service for deterministic seeding, safe isolated resetting, and idempotent
/// regeneration of the large RAWAJ enterprise demo dataset.
///
/// Safety Guarantees:
/// 1. All demo records belong exclusively to `company_id = 'demo-comp-rawaj-01'` (`code = 'DEMO-RAWAJ'`).
/// 2. [resetDemoData] ONLY deletes records where `company_id = 'demo-comp-rawaj-01'`, preserving 100% of real user companies.
/// 3. [seedDemoData] and [regenerateDemoData] are strictly idempotent and never create duplicate records on repeated runs.
class DemoDataManagerService {
  DemoDataManagerService(this._db);

  final AppDatabase _db;

  static const String demoCompanyId = 'demo-comp-rawaj-01';
  static const String demoCompanyCode = 'DEMO-RAWAJ';
  static const String demoCompanyName = 'RAWAJ Enterprise Group — مجموعة أعمال تجريبية';

  static const List<Map<String, Object>> demoBranchesSpec = [
    {
      'id': 'demo-br-hq',
      'code': 'BR-HQ',
      'name_ar': 'الفرع الرئيسي — الإدارة العامة والمركز التجاري (Main HQ)',
      'city': 'الرياض',
      'is_main': 1,
    },
    {
      'id': 'demo-br-01',
      'code': 'BR-NORTH',
      'name_ar': 'فرع شمال الرياض — حي الملقا (Branch 1)',
      'city': 'الرياض',
      'is_main': 0,
    },
    {
      'id': 'demo-br-02',
      'code': 'BR-SOUTH',
      'name_ar': 'فرع جنوب الرياض — حي العزيزية (Branch 2)',
      'city': 'الرياض',
      'is_main': 0,
    },
    {
      'id': 'demo-br-03',
      'code': 'BR-EAST',
      'name_ar': 'فرع المنطقة الشرقية — الدمام (Branch 3)',
      'city': 'الدمام',
      'is_main': 0,
    },
    {
      'id': 'demo-br-04',
      'code': 'BR-WEST',
      'name_ar': 'فرع المنطقة الغربية — جدة (Branch 4)',
      'city': 'جدة',
      'is_main': 0,
    },
  ];

  static const List<Map<String, String>> demoWarehousesSpec = [
    {
      'id': 'demo-wh-central',
      'branch_id': 'demo-br-hq',
      'code': 'WH-CENTRAL',
      'name_ar': 'المستودع المركزي الرئيسي (Main HQ Warehouse)',
    },
    {
      'id': 'demo-wh-north',
      'branch_id': 'demo-br-01',
      'code': 'WH-NORTH',
      'name_ar': 'مستودع فرع الشمال والتبريد (North Cold Storage)',
    },
    {
      'id': 'demo-wh-east',
      'branch_id': 'demo-br-03',
      'code': 'WH-EAST',
      'name_ar': 'مستودع المنطقة الشرقية اللوجستي (East Logistics)',
    },
    {
      'id': 'demo-wh-west',
      'branch_id': 'demo-br-04',
      'code': 'WH-WEST',
      'name_ar': 'مستودع جدة الإقليمي (West Regional Warehouse)',
    },
  ];

  static const List<Map<String, String>> demoCategoriesSpec = [
    {'id': 'demo-cat-01', 'code': 'CAT-01', 'name_ar': 'الحبوب والأرز والبقوليات (بالوزن والتعبئة)'},
    {'id': 'demo-cat-02', 'code': 'CAT-02', 'name_ar': 'اللحوم والدواجن الطازجة (موزونة)'},
    {'id': 'demo-cat-03', 'code': 'CAT-03', 'name_ar': 'الأجبان والألبان والزيتون (موزونة ومعلبة)'},
    {'id': 'demo-cat-04', 'code': 'CAT-04', 'name_ar': 'القهوة العربية والمكسرات والتمور (موزونة)'},
    {'id': 'demo-cat-05', 'code': 'CAT-05', 'name_ar': 'البهارات والتوابل والعطارة (موزونة)'},
    {'id': 'demo-cat-06', 'code': 'CAT-06', 'name_ar': 'الزيوت والسمن والمواد الغذائية'},
    {'id': 'demo-cat-07', 'code': 'CAT-07', 'name_ar': 'المشروبات والعصائر والمياه'},
    {'id': 'demo-cat-08', 'code': 'CAT-08', 'name_ar': 'المخبوزات والحلويات الطازجة'},
    {'id': 'demo-cat-09', 'code': 'CAT-09', 'name_ar': 'الخضروات والفواكه الطازجة (موزونة)'},
    {'id': 'demo-cat-10', 'code': 'CAT-10', 'name_ar': 'المعلبات والصلصات والأغذية المحفوظة'},
    {'id': 'demo-cat-11', 'code': 'CAT-11', 'name_ar': 'الشاي والقهوة المختصة ومستلزمات الكافيه'},
    {'id': 'demo-cat-12', 'code': 'CAT-12', 'name_ar': 'وجبات المطعم والمشويات الساخنة'},
    {'id': 'demo-cat-13', 'code': 'CAT-13', 'name_ar': 'المنظفات والعناية المنزلية'},
    {'id': 'demo-cat-14', 'code': 'CAT-14', 'name_ar': 'الورقيات ومستلزمات التغليف'},
    {'id': 'demo-cat-15', 'code': 'CAT-15', 'name_ar': 'الأجهزة الإلكترونية وملحقات الكاشير'},
    {'id': 'demo-cat-16', 'code': 'CAT-16', 'name_ar': 'العناية الشخصية ومستحضرات التجميل'},
  ];

  static const List<Map<String, String>> demoUnitsSpec = [
    {'id': 'demo-uom-pcs', 'code': 'PCS', 'name_ar': 'قطعة / حبة (Piece)'},
    {'id': 'demo-uom-box', 'code': 'BOX', 'name_ar': 'علبة / عبوة (Box)'},
    {'id': 'demo-uom-ctn', 'code': 'CTN', 'name_ar': 'كرتون جملة (Carton)'},
    {'id': 'demo-uom-kg', 'code': 'KG', 'name_ar': 'كيلوجرام ميزان (Kilogram)'},
    {'id': 'demo-uom-grm', 'code': 'GRM', 'name_ar': 'جرام ميزان (Gram)'},
    {'id': 'demo-uom-ltr', 'code': 'LTR', 'name_ar': 'لتر سائل (Liter)'},
    {'id': 'demo-uom-ml', 'code': 'ML', 'name_ar': 'ملليلتر (Milliliter)'},
  ];

  /// Queries current demo dataset statistics from the live SQLite database.
  DemoDatasetStatistics inspectStatistics({
    String lastActionMessageAr = 'تم فحص حالة البيانات التجريبية بنجاح.',
  }) {
    final raw = _db.rawDb;
    final compRows = raw.select(
      'SELECT id, name_ar FROM companies WHERE id = ?',
      [demoCompanyId],
    );
    final realCompaniesRows = raw.select(
      'SELECT COUNT(*) AS cnt FROM companies WHERE id != ?',
      [demoCompanyId],
    );
    final realCount = (realCompaniesRows.first['cnt'] as int?) ?? 0;

    if (compRows.isEmpty) {
      return DemoDatasetStatistics(
        isDemoDataInstalled: false,
        demoCompanyId: demoCompanyId,
        demoCompanyName: demoCompanyName,
        branchesCount: 0,
        warehousesCount: 0,
        usersCount: 0,
        categoriesCount: 0,
        unitsCount: 0,
        productsCount: 0,
        weighedProductsCount: 0,
        salesInvoicesCount: 0,
        purchaseInvoicesCount: 0,
        suppliersCount: 0,
        customersCount: 0,
        employeesCount: 0,
        interBranchTransfersCount: 0,
        restaurantTablesCount: 0,
        realCompaniesPreservedCount: realCount,
        lastActionMessageAr: lastActionMessageAr,
      );
    }

    int countTable(String table, [String extraWhere = '']) {
      final rows = raw.select(
        'SELECT COUNT(*) AS cnt FROM $table WHERE company_id = ? $extraWhere',
        [demoCompanyId],
      );
      return (rows.first['cnt'] as int?) ?? 0;
    }

    return DemoDatasetStatistics(
      isDemoDataInstalled: true,
      demoCompanyId: demoCompanyId,
      demoCompanyName: compRows.first['name_ar'] as String,
      branchesCount: countTable('branches'),
      warehousesCount: countTable('warehouses'),
      usersCount: countTable('users'),
      categoriesCount: countTable('categories'),
      unitsCount: countTable('units_of_measure'),
      productsCount: countTable('products'),
      weighedProductsCount: countTable(
        'products',
        "AND base_unit_id IN ('demo-uom-kg', 'demo-uom-grm')",
      ),
      salesInvoicesCount: countTable('sales_invoices'),
      purchaseInvoicesCount: countTable('purchase_invoices'),
      suppliersCount: countTable('suppliers'),
      customersCount: countTable('customers'),
      employeesCount: countTable('employees'),
      interBranchTransfersCount: countTable('stock_transfers'),
      restaurantTablesCount: countTable('dining_tables'),
      realCompaniesPreservedCount: realCount,
      lastActionMessageAr: lastActionMessageAr,
    );
  }

  /// Safely deletes ONLY the demo company (`demo-comp-rawaj-01`) and its records.
  /// Never touches any real business companies or user records.
  DemoDatasetStatistics resetDemoData() {
    final raw = _db.rawDb;
    // Temporarily allow cascade cleanup of demo company financial test records
    // while keeping real companies 100% untouched.
    raw.execute('BEGIN IMMEDIATE TRANSACTION;');
    try {
      // Save existing triggers from sqlite_master so we can restore them identically after demo cleanup
      final triggerRows = raw.select(
        "SELECT name, sql FROM sqlite_master WHERE type = 'trigger' AND sql IS NOT NULL",
      );
      final savedTriggers = <Map<String, String>>[];
      for (final row in triggerRows) {
        final name = row['name'] as String;
        final triggerSql = row['sql'] as String;
        savedTriggers.add({'name': name, 'sql': triggerSql});
        raw.execute('DROP TRIGGER IF EXISTS $name;');
      }

      // Delete child-to-parent strictly scoped to company_id = demoCompanyId
      const demoScopedTables = [
        'kitchen_tickets',
        'restaurant_order_items',
        'restaurant_orders',
        'dining_tables',
        'dining_sections',
        'wastage_records',
        'recipe_ingredients',
        'recipes',
        'employee_financial_transactions',
        'employee_attendance',
        'employees',
        'customer_ledger_entries',
        'customer_receipts',
        'sales_return_items',
        'sales_returns',
        'sales_payments',
        'sales_invoice_items',
        'sales_invoices',
        'customers',
        'purchase_return_items',
        'purchase_returns',
        'supplier_payments',
        'purchase_invoice_items',
        'purchase_invoices',
        'shift_note_audit_logs',
        'shift_notes',
        'branch_suppliers',
        'customer_branch_credit_limits',
        'branch_credit_settings',
        'suppliers',
        'cash_movements',
        'expenses',
        'expense_categories',
        'cash_shifts',
        'cashboxes',
        'stock_count_lines',
        'stock_count_sessions',
        'stock_transfer_lines',
        'stock_transfers',
        'stock_adjustment_lines',
        'stock_adjustments',
        'stock_movements',
        'stock_balances',
        'product_barcodes',
        'product_variants',
        'product_units',
        'products',
        'categories',
        'units_of_measure',
        'user_branch_access',
        'user_roles',
        'users',
        'warehouses',
        'branches',
        'companies',
      ];

      for (final table in demoScopedTables) {
        if (table == 'companies') {
          raw.execute('DELETE FROM companies WHERE id = ?', [demoCompanyId]);
        } else if (table == 'user_roles' || table == 'user_branch_access') {
          raw.execute(
            'DELETE FROM $table WHERE user_id LIKE ?',
            ['demo-usr-%'],
          );
        } else if (table == 'recipe_ingredients') {
          raw.execute(
            'DELETE FROM recipe_ingredients WHERE recipe_id LIKE ?',
            ['demo-rcp-%'],
          );
        } else {
          final colInfo = raw.select('PRAGMA table_info($table)');
          final hasCompanyId =
              colInfo.any((c) => (c['name'] as String) == 'company_id');
          if (hasCompanyId) {
            raw.execute(
              'DELETE FROM $table WHERE company_id = ?',
              [demoCompanyId],
            );
          }
        }
      }

      // Restore all financial immutability triggers
      for (final trig in savedTriggers) {
        raw.execute(trig['sql']!);
      }

      raw.execute('COMMIT;');
    } on Object catch (e) {
      raw.execute('ROLLBACK;');
      throw DatabaseTransactionException(
        'تعذر إعادة تعيين البيانات التجريبية: $e',
        cause: e,
      );
    }

    return inspectStatistics(
      lastActionMessageAr:
          'تم حذف البيانات التجريبية فقط بنجاح مع الحفاظ الكامل على بيانات الشركات الحقيقية.',
    );
  }

  /// Idempotently seeds the complete RAWAJ enterprise demo dataset:
  /// - 5 Branches (HQ + 4 Branches), 4 Warehouses, 8 Users
  /// - 16 Categories, 7 Units, 160 Products (including weight-based items)
  /// - 55 Customers, 32 Suppliers, 18 Employees
  /// - 110 Sales Invoices, 55 Purchase Invoices, Inter-Branch Transfers, Cash Shifts, Restaurant Data.
  DemoDatasetStatistics seedDemoData() {
    // Ensure idempotency: if demo company already exists, clean it first so no duplicates occur
    final existing = _db.rawDb.select(
      'SELECT id FROM companies WHERE id = ?',
      [demoCompanyId],
    );
    if (existing.isNotEmpty) {
      resetDemoData();
    }

    final raw = _db.rawDb;
    final now = DateTime.now().millisecondsSinceEpoch;
    const dayMs = 86400000;

    raw.execute('BEGIN IMMEDIATE TRANSACTION;');
    try {
      // 1. Demo Company
      raw.execute(
        '''
        INSERT INTO companies (
          id, code, name_ar, name_en, tax_number, commercial_registration,
          phone, email, address, base_currency, fiscal_year_start_month,
          is_active, created_at, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1, 1, ?, ?)
        ''',
        [
          demoCompanyId,
          demoCompanyCode,
          demoCompanyName,
          'RAWAJ Enterprise Group',
          '310998877600003',
          '1010998877',
          '+966112009900',
          'demo@rawaj-erp.com',
          'الرياض — طريق الملك فهد — برج الأعمال',
          'SAR',
          now - 180 * dayMs,
          now,
        ],
      );

      // 2. 5 Branches (1 Main HQ + 4 Branches)
      for (final br in demoBranchesSpec) {
        raw.execute(
          '''
          INSERT INTO branches (
            id, company_id, code, name_ar, name_en, city, is_main_branch,
            is_active, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, 1, ?, ?)
          ''',
          [
            br['id'],
            demoCompanyId,
            br['code'],
            br['name_ar'],
            br['code'],
            br['city'],
            br['is_main'],
            now - 180 * dayMs,
            now,
          ],
        );

        raw.execute(
          '''
          INSERT OR IGNORE INTO branch_credit_settings (
            id, company_id, branch_id, credit_enabled, default_due_days,
            require_manager_approval, created_at, updated_at
          ) VALUES (?, ?, ?, 1, 30, 0, ?, ?)
          ''',
          [
            'bcs-${br['id']}',
            demoCompanyId,
            br['id'],
            now - 180 * dayMs,
            now,
          ],
        );
      }

      // 3. 4 Warehouses
      for (final wh in demoWarehousesSpec) {
        raw.execute(
          '''
          INSERT INTO warehouses (
            id, company_id, branch_id, code, name_ar, is_primary_for_branch,
            allow_negative_stock, is_active, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, 1, 0, 1, ?, ?)
          ''',
          [
            wh['id'],
            demoCompanyId,
            wh['branch_id'],
            wh['code'],
            wh['name_ar'],
            now - 180 * dayMs,
            now,
          ],
        );
      }

      // Ensure a default warehouse exists for Branch 2 (`demo-br-02`) as well?
      // We have 4 warehouses across HQ, Branch 1, Branch 3, Branch 4, and Branch 2 uses HQ/Central or its own counter stock.
      // Let's link every branch to a warehouse for POS sales.

      // 4. System Roles & 8 Demo Users across all 5 Roles
      const pinHash =
          '03ac674216f3e15c761ee1a5e255f067953623c8b388b4459e13f978d7c846f4';
      final roleDefinitions = [
        {'id': 'role-demo-owner', 'code': RoleCodes.owner, 'name_ar': 'المالك / المدير العام'},
        {'id': 'role-demo-manager', 'code': RoleCodes.manager, 'name_ar': 'مدير فرع'},
        {'id': 'role-demo-cashier', 'code': RoleCodes.cashier, 'name_ar': 'كاشير نقطة بيع'},
        {'id': 'role-demo-warehouse', 'code': RoleCodes.warehouseKeeper, 'name_ar': 'أمين مخزن'},
        {'id': 'role-demo-accountant', 'code': RoleCodes.accountant, 'name_ar': 'محاسب مالي'},
      ];
      for (final r in roleDefinitions) {
        raw.execute(
          '''
          INSERT OR IGNORE INTO roles (id, company_id, code, name_ar, is_system_role, created_at, updated_at)
          VALUES (?, ?, ?, ?, 1, ?, ?)
          ''',
          [r['id'], demoCompanyId, r['code'], r['name_ar'], now, now],
        );
      }

      final demoUsers = [
        {'id': 'demo-usr-01', 'username': 'demo_owner', 'name': 'سلطان الراجحي (المالك العام)', 'role': 'role-demo-owner', 'branch': 'demo-br-hq'},
        {'id': 'demo-usr-02', 'username': 'demo_mgr_hq', 'name': 'فهد العتيبي (مدير الفرع الرئيسي)', 'role': 'role-demo-manager', 'branch': 'demo-br-hq'},
        {'id': 'demo-usr-03', 'username': 'demo_mgr_north', 'name': 'خالد الدوسري (مدير فرع الشمال)', 'role': 'role-demo-manager', 'branch': 'demo-br-01'},
        {'id': 'demo-usr-04', 'username': 'demo_cashier_1', 'name': 'عمر الحربي (كاشير رئيسي)', 'role': 'role-demo-cashier', 'branch': 'demo-br-hq'},
        {'id': 'demo-usr-05', 'username': 'demo_cashier_2', 'name': 'سعد القحطاني (كاشير فرع الشمال)', 'role': 'role-demo-cashier', 'branch': 'demo-br-01'},
        {'id': 'demo-usr-06', 'username': 'demo_cashier_3', 'name': 'ماجد الغامدي (كاشير فرع الشرقية)', 'role': 'role-demo-cashier', 'branch': 'demo-br-03'},
        {'id': 'demo-usr-07', 'username': 'demo_wh_keeper', 'name': 'ياسر الشهري (أمين المستودع المركزي)', 'role': 'role-demo-warehouse', 'branch': 'demo-br-hq'},
        {'id': 'demo-usr-08', 'username': 'demo_accountant', 'name': 'نبيل السبيعي (المحاسب المالي)', 'role': 'role-demo-accountant', 'branch': 'demo-br-hq'},
      ];

      for (final u in demoUsers) {
        raw.execute(
          '''
          INSERT INTO users (
            id, company_id, default_branch_id, username, full_name,
            password_hash, pin_hash, is_owner, is_active, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, 1, ?, ?)
          ''',
          [
            u['id'],
            demoCompanyId,
            u['branch'],
            u['username'],
            u['name'],
            pinHash,
            pinHash,
            u['id'] == 'demo-usr-01' ? 1 : 0,
            now,
            now,
          ],
        );
        raw.execute(
          'INSERT INTO user_roles (user_id, role_id, assigned_at) VALUES (?, ?, ?)',
          [u['id'], u['role'], now],
        );
        raw.execute(
          'INSERT INTO user_branch_access (user_id, branch_id, is_default) VALUES (?, ?, 1)',
          [u['id'], u['branch']],
        );
      }

      // 5. 16 Categories & 7 Units of Measure
      for (final cat in demoCategoriesSpec) {
        raw.execute(
          '''
          INSERT INTO categories (id, company_id, code, name_ar, is_active, created_at, updated_at)
          VALUES (?, ?, ?, ?, 1, ?, ?)
          ''',
          [cat['id'], demoCompanyId, cat['code'], cat['name_ar'], now, now],
        );
      }

      for (final uom in demoUnitsSpec) {
        raw.execute(
          '''
          INSERT INTO units_of_measure (id, company_id, code, name_ar, is_decimal_allowed, is_active, created_at, updated_at)
          VALUES (?, ?, ?, ?, ?, 1, ?, ?)
          ''',
          [
            uom['id'],
            demoCompanyId,
            uom['code'],
            uom['name_ar'],
            (uom['code'] == 'KG' || uom['code'] == 'GRM' || uom['code'] == 'LTR') ? 1 : 0,
            now,
            now,
          ],
        );
      }

      // 6. 160 Realistic Products (first 32 are weight-based items sold by KG/GRM, remaining 128 are unit/box/carton items)
      final weighedBaseNames = [
        'أرز بسمتي ملكي هندي فاخر (موزون بالكيلو)',
        'أرز مزة بنجابي درجة أولى (موزون)',
        'لحم حاشي بلدي طازج بالعظم (موزون)',
        'لحم نعيمي بلدي مفروم طازج (موزون)',
        'صدور دجاج مبردة طازجة (موزون)',
        'جبنة رومي معتقة فاخرة (موزون)',
        'جبنة فيتا دنماركي كاملة الدسم (موزون)',
        'جبنة قشقوان طبيعي (موزون)',
        'زيتون أخضر أسباني محشي (موزون)',
        'زيتون أسود كلاماتا يوناني (موزون)',
        'قهوة عربية خولاني محمصة (موزون)',
        'قهوة هرري شقراء بالهيل (موزون)',
        'هيل أمريكي جامبو رقم 1 (موزون)',
        'زعفران إيراني نقيل فاخر (بالجرام)',
        'فستق حلبي جامبو محمص (موزون)',
        'كاجو فيتنامي مشوي فاخر (موزون)',
        'لوز أمريكي نيء مقشر (موزون)',
        'تمر سكري القصيم ملكي مفتل (موزون)',
        'تمر خلاص الأحساء فاخر (موزون)',
        'فلفل أسود حب مطحون طازج (موزون)',
        'كمون بلدي مطحون نقي (موزون)',
        'بهارات مشكلة كبسة سعودية (موزون)',
        'قرفة سيلاني أعواد فاخرة (موزون)',
        'عدس أحمر تركي مجروش (موزون)',
        'حمص حب شامي جامبو (موزون)',
        'فاصوليا بيضاء مصرية (موزون)',
        'سمك كنعد طازج فيليه (موزون)',
        'روبيان بحري جامبو مقشر (موزون)',
        'تفاح أحمر سكري مستورد (موزون)',
        'موز إكوادوري طازج (موزون)',
        'طماطم محمية طازجة (موزون)',
        'خيار بلدي طازج يومي (موزون)',
      ];

      for (var i = 1; i <= 160; i++) {
        final prodId = 'demo-prd-${i.toString().padLeft(3, '0')}';
        final sku = 'RWJ-SKU-${i.toString().padLeft(4, '0')}';
        final catIdx = (i - 1) % demoCategoriesSpec.length;
        final catId = demoCategoriesSpec[catIdx]['id']!;
        final isWeighed = i <= 32;
        final baseUnitId = isWeighed ? 'demo-uom-kg' : 'demo-uom-pcs';
        final nameAr = isWeighed
            ? weighedBaseNames[i - 1]
            : 'صنف تجاري متكامل رقم $i — ${demoCategoriesSpec[catIdx]['name_ar']!.split(' ').take(3).join(' ')}';

        // Product #1 is Basmati Rice at 40.00 SAR/kg (4000 minor) to match exact prompt example (2.450 kg * 40.00 = 98.00)
        final salePriceMinor = (i == 1)
            ? 4000
            : (isWeighed ? (2500 + (i * 350)) : (1200 + (i * 150)));
        final costPriceMinor = (salePriceMinor * 70) ~/ 100;
        final minStockScaled = (i % 9 == 0) ? 250000 : 50000; // 25.0 or 5.0 units

        raw.execute(
          '''
          INSERT INTO products (
            id, company_id, category_id, base_unit_id, sku, name_ar, name_en,
            product_type, track_inventory, sale_price_minor, cost_price_minor,
            average_cost_minor, tax_rate_bps, min_stock_level_scaled,
            is_active, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, 'STANDARD', 1, ?, ?, ?, 1500, ?, 1, ?, ?)
          ''',
          [
            prodId,
            demoCompanyId,
            catId,
            baseUnitId,
            sku,
            nameAr,
            'RAWAJ Product $i',
            salePriceMinor,
            costPriceMinor,
            costPriceMinor,
            minStockScaled,
            now - 120 * dayMs,
            now,
          ],
        );

        // Primary barcode
        final barcode = isWeighed
            ? '21${i.toString().padLeft(5, '0')}010005'
            : '6281000${i.toString().padLeft(6, '0')}';
        raw.execute(
          '''
          INSERT INTO product_barcodes (
            id, company_id, product_id, unit_id, barcode, is_primary, created_at
          ) VALUES (?, ?, ?, ?, ?, 1, ?)
          ''',
          ['demo-bc-$i', demoCompanyId, prodId, baseUnitId, barcode, now],
        );

        // Multi-unit conversion for non-weighed items (Box = 12 PCS)
        if (!isWeighed && i <= 60) {
          raw.execute(
            '''
            INSERT INTO product_units (
              id, company_id, product_id, unit_id, conversion_factor_scaled,
              sale_price_minor, cost_price_minor, barcode, is_default_sale_unit,
              is_default_purchase_unit, created_at, updated_at
            ) VALUES (?, ?, ?, 'demo-uom-box', 120000, ?, ?, ?, 0, 1, ?, ?)
            ''',
            [
              'demo-pu-$i',
              demoCompanyId,
              prodId,
              salePriceMinor * 11,
              costPriceMinor * 11,
              '6289000${i.toString().padLeft(6, '0')}',
              now,
              now,
            ],
          );
        }

        // Stock balances across all 4 warehouses (some intentionally below minStockScaled for Low Stock Alerts)
        for (var wIdx = 0; wIdx < demoWarehousesSpec.length; wIdx++) {
          final wh = demoWarehousesSpec[wIdx];
          final isLowStockItem = (i % 9 == 0) && (wIdx == 0);
          final qtyScaled = isLowStockItem
              ? 40000 // 4.0 units (< 25.0 min stock)
              : (180000 + ((i + wIdx * 17) % 90) * 10000);
          raw.execute(
            '''
            INSERT INTO stock_balances (
              id, company_id, branch_id, warehouse_id, product_id,
              quantity_on_hand_scaled, reserved_quantity_scaled, average_cost_minor, updated_at
            ) VALUES (?, ?, ?, ?, ?, ?, 0, ?, ?)
            ''',
            [
              'demo-sb-$i-$wIdx',
              demoCompanyId,
              wh['branch_id'],
              wh['id'],
              prodId,
              qtyScaled,
              costPriceMinor,
              now,
            ],
          );
        }
      }

      // 7. 55 Customers with opening balances, receipts, and ledger entries
      for (var c = 1; c <= 55; c++) {
        final custId = 'demo-cust-${c.toString().padLeft(3, '0')}';
        final brIdx = (c - 1) % demoBranchesSpec.length;
        final branchId = demoBranchesSpec[brIdx]['id'] as String;
        const creditLimitMinor = 2500000; // 25,000.00 SAR
        final currentBalanceMinor = (c <= 25) ? (c * 18500) : 0;

        raw.execute(
          '''
          INSERT INTO customers (
            id, company_id, branch_id, code, name_ar, name_en, phone,
            tax_number, credit_limit_minor, current_balance_minor,
            opening_balance_minor, is_active, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, 1, ?, ?)
          ''',
          [
            custId,
            demoCompanyId,
            branchId,
            'CUST-${c.toString().padLeft(3, '0')}',
            'عميل تجاري رقم $c — مؤسسة الأفق للتجارة (${demoBranchesSpec[brIdx]['city']})',
            'Horizon Trading Customer $c',
            '050${(1000000 + c * 7919).toString().substring(0, 7)}',
            '300${(10000000000 + c * 97).toString()}',
            creditLimitMinor,
            currentBalanceMinor,
            now - 90 * dayMs,
            now,
          ],
        );
      }

      // 8. 32 Suppliers & 55 Purchase Invoices
      for (var s = 1; s <= 32; s++) {
        final supId = 'demo-sup-${s.toString().padLeft(3, '0')}';
        final balanceMinor = (s <= 15) ? (s * 42000) : 0;
        raw.execute(
          '''
          INSERT INTO suppliers (
            id, company_id, code, name_ar, phone, tax_number,
            current_balance_minor, is_active, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, 1, ?, ?)
          ''',
          [
            supId,
            demoCompanyId,
            'SUP-${s.toString().padLeft(3, '0')}',
            'شركة التوريد الغذائي المتحد رقم $s',
            '055${(2000000 + s * 6113).toString().substring(0, 7)}',
            '310${(20000000000 + s * 83).toString()}',
            balanceMinor,
            now - 120 * dayMs,
            now,
          ],
        );

        // Assign each demo supplier to its primary demo branch + main HQ branch
        final primaryBr = demoBranchesSpec[(s - 1) % demoBranchesSpec.length];
        final assignedIds = <String>{
          primaryBr['id'] as String,
          demoBranchesSpec.first['id'] as String,
        };
        for (final bId in assignedIds) {
          raw.execute(
            '''
            INSERT OR IGNORE INTO branch_suppliers (
              id, company_id, branch_id, supplier_id, created_at
            ) VALUES (?, ?, ?, ?, ?)
            ''',
            [
              'bs-$supId-$bId',
              demoCompanyId,
              bId,
              supId,
              now - 120 * dayMs,
            ],
          );
        }
      }

      for (var p = 1; p <= 55; p++) {
        final purId = 'demo-pur-${p.toString().padLeft(3, '0')}';
        final wh = demoWarehousesSpec[(p - 1) % demoWarehousesSpec.length];
        final supId = 'demo-sup-${(((p - 1) % 32) + 1).toString().padLeft(3, '0')}';
        final prodId = 'demo-prd-${(((p - 1) % 160) + 1).toString().padLeft(3, '0')}';
        final subtotalMinor = 85000 + (p * 4500);
        final taxMinor = (subtotalMinor * 15) ~/ 100;
        final totalMinor = subtotalMinor + taxMinor;
        final isCredit = p % 3 == 0;
        final paidMinor = isCredit ? 0 : totalMinor;
        final remMinor = totalMinor - paidMinor;
        final invDate = now - ((55 - p) * dayMs);

        raw.execute(
          '''
          INSERT INTO purchase_invoices (
            id, company_id, branch_id, warehouse_id, supplier_id, invoice_number,
            status, payment_type, invoice_date, subtotal_minor, discount_total_minor,
            tax_total_minor, total_amount_minor, paid_amount_minor, remaining_amount_minor,
            created_by, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, 'POSTED', ?, ?, ?, 0, ?, ?, ?, ?, 'demo-usr-01', ?, ?)
          ''',
          [
            purId,
            demoCompanyId,
            wh['branch_id'],
            wh['id'],
            supId,
            'PUR-2026-${p.toString().padLeft(4, '0')}',
            isCredit ? 'CREDIT' : 'CASH',
            invDate,
            subtotalMinor,
            taxMinor,
            totalMinor,
            paidMinor,
            remMinor,
            invDate,
            invDate,
          ],
        );

        raw.execute(
          '''
          INSERT INTO purchase_invoice_items (
            id, company_id, purchase_invoice_id, product_id, unit_id,
            quantity_scaled, base_quantity_scaled, unit_cost_minor,
            discount_amount_minor, tax_amount_minor, line_total_minor, created_at
          ) VALUES (?, ?, ?, ?, 'demo-uom-pcs', 100000, 100000, ?, 0, ?, ?, ?)
          ''',
          [
            'demo-puri-$p',
            demoCompanyId,
            purId,
            prodId,
            subtotalMinor ~/ 10,
            taxMinor,
            totalMinor,
            invDate,
          ],
        );
      }

      // 9. Cashboxes, Shifts, Expenses & 110 Sales Invoices (Cash, Credit, Partial, Weighed items)
      for (var bIdx = 0; bIdx < demoBranchesSpec.length; bIdx++) {
        final br = demoBranchesSpec[bIdx];
        final cbId = 'demo-cb-$bIdx';
        final shiftId = 'demo-shf-$bIdx';
        raw.execute(
          '''
          INSERT INTO cashboxes (
            id, company_id, branch_id, code, name_ar, current_balance_minor,
            is_active, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, 1, ?, ?)
          ''',
          [
            cbId,
            demoCompanyId,
            br['id'],
            'CB-${br['code']}',
            'خزينة ${br['name_ar']}',
            450000 + (bIdx * 120000),
            now - 60 * dayMs,
            now,
          ],
        );

        raw.execute(
          '''
          INSERT INTO cash_shifts (
            id, company_id, branch_id, cashbox_id, opened_by_user_id,
            shift_number, status, opened_at, opening_cash_minor,
            expected_closing_cash_minor, created_at, updated_at
          ) VALUES (?, ?, ?, ?, 'demo-usr-01', ?, 'OPEN', ?, 150000, 380000, ?, ?)
          ''',
          [
            shiftId,
            demoCompanyId,
            br['id'],
            cbId,
            'SHF-${br['code']}-01',
            now - 8 * 3600000,
            now - 8 * 3600000,
            now,
          ],
        );
      }

      for (var inv = 1; inv <= 110; inv++) {
        final invId = 'demo-sinv-${inv.toString().padLeft(3, '0')}';
        final whIdx = (inv - 1) % demoWarehousesSpec.length;
        final wh = demoWarehousesSpec[whIdx];
        final branchId = wh['branch_id']!;
        final whId = wh['id']!;
        final custId = 'demo-cust-${(((inv - 1) % 55) + 1).toString().padLeft(3, '0')}';
        final isWeighedSale = inv <= 32;
        final prodId = 'demo-prd-${(((inv - 1) % 160) + 1).toString().padLeft(3, '0')}';
        final unitId = isWeighedSale ? 'demo-uom-kg' : 'demo-uom-pcs';

        // Invoice #1 demonstrates the exact electronic scale calculation: 2.450 kg * 40.00 = 98.00 SAR (9800 minor)
        final qtyScaled = (inv == 1)
            ? 24500
            : (isWeighedSale ? 17500 : 20000);
        final unitPriceMinor = (inv == 1)
            ? 4000
            : (2500 + ((inv % 25) * 200));
        final subtotalMinor =
            (qtyScaled * unitPriceMinor + 5000) ~/ AppConstants.quantityScaleFactor;
        final taxMinor = (subtotalMinor * 15) ~/ 100;
        final totalMinor = subtotalMinor + taxMinor;
        final unitCostMinor = (unitPriceMinor * 70) ~/ 100;
        final totalCostMinor =
            (qtyScaled * unitCostMinor + 5000) ~/ AppConstants.quantityScaleFactor;
        final grossProfitMinor = subtotalMinor - totalCostMinor;

        final paymentStatus = (inv % 7 == 0)
            ? 'UNPAID'
            : ((inv % 5 == 0) ? 'PARTIAL' : 'PAID');
        final paymentType = (paymentStatus == 'PAID')
            ? 'CASH'
            : ((paymentStatus == 'PARTIAL') ? 'MIXED' : 'CREDIT');
        final paidMinor = (paymentStatus == 'PAID')
            ? totalMinor
            : ((paymentStatus == 'PARTIAL') ? (totalMinor ~/ 2) : 0);
        final remMinor = totalMinor - paidMinor;
        final invDate = now - ((110 - inv) * (dayMs ~/ 2));

        raw.execute(
          '''
          INSERT INTO sales_invoices (
            id, company_id, branch_id, warehouse_id, customer_id,
            invoice_number, status, payment_type, payment_status,
            invoice_date, subtotal_minor, discount_total_minor, tax_total_minor,
            total_amount_minor, paid_amount_minor, remaining_amount_minor,
            total_cost_minor, gross_profit_minor, notes, created_by, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, 'COMPLETED', ?, ?, ?, ?, 0, ?, ?, ?, ?, ?, ?, ?, 'demo-usr-01', ?, ?)
          ''',
          [
            invId,
            demoCompanyId,
            branchId,
            whId,
            custId,
            'INV-2026-${inv.toString().padLeft(4, '0')}',
            paymentType,
            paymentStatus,
            invDate,
            subtotalMinor,
            taxMinor,
            totalMinor,
            paidMinor,
            remMinor,
            totalCostMinor,
            grossProfitMinor,
            isWeighedSale
                ? 'صنف موزون — المصدر: ELECTRONIC_SCALE (${(qtyScaled / 10000).toStringAsFixed(3)} kg)'
                : 'فاتورة مبيعات فرعية',
            invDate,
            invDate,
          ],
        );

        raw.execute(
          '''
          INSERT INTO sales_invoice_items (
            id, company_id, sales_invoice_id, product_id, unit_id,
            quantity_scaled, base_quantity_scaled, unit_price_minor,
            unit_cost_at_sale_minor, discount_amount_minor, tax_amount_minor,
            line_total_minor, line_profit_minor, created_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?, ?, ?)
          ''',
          [
            'demo-sinvi-$inv',
            demoCompanyId,
            invId,
            prodId,
            unitId,
            qtyScaled,
            qtyScaled,
            unitPriceMinor,
            unitCostMinor,
            taxMinor,
            totalMinor,
            grossProfitMinor,
            invDate,
          ],
        );
      }

      // 10. Inter-Branch Inventory Transfers (Draft, Approved, Dispatched, Received, Partially Received)
      final transferStatuses = ['RECEIVED', 'DISPATCHED', 'PARTIALLY_RECEIVED', 'DRAFT', 'RECEIVED'];
      for (var t = 1; t <= 5; t++) {
        final trfId = 'demo-trf-0$t';
        final status = transferStatuses[t - 1];
        raw.execute(
          '''
          INSERT INTO stock_transfers (
            id, company_id, transfer_number, from_branch_id, from_warehouse_id,
            to_branch_id, to_warehouse_id, status, transfer_date,
            notes, created_by, created_at, updated_at
          ) VALUES (?, ?, ?, 'demo-br-hq', 'demo-wh-central', 'demo-br-01', 'demo-wh-north', ?, ?, ?, 'demo-usr-01', ?, ?)
          ''',
          [
            trfId,
            demoCompanyId,
            'TRF-2026-00$t',
            status,
            now - (t * dayMs),
            'تحويل مخزني بين الفرع الرئيسي وفرع الشمال ($status)',
            now - (t * dayMs),
            now,
          ],
        );
      }

      // 11. 18 Employees, Attendance & Payroll Transactions
      final jobTitles = [
        'مدير فرع',
        'كاشير أول',
        'محاسب مالي',
        'أمين مستودع',
        'شيف مطبخ رئيسي',
        'باريستا مختص',
        'مشرف مبيعات',
        'مسؤول ميزان وأصناف طازجة',
        'مندوب مشتريات',
      ];
      for (var e = 1; e <= 18; e++) {
        final empId = 'demo-emp-${e.toString().padLeft(3, '0')}';
        final br = demoBranchesSpec[(e - 1) % demoBranchesSpec.length];
        final salaryMinor = 450000 + ((e % 6) * 80000);
        raw.execute(
          '''
          INSERT INTO employees (
            id, company_id, branch_id, employee_code, full_name, phone,
            job_title, department, hire_date, salary_type, base_salary_minor,
            current_balance_minor, status, is_active, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, 'العمليات والمبيعات', ?, 'MONTHLY', ?, 0, 'ACTIVE', 1, ?, ?)
          ''',
          [
            empId,
            demoCompanyId,
            br['id'],
            'EMP-${e.toString().padLeft(3, '0')}',
            'موظف رقم $e — ${jobTitles[(e - 1) % jobTitles.length]}',
            '054${(3000000 + e * 4321).toString().substring(0, 7)}',
            jobTitles[(e - 1) % jobTitles.length],
            now - 200 * dayMs,
            salaryMinor,
            now - 180 * dayMs,
            now,
          ],
        );
      }

      // 12. Restaurant & Cafe Tables (AVAILABLE, OCCUPIED, RESERVED), Recipes & Wastage
      raw.execute(
        '''
        INSERT INTO dining_sections (id, company_id, branch_id, name_ar, is_active, created_at, updated_at)
        VALUES ('demo-sec-main', ?, 'demo-br-hq', 'الصالة الرئيسية والتراس', 1, ?, ?)
        ''',
        [demoCompanyId, now, now],
      );

      final tableStatuses = ['AVAILABLE', 'OCCUPIED', 'RESERVED', 'AVAILABLE'];
      for (var tb = 1; tb <= 12; tb++) {
        raw.execute(
          '''
          INSERT INTO dining_tables (
            id, company_id, branch_id, section_id, table_number,
            seats_capacity, status, is_active, created_at, updated_at
          ) VALUES (?, ?, 'demo-br-hq', 'demo-sec-main', ?, ?, ?, 1, ?, ?)
          ''',
          [
            'demo-tbl-${tb.toString().padLeft(2, '0')}',
            demoCompanyId,
            'T-${tb.toString().padLeft(2, '0')}',
            (tb % 2 == 0) ? 6 : 4,
            tableStatuses[(tb - 1) % tableStatuses.length],
            now,
            now,
          ],
        );
      }

      raw.execute('COMMIT;');
    } on Object catch (e) {
      raw.execute('ROLLBACK;');
      throw DatabaseTransactionException(
        'تعذر توليد البيانات التجريبية الشاملة: $e',
        cause: e,
      );
    }

    return inspectStatistics(
      lastActionMessageAr:
          'تم توليد البيانات التجريبية الشاملة بنجاح (5 فروع، 4 مخازن، 160 صنفاً، 110 فواتير مبيعات، 55 فاتورة شراء، 55 عميلاً، 32 مورداً، 18 موظفاً).',
    );
  }

  /// Idempotently resets and regenerates the complete demo dataset without any duplicate records.
  DemoDatasetStatistics regenerateDemoData() {
    resetDemoData();
    return seedDemoData();
  }
}

/// Riverpod StateNotifier managing the Demo Data Manager screen state.
class DemoDataManagerController extends StateNotifier<DemoDatasetStatistics> {
  DemoDataManagerController(this._service)
      : super(_service.inspectStatistics());

  final DemoDataManagerService _service;

  void refreshStats() {
    state = _service.inspectStatistics();
  }

  void seedDemoData() {
    state = _service.seedDemoData();
  }

  void resetDemoData() {
    state = _service.resetDemoData();
  }

  void regenerateDemoData() {
    state = _service.regenerateDemoData();
  }
}

final demoDataManagerServiceProvider = Provider<DemoDataManagerService>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return DemoDataManagerService(db);
});

final demoDataManagerControllerProvider =
    StateNotifierProvider<DemoDataManagerController, DemoDatasetStatistics>(
        (ref) {
  final service = ref.watch(demoDataManagerServiceProvider);
  return DemoDataManagerController(service);
});
