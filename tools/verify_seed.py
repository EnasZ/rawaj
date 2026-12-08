"""Verify the packaged demo seed against the app's real schema.

Builds a throwaway SQLite database from the DDL in
lib/core/database/app_database.dart (the same DDL the app runs on open),
loads assets/demo/rawaj_demo_seed_v1.sql the way the app loads it, then
checks integrity and idempotency.

Usage:  python3 tools/verify_seed.py [--now <epoch-ms>]
Requires: Python 3.8+ (standard library only).
"""
import argparse
import os
import re
import sqlite3
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DDL_SOURCE = os.path.join(ROOT, 'lib', 'core', 'database', 'app_database.dart')
SEED = os.path.join(ROOT, 'assets', 'demo', 'rawaj_demo_seed_v1.sql')
DEMO_COMPANY = 'demo-cmp-rawaj-01'


def build_schema(path):
    source = open(DDL_SOURCE, encoding='utf-8').read()
    start = source.index('Future<void> _createAllTables()')
    end = source.index('Future<void> _migrateToV2()')
    db = sqlite3.connect(path)
    db.execute('PRAGMA foreign_keys = OFF')
    for block in re.findall(r"'''(.*?)'''", source[start:end], re.S):
        block = block.strip()
        if block.upper().startswith('CREATE'):
            db.execute(block)
    db.commit()
    return db


def load(db, now_ms):
    triggers = list(db.execute(
        "SELECT name, sql FROM sqlite_master WHERE type='trigger' AND sql IS NOT NULL"))
    for name, _ in triggers:
        db.execute('DROP TRIGGER IF EXISTS "%s"' % name)
    executed = 0
    with open(SEED, encoding='utf-8') as handle:
        for line in handle:
            line = line.strip()
            if not line or line.startswith('--'):
                continue
            db.execute(line.replace('@NOW@', str(now_ms)))
            executed += 1
    for _, sql in triggers:
        db.execute(sql)
    return executed, len(triggers)


def counts(db):
    out = {}
    for (table,) in db.execute(
            "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'"):
        out[table] = db.execute('SELECT COUNT(*) FROM "%s"' % table).fetchone()[0]
    return out


def checks(db):
    one = lambda sql: db.execute(sql).fetchone()[0]
    problems = []
    if list(db.execute('PRAGMA foreign_key_check')):
        problems.append('foreign_key_check reported violations')
    if one('''SELECT COUNT(*) FROM stock_balances b WHERE b.quantity_on_hand_scaled !=
              COALESCE((SELECT SUM(m.quantity_delta_scaled) FROM stock_movements m
                WHERE m.warehouse_id = b.warehouse_id
                  AND m.variant_id = b.variant_id), 0)'''):
        problems.append('stock balances disagree with movements')
    if one('''SELECT COUNT(*) FROM sales_invoices i WHERE i.net_total_minor !=
              COALESCE((SELECT SUM(l.line_net_minor) FROM sales_invoice_lines l
                WHERE l.invoice_id = i.id), -1)'''):
        problems.append('sales invoices disagree with their lines')
    if one('''SELECT COUNT(*) FROM purchase_invoices i WHERE i.net_total_minor !=
              COALESCE((SELECT SUM(l.line_net_minor) FROM purchase_invoice_lines l
                WHERE l.invoice_id = i.id), -1)'''):
        problems.append('purchase invoices disagree with their lines')
    if one('''SELECT COUNT(*) FROM cash_shifts s WHERE s.status = 'CLOSED' AND
              s.expected_cash_minor != COALESCE((SELECT SUM(m.amount_minor)
                FROM cash_movements m WHERE m.shift_id = s.id), 0)'''):
        problems.append('closed shifts disagree with their cash movements')
    if one('''SELECT COUNT(*) FROM customers c WHERE c.current_balance_minor !=
              COALESCE((SELECT SUM(l.debit_minor - l.credit_minor)
                FROM customer_ledger_entries l WHERE l.customer_id = c.id), 0)'''):
        problems.append('customer balances disagree with the ledger')
    return problems


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--now', type=int, default=None,
                        help='timestamp in epoch milliseconds to substitute for @NOW@')
    args = parser.parse_args()
    now_ms = args.now or 1796686800000

    with tempfile.TemporaryDirectory() as tmp:
        db = build_schema(os.path.join(tmp, 'schema.sqlite'))
        db.execute('PRAGMA foreign_keys = ON')
        executed, triggers = load(db, now_ms)
        db.commit()
        first = counts(db)
        problems = checks(db)
        load(db, now_ms)
        db.commit()
        second = counts(db)
        drift = {k: (first[k], second[k]) for k in first if first[k] != second[k]}

        print('statements executed:', executed, '| triggers restored:', triggers)
        print('idempotent second run:', 'yes' if not drift else 'NO %s' % drift)
        print('integrity:', 'ok' if not problems else problems)
        print('rows per table:')
        for table in sorted(first):
            if first[table]:
                print('  %-32s %d' % (table, first[table]))
        print('demo companies:', db.execute(
            'SELECT COUNT(*) FROM companies WHERE id = ?', (DEMO_COMPANY,)).fetchone()[0])
    return 0 if not drift and not problems else 1


if __name__ == '__main__':
    sys.exit(main())
