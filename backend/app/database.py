"""Database adapter and migration runner supporting PostgreSQL in production and SQLite in local/CI tests."""

from __future__ import annotations

import os
import sqlite3
import time
from contextlib import contextmanager
from pathlib import Path
from typing import Any, Dict, Iterable, Iterator, List, Optional, Sequence


class CentralDatabase:
    """Provides transactional database access and schema migration management.

    In production deployment, connects to PostgreSQL via psycopg2 when a
    postgresql:// URL is configured and psycopg2 is installed, or uses
    SQLite3 with strict foreign key enforcement for self-hosted lightweight
    or automated CI test execution.
    """

    def __init__(self, dsn_or_path: str = ":memory:") -> None:
        self.dsn_or_path = dsn_or_path
        self._is_postgres = dsn_or_path.startswith("postgresql://") or dsn_or_path.startswith("postgres://")
        self._shared_sqlite_conn: Optional[sqlite3.Connection] = None

        if not self._is_postgres:
            if dsn_or_path == ":memory:":
                self._shared_sqlite_conn = sqlite3.connect(
                    ":memory:", check_same_thread=False
                )
                self._shared_sqlite_conn.row_factory = sqlite3.Row
                self._shared_sqlite_conn.execute("PRAGMA foreign_keys = ON;")
            else:
                db_path = Path(dsn_or_path)
                db_path.parent.mkdir(parents=True, exist_ok=True)

    def _connect(self) -> Any:
        if self._is_postgres:
            import psycopg2  # type: ignore
            import psycopg2.extras  # type: ignore

            conn = psycopg2.connect(
                self.dsn_or_path, cursor_factory=psycopg2.extras.RealDictCursor
            )
            return conn

        if self._shared_sqlite_conn is not None:
            self._shared_sqlite_conn.execute("PRAGMA foreign_keys = ON;")
            return self._shared_sqlite_conn

        conn = sqlite3.connect(self.dsn_or_path, check_same_thread=False)
        conn.row_factory = sqlite3.Row
        conn.execute("PRAGMA journal_mode = WAL;")
        conn.execute("PRAGMA foreign_keys = ON;")
        return conn

    @contextmanager
    def transaction(self) -> Iterator[sqlite3.Connection]:
        conn = self._connect()
        try:
            yield conn
            conn.commit()
        except Exception:
            conn.rollback()
            raise
        finally:
            if conn is not self._shared_sqlite_conn:
                conn.close()

    def run_migrations(self) -> List[int]:
        """Applies pending SQL migrations in order and records them in schema_migrations."""
        migrations_dir = Path(__file__).resolve().parent.parent / "migrations"
        migration_files = sorted(migrations_dir.glob("*.sql"))
        applied_versions: List[int] = []

        with self.transaction() as conn:
            conn.execute(
                """
                CREATE TABLE IF NOT EXISTS schema_migrations (
                    version INTEGER PRIMARY KEY NOT NULL,
                    name TEXT NOT NULL,
                    applied_at_ms BIGINT NOT NULL
                );
                """
            )
            rows = conn.execute(
                "SELECT version FROM schema_migrations ORDER BY version ASC;"
            ).fetchall()
            existing = {int(r["version"]) for r in rows}

            for sql_file in migration_files:
                prefix = sql_file.name.split("_", 1)[0]
                version = int(prefix)
                if version in existing:
                    continue

                raw_sql = sql_file.read_text(encoding="utf-8")
                if self._is_postgres:
                    pg_sql = raw_sql.replace(
                        "INTEGER PRIMARY KEY AUTOINCREMENT",
                        "BIGSERIAL PRIMARY KEY",
                    )
                    cur = conn.cursor()
                    cur.execute(pg_sql)
                    cur.execute(
                        "INSERT INTO schema_migrations (version, name, applied_at_ms) VALUES (%s, %s, %s);",
                        (version, sql_file.name, int(time.time() * 1000)),
                    )
                else:
                    conn.executescript(raw_sql)
                    conn.execute("PRAGMA foreign_keys = ON;")
                    conn.execute(
                        "INSERT OR IGNORE INTO schema_migrations (version, name, applied_at_ms) VALUES (?, ?, ?);",
                        (version, sql_file.name, int(time.time() * 1000)),
                    )
                applied_versions.append(version)

        return applied_versions

    def close(self) -> None:
        if self._shared_sqlite_conn is not None:
            self._shared_sqlite_conn.close()
            self._shared_sqlite_conn = None
