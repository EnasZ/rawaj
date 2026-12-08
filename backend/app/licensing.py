"""License keys, seat counting and the server-side device registry.

Why this lives on the server and not in the app: a seat count that the client
enforces is a suggestion. The registry here is the record of which installs
are allowed to be active; the app keeps a local copy only so it can keep
selling when the shop's internet is down, and that copy is refreshed on every
successful check-in.

Endpoints (wired in `main.py`):
  POST /api/v1/licensing/activate           - bind a device fingerprint to a key
  POST /api/v1/licensing/check-in           - refresh last-seen, report revocations
  GET  /api/v1/licensing/devices            - list the devices on a key
  POST /api/v1/licensing/devices/revoke     - revoke one device
"""

from __future__ import annotations

import time
import uuid
from typing import Any, Dict, List, Optional, Tuple

from .database import CentralDatabase
from .security import SecurityError

LICENSE_ACTIVE = "ACTIVE"
LICENSE_SUSPENDED = "SUSPENDED"
LICENSE_REVOKED = "REVOKED"

DEVICE_ACTIVE = "ACTIVE"
DEVICE_REVOKED = "REVOKED"


def _now_ms() -> int:
    return int(time.time() * 1000)


def _new_id(prefix: str) -> str:
    return f"{prefix}_{uuid.uuid4().hex}"


class LicensingService:
    """Seat enforcement and device registry on top of `CentralDatabase`."""

    def __init__(self, db: CentralDatabase) -> None:
        self.db = db

    # ------------------------------------------------------------- internals

    def _fetchall(
        self, conn: Any, sql: str, params: Tuple[Any, ...] = ()
    ) -> List[Dict[str, Any]]:
        cur = conn.cursor()
        cur.execute(sql, params)
        return [dict(row) for row in cur.fetchall()]

    def _fetchone(
        self, conn: Any, sql: str, params: Tuple[Any, ...] = ()
    ) -> Optional[Dict[str, Any]]:
        rows = self._fetchall(conn, sql, params)
        return rows[0] if rows else None

    def _execute(
        self, conn: Any, sql: str, params: Tuple[Any, ...] = ()
    ) -> None:
        cur = conn.cursor()
        cur.execute(sql, params)

    def _require_str(self, value: Any, field: str) -> str:
        text = str(value or "").strip()
        if not text:
            raise SecurityError(
                400,
                "ERR_LICENSE_FIELD_REQUIRED",
                f"Field '{field}' is required.",
            )
        return text

    def _load_license(self, conn: Any, license_key: str) -> Dict[str, Any]:
        row = self._fetchone(
            conn,
            "SELECT * FROM central_licenses WHERE license_key = ? LIMIT 1;",
            (license_key,),
        )
        if row is None:
            raise SecurityError(
                404,
                "ERR_LICENSE_NOT_FOUND",
                "This license key is not registered on the server.",
            )
        return row

    def _devices(self, conn: Any, license_id: str) -> List[Dict[str, Any]]:
        rows = self._fetchall(
            conn,
            """
            SELECT * FROM central_license_devices
            WHERE license_id = ?
            ORDER BY last_seen_at_ms DESC;
            """,
            (license_id,),
        )
        return [
            {
                "device_fingerprint": r["device_fingerprint"],
                "device_name": r["device_name"],
                "platform": r["platform"],
                "app_version": r["app_version"],
                "status": r["status"],
                "activated_at_ms": r["activated_at_ms"],
                "last_seen_at_ms": r["last_seen_at_ms"],
                "revoked_at_ms": r["revoked_at_ms"],
                "revocation_reason": r["revocation_reason"],
            }
            for r in rows
        ]

    def _seats_used(self, conn: Any, license_id: str) -> int:
        row = self._fetchone(
            conn,
            """
            SELECT COUNT(*) AS used FROM central_license_devices
            WHERE license_id = ? AND status = 'ACTIVE';
            """,
            (license_id,),
        )
        return int(row["used"]) if row else 0

    def _license_status(self, license_row: Dict[str, Any]) -> str:
        """Effective license status: a stored SUSPENDED/EXPIRED key stays so,
        and a key past its expiry date reports EXPIRED even if nobody flipped
        the column."""
        status = str(license_row.get("status") or LICENSE_ACTIVE)
        if status != LICENSE_ACTIVE:
            return status
        expires = license_row.get("expires_at_ms")
        if expires is not None and int(expires) < _now_ms():
            return "EXPIRED"
        return LICENSE_ACTIVE

    def _payload(
        self, conn: Any, license_row: Dict[str, Any], status: str
    ) -> Dict[str, Any]:
        return {
            "status": status,
            "seats_total": int(license_row["seats_total"]),
            "seats_used": self._seats_used(conn, str(license_row["id"])),
            "server_time_ms": _now_ms(),
            "devices": self._devices(conn, str(license_row["id"])),
        }

    # --------------------------------------------------------------- actions

    def activate(
        self,
        *,
        company_id: str,
        license_key: str,
        device_fingerprint: str,
        device_name: str,
        platform: str,
        app_version: str,
        client_ip: str,
    ) -> Dict[str, Any]:
        company_id = self._require_str(company_id, "company_id")
        license_key = self._require_str(license_key, "license_key")
        fingerprint = self._require_str(
            device_fingerprint, "device_fingerprint"
        )

        with self.db.transaction() as conn:
            license_row = self._load_license(conn, license_key)
            if str(license_row["company_id"]) != company_id:
                # Same generic error as "not found": don't confirm that a key
                # belongs to another company.
                raise SecurityError(
                    404,
                    "ERR_LICENSE_NOT_FOUND",
                    "This license key is not registered on the server.",
                )

            license_status = self._license_status(license_row)
            if license_status != LICENSE_ACTIVE:
                raise SecurityError(
                    403,
                    "ERR_LICENSE_INACTIVE",
                    f"License status is {license_status}.",
                )

            license_id = str(license_row["id"])
            now = _now_ms()
            existing = self._fetchone(
                conn,
                """
                SELECT * FROM central_license_devices
                WHERE license_id = ? AND device_fingerprint = ? LIMIT 1;
                """,
                (license_id, fingerprint),
            )

            if existing is not None:
                if str(existing["status"]) == DEVICE_REVOKED:
                    payload = self._payload(
                        conn, license_row, LICENSE_REVOKED
                    )
                    payload["message"] = (
                        str(existing["revocation_reason"] or "")
                        or "This device was revoked by the license owner."
                    )
                    return payload
                self._execute(
                    conn,
                    """
                    UPDATE central_license_devices
                    SET device_name = ?, platform = ?, app_version = ?,
                        last_seen_at_ms = ?, last_seen_ip = ?, updated_at_ms = ?
                    WHERE id = ?;
                    """,
                    (
                        str(device_name or existing["device_name"]),
                        str(platform or existing["platform"]),
                        str(app_version or existing["app_version"]),
                        now,
                        client_ip,
                        now,
                        str(existing["id"]),
                    ),
                )
                return self._payload(conn, license_row, LICENSE_ACTIVE)

            seats_total = int(license_row["seats_total"])
            used = self._seats_used(conn, license_id)
            if used >= seats_total:
                raise SecurityError(
                    409,
                    "ERR_LICENSE_SEATS_EXHAUSTED",
                    (
                        f"All {seats_total} seat(s) on this license are in "
                        "use. Revoke a device first."
                    ),
                )

            self._execute(
                conn,
                """
                INSERT INTO central_license_devices (
                    id, license_id, company_id, device_fingerprint,
                    device_name, platform, app_version, status,
                    activated_at_ms, last_seen_at_ms, last_seen_ip,
                    created_at_ms, updated_at_ms
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
                """,
                (
                    _new_id("licdev"),
                    license_id,
                    company_id,
                    fingerprint,
                    str(device_name or "Unnamed device"),
                    str(platform or "FLUTTER"),
                    str(app_version or "1.0.0"),
                    DEVICE_ACTIVE,
                    now,
                    now,
                    client_ip,
                    now,
                    now,
                ),
            )
            return self._payload(conn, license_row, LICENSE_ACTIVE)

    def check_in(
        self,
        *,
        company_id: str,
        device_fingerprint: str,
        app_version: str = "",
        client_ip: str = "",
    ) -> Dict[str, Any]:
        company_id = self._require_str(company_id, "company_id")
        fingerprint = self._require_str(
            device_fingerprint, "device_fingerprint"
        )

        with self.db.transaction() as conn:
            device = self._fetchone(
                conn,
                """
                SELECT * FROM central_license_devices
                WHERE company_id = ? AND device_fingerprint = ?
                ORDER BY last_seen_at_ms DESC LIMIT 1;
                """,
                (company_id, fingerprint),
            )
            if device is None:
                raise SecurityError(
                    404,
                    "ERR_DEVICE_NOT_ACTIVATED",
                    "This device is not activated on the server.",
                )

            license_row = self._fetchone(
                conn,
                "SELECT * FROM central_licenses WHERE id = ? LIMIT 1;",
                (str(device["license_id"]),),
            )
            if license_row is None:
                raise SecurityError(
                    404,
                    "ERR_LICENSE_NOT_FOUND",
                    "This license key is not registered on the server.",
                )

            if str(device["status"]) == DEVICE_REVOKED:
                # A revoked device is told so on every check-in, and the app
                # switches to read-only the next time it reaches the server.
                payload = self._payload(conn, license_row, LICENSE_REVOKED)
                payload["message"] = (
                    str(device["revocation_reason"] or "")
                    or "This device was revoked by the license owner."
                )
                return payload

            license_status = self._license_status(license_row)
            if license_status != LICENSE_ACTIVE:
                return self._payload(conn, license_row, license_status)

            now = _now_ms()
            self._execute(
                conn,
                """
                UPDATE central_license_devices
                SET last_seen_at_ms = ?, last_seen_ip = ?,
                    app_version = ?, updated_at_ms = ?
                WHERE id = ?;
                """,
                (
                    now,
                    client_ip,
                    str(app_version or device["app_version"]),
                    now,
                    str(device["id"]),
                ),
            )
            return self._payload(conn, license_row, LICENSE_ACTIVE)

    def list_devices(
        self, *, company_id: str, license_key: str
    ) -> Dict[str, Any]:
        company_id = self._require_str(company_id, "company_id")
        license_key = self._require_str(license_key, "license_key")
        with self.db.transaction() as conn:
            license_row = self._load_license(conn, license_key)
            if str(license_row["company_id"]) != company_id:
                raise SecurityError(
                    404,
                    "ERR_LICENSE_NOT_FOUND",
                    "This license key is not registered on the server.",
                )
            return self._payload(
                conn, license_row, self._license_status(license_row)
            )

    def revoke_device(
        self,
        *,
        company_id: str,
        device_fingerprint: str,
        reason: str,
        license_key: str = "",
        revoked_by_user_id: str = "",
    ) -> Dict[str, Any]:
        company_id = self._require_str(company_id, "company_id")
        fingerprint = self._require_str(
            device_fingerprint, "device_fingerprint"
        )

        with self.db.transaction() as conn:
            if license_key.strip():
                license_row = self._load_license(conn, license_key.strip())
            else:
                # The app revokes by fingerprint; the license is whatever that
                # device is activated on.
                located = self._fetchone(
                    conn,
                    """
                    SELECT license_id FROM central_license_devices
                    WHERE company_id = ? AND device_fingerprint = ?
                    ORDER BY last_seen_at_ms DESC LIMIT 1;
                    """,
                    (company_id, fingerprint),
                )
                if located is None:
                    raise SecurityError(
                        404,
                        "ERR_DEVICE_NOT_FOUND",
                        "No device with that fingerprint is activated.",
                    )
                license_row = self._fetchone(
                    conn,
                    "SELECT * FROM central_licenses WHERE id = ? LIMIT 1;",
                    (str(located["license_id"]),),
                )
                if license_row is None:
                    raise SecurityError(
                        404,
                        "ERR_LICENSE_NOT_FOUND",
                        "This license key is not registered on the server.",
                    )
            if str(license_row["company_id"]) != company_id:
                raise SecurityError(
                    404,
                    "ERR_LICENSE_NOT_FOUND",
                    "This license key is not registered on the server.",
                )
            device = self._fetchone(
                conn,
                """
                SELECT * FROM central_license_devices
                WHERE license_id = ? AND device_fingerprint = ? LIMIT 1;
                """,
                (str(license_row["id"]), fingerprint),
            )
            if device is None:
                raise SecurityError(
                    404,
                    "ERR_DEVICE_NOT_FOUND",
                    "No device with that fingerprint is activated on this key.",
                )
            now = _now_ms()
            self._execute(
                conn,
                """
                UPDATE central_license_devices
                SET status = ?, revoked_at_ms = ?, revoked_by_user_id = ?,
                    revocation_reason = ?, updated_at_ms = ?
                WHERE id = ?;
                """,
                (
                    DEVICE_REVOKED,
                    now,
                    str(revoked_by_user_id or ""),
                    str(reason or "Revoked by the license owner."),
                    now,
                    str(device["id"]),
                ),
            )
            payload = self._payload(
                conn, license_row, self._license_status(license_row)
            )
            payload["revoked_device_fingerprint"] = fingerprint
            return payload
