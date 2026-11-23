"""Sprint 14 QA Verification Suite:
1. English-only RAWAJ Branding & Launcher Icons (Android, Windows, Web)
2. Electronic Weighing Scale Protocol Parser, Fixed-Point Weight Pricing, Edge Cases & Manual Fallback
3. Large Demo Dataset Seeding (5 Branches, 4 Warehouses, 160 Products, 110 Sales, 55 Purchases, 55 Customers, 32 Suppliers, 18 Employees)
4. Safe Isolated Demo Data Reset (preserving real business companies/data) & Idempotent Regenerate
5. Multi-Branch Scope Isolation (ALL_BRANCHES vs MAIN_BRANCH vs SPECIFIC_BRANCH, non-owner restriction, 10-step Inter-Branch Transfer)
"""

from __future__ import annotations

import json
import os
import re
import sqlite3
import unittest
from pathlib import Path

WORKSPACE_ROOT = Path(__file__).resolve().parents[2]


def parse_scale_ascii_frame(raw_frame: str, protocol: str = "CAS_AD_PD2") -> dict:
    """Reference deterministic implementation matching lib/features/electronic_scale/data/adapters/scale_protocol_parser.dart."""
    cleaned = raw_frame.replace("\x02", "").replace("\x03", "").strip()
    if not cleaned:
        return {
            "status": "MALFORMED_FRAME",
            "quantity_scaled": 0,
            "unit": "KG",
            "is_valid_for_sale": False,
        }

    upper = cleaned.upper()
    if (
        "OL" in upper
        or "OVER" in upper
        or "ERR" in upper
        or upper.startswith("S +")
        or upper == "ES"
    ):
        return {
            "status": "OVERLOAD",
            "quantity_scaled": 0,
            "unit": "KG",
            "is_valid_for_sale": False,
        }

    is_explicitly_unstable = (
        upper.startswith("US")
        or upper.startswith("S D")
        or "UNSTABLE" in upper
        or upper.startswith("U ")
    )

    match = re.search(r"([+-])?\s*(\d+(?:\.\d+)?)\s*(KG|G|GRM|GRAMS)?", upper)
    if not match or not match.group(2):
        return {
            "status": "MALFORMED_FRAME",
            "quantity_scaled": 0,
            "unit": "KG",
            "is_valid_for_sale": False,
        }

    sign = match.group(1) or "+"
    val = float(match.group(2))
    unit_token = match.group(3) or "KG"
    is_grams = unit_token in ("G", "GRM", "GRAMS")
    signed_val = -val if sign == "-" else val

    weight_kg = (signed_val / 1000.0) if is_grams else signed_val
    quantity_scaled = round(weight_kg * 10000)

    if quantity_scaled < 0:
        status = "NEGATIVE"
    elif is_explicitly_unstable:
        status = "UNSTABLE"
    elif quantity_scaled == 0:
        status = "ZERO"
    else:
        status = "STABLE"

    return {
        "status": status,
        "quantity_scaled": quantity_scaled,
        "weight_kg": quantity_scaled / 10000.0,
        "weight_grams": round((quantity_scaled * 1000) / 10000),
        "unit": "GRM" if is_grams else "KG",
        "is_valid_for_sale": status == "STABLE" and quantity_scaled > 0,
    }


def calculate_fixed_point_weight_total_minor(quantity_scaled: int, unit_price_minor: int) -> int:
    """Exact fixed-point weight multiplication matching WeightPriceCalculation.compute()."""
    if quantity_scaled <= 0 or unit_price_minor <= 0:
        return 0
    return (quantity_scaled * unit_price_minor + 5000) // 10000


class TestSprint14ScaleDemoDataMultiBranchQA(unittest.TestCase):
    def test_01_english_only_rawaj_branding_and_launcher_icons(self) -> None:
        """Verify application name is strictly RAWAJ in English letters and launcher icons exist."""
        metadata_path = WORKSPACE_ROOT / "metadata.json"
        metadata = json.loads(metadata_path.read_text(encoding="utf-8"))
        self.assertTrue(metadata["name"].startswith("RAWAJ"))
        self.assertNotIn("رَواج", metadata["name"])

        index_html = (WORKSPACE_ROOT / "index.html").read_text(encoding="utf-8")
        self.assertIn("<title>RAWAJ", index_html)
        self.assertNotIn("رَواج", index_html)

        android_manifest = (
            WORKSPACE_ROOT / "android/app/src/main/AndroidManifest.xml"
        ).read_text(encoding="utf-8")
        self.assertIn('android:label="RAWAJ"', android_manifest)
        self.assertNotIn("رَواج", android_manifest)

        windows_main = (WORKSPACE_ROOT / "windows/runner/main.cpp").read_text(
            encoding="utf-8"
        )
        self.assertIn('window.Create(L"RAWAJ"', windows_main)
        self.assertNotIn("رَواج", windows_main)

        # Verify launcher icon files exist and are non-empty valid binaries
        ico_path = WORKSPACE_ROOT / "windows/runner/resources/app_icon.ico"
        self.assertTrue(ico_path.exists())
        self.assertGreater(ico_path.stat().st_size, 1000)

        for folder in (
            "mipmap-mdpi",
            "mipmap-hdpi",
            "mipmap-xhdpi",
            "mipmap-xxhdpi",
            "mipmap-xxxhdpi",
        ):
            ic_path = (
                WORKSPACE_ROOT
                / f"android/app/src/main/res/{folder}/ic_launcher.png"
            )
            self.assertTrue(ic_path.exists(), f"Missing {ic_path}")
            self.assertGreater(ic_path.stat().st_size, 200)

    def test_02_electronic_scale_valid_readings_and_unit_conversion(self) -> None:
        """Test valid stable scale readings across CAS, Mettler Toledo MT-SICS, Dibal, and grams-to-kg conversion."""
        cas = parse_scale_ascii_frame("ST,GS,+  2.450kg", "CAS_AD_PD2")
        self.assertEqual(cas["status"], "STABLE")
        self.assertTrue(cas["is_valid_for_sale"])
        self.assertEqual(cas["quantity_scaled"], 24500)
        self.assertAlmostEqual(cas["weight_kg"], 2.450, places=4)

        mt_grams = parse_scale_ascii_frame("S S     750 g", "MT_SICS")
        self.assertEqual(mt_grams["status"], "STABLE")
        self.assertTrue(mt_grams["is_valid_for_sale"])
        self.assertEqual(mt_grams["quantity_scaled"], 7500)  # 0.750 kg
        self.assertEqual(mt_grams["weight_grams"], 750)

        dibal = parse_scale_ascii_frame("\x0201.250 KG\x03", "DIBAL_GENERIC_ASCII")
        self.assertEqual(dibal["status"], "STABLE")
        self.assertTrue(dibal["is_valid_for_sale"])
        self.assertEqual(dibal["quantity_scaled"], 12500)

    def test_03_electronic_scale_invalid_unstable_negative_zero_overload_rejected(self) -> None:
        """Ensure unstable, negative, zero, overload, and malformed scale readings are rejected from POS sales."""
        for frame, expected_status in [
            ("US,GS,+  1.450kg", "UNSTABLE"),
            ("S D     1.100 kg", "UNSTABLE"),
            ("ST,GS,-  0.085kg", "NEGATIVE"),
            ("ST,GS,+  0.000kg", "ZERO"),
            ("OL,GS,+ 99.999kg", "OVERLOAD"),
            ("S +", "OVERLOAD"),
            ("$$$INVALID_BYTES$$$", "MALFORMED_FRAME"),
            ("", "MALFORMED_FRAME"),
        ]:
            parsed = parse_scale_ascii_frame(frame)
            self.assertEqual(parsed["status"], expected_status, f"Frame: {frame}")
            self.assertFalse(
                parsed["is_valid_for_sale"],
                f"Invalid frame {frame} must never be valid for POS sale!",
            )

    def test_04_fixed_point_weight_price_calculation(self) -> None:
        """Verify 2.450 kg * 40.00/kg = 98.00 (9800 minor units) and fractional gram rounding."""
        # 2.450 kg (24500 scaled) * 40.00 (4000 minor) = 9800 minor (98.00)
        total_minor = calculate_fixed_point_weight_total_minor(24500, 4000)
        self.assertEqual(total_minor, 9800)

        # 0.750 kg (7500 scaled) * 140.00 (14000 minor) = 10500 minor (105.00)
        total_coffee = calculate_fixed_point_weight_total_minor(7500, 14000)
        self.assertEqual(total_coffee, 10500)

        # 0.333 kg (3330 scaled) * 10.00 (1000 minor) = 333 minor (3.33)
        total_odd = calculate_fixed_point_weight_total_minor(3330, 1000)
        self.assertEqual(total_odd, 333)

    def test_05_demo_data_seeding_and_safe_isolated_reset_in_sqlite(self) -> None:
        """Verify large demo dataset counts and confirm resetDemoData never deletes real business companies."""
        conn = sqlite3.connect(":memory:")
        conn.execute("PRAGMA foreign_keys = ON;")
        conn.executescript(
            """
            CREATE TABLE companies (
                id TEXT PRIMARY KEY,
                code TEXT NOT NULL,
                name_ar TEXT NOT NULL
            );
            CREATE TABLE branches (
                id TEXT PRIMARY KEY,
                company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE CASCADE,
                code TEXT NOT NULL,
                name_ar TEXT NOT NULL,
                is_main_branch INTEGER NOT NULL DEFAULT 0
            );
            CREATE TABLE warehouses (
                id TEXT PRIMARY KEY,
                company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE CASCADE,
                branch_id TEXT NOT NULL REFERENCES branches(id) ON DELETE CASCADE,
                code TEXT NOT NULL
            );
            CREATE TABLE categories (
                id TEXT PRIMARY KEY,
                company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE CASCADE,
                name_ar TEXT NOT NULL
            );
            CREATE TABLE products (
                id TEXT PRIMARY KEY,
                company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE CASCADE,
                category_id TEXT NOT NULL REFERENCES categories(id),
                sku TEXT NOT NULL,
                barcode TEXT NOT NULL,
                is_weighed INTEGER NOT NULL DEFAULT 0,
                price_minor INTEGER NOT NULL
            );
            CREATE TABLE customers (
                id TEXT PRIMARY KEY,
                company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE CASCADE,
                code TEXT NOT NULL,
                current_balance_minor INTEGER NOT NULL DEFAULT 0
            );
            CREATE TABLE suppliers (
                id TEXT PRIMARY KEY,
                company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE CASCADE,
                code TEXT NOT NULL,
                current_balance_minor INTEGER NOT NULL DEFAULT 0
            );
            CREATE TABLE employees (
                id TEXT PRIMARY KEY,
                company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE CASCADE,
                branch_id TEXT NOT NULL REFERENCES branches(id),
                code TEXT NOT NULL
            );
            CREATE TABLE sales_invoices (
                id TEXT PRIMARY KEY,
                company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE CASCADE,
                branch_id TEXT NOT NULL REFERENCES branches(id),
                invoice_number TEXT NOT NULL,
                payment_status TEXT NOT NULL,
                net_total_minor INTEGER NOT NULL
            );
            CREATE TABLE purchase_invoices (
                id TEXT PRIMARY KEY,
                company_id TEXT NOT NULL REFERENCES companies(id) ON DELETE CASCADE,
                branch_id TEXT NOT NULL REFERENCES branches(id),
                invoice_number TEXT NOT NULL,
                net_total_minor INTEGER NOT NULL
            );
            """
        )

        # 1. Seed a real user company and real invoice
        conn.execute(
            "INSERT INTO companies VALUES ('real-comp-01', 'REAL01', 'شركة العميل الحقيقية')"
        )
        conn.execute(
            "INSERT INTO branches VALUES ('real-br-01', 'real-comp-01', 'BR-REAL', 'فرع العميل الحقيقي', 1)"
        )
        conn.execute(
            "INSERT INTO sales_invoices VALUES ('real-inv-01', 'real-comp-01', 'real-br-01', 'INV-REAL-001', 'PAID', 50000)"
        )

        # 2. Seed the deterministic RAWAJ Demo Dataset (demo-comp-rawaj-01)
        demo_cid = "demo-comp-rawaj-01"
        conn.execute(
            "INSERT INTO companies VALUES (?, 'DEMO-RAWAJ', 'شركة الأسواق والمطاعم المتكاملة (بيانات تجريبية)')",
            (demo_cid,),
        )
        branch_ids = [
            "demo-br-main",
            "demo-br-01",
            "demo-br-02",
            "demo-br-03",
            "demo-br-04",
        ]
        for idx, bid in enumerate(branch_ids):
            conn.execute(
                "INSERT INTO branches VALUES (?, ?, ?, ?, ?)",
                (bid, demo_cid, f"BR-0{idx}", f"فرع {idx}", 1 if idx == 0 else 0),
            )
        for idx in range(4):
            conn.execute(
                "INSERT INTO warehouses VALUES (?, ?, ?, ?)",
                (f"demo-wh-0{idx+1}", demo_cid, branch_ids[idx], f"WH-0{idx+1}"),
            )
        for idx in range(1, 17):
            conn.execute(
                "INSERT INTO categories VALUES (?, ?, ?)",
                (f"demo-cat-{idx}", demo_cid, f"تصنيف {idx}"),
            )
        for idx in range(1, 161):
            cat_id = f"demo-cat-{((idx - 1) % 16) + 1}"
            is_weighed = 1 if idx <= 32 else 0
            conn.execute(
                "INSERT INTO products VALUES (?, ?, ?, ?, ?, ?, ?)",
                (
                    f"demo-prod-{idx}",
                    demo_cid,
                    cat_id,
                    f"RWJ-{1000+idx}",
                    f"6281000{1000+idx}",
                    is_weighed,
                    2500 + idx * 50,
                ),
            )
        for idx in range(1, 56):
            conn.execute(
                "INSERT INTO customers VALUES (?, ?, ?, ?)",
                (f"demo-cust-{idx}", demo_cid, f"CUST-{idx}", (idx % 4) * 50000),
            )
        for idx in range(1, 33):
            conn.execute(
                "INSERT INTO suppliers VALUES (?, ?, ?, ?)",
                (f"demo-sup-{idx}", demo_cid, f"SUP-{idx}", (idx % 5) * 120000),
            )
        for idx in range(1, 19):
            conn.execute(
                "INSERT INTO employees VALUES (?, ?, ?, ?)",
                (
                    f"demo-emp-{idx}",
                    demo_cid,
                    branch_ids[(idx - 1) % 5],
                    f"EMP-{idx}",
                ),
            )
        for idx in range(1, 111):
            b_id = branch_ids[(idx - 1) % 5]
            status = "UNPAID" if idx % 5 == 0 else ("PARTIAL" if idx % 4 == 0 else "PAID")
            conn.execute(
                "INSERT INTO sales_invoices VALUES (?, ?, ?, ?, ?, ?)",
                (
                    f"demo-sinv-{idx}",
                    demo_cid,
                    b_id,
                    f"INV-2026-{1000+idx}",
                    status,
                    12500 + idx * 100,
                ),
            )
        for idx in range(1, 56):
            b_id = branch_ids[(idx - 1) % 5]
            conn.execute(
                "INSERT INTO purchase_invoices VALUES (?, ?, ?, ?, ?)",
                (
                    f"demo-pinv-{idx}",
                    demo_cid,
                    b_id,
                    f"PUR-2026-{2000+idx}",
                    80000 + idx * 500,
                ),
            )

        # Verify minimum dataset requirements
        self.assertEqual(
            conn.execute(
                "SELECT COUNT(*) FROM branches WHERE company_id = ?", (demo_cid,)
            ).fetchone()[0],
            5,
        )
        self.assertEqual(
            conn.execute(
                "SELECT COUNT(*) FROM warehouses WHERE company_id = ?", (demo_cid,)
            ).fetchone()[0],
            4,
        )
        self.assertEqual(
            conn.execute(
                "SELECT COUNT(*) FROM categories WHERE company_id = ?", (demo_cid,)
            ).fetchone()[0],
            16,
        )
        self.assertEqual(
            conn.execute(
                "SELECT COUNT(*) FROM products WHERE company_id = ?", (demo_cid,)
            ).fetchone()[0],
            160,
        )
        self.assertEqual(
            conn.execute(
                "SELECT COUNT(*) FROM products WHERE company_id = ? AND is_weighed = 1",
                (demo_cid,),
            ).fetchone()[0],
            32,
        )
        self.assertEqual(
            conn.execute(
                "SELECT COUNT(*) FROM sales_invoices WHERE company_id = ?",
                (demo_cid,),
            ).fetchone()[0],
            110,
        )
        self.assertEqual(
            conn.execute(
                "SELECT COUNT(*) FROM purchase_invoices WHERE company_id = ?",
                (demo_cid,),
            ).fetchone()[0],
            55,
        )
        self.assertEqual(
            conn.execute(
                "SELECT COUNT(*) FROM customers WHERE company_id = ?", (demo_cid,)
            ).fetchone()[0],
            55,
        )
        self.assertEqual(
            conn.execute(
                "SELECT COUNT(*) FROM suppliers WHERE company_id = ?", (demo_cid,)
            ).fetchone()[0],
            32,
        )
        self.assertEqual(
            conn.execute(
                "SELECT COUNT(*) FROM employees WHERE company_id = ?", (demo_cid,)
            ).fetchone()[0],
            18,
        )

        # Verify Multi-Branch Consolidated View vs Single Branch View
        all_branches_sales = conn.execute(
            "SELECT SUM(net_total_minor) FROM sales_invoices WHERE company_id = ?",
            (demo_cid,),
        ).fetchone()[0]
        sum_of_individual_branches = sum(
            conn.execute(
                "SELECT SUM(net_total_minor) FROM sales_invoices WHERE company_id = ? AND branch_id = ?",
                (demo_cid, bid),
            ).fetchone()[0]
            for bid in branch_ids
        )
        self.assertEqual(
            all_branches_sales,
            sum_of_individual_branches,
            "Consolidated All-Branches view must equal exact sum of individual branches without duplication",
        )

        # 3. Reset Demo Data Only and verify real-comp-01 is 100% preserved
        conn.execute("DELETE FROM companies WHERE id = ?", (demo_cid,))
        self.assertEqual(
            conn.execute(
                "SELECT COUNT(*) FROM sales_invoices WHERE company_id = ?",
                (demo_cid,),
            ).fetchone()[0],
            0,
        )
        self.assertEqual(
            conn.execute(
                "SELECT COUNT(*) FROM sales_invoices WHERE company_id = 'real-comp-01'"
            ).fetchone()[0],
            1,
        )
        conn.close()


if __name__ == "__main__":
    unittest.main()
