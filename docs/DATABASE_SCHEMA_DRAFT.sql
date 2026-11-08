-- ============================================================================
-- BizFlow MVP v1.0 — Preliminary SQLite / Drift Relational Schema Draft
-- Engine: SQLite 3 (WAL Mode, Foreign Keys Enforced, Strict ACID Transactions)
-- Primary Keys: UUIDv7 (36-char time-ordered string)
-- Monetary Values: BIGINT minor units (or scaled * 10000 for unit costs/qty)
-- ============================================================================

PRAGMA journal_mode = WAL;
PRAGMA synchronous = NORMAL;
PRAGMA foreign_keys = ON;

-- ----------------------------------------------------------------------------
-- 1. TENANCY & ORGANIZATION (COMPANIES, BRANCHES, WAREHOUSES)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS companies (
    id TEXT PRIMARY KEY NOT NULL,
    code TEXT NOT NULL UNIQUE,
    name_ar TEXT NOT NULL,
    name_en TEXT,
    tax_number TEXT,
    base_currency TEXT NOT NULL DEFAULT 'SAR',
    currency_minor_digits INTEGER NOT NULL DEFAULT 2,
    costing_method TEXT NOT NULL DEFAULT 'WEIGHTED_AVG', -- WEIGHTED_AVG
    allow_negative_stock INTEGER NOT NULL DEFAULT 1,      -- 1 = Warn & Allow, 0 = Strict Block
    is_active INTEGER NOT NULL DEFAULT 1,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER,
    sync_version INTEGER NOT NULL DEFAULT 1,
    sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY'
);

CREATE TABLE IF NOT EXISTS branches (
    id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    code TEXT NOT NULL,
    name_ar TEXT NOT NULL,
    name_en TEXT,
    phone TEXT,
    address TEXT,
    invoice_prefix TEXT NOT NULL, -- e.g. 'BR01-'
    is_main_branch INTEGER NOT NULL DEFAULT 0,
    is_active INTEGER NOT NULL DEFAULT 1,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER,
    sync_version INTEGER NOT NULL DEFAULT 1,
    sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
    UNIQUE(company_id, code),
    UNIQUE(company_id, invoice_prefix)
);

CREATE TABLE IF NOT EXISTS warehouses (
    id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    branch_id TEXT NOT NULL REFERENCES branches(id) ON DELETE RESTRICT,
    code TEXT NOT NULL,
    name_ar TEXT NOT NULL,
    name_en TEXT,
    is_default_pos_warehouse INTEGER NOT NULL DEFAULT 0,
    is_active INTEGER NOT NULL DEFAULT 1,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER,
    sync_version INTEGER NOT NULL DEFAULT 1,
    sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
    UNIQUE(company_id, code)
);

-- ----------------------------------------------------------------------------
-- 2. SECURITY, ROLES, PERMISSIONS & USERS
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS roles (
    id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    code TEXT NOT NULL, -- OWNER, BRANCH_MANAGER, ACCOUNTANT, CASHIER, WAREHOUSE_CLERK
    name_ar TEXT NOT NULL,
    name_en TEXT,
    is_system_role INTEGER NOT NULL DEFAULT 0,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER,
    UNIQUE(company_id, code)
);

CREATE TABLE IF NOT EXISTS role_permissions (
    id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    role_id TEXT NOT NULL REFERENCES roles(id) ON DELETE CASCADE,
    permission_key TEXT NOT NULL, -- e.g. 'pos.sale.create', 'pos.discount.override', 'inventory.adjust'
    is_allowed INTEGER NOT NULL DEFAULT 1,
    created_at INTEGER NOT NULL,
    UNIQUE(role_id, permission_key)
);

CREATE TABLE IF NOT EXISTS users (
    id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    default_branch_id TEXT REFERENCES branches(id) ON DELETE SET NULL,
    role_id TEXT NOT NULL REFERENCES roles(id) ON DELETE RESTRICT,
    username TEXT NOT NULL,
    full_name TEXT NOT NULL,
    password_hash TEXT NOT NULL,         -- Argon2id / PBKDF2-HMAC-SHA256
    password_salt TEXT NOT NULL,         -- 16-byte random hex salt
    supervisor_pin_hash TEXT,            -- Hashed 6-digit override PIN
    supervisor_pin_salt TEXT,
    max_discount_bps INTEGER NOT NULL DEFAULT 500, -- 500 = 5.00% max cashier discount without override
    failed_login_attempts INTEGER NOT NULL DEFAULT 0,
    locked_until INTEGER,
    is_active INTEGER NOT NULL DEFAULT 1,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER,
    sync_version INTEGER NOT NULL DEFAULT 1,
    sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
    UNIQUE(company_id, username)
);

-- ----------------------------------------------------------------------------
-- 3. MASTER CATALOG (CATEGORIES, UNITS, PRODUCTS, VARIANTS, BARCODES)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS categories (
    id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    parent_id TEXT REFERENCES categories(id) ON DELETE SET NULL,
    name_ar TEXT NOT NULL,
    name_en TEXT,
    sort_order INTEGER NOT NULL DEFAULT 0,
    is_active INTEGER NOT NULL DEFAULT 1,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER,
    sync_version INTEGER NOT NULL DEFAULT 1,
    sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY'
);

CREATE TABLE IF NOT EXISTS units_of_measure (
    id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    code TEXT NOT NULL, -- PCS, BOX, CTN, KG, LTR
    name_ar TEXT NOT NULL,
    name_en TEXT,
    allow_decimal_qty INTEGER NOT NULL DEFAULT 0,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER,
    sync_version INTEGER NOT NULL DEFAULT 1,
    sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
    UNIQUE(company_id, code)
);

CREATE TABLE IF NOT EXISTS products (
    id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    category_id TEXT REFERENCES categories(id) ON DELETE SET NULL,
    base_unit_id TEXT NOT NULL REFERENCES units_of_measure(id) ON DELETE RESTRICT,
    sku TEXT NOT NULL,
    name_ar TEXT NOT NULL,
    name_en TEXT,
    description TEXT,
    track_inventory INTEGER NOT NULL DEFAULT 1,
    has_variants INTEGER NOT NULL DEFAULT 0,
    track_expiry INTEGER NOT NULL DEFAULT 0,
    tax_rate_bps INTEGER NOT NULL DEFAULT 1500, -- 1500 = 15.00% VAT
    is_tax_inclusive INTEGER NOT NULL DEFAULT 1,
    reorder_level_scaled INTEGER NOT NULL DEFAULT 0, -- scaled * 10000
    is_active INTEGER NOT NULL DEFAULT 1,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER,
    sync_version INTEGER NOT NULL DEFAULT 1,
    sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
    UNIQUE(company_id, sku)
);

CREATE TABLE IF NOT EXISTS product_variants (
    id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    product_id TEXT NOT NULL REFERENCES products(id) ON DELETE CASCADE,
    variant_code TEXT NOT NULL, -- 'DEFAULT' for standard products, or 'BLK-XL' for clothing
    name_ar TEXT NOT NULL,
    name_en TEXT,
    attributes_json TEXT NOT NULL DEFAULT '{}', -- {"size":"XL","color":"Black"}
    last_purchase_cost_scaled INTEGER NOT NULL DEFAULT 0, -- scaled * 10000
    sale_price_minor INTEGER NOT NULL DEFAULT 0,
    min_sale_price_minor INTEGER NOT NULL DEFAULT 0,
    wholesale_price_minor INTEGER NOT NULL DEFAULT 0,
    is_active INTEGER NOT NULL DEFAULT 1,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER,
    sync_version INTEGER NOT NULL DEFAULT 1,
    sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
    UNIQUE(company_id, product_id, variant_code)
);

CREATE TABLE IF NOT EXISTS product_barcodes (
    id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    product_id TEXT NOT NULL REFERENCES products(id) ON DELETE CASCADE,
    variant_id TEXT NOT NULL REFERENCES product_variants(id) ON DELETE CASCADE,
    unit_id TEXT NOT NULL REFERENCES units_of_measure(id) ON DELETE RESTRICT,
    barcode TEXT NOT NULL,
    conversion_factor_scaled INTEGER NOT NULL DEFAULT 10000, -- 10000 = 1.0000 base unit; 120000 = 12 base units
    unit_sale_price_minor INTEGER NOT NULL,
    is_primary INTEGER NOT NULL DEFAULT 0,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER,
    sync_version INTEGER NOT NULL DEFAULT 1,
    sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
    UNIQUE(company_id, barcode)
);

-- ----------------------------------------------------------------------------
-- 4. INVENTORY BALANCES & IMMUTABLE MOVEMENT LEDGER
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS stock_balances (
    id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    branch_id TEXT NOT NULL REFERENCES branches(id) ON DELETE RESTRICT,
    warehouse_id TEXT NOT NULL REFERENCES warehouses(id) ON DELETE RESTRICT,
    product_id TEXT NOT NULL REFERENCES products(id) ON DELETE RESTRICT,
    variant_id TEXT NOT NULL REFERENCES product_variants(id) ON DELETE RESTRICT,
    quantity_on_hand_scaled INTEGER NOT NULL DEFAULT 0,    -- scaled * 10000
    reserved_quantity_scaled INTEGER NOT NULL DEFAULT 0,   -- in-transit or held
    weighted_avg_cost_scaled INTEGER NOT NULL DEFAULT 0,   -- scaled * 10000
    last_movement_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    sync_version INTEGER NOT NULL DEFAULT 1,
    sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
    UNIQUE(company_id, warehouse_id, variant_id)
);

CREATE TABLE IF NOT EXISTS inventory_movements (
    id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    branch_id TEXT NOT NULL REFERENCES branches(id) ON DELETE RESTRICT,
    warehouse_id TEXT NOT NULL REFERENCES warehouses(id) ON DELETE RESTRICT,
    product_id TEXT NOT NULL REFERENCES products(id) ON DELETE RESTRICT,
    variant_id TEXT NOT NULL REFERENCES product_variants(id) ON DELETE RESTRICT,
    movement_type TEXT NOT NULL, -- OPENING, PURCHASE, PURCHASE_RETURN, SALE, SALE_RETURN, ADJUSTMENT, TRANSFER_OUT, TRANSFER_IN
    reference_type TEXT NOT NULL, -- SALES_INVOICE, PURCHASE_INVOICE, STOCK_TRANSFER, MANUAL_ADJUSTMENT
    reference_id TEXT NOT NULL,
    quantity_delta_scaled INTEGER NOT NULL,       -- Positive for IN, Negative for OUT (scaled * 10000)
    balance_after_scaled INTEGER NOT NULL,        -- Snapshot of warehouse balance after movement
    unit_cost_scaled INTEGER NOT NULL,            -- Cost per base unit at movement time
    notes TEXT,
    performed_by_user_id TEXT NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
    occurred_at INTEGER NOT NULL,
    created_at INTEGER NOT NULL,
    idempotency_key TEXT NOT NULL UNIQUE,
    sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY'
);

-- ----------------------------------------------------------------------------
-- 5. CUSTOMERS, SUPPLIERS & TREASURY (CASHBOXES)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS customers (
    id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    code TEXT NOT NULL,
    name_ar TEXT NOT NULL,
    name_en TEXT,
    phone TEXT,
    tax_number TEXT,
    address TEXT,
    credit_limit_minor INTEGER NOT NULL DEFAULT 0,
    current_balance_minor INTEGER NOT NULL DEFAULT 0, -- Positive = Customer owes company (AR)
    is_credit_hold INTEGER NOT NULL DEFAULT 0,
    is_active INTEGER NOT NULL DEFAULT 1,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER,
    sync_version INTEGER NOT NULL DEFAULT 1,
    sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
    UNIQUE(company_id, code)
);

CREATE TABLE IF NOT EXISTS suppliers (
    id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    code TEXT NOT NULL,
    name_ar TEXT NOT NULL,
    name_en TEXT,
    phone TEXT,
    tax_number TEXT,
    address TEXT,
    current_balance_minor INTEGER NOT NULL DEFAULT 0, -- Positive = Company owes supplier (AP)
    is_active INTEGER NOT NULL DEFAULT 1,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER,
    sync_version INTEGER NOT NULL DEFAULT 1,
    sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
    UNIQUE(company_id, code)
);

CREATE TABLE IF NOT EXISTS cashboxes (
    id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    branch_id TEXT NOT NULL REFERENCES branches(id) ON DELETE RESTRICT,
    code TEXT NOT NULL,
    name_ar TEXT NOT NULL,
    name_en TEXT,
    box_type TEXT NOT NULL DEFAULT 'POS_DRAWER', -- POS_DRAWER, MAIN_SAFE, BANK_ACCOUNT
    currency TEXT NOT NULL DEFAULT 'SAR',
    current_balance_minor INTEGER NOT NULL DEFAULT 0,
    is_active INTEGER NOT NULL DEFAULT 1,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    deleted_at INTEGER,
    sync_version INTEGER NOT NULL DEFAULT 1,
    sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
    UNIQUE(company_id, code)
);

-- ----------------------------------------------------------------------------
-- 6. POS SHIFTS, SALES INVOICES & PURCHASES
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS pos_shifts (
    id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    branch_id TEXT NOT NULL REFERENCES branches(id) ON DELETE RESTRICT,
    cashbox_id TEXT NOT NULL REFERENCES cashboxes(id) ON DELETE RESTRICT,
    user_id TEXT NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
    shift_number TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'OPEN', -- OPEN, CLOSED
    opened_at INTEGER NOT NULL,
    closed_at INTEGER,
    opening_cash_minor INTEGER NOT NULL DEFAULT 0,
    total_cash_sales_minor INTEGER NOT NULL DEFAULT 0,
    total_cash_returns_minor INTEGER NOT NULL DEFAULT 0,
    total_cash_in_minor INTEGER NOT NULL DEFAULT 0,
    total_cash_out_minor INTEGER NOT NULL DEFAULT 0,
    expected_closing_cash_minor INTEGER NOT NULL DEFAULT 0,
    actual_closing_cash_minor INTEGER,
    variance_minor INTEGER,
    closing_notes TEXT,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    sync_version INTEGER NOT NULL DEFAULT 1,
    sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
    UNIQUE(company_id, branch_id, shift_number)
);

CREATE TABLE IF NOT EXISTS sales_invoices (
    id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    branch_id TEXT NOT NULL REFERENCES branches(id) ON DELETE RESTRICT,
    warehouse_id TEXT NOT NULL REFERENCES warehouses(id) ON DELETE RESTRICT,
    pos_shift_id TEXT REFERENCES pos_shifts(id) ON DELETE RESTRICT,
    customer_id TEXT REFERENCES customers(id) ON DELETE RESTRICT,
    original_invoice_id TEXT REFERENCES sales_invoices(id) ON DELETE RESTRICT, -- For SALE_RETURN
    invoice_number TEXT NOT NULL, -- Branch-prefixed sequential e.g. BR01-2026-000001
    invoice_type TEXT NOT NULL DEFAULT 'SALE', -- SALE, SALE_RETURN
    status TEXT NOT NULL DEFAULT 'COMPLETED',  -- COMPLETED, VOIDED
    payment_method TEXT NOT NULL DEFAULT 'CASH', -- CASH, CARD, CREDIT, SPLIT
    subtotal_minor INTEGER NOT NULL,
    discount_minor INTEGER NOT NULL DEFAULT 0,
    tax_minor INTEGER NOT NULL DEFAULT 0,
    total_minor INTEGER NOT NULL,
    paid_cash_minor INTEGER NOT NULL DEFAULT 0,
    paid_card_minor INTEGER NOT NULL DEFAULT 0,
    credit_due_minor INTEGER NOT NULL DEFAULT 0,
    created_by_user_id TEXT NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
    approved_by_user_id TEXT REFERENCES users(id) ON DELETE RESTRICT,
    issued_at INTEGER NOT NULL,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    idempotency_key TEXT NOT NULL UNIQUE,
    sync_version INTEGER NOT NULL DEFAULT 1,
    sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
    UNIQUE(company_id, invoice_number)
);

CREATE TABLE IF NOT EXISTS sales_invoice_lines (
    id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    sales_invoice_id TEXT NOT NULL REFERENCES sales_invoices(id) ON DELETE CASCADE,
    product_id TEXT NOT NULL REFERENCES products(id) ON DELETE RESTRICT,
    variant_id TEXT NOT NULL REFERENCES product_variants(id) ON DELETE RESTRICT,
    unit_id TEXT NOT NULL REFERENCES units_of_measure(id) ON DELETE RESTRICT,
    barcode_scanned TEXT,
    conversion_factor_scaled INTEGER NOT NULL DEFAULT 10000,
    quantity_scaled INTEGER NOT NULL,              -- In selected unit (scaled * 10000)
    base_quantity_scaled INTEGER NOT NULL,         -- Converted to base unit (scaled * 10000)
    unit_price_minor INTEGER NOT NULL,
    unit_cost_snapshot_scaled INTEGER NOT NULL,    -- Frozen Weighted Avg Cost at time of sale
    discount_minor INTEGER NOT NULL DEFAULT 0,
    tax_rate_bps INTEGER NOT NULL DEFAULT 1500,
    tax_minor INTEGER NOT NULL DEFAULT 0,
    line_total_minor INTEGER NOT NULL,
    created_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS purchase_invoices (
    id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    branch_id TEXT NOT NULL REFERENCES branches(id) ON DELETE RESTRICT,
    warehouse_id TEXT NOT NULL REFERENCES warehouses(id) ON DELETE RESTRICT,
    supplier_id TEXT NOT NULL REFERENCES suppliers(id) ON DELETE RESTRICT,
    invoice_number TEXT NOT NULL,
    supplier_reference_number TEXT,
    invoice_type TEXT NOT NULL DEFAULT 'PURCHASE', -- PURCHASE, PURCHASE_RETURN
    status TEXT NOT NULL DEFAULT 'POSTED',
    subtotal_minor INTEGER NOT NULL,
    discount_minor INTEGER NOT NULL DEFAULT 0,
    tax_minor INTEGER NOT NULL DEFAULT 0,
    total_minor INTEGER NOT NULL,
    paid_minor INTEGER NOT NULL DEFAULT 0,
    credit_due_minor INTEGER NOT NULL DEFAULT 0,
    created_by_user_id TEXT NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
    issued_at INTEGER NOT NULL,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    idempotency_key TEXT NOT NULL UNIQUE,
    sync_version INTEGER NOT NULL DEFAULT 1,
    sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
    UNIQUE(company_id, invoice_number)
);

-- ----------------------------------------------------------------------------
-- 7. INTER-WAREHOUSE STOCK TRANSFERS (TWO-STEP STATE MACHINE)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS stock_transfers (
    id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    transfer_number TEXT NOT NULL,
    source_branch_id TEXT NOT NULL REFERENCES branches(id) ON DELETE RESTRICT,
    source_warehouse_id TEXT NOT NULL REFERENCES warehouses(id) ON DELETE RESTRICT,
    dest_branch_id TEXT NOT NULL REFERENCES branches(id) ON DELETE RESTRICT,
    dest_warehouse_id TEXT NOT NULL REFERENCES warehouses(id) ON DELETE RESTRICT,
    status TEXT NOT NULL DEFAULT 'DRAFT', -- DRAFT, IN_TRANSIT, RECEIVED, CANCELLED
    dispatched_by_user_id TEXT REFERENCES users(id) ON DELETE RESTRICT,
    dispatched_at INTEGER,
    received_by_user_id TEXT REFERENCES users(id) ON DELETE RESTRICT,
    received_at INTEGER,
    notes TEXT,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    idempotency_key TEXT NOT NULL UNIQUE,
    sync_version INTEGER NOT NULL DEFAULT 1,
    sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY',
    UNIQUE(company_id, transfer_number)
);

-- ----------------------------------------------------------------------------
-- 8. FINANCIAL TRANSACTIONS, SYNC OUTBOX & IMMUTABLE AUDIT LOGS
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS financial_transactions (
    id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    branch_id TEXT NOT NULL REFERENCES branches(id) ON DELETE RESTRICT,
    cashbox_id TEXT REFERENCES cashboxes(id) ON DELETE RESTRICT,
    pos_shift_id TEXT REFERENCES pos_shifts(id) ON DELETE RESTRICT,
    customer_id TEXT REFERENCES customers(id) ON DELETE RESTRICT,
    supplier_id TEXT REFERENCES suppliers(id) ON DELETE RESTRICT,
    transaction_type TEXT NOT NULL, -- SALE_RECEIPT, SALE_REFUND, SUPPLIER_PAYMENT, CUSTOMER_RECEIPT, EXPENSE, SHIFT_FLOAT
    direction TEXT NOT NULL,        -- IN, OUT
    amount_minor INTEGER NOT NULL,
    reference_type TEXT,
    reference_id TEXT,
    description TEXT,
    performed_by_user_id TEXT NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
    occurred_at INTEGER NOT NULL,
    created_at INTEGER NOT NULL,
    idempotency_key TEXT NOT NULL UNIQUE,
    sync_status TEXT NOT NULL DEFAULT 'LOCAL_ONLY'
);

CREATE TABLE IF NOT EXISTS sync_outbox (
    event_id TEXT PRIMARY KEY NOT NULL, -- UUIDv7
    company_id TEXT NOT NULL,
    branch_id TEXT NOT NULL,
    entity_type TEXT NOT NULL,
    entity_id TEXT NOT NULL,
    operation TEXT NOT NULL,            -- UPSERT, APPEND_LEDGER
    payload_json TEXT NOT NULL,
    idempotency_key TEXT NOT NULL UNIQUE,
    retry_count INTEGER NOT NULL DEFAULT 0,
    last_error TEXT,
    status TEXT NOT NULL DEFAULT 'PENDING', -- PENDING, PROCESSING, SYNCED, FAILED_CONFLICT
    created_at INTEGER NOT NULL,
    synced_at INTEGER
);

CREATE TABLE IF NOT EXISTS audit_logs (
    id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL,
    branch_id TEXT,
    user_id TEXT NOT NULL,
    authorizer_user_id TEXT,            -- Populated when Supervisor PIN override is used
    action_key TEXT NOT NULL,           -- e.g. 'INVOICE_VOID', 'PRICE_OVERRIDE', 'STOCK_ADJUST', 'BACKUP_RESTORE'
    entity_type TEXT NOT NULL,
    entity_id TEXT NOT NULL,
    before_snapshot_json TEXT,
    after_snapshot_json TEXT,
    ip_or_device_id TEXT,
    created_at INTEGER NOT NULL
);

-- ----------------------------------------------------------------------------
-- 9. HIGH-PERFORMANCE COMPOSITE INDEXES FOR POS & REPORTING
-- ----------------------------------------------------------------------------
CREATE INDEX IF NOT EXISTS idx_barcodes_lookup ON product_barcodes(company_id, barcode);
CREATE INDEX IF NOT EXISTS idx_products_search ON products(company_id, is_active, name_ar);
CREATE INDEX IF NOT EXISTS idx_stock_balances_wh ON stock_balances(company_id, warehouse_id, variant_id);
CREATE INDEX IF NOT EXISTS idx_movements_variant_date ON inventory_movements(company_id, warehouse_id, variant_id, occurred_at DESC);
CREATE INDEX IF NOT EXISTS idx_sales_branch_date ON sales_invoices(company_id, branch_id, issued_at DESC);
CREATE INDEX IF NOT EXISTS idx_sync_outbox_pending ON sync_outbox(company_id, status, created_at ASC);
