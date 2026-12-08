-- 004_hardening.sql
-- Indexes for the queries this backend actually runs, plus one uniqueness
-- rule the public menu needs.
--
-- Portable between SQLite and PostgreSQL. No CONCURRENTLY (not allowed through
-- a PgBouncer transaction pooler), no extensions, no superuser requirements.

-- The public menu is addressed by slug alone (the link is /?m=<slug>), so two
-- companies must not be able to own the same slug: the server could not tell
-- which menu to serve. On a database that already has duplicates this statement
-- fails loudly at deploy time, which is the honest outcome: pick a new slug for
-- one of them and re-run.
CREATE UNIQUE INDEX IF NOT EXISTS ux_central_emenus_slug
    ON central_emenus (slug);

-- Sync log: the cursor query filters by company and status, ordered by sequence.
CREATE INDEX IF NOT EXISTS idx_sync_log_company_status_seq
    ON central_sync_operations_log (company_id, status, server_sequence);

-- Open conflicts are read on every pull.
CREATE INDEX IF NOT EXISTS idx_sync_conflicts_open
    ON central_sync_conflicts (company_id, status, detected_at_ms);

-- Device list and revocation lookups.
CREATE INDEX IF NOT EXISTS idx_devices_company_status
    ON central_devices (company_id, status);

-- Reporting reads invoices by branch over a time window.
CREATE INDEX IF NOT EXISTS idx_sales_invoices_branch_time
    ON central_sales_invoices (company_id, branch_id, client_created_at_ms);

-- Ledger reads per customer.
CREATE INDEX IF NOT EXISTS idx_customer_ledger_customer
    ON central_customer_ledger_entries (company_id, customer_id, client_created_at_ms);

-- Stock movements by the document that produced them.
CREATE INDEX IF NOT EXISTS idx_stock_movements_reference
    ON central_stock_movements (company_id, reference_id);

-- Barcode lookup in the app.
CREATE INDEX IF NOT EXISTS idx_products_barcode
    ON central_products (company_id, barcode);

-- The app pulls public orders by time.
CREATE INDEX IF NOT EXISTS idx_emenus_orders_company_time
    ON central_emenus_orders (company_id, created_at_ms);

-- Audit reads per company.
CREATE INDEX IF NOT EXISTS idx_audit_logs_company_time
    ON central_audit_logs (company_id, created_at_ms);

-- Employees and attendance by branch.
CREATE INDEX IF NOT EXISTS idx_employees_branch
    ON central_employees (company_id, branch_id, status);
