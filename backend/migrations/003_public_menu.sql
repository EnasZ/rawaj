-- 003_public_menu.sql
-- The customer-facing side of the e-menu: what the public page reads, and the
-- orders it writes. These tables are the server's copy; the app keeps its own
-- SQLite tables and pulls orders from here.
--
-- Portable between SQLite and PostgreSQL: no AUTOINCREMENT, no dialect types.

CREATE TABLE IF NOT EXISTS central_emenus (
    id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL,
    branch_id TEXT NOT NULL,
    slug TEXT NOT NULL,
    name_ar TEXT NOT NULL,
    name_en TEXT,
    description_ar TEXT,
    currency_code TEXT NOT NULL DEFAULT 'SAR',
    is_published INTEGER NOT NULL DEFAULT 0,
    accepts_orders INTEGER NOT NULL DEFAULT 1,
    requires_table_number INTEGER NOT NULL DEFAULT 0,
    whatsapp_phone TEXT,
    accent_color TEXT,
    cover_image_url TEXT,
    tax_bps INTEGER NOT NULL DEFAULT 0,
    service_fee_bps INTEGER NOT NULL DEFAULT 0,
    min_order_minor INTEGER NOT NULL DEFAULT 0,
    published_at_ms BIGINT,
    created_at_ms BIGINT NOT NULL,
    updated_at_ms BIGINT NOT NULL,
    deleted_at_ms BIGINT,
    UNIQUE (company_id, slug)
);

CREATE TABLE IF NOT EXISTS central_emenus_sections (
    id TEXT PRIMARY KEY NOT NULL,
    emenu_id TEXT NOT NULL,
    name_ar TEXT NOT NULL,
    name_en TEXT,
    sort_order INTEGER NOT NULL DEFAULT 0,
    is_visible INTEGER NOT NULL DEFAULT 1,
    FOREIGN KEY (emenu_id) REFERENCES central_emenus (id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS central_emenus_items (
    id TEXT PRIMARY KEY NOT NULL,
    emenu_id TEXT NOT NULL,
    section_id TEXT,
    name_ar TEXT NOT NULL,
    name_en TEXT,
    description_ar TEXT,
    price_minor INTEGER NOT NULL DEFAULT 0,
    is_available INTEGER NOT NULL DEFAULT 1,
    sort_order INTEGER NOT NULL DEFAULT 0,
    image_url TEXT,
    FOREIGN KEY (emenu_id) REFERENCES central_emenus (id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS central_emenus_orders (
    id TEXT PRIMARY KEY NOT NULL,
    emenu_id TEXT NOT NULL,
    company_id TEXT NOT NULL,
    branch_id TEXT NOT NULL,
    order_number TEXT NOT NULL,
    order_type TEXT NOT NULL DEFAULT 'TAKEAWAY',
    customer_name TEXT NOT NULL,
    customer_phone TEXT NOT NULL,
    table_number TEXT,
    delivery_address TEXT,
    status TEXT NOT NULL DEFAULT 'NEW',
    payment_status TEXT NOT NULL DEFAULT 'UNPAID',
    subtotal_minor INTEGER NOT NULL DEFAULT 0,
    tax_minor INTEGER NOT NULL DEFAULT 0,
    service_fee_minor INTEGER NOT NULL DEFAULT 0,
    delivery_fee_minor INTEGER NOT NULL DEFAULT 0,
    discount_minor INTEGER NOT NULL DEFAULT 0,
    total_minor INTEGER NOT NULL DEFAULT 0,
    notes TEXT,
    source TEXT NOT NULL DEFAULT 'PUBLIC_MENU',
    external_ref TEXT NOT NULL,
    created_at_ms BIGINT NOT NULL,
    updated_at_ms BIGINT NOT NULL,
    UNIQUE (emenu_id, external_ref),
    FOREIGN KEY (emenu_id) REFERENCES central_emenus (id) ON DELETE RESTRICT
);

CREATE TABLE IF NOT EXISTS central_emenus_order_lines (
    id TEXT PRIMARY KEY NOT NULL,
    order_id TEXT NOT NULL,
    item_id TEXT,
    item_name_snapshot TEXT NOT NULL,
    quantity_scaled INTEGER NOT NULL DEFAULT 10000,
    unit_price_minor INTEGER NOT NULL DEFAULT 0,
    line_total_minor INTEGER NOT NULL DEFAULT 0,
    notes TEXT,
    FOREIGN KEY (order_id) REFERENCES central_emenus_orders (id) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS idx_central_emenus_slug
    ON central_emenus (slug);

CREATE INDEX IF NOT EXISTS idx_central_emenus_orders_menu
    ON central_emenus_orders (emenu_id, created_at_ms);

CREATE INDEX IF NOT EXISTS idx_central_emenus_items_menu
    ON central_emenus_items (emenu_id, sort_order);
