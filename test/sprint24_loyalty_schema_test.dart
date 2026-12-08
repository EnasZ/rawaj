import 'package:flutter_test/flutter_test.dart';

import 'package:bizflow/core/database/app_database.dart';

void main() {
  group('Sprint 21-23 schema on a real SQLite database', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase.forTesting();
    });

    tearDown(() async {
      await db.close();
    });

    Future<Set<String>> tables() async {
      final rows = await db
          .customSelect("SELECT name FROM sqlite_master WHERE type = 'table';")
          .get();
      return rows.map((row) => row.read<String>('name')).toSet();
    }

    Future<Set<String>> columnsOf(String table) async {
      final rows = await db.customSelect('PRAGMA table_info($table);').get();
      return rows.map((row) => row.read<String>('name')).toSet();
    }

    test('the two new ledgers are created when the database opens', () async {
      final names = await tables();
      expect(names, contains('employee_commissions'));
      expect(names, contains('loyalty_point_transactions'));
    });

    test('customers carry a loyalty balance and employees carry a rule', () async {
      final customerColumns = await columnsOf('customers');
      expect(customerColumns, contains('loyalty_points'));

      final employeeColumns = await columnsOf('employees');
      expect(employeeColumns, contains('linked_user_id'));
      expect(employeeColumns, contains('commission_type'));
      expect(employeeColumns, contains('commission_rate_bps'));
      expect(employeeColumns, contains('commission_fixed_minor'));

      final ledgerColumns = await columnsOf('loyalty_point_transactions');
      expect(ledgerColumns, contains('points_delta'));
      expect(ledgerColumns, contains('balance_after'));
      expect(ledgerColumns, contains('idempotency_key'));
    });

    test('the loyalty ledger refuses a second row for the same sale', () async {
      const first = '''
        INSERT INTO loyalty_point_transactions (
          id, company_id, branch_id, customer_id, invoice_id, invoice_number,
          transaction_type, points_delta, balance_after, net_total_minor,
          note, computed_at, idempotency_key, created_at,
          sync_version, sync_status
        ) VALUES ('lt-1', 'co-1', 'br-1', 'cust-1', 'inv-1', 'S-0001',
          'EARN', 10, 10, 10000, 'first', 1, 'sale-1:loyalty', 1, 1, 'LOCAL_ONLY')
        ON CONFLICT(company_id, idempotency_key) DO NOTHING;
      ''';
      const replay = '''
        INSERT INTO loyalty_point_transactions (
          id, company_id, branch_id, customer_id, invoice_id, invoice_number,
          transaction_type, points_delta, balance_after, net_total_minor,
          note, computed_at, idempotency_key, created_at,
          sync_version, sync_status
        ) VALUES ('lt-2', 'co-1', 'br-1', 'cust-1', 'inv-1', 'S-0001',
          'EARN', 10, 20, 10000, 'replay', 2, 'sale-1:loyalty', 2, 1, 'LOCAL_ONLY')
        ON CONFLICT(company_id, idempotency_key) DO NOTHING;
      ''';
      await db.customStatement(first);
      await db.customStatement(replay);
      final rows = await db
          .customSelect('SELECT id, points_delta FROM loyalty_point_transactions;')
          .get();
      expect(rows.length, 1);
      expect(rows.first.read<String>('id'), 'lt-1');
      expect(rows.first.read<int>('points_delta'), 10);
    });
  });
}
