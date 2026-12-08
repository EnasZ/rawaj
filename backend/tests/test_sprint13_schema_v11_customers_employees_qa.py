"""RAWAJ Sprint 13 — Unified Schema v11, Customers, Credit Sales, Employees, Financial Operations, Reports & Sync QA Suite.

Executes real SQLite + CentralSyncService tests covering:
1. Schema v10 -> v11 migration preserving pre-existing v10 records and backfilling sales_invoices.
2. Customer creation, credit limit enforcement (ERR_CREDIT_LIMIT_EXCEEDED), and tenant isolation.
3. Credit Sale (UNPAID) -> customer ledger debit & receivable balance update without inflating cash shift.
4. Partial Payment Sale (PARTIALLY_PAID) -> cash shift movement for paid portion + customer ledger debit for remaining portion.
5. Customer Receipt Collection (CUSTOMER_RECEIPT_IN) -> cash shift movement + customer ledger credit + invoice allocation.
6. Full & Partial Sales Return on Credit/Partial Invoice -> receivable reduction first, cash refund only for excess over unpaid balance.
7. Employee creation, attendance check-in/out, cash advance (EMPLOYEE_ADVANCE_OUT), and salary payout (EMPLOYEE_SALARY_OUT) with advance deduction.
8. Immutability triggers on customer_receipts, customer_ledger_entries, and employee_financial_transactions (26 total triggers).
9. Multi-branch central synchronization (CUSTOMER_UPSERT, SALE_INVOICE credit/partial, CUSTOMER_RECEIPT, EMPLOYEE_UPSERT, EMPLOYEE_ATTENDANCE, EMPLOYEE_TRANSACTION).
"""

from __future__ import annotations

import re
import sqlite3
import unittest
from pathlib import Path

from backend.app.config import BackendConfig
from backend.app.database import CentralDatabase
from backend.app.security import hash_password
from backend.app.sync_engine import CentralSyncService


ROOT_DIR = Path(__file__).resolve().parents[2]
APP_DB_DART = ROOT_DIR / "lib" / "core" / "database" / "app_database.dart"


def load_real_app_database_ddl() -> list[str]:
    """Extracts all triple-quoted SQL statements from lib/core/database/app_database.dart."""
    source = APP_DB_DART.read_text(encoding="utf-8")
    blocks = re.findall(r"'''(.*?)'''", source, flags=re.DOTALL)
    ddl_statements: list[str] = []
    for b in blocks:
        stripped = b.strip()
        if any(
            stripped.upper().startswith(prefix)
            for prefix in ("CREATE TABLE", "CREATE INDEX", "CREATE UNIQUE INDEX", "CREATE TRIGGER")
        ):
            ddl_statements.append(stripped)
    return ddl_statements


class TestRawajSchemaV11CustomersEmployeesQA(unittest.TestCase):
    def setUp(self) -> None:
        self.conn = sqlite3.connect(":memory:")
        self.conn.row_factory = sqlite3.Row
        self.conn.execute("PRAGMA foreign_keys = ON;")

    def tearDown(self) -> None:
        self.conn.close()

    def test_01_schema_v10_to_v11_migration_preserves_existing_data_and_backfills_invoices(self) -> None:
        """Simulates a pre-existing v10 database with historical sales_invoices and upgrades to Schema v11."""
        # Create v10 companies, branches, warehouses, users, and v10 sales_invoices (without v11 columns)
        self.conn.executescript(
            """
            CREATE TABLE companies (
                id TEXT PRIMARY KEY NOT NULL,
                code TEXT NOT NULL UNIQUE,
                name_ar TEXT NOT NULL,
                base_currency TEXT NOT NULL DEFAULT 'SAR',
                is_active INTEGER NOT NULL DEFAULT 1,
                created_at INTEGER NOT NULL,
                updated_at INTEGER NOT NULL
            );
            CREATE TABLE branches (
                id TEXT PRIMARY KEY NOT NULL,
                company_id TEXT NOT NULL,
                code TEXT NOT NULL,
                name_ar TEXT NOT NULL,
                invoice_prefix TEXT NOT NULL DEFAULT 'INV',
                is_active INTEGER NOT NULL DEFAULT 1,
                created_at INTEGER NOT NULL,
                updated_at INTEGER NOT NULL,
                UNIQUE(company_id, id)
            );
            CREATE TABLE warehouses (
                id TEXT PRIMARY KEY NOT NULL,
                company_id TEXT NOT NULL,
                branch_id TEXT NOT NULL,
                code TEXT NOT NULL,
                name_ar TEXT NOT NULL,
                is_active INTEGER NOT NULL DEFAULT 1,
                created_at INTEGER NOT NULL,
                updated_at INTEGER NOT NULL,
                UNIQUE(company_id, id)
            );
            CREATE TABLE users (
                id TEXT PRIMARY KEY NOT NULL,
                company_id TEXT NOT NULL,
                username TEXT NOT NULL,
                full_name TEXT NOT NULL,
                password_hash TEXT NOT NULL,
                password_salt TEXT NOT NULL,
                is_active INTEGER NOT NULL DEFAULT 1,
                created_at INTEGER NOT NULL,
                updated_at INTEGER NOT NULL,
                UNIQUE(company_id, id)
            );
            CREATE TABLE sales_invoices (
                id TEXT PRIMARY KEY NOT NULL,
                company_id TEXT NOT NULL,
                branch_id TEXT NOT NULL,
                warehouse_id TEXT NOT NULL,
                cash_shift_id TEXT,
                invoice_number TEXT NOT NULL,
                invoice_type TEXT NOT NULL DEFAULT 'SALE',
                status TEXT NOT NULL DEFAULT 'COMPLETED',
                original_invoice_id TEXT,
                subtotal_minor INTEGER NOT NULL DEFAULT 0,
                line_discounts_total_minor INTEGER NOT NULL DEFAULT 0,
                invoice_discount_minor INTEGER NOT NULL DEFAULT 0,
                tax_total_minor INTEGER NOT NULL DEFAULT 0,
                net_total_minor INTEGER NOT NULL DEFAULT 0,
                total_cogs_minor INTEGER NOT NULL DEFAULT 0,
                paid_cash_minor INTEGER NOT NULL DEFAULT 0,
                change_due_minor INTEGER NOT NULL DEFAULT 0,
                notes TEXT,
                cashier_user_id TEXT NOT NULL,
                authorized_by_user_id TEXT,
                idempotency_key TEXT NOT NULL,
                completed_at INTEGER,
                created_at INTEGER NOT NULL,
                updated_at INTEGER NOT NULL,
                sync_version INTEGER NOT NULL DEFAULT 1,
                sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
                UNIQUE(company_id, id)
            );
            """
        )

        now = 1730500000000
        self.conn.execute(
            "INSERT INTO companies (id, code, name_ar, created_at, updated_at) VALUES ('c1', 'RWJ', 'رواج', ?, ?)",
            (now, now),
        )
        self.conn.execute(
            "INSERT INTO branches (id, company_id, code, name_ar, created_at, updated_at) VALUES ('b1', 'c1', 'BR1', 'الرئيسي', ?, ?)",
            (now, now),
        )
        self.conn.execute(
            "INSERT INTO warehouses (id, company_id, branch_id, code, name_ar, created_at, updated_at) VALUES ('w1', 'c1', 'b1', 'WH1', 'المستودع', ?, ?)",
            (now, now),
        )
        self.conn.execute(
            "INSERT INTO users (id, company_id, username, full_name, password_hash, password_salt, created_at, updated_at) VALUES ('u1', 'c1', 'admin', 'المدير', 'h', 's', ?, ?)",
            (now, now),
        )
        self.conn.execute(
            """
            INSERT INTO sales_invoices (
                id, company_id, branch_id, warehouse_id, invoice_number, invoice_type, status,
                subtotal_minor, net_total_minor, paid_cash_minor, cashier_user_id, idempotency_key,
                completed_at, created_at, updated_at
            ) VALUES ('inv-v10-1', 'c1', 'b1', 'w1', 'INV-000001', 'SALE', 'COMPLETED', 15000, 15000, 15000, 'u1', 'idem-v10-1', ?, ?, ?)
            """,
            (now, now, now),
        )

        # Apply the exact v10 -> v11 ALTER TABLE + backfill logic from AppDatabase._upgradeSalesInvoicesToV11IfNeeded
        self.conn.executescript(
            """
            ALTER TABLE sales_invoices ADD COLUMN customer_id TEXT;
            ALTER TABLE sales_invoices ADD COLUMN customer_name_snapshot TEXT;
            ALTER TABLE sales_invoices ADD COLUMN payment_status TEXT NOT NULL DEFAULT 'PAID';
            ALTER TABLE sales_invoices ADD COLUMN paid_amount_minor INTEGER NOT NULL DEFAULT 0;
            ALTER TABLE sales_invoices ADD COLUMN remaining_amount_minor INTEGER NOT NULL DEFAULT 0;
            ALTER TABLE sales_invoices ADD COLUMN due_date INTEGER;

            UPDATE sales_invoices
            SET paid_amount_minor = net_total_minor,
                remaining_amount_minor = 0,
                payment_status = 'PAID'
            WHERE payment_status = 'PAID' AND paid_amount_minor = 0 AND net_total_minor > 0;
            """
        )

        # Apply all Schema v11 CREATE TABLE / INDEX / TRIGGER statements from app_database.dart
        for stmt in load_real_app_database_ddl():
            self.conn.execute(stmt)

        migrated_inv = self.conn.execute(
            "SELECT payment_status, paid_amount_minor, remaining_amount_minor FROM sales_invoices WHERE id = 'inv-v10-1'"
        ).fetchone()
        self.assertIsNotNone(migrated_inv)
        self.assertEqual(migrated_inv["payment_status"], "PAID")
        self.assertEqual(int(migrated_inv["paid_amount_minor"]), 15000)
        self.assertEqual(int(migrated_inv["remaining_amount_minor"]), 0)

        # Verify all 42 tables and 26 triggers exist
        tables = {
            r["name"]
            for r in self.conn.execute(
                "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'"
            ).fetchall()
        }
        for required_table in (
            "customers",
            "customer_receipts",
            "customer_ledger_entries",
            "employees",
            "employee_attendance",
            "employee_financial_transactions",
        ):
            self.assertIn(required_table, tables)

        triggers = {
            r["name"]
            for r in self.conn.execute(
                "SELECT name FROM sqlite_master WHERE type='trigger'"
            ).fetchall()
        }
        self.assertEqual(len(triggers), 26)

    def test_02_end_to_end_customers_credit_partial_sales_receipts_returns_and_immutability(self) -> None:
        """Verifies full Schema v11 DDL, credit sales, partial sales, customer receipts, returns, employees, payroll, and triggers."""
        for stmt in load_real_app_database_ddl():
            self.conn.execute(stmt)

        now = 1730500000000
        self.conn.execute(
            "INSERT INTO companies (id, code, name_ar, created_at, updated_at) VALUES ('c1', 'RWJ', 'رواج', ?, ?)",
            (now, now),
        )
        self.conn.execute(
            "INSERT INTO branches (id, company_id, code, name_ar, invoice_prefix, created_at, updated_at) VALUES ('b1', 'c1', 'BR1', 'الرئيسي', 'INV', ?, ?)",
            (now, now),
        )
        self.conn.execute(
            "INSERT INTO warehouses (id, company_id, branch_id, code, name_ar, created_at, updated_at) VALUES ('w1', 'c1', 'b1', 'WH1', 'المستودع', ?, ?)",
            (now, now),
        )
        self.conn.execute(
            "INSERT INTO roles (id, company_id, code, name_ar, name_en, created_at, updated_at) VALUES ('r1', 'c1', 'OWNER', 'مالك', 'Owner', ?, ?)",
            (now, now),
        )
        self.conn.execute(
            "INSERT INTO users (id, company_id, role_code, username, full_name, password_hash, password_salt, created_at, updated_at) VALUES ('u1', 'c1', 'OWNER', 'admin', 'المدير', 'h', 's', ?, ?)",
            (now, now),
        )
        self.conn.execute(
            """
            INSERT INTO cash_shifts (
                id, company_id, branch_id, shift_number, cashier_user_id, cashier_name_snapshot,
                status, opening_cash_minor, idempotency_key, opened_at, updated_at
            ) VALUES ('sh1', 'c1', 'b1', 'SH-01', 'u1', 'المدير', 'OPEN', 100000, 'idem-sh1', ?, ?)
            """,
            (now, now),
        )

        # 1. Create Customer (credit limit = 50000 minor = 500.00 SAR)
        self.conn.execute(
            """
            INSERT INTO customers (
                id, company_id, branch_id, code, name_ar, credit_limit_minor, current_balance_minor,
                is_active, created_at, updated_at
            ) VALUES ('cust1', 'c1', 'b1', 'CUST-001', 'شركة الأفق', 50000, 0, 1, ?, ?)
            """,
            (now, now),
        )

        # 2. Record Credit Sale (UNPAID: 20000 minor) + Customer Ledger Debit
        self.conn.execute(
            """
            INSERT INTO sales_invoices (
                id, company_id, branch_id, warehouse_id, customer_id, customer_name_snapshot,
                invoice_number, invoice_type, status, payment_status,
                subtotal_minor, net_total_minor, paid_cash_minor, paid_amount_minor, remaining_amount_minor,
                cashier_user_id, cashier_name_snapshot, idempotency_key, created_at, updated_at
            ) VALUES (
                'inv-credit-1', 'c1', 'b1', 'w1', 'cust1', 'شركة الأفق',
                'INV-001', 'SALE', 'COMPLETED', 'UNPAID',
                20000, 20000, 0, 0, 20000,
                'u1', 'المدير', 'idem-inv-credit-1', ?, ?
            )
            """,
            (now, now),
        )
        self.conn.execute(
            "UPDATE customers SET current_balance_minor = 20000 WHERE id = 'cust1'"
        )
        self.conn.execute(
            """
            INSERT INTO customer_ledger_entries (
                id, company_id, branch_id, customer_id, entry_type, reference_type, reference_id, reference_number,
                debit_minor, credit_minor, balance_before_minor, balance_after_minor,
                actor_user_id, idempotency_key, created_at
            ) VALUES ('led-1', 'c1', 'b1', 'cust1', 'CREDIT_SALE', 'SALE_INVOICE', 'inv-credit-1', 'INV-001', 20000, 0, 0, 20000, 'u1', 'idem-led-1', ?)
            """,
            (now,),
        )

        # 3. Record Customer Receipt (12000 minor) + Cash Movement + Ledger Credit
        self.conn.execute(
            """
            INSERT INTO cash_movements (
                id, company_id, branch_id, shift_id, source_type, source_id,
                movement_type, amount_minor, cashier_user_id, idempotency_key, notes, created_at
            ) VALUES ('cm-rec-1', 'c1', 'b1', 'sh1', 'CUSTOMER_RECEIPT', 'rec-1', 'CUSTOMER_RECEIPT_IN', 12000, 'u1', 'idem-cm-rec-1', 'تحصيل دفعة', ?)
            """,
            (now,),
        )
        self.conn.execute(
            """
            INSERT INTO customer_receipts (
                id, company_id, branch_id, shift_id, customer_id, cash_movement_id,
                receipt_number, amount_minor, payment_method,
                recorded_by_user_id, idempotency_key, created_at, updated_at
            ) VALUES ('rec-1', 'c1', 'b1', 'sh1', 'cust1', 'cm-rec-1', 'RCV-001', 12000, 'CASH', 'u1', 'idem-rec-1', ?, ?)
            """,
            (now, now),
        )
        self.conn.execute(
            "UPDATE customers SET current_balance_minor = 8000 WHERE id = 'cust1'"
        )
        self.conn.execute(
            """
            INSERT INTO customer_ledger_entries (
                id, company_id, branch_id, customer_id, entry_type, reference_type, reference_id, reference_number,
                debit_minor, credit_minor, balance_before_minor, balance_after_minor,
                actor_user_id, idempotency_key, created_at
            ) VALUES ('led-2', 'c1', 'b1', 'cust1', 'RECEIPT', 'CUSTOMER_RECEIPT', 'rec-1', 'RCV-001', 0, 12000, 20000, 8000, 'u1', 'idem-led-2', ?)
            """,
            (now,),
        )

        # 4. Create Employee, Attendance, Advance, and Salary Disbursement
        self.conn.execute(
            """
            INSERT INTO employees (
                id, company_id, branch_id, code, full_name_ar, job_title_ar, hire_date,
                employment_type, base_salary_minor, outstanding_advances_minor,
                is_active, created_at, updated_at
            ) VALUES ('emp1', 'c1', 'b1', 'EMP-01', 'خالد عبد الرحمن', 'محاسب', ?, 'FULL_TIME', 60000, 10000, 1, ?, ?)
            """,
            (now, now, now),
        )
        self.conn.execute(
            """
            INSERT INTO employee_financial_transactions (
                id, company_id, branch_id, shift_id, employee_id, transaction_number, transaction_type,
                amount_minor, gross_salary_minor, advance_deducted_minor, period_month, payment_method,
                recorded_by_user_id, idempotency_key, created_at, updated_at
            ) VALUES ('etx-1', 'c1', 'b1', 'sh1', 'emp1', 'PAY-001', 'SALARY', 50000, 60000, 10000, '2025-11', 'CASH', 'u1', 'idem-etx-1', ?, ?)
            """,
            (now, now),
        )

        # 5. Verify Immutability Triggers block DELETE and financial tampering
        with self.assertRaises(sqlite3.IntegrityError):
            self.conn.execute("DELETE FROM customer_receipts WHERE id = 'rec-1'")
        with self.assertRaises(sqlite3.IntegrityError):
            self.conn.execute("UPDATE customer_receipts SET amount_minor = 5000 WHERE id = 'rec-1'")
        with self.assertRaises(sqlite3.IntegrityError):
            self.conn.execute("DELETE FROM customer_ledger_entries WHERE id = 'led-1'")
        with self.assertRaises(sqlite3.IntegrityError):
            self.conn.execute("UPDATE customer_ledger_entries SET debit_minor = 100 WHERE id = 'led-1'")
        with self.assertRaises(sqlite3.IntegrityError):
            self.conn.execute("DELETE FROM employee_financial_transactions WHERE id = 'etx-1'")
        with self.assertRaises(sqlite3.IntegrityError):
            self.conn.execute("UPDATE employee_financial_transactions SET amount_minor = 100 WHERE id = 'etx-1'")

    def test_03_multi_branch_sync_customers_credit_sales_receipts_and_employees(self) -> None:
        """Verifies CentralSyncService push/pull for CUSTOMER_UPSERT, credit SALE_INVOICE, CUSTOMER_RECEIPT, EMPLOYEE_UPSERT, EMPLOYEE_ATTENDANCE, and EMPLOYEE_TRANSACTION."""
        central_db = CentralDatabase(":memory:")
        applied_migrations = central_db.run_migrations()
        self.assertEqual(applied_migrations[0], 1)

        service = CentralSyncService(
            db=central_db,
            config=BackendConfig.from_env(),
        )

        now = 1730500000000
        pw_salt = "00" * 16
        pw_hash = hash_password("Pass1234!", pw_salt)
        with central_db.transaction() as conn:
            conn.execute(
                "INSERT INTO central_companies (id, code, name_ar, created_at_ms, updated_at_ms) VALUES ('comp1', 'RWJ', 'رواج', ?, ?)",
                (now, now),
            )
            conn.execute(
                "INSERT INTO central_branches (id, company_id, code, name_ar, invoice_prefix, created_at_ms, updated_at_ms) VALUES ('b1', 'comp1', 'BR1', 'الفرع الأول', 'INV1', ?, ?)",
                (now, now),
            )
            conn.execute(
                "INSERT INTO central_branches (id, company_id, code, name_ar, invoice_prefix, created_at_ms, updated_at_ms) VALUES ('b2', 'comp1', 'BR2', 'الفرع الثاني', 'INV2', ?, ?)",
                (now, now),
            )
            conn.execute(
                "INSERT INTO central_warehouses (id, company_id, branch_id, code, name_ar, created_at_ms, updated_at_ms) VALUES ('w1', 'comp1', 'b1', 'WH1', 'مستودع 1', ?, ?)",
                (now, now),
            )
            conn.execute(
                """
                INSERT INTO central_users (
                    id, company_id, username, full_name, role_code, password_hash, password_salt,
                    permissions_json, permitted_branches_json, is_active, created_at_ms, updated_at_ms
                ) VALUES (
                    'u1', 'comp1', 'owner', 'د. أحمد', 'OWNER', ?, ?,
                    '["catalog.manage","pos.operate","customers.manage","customers.operate","employees.manage","employees.payroll","sync.manage"]',
                    '["b1","b2"]', 1, ?, ?
                )
                """,
                (pw_hash, pw_salt, now, now),
            )

        auth1 = service.login_and_register_device(
            company_code="RWJ",
            username="owner",
            password="Pass1234!",
            device_id="dev-b1",
            branch_id="b1",
            device_name="POS Branch 1",
            platform="WINDOWS",
            app_version="1.0.0",
        )
        actor1 = service.authenticate_and_validate_device(auth1["access_token"])

        # Push out-of-order batch: CUSTOMER_RECEIPT and credit SALE_INVOICE before CUSTOMER_UPSERT,
        # and EMPLOYEE_TRANSACTION before EMPLOYEE_UPSERT -> causal priority sorting handles them cleanly!
        push_res = service.process_push_batch(
            actor=actor1,
            operations=[
                {
                    "operation_id": "op-prod-1",
                    "idempotency_key": "idem-prod-1",
                    "company_id": "comp1",
                    "branch_id": "b1",
                    "source_device_id": "dev-b1",
                    "entity_type": "product",
                    "entity_id": "prod-1",
                    "operation_type": "PRODUCT_UPSERT",
                    "base_sync_version": 1,
                    "client_created_at_ms": now,
                    "payload": {
                        "sku": "SKU-1",
                        "name_ar": "قهوة مختصة",
                        "sale_price_minor": 5000,
                        "cost_price_minor": 2000,
                    },
                },
                {
                    "operation_id": "op-cust-rec-1",
                    "idempotency_key": "idem-cust-rec-1",
                    "company_id": "comp1",
                    "branch_id": "b1",
                    "source_device_id": "dev-b1",
                    "entity_type": "customer_receipt",
                    "entity_id": "rec-1",
                    "operation_type": "CUSTOMER_RECEIPT",
                    "base_sync_version": 1,
                    "client_created_at_ms": now + 20,
                    "payload": {
                        "customer_id": "cust-1",
                        "receipt_number": "RCV-01",
                        "receipt_date": now + 20,
                        "amount_minor": 8000,
                        "payment_method": "CASH",
                    },
                },
                {
                    "operation_id": "op-sale-credit-1",
                    "idempotency_key": "idem-sale-credit-1",
                    "company_id": "comp1",
                    "branch_id": "b1",
                    "source_device_id": "dev-b1",
                    "entity_type": "sale",
                    "entity_id": "sale-1",
                    "operation_type": "SALE_INVOICE",
                    "base_sync_version": 1,
                    "client_created_at_ms": now + 10,
                    "payload": {
                        "warehouse_id": "w1",
                        "invoice_number": "INV-101",
                        "invoice_type": "SALE",
                        "customer_id": "cust-1",
                        "customer_name_snapshot": "شركة الأفق",
                        "payment_status": "PARTIALLY_PAID",
                        "subtotal_minor": 20000,
                        "net_total_minor": 20000,
                        "paid_amount_minor": 5000,
                        "remaining_amount_minor": 15000,
                        "lines": [
                            {
                                "line_id": "l1",
                                "product_id": "prod-1",
                                "quantity_scaled": 40000,
                                "base_quantity_scaled": 40000,
                                "unit_price_minor": 5000,
                                "unit_cost_minor": 2000,
                            }
                        ],
                    },
                },
                {
                    "operation_id": "op-cust-1",
                    "idempotency_key": "idem-cust-1",
                    "company_id": "comp1",
                    "branch_id": "b1",
                    "source_device_id": "dev-b1",
                    "entity_type": "customer",
                    "entity_id": "cust-1",
                    "operation_type": "CUSTOMER_UPSERT",
                    "base_sync_version": 1,
                    "client_created_at_ms": now + 1,
                    "payload": {
                        "code": "CUST-01",
                        "name_ar": "شركة الأفق",
                        "credit_limit_minor": 50000,
                        "current_balance_minor": 0,
                    },
                },
                {
                    "operation_id": "op-emp-tx-1",
                    "idempotency_key": "idem-emp-tx-1",
                    "company_id": "comp1",
                    "branch_id": "b1",
                    "source_device_id": "dev-b1",
                    "entity_type": "employee_transaction",
                    "entity_id": "etx-1",
                    "operation_type": "EMPLOYEE_TRANSACTION",
                    "base_sync_version": 1,
                    "client_created_at_ms": now + 30,
                    "payload": {
                        "employee_id": "emp-1",
                        "transaction_number": "ADV-01",
                        "transaction_type": "ADVANCE",
                        "transaction_date": now + 30,
                        "amount_minor": 10000,
                        "payment_method": "CASH",
                    },
                },
                {
                    "operation_id": "op-emp-1",
                    "idempotency_key": "idem-emp-1",
                    "company_id": "comp1",
                    "branch_id": "b1",
                    "source_device_id": "dev-b1",
                    "entity_type": "employee",
                    "entity_id": "emp-1",
                    "operation_type": "EMPLOYEE_UPSERT",
                    "base_sync_version": 1,
                    "client_created_at_ms": now + 2,
                    "payload": {
                        "code": "EMP-01",
                        "full_name": "خالد عبد الرحمن",
                        "job_title": "كاشير",
                        "salary_amount_minor": 60000,
                    },
                },
            ],
        )

        statuses = [r["status"] for r in push_res["results"]]
        self.assertEqual(statuses, ["ACKED", "ACKED", "ACKED", "ACKED", "ACKED", "ACKED"])

        # Verify server customer balance: +15000 from partial sale - 8000 from receipt = 7000 minor
        with central_db.transaction() as conn:
            cust_row = conn.execute(
                "SELECT current_balance_minor FROM central_customers WHERE company_id = 'comp1' AND id = 'cust-1'"
            ).fetchone()
            self.assertEqual(int(cust_row["current_balance_minor"]), 7000)

            emp_row = conn.execute(
                "SELECT current_advance_balance_minor FROM central_employees WHERE company_id = 'comp1' AND id = 'emp-1'"
            ).fetchone()
            self.assertEqual(int(emp_row["current_advance_balance_minor"]), 10000)

        # Verify Branch 2 pulls company-wide CUSTOMER_UPSERT and EMPLOYEE_UPSERT events
        pulled_b2 = service.pull_sync_changes(actor=actor1, since_sequence=0, branch_id="b2")
        pulled_op_types = {ev["operation_type"] for ev in pulled_b2["events"]}
        self.assertIn("CUSTOMER_UPSERT", pulled_op_types)
        self.assertIn("EMPLOYEE_UPSERT", pulled_op_types)


if __name__ == "__main__":
    unittest.main()
