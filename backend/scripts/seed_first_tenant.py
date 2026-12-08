"""Creates the first tenant: company, branch, owner user and license row.

Nothing works on a fresh backend until these four rows exist: the app cannot
register a device without a company code, a branch, and a user; the app cannot
activate without a license key.

Usage (run inside the deployed container, or locally against the same database):

    python3 -m backend.scripts.seed_first_tenant \
        --company-code rawaj \
        --company-name "قهوة الرواق" \
        --branch-code main \
        --branch-name "الفرع الرئيسي" \
        --username owner \
        --password 'StrongPass123!' \
        --license-key RAWAJ-DEMO-0001 \
        --seats 3

The password is hashed with the same canonical scheme as the app and the server
(see backend/app/security.py), so the same account works on both sides.
"""

from __future__ import annotations

import argparse
import secrets
import sys
import time
import uuid
from pathlib import Path
from typing import Any, Dict, Optional, Tuple

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))

try:  # run from the repository root: python3 -m backend.scripts.seed_first_tenant
    from backend.app.config import BackendConfig  # noqa: E402
    from backend.app.database import CentralDatabase  # noqa: E402
    from backend.app.security import hash_password  # noqa: E402
except ImportError:  # run inside the container: /app/backend, python3 -m scripts.seed_first_tenant
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
    from app.config import BackendConfig  # type: ignore # noqa: E402
    from app.database import CentralDatabase  # type: ignore # noqa: E402
    from app.security import hash_password  # type: ignore # noqa: E402


def _now_ms() -> int:
    return int(time.time() * 1000)


def _new_id(prefix: str) -> str:
    return f"{prefix}_{uuid.uuid4().hex}"


class SeedRunner:
    def __init__(self, db: CentralDatabase) -> None:
        self.db = db

    def _fetchone(self, conn: Any, sql: str, params: Tuple[Any, ...]) -> Optional[Dict[str, Any]]:
        cur = conn.cursor()
        cur.execute(sql, params)
        row = cur.fetchone()
        return dict(row) if row is not None else None

    def _execute(self, conn: Any, sql: str, params: Tuple[Any, ...]) -> None:
        cur = conn.cursor()
        cur.execute(sql, params)

    def run(
        self,
        *,
        company_code: str,
        company_name: str,
        branch_code: str,
        branch_name: str,
        username: str,
        password: str,
        license_key: str,
        seats: int,
        currency: str,
        warehouse_code: str = "main",
        warehouse_name: str = "Main Warehouse",
    ) -> Dict[str, Any]:
        now = _now_ms()
        company_code = company_code.strip()
        username = username.strip().lower()
        salt = secrets.token_hex(16)
        password_hash = hash_password(password, salt)

        with self.db.transaction() as conn:
            company = self._fetchone(
                conn,
                "SELECT id FROM central_companies WHERE code = ? LIMIT 1;",
                (company_code,),
            )
            if company is None:
                company_id = _new_id("comp")
                self._execute(
                    conn,
                    """
                    INSERT INTO central_companies (
                        id, code, name_ar, base_currency, allow_negative_stock,
                        is_active, created_at_ms, updated_at_ms
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?);
                    """,
                    (company_id, company_code, company_name, currency, 0, 1, now, now),
                )
                created_company = True
            else:
                company_id = str(company["id"])
                created_company = False

            branch = self._fetchone(
                conn,
                "SELECT id FROM central_branches WHERE company_id = ? AND code = ? LIMIT 1;",
                (company_id, branch_code),
            )
            if branch is None:
                branch_id = _new_id("br")
                self._execute(
                    conn,
                    """
                    INSERT INTO central_branches (
                        id, company_id, code, name_ar, invoice_prefix,
                        is_active, created_at_ms, updated_at_ms
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?);
                    """,
                    (branch_id, company_id, branch_code, branch_name, "INV", 1, now, now),
                )
                created_branch = True
            else:
                branch_id = str(branch["id"])
                created_branch = False

            warehouse = self._fetchone(
                conn,
                "SELECT id FROM central_warehouses WHERE company_id = ? AND code = ? LIMIT 1;",
                (company_id, warehouse_code),
            )
            if warehouse is None:
                warehouse_id = _new_id("wh")
                self._execute(
                    conn,
                    """
                    INSERT INTO central_warehouses (
                        id, company_id, branch_id, code, name_ar, is_active,
                        created_at_ms, updated_at_ms
                    ) VALUES (?, ?, ?, ?, ?, 1, ?, ?);
                    """,
                    (warehouse_id, company_id, branch_id, warehouse_code, warehouse_name, now, now),
                )
                created_warehouse = True
            else:
                warehouse_id = str(warehouse["id"])
                created_warehouse = False

            user = self._fetchone(
                conn,
                "SELECT id FROM central_users WHERE company_id = ? AND username = ? LIMIT 1;",
                (company_id, username),
            )
            if user is None:
                user_id = _new_id("usr")
                self._execute(
                    conn,
                    """
                    INSERT INTO central_users (
                        id, company_id, username, full_name, role_code,
                        password_hash, password_salt, permissions_json,
                        permitted_branches_json, is_active, created_at_ms,
                        updated_at_ms
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
                    """,
                    (
                        user_id,
                        company_id,
                        username,
                        "Owner",
                        "OWNER",
                        password_hash,
                        salt,
                        "[]",
                        f'["{branch_id}"]',
                        1,
                        now,
                        now,
                    ),
                )
                created_user = True
            else:
                user_id = str(user["id"])
                created_user = False
                # Reset the password so a rerun can repair a forgotten login.
                self._execute(
                    conn,
                    "UPDATE central_users SET password_hash = ?, password_salt = ?, updated_at_ms = ? WHERE id = ?;",
                    (password_hash, salt, now, user_id),
                )

            license_row = self._fetchone(
                conn,
                "SELECT id FROM central_licenses WHERE license_key = ? LIMIT 1;",
                (license_key,),
            )
            if license_row is None:
                license_id = _new_id("lic")
                self._execute(
                    conn,
                    """
                    INSERT INTO central_licenses (
                        id, company_id, license_key, seats_total, status,
                        issued_at_ms, created_at_ms, updated_at_ms
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?);
                    """,
                    (license_id, company_id, license_key, seats, "ACTIVE", now, now, now),
                )
                created_license = True
            else:
                license_id = str(license_row["id"])
                created_license = False

        return {
            "company_id": company_id,
            "company_code": company_code,
            "created_company": created_company,
            "branch_id": branch_id,
            "created_branch": created_branch,
            "user_id": user_id,
            "username": username,
            "created_user": created_user,
            "license_id": license_id,
            "warehouse_id": warehouse_id,
            "warehouse_code": warehouse_code,
            "created_warehouse": created_warehouse,
            "license_key": license_key,
            "seats_total": seats,
            "created_license": created_license,
        }


def main(argv: Optional[list] = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--company-code", required=True)
    parser.add_argument("--company-name", required=True)
    parser.add_argument("--branch-code", default="main")
    parser.add_argument("--branch-name", default="Main Branch")
    parser.add_argument("--username", required=True)
    parser.add_argument("--password", required=True)
    parser.add_argument("--license-key", required=True)
    parser.add_argument("--seats", type=int, default=1)
    parser.add_argument("--warehouse-code", default="main")
    parser.add_argument("--warehouse-name", default="Main Warehouse")
    parser.add_argument("--currency", default="EGP")
    parser.add_argument(
        "--database-url",
        default=None,
        help="Defaults to BIZFLOW_DATABASE_URL from the environment.",
    )
    args = parser.parse_args(argv)

    if len(args.password) < 8:
        print("Refusing: the password must be at least 8 characters.", file=sys.stderr)
        return 2

    database_url = args.database_url or BackendConfig.from_env().database_url
    db = CentralDatabase(database_url)
    applied = db.run_migrations()
    if applied:
        print(f"Applied migrations: {applied}")

    result = SeedRunner(db).run(
        company_code=args.company_code,
        company_name=args.company_name,
        branch_code=args.branch_code,
        branch_name=args.branch_name,
        username=args.username,
        password=args.password,
        license_key=args.license_key,
        seats=args.seats,
        currency=args.currency,
        warehouse_code=args.warehouse_code,
        warehouse_name=args.warehouse_name,
    )
    for key, value in result.items():
        print(f"{key}: {value}")
    print(
        "\nNext: in the app, set the server base URL, then activate with "
        f"license key {result['license_key']}."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
