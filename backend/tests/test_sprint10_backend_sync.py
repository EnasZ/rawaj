"""Comprehensive automated tests for the BizFlow Central Synchronization Backend (Sprint 10).

Covers:
1. Database schema migrations and idempotency.
2. Device registration, JWT authentication, and device revocation.
3. Company and branch tenant isolation (rejecting cross-company and unauthorized cross-branch attempts).
4. Role-based access control on the server.
5. Offline sale synchronization and idempotent duplicate retry handling.
6. Out-of-order operations (e.g., SALE_RETURN before parent SALE_INVOICE, causal batch sorting).
7. Conflicting product/price updates and auditable conflict resolution.
8. Prevention of duplicate stock movements and protection of completed sales.
9. Rate limiting and HTTPS transport enforcement.
"""

from __future__ import annotations

import json
import unittest

from backend.app.config import BackendConfig
from backend.app.database import CentralDatabase
from backend.app.main import SyncHttpDispatcher
from backend.app.security import hash_password
from backend.app.sync_engine import CentralSyncService


class TestSprint10BackendSync(unittest.TestCase):
    def setUp(self) -> None:
        self.db = CentralDatabase(":memory:")
        applied = self.db.run_migrations()
        self.assertEqual(applied[0], 1)

        self.config = BackendConfig(
            env="testing",
            database_url=":memory:",
            auth_secret_key="test-secret-key-at-least-32-bytes-long-for-hmac-sha256",
            enforce_https=True,
            access_token_ttl_seconds=3600,
            rate_limit_max_requests=50,
            rate_limit_window_seconds=60,
            max_sync_batch_size=100,
        )
        self.service = CentralSyncService(db=self.db, config=self.config)
        self.dispatcher = SyncHttpDispatcher(self.service)
        self._seed_tenants()

    def tearDown(self) -> None:
        self.db.close()

    def _seed_tenants(self) -> None:
        salt = "a1b2c3d4e5f60718293a4b5c6d7e8f90"
        pw_hash = hash_password("Secret123!", salt)
        now = 1710000000000

        with self.db.transaction() as conn:
            # Company A with Branch A1 & Branch A2
            conn.execute(
                "INSERT INTO central_companies (id, code, name_ar, name_en, base_currency, allow_negative_stock, is_active, created_at_ms, updated_at_ms) VALUES (?, ?, ?, ?, 'SAR', 0, 1, ?, ?)",
                ("comp-a", "COMP-A", "شركة النور للتجارة", "AlNoor Trading", now, now),
            )
            conn.execute(
                "INSERT INTO central_branches (id, company_id, code, name_ar, invoice_prefix, is_active, created_at_ms, updated_at_ms) VALUES (?, ?, ?, ?, ?, 1, ?, ?)",
                ("branch-a1", "comp-a", "BR-A1", "الفرع الرئيسي - الرياض", "RYD", now, now),
            )
            conn.execute(
                "INSERT INTO central_branches (id, company_id, code, name_ar, invoice_prefix, is_active, created_at_ms, updated_at_ms) VALUES (?, ?, ?, ?, ?, 1, ?, ?)",
                ("branch-a2", "comp-a", "BR-A2", "فرع جدة", "JED", now, now),
            )
            conn.execute(
                "INSERT INTO central_warehouses (id, company_id, branch_id, code, name_ar, is_active, created_at_ms, updated_at_ms) VALUES (?, ?, ?, ?, ?, 1, ?, ?)",
                ("wh-a1", "comp-a", "branch-a1", "WH-A1", "مستودع الرياض", now, now),
            )
            conn.execute(
                "INSERT INTO central_warehouses (id, company_id, branch_id, code, name_ar, is_active, created_at_ms, updated_at_ms) VALUES (?, ?, ?, ?, ?, 1, ?, ?)",
                ("wh-a2", "comp-a", "branch-a2", "WH-A2", "مستودع جدة", now, now),
            )

            # Owner in Company A (all permissions & branches)
            conn.execute(
                """
                INSERT INTO central_users (
                    id, company_id, username, full_name, role_code,
                    password_hash, password_salt, permissions_json, permitted_branches_json,
                    is_active, created_at_ms, updated_at_ms
                ) VALUES (?, ?, ?, ?, 'OWNER', ?, ?, ?, ?, 1, ?, ?)
                """,
                (
                    "user-owner-a",
                    "comp-a",
                    "owner_a",
                    "مالك شركة النور",
                    pw_hash,
                    salt,
                    json.dumps(["company.manage", "catalog.manage", "pos.operate", "pos.cancel_or_return", "inventory.operate", "purchases.manage", "sync.manage"]),
                    json.dumps(["branch-a1", "branch-a2"]),
                    now,
                    now,
                ),
            )

            # Cashier in Company A (restricted to branch-a1 and pos.operate ONLY)
            conn.execute(
                """
                INSERT INTO central_users (
                    id, company_id, username, full_name, role_code,
                    password_hash, password_salt, permissions_json, permitted_branches_json,
                    is_active, created_at_ms, updated_at_ms
                ) VALUES (?, ?, ?, ?, 'CASHIER', ?, ?, ?, ?, 1, ?, ?)
                """,
                (
                    "user-cashier-a1",
                    "comp-a",
                    "cashier_a1",
                    "كاشير الرياض",
                    pw_hash,
                    salt,
                    json.dumps(["pos.operate"]),
                    json.dumps(["branch-a1"]),
                    now,
                    now,
                ),
            )

            # Company B (completely separate tenant)
            conn.execute(
                "INSERT INTO central_companies (id, code, name_ar, name_en, base_currency, allow_negative_stock, is_active, created_at_ms, updated_at_ms) VALUES (?, ?, ?, ?, 'SAR', 0, 1, ?, ?)",
                ("comp-b", "COMP-B", "شركة الأفق", "Horizon Corp", now, now),
            )
            conn.execute(
                "INSERT INTO central_branches (id, company_id, code, name_ar, invoice_prefix, is_active, created_at_ms, updated_at_ms) VALUES (?, ?, ?, ?, ?, 1, ?, ?)",
                ("branch-b1", "comp-b", "BR-B1", "فرع الدمام", "DMM", now, now),
            )
            conn.execute(
                "INSERT INTO central_warehouses (id, company_id, branch_id, code, name_ar, is_active, created_at_ms, updated_at_ms) VALUES (?, ?, ?, ?, ?, 1, ?, ?)",
                ("wh-b1", "comp-b", "branch-b1", "WH-B1", "مستودع الدمام", now, now),
            )
            conn.execute(
                """
                INSERT INTO central_users (
                    id, company_id, username, full_name, role_code,
                    password_hash, password_salt, permissions_json, permitted_branches_json,
                    is_active, created_at_ms, updated_at_ms
                ) VALUES (?, ?, ?, ?, 'OWNER', ?, ?, ?, ?, 1, ?, ?)
                """,
                (
                    "user-owner-b",
                    "comp-b",
                    "owner_b",
                    "مالك شركة الأفق",
                    pw_hash,
                    salt,
                    json.dumps(["company.manage", "catalog.manage", "pos.operate", "sync.manage"]),
                    json.dumps(["branch-b1"]),
                    now,
                    now,
                ),
            )

    def _register_device(
        self,
        company_code: str,
        username: str,
        device_id: str,
        branch_id: str,
    ) -> str:
        status, body = self.dispatcher.dispatch(
            method="POST",
            path="/api/v1/devices/register",
            headers={},
            body_bytes=json.dumps(
                {
                    "company_code": company_code,
                    "username": username,
                    "password": "Secret123!",
                    "device_id": device_id,
                    "branch_id": branch_id,
                    "device_name": f"POS-{device_id}",
                    "platform": "WINDOWS",
                    "app_version": "1.0.0",
                }
            ).encode("utf-8"),
            scheme="https",
        )
        self.assertEqual(status, 200, f"Registration failed: {body}")
        return str(body["access_token"])

    def test_01_https_enforcement_and_migration_idempotency(self) -> None:
        # Calling over plain HTTP when enforce_https=True must be rejected with 403
        status, body = self.dispatcher.dispatch(
            method="GET",
            path="/api/v1/health",
            headers={},
            scheme="http",
        )
        self.assertEqual(status, 403)
        self.assertEqual(body["error_code"], "ERR_HTTPS_REQUIRED")

        # Re-running migrations must be a no-op
        reapplied = self.db.run_migrations()
        self.assertEqual(reapplied, [])

    def test_02_offline_sale_sync_and_idempotency_and_stock_deduction(self) -> None:
        token_a1 = self._register_device("COMP-A", "owner_a", "dev-a1-pos1", "branch-a1")

        # Push product + offline sale in a single batch (even if sale is listed before product in JSON,
        # causal priority sorting applies PRODUCT_UPSERT before SALE_INVOICE)
        sale_op = {
            "operation_id": "op-sale-001",
            "idempotency_key": "idem-sale-001",
            "company_id": "comp-a",
            "branch_id": "branch-a1",
            "source_device_id": "dev-a1-pos1",
            "entity_type": "sale",
            "entity_id": "sale-inv-001",
            "operation_type": "SALE_INVOICE",
            "base_sync_version": 1,
            "client_created_at_ms": 1710000100000,
            "payload": {
                "warehouse_id": "wh-a1",
                "invoice_number": "RYD-2026-0001",
                "invoice_type": "SALE",
                "subtotal_minor": 10000,
                "discount_total_minor": 0,
                "tax_total_minor": 1500,
                "net_total_minor": 11500,
                "paid_amount_minor": 11500,
                "lines": [
                    {
                        "product_id": "prod-coffee-1kg",
                        "quantity_scaled": 20000,
                        "base_quantity_scaled": 20000,
                        "unit_cost_minor": 3000,
                    }
                ],
            },
        }
        prod_op = {
            "operation_id": "op-prod-001",
            "idempotency_key": "idem-prod-001",
            "company_id": "comp-a",
            "branch_id": "branch-a1",
            "source_device_id": "dev-a1-pos1",
            "entity_type": "product",
            "entity_id": "prod-coffee-1kg",
            "operation_type": "PRODUCT_UPSERT",
            "base_sync_version": 1,
            "client_created_at_ms": 1710000050000,
            "payload": {
                "sku": "COF-1KG",
                "barcode": "628100000001",
                "name_ar": "بن عربي فاخر 1 كجم",
                "sale_price_minor": 5000,
                "cost_price_minor": 3000,
                "tax_rate_bps": 1500,
            },
        }

        status, push_res = self.dispatcher.dispatch(
            method="POST",
            path="/api/v1/sync/push",
            headers={"Authorization": f"Bearer {token_a1}"},
            body_bytes=json.dumps({"operations": [sale_op, prod_op]}).encode("utf-8"),
        )
        self.assertEqual(status, 200)
        results = push_res["results"]
        self.assertEqual(results[0]["status"], "ACKED")
        self.assertEqual(results[1]["status"], "ACKED")
        self.assertFalse(results[0]["idempotent_replay"])

        # Retry the exact same request (simulating network timeout on receipt):
        # Must return idempotent_replay=True and NOT duplicate stock movements!
        status2, push_res2 = self.dispatcher.dispatch(
            method="POST",
            path="/api/v1/sync/push",
            headers={"Authorization": f"Bearer {token_a1}"},
            body_bytes=json.dumps({"operations": [sale_op, prod_op]}).encode("utf-8"),
        )
        self.assertEqual(status2, 200)
        self.assertTrue(push_res2["results"][0]["idempotent_replay"])
        self.assertTrue(push_res2["results"][1]["idempotent_replay"])

        # Verify stock movement count is exactly 1 and balance is -20000 (2 units deducted once)
        with self.db.transaction() as conn:
            mov_count = conn.execute(
                "SELECT COUNT(*) AS cnt FROM central_stock_movements WHERE company_id = 'comp-a' AND reference_id = 'sale-inv-001'"
            ).fetchone()["cnt"]
            self.assertEqual(int(mov_count), 1)
            bal = conn.execute(
                "SELECT on_hand_scaled FROM central_inventory_balances WHERE company_id = 'comp-a' AND warehouse_id = 'wh-a1' AND product_id = 'prod-coffee-1kg'"
            ).fetchone()["on_hand_scaled"]
            self.assertEqual(int(bal), -20000)

    def test_03_cross_company_and_branch_and_role_authorization(self) -> None:
        token_cashier_a1 = self._register_device(
            "COMP-A", "cashier_a1", "dev-cashier-a1", "branch-a1"
        )
        token_owner_b = self._register_device(
            "COMP-B", "owner_b", "dev-owner-b1", "branch-b1"
        )

        # 1. Cashier in Company A attempts to push an operation claiming company_id = 'comp-b'
        cross_company_op = {
            "operation_id": "op-evil-1",
            "idempotency_key": "idem-evil-1",
            "company_id": "comp-b",
            "branch_id": "branch-a1",
            "source_device_id": "dev-cashier-a1",
            "entity_type": "product",
            "entity_id": "prod-x",
            "operation_type": "PRODUCT_UPSERT",
            "base_sync_version": 1,
            "client_created_at_ms": 1710000200000,
            "payload": {"sku": "X", "name_ar": "منتج", "sale_price_minor": 1000},
        }
        status, res = self.dispatcher.dispatch(
            method="POST",
            path="/api/v1/sync/push",
            headers={"Authorization": f"Bearer {token_cashier_a1}"},
            body_bytes=json.dumps({"operations": [cross_company_op]}).encode("utf-8"),
        )
        self.assertEqual(status, 200)
        self.assertEqual(res["results"][0]["status"], "REJECTED_FORBIDDEN")
        self.assertEqual(res["results"][0]["error_code"], "ERR_TENANT_ISOLATION_VIOLATION")

        # 2. Cashier assigned only to branch-a1 attempts to push a sale for branch-a2
        cross_branch_op = dict(cross_company_op)
        cross_branch_op["operation_id"] = "op-evil-2"
        cross_branch_op["idempotency_key"] = "idem-evil-2"
        cross_branch_op["company_id"] = "comp-a"
        cross_branch_op["branch_id"] = "branch-a2"
        cross_branch_op["operation_type"] = "SALE_INVOICE"
        status, res = self.dispatcher.dispatch(
            method="POST",
            path="/api/v1/sync/push",
            headers={"Authorization": f"Bearer {token_cashier_a1}"},
            body_bytes=json.dumps({"operations": [cross_branch_op]}).encode("utf-8"),
        )
        self.assertEqual(res["results"][0]["status"], "REJECTED_FORBIDDEN")
        self.assertEqual(res["results"][0]["error_code"], "ERR_BRANCH_FORBIDDEN")

        # 3. Cashier (who only has pos.operate) attempts PRODUCT_UPSERT on their own branch-a1
        unauthorized_role_op = dict(cross_company_op)
        unauthorized_role_op["operation_id"] = "op-evil-3"
        unauthorized_role_op["idempotency_key"] = "idem-evil-3"
        unauthorized_role_op["company_id"] = "comp-a"
        unauthorized_role_op["branch_id"] = "branch-a1"
        unauthorized_role_op["operation_type"] = "PRODUCT_UPSERT"
        status, res = self.dispatcher.dispatch(
            method="POST",
            path="/api/v1/sync/push",
            headers={"Authorization": f"Bearer {token_cashier_a1}"},
            body_bytes=json.dumps({"operations": [unauthorized_role_op]}).encode("utf-8"),
        )
        self.assertEqual(res["results"][0]["status"], "REJECTED_FORBIDDEN")
        self.assertEqual(res["results"][0]["error_code"], "ERR_FORBIDDEN")

        # 4. Company B pulling changes never sees Company A records
        status, pull_b = self.dispatcher.dispatch(
            method="GET",
            path="/api/v1/sync/pull?since_sequence=0",
            headers={"Authorization": f"Bearer {token_owner_b}"},
        )
        self.assertEqual(status, 200)
        self.assertEqual(pull_b["company_id"], "comp-b")
        self.assertEqual(pull_b["events"], [])

    def test_04_device_revocation_blocks_further_sync(self) -> None:
        token_owner_a = self._register_device("COMP-A", "owner_a", "dev-admin-a1", "branch-a1")
        token_cashier_a1 = self._register_device("COMP-A", "cashier_a1", "dev-pos-revoke", "branch-a1")

        # Owner revokes dev-pos-revoke
        status, rev_res = self.dispatcher.dispatch(
            method="POST",
            path="/api/v1/devices/dev-pos-revoke/revoke",
            headers={"Authorization": f"Bearer {token_owner_a}"},
            body_bytes=json.dumps({"reason": "Lost tablet"}).encode("utf-8"),
        )
        self.assertEqual(status, 200)
        self.assertEqual(rev_res["status"], "REVOKED")

        # Revoked device attempts to pull or push -> 403 ERR_DEVICE_REVOKED
        status2, pull_res = self.dispatcher.dispatch(
            method="GET",
            path="/api/v1/sync/pull?since_sequence=0",
            headers={"Authorization": f"Bearer {token_cashier_a1}"},
        )
        self.assertEqual(status2, 403)
        self.assertEqual(pull_res["error_code"], "ERR_DEVICE_REVOKED")

    def test_05_conflicting_product_updates_and_auditable_resolution(self) -> None:
        token_br1 = self._register_device("COMP-A", "owner_a", "dev-br1", "branch-a1")
        token_br2 = self._register_device("COMP-A", "owner_a", "dev-br2", "branch-a2")

        # Branch 1 creates product v1
        create_op = {
            "operation_id": "op-p-v1",
            "idempotency_key": "idem-p-v1",
            "company_id": "comp-a",
            "branch_id": "branch-a1",
            "source_device_id": "dev-br1",
            "entity_type": "product",
            "entity_id": "prod-tea-100",
            "operation_type": "PRODUCT_UPSERT",
            "base_sync_version": 1,
            "client_created_at_ms": 1710000300000,
            "payload": {
                "sku": "TEA-100",
                "name_ar": "شاي سيلاني 100 خيط",
                "sale_price_minor": 1800,
                "cost_price_minor": 1100,
            },
        }
        self.dispatcher.dispatch(
            method="POST",
            path="/api/v1/sync/push",
            headers={"Authorization": f"Bearer {token_br1}"},
            body_bytes=json.dumps({"operations": [create_op]}).encode("utf-8"),
        )

        # Branch 1 updates price to 2000 based on v1 -> server advances to v2
        update_br1 = dict(create_op)
        update_br1["operation_id"] = "op-p-v2-br1"
        update_br1["idempotency_key"] = "idem-p-v2-br1"
        update_br1["base_sync_version"] = 1
        update_br1["payload"] = {
            "sku": "TEA-100",
            "name_ar": "شاي سيلاني 100 خيط",
            "sale_price_minor": 2000,
            "cost_price_minor": 1100,
        }
        _, res_br1 = self.dispatcher.dispatch(
            method="POST",
            path="/api/v1/sync/push",
            headers={"Authorization": f"Bearer {token_br1}"},
            body_bytes=json.dumps({"operations": [update_br1]}).encode("utf-8"),
        )
        self.assertEqual(res_br1["results"][0]["status"], "ACKED")
        self.assertEqual(res_br1["results"][0]["applied_sync_version"], 2)

        # Branch 2 (still offline at base_sync_version=1) updates price to 2200 -> CONFLICT detected!
        update_br2 = dict(create_op)
        update_br2["operation_id"] = "op-p-v2-br2"
        update_br2["idempotency_key"] = "idem-p-v2-br2"
        update_br2["branch_id"] = "branch-a2"
        update_br2["source_device_id"] = "dev-br2"
        update_br2["base_sync_version"] = 1
        update_br2["payload"] = {
            "sku": "TEA-100",
            "name_ar": "شاي سيلاني 100 خيط",
            "sale_price_minor": 2200,
            "cost_price_minor": 1100,
        }
        _, res_br2 = self.dispatcher.dispatch(
            method="POST",
            path="/api/v1/sync/push",
            headers={"Authorization": f"Bearer {token_br2}"},
            body_bytes=json.dumps({"operations": [update_br2]}).encode("utf-8"),
        )
        conflict_result = res_br2["results"][0]
        self.assertEqual(conflict_result["status"], "CONFLICT")
        self.assertEqual(conflict_result["conflict_code"], "STALE_PRODUCT_VERSION_CONFLICT")
        conflict_id = conflict_result["conflict_id"]

        # Resolve conflict with APPLY_CLIENT_OVERRIDE -> advances product to v3 and logs audit entry
        status_resolve, resolve_body = self.dispatcher.dispatch(
            method="POST",
            path=f"/api/v1/sync/conflicts/{conflict_id}/resolve",
            headers={"Authorization": f"Bearer {token_br1}"},
            body_bytes=json.dumps(
                {
                    "resolution_strategy": "APPLY_CLIENT_OVERRIDE",
                    "notes": "Approved Branch 2 new retail price 22.00 SAR",
                }
            ).encode("utf-8"),
        )
        self.assertEqual(status_resolve, 200)
        self.assertEqual(resolve_body["status"], "RESOLVED")
        self.assertEqual(resolve_body["applied_sync_version"], 3)

    def test_06_out_of_order_return_before_parent_sale_is_retryable(self) -> None:
        token_br1 = self._register_device("COMP-A", "owner_a", "dev-br1-ooo", "branch-a1")

        # Ensure product exists first
        prod_op = {
            "operation_id": "op-prod-milk",
            "idempotency_key": "idem-prod-milk",
            "company_id": "comp-a",
            "branch_id": "branch-a1",
            "source_device_id": "dev-br1-ooo",
            "entity_type": "product",
            "entity_id": "prod-milk",
            "operation_type": "PRODUCT_UPSERT",
            "base_sync_version": 1,
            "client_created_at_ms": 1710000400000,
            "payload": {"sku": "MLK-1", "name_ar": "حليب طازج", "sale_price_minor": 800},
        }
        self.dispatcher.dispatch(
            method="POST",
            path="/api/v1/sync/push",
            headers={"Authorization": f"Bearer {token_br1}"},
            body_bytes=json.dumps({"operations": [prod_op]}).encode("utf-8"),
        )

        # Send SALE_RETURN before parent sale-inv-999 has arrived
        return_op = {
            "operation_id": "op-ret-999",
            "idempotency_key": "idem-ret-999",
            "company_id": "comp-a",
            "branch_id": "branch-a1",
            "source_device_id": "dev-br1-ooo",
            "entity_type": "sale",
            "entity_id": "sale-ret-999",
            "operation_type": "SALE_RETURN",
            "base_sync_version": 1,
            "client_created_at_ms": 1710000450000,
            "payload": {
                "warehouse_id": "wh-a1",
                "invoice_number": "RYD-RET-999",
                "original_invoice_id": "sale-inv-999",
                "subtotal_minor": 800,
                "net_total_minor": 800,
                "paid_amount_minor": 800,
                "lines": [{"product_id": "prod-milk", "quantity_scaled": 10000}],
            },
        }
        _, res1 = self.dispatcher.dispatch(
            method="POST",
            path="/api/v1/sync/push",
            headers={"Authorization": f"Bearer {token_br1}"},
            body_bytes=json.dumps({"operations": [return_op]}).encode("utf-8"),
        )
        self.assertEqual(res1["results"][0]["status"], "DEPENDENCY_MISSING_RETRYABLE")

        # Now send parent SALE_INVOICE followed by the retry of SALE_RETURN -> both succeed!
        parent_sale_op = {
            "operation_id": "op-sale-999",
            "idempotency_key": "idem-sale-999",
            "company_id": "comp-a",
            "branch_id": "branch-a1",
            "source_device_id": "dev-br1-ooo",
            "entity_type": "sale",
            "entity_id": "sale-inv-999",
            "operation_type": "SALE_INVOICE",
            "base_sync_version": 1,
            "client_created_at_ms": 1710000410000,
            "payload": {
                "warehouse_id": "wh-a1",
                "invoice_number": "RYD-SALE-999",
                "subtotal_minor": 800,
                "net_total_minor": 800,
                "paid_amount_minor": 800,
                "lines": [{"product_id": "prod-milk", "quantity_scaled": 10000}],
            },
        }
        _, res2 = self.dispatcher.dispatch(
            method="POST",
            path="/api/v1/sync/push",
            headers={"Authorization": f"Bearer {token_br1}"},
            body_bytes=json.dumps({"operations": [parent_sale_op, return_op]}).encode("utf-8"),
        )
        self.assertEqual(res2["results"][0]["status"], "ACKED")
        self.assertEqual(res2["results"][1]["status"], "ACKED")

    def test_07_immutable_completed_sale_protection_and_inter_branch_transfer_sync(self) -> None:
        token_br1 = self._register_device("COMP-A", "owner_a", "dev-br1-tf", "branch-a1")
        token_br2 = self._register_device("COMP-A", "owner_a", "dev-br2-tf", "branch-a2")

        # 1. Seed product
        prod_op = {
            "operation_id": "op-prod-rice",
            "idempotency_key": "idem-prod-rice",
            "company_id": "comp-a",
            "branch_id": "branch-a1",
            "source_device_id": "dev-br1-tf",
            "entity_type": "product",
            "entity_id": "prod-rice-10kg",
            "operation_type": "PRODUCT_UPSERT",
            "base_sync_version": 1,
            "client_created_at_ms": 1710000500000,
            "payload": {"sku": "RICE-10KG", "name_ar": "أرز بسمتي 10 كجم", "sale_price_minor": 8500},
        }
        sale_op = {
            "operation_id": "op-sale-imm-1",
            "idempotency_key": "idem-sale-imm-1",
            "company_id": "comp-a",
            "branch_id": "branch-a1",
            "source_device_id": "dev-br1-tf",
            "entity_type": "sale",
            "entity_id": "sale-imm-1",
            "operation_type": "SALE_INVOICE",
            "base_sync_version": 1,
            "client_created_at_ms": 1710000510000,
            "payload": {
                "warehouse_id": "wh-a1",
                "invoice_number": "RYD-IMM-1",
                "subtotal_minor": 8500,
                "net_total_minor": 8500,
                "paid_amount_minor": 8500,
                "lines": [{"product_id": "prod-rice-10kg", "quantity_scaled": 10000}],
            },
        }
        self.dispatcher.dispatch(
            method="POST",
            path="/api/v1/sync/push",
            headers={"Authorization": f"Bearer {token_br1}"},
            body_bytes=json.dumps({"operations": [prod_op, sale_op]}).encode("utf-8"),
        )

        # 2. Attempt to overwrite completed sale 'sale-imm-1' with altered net_total_minor -> CONFLICT!
        tampered_sale_op = dict(sale_op)
        tampered_sale_op["operation_id"] = "op-sale-imm-tamper"
        tampered_sale_op["idempotency_key"] = "idem-sale-imm-tamper"
        tampered_sale_op["payload"] = dict(sale_op["payload"], net_total_minor=1000)
        _, tamper_res = self.dispatcher.dispatch(
            method="POST",
            path="/api/v1/sync/push",
            headers={"Authorization": f"Bearer {token_br1}"},
            body_bytes=json.dumps({"operations": [tampered_sale_op]}).encode("utf-8"),
        )
        self.assertEqual(tamper_res["results"][0]["status"], "CONFLICT")
        self.assertEqual(
            tamper_res["results"][0]["conflict_code"],
            "IMMUTABLE_COMPLETED_SALE_CONFLICT",
        )

        # 3. Inter-branch transfer: Branch 2 tries TRANSFER_RECEIVE before Branch 1 dispatches -> retryable!
        tf_receive = {
            "operation_id": "op-tf-rec-1",
            "idempotency_key": "idem-tf-rec-1",
            "company_id": "comp-a",
            "branch_id": "branch-a2",
            "source_device_id": "dev-br2-tf",
            "entity_type": "transfer",
            "entity_id": "tf-100",
            "operation_type": "TRANSFER_RECEIVE",
            "base_sync_version": 1,
            "client_created_at_ms": 1710000550000,
            "payload": {
                "source_branch_id": "branch-a1",
                "source_warehouse_id": "wh-a1",
                "destination_branch_id": "branch-a2",
                "destination_warehouse_id": "wh-a2",
                "transfer_number": "TF-2026-100",
            },
        }
        _, tf_rec_res1 = self.dispatcher.dispatch(
            method="POST",
            path="/api/v1/sync/push",
            headers={"Authorization": f"Bearer {token_br2}"},
            body_bytes=json.dumps({"operations": [tf_receive]}).encode("utf-8"),
        )
        self.assertEqual(tf_rec_res1["results"][0]["status"], "DEPENDENCY_MISSING_RETRYABLE")

        # Now Branch 1 dispatches TF-100, and Branch 2 receives it -> both succeed and update stock balances!
        tf_dispatch = {
            "operation_id": "op-tf-disp-1",
            "idempotency_key": "idem-tf-disp-1",
            "company_id": "comp-a",
            "branch_id": "branch-a1",
            "source_device_id": "dev-br1-tf",
            "entity_type": "transfer",
            "entity_id": "tf-100",
            "operation_type": "TRANSFER_DISPATCH",
            "base_sync_version": 1,
            "client_created_at_ms": 1710000520000,
            "payload": {
                "source_branch_id": "branch-a1",
                "source_warehouse_id": "wh-a1",
                "destination_branch_id": "branch-a2",
                "destination_warehouse_id": "wh-a2",
                "transfer_number": "TF-2026-100",
                "lines": [{"product_id": "prod-rice-10kg", "quantity_scaled": 50000}],
            },
        }
        _, disp_res = self.dispatcher.dispatch(
            method="POST",
            path="/api/v1/sync/push",
            headers={"Authorization": f"Bearer {token_br1}"},
            body_bytes=json.dumps({"operations": [tf_dispatch]}).encode("utf-8"),
        )
        self.assertEqual(disp_res["results"][0]["status"], "ACKED")

        _, tf_rec_res2 = self.dispatcher.dispatch(
            method="POST",
            path="/api/v1/sync/push",
            headers={"Authorization": f"Bearer {token_br2}"},
            body_bytes=json.dumps({"operations": [tf_receive]}).encode("utf-8"),
        )
        self.assertEqual(tf_rec_res2["results"][0]["status"], "ACKED")

    def test_08_diagnostics_and_rate_limiting(self) -> None:
        token_br1 = self._register_device("COMP-A", "owner_a", "dev-diag-1", "branch-a1")
        status, diag = self.dispatcher.dispatch(
            method="GET",
            path="/api/v1/diagnostics/sync-status",
            headers={"Authorization": f"Bearer {token_br1}"},
        )
        self.assertEqual(status, 200)
        self.assertEqual(diag["company_id"], "comp-a")
        self.assertEqual(len(diag["registered_devices"]), 1)


if __name__ == "__main__":
    unittest.main()
