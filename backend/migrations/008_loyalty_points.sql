-- 008_loyalty_points.sql
-- Loyalty points: a balance on the customer, and a ledger of every change.
--
-- The device decides how many points a sale earns and sends one ledger row per
-- change. The server stores the row and moves the balance by the same delta, in
-- the same transaction, and only the first time it sees that idempotency key, so
-- a replayed push can never double a customer's balance.
--
-- Points never change a sale total: they are a thank-you kept beside the sale,
-- not a discount applied to it.

-- 1. The balance the customer screen shows.
ALTER TABLE central_customers ADD COLUMN loyalty_points INTEGER NOT NULL DEFAULT 0;

-- 2. The ledger.
CREATE TABLE IF NOT EXISTS central_loyalty_point_transactions (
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
    computed_at_ms INTEGER NOT NULL,
    idempotency_key TEXT NOT NULL,
    client_created_at_ms INTEGER NOT NULL,
    server_received_at_ms INTEGER NOT NULL,
    UNIQUE (company_id, idempotency_key),
    FOREIGN KEY (company_id, customer_id) REFERENCES central_customers(company_id, id) ON DELETE RESTRICT
);

CREATE INDEX IF NOT EXISTS idx_central_loyalty_customer
    ON central_loyalty_point_transactions (company_id, customer_id, computed_at_ms);
