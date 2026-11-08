"""FastAPI + Standard HTTP Entrypoint for the BizFlow Central Synchronization Backend."""

from __future__ import annotations

import json
from http.server import BaseHTTPRequestHandler, HTTPServer
from typing import Any, Dict, Optional, Tuple
from urllib.parse import parse_qs, urlparse

from .config import BackendConfig
from .database import CentralDatabase
from .security import SecurityError
from .sync_engine import CentralSyncService


class SyncHttpDispatcher:
    """Framework-agnostic HTTP request dispatcher used by both FastAPI and the stdlib HTTP server."""

    def __init__(self, service: CentralSyncService) -> None:
        self.service = service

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
        forwarded_proto = norm_headers.get("x-forwarded-proto", scheme)
        parsed = urlparse(path)
        route = parsed.path.rstrip("/") or "/"
        query = parse_qs(parsed.query)

        try:
            self.service.enforce_transport_security(forwarded_proto)

            if method == "GET" and route == "/api/v1/health":
                return 200, {"status": "ok", "service": "bizflow-central-sync"}

            if method == "POST" and route == "/api/v1/devices/register":
                payload = json.loads(body_bytes.decode("utf-8") or "{}")
                res = self.service.login_and_register_device(
                    company_code=str(payload.get("company_code", "")),
                    username=str(payload.get("username", "")),
                    password=str(payload.get("password", "")),
                    device_id=str(payload.get("device_id", "")),
                    branch_id=str(payload.get("branch_id", "")),
                    device_name=str(payload.get("device_name", "")),
                    platform=str(payload.get("platform", "FLUTTER")),
                    app_version=str(payload.get("app_version", "1.0.0")),
                    client_ip=client_ip,
                )
                return 200, res

            # All routes below require a valid device-bound Bearer JWT
            auth_header = norm_headers.get("authorization", "")
            actor = self.service.authenticate_and_validate_device(auth_header)

            if method == "POST" and route.startswith("/api/v1/devices/") and route.endswith("/revoke"):
                parts = route.split("/")
                target_device_id = parts[4]
                payload = json.loads(body_bytes.decode("utf-8") or "{}")
                res = self.service.revoke_device(
                    actor=actor,
                    target_device_id=target_device_id,
                    reason=str(payload.get("reason", "Administrative revocation")),
                )
                return 200, res

            if method == "POST" and route == "/api/v1/sync/push":
                payload = json.loads(body_bytes.decode("utf-8") or "{}")
                operations = payload.get("operations") or []
                res = self.service.process_push_batch(actor=actor, operations=operations)
                return 200, res

            if method == "GET" and route == "/api/v1/sync/pull":
                since_seq = int((query.get("since_sequence") or ["0"])[0])
                branch_id = (query.get("branch_id") or [None])[0]
                limit = int((query.get("limit") or ["200"])[0])
                res = self.service.pull_sync_changes(
                    actor=actor,
                    since_sequence=since_seq,
                    branch_id=branch_id,
                    limit=limit,
                )
                return 200, res

            if method == "POST" and route.startswith("/api/v1/sync/conflicts/") and route.endswith("/resolve"):
                parts = route.split("/")
                conflict_id = parts[5]
                payload = json.loads(body_bytes.decode("utf-8") or "{}")
                res = self.service.resolve_conflict(
                    actor=actor,
                    conflict_id=conflict_id,
                    resolution_strategy=str(payload.get("resolution_strategy", "")),
                    merged_payload=payload.get("merged_payload"),
                    notes=str(payload.get("notes", "")),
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
        except Exception as exc:
            return 500, {
                "error_code": "ERR_INTERNAL_SERVER_ERROR",
                "message": str(exc),
            }


def create_default_service() -> CentralSyncService:
    config = BackendConfig.from_env()
    db = CentralDatabase(config.database_url)
    db.run_migrations()
    return CentralSyncService(db=db, config=config)


# Optional FastAPI binding when FastAPI is installed in the deployment environment
try:
    from fastapi import FastAPI, Request, Response  # type: ignore

    app = FastAPI(
        title="BizFlow Multi-Branch Synchronization API",
        version="1.0.0",
    )
    _default_dispatcher: Optional[SyncHttpDispatcher] = None

    def _get_dispatcher() -> SyncHttpDispatcher:
        global _default_dispatcher
        if _default_dispatcher is None:
            _default_dispatcher = SyncHttpDispatcher(create_default_service())
        return _default_dispatcher

    @app.api_route("/{full_path:path}", methods=["GET", "POST", "PUT", "DELETE"])
    async def proxy_all(request: Request, full_path: str) -> Response:
        body = await request.body()
        path_with_query = request.url.path
        if request.url.query:
            path_with_query = f"{path_with_query}?{request.url.query}"
        status, payload = _get_dispatcher().dispatch(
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
        )
except ImportError:
    app = None
