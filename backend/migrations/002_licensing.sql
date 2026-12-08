-- 002_licensing.sql
-- License keys and the server-side device registry that enforces seat counts.
-- Portable between SQLite (local/CI) and PostgreSQL (production): no
-- AUTOINCREMENT, no dialect-specific types.

CREATE TABLE IF NOT EXISTS central_licenses (
    id TEXT PRIMARY KEY NOT NULL,
    company_id TEXT NOT NULL,
    license_key TEXT NOT NULL,
    seats_total INTEGER NOT NULL DEFAULT 1,
    status TEXT NOT NULL DEFAULT 'ACTIVE',
    issued_at_ms BIGINT NOT NULL,
    expires_at_ms BIGINT,
    notes TEXT,
    created_at_ms BIGINT NOT NULL,
    updated_at_ms BIGINT NOT NULL,
    UNIQUE (license_key)
);

CREATE TABLE IF NOT EXISTS central_license_devices (
    id TEXT PRIMARY KEY NOT NULL,
    license_id TEXT NOT NULL,
    company_id TEXT NOT NULL,
    device_fingerprint TEXT NOT NULL,
    device_name TEXT NOT NULL,
    platform TEXT NOT NULL DEFAULT 'FLUTTER',
    app_version TEXT NOT NULL DEFAULT '1.0.0',
    status TEXT NOT NULL DEFAULT 'ACTIVE',
    activated_at_ms BIGINT NOT NULL,
    last_seen_at_ms BIGINT NOT NULL,
    last_seen_ip TEXT,
    revoked_at_ms BIGINT,
    revoked_by_user_id TEXT,
    revocation_reason TEXT,
    created_at_ms BIGINT NOT NULL,
    updated_at_ms BIGINT NOT NULL,
    UNIQUE (license_id, device_fingerprint),
    FOREIGN KEY (license_id) REFERENCES central_licenses (id) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS idx_license_devices_license
    ON central_license_devices (license_id, status);

CREATE INDEX IF NOT EXISTS idx_license_devices_fingerprint
    ON central_license_devices (company_id, device_fingerprint);
