-- =============================================================================
-- BizFlow Central Synchronization Backend — Migration 001
-- Target DBMS: PostgreSQL 15+ (Compatible with SQLite 3.35+ for CI/Testing)
-- =============================================================================

CREATE TABLE IF NOT EXISTS schema_migrations (
    version INTEGER PRIMARY KEY NOT NULL,
    name TEXT NOT NULL,
    applied_at_ms BIGINT NOT NULL
);

CREATE TABLE IF NOT EXISTS central_companies (
    id TEXT PRIMARY KEY NOT NULL,
    code TEXT NOT NULL UNIQUE,
    name_ar TEXT NOT NULL,
    name_en TEXT,
    base_currency TEXT NOT NULL DEFAULT 'SAR',
    allow_negative_stock INTEGER NOT NULL DEFAULT 0,
    is_active INTEGER NOT NULL DEFAULT 1,
    created_at_ms BIGINT NOT NULL,
    updated_at_ms BIGINT NOT NULL
);

CREATE TABLE IF NOT EXISTS central_branches (
    id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL REFERENCES central_companies(id) ON DELETE RESTRICT,
    code TEXT NOT NULL,
    name_ar TEXT NOT NULL,
    name_en TEXT,
    invoice_prefix TEXT NOT NULL,
    is_active INTEGER NOT NULL DEFAULT 1,
    created_at_ms BIGINT NOT NULL,
    updated_at_ms BIGINT NOT NULL,
    UNIQUE(company_id, id),
    UNIQUE(company_id, code)
);

CREATE TABLE IF NOT EXISTS central_warehouses (
    id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL REFERENCES central_companies(id) ON DELETE RESTRICT,
    branch_id TEXT NOT NULL,
    code TEXT NOT NULL,
    name_ar TEXT NOT NULL,
    is_active INTEGER NOT NULL DEFAULT 1,
    created_at_ms BIGINT NOT NULL,
    updated_at_ms BIGINT NOT NULL,
    UNIQUE(company_id, id),
    UNIQUE(company_id, code),
    FOREIGN KEY (company_id, branch_id) REFERENCES central_branches(company_id, id) ON DELETE RESTRICT
);

CREATE TABLE IF NOT EXISTS central_users (
    id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL REFERENCES central_companies(id) ON DELETE RESTRICT,
    username TEXT NOT NULL,
    full_name TEXT NOT NULL,
    role_code TEXT NOT NULL,
    password_hash TEXT NOT NULL,
    password_salt TEXT NOT NULL,
    permissions_json TEXT NOT NULL DEFAULT '[]',
    permitted_branches_json TEXT NOT NULL DEFAULT '[]',
    is_active INTEGER NOT NULL DEFAULT 1,
    created_at_ms BIGINT NOT NULL,
    updated_at_ms BIGINT NOT NULL,
    UNIQUE(company_id, id),
    UNIQUE(company_id, username)
);

CREATE TABLE IF NOT EXISTS central_devices (
    device_id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL REFERENCES central_companies(id) ON DELETE RESTRICT,
    branch_id TEXT NOT NULL,
    device_name TEXT NOT NULL,
    platform TEXT NOT NULL,
    app_version TEXT NOT NULL,
    registered_by_user_id TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'ACTIVE',
    revoked_at_ms BIGINT,
    revoked_by_user_id TEXT,
    revocation_reason TEXT,
    last_seen_at_ms BIGINT NOT NULL,
    last_sync_sequence BIGINT NOT NULL DEFAULT 0,
    created_at_ms BIGINT NOT NULL,
    updated_at_ms BIGINT NOT NULL,
    UNIQUE(company_id, device_id),
    FOREIGN KEY (company_id, branch_id) REFERENCES central_branches(company_id, id) ON DELETE RESTRICT
);

CREATE TABLE IF NOT EXISTS central_products (
    id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL REFERENCES central_companies(id) ON DELETE RESTRICT,
    sku TEXT NOT NULL,
    barcode TEXT,
    name_ar TEXT NOT NULL,
    name_en TEXT,
    sale_price_minor BIGINT NOT NULL,
    cost_price_minor BIGINT NOT NULL DEFAULT 0,
    tax_rate_bps INTEGER NOT NULL DEFAULT 1500,
    is_active INTEGER NOT NULL DEFAULT 1,
    sync_version INTEGER NOT NULL DEFAULT 1,
    last_modified_by_device_id TEXT NOT NULL,
    last_modified_by_user_id TEXT NOT NULL,
    client_updated_at_ms BIGINT NOT NULL,
    server_updated_at_ms BIGINT NOT NULL,
    UNIQUE(company_id, id),
    UNIQUE(company_id, sku)
);

CREATE TABLE IF NOT EXISTS central_sales_invoices (
    id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL REFERENCES central_companies(id) ON DELETE RESTRICT,
    branch_id TEXT NOT NULL,
    warehouse_id TEXT NOT NULL,
    invoice_number TEXT NOT NULL,
    invoice_type TEXT NOT NULL DEFAULT 'SALE',
    status TEXT NOT NULL DEFAULT 'COMPLETED',
    original_invoice_id TEXT,
    customer_id TEXT,
    customer_name_snapshot TEXT,
    payment_status TEXT NOT NULL DEFAULT 'PAID',
    subtotal_minor BIGINT NOT NULL,
    discount_total_minor BIGINT NOT NULL DEFAULT 0,
    tax_total_minor BIGINT NOT NULL DEFAULT 0,
    net_total_minor BIGINT NOT NULL,
    paid_amount_minor BIGINT NOT NULL,
    remaining_amount_minor BIGINT NOT NULL DEFAULT 0,
    due_date BIGINT,
    cashier_user_id TEXT NOT NULL,
    source_device_id TEXT NOT NULL,
    idempotency_key TEXT NOT NULL,
    lines_json TEXT NOT NULL,
    payload_sha256 TEXT NOT NULL,
    client_created_at_ms BIGINT NOT NULL,
    server_received_at_ms BIGINT NOT NULL,
    UNIQUE(company_id, id),
    UNIQUE(company_id, idempotency_key),
    FOREIGN KEY (company_id, branch_id) REFERENCES central_branches(company_id, id) ON DELETE RESTRICT
);

CREATE TABLE IF NOT EXISTS central_stock_movements (
    id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL REFERENCES central_companies(id) ON DELETE RESTRICT,
    branch_id TEXT NOT NULL,
    warehouse_id TEXT NOT NULL,
    product_id TEXT NOT NULL,
    movement_type TEXT NOT NULL,
    reference_type TEXT NOT NULL,
    reference_id TEXT NOT NULL,
    quantity_delta_scaled BIGINT NOT NULL,
    unit_cost_minor BIGINT NOT NULL DEFAULT 0,
    source_device_id TEXT NOT NULL,
    created_by_user_id TEXT NOT NULL,
    idempotency_key TEXT NOT NULL,
    client_created_at_ms BIGINT NOT NULL,
    server_received_at_ms BIGINT NOT NULL,
    UNIQUE(company_id, id),
    UNIQUE(company_id, idempotency_key),
    FOREIGN KEY (company_id, branch_id) REFERENCES central_branches(company_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (company_id, warehouse_id) REFERENCES central_warehouses(company_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (company_id, product_id) REFERENCES central_products(company_id, id) ON DELETE RESTRICT
);

CREATE TABLE IF NOT EXISTS central_inventory_balances (
    company_id TEXT NOT NULL REFERENCES central_companies(id) ON DELETE RESTRICT,
    branch_id TEXT NOT NULL,
    warehouse_id TEXT NOT NULL,
    product_id TEXT NOT NULL,
    on_hand_scaled BIGINT NOT NULL DEFAULT 0,
    reserved_scaled BIGINT NOT NULL DEFAULT 0,
    in_transit_scaled BIGINT NOT NULL DEFAULT 0,
    updated_at_ms BIGINT NOT NULL,
    PRIMARY KEY (company_id, warehouse_id, product_id)
);

CREATE TABLE IF NOT EXISTS central_purchases (
    id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL REFERENCES central_companies(id) ON DELETE RESTRICT,
    branch_id TEXT NOT NULL,
    warehouse_id TEXT NOT NULL,
    supplier_id TEXT NOT NULL,
    invoice_number TEXT NOT NULL,
    invoice_type TEXT NOT NULL DEFAULT 'PURCHASE',
    status TEXT NOT NULL DEFAULT 'RECEIVED',
    original_invoice_id TEXT,
    net_total_minor BIGINT NOT NULL,
    source_device_id TEXT NOT NULL,
    created_by_user_id TEXT NOT NULL,
    idempotency_key TEXT NOT NULL,
    lines_json TEXT NOT NULL,
    client_created_at_ms BIGINT NOT NULL,
    server_received_at_ms BIGINT NOT NULL,
    UNIQUE(company_id, id),
    UNIQUE(company_id, idempotency_key)
);

CREATE TABLE IF NOT EXISTS central_transfers (
    id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL REFERENCES central_companies(id) ON DELETE RESTRICT,
    source_branch_id TEXT NOT NULL,
    source_warehouse_id TEXT NOT NULL,
    destination_branch_id TEXT NOT NULL,
    destination_warehouse_id TEXT NOT NULL,
    transfer_number TEXT NOT NULL,
    status TEXT NOT NULL,
    dispatch_idempotency_key TEXT NOT NULL,
    receive_idempotency_key TEXT,
    source_device_id TEXT NOT NULL,
    received_by_device_id TEXT,
    lines_json TEXT NOT NULL,
    client_dispatched_at_ms BIGINT NOT NULL,
    client_received_at_ms BIGINT,
    server_updated_at_ms BIGINT NOT NULL,
    UNIQUE(company_id, id),
    UNIQUE(company_id, dispatch_idempotency_key)
);

CREATE TABLE IF NOT EXISTS central_sync_operations_log (
    server_sequence INTEGER PRIMARY KEY AUTOINCREMENT,
    operation_id TEXT NOT NULL,
    idempotency_key TEXT NOT NULL,
    company_id TEXT NOT NULL REFERENCES central_companies(id) ON DELETE RESTRICT,
    branch_id TEXT NOT NULL,
    source_device_id TEXT NOT NULL,
    actor_user_id TEXT NOT NULL,
    entity_type TEXT NOT NULL,
    entity_id TEXT NOT NULL,
    operation_type TEXT NOT NULL,
    base_sync_version INTEGER NOT NULL DEFAULT 1,
    applied_sync_version INTEGER NOT NULL DEFAULT 1,
    status TEXT NOT NULL,
    payload_json TEXT NOT NULL,
    result_json TEXT NOT NULL,
    client_created_at_ms BIGINT NOT NULL,
    server_received_at_ms BIGINT NOT NULL,
    UNIQUE(company_id, idempotency_key),
    UNIQUE(company_id, operation_id)
);

CREATE INDEX IF NOT EXISTS idx_central_sync_log_cursor
    ON central_sync_operations_log(company_id, server_sequence ASC);

CREATE TABLE IF NOT EXISTS central_sync_conflicts (
    id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL REFERENCES central_companies(id) ON DELETE RESTRICT,
    branch_id TEXT NOT NULL,
    source_device_id TEXT NOT NULL,
    actor_user_id TEXT NOT NULL,
    operation_id TEXT NOT NULL,
    entity_type TEXT NOT NULL,
    entity_id TEXT NOT NULL,
    conflict_code TEXT NOT NULL,
    base_sync_version INTEGER NOT NULL,
    server_sync_version INTEGER NOT NULL,
    client_payload_json TEXT NOT NULL,
    server_payload_json TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'OPEN',
    resolution_strategy TEXT,
    resolved_by_user_id TEXT,
    resolution_notes TEXT,
    client_created_at_ms BIGINT NOT NULL,
    detected_at_ms BIGINT NOT NULL,
    resolved_at_ms BIGINT
);

CREATE TABLE IF NOT EXISTS central_audit_logs (
    id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL,
    branch_id TEXT,
    device_id TEXT,
    actor_user_id TEXT NOT NULL,
    action_key TEXT NOT NULL,
    entity_type TEXT NOT NULL,
    entity_id TEXT NOT NULL,
    details_json TEXT NOT NULL,
    created_at_ms BIGINT NOT NULL
);

CREATE TABLE IF NOT EXISTS central_customers (
    id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL REFERENCES central_companies(id) ON DELETE RESTRICT,
    branch_id TEXT,
    code TEXT NOT NULL,
    name_ar TEXT NOT NULL,
    name_en TEXT,
    phone TEXT,
    email TEXT,
    address TEXT,
    tax_number TEXT,
    credit_limit_minor BIGINT NOT NULL DEFAULT 0,
    current_balance_minor BIGINT NOT NULL DEFAULT 0,
    notes TEXT,
    is_active INTEGER NOT NULL DEFAULT 1,
    sync_version INTEGER NOT NULL DEFAULT 1,
    last_modified_by_device_id TEXT NOT NULL,
    last_modified_by_user_id TEXT NOT NULL,
    client_updated_at_ms BIGINT NOT NULL,
    server_updated_at_ms BIGINT NOT NULL,
    UNIQUE(company_id, id),
    UNIQUE(company_id, code)
);

CREATE TABLE IF NOT EXISTS central_customer_receipts (
    id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL REFERENCES central_companies(id) ON DELETE RESTRICT,
    branch_id TEXT NOT NULL,
    customer_id TEXT NOT NULL,
    receipt_number TEXT NOT NULL,
    receipt_date BIGINT NOT NULL,
    amount_minor BIGINT NOT NULL,
    payment_method TEXT NOT NULL DEFAULT 'CASH',
    reference_number TEXT,
    notes TEXT,
    cash_shift_id TEXT,
    cash_movement_id TEXT,
    source_device_id TEXT NOT NULL,
    created_by_user_id TEXT NOT NULL,
    idempotency_key TEXT NOT NULL,
    client_created_at_ms BIGINT NOT NULL,
    server_received_at_ms BIGINT NOT NULL,
    UNIQUE(company_id, id),
    UNIQUE(company_id, idempotency_key),
    FOREIGN KEY (company_id, branch_id) REFERENCES central_branches(company_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (company_id, customer_id) REFERENCES central_customers(company_id, id) ON DELETE RESTRICT
);

CREATE TABLE IF NOT EXISTS central_customer_ledger_entries (
    id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL REFERENCES central_companies(id) ON DELETE RESTRICT,
    branch_id TEXT NOT NULL,
    customer_id TEXT NOT NULL,
    entry_type TEXT NOT NULL,
    reference_type TEXT NOT NULL,
    reference_id TEXT NOT NULL,
    debit_minor BIGINT NOT NULL DEFAULT 0,
    credit_minor BIGINT NOT NULL DEFAULT 0,
    balance_after_minor BIGINT NOT NULL,
    notes TEXT,
    created_by_user_id TEXT NOT NULL,
    client_created_at_ms BIGINT NOT NULL,
    server_received_at_ms BIGINT NOT NULL,
    UNIQUE(company_id, id),
    FOREIGN KEY (company_id, branch_id) REFERENCES central_branches(company_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (company_id, customer_id) REFERENCES central_customers(company_id, id) ON DELETE RESTRICT
);

CREATE TABLE IF NOT EXISTS central_employees (
    id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL REFERENCES central_companies(id) ON DELETE RESTRICT,
    branch_id TEXT NOT NULL,
    linked_user_id TEXT,
    code TEXT NOT NULL,
    full_name TEXT NOT NULL,
    phone TEXT,
    national_id TEXT,
    job_title TEXT NOT NULL,
    hire_date BIGINT NOT NULL,
    salary_type TEXT NOT NULL DEFAULT 'MONTHLY',
    salary_amount_minor BIGINT NOT NULL DEFAULT 0,
    work_hours_per_day INTEGER NOT NULL DEFAULT 8,
    current_advance_balance_minor BIGINT NOT NULL DEFAULT 0,
    status TEXT NOT NULL DEFAULT 'ACTIVE',
    notes TEXT,
    sync_version INTEGER NOT NULL DEFAULT 1,
    last_modified_by_device_id TEXT NOT NULL,
    last_modified_by_user_id TEXT NOT NULL,
    client_updated_at_ms BIGINT NOT NULL,
    server_updated_at_ms BIGINT NOT NULL,
    UNIQUE(company_id, id),
    UNIQUE(company_id, code),
    FOREIGN KEY (company_id, branch_id) REFERENCES central_branches(company_id, id) ON DELETE RESTRICT
);

CREATE TABLE IF NOT EXISTS central_employee_attendance (
    id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL REFERENCES central_companies(id) ON DELETE RESTRICT,
    branch_id TEXT NOT NULL,
    employee_id TEXT NOT NULL,
    attendance_date TEXT NOT NULL,
    check_in_at BIGINT,
    check_out_at BIGINT,
    status TEXT NOT NULL DEFAULT 'PRESENT',
    notes TEXT,
    sync_version INTEGER NOT NULL DEFAULT 1,
    source_device_id TEXT NOT NULL,
    recorded_by_user_id TEXT NOT NULL,
    client_updated_at_ms BIGINT NOT NULL,
    server_updated_at_ms BIGINT NOT NULL,
    UNIQUE(company_id, id),
    UNIQUE(company_id, employee_id, attendance_date),
    FOREIGN KEY (company_id, branch_id) REFERENCES central_branches(company_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (company_id, employee_id) REFERENCES central_employees(company_id, id) ON DELETE RESTRICT
);

CREATE TABLE IF NOT EXISTS central_employee_financial_transactions (
    id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL REFERENCES central_companies(id) ON DELETE RESTRICT,
    branch_id TEXT NOT NULL,
    employee_id TEXT NOT NULL,
    transaction_number TEXT NOT NULL,
    transaction_type TEXT NOT NULL,
    transaction_date BIGINT NOT NULL,
    amount_minor BIGINT NOT NULL,
    advance_deducted_minor BIGINT NOT NULL DEFAULT 0,
    period_label TEXT,
    payment_method TEXT NOT NULL DEFAULT 'CASH',
    cash_shift_id TEXT,
    cash_movement_id TEXT,
    notes TEXT,
    source_device_id TEXT NOT NULL,
    created_by_user_id TEXT NOT NULL,
    idempotency_key TEXT NOT NULL,
    client_created_at_ms BIGINT NOT NULL,
    server_received_at_ms BIGINT NOT NULL,
    UNIQUE(company_id, id),
    UNIQUE(company_id, idempotency_key),
    FOREIGN KEY (company_id, branch_id) REFERENCES central_branches(company_id, id) ON DELETE RESTRICT,
    FOREIGN KEY (company_id, employee_id) REFERENCES central_employees(company_id, id) ON DELETE RESTRICT
);

