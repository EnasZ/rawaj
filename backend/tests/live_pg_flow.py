"""End-to-end flow against a real PostgreSQL server.

Run from the repository root:

    BIZFLOW_DATABASE_URL=postgresql://... python3 backend/tests/live_pg_flow.py

Prints one line per step with the real HTTP status and the interesting fields of
the real response. Nothing here is mocked: it goes through SyncHttpDispatcher,
which is exactly what FastAPI calls.
"""

from __future__ import annotations

import json
import os
import sys
import time
import uuid
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))

from backend.app.config import BackendConfig  # noqa: E402
from backend.app.database import CentralDatabase  # noqa: E402
from backend.app.main import SyncHttpDispatcher  # noqa: E402
from backend.app.sync_engine import CentralSyncService  # noqa: E402

PASS = 0
FAIL = 0


def step(name: str, ok: bool, detail: str = "") -> None:
    global PASS, FAIL
    if ok:
        PASS += 1
        print(f"  PASS  {name}" + (f"  [{detail}]" if detail else ""))
    else:
        FAIL += 1
        print(f"  FAIL  {name}  [{detail}]")


def call(d, method, path, body=None, token=None, ip="203.0.113.7", proto="https"):
    headers = {"x-forwarded-proto": proto}
    if token:
        headers["authorization"] = f"Bearer {token}"
    raw = b"" if body is None else json.dumps(body).encode()
    status, payload = d.dispatch(
        method=method,
        path=path,
        headers=headers,
        body_bytes=raw,
        scheme="https",
        client_ip=ip,
    )
    return status, payload


def main() -> int:
    dsn = os.environ.get("BIZFLOW_DATABASE_URL", "")
    if not dsn.startswith("postgres"):
        print("Refusing: BIZFLOW_DATABASE_URL must be a postgresql:// DSN.")
        return 2
    print(f"DSN: {dsn.split('?')[0]}  (real PostgreSQL)")

    config = BackendConfig(
        env="production",
        database_url=dsn,
        auth_secret_key="live-pg-flow-secret-key-0123456789abcdef",
        enforce_https=True,
        access_token_ttl_seconds=3600,
        rate_limit_max_requests=100000,
        rate_limit_window_seconds=60,
        max_sync_batch_size=250,
    )
    db = CentralDatabase(dsn)
    applied = db.run_migrations()
    print(f"migrations applied on this run: {applied} (empty means already at head)")
    svc = CentralSyncService(db=db, config=config)
    d = SyncHttpDispatcher(svc)

    company_code = os.environ["SEED_COMPANY_CODE"]
    username = os.environ["SEED_USERNAME"]
    password = os.environ["SEED_PASSWORD"]
    branch_id = os.environ["SEED_BRANCH_ID"]
    license_key = os.environ["SEED_LICENSE_KEY"]
    company_id = os.environ["SEED_COMPANY_ID"]

    now_ms = int(time.time() * 1000)
    device_id = f"dev_{uuid.uuid4().hex[:12]}"

    print("\n== 1. health ==")
    s, p = call(d, "GET", "/api/v1/health")
    step("health 200", s == 200 and p.get("status") == "ok", str(p)[:120])

    print("\n== 2. device registration ==")
    s, p = call(d, "POST", "/api/v1/devices/register", {
        "company_code": company_code, "username": username,
        "password": "wrong-password", "device_id": device_id,
        "branch_id": branch_id, "device_name": "POS-1",
    })
    step("wrong password -> 401", s == 401 and p.get("error_code") == "ERR_AUTH_FAILED", f"{s} {p.get('error_code')}")

    s, p = call(d, "POST", "/api/v1/devices/register", {
        "company_code": company_code, "username": username,
        "password": password, "device_id": device_id,
        "branch_id": "br_does_not_exist", "device_name": "POS-1",
    })
    step("unknown branch -> 403", s == 403 and p.get("error_code") == "ERR_INVALID_BRANCH", f"{s} {p.get('error_code')}")

    s, p = call(d, "POST", "/api/v1/devices/register", {
        "company_code": company_code, "username": username,
        "password": password, "device_id": device_id,
        "branch_id": branch_id, "device_name": "POS-1",
        "platform": "WINDOWS", "app_version": "1.0.0",
    })
    token = p.get("access_token", "")
    prefix_a = p.get("invoice_prefix", "")
    step("register 200 + token", s == 200 and len(token) > 100, f"{s} token_len={len(token)}")
    step("registration returns an invoice_prefix", bool(prefix_a) and len(prefix_a) == 4, f"prefix={prefix_a!r}")

    device_b = f"dev_{uuid.uuid4().hex[:12]}"
    s, p = call(d, "POST", "/api/v1/devices/register", {
        "company_code": company_code, "username": username,
        "password": password, "device_id": device_b,
        "branch_id": branch_id, "device_name": "POS-2",
    })
    prefix_b = p.get("invoice_prefix", "")
    token_b = p.get("access_token", "")
    step("second device gets a different prefix", s == 200 and prefix_b and prefix_b != prefix_a,
         f"{prefix_a} vs {prefix_b}")

    s, p = call(d, "POST", "/api/v1/devices/register", {
        "company_code": company_code, "username": username,
        "password": password, "device_id": device_id,
        "branch_id": branch_id, "device_name": "POS-1",
    })
    step("prefix is stable across re-registration", p.get("invoice_prefix") == prefix_a,
         f"{prefix_a} -> {p.get('invoice_prefix')}")
    token = p.get("access_token", "")

    print("\n== 3. auth guards ==")
    s, p = call(d, "GET", "/api/v1/diagnostics/sync-status", token="garbage")
    step("garbage token -> 401", s == 401, f"{s} {p.get('error_code')}")

    s, p = call(d, "GET", "/api/v1/diagnostics/sync-status", token=token, proto="http")
    step("plain http -> 403 (enforce_https)", s == 403 and p.get("error_code") == "ERR_HTTPS_REQUIRED", f"{s} {p.get('error_code')}")

    print("\n== 4. sync push: product + sale ==")
    product_id = f"prod_{uuid.uuid4().hex[:8]}"
    warehouse_id = os.environ["SEED_WAREHOUSE_ID"]

    push = {"operations": [{
        "operation_id": f"op_{uuid.uuid4().hex}",
        "idempotency_key": f"idem_{uuid.uuid4().hex}",
        "company_id": company_id,
        "branch_id": branch_id,
        "source_device_id": device_id,
        "entity_type": "product",
        "entity_id": product_id,
        "operation_type": "PRODUCT_UPSERT",
        "base_sync_version": 1,
        "client_created_at_ms": now_ms,
        "payload": {"sku": "SKU-1", "name_ar": "قهوة تركي", "sale_price_minor": 4500,
                    "cost_price_minor": 2000, "tax_rate_bps": 1400},
    }]}
    s, p = call(d, "POST", "/api/v1/sync/push", push, token)
    r = (p.get("results") or [{}])[0]
    step("PRODUCT_UPSERT ACKED", s == 200 and r.get("status") == "ACKED", f"{s} {r.get('status')} seq={r.get('server_sequence')}")
    first_seq = r.get("server_sequence")

    sale_id = f"sale_{uuid.uuid4().hex[:8]}"
    sale_idem = f"idem_sale_{uuid.uuid4().hex[:8]}"
    sale_op = {
        "operation_id": f"op_{uuid.uuid4().hex}",
        "idempotency_key": sale_idem,
        "company_id": company_id,
        "branch_id": branch_id,
        "source_device_id": device_id,
        "entity_type": "sale",
        "entity_id": sale_id,
        "operation_type": "SALE_INVOICE",
        "base_sync_version": 1,
        "client_created_at_ms": now_ms + 10,
        "payload": {
            "warehouse_id": warehouse_id, "invoice_number": "INV-1001",
            "subtotal_minor": 9000, "tax_total_minor": 1260, "net_total_minor": 10260,
            "paid_amount_minor": 10260, "payment_status": "PAID",
            "lines": [{"product_id": product_id, "quantity_scaled": 20000,
                       "unit_price_minor": 4500, "unit_cost_minor": 2000}],
        },
    }
    s, p = call(d, "POST", "/api/v1/sync/push", {"operations": [sale_op]}, token)
    r = (p.get("results") or [{}])[0]
    step("SALE_INVOICE ACKED", s == 200 and r.get("status") == "ACKED", f"{s} {r.get('status')} seq={r.get('server_sequence')}")

    print("\n== 5. idempotency: same operation twice ==")
    s, p = call(d, "POST", "/api/v1/sync/push", {"operations": [sale_op]}, token)
    r = (p.get("results") or [{}])[0]
    step("replay returns idempotent_replay", r.get("idempotent_replay") is True, f"{r.get('status')} replay={r.get('idempotent_replay')}")

    print("\n== 6. money integrity: client-supplied total ==", end="")
    print()
    cheap_id = f"sale_{uuid.uuid4().hex[:8]}"
    s, p = call(d, "POST", "/api/v1/sync/push", {"operations": [{
        "operation_id": f"op_{uuid.uuid4().hex}",
        "idempotency_key": f"idem_{uuid.uuid4().hex}",
        "company_id": company_id, "branch_id": branch_id,
        "source_device_id": device_id, "entity_type": "sale",
        "entity_id": cheap_id, "operation_type": "SALE_INVOICE",
        "base_sync_version": 1, "client_created_at_ms": now_ms + 20,
        "payload": {
            "warehouse_id": warehouse_id, "invoice_number": "INV-1002",
            "subtotal_minor": 0, "tax_total_minor": 0, "net_total_minor": 0,
            "paid_amount_minor": 0, "payment_status": "PAID",
            "lines": [{"product_id": product_id, "quantity_scaled": 50000,
                       "unit_price_minor": 4500, "unit_cost_minor": 2000}],
        },
    }]}, token)
    r = (p.get("results") or [{}])[0]
    step("zero-total sale with priced lines is rejected", r.get("status") != "ACKED", f"{r.get('status')} {r.get('error_code')}")

    print("\n== 6b. invoice numbering: duplicate is refused ==")
    s, p = call(d, "POST", "/api/v1/sync/push", {"operations": [{
        "operation_id": f"op_{uuid.uuid4().hex}",
        "idempotency_key": f"idem_{uuid.uuid4().hex}",
        "company_id": company_id, "branch_id": branch_id,
        "source_device_id": device_b, "entity_type": "sale",
        "entity_id": f"sale_{uuid.uuid4().hex[:8]}", "operation_type": "SALE_INVOICE",
        "base_sync_version": 1, "client_created_at_ms": now_ms + 30,
        "payload": {
            "warehouse_id": warehouse_id, "invoice_number": "INV-1001",
            "subtotal_minor": 9000, "tax_total_minor": 1260, "net_total_minor": 10260,
            "paid_amount_minor": 10260,
            "lines": [{"product_id": product_id, "quantity_scaled": 20000,
                       "unit_price_minor": 4500}],
        },
    }]}, token_b)
    r = (p.get("results") or [{}])[0]
    step("duplicate invoice number -> REJECTED_CONFLICT",
         r.get("status") == "REJECTED_CONFLICT" and r.get("error_code") == "ERR_DUPLICATE_INVOICE_NUMBER",
         f"{r.get('status')} {r.get('error_code')}")

    s, p = call(d, "POST", "/api/v1/sync/push", {"operations": [{
        "operation_id": f"op_{uuid.uuid4().hex}",
        "idempotency_key": f"idem_{uuid.uuid4().hex}",
        "company_id": company_id, "branch_id": branch_id,
        "source_device_id": device_b, "entity_type": "sale",
        "entity_id": f"sale_{uuid.uuid4().hex[:8]}", "operation_type": "SALE_INVOICE",
        "base_sync_version": 1, "client_created_at_ms": now_ms + 40,
        "payload": {
            "warehouse_id": warehouse_id, "invoice_number": f"{prefix_b}-000001",
            "subtotal_minor": 4500, "tax_total_minor": 630, "net_total_minor": 5130,
            "paid_amount_minor": 5130,
            "lines": [{"product_id": product_id, "quantity_scaled": 10000,
                       "unit_price_minor": 4500}],
        },
    }]}, token_b)
    r = (p.get("results") or [{}])[0]
    step("prefixed number from the second device is accepted", r.get("status") == "ACKED",
         f"{r.get('status')} {r.get('error_code')}")

    with db.transaction() as conn:
        row = conn.execute(
            "SELECT COUNT(*) AS n FROM central_sales_invoices WHERE company_id = ? AND invoice_number = ?",
            (company_id, "INV-1001"),
        ).fetchone()
    step("only one document holds INV-1001", int(row["n"]) == 1, f"count={row['n']}")

    print("\n== 7. inventory balance after 3 sold units ==")
    with db.transaction() as conn:
        row = conn.execute(
            "SELECT on_hand_scaled FROM central_inventory_balances WHERE company_id = ? AND warehouse_id = ? AND product_id = ?",
            (company_id, warehouse_id, product_id),
        ).fetchone()
    on_hand = int(row["on_hand_scaled"]) if row else None
    step("stock reflects the sales (-30000)", on_hand == -30000, f"on_hand_scaled={on_hand}")

    print("\n== 7b. purchase invoices share the number space ==")
    def purchase_op(number, dev, tok_entity):
        return {
            "operation_id": f"op_{uuid.uuid4().hex}",
            "idempotency_key": f"idem_{uuid.uuid4().hex}",
            "company_id": company_id, "branch_id": branch_id,
            "source_device_id": dev, "entity_type": "purchase",
            "entity_id": tok_entity, "operation_type": "PURCHASE_RECEIPT",
            "base_sync_version": 1, "client_created_at_ms": now_ms + 50,
            "payload": {
                "warehouse_id": warehouse_id, "supplier_id": "sup-local-1",
                "invoice_number": number, "net_total_minor": 25000,
                "lines": [{"product_id": product_id, "quantity_scaled": 50000,
                           "unit_cost_minor": 500}],
            },
        }

    s, p = call(d, "POST", "/api/v1/sync/push",
                {"operations": [purchase_op(f"{prefix_a}-000002", device_id, f"pur_{uuid.uuid4().hex[:8]}")]},
                token)
    r = (p.get("results") or [{}])[0]
    step("purchase with the device prefix is accepted", r.get("status") == "ACKED",
         f"{r.get('status')} {r.get('error_code')}")

    s, p = call(d, "POST", "/api/v1/sync/push",
                {"operations": [purchase_op(f"{prefix_a}-000002", device_id, f"pur_{uuid.uuid4().hex[:8]}")]},
                token)
    r = (p.get("results") or [{}])[0]
    step("second purchase with the same number -> REJECTED_CONFLICT",
         r.get("status") == "REJECTED_CONFLICT" and r.get("error_code") == "ERR_DUPLICATE_INVOICE_NUMBER",
         f"{r.get('status')} {r.get('error_code')}")

    s, p = call(d, "POST", "/api/v1/sync/push",
                {"operations": [purchase_op("INV-1001", device_id, f"pur_{uuid.uuid4().hex[:8]}")]},
                token)
    r = (p.get("results") or [{}])[0]
    step("purchase reusing a sale's number -> REJECTED_CONFLICT",
         r.get("status") == "REJECTED_CONFLICT" and r.get("error_code") == "ERR_DUPLICATE_INVOICE_NUMBER",
         f"{r.get('status')} {r.get('error_code')}")

    s, p = call(d, "POST", "/api/v1/sync/push", {"operations": [{
        "operation_id": f"op_{uuid.uuid4().hex}",
        "idempotency_key": f"idem_{uuid.uuid4().hex}",
        "company_id": company_id, "branch_id": branch_id,
        "source_device_id": device_id, "entity_type": "sale",
        "entity_id": f"sale_{uuid.uuid4().hex[:8]}", "operation_type": "SALE_INVOICE",
        "base_sync_version": 1, "client_created_at_ms": now_ms + 60,
        "payload": {
            "warehouse_id": warehouse_id, "invoice_number": f"{prefix_a}-000002",
            "subtotal_minor": 4500, "tax_total_minor": 630, "net_total_minor": 5130,
            "paid_amount_minor": 5130,
            "lines": [{"product_id": product_id, "quantity_scaled": 10000,
                       "unit_price_minor": 4500}],
        },
    }]}, token)
    r = (p.get("results") or [{}])[0]
    step("sale reusing a purchase's number -> REJECTED_CONFLICT",
         r.get("status") == "REJECTED_CONFLICT" and r.get("error_code") == "ERR_DUPLICATE_INVOICE_NUMBER",
         f"{r.get('status')} {r.get('error_code')}")

    with db.transaction() as conn:
        row = conn.execute(
            "SELECT COUNT(*) AS n FROM central_purchases WHERE company_id = ?", (company_id,)
        ).fetchone()
    step("only one purchase row was stored", int(row["n"]) == 1, f"count={row['n']}")

    print("\n== 8. pull ==")
    s, p = call(d, "GET", "/api/v1/sync/pull?since_sequence=0&limit=50", token=token)
    events = p.get("events") or []
    step("pull returns events", s == 200 and len(events) >= 2, f"{s} events={len(events)} cursor={p.get('next_cursor_sequence')}")

    s, p = call(d, "GET", "/api/v1/sync/pull?since_sequence=999999&limit=50", token=token)
    step("pull past the end returns 0 events", s == 200 and len(p.get("events") or []) == 0, f"{s} events={len(p.get('events') or [])}")

    print("\n== 9. publish menu ==")
    slug = f"rawaj-{uuid.uuid4().hex[:6]}"
    s, p = call(d, "POST", "/api/v1/emenus/publish", {
        "menu": {
            "slug": slug, "name_ar": "قهوة الرواق", "branch_id": branch_id,
            "is_published": True, "accepts_orders": True, "tax_bps": 1400,
            "currency_code": "EGP",
            "sections": [{"id": "hot", "name_ar": "ساخن", "sort_order": 1, "items": [
                {"id": "esp", "name_ar": "إسبريسو", "price_minor": 3000, "is_available": True},
                {"id": "lat", "name_ar": "لاتيه", "price_minor": 4500, "is_available": True},
            ]}],
        }
    }, token)
    step("publish 200", s == 200 and p.get("is_published") is True, f"{s} {p.get('public_path')}")

    print("\n== 10. public menu (no token) ==")
    s, p = call(d, "GET", f"/api/v1/public/menu/{slug}", ip="198.51.100.9")
    sections = p.get("sections") or []
    n_items = sum(len(x.get("items") or []) for x in sections)
    step("public menu 200 with 2 items", s == 200 and n_items == 2, f"{s} sections={len(sections)} items={n_items}")
    item_id = sections[0]["items"][0]["id"] if n_items else ""
    step("public item price comes from the DB", sections and sections[0]["items"][0]["price_minor"] == 3000,
         f"price={sections[0]['items'][0]['price_minor'] if n_items else 'n/a'}")

    print("\n== 11. public order + idempotency ==")
    ext_ref = f"cart_{uuid.uuid4().hex[:10]}"
    order_body = {
        "external_ref": ext_ref, "customer_name": "سارة", "customer_phone": "01000000000",
        "order_type": "TAKEAWAY", "items": [{"item_id": item_id, "quantity": 2}],
    }
    s, p = call(d, "POST", f"/api/v1/public/menu/{slug}/orders", order_body, ip="198.51.100.9")
    total = p.get("total_minor")
    step("order 200, total computed server-side", s == 200 and total == 6840, f"{s} total={total} number={p.get('order_number')}")

    s, p = call(d, "POST", f"/api/v1/public/menu/{slug}/orders", order_body, ip="198.51.100.9")
    step("repeat external_ref -> duplicate=True, same order", s == 200 and p.get("duplicate") is True,
         f"{s} duplicate={p.get('duplicate')} number={p.get('order_number')}")

    s, p = call(d, "POST", f"/api/v1/public/menu/{slug}/orders",
                {**order_body, "external_ref": f"cart_{uuid.uuid4().hex[:10]}"}, ip="198.51.100.9")
    step("second cart gets a different order number", s == 200 and p.get("order_number") != "WEB-00001",
         f"{s} number={p.get('order_number')}")

    s, p = call(d, "POST", f"/api/v1/public/menu/{slug}/orders",
                {**order_body, "external_ref": f"x{uuid.uuid4().hex[:8]}",
                 "items": [{"item_id": item_id, "quantity": 1, "unit_price_minor": 1}]}, ip="198.51.100.9")
    step("client-supplied price is ignored", s == 200 and p.get("total_minor") == 3420, f"{s} total={p.get('total_minor')}")

    print("\n== 12. app pulls public orders ==")
    s, p = call(d, "GET", f"/api/v1/emenus/orders?slug={slug}&since_ms=0", token=token)
    step("app sees 3 orders", s == 200 and p.get("count") == 3, f"{s} count={p.get('count')}")

    print("\n== 13. licensing ==")
    prints = [f"fp_{uuid.uuid4().hex[:10]}" for _ in range(4)]
    for i, fp in enumerate(prints[:3]):
        s, p = call(d, "POST", "/api/v1/licensing/activate", {
            "company_id": company_id, "license_key": license_key,
            "device_fingerprint": fp, "device_name": f"PC-{i+1}",
        }, ip=f"203.0.113.{10+i}")
        step(f"activate seat {i+1}/3", s == 200 and p.get("seats_used") == i + 1,
             f"{s} used={p.get('seats_used')}/{p.get('seats_total')}")

    s, p = call(d, "POST", "/api/v1/licensing/activate", {
        "company_id": company_id, "license_key": license_key,
        "device_fingerprint": prints[3], "device_name": "PC-4",
    }, ip="203.0.113.14")
    step("4th seat -> 409 exhausted", s == 409 and p.get("error_code") == "ERR_LICENSE_SEATS_EXHAUSTED", f"{s} {p.get('error_code')}")

    s, p = call(d, "POST", "/api/v1/licensing/check-in", {
        "company_id": company_id, "device_fingerprint": prints[0], "app_version": "1.0.1",
    }, ip="203.0.113.10")
    step("check-in 200 ACTIVE", s == 200 and p.get("status") == "ACTIVE", f"{s} {p.get('status')} used={p.get('seats_used')}")

    s, p = call(d, "GET", f"/api/v1/licensing/devices?license_key={license_key}", token=token)
    step("list devices 3", s == 200 and len(p.get("devices") or []) == 3, f"{s} devices={len(p.get('devices') or [])}")

    s, p = call(d, "POST", "/api/v1/licensing/devices/revoke", {
        "license_key": license_key, "device_fingerprint": prints[0], "reason": "replaced",
    }, token=token)
    step("revoke 200", s == 200 and p.get("revoked_device_fingerprint") == prints[0], f"{s} used={p.get('seats_used')}")

    s, p = call(d, "POST", "/api/v1/licensing/check-in", {
        "company_id": company_id, "device_fingerprint": prints[0],
    }, ip="203.0.113.10")
    step("revoked device check-in reports REVOKED", s == 200 and p.get("status") == "REVOKED", f"{s} {p.get('status')}")

    s, p = call(d, "POST", "/api/v1/licensing/activate", {
        "company_id": company_id, "license_key": license_key,
        "device_fingerprint": prints[0], "device_name": "PC-1",
    }, ip="203.0.113.10")
    step("re-activation of a revoked device is refused", s == 200 and p.get("status") == "REVOKED",
         f"{s} {p.get('status')} msg={str(p.get('message'))[:40]}")

    s, p = call(d, "POST", "/api/v1/licensing/activate", {
        "company_id": company_id, "license_key": license_key,
        "device_fingerprint": prints[3], "device_name": "PC-4",
    }, ip="203.0.113.14")
    step("freed seat lets the 4th device in", s == 200 and p.get("seats_used") == 3, f"{s} used={p.get('seats_used')}")

    print("\n== 14. device revocation kills the token ==")
    s, p = call(d, "POST", f"/api/v1/devices/{device_id}/revoke", {"reason": "test"}, token)
    step("revoke own device 200", s == 200, f"{s} {p.get('status')}")

    s, p = call(d, "GET", "/api/v1/diagnostics/sync-status", token=token)
    step("revoked device token -> 403", s == 403 and p.get("error_code") == "ERR_DEVICE_REVOKED", f"{s} {p.get('error_code')}")

    s, p = call(d, "GET", "/api/v1/diagnostics/sync-status", token=token_b)
    prefixes = {d_["device_id"]: d_.get("invoice_prefix") for d_ in (p.get("registered_devices") or [])}
    step("diagnostics expose the device prefix", prefixes.get(device_b) == prefix_b, f"{prefixes.get(device_b)}")

    print("\n== 15. bad input does not 500 ==")
    s, p = call(d, "GET", "/api/v1/sync/pull?since_sequence=0&limit=abc", token=token)
    step("non-numeric limit -> 4xx, not 500", 400 <= s < 500, f"{s} {p.get('error_code')}")

    print(f"\nRESULT: {PASS} passed, {FAIL} failed")
    db.close()
    return 0 if FAIL == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
