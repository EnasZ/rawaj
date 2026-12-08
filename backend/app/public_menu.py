"""The public, customer-facing side of the e-menu.

Two audiences, two trust levels:

* **Public** (`get_menu`, `place_order`): no device token. The slug is the only
  credential, so everything a customer could tamper with is re-derived on the
  server. The client sends item ids and quantities; prices, totals, tax and the
  order status all come from the database. A client cannot set a price, a
  discount, a total or a status.
* **App** (`publish_menu`, `list_orders`): behind the device token. The app
  publishes its local menu here so the page has something to serve, and pulls
  the orders the page created.

Orders are idempotent on `(emenu_id, external_ref)`. The page generates the
ref once per cart and reuses it on retry, so a double tap on a flaky connection
cannot produce two orders.
"""

from __future__ import annotations

import re
import uuid
from typing import Any, Dict, List, Optional, Tuple

from .database import CentralDatabase
from .security import SecurityError, SlidingWindowRateLimiter

QUANTITY_SCALE = 10000
ORDER_TYPES = {"TAKEAWAY", "DINE_IN", "DELIVERY"}
SLUG_RE = re.compile(r"^[a-z0-9][a-z0-9-]{1,60}$")


def _now_ms() -> int:
    import time

    return int(time.time() * 1000)


def _new_id(prefix: str) -> str:
    return f"{prefix}_{uuid.uuid4().hex}"


def _scoped_id(menu_id: str, raw_id: Any) -> str:
    """Section and item ids are unique per menu, not globally.

    The app sends its own ids; two menus (a second branch, a seasonal menu) can
    legitimately carry the same section id, and the central tables have one
    primary key. Namespacing by menu keeps ids stable across republishes while
    never colliding.
    """
    text = str(raw_id or "").strip()
    return f"{menu_id}:{text}" if text else _new_id("em")


def _round_div(numerator: int, denominator: int) -> int:
    """Half-up integer division; money never goes through a float here."""
    if denominator <= 0:
        return 0
    if numerator >= 0:
        return (2 * numerator + denominator) // (2 * denominator)
    return -((-2 * numerator + denominator) // (2 * denominator))


class PublicMenuService:
    def __init__(self, db: CentralDatabase) -> None:
        self.db = db
        self.read_limiter = SlidingWindowRateLimiter(
            max_requests=120, window_seconds=60
        )
        self.order_limiter = SlidingWindowRateLimiter(
            max_requests=12, window_seconds=60
        )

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

    def _execute(self, conn: Any, sql: str, params: Tuple[Any, ...] = ()) -> None:
        cur = conn.cursor()
        cur.execute(sql, params)

    def _require(self, value: Any, field: str) -> str:
        text = str(value or "").strip()
        if not text:
            raise SecurityError(
                400, "ERR_PUBLIC_MENU_FIELD_REQUIRED", f"Field '{field}' is required."
            )
        return text

    def _menu_by_slug(self, conn: Any, slug: str) -> Dict[str, Any]:
        clean = slug.strip().lower()
        if not SLUG_RE.match(clean):
            raise SecurityError(404, "ERR_MENU_NOT_FOUND", "Menu not found.")
        row = self._fetchone(
            conn,
            """
            SELECT * FROM central_emenus
            WHERE slug = ? AND is_published = 1 AND deleted_at_ms IS NULL
            LIMIT 1;
            """,
            (clean,),
        )
        if row is None:
            # Same answer for "never existed" and "not published": a probe
            # should not learn which slugs are reserved.
            raise SecurityError(404, "ERR_MENU_NOT_FOUND", "Menu not found.")
        return row

    # ---------------------------------------------------------- public: read

    def get_menu(self, slug: str, client_ip: str = "") -> Dict[str, Any]:
        self.read_limiter.check_or_raise(f"menu-read:{client_ip}")

        with self.db.transaction() as conn:
            menu = self._menu_by_slug(conn, slug)
            menu_id = str(menu["id"])
            sections = self._fetchall(
                conn,
                """
                SELECT * FROM central_emenus_sections
                WHERE emenu_id = ? AND is_visible = 1
                ORDER BY sort_order ASC, name_ar ASC;
                """,
                (menu_id,),
            )
            items = self._fetchall(
                conn,
                """
                SELECT * FROM central_emenus_items
                WHERE emenu_id = ?
                ORDER BY sort_order ASC, name_ar ASC;
                """,
                (menu_id,),
            )

        by_section: Dict[str, List[Dict[str, Any]]] = {}
        uncategorised: List[Dict[str, Any]] = []
        for item in items:
            payload = {
                "id": item["id"],
                "name_ar": item["name_ar"],
                "name_en": item["name_en"],
                "description_ar": item["description_ar"],
                "price_minor": int(item["price_minor"]),
                "is_available": bool(int(item["is_available"])),
                "image_url": item["image_url"],
            }
            key = item["section_id"]
            if key:
                by_section.setdefault(str(key), []).append(payload)
            else:
                uncategorised.append(payload)

        section_payload = [
            {
                "id": s["id"],
                "name_ar": s["name_ar"],
                "name_en": s["name_en"],
                "items": by_section.get(str(s["id"]), []),
            }
            for s in sections
        ]
        if uncategorised:
            section_payload.append(
                {"id": "other", "name_ar": "أصناف أخرى", "name_en": "Other",
                 "items": uncategorised}
            )

        return {
            "shop": {
                "slug": menu["slug"],
                "name_ar": menu["name_ar"],
                "name_en": menu["name_en"],
                "description_ar": menu["description_ar"],
                "currency_code": menu["currency_code"],
                "accent_color": menu["accent_color"],
                "cover_image_url": menu["cover_image_url"],
                "whatsapp_phone": menu["whatsapp_phone"],
                "accepts_orders": bool(int(menu["accepts_orders"])),
                "requires_table_number": bool(int(menu["requires_table_number"])),
                "tax_bps": int(menu["tax_bps"]),
                "service_fee_bps": int(menu["service_fee_bps"]),
                "min_order_minor": int(menu["min_order_minor"]),
            },
            "sections": section_payload,
            "server_time_ms": _now_ms(),
        }

    # -------------------------------------------------------- public: order

    def place_order(
        self, slug: str, payload: Dict[str, Any], client_ip: str = ""
    ) -> Dict[str, Any]:
        self.order_limiter.check_or_raise(f"menu-order:{client_ip}")

        external_ref = self._require(payload.get("external_ref"), "external_ref")
        if len(external_ref) > 120:
            raise SecurityError(
                400, "ERR_PUBLIC_MENU_BAD_REF", "external_ref is too long."
            )

        customer_name = self._require(payload.get("customer_name"), "customer_name")
        customer_phone = self._require(payload.get("customer_phone"), "customer_phone")
        if len(re.sub(r"\D", "", customer_phone)) < 7:
            raise SecurityError(
                400, "ERR_PUBLIC_MENU_BAD_PHONE", "A valid phone number is required."
            )

        order_type = str(payload.get("order_type") or "TAKEAWAY").upper()
        if order_type not in ORDER_TYPES:
            raise SecurityError(
                400, "ERR_PUBLIC_MENU_BAD_TYPE", "Unknown order type."
            )

        table_number = (str(payload.get("table_number") or "")).strip() or None
        delivery_address = (
            str(payload.get("delivery_address") or "")
        ).strip() or None
        notes = (str(payload.get("notes") or "")).strip() or None
        if len(notes or "") > 500:
            raise SecurityError(400, "ERR_PUBLIC_MENU_NOTES_TOO_LONG", "Notes are too long.")

        raw_lines = payload.get("items")
        if not isinstance(raw_lines, list) or not raw_lines:
            raise SecurityError(
                400, "ERR_PUBLIC_MENU_EMPTY_CART", "The order has no items."
            )
        if len(raw_lines) > 60:
            raise SecurityError(
                400, "ERR_PUBLIC_MENU_TOO_MANY_LINES", "Too many lines in one order."
            )

        with self.db.transaction() as conn:
            menu = self._menu_by_slug(conn, slug)
            menu_id = str(menu["id"])

            existing = self._fetchone(
                conn,
                """
                SELECT * FROM central_emenus_orders
                WHERE emenu_id = ? AND external_ref = ?
                LIMIT 1;
                """,
                (menu_id, external_ref),
            )
            if existing is not None:
                return self._order_payload(conn, existing, duplicate=True)

            if not int(menu["accepts_orders"]):
                raise SecurityError(
                    409,
                    "ERR_MENU_CLOSED",
                    "This menu is not accepting orders right now.",
                )
            if order_type == "DINE_IN" and not table_number:
                raise SecurityError(
                    400, "ERR_PUBLIC_MENU_TABLE_REQUIRED", "A table number is required."
                )
            if order_type == "DELIVERY" and not delivery_address:
                raise SecurityError(
                    400,
                    "ERR_PUBLIC_MENU_ADDRESS_REQUIRED",
                    "A delivery address is required.",
                )

            # Prices, availability and names come from the database, never from
            # the request body.
            priced_lines: List[Dict[str, Any]] = []
            subtotal = 0
            for raw in raw_lines:
                if not isinstance(raw, dict):
                    raise SecurityError(
                        400, "ERR_PUBLIC_MENU_BAD_LINE", "Malformed order line."
                    )
                item_id = str(raw.get("item_id") or "").strip()
                try:
                    quantity = int(raw.get("quantity") or 0)
                except (TypeError, ValueError):
                    raise SecurityError(
                        400, "ERR_PUBLIC_MENU_BAD_QTY", "Quantity must be a whole number."
                    )
                if not item_id or quantity <= 0 or quantity > 99:
                    raise SecurityError(
                        400, "ERR_PUBLIC_MENU_BAD_QTY", "Quantity must be between 1 and 99."
                    )

                item = self._fetchone(
                    conn,
                    """
                    SELECT * FROM central_emenus_items
                    WHERE id = ? AND emenu_id = ?
                    LIMIT 1;
                    """,
                    (item_id, menu_id),
                )
                if item is None:
                    raise SecurityError(
                        400,
                        "ERR_PUBLIC_MENU_UNKNOWN_ITEM",
                        "One of the items is not on this menu.",
                    )
                if not int(item["is_available"]):
                    raise SecurityError(
                        409,
                        "ERR_PUBLIC_MENU_ITEM_UNAVAILABLE",
                        f"'{item['name_ar']}' is not available right now.",
                    )

                unit_price = int(item["price_minor"])
                line_total = unit_price * quantity
                subtotal += line_total
                priced_lines.append(
                    {
                        "item_id": item_id,
                        "name": item["name_ar"],
                        "quantity_scaled": quantity * QUANTITY_SCALE,
                        "unit_price_minor": unit_price,
                        "line_total_minor": line_total,
                        "notes": (str(raw.get("notes") or "")).strip() or None,
                    }
                )

            tax = _round_div(subtotal * int(menu["tax_bps"]), 10000)
            service_fee = _round_div(subtotal * int(menu["service_fee_bps"]), 10000)
            total = subtotal + tax + service_fee

            if total < int(menu["min_order_minor"]):
                raise SecurityError(
                    409,
                    "ERR_PUBLIC_MENU_BELOW_MINIMUM",
                    (
                        "The order is below the minimum for this menu: "
                        f"{int(menu['min_order_minor'])} minor units."
                    ),
                )

            now = _now_ms()
            order_id = _new_id("emord")
            order_number = self._next_order_number(conn, menu_id, now)

            self._execute(
                conn,
                """
                INSERT INTO central_emenus_orders (
                    id, emenu_id, company_id, branch_id, order_number,
                    order_type, customer_name, customer_phone, table_number,
                    delivery_address, status, payment_status, subtotal_minor,
                    tax_minor, service_fee_minor, delivery_fee_minor,
                    discount_minor, total_minor, notes, source, external_ref,
                    created_at_ms, updated_at_ms
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
                """,
                (
                    order_id,
                    menu_id,
                    str(menu["company_id"]),
                    str(menu["branch_id"]),
                    order_number,
                    order_type,
                    customer_name,
                    customer_phone,
                    table_number,
                    delivery_address,
                    "NEW",
                    "UNPAID",
                    subtotal,
                    tax,
                    service_fee,
                    0,
                    0,
                    total,
                    notes,
                    "PUBLIC_MENU",
                    external_ref,
                    now,
                    now,
                ),
            )

            for line in priced_lines:
                self._execute(
                    conn,
                    """
                    INSERT INTO central_emenus_order_lines (
                        id, order_id, item_id, item_name_snapshot,
                        quantity_scaled, unit_price_minor, line_total_minor, notes
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?);
                    """,
                    (
                        _new_id("emordline"),
                        order_id,
                        line["item_id"],
                        line["name"],
                        line["quantity_scaled"],
                        line["unit_price_minor"],
                        line["line_total_minor"],
                        line["notes"],
                    ),
                )

            order = self._fetchone(
                conn,
                "SELECT * FROM central_emenus_orders WHERE id = ? LIMIT 1;",
                (order_id,),
            )
            return self._order_payload(conn, order or {}, duplicate=False)

    def _next_order_number(self, conn: Any, menu_id: str, now_ms: int) -> str:
        row = self._fetchone(
            conn,
            "SELECT COUNT(*) AS c FROM central_emenus_orders WHERE emenu_id = ?;",
            (menu_id,),
        )
        seq = int(row["c"]) + 1 if row else 1
        return f"WEB-{seq:05d}"

    def _order_payload(
        self, conn: Any, order: Dict[str, Any], duplicate: bool
    ) -> Dict[str, Any]:
        lines = self._fetchall(
            conn,
            """
            SELECT * FROM central_emenus_order_lines
            WHERE order_id = ?
            ORDER BY item_name_snapshot ASC;
            """,
            (str(order.get("id", "")),),
        )
        return {
            "order_number": order.get("order_number"),
            "status": order.get("status"),
            "order_type": order.get("order_type"),
            "subtotal_minor": int(order.get("subtotal_minor") or 0),
            "tax_minor": int(order.get("tax_minor") or 0),
            "service_fee_minor": int(order.get("service_fee_minor") or 0),
            "total_minor": int(order.get("total_minor") or 0),
            "created_at_ms": order.get("created_at_ms"),
            "duplicate": duplicate,
            "lines": [
                {
                    "name": line["item_name_snapshot"],
                    "quantity_scaled": int(line["quantity_scaled"]),
                    "unit_price_minor": int(line["unit_price_minor"]),
                    "line_total_minor": int(line["line_total_minor"]),
                }
                for line in lines
            ],
        }

    # --------------------------------------------------------------- app side

    def publish_menu(self, *, company_id: str, payload: Dict[str, Any]) -> Dict[str, Any]:
        """Replaces the server's copy of one menu with what the app just saved."""
        menu = payload.get("menu")
        if not isinstance(menu, dict):
            raise SecurityError(400, "ERR_MENU_PAYLOAD", "A menu payload is required.")

        slug = self._require(menu.get("slug"), "slug").lower()
        if not SLUG_RE.match(slug):
            raise SecurityError(
                400,
                "ERR_MENU_BAD_SLUG",
                "The slug must be lowercase letters, digits and dashes (2-61 chars).",
            )

        name_ar = self._require(menu.get("name_ar"), "name_ar")
        branch_id = self._require(menu.get("branch_id"), "branch_id")
        now = _now_ms()

        with self.db.transaction() as conn:
            existing = self._fetchone(
                conn,
                "SELECT * FROM central_emenus WHERE company_id = ? AND slug = ? LIMIT 1;",
                (company_id, slug),
            )
            menu_id = str(existing["id"]) if existing else _new_id("emenu")
            update_values = (
                name_ar,
                menu.get("name_en"),
                menu.get("description_ar"),
                str(menu.get("currency_code") or "SAR"),
                1 if menu.get("is_published") else 0,
                1 if menu.get("accepts_orders", True) else 0,
                1 if menu.get("requires_table_number") else 0,
                menu.get("whatsapp_phone"),
                menu.get("accent_color"),
                menu.get("cover_image_url"),
                int(menu.get("tax_bps") or 0),
                int(menu.get("service_fee_bps") or 0),
                int(menu.get("min_order_minor") or 0),
                now,
                now,
                branch_id,
            )
            if existing:
                self._execute(
                    conn,
                    """
                    UPDATE central_emenus
                    SET name_ar = ?, name_en = ?, description_ar = ?,
                        currency_code = ?, is_published = ?, accepts_orders = ?,
                        requires_table_number = ?, whatsapp_phone = ?,
                        accent_color = ?, cover_image_url = ?, tax_bps = ?,
                        service_fee_bps = ?, min_order_minor = ?,
                        updated_at_ms = ?, published_at_ms = ?, branch_id = ?
                    WHERE id = ?;
                    """,
                    update_values + (menu_id,),
                )
                self._execute(
                    conn,
                    "DELETE FROM central_emenus_items WHERE emenu_id = ?;",
                    (menu_id,),
                )
                self._execute(
                    conn,
                    "DELETE FROM central_emenus_sections WHERE emenu_id = ?;",
                    (menu_id,),
                )
            else:
                self._execute(
                    conn,
                    """
                    INSERT INTO central_emenus (
                        id, company_id, branch_id, slug, name_ar, name_en,
                        description_ar, currency_code, is_published,
                        accepts_orders, requires_table_number, whatsapp_phone,
                        accent_color, cover_image_url, tax_bps, service_fee_bps,
                        min_order_minor, created_at_ms, updated_at_ms,
                        published_at_ms
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
                    """,
                    (
                        menu_id,
                        company_id,
                        branch_id,
                        slug,
                        name_ar,
                        menu.get("name_en"),
                        menu.get("description_ar"),
                        str(menu.get("currency_code") or "SAR"),
                        1 if menu.get("is_published") else 0,
                        1 if menu.get("accepts_orders", True) else 0,
                        1 if menu.get("requires_table_number") else 0,
                        menu.get("whatsapp_phone"),
                        menu.get("accent_color"),
                        menu.get("cover_image_url"),
                        int(menu.get("tax_bps") or 0),
                        int(menu.get("service_fee_bps") or 0),
                        int(menu.get("min_order_minor") or 0),
                        now,
                        now,
                        now if menu.get("is_published") else None,
                    ),
                )

            section_ids = set()
            for section in menu.get("sections") or []:
                if not isinstance(section, dict):
                    continue
                section_id = _scoped_id(menu_id, section.get("id") or _new_id("emsec"))
                section_ids.add(section_id)
                self._execute(
                    conn,
                    """
                    INSERT INTO central_emenus_sections (
                        id, emenu_id, name_ar, name_en, sort_order, is_visible
                    ) VALUES (?, ?, ?, ?, ?, ?);
                    """,
                    (
                        section_id,
                        menu_id,
                        str(section.get("name_ar") or "قسم"),
                        section.get("name_en"),
                        int(section.get("sort_order") or 0),
                        1 if section.get("is_visible", True) else 0,
                    ),
                )
                for item in section.get("items") or []:
                    if not isinstance(item, dict):
                        continue
                    self._insert_item(conn, menu_id, section_id, item)

            for item in menu.get("items") or []:
                if not isinstance(item, dict):
                    continue
                parent = str(item.get("section_id") or "")
                scoped_parent = _scoped_id(menu_id, parent) if parent else ""
                if scoped_parent and scoped_parent in section_ids:
                    continue
                self._insert_item(conn, menu_id, scoped_parent or None, item)

            row = self._fetchone(
                conn,
                "SELECT * FROM central_emenus WHERE id = ? LIMIT 1;",
                (menu_id,),
            )
        return {
            "menu_id": menu_id,
            "slug": slug,
            "is_published": bool(int((row or {}).get("is_published") or 0)),
            "public_path": f"/api/v1/public/menu/{slug}",
            "server_time_ms": now,
        }

    def _insert_item(
        self, conn: Any, menu_id: str, section_id: Optional[str], item: Dict[str, Any]
    ) -> None:
        self._execute(
            conn,
            """
            INSERT INTO central_emenus_items (
                id, emenu_id, section_id, name_ar, name_en, description_ar,
                price_minor, is_available, sort_order, image_url
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            """,
            (
                _scoped_id(menu_id, item.get("id") or _new_id("emitem")),
                menu_id,
                section_id,
                str(item.get("name_ar") or "صنف"),
                item.get("name_en"),
                item.get("description_ar"),
                int(item.get("price_minor") or 0),
                1 if item.get("is_available", True) else 0,
                int(item.get("sort_order") or 0),
                item.get("image_url"),
            ),
        )

    def list_orders(
        self, *, company_id: str, slug: str, since_ms: int = 0, limit: int = 100
    ) -> Dict[str, Any]:
        """Orders the public page created, for the app to pull and show."""
        limit = max(1, min(int(limit or 100), 200))
        with self.db.transaction() as conn:
            menu = self._fetchone(
                conn,
                "SELECT * FROM central_emenus WHERE company_id = ? AND slug = ? LIMIT 1;",
                (company_id, slug.strip().lower()),
            )
            if menu is None:
                raise SecurityError(404, "ERR_MENU_NOT_FOUND", "Menu not found.")
            rows = self._fetchall(
                conn,
                """
                SELECT * FROM central_emenus_orders
                WHERE emenu_id = ? AND created_at_ms > ?
                ORDER BY created_at_ms ASC
                LIMIT ?;
                """,
                (str(menu["id"]), int(since_ms or 0), limit),
            )
            orders = [self._order_payload(conn, row, duplicate=False) for row in rows]

        for order, row in zip(orders, rows):
            order["external_ref"] = row["external_ref"]
            order["customer_name"] = row["customer_name"]
            order["customer_phone"] = row["customer_phone"]
            order["table_number"] = row["table_number"]
            order["delivery_address"] = row["delivery_address"]
            order["notes"] = row["notes"]
            order["emenus_order_id"] = row["id"]
        return {
            "slug": slug.strip().lower(),
            "count": len(orders),
            "orders": orders,
            "server_time_ms": _now_ms(),
        }
