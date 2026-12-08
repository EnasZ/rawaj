"""Environment-driven configuration for the BizFlow Central Synchronization Backend."""

from __future__ import annotations

import os
from dataclasses import dataclass


@dataclass(frozen=True)
class BackendConfig:
    env: str
    database_url: str
    auth_secret_key: str
    enforce_https: bool
    access_token_ttl_seconds: int
    rate_limit_max_requests: int
    rate_limit_window_seconds: int
    max_sync_batch_size: int
    device_touch_interval_seconds: int = 30
    trust_proxy_headers: bool = True
    max_request_body_bytes: int = 2 * 1024 * 1024
    expose_error_details: bool = False
    migration_database_url: str = ""

    @classmethod
    def from_env(cls) -> "BackendConfig":
        env = os.environ.get("BIZFLOW_ENV", "development").strip().lower()
        enforce_https_raw = os.environ.get(
            "BIZFLOW_ENFORCE_HTTPS",
            "true" if env == "production" else "false",
        ).strip().lower()
        enforce_https = enforce_https_raw in ("1", "true", "yes", "on")

        auth_secret = os.environ.get(
            "BIZFLOW_AUTH_SECRET_KEY",
            "dev-only-ephemeral-secret-key-do-not-use-in-production-0123456789",
        )
        if env == "production" and (
            not auth_secret
            or "dev-only" in auth_secret
            or "replace-with" in auth_secret
            or len(auth_secret) < 32
        ):
            raise RuntimeError(
                "CRITICAL: BIZFLOW_AUTH_SECRET_KEY must be at least 32 random characters in production."
            )

        return cls(
            env=env,
            database_url=os.environ.get(
                "BIZFLOW_DATABASE_URL",
                "postgresql://bizflow_user:change_me@localhost:5432/bizflow_central",
            ),
            auth_secret_key=auth_secret,
            enforce_https=enforce_https,
            access_token_ttl_seconds=int(
                os.environ.get("BIZFLOW_ACCESS_TOKEN_TTL_SECONDS", "28800")
            ),
            rate_limit_max_requests=int(
                os.environ.get("BIZFLOW_RATE_LIMIT_MAX_REQUESTS", "120")
            ),
            rate_limit_window_seconds=int(
                os.environ.get("BIZFLOW_RATE_LIMIT_WINDOW_SECONDS", "60")
            ),
            max_sync_batch_size=int(
                os.environ.get("BIZFLOW_MAX_SYNC_BATCH_SIZE", "250")
            ),
            device_touch_interval_seconds=int(
                os.environ.get("BIZFLOW_DEVICE_TOUCH_INTERVAL_SECONDS", "30")
            ),
            trust_proxy_headers=os.environ.get(
                "BIZFLOW_TRUST_PROXY_HEADERS",
                "true" if env == "production" else "false",
            ).strip().lower()
            in ("1", "true", "yes", "on"),
            max_request_body_bytes=int(
                os.environ.get("BIZFLOW_MAX_REQUEST_BODY_BYTES", str(2 * 1024 * 1024))
            ),
            expose_error_details=os.environ.get(
                "BIZFLOW_EXPOSE_ERROR_DETAILS", "false"
            ).strip().lower()
            in ("1", "true", "yes", "on"),
            # Neon gives two hostnames: a pooled one (-pooler, PgBouncer in
            # transaction mode) for queries, and a direct one for anything that
            # needs a real session: migrations, pg_dump, backups. When set,
            # migrations use this URL and the app keeps using database_url.
            migration_database_url=os.environ.get(
                "BIZFLOW_MIGRATION_DATABASE_URL", ""
            ).strip(),
        )
