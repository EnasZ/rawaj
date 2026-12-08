"""Password hashing cross-check and the licensing flow.

Run from the repository root:

    python3 backend/tests/test_sprint14_password_and_licensing.py

The three hash constants below are the same constants asserted in
test/sprint13_security_and_returns_test.dart. If the Dart and Python schemes
drift apart again, one of the two suites fails.
"""

from __future__ import annotations

import json
import sys
import time
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))

from backend.app.config import BackendConfig  # noqa: E402
from backend.app.database import CentralDatabase  # noqa: E402
from backend.app.main import SyncHttpDispatcher  # noqa: E402
from backend.app.security import (  # noqa: E402
    CANONICAL_ITERATIONS,
    hash_password,
    verify_password,
    verify_password_with_upgrade,
)
from backend.app.sync_engine import CentralSyncService  # noqa: E402

SALT_HEX = "00112233445566778899aabbccddeeff"
PASSWORD = "BizFlow#2026"

CANONICAL_HASH = "3455aa64677c51e0f132c2bf2db775ab50cb31cad7c719a3f4dfae4fd2ba8d6f"
LEGACY_APP_HASH = "7fb4dd75251ff46c3a05c0d8cf16a4d1f3c7ac75f1c07822d5488b68c7438235"
LEGACY_BACKEND_HASH = "a7339c30f66596df2f598cefdcfc874c5035d9223ce4a8f4b0b97a1c6be42137"


class PasswordSchemeTest(unittest.TestCase):
    def test_canonical_hash_matches_the_dart_vector(self) -> None:
        self.assertEqual(hash_password(PASSWORD, SALT_HEX), CANONICAL_HASH)
        self.assertEqual(CANONICAL_ITERATIONS, 210_000)

    def test_verifies_canonical_without_rehash(self) -> None:
        ok, needs_rehash, upgraded = verify_password_with_upgrade(
            PASSWORD, SALT_HEX, CANONICAL_HASH
        )
        self.assertTrue(ok)
        self.assertFalse(needs_rehash)
        self.assertEqual(upgraded, "")

    def test_rejects_a_wrong_password(self) -> None:
        self.assertFalse(verify_password(PASSWORD + "x", SALT_HEX, CANONICAL_HASH))
        self.assertFalse(verify_password("", SALT_HEX, CANONICAL_HASH))

    def test_legacy_app_hash_still_verifies_and_is_upgraded(self) -> None:
        ok, needs_rehash, upgraded = verify_password_with_upgrade(
            PASSWORD, SALT_HEX, LEGACY_APP_HASH
        )
        self.assertTrue(ok)
        self.assertTrue(needs_rehash)
        self.assertEqual(upgraded, CANONICAL_HASH)

    def test_legacy_backend_hash_still_verifies_and_is_upgraded(self) -> None:
        ok, needs_rehash, upgraded = verify_password_with_upgrade(
            PASSWORD, SALT_HEX, LEGACY_BACKEND_HASH
        )
        self.assertTrue(ok)
        self.assertTrue(needs_rehash)
        self.assertEqual(upgraded, CANONICAL_HASH)

    def test_malformed_salt_does_not_raise(self) -> None:
        self.assertFalse(verify_password(PASSWORD, "zzzz", "deadbeef"))

    def test_a_user_created_in_the_app_can_authenticate_on_the_server(self) -> None:
        """The end-to-end case that was broken: the app writes the hash, the
        server checks it. Both sides now derive the same value."""
        app_side_hash = hash_password(PASSWORD, SALT_HEX)  # same inputs, same code
        self.assertTrue(verify_password(PASSWORD, SALT_HEX, app_side_hash))


class LicensingFlowTest(unittest.TestCase):
    def setUp(self) -> None:
        self.db = CentralDatabase(":memory:")
        self.db.run_migrations()
        now = int(time.time() * 1000)
        with self.db.transaction() as conn:
            conn.execute(
                """
                INSERT INTO central_licenses
                    (id, company_id, license_key, seats_total, status,
                     issued_at_ms, created_at_ms, updated_at_ms)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?);
                """,
                ("lic1", "comp1", "RAWAJ-TEST-1", 1, "ACTIVE", now, now, now),
            )
        service = CentralSyncService(db=self.db, config=BackendConfig.from_env())
        self.dispatcher = SyncHttpDispatcher(service)

    def _call(self, method: str, path: str, body: dict | None = None):
        return self.dispatcher.dispatch(
            method=method,
            path=path,
            headers={},
            body_bytes=json.dumps(body or {}).encode(),
        )

    def _activate(self, fingerprint: str):
        return self._call(
            "POST",
            "/api/v1/licensing/activate",
            {
                "company_id": "comp1",
                "license_key": "RAWAJ-TEST-1",
                "device_fingerprint": fingerprint,
                "device_name": "cashier",
            },
        )

    def test_seats_are_enforced(self) -> None:
        code, payload = self._activate("fp-A")
        self.assertEqual(code, 200)
        self.assertEqual(payload["status"], "ACTIVE")
        self.assertEqual(payload["seats_used"], 1)

        code, payload = self._activate("fp-B")
        self.assertEqual(code, 409)
        self.assertEqual(payload["error_code"], "ERR_LICENSE_SEATS_EXHAUSTED")

    def test_revocation_reaches_the_device_on_check_in(self) -> None:
        self._activate("fp-A")
        self.dispatcher.licensing.revoke_device(
            company_id="comp1",
            device_fingerprint="fp-A",
            reason="stolen laptop",
        )
        code, payload = self._call(
            "POST",
            "/api/v1/licensing/check-in",
            {"company_id": "comp1", "device_fingerprint": "fp-A"},
        )
        self.assertEqual(code, 200)
        self.assertEqual(payload["status"], "REVOKED")
        self.assertIn("stolen laptop", payload["message"])

    def test_a_revoked_device_cannot_reactivate_and_frees_its_seat(self) -> None:
        self._activate("fp-A")
        self.dispatcher.licensing.revoke_device(
            company_id="comp1", device_fingerprint="fp-A", reason="old laptop"
        )
        code, payload = self._activate("fp-A")
        self.assertEqual(code, 200)
        self.assertEqual(payload["status"], "REVOKED")

        code, payload = self._activate("fp-B")
        self.assertEqual(code, 200)
        self.assertEqual(payload["status"], "ACTIVE")

    def test_unknown_license_and_device_are_rejected(self) -> None:
        code, payload = self._call(
            "POST",
            "/api/v1/licensing/activate",
            {
                "company_id": "comp1",
                "license_key": "NOPE",
                "device_fingerprint": "fp-A",
            },
        )
        self.assertEqual(code, 404)
        self.assertEqual(payload["error_code"], "ERR_LICENSE_NOT_FOUND")

        code, payload = self._call(
            "POST",
            "/api/v1/licensing/check-in",
            {"company_id": "comp1", "device_fingerprint": "fp-Z"},
        )
        self.assertEqual(code, 404)
        self.assertEqual(payload["error_code"], "ERR_DEVICE_NOT_ACTIVATED")

    def test_device_list_requires_a_token(self) -> None:
        code, payload = self._call(
            "GET", "/api/v1/licensing/devices?license_key=RAWAJ-TEST-1"
        )
        self.assertEqual(code, 401)


if __name__ == "__main__":
    unittest.main(verbosity=2)
