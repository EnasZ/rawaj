"""Authentication, HMAC-SHA256 Bearer/JWT token signing, RBAC authorization, and rate limiting."""

from __future__ import annotations

import base64
import hashlib
import hmac
import json
import time
from dataclasses import dataclass
from typing import Dict, List, Optional, Set, Tuple


class SecurityError(Exception):
    def __init__(self, status_code: int, error_code: str, message: str) -> None:
        super().__init__(message)
        self.status_code = status_code
        self.error_code = error_code
        self.message = message


@dataclass(frozen=True)
class AuthenticatedActor:
    user_id: str
    company_id: str
    role_code: str
    device_id: str
    branch_id: str
    permissions: Set[str]
    permitted_branches: Set[str]
    issued_at: int
    expires_at: int

    @property
    def is_owner(self) -> bool:
        return self.role_code == "OWNER"

    def has_permission(self, permission_key: str) -> bool:
        if self.is_owner:
            return True
        return permission_key in self.permissions

    def can_access_branch(self, target_branch_id: str) -> bool:
        if self.is_owner:
            return True
        return target_branch_id in self.permitted_branches


# --- Password hashing -------------------------------------------------------
#
# The canonical scheme, implemented identically in the Flutter app
# (lib/core/security/password_hasher.dart) and here:
#   PBKDF2-HMAC-SHA256, 256-bit key, salt = the RAW BYTES of the hex salt
#   string (bytes.fromhex), 210,000 iterations.
#
# Before this the app used the UTF-8 bytes of the hex text at 120k iterations
# and the backend used raw bytes at 100k, so the same password produced two
# different hashes and a user created in the app could not authenticate against
# the server. Both legacy variants are still accepted below, and
# verify_password_with_upgrade tells the login path when to rewrite the row.

# Used to burn the same CPU when the account does not exist, so login timing
# cannot be used to discover which usernames are real.
_DUMMY_SALT_HEX = "00" * 16
_DUMMY_HASH_HEX = "0" * 64

CANONICAL_ITERATIONS = 210_000
LEGACY_APP_ITERATIONS = 120_000
LEGACY_BACKEND_ITERATIONS = 100_000


def _derive(password: str, salt_hex: str, iterations: int, salt_as_raw_bytes: bool) -> str:
    if salt_as_raw_bytes:
        try:
            salt = bytes.fromhex(salt_hex.strip())
        except ValueError:
            salt = salt_hex.encode("utf-8")
    else:
        salt = salt_hex.encode("utf-8")
    return hashlib.pbkdf2_hmac(
        "sha256", password.encode("utf-8"), salt, iterations
    ).hex()


def hash_password(
    password: str, salt_hex: str, iterations: int = CANONICAL_ITERATIONS
) -> str:
    """Computes the canonical PBKDF2-HMAC-SHA256 password hash."""
    return _derive(password, salt_hex, iterations, True)


def verify_password_with_upgrade(
    password: str, salt_hex: str, expected_hash_hex: str
) -> Tuple[bool, bool, str]:
    """Checks a password against a stored hash.

    Returns (is_valid, needs_rehash, canonical_hash). The canonical hash is only
    populated when the stored one used a legacy scheme, so the caller can store
    it on the successful login without asking the user for anything.
    """
    if not password or not salt_hex or not expected_hash_hex:
        return False, False, ""

    if hmac.compare_digest(
        _derive(password, salt_hex, CANONICAL_ITERATIONS, True), expected_hash_hex
    ):
        return True, False, ""

    for iterations, salt_as_raw_bytes in (
        (LEGACY_APP_ITERATIONS, False),
        (LEGACY_BACKEND_ITERATIONS, True),
    ):
        if hmac.compare_digest(
            _derive(password, salt_hex, iterations, salt_as_raw_bytes),
            expected_hash_hex,
        ):
            return True, True, hash_password(password, salt_hex)

    return False, False, ""


def verify_password(password: str, salt_hex: str, expected_hash_hex: str) -> bool:
    """Backwards-compatible boolean check; accepts canonical and legacy hashes."""
    return verify_password_with_upgrade(password, salt_hex, expected_hash_hex)[0]


def _b64url_encode(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def _b64url_decode(segment: str) -> bytes:
    padding = "=" * (-len(segment) % 4)
    return base64.urlsafe_b64decode((segment + padding).encode("ascii"))


def issue_device_bound_jwt(
    *,
    secret_key: str,
    user_id: str,
    company_id: str,
    role_code: str,
    device_id: str,
    branch_id: str,
    permissions: List[str],
    permitted_branches: List[str],
    ttl_seconds: int = 28800,
    now_sec: Optional[int] = None,
) -> str:
    """Issues a signed HS256 JWT bound to a specific user, company, branch, and registered device."""
    iat = int(now_sec if now_sec is not None else time.time())
    exp = iat + ttl_seconds
    header = {"alg": "HS256", "typ": "JWT"}
    payload = {
        "sub": user_id,
        "company_id": company_id,
        "role_code": role_code,
        "device_id": device_id,
        "branch_id": branch_id,
        "permissions": sorted(set(permissions)),
        "permitted_branches": sorted(set(permitted_branches)),
        "iat": iat,
        "exp": exp,
    }
    header_b64 = _b64url_encode(json.dumps(header, separators=(",", ":")).encode("utf-8"))
    payload_b64 = _b64url_encode(json.dumps(payload, separators=(",", ":")).encode("utf-8"))
    signing_input = f"{header_b64}.{payload_b64}".encode("ascii")
    signature = hmac.new(
        secret_key.encode("utf-8"), signing_input, hashlib.sha256
    ).digest()
    sig_b64 = _b64url_encode(signature)
    return f"{header_b64}.{payload_b64}.{sig_b64}"


def verify_device_bound_jwt(
    token: str,
    secret_key: str,
    now_sec: Optional[int] = None,
) -> AuthenticatedActor:
    """Verifies JWT signature and expiration and returns the AuthenticatedActor."""
    if not token or token.count(".") != 2:
        raise SecurityError(401, "ERR_INVALID_TOKEN", "Malformed authentication token.")

    header_b64, payload_b64, sig_b64 = token.split(".")
    try:
        header = json.loads(_b64url_decode(header_b64).decode("utf-8"))
    except Exception as exc:
        raise SecurityError(401, "ERR_INVALID_TOKEN", "Token decoding failed.") from exc
    if not isinstance(header, dict) or str(header.get("alg")) != "HS256":
        # This implementation only ever signs HS256. Rejecting anything else
        # explicitly rules out an "alg: none" or algorithm-confusion token
        # instead of relying on the signature check to fail.
        raise SecurityError(401, "ERR_INVALID_TOKEN", "Unsupported token algorithm.")

    signing_input = f"{header_b64}.{payload_b64}".encode("ascii")
    expected_sig = hmac.new(
        secret_key.encode("utf-8"), signing_input, hashlib.sha256
    ).digest()
    try:
        provided_sig = _b64url_decode(sig_b64)
        payload = json.loads(_b64url_decode(payload_b64).decode("utf-8"))
    except Exception as exc:
        raise SecurityError(401, "ERR_INVALID_TOKEN", "Token decoding failed.") from exc

    if not hmac.compare_digest(expected_sig, provided_sig):
        raise SecurityError(401, "ERR_INVALID_SIGNATURE", "Token signature verification failed.")

    current_sec = int(now_sec if now_sec is not None else time.time())
    exp = int(payload.get("exp", 0))
    if current_sec >= exp:
        raise SecurityError(401, "ERR_TOKEN_EXPIRED", "Authentication token has expired.")

    return AuthenticatedActor(
        user_id=str(payload["sub"]),
        company_id=str(payload["company_id"]),
        role_code=str(payload["role_code"]),
        device_id=str(payload["device_id"]),
        branch_id=str(payload["branch_id"]),
        permissions=set(payload.get("permissions", [])),
        permitted_branches=set(payload.get("permitted_branches", [])),
        issued_at=int(payload.get("iat", 0)),
        expires_at=exp,
    )


class SlidingWindowRateLimiter:
    """In-memory per-key sliding-window rate limiter.

    Scope: one Python process. Under `uvicorn --workers 4` the effective limit
    is four times the configured value, and a restart forgets the window. That
    is acceptable for protecting against a runaway client loop, and it is not
    a defence against a distributed attacker. The authoritative limit for
    internet-facing traffic is the platform's (Render/Railway) edge. For a
    single-process deployment the numbers are exact; see
    docs/BACKEND_REVIEW_AR.md.
    """

    def __init__(self, max_requests: int = 120, window_seconds: int = 60) -> None:
        self.max_requests = max_requests
        self.window_seconds = window_seconds
        self._buckets: Dict[str, List[float]] = {}

    def check_or_raise(self, key: str, now_sec: Optional[float] = None) -> None:
        current = float(now_sec if now_sec is not None else time.time())
        cutoff = current - self.window_seconds
        history = [ts for ts in self._buckets.get(key, []) if ts > cutoff]
        if len(history) >= self.max_requests:
            raise SecurityError(
                429,
                "ERR_RATE_LIMITED",
                f"Rate limit exceeded ({self.max_requests} requests per {self.window_seconds}s).",
            )
        history.append(current)
        self._buckets[key] = history
