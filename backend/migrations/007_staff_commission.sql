-- 007_staff_commission.sql
-- Staff sales commission: a rule on the employee, and a ledger of what each
-- employee earned on each sale.
--
-- The device computes the commission when the sale is saved and sends one row
-- per invoice. The server stores the row and recomputes nothing: a commission
-- never changes a sale total, and the sale the row points at was already
-- validated by the sale operation itself. The ledger is unique per company and
-- idempotency key, and unique per (invoice, employee), so a replayed push can
-- not pay an employee twice for the same invoice.

-- 1. The rule lives on the employee. linked_user_id already exists from 001,
-- so only the commission columns are new here.
ALTER TABLE central_employees ADD COLUMN commission_type TEXT NOT NULL DEFAULT 'NONE';
ALTER TABLE central_employees ADD COLUMN commission_rate_bps INTEGER NOT NULL DEFAULT 0;
ALTER TABLE central_employees ADD COLUMN commission_fixed_minor INTEGER NOT NULL DEFAULT 0;

-- 2. The ledger.
CREATE TABLE IF NOT EXISTS central_employee_commissions (
    id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL,
    branch_id TEXT NOT NULL,
    employee_id TEXT NOT NULL,
    invoice_id TEXT NOT NULL,
    invoice_number TEXT NOT NULL,
    commission_type TEXT NOT NULL DEFAULT 'NONE',
    rate_bps INTEGER NOT NULL DEFAULT 0,
    fixed_minor INTEGER NOT NULL DEFAULT 0,
    base_amount_minor INTEGER NOT NULL DEFAULT 0,
    item_count INTEGER NOT NULL DEFAULT 0,
    commission_minor INTEGER NOT NULL DEFAULT 0,
    computed_at_ms INTEGER NOT NULL,
    idempotency_key TEXT NOT NULL,
    client_created_at_ms INTEGER NOT NULL,
    server_received_at_ms INTEGER NOT NULL,
    UNIQUE (company_id, idempotency_key),
    UNIQUE (company_id, invoice_id, employee_id),
    FOREIGN KEY (company_id, employee_id) REFERENCES central_employees(company_id, id) ON DELETE RESTRICT
);

CREATE INDEX IF NOT EXISTS idx_central_employee_commissions_period
    ON central_employee_commissions (company_id, computed_at_ms);
