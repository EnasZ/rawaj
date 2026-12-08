import 'package:drift/drift.dart';

import 'package:bizflow/core/database/app_database.dart';
import 'package:bizflow/features/pos_and_sales/domain/services/invoice_numbering.dart';

/// Allocates offline document numbers from the device's own counter.
///
/// One counter per (company, device) is shared by every numbered document the
/// device creates, sales and purchase invoices alike, so a purchase and a sale
/// from the same device can never collide. The prefix comes from the device
/// registration response (`invoice_prefix`) and falls back to the branch prefix
/// until the device has registered.
///
/// The number is written once, when the document is created, and never
/// renumbered afterwards.
class DeviceInvoiceNumberAllocator {
  final AppDatabase _db;

  const DeviceInvoiceNumberAllocator(this._db);

  /// Tables that may already hold a number the counter is about to hand out
  /// (imported or seeded rows). Names come from this codebase, never from user
  /// input.
  static const List<String> defaultCollisionTables = <String>[
    'sales_invoices',
    'purchase_invoices',
  ];

  Future<String> nextNumber({
    required String companyId,
    required String branchId,
    required String branchPrefix,
    required int timestamp,
    List<String> collisionTables = defaultCollisionTables,
  }) async {
    final deviceRows = await _db.customSelect(
      '''
      SELECT device_id, invoice_prefix
      FROM registered_devices
      WHERE company_id = ? AND status = 'ACTIVE'
      ORDER BY (branch_id = ?) DESC, created_at ASC
      LIMIT 1;
      ''',
      variables: [
        Variable.withString(companyId),
        Variable.withString(branchId),
      ],
    ).get();

    final registeredDeviceId =
        deviceRows.isEmpty ? null : deviceRows.first.read<String>('device_id');
    final devicePrefix = deviceRows.isEmpty
        ? null
        : deviceRows.first.readNullable<String>('invoice_prefix');
    // Without a registered device the counter still advances, under a local
    // key, so an offline install does not hand out the same number twice.
    final counterKey = registeredDeviceId ?? 'LOCAL';
    final prefix = DeviceInvoiceNumbering.resolvePrefix(
      devicePrefix: devicePrefix,
      branchPrefix: branchPrefix,
    );

    final seqRows = await _db.customSelect(
      '''
      SELECT last_number
      FROM device_invoice_sequences
      WHERE company_id = ? AND device_id = ?
      LIMIT 1;
      ''',
      variables: [
        Variable.withString(companyId),
        Variable.withString(counterKey),
      ],
    ).get();

    final lastNumber =
        seqRows.isEmpty ? 0 : seqRows.first.read<int>('last_number');
    var nextNum = DeviceInvoiceNumbering.nextSequence(lastNumber);
    var candidate = DeviceInvoiceNumbering.format(prefix, nextNum);

    // Skip numbers already used by imported or seeded rows.
    for (int guard = 0; guard < 500; guard++) {
      var taken = false;
      for (final table in collisionTables) {
        if (await _numberExists(table, companyId, candidate)) {
          taken = true;
          break;
        }
      }
      if (!taken) break;
      nextNum += 1;
      candidate = DeviceInvoiceNumbering.format(prefix, nextNum);
    }

    await _db.customStatement(
      '''
      INSERT INTO device_invoice_sequences (
        company_id, device_id, last_number, updated_at
      ) VALUES (?, ?, ?, ?)
      ON CONFLICT(company_id, device_id) DO UPDATE SET
        last_number = excluded.last_number,
        updated_at = excluded.updated_at;
      ''',
      [companyId, counterKey, nextNum, timestamp],
    );

    return candidate;
  }

  Future<bool> _numberExists(
    String table,
    String companyId,
    String number,
  ) async {
    final rows = await _db.customSelect(
      'SELECT 1 FROM $table WHERE company_id = ? AND invoice_number = ? LIMIT 1;',
      variables: [
        Variable.withString(companyId),
        Variable.withString(number),
      ],
    ).get();
    return rows.isNotEmpty;
  }
}
