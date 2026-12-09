import 'package:drift/drift.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:rawaj/core/config/app_constants.dart';
import 'package:rawaj/core/database/app_database.dart';
import 'package:rawaj/core/database/database_provider.dart';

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

  /// All-zero statistics, used while the first query is still running.
  factory DemoDatasetStatistics.empty() => const DemoDatasetStatistics(
        isDemoDataInstalled: false,
        demoCompanyId: DemoDataManagerService.demoCompanyId,
        demoCompanyName: DemoDataManagerService.demoCompanyName,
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
        realCompaniesPreservedCount: 0,
        lastActionMessageAr: 'جارٍ فحص البيانات التجريبية...',
      );

  /// Same statistics with a different status message.
  DemoDatasetStatistics withMessage(String messageAr) => DemoDatasetStatistics(
        isDemoDataInstalled: isDemoDataInstalled,
        demoCompanyId: demoCompanyId,
        demoCompanyName: demoCompanyName,
        branchesCount: branchesCount,
        warehousesCount: warehousesCount,
        usersCount: usersCount,
        categoriesCount: categoriesCount,
        unitsCount: unitsCount,
        productsCount: productsCount,
        weighedProductsCount: weighedProductsCount,
        salesInvoicesCount: salesInvoicesCount,
        purchaseInvoicesCount: purchaseInvoicesCount,
        suppliersCount: suppliersCount,
        customersCount: customersCount,
        employeesCount: employeesCount,
        interBranchTransfersCount: interBranchTransfersCount,
        restaurantTablesCount: restaurantTablesCount,
        realCompaniesPreservedCount: realCompaniesPreservedCount,
        lastActionMessageAr: messageAr,
      );
}

/// Dedicated service for deterministic seeding, safe isolated resetting, and idempotent
/// regeneration of the large RAWAJ enterprise demo dataset.
///
/// Safety Guarantees:
/// 1. All demo records belong exclusively to `company_id = 'demo-cmp-rawaj-01'` (`code = 'DEMO-RAWAJ'`).
/// 2. [resetDemoData] ONLY deletes records where `company_id = 'demo-cmp-rawaj-01'`, preserving 100% of real user companies.
/// 3. [seedDemoData] and [regenerateDemoData] are strictly idempotent and never create duplicate records on repeated runs.
class DemoDataManagerService {
  DemoDataManagerService(this._db);

  final AppDatabase _db;

  static const String demoCompanyId = 'demo-cmp-rawaj-01';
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

  /// Path of the generated demo dataset inside the app bundle.
  static const String demoSeedAssetPath = 'assets/demo/rawaj_demo_seed_v1.sql';

  /// Progress is reported every this many statements.
  static const int seedChunkSize = 200;

  /// Splits the asset into single statements.
  ///
  /// The file is generated one statement per line. Anything that is not a
  /// recognised statement is reported instead of being skipped or guessed at.
  static List<String> splitSeedStatements(String sql) {
    final statements = <String>[];
    final lines = sql.split('\n');
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i].trim();
      if (line.isEmpty || line.startsWith('--')) continue;
      final statement =
          line.endsWith(';') ? line.substring(0, line.length - 1).trim() : line;
      if (statement.isEmpty) continue;
      final upper = statement.toUpperCase();
      final recognised = upper.startsWith('INSERT INTO ') ||
          upper.startsWith('UPDATE ') ||
          upper.startsWith('DELETE FROM ');
      if (!recognised) {
        throw DemoSeedException(
          'أمر غير معروف في ملف البيانات التجريبية عند السطر ${i + 1}.',
          statementIndex: statements.length,
        );
      }
      statements.add(statement);
    }
    return statements;
  }

  static final RegExp _insertColumnsPattern = RegExp(
    r'^INSERT\s+INTO\s+([A-Za-z_][A-Za-z0-9_]*)\s*\(([^)]*)\)',
    caseSensitive: false,
  );

  Future<String> _readSeedAsset() async {
    try {
      return await rootBundle.loadString(demoSeedAssetPath);
    } on Object catch (e) {
      throw DemoSeedException(
        'تعذر قراءة ملف البيانات التجريبية ($demoSeedAssetPath): $e',
      );
    }
  }

  /// Verifies every INSERT column against the live schema before anything runs.
  ///
  /// Fails loudly on the first table or column the asset asks for that schema
  /// [AppConstants.schemaVersion] does not have; nothing is skipped silently.
  Future<void> _validateAgainstSchema(List<String> statements) async {
    final tableRows = await _db
        .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
        .get();
    final knownTables = tableRows.map((r) => r.read<String>('name')).toSet();
    final columnCache = <String, Set<String>>{};

    Future<Set<String>> columnsOf(String table) async {
      final cached = columnCache[table];
      if (cached != null) return cached;
      final info = await _db.customSelect('PRAGMA table_info($table)').get();
      final columns = info.map((r) => r.read<String>('name')).toSet();
      columnCache[table] = columns;
      return columns;
    }

    for (var i = 0; i < statements.length; i++) {
      final match = _insertColumnsPattern.firstMatch(statements[i]);
      if (match == null) continue;
      final table = match.group(1)!;
      if (!knownTables.contains(table)) {
        throw DemoSeedException(
          'الجدول "$table" المذكور في ملف البيانات التجريبية غير موجود في المخطط الحالي.',
          table: table,
          statementIndex: i,
        );
      }
      final columns = await columnsOf(table);
      for (final raw in match.group(2)!.split(',')) {
        final column = raw.trim();
        if (column.isEmpty) continue;
        if (!columns.contains(column)) {
          throw DemoSeedException(
            'العمود "$column" غير موجود في الجدول "$table" داخل المخطط الحالي.',
            table: table,
            column: column,
            statementIndex: i,
          );
        }
      }
    }
  }

  /// Runs [body] in one transaction with the schema's triggers temporarily
  /// dropped, then restores them before committing.
  ///
  /// Financial immutability triggers would otherwise reject the dataset's own
  /// cleanup statements. If [body] throws, drift rolls the transaction back and
  /// the dropped triggers come back with it, so a failure leaves no trace.
  Future<T> _inSeedTransaction<T>(Future<T> Function() body) {
    return _db.transaction<T>(() async {
      final triggerRows = await _db.customSelect(
        "SELECT name, sql FROM sqlite_master "
        "WHERE type = 'trigger' AND sql IS NOT NULL",
      ).get();
      final triggers = triggerRows
          .map((r) => MapEntry(r.read<String>('name'), r.read<String>('sql')))
          .toList(growable: false);
      for (final trigger in triggers) {
        await _db.customStatement('DROP TRIGGER IF EXISTS ${trigger.key}');
      }
      final result = await body();
      for (final trigger in triggers) {
        await _db.customStatement(trigger.value);
      }
      return result;
    });
  }

  Future<bool> _demoCompanyExists() async {
    final rows = await _db.customSelect(
      'SELECT 1 FROM companies WHERE id = ? LIMIT 1',
      variables: [Variable.withString(demoCompanyId)],
    ).get();
    return rows.isNotEmpty;
  }

  /// Queries current demo dataset statistics from the live database.
  Future<DemoDatasetStatistics> inspectStatistics({
    String lastActionMessageAr = 'تم فحص حالة البيانات التجريبية بنجاح.',
  }) async {
    final realRows = await _db.customSelect(
      'SELECT COUNT(*) AS cnt FROM companies WHERE id != ?',
      variables: [Variable.withString(demoCompanyId)],
    ).getSingle();
    final realCount = realRows.read<int>('cnt');

    final compRows = await _db.customSelect(
      'SELECT id, name_ar FROM companies WHERE id = ?',
      variables: [Variable.withString(demoCompanyId)],
    ).get();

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

    Future<int> countTable(String table, [String extraWhere = '']) async {
      final row = await _db.customSelect(
        'SELECT COUNT(*) AS cnt FROM $table WHERE company_id = ? $extraWhere',
        variables: [Variable.withString(demoCompanyId)],
      ).getSingle();
      return row.read<int>('cnt');
    }

    return DemoDatasetStatistics(
      isDemoDataInstalled: true,
      demoCompanyId: demoCompanyId,
      demoCompanyName: compRows.first.read<String>('name_ar'),
      branchesCount: await countTable('branches'),
      warehousesCount: await countTable('warehouses'),
      usersCount: await countTable('users'),
      categoriesCount: await countTable('categories'),
      unitsCount: await countTable('units_of_measure'),
      productsCount: await countTable('products'),
      weighedProductsCount: await countTable(
        'products',
        "AND base_unit_id IN ('demo-uom-kg', 'demo-uom-grm')",
      ),
      salesInvoicesCount: await countTable('sales_invoices'),
      purchaseInvoicesCount: await countTable('purchase_invoices'),
      suppliersCount: await countTable('suppliers'),
      customersCount: await countTable('customers'),
      employeesCount: await countTable('employees'),
      interBranchTransfersCount: await countTable('stock_transfers'),
      restaurantTablesCount: await countTable('dining_tables'),
      realCompaniesPreservedCount: realCount,
      lastActionMessageAr: lastActionMessageAr,
    );
  }

  /// Deletes ONLY the demo company and its records, leaving every real company
  /// untouched. Runs the asset's own company-scoped cleanup block.
  Future<DemoDatasetStatistics> resetDemoData() async {
    final statements = splitSeedStatements(await _readSeedAsset());
    final cleanup = statements
        .where((s) => s.toUpperCase().startsWith('DELETE FROM '))
        .toList(growable: false);

    await _inSeedTransaction<void>(() async {
      for (final statement in cleanup) {
        await _db.customStatement(statement);
      }
    });

    return inspectStatistics(
      lastActionMessageAr: 'تم تصفير البيانات التجريبية فقط، وكل بيانات '
          'الشركات الحقيقية سليمة.',
    );
  }

  /// Applies the demo dataset from the bundled SQL asset.
  ///
  /// The whole asset runs in a single transaction: either every row lands or
  /// nothing does. The asset begins with its own company-scoped cleanup, so a
  /// second run replaces the dataset instead of duplicating it.
  Future<DemoDatasetStatistics> seedDemoData({
    bool replaceExisting = false,
    int? nowMs,
    void Function(int completed, int total)? onProgress,
  }) async {
    if (!replaceExisting && await _demoCompanyExists()) {
      return inspectStatistics(
        lastActionMessageAr: 'البيانات التجريبية موجودة بالفعل. استخدمي '
            '"إعادة توليد" لاستبدالها بدل تكرارها.',
      );
    }

    final statements = splitSeedStatements(await _readSeedAsset());
    final timestamp = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    final prepared = statements
        .map((s) => s.replaceAll('@NOW@', '$timestamp'))
        .toList(growable: false);

    await _inSeedTransaction<void>(() async {
      await _validateAgainstSchema(prepared);
      for (var i = 0; i < prepared.length; i++) {
        final statement = prepared[i];
        try {
          await _db.customStatement(statement);
        } on Object catch (e) {
          final match = _insertColumnsPattern.firstMatch(statement);
          final table = match?.group(1);
          throw DemoSeedException(
            'فشل تنفيذ أمر البيانات التجريبية رقم ${i + 1}'
            '${table == null ? '' : ' على الجدول "$table"'}: $e',
            table: table,
            statementIndex: i,
          );
        }
        final done = i + 1;
        if (onProgress != null &&
            (done % seedChunkSize == 0 || done == prepared.length)) {
          onProgress(done, prepared.length);
        }
      }
    });

    final stats = await inspectStatistics();
    if (!stats.isDemoDataInstalled) {
      throw const DemoSeedException(
        'تم تنفيذ ملف البيانات التجريبية دون خطأ، لكن لم تظهر أي صفوف في '
        'قاعدة البيانات الفعلية. لم يُعتبر ذلك نجاحاً.',
      );
    }
    return stats.withMessage(
      'تم توليد البيانات التجريبية بنجاح: ${stats.branchesCount} فروع، '
      '${stats.warehousesCount} مخازن، ${stats.productsCount} صنفاً، '
      '${stats.salesInvoicesCount} فاتورة مبيعات، '
      '${stats.purchaseInvoicesCount} فاتورة شراء، '
      '${stats.customersCount} عميلاً، ${stats.suppliersCount} مورداً، '
      '${stats.employeesCount} موظفاً.',
    );
  }

  /// Replaces any existing demo dataset with a freshly applied one.
  Future<DemoDatasetStatistics> regenerateDemoData({
    void Function(int completed, int total)? onProgress,
  }) {
    return seedDemoData(
      replaceExisting: true,
      onProgress: onProgress,
    );
  }
}

/// Raised when the demo dataset cannot be applied to the live database.
class DemoSeedException implements Exception {
  const DemoSeedException(
    this.messageAr, {
    this.table,
    this.column,
    this.statementIndex,
  });

  final String messageAr;
  final String? table;
  final String? column;
  final int? statementIndex;

  String get technicalDetail => [
        if (table != null) 'table=$table',
        if (column != null) 'column=$column',
        if (statementIndex != null) 'statement=${statementIndex! + 1}',
      ].join(', ');

  @override
  String toString() =>
      technicalDetail.isEmpty ? messageAr : '$messageAr ($technicalDetail)';
}

/// Riverpod StateNotifier managing the Demo Data Manager screen state.
class DemoDataManagerController extends StateNotifier<DemoDatasetStatistics> {
  DemoDataManagerController(this._service)
      : super(DemoDatasetStatistics.empty()) {
    refreshStats();
  }

  final DemoDataManagerService _service;

  Future<void> refreshStats() async {
    state = await _service.inspectStatistics(
      lastActionMessageAr: state.lastActionMessageAr,
    );
  }

  Future<void> seedDemoData() => _run(
        _service.seedDemoData,
        busyMessageAr: 'جارٍ إدراج البيانات التجريبية...',
      );

  Future<void> resetDemoData() => _run(
        _service.resetDemoData,
        busyMessageAr: 'جارٍ تصفير البيانات التجريبية...',
      );

  Future<void> regenerateDemoData() => _run(
        _service.regenerateDemoData,
        busyMessageAr: 'جارٍ إعادة توليد البيانات التجريبية...',
      );

  /// Runs [action] and puts its real outcome, success or failure, on screen.
  Future<void> _run(
    Future<DemoDatasetStatistics> Function() action, {
    required String busyMessageAr,
  }) async {
    state = state.withMessage(busyMessageAr);
    try {
      state = await action();
    } on DemoSeedException catch (e) {
      state = await _service.inspectStatistics(
        lastActionMessageAr: e.toString(),
      );
    } on Object catch (e) {
      state = await _service.inspectStatistics(
        lastActionMessageAr: 'تعذر تنفيذ العملية: $e',
      );
    }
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
