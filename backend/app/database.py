"""Database access for the BizFlow central backend.

One code path, two engines: PostgreSQL in production (Render/Neon/Railway) and
SQLite for local runs and CI. The rest of the backend writes plain `?`
placeholders and calls `conn.execute(...)`, which is SQLite's native shape, so
that is the shape this module exposes for both engines. Nothing above this
layer knows which engine is behind it.

What lives here and why:

* `qmark_to_psycopg` translates `?` to `%s` for psycopg2. It is a scanner, not a
  `str.replace`: a `?` inside a quoted string, a quoted identifier, a dollar
  quoted block or a comment is left alone, and a literal `%` outside those is
  escaped to `%%` because psycopg2 treats `%` in the SQL text as the start of a
  placeholder whenever parameters are supplied. A blind `replace` would corrupt
  any query containing `LIKE '%x%'` and would rewrite data inside string
  literals.
* `PgCursor.lastrowid` raises instead of silently returning 0. psycopg2 cursors
  do expose `lastrowid` (it is the OID, and 0 for a plain INSERT), so the old
  code read 0 for every operation and the follow-up `UPDATE ... WHERE
  server_sequence = 0` matched nothing, silently. Use `CentralDatabase.insert_
  returning` instead.
* A real connection pool. `transaction()` used to open a new PostgreSQL
  connection per call, and one sync push calls it once per operation, so a
  20-operation batch cost 20 TCP+TLS handshakes against a managed database.
  Connections are now reused, recycled when the server dropped them, and
  probed when they have been idle long enough that a managed provider
  (Neon suspends idle compute) may have closed them.
* Migrations take a PostgreSQL advisory lock, so several uvicorn workers (or
  several Render instances) starting at once cannot race on
  `schema_migrations`; the loser waits and then sees the work already done.
"""

from __future__ import annotations

import os
import sqlite3
import threading
import time
from contextlib import contextmanager
from pathlib import Path
from typing import Any, Dict, Iterator, List, Optional, Sequence, Tuple

# Advisory-lock key for migrations. Arbitrary but fixed: any process running
# this backend's migrations must use the same number.
MIGRATION_LOCK_KEY = 8_217_334_001_004

# A pooled PostgreSQL connection idle for longer than this is probed with
# `SELECT 1` before it is handed out. Managed providers close idle sessions
# (Neon suspends compute), and a half-open socket only shows up as an error on
# the first query, which would surface as a 500 to a cashier.
IDLE_PROBE_SECONDS = float(os.environ.get("BIZFLOW_DB_IDLE_PROBE_SECONDS", "45"))


def qmark_to_psycopg(sql: str, escape_percent: bool = True) -> str:
    """Convert sqlite-style `?` placeholders to psycopg2 `%s`.

    `?` is only a placeholder when it sits outside quoted text: inside a string
    literal, a quoted identifier, a dollar-quoted block or a comment it is data
    and is copied through.

    `%` is different, and this is the part a plain `str.replace` gets wrong in
    the other direction. psycopg2 does not skip quoted regions when it
    interpolates: `SELECT '%x%', %s` with parameters raises IndexError because
    it reads `%x` as a placeholder marker. Measured against PostgreSQL 16 with
    psycopg2 2.9.13, a `%` in a string literal, in a `--` comment and inside
    `$$...$$` all break the same way. So when parameters are supplied, every
    `%` that is not one of the placeholders written here is doubled.
    """
    if "?" not in sql and not (escape_percent and "%" in sql):
        return sql

    out: List[str] = []

    def emit(text: str) -> None:
        out.append(text.replace("%", "%%") if escape_percent else text)

    i = 0
    n = len(sql)
    while i < n:
        ch = sql[i]

        if ch == "'":
            j = i + 1
            while j < n:
                if sql[j] == "'":
                    if j + 1 < n and sql[j + 1] == "'":
                        j += 2
                        continue
                    j += 1
                    break
                j += 1
            emit(sql[i:j])
            i = j
            continue

        if ch == '"':
            j = i + 1
            while j < n:
                if sql[j] == '"':
                    if j + 1 < n and sql[j + 1] == '"':
                        j += 2
                        continue
                    j += 1
                    break
                j += 1
            emit(sql[i:j])
            i = j
            continue

        if ch == "$":
            j = i + 1
            while j < n and (sql[j].isalnum() or sql[j] == "_"):
                j += 1
            if j < n and sql[j] == "$":
                tag = sql[i:j + 1]
                end = sql.find(tag, j + 1)
                if end != -1:
                    emit(sql[i:end + len(tag)])
                    i = end + len(tag)
                    continue
            emit(ch)
            i += 1
            continue

        if sql.startswith("--", i):
            end = sql.find("\n", i)
            if end == -1:
                emit(sql[i:])
                i = n
            else:
                emit(sql[i:end + 1])
                i = end + 1
            continue

        if sql.startswith("/*", i):
            end = sql.find("*/", i + 2)
            if end == -1:
                emit(sql[i:])
                i = n
            else:
                emit(sql[i:end + 2])
                i = end + 2
            continue

        if ch == "?":
            out.append("%s")
            i += 1
            continue

        emit(ch)
        i += 1

    return "".join(out)


class PostgresUnavailable(RuntimeError):
    """The database could not be reached or refused the work."""


class PgCursor:
    """psycopg2 cursor with sqlite3's placeholder and `execute` conveniences."""

    __slots__ = ("_cursor",)

    def __init__(self, cursor: Any) -> None:
        self._cursor = cursor

    def execute(self, sql: str, params: Optional[Sequence[Any]] = None) -> "PgCursor":
        if params is None:
            self._cursor.execute(qmark_to_psycopg(sql, escape_percent=False))
        else:
            self._cursor.execute(qmark_to_psycopg(sql), tuple(params))
        return self

    def executemany(self, sql: str, seq_of_params: Sequence[Sequence[Any]]) -> "PgCursor":
        self._cursor.executemany(
            qmark_to_psycopg(sql), [tuple(p) for p in seq_of_params]
        )
        return self

    def fetchone(self) -> Any:
        return self._cursor.fetchone()

    def fetchall(self) -> Any:
        return self._cursor.fetchall()

    @property
    def rowcount(self) -> int:
        return int(self._cursor.rowcount)

    @property
    def lastrowid(self) -> int:
        raise PostgresUnavailable(
            "cursor.lastrowid is not meaningful on PostgreSQL (it reports the "
            "row OID and is 0 for a normal INSERT). Use "
            "CentralDatabase.insert_returning() to read a generated column."
        )

    def __iter__(self) -> Any:
        return iter(self._cursor)

    def __getattr__(self, name: str) -> Any:
        return getattr(self._cursor, name)


class PgConnection:
    """psycopg2 connection wrapped so callers can treat it like sqlite3."""

    __slots__ = ("_conn",)

    def __init__(self, conn: Any) -> None:
        self._conn = conn

    @property
    def is_postgres(self) -> bool:
        return True

    def execute(self, sql: str, params: Optional[Sequence[Any]] = None) -> PgCursor:
        return PgCursor(self._conn.cursor()).execute(sql, params)

    def cursor(self, *args: Any, **kwargs: Any) -> PgCursor:
        return PgCursor(self._conn.cursor(*args, **kwargs))

    def commit(self) -> None:
        self._conn.commit()

    def rollback(self) -> None:
        self._conn.rollback()

    @property
    def closed(self) -> int:
        return int(self._conn.closed)

    def __getattr__(self, name: str) -> Any:
        return getattr(self._conn, name)


class _ConnectionPool:
    """Small blocking pool. Blocks (up to a timeout) instead of raising when busy."""

    def __init__(self, factory: Any, min_size: int, max_size: int) -> None:
        self._factory = factory
        self._max = max(1, max_size)
        self._idle: List[Tuple[Any, float]] = []
        self._lock = threading.Condition()
        self._open = 0
        self._closed = False
        for _ in range(max(0, min(min_size, self._max))):
            self._idle.append((self._factory(), time.monotonic()))
            self._open += 1

    def acquire(self, timeout: float = 10.0) -> Any:
        deadline = time.monotonic() + timeout
        with self._lock:
            while True:
                if self._closed:
                    raise PostgresUnavailable("The connection pool is closed.")
                if self._idle:
                    conn, since = self._idle.pop()
                    return conn, since
                if self._open < self._max:
                    self._open += 1
                    break
                remaining = deadline - time.monotonic()
                if remaining <= 0:
                    raise PostgresUnavailable(
                        f"No database connection available within {timeout:.0f}s "
                        f"(pool size {self._max})."
                    )
                self._lock.wait(remaining)
        # Opened outside the lock: connecting can block for seconds.
        try:
            return self._factory(), time.monotonic()
        except Exception:
            with self._lock:
                self._open -= 1
                self._lock.notify()
            raise

    def release(self, conn: Any, healthy: bool = True) -> None:
        with self._lock:
            if self._closed or not healthy:
                self._open -= 1
                self._lock.notify()
                close = True
            else:
                self._idle.append((conn, time.monotonic()))
                self._lock.notify()
                close = False
        if close:
            try:
                conn.close()
            except Exception:
                pass

    def close(self) -> None:
        with self._lock:
            self._closed = True
            idle, self._idle = self._idle, []
            self._open -= len(idle)
            self._lock.notify_all()
        for conn, _ in idle:
            try:
                conn.close()
            except Exception:
                pass


class CentralDatabase:
    """Transactional access plus schema migrations, for PostgreSQL or SQLite."""

    def __init__(self, dsn_or_path: str = ":memory:") -> None:
        raw = (dsn_or_path or "").strip()
        # libpq accepts both schemes; normalise so the check below is exact.
        if raw.startswith("postgres://"):
            raw = "postgresql://" + raw[len("postgres://"):]
        self.dsn_or_path = raw
        self._is_postgres = raw.startswith("postgresql://")
        self._shared_sqlite_conn: Optional[sqlite3.Connection] = None
        self._pool: Optional[_ConnectionPool] = None
        self._pool_lock = threading.Lock()
        self._local = threading.local()

        if not self._is_postgres:
            if raw == ":memory:":
                self._shared_sqlite_conn = sqlite3.connect(
                    ":memory:", check_same_thread=False
                )
                self._shared_sqlite_conn.row_factory = sqlite3.Row
                self._shared_sqlite_conn.execute("PRAGMA foreign_keys = ON;")
            else:
                db_path = Path(raw)
                if str(db_path.parent) not in ("", "."):
                    db_path.parent.mkdir(parents=True, exist_ok=True)

    # ------------------------------------------------------------- properties

    @property
    def is_postgres(self) -> bool:
        return self._is_postgres

    # ----------------------------------------------------------- connections

    def _new_pg_connection(self) -> Any:
        import psycopg2  # type: ignore
        import psycopg2.extras  # type: ignore

        attempts = max(1, int(os.environ.get("BIZFLOW_DB_CONNECT_ATTEMPTS", "3")))
        last_error: Optional[Exception] = None
        for attempt in range(attempts):
            try:
                return psycopg2.connect(
                    self.dsn_or_path,
                    cursor_factory=psycopg2.extras.RealDictCursor,
                    connect_timeout=int(
                        os.environ.get("BIZFLOW_DB_CONNECT_TIMEOUT", "10")
                    ),
                    application_name="rawaj-backend",
                )
            except psycopg2.OperationalError as exc:
                # A suspended Neon compute refuses the first connection and
                # resumes in a few hundred milliseconds; retrying is what makes
                # that a cold start instead of an error page.
                last_error = exc
                if attempt + 1 < attempts:
                    time.sleep(0.5 * (attempt + 1))
        raise PostgresUnavailable(str(last_error)) from last_error

    def _get_pool(self) -> _ConnectionPool:
        if self._pool is not None:
            return self._pool
        with self._pool_lock:
            if self._pool is None:
                self._pool = _ConnectionPool(
                    factory=self._new_pg_connection,
                    min_size=int(os.environ.get("BIZFLOW_DB_POOL_MIN", "1")),
                    max_size=int(os.environ.get("BIZFLOW_DB_POOL_MAX", "5")),
                )
        return self._pool

    def _acquire(self) -> Tuple[Any, float]:
        conn, since = self._get_pool().acquire()
        if getattr(conn, "closed", 0):
            self._get_pool().release(conn, healthy=False)
            conn, since = self._get_pool().acquire()
        elif time.monotonic() - since > IDLE_PROBE_SECONDS:
            # Cheap liveness check; a managed provider may have closed it while
            # it sat idle.
            try:
                probe = conn.cursor()
                probe.execute("SELECT 1")
                probe.fetchone()
                since = time.monotonic()
            except Exception:
                self._get_pool().release(conn, healthy=False)
                conn, since = self._get_pool().acquire()
        return conn, since

    def _connect(self) -> Any:
        """A raw connection. Only `transaction()` should need this."""
        if self._is_postgres:
            return PgConnection(self._new_pg_connection())

        if self._shared_sqlite_conn is not None:
            self._shared_sqlite_conn.execute("PRAGMA foreign_keys = ON;")
            return self._shared_sqlite_conn

        conn = sqlite3.connect(self.dsn_or_path, check_same_thread=False)
        conn.row_factory = sqlite3.Row
        conn.execute("PRAGMA journal_mode = WAL;")
        conn.execute("PRAGMA foreign_keys = ON;")
        return conn

    @contextmanager
    def transaction(self) -> Iterator[Any]:
        """One transaction. Nested calls on the same thread join the outer one."""
        depth = getattr(self._local, "depth", 0)
        if depth:
            # Nested: a savepoint, so an inner failure can be undone without
            # discarding the outer work.
            self._local.depth = depth + 1
            conn = self._local.conn
            savepoint = f"sp_{depth}"
            conn.execute(f"SAVEPOINT {savepoint}")
            try:
                yield conn
                conn.execute(f"RELEASE SAVEPOINT {savepoint}")
            except Exception:
                conn.execute(f"ROLLBACK TO SAVEPOINT {savepoint}")
                raise
            finally:
                self._local.depth = depth
            return

        if self._is_postgres:
            raw, _since = self._acquire()
            wrapped = PgConnection(raw)
            self._local.depth = 1
            self._local.conn = wrapped
            healthy = True
            try:
                yield wrapped
                wrapped.commit()
            except Exception:
                healthy = False
                try:
                    wrapped.rollback()
                    healthy = True
                except Exception:
                    healthy = False
                raise
            finally:
                self._local.depth = 0
                self._local.conn = None
                self._get_pool().release(raw, healthy=healthy)
            return

        conn = self._connect()
        self._local.depth = 1
        self._local.conn = conn
        try:
            yield conn
            conn.commit()
        except Exception:
            conn.rollback()
            raise
        finally:
            self._local.depth = 0
            self._local.conn = None
            if conn is not self._shared_sqlite_conn:
                conn.close()

    # ------------------------------------------------------------- utilities

    def insert_returning(
        self,
        conn: Any,
        sql: str,
        params: Sequence[Any],
        column: str,
    ) -> Optional[int]:
        """INSERT and return a generated integer column, on both engines.

        PostgreSQL: `INSERT ... RETURNING <column>`. SQLite: `cursor.lastrowid`.
        """
        if self._is_postgres:
            cur = conn.execute(f"{sql.rstrip().rstrip(';')} RETURNING {column}", params)
            row = cur.fetchone()
            if row is None:
                return None
            return int(row[column])
        cur = conn.execute(sql, params)
        value = cur.lastrowid
        return int(value) if value is not None else None

    @property
    def lock_clause(self) -> str:
        """Row lock for read-modify-write sections (PostgreSQL only)."""
        return " FOR UPDATE" if self._is_postgres else ""

    def ping(self) -> bool:
        """True when the database answers a trivial query."""
        try:
            with self.transaction() as conn:
                conn.execute("SELECT 1").fetchone()
            return True
        except Exception:
            return False

    # ------------------------------------------------------------ migrations

    def run_migrations(self) -> List[int]:
        """Apply pending SQL migrations in order, exactly once, safely."""
        migrations_dir = Path(__file__).resolve().parent.parent / "migrations"
        migration_files = sorted(migrations_dir.glob("*.sql"))
        applied_versions: List[int] = []

        with self.transaction() as conn:
            if self._is_postgres:
                # Serialise across workers/instances; released with the txn.
                conn.execute(
                    "SELECT pg_advisory_xact_lock(?)", (MIGRATION_LOCK_KEY,)
                ).fetchone()

            conn.execute(
                """
                CREATE TABLE IF NOT EXISTS schema_migrations (
                    version INTEGER PRIMARY KEY NOT NULL,
                    name TEXT NOT NULL,
                    applied_at_ms BIGINT NOT NULL
                )
                """
            )
            rows = conn.execute(
                "SELECT version FROM schema_migrations ORDER BY version ASC"
            ).fetchall()
            existing = {int(r["version"]) for r in rows}

            for sql_file in migration_files:
                prefix = sql_file.name.split("_", 1)[0]
                if not prefix.isdigit():
                    continue
                version = int(prefix)
                if version in existing:
                    continue

                raw_sql = sql_file.read_text(encoding="utf-8")
                if self._is_postgres:
                    pg_sql = raw_sql.replace(
                        "INTEGER PRIMARY KEY AUTOINCREMENT",
                        "BIGSERIAL PRIMARY KEY",
                    )
                    # No parameters: multi-statement DDL, and `%` must not be
                    # escaped when psycopg2 is not interpolating.
                    conn.cursor().execute(pg_sql)
                    conn.execute(
                        "INSERT INTO schema_migrations (version, name, applied_at_ms) "
                        "VALUES (?, ?, ?) ON CONFLICT (version) DO NOTHING",
                        (version, sql_file.name, int(time.time() * 1000)),
                    )
                else:
                    conn.executescript(raw_sql)
                    conn.execute("PRAGMA foreign_keys = ON;")
                    conn.execute(
                        "INSERT OR IGNORE INTO schema_migrations (version, name, applied_at_ms) "
                        "VALUES (?, ?, ?)",
                        (version, sql_file.name, int(time.time() * 1000)),
                    )
                applied_versions.append(version)

        return applied_versions

    def close(self) -> None:
        if self._pool is not None:
            self._pool.close()
            self._pool = None
        if self._shared_sqlite_conn is not None:
            self._shared_sqlite_conn.close()
            self._shared_sqlite_conn = None

    def insert_claim(
        self,
        conn: Any,
        sql: str,
        params: Sequence[Any],
        column: str,
    ) -> Optional[int]:
        """Insert a row that may already exist, and say whether this call won.

        Returns the generated column when the row was inserted, and None when a
        unique constraint already held it (another request got there first).
        That is what makes an idempotency key safe under concurrency: the loser
        learns it lost instead of raising a duplicate-key error.
        """
        if self._is_postgres:
            cur = conn.execute(
                f"{sql.rstrip().rstrip(';')} ON CONFLICT DO NOTHING RETURNING {column}",
                params,
            )
            row = cur.fetchone()
            return None if row is None else int(row[column])

        cur = conn.execute(sql.replace("INSERT INTO", "INSERT OR IGNORE INTO", 1), params)
        if cur.rowcount == 0:
            return None
        value = cur.lastrowid
        return int(value) if value is not None else None
