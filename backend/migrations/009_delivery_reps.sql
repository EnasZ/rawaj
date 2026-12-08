-- 009_delivery_reps.sql
-- Delivery reps and the orders handed to them.
--
-- A rep is a driver the shop assigns invoices to; an assignment is one invoice
-- and what happened to it. The device sends both, the server stores them and
-- refuses nothing except a malformed row or an assignment for a rep it has not
-- received yet (retryable, so the batch is not lost).
--
-- A delivery never changes a sale: the delivery fee is what the rep collected,
-- recorded beside the invoice, not a line on it.

CREATE TABLE IF NOT EXISTS central_delivery_reps (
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
    client_created_at_ms INTEGER NOT NULL,
    server_received_at_ms INTEGER NOT NULL,
    UNIQUE (company_id, id),
    UNIQUE (company_id, code)
);

CREATE TABLE IF NOT EXISTS central_delivery_assignments (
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
    assigned_at_ms INTEGER NOT NULL,
    delivered_at_ms INTEGER,
    note TEXT,
    idempotency_key TEXT NOT NULL,
    client_created_at_ms INTEGER NOT NULL,
    server_received_at_ms INTEGER NOT NULL,
    UNIQUE (company_id, id),
    UNIQUE (company_id, idempotency_key),
    FOREIGN KEY (company_id, rep_id) REFERENCES central_delivery_reps(company_id, id) ON DELETE RESTRICT
);

CREATE INDEX IF NOT EXISTS idx_central_delivery_assignments_rep
    ON central_delivery_assignments (company_id, rep_id, assigned_at_ms);
