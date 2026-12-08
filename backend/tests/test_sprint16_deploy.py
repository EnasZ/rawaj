"""Deploy-kit and database-layer checks.

Two kinds of test:

* Pure unit checks on the `?` -> `%s` translator, the config variable names, and
  the deploy files. These need nothing.
* A live PostgreSQL smoke test that only runs when BIZFLOW_TEST_DATABASE_URL
  points at a real server. It is skipped otherwise, and says so, because a
  fake connection cannot prove anything about psycopg2: the previous version of
  this file tested an adapter against a fake connection and reported green
  while `cursor.lastrowid` was silently returning 0 on PostgreSQL.

Run from the repository root:

    python3 -m pytest backend/tests/test_sprint16_deploy.py -q
    BIZFLOW_TEST_DATABASE_URL=postgresql://... python3 -m pytest backend/tests/test_sprint16_deploy.py -q
"""

from __future__ import annotations

import os
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))

from backend.app.config import BackendConfig  # noqa: E402
from backend.app.database import CentralDatabase, qmark_to_psycopg  # noqa: E402

APP_DIR = ROOT / "backend" / "app"
LIVE_DSN = os.environ.get("BIZFLOW_TEST_DATABASE_URL", "")


class TestPlaceholderTranslation(unittest.TestCase):
    def test_qmark_becomes_percent_s(self):
        self.assertEqual(
            qmark_to_psycopg("SELECT a FROM t WHERE b = ? AND c = ?"),
            "SELECT a FROM t WHERE b = %s AND c = %s",
        )

    def test_literal_percent_is_doubled(self):
        # psycopg2 reads `%x` as a placeholder marker and raises IndexError;
        # measured on PostgreSQL 16 / psycopg2 2.9.13.
        self.assertEqual(
            qmark_to_psycopg("SELECT * FROM t WHERE name LIKE '%x%' AND id = ?"),
            "SELECT * FROM t WHERE name LIKE '%%x%%' AND id = %s",
        )

    def test_question_mark_inside_a_string_is_data(self):
        self.assertEqual(
            qmark_to_psycopg("SELECT * FROM t WHERE note = 'why? really' AND id = ?"),
            "SELECT * FROM t WHERE note = 'why? really' AND id = %s",
        )

    def test_question_mark_inside_an_identifier_is_data(self):
        self.assertEqual(
            qmark_to_psycopg('SELECT "we?ird" FROM t WHERE id = ?'),
            'SELECT "we?ird" FROM t WHERE id = %s',
        )

    def test_dollar_quoted_and_comment_regions(self):
        self.assertEqual(
            qmark_to_psycopg("SELECT $$a?b 50%$$, ? FROM t"),
            "SELECT $$a?b 50%%$$, %s FROM t",
        )
        self.assertEqual(
            qmark_to_psycopg("SELECT 1 -- why? 50%\nWHERE id = ?"),
            "SELECT 1 -- why? 50%%\nWHERE id = %s",
        )
        self.assertEqual(
            qmark_to_psycopg("/* ? 50% */ SELECT ?"),
            "/* ? 50%% */ SELECT %s",
        )

    def test_no_params_leaves_percent_alone(self):
        # Without parameters psycopg2 does not interpolate, so `%` must stay.
        self.assertEqual(
            qmark_to_psycopg("SELECT 50 % 7", escape_percent=False), "SELECT 50 % 7"
        )


class TestConfigSurface(unittest.TestCase):
    def test_variable_names_are_the_documented_ones(self):
        source = (APP_DIR / "config.py").read_text(encoding="utf-8")
        for name in (
            "BIZFLOW_DATABASE_URL",
            "BIZFLOW_AUTH_SECRET_KEY",
            "BIZFLOW_ENFORCE_HTTPS",
            "BIZFLOW_MIGRATION_DATABASE_URL",
            "BIZFLOW_TRUST_PROXY_HEADERS",
        ):
            self.assertIn(name, source, f"{name} must be read by config.py")

    def test_sslmode_survives_in_the_dsn(self):
        # Neon hands out a libpq URL with ?sslmode=require. It must reach
        # psycopg2 unchanged, and the postgres:// alias must be accepted.
        dsn = "postgresql://u:p@ep-x-pooler.eu-central-1.aws.neon.tech/rawaj?sslmode=require"
        db = CentralDatabase(dsn)
        self.assertTrue(db.is_postgres)
        self.assertEqual(db.dsn_or_path, dsn)
        alias = CentralDatabase("postgres://u:p@host/db")
        self.assertTrue(alias.is_postgres)

    def test_production_refuses_a_placeholder_secret(self):
        old = dict(os.environ)
        try:
            os.environ["BIZFLOW_ENV"] = "production"
            os.environ["BIZFLOW_AUTH_SECRET_KEY"] = "replace-with-64-byte-secret"
            with self.assertRaises(RuntimeError):
                BackendConfig.from_env()
        finally:
            os.environ.clear()
            os.environ.update(old)


class TestDeployFiles(unittest.TestCase):
    def test_dockerfile_shape(self):
        dockerfile = (ROOT / "Dockerfile").read_text(encoding="utf-8")
        self.assertIn("python:3.12-slim", dockerfile)
        self.assertIn("backend/requirements.txt", dockerfile)
        self.assertIn("app.main:app", dockerfile)
        self.assertIn("0.0.0.0", dockerfile)
        self.assertIn("${PORT}", dockerfile)
        self.assertIn("USER app", dockerfile)
        for secret in ("BIZFLOW_AUTH_SECRET_KEY=", "BIZFLOW_DATABASE_URL="):
            self.assertNotIn(secret, dockerfile, "no secrets may be baked into the image")

    def test_render_health_path_is_the_database_free_one(self):
        render = (ROOT / "render.yaml").read_text(encoding="utf-8")
        self.assertIn("healthCheckPath: /api/v1/health", render)
        self.assertNotIn("healthCheckPath: /api/v1/health/db", render)

    def test_migrations_use_no_pooler_incompatible_feature(self):
        # PgBouncer in transaction mode rejects session-level advisory locks,
        # PREPARE/EXECUTE, LISTEN/NOTIFY and CREATE INDEX CONCURRENTLY.
        for path in list((ROOT / "backend" / "migrations").glob("*.sql")) + [
            APP_DIR / "database.py"
        ]:
            raw = path.read_text(encoding="utf-8")
            # Strip comment lines: prose may legitimately name a construct
            # while explaining why it is not used.
            text = "\n".join(
                line.split("--", 1)[0] if line.lstrip().startswith("--") else line
                for line in raw.splitlines()
            ).upper()
            for banned in (
                "CONCURRENTLY",
                "CREATE EXTENSION",
                "LISTEN ",
                "NOTIFY ",
                "PREPARE ",
                "SET SESSION",
                "PG_ADVISORY_LOCK(",  # the session-level one; _xact_lock is fine
            ):
                self.assertNotIn(banned, text, f"{banned} in {path.name}")


@unittest.skipUnless(
    LIVE_DSN,
    "set BIZFLOW_TEST_DATABASE_URL to a real PostgreSQL server to run this",
)
class TestLivePostgres(unittest.TestCase):
    def setUp(self) -> None:
        self.db = CentralDatabase(LIVE_DSN)
        self.db.run_migrations()

    def tearDown(self) -> None:
        self.db.close()

    def test_migrations_are_idempotent(self):
        self.assertEqual(self.db.run_migrations(), [])

    def test_generated_sequence_is_read_not_guessed(self):
        with self.db.transaction() as conn:
            company_id = "cmp_deploy_test"
            conn.execute(
                "INSERT INTO central_companies (id, code, name_ar, created_at_ms, updated_at_ms) "
                "VALUES (?, ?, ?, ?, ?) ON CONFLICT DO NOTHING",
                (company_id, "deploytest", "اختبار", 1, 1),
            )
            seq = self.db.insert_returning(
                conn,
                """
                INSERT INTO central_sync_operations_log (
                    operation_id, idempotency_key, company_id, branch_id,
                    source_device_id, actor_user_id, entity_type, entity_id,
                    operation_type, status, payload_json, result_json,
                    client_created_at_ms, server_received_at_ms
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                ("op_deploy_test", "idem_deploy_test", company_id, "b", "d", "u",
                 "e", "i", "PRODUCT_UPSERT", "ACKED", "{}", "{}", 1, 1),
                "server_sequence",
            )
        self.assertIsNotNone(seq)
        self.assertGreater(int(seq), 0)

    def test_like_with_a_literal_percent_runs(self):
        with self.db.transaction() as conn:
            row = conn.execute(
                "SELECT COUNT(*) AS n FROM central_companies WHERE code LIKE ?",
                ("%deploytest%",),
            ).fetchone()
        self.assertGreaterEqual(int(row["n"]), 0)


if __name__ == "__main__":
    unittest.main()
