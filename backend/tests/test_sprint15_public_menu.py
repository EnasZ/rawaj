"""Public e-menu API: the customer-facing surface.

Run from the repository root:

    python3 backend/tests/test_sprint15_public_menu.py
"""

from __future__ import annotations

import json
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))

from backend.app.config import BackendConfig  # noqa: E402
from backend.app.database import CentralDatabase  # noqa: E402
from backend.app.main import SyncHttpDispatcher  # noqa: E402
from backend.app.sync_engine import CentralSyncService  # noqa: E402

MENU = {
    "menu": {
        "slug": "qahwa-main",
        "branch_id": "branch1",
        "name_ar": "قهوة الرواق",
        "name_en": "Rawaj Coffee",
        "description_ar": "قهوة مختصة",
        "currency_code": "EGP",
        "is_published": True,
        "accepts_orders": True,
        "requires_table_number": False,
        "whatsapp_phone": "201000000000",
        "accent_color": "#8B5E34",
        "tax_bps": 1500,
        "service_fee_bps": 0,
        "min_order_minor": 2000,
        "sections": [
            {
                "id": "sec-hot",
                "name_ar": "ساخن",
                "sort_order": 1,
                "is_visible": True,
                "items": [
                    {
                        "id": "item-espresso",
                        "name_ar": "إسبريسو",
                        "price_minor": 2500,
                        "is_available": True,
                        "sort_order": 1,
                    },
                    {
                        "id": "item-latte",
                        "name_ar": "لاتيه",
                        "price_minor": 3500,
                        "is_available": False,
                        "sort_order": 2,
                    },
                ],
            },
            {
                "id": "sec-cold",
                "name_ar": "بارد",
                "sort_order": 2,
                "is_visible": True,
                "items": [
                    {
                        "id": "item-iced",
                        "name_ar": "آيس كوفي",
                        "price_minor": 3000,
                        "is_available": True,
                        "sort_order": 1,
                    }
                ],
            },
        ],
    }
}


class PublicMenuApiTest(unittest.TestCase):
    def setUp(self) -> None:
        self.db = CentralDatabase(":memory:")
        self.db.run_migrations()
        service = CentralSyncService(db=self.db, config=BackendConfig.from_env())
        self.dispatcher = SyncHttpDispatcher(service)
        self.dispatcher.public_menu.publish_menu(
            company_id="comp1", payload=MENU
        )
        # The page always uses the ids the API serves (they are namespaced per
        # menu), so the tests do too.
        _, served = self._get("/api/v1/public/menu/qahwa-main")
        self.espresso_id = served["sections"][0]["items"][0]["id"]
        self.latte_id = served["sections"][0]["items"][1]["id"]

    def _get(self, path: str):
        return self.dispatcher.dispatch(
            method="GET", path=path, headers={}, body_bytes=b""
        )

    def _post(self, path: str, body: dict):
        return self.dispatcher.dispatch(
            method="POST",
            path=path,
            headers={},
            body_bytes=json.dumps(body).encode(),
        )

    def _order(self, **overrides):
        payload = {
            "external_ref": "cart-abc-1",
            "customer_name": "منى",
            "customer_phone": "01012345678",
            "order_type": "TAKEAWAY",
            "items": [{"item_id": self.espresso_id, "quantity": 2}],
        }
        payload.update(overrides)
        return self._post("/api/v1/public/menu/qahwa-main/orders", payload)

    # ---------------------------------------------------------------- read

    def test_menu_is_served_without_a_token(self) -> None:
        code, payload = self._get("/api/v1/public/menu/qahwa-main")
        self.assertEqual(code, 200)
        self.assertEqual(payload["shop"]["name_ar"], "قهوة الرواق")
        self.assertEqual(payload["shop"]["currency_code"], "EGP")
        self.assertEqual(len(payload["sections"]), 2)
        hot = payload["sections"][0]
        self.assertEqual(hot["name_ar"], "ساخن")
        self.assertEqual(hot["items"][0]["price_minor"], 2500)
        self.assertFalse(hot["items"][1]["is_available"])

    def test_unknown_slug_is_404(self) -> None:
        code, payload = self._get("/api/v1/public/menu/nope-nope")
        self.assertEqual(code, 404)
        self.assertEqual(payload["error_code"], "ERR_MENU_NOT_FOUND")

    def test_unpublished_menu_is_404(self) -> None:
        menu = json.loads(json.dumps(MENU))
        menu["menu"]["slug"] = "draft-menu"
        menu["menu"]["is_published"] = False
        self.dispatcher.public_menu.publish_menu(company_id="comp1", payload=menu)
        code, _ = self._get("/api/v1/public/menu/draft-menu")
        self.assertEqual(code, 404)

    # --------------------------------------------------------------- order

    def test_order_is_priced_by_the_server(self) -> None:
        code, payload = self._order()
        self.assertEqual(code, 200)
        # 2 x 2500 = 5000 subtotal, 15% tax = 750, total 5750
        self.assertEqual(payload["subtotal_minor"], 5000)
        self.assertEqual(payload["tax_minor"], 750)
        self.assertEqual(payload["total_minor"], 5750)
        self.assertEqual(payload["status"], "NEW")
        self.assertFalse(payload["duplicate"])
        self.assertTrue(payload["order_number"].startswith("WEB-"))

    def test_a_client_cannot_set_prices(self) -> None:
        code, payload = self._post(
            "/api/v1/public/menu/qahwa-main/orders",
            {
                "external_ref": "cart-cheap-1",
                "customer_name": "منى",
                "customer_phone": "01012345678",
                "order_type": "TAKEAWAY",
                "items": [
                    {
                        "item_id": self.espresso_id,
                        "quantity": 2,
                        "unit_price_minor": 1,
                        "line_total_minor": 2,
                    }
                ],
                "subtotal_minor": 2,
                "total_minor": 2,
                "status": "FULFILLED",
                "discount_minor": 99999,
            },
        )
        self.assertEqual(code, 200)
        self.assertEqual(payload["subtotal_minor"], 5000)
        self.assertEqual(payload["total_minor"], 5750)
        self.assertEqual(payload["status"], "NEW")

    def test_repeating_the_same_external_ref_creates_one_order(self) -> None:
        first_code, first = self._order()
        second_code, second = self._order()
        self.assertEqual(first_code, 200)
        self.assertEqual(second_code, 200)
        self.assertEqual(first["order_number"], second["order_number"])
        self.assertTrue(second["duplicate"])
        with self.db.transaction() as conn:
            count = conn.execute(
                "SELECT COUNT(*) AS c FROM central_emenus_orders;"
            ).fetchone()["c"]
        self.assertEqual(int(count), 1)

    def test_unavailable_item_is_rejected(self) -> None:
        code, payload = self._order(
            external_ref="cart-latte",
            items=[{"item_id": self.latte_id, "quantity": 1}],
        )
        self.assertEqual(code, 409)
        self.assertEqual(payload["error_code"], "ERR_PUBLIC_MENU_ITEM_UNAVAILABLE")

    def test_unknown_item_is_rejected(self) -> None:
        code, payload = self._order(
            external_ref="cart-ghost",
            items=[{"item_id": "item-ghost", "quantity": 1}],
        )
        self.assertEqual(code, 400)
        self.assertEqual(payload["error_code"], "ERR_PUBLIC_MENU_UNKNOWN_ITEM")

    def test_bad_quantities_are_rejected(self) -> None:
        for qty in (0, -1, 100):
            code, payload = self._order(
                external_ref=f"cart-qty-{qty}",
                items=[{"item_id": self.espresso_id, "quantity": qty}],
            )
            self.assertEqual(code, 400, msg=f"quantity {qty}")
            self.assertEqual(payload["error_code"], "ERR_PUBLIC_MENU_BAD_QTY")

    def test_empty_cart_and_missing_contact_are_rejected(self) -> None:
        code, payload = self._order(external_ref="cart-empty", items=[])
        self.assertEqual(code, 400)
        self.assertEqual(payload["error_code"], "ERR_PUBLIC_MENU_EMPTY_CART")

        code, payload = self._order(external_ref="cart-nophone", customer_phone="")
        self.assertEqual(code, 400)
        self.assertEqual(payload["error_code"], "ERR_PUBLIC_MENU_FIELD_REQUIRED")

        code, payload = self._order(external_ref="cart-shortphone", customer_phone="12")
        self.assertEqual(code, 400)
        self.assertEqual(payload["error_code"], "ERR_PUBLIC_MENU_BAD_PHONE")

    def test_dine_in_needs_a_table_and_delivery_needs_an_address(self) -> None:
        code, payload = self._order(
            external_ref="cart-dinein", order_type="DINE_IN"
        )
        self.assertEqual(code, 400)
        self.assertEqual(payload["error_code"], "ERR_PUBLIC_MENU_TABLE_REQUIRED")

        code, payload = self._order(
            external_ref="cart-delivery", order_type="DELIVERY"
        )
        self.assertEqual(code, 400)
        self.assertEqual(payload["error_code"], "ERR_PUBLIC_MENU_ADDRESS_REQUIRED")

        code, payload = self._order(
            external_ref="cart-table", order_type="DINE_IN", table_number="7"
        )
        self.assertEqual(code, 200)
        self.assertEqual(payload["order_type"], "DINE_IN")

    def test_minimum_order_is_enforced(self) -> None:
        # one espresso = 2500 + 375 tax = 2875, above the 2000 minimum
        code, _ = self._order(
            external_ref="cart-one", items=[{"item_id": self.espresso_id, "quantity": 1}]
        )
        self.assertEqual(code, 200)

        # tighten the minimum, then the same order must fail
        menu = json.loads(json.dumps(MENU))
        menu["menu"]["min_order_minor"] = 10000
        self.dispatcher.public_menu.publish_menu(company_id="comp1", payload=menu)
        code, payload = self._order(
            external_ref="cart-two", items=[{"item_id": self.espresso_id, "quantity": 1}]
        )
        self.assertEqual(code, 409)
        self.assertEqual(payload["error_code"], "ERR_PUBLIC_MENU_BELOW_MINIMUM")

    # ----------------------------------------------------------- app pull

    def test_orders_are_listed_for_the_app(self) -> None:
        self._order()
        listed = self.dispatcher.public_menu.list_orders(
            company_id="comp1", slug="qahwa-main"
        )
        self.assertEqual(listed["count"], 1)
        order = listed["orders"][0]
        self.assertEqual(order["customer_name"], "منى")
        self.assertEqual(order["external_ref"], "cart-abc-1")
        self.assertEqual(order["total_minor"], 5750)
        self.assertEqual(len(order["lines"]), 1)

    def test_listing_orders_needs_a_token_over_http(self) -> None:
        code, payload = self._get("/api/v1/emenus/orders?slug=qahwa-main")
        self.assertEqual(code, 401)
        self.assertEqual(payload["error_code"], "ERR_INVALID_TOKEN")

    def test_publishing_needs_a_token_over_http(self) -> None:
        code, payload = self._post("/api/v1/emenus/publish", MENU)
        self.assertEqual(code, 401)
        self.assertEqual(payload["error_code"], "ERR_INVALID_TOKEN")


if __name__ == "__main__":
    unittest.main(verbosity=2)
