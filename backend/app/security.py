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


def hash_password(password: str, salt_hex: str) -> str:
    """Computes PBKDF2-HMAC-SHA256 password hash matching client security standards."""
    derived = hashlib.pbkdf2_hmac(
        "sha256",
        password.encode("utf-8"),
        bytes.fromhex(salt_hex),
        100_000,
    )
    return derived.hex()


def verify_password(password: str, salt_hex: str, expected_hash_hex: str) -> bool:
    computed = hash_password(password, salt_hex)
    return hmac.compare_digest(computed, expected_hash_hex)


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
    """In-memory per-key sliding-window rate limiter protecting auth and sync endpoints."""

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
