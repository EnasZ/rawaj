"""HTTP entrypoint for the BizFlow central backend.

One dispatcher, two bindings: FastAPI in production and the stdlib server for a
bare `python -m` run. Everything the routes need is here; the business logic is
in `sync_engine`, `licensing` and `public_menu`.

Design notes that matter operationally:

* `GET /api/v1/health` never touches the database. Render's free plan spins the
  service down after 15 minutes idle and the keep-alive pinger hits this route;
  if it opened a connection, every ping would wake Neon's compute as well. The
  database check lives at `/api/v1/health/db`.
* Migrations run once at startup, under a PostgreSQL advisory lock, and a
  failure there does not stop the process: the health check keeps answering so
  the platform does not roll back a deploy because the database was briefly
  unreachable. The first request that needs the database retries.
* Internal exception text is never returned to a client. A database error
  carries SQL, table names and sometimes row data; it goes to the log with an
  error id, and the caller gets the id.
"""

from __future__ import annotations

import json
import logging
import os
import threading
import uuid
from typing import Any, Dict, Optional, Tuple
from urllib.parse import parse_qs, urlparse

from .config import BackendConfig
from .database import CentralDatabase, PostgresUnavailable
from .licensing import LicensingService
from .public_menu import PublicMenuService
from .security import SecurityError
from .sync_engine import CentralSyncService

logger = logging.getLogger("bizflow.api")


def _int_param(query: Dict[str, list], name: str, default: int) -> int:
    raw = (query.get(name) or [None])[0]
    if raw is None or raw == "":
        return default
    try:
        return int(raw)
    except (TypeError, ValueError):
        raise SecurityError(
            400, "ERR_INVALID_QUERY_PARAMETER", f"'{name}' must be an integer."
        )


class SyncHttpDispatcher:
    """Framework-agnostic request dispatcher used by both FastAPI and the stdlib server."""

    def __init__(
        self,
        service: CentralSyncService,
        config: Optional[BackendConfig] = None,
    ) -> None:
        self.service = service
        self.config = config or service.config
        self.licensing = LicensingService(service.db)
        self.public_menu = PublicMenuService(service.db)

    def dispatch(
        self,
        *,
        method: str,
        path: str,
        headers: Dict[str, str],
        body_bytes: bytes = b"",
        scheme: str = "https",
        client_ip: str = "127.0.0.1",
    ) -> Tuple[int, Dict[str, Any]]:
        norm_headers = {k.lower(): v for k, v in headers.items()}
        if self.config.trust_proxy_headers:
            # Only behind a proxy that sets this header itself. A client can
            # send it too, so trusting it unconditionally (as this did) let
            # anyone claim HTTPS over a plaintext connection.
            forwarded_proto = norm_headers.get("x-forwarded-proto", scheme)
        else:
            forwarded_proto = scheme
        forwarded_for = norm_headers.get("x-forwarded-for", "")
        if self.config.trust_proxy_headers and forwarded_for:
            client_ip = forwarded_for.split(",")[0].strip() or client_ip

        parsed = urlparse(path)
        route = parsed.path.rstrip("/") or "/"
        query = parse_qs(parsed.query)

        try:
            if len(body_bytes) > self.config.max_request_body_bytes:
                raise SecurityError(
                    413,
                    "ERR_REQUEST_TOO_LARGE",
                    "Request body is too large.",
                )

            self.service.enforce_transport_security(forwarded_proto)

            if method == "GET" and route in ("/api/v1/health", "/health"):
                return 200, {
                    "status": "ok",
                    "service": "bizflow-central-sync",
                    "version": "1.0.0",
                }

            if method == "GET" and route in ("/api/v1/health/db", "/health/db"):
                if self.service.db.ping():
                    return 200, {"status": "ok", "database": "reachable"}
                return 503, {"status": "degraded", "database": "unreachable"}

            if method == "POST" and route == "/api/v1/devices/register":
                payload = _json_body(body_bytes)
                res = self.service.login_and_register_device(
                    company_code=str(payload.get("company_code", "") or ""),
                    username=str(payload.get("username", "") or ""),
                    password=str(payload.get("password", "") or ""),
                    device_id=str(payload.get("device_id", "") or ""),
                    branch_id=str(payload.get("branch_id", "") or ""),
                    device_name=str(payload.get("device_name", "") or ""),
                    platform=str(payload.get("platform", "FLUTTER") or "FLUTTER"),
                    app_version=str(payload.get("app_version", "1.0.0") or "1.0.0"),
                    client_ip=client_ip,
                )
                return 200, res

            # --- Public e-menu: no device token, the slug is the credential.
            # Everything a customer could tamper with is re-derived server-side
            # in PublicMenuService.
            if method == "GET" and route.startswith("/api/v1/public/menu/"):
                slug = route[len("/api/v1/public/menu/"):]
                res = self.public_menu.get_menu(slug, client_ip=client_ip)
                return 200, res

            if (
                method == "POST"
                and route.startswith("/api/v1/public/menu/")
                and route.endswith("/orders")
            ):
                slug = route[len("/api/v1/public/menu/"):-len("/orders")]
                payload = _json_body(body_bytes)
                res = self.public_menu.place_order(slug, payload, client_ip=client_ip)
                return 200, res

            # Licensing activation and check-in are the two routes a device
            # reaches before it holds a token.
            if method == "POST" and route == "/api/v1/licensing/activate":
                payload = _json_body(body_bytes)
                res = self.licensing.activate(
                    company_id=str(payload.get("company_id", "") or ""),
                    license_key=str(payload.get("license_key", "") or ""),
                    device_fingerprint=str(payload.get("device_fingerprint", "") or ""),
                    device_name=str(payload.get("device_name", "") or ""),
                    platform=str(payload.get("platform", "FLUTTER") or "FLUTTER"),
                    app_version=str(payload.get("app_version", "1.0.0") or "1.0.0"),
                    client_ip=client_ip,
                )
                return 200, res

            if method == "POST" and route == "/api/v1/licensing/check-in":
                payload = _json_body(body_bytes)
                res = self.licensing.check_in(
                    company_id=str(payload.get("company_id", "") or ""),
                    device_fingerprint=str(payload.get("device_fingerprint", "") or ""),
                    app_version=str(payload.get("app_version", "") or ""),
                    client_ip=client_ip,
                )
                return 200, res

            # All routes below require a valid device-bound Bearer JWT
            auth_header = norm_headers.get("authorization", "")
            actor = self.service.authenticate_and_validate_device(auth_header)

            if method == "POST" and route.startswith("/api/v1/devices/") and route.endswith("/revoke"):
                parts = route.split("/")
                if len(parts) < 6:
                    return 404, {"error_code": "ERR_ROUTE_NOT_FOUND", "message": "Route not found."}
                target_device_id = parts[4]
                payload = _json_body(body_bytes)
                res = self.service.revoke_device(
                    actor=actor,
                    target_device_id=target_device_id,
                    reason=str(payload.get("reason", "Administrative revocation") or ""),
                )
                return 200, res

            # --- E-menu, app side: publish the local menu, pull the orders the
            # public page created. Both need the device token.
            if method == "POST" and route == "/api/v1/emenus/publish":
                payload = _json_body(body_bytes)
                res = self.public_menu.publish_menu(
                    company_id=str(actor.company_id),
                    payload=payload,
                )
                return 200, res

            if method == "GET" and route == "/api/v1/emenus/orders":
                res = self.public_menu.list_orders(
                    company_id=str(actor.company_id),
                    slug=str((query.get("slug") or [""])[0]),
                    since_ms=_int_param(query, "since_ms", 0),
                    limit=_int_param(query, "limit", 100),
                )
                return 200, res

            if method == "GET" and route == "/api/v1/licensing/devices":
                res = self.licensing.list_devices(
                    company_id=str(actor.company_id),
                    license_key=str((query.get("license_key") or [""])[0]),
                )
                return 200, res

            if method == "POST" and route == "/api/v1/licensing/devices/revoke":
                payload = _json_body(body_bytes)
                res = self.licensing.revoke_device(
                    company_id=str(payload.get("company_id") or actor.company_id),
                    license_key=str(payload.get("license_key", "") or ""),
                    device_fingerprint=str(payload.get("device_fingerprint", "") or ""),
                    reason=str(payload.get("reason", "Revoked by the license owner.") or ""),
                    revoked_by_user_id=str(actor.user_id),
                )
                return 200, res

            if method == "POST" and route == "/api/v1/sync/push":
                payload = _json_body(body_bytes)
                operations = payload.get("operations")
                if not isinstance(operations, list):
                    raise SecurityError(
                        400,
                        "ERR_INVALID_BATCH",
                        "'operations' must be a list.",
                    )
                res = self.service.process_push_batch(actor=actor, operations=operations)
                return 200, res

            if method == "GET" and route == "/api/v1/sync/pull":
                res = self.service.pull_sync_changes(
                    actor=actor,
                    since_sequence=_int_param(query, "since_sequence", 0),
                    branch_id=(query.get("branch_id") or [None])[0],
                    limit=_int_param(query, "limit", 200),
                )
                return 200, res

            if method == "POST" and route.startswith("/api/v1/sync/conflicts/") and route.endswith("/resolve"):
                parts = route.split("/")
                if len(parts) < 7:
                    return 404, {"error_code": "ERR_ROUTE_NOT_FOUND", "message": "Route not found."}
                conflict_id = parts[5]
                payload = _json_body(body_bytes)
                res = self.service.resolve_conflict(
                    actor=actor,
                    conflict_id=conflict_id,
                    resolution_strategy=str(payload.get("resolution_strategy", "") or ""),
                    merged_payload=payload.get("merged_payload"),
                    notes=str(payload.get("notes", "") or ""),
                )
                return 200, res

            if method == "GET" and route == "/api/v1/diagnostics/sync-status":
                res = self.service.get_sync_diagnostics(actor=actor)
                return 200, res

            return 404, {"error_code": "ERR_ROUTE_NOT_FOUND", "message": f"Route {method} {route} not found."}

        except SecurityError as sec_err:
            return sec_err.status_code, {
                "error_code": sec_err.error_code,
                "message": sec_err.message,
            }
        except PostgresUnavailable:
            error_id = uuid.uuid4().hex[:12]
            logger.exception("database unavailable (error_id=%s)", error_id)
            return 503, {
                "error_code": "ERR_DATABASE_UNAVAILABLE",
                "message": "The database is not reachable. Try again shortly.",
                "error_id": error_id,
            }
        except Exception:
            error_id = uuid.uuid4().hex[:12]
            logger.exception("unhandled error on %s %s (error_id=%s)", method, route, error_id)
            payload: Dict[str, Any] = {
                "error_code": "ERR_INTERNAL_SERVER_ERROR",
                "message": "The server could not complete this request.",
                "error_id": error_id,
            }
            if self.config.expose_error_details:
                import traceback

                payload["detail"] = traceback.format_exc()[-2000:]
            return 500, payload


def _json_body(body_bytes: bytes) -> Dict[str, Any]:
    if not body_bytes:
        return {}
    try:
        payload = json.loads(body_bytes.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError):
        raise SecurityError(400, "ERR_INVALID_JSON", "The request body is not valid JSON.")
    if not isinstance(payload, dict):
        raise SecurityError(400, "ERR_INVALID_JSON", "The request body must be a JSON object.")
    return payload


def _run_migrations(config: BackendConfig) -> list:
    """Apply migrations over the direct database URL when one is configured.

    Neon's pooled hostname is PgBouncer in transaction mode. A transaction-level
    advisory lock and plain DDL do work there, but schema changes belong on a
    direct connection: that is the documented Neon rule, and it keeps a
    long-running migration off the pool that serves the shop's traffic.
    """
    url = config.migration_database_url or config.database_url
    db = CentralDatabase(url)
    try:
        return db.run_migrations()
    finally:
        db.close()


class _ServiceHolder:
    """Lazily builds the service so a down database cannot break health checks."""

    def __init__(self) -> None:
        self._lock = threading.Lock()
        self._dispatcher: Optional[SyncHttpDispatcher] = None
        self._migrated = False

    def _build(self) -> SyncHttpDispatcher:
        config = BackendConfig.from_env()
        db = CentralDatabase(config.database_url)
        service = CentralSyncService(db=db, config=config)
        return SyncHttpDispatcher(service, config=config)

    def migrate(self) -> None:
        """Best effort, once per process. A failure is logged, not fatal."""
        with self._lock:
            if self._migrated:
                return
            try:
                dispatcher = self._build()
                applied = _run_migrations(dispatcher.service.config)
                if applied:
                    logger.info("applied migrations %s", applied)
                self._dispatcher = dispatcher
                self._migrated = True
            except Exception:
                logger.exception(
                    "startup migration failed; the API will retry on the first "
                    "database request and /api/v1/health keeps answering"
                )

    def get(self) -> SyncHttpDispatcher:
        if self._dispatcher is not None:
            return self._dispatcher
        with self._lock:
            if self._dispatcher is None:
                dispatcher = self._build()
                applied = _run_migrations(dispatcher.service.config)
                if applied:
                    logger.info("applied migrations %s", applied)
                self._dispatcher = dispatcher
                self._migrated = True
            return self._dispatcher

    def peek(self) -> Optional[SyncHttpDispatcher]:
        return self._dispatcher


HOLDER = _ServiceHolder()


def create_default_service() -> CentralSyncService:
    return HOLDER.get().service


# Optional FastAPI binding when FastAPI is installed in the deployment environment
try:
    from fastapi import FastAPI, Request, Response  # type: ignore

    _cors_origins = [
        origin.strip()
        for origin in os.environ.get("PUBLIC_CORS_ORIGIN", "*").split(",")
        if origin.strip()
    ]

    def _allowed_origin(request_origin: str) -> Optional[str]:
        if not _cors_origins or "*" in _cors_origins:
            return "*"
        if request_origin and request_origin in _cors_origins:
            return request_origin
        # Not an allowed origin: send no allow header at all, so the browser
        # blocks it. Echoing a different allowed origin back was meaningless
        # and made the misconfiguration harder to see.
        return None

    def _cors_headers(request_origin: str = "") -> Dict[str, str]:
        allowed = _allowed_origin(request_origin)
        if allowed is None:
            return {"Vary": "Origin"}
        return {
            "Access-Control-Allow-Origin": allowed,
            "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
            "Access-Control-Allow-Headers": "Content-Type, Authorization",
            "Access-Control-Max-Age": "86400",
            "Vary": "Origin",
        }

    try:
        from contextlib import asynccontextmanager

        @asynccontextmanager
        async def _lifespan(app: "FastAPI"):
            HOLDER.migrate()
            yield

        app = FastAPI(
            title="BizFlow Multi-Branch Synchronization API",
            version="1.0.0",
            lifespan=_lifespan,
        )
    except Exception:  # pragma: no cover - very old FastAPI
        app = FastAPI(
            title="BizFlow Multi-Branch Synchronization API",
            version="1.0.0",
        )

        @app.on_event("startup")
        async def _startup() -> None:  # type: ignore[misc]
            HOLDER.migrate()

    @app.api_route(
        "/{full_path:path}", methods=["GET", "POST", "PUT", "DELETE", "OPTIONS"]
    )
    async def proxy_all(request: Request, full_path: str) -> Response:
        origin = request.headers.get("origin", "")
        if request.method == "OPTIONS":
            return Response(
                content="",
                status_code=204,
                headers=_cors_headers(origin),
            )
        body = await request.body()
        path_with_query = request.url.path
        if request.url.query:
            path_with_query = f"{path_with_query}?{request.url.query}"

        # Health answers without building a dispatcher, so a spin-down pinger
        # never opens a database connection.
        if request.method == "GET" and request.url.path in (
            "/api/v1/health",
            "/health",
        ):
            return Response(
                content=json.dumps(
                    {"status": "ok", "service": "bizflow-central-sync", "version": "1.0.0"}
                ),
                status_code=200,
                media_type="application/json",
                headers=_cors_headers(origin),
            )

        try:
            dispatcher = HOLDER.get()
        except Exception:
            error_id = uuid.uuid4().hex[:12]
            logger.exception("service initialisation failed (error_id=%s)", error_id)
            return Response(
                content=json.dumps(
                    {
                        "error_code": "ERR_DATABASE_UNAVAILABLE",
                        "message": "The service is not ready. Try again shortly.",
                        "error_id": error_id,
                    }
                ),
                status_code=503,
                media_type="application/json",
                headers=_cors_headers(origin),
            )

        status, payload = dispatcher.dispatch(
            method=request.method,
            path=path_with_query,
            headers=dict(request.headers),
            body_bytes=body,
            scheme=request.url.scheme,
            client_ip=request.client.host if request.client else "127.0.0.1",
        )
        return Response(
            content=json.dumps(payload),
            status_code=status,
            media_type="application/json",
            headers=_cors_headers(origin),
        )
except ImportError:
    app = None
