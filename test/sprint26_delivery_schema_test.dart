import 'package:flutter_test/flutter_test.dart';

import 'package:bizflow/core/database/app_database.dart';

void main() {
  group('Delivery tables on a real SQLite database', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase.forTesting();
    });

    tearDown(() async {
      await db.close();
    });

    test('both delivery tables are created when the database opens', () async {
      final rows = await db
          .customSelect("SELECT name FROM sqlite_master WHERE type = 'table';")
          .get();
      final names = rows.map((row) => row.read<String>('name')).toSet();
      expect(names, contains('delivery_reps'));
      expect(names, contains('delivery_assignments'));
    });

    test('a rep can be stored and its fee read back', () async {
      await db.customStatement('''
        INSERT INTO delivery_reps (
          id, company_id, branch_id, code, name_ar, phone, vehicle_type,
          fee_per_delivery_minor, is_active, notes, created_at, updated_at,
          sync_version, sync_status
        ) VALUES ('rep-1', 'co-1', 'br-1', 'REP-1', 'أحمد', '0500000000',
          'دراجة', 1500, 1, NULL, 1, 1, 1, 'LOCAL_ONLY');
      ''');
      final rows = await db
          .customSelect(
            "SELECT name_ar, fee_per_delivery_minor FROM delivery_reps WHERE id = 'rep-1';",
          )
          .get();
      expect(rows.length, 1);
      expect(rows.first.read<String>('name_ar'), 'أحمد');
      expect(rows.first.read<int>('fee_per_delivery_minor'), 1500);
    });

    test('the same rep code cannot be used twice in one company', () async {
      const insert = '''
        INSERT INTO delivery_reps (
          id, company_id, code, name_ar, fee_per_delivery_minor,
          created_at, updated_at
        ) VALUES (?, 'co-1', 'REP-1', ?, 0, 1, 1);
      ''';
      await db.customStatement(insert, ['rep-1', 'أحمد']);
      Object? error;
      try {
        await db.customStatement(insert, ['rep-2', 'محمود']);
      } catch (e) {
        error = e;
      }
      expect(error, isNotNull);
      final rows = await db
          .customSelect("SELECT id FROM delivery_reps WHERE code = 'REP-1';")
          .get();
      expect(rows.length, 1);
    });

    test('an assignment is stored once and can move to delivered', () async {
      await db.customStatement('''
        INSERT INTO delivery_reps (
          id, company_id, code, name_ar, fee_per_delivery_minor,
          created_at, updated_at
        ) VALUES ('rep-1', 'co-1', 'REP-1', 'أحمد', 1500, 1, 1);
      ''');
      const insert = '''
        INSERT INTO delivery_assignments (
          id, company_id, branch_id, rep_id, invoice_number, delivery_fee_minor,
          status, assigned_at, idempotency_key, created_at, updated_at
        ) VALUES (?, 'co-1', 'br-1', 'rep-1', 'INV-1', 1000, 'ASSIGNED', 1, ?, 1, 1)
        ON CONFLICT(company_id, idempotency_key) DO NOTHING;
      ''';
      await db.customStatement(insert, ['as-1', 'delivery-assign-as-1']);
      await db.customStatement(insert, ['as-2', 'delivery-assign-as-1']);
      var rows = await db
          .customSelect(
            "SELECT id, status FROM delivery_assignments WHERE company_id = 'co-1';",
          )
          .get();
      expect(rows.length, 1);
      expect(rows.first.read<String>('status'), 'ASSIGNED');

      await db.customStatement('''
        UPDATE delivery_assignments
        SET status = 'DELIVERED', delivered_at = 2
        WHERE company_id = 'co-1' AND id = 'as-1';
      ''');
      rows = await db
          .customSelect(
            "SELECT status, delivered_at FROM delivery_assignments WHERE id = 'as-1';",
          )
          .get();
      expect(rows.first.read<String>('status'), 'DELIVERED');
      expect(rows.first.read<int>('delivered_at'), 2);
    });
  });
}
