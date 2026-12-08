import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'package:bizflow/core/database/app_database.dart';
import 'package:bizflow/core/database/database_provider.dart';

/// Result of a full device reset.
class DeviceWipeReport {
  const DeviceWipeReport({
    required this.tablesCleared,
    required this.rowsDeleted,
    required this.filesDeleted,
    required this.bytesFreed,
    required this.preservedSettingsKeys,
    required this.preservedLicenceTables,
    required this.licensingPreserved,
    required this.durationMs,
    required this.messageAr,
  });

  final int tablesCleared;
  final int rowsDeleted;
  final int filesDeleted;
  final int bytesFreed;
  final List<String> preservedSettingsKeys;
  final List<String> preservedLicenceTables;
  final bool licensingPreserved;
  final int durationMs;
  final String messageAr;

  String toArabicLines() {
    final buffer = StringBuffer()
      ..writeln('تم مسح بيانات الجهاز.')
      ..writeln('الجداول الممسوحة: $tablesCleared')
      ..writeln('السجلات المحذوفة: $rowsDeleted')
      ..writeln('الملفات المحذوفة: $filesDeleted (${(bytesFreed / 1048576).toStringAsFixed(2)} ميجابايت)')
      ..writeln('المدة: ${(durationMs / 1000).toStringAsFixed(2)} ثانية');
    if (licensingPreserved) {
      buffer.writeln('تم الحفاظ على حالة الترخيص: '
          '${preservedSettingsKeys.length} مفتاح إعدادات و'
          '${preservedLicenceTables.length} جدول ترخيص.');
    } else {
      buffer.writeln('تحذير: تم مسح حالة الترخيص أيضاً (مسح كامل).');
    }
    return buffer.toString();
  }
}

/// Result of seeding the large demo dataset.
class DemoSeedReport {
  const DemoSeedReport({
    required this.statements,
    required this.tableCounts,
    required this.checks,
    required this.durationMs,
    required this.messageAr,
  });

  final int statements;
  final Map<String, int> tableCounts;
  final List<String> checks;
  final int durationMs;
  final String messageAr;

  String toArabicLines() {
    final buffer = StringBuffer()
      ..writeln('تم تحميل البيانات التجريبية.')
      ..writeln('عدد الأوامر المنفذة: $statements')
      ..writeln('المدة: ${(durationMs / 1000).toStringAsFixed(2)} ثانية')
      ..writeln('الإجماليات:');
    for (final entry in tableCounts.entries) {
      buffer.writeln('  - ${entry.key}: ${entry.value}');
    }
    buffer.writeln('فحوص الاتساق:');
    for (final check in checks) {
      buffer.writeln('  - $check');
    }
    return buffer.toString();
  }
}

class _TableSnapshot {
  _TableSnapshot(this.table, this.columns, this.rows);

  final String table;
  final List<String> columns;
  final List<Map<String, dynamic>> rows;
}

/// The licensing state copied out before a wipe and written back after it.
class _Preservation {
  _Preservation({required this.settings, required this.tables});

  final Map<String, Map<String, dynamic>> settings;
  final List<_TableSnapshot> tables;

  bool get isEmpty =>
      settings.isEmpty && tables.every((snapshot) => snapshot.rows.isEmpty);
}

/// Two operational tools for the local Drift database:
/// [wipeAllDeviceData] clears every business record and cached file on this
/// device, and [seedDemoDataset] loads a large, self-consistent demo dataset.
///
/// Both are safe to run repeatedly: the wipe deletes rows (never the schema),
/// and the seed deletes its own `demo-` rows before inserting them again.
class DeviceDataToolsService {
  DeviceDataToolsService(
    this._db, {
    Future<Directory> Function()? documentsDirectory,
    Future<Directory> Function()? supportDirectory,
  })  : _documentsDirectory = documentsDirectory ?? getApplicationDocumentsDirectory,
        _supportDirectory = supportDirectory ?? getApplicationSupportDirectory;

  final AppDatabase _db;
  final Future<Directory> Function() _documentsDirectory;
  final Future<Directory> Function() _supportDirectory;

  static const String demoCompanyId = 'demo-cmp-rawaj-01';
  static const String seedAssetPath = 'assets/demo/rawaj_demo_seed_v1.sql';

  /// Settings keys that belong to licensing and must survive a normal reset.
  static const List<String> licenceKeyPatterns = [
    'license',
    'licence',
    'install',
    'activation',
    'device_id',
    'fingerprint',
  ];

  Future<List<String>> _allTables() async {
    final rows = await _db.customSelect(
      "SELECT name FROM sqlite_master WHERE type = 'table' "
      "AND name NOT LIKE 'sqlite_%' ORDER BY name;",
    ).get();
    return rows.map((r) => r.read<String>('name')).toList();
  }

  /// Tables that hold this device's licence seat. `_createGrowthTables`, which
  /// runs from `beforeOpen`, creates both of them, so a normal install always
  /// has them.
  static const List<String> licenceTableNames = <String>[
    'license_state',
    'license_devices',
    'registered_devices',
  ];

  Future<_TableSnapshot> _snapshot(String table) async {
    final cols = await _db.customSelect('PRAGMA table_info("$table");').get();
    final names = cols.map((r) => r.read<String>('name')).toList();
    final rows = await _db.customSelect('SELECT * FROM "$table";').get();
    return _TableSnapshot(
      table,
      names,
      rows.map((r) => Map<String, dynamic>.from(r.data)).toList(),
    );
  }

  Future<void> _restore(_TableSnapshot snapshot) async {
    if (snapshot.rows.isEmpty || snapshot.columns.isEmpty) {
      return;
    }
    final placeholders = List.filled(snapshot.columns.length, '?').join(', ');
    final sql = 'INSERT OR REPLACE INTO "${snapshot.table}" '
        '(${snapshot.columns.join(', ')}) VALUES ($placeholders);';
    for (final row in snapshot.rows) {
      await _db.customStatement(
        sql,
        snapshot.columns.map((c) => row[c]).toList(),
      );
    }
  }

  /// Copies the licensing state out. Throws, before anything is deleted, when
  /// that state cannot be captured, so a wipe never starts on a guess.
  Future<_Preservation> _preparePreservation() async {
    final present = (await _allTables()).toSet();
    if (!present.contains('app_settings')) {
      throw StateError(
        'تعذر الحفاظ على الترخيص: جدول app_settings غير موجود، ولا يمكن إثبات '
        'بقاء معرّف التثبيت. لم يُمسح أي شيء. افتح التطبيق مرة أخرى ليعيد بناء '
        'المخطط، أو اختر المسح الكامل صراحةً إذا كان فقدان المقعد مقبولاً.',
      );
    }
    final settings = await _snapshot('app_settings');
    final kept = <String, Map<String, dynamic>>{};
    for (final row in settings.rows) {
      final rawKey = row['key'];
      if (rawKey is! String || rawKey.isEmpty) {
        continue;
      }
      if (licenceKeyPatterns.any(rawKey.toLowerCase().contains)) {
        kept[rawKey] = row;
      }
    }
    final tables = <_TableSnapshot>[];
    for (final name in licenceTableNames) {
      if (!present.contains(name)) {
        continue;
      }
      tables.add(await _snapshot(name));
    }
    return _Preservation(settings: kept, tables: tables);
  }

  /// Writes the licensing state back and proves it landed: every kept settings
  /// key must be present with the same value, and every licence table must hold
  /// the same row ids as before the wipe. Throws when that cannot be proven.
  Future<bool> _restorePreservation(_Preservation preservation) async {
    final present = (await _allTables()).toSet();
    for (final snapshot in preservation.tables) {
      if (!present.contains(snapshot.table)) {
        throw StateError(
          'تعذر الحفاظ على الترخيص: الجدول ${snapshot.table} لم يُعد بناؤه بعد '
          'المسح، لذلك لا يمكن إثبات بقاء مقعد الترخيص. أعد فتح التطبيق ثم '
          'سجّل الترخيص من جديد.',
        );
      }
    }

    Future<void> apply() async {
      for (final row in preservation.settings.values) {
        await _db.customStatement(
          'INSERT OR REPLACE INTO app_settings (key, value, updated_at) '
          'VALUES (?, ?, ?);',
          [row['key'], row['value'], row['updated_at']],
        );
      }
      for (final snapshot in preservation.tables) {
        await _restore(snapshot);
      }
    }

    await apply();
    var proven = await _verifyPreservation(preservation);
    if (!proven) {
      await apply();
      proven = await _verifyPreservation(preservation);
    }
    if (!proven) {
      throw StateError(
        'لم يتم التحقق من استعادة حالة الترخيص بعد المسح. لم يُبلَّغ عن نجاح '
        'الحفاظ على الترخيص. راجع شاشة الترخيص قبل الاستخدام.',
      );
    }
    return true;
  }

  Future<bool> _verifyPreservation(_Preservation preservation) async {
    final settings = await _snapshot('app_settings');
    final byKey = <String, Map<String, dynamic>>{};
    for (final row in settings.rows) {
      final rawKey = row['key'];
      if (rawKey is String) {
        byKey[rawKey] = row;
      }
    }
    for (final entry in preservation.settings.entries) {
      final row = byKey[entry.key];
      if (row == null || '${row['value']}' != '${entry.value['value']}') {
        return false;
      }
    }
    for (final snapshot in preservation.tables) {
      final now = await _snapshot(snapshot.table);
      final before = snapshot.rows.map((r) => '${r['id']}').toSet();
      final after = now.rows.map((r) => '${r['id']}').toSet();
      if (before.length != after.length || !after.containsAll(before)) {
        return false;
      }
    }
    return true;
  }

  /// Clears every record stored on this device plus the app's cached files.
  ///
  /// By default the licensing state survives: the install id in `app_settings`
  /// and the rows of `license_state`, `license_devices` and
  /// `registered_devices` are copied out before the wipe and written back
  /// afterwards, so the machine keeps its existing licence seat and its device
  /// fingerprint. The copy is verified by re-reading it; if it cannot be taken
  /// before the wipe, or cannot be proven afterwards, the wipe fails loudly
  /// instead of reporting a seat it did not keep. Pass [includeLicensingState]
  /// to destroy that state as well; the device then looks brand new to the
  /// licence server and may consume a new seat.
  Future<DeviceWipeReport> wipeAllDeviceData({
    bool includeLicensingState = false,
  }) async {
    final started = DateTime.now();

    // Preservation is proven before anything is deleted: the snapshot is taken
    // here and a wipe never starts if it cannot be taken.
    _Preservation? preservation;
    if (!includeLicensingState) {
      preservation = await _preparePreservation();
    }

    var rowsDeleted = 0;
    final tables = await _allTables();
    for (final table in tables) {
      final count = await _db.customSelect('SELECT COUNT(*) AS c FROM "$table";').getSingle();
      rowsDeleted += count.read<int>('c');
    }

    await _db.wipeAllSavedDataToCleanStart();

    // Restore, then re-read. A wipe that cannot prove the licence survived
    // throws instead of reporting a preserved seat that may not exist.
    var licensingPreserved = false;
    if (preservation != null) {
      licensingPreserved = await _restorePreservation(preservation);
    }

    final files = await _clearCachedFiles();

    final elapsed = DateTime.now().difference(started).inMilliseconds;
    final hadLicenceState = preservation != null && !preservation.isEmpty;
    return DeviceWipeReport(
      tablesCleared: tables.length,
      rowsDeleted: rowsDeleted,
      filesDeleted: files.$1,
      bytesFreed: files.$2,
      preservedSettingsKeys: preservation == null
          ? const <String>[]
          : (preservation.settings.keys.toList()..sort()),
      preservedLicenceTables: preservation == null
          ? const <String>[]
          : preservation.tables.map((t) => t.table).toList(),
      licensingPreserved: licensingPreserved,
      durationMs: elapsed,
      messageAr: includeLicensingState
          ? 'تم مسح كل البيانات بما فيها حالة الترخيص. الجهاز الآن يُعرّف نفسه كجهاز جديد.'
          : (hadLicenceState
              ? 'تم مسح كل بيانات العمل مع الحفاظ على ترخيص هذا الجهاز، وتم التحقق من الاستعادة.'
              : 'تم مسح كل بيانات العمل. لم تكن هناك حالة ترخيص محفوظة على هذا الجهاز.'),
    );
  }

  Future<(int, int)> _clearCachedFiles() async {
    var files = 0;
    var bytes = 0;
    final targets = <Directory>[];
    try {
      final docs = await _documentsDirectory();
      targets.add(Directory(p.join(docs.path, 'product_images')));
    } catch (_) {}
    try {
      final support = await _supportDirectory();
      targets.add(Directory(p.join(support.path, 'BizFlow', 'backups')));
    } catch (_) {}

    for (final dir in targets) {
      if (!await dir.exists()) {
        continue;
      }
      await for (final entity in dir.list(recursive: true, followLinks: false)) {
        if (entity is! File) {
          continue;
        }
        try {
          bytes += await entity.length();
          await entity.delete();
          files += 1;
        } catch (_) {
          // A locked file stays behind; the count reflects what was removed.
        }
      }
    }
    return (files, bytes);
  }

  /// Loads the packaged demo dataset. Every row it writes belongs to
  /// [demoCompanyId] and every id starts with `demo-`, so a second run removes
  /// the previous copy first and never duplicates anything.
  Future<DemoSeedReport> seedDemoDataset() async {
    final started = DateTime.now();
    final raw = await rootBundle.loadString(seedAssetPath);
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final statements = raw
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty && !line.startsWith('--'))
        .map((line) => line.replaceAll('@NOW@', '$nowMs'))
        .toList();

    // Immutability triggers would reject the cleanup deletes, so they are
    // dropped for the duration of the load and recreated exactly afterwards.
    final triggerRows = await _db.customSelect(
      "SELECT name, sql FROM sqlite_master WHERE type = 'trigger' AND sql IS NOT NULL;",
    ).get();
    final triggers = triggerRows
        .map((r) => (name: r.read<String>('name'), sql: r.read<String>('sql')))
        .toList();
    for (final trigger in triggers) {
      await _db.customStatement('DROP TRIGGER IF EXISTS "${trigger.name}";');
    }

    var executed = 0;
    try {
      await _db.transaction(() async {
        for (final statement in statements) {
          await _db.customStatement(statement);
          executed += 1;
        }
      });
    } finally {
      for (final trigger in triggers) {
        await _db.customStatement(trigger.sql);
      }
    }

    final counts = <String, int>{};
    for (final table in await _allTables()) {
      final cols = await _db.customSelect('PRAGMA table_info("$table");').get();
      final hasCompany = cols.any((c) => c.read<String>('name') == 'company_id');
      final query = hasCompany
          ? 'SELECT COUNT(*) AS c FROM "$table" WHERE company_id = ?;'
          : 'SELECT COUNT(*) AS c FROM "$table";';
      final row = await _db.customSelect(
        query,
        variables: hasCompany ? [Variable.withString(demoCompanyId)] : const [],
      ).getSingle();
      final count = row.read<int>('c');
      if (count > 0) {
        counts[table] = count;
      }
    }

    final elapsed = DateTime.now().difference(started).inMilliseconds;
    return DemoSeedReport(
      statements: executed,
      tableCounts: counts,
      checks: await verifyIntegrity(),
      durationMs: elapsed,
      messageAr: 'تم تحميل البيانات التجريبية الكاملة. سجّل الدخول بالمستخدم demo_owner.',
    );
  }

  /// Cross-checks the demo data the way the reports read it: stock balances
  /// against movements, invoice totals against their lines, shift cash against
  /// movements, and customer balances against the ledger.
  Future<List<String>> verifyIntegrity() async {
    final checks = <String>[];
    Future<int> scalar(String sql) async {
      final row = await _db.customSelect(sql).getSingle();
      return row.data.values.first as int? ?? 0;
    }

    final stockMismatch = await scalar('''
      SELECT COUNT(*) FROM stock_balances b WHERE b.quantity_on_hand_scaled !=
        COALESCE((SELECT SUM(m.quantity_delta_scaled) FROM stock_movements m
          WHERE m.warehouse_id = b.warehouse_id AND m.variant_id = b.variant_id), 0)
    ''');
    checks.add('أرصدة المخزون مقابل الحركات: '
        '${stockMismatch == 0 ? "متطابقة" : "$stockMismatch صف غير متطابق"}');

    final salesMismatch = await scalar('''
      SELECT COUNT(*) FROM sales_invoices i WHERE i.net_total_minor !=
        COALESCE((SELECT SUM(l.line_net_minor) FROM sales_invoice_lines l
          WHERE l.invoice_id = i.id), -1)
    ''');
    checks.add('إجماليات فواتير البيع مقابل السطور: '
        '${salesMismatch == 0 ? "متطابقة" : "$salesMismatch فاتورة غير متطابقة"}');

    final purchaseMismatch = await scalar('''
      SELECT COUNT(*) FROM purchase_invoices i WHERE i.net_total_minor !=
        COALESCE((SELECT SUM(l.line_net_minor) FROM purchase_invoice_lines l
          WHERE l.invoice_id = i.id), -1)
    ''');
    checks.add('إجماليات فواتير الشراء مقابل السطور: '
        '${purchaseMismatch == 0 ? "متطابقة" : "$purchaseMismatch فاتورة غير متطابقة"}');

    final shiftMismatch = await scalar('''
      SELECT COUNT(*) FROM cash_shifts s WHERE s.status = 'CLOSED' AND
        s.expected_cash_minor != COALESCE((SELECT SUM(m.amount_minor)
          FROM cash_movements m WHERE m.shift_id = s.id), 0)
    ''');
    checks.add('نقدية الورديات المغلقة مقابل الحركات: '
        '${shiftMismatch == 0 ? "متطابقة" : "$shiftMismatch وردية غير متطابقة"}');

    final ledgerMismatch = await scalar('''
      SELECT COUNT(*) FROM customers c WHERE c.current_balance_minor !=
        COALESCE((SELECT SUM(l.debit_minor - l.credit_minor)
          FROM customer_ledger_entries l WHERE l.customer_id = c.id), 0)
    ''');
    checks.add('أرصدة العملاء مقابل كشف الحساب: '
        '${ledgerMismatch == 0 ? "متطابقة" : "$ledgerMismatch عميل غير متطابق"}');

    return checks;
  }
}

/// Screen state for the device data tools.
class DeviceDataToolsState {
  const DeviceDataToolsState({this.busy = false, this.report});

  final bool busy;
  final String? report;
}

class DeviceDataToolsController extends StateNotifier<DeviceDataToolsState> {
  DeviceDataToolsController(this._service) : super(const DeviceDataToolsState());

  final DeviceDataToolsService _service;

  Future<void> wipe({bool includeLicensingState = false}) async {
    state = const DeviceDataToolsState(busy: true);
    try {
      final report = await _service.wipeAllDeviceData(
        includeLicensingState: includeLicensingState,
      );
      state = DeviceDataToolsState(
        report: '${report.messageAr}\n\n${report.toArabicLines()}',
      );
    } catch (error) {
      state = DeviceDataToolsState(report: 'تعذر مسح البيانات: $error');
    }
  }

  Future<void> seed() async {
    state = const DeviceDataToolsState(busy: true);
    try {
      final report = await _service.seedDemoDataset();
      state = DeviceDataToolsState(
        report: '${report.messageAr}\n\n${report.toArabicLines()}',
      );
    } catch (error) {
      state = DeviceDataToolsState(report: 'تعذر تحميل البيانات التجريبية: $error');
    }
  }
}

final deviceDataToolsServiceProvider = Provider<DeviceDataToolsService>((ref) {
  return DeviceDataToolsService(ref.watch(appDatabaseProvider));
});

final deviceDataToolsControllerProvider =
    StateNotifierProvider<DeviceDataToolsController, DeviceDataToolsState>((ref) {
  return DeviceDataToolsController(ref.watch(deviceDataToolsServiceProvider));
});
