import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

import 'package:bizflow/core/config/app_constants.dart';
import 'package:bizflow/core/security/permission_guard.dart';
import 'package:bizflow/core/utils/id_generator.dart';

/// Core Drift Table Mixin enforcing Company isolation, soft-deletes,
/// and offline synchronization metadata across all mutable business tables.
mixin TenantSyncColumns on Table {
  TextColumn get id => text().withLength(min: 36, max: 36)();
  TextColumn get companyId => text().named('company_id')();
  IntColumn get createdAt => integer().named('created_at')();
  IntColumn get updatedAt => integer().named('updated_at')();
  IntColumn get deletedAt => integer().named('deleted_at').nullable()();
  IntColumn get syncVersion =>
      integer().named('sync_version').withDefault(const Constant(1))();
  TextColumn get syncStatus =>
      text().named('sync_status').withDefault(const Constant('LOCAL_ONLY'))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Self-contained Drift + SQLite3 Database Engine for BizFlow.
/// Enforces WAL mode, foreign keys, composite cross-company relational constraints,
/// and schema migrations (v1 -> v2 -> v3).
class AppDatabase extends GeneratedDatabase {
  sqlite.Database? _rawSqliteDb;

  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openDefault());

  /// Opens an in-memory SQLite database for deterministic unit & repository tests.
  factory AppDatabase.forTesting() {
    final raw = sqlite.sqlite3.openInMemory();
    raw.execute('PRAGMA foreign_keys = ON;');
    final instance = AppDatabase(NativeDatabase.opened(raw));
    instance._rawSqliteDb = raw;
    return instance;
  }

  /// Opens a file-backed SQLite database at [filePath] with resilient WAL & foreign keys enabled.
  factory AppDatabase.openFileAt(String filePath) {
    late final AppDatabase instance;
    instance = AppDatabase(
      NativeDatabase(
        File(filePath),
        setup: (rawDb) {
          rawDb.execute('PRAGMA busy_timeout = 5000;');
          try {
            rawDb.execute('PRAGMA journal_mode = WAL;');
          } catch (_) {
            // Fallback gracefully on filesystems without WAL support.
          }
          rawDb.execute('PRAGMA synchronous = NORMAL;');
          rawDb.execute('PRAGMA temp_store = MEMORY;');
          rawDb.execute('PRAGMA cache_size = -16000;');
          rawDb.execute('PRAGMA foreign_keys = ON;');
          instance._rawSqliteDb = rawDb;
        },
      ),
    );
    return instance;
  }

  /// Direct synchronous SQLite handle used by deterministic batch seeders
  /// ([DemoDataManagerService]) and synchronous unit tests.
  sqlite.Database get rawDb {
    var db = _rawSqliteDb;
    if (db == null) {
      db = sqlite.sqlite3.openInMemory();
      db.execute('PRAGMA foreign_keys = ON;');
      _rawSqliteDb = db;
    }
    _ensureRawDemoTablesExist(db);
    return db;
  }

  /// Ensures the database is opened and initialized for tests.
  Future<void> initializeDatabase() async {
    await customSelect('SELECT 1').get();
    final _ = rawDb;
  }

  static void _ensureRawDemoTablesExist(sqlite.Database db) {
    db.execute('''
      CREATE TABLE IF NOT EXISTS companies (
        id TEXT PRIMARY KEY NOT NULL,
        code TEXT NOT NULL UNIQUE,
        name_ar TEXT NOT NULL,
        name_en TEXT,
        tax_number TEXT,
        commercial_registration TEXT,
        phone TEXT,
        email TEXT,
        address TEXT,
        base_currency TEXT NOT NULL DEFAULT 'SAR',
        currency_code TEXT DEFAULT 'SAR',
        fiscal_year_start_month INTEGER DEFAULT 1,
        allow_negative_stock INTEGER NOT NULL DEFAULT 1,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY'
      );
      CREATE TABLE IF NOT EXISTS branches (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL,
        code TEXT NOT NULL,
        name_ar TEXT NOT NULL,
        name_en TEXT,
        city TEXT,
        phone TEXT,
        address TEXT,
        invoice_prefix TEXT NOT NULL DEFAULT 'INV',
        is_main_branch INTEGER NOT NULL DEFAULT 0,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER
      );
      CREATE TABLE IF NOT EXISTS warehouses (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL,
        branch_id TEXT NOT NULL,
        code TEXT NOT NULL,
        name_ar TEXT NOT NULL,
        name_en TEXT,
        is_primary_for_branch INTEGER NOT NULL DEFAULT 1,
        is_default_pos_warehouse INTEGER NOT NULL DEFAULT 1,
        allow_negative_stock INTEGER NOT NULL DEFAULT 0,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER
      );
      CREATE TABLE IF NOT EXISTS roles (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL,
        code TEXT NOT NULL,
        name_ar TEXT NOT NULL,
        name_en TEXT,
        is_system_role INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      );
      CREATE TABLE IF NOT EXISTS users (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL,
        default_branch_id TEXT,
        role_id TEXT,
        username TEXT NOT NULL,
        full_name TEXT NOT NULL,
        password_hash TEXT,
        password_salt TEXT,
        pin_hash TEXT,
        is_owner INTEGER NOT NULL DEFAULT 0,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      );
      CREATE TABLE IF NOT EXISTS user_roles (
        user_id TEXT NOT NULL,
        role_id TEXT NOT NULL,
        assigned_at INTEGER NOT NULL,
        PRIMARY KEY (user_id, role_id)
      );
      CREATE TABLE IF NOT EXISTS user_branch_access (
        id TEXT,
        company_id TEXT,
        user_id TEXT NOT NULL,
        branch_id TEXT NOT NULL,
        is_default INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER
      );
      CREATE TABLE IF NOT EXISTS categories (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL,
        parent_id TEXT,
        code TEXT NOT NULL,
        name_ar TEXT NOT NULL,
        name_en TEXT,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY'
      );
      CREATE TABLE IF NOT EXISTS units_of_measure (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL,
        code TEXT NOT NULL,
        name_ar TEXT NOT NULL,
        name_en TEXT,
        allow_decimal_qty INTEGER NOT NULL DEFAULT 0,
        is_decimal_allowed INTEGER NOT NULL DEFAULT 0,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY'
      );
      CREATE TABLE IF NOT EXISTS products (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL,
        category_id TEXT,
        base_unit_id TEXT NOT NULL,
        sku TEXT NOT NULL,
        name_ar TEXT NOT NULL,
        name_en TEXT,
        description TEXT,
        product_type TEXT NOT NULL DEFAULT 'STANDARD',
        track_inventory INTEGER NOT NULL DEFAULT 1,
        has_variants INTEGER NOT NULL DEFAULT 0,
        track_expiry INTEGER NOT NULL DEFAULT 0,
        sale_price_minor INTEGER NOT NULL DEFAULT 0,
        cost_price_minor INTEGER NOT NULL DEFAULT 0,
        average_cost_minor INTEGER NOT NULL DEFAULT 0,
        tax_rate_bps INTEGER NOT NULL DEFAULT 1500,
        is_tax_inclusive INTEGER NOT NULL DEFAULT 1,
        reorder_level_scaled INTEGER NOT NULL DEFAULT 0,
        min_stock_level_scaled INTEGER NOT NULL DEFAULT 0,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY'
      );
      CREATE TABLE IF NOT EXISTS product_barcodes (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL,
        product_id TEXT NOT NULL,
        variant_id TEXT,
        unit_id TEXT,
        barcode TEXT NOT NULL,
        conversion_factor_scaled INTEGER NOT NULL DEFAULT 10000,
        unit_purchase_price_minor INTEGER NOT NULL DEFAULT 0,
        unit_sale_price_minor INTEGER NOT NULL DEFAULT 0,
        is_primary INTEGER NOT NULL DEFAULT 1,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        updated_at INTEGER,
        deleted_at INTEGER,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY'
      );
      CREATE TABLE IF NOT EXISTS product_units (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL,
        product_id TEXT NOT NULL,
        unit_id TEXT NOT NULL,
        conversion_factor_scaled INTEGER NOT NULL DEFAULT 10000,
        sale_price_minor INTEGER NOT NULL DEFAULT 0,
        cost_price_minor INTEGER NOT NULL DEFAULT 0,
        barcode TEXT,
        is_default_sale_unit INTEGER NOT NULL DEFAULT 0,
        is_default_purchase_unit INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      );
      CREATE TABLE IF NOT EXISTS product_variants (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL,
        product_id TEXT NOT NULL,
        variant_code TEXT NOT NULL DEFAULT 'DEFAULT',
        name_ar TEXT,
        name_en TEXT,
        size_label TEXT,
        color_label TEXT,
        attributes_json TEXT NOT NULL DEFAULT '{}',
        purchase_price_minor INTEGER NOT NULL DEFAULT 0,
        sale_price_minor INTEGER NOT NULL DEFAULT 0,
        min_sale_price_minor INTEGER NOT NULL DEFAULT 0,
        wholesale_price_minor INTEGER NOT NULL DEFAULT 0,
        reorder_level_scaled INTEGER NOT NULL DEFAULT 0,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER,
        updated_at INTEGER,
        deleted_at INTEGER,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY'
      );
      CREATE TABLE IF NOT EXISTS stock_balances (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL,
        branch_id TEXT NOT NULL,
        warehouse_id TEXT NOT NULL,
        product_id TEXT NOT NULL,
        variant_id TEXT,
        quantity_on_hand_scaled INTEGER NOT NULL DEFAULT 0,
        reserved_quantity_scaled INTEGER NOT NULL DEFAULT 0,
        weighted_avg_cost_scaled INTEGER NOT NULL DEFAULT 0,
        average_cost_minor INTEGER NOT NULL DEFAULT 0,
        last_movement_at INTEGER,
        updated_at INTEGER NOT NULL,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY'
      );
      CREATE TABLE IF NOT EXISTS stock_movements (id TEXT PRIMARY KEY, company_id TEXT);
      CREATE TABLE IF NOT EXISTS stock_adjustments (id TEXT PRIMARY KEY, company_id TEXT);
      CREATE TABLE IF NOT EXISTS stock_adjustment_lines (id TEXT PRIMARY KEY, company_id TEXT);
      CREATE TABLE IF NOT EXISTS stock_transfers (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL,
        transfer_number TEXT NOT NULL,
        from_branch_id TEXT NOT NULL,
        from_warehouse_id TEXT NOT NULL,
        to_branch_id TEXT NOT NULL,
        to_warehouse_id TEXT NOT NULL,
        status TEXT NOT NULL,
        transfer_date INTEGER NOT NULL,
        notes TEXT,
        created_by TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      );
      CREATE TABLE IF NOT EXISTS stock_transfer_lines (id TEXT PRIMARY KEY, company_id TEXT);
      CREATE TABLE IF NOT EXISTS stock_count_sessions (id TEXT PRIMARY KEY, company_id TEXT);
      CREATE TABLE IF NOT EXISTS stock_count_lines (id TEXT PRIMARY KEY, company_id TEXT);
      CREATE TABLE IF NOT EXISTS cashboxes (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL,
        branch_id TEXT NOT NULL,
        code TEXT NOT NULL,
        name_ar TEXT NOT NULL,
        current_balance_minor INTEGER NOT NULL DEFAULT 0,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      );
      CREATE TABLE IF NOT EXISTS cash_shifts (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL,
        branch_id TEXT NOT NULL,
        cashbox_id TEXT NOT NULL,
        opened_by_user_id TEXT NOT NULL,
        shift_number TEXT NOT NULL,
        status TEXT NOT NULL,
        opened_at INTEGER NOT NULL,
        opening_cash_minor INTEGER NOT NULL DEFAULT 0,
        expected_closing_cash_minor INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      );
      CREATE TABLE IF NOT EXISTS expense_categories (id TEXT PRIMARY KEY, company_id TEXT);
      CREATE TABLE IF NOT EXISTS expenses (id TEXT PRIMARY KEY, company_id TEXT);
      CREATE TABLE IF NOT EXISTS cash_movements (id TEXT PRIMARY KEY, company_id TEXT);
      CREATE TABLE IF NOT EXISTS suppliers (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL,
        code TEXT NOT NULL,
        name_ar TEXT NOT NULL,
        phone TEXT,
        tax_number TEXT,
        current_balance_minor INTEGER NOT NULL DEFAULT 0,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      );
      CREATE TABLE IF NOT EXISTS purchase_invoices (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL,
        branch_id TEXT NOT NULL,
        warehouse_id TEXT NOT NULL,
        supplier_id TEXT NOT NULL,
        invoice_number TEXT NOT NULL,
        status TEXT NOT NULL,
        payment_type TEXT NOT NULL,
        invoice_date INTEGER NOT NULL,
        subtotal_minor INTEGER NOT NULL DEFAULT 0,
        discount_total_minor INTEGER NOT NULL DEFAULT 0,
        tax_total_minor INTEGER NOT NULL DEFAULT 0,
        total_amount_minor INTEGER NOT NULL DEFAULT 0,
        paid_amount_minor INTEGER NOT NULL DEFAULT 0,
        remaining_amount_minor INTEGER NOT NULL DEFAULT 0,
        created_by TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      );
      CREATE TABLE IF NOT EXISTS purchase_invoice_items (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL,
        purchase_invoice_id TEXT NOT NULL,
        product_id TEXT NOT NULL,
        unit_id TEXT NOT NULL,
        quantity_scaled INTEGER NOT NULL,
        base_quantity_scaled INTEGER NOT NULL,
        unit_cost_minor INTEGER NOT NULL,
        discount_amount_minor INTEGER NOT NULL DEFAULT 0,
        tax_amount_minor INTEGER NOT NULL DEFAULT 0,
        line_total_minor INTEGER NOT NULL,
        created_at INTEGER NOT NULL
      );
      CREATE TABLE IF NOT EXISTS supplier_payments (id TEXT PRIMARY KEY, company_id TEXT);
      CREATE TABLE IF NOT EXISTS purchase_returns (id TEXT PRIMARY KEY, company_id TEXT);
      CREATE TABLE IF NOT EXISTS purchase_return_items (id TEXT PRIMARY KEY, company_id TEXT);
      CREATE TABLE IF NOT EXISTS customers (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL,
        branch_id TEXT,
        code TEXT NOT NULL,
        name_ar TEXT NOT NULL,
        name_en TEXT,
        phone TEXT,
        tax_number TEXT,
        credit_limit_minor INTEGER NOT NULL DEFAULT 0,
        current_balance_minor INTEGER NOT NULL DEFAULT 0,
        opening_balance_minor INTEGER NOT NULL DEFAULT 0,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      );
      CREATE TABLE IF NOT EXISTS sales_invoices (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL,
        branch_id TEXT NOT NULL,
        warehouse_id TEXT NOT NULL,
        customer_id TEXT,
        invoice_number TEXT NOT NULL,
        status TEXT NOT NULL,
        payment_type TEXT NOT NULL,
        payment_status TEXT NOT NULL,
        invoice_date INTEGER NOT NULL,
        subtotal_minor INTEGER NOT NULL DEFAULT 0,
        discount_total_minor INTEGER NOT NULL DEFAULT 0,
        tax_total_minor INTEGER NOT NULL DEFAULT 0,
        total_amount_minor INTEGER NOT NULL DEFAULT 0,
        paid_amount_minor INTEGER NOT NULL DEFAULT 0,
        remaining_amount_minor INTEGER NOT NULL DEFAULT 0,
        total_cost_minor INTEGER NOT NULL DEFAULT 0,
        gross_profit_minor INTEGER NOT NULL DEFAULT 0,
        notes TEXT,
        created_by TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      );
      CREATE TABLE IF NOT EXISTS sales_invoice_items (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL,
        sales_invoice_id TEXT NOT NULL,
        product_id TEXT NOT NULL,
        unit_id TEXT NOT NULL,
        quantity_scaled INTEGER NOT NULL,
        base_quantity_scaled INTEGER NOT NULL,
        unit_price_minor INTEGER NOT NULL,
        unit_cost_at_sale_minor INTEGER NOT NULL DEFAULT 0,
        discount_amount_minor INTEGER NOT NULL DEFAULT 0,
        tax_amount_minor INTEGER NOT NULL DEFAULT 0,
        line_total_minor INTEGER NOT NULL,
        line_profit_minor INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL
      );
      CREATE TABLE IF NOT EXISTS sales_payments (id TEXT PRIMARY KEY, company_id TEXT);
      CREATE TABLE IF NOT EXISTS sales_returns (id TEXT PRIMARY KEY, company_id TEXT);
      CREATE TABLE IF NOT EXISTS sales_return_items (id TEXT PRIMARY KEY, company_id TEXT);
      CREATE TABLE IF NOT EXISTS customer_receipts (id TEXT PRIMARY KEY, company_id TEXT);
      CREATE TABLE IF NOT EXISTS customer_ledger_entries (id TEXT PRIMARY KEY, company_id TEXT);
      CREATE TABLE IF NOT EXISTS employees (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL,
        branch_id TEXT NOT NULL,
        employee_code TEXT NOT NULL,
        full_name TEXT NOT NULL,
        phone TEXT,
        job_title TEXT,
        department TEXT,
        hire_date INTEGER,
        salary_type TEXT,
        base_salary_minor INTEGER NOT NULL DEFAULT 0,
        current_balance_minor INTEGER NOT NULL DEFAULT 0,
        status TEXT,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      );
      CREATE TABLE IF NOT EXISTS employee_attendance (id TEXT PRIMARY KEY, company_id TEXT);
      CREATE TABLE IF NOT EXISTS employee_financial_transactions (id TEXT PRIMARY KEY, company_id TEXT);
      CREATE TABLE IF NOT EXISTS recipes (id TEXT PRIMARY KEY, company_id TEXT);
      CREATE TABLE IF NOT EXISTS recipe_ingredients (id TEXT PRIMARY KEY, recipe_id TEXT);
      CREATE TABLE IF NOT EXISTS wastage_records (id TEXT PRIMARY KEY, company_id TEXT);
      CREATE TABLE IF NOT EXISTS dining_sections (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL,
        branch_id TEXT NOT NULL,
        name_ar TEXT NOT NULL,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      );
      CREATE TABLE IF NOT EXISTS dining_tables (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL,
        branch_id TEXT NOT NULL,
        section_id TEXT NOT NULL,
        table_number TEXT NOT NULL,
        seats_capacity INTEGER NOT NULL DEFAULT 4,
        status TEXT NOT NULL DEFAULT 'AVAILABLE',
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      );
      CREATE TABLE IF NOT EXISTS restaurant_orders (id TEXT PRIMARY KEY, company_id TEXT);
      CREATE TABLE IF NOT EXISTS restaurant_order_items (id TEXT PRIMARY KEY, company_id TEXT);
      CREATE TABLE IF NOT EXISTS kitchen_tickets (id TEXT PRIMARY KEY, company_id TEXT);
    ''');
  }

  static QueryExecutor _openDefault() {
    return LazyDatabase(() async {
      Directory appDir;
      try {
        appDir = await getApplicationSupportDirectory();
      } catch (_) {
        final fallbackBase = Platform.environment['LOCALAPPDATA'] ??
            Platform.environment['APPDATA'] ??
            Platform.environment['USERPROFILE'] ??
            Directory.current.path;
        appDir = Directory(p.join(fallbackBase, 'RAWAJ'));
      }
      final dbDir = Directory(p.join(appDir.path, 'BizFlow', 'databases'));
      if (!await dbDir.exists()) {
        await dbDir.create(recursive: true);
      }
      final file = File(p.join(dbDir.path, 'bizflow_foundation.sqlite'));
      return NativeDatabase.createInBackground(
        file,
        setup: (rawDb) {
          rawDb.execute('PRAGMA busy_timeout = 5000;');
          try {
            rawDb.execute('PRAGMA journal_mode = WAL;');
          } catch (_) {
            // Fallback gracefully on filesystems (e.g., FAT32/network shares) without WAL support.
          }
          rawDb.execute('PRAGMA synchronous = NORMAL;');
          rawDb.execute('PRAGMA temp_store = MEMORY;');
          rawDb.execute('PRAGMA cache_size = -16000;');
          rawDb.execute('PRAGMA foreign_keys = ON;');
        },
      );
    });
  }

  @override
  int get schemaVersion => AppConstants.schemaVersion;

  @override
  Iterable<TableInfo<Table, Object?>> get allTables => const [];

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (Migrator m) async {
          await _createAllTables();
        },
        onUpgrade: (Migrator m, int from, int to) async {
          if (from < 2) {
            await _migrateToV2();
          }
          if (from < 3) {
            await _migrateToV3();
          }
          if (from < 4) {
            await _migrateToV4();
          }
          if (from < 5) {
            await _migrateToV5();
          }
          if (from < 6) {
            await _migrateToV6();
          }
          if (from < 7) {
            await _migrateToV7();
          }
          if (from < 8) {
            await _migrateToV8();
          }
          if (from < 9) {
            await _migrateToV9();
          }
          if (from < 10) {
            await _migrateToV10();
          }
          if (from < 11) {
            await _migrateToV11();
          }
          if (from < 12) {
            await _migrateToV12();
          }
          if (from < 13) {
            await _migrateToV13();
          }
        },
        beforeOpen: (details) async {
          await customStatement('PRAGMA foreign_keys = ON;');
          await _createAllTables();
          await _ensureCoreSoftDeleteColumns();
          await _upgradeCatalogAndErpToV12IfNeeded();
        },
      );

  /// Permanently wipes all saved business, demo, and settings records and
  /// restores clean empty schema + immutability triggers for a fresh start.
  Future<void> wipeAllSavedDataToCleanStart() async {
    await customStatement('PRAGMA foreign_keys = OFF;');
    try {
      final triggerRows = await customSelect(
        "SELECT name FROM sqlite_master WHERE type = 'trigger' AND name NOT LIKE 'sqlite_%';",
      ).get();
      for (final row in triggerRows) {
        final trgName = row.read<String>('name');
        await customStatement('DROP TRIGGER IF EXISTS "$trgName";');
      }

      final tableRows = await customSelect(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%';",
      ).get();
      for (final row in tableRows) {
        final tableName = row.read<String>('name');
        await customStatement('DELETE FROM "$tableName";');
      }
    } finally {
      await customStatement('PRAGMA foreign_keys = ON;');
    }
    await _createAllTables();
    await _ensureCoreSoftDeleteColumns();
    await _upgradeCatalogAndErpToV12IfNeeded();
    try {
      await customStatement('VACUUM;');
    } catch (_) {}
  }

  Future<void> _ensureCoreSoftDeleteColumns() async {
    const tablesNeedingDeletedAt = [
      'companies',
      'branches',
      'warehouses',
      'roles',
      'users',
      'categories',
      'units_of_measure',
      'products',
      'product_variants',
      'product_barcodes',
      'customers',
      'suppliers',
    ];
    for (final table in tablesNeedingDeletedAt) {
      try {
        final cols = await customSelect('PRAGMA table_info($table);').get();
        final colNames = cols.map((r) => r.read<String>('name')).toSet();
        if (!colNames.contains('deleted_at')) {
          await customStatement(
            'ALTER TABLE $table ADD COLUMN deleted_at INTEGER;',
          );
        }
      } catch (_) {
        // Ignore if table not present
      }
    }
  }

  Future<void> _createAllTables() async {
    await customStatement('''
      CREATE TABLE IF NOT EXISTS app_settings (
        key TEXT PRIMARY KEY NOT NULL,
        value TEXT NOT NULL,
        updated_at INTEGER NOT NULL
      );
    ''');

    // NOTE (P0-3 fix): this DDL previously diverged from
    // `_ensureRawDemoTablesExist` — `commercial_registration`, `currency_code`,
    // `fiscal_year_start_month`, `phone`, `email` and `address` existed only in
    // the demo DDL, so any writer touching them failed with
    // "table companies has no column named ...". Both definitions are now
    // identical, and `_ensureCompanyProfileColumns` backfills existing DBs.
    await customStatement('''
      CREATE TABLE IF NOT EXISTS companies (
        id TEXT PRIMARY KEY NOT NULL,
        code TEXT NOT NULL UNIQUE,
        name_ar TEXT NOT NULL,
        name_en TEXT,
        tax_number TEXT,
        commercial_registration TEXT,
        phone TEXT,
        email TEXT,
        address TEXT,
        base_currency TEXT NOT NULL DEFAULT 'SAR',
        currency_code TEXT DEFAULT 'SAR',
        fiscal_year_start_month INTEGER DEFAULT 1,
        allow_negative_stock INTEGER NOT NULL DEFAULT 1,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY'
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS branches (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        code TEXT NOT NULL,
        name_ar TEXT NOT NULL,
        name_en TEXT,
        phone TEXT,
        address TEXT,
        invoice_prefix TEXT NOT NULL,
        is_main_branch INTEGER NOT NULL DEFAULT 0,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
        UNIQUE(company_id, id),
        UNIQUE(company_id, code),
        UNIQUE(company_id, invoice_prefix)
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS warehouses (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        branch_id TEXT NOT NULL,
        code TEXT NOT NULL,
        name_ar TEXT NOT NULL,
        name_en TEXT,
        is_default_pos_warehouse INTEGER NOT NULL DEFAULT 0,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
        UNIQUE(company_id, id),
        UNIQUE(company_id, code),
        UNIQUE(company_id, branch_id, id),
        FOREIGN KEY (company_id, branch_id) REFERENCES branches(company_id, id) ON DELETE RESTRICT
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS roles (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        code TEXT NOT NULL,
        name_ar TEXT NOT NULL,
        name_en TEXT NOT NULL,
        is_system_role INTEGER NOT NULL DEFAULT 1,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        UNIQUE(company_id, id),
        UNIQUE(company_id, code)
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS role_permissions (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        role_id TEXT NOT NULL,
        permission_key TEXT NOT NULL,
        is_allowed INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        UNIQUE(role_id, permission_key),
        FOREIGN KEY (company_id, role_id) REFERENCES roles(company_id, id) ON DELETE CASCADE
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS users (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        default_branch_id TEXT,
        role_code TEXT NOT NULL DEFAULT 'OWNER',
        username TEXT NOT NULL,
        full_name TEXT NOT NULL,
        password_hash TEXT NOT NULL,
        password_salt TEXT NOT NULL,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        UNIQUE(company_id, id),
        UNIQUE(company_id, username),
        FOREIGN KEY (company_id, role_code) REFERENCES roles(company_id, code) ON DELETE RESTRICT
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS user_branch_assignments (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        user_id TEXT NOT NULL,
        branch_id TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        UNIQUE(company_id, user_id, branch_id),
        FOREIGN KEY (company_id, user_id) REFERENCES users(company_id, id) ON DELETE CASCADE,
        FOREIGN KEY (company_id, branch_id) REFERENCES branches(company_id, id) ON DELETE CASCADE
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS audit_logs (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        branch_id TEXT,
        actor_user_id TEXT NOT NULL,
        action_key TEXT NOT NULL,
        entity_type TEXT NOT NULL,
        entity_id TEXT NOT NULL,
        details_json TEXT NOT NULL DEFAULT '{}',
        created_at INTEGER NOT NULL
      );
    ''');

    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_audit_company_date ON audit_logs(company_id, created_at DESC);',
    );

    // -------------------------------------------------------------------------
    // SPRINT 3: PRODUCT CATALOG, CATEGORIES, UNITS, VARIANTS & BARCODES
    // -------------------------------------------------------------------------
    await customStatement('''
      CREATE TABLE IF NOT EXISTS categories (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        parent_id TEXT,
        code TEXT NOT NULL,
        name_ar TEXT NOT NULL,
        name_en TEXT,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
        UNIQUE(company_id, id),
        UNIQUE(company_id, code)
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS units_of_measure (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        code TEXT NOT NULL,
        name_ar TEXT NOT NULL,
        name_en TEXT,
        allow_decimal_qty INTEGER NOT NULL DEFAULT 0,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
        UNIQUE(company_id, id),
        UNIQUE(company_id, code)
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS products (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        category_id TEXT,
        base_unit_id TEXT NOT NULL,
        sku TEXT NOT NULL,
        name_ar TEXT NOT NULL,
        name_en TEXT,
        description TEXT,
        image_path TEXT,
        track_inventory INTEGER NOT NULL DEFAULT 1,
        has_variants INTEGER NOT NULL DEFAULT 0,
        track_expiry INTEGER NOT NULL DEFAULT 0,
        tax_rate_bps INTEGER NOT NULL DEFAULT 1500,
        is_tax_inclusive INTEGER NOT NULL DEFAULT 1,
        reorder_level_scaled INTEGER NOT NULL DEFAULT 0,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
        UNIQUE(company_id, id),
        UNIQUE(company_id, sku),
        FOREIGN KEY (company_id, base_unit_id) REFERENCES units_of_measure(company_id, id) ON DELETE RESTRICT
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS product_variants (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        product_id TEXT NOT NULL,
        variant_code TEXT NOT NULL,
        name_ar TEXT NOT NULL,
        name_en TEXT,
        size_label TEXT,
        color_label TEXT,
        attributes_json TEXT NOT NULL DEFAULT '{}',
        purchase_price_minor INTEGER NOT NULL DEFAULT 0,
        sale_price_minor INTEGER NOT NULL DEFAULT 0,
        min_sale_price_minor INTEGER NOT NULL DEFAULT 0,
        wholesale_price_minor INTEGER NOT NULL DEFAULT 0,
        reorder_level_scaled INTEGER NOT NULL DEFAULT 0,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
        UNIQUE(company_id, id),
        UNIQUE(company_id, product_id, variant_code),
        FOREIGN KEY (company_id, product_id) REFERENCES products(company_id, id) ON DELETE CASCADE
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS product_barcodes (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        product_id TEXT NOT NULL,
        variant_id TEXT NOT NULL,
        unit_id TEXT NOT NULL,
        barcode TEXT NOT NULL,
        conversion_factor_scaled INTEGER NOT NULL DEFAULT 10000,
        unit_purchase_price_minor INTEGER NOT NULL DEFAULT 0,
        unit_sale_price_minor INTEGER NOT NULL DEFAULT 0,
        is_primary INTEGER NOT NULL DEFAULT 0,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
        UNIQUE(company_id, barcode),
        FOREIGN KEY (company_id, product_id) REFERENCES products(company_id, id) ON DELETE CASCADE,
        FOREIGN KEY (company_id, variant_id) REFERENCES product_variants(company_id, id) ON DELETE CASCADE,
        FOREIGN KEY (company_id, unit_id) REFERENCES units_of_measure(company_id, id) ON DELETE RESTRICT
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS stock_balances (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        branch_id TEXT NOT NULL,
        warehouse_id TEXT NOT NULL,
        product_id TEXT NOT NULL,
        variant_id TEXT NOT NULL,
        quantity_on_hand_scaled INTEGER NOT NULL DEFAULT 0,
        reserved_quantity_scaled INTEGER NOT NULL DEFAULT 0,
        weighted_avg_cost_scaled INTEGER NOT NULL DEFAULT 0,
        last_movement_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
        UNIQUE(company_id, warehouse_id, variant_id),
        FOREIGN KEY (company_id, warehouse_id) REFERENCES warehouses(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, product_id) REFERENCES products(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, variant_id) REFERENCES product_variants(company_id, id) ON DELETE RESTRICT
      );
    ''');

    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_products_company_search ON products(company_id, is_active, name_ar);',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_product_barcodes_lookup ON product_barcodes(company_id, barcode);',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_stock_balances_branch_wh ON stock_balances(company_id, branch_id, warehouse_id);',
    );

    // -------------------------------------------------------------------------
    // SPRINT 4: INVENTORY MOVEMENTS, STOCKTAKING SESSIONS & STOCK TRANSFERS
    // -------------------------------------------------------------------------
    // Immutable ledger of all inventory movements. Protected by SQLite BEFORE DELETE
    // and BEFORE UPDATE triggers so completed movements can never be deleted or altered.
    await customStatement('''
      CREATE TABLE IF NOT EXISTS stock_movements (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        branch_id TEXT NOT NULL,
        warehouse_id TEXT NOT NULL,
        product_id TEXT NOT NULL,
        variant_id TEXT NOT NULL,
        unit_id TEXT NOT NULL,
        movement_type TEXT NOT NULL,
        conversion_factor_scaled INTEGER NOT NULL DEFAULT 10000,
        entered_quantity_scaled INTEGER NOT NULL,
        quantity_delta_scaled INTEGER NOT NULL,
        balance_before_scaled INTEGER NOT NULL,
        balance_after_scaled INTEGER NOT NULL,
        unit_cost_minor INTEGER NOT NULL DEFAULT 0,
        reference_type TEXT NOT NULL,
        reference_id TEXT,
        idempotency_key TEXT NOT NULL,
        reason_note TEXT,
        actor_user_id TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
        UNIQUE(company_id, idempotency_key),
        FOREIGN KEY (company_id, branch_id) REFERENCES branches(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, warehouse_id) REFERENCES warehouses(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, product_id) REFERENCES products(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, variant_id) REFERENCES product_variants(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, unit_id) REFERENCES units_of_measure(company_id, id) ON DELETE RESTRICT
      );
    ''');

    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_stock_movements_warehouse_date ON stock_movements(company_id, warehouse_id, created_at DESC);',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_stock_movements_variant_date ON stock_movements(company_id, variant_id, created_at DESC);',
    );

    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS trg_prevent_stock_movements_delete
      BEFORE DELETE ON stock_movements
      BEGIN
        SELECT RAISE(ABORT, 'ERR_IMMUTABLE_MOVEMENT: Completed stock movements cannot be deleted.');
      END;
    ''');

    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS trg_prevent_stock_movements_update
      BEFORE UPDATE ON stock_movements
      BEGIN
        SELECT RAISE(ABORT, 'ERR_IMMUTABLE_MOVEMENT: Completed stock movements are immutable and cannot be modified.');
      END;
    ''');

    // Stocktaking sessions (DRAFT -> COMPLETED / CANCELLED)
    await customStatement('''
      CREATE TABLE IF NOT EXISTS stocktaking_sessions (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        branch_id TEXT NOT NULL,
        warehouse_id TEXT NOT NULL,
        session_number TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'DRAFT',
        notes TEXT,
        created_by_user_id TEXT NOT NULL,
        completed_by_user_id TEXT,
        created_at INTEGER NOT NULL,
        completed_at INTEGER,
        updated_at INTEGER NOT NULL,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
        UNIQUE(company_id, id),
        UNIQUE(company_id, session_number),
        FOREIGN KEY (company_id, branch_id) REFERENCES branches(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, warehouse_id) REFERENCES warehouses(company_id, id) ON DELETE RESTRICT
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS stocktaking_lines (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        session_id TEXT NOT NULL,
        product_id TEXT NOT NULL,
        variant_id TEXT NOT NULL,
        expected_qty_scaled INTEGER NOT NULL,
        counted_qty_scaled INTEGER NOT NULL,
        discrepancy_qty_scaled INTEGER NOT NULL,
        reason_note TEXT,
        updated_at INTEGER NOT NULL,
        UNIQUE(company_id, session_id, variant_id),
        FOREIGN KEY (company_id, session_id) REFERENCES stocktaking_sessions(company_id, id) ON DELETE CASCADE,
        FOREIGN KEY (company_id, product_id) REFERENCES products(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, variant_id) REFERENCES product_variants(company_id, id) ON DELETE RESTRICT
      );
    ''');

    // Inter-warehouse and Inter-branch Stock Transfers (DRAFT -> DISPATCHED -> RECEIVED | CANCELLED)
    await customStatement('''
      CREATE TABLE IF NOT EXISTS stock_transfers (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        transfer_number TEXT NOT NULL,
        source_branch_id TEXT NOT NULL,
        source_warehouse_id TEXT NOT NULL,
        destination_branch_id TEXT NOT NULL,
        destination_warehouse_id TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'DRAFT',
        notes TEXT,
        idempotency_key TEXT NOT NULL,
        created_by_user_id TEXT NOT NULL,
        dispatched_by_user_id TEXT,
        received_by_user_id TEXT,
        cancelled_by_user_id TEXT,
        created_at INTEGER NOT NULL,
        dispatched_at INTEGER,
        received_at INTEGER,
        cancelled_at INTEGER,
        updated_at INTEGER NOT NULL,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
        UNIQUE(company_id, id),
        UNIQUE(company_id, transfer_number),
        UNIQUE(company_id, idempotency_key),
        FOREIGN KEY (company_id, source_branch_id) REFERENCES branches(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, source_warehouse_id) REFERENCES warehouses(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, destination_branch_id) REFERENCES branches(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, destination_warehouse_id) REFERENCES warehouses(company_id, id) ON DELETE RESTRICT
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS stock_transfer_items (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        transfer_id TEXT NOT NULL,
        product_id TEXT NOT NULL,
        variant_id TEXT NOT NULL,
        unit_id TEXT NOT NULL,
        conversion_factor_scaled INTEGER NOT NULL DEFAULT 10000,
        unit_quantity_scaled INTEGER NOT NULL,
        base_quantity_scaled INTEGER NOT NULL,
        unit_cost_minor INTEGER NOT NULL DEFAULT 0,
        notes TEXT,
        UNIQUE(company_id, transfer_id, variant_id, unit_id),
        FOREIGN KEY (company_id, transfer_id) REFERENCES stock_transfers(company_id, id) ON DELETE CASCADE,
        FOREIGN KEY (company_id, product_id) REFERENCES products(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, variant_id) REFERENCES product_variants(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, unit_id) REFERENCES units_of_measure(company_id, id) ON DELETE RESTRICT
      );
    ''');

    // -------------------------------------------------------------------------
    // SPRINT 5: POINT OF SALE, SALES INVOICES, RETURNS & CASH MOVEMENTS
    // -------------------------------------------------------------------------
    await customStatement('''
      CREATE TABLE IF NOT EXISTS branch_invoice_sequences (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        branch_id TEXT NOT NULL,
        doc_type TEXT NOT NULL,
        last_number INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL,
        UNIQUE(company_id, branch_id, doc_type),
        FOREIGN KEY (company_id, branch_id) REFERENCES branches(company_id, id) ON DELETE RESTRICT
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS device_invoice_sequences (
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        device_id TEXT NOT NULL,
        last_number INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL,
        UNIQUE(company_id, device_id)
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS customers (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        branch_id TEXT,
        code TEXT NOT NULL,
        name_ar TEXT NOT NULL,
        name_en TEXT,
        phone TEXT,
        email TEXT,
        tax_number TEXT,
        national_address TEXT,
        currency_code TEXT NOT NULL DEFAULT 'SAR',
        credit_limit_minor INTEGER NOT NULL DEFAULT 0,
        opening_balance_minor INTEGER NOT NULL DEFAULT 0,
        total_invoiced_minor INTEGER NOT NULL DEFAULT 0,
        total_returned_minor INTEGER NOT NULL DEFAULT 0,
        total_paid_minor INTEGER NOT NULL DEFAULT 0,
        current_balance_minor INTEGER NOT NULL DEFAULT 0,
        payment_terms_days INTEGER NOT NULL DEFAULT 30,
        loyalty_points INTEGER NOT NULL DEFAULT 0,
        notes TEXT,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
        UNIQUE(company_id, id),
        UNIQUE(company_id, code),
        FOREIGN KEY (company_id, branch_id) REFERENCES branches(company_id, id) ON DELETE RESTRICT
      );
    ''');

    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_customers_company_active ON customers(company_id, is_active, name_ar);',
    );

    await customStatement('''
      CREATE TABLE IF NOT EXISTS sales_invoices (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        branch_id TEXT NOT NULL,
        warehouse_id TEXT NOT NULL,
        invoice_number TEXT NOT NULL,
        invoice_type TEXT NOT NULL DEFAULT 'SALE',
        status TEXT NOT NULL DEFAULT 'COMPLETED',
        original_invoice_id TEXT,
        customer_id TEXT REFERENCES customers(id) ON DELETE RESTRICT,
        customer_name_snapshot TEXT,
        payment_status TEXT NOT NULL DEFAULT 'PAID',
        paid_amount_minor INTEGER NOT NULL DEFAULT 0,
        remaining_amount_minor INTEGER NOT NULL DEFAULT 0,
        due_date INTEGER,
        cashier_user_id TEXT NOT NULL,
        cashier_name_snapshot TEXT NOT NULL,
        voided_by_user_id TEXT,
        void_reason TEXT,
        currency_code TEXT NOT NULL DEFAULT 'SAR',
        subtotal_minor INTEGER NOT NULL DEFAULT 0,
        line_discounts_total_minor INTEGER NOT NULL DEFAULT 0,
        invoice_discount_minor INTEGER NOT NULL DEFAULT 0,
        tax_total_minor INTEGER NOT NULL DEFAULT 0,
        net_total_minor INTEGER NOT NULL DEFAULT 0,
        paid_cash_minor INTEGER NOT NULL DEFAULT 0,
        change_due_minor INTEGER NOT NULL DEFAULT 0,
        idempotency_key TEXT NOT NULL,
        notes TEXT,
        created_at INTEGER NOT NULL,
        voided_at INTEGER,
        updated_at INTEGER NOT NULL,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
        UNIQUE(company_id, id),
        UNIQUE(company_id, invoice_number),
        UNIQUE(company_id, idempotency_key),
        FOREIGN KEY (company_id, branch_id) REFERENCES branches(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, warehouse_id) REFERENCES warehouses(company_id, id) ON DELETE RESTRICT
      );
    ''');

    await _upgradeSalesInvoicesToV11IfNeeded();
    await _ensureDeviceInvoicePrefixColumn();
    await _ensureEmployeeCommissionColumns();
    await _ensureCustomerLoyaltyColumns();

    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_sales_invoices_branch_date ON sales_invoices(company_id, branch_id, created_at DESC);',
    );

    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_sales_invoices_customer_payment ON sales_invoices(company_id, customer_id, payment_status);',
    );

    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS trg_prevent_sales_invoices_delete
      BEFORE DELETE ON sales_invoices
      BEGIN
        SELECT RAISE(ABORT, 'ERR_IMMUTABLE_SALE: Completed sales invoices cannot be deleted.');
      END;
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS sales_invoice_lines (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        invoice_id TEXT NOT NULL,
        original_line_id TEXT,
        product_id TEXT NOT NULL,
        variant_id TEXT NOT NULL,
        unit_id TEXT NOT NULL,
        barcode_snapshot TEXT,
        product_sku_snapshot TEXT NOT NULL,
        product_name_ar_snapshot TEXT NOT NULL,
        variant_name_ar_snapshot TEXT NOT NULL,
        unit_name_ar_snapshot TEXT NOT NULL,
        conversion_factor_scaled INTEGER NOT NULL DEFAULT 10000,
        quantity_scaled INTEGER NOT NULL,
        base_quantity_scaled INTEGER NOT NULL,
        returned_quantity_scaled INTEGER NOT NULL DEFAULT 0,
        unit_price_minor INTEGER NOT NULL,
        unit_cost_minor_snapshot INTEGER NOT NULL DEFAULT 0,
        line_gross_minor INTEGER NOT NULL,
        line_discount_minor INTEGER NOT NULL DEFAULT 0,
        allocated_invoice_discount_minor INTEGER NOT NULL DEFAULT 0,
        tax_rate_bps_snapshot INTEGER NOT NULL DEFAULT 1500,
        is_tax_inclusive_snapshot INTEGER NOT NULL DEFAULT 1,
        line_tax_minor INTEGER NOT NULL DEFAULT 0,
        line_net_minor INTEGER NOT NULL,
        created_at INTEGER NOT NULL,
        FOREIGN KEY (company_id, invoice_id) REFERENCES sales_invoices(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, product_id) REFERENCES products(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, variant_id) REFERENCES product_variants(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, unit_id) REFERENCES units_of_measure(company_id, id) ON DELETE RESTRICT
      );
    ''');

    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS trg_prevent_sales_invoice_lines_delete
      BEFORE DELETE ON sales_invoice_lines
      BEGIN
        SELECT RAISE(ABORT, 'ERR_IMMUTABLE_SALE_LINE: Historical sales invoice lines cannot be deleted.');
      END;
    ''');
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_sales_invoice_lines_invoice ON sales_invoice_lines(company_id, invoice_id);',
    );

    // =========================================================================
    // SPRINT 7 TABLES (Cash Shifts, Expense Categories, Cash Expenses)
    // Created before cash_movements so cash_movements can reference cash_shifts
    // =========================================================================

    await customStatement('''
      CREATE TABLE IF NOT EXISTS cash_shifts (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        branch_id TEXT NOT NULL,
        shift_number TEXT NOT NULL,
        cashier_user_id TEXT NOT NULL,
        cashier_name_snapshot TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'OPEN',
        currency_code TEXT NOT NULL DEFAULT 'SAR',
        opening_cash_minor INTEGER NOT NULL DEFAULT 0,
        expected_cash_minor INTEGER NOT NULL DEFAULT 0,
        counted_cash_minor INTEGER,
        discrepancy_minor INTEGER,
        discrepancy_status TEXT NOT NULL DEFAULT 'NONE',
        discrepancy_review_note TEXT,
        reviewed_by_user_id TEXT,
        reviewed_at INTEGER,
        closed_by_user_id TEXT,
        closing_notes TEXT,
        opening_notes TEXT,
        idempotency_key TEXT NOT NULL,
        close_idempotency_key TEXT,
        opened_at INTEGER NOT NULL,
        closed_at INTEGER,
        updated_at INTEGER NOT NULL,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
        UNIQUE(company_id, id),
        UNIQUE(company_id, shift_number),
        UNIQUE(company_id, idempotency_key),
        FOREIGN KEY (company_id, branch_id) REFERENCES branches(company_id, id) ON DELETE RESTRICT
      );
    ''');

    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_cash_shifts_branch_status ON cash_shifts(company_id, branch_id, status, opened_at DESC);',
    );

    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS trg_prevent_cash_shifts_delete
      BEFORE DELETE ON cash_shifts
      BEGIN
        SELECT RAISE(ABORT, 'ERR_IMMUTABLE_CASH_SHIFT: Cash shifts cannot be deleted.');
      END;
    ''');

    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS trg_prevent_closed_shift_tamper
      BEFORE UPDATE ON cash_shifts
      WHEN OLD.status = 'CLOSED' AND (
        NEW.company_id != OLD.company_id OR
        NEW.branch_id != OLD.branch_id OR
        NEW.shift_number != OLD.shift_number OR
        NEW.cashier_user_id != OLD.cashier_user_id OR
        NEW.status != 'CLOSED' OR
        NEW.opening_cash_minor != OLD.opening_cash_minor OR
        NEW.expected_cash_minor != OLD.expected_cash_minor OR
        IFNULL(NEW.counted_cash_minor, -999999999) != IFNULL(OLD.counted_cash_minor, -999999999) OR
        IFNULL(NEW.discrepancy_minor, -999999999) != IFNULL(OLD.discrepancy_minor, -999999999) OR
        NEW.opened_at != OLD.opened_at OR
        IFNULL(NEW.closed_at, 0) != IFNULL(OLD.closed_at, 0)
      )
      BEGIN
        SELECT RAISE(ABORT, 'ERR_IMMUTABLE_CLOSED_SHIFT: Closed cash shifts cannot be reopened or have their financial figures altered.');
      END;
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS expense_categories (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        code TEXT NOT NULL,
        name_ar TEXT NOT NULL,
        name_en TEXT,
        description TEXT,
        is_system INTEGER NOT NULL DEFAULT 0,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
        UNIQUE(company_id, id),
        UNIQUE(company_id, code)
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS cash_expenses (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        branch_id TEXT NOT NULL,
        shift_id TEXT NOT NULL,
        category_id TEXT NOT NULL,
        category_name_ar_snapshot TEXT NOT NULL,
        expense_number TEXT NOT NULL,
        amount_minor INTEGER NOT NULL,
        currency_code TEXT NOT NULL DEFAULT 'SAR',
        beneficiary_name TEXT,
        reference_number TEXT,
        recorded_by_user_id TEXT NOT NULL,
        idempotency_key TEXT NOT NULL,
        notes TEXT,
        is_reversed INTEGER NOT NULL DEFAULT 0,
        reversed_by_user_id TEXT,
        reversal_reason TEXT,
        reversed_at INTEGER,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
        UNIQUE(company_id, id),
        UNIQUE(company_id, expense_number),
        UNIQUE(company_id, idempotency_key),
        FOREIGN KEY (company_id, branch_id) REFERENCES branches(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, shift_id) REFERENCES cash_shifts(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, category_id) REFERENCES expense_categories(company_id, id) ON DELETE RESTRICT
      );
    ''');

    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_cash_expenses_shift ON cash_expenses(company_id, shift_id, created_at DESC);',
    );

    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS trg_prevent_cash_expenses_delete
      BEFORE DELETE ON cash_expenses
      BEGIN
        SELECT RAISE(ABORT, 'ERR_IMMUTABLE_CASH_EXPENSE: Recorded cash expenses cannot be deleted; use auditable reversal.');
      END;
    ''');

    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS trg_prevent_cash_expenses_tamper
      BEFORE UPDATE ON cash_expenses
      WHEN
        NEW.company_id != OLD.company_id OR
        NEW.branch_id != OLD.branch_id OR
        NEW.shift_id != OLD.shift_id OR
        NEW.category_id != OLD.category_id OR
        NEW.expense_number != OLD.expense_number OR
        NEW.amount_minor != OLD.amount_minor OR
        NEW.recorded_by_user_id != OLD.recorded_by_user_id OR
        (OLD.is_reversed = 1 AND NEW.is_reversed = 0)
      BEGIN
        SELECT RAISE(ABORT, 'ERR_IMMUTABLE_CASH_EXPENSE: Historical cash expense amounts and attribution cannot be altered.');
      END;
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS cash_movements (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        branch_id TEXT NOT NULL,
        shift_id TEXT,
        invoice_id TEXT,
        source_type TEXT NOT NULL DEFAULT 'POS_INVOICE',
        source_id TEXT,
        movement_type TEXT NOT NULL,
        amount_minor INTEGER NOT NULL,
        currency_code TEXT NOT NULL DEFAULT 'SAR',
        cashier_user_id TEXT NOT NULL,
        authorized_by_user_id TEXT,
        idempotency_key TEXT NOT NULL,
        notes TEXT,
        created_at INTEGER NOT NULL,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
        UNIQUE(company_id, idempotency_key),
        FOREIGN KEY (company_id, branch_id) REFERENCES branches(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, shift_id) REFERENCES cash_shifts(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, invoice_id) REFERENCES sales_invoices(company_id, id) ON DELETE RESTRICT
      );
    ''');

    await _upgradeLegacyCashMovementsTableIfNeeded();

    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_cash_movements_shift ON cash_movements(company_id, branch_id, shift_id, created_at DESC);',
    );

    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS trg_prevent_cash_movements_delete
      BEFORE DELETE ON cash_movements
      BEGIN
        SELECT RAISE(ABORT, 'ERR_IMMUTABLE_CASH_MOVEMENT: Completed cash movements cannot be deleted.');
      END;
    ''');

    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS trg_prevent_cash_movements_update
      BEFORE UPDATE ON cash_movements
      WHEN
        NEW.company_id != OLD.company_id OR
        NEW.branch_id != OLD.branch_id OR
        NEW.movement_type != OLD.movement_type OR
        NEW.amount_minor != OLD.amount_minor OR
        NEW.cashier_user_id != OLD.cashier_user_id OR
        IFNULL(NEW.invoice_id, '') != IFNULL(OLD.invoice_id, '')
      BEGIN
        SELECT RAISE(ABORT, 'ERR_IMMUTABLE_CASH_MOVEMENT: Historical cash movements cannot be altered.');
      END;
    ''');

    // =========================================================================
    // SPRINT 6 TABLES (Suppliers, Purchase Invoices, Purchase Lines, Payments)
    // =========================================================================

    await customStatement('''
      CREATE TABLE IF NOT EXISTS suppliers (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        code TEXT NOT NULL,
        name_ar TEXT NOT NULL,
        name_en TEXT,
        phone TEXT,
        email TEXT,
        tax_number TEXT,
        address TEXT,
        currency_code TEXT NOT NULL DEFAULT 'SAR',
        opening_balance_minor INTEGER NOT NULL DEFAULT 0,
        total_invoiced_minor INTEGER NOT NULL DEFAULT 0,
        total_returned_minor INTEGER NOT NULL DEFAULT 0,
        total_paid_minor INTEGER NOT NULL DEFAULT 0,
        current_balance_minor INTEGER NOT NULL DEFAULT 0,
        notes TEXT,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
        UNIQUE(company_id, id),
        UNIQUE(company_id, code)
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS purchase_invoices (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        branch_id TEXT NOT NULL,
        warehouse_id TEXT NOT NULL,
        supplier_id TEXT NOT NULL,
        supplier_name_snapshot TEXT NOT NULL,
        invoice_number TEXT NOT NULL,
        supplier_reference_number TEXT,
        invoice_type TEXT NOT NULL DEFAULT 'PURCHASE',
        status TEXT NOT NULL DEFAULT 'DRAFT',
        original_invoice_id TEXT,
        currency_code TEXT NOT NULL DEFAULT 'SAR',
        subtotal_minor INTEGER NOT NULL DEFAULT 0,
        line_discounts_total_minor INTEGER NOT NULL DEFAULT 0,
        invoice_discount_minor INTEGER NOT NULL DEFAULT 0,
        additional_costs_minor INTEGER NOT NULL DEFAULT 0,
        tax_total_minor INTEGER NOT NULL DEFAULT 0,
        net_total_minor INTEGER NOT NULL DEFAULT 0,
        paid_amount_minor INTEGER NOT NULL DEFAULT 0,
        idempotency_key TEXT NOT NULL,
        receive_idempotency_key TEXT,
        created_by_user_id TEXT NOT NULL,
        received_by_user_id TEXT,
        notes TEXT,
        created_at INTEGER NOT NULL,
        received_at INTEGER,
        updated_at INTEGER NOT NULL,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
        UNIQUE(company_id, id),
        UNIQUE(company_id, invoice_number),
        UNIQUE(company_id, idempotency_key),
        FOREIGN KEY (company_id, branch_id) REFERENCES branches(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, warehouse_id) REFERENCES warehouses(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, supplier_id) REFERENCES suppliers(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, original_invoice_id) REFERENCES purchase_invoices(company_id, id) ON DELETE RESTRICT
      );
    ''');

    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_purchase_invoices_supplier ON purchase_invoices(company_id, supplier_id, created_at DESC);',
    );

    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS trg_prevent_received_purchase_delete
      BEFORE DELETE ON purchase_invoices
      WHEN OLD.status != 'DRAFT'
      BEGIN
        SELECT RAISE(ABORT, 'ERR_IMMUTABLE_PURCHASE: Received purchase invoices and returns cannot be deleted.');
      END;
    ''');

    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS trg_prevent_received_purchase_financial_tamper
      BEFORE UPDATE ON purchase_invoices
      WHEN OLD.status != 'DRAFT' AND (
        NEW.company_id != OLD.company_id OR
        NEW.branch_id != OLD.branch_id OR
        NEW.warehouse_id != OLD.warehouse_id OR
        NEW.supplier_id != OLD.supplier_id OR
        NEW.invoice_number != OLD.invoice_number OR
        NEW.invoice_type != OLD.invoice_type OR
        NEW.subtotal_minor != OLD.subtotal_minor OR
        NEW.line_discounts_total_minor != OLD.line_discounts_total_minor OR
        NEW.invoice_discount_minor != OLD.invoice_discount_minor OR
        NEW.additional_costs_minor != OLD.additional_costs_minor OR
        NEW.tax_total_minor != OLD.tax_total_minor OR
        NEW.net_total_minor != OLD.net_total_minor OR
        NEW.status = 'DRAFT'
      )
      BEGIN
        SELECT RAISE(ABORT, 'ERR_IMMUTABLE_PURCHASE_TOTALS: Financial totals and header attribution of received purchases cannot be altered.');
      END;
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS purchase_invoice_lines (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        invoice_id TEXT NOT NULL,
        original_line_id TEXT,
        product_id TEXT NOT NULL,
        variant_id TEXT NOT NULL,
        unit_id TEXT NOT NULL,
        product_sku_snapshot TEXT NOT NULL,
        product_name_ar_snapshot TEXT NOT NULL,
        variant_name_ar_snapshot TEXT NOT NULL,
        unit_name_ar_snapshot TEXT NOT NULL,
        conversion_factor_scaled INTEGER NOT NULL DEFAULT 10000,
        quantity_scaled INTEGER NOT NULL,
        base_quantity_scaled INTEGER NOT NULL,
        returned_quantity_scaled INTEGER NOT NULL DEFAULT 0,
        unit_cost_minor INTEGER NOT NULL,
        line_gross_minor INTEGER NOT NULL,
        line_discount_minor INTEGER NOT NULL DEFAULT 0,
        allocated_invoice_discount_minor INTEGER NOT NULL DEFAULT 0,
        allocated_landed_cost_minor INTEGER NOT NULL DEFAULT 0,
        effective_base_unit_cost_minor INTEGER NOT NULL DEFAULT 0,
        tax_rate_bps_snapshot INTEGER NOT NULL DEFAULT 1500,
        is_tax_inclusive_snapshot INTEGER NOT NULL DEFAULT 0,
        line_tax_minor INTEGER NOT NULL DEFAULT 0,
        line_net_minor INTEGER NOT NULL,
        created_at INTEGER NOT NULL,
        FOREIGN KEY (company_id, invoice_id) REFERENCES purchase_invoices(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, product_id) REFERENCES products(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, variant_id) REFERENCES product_variants(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, unit_id) REFERENCES units_of_measure(company_id, id) ON DELETE RESTRICT
      );
    ''');

    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS trg_prevent_purchase_invoice_lines_delete
      BEFORE DELETE ON purchase_invoice_lines
      BEGIN
        SELECT RAISE(ABORT, 'ERR_IMMUTABLE_PURCHASE_LINE: Historical purchase invoice lines cannot be deleted.');
      END;
    ''');
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_purchase_invoice_lines_invoice ON purchase_invoice_lines(company_id, invoice_id);',
    );

    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS trg_prevent_purchase_invoice_lines_tamper
      BEFORE UPDATE ON purchase_invoice_lines
      WHEN
        NEW.company_id != OLD.company_id OR
        NEW.invoice_id != OLD.invoice_id OR
        NEW.product_id != OLD.product_id OR
        NEW.variant_id != OLD.variant_id OR
        NEW.unit_id != OLD.unit_id OR
        NEW.quantity_scaled != OLD.quantity_scaled OR
        NEW.base_quantity_scaled != OLD.base_quantity_scaled OR
        NEW.unit_cost_minor != OLD.unit_cost_minor OR
        NEW.line_gross_minor != OLD.line_gross_minor OR
        NEW.line_discount_minor != OLD.line_discount_minor OR
        NEW.allocated_invoice_discount_minor != OLD.allocated_invoice_discount_minor OR
        NEW.allocated_landed_cost_minor != OLD.allocated_landed_cost_minor OR
        NEW.effective_base_unit_cost_minor != OLD.effective_base_unit_cost_minor OR
        NEW.line_tax_minor != OLD.line_tax_minor OR
        NEW.line_net_minor != OLD.line_net_minor OR
        NEW.returned_quantity_scaled < OLD.returned_quantity_scaled OR
        NEW.returned_quantity_scaled > OLD.quantity_scaled
      BEGIN
        SELECT RAISE(ABORT, 'ERR_IMMUTABLE_PURCHASE_LINE: Historical purchase line costs and quantities cannot be altered.');
      END;
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS supplier_payments (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        branch_id TEXT NOT NULL,
        supplier_id TEXT NOT NULL,
        purchase_invoice_id TEXT,
        payment_number TEXT NOT NULL,
        amount_minor INTEGER NOT NULL,
        currency_code TEXT NOT NULL DEFAULT 'SAR',
        payment_method TEXT NOT NULL DEFAULT 'CASH',
        reference_number TEXT,
        idempotency_key TEXT NOT NULL,
        recorded_by_user_id TEXT NOT NULL,
        notes TEXT,
        created_at INTEGER NOT NULL,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
        UNIQUE(company_id, payment_number),
        UNIQUE(company_id, idempotency_key),
        FOREIGN KEY (company_id, branch_id) REFERENCES branches(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, supplier_id) REFERENCES suppliers(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, purchase_invoice_id) REFERENCES purchase_invoices(company_id, id) ON DELETE RESTRICT
      );
    ''');

    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS trg_prevent_supplier_payments_delete
      BEFORE DELETE ON supplier_payments
      BEGIN
        SELECT RAISE(ABORT, 'ERR_IMMUTABLE_SUPPLIER_PAYMENT: Recorded supplier payments cannot be deleted.');
      END;
    ''');

    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS trg_prevent_supplier_payments_update
      BEFORE UPDATE ON supplier_payments
      WHEN
        NEW.company_id != OLD.company_id OR
        NEW.branch_id != OLD.branch_id OR
        NEW.supplier_id != OLD.supplier_id OR
        NEW.payment_number != OLD.payment_number OR
        NEW.amount_minor != OLD.amount_minor OR
        NEW.payment_method != OLD.payment_method OR
        IFNULL(NEW.purchase_invoice_id, '') != IFNULL(OLD.purchase_invoice_id, '')
      BEGIN
        SELECT RAISE(ABORT, 'ERR_IMMUTABLE_SUPPLIER_PAYMENT: Recorded supplier payment amounts and attribution cannot be altered.');
      END;
    ''');

    // =========================================================================
    // SPRINT 9 TABLES (Backup History, Verification & Optional Cloud Sync Meta)
    // =========================================================================
    await customStatement('''
      CREATE TABLE IF NOT EXISTS backup_records (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        backup_number TEXT NOT NULL,
        file_name TEXT NOT NULL,
        local_file_path TEXT NOT NULL,
        storage_target TEXT NOT NULL DEFAULT 'LOCAL',
        status TEXT NOT NULL DEFAULT 'COMPLETED',
        is_encrypted INTEGER NOT NULL DEFAULT 0,
        encryption_algorithm TEXT,
        sha256_checksum TEXT NOT NULL,
        plaintext_sha256_checksum TEXT NOT NULL,
        file_size_bytes INTEGER NOT NULL DEFAULT 0,
        schema_version INTEGER NOT NULL,
        drive_file_id TEXT,
        drive_folder_name TEXT,
        drive_uploaded_at INTEGER,
        integrity_verified INTEGER NOT NULL DEFAULT 0,
        is_pre_restore_safety_backup INTEGER NOT NULL DEFAULT 0,
        error_message TEXT,
        notes TEXT,
        created_by_user_id TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        UNIQUE(company_id, id),
        UNIQUE(company_id, backup_number)
      );
    ''');

    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_backup_records_company_date ON backup_records(company_id, created_at DESC);',
    );

    // =========================================================================
    // SPRINT 10 TABLES (Device Registry, Durable Outbox, Inbox Log, Conflicts)
    // =========================================================================
    await customStatement('''
      CREATE TABLE IF NOT EXISTS registered_devices (
        device_id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        branch_id TEXT NOT NULL,
        device_name TEXT NOT NULL,
        platform TEXT NOT NULL DEFAULT 'WINDOWS',
        app_version TEXT NOT NULL DEFAULT '1.0.0',
        server_base_url TEXT NOT NULL DEFAULT 'https://sync.bizflow.local',
        invoice_prefix TEXT,
        status TEXT NOT NULL DEFAULT 'ACTIVE',
        registered_by_user_id TEXT NOT NULL,
        revoked_by_user_id TEXT,
        revocation_reason TEXT,
        revoked_at INTEGER,
        last_pull_sequence INTEGER NOT NULL DEFAULT 0,
        last_sync_at INTEGER,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        UNIQUE(company_id, device_id),
        FOREIGN KEY (company_id, branch_id) REFERENCES branches(company_id, id) ON DELETE RESTRICT
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS sync_outbox_operations (
        operation_id TEXT PRIMARY KEY NOT NULL,
        idempotency_key TEXT NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        branch_id TEXT NOT NULL,
        source_device_id TEXT NOT NULL,
        actor_user_id TEXT NOT NULL,
        entity_type TEXT NOT NULL,
        entity_id TEXT NOT NULL,
        operation_type TEXT NOT NULL,
        base_sync_version INTEGER NOT NULL DEFAULT 1,
        applied_sync_version INTEGER,
        payload_json TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'PENDING',
        retry_count INTEGER NOT NULL DEFAULT 0,
        next_retry_at_ms INTEGER,
        client_created_at_ms INTEGER NOT NULL,
        server_received_at_ms INTEGER,
        server_sequence INTEGER,
        last_error_code TEXT,
        last_error_message TEXT,
        updated_at_ms INTEGER NOT NULL,
        UNIQUE(company_id, idempotency_key),
        UNIQUE(company_id, operation_id),
        FOREIGN KEY (company_id, branch_id) REFERENCES branches(company_id, id) ON DELETE RESTRICT
      );
    ''');

    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_sync_outbox_pending ON sync_outbox_operations(company_id, status, client_created_at_ms ASC);',
    );

    await customStatement('''
      CREATE TABLE IF NOT EXISTS sync_inbox_applied_events (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        branch_id TEXT NOT NULL,
        server_sequence INTEGER NOT NULL,
        operation_id TEXT NOT NULL,
        idempotency_key TEXT NOT NULL,
        source_device_id TEXT NOT NULL,
        entity_type TEXT NOT NULL,
        entity_id TEXT NOT NULL,
        operation_type TEXT NOT NULL,
        applied_sync_version INTEGER NOT NULL DEFAULT 1,
        client_created_at_ms INTEGER NOT NULL,
        server_received_at_ms INTEGER NOT NULL,
        applied_locally_at_ms INTEGER NOT NULL,
        UNIQUE(company_id, server_sequence),
        UNIQUE(company_id, idempotency_key)
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS sync_conflicts_local (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        branch_id TEXT NOT NULL,
        source_device_id TEXT NOT NULL,
        operation_id TEXT NOT NULL,
        entity_type TEXT NOT NULL,
        entity_id TEXT NOT NULL,
        conflict_code TEXT NOT NULL,
        base_sync_version INTEGER NOT NULL,
        server_sync_version INTEGER NOT NULL,
        client_payload_json TEXT NOT NULL,
        server_payload_json TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'OPEN',
        resolution_strategy TEXT,
        resolved_by_user_id TEXT,
        resolution_notes TEXT,
        client_created_at_ms INTEGER NOT NULL,
        detected_at_ms INTEGER NOT NULL,
        resolved_at_ms INTEGER,
        FOREIGN KEY (company_id, branch_id) REFERENCES branches(company_id, id) ON DELETE RESTRICT
      );
    ''');

    // =========================================================================
    // SPRINT 12 TABLES: RESTAURANT & CAFE OPERATIONS
    // (Tables, Open Orders, Items & Modifiers, KDS, Bill Splits, Recipes & Waste)
    // =========================================================================
    await customStatement('''
      CREATE TABLE IF NOT EXISTS dining_tables (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        branch_id TEXT NOT NULL,
        code TEXT NOT NULL,
        name_ar TEXT NOT NULL,
        section_name_ar TEXT NOT NULL DEFAULT 'الصالة الرئيسية',
        capacity INTEGER NOT NULL DEFAULT 4,
        status TEXT NOT NULL DEFAULT 'AVAILABLE',
        active_order_id TEXT,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
        UNIQUE(company_id, id),
        UNIQUE(company_id, branch_id, code),
        FOREIGN KEY (company_id, branch_id) REFERENCES branches(company_id, id) ON DELETE RESTRICT
      );
    ''');

    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_dining_tables_branch_status ON dining_tables(company_id, branch_id, status);',
    );

    await customStatement('''
      CREATE TABLE IF NOT EXISTS product_recipes (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        product_id TEXT NOT NULL,
        variant_id TEXT NOT NULL,
        name_ar TEXT NOT NULL,
        yield_quantity_scaled INTEGER NOT NULL DEFAULT 10000,
        prep_notes TEXT,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
        UNIQUE(company_id, id),
        UNIQUE(company_id, variant_id),
        FOREIGN KEY (company_id, product_id) REFERENCES products(company_id, id) ON DELETE CASCADE,
        FOREIGN KEY (company_id, variant_id) REFERENCES product_variants(company_id, id) ON DELETE CASCADE
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS product_recipe_ingredients (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        recipe_id TEXT NOT NULL,
        ingredient_product_id TEXT NOT NULL,
        ingredient_variant_id TEXT NOT NULL,
        ingredient_unit_id TEXT NOT NULL,
        conversion_factor_scaled INTEGER NOT NULL DEFAULT 10000,
        quantity_scaled INTEGER NOT NULL,
        wastage_percent_bps INTEGER NOT NULL DEFAULT 0,
        notes TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        UNIQUE(company_id, recipe_id, ingredient_variant_id),
        FOREIGN KEY (company_id, recipe_id) REFERENCES product_recipes(company_id, id) ON DELETE CASCADE,
        FOREIGN KEY (company_id, ingredient_product_id) REFERENCES products(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, ingredient_variant_id) REFERENCES product_variants(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, ingredient_unit_id) REFERENCES units_of_measure(company_id, id) ON DELETE RESTRICT
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS restaurant_orders (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        branch_id TEXT NOT NULL,
        warehouse_id TEXT NOT NULL,
        table_id TEXT,
        order_number TEXT NOT NULL,
        order_type TEXT NOT NULL DEFAULT 'DINE_IN',
        status TEXT NOT NULL DEFAULT 'OPEN',
        guest_count INTEGER NOT NULL DEFAULT 1,
        customer_name TEXT,
        customer_phone TEXT,
        waiter_user_id TEXT NOT NULL,
        waiter_name_snapshot TEXT NOT NULL,
        currency_code TEXT NOT NULL DEFAULT 'SAR',
        subtotal_minor INTEGER NOT NULL DEFAULT 0,
        modifiers_total_minor INTEGER NOT NULL DEFAULT 0,
        discount_minor INTEGER NOT NULL DEFAULT 0,
        tax_total_minor INTEGER NOT NULL DEFAULT 0,
        net_total_minor INTEGER NOT NULL DEFAULT 0,
        paid_amount_minor INTEGER NOT NULL DEFAULT 0,
        estimated_food_cost_minor INTEGER NOT NULL DEFAULT 0,
        merged_into_order_id TEXT,
        cancelled_by_user_id TEXT,
        cancellation_reason TEXT,
        idempotency_key TEXT NOT NULL,
        notes TEXT,
        opened_at INTEGER NOT NULL,
        completed_at INTEGER,
        cancelled_at INTEGER,
        updated_at INTEGER NOT NULL,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
        UNIQUE(company_id, id),
        UNIQUE(company_id, order_number),
        UNIQUE(company_id, idempotency_key),
        FOREIGN KEY (company_id, branch_id) REFERENCES branches(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, warehouse_id) REFERENCES warehouses(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, table_id) REFERENCES dining_tables(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, merged_into_order_id) REFERENCES restaurant_orders(company_id, id) ON DELETE RESTRICT
      );
    ''');

    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_restaurant_orders_branch_status ON restaurant_orders(company_id, branch_id, status, opened_at DESC);',
    );

    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS trg_prevent_restaurant_orders_delete
      BEFORE DELETE ON restaurant_orders
      BEGIN
        SELECT RAISE(ABORT, 'ERR_IMMUTABLE_RESTAURANT_ORDER: Restaurant orders cannot be deleted; use auditable cancellation or merge.');
      END;
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS restaurant_order_items (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        order_id TEXT NOT NULL,
        product_id TEXT NOT NULL,
        variant_id TEXT NOT NULL,
        unit_id TEXT NOT NULL,
        product_sku_snapshot TEXT NOT NULL,
        product_name_ar_snapshot TEXT NOT NULL,
        variant_name_ar_snapshot TEXT NOT NULL,
        unit_name_ar_snapshot TEXT NOT NULL,
        conversion_factor_scaled INTEGER NOT NULL DEFAULT 10000,
        quantity_scaled INTEGER NOT NULL,
        billed_quantity_scaled INTEGER NOT NULL DEFAULT 0,
        unit_price_minor INTEGER NOT NULL,
        modifiers_unit_price_minor INTEGER NOT NULL DEFAULT 0,
        line_discount_minor INTEGER NOT NULL DEFAULT 0,
        tax_rate_bps_snapshot INTEGER NOT NULL DEFAULT 1500,
        is_tax_inclusive_snapshot INTEGER NOT NULL DEFAULT 1,
        line_tax_minor INTEGER NOT NULL DEFAULT 0,
        line_net_minor INTEGER NOT NULL,
        estimated_unit_food_cost_minor INTEGER NOT NULL DEFAULT 0,
        estimated_line_food_cost_minor INTEGER NOT NULL DEFAULT 0,
        kitchen_status TEXT NOT NULL DEFAULT 'PENDING',
        kitchen_station TEXT NOT NULL DEFAULT 'MAIN_KITCHEN',
        special_notes TEXT,
        ingredients_deducted INTEGER NOT NULL DEFAULT 0,
        deduction_idempotency_key TEXT,
        sent_to_kitchen_at INTEGER,
        preparing_started_at INTEGER,
        ready_at INTEGER,
        served_at INTEGER,
        cancelled_at INTEGER,
        cancelled_by_user_id TEXT,
        cancellation_reason TEXT,
        was_wasted_on_cancel INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        UNIQUE(company_id, id),
        FOREIGN KEY (company_id, order_id) REFERENCES restaurant_orders(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, product_id) REFERENCES products(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, variant_id) REFERENCES product_variants(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, unit_id) REFERENCES units_of_measure(company_id, id) ON DELETE RESTRICT
      );
    ''');

    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_restaurant_order_items_order ON restaurant_order_items(company_id, order_id, kitchen_status);',
    );

    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS trg_prevent_restaurant_order_items_delete
      BEFORE DELETE ON restaurant_order_items
      BEGIN
        SELECT RAISE(ABORT, 'ERR_IMMUTABLE_RESTAURANT_ORDER_ITEM: Historical restaurant order items cannot be deleted.');
      END;
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS restaurant_order_item_modifiers (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        order_id TEXT NOT NULL,
        order_item_id TEXT NOT NULL,
        modifier_code TEXT NOT NULL,
        modifier_name_ar TEXT NOT NULL,
        price_delta_minor INTEGER NOT NULL DEFAULT 0,
        ingredient_product_id TEXT,
        ingredient_variant_id TEXT,
        ingredient_unit_id TEXT,
        ingredient_conversion_factor_scaled INTEGER NOT NULL DEFAULT 10000,
        ingredient_quantity_scaled INTEGER NOT NULL DEFAULT 0,
        estimated_modifier_cost_minor INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        FOREIGN KEY (company_id, order_id) REFERENCES restaurant_orders(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, order_item_id) REFERENCES restaurant_order_items(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, ingredient_product_id) REFERENCES products(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, ingredient_variant_id) REFERENCES product_variants(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, ingredient_unit_id) REFERENCES units_of_measure(company_id, id) ON DELETE RESTRICT
      );
    ''');

    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_restaurant_order_item_modifiers_item ON restaurant_order_item_modifiers(company_id, order_id, order_item_id);',
    );

    await customStatement('''
      CREATE TABLE IF NOT EXISTS restaurant_bill_splits (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        branch_id TEXT NOT NULL,
        order_id TEXT NOT NULL,
        sales_invoice_id TEXT NOT NULL,
        split_number TEXT NOT NULL,
        split_label_ar TEXT NOT NULL,
        subtotal_minor INTEGER NOT NULL,
        discount_minor INTEGER NOT NULL DEFAULT 0,
        tax_total_minor INTEGER NOT NULL DEFAULT 0,
        net_total_minor INTEGER NOT NULL,
        paid_cash_minor INTEGER NOT NULL,
        change_due_minor INTEGER NOT NULL DEFAULT 0,
        items_snapshot_json TEXT NOT NULL DEFAULT '[]',
        cashier_user_id TEXT NOT NULL,
        idempotency_key TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        UNIQUE(company_id, id),
        UNIQUE(company_id, split_number),
        UNIQUE(company_id, idempotency_key),
        FOREIGN KEY (company_id, branch_id) REFERENCES branches(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, order_id) REFERENCES restaurant_orders(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, sales_invoice_id) REFERENCES sales_invoices(company_id, id) ON DELETE RESTRICT
      );
    ''');

    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_restaurant_bill_splits_order ON restaurant_bill_splits(company_id, order_id);',
    );

    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS trg_prevent_restaurant_bill_splits_delete
      BEFORE DELETE ON restaurant_bill_splits
      BEGIN
        SELECT RAISE(ABORT, 'ERR_IMMUTABLE_RESTAURANT_BILL_SPLIT: Settled restaurant bill splits cannot be deleted.');
      END;
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS kitchen_waste_records (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        branch_id TEXT NOT NULL,
        warehouse_id TEXT NOT NULL,
        waste_number TEXT NOT NULL,
        waste_type TEXT NOT NULL DEFAULT 'RAW_INGREDIENT',
        order_id TEXT,
        order_item_id TEXT,
        product_id TEXT NOT NULL,
        variant_id TEXT NOT NULL,
        unit_id TEXT NOT NULL,
        product_name_ar_snapshot TEXT NOT NULL,
        conversion_factor_scaled INTEGER NOT NULL DEFAULT 10000,
        quantity_scaled INTEGER NOT NULL,
        total_cost_minor INTEGER NOT NULL DEFAULT 0,
        reason_code TEXT NOT NULL DEFAULT 'SPOILAGE',
        reason_note TEXT,
        recorded_by_user_id TEXT NOT NULL,
        authorized_by_user_id TEXT,
        idempotency_key TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
        UNIQUE(company_id, id),
        UNIQUE(company_id, waste_number),
        UNIQUE(company_id, idempotency_key),
        FOREIGN KEY (company_id, branch_id) REFERENCES branches(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, warehouse_id) REFERENCES warehouses(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, order_id) REFERENCES restaurant_orders(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, order_item_id) REFERENCES restaurant_order_items(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, product_id) REFERENCES products(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, variant_id) REFERENCES product_variants(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, unit_id) REFERENCES units_of_measure(company_id, id) ON DELETE RESTRICT
      );
    ''');

    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_kitchen_waste_branch_date ON kitchen_waste_records(company_id, branch_id, created_at DESC);',
    );

    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS trg_prevent_kitchen_waste_delete
      BEFORE DELETE ON kitchen_waste_records
      BEGIN
        SELECT RAISE(ABORT, 'ERR_IMMUTABLE_KITCHEN_WASTE: Recorded kitchen waste logs cannot be deleted.');
      END;
    ''');

    // =========================================================================
    // SPRINT 13 (SCHEMA V11): CUSTOMERS, RECEIPTS, LEDGER & EMPLOYEES / HR
    // =========================================================================
    await customStatement('''
      CREATE TABLE IF NOT EXISTS customer_receipts (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        branch_id TEXT NOT NULL,
        shift_id TEXT,
        customer_id TEXT NOT NULL,
        sales_invoice_id TEXT,
        cash_movement_id TEXT REFERENCES cash_movements(id) ON DELETE RESTRICT,
        receipt_number TEXT NOT NULL,
        amount_minor INTEGER NOT NULL,
        currency_code TEXT NOT NULL DEFAULT 'SAR',
        payment_method TEXT NOT NULL DEFAULT 'CASH',
        reference_number TEXT,
        recorded_by_user_id TEXT NOT NULL,
        idempotency_key TEXT NOT NULL,
        notes TEXT,
        is_reversed INTEGER NOT NULL DEFAULT 0,
        reversed_by_user_id TEXT,
        reversal_reason TEXT,
        reversed_at INTEGER,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
        UNIQUE(company_id, id),
        UNIQUE(company_id, receipt_number),
        UNIQUE(company_id, idempotency_key),
        FOREIGN KEY (company_id, branch_id) REFERENCES branches(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, shift_id) REFERENCES cash_shifts(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, customer_id) REFERENCES customers(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, sales_invoice_id) REFERENCES sales_invoices(company_id, id) ON DELETE RESTRICT
      );
    ''');

    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_customer_receipts_customer_date ON customer_receipts(company_id, customer_id, created_at DESC);',
    );

    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS trg_prevent_customer_receipts_delete
      BEFORE DELETE ON customer_receipts
      BEGIN
        SELECT RAISE(ABORT, 'ERR_IMMUTABLE_CUSTOMER_RECEIPT: Recorded customer receipts cannot be deleted; use auditable reversal.');
      END;
    ''');

    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS trg_prevent_customer_receipts_tamper
      BEFORE UPDATE ON customer_receipts
      WHEN
        NEW.company_id != OLD.company_id OR
        NEW.branch_id != OLD.branch_id OR
        NEW.customer_id != OLD.customer_id OR
        NEW.receipt_number != OLD.receipt_number OR
        NEW.amount_minor != OLD.amount_minor OR
        NEW.recorded_by_user_id != OLD.recorded_by_user_id OR
        (OLD.is_reversed = 1 AND NEW.is_reversed = 0)
      BEGIN
        SELECT RAISE(ABORT, 'ERR_IMMUTABLE_CUSTOMER_RECEIPT: Historical customer receipt amounts and attribution cannot be altered.');
      END;
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS customer_ledger_entries (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        branch_id TEXT NOT NULL,
        customer_id TEXT NOT NULL,
        entry_type TEXT NOT NULL,
        reference_type TEXT NOT NULL,
        reference_id TEXT NOT NULL,
        reference_number TEXT NOT NULL,
        debit_minor INTEGER NOT NULL DEFAULT 0,
        credit_minor INTEGER NOT NULL DEFAULT 0,
        balance_before_minor INTEGER NOT NULL DEFAULT 0,
        balance_after_minor INTEGER NOT NULL DEFAULT 0,
        currency_code TEXT NOT NULL DEFAULT 'SAR',
        actor_user_id TEXT NOT NULL,
        idempotency_key TEXT NOT NULL,
        notes TEXT,
        created_at INTEGER NOT NULL,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
        UNIQUE(company_id, id),
        UNIQUE(company_id, idempotency_key),
        FOREIGN KEY (company_id, branch_id) REFERENCES branches(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, customer_id) REFERENCES customers(company_id, id) ON DELETE RESTRICT
      );
    ''');

    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_customer_ledger_customer_date ON customer_ledger_entries(company_id, customer_id, created_at DESC);',
    );

    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS trg_prevent_customer_ledger_delete
      BEFORE DELETE ON customer_ledger_entries
      BEGIN
        SELECT RAISE(ABORT, 'ERR_IMMUTABLE_CUSTOMER_LEDGER: Customer ledger entries cannot be deleted.');
      END;
    ''');

    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS trg_prevent_customer_ledger_update
      BEFORE UPDATE ON customer_ledger_entries
      WHEN
        NEW.company_id != OLD.company_id OR
        NEW.branch_id != OLD.branch_id OR
        NEW.customer_id != OLD.customer_id OR
        NEW.entry_type != OLD.entry_type OR
        NEW.reference_type != OLD.reference_type OR
        NEW.reference_id != OLD.reference_id OR
        NEW.debit_minor != OLD.debit_minor OR
        NEW.credit_minor != OLD.credit_minor OR
        NEW.balance_before_minor != OLD.balance_before_minor OR
        NEW.balance_after_minor != OLD.balance_after_minor OR
        NEW.created_at != OLD.created_at
      BEGIN
        SELECT RAISE(ABORT, 'ERR_IMMUTABLE_CUSTOMER_LEDGER: Historical customer ledger financial entries cannot be modified.');
      END;
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS employees (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        branch_id TEXT NOT NULL,
        code TEXT NOT NULL,
        full_name_ar TEXT NOT NULL,
        full_name_en TEXT,
        phone TEXT,
        national_id TEXT,
        job_title_ar TEXT NOT NULL,
        department_ar TEXT,
        employment_type TEXT NOT NULL DEFAULT 'FULL_TIME',
        base_salary_minor INTEGER NOT NULL DEFAULT 0,
        currency_code TEXT NOT NULL DEFAULT 'SAR',
        hire_date INTEGER NOT NULL,
        outstanding_advances_minor INTEGER NOT NULL DEFAULT 0,
        total_advances_minor INTEGER NOT NULL DEFAULT 0,
        total_salaries_paid_minor INTEGER NOT NULL DEFAULT 0,
        linked_user_id TEXT,
        commission_type TEXT NOT NULL DEFAULT 'NONE',
        commission_rate_bps INTEGER NOT NULL DEFAULT 0,
        commission_fixed_minor INTEGER NOT NULL DEFAULT 0,
        is_active INTEGER NOT NULL DEFAULT 1,
        notes TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
        UNIQUE(company_id, id),
        UNIQUE(company_id, code),
        FOREIGN KEY (company_id, branch_id) REFERENCES branches(company_id, id) ON DELETE RESTRICT
      );
    ''');

    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_employees_company_branch ON employees(company_id, branch_id, is_active);',
    );

    await customStatement('''
      CREATE TABLE IF NOT EXISTS employee_commissions (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        branch_id TEXT NOT NULL,
        employee_id TEXT NOT NULL,
        invoice_id TEXT NOT NULL,
        invoice_number TEXT NOT NULL,
        commission_type TEXT NOT NULL,
        rate_bps INTEGER NOT NULL DEFAULT 0,
        fixed_minor INTEGER NOT NULL DEFAULT 0,
        base_amount_minor INTEGER NOT NULL DEFAULT 0,
        item_count INTEGER NOT NULL DEFAULT 0,
        commission_minor INTEGER NOT NULL DEFAULT 0,
        computed_at INTEGER NOT NULL,
        idempotency_key TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'PENDING',
        UNIQUE(company_id, idempotency_key),
        UNIQUE(company_id, invoice_id, employee_id)
      );
    ''');

    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_employee_commissions_employee_date ON employee_commissions(company_id, employee_id, computed_at DESC);',
    );

    // Loyalty points ledger: every change to a customer's balance, so the
    // balance can always be explained and a replayed sale cannot double-count.
    await customStatement('''
      CREATE TABLE IF NOT EXISTS loyalty_point_transactions (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL,
        branch_id TEXT,
        customer_id TEXT NOT NULL,
        invoice_id TEXT,
        invoice_number TEXT,
        transaction_type TEXT NOT NULL DEFAULT 'EARN',
        points_delta INTEGER NOT NULL DEFAULT 0,
        balance_after INTEGER NOT NULL DEFAULT 0,
        net_total_minor INTEGER NOT NULL DEFAULT 0,
        note TEXT,
        computed_at INTEGER NOT NULL,
        idempotency_key TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
        UNIQUE(company_id, idempotency_key)
      );
    ''');
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_loyalty_customer ON loyalty_point_transactions(company_id, customer_id, computed_at DESC);',
    );

    // Delivery reps and their assignments. A rep is a driver the shop hands an
    // invoice to; the assignment is what happened to it.
    await customStatement('''
      CREATE TABLE IF NOT EXISTS delivery_reps (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL,
        branch_id TEXT,
        code TEXT NOT NULL,
        name_ar TEXT NOT NULL,
        phone TEXT,
        vehicle_type TEXT,
        fee_per_delivery_minor INTEGER NOT NULL DEFAULT 0,
        is_active INTEGER NOT NULL DEFAULT 1,
        notes TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
        UNIQUE(company_id, id),
        UNIQUE(company_id, code)
      );
    ''');
    await customStatement('''
      CREATE TABLE IF NOT EXISTS delivery_assignments (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL,
        branch_id TEXT NOT NULL,
        rep_id TEXT NOT NULL,
        invoice_id TEXT,
        invoice_number TEXT NOT NULL,
        customer_name TEXT,
        delivery_address TEXT,
        delivery_fee_minor INTEGER NOT NULL DEFAULT 0,
        status TEXT NOT NULL DEFAULT 'ASSIGNED',
        assigned_at INTEGER NOT NULL,
        delivered_at INTEGER,
        note TEXT,
        idempotency_key TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
        UNIQUE(company_id, id),
        UNIQUE(company_id, idempotency_key)
      );
    ''');
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_delivery_assignments_rep ON delivery_assignments(company_id, rep_id, assigned_at DESC);',
    );

    await customStatement('''
      CREATE TABLE IF NOT EXISTS employee_attendance (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        branch_id TEXT NOT NULL,
        employee_id TEXT NOT NULL,
        attendance_date TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'PRESENT',
        check_in_at INTEGER,
        check_out_at INTEGER,
        worked_minutes INTEGER NOT NULL DEFAULT 480,
        overtime_minutes INTEGER NOT NULL DEFAULT 0,
        recorded_by_user_id TEXT NOT NULL,
        notes TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
        UNIQUE(company_id, id),
        UNIQUE(company_id, employee_id, attendance_date),
        FOREIGN KEY (company_id, branch_id) REFERENCES branches(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, employee_id) REFERENCES employees(company_id, id) ON DELETE RESTRICT
      );
    ''');

    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_employee_attendance_date ON employee_attendance(company_id, branch_id, attendance_date DESC);',
    );

    await customStatement('''
      CREATE TABLE IF NOT EXISTS employee_financial_transactions (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        branch_id TEXT NOT NULL,
        shift_id TEXT,
        employee_id TEXT NOT NULL,
        cash_movement_id TEXT REFERENCES cash_movements(id) ON DELETE RESTRICT,
        transaction_number TEXT NOT NULL,
        transaction_type TEXT NOT NULL,
        amount_minor INTEGER NOT NULL,
        gross_salary_minor INTEGER NOT NULL DEFAULT 0,
        advance_deducted_minor INTEGER NOT NULL DEFAULT 0,
        other_deductions_minor INTEGER NOT NULL DEFAULT 0,
        bonuses_minor INTEGER NOT NULL DEFAULT 0,
        currency_code TEXT NOT NULL DEFAULT 'SAR',
        payment_method TEXT NOT NULL DEFAULT 'CASH',
        period_month TEXT,
        idempotency_key TEXT NOT NULL,
        recorded_by_user_id TEXT NOT NULL,
        notes TEXT,
        is_reversed INTEGER NOT NULL DEFAULT 0,
        reversed_by_user_id TEXT,
        reversal_reason TEXT,
        reversed_at INTEGER,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
        UNIQUE(company_id, id),
        UNIQUE(company_id, transaction_number),
        UNIQUE(company_id, idempotency_key),
        FOREIGN KEY (company_id, branch_id) REFERENCES branches(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, shift_id) REFERENCES cash_shifts(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, employee_id) REFERENCES employees(company_id, id) ON DELETE RESTRICT
      );
    ''');

    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_employee_fin_tx_employee_date ON employee_financial_transactions(company_id, employee_id, created_at DESC);',
    );

    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS trg_prevent_employee_fin_tx_delete
      BEFORE DELETE ON employee_financial_transactions
      BEGIN
        SELECT RAISE(ABORT, 'ERR_IMMUTABLE_EMPLOYEE_TX: Recorded employee financial transactions cannot be deleted.');
      END;
    ''');

    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS trg_prevent_employee_fin_tx_tamper
      BEFORE UPDATE ON employee_financial_transactions
      WHEN
        NEW.company_id != OLD.company_id OR
        NEW.branch_id != OLD.branch_id OR
        NEW.employee_id != OLD.employee_id OR
        NEW.transaction_number != OLD.transaction_number OR
        NEW.transaction_type != OLD.transaction_type OR
        NEW.amount_minor != OLD.amount_minor OR
        NEW.recorded_by_user_id != OLD.recorded_by_user_id OR
        (OLD.is_reversed = 1 AND NEW.is_reversed = 0)
      BEGIN
        SELECT RAISE(ABORT, 'ERR_IMMUTABLE_EMPLOYEE_TX: Historical employee financial transaction amounts and attribution cannot be altered.');
      END;
    ''');

    // =========================================================================
    // SPRINT 15 / SCHEMA V12 TABLES (Branch Credit, Branch Suppliers, Shift Notes)
    // =========================================================================

    await customStatement('''
      CREATE TABLE IF NOT EXISTS branch_credit_settings (
        branch_id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        credit_enabled INTEGER NOT NULL DEFAULT 1,
        default_due_days INTEGER NOT NULL DEFAULT 30,
        require_manager_approval_over_limit INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
        FOREIGN KEY (company_id, branch_id) REFERENCES branches(company_id, id) ON DELETE RESTRICT
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS customer_branch_credit_limits (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        branch_id TEXT NOT NULL,
        customer_id TEXT NOT NULL,
        credit_limit_minor INTEGER NOT NULL DEFAULT 0,
        payment_terms_days INTEGER NOT NULL DEFAULT 30,
        is_credit_allowed INTEGER NOT NULL DEFAULT 1,
        updated_at INTEGER NOT NULL,
        UNIQUE(company_id, branch_id, customer_id),
        FOREIGN KEY (company_id, branch_id) REFERENCES branches(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, customer_id) REFERENCES customers(company_id, id) ON DELETE RESTRICT
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS branch_suppliers (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        branch_id TEXT NOT NULL,
        supplier_id TEXT NOT NULL,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        UNIQUE(company_id, branch_id, supplier_id),
        FOREIGN KEY (company_id, branch_id) REFERENCES branches(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, supplier_id) REFERENCES suppliers(company_id, id) ON DELETE RESTRICT
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS shift_notes (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        branch_id TEXT NOT NULL,
        shift_id TEXT NOT NULL,
        author_user_id TEXT NOT NULL,
        author_name_snapshot TEXT NOT NULL,
        note_text TEXT NOT NULL,
        is_deleted INTEGER NOT NULL DEFAULT 0,
        deleted_by_user_id TEXT,
        deleted_at INTEGER,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
        FOREIGN KEY (company_id, branch_id) REFERENCES branches(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, shift_id) REFERENCES cash_shifts(company_id, id) ON DELETE RESTRICT
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS shift_note_audit_logs (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        branch_id TEXT NOT NULL,
        shift_note_id TEXT NOT NULL,
        shift_id TEXT NOT NULL,
        action_type TEXT NOT NULL,
        actor_user_id TEXT NOT NULL,
        actor_name_snapshot TEXT NOT NULL,
        previous_text TEXT,
        new_text TEXT,
        created_at INTEGER NOT NULL
      );
    ''');

    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS trg_prevent_shift_note_audit_delete
      BEFORE DELETE ON shift_note_audit_logs
      BEGIN
        SELECT RAISE(ABORT, 'ERR_IMMUTABLE_SHIFT_NOTE_AUDIT: Shift note audit logs cannot be deleted.');
      END;
    ''');

    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS trg_prevent_shift_note_audit_update
      BEFORE UPDATE ON shift_note_audit_logs
      BEGIN
        SELECT RAISE(ABORT, 'ERR_IMMUTABLE_SHIFT_NOTE_AUDIT: Shift note audit logs cannot be modified.');
      END;
    ''');

    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_sales_invoices_due_date ON sales_invoices(company_id, due_date, payment_status);',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_shift_notes_shift ON shift_notes(company_id, shift_id, created_at DESC);',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_branch_suppliers_lookup ON branch_suppliers(company_id, branch_id, supplier_id);',
    );

    await _createGrowthTables();
    await _ensureCompanyProfileColumns();

    await _upgradeCatalogAndErpToV12IfNeeded();
  }

  /// Adds company profile columns to databases created before Schema v13.
  /// `CREATE TABLE IF NOT EXISTS` cannot add a column to an existing table, so
  /// every column added to `_createAllTables` also needs a guarded ALTER here.
  Future<void> _ensureCompanyProfileColumns() async {
    try {
      final cols = await customSelect('PRAGMA table_info(companies);').get();
      if (cols.isEmpty) return;
      final existing = cols.map((c) => c.read<String>('name')).toSet();
      const additions = <String, String>{
        'commercial_registration': 'TEXT',
        'phone': 'TEXT',
        'email': 'TEXT',
        'address': 'TEXT',
        'currency_code': "TEXT DEFAULT 'SAR'",
        'fiscal_year_start_month': 'INTEGER DEFAULT 1',
      };
      for (final entry in additions.entries) {
        if (!existing.contains(entry.key)) {
          await customStatement(
            'ALTER TABLE companies ADD COLUMN ${entry.key} ${entry.value};',
          );
        }
      }
    } catch (_) {
      // `companies` does not exist yet on a brand-new database.
    }
  }

  /// Schema v13 tables for the three new modules: coffee roasting, electronic
  /// menu with order follow-up, and license / device binding.
  ///
  /// All tables follow the same conventions as the rest of the schema:
  /// company isolation through composite foreign keys, integer minor units for
  /// money, 1e4 scaled integers for quantities, soft deletes and sync metadata.
  Future<void> _createGrowthTables() async {
    // ---------------------------------------------------------------- roasting
    await customStatement('''
      CREATE TABLE IF NOT EXISTS roast_profiles (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        branch_id TEXT NOT NULL,
        code TEXT NOT NULL,
        name_ar TEXT NOT NULL,
        name_en TEXT,
        roast_level TEXT NOT NULL DEFAULT 'MEDIUM',
        charge_temp_c_milli INTEGER NOT NULL DEFAULT 200000,
        target_drop_temp_c_milli INTEGER NOT NULL DEFAULT 210000,
        target_duration_seconds INTEGER NOT NULL DEFAULT 720,
        target_weight_loss_bps INTEGER NOT NULL DEFAULT 1500,
        notes TEXT,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
        UNIQUE(company_id, id),
        UNIQUE(company_id, code),
        FOREIGN KEY (company_id, branch_id) REFERENCES branches(company_id, id) ON DELETE RESTRICT
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS roast_batches (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        branch_id TEXT NOT NULL,
        warehouse_id TEXT NOT NULL,
        batch_number TEXT NOT NULL,
        profile_id TEXT,
        green_product_id TEXT NOT NULL,
        roasted_product_id TEXT,
        machine_code TEXT,
        operator_user_id TEXT,
        operator_name_snapshot TEXT NOT NULL DEFAULT '',
        status TEXT NOT NULL DEFAULT 'DRAFT',
        charge_temp_c_milli INTEGER,
        drop_temp_c_milli INTEGER,
        started_at INTEGER,
        finished_at INTEGER,
        duration_seconds INTEGER,
        green_weight_scaled INTEGER NOT NULL DEFAULT 0,
        roasted_weight_scaled INTEGER NOT NULL DEFAULT 0,
        weight_loss_scaled INTEGER NOT NULL DEFAULT 0,
        weight_loss_bps INTEGER NOT NULL DEFAULT 0,
        planned_yield_bps INTEGER NOT NULL DEFAULT 0,
        yield_variance_bps INTEGER NOT NULL DEFAULT 0,
        total_cost_minor INTEGER NOT NULL DEFAULT 0,
        cost_per_kg_minor INTEGER NOT NULL DEFAULT 0,
        roast_notes TEXT,
        cupping_score_bps INTEGER,
        stock_applied INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
        UNIQUE(company_id, id),
        UNIQUE(company_id, batch_number),
        FOREIGN KEY (company_id, branch_id) REFERENCES branches(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, warehouse_id) REFERENCES warehouses(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, green_product_id) REFERENCES products(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, profile_id) REFERENCES roast_profiles(company_id, id) ON DELETE RESTRICT
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS roast_batch_inputs (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        batch_id TEXT NOT NULL,
        product_id TEXT NOT NULL,
        quantity_scaled INTEGER NOT NULL DEFAULT 0,
        unit_cost_minor INTEGER NOT NULL DEFAULT 0,
        total_cost_minor INTEGER NOT NULL DEFAULT 0,
        notes TEXT,
        created_at INTEGER NOT NULL,
        UNIQUE(company_id, id),
        FOREIGN KEY (company_id, batch_id) REFERENCES roast_batches(company_id, id) ON DELETE CASCADE,
        FOREIGN KEY (company_id, product_id) REFERENCES products(company_id, id) ON DELETE RESTRICT
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS roast_batch_outputs (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        batch_id TEXT NOT NULL,
        product_id TEXT NOT NULL,
        quantity_scaled INTEGER NOT NULL DEFAULT 0,
        unit_cost_minor INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        UNIQUE(company_id, id),
        FOREIGN KEY (company_id, batch_id) REFERENCES roast_batches(company_id, id) ON DELETE CASCADE,
        FOREIGN KEY (company_id, product_id) REFERENCES products(company_id, id) ON DELETE RESTRICT
      );
    ''');

    // ----------------------------------------------------------- electronic menu
    await customStatement('''
      CREATE TABLE IF NOT EXISTS emenus (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        branch_id TEXT NOT NULL,
        slug TEXT NOT NULL,
        name_ar TEXT NOT NULL,
        name_en TEXT,
        description_ar TEXT,
        description_en TEXT,
        currency_code TEXT NOT NULL DEFAULT 'SAR',
        is_published INTEGER NOT NULL DEFAULT 0,
        accepts_orders INTEGER NOT NULL DEFAULT 1,
        requires_table_number INTEGER NOT NULL DEFAULT 0,
        whatsapp_phone TEXT,
        accent_color TEXT,
        cover_image_path TEXT,
        tax_bps INTEGER NOT NULL DEFAULT 0,
        service_fee_bps INTEGER NOT NULL DEFAULT 0,
        min_order_minor INTEGER NOT NULL DEFAULT 0,
        public_url TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
        UNIQUE(company_id, id),
        UNIQUE(company_id, slug),
        FOREIGN KEY (company_id, branch_id) REFERENCES branches(company_id, id) ON DELETE RESTRICT
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS emenus_sections (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        emenu_id TEXT NOT NULL,
        name_ar TEXT NOT NULL,
        name_en TEXT,
        sort_order INTEGER NOT NULL DEFAULT 0,
        is_visible INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
        UNIQUE(company_id, id),
        FOREIGN KEY (company_id, emenu_id) REFERENCES emenus(company_id, id) ON DELETE CASCADE
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS emenus_items (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        emenu_id TEXT NOT NULL,
        section_id TEXT,
        product_id TEXT,
        name_ar TEXT NOT NULL,
        name_en TEXT,
        description_ar TEXT,
        price_minor INTEGER NOT NULL DEFAULT 0,
        is_available INTEGER NOT NULL DEFAULT 1,
        sort_order INTEGER NOT NULL DEFAULT 0,
        image_path TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
        UNIQUE(company_id, id),
        FOREIGN KEY (company_id, emenu_id) REFERENCES emenus(company_id, id) ON DELETE CASCADE,
        FOREIGN KEY (company_id, section_id) REFERENCES emenus_sections(company_id, id) ON DELETE CASCADE,
        FOREIGN KEY (company_id, product_id) REFERENCES products(company_id, id) ON DELETE RESTRICT
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS emenus_orders (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        branch_id TEXT NOT NULL,
        emenu_id TEXT,
        order_number TEXT NOT NULL,
        channel TEXT NOT NULL DEFAULT 'EMENU',
        order_type TEXT NOT NULL DEFAULT 'TAKEAWAY',
        customer_name TEXT,
        customer_phone TEXT,
        table_number TEXT,
        delivery_address TEXT,
        status TEXT NOT NULL DEFAULT 'NEW',
        payment_status TEXT NOT NULL DEFAULT 'UNPAID',
        payment_method TEXT,
        subtotal_minor INTEGER NOT NULL DEFAULT 0,
        tax_minor INTEGER NOT NULL DEFAULT 0,
        service_fee_minor INTEGER NOT NULL DEFAULT 0,
        delivery_fee_minor INTEGER NOT NULL DEFAULT 0,
        discount_minor INTEGER NOT NULL DEFAULT 0,
        total_minor INTEGER NOT NULL DEFAULT 0,
        notes TEXT,
        rejection_reason TEXT,
        source TEXT NOT NULL DEFAULT 'APP',
        external_ref TEXT,
        accepted_at INTEGER,
        ready_at INTEGER,
        fulfilled_at INTEGER,
        cancelled_at INTEGER,
        sales_invoice_id TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        sync_version INTEGER NOT NULL DEFAULT 1,
        sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
        UNIQUE(company_id, id),
        UNIQUE(company_id, order_number),
        FOREIGN KEY (company_id, branch_id) REFERENCES branches(company_id, id) ON DELETE RESTRICT,
        FOREIGN KEY (company_id, emenu_id) REFERENCES emenus(company_id, id) ON DELETE RESTRICT
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS emenus_order_lines (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        order_id TEXT NOT NULL,
        product_id TEXT,
        item_name_snapshot TEXT NOT NULL,
        quantity_scaled INTEGER NOT NULL DEFAULT 10000,
        unit_price_minor INTEGER NOT NULL DEFAULT 0,
        line_total_minor INTEGER NOT NULL DEFAULT 0,
        notes TEXT,
        created_at INTEGER NOT NULL,
        UNIQUE(company_id, id),
        FOREIGN KEY (company_id, order_id) REFERENCES emenus_orders(company_id, id) ON DELETE CASCADE,
        FOREIGN KEY (company_id, product_id) REFERENCES products(company_id, id) ON DELETE RESTRICT
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS emenus_order_events (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        order_id TEXT NOT NULL,
        from_status TEXT,
        to_status TEXT NOT NULL,
        actor_user_id TEXT,
        actor_name_snapshot TEXT NOT NULL DEFAULT '',
        note TEXT,
        created_at INTEGER NOT NULL,
        UNIQUE(company_id, id),
        FOREIGN KEY (company_id, order_id) REFERENCES emenus_orders(company_id, id) ON DELETE CASCADE
      );
    ''');

    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS trg_prevent_emenus_order_event_update
      BEFORE UPDATE ON emenus_order_events
      BEGIN
        SELECT RAISE(ABORT, 'ERR_IMMUTABLE_EMENU_ORDER_EVENT: Order timeline entries cannot be modified.');
      END;
    ''');

    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS trg_prevent_emenus_order_event_delete
      BEFORE DELETE ON emenus_order_events
      BEGIN
        SELECT RAISE(ABORT, 'ERR_IMMUTABLE_EMENU_ORDER_EVENT: Order timeline entries cannot be deleted.');
      END;
    ''');

    // -------------------------------------------------------- license / devices
    await customStatement('''
      CREATE TABLE IF NOT EXISTS license_state (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL,
        license_key TEXT,
        device_fingerprint TEXT NOT NULL DEFAULT '',
        device_name TEXT,
        device_platform TEXT,
        status TEXT NOT NULL DEFAULT 'UNACTIVATED',
        seats_total INTEGER NOT NULL DEFAULT 1,
        seats_used INTEGER NOT NULL DEFAULT 0,
        activated_at INTEGER,
        last_check_in_at INTEGER,
        grace_days INTEGER NOT NULL DEFAULT 7,
        last_error TEXT,
        server_signature TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        UNIQUE(company_id)
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS license_devices (
        id TEXT PRIMARY KEY NOT NULL,
        company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
        device_fingerprint TEXT NOT NULL,
        device_name TEXT NOT NULL DEFAULT '',
        device_platform TEXT NOT NULL DEFAULT '',
        app_version TEXT NOT NULL DEFAULT '',
        status TEXT NOT NULL DEFAULT 'ACTIVE',
        activated_at INTEGER,
        last_seen_at INTEGER,
        revoked_at INTEGER,
        revocation_reason TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        UNIQUE(company_id, id),
        UNIQUE(company_id, device_fingerprint)
      );
    ''');

    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_roast_batches_company_status ON roast_batches(company_id, status, started_at DESC);',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_emenus_orders_company_status ON emenus_orders(company_id, status, created_at DESC);',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_emenus_items_emenu ON emenus_items(company_id, emenu_id, sort_order);',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_license_devices_company ON license_devices(company_id, status);',
    );
  }

  /// Schema v13 migration: additive only. The new tables are created by
  /// `_createAllTables` (which also runs on every open through `beforeOpen`),
  /// so this migration only backfills rows the new modules need to be usable.
  Future<void> _migrateToV13() async {
    await _createAllTables();

    final now = DateTime.now().millisecondsSinceEpoch;
    final existingCompanies =
        await customSelect('SELECT id, created_at FROM companies').get();
    for (final row in existingCompanies) {
      final companyId = row.read<String>('id');
      // Every company gets a license_state row in UNACTIVATED state so the
      // activation screen has something to write to.
      await customStatement('''
        INSERT INTO license_state (id, company_id, status, seats_total, seats_used, grace_days, created_at, updated_at)
        VALUES (?, ?, 'UNACTIVATED', 1, 0, 7, ?, ?)
        ON CONFLICT(id) DO NOTHING;
      ''', [companyId, companyId, now, now]);
    }
  }

  Future<void> _migrateToV2() async {
    await _createAllTables();
    final existingCompanies =
        await customSelect('SELECT id, created_at FROM companies').get();
    for (final row in existingCompanies) {
      final companyId = row.read<String>('id');
      final createdAt = row.read<int>('created_at');
      await seedSystemRolesForCompany(companyId: companyId, timestamp: createdAt);
    }
  }

  Future<void> _migrateToV3() async {
    await _createAllTables();
    final existingCompanies =
        await customSelect('SELECT id, created_at FROM companies').get();
    for (final row in existingCompanies) {
      final companyId = row.read<String>('id');
      final createdAt = row.read<int>('created_at');
      await seedDefaultUnitsForCompany(companyId: companyId, timestamp: createdAt);
    }
  }

  Future<void> _migrateToV4() async {
    await _createAllTables();
    final existingCompanies =
        await customSelect('SELECT id, created_at FROM companies').get();
    for (final row in existingCompanies) {
      final companyId = row.read<String>('id');
      final createdAt = row.read<int>('created_at');
      await seedSystemRolesForCompany(companyId: companyId, timestamp: createdAt);
    }
  }

  Future<void> _migrateToV5() async {
    await _createAllTables();
    final existingCompanies =
        await customSelect('SELECT id, created_at FROM companies').get();
    for (final row in existingCompanies) {
      final companyId = row.read<String>('id');
      final createdAt = row.read<int>('created_at');
      await seedSystemRolesForCompany(companyId: companyId, timestamp: createdAt);
    }
  }

  Future<void> _migrateToV6() async {
    await _createAllTables();
    final existingCompanies =
        await customSelect('SELECT id, created_at FROM companies').get();
    for (final row in existingCompanies) {
      final companyId = row.read<String>('id');
      final createdAt = row.read<int>('created_at');
      await seedSystemRolesForCompany(companyId: companyId, timestamp: createdAt);
    }
  }

  Future<void> _upgradeLegacyCashMovementsTableIfNeeded() async {
    final cols = await customSelect('PRAGMA table_info(cash_movements);').get();
    if (cols.isEmpty) {
      return;
    }
    final hasShiftId = cols.any((c) => c.read<String>('name') == 'shift_id');
    if (!hasShiftId) {
      await customStatement('''
        CREATE TABLE IF NOT EXISTS cash_shifts (
          id TEXT PRIMARY KEY NOT NULL,
          company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
          branch_id TEXT NOT NULL,
          shift_number TEXT NOT NULL,
          cashier_user_id TEXT NOT NULL,
          cashier_name_snapshot TEXT NOT NULL,
          status TEXT NOT NULL DEFAULT 'OPEN',
          currency_code TEXT NOT NULL DEFAULT 'SAR',
          opening_cash_minor INTEGER NOT NULL DEFAULT 0,
          expected_cash_minor INTEGER NOT NULL DEFAULT 0,
          counted_cash_minor INTEGER,
          discrepancy_minor INTEGER,
          discrepancy_status TEXT NOT NULL DEFAULT 'NONE',
          discrepancy_review_note TEXT,
          reviewed_by_user_id TEXT,
          reviewed_at INTEGER,
          closed_by_user_id TEXT,
          closing_notes TEXT,
          opening_notes TEXT,
          idempotency_key TEXT NOT NULL,
          close_idempotency_key TEXT,
          opened_at INTEGER NOT NULL,
          closed_at INTEGER,
          updated_at INTEGER NOT NULL,
          sync_version INTEGER NOT NULL DEFAULT 1,
          sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
          UNIQUE(company_id, id),
          UNIQUE(company_id, shift_number),
          UNIQUE(company_id, idempotency_key),
          FOREIGN KEY (company_id, branch_id) REFERENCES branches(company_id, id) ON DELETE RESTRICT
        );
      ''');
      await customStatement(
        'DROP TRIGGER IF EXISTS trg_prevent_cash_movements_delete;',
      );
      await customStatement(
        'DROP TRIGGER IF EXISTS trg_prevent_cash_movements_update;',
      );

      await customStatement('''
        CREATE TABLE cash_movements_v7 (
          id TEXT PRIMARY KEY NOT NULL,
          company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
          branch_id TEXT NOT NULL,
          shift_id TEXT,
          invoice_id TEXT,
          source_type TEXT NOT NULL DEFAULT 'POS_INVOICE',
          source_id TEXT,
          movement_type TEXT NOT NULL,
          amount_minor INTEGER NOT NULL,
          currency_code TEXT NOT NULL DEFAULT 'SAR',
          cashier_user_id TEXT NOT NULL,
          authorized_by_user_id TEXT,
          idempotency_key TEXT NOT NULL,
          notes TEXT,
          created_at INTEGER NOT NULL,
          sync_version INTEGER NOT NULL DEFAULT 1,
          sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
          UNIQUE(company_id, idempotency_key),
          FOREIGN KEY (company_id, branch_id) REFERENCES branches(company_id, id) ON DELETE RESTRICT,
          FOREIGN KEY (company_id, shift_id) REFERENCES cash_shifts(company_id, id) ON DELETE RESTRICT,
          FOREIGN KEY (company_id, invoice_id) REFERENCES sales_invoices(company_id, id) ON DELETE RESTRICT
        );
      ''');

      await customStatement('''
        INSERT INTO cash_movements_v7 (
          id, company_id, branch_id, shift_id, invoice_id, source_type, source_id,
          movement_type, amount_minor, currency_code, cashier_user_id,
          authorized_by_user_id, idempotency_key, notes, created_at, sync_version, sync_status
        )
        SELECT
          id, company_id, branch_id, NULL, invoice_id, 'POS_INVOICE', invoice_id,
          movement_type, amount_minor, currency_code, cashier_user_id,
          NULL, idempotency_key, notes, created_at, sync_version, sync_status
        FROM cash_movements;
      ''');

      await customStatement('DROP TABLE cash_movements;');
      await customStatement(
        'ALTER TABLE cash_movements_v7 RENAME TO cash_movements;',
      );
    }
  }

  Future<void> _migrateToV7() async {
    await _upgradeLegacyCashMovementsTableIfNeeded();
    await _createAllTables();

    final existingCompanies =
        await customSelect('SELECT id, created_at FROM companies').get();
    for (final row in existingCompanies) {
      final companyId = row.read<String>('id');
      final createdAt = row.read<int>('created_at');
      await seedSystemRolesForCompany(companyId: companyId, timestamp: createdAt);
    }
  }

  Future<void> _migrateToV8() async {
    await _createAllTables();
    final existingCompanies =
        await customSelect('SELECT id, created_at FROM companies').get();
    for (final row in existingCompanies) {
      final companyId = row.read<String>('id');
      final createdAt = row.read<int>('created_at');
      await seedSystemRolesForCompany(companyId: companyId, timestamp: createdAt);
    }
  }

  Future<void> _migrateToV9() async {
    await _createAllTables();
    final existingCompanies =
        await customSelect('SELECT id, created_at FROM companies').get();
    for (final row in existingCompanies) {
      final companyId = row.read<String>('id');
      final createdAt = row.read<int>('created_at');
      await seedSystemRolesForCompany(companyId: companyId, timestamp: createdAt);
    }
  }

  Future<void> _migrateToV10() async {
    await _createAllTables();
    final existingCompanies =
        await customSelect('SELECT id, created_at FROM companies').get();
    for (final row in existingCompanies) {
      final companyId = row.read<String>('id');
      final createdAt = row.read<int>('created_at');
      await seedSystemRolesForCompany(companyId: companyId, timestamp: createdAt);
      await seedDefaultUnitsForCompany(companyId: companyId, timestamp: createdAt);
    }
  }

  /// Safely upgrades a pre-existing v10 `sales_invoices` table by adding the
  /// Schema v11 customer and payment tracking columns and backfilling existing
  /// cash invoices so `paid_amount_minor = net_total_minor` and `payment_status = 'PAID'`.
  /// Adds `registered_devices.invoice_prefix` to databases created before the
  /// device-assigned invoice prefix existed. The column is nullable: a device
  /// registered earlier simply keeps using the branch prefix until it registers
  /// again.
  Future<void> _ensureDeviceInvoicePrefixColumn() async {
    final cols =
        await customSelect('PRAGMA table_info(registered_devices);').get();
    if (cols.isEmpty) return;
    final names = cols.map((c) => c.read<String>('name')).toSet();
    if (!names.contains('invoice_prefix')) {
      await customStatement(
        'ALTER TABLE registered_devices ADD COLUMN invoice_prefix TEXT;',
      );
    }
  }

  /// Adds the commission and linked-user columns to databases created before
  /// staff sales commission existed. Every column is nullable or defaulted, so
  /// existing employees keep working with no commission.
  /// Adds customers.loyalty_points on databases created before it existed.
  Future<void> _ensureCustomerLoyaltyColumns() async {
    try {
      final columns = await customSelect('PRAGMA table_info(customers);').get();
      final names = columns.map((row) => row.read<String>('name')).toSet();
      if (!names.contains('loyalty_points')) {
        await customStatement(
          'ALTER TABLE customers ADD COLUMN loyalty_points INTEGER NOT NULL DEFAULT 0;',
        );
      }
    } catch (_) {
      // A fresh database already has the column; nothing to do.
    }
  }

  Future<void> _ensureEmployeeCommissionColumns() async {
    final cols = await customSelect('PRAGMA table_info(employees);').get();
    if (cols.isEmpty) return;
    final names = cols.map((c) => c.read<String>('name')).toSet();
    if (!names.contains('linked_user_id')) {
      await customStatement('ALTER TABLE employees ADD COLUMN linked_user_id TEXT;');
    }
    if (!names.contains('commission_type')) {
      await customStatement(
        "ALTER TABLE employees ADD COLUMN commission_type TEXT NOT NULL DEFAULT 'NONE';",
      );
    }
    if (!names.contains('commission_rate_bps')) {
      await customStatement(
        'ALTER TABLE employees ADD COLUMN commission_rate_bps INTEGER NOT NULL DEFAULT 0;',
      );
    }
    if (!names.contains('commission_fixed_minor')) {
      await customStatement(
        'ALTER TABLE employees ADD COLUMN commission_fixed_minor INTEGER NOT NULL DEFAULT 0;',
      );
    }
  }

  Future<void> _upgradeSalesInvoicesToV11IfNeeded() async {
    final cols = await customSelect('PRAGMA table_info(sales_invoices);').get();
    if (cols.isEmpty) {
      return;
    }
    final existingNames = cols.map((c) => c.read<String>('name')).toSet();

    if (!existingNames.contains('customer_id')) {
      await customStatement(
        'ALTER TABLE sales_invoices ADD COLUMN customer_id TEXT REFERENCES customers(id) ON DELETE RESTRICT;',
      );
    }
    if (!existingNames.contains('customer_name_snapshot')) {
      await customStatement(
        'ALTER TABLE sales_invoices ADD COLUMN customer_name_snapshot TEXT;',
      );
    }
    if (!existingNames.contains('payment_status')) {
      await customStatement(
        "ALTER TABLE sales_invoices ADD COLUMN payment_status TEXT NOT NULL DEFAULT 'PAID';",
      );
    }
    // P0-1 fix: add every column BEFORE the backfill. The old order ran an
    // UPDATE that referenced `remaining_amount_minor` before that column was
    // added, which threw `no such column` on any pre-v11 database and aborted
    // the whole upgrade (silently, because the caller swallowed the error).
    if (!existingNames.contains('paid_amount_minor')) {
      await customStatement(
        'ALTER TABLE sales_invoices ADD COLUMN paid_amount_minor INTEGER NOT NULL DEFAULT 0;',
      );
    }
    if (!existingNames.contains('remaining_amount_minor')) {
      await customStatement(
        'ALTER TABLE sales_invoices ADD COLUMN remaining_amount_minor INTEGER NOT NULL DEFAULT 0;',
      );
    }
    if (!existingNames.contains('paid_amount_minor') ||
        !existingNames.contains('payment_status')) {
      // Backfill existing pre-v11 cash sales so paid_amount_minor matches
      // net_total_minor. Runs only when a column was actually missing, so it
      // never rewrites legitimate partial-payment rows on a healthy database.
      await customStatement('''
        UPDATE sales_invoices
        SET paid_amount_minor = net_total_minor,
            payment_status = CASE WHEN status = 'VOIDED' THEN 'VOIDED' ELSE 'PAID' END
        WHERE paid_amount_minor = 0
          AND remaining_amount_minor = 0
          AND net_total_minor > 0;
      ''');
    }
    if (!existingNames.contains('due_date')) {
      await customStatement(
        'ALTER TABLE sales_invoices ADD COLUMN due_date INTEGER;',
      );
    }
  }

  Future<void> _migrateToV11() async {
    await _createAllTables();
    await _upgradeSalesInvoicesToV11IfNeeded();
    final existingCompanies =
        await customSelect('SELECT id, created_at FROM companies').get();
    for (final row in existingCompanies) {
      final companyId = row.read<String>('id');
      final createdAt = row.read<int>('created_at');
      await seedSystemRolesForCompany(companyId: companyId, timestamp: createdAt);
      await seedDefaultUnitsForCompany(companyId: companyId, timestamp: createdAt);
    }
  }

  /// Safely adds Schema v12 columns (`products.image_path`) on existing DBs
  /// upgraded from v11 or earlier without recreating or wiping user data.
  Future<void> _upgradeCatalogAndErpToV12IfNeeded() async {
    try {
      final prodCols = await customSelect('PRAGMA table_info(products);').get();
      if (prodCols.isNotEmpty) {
        final colNames = prodCols.map((c) => c.read<String>('name')).toSet();
        if (!colNames.contains('image_path')) {
          await customStatement(
            'ALTER TABLE products ADD COLUMN image_path TEXT;',
          );
        }
      }
    } catch (_) {
      // Ignore if products table is not yet created
    }
    try {
      await _upgradeSalesInvoicesToV11IfNeeded();
    } catch (_) {}
    try {
      final bcsCols =
          await customSelect('PRAGMA table_info(branch_credit_settings);').get();
      if (bcsCols.isNotEmpty) {
        final bcsNames = bcsCols.map((c) => c.read<String>('name')).toSet();
        if (!bcsNames.contains('require_manager_approval_over_limit')) {
          await customStatement(
            'ALTER TABLE branch_credit_settings ADD COLUMN require_manager_approval_over_limit INTEGER NOT NULL DEFAULT 0;',
          );
        }
      }
    } catch (_) {}
  }

  /// Non-destructive Schema v12 migration:
  /// - Ensures new V12 tables and `products.image_path` exist
  /// - Backfills `branch_credit_settings` defaults for existing active branches
  /// - Backfills `branch_suppliers` for companies with existing suppliers and no branch links yet
  /// - Seeds `pos.credit_sale` permission onto existing Manager/Accountant/Owner roles
  Future<void> _migrateToV12() async {
    await _createAllTables();
    await _upgradeCatalogAndErpToV12IfNeeded();

    final now = DateTime.now().millisecondsSinceEpoch;
    final existingCompanies =
        await customSelect('SELECT id, created_at FROM companies').get();
    for (final row in existingCompanies) {
      final companyId = row.read<String>('id');
      final createdAt = row.read<int>('created_at');
      await seedSystemRolesForCompany(companyId: companyId, timestamp: createdAt);

      // Ensure every existing branch has a branch_credit_settings row
      await customStatement(
        '''
        INSERT INTO branch_credit_settings (
          branch_id, company_id, credit_enabled, default_due_days,
          require_manager_approval_over_limit, updated_at, sync_version, sync_status
        )
        SELECT id, company_id, 1, 30, 0, ?, 1, 'LOCAL_ONLY'
        FROM branches
        WHERE company_id = ?
        ON CONFLICT(branch_id) DO NOTHING;
        ''',
        [now, companyId],
      );

      // Backfill branch_suppliers only if this company has zero links so far
      final linkCountRows = await customSelect(
        'SELECT COUNT(*) AS cnt FROM branch_suppliers WHERE company_id = ?;',
        variables: [Variable.withString(companyId)],
      ).get();
      final existingLinks = linkCountRows.isNotEmpty
          ? (linkCountRows.first.readNullable<int>('cnt') ?? 0)
          : 0;
      if (existingLinks == 0) {
        final branches = await customSelect(
          'SELECT id FROM branches WHERE company_id = ? AND deleted_at IS NULL;',
          variables: [Variable.withString(companyId)],
        ).get();
        final suppliers = await customSelect(
          'SELECT id FROM suppliers WHERE company_id = ? AND deleted_at IS NULL;',
          variables: [Variable.withString(companyId)],
        ).get();
        for (final b in branches) {
          final branchId = b.read<String>('id');
          for (final s in suppliers) {
            final supplierId = s.read<String>('id');
            await customStatement(
              '''
              INSERT OR IGNORE INTO branch_suppliers (
                id, company_id, branch_id, supplier_id, is_active, created_at, updated_at
              ) VALUES (?, ?, ?, ?, 1, ?, ?);
              ''',
              [
                IdGenerator.newUuidV7(),
                companyId,
                branchId,
                supplierId,
                now,
                now,
              ],
            );
          }
        }
      }
    }
  }

  /// Seeds the 5 mandatory initial roles (Owner, Manager, Cashier, Warehouse Keeper, Accountant)
  /// and their default granular permissions for a given [companyId].
  Future<void> seedSystemRolesForCompany({
    required String companyId,
    required int timestamp,
  }) async {
    const initialRoles = [
      (code: RoleCodes.owner, nameAr: 'المالك (Owner)', nameEn: 'Owner'),
      (code: RoleCodes.manager, nameAr: 'مدير (Manager)', nameEn: 'Manager'),
      (code: RoleCodes.cashier, nameAr: 'كاشير (Cashier)', nameEn: 'Cashier'),
      (
        code: RoleCodes.warehouseKeeper,
        nameAr: 'أمين مستودع (Warehouse Keeper)',
        nameEn: 'Warehouse Keeper'
      ),
      (
        code: RoleCodes.accountant,
        nameAr: 'محاسب (Accountant)',
        nameEn: 'Accountant'
      ),
    ];

    for (final role in initialRoles) {
      final existing = await customSelect(
        'SELECT id FROM roles WHERE company_id = ? AND code = ? LIMIT 1;',
        variables: [
          Variable.withString(companyId),
          Variable.withString(role.code),
        ],
      ).get();

      late final String roleId;
      if (existing.isEmpty) {
        roleId = IdGenerator.newUuidV7();
        await customStatement(
          '''
          INSERT INTO roles (
            id, company_id, code, name_ar, name_en, is_system_role, is_active, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, 1, 1, ?, ?);
          ''',
          [
            roleId,
            companyId,
            role.code,
            role.nameAr,
            role.nameEn,
            timestamp,
            timestamp,
          ],
        );
      } else {
        roleId = existing.first.read<String>('id');
      }

      final perms = AuthorizationGuard.defaultPermissionsForRole(role.code);
      for (final permKey in perms) {
        await customStatement(
          '''
          INSERT INTO role_permissions (id, company_id, role_id, permission_key, is_allowed, created_at)
          VALUES (?, ?, ?, ?, 1, ?)
          ON CONFLICT(role_id, permission_key) DO NOTHING;
          ''',
          [
            IdGenerator.newUuidV7(),
            companyId,
            roleId,
            permKey,
            timestamp,
          ],
        );
      }
    }

    await seedDefaultUnitsForCompany(companyId: companyId, timestamp: timestamp);
    await seedDefaultExpenseCategoriesForCompany(
      companyId: companyId,
      timestamp: timestamp,
    );
  }

  /// Seeds standard Units of Measurement (Piece, Box, Carton, Kilogram) for a company.
  Future<void> seedDefaultUnitsForCompany({
    required String companyId,
    required int timestamp,
  }) async {
    const defaultUnits = [
      (code: 'PCS', nameAr: 'قطعة / حبة', nameEn: 'Piece', allowDecimal: 0),
      (code: 'BOX', nameAr: 'علبة / شدة', nameEn: 'Box / Pack', allowDecimal: 0),
      (code: 'CTN', nameAr: 'كرتون', nameEn: 'Carton', allowDecimal: 0),
      (code: 'KG', nameAr: 'كيلوجرام', nameEn: 'Kilogram', allowDecimal: 1),
      (code: 'GRM', nameAr: 'جرام (وصفة)', nameEn: 'Gram', allowDecimal: 1),
      (code: 'LTR', nameAr: 'لتر', nameEn: 'Liter', allowDecimal: 1),
      (code: 'ML', nameAr: 'ملليلتر (وصفة)', nameEn: 'Milliliter', allowDecimal: 1),
    ];

    for (final u in defaultUnits) {
      await customStatement(
        '''
        INSERT INTO units_of_measure (
          id, company_id, code, name_ar, name_en, allow_decimal_qty, is_active, created_at, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?, 1, ?, ?)
        ON CONFLICT(company_id, code) DO NOTHING;
        ''',
        [
          IdGenerator.newUuidV7(),
          companyId,
          u.code,
          u.nameAr,
          u.nameEn,
          u.allowDecimal,
          timestamp,
          timestamp,
        ],
      );
    }
  }

  /// Seeds standard operational Expense Categories for a company.
  Future<void> seedDefaultExpenseCategoriesForCompany({
    required String companyId,
    required int timestamp,
  }) async {
    const defaultCategories = [
      (
        code: 'EXP-OPS',
        nameAr: 'مصاريف تشغيلية وضيافة',
        nameEn: 'Operational & Hospitality'
      ),
      (
        code: 'EXP-UTIL',
        nameAr: 'كهرباء ومياه ومرافق',
        nameEn: 'Utilities'
      ),
      (
        code: 'EXP-MAINT',
        nameAr: 'صيانة وإصلاحات',
        nameEn: 'Maintenance & Repairs'
      ),
      (
        code: 'EXP-TRANS',
        nameAr: 'نقل وشحن ومواصلات',
        nameEn: 'Transport & Delivery'
      ),
      (
        code: 'EXP-MISC',
        nameAr: 'مصروفات نثرية عامة',
        nameEn: 'Petty Cash & Miscellaneous'
      ),
    ];

    for (final cat in defaultCategories) {
      await customStatement(
        '''
        INSERT INTO expense_categories (
          id, company_id, code, name_ar, name_en, is_system, is_active, created_at, updated_at
        ) VALUES (?, ?, ?, ?, ?, 1, 1, ?, ?)
        ON CONFLICT(company_id, code) DO NOTHING;
        ''',
        [
          IdGenerator.newUuidV7(),
          companyId,
          cat.code,
          cat.nameAr,
          cat.nameEn,
          timestamp,
          timestamp,
        ],
      );
    }
  }
}
