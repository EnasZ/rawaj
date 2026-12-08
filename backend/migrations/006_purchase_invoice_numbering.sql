-- 006_purchase_invoice_numbering.sql
-- The same numbering rule for purchase invoices.
--
-- 005 gave every device a prefix and made sale invoices (and their returns)
-- unique per company. Purchases live in central_purchases, a separate table, so
-- they kept the old behaviour: two devices could each file a purchase under the
-- same number and the server stored both.
--
-- The scheme is identical: <invoice_prefix>-<sequence>, the device generates
-- the sequence, the server never rewrites a number and only refuses a duplicate.
-- A device keeps one counter for every document type it issues, so a purchase
-- and a sale from the same device can never share a number either; the code
-- checks both tables before accepting one.

-- 1. The audit table needs to say which document a rename belongs to. Rows
-- written by 005 are all sale invoices, which is what the default says.
ALTER TABLE central_invoice_number_conflicts
    ADD COLUMN document_table TEXT NOT NULL DEFAULT 'central_sales_invoices';

-- 2. Record the duplicate purchase numbers that already exist.
-- Same rule as 005: the oldest row received keeps its number, the rest become
-- <number>-D<n>, and every rename is written down.
INSERT INTO central_invoice_number_conflicts (
    id, company_id, invoice_id, old_invoice_number, new_invoice_number,
    kept_invoice_id, source_received_at_ms, document_table
)
SELECT
    'invconfp_' || r.id,
    r.company_id,
    r.id,
    r.invoice_number,
    r.invoice_number || '-D' || CAST(r.rn AS TEXT),
    r.first_id,
    r.server_received_at_ms,
    'central_purchases'
FROM (
    SELECT
        id,
        company_id,
        invoice_number,
        server_received_at_ms,
        ROW_NUMBER() OVER (
            PARTITION BY company_id, invoice_number
            ORDER BY server_received_at_ms ASC, id ASC
        ) AS rn,
        FIRST_VALUE(id) OVER (
            PARTITION BY company_id, invoice_number
            ORDER BY server_received_at_ms ASC, id ASC
        ) AS first_id
    FROM central_purchases
) AS r
WHERE r.rn > 1;

-- 3. Rename the later rows so the unique index can exist.
UPDATE central_purchases
SET invoice_number =
    central_purchases.invoice_number || '-D' || CAST(r.rn AS TEXT)
FROM (
    SELECT
        id,
        ROW_NUMBER() OVER (
            PARTITION BY company_id, invoice_number
            ORDER BY server_received_at_ms ASC, id ASC
        ) AS rn
    FROM central_purchases
) AS r
WHERE r.id = central_purchases.id AND r.rn > 1;

-- 4. From here on a duplicate purchase number is rejected instead of stored.
-- This covers purchase receipts and purchase returns: both live in
-- central_purchases and each carries its own number under the same scheme.
CREATE UNIQUE INDEX IF NOT EXISTS ux_purchases_company_number
    ON central_purchases (company_id, invoice_number);
