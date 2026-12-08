"""Central Multi-Branch Synchronization Engine for BizFlow.

Enforces:
1. Strict server-side company and branch isolation (never trusts client-supplied company_id).
2. Device registration verification and immediate revocation enforcement.
3. Role-based access control per operation type.
4. Idempotency via (company_id, idempotency_key) and (company_id, operation_id).
5. Clear separation between client creation timestamps and server receipt timestamps.
6. Out-of-order causal dependency validation and topological sorting within batches.
7. Master-data conflict detection (products/prices) without silent data loss.
8. Immutable ledger protection for completed sales and stock movements (never blindly merges stock balances).
"""

from __future__ import annotations

import hashlib
import json
import threading
import time
import uuid
from typing import Any, Dict, List, Optional, Tuple

from .config import BackendConfig
from .database import CentralDatabase
from .security import (
    _DUMMY_HASH_HEX,
    _DUMMY_SALT_HEX,
    AuthenticatedActor,
    SecurityError,
    SlidingWindowRateLimiter,
    issue_device_bound_jwt,
    verify_device_bound_jwt,
    verify_password_with_upgrade,
)


# Required permission per synchronized entity/operation
OPERATION_PERMISSION_MAP: Dict[str, str] = {
    "PRODUCT_UPSERT": "catalog.manage",
    "PRICE_UPDATE": "catalog.manage",
    "SALE_INVOICE": "pos.operate",
    "SALE_RETURN": "pos.cancel_or_return",
    "STOCK_MOVEMENT": "inventory.operate",
    "PURCHASE_RECEIPT": "purchases.manage",
    "PURCHASE_RETURN": "purchases.manage",
    "TRANSFER_DISPATCH": "inventory.operate",
    "TRANSFER_RECEIVE": "inventory.operate",
    "CUSTOMER_UPSERT": "customers.operate",
    "CUSTOMER_RECEIPT": "customers.operate",
    "EMPLOYEE_UPSERT": "employees.manage",
    "EMPLOYEE_ATTENDANCE": "employees.manage",
    "EMPLOYEE_TRANSACTION": "employees.payroll",
    "EMPLOYEE_COMMISSION_UPSERT": "pos.operate",
    "LOYALTY_POINTS_UPSERT": "pos.operate",
    "DELIVERY_REP_UPSERT": "pos.operate",
    "DELIVERY_ASSIGNMENT_UPSERT": "pos.operate",
}

# Causal priority for sorting out-of-order operations inside a push batch
OPERATION_CAUSAL_PRIORITY: Dict[str, int] = {
    "PRODUCT_UPSERT": 10,
    "CUSTOMER_UPSERT": 15,
    "EMPLOYEE_UPSERT": 16,
    "PRICE_UPDATE": 20,
    "PURCHASE_RECEIPT": 30,
    "SALE_INVOICE": 40,
    "CUSTOMER_RECEIPT": 45,
    "SALE_RETURN": 50,
    "TRANSFER_DISPATCH": 60,
    "TRANSFER_RECEIVE": 70,
    "PURCHASE_RETURN": 80,
    "STOCK_MOVEMENT": 90,
    "EMPLOYEE_ATTENDANCE": 92,
    "EMPLOYEE_TRANSACTION": 93,
    "EMPLOYEE_COMMISSION_UPSERT": 94,
    "LOYALTY_POINTS_UPSERT": 95,
    "DELIVERY_REP_UPSERT": 96,
    "DELIVERY_ASSIGNMENT_UPSERT": 97,
}


def _as_int(value: Any, default: Optional[int] = None) -> Optional[int]:
    """int() that returns the default instead of raising on client input."""
    if value is None or value == "":
        return default
    if isinstance(value, bool):
        return int(value)
    try:
        return int(value)
    except (TypeError, ValueError):
        return default


def _reject(
    operation_id: str,
    idempotency_key: str,
    server_now_ms: int,
    code: str,
    message: str,
    entity_type: str = "",
    entity_id: str = "",
) -> Dict[str, Any]:
    return {
        "operation_id": operation_id,
        "idempotency_key": idempotency_key,
        "entity_type": entity_type,
        "entity_id": entity_id,
        "status": "REJECTED_VALIDATION",
        "error_code": code,
        "message": message,
        "server_received_at_ms": server_now_ms,
    }


def _retryable(
    operation_id: str,
    idempotency_key: str,
    server_now_ms: int,
    code: str,
    message: str,
    missing_id: str,
    entity_type: str = "",
    entity_id: str = "",
) -> Dict[str, Any]:
    return {
        "operation_id": operation_id,
        "idempotency_key": idempotency_key,
        "entity_type": entity_type,
        "entity_id": entity_id,
        "status": "DEPENDENCY_MISSING_RETRYABLE",
        "error_code": code,
        "missing_dependency_id": missing_id,
        "message": message,
        "server_received_at_ms": server_now_ms,
    }


def _replay(existing_op: Any) -> Dict[str, Any]:
    """The stored result of an operation this key already produced."""
    stored_result = json.loads(str(existing_op["result_json"]))
    stored_result["idempotent_replay"] = True
    stored_result["server_sequence"] = int(existing_op["server_sequence"])
    return stored_result


class _RollbackOperation(Exception):
    """Raised to force a rollback, carrying the outcome to return."""

    def __init__(self, outcome: Dict[str, Any]) -> None:
        super().__init__(outcome.get("error_code", "rollback"))
        self.outcome = outcome


class _DuplicateOperation(Exception):
    """Another request inserted the same idempotency key first."""


INVOICE_PREFIX_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"  # no I, O, 0, 1


def _generate_device_invoice_prefix(conn: Any, company_id: str, device_id: str) -> str:
    """A short invoice prefix, unique inside the company and stable per device.

    The prefix is what keeps two offline devices in the same branch from
    emitting the same invoice number. It is derived from the device id, so the
    same device always gets the same prefix, and it is probed against the
    company before being handed out; ux_devices_company_invoice_prefix is the
    backstop if two registrations race.
    """
    seed = f"{company_id}:{device_id}"
    for attempt in range(24):
        digest = hashlib.sha256(f"{seed}:{attempt}".encode("utf-8")).digest()
        candidate = "".join(
            INVOICE_PREFIX_ALPHABET[b % len(INVOICE_PREFIX_ALPHABET)]
            for b in digest[:4]
        )
        row = conn.execute(
            "SELECT device_id FROM central_devices WHERE company_id = ? AND invoice_prefix = ? LIMIT 1",
            (company_id, candidate),
        ).fetchone()
        if row is None or str(row["device_id"]) == device_id:
            return candidate
    return uuid.uuid4().hex[:6].upper()


def _is_unique_violation(exc: BaseException) -> bool:
    """True for a unique-constraint error from either driver."""
    if type(exc).__name__ in ("UniqueViolation", "IntegrityError"):
        return True
    text = str(exc).lower()
    return "unique constraint" in text or "duplicate key" in text


def _invoice_number_taken(
    conn: Any,
    company_id: str,
    invoice_number: str,
    document_id: str,
) -> bool:
    """True when another document in the company already carries this number.

    Sale invoices, sale returns, purchase receipts and purchase returns are two
    tables but one number space: a device keeps a single counter, so a purchase
    and a sale from the same device can never collide, and this check makes the
    same true across devices.
    """
    if not invoice_number:
        return False
    row = conn.execute(
        """
        SELECT 1 AS found FROM central_sales_invoices
        WHERE company_id = ? AND invoice_number = ? AND id <> ?
        UNION ALL
        SELECT 1 AS found FROM central_purchases
        WHERE company_id = ? AND invoice_number = ? AND id <> ?
        LIMIT 1
        """,
        (company_id, invoice_number, document_id, company_id, invoice_number, document_id),
    ).fetchone()
    return row is not None


def _conflict(
    operation_id: str,
    idempotency_key: str,
    server_now_ms: int,
    code: str,
    message: str,
    entity_type: str = "",
    entity_id: str = "",
) -> Dict[str, Any]:
    """A request the server understood and refused because of existing data."""
    return {
        "operation_id": operation_id,
        "idempotency_key": idempotency_key,
        "entity_type": entity_type,
        "entity_id": entity_id,
        "status": "REJECTED_CONFLICT",
        "error_code": code,
        "message": message,
        "server_received_at_ms": server_now_ms,
    }


def _line_totals_ok(
    lines: List[Dict[str, Any]],
    subtotal: int,
    discount: int,
    tax: int,
    net: int,
) -> Tuple[bool, str]:
    """Check the invoice arithmetic the client claims against its own lines.

    The app computes per line, with integer truncation, and applies tax either
    on top of the price or already inside it (tax-inclusive products), so the
    server accepts both shapes. What it does not accept is a total that has no
    relationship to the lines: a sale of two items priced 45.00 each cannot
    arrive with net_total_minor = 0.

    Tolerance is one minor unit per line, which absorbs per-line rounding
    without letting a whole item disappear.
    """
    computed_gross = 0
    prices_known = True
    for line in lines:
        qty = _as_int(line.get("base_quantity_scaled"), None)
        if qty is None:
            qty = _as_int(line.get("quantity_scaled"), 0) or 0
        price = _as_int(line.get("unit_price_minor"), None)
        if price is None:
            # An older client sends the invoice total without a per-line price.
            # Nothing to cross-check, so skip the subtotal comparison; the net
            # check below still applies.
            prices_known = False
            continue
        computed_gross += (price * int(qty)) // 10000

    tolerance = max(1, len(lines))
    if prices_known and abs(subtotal - computed_gross) > tolerance:
        return False, (
            f"subtotal_minor {subtotal} does not match the sum of the lines "
            f"({computed_gross})."
        )

    exclusive = subtotal - discount + tax
    inclusive = subtotal - discount
    if min(abs(net - exclusive), abs(net - inclusive)) > tolerance:
        return False, (
            f"net_total_minor {net} does not match subtotal {subtotal} "
            f"- discount {discount} + tax {tax} = {exclusive} "
            f"(or {inclusive} for tax-inclusive prices)."
        )
    return True, ""

EMPLOYEE_TRANSACTION_TYPES = frozenset(
    {"ADVANCE", "SALARY", "BONUS", "DEDUCTION", "SETTLEMENT"}
)


class CentralSyncService:
    """Core business and synchronization service backed by CentralDatabase."""

    def __init__(
        self,
        db: CentralDatabase,
        config: Optional[BackendConfig] = None,
    ) -> None:
        self.db = db
        self.config = config or BackendConfig.from_env()
        self.rate_limiter = SlidingWindowRateLimiter(
            max_requests=self.config.rate_limit_max_requests,
            window_seconds=self.config.rate_limit_window_seconds,
        )
        # Last time each device's last_seen_at_ms was written, so a polling
        # client does not rewrite (and row-lock) that row on every request.
        self._touch_lock = threading.Lock()
        self._touch_cache: Dict[str, int] = {}

    def _now_ms(self) -> int:
        return int(time.time() * 1000)

    def enforce_transport_security(self, scheme: str) -> None:
        if self.config.enforce_https and scheme.lower() != "https":
            raise SecurityError(
                403,
                "ERR_HTTPS_REQUIRED",
                "HTTPS transport is mandatory for remote synchronization.",
            )

    def authenticate_and_validate_device(
        self,
        bearer_token: str,
        now_sec: Optional[int] = None,
    ) -> AuthenticatedActor:
        """Verifies the token, then re-reads the user and device from the database.

        The token carries a permissions snapshot so a request can be authorised
        without a query, but the database is the authority: a permission taken
        away, a user disabled, or a device revoked takes effect on the next
        request instead of at token expiry. The old code selected those columns
        and then threw them away, so a revoked permission kept working for up
        to eight hours.
        """
        raw_token = bearer_token.strip()
        if raw_token.lower().startswith("bearer "):
            raw_token = raw_token[7:].strip()

        actor = verify_device_bound_jwt(
            raw_token,
            self.config.auth_secret_key,
            now_sec=now_sec,
        )
        self.rate_limiter.check_or_raise(f"actor:{actor.company_id}:{actor.device_id}")

        now_ms = self._now_ms()
        touch = self._should_touch_device(actor.device_id, now_ms)

        with self.db.transaction() as conn:
            user_row = conn.execute(
                """
                SELECT is_active, role_code, permissions_json, permitted_branches_json
                FROM central_users
                WHERE company_id = ? AND id = ?
                """,
                (actor.company_id, actor.user_id),
            ).fetchone()
            if user_row is None or int(user_row["is_active"]) != 1:
                raise SecurityError(
                    403,
                    "ERR_USER_INACTIVE",
                    "Authenticated user account does not exist or has been disabled.",
                )

            device_row = conn.execute(
                """
                SELECT status, branch_id
                FROM central_devices
                WHERE company_id = ? AND device_id = ?
                """,
                (actor.company_id, actor.device_id),
            ).fetchone()
            if device_row is None:
                raise SecurityError(
                    403,
                    "ERR_DEVICE_UNREGISTERED",
                    "Source device is not registered with the central server.",
                )
            if str(device_row["status"]) != "ACTIVE":
                raise SecurityError(
                    403,
                    "ERR_DEVICE_REVOKED",
                    "Source device has been revoked and cannot synchronize.",
                )

            if touch:
                # One write per device per interval, not one per request: a
                # cashier polling every few seconds used to rewrite this row
                # (and take a row lock on it) on every single call.
                conn.execute(
                    "UPDATE central_devices SET last_seen_at_ms = ?, updated_at_ms = ? "
                    "WHERE company_id = ? AND device_id = ?",
                    (now_ms, now_ms, actor.company_id, actor.device_id),
                )

        permissions = set(json.loads(str(user_row["permissions_json"]) or "[]"))
        permitted_branches = set(
            json.loads(str(user_row["permitted_branches_json"]) or "[]")
        )
        role_code = str(user_row["role_code"])

        return AuthenticatedActor(
            user_id=actor.user_id,
            company_id=actor.company_id,
            role_code=role_code,
            device_id=actor.device_id,
            branch_id=actor.branch_id,
            permissions=permissions,
            permitted_branches=permitted_branches,
            issued_at=actor.issued_at,
            expires_at=actor.expires_at,
        )

    def _should_touch_device(self, device_id: str, now_ms: int) -> bool:
        interval_ms = int(self.config.device_touch_interval_seconds * 1000)
        if interval_ms <= 0:
            return True
        with self._touch_lock:
            last = self._touch_cache.get(device_id)
            if last is not None and now_ms - last < interval_ms:
                return False
            self._touch_cache[device_id] = now_ms
            if len(self._touch_cache) > 4096:
                cutoff = now_ms - interval_ms
                self._touch_cache = {
                    k: v for k, v in self._touch_cache.items() if v > cutoff
                }
            return True
    def login_and_register_device(
        self,
        *,
        company_code: str,
        username: str,
        password: str,
        device_id: str,
        branch_id: str,
        device_name: str,
        platform: str,
        app_version: str,
        client_ip: str = "127.0.0.1",
    ) -> Dict[str, Any]:
        """Authenticates user credentials, validates branch assignment, registers the device, and issues a token."""
        self.rate_limiter.check_or_raise(f"login:{client_ip}:{company_code}:{username}")
        now_ms = self._now_ms()

        for label, value in (
            ("company_code", company_code),
            ("username", username),
            ("password", password),
            ("device_id", device_id),
            ("branch_id", branch_id),
        ):
            if not str(value or "").strip():
                raise SecurityError(
                    400,
                    "ERR_AUTH_FIELD_REQUIRED",
                    f"Field '{label}' is required.",
                )
        if len(device_id) > 200 or len(branch_id) > 200:
            raise SecurityError(
                400, "ERR_AUTH_FIELD_TOO_LONG", "Device and branch ids must be short."
            )

        with self.db.transaction() as conn:
            company = conn.execute(
                "SELECT id, is_active FROM central_companies WHERE code = ?",
                (company_code.strip(),),
            ).fetchone()
            if company is None or int(company["is_active"]) != 1:
                # Burn the same time a real password check would, so the
                # response time does not reveal which company codes exist.
                verify_password_with_upgrade(password, _DUMMY_SALT_HEX, _DUMMY_HASH_HEX)
                raise SecurityError(401, "ERR_AUTH_FAILED", "Invalid company code or inactive company.")

            company_id = str(company["id"])
            user = conn.execute(
                """
                SELECT id, role_code, password_hash, password_salt,
                       permissions_json, permitted_branches_json, is_active
                FROM central_users
                WHERE company_id = ? AND username = ?
                """,
                (company_id, username.strip()),
            ).fetchone()
            if user is None or int(user["is_active"]) != 1:
                verify_password_with_upgrade(password, _DUMMY_SALT_HEX, _DUMMY_HASH_HEX)
                raise SecurityError(401, "ERR_AUTH_FAILED", "Invalid username or password.")

            password_ok, needs_rehash, canonical_hash = verify_password_with_upgrade(
                password,
                str(user["password_salt"]),
                str(user["password_hash"]),
            )
            if not password_ok:
                raise SecurityError(401, "ERR_AUTH_FAILED", "Invalid username or password.")
            if needs_rehash and canonical_hash:
                # The stored hash used an older iteration count (the app used
                # 120k with the salt as text, the first backend used 100k with
                # it as bytes). Upgrade it now, while the plaintext is in hand.
                conn.execute(
                    "UPDATE central_users SET password_hash = ?, updated_at_ms = ? "
                    "WHERE company_id = ? AND id = ?",
                    (canonical_hash, now_ms, company_id, str(user["id"])),
                )

            role_code = str(user["role_code"])
            permissions: List[str] = json.loads(str(user["permissions_json"]) or "[]")
            permitted_branches: List[str] = json.loads(
                str(user["permitted_branches_json"]) or "[]"
            )

            branch = conn.execute(
                "SELECT id, is_active FROM central_branches WHERE company_id = ? AND id = ?",
                (company_id, branch_id),
            ).fetchone()
            if branch is None or int(branch["is_active"]) != 1:
                raise SecurityError(403, "ERR_INVALID_BRANCH", "Target branch does not belong to company.")

            if role_code != "OWNER" and branch_id not in permitted_branches:
                raise SecurityError(
                    403,
                    "ERR_BRANCH_FORBIDDEN",
                    "User is not authorized to register a device for this branch.",
                )

            existing_device = conn.execute(
                "SELECT company_id, status, invoice_prefix FROM central_devices WHERE device_id = ?",
                (device_id,),
            ).fetchone()
            if existing_device is not None:
                if str(existing_device["company_id"]) != company_id:
                    raise SecurityError(
                        403,
                        "ERR_TENANT_ISOLATION_VIOLATION",
                        "Device ID is already registered to a different company.",
                    )
                if str(existing_device["status"]) == "REVOKED":
                    raise SecurityError(
                        403,
                        "ERR_DEVICE_REVOKED",
                        "This device has been revoked by an administrator.",
                    )
                # A device keeps its prefix for life: invoice numbers it has
                # already printed must stay under the same prefix.
                invoice_prefix = str(existing_device["invoice_prefix"] or "").strip()
                if not invoice_prefix:
                    invoice_prefix = _generate_device_invoice_prefix(
                        conn, company_id, device_id
                    )
                conn.execute(
                    """
                    UPDATE central_devices
                    SET branch_id = ?, device_name = ?, platform = ?, app_version = ?,
                        last_seen_at_ms = ?, updated_at_ms = ?, invoice_prefix = ?
                    WHERE company_id = ? AND device_id = ?
                    """,
                    (
                        branch_id,
                        device_name[:120],
                        platform[:40],
                        app_version[:40],
                        now_ms,
                        now_ms,
                        invoice_prefix,
                        company_id,
                        device_id,
                    ),
                )
            else:
                invoice_prefix = _generate_device_invoice_prefix(
                    conn, company_id, device_id
                )
                conn.execute(
                    """
                    INSERT INTO central_devices (
                        device_id, company_id, branch_id, device_name, platform,
                        app_version, registered_by_user_id, status, last_seen_at_ms,
                        last_sync_sequence, created_at_ms, updated_at_ms, invoice_prefix
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, 'ACTIVE', ?, 0, ?, ?, ?)
                    """,
                    (
                        device_id,
                        company_id,
                        branch_id,
                        device_name[:120] or "Unnamed device",
                        platform[:40] or "FLUTTER",
                        app_version[:40] or "1.0.0",
                        str(user["id"]),
                        now_ms,
                        now_ms,
                        now_ms,
                        invoice_prefix,
                    ),
                )

            conn.execute(
                """
                INSERT INTO central_audit_logs (
                    id, company_id, branch_id, device_id, actor_user_id,
                    action_key, entity_type, entity_id, details_json, created_at_ms
                ) VALUES (?, ?, ?, ?, ?, 'DEVICE_REGISTERED', 'device', ?, ?, ?)
                """,
                (
                    str(uuid.uuid4()),
                    company_id,
                    branch_id,
                    device_id,
                    str(user["id"]),
                    device_id,
                    json.dumps({"device_name": device_name, "platform": platform}),
                    now_ms,
                ),
            )

            token = issue_device_bound_jwt(
                secret_key=self.config.auth_secret_key,
                user_id=str(user["id"]),
                company_id=company_id,
                role_code=role_code,
                device_id=device_id,
                branch_id=branch_id,
                permissions=permissions,
                permitted_branches=permitted_branches,
                ttl_seconds=self.config.access_token_ttl_seconds,
            )

            return {
                "access_token": token,
                "token_type": "Bearer",
                "expires_in": self.config.access_token_ttl_seconds,
                "company_id": company_id,
                "branch_id": branch_id,
                "device_id": device_id,
                "user_id": str(user["id"]),
                "role_code": role_code,
                # The app puts this in front of the sequence it generates:
                # <invoice_prefix>-<sequence>. The server never rewrites a
                # number; it only refuses a duplicate.
                "invoice_prefix": invoice_prefix,
                "server_time_ms": now_ms,
            }
    def revoke_device(
        self,
        *,
        actor: AuthenticatedActor,
        target_device_id: str,
        reason: str,
    ) -> Dict[str, Any]:
        """Revokes a registered device within the actor's company."""
        if not (actor.is_owner or actor.has_permission("sync.manage") or actor.has_permission("company.manage")):
            raise SecurityError(
                403,
                "ERR_FORBIDDEN",
                "Actor lacks permission to revoke synchronized devices.",
            )

        now_ms = self._now_ms()
        with self.db.transaction() as conn:
            dev = conn.execute(
                "SELECT device_id, company_id, branch_id, status FROM central_devices WHERE device_id = ?",
                (target_device_id,),
            ).fetchone()
            if dev is None:
                raise SecurityError(404, "ERR_NOT_FOUND", "Target device not found.")
            if str(dev["company_id"]) != actor.company_id:
                raise SecurityError(
                    403,
                    "ERR_TENANT_ISOLATION_VIOLATION",
                    "Cannot revoke a device belonging to another company.",
                )

            conn.execute(
                """
                UPDATE central_devices
                SET status = 'REVOKED',
                    revoked_at_ms = ?,
                    revoked_by_user_id = ?,
                    revocation_reason = ?,
                    updated_at_ms = ?
                WHERE company_id = ? AND device_id = ?
                """,
                (
                    now_ms,
                    actor.user_id,
                    reason.strip() or "Administrative revocation",
                    now_ms,
                    actor.company_id,
                    target_device_id,
                ),
            )
            conn.execute(
                """
                INSERT INTO central_audit_logs (
                    id, company_id, branch_id, device_id, actor_user_id,
                    action_key, entity_type, entity_id, details_json, created_at_ms
                ) VALUES (?, ?, ?, ?, ?, 'DEVICE_REVOKED', 'device', ?, ?, ?)
                """,
                (
                    str(uuid.uuid4()),
                    actor.company_id,
                    str(dev["branch_id"]),
                    actor.device_id,
                    actor.user_id,
                    target_device_id,
                    json.dumps({"reason": reason}),
                    now_ms,
                ),
            )

        return {
            "device_id": target_device_id,
            "status": "REVOKED",
            "revoked_at_ms": now_ms,
            "revoked_by_user_id": actor.user_id,
        }

    def process_push_batch(
        self,
        *,
        actor: AuthenticatedActor,
        operations: List[Dict[str, Any]],
    ) -> Dict[str, Any]:
        """Processes a batch of client outbox operations with idempotency, RBAC, causal ordering, and conflict detection."""
        if len(operations) > self.config.max_sync_batch_size:
            raise SecurityError(
                400,
                "ERR_BATCH_TOO_LARGE",
                f"Sync batch exceeds maximum size of {self.config.max_sync_batch_size}.",
            )

        # Sort operations by causal priority, then by client_created_at_ms so out-of-order
        # dependencies within the same batch (e.g. product before sale, sale before return)
        # are applied in deterministic dependency order.
        indexed_ops = list(enumerate(operations))
        indexed_ops.sort(
            key=lambda item: (
                OPERATION_CAUSAL_PRIORITY.get(str(item[1].get("operation_type", "")), 100),
                int(item[1].get("client_created_at_ms", 0)),
                item[0],
            )
        )

        results_by_index: Dict[int, Dict[str, Any]] = {}
        server_now_ms = self._now_ms()

        for orig_idx, op in indexed_ops:
            res = self._process_single_operation(actor=actor, op=op, server_now_ms=server_now_ms)
            results_by_index[orig_idx] = res

        ordered_results = [results_by_index[i] for i in range(len(operations))]
        with self.db.transaction() as conn:
            max_seq_row = conn.execute(
                "SELECT COALESCE(MAX(server_sequence), 0) AS max_seq FROM central_sync_operations_log WHERE company_id = ?",
                (actor.company_id,),
            ).fetchone()
            watermark = int(max_seq_row["max_seq"]) if max_seq_row else 0
            conn.execute(
                "UPDATE central_devices SET last_sync_sequence = ?, last_seen_at_ms = ?, updated_at_ms = ? WHERE company_id = ? AND device_id = ?",
                (watermark, server_now_ms, server_now_ms, actor.company_id, actor.device_id),
            )

        return {
            "company_id": actor.company_id,
            "device_id": actor.device_id,
            "server_received_at_ms": server_now_ms,
            "server_watermark_sequence": watermark,
            "results": ordered_results,
        }

    def _process_single_operation(
        self,
        *,
        actor: AuthenticatedActor,
        op: Dict[str, Any],
        server_now_ms: int,
    ) -> Dict[str, Any]:
        if not isinstance(op, dict):
            return {
                "operation_id": "",
                "idempotency_key": "",
                "status": "REJECTED_VALIDATION",
                "error_code": "ERR_INVALID_OPERATION_ENVELOPE",
                "message": "Each operation must be an object.",
                "server_received_at_ms": server_now_ms,
            }

        operation_id = str(op.get("operation_id", "") or "").strip()
        idempotency_key = str(op.get("idempotency_key", "") or "").strip()
        claimed_company_id = str(op.get("company_id", "") or "").strip()
        branch_id = str(op.get("branch_id", "") or "").strip()
        source_device_id = str(op.get("source_device_id", "") or "").strip()
        entity_type = str(op.get("entity_type", "") or "").strip()
        entity_id = str(op.get("entity_id", "") or "").strip()
        operation_type = str(op.get("operation_type", "") or "").strip()
        payload = op.get("payload") or {}

        if not operation_id or not idempotency_key or not entity_id or not operation_type:
            return {
                "operation_id": operation_id,
                "idempotency_key": idempotency_key,
                "status": "REJECTED_VALIDATION",
                "error_code": "ERR_INVALID_OPERATION_ENVELOPE",
                "message": "Missing required operation_id, idempotency_key, entity_id, or operation_type.",
                "server_received_at_ms": server_now_ms,
            }
        if len(operation_id) > 200 or len(idempotency_key) > 200 or len(entity_id) > 200:
            return _reject(
                operation_id, idempotency_key, server_now_ms,
                "ERR_INVALID_OPERATION_ENVELOPE",
                "operation_id, idempotency_key and entity_id must be 200 characters or fewer.",
            )
        if not isinstance(payload, dict):
            return _reject(
                operation_id, idempotency_key, server_now_ms,
                "ERR_INVALID_OPERATION_ENVELOPE", "payload must be an object.",
            )

        base_sync_version = _as_int(op.get("base_sync_version"), 1)
        if base_sync_version is None:
            return _reject(
                operation_id, idempotency_key, server_now_ms,
                "ERR_INVALID_OPERATION_ENVELOPE", "base_sync_version must be an integer.",
            )
        client_created_at_ms = _as_int(op.get("client_created_at_ms"), server_now_ms)
        if client_created_at_ms is None:
            return _reject(
                operation_id, idempotency_key, server_now_ms,
                "ERR_INVALID_OPERATION_ENVELOPE", "client_created_at_ms must be an integer.",
            )

        # 1. Server-side tenant and device isolation (never trust the client)
        if claimed_company_id and claimed_company_id != actor.company_id:
            return {
                "operation_id": operation_id,
                "idempotency_key": idempotency_key,
                "status": "REJECTED_FORBIDDEN",
                "error_code": "ERR_TENANT_ISOLATION_VIOLATION",
                "message": "Operation company_id does not match authenticated actor company_id.",
                "server_received_at_ms": server_now_ms,
            }

        if source_device_id and source_device_id != actor.device_id:
            return {
                "operation_id": operation_id,
                "idempotency_key": idempotency_key,
                "status": "REJECTED_FORBIDDEN",
                "error_code": "ERR_DEVICE_MISMATCH",
                "message": "Operation source_device_id does not match authenticated device token.",
                "server_received_at_ms": server_now_ms,
            }

        if not branch_id or not actor.can_access_branch(branch_id):
            return {
                "operation_id": operation_id,
                "idempotency_key": idempotency_key,
                "status": "REJECTED_FORBIDDEN",
                "error_code": "ERR_BRANCH_FORBIDDEN",
                "message": f"Authenticated user is not authorized for branch '{branch_id}'.",
                "server_received_at_ms": server_now_ms,
            }

        required_perm = OPERATION_PERMISSION_MAP.get(operation_type)
        if required_perm is None:
            return _reject(
                operation_id, idempotency_key, server_now_ms,
                "ERR_UNSUPPORTED_OPERATION_TYPE",
                f"Unsupported operation_type '{operation_type}'.",
            )

        has_op_perm = actor.has_permission(required_perm)
        if not has_op_perm and operation_type == "SALE_INVOICE":
            has_op_perm = actor.has_permission("restaurant.operate")
        elif not has_op_perm and operation_type in ("CUSTOMER_UPSERT", "CUSTOMER_RECEIPT"):
            has_op_perm = (
                actor.has_permission("customers.manage")
                or actor.has_permission("pos.operate")
            )
        elif not has_op_perm and operation_type == "EMPLOYEE_TRANSACTION":
            has_op_perm = actor.has_permission("employees.manage")
        elif not has_op_perm and operation_type == "STOCK_MOVEMENT":
            mov_type = str(payload.get("movement_type", "")).strip()
            if mov_type in ("KITCHEN_CONSUMPTION", "KITCHEN_WASTE"):
                has_op_perm = (
                    actor.has_permission("restaurant.operate")
                    or actor.has_permission("pos.operate")
                )
            elif mov_type == "KITCHEN_CANCEL_REVERSAL":
                has_op_perm = actor.has_permission("pos.cancel_or_return")

        if not has_op_perm:
            return {
                "operation_id": operation_id,
                "idempotency_key": idempotency_key,
                "status": "REJECTED_FORBIDDEN",
                "error_code": "ERR_FORBIDDEN",
                "message": f"Missing required permission '{required_perm}' for '{operation_type}'.",
                "server_received_at_ms": server_now_ms,
            }

        try:
            with self.db.transaction() as conn:
                # 2. Idempotency: a repeat of an applied operation returns the
                # stored result and changes nothing.
                existing_op = conn.execute(
                    """
                    SELECT server_sequence, status, applied_sync_version, result_json, server_received_at_ms
                    FROM central_sync_operations_log
                    WHERE company_id = ? AND (idempotency_key = ? OR operation_id = ?)
                    LIMIT 1
                    """,
                    (actor.company_id, idempotency_key, operation_id),
                ).fetchone()
                if existing_op is not None:
                    return _replay(existing_op)

                branch_row = conn.execute(
                    "SELECT id FROM central_branches WHERE company_id = ? AND id = ?",
                    (actor.company_id, branch_id),
                ).fetchone()
                if branch_row is None:
                    return {
                        "operation_id": operation_id,
                        "idempotency_key": idempotency_key,
                        "status": "REJECTED_FORBIDDEN",
                        "error_code": "ERR_TENANT_BRANCH_MISMATCH",
                        "message": "Target branch does not belong to the authenticated company.",
                        "server_received_at_ms": server_now_ms,
                    }

                outcome = self._dispatch_operation(
                    conn=conn,
                    actor=actor,
                    operation_id=operation_id,
                    idempotency_key=idempotency_key,
                    branch_id=branch_id,
                    entity_type=entity_type,
                    entity_id=entity_id,
                    operation_type=operation_type,
                    base_sync_version=int(base_sync_version),
                    client_created_at_ms=int(client_created_at_ms),
                    server_now_ms=server_now_ms,
                    payload=payload,
                )

                # A retryable dependency error must leave no trace: the client
                # will send it again once the parent exists. Returning normally
                # would have committed whatever the handler already wrote,
                # because `transaction()` commits on a normal exit.
                if outcome.get("status") == "DEPENDENCY_MISSING_RETRYABLE":
                    raise _RollbackOperation(outcome)

                applied_version = int(
                    outcome.get("applied_sync_version", base_sync_version) or 0
                )
                server_seq = self.db.insert_claim(
                    conn,
                    """
                    INSERT INTO central_sync_operations_log (
                        operation_id, idempotency_key, company_id, branch_id,
                        source_device_id, actor_user_id, entity_type, entity_id,
                        operation_type, base_sync_version, applied_sync_version,
                        status, payload_json, result_json, client_created_at_ms, server_received_at_ms
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                    (
                        operation_id,
                        idempotency_key,
                        actor.company_id,
                        branch_id,
                        actor.device_id,
                        actor.user_id,
                        entity_type,
                        entity_id,
                        operation_type,
                        base_sync_version,
                        applied_version,
                        str(outcome["status"]),
                        json.dumps(payload, sort_keys=True),
                        json.dumps(outcome, sort_keys=True),
                        client_created_at_ms,
                        server_now_ms,
                    ),
                    "server_sequence",
                )
                if server_seq is None:
                    # Another request with the same key committed while this one
                    # was working. Discard this attempt and answer with theirs,
                    # instead of failing on a unique violation.
                    raise _DuplicateOperation()

                outcome["server_sequence"] = int(server_seq)
                outcome["idempotent_replay"] = False
                conn.execute(
                    "UPDATE central_sync_operations_log SET result_json = ? WHERE server_sequence = ?",
                    (json.dumps(outcome, sort_keys=True), int(server_seq)),
                )
                return outcome
        except _RollbackOperation as rollback:
            return rollback.outcome
        except _DuplicateOperation:
            with self.db.transaction() as conn:
                existing_op = conn.execute(
                    """
                    SELECT server_sequence, status, applied_sync_version, result_json, server_received_at_ms
                    FROM central_sync_operations_log
                    WHERE company_id = ? AND (idempotency_key = ? OR operation_id = ?)
                    LIMIT 1
                    """,
                    (actor.company_id, idempotency_key, operation_id),
                ).fetchone()
            if existing_op is None:
                return {
                    "operation_id": operation_id,
                    "idempotency_key": idempotency_key,
                    "status": "DEPENDENCY_MISSING_RETRYABLE",
                    "error_code": "ERR_CONCURRENT_DUPLICATE",
                    "message": "An identical operation is being applied concurrently; retry shortly.",
                    "server_received_at_ms": server_now_ms,
                }
            return _replay(existing_op)
        except Exception as exc:
            if _is_unique_violation(exc) and (
                "ux_sales_invoices_company_number" in str(exc)
                or "ux_purchases_company_number" in str(exc)
            ):
                # Two devices passed the pre-check at the same instant; the
                # index caught the second one. Report it as what it is.
                return _conflict(
                    operation_id, idempotency_key, server_now_ms,
                    "ERR_DUPLICATE_INVOICE_NUMBER",
                    "This invoice number is already used by another document.",
                    entity_type, entity_id,
                )
            raise

    def _dispatch_operation(
        self,
        *,
        conn: Any,
        actor: AuthenticatedActor,
        operation_id: str,
        idempotency_key: str,
        branch_id: str,
        entity_type: str,
        entity_id: str,
        operation_type: str,
        base_sync_version: int,
        client_created_at_ms: int,
        server_now_ms: int,
        payload: Dict[str, Any],
    ) -> Dict[str, Any]:
        common = dict(
            conn=conn,
            actor=actor,
            operation_id=operation_id,
            idempotency_key=idempotency_key,
            branch_id=branch_id,
            entity_id=entity_id,
            client_created_at_ms=client_created_at_ms,
            server_now_ms=server_now_ms,
            payload=payload,
        )
        if operation_type in ("PRODUCT_UPSERT", "PRICE_UPDATE"):
            return self._apply_product_or_price_operation(
                operation_type=operation_type,
                base_sync_version=base_sync_version,
                **common,
            )
        if operation_type in ("SALE_INVOICE", "SALE_RETURN"):
            return self._apply_sale_operation(operation_type=operation_type, **common)
        if operation_type == "STOCK_MOVEMENT":
            return self._apply_stock_movement_operation(**common)
        if operation_type in ("PURCHASE_RECEIPT", "PURCHASE_RETURN"):
            return self._apply_purchase_operation(operation_type=operation_type, **common)
        if operation_type in ("TRANSFER_DISPATCH", "TRANSFER_RECEIVE"):
            return self._apply_transfer_operation(operation_type=operation_type, **common)
        if operation_type == "CUSTOMER_UPSERT":
            return self._apply_customer_operation(
                base_sync_version=base_sync_version, **common
            )
        if operation_type == "CUSTOMER_RECEIPT":
            return self._apply_customer_receipt_operation(**common)
        if operation_type == "EMPLOYEE_UPSERT":
            return self._apply_employee_operation(
                base_sync_version=base_sync_version, **common
            )
        if operation_type == "EMPLOYEE_ATTENDANCE":
            return self._apply_employee_attendance_operation(
                base_sync_version=base_sync_version, **common
            )
        if operation_type == "EMPLOYEE_TRANSACTION":
            return self._apply_employee_transaction_operation(**common)
        if operation_type == "EMPLOYEE_COMMISSION_UPSERT":
            return self._apply_employee_commission_operation(**common)
        if operation_type == "LOYALTY_POINTS_UPSERT":
            return self._apply_loyalty_points_operation(**common)
        if operation_type == "DELIVERY_REP_UPSERT":
            return self._apply_delivery_rep_operation(**common)
        if operation_type == "DELIVERY_ASSIGNMENT_UPSERT":
            return self._apply_delivery_assignment_operation(**common)
        return {
            "operation_id": operation_id,
            "idempotency_key": idempotency_key,
            "status": "REJECTED_VALIDATION",
            "error_code": "ERR_UNSUPPORTED_OPERATION",
            "message": f"Unsupported operation {operation_type}",
            "server_received_at_ms": server_now_ms,
        }
    def _apply_product_or_price_operation(
        self,
        *,
        conn: Any,
        actor: AuthenticatedActor,
        operation_id: str,
        idempotency_key: str,
        branch_id: str,
        entity_id: str,
        operation_type: str,
        base_sync_version: int,
        client_created_at_ms: int,
        server_now_ms: int,
        payload: Dict[str, Any],
    ) -> Dict[str, Any]:
        sku = str(payload.get("sku", "")).strip()
        name_ar = str(payload.get("name_ar", "")).strip()
        sale_price_minor = int(payload.get("sale_price_minor", -1))
        cost_price_minor = int(payload.get("cost_price_minor", 0))
        tax_rate_bps = int(payload.get("tax_rate_bps", 1500))

        if not sku or not name_ar or sale_price_minor < 0:
            return {
                "operation_id": operation_id,
                "idempotency_key": idempotency_key,
                "status": "REJECTED_VALIDATION",
                "error_code": "ERR_INVALID_PRODUCT_PAYLOAD",
                "message": "Product requires non-empty sku, name_ar, and non-negative sale_price_minor.",
                "server_received_at_ms": server_now_ms,
            }

        existing = conn.execute(
            "SELECT * FROM central_products WHERE company_id = ? AND id = ?",
            (actor.company_id, entity_id),
        ).fetchone()

        if existing is None:
            new_version = 1
            conn.execute(
                """
                INSERT INTO central_products (
                    id, company_id, sku, barcode, name_ar, name_en,
                    sale_price_minor, cost_price_minor, tax_rate_bps, is_active,
                    sync_version, last_modified_by_device_id, last_modified_by_user_id,
                    client_updated_at_ms, server_updated_at_ms
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 1, ?, ?, ?, ?, ?)
                """,
                (
                    entity_id,
                    actor.company_id,
                    sku,
                    payload.get("barcode"),
                    name_ar,
                    payload.get("name_en"),
                    sale_price_minor,
                    cost_price_minor,
                    tax_rate_bps,
                    new_version,
                    actor.device_id,
                    actor.user_id,
                    client_created_at_ms,
                    server_now_ms,
                ),
            )
            return {
                "operation_id": operation_id,
                "idempotency_key": idempotency_key,
                "entity_type": "product",
                "entity_id": entity_id,
                "status": "ACKED",
                "applied_sync_version": new_version,
                "client_created_at_ms": client_created_at_ms,
                "server_received_at_ms": server_now_ms,
            }

        server_version = int(existing["sync_version"])
        server_snapshot = {
            "id": str(existing["id"]),
            "sku": str(existing["sku"]),
            "barcode": existing["barcode"],
            "name_ar": str(existing["name_ar"]),
            "name_en": existing["name_en"],
            "sale_price_minor": int(existing["sale_price_minor"]),
            "cost_price_minor": int(existing["cost_price_minor"]),
            "tax_rate_bps": int(existing["tax_rate_bps"]),
            "sync_version": server_version,
            "last_modified_by_device_id": str(existing["last_modified_by_device_id"]),
        }

        # Detect optimistic concurrency conflict when base_sync_version < server_version
        if base_sync_version < server_version:
            is_different = (
                server_snapshot["sale_price_minor"] != sale_price_minor
                or server_snapshot["name_ar"] != name_ar
                or server_snapshot["sku"] != sku
                or server_snapshot["cost_price_minor"] != cost_price_minor
            )
            if is_different:
                conflict_id = str(uuid.uuid4())
                conn.execute(
                    """
                    INSERT INTO central_sync_conflicts (
                        id, company_id, branch_id, source_device_id, actor_user_id,
                        operation_id, entity_type, entity_id, conflict_code,
                        base_sync_version, server_sync_version,
                        client_payload_json, server_payload_json, status,
                        client_created_at_ms, detected_at_ms
                    ) VALUES (?, ?, ?, ?, ?, ?, 'product', ?, 'STALE_PRODUCT_VERSION_CONFLICT', ?, ?, ?, ?, 'OPEN', ?, ?)
                    """,
                    (
                        conflict_id,
                        actor.company_id,
                        branch_id,
                        actor.device_id,
                        actor.user_id,
                        operation_id,
                        entity_id,
                        base_sync_version,
                        server_version,
                        json.dumps(payload, sort_keys=True),
                        json.dumps(server_snapshot, sort_keys=True),
                        client_created_at_ms,
                        server_now_ms,
                    ),
                )
                return {
                    "operation_id": operation_id,
                    "idempotency_key": idempotency_key,
                    "entity_type": "product",
                    "entity_id": entity_id,
                    "status": "CONFLICT",
                    "conflict_id": conflict_id,
                    "conflict_code": "STALE_PRODUCT_VERSION_CONFLICT",
                    "base_sync_version": base_sync_version,
                    "applied_sync_version": server_version,
                    "server_snapshot": server_snapshot,
                    "client_created_at_ms": client_created_at_ms,
                    "server_received_at_ms": server_now_ms,
                }

        new_version = server_version + 1
        conn.execute(
            """
            UPDATE central_products
            SET sku = ?, barcode = ?, name_ar = ?, name_en = ?,
                sale_price_minor = ?, cost_price_minor = ?, tax_rate_bps = ?,
                sync_version = ?, last_modified_by_device_id = ?,
                last_modified_by_user_id = ?, client_updated_at_ms = ?,
                server_updated_at_ms = ?
            WHERE company_id = ? AND id = ?
            """,
            (
                sku,
                payload.get("barcode"),
                name_ar,
                payload.get("name_en"),
                sale_price_minor,
                cost_price_minor,
                tax_rate_bps,
                new_version,
                actor.device_id,
                actor.user_id,
                client_created_at_ms,
                server_now_ms,
                actor.company_id,
                entity_id,
            ),
        )
        return {
            "operation_id": operation_id,
            "idempotency_key": idempotency_key,
            "entity_type": "product",
            "entity_id": entity_id,
            "status": "ACKED",
            "applied_sync_version": new_version,
            "client_created_at_ms": client_created_at_ms,
            "server_received_at_ms": server_now_ms,
        }

    def _apply_sale_operation(
        self,
        *,
        conn: Any,
        actor: AuthenticatedActor,
        operation_id: str,
        idempotency_key: str,
        branch_id: str,
        entity_id: str,
        operation_type: str,
        client_created_at_ms: int,
        server_now_ms: int,
        payload: Dict[str, Any],
    ) -> Dict[str, Any]:
        warehouse_id = str(payload.get("warehouse_id", "") or "").strip()
        invoice_number = str(payload.get("invoice_number", "") or "").strip()
        invoice_type = "RETURN" if operation_type == "SALE_RETURN" else str(
            payload.get("invoice_type", "SALE")
        )
        original_invoice_id = payload.get("original_invoice_id")
        lines = payload.get("lines") or []

        subtotal_minor = _as_int(payload.get("subtotal_minor"), 0)
        discount_total_minor = _as_int(payload.get("discount_total_minor"), 0)
        tax_total_minor = _as_int(payload.get("tax_total_minor"), 0)
        net_total_minor = _as_int(payload.get("net_total_minor"), None)
        paid_amount_minor = _as_int(payload.get("paid_amount_minor"), None)

        if (
            not warehouse_id
            or not invoice_number
            or net_total_minor is None
            or subtotal_minor is None
            or tax_total_minor is None
            or discount_total_minor is None
            or not isinstance(lines, list)
            or len(lines) == 0
        ):
            return _reject(
                operation_id, idempotency_key, server_now_ms,
                "ERR_INVALID_SALE_PAYLOAD",
                "Sale operation requires warehouse_id, invoice_number, integer totals and non-empty lines.",
                "sale", entity_id,
            )
        if net_total_minor < 0 or subtotal_minor < 0 or tax_total_minor < 0 or discount_total_minor < 0:
            return _reject(
                operation_id, idempotency_key, server_now_ms,
                "ERR_INVALID_SALE_PAYLOAD", "Sale totals cannot be negative.",
                "sale", entity_id,
            )
        if len(lines) > 500:
            return _reject(
                operation_id, idempotency_key, server_now_ms,
                "ERR_INVALID_SALE_PAYLOAD", "A sale cannot have more than 500 lines.",
                "sale", entity_id,
            )

        for line in lines:
            if not isinstance(line, dict):
                return _reject(
                    operation_id, idempotency_key, server_now_ms,
                    "ERR_INVALID_SALE_PAYLOAD", "Each line must be an object.",
                    "sale", entity_id,
                )
            qty = _as_int(line.get("base_quantity_scaled"), None)
            if qty is None:
                qty = _as_int(line.get("quantity_scaled"), None)
            price = _as_int(line.get("unit_price_minor"), None)
            if qty is None or qty <= 0:
                return _reject(
                    operation_id, idempotency_key, server_now_ms,
                    "ERR_INVALID_SALE_PAYLOAD",
                    "Each line needs a positive quantity.",
                    "sale", entity_id,
                )
            if price is not None and price < 0:
                return _reject(
                    operation_id, idempotency_key, server_now_ms,
                    "ERR_INVALID_SALE_PAYLOAD",
                    "A line unit price cannot be negative.",
                    "sale", entity_id,
                )
            if not str(line.get("product_id", "") or "").strip():
                return _reject(
                    operation_id, idempotency_key, server_now_ms,
                    "ERR_INVALID_SALE_PAYLOAD", "Each line needs a product_id.",
                    "sale", entity_id,
                )

        # Warehouse must belong to the company and the branch the actor is
        # working in. If the app's warehouse has never been seen by the server,
        # adopt it: the app keeps warehouses locally and never syncs them, so a
        # strict check would reject every sale on a fresh server.
        wh_row = conn.execute(
            "SELECT id, branch_id FROM central_warehouses WHERE company_id = ? AND id = ?",
            (actor.company_id, warehouse_id),
        ).fetchone()
        if wh_row is not None:
            if str(wh_row["branch_id"]) != branch_id:
                return _reject(
                    operation_id, idempotency_key, server_now_ms,
                    "ERR_INVALID_WAREHOUSE",
                    "Warehouse does not belong to the specified branch.",
                    "sale", entity_id,
                )
        else:
            conn.execute(
                """
                INSERT INTO central_warehouses (
                    id, company_id, branch_id, code, name_ar, is_active,
                    created_at_ms, updated_at_ms
                ) VALUES (?, ?, ?, ?, ?, 1, ?, ?)
                ON CONFLICT DO NOTHING
                """,
                (
                    warehouse_id,
                    actor.company_id,
                    branch_id,
                    str(payload.get("warehouse_code") or f"WH-{warehouse_id[-8:]}")[:40],
                    str(payload.get("warehouse_name_ar") or "المخزن الرئيسي")[:120],
                    server_now_ms,
                    server_now_ms,
                ),
            )

        if invoice_type == "RETURN":
            if not original_invoice_id:
                return _reject(
                    operation_id, idempotency_key, server_now_ms,
                    "ERR_MISSING_ORIGINAL_INVOICE",
                    "SALE_RETURN must reference original_invoice_id.",
                    "sale", entity_id,
                )
            parent_sale = conn.execute(
                "SELECT id, net_total_minor FROM central_sales_invoices WHERE company_id = ? AND id = ?",
                (actor.company_id, str(original_invoice_id)),
            ).fetchone()
            if parent_sale is None:
                return _retryable(
                    operation_id, idempotency_key, server_now_ms,
                    "ERR_PARENT_SALE_NOT_YET_SYNCED",
                    f"Original sale '{original_invoice_id}' has not been synchronized yet; retry after parent sale.",
                    str(original_invoice_id), "sale", entity_id,
                )

        # One query for every product on the invoice instead of one per line.
        product_ids = sorted({str(line.get("product_id", "")).strip() for line in lines})
        placeholders = ",".join("?" for _ in product_ids)
        found_rows = conn.execute(
            f"SELECT id FROM central_products WHERE company_id = ? AND id IN ({placeholders})",
            (actor.company_id, *product_ids),
        ).fetchall()
        found = {str(r["id"]) for r in found_rows}
        for prod_id in product_ids:
            if prod_id not in found:
                return _retryable(
                    operation_id, idempotency_key, server_now_ms,
                    "ERR_PRODUCT_NOT_YET_SYNCED",
                    f"Product '{prod_id}' referenced by sale has not been synchronized yet.",
                    prod_id, "sale", entity_id,
                )

        payload_sha256 = hashlib.sha256(
            json.dumps(payload, sort_keys=True).encode("utf-8")
        ).hexdigest()

        # An invoice number belongs to exactly one document in the company.
        # Two devices used to be able to emit the same number offline; the
        # prefix scheme makes that unlikely, and this check plus
        # ux_sales_invoices_company_number make it impossible to store.
        if _invoice_number_taken(conn, actor.company_id, invoice_number[:60], entity_id):
            return _conflict(
                operation_id, idempotency_key, server_now_ms,
                "ERR_DUPLICATE_INVOICE_NUMBER",
                f"Invoice number '{invoice_number}' is already used by another document.",
                "sale", entity_id,
            )

        existing_sale = conn.execute(
            "SELECT id, payload_sha256, net_total_minor, invoice_number FROM central_sales_invoices WHERE company_id = ? AND id = ?",
            (actor.company_id, entity_id),
        ).fetchone()
        if existing_sale is not None:
            if str(existing_sale["payload_sha256"]) == payload_sha256:
                return {
                    "operation_id": operation_id,
                    "idempotency_key": idempotency_key,
                    "entity_type": "sale",
                    "entity_id": entity_id,
                    "status": "ACKED",
                    "applied_sync_version": 1,
                    "client_created_at_ms": client_created_at_ms,
                    "server_received_at_ms": server_now_ms,
                }
            conflict_id = str(uuid.uuid4())
            conn.execute(
                """
                INSERT INTO central_sync_conflicts (
                    id, company_id, branch_id, source_device_id, actor_user_id,
                    operation_id, entity_type, entity_id, conflict_code,
                    base_sync_version, server_sync_version,
                    client_payload_json, server_payload_json, status,
                    client_created_at_ms, detected_at_ms
                ) VALUES (?, ?, ?, ?, ?, ?, 'sale', ?, 'IMMUTABLE_COMPLETED_SALE_CONFLICT', 1, 1, ?, ?, 'OPEN', ?, ?)
                """,
                (
                    conflict_id,
                    actor.company_id,
                    branch_id,
                    actor.device_id,
                    actor.user_id,
                    operation_id,
                    entity_id,
                    json.dumps(payload, sort_keys=True),
                    json.dumps(
                        {
                            "id": str(existing_sale["id"]),
                            "invoice_number": str(existing_sale["invoice_number"]),
                            "net_total_minor": int(existing_sale["net_total_minor"]),
                        },
                        sort_keys=True,
                    ),
                    client_created_at_ms,
                    server_now_ms,
                ),
            )
            return {
                "operation_id": operation_id,
                "idempotency_key": idempotency_key,
                "entity_type": "sale",
                "entity_id": entity_id,
                "status": "CONFLICT",
                "conflict_id": conflict_id,
                "conflict_code": "IMMUTABLE_COMPLETED_SALE_CONFLICT",
                "applied_sync_version": 1,
                "client_created_at_ms": client_created_at_ms,
                "server_received_at_ms": server_now_ms,
            }

        totals_ok, totals_message = _line_totals_ok(
            lines,
            subtotal_minor,
            discount_total_minor,
            tax_total_minor,
            net_total_minor,
        )
        if not totals_ok:
            return _reject(
                operation_id, idempotency_key, server_now_ms,
                "ERR_SALE_TOTALS_MISMATCH", totals_message,
                "sale", entity_id,
            )

        # Payment state is derived here, not taken from the client: a device
        # that reports PAID on an invoice with money still owed would otherwise
        # leave the customer balance and the invoice disagreeing.
        paid = net_total_minor if paid_amount_minor is None else paid_amount_minor
        if paid < 0:
            paid = 0
        if paid > net_total_minor:
            paid = net_total_minor
        remaining_amount_minor = net_total_minor - paid
        if remaining_amount_minor <= 0:
            payment_status = "PAID"
        elif paid == 0:
            payment_status = "UNPAID"
        else:
            payment_status = "PARTIALLY_PAID"

        customer_id = payload.get("customer_id")
        customer_name_snapshot = payload.get("customer_name_snapshot")
        due_date = payload.get("due_date")

        if customer_id:
            cust_row = conn.execute(
                "SELECT id, current_balance_minor FROM central_customers WHERE company_id = ? AND id = ?",
                (actor.company_id, str(customer_id)),
            ).fetchone()
            if cust_row is None:
                return _retryable(
                    operation_id, idempotency_key, server_now_ms,
                    "ERR_CUSTOMER_NOT_YET_SYNCED",
                    f"Customer '{customer_id}' referenced by sale has not been synchronized yet.",
                    str(customer_id), "sale", entity_id,
                )
            if invoice_type != "RETURN" and remaining_amount_minor > 0:
                # Atomic increment: two devices selling on credit at the same
                # time used to read the same balance and overwrite each other.
                conn.execute(
                    "UPDATE central_customers SET current_balance_minor = current_balance_minor + ?, "
                    "server_updated_at_ms = ? WHERE company_id = ? AND id = ?",
                    (remaining_amount_minor, server_now_ms, actor.company_id, str(customer_id)),
                )
                bal_row = conn.execute(
                    "SELECT current_balance_minor FROM central_customers WHERE company_id = ? AND id = ?",
                    (actor.company_id, str(customer_id)),
                ).fetchone()
                new_cust_bal = int(bal_row["current_balance_minor"]) if bal_row else 0
                conn.execute(
                    """
                    INSERT INTO central_customer_ledger_entries (
                        id, company_id, branch_id, customer_id, entry_type,
                        reference_type, reference_id, debit_minor, credit_minor,
                        balance_after_minor, notes, created_by_user_id,
                        client_created_at_ms, server_received_at_ms
                    ) VALUES (?, ?, ?, ?, ?, 'SALE_INVOICE', ?, ?, 0, ?, ?, ?, ?, ?)
                    """,
                    (
                        str(uuid.uuid5(uuid.NAMESPACE_OID, f"{idempotency_key}:cust-ledger")),
                        actor.company_id,
                        branch_id,
                        str(customer_id),
                        "PARTIAL_SALE" if payment_status == "PARTIALLY_PAID" else "CREDIT_SALE",
                        entity_id,
                        remaining_amount_minor,
                        new_cust_bal,
                        f"Invoice {invoice_number}"[:500],
                        actor.user_id,
                        client_created_at_ms,
                        server_now_ms,
                    ),
                )

        conn.execute(
            """
            INSERT INTO central_sales_invoices (
                id, company_id, branch_id, warehouse_id, invoice_number,
                invoice_type, status, original_invoice_id,
                customer_id, customer_name_snapshot, payment_status,
                subtotal_minor, discount_total_minor, tax_total_minor,
                net_total_minor, paid_amount_minor, remaining_amount_minor, due_date,
                cashier_user_id, source_device_id, idempotency_key, lines_json, payload_sha256,
                client_created_at_ms, server_received_at_ms
            ) VALUES (?, ?, ?, ?, ?, ?, 'COMPLETED', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            (
                entity_id,
                actor.company_id,
                branch_id,
                warehouse_id,
                invoice_number[:60],
                invoice_type,
                original_invoice_id,
                customer_id,
                customer_name_snapshot,
                payment_status,
                subtotal_minor,
                discount_total_minor,
                tax_total_minor,
                net_total_minor,
                paid,
                remaining_amount_minor,
                due_date,
                actor.user_id,
                actor.device_id,
                idempotency_key,
                json.dumps(lines, sort_keys=True),
                payload_sha256,
                client_created_at_ms,
                server_now_ms,
            ),
        )

        # Restaurant bill splits deduct ingredients through their own
        # KITCHEN_CONSUMPTION movements, so the sale itself must not deduct
        # twice. Only a device allowed to run the restaurant module can ask for
        # that: otherwise the flag is a way to sell without touching stock.
        skip_stock_deduction = (
            bool(payload.get("skip_stock_deduction", False))
            and invoice_type != "RETURN"
            and (
                actor.has_permission("restaurant.operate")
                or actor.has_permission("pos.cancel_or_return")
            )
        )
        if not skip_stock_deduction:
            for idx, line in enumerate(lines):
                prod_id = str(line["product_id"])
                qty_scaled = _as_int(line.get("base_quantity_scaled"), None)
                if qty_scaled is None:
                    qty_scaled = _as_int(line.get("quantity_scaled"), 0) or 0
                delta_scaled = qty_scaled if invoice_type == "RETURN" else -qty_scaled
                mov_idem_key = str(line.get("movement_idempotency_key") or f"{idempotency_key}:line:{idx}")
                mov_id = str(line.get("movement_id") or str(uuid.uuid5(uuid.NAMESPACE_OID, mov_idem_key)))

                self._insert_stock_movement_idempotent(
                    conn=conn,
                    company_id=actor.company_id,
                    branch_id=branch_id,
                    warehouse_id=warehouse_id,
                    product_id=prod_id,
                    movement_id=mov_id,
                    movement_type="SALE_RETURN_IN" if invoice_type == "RETURN" else "SALE_OUT",
                    reference_type="SALE_INVOICE",
                    reference_id=entity_id,
                    quantity_delta_scaled=delta_scaled,
                    unit_cost_minor=_as_int(line.get("unit_cost_minor"), 0) or 0,
                    source_device_id=actor.device_id,
                    created_by_user_id=actor.user_id,
                    idempotency_key=mov_idem_key,
                    client_created_at_ms=client_created_at_ms,
                    server_now_ms=server_now_ms,
                )

        return {
            "operation_id": operation_id,
            "idempotency_key": idempotency_key,
            "entity_type": "sale",
            "entity_id": entity_id,
            "status": "ACKED",
            "applied_sync_version": 1,
            "payment_status": payment_status,
            "remaining_amount_minor": remaining_amount_minor,
            "client_created_at_ms": client_created_at_ms,
            "server_received_at_ms": server_now_ms,
        }
    def _insert_stock_movement_idempotent(
        self,
        *,
        conn: Any,
        company_id: str,
        branch_id: str,
        warehouse_id: str,
        product_id: str,
        movement_id: str,
        movement_type: str,
        reference_type: str,
        reference_id: str,
        quantity_delta_scaled: int,
        unit_cost_minor: int,
        source_device_id: str,
        created_by_user_id: str,
        idempotency_key: str,
        client_created_at_ms: int,
        server_now_ms: int,
    ) -> bool:
        """Record a stock movement and move the balance, atomically.

        Two changes from the original:

        * The movement is claimed with `ON CONFLICT DO NOTHING` and the balance
          only moves when this call actually inserted it, so two devices
          replaying the same movement cannot double-count it.
        * The balance is incremented in SQL (`on_hand_scaled = on_hand_scaled +
          delta`) instead of read-modify-write, which lost updates whenever two
          sales of the same product committed at the same moment.
        """
        cur = conn.execute(
            """
            INSERT INTO central_stock_movements (
                id, company_id, branch_id, warehouse_id, product_id,
                movement_type, reference_type, reference_id,
                quantity_delta_scaled, unit_cost_minor, source_device_id,
                created_by_user_id, idempotency_key, client_created_at_ms, server_received_at_ms
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT DO NOTHING
            """,
            (
                movement_id,
                company_id,
                branch_id,
                warehouse_id,
                product_id,
                movement_type,
                reference_type,
                reference_id,
                quantity_delta_scaled,
                unit_cost_minor,
                source_device_id,
                created_by_user_id,
                idempotency_key,
                client_created_at_ms,
                server_now_ms,
            ),
        )
        if cur.rowcount == 0:
            return False

        conn.execute(
            """
            INSERT INTO central_inventory_balances (
                company_id, branch_id, warehouse_id, product_id,
                on_hand_scaled, reserved_scaled, in_transit_scaled, updated_at_ms
            ) VALUES (?, ?, ?, ?, ?, 0, 0, ?)
            ON CONFLICT (company_id, warehouse_id, product_id) DO UPDATE SET
                on_hand_scaled = central_inventory_balances.on_hand_scaled + excluded.on_hand_scaled,
                updated_at_ms = excluded.updated_at_ms
            """,
            (
                company_id,
                branch_id,
                warehouse_id,
                product_id,
                quantity_delta_scaled,
                server_now_ms,
            ),
        )
        return True
    def _apply_stock_movement_operation(
        self,
        *,
        conn: Any,
        actor: AuthenticatedActor,
        operation_id: str,
        idempotency_key: str,
        branch_id: str,
        entity_id: str,
        client_created_at_ms: int,
        server_now_ms: int,
        payload: Dict[str, Any],
    ) -> Dict[str, Any]:
        warehouse_id = str(payload.get("warehouse_id", "") or "").strip()
        product_id = str(payload.get("product_id", "") or "").strip()
        movement_type = str(payload.get("movement_type", "ADJUSTMENT") or "ADJUSTMENT").strip()
        reference_type = str(payload.get("reference_type", "MANUAL") or "MANUAL").strip()
        reference_id = str(payload.get("reference_id", entity_id) or entity_id).strip()
        quantity_delta_scaled = _as_int(payload.get("quantity_delta_scaled"), None)
        unit_cost_minor = _as_int(payload.get("unit_cost_minor"), 0) or 0

        if not warehouse_id or not product_id or quantity_delta_scaled is None or quantity_delta_scaled == 0:
            return _reject(
                operation_id, idempotency_key, server_now_ms,
                "ERR_INVALID_STOCK_MOVEMENT",
                "Stock movement requires warehouse_id, product_id, and non-zero integer quantity_delta_scaled.",
                "stock_movement", entity_id,
            )

        wh_row = conn.execute(
            "SELECT id, branch_id FROM central_warehouses WHERE company_id = ? AND id = ?",
            (actor.company_id, warehouse_id),
        ).fetchone()
        if wh_row is None:
            conn.execute(
                """
                INSERT INTO central_warehouses (
                    id, company_id, branch_id, code, name_ar, is_active,
                    created_at_ms, updated_at_ms
                ) VALUES (?, ?, ?, ?, ?, 1, ?, ?)
                ON CONFLICT DO NOTHING
                """,
                (
                    warehouse_id,
                    actor.company_id,
                    branch_id,
                    f"WH-{warehouse_id[-8:]}"[:40],
                    "المخزن الرئيسي",
                    server_now_ms,
                    server_now_ms,
                ),
            )
        elif str(wh_row["branch_id"]) != branch_id:
            return _reject(
                operation_id, idempotency_key, server_now_ms,
                "ERR_INVALID_WAREHOUSE",
                "Warehouse does not belong to the specified branch.",
                "stock_movement", entity_id,
            )

        prod_row = conn.execute(
            "SELECT id FROM central_products WHERE company_id = ? AND id = ?",
            (actor.company_id, product_id),
        ).fetchone()
        if prod_row is None:
            return _retryable(
                operation_id, idempotency_key, server_now_ms,
                "ERR_PRODUCT_NOT_YET_SYNCED",
                f"Product '{product_id}' has not been synchronized yet.",
                product_id, "stock_movement", entity_id,
            )

        self._insert_stock_movement_idempotent(
            conn=conn,
            company_id=actor.company_id,
            branch_id=branch_id,
            warehouse_id=warehouse_id,
            product_id=product_id,
            movement_id=entity_id,
            movement_type=movement_type,
            reference_type=reference_type,
            reference_id=reference_id,
            quantity_delta_scaled=quantity_delta_scaled,
            unit_cost_minor=unit_cost_minor,
            source_device_id=actor.device_id,
            created_by_user_id=actor.user_id,
            idempotency_key=idempotency_key,
            client_created_at_ms=client_created_at_ms,
            server_now_ms=server_now_ms,
        )
        return {
            "operation_id": operation_id,
            "idempotency_key": idempotency_key,
            "entity_type": "stock_movement",
            "entity_id": entity_id,
            "status": "ACKED",
            "applied_sync_version": 1,
            "client_created_at_ms": client_created_at_ms,
            "server_received_at_ms": server_now_ms,
        }
    def _apply_purchase_operation(
        self,
        *,
        conn: Any,
        actor: AuthenticatedActor,
        operation_id: str,
        idempotency_key: str,
        branch_id: str,
        entity_id: str,
        operation_type: str,
        client_created_at_ms: int,
        server_now_ms: int,
        payload: Dict[str, Any],
    ) -> Dict[str, Any]:
        warehouse_id = str(payload.get("warehouse_id", "")).strip()
        supplier_id = str(payload.get("supplier_id", "")).strip()
        invoice_number = str(payload.get("invoice_number", "")).strip()[:60]
        invoice_type = "RETURN" if operation_type == "PURCHASE_RETURN" else "PURCHASE"
        original_invoice_id = payload.get("original_invoice_id")
        net_total_minor = int(payload.get("net_total_minor", 0))
        lines = payload.get("lines") or []

        if not warehouse_id or not supplier_id or not invoice_number or not lines:
            return {
                "operation_id": operation_id,
                "idempotency_key": idempotency_key,
                "status": "REJECTED_VALIDATION",
                "error_code": "ERR_INVALID_PURCHASE_PAYLOAD",
                "message": "Purchase operation requires warehouse_id, supplier_id, invoice_number, and lines.",
                "server_received_at_ms": server_now_ms,
            }

        for line in lines:
            prod_id = str(line.get("product_id", "")).strip()
            prod_row = conn.execute(
                "SELECT id FROM central_products WHERE company_id = ? AND id = ?",
                (actor.company_id, prod_id),
            ).fetchone()
            if prod_row is None:
                return {
                    "operation_id": operation_id,
                    "idempotency_key": idempotency_key,
                    "entity_type": "purchase",
                    "entity_id": entity_id,
                    "status": "DEPENDENCY_MISSING_RETRYABLE",
                    "error_code": "ERR_PRODUCT_NOT_YET_SYNCED",
                    "missing_dependency_id": prod_id,
                    "message": f"Product '{prod_id}' referenced by purchase has not been synchronized yet.",
                    "server_received_at_ms": server_now_ms,
                }

        # Purchases share the company's invoice-number space with sales, so the
        # same number cannot be filed twice under two document types either.
        if _invoice_number_taken(conn, actor.company_id, invoice_number, entity_id):
            return _conflict(
                operation_id, idempotency_key, server_now_ms,
                "ERR_DUPLICATE_INVOICE_NUMBER",
                f"Invoice number '{invoice_number}' is already used by another document.",
                "purchase", entity_id,
            )

        existing = conn.execute(
            "SELECT id FROM central_purchases WHERE company_id = ? AND id = ?",
            (actor.company_id, entity_id),
        ).fetchone()
        if existing is None:
            conn.execute(
                """
                INSERT INTO central_purchases (
                    id, company_id, branch_id, warehouse_id, supplier_id,
                    invoice_number, invoice_type, status, original_invoice_id,
                    net_total_minor, source_device_id, created_by_user_id,
                    idempotency_key, lines_json, client_created_at_ms, server_received_at_ms
                ) VALUES (?, ?, ?, ?, ?, ?, ?, 'RECEIVED', ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    entity_id,
                    actor.company_id,
                    branch_id,
                    warehouse_id,
                    supplier_id,
                    invoice_number,
                    invoice_type,
                    original_invoice_id,
                    net_total_minor,
                    actor.device_id,
                    actor.user_id,
                    idempotency_key,
                    json.dumps(lines, sort_keys=True),
                    client_created_at_ms,
                    server_now_ms,
                ),
            )
            for idx, line in enumerate(lines):
                prod_id = str(line["product_id"])
                qty_scaled = int(line.get("base_quantity_scaled", line.get("quantity_scaled", 0)))
                delta_scaled = -qty_scaled if invoice_type == "RETURN" else qty_scaled
                mov_idem_key = f"{idempotency_key}:purch_line:{idx}"
                mov_id = str(uuid.uuid5(uuid.NAMESPACE_OID, mov_idem_key))
                self._insert_stock_movement_idempotent(
                    conn=conn,
                    company_id=actor.company_id,
                    branch_id=branch_id,
                    warehouse_id=warehouse_id,
                    product_id=prod_id,
                    movement_id=mov_id,
                    movement_type="PURCHASE_RETURN_OUT" if invoice_type == "RETURN" else "PURCHASE_RECEIPT_IN",
                    reference_type="PURCHASE_INVOICE",
                    reference_id=entity_id,
                    quantity_delta_scaled=delta_scaled,
                    unit_cost_minor=int(line.get("unit_cost_minor", 0)),
                    source_device_id=actor.device_id,
                    created_by_user_id=actor.user_id,
                    idempotency_key=mov_idem_key,
                    client_created_at_ms=client_created_at_ms,
                    server_now_ms=server_now_ms,
                )

        return {
            "operation_id": operation_id,
            "idempotency_key": idempotency_key,
            "entity_type": "purchase",
            "entity_id": entity_id,
            "status": "ACKED",
            "applied_sync_version": 1,
            "client_created_at_ms": client_created_at_ms,
            "server_received_at_ms": server_now_ms,
        }

    def _apply_transfer_operation(
        self,
        *,
        conn: Any,
        actor: AuthenticatedActor,
        operation_id: str,
        idempotency_key: str,
        branch_id: str,
        entity_id: str,
        operation_type: str,
        client_created_at_ms: int,
        server_now_ms: int,
        payload: Dict[str, Any],
    ) -> Dict[str, Any]:
        source_branch_id = str(payload.get("source_branch_id", branch_id)).strip()
        source_warehouse_id = str(payload.get("source_warehouse_id", "")).strip()
        destination_branch_id = str(payload.get("destination_branch_id", "")).strip()
        destination_warehouse_id = str(payload.get("destination_warehouse_id", "")).strip()
        transfer_number = str(payload.get("transfer_number", "")).strip()
        lines = payload.get("lines") or []

        if operation_type == "TRANSFER_DISPATCH":
            if not actor.can_access_branch(source_branch_id):
                return _reject(
                    operation_id, idempotency_key, server_now_ms,
                    "ERR_BRANCH_FORBIDDEN",
                    f"Actor is not authorized to dispatch stock from branch '{source_branch_id}'.",
                    "transfer", entity_id,
                )
            if not source_warehouse_id or not destination_warehouse_id or not lines:
                return {
                    "operation_id": operation_id,
                    "idempotency_key": idempotency_key,
                    "status": "REJECTED_VALIDATION",
                    "error_code": "ERR_INVALID_TRANSFER_PAYLOAD",
                    "message": "Transfer dispatch requires source_warehouse_id, destination_warehouse_id, and lines.",
                    "server_received_at_ms": server_now_ms,
                }
            existing = conn.execute(
                "SELECT id FROM central_transfers WHERE company_id = ? AND id = ?",
                (actor.company_id, entity_id),
            ).fetchone()
            if existing is None:
                conn.execute(
                    """
                    INSERT INTO central_transfers (
                        id, company_id, source_branch_id, source_warehouse_id,
                        destination_branch_id, destination_warehouse_id,
                        transfer_number, status, dispatch_idempotency_key,
                        source_device_id, lines_json, client_dispatched_at_ms, server_updated_at_ms
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, 'DISPATCHED', ?, ?, ?, ?, ?)
                    """,
                    (
                        entity_id,
                        actor.company_id,
                        source_branch_id,
                        source_warehouse_id,
                        destination_branch_id,
                        destination_warehouse_id,
                        transfer_number,
                        idempotency_key,
                        actor.device_id,
                        json.dumps(lines, sort_keys=True),
                        client_created_at_ms,
                        server_now_ms,
                    ),
                )
                for idx, line in enumerate(lines):
                    prod_id = str(line["product_id"])
                    qty_scaled = int(line.get("base_quantity_scaled", line.get("quantity_scaled", 0)))
                    mov_idem_key = f"{idempotency_key}:dispatch:{idx}"
                    mov_id = str(uuid.uuid5(uuid.NAMESPACE_OID, mov_idem_key))
                    self._insert_stock_movement_idempotent(
                        conn=conn,
                        company_id=actor.company_id,
                        branch_id=source_branch_id,
                        warehouse_id=source_warehouse_id,
                        product_id=prod_id,
                        movement_id=mov_id,
                        movement_type="TRANSFER_OUT",
                        reference_type="STOCK_TRANSFER",
                        reference_id=entity_id,
                        quantity_delta_scaled=-qty_scaled,
                        unit_cost_minor=int(line.get("unit_cost_minor", 0)),
                        source_device_id=actor.device_id,
                        created_by_user_id=actor.user_id,
                        idempotency_key=mov_idem_key,
                        client_created_at_ms=client_created_at_ms,
                        server_now_ms=server_now_ms,
                    )
            return {
                "operation_id": operation_id,
                "idempotency_key": idempotency_key,
                "entity_type": "transfer",
                "entity_id": entity_id,
                "status": "ACKED",
                "applied_sync_version": 1,
                "client_created_at_ms": client_created_at_ms,
                "server_received_at_ms": server_now_ms,
            }

        # TRANSFER_RECEIVE: requires existing DISPATCHED transfer (causal dependency!)
        transfer_row = conn.execute(
            "SELECT * FROM central_transfers WHERE company_id = ? AND id = ?",
            (actor.company_id, entity_id),
        ).fetchone()
        if transfer_row is None:
            return {
                "operation_id": operation_id,
                "idempotency_key": idempotency_key,
                "entity_type": "transfer",
                "entity_id": entity_id,
                "status": "DEPENDENCY_MISSING_RETRYABLE",
                "error_code": "ERR_TRANSFER_DISPATCH_NOT_YET_SYNCED",
                "missing_dependency_id": entity_id,
                "message": f"Transfer '{entity_id}' has not been dispatched to central server yet.",
                "server_received_at_ms": server_now_ms,
            }

        if str(transfer_row["status"]) != "RECEIVED":
            claim = conn.execute(
                """
                UPDATE central_transfers
                SET status = 'RECEIVED',
                    receive_idempotency_key = ?,
                    received_by_device_id = ?,
                    client_received_at_ms = ?,
                    server_updated_at_ms = ?
                WHERE company_id = ? AND id = ? AND status = 'DISPATCHED'
                """,
                (
                    idempotency_key,
                    actor.device_id,
                    client_created_at_ms,
                    server_now_ms,
                    actor.company_id,
                    entity_id,
                ),
            )
            if claim.rowcount == 0:
                # Another device received it between the read and the update;
                # its movements are the ones that count.
                return {
                    "operation_id": operation_id,
                    "idempotency_key": idempotency_key,
                    "entity_type": "transfer",
                    "entity_id": entity_id,
                    "status": "ACKED",
                    "applied_sync_version": 2,
                    "client_created_at_ms": client_created_at_ms,
                    "server_received_at_ms": server_now_ms,
                }
            stored_lines = json.loads(str(transfer_row["lines_json"]))
            dest_branch_id = str(transfer_row["destination_branch_id"])
            dest_wh_id = str(transfer_row["destination_warehouse_id"])
            for idx, line in enumerate(stored_lines):
                prod_id = str(line["product_id"])
                qty_scaled = int(line.get("base_quantity_scaled", line.get("quantity_scaled", 0)))
                mov_idem_key = f"{idempotency_key}:receive:{idx}"
                mov_id = str(uuid.uuid5(uuid.NAMESPACE_OID, mov_idem_key))
                self._insert_stock_movement_idempotent(
                    conn=conn,
                    company_id=actor.company_id,
                    branch_id=dest_branch_id,
                    warehouse_id=dest_wh_id,
                    product_id=prod_id,
                    movement_id=mov_id,
                    movement_type="TRANSFER_IN",
                    reference_type="STOCK_TRANSFER",
                    reference_id=entity_id,
                    quantity_delta_scaled=qty_scaled,
                    unit_cost_minor=int(line.get("unit_cost_minor", 0)),
                    source_device_id=actor.device_id,
                    created_by_user_id=actor.user_id,
                    idempotency_key=mov_idem_key,
                    client_created_at_ms=client_created_at_ms,
                    server_now_ms=server_now_ms,
                )

        return {
            "operation_id": operation_id,
            "idempotency_key": idempotency_key,
            "entity_type": "transfer",
            "entity_id": entity_id,
            "status": "ACKED",
            "applied_sync_version": 2,
            "client_created_at_ms": client_created_at_ms,
            "server_received_at_ms": server_now_ms,
        }

    def pull_sync_changes(
        self,
        *,
        actor: AuthenticatedActor,
        since_sequence: int = 0,
        branch_id: Optional[str] = None,
        limit: int = 200,
    ) -> Dict[str, Any]:
        """Returns authoritative events since cursor_sequence scoped strictly to actor.company_id."""
        if branch_id and not actor.can_access_branch(branch_id):
            raise SecurityError(
                403,
                "ERR_BRANCH_FORBIDDEN",
                f"Actor is not authorized to pull synchronization changes for branch '{branch_id}'.",
            )

        limit = max(1, min(int(limit or 200), 500))

        with self.db.transaction() as conn:
            rows = conn.execute(
                """
                SELECT server_sequence, operation_id, idempotency_key, company_id,
                       branch_id, source_device_id, actor_user_id, entity_type,
                       entity_id, operation_type, base_sync_version, applied_sync_version,
                       status, payload_json, client_created_at_ms, server_received_at_ms
                FROM central_sync_operations_log
                WHERE company_id = ?
                  AND server_sequence > ?
                  AND status = 'ACKED'
                ORDER BY server_sequence ASC
                LIMIT ?
                """,
                (actor.company_id, since_sequence, limit),
            ).fetchall()

            events: List[Dict[str, Any]] = []
            next_cursor = since_sequence
            for r in rows:
                seq = int(r["server_sequence"])
                if seq > next_cursor:
                    next_cursor = seq
                ev_branch = str(r["branch_id"])
                op_type = str(r["operation_type"])
                # Master catalog changes (products/prices) apply company-wide;
                # branch-scoped operations are included if actor can access that branch or if it's an inter-branch transfer targeting their branch.
                payload_obj = json.loads(str(r["payload_json"]))
                is_company_wide = op_type in (
                    "PRODUCT_UPSERT",
                    "PRICE_UPDATE",
                    "CUSTOMER_UPSERT",
                    "EMPLOYEE_UPSERT",
                )
                is_transfer_for_branch = (
                    op_type in ("TRANSFER_DISPATCH", "TRANSFER_RECEIVE")
                    and (
                        branch_id is None
                        or payload_obj.get("destination_branch_id") == branch_id
                        or payload_obj.get("source_branch_id") == branch_id
                    )
                )
                if not is_company_wide and not is_transfer_for_branch:
                    if branch_id is not None and ev_branch != branch_id:
                        continue
                    if not actor.can_access_branch(ev_branch):
                        continue

                events.append(
                    {
                        "server_sequence": seq,
                        "operation_id": str(r["operation_id"]),
                        "idempotency_key": str(r["idempotency_key"]),
                        "company_id": str(r["company_id"]),
                        "branch_id": ev_branch,
                        "source_device_id": str(r["source_device_id"]),
                        "actor_user_id": str(r["actor_user_id"]),
                        "entity_type": str(r["entity_type"]),
                        "entity_id": str(r["entity_id"]),
                        "operation_type": op_type,
                        "applied_sync_version": int(r["applied_sync_version"]),
                        "payload": payload_obj,
                        "client_created_at_ms": int(r["client_created_at_ms"]),
                        "server_received_at_ms": int(r["server_received_at_ms"]),
                    }
                )

            conflict_rows = conn.execute(
                """
                SELECT * FROM central_sync_conflicts
                WHERE company_id = ? AND status = 'OPEN'
                ORDER BY detected_at_ms DESC
                """,
                (actor.company_id,),
            ).fetchall()
            open_conflicts = [
                {
                    "id": str(c["id"]),
                    "company_id": str(c["company_id"]),
                    "branch_id": str(c["branch_id"]),
                    "source_device_id": str(c["source_device_id"]),
                    "operation_id": str(c["operation_id"]),
                    "entity_type": str(c["entity_type"]),
                    "entity_id": str(c["entity_id"]),
                    "conflict_code": str(c["conflict_code"]),
                    "base_sync_version": int(c["base_sync_version"]),
                    "server_sync_version": int(c["server_sync_version"]),
                    "client_payload": json.loads(str(c["client_payload_json"])),
                    "server_payload": json.loads(str(c["server_payload_json"])),
                    "status": str(c["status"]),
                    "client_created_at_ms": int(c["client_created_at_ms"]),
                    "detected_at_ms": int(c["detected_at_ms"]),
                }
                for c in conflict_rows
            ]

            return {
                "company_id": actor.company_id,
                "since_sequence": since_sequence,
                "next_cursor_sequence": next_cursor,
                "events": events,
                "open_conflicts": open_conflicts,
                "server_time_ms": self._now_ms(),
            }

    def resolve_conflict(
        self,
        *,
        actor: AuthenticatedActor,
        conflict_id: str,
        resolution_strategy: str,
        merged_payload: Optional[Dict[str, Any]] = None,
        notes: str = "",
    ) -> Dict[str, Any]:
        """Resolves an open synchronization conflict with full audit logging."""
        if not (actor.is_owner or actor.has_permission("sync.manage") or actor.has_permission("catalog.manage")):
            raise SecurityError(
                403,
                "ERR_FORBIDDEN",
                "Actor lacks permission to resolve synchronization conflicts.",
            )

        if resolution_strategy not in ("ACCEPT_SERVER", "APPLY_CLIENT_OVERRIDE", "MERGED_VALUES"):
            raise SecurityError(
                400,
                "ERR_INVALID_RESOLUTION_STRATEGY",
                "Resolution strategy must be ACCEPT_SERVER, APPLY_CLIENT_OVERRIDE, or MERGED_VALUES.",
            )

        now_ms = self._now_ms()
        with self.db.transaction() as conn:
            conflict = conn.execute(
                "SELECT * FROM central_sync_conflicts WHERE id = ?",
                (conflict_id,),
            ).fetchone()
            if conflict is None:
                raise SecurityError(404, "ERR_NOT_FOUND", "Conflict record not found.")
            if str(conflict["company_id"]) != actor.company_id:
                raise SecurityError(
                    403,
                    "ERR_TENANT_ISOLATION_VIOLATION",
                    "Cannot resolve a conflict belonging to another company.",
                )
            if str(conflict["status"]) != "OPEN":
                return {
                    "conflict_id": conflict_id,
                    "status": str(conflict["status"]),
                    "resolution_strategy": str(conflict["resolution_strategy"]),
                }

            entity_type = str(conflict["entity_type"])
            entity_id = str(conflict["entity_id"])
            branch_id = str(conflict["branch_id"])

            # Completed sales are immutable; only ACCEPT_SERVER is allowed for IMMUTABLE_COMPLETED_SALE_CONFLICT
            if str(conflict["conflict_code"]) == "IMMUTABLE_COMPLETED_SALE_CONFLICT" and resolution_strategy != "ACCEPT_SERVER":
                raise SecurityError(
                    400,
                    "ERR_IMMUTABLE_SALE",
                    "Completed sales cannot be overwritten; only ACCEPT_SERVER is permitted.",
                )

            applied_version = int(conflict["server_sync_version"])
            if entity_type == "product" and resolution_strategy in ("APPLY_CLIENT_OVERRIDE", "MERGED_VALUES"):
                chosen_payload = (
                    merged_payload
                    if resolution_strategy == "MERGED_VALUES" and merged_payload
                    else json.loads(str(conflict["client_payload_json"]))
                )
                prod = conn.execute(
                    "SELECT sync_version FROM central_products WHERE company_id = ? AND id = ?",
                    (actor.company_id, entity_id),
                ).fetchone()
                current_ver = int(prod["sync_version"]) if prod else applied_version
                applied_version = current_ver + 1
                conn.execute(
                    """
                    UPDATE central_products
                    SET sku = ?, name_ar = ?, sale_price_minor = ?, cost_price_minor = ?,
                        sync_version = ?, last_modified_by_device_id = ?,
                        last_modified_by_user_id = ?, server_updated_at_ms = ?
                    WHERE company_id = ? AND id = ?
                    """,
                    (
                        str(chosen_payload["sku"]),
                        str(chosen_payload["name_ar"]),
                        int(chosen_payload["sale_price_minor"]),
                        int(chosen_payload.get("cost_price_minor", 0)),
                        applied_version,
                        actor.device_id,
                        actor.user_id,
                        now_ms,
                        actor.company_id,
                        entity_id,
                    ),
                )
                # Append resolution event to central_sync_operations_log so all branches pull the resolved product
                res_op_id = str(uuid.uuid4())
                conn.execute(
                    """
                    INSERT INTO central_sync_operations_log (
                        operation_id, idempotency_key, company_id, branch_id,
                        source_device_id, actor_user_id, entity_type, entity_id,
                        operation_type, base_sync_version, applied_sync_version,
                        status, payload_json, result_json, client_created_at_ms, server_received_at_ms
                    ) VALUES (?, ?, ?, ?, ?, ?, 'product', ?, 'PRODUCT_UPSERT', ?, ?, 'ACKED', ?, ?, ?, ?)
                    """,
                    (
                        res_op_id,
                        f"conflict-resolve:{conflict_id}",
                        actor.company_id,
                        branch_id,
                        actor.device_id,
                        actor.user_id,
                        entity_id,
                        current_ver,
                        applied_version,
                        json.dumps(chosen_payload, sort_keys=True),
                        json.dumps({"status": "ACKED", "resolved_conflict_id": conflict_id}),
                        now_ms,
                        now_ms,
                    ),
                )

            conn.execute(
                """
                UPDATE central_sync_conflicts
                SET status = 'RESOLVED',
                    resolution_strategy = ?,
                    resolved_by_user_id = ?,
                    resolution_notes = ?,
                    resolved_at_ms = ?
                WHERE company_id = ? AND id = ?
                """,
                (
                    resolution_strategy,
                    actor.user_id,
                    notes,
                    now_ms,
                    actor.company_id,
                    conflict_id,
                ),
            )
            conn.execute(
                """
                INSERT INTO central_audit_logs (
                    id, company_id, branch_id, device_id, actor_user_id,
                    action_key, entity_type, entity_id, details_json, created_at_ms
                ) VALUES (?, ?, ?, ?, ?, 'SYNC_CONFLICT_RESOLVED', ?, ?, ?, ?)
                """,
                (
                    str(uuid.uuid4()),
                    actor.company_id,
                    branch_id,
                    actor.device_id,
                    actor.user_id,
                    entity_type,
                    entity_id,
                    json.dumps(
                        {
                            "conflict_id": conflict_id,
                            "strategy": resolution_strategy,
                            "applied_sync_version": applied_version,
                            "notes": notes,
                        }
                    ),
                    now_ms,
                ),
            )

        return {
            "conflict_id": conflict_id,
            "status": "RESOLVED",
            "resolution_strategy": resolution_strategy,
            "applied_sync_version": applied_version,
            "resolved_at_ms": now_ms,
        }

    def get_sync_diagnostics(self, *, actor: AuthenticatedActor) -> Dict[str, Any]:
        """Returns operational diagnostics for the authenticated actor's company."""
        with self.db.transaction() as conn:
            devices = conn.execute(
                """
                SELECT device_id, branch_id, device_name, platform, app_version,
                       status, last_seen_at_ms, last_sync_sequence, invoice_prefix
                FROM central_devices
                WHERE company_id = ?
                ORDER BY updated_at_ms DESC
                """,
                (actor.company_id,),
            ).fetchall()

            seq_row = conn.execute(
                "SELECT COALESCE(MAX(server_sequence), 0) AS watermark, COUNT(*) AS total_ops FROM central_sync_operations_log WHERE company_id = ?",
                (actor.company_id,),
            ).fetchone()

            open_conflicts_row = conn.execute(
                "SELECT COUNT(*) AS cnt FROM central_sync_conflicts WHERE company_id = ? AND status = 'OPEN'",
                (actor.company_id,),
            ).fetchone()

            return {
                "company_id": actor.company_id,
                "server_watermark_sequence": int(seq_row["watermark"]) if seq_row else 0,
                "total_operations_logged": int(seq_row["total_ops"]) if seq_row else 0,
                "open_conflicts_count": int(open_conflicts_row["cnt"]) if open_conflicts_row else 0,
                "registered_devices": [dict(d) for d in devices],
                "server_time_ms": self._now_ms(),
            }

    def _apply_customer_operation(
        self,
        *,
        conn: Any,
        actor: AuthenticatedActor,
        operation_id: str,
        idempotency_key: str,
        branch_id: str,
        entity_id: str,
        base_sync_version: int,
        client_created_at_ms: int,
        server_now_ms: int,
        payload: Dict[str, Any],
    ) -> Dict[str, Any]:
        code = str(payload.get("code", "")).strip()
        name_ar = str(payload.get("name_ar", "")).strip()
        credit_limit_minor = int(payload.get("credit_limit_minor", 0))
        if not code or not name_ar or credit_limit_minor < 0:
            return {
                "operation_id": operation_id,
                "idempotency_key": idempotency_key,
                "status": "REJECTED_VALIDATION",
                "error_code": "ERR_INVALID_CUSTOMER_PAYLOAD",
                "message": "Customer requires non-empty code, name_ar, and non-negative credit_limit_minor.",
                "server_received_at_ms": server_now_ms,
            }

        existing = conn.execute(
            "SELECT * FROM central_customers WHERE company_id = ? AND id = ?",
            (actor.company_id, entity_id),
        ).fetchone()
        if existing is None:
            new_version = 1
            conn.execute(
                """
                INSERT INTO central_customers (
                    id, company_id, branch_id, code, name_ar, name_en, phone,
                    email, address, tax_number, credit_limit_minor, current_balance_minor,
                    notes, is_active, sync_version, last_modified_by_device_id,
                    last_modified_by_user_id, client_updated_at_ms, server_updated_at_ms
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    entity_id,
                    actor.company_id,
                    branch_id,
                    code,
                    name_ar,
                    payload.get("name_en"),
                    payload.get("phone"),
                    payload.get("email"),
                    payload.get("address"),
                    payload.get("tax_number"),
                    credit_limit_minor,
                    # A new customer starts at zero. The balance is a ledger
                    # total the server owns; accepting the client's number
                    # would let a device create receivables out of nothing.
                    0,
                    payload.get("notes"),
                    int(payload.get("is_active", 1)),
                    new_version,
                    actor.device_id,
                    actor.user_id,
                    client_created_at_ms,
                    server_now_ms,
                ),
            )
            return {
                "operation_id": operation_id,
                "idempotency_key": idempotency_key,
                "entity_type": "customer",
                "entity_id": entity_id,
                "status": "ACKED",
                "applied_sync_version": new_version,
                "client_created_at_ms": client_created_at_ms,
                "server_received_at_ms": server_now_ms,
            }

        new_version = int(existing["sync_version"]) + 1
        conn.execute(
            """
            UPDATE central_customers
            SET code = ?, name_ar = ?, name_en = ?, phone = ?, email = ?,
                address = ?, tax_number = ?, credit_limit_minor = ?, notes = ?,
                is_active = ?, sync_version = ?, last_modified_by_device_id = ?,
                last_modified_by_user_id = ?, client_updated_at_ms = ?, server_updated_at_ms = ?
            WHERE company_id = ? AND id = ?
            """,
            (
                code,
                name_ar,
                payload.get("name_en"),
                payload.get("phone"),
                payload.get("email"),
                payload.get("address"),
                payload.get("tax_number"),
                credit_limit_minor,
                payload.get("notes"),
                int(payload.get("is_active", 1)),
                new_version,
                actor.device_id,
                actor.user_id,
                client_created_at_ms,
                server_now_ms,
                actor.company_id,
                entity_id,
            ),
        )
        return {
            "operation_id": operation_id,
            "idempotency_key": idempotency_key,
            "entity_type": "customer",
            "entity_id": entity_id,
            "status": "ACKED",
            "applied_sync_version": new_version,
            "client_created_at_ms": client_created_at_ms,
            "server_received_at_ms": server_now_ms,
        }

    def _apply_customer_receipt_operation(
        self,
        *,
        conn: Any,
        actor: AuthenticatedActor,
        operation_id: str,
        idempotency_key: str,
        branch_id: str,
        entity_id: str,
        client_created_at_ms: int,
        server_now_ms: int,
        payload: Dict[str, Any],
    ) -> Dict[str, Any]:
        customer_id = str(payload.get("customer_id", "")).strip()
        receipt_number = str(payload.get("receipt_number", "")).strip()
        amount_minor = int(payload.get("amount_minor", 0))
        if not customer_id or not receipt_number or amount_minor <= 0:
            return {
                "operation_id": operation_id,
                "idempotency_key": idempotency_key,
                "status": "REJECTED_VALIDATION",
                "error_code": "ERR_INVALID_CUSTOMER_RECEIPT",
                "message": "Customer receipt requires customer_id, receipt_number, and positive amount_minor.",
                "server_received_at_ms": server_now_ms,
            }

        cust = conn.execute(
            "SELECT id, current_balance_minor FROM central_customers WHERE company_id = ? AND id = ?",
            (actor.company_id, customer_id),
        ).fetchone()
        if cust is None:
            return {
                "operation_id": operation_id,
                "idempotency_key": idempotency_key,
                "entity_type": "customer_receipt",
                "entity_id": entity_id,
                "status": "DEPENDENCY_MISSING_RETRYABLE",
                "error_code": "ERR_CUSTOMER_NOT_YET_SYNCED",
                "missing_dependency_id": customer_id,
                "message": f"Customer '{customer_id}' not yet synced.",
                "server_received_at_ms": server_now_ms,
            }

        existing = conn.execute(
            "SELECT id FROM central_customer_receipts WHERE company_id = ? AND (id = ? OR idempotency_key = ?)",
            (actor.company_id, entity_id, idempotency_key),
        ).fetchone()
        if existing is None:
            conn.execute(
                "UPDATE central_customers SET current_balance_minor = current_balance_minor - ?, "
                "server_updated_at_ms = ? WHERE company_id = ? AND id = ?",
                (amount_minor, server_now_ms, actor.company_id, customer_id),
            )
            bal_row = conn.execute(
                "SELECT current_balance_minor FROM central_customers WHERE company_id = ? AND id = ?",
                (actor.company_id, customer_id),
            ).fetchone()
            new_bal = max(0, int(bal_row["current_balance_minor"])) if bal_row else 0
            conn.execute(
                """
                INSERT INTO central_customer_receipts (
                    id, company_id, branch_id, customer_id, receipt_number,
                    receipt_date, amount_minor, payment_method, reference_number,
                    notes, cash_shift_id, cash_movement_id, source_device_id,
                    created_by_user_id, idempotency_key, client_created_at_ms, server_received_at_ms
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    entity_id,
                    actor.company_id,
                    branch_id,
                    customer_id,
                    receipt_number,
                    int(payload.get("receipt_date", client_created_at_ms)),
                    amount_minor,
                    str(payload.get("payment_method", "CASH")),
                    payload.get("reference_number"),
                    payload.get("notes"),
                    payload.get("cash_shift_id"),
                    payload.get("cash_movement_id"),
                    actor.device_id,
                    actor.user_id,
                    idempotency_key,
                    client_created_at_ms,
                    server_now_ms,
                ),
            )
            conn.execute(
                """
                INSERT INTO central_customer_ledger_entries (
                    id, company_id, branch_id, customer_id, entry_type,
                    reference_type, reference_id, debit_minor, credit_minor,
                    balance_after_minor, notes, created_by_user_id,
                    client_created_at_ms, server_received_at_ms
                ) VALUES (?, ?, ?, ?, 'RECEIPT', 'CUSTOMER_RECEIPT', ?, 0, ?, ?, ?, ?, ?, ?)
                """,
                (
                    str(uuid.uuid5(uuid.NAMESPACE_OID, f"{idempotency_key}:ledger")),
                    actor.company_id,
                    branch_id,
                    customer_id,
                    entity_id,
                    amount_minor,
                    new_bal,
                    f"Receipt {receipt_number}",
                    actor.user_id,
                    client_created_at_ms,
                    server_now_ms,
                ),
            )

        return {
            "operation_id": operation_id,
            "idempotency_key": idempotency_key,
            "entity_type": "customer_receipt",
            "entity_id": entity_id,
            "status": "ACKED",
            "applied_sync_version": 1,
            "client_created_at_ms": client_created_at_ms,
            "server_received_at_ms": server_now_ms,
        }

    def _apply_employee_operation(
        self,
        *,
        conn: Any,
        actor: AuthenticatedActor,
        operation_id: str,
        idempotency_key: str,
        branch_id: str,
        entity_id: str,
        base_sync_version: int,
        client_created_at_ms: int,
        server_now_ms: int,
        payload: Dict[str, Any],
    ) -> Dict[str, Any]:
        code = str(payload.get("code", "")).strip()
        full_name = str(payload.get("full_name", "")).strip()
        job_title = str(payload.get("job_title", "")).strip()
        if not code or not full_name or not job_title:
            return {
                "operation_id": operation_id,
                "idempotency_key": idempotency_key,
                "status": "REJECTED_VALIDATION",
                "error_code": "ERR_INVALID_EMPLOYEE_PAYLOAD",
                "message": "Employee requires code, full_name, and job_title.",
                "server_received_at_ms": server_now_ms,
            }

        existing = conn.execute(
            "SELECT * FROM central_employees WHERE company_id = ? AND id = ?",
            (actor.company_id, entity_id),
        ).fetchone()
        if existing is None:
            new_version = 1
            conn.execute(
                """
                INSERT INTO central_employees (
                    id, company_id, branch_id, linked_user_id, code, full_name,
                    phone, national_id, job_title, hire_date, salary_type,
                    salary_amount_minor, work_hours_per_day, current_advance_balance_minor,
                    status, notes, sync_version, last_modified_by_device_id,
                    last_modified_by_user_id, client_updated_at_ms, server_updated_at_ms
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    entity_id,
                    actor.company_id,
                    branch_id,
                    payload.get("linked_user_id"),
                    code,
                    full_name,
                    payload.get("phone"),
                    payload.get("national_id"),
                    job_title,
                    int(payload.get("hire_date", client_created_at_ms)),
                    str(payload.get("salary_type", "MONTHLY")),
                    int(payload.get("salary_amount_minor", 0)),
                    int(payload.get("work_hours_per_day", 8)),
                    # Ledger total owned by the server, same reason as the
                    # customer balance above.
                    0,
                    str(payload.get("status", "ACTIVE")),
                    payload.get("notes"),
                    new_version,
                    actor.device_id,
                    actor.user_id,
                    client_created_at_ms,
                    server_now_ms,
                ),
            )
            return {
                "operation_id": operation_id,
                "idempotency_key": idempotency_key,
                "entity_type": "employee",
                "entity_id": entity_id,
                "status": "ACKED",
                "applied_sync_version": new_version,
                "client_created_at_ms": client_created_at_ms,
                "server_received_at_ms": server_now_ms,
            }

        new_version = int(existing["sync_version"]) + 1
        conn.execute(
            """
            UPDATE central_employees
            SET code = ?, full_name = ?, phone = ?, national_id = ?,
                job_title = ?, salary_amount_minor = ?, status = ?, notes = ?,
                sync_version = ?, last_modified_by_device_id = ?,
                last_modified_by_user_id = ?, client_updated_at_ms = ?, server_updated_at_ms = ?
            WHERE company_id = ? AND id = ?
            """,
            (
                code,
                full_name,
                payload.get("phone"),
                payload.get("national_id"),
                job_title,
                int(payload.get("salary_amount_minor", 0)),
                str(payload.get("status", "ACTIVE")),
                payload.get("notes"),
                new_version,
                actor.device_id,
                actor.user_id,
                client_created_at_ms,
                server_now_ms,
                actor.company_id,
                entity_id,
            ),
        )
        return {
            "operation_id": operation_id,
            "idempotency_key": idempotency_key,
            "entity_type": "employee",
            "entity_id": entity_id,
            "status": "ACKED",
            "applied_sync_version": new_version,
            "client_created_at_ms": client_created_at_ms,
            "server_received_at_ms": server_now_ms,
        }

    def _apply_employee_attendance_operation(
        self,
        *,
        conn: Any,
        actor: AuthenticatedActor,
        operation_id: str,
        idempotency_key: str,
        branch_id: str,
        entity_id: str,
        base_sync_version: int,
        client_created_at_ms: int,
        server_now_ms: int,
        payload: Dict[str, Any],
    ) -> Dict[str, Any]:
        employee_id = str(payload.get("employee_id", "")).strip()
        attendance_date = str(payload.get("attendance_date", "")).strip()
        if not employee_id or not attendance_date:
            return {
                "operation_id": operation_id,
                "idempotency_key": idempotency_key,
                "status": "REJECTED_VALIDATION",
                "error_code": "ERR_INVALID_ATTENDANCE_PAYLOAD",
                "message": "Employee attendance requires employee_id and attendance_date.",
                "server_received_at_ms": server_now_ms,
            }

        emp = conn.execute(
            "SELECT id FROM central_employees WHERE company_id = ? AND id = ?",
            (actor.company_id, employee_id),
        ).fetchone()
        if emp is None:
            return {
                "operation_id": operation_id,
                "idempotency_key": idempotency_key,
                "entity_type": "employee_attendance",
                "entity_id": entity_id,
                "status": "DEPENDENCY_MISSING_RETRYABLE",
                "error_code": "ERR_EMPLOYEE_NOT_YET_SYNCED",
                "missing_dependency_id": employee_id,
                "message": f"Employee '{employee_id}' not yet synced.",
                "server_received_at_ms": server_now_ms,
            }

        conn.execute(
            """
            INSERT INTO central_employee_attendance (
                id, company_id, branch_id, employee_id, attendance_date,
                check_in_at, check_out_at, status, notes, source_device_id,
                created_by_user_id, client_created_at_ms, server_received_at_ms
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(company_id, employee_id, attendance_date) DO UPDATE SET
                check_in_at = excluded.check_in_at,
                check_out_at = excluded.check_out_at,
                status = excluded.status,
                notes = excluded.notes,
                server_received_at_ms = excluded.server_received_at_ms
            """,
            (
                entity_id,
                actor.company_id,
                branch_id,
                employee_id,
                attendance_date,
                payload.get("check_in_at"),
                payload.get("check_out_at"),
                str(payload.get("status", "PRESENT")),
                payload.get("notes"),
                actor.device_id,
                actor.user_id,
                client_created_at_ms,
                server_now_ms,
            ),
        )
        return {
            "operation_id": operation_id,
            "idempotency_key": idempotency_key,
            "entity_type": "employee_attendance",
            "entity_id": entity_id,
            "status": "ACKED",
            "applied_sync_version": base_sync_version,
            "client_created_at_ms": client_created_at_ms,
            "server_received_at_ms": server_now_ms,
        }

    def _apply_delivery_rep_operation(
        self,
        *,
        conn: Any,
        actor: AuthenticatedActor,
        operation_id: str,
        idempotency_key: str,
        branch_id: str,
        entity_id: str,
        client_created_at_ms: int,
        server_now_ms: int,
        payload: Dict[str, Any],
    ) -> Dict[str, Any]:
        """Stores or updates one delivery rep sent by a device."""
        code = str(payload.get("code", "")).strip()
        name_ar = str(payload.get("name_ar", "")).strip()
        if not code or not name_ar:
            return {
                "operation_id": operation_id,
                "idempotency_key": idempotency_key,
                "status": "REJECTED_VALIDATION",
                "error_code": "ERR_INVALID_DELIVERY_REP",
                "message": "Delivery rep requires code and name_ar.",
                "server_received_at_ms": server_now_ms,
            }

        values = (
            str(payload.get("branch_id") or branch_id),
            code,
            name_ar,
            payload.get("phone"),
            payload.get("vehicle_type"),
            int(payload.get("fee_per_delivery_minor", 0)),
            int(payload.get("is_active", 1)),
            payload.get("notes"),
        )
        existing = conn.execute(
            "SELECT id FROM central_delivery_reps WHERE company_id = ? AND id = ?",
            (actor.company_id, entity_id),
        ).fetchone()
        if existing is None:
            conn.execute(
                """
                INSERT INTO central_delivery_reps (
                    id, company_id, branch_id, code, name_ar, phone,
                    vehicle_type, fee_per_delivery_minor, is_active, notes,
                    client_created_at_ms, server_received_at_ms
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    entity_id,
                    actor.company_id,
                    *values,
                    client_created_at_ms,
                    server_now_ms,
                ),
            )
        else:
            conn.execute(
                """
                UPDATE central_delivery_reps
                SET branch_id = ?, code = ?, name_ar = ?, phone = ?,
                    vehicle_type = ?, fee_per_delivery_minor = ?, is_active = ?,
                    notes = ?, server_received_at_ms = ?
                WHERE company_id = ? AND id = ?
                """,
                (*values, server_now_ms, actor.company_id, entity_id),
            )
        return {
            "operation_id": operation_id,
            "idempotency_key": idempotency_key,
            "status": "APPLIED",
            "server_received_at_ms": server_now_ms,
        }

    def _apply_delivery_assignment_operation(
        self,
        *,
        conn: Any,
        actor: AuthenticatedActor,
        operation_id: str,
        idempotency_key: str,
        branch_id: str,
        entity_id: str,
        client_created_at_ms: int,
        server_now_ms: int,
        payload: Dict[str, Any],
    ) -> Dict[str, Any]:
        """Files one delivery assignment, or moves an existing one to a new state.

        The assignment row is the same record throughout its life: assigning and
        then delivering is an update of the same id, which is why the row is
        keyed by id here rather than appended as a second event.
        """
        rep_id = str(payload.get("rep_id", "")).strip()
        invoice_number = str(payload.get("invoice_number", "")).strip()
        if not rep_id or not invoice_number:
            return {
                "operation_id": operation_id,
                "idempotency_key": idempotency_key,
                "status": "REJECTED_VALIDATION",
                "error_code": "ERR_INVALID_DELIVERY_ASSIGNMENT",
                "message": "Delivery assignment requires rep_id and invoice_number.",
                "server_received_at_ms": server_now_ms,
            }

        rep = conn.execute(
            "SELECT id FROM central_delivery_reps WHERE company_id = ? AND id = ?",
            (actor.company_id, rep_id),
        ).fetchone()
        if rep is None:
            return {
                "operation_id": operation_id,
                "idempotency_key": idempotency_key,
                "entity_type": "delivery_assignment",
                "entity_id": entity_id,
                "status": "DEPENDENCY_MISSING_RETRYABLE",
                "error_code": "ERR_DELIVERY_REP_NOT_YET_SYNCED",
                "missing_dependency_id": rep_id,
                "message": f"Delivery rep '{rep_id}' not yet synced.",
                "server_received_at_ms": server_now_ms,
            }

        values = (
            str(payload.get("branch_id") or branch_id),
            rep_id,
            payload.get("invoice_id"),
            invoice_number,
            payload.get("customer_name"),
            payload.get("delivery_address"),
            int(payload.get("delivery_fee_minor", 0)),
            str(payload.get("status", "ASSIGNED")),
            int(payload.get("assigned_at", client_created_at_ms)),
            payload.get("delivered_at"),
            payload.get("note"),
            idempotency_key,
        )
        existing = conn.execute(
            """
            SELECT id FROM central_delivery_assignments
            WHERE company_id = ? AND (id = ? OR idempotency_key = ?)
            """,
            (actor.company_id, entity_id, idempotency_key),
        ).fetchone()
        if existing is None:
            conn.execute(
                """
                INSERT INTO central_delivery_assignments (
                    id, company_id, branch_id, rep_id, invoice_id,
                    invoice_number, customer_name, delivery_address,
                    delivery_fee_minor, status, assigned_at_ms,
                    delivered_at_ms, note, idempotency_key,
                    client_created_at_ms, server_received_at_ms
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    entity_id,
                    actor.company_id,
                    *values,
                    client_created_at_ms,
                    server_now_ms,
                ),
            )
        else:
            conn.execute(
                """
                UPDATE central_delivery_assignments
                SET status = ?, delivered_at_ms = ?, note = ?,
                    delivery_fee_minor = ?, server_received_at_ms = ?
                WHERE company_id = ? AND id = ?
                """,
                (
                    str(payload.get("status", "ASSIGNED")),
                    payload.get("delivered_at"),
                    payload.get("note"),
                    int(payload.get("delivery_fee_minor", 0)),
                    server_now_ms,
                    actor.company_id,
                    entity_id,
                ),
            )
        return {
            "operation_id": operation_id,
            "idempotency_key": idempotency_key,
            "status": "APPLIED",
            "server_received_at_ms": server_now_ms,
        }

    def _apply_loyalty_points_operation(
        self,
        *,
        conn: Any,
        actor: AuthenticatedActor,
        operation_id: str,
        idempotency_key: str,
        branch_id: str,
        entity_id: str,
        client_created_at_ms: int,
        server_now_ms: int,
        payload: Dict[str, Any],
    ) -> Dict[str, Any]:
        """Files one loyalty points change sent by a device.

        The balance moves by the same delta as the ledger row, and only when the
        row is new, so a replayed push cannot pay a customer twice. A customer
        the server has not received yet is a retryable dependency, not a loss.
        """
        customer_id = str(payload.get("customer_id", "")).strip()
        if not customer_id:
            return {
                "operation_id": operation_id,
                "idempotency_key": idempotency_key,
                "status": "REJECTED_VALIDATION",
                "error_code": "ERR_INVALID_LOYALTY_PAYLOAD",
                "message": "Loyalty points require customer_id.",
                "server_received_at_ms": server_now_ms,
            }

        customer = conn.execute(
            "SELECT id FROM central_customers WHERE company_id = ? AND id = ?",
            (actor.company_id, customer_id),
        ).fetchone()
        if customer is None:
            return {
                "operation_id": operation_id,
                "idempotency_key": idempotency_key,
                "entity_type": "loyalty_points",
                "entity_id": entity_id,
                "status": "DEPENDENCY_MISSING_RETRYABLE",
                "error_code": "ERR_CUSTOMER_NOT_YET_SYNCED",
                "missing_dependency_id": customer_id,
                "message": f"Customer '{customer_id}' not yet synced.",
                "server_received_at_ms": server_now_ms,
            }

        existing = conn.execute(
            """
            SELECT id FROM central_loyalty_point_transactions
            WHERE company_id = ? AND (id = ? OR idempotency_key = ?)
            """,
            (actor.company_id, entity_id, idempotency_key),
        ).fetchone()
        if existing is not None:
            return {
                "operation_id": operation_id,
                "idempotency_key": idempotency_key,
                "status": "APPLIED",
                "server_received_at_ms": server_now_ms,
            }

        delta = int(payload.get("points_delta", 0))
        conn.execute(
            """
            INSERT INTO central_loyalty_point_transactions (
                id, company_id, branch_id, customer_id, invoice_id,
                invoice_number, transaction_type, points_delta, balance_after,
                net_total_minor, note, computed_at_ms, idempotency_key,
                client_created_at_ms, server_received_at_ms
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            (
                entity_id,
                actor.company_id,
                branch_id,
                customer_id,
                payload.get("invoice_id"),
                payload.get("invoice_number"),
                str(payload.get("transaction_type", "EARN")),
                delta,
                int(payload.get("balance_after", 0)),
                int(payload.get("net_total_minor", 0)),
                payload.get("note"),
                int(payload.get("computed_at", client_created_at_ms)),
                idempotency_key,
                client_created_at_ms,
                server_now_ms,
            ),
        )
        conn.execute(
            """
            UPDATE central_customers
            SET loyalty_points = loyalty_points + ?
            WHERE company_id = ? AND id = ?
            """,
            (delta, actor.company_id, customer_id),
        )
        return {
            "operation_id": operation_id,
            "idempotency_key": idempotency_key,
            "status": "APPLIED",
            "server_received_at_ms": server_now_ms,
        }

    def _apply_employee_commission_operation(
        self,
        *,
        conn: Any,
        actor: AuthenticatedActor,
        operation_id: str,
        idempotency_key: str,
        branch_id: str,
        entity_id: str,
        client_created_at_ms: int,
        server_now_ms: int,
        payload: Dict[str, Any],
    ) -> Dict[str, Any]:
        """Files one staff commission row sent by a device.

        The device already computed the amount; the server stores it as sent.
        A commission never touches a sale total, so the only things rejected are
        a row with no employee or no invoice, and a row whose employee has not
        synced yet (retryable, so the batch is not lost).
        """
        employee_id = str(payload.get("employee_id", "")).strip()
        invoice_id = str(payload.get("invoice_id", "")).strip()
        if not employee_id or not invoice_id:
            return {
                "operation_id": operation_id,
                "idempotency_key": idempotency_key,
                "status": "REJECTED_VALIDATION",
                "error_code": "ERR_INVALID_COMMISSION_PAYLOAD",
                "message": "Commission requires employee_id and invoice_id.",
                "server_received_at_ms": server_now_ms,
            }

        emp = conn.execute(
            "SELECT id FROM central_employees WHERE company_id = ? AND id = ?",
            (actor.company_id, employee_id),
        ).fetchone()
        if emp is None:
            return {
                "operation_id": operation_id,
                "idempotency_key": idempotency_key,
                "entity_type": "employee_commission",
                "entity_id": entity_id,
                "status": "DEPENDENCY_MISSING_RETRYABLE",
                "error_code": "ERR_EMPLOYEE_NOT_YET_SYNCED",
                "missing_dependency_id": employee_id,
                "message": f"Employee '{employee_id}' not yet synced.",
                "server_received_at_ms": server_now_ms,
            }

        existing = conn.execute(
            """
            SELECT id FROM central_employee_commissions
            WHERE company_id = ? AND (id = ? OR idempotency_key = ?)
            """,
            (actor.company_id, entity_id, idempotency_key),
        ).fetchone()
        if existing is None:
            conn.execute(
                """
                INSERT INTO central_employee_commissions (
                    id, company_id, branch_id, employee_id, invoice_id,
                    invoice_number, commission_type, rate_bps, fixed_minor,
                    base_amount_minor, item_count, commission_minor,
                    computed_at_ms, idempotency_key, client_created_at_ms,
                    server_received_at_ms
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    entity_id,
                    actor.company_id,
                    branch_id,
                    employee_id,
                    invoice_id,
                    str(payload.get("invoice_number", "")),
                    str(payload.get("commission_type", "NONE")),
                    int(payload.get("rate_bps", 0)),
                    int(payload.get("fixed_minor", 0)),
                    int(payload.get("base_amount_minor", 0)),
                    int(payload.get("item_count", 0)),
                    int(payload.get("commission_minor", 0)),
                    int(payload.get("computed_at", client_created_at_ms)),
                    idempotency_key,
                    client_created_at_ms,
                    server_now_ms,
                ),
            )
            return {
                "operation_id": operation_id,
                "idempotency_key": idempotency_key,
                "status": "APPLIED",
                "server_received_at_ms": server_now_ms,
            }
        return {
            "operation_id": operation_id,
            "idempotency_key": idempotency_key,
            "status": "APPLIED",
            "server_received_at_ms": server_now_ms,
        }

    def _apply_employee_transaction_operation(
        self,
        *,
        conn: Any,
        actor: AuthenticatedActor,
        operation_id: str,
        idempotency_key: str,
        branch_id: str,
        entity_id: str,
        client_created_at_ms: int,
        server_now_ms: int,
        payload: Dict[str, Any],
    ) -> Dict[str, Any]:
        employee_id = str(payload.get("employee_id", "")).strip()
        transaction_number = str(payload.get("transaction_number", "")).strip()
        transaction_type = str(payload.get("transaction_type", "")).strip()
        amount_minor = int(payload.get("amount_minor", 0))
        advance_deducted_minor = int(payload.get("advance_deducted_minor", 0))

        if transaction_type not in EMPLOYEE_TRANSACTION_TYPES:
            return _reject(
                operation_id, idempotency_key, server_now_ms,
                "ERR_INVALID_EMPLOYEE_TRANSACTION",
                f"Unknown transaction_type '{transaction_type}'.",
                "employee_transaction", entity_id,
            )
        if not employee_id or not transaction_number or amount_minor < 0:
            return {
                "operation_id": operation_id,
                "idempotency_key": idempotency_key,
                "status": "REJECTED_VALIDATION",
                "error_code": "ERR_INVALID_EMPLOYEE_TRANSACTION",
                "message": "Employee financial transaction requires employee_id, transaction_number, and non-negative amount_minor.",
                "server_received_at_ms": server_now_ms,
            }

        emp = conn.execute(
            "SELECT id, current_advance_balance_minor FROM central_employees WHERE company_id = ? AND id = ?",
            (actor.company_id, employee_id),
        ).fetchone()
        if emp is None:
            return {
                "operation_id": operation_id,
                "idempotency_key": idempotency_key,
                "entity_type": "employee_transaction",
                "entity_id": entity_id,
                "status": "DEPENDENCY_MISSING_RETRYABLE",
                "error_code": "ERR_EMPLOYEE_NOT_YET_SYNCED",
                "missing_dependency_id": employee_id,
                "message": f"Employee '{employee_id}' not yet synced.",
                "server_received_at_ms": server_now_ms,
            }

        existing = conn.execute(
            "SELECT id FROM central_employee_financial_transactions WHERE company_id = ? AND (id = ? OR idempotency_key = ?)",
            (actor.company_id, entity_id, idempotency_key),
        ).fetchone()
        if existing is None:
            conn.execute(
                """
                INSERT INTO central_employee_financial_transactions (
                    id, company_id, branch_id, employee_id, transaction_number,
                    transaction_type, transaction_date, amount_minor, advance_deducted_minor,
                    period_label, payment_method, cash_shift_id, cash_movement_id,
                    notes, source_device_id, created_by_user_id, idempotency_key,
                    client_created_at_ms, server_received_at_ms
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    entity_id,
                    actor.company_id,
                    branch_id,
                    employee_id,
                    transaction_number,
                    transaction_type,
                    int(payload.get("transaction_date", client_created_at_ms)),
                    amount_minor,
                    advance_deducted_minor,
                    payload.get("period_label"),
                    str(payload.get("payment_method", "CASH")),
                    payload.get("cash_shift_id"),
                    payload.get("cash_movement_id"),
                    payload.get("notes"),
                    actor.device_id,
                    actor.user_id,
                    idempotency_key,
                    client_created_at_ms,
                    server_now_ms,
                ),
            )
            if transaction_type == "ADVANCE" and amount_minor > 0:
                conn.execute(
                    "UPDATE central_employees SET current_advance_balance_minor = "
                    "current_advance_balance_minor + ?, server_updated_at_ms = ? "
                    "WHERE company_id = ? AND id = ?",
                    (amount_minor, server_now_ms, actor.company_id, employee_id),
                )
            elif transaction_type == "SALARY" and advance_deducted_minor > 0:
                conn.execute(
                    "UPDATE central_employees SET current_advance_balance_minor = "
                    "MAX(current_advance_balance_minor - ?, 0), server_updated_at_ms = ? "
                    "WHERE company_id = ? AND id = ?",
                    (advance_deducted_minor, server_now_ms, actor.company_id, employee_id),
                )

        return {
            "operation_id": operation_id,
            "idempotency_key": idempotency_key,
            "entity_type": "employee_transaction",
            "entity_id": entity_id,
            "status": "ACKED",
            "applied_sync_version": 1,
            "client_created_at_ms": client_created_at_ms,
            "server_received_at_ms": server_now_ms,
        }

