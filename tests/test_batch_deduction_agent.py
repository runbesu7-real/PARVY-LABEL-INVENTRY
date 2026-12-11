"""Comprehensive unit and API integration tests for the Batch Label Deduction Agent."""

from __future__ import annotations

import json
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from typing import Any, Dict, List

from fastapi.testclient import TestClient

from backend.config import Settings
from backend.db import DuckDBStore
from backend.ocr import SlipOCRService
from backend.sheets_client import GoogleSheetsClient, col_index_to_a1
from server import create_app


class _FakeExec:
    def __init__(self, fn):
        self._fn = fn

    def execute(self):
        return self._fn()


class FakeSheetsValuesAPI:
    """In-memory simulation of Google Sheets API v4 spreadsheets().values()."""

    def __init__(self, initial_rows: List[List[Any]], sheet_name: str = "Stock"):
        self.sheets: Dict[str, List[List[Any]]] = {sheet_name: [list(r) for r in initial_rows]}
        self.fail_on_cells: Dict[str, str] = {}
        self.write_then_raise_cells: Dict[str, str] = {}
        self.get_calls = 0
        self.batch_get_calls = 0
        self.batch_update_calls = 0

    def _strip_sheet(self, range_str: str):
        if "!" in range_str:
            sheet_part, cell_part = range_str.split("!", 1)
            sheet_part = sheet_part.strip("'")
            return sheet_part, cell_part
        return range_str.strip("'"), None

    def _a1_to_coords(self, cell_a1: str):
        col_letters = "".join(c for c in cell_a1 if c.isalpha()).upper()
        row_digits = "".join(c for c in cell_a1 if c.isdigit())
        col_idx = 0
        for ch in col_letters:
            col_idx = col_idx * 26 + (ord(ch) - 64)
        return int(row_digits) - 1, col_idx - 1

    def get(self, spreadsheetId: str, range: str):
        def _run():
            self.get_calls += 1
            sheet_name, _ = self._strip_sheet(range)
            return {"values": [list(r) for r in self.sheets.get(sheet_name, [])]}

        return _FakeExec(_run)

    def batchGet(self, spreadsheetId: str, ranges: List[str]):
        def _run():
            self.batch_get_calls += 1
            value_ranges = []
            for rng in ranges:
                sheet_name, cell_a1 = self._strip_sheet(rng)
                r_idx, c_idx = self._a1_to_coords(cell_a1)
                rows = self.sheets.get(sheet_name, [])
                val = rows[r_idx][c_idx] if r_idx < len(rows) and c_idx < len(rows[r_idx]) else ""
                value_ranges.append({"range": rng, "values": [[val]]})
            return {"valueRanges": value_ranges}

        return _FakeExec(_run)

    def batchUpdate(self, spreadsheetId: str, body: Dict[str, Any]):
        def _run():
            self.batch_update_calls += 1
            data = body.get("data", [])
            for item in data:
                sheet_name, cell_a1 = self._strip_sheet(item["range"])
                if cell_a1 in self.fail_on_cells:
                    raise RuntimeError(self.fail_on_cells[cell_a1])
                r_idx, c_idx = self._a1_to_coords(cell_a1)
                new_val = item["values"][0][0]
                if cell_a1 in self.write_then_raise_cells:
                    self.sheets[sheet_name][r_idx][c_idx] = new_val
                    raise RuntimeError(self.write_then_raise_cells[cell_a1])
                self.sheets[sheet_name][r_idx][c_idx] = new_val
            return {"totalUpdatedCells": len(data)}

        return _FakeExec(_run)

    def append(self, spreadsheetId: str, range: str, valueInputOption: str, insertDataOption: str, body: Dict[str, Any]):
        def _run():
            sheet_name, _ = self._strip_sheet(range)
            target = self.sheets.setdefault(sheet_name, [])
            for r in body.get("values", []):
                target.append(list(r))
            return {"updates": {"updatedRows": len(body.get("values", []))}}

        return _FakeExec(_run)


class FakeGoogleSheetsService:
    def __init__(self, initial_rows: List[List[Any]], sheet_name: str = "Stock"):
        self.values_api = FakeSheetsValuesAPI(initial_rows, sheet_name=sheet_name)

    def spreadsheets(self):
        values_api = self.values_api

        class _Spreadsheets:
            def values(self):
                return values_api

        return _Spreadsheets()


class FakeGeminiClient:
    """Fake google-genai client returning deterministic structured OCR payloads."""

    def __init__(self):
        self.next_payload: Dict[str, Any] = {"slip_reference": "SLIP-001", "entries": [], "warnings": []}

    @property
    def interactions(self):
        parent = self

        class _Interactions:
            def create(self, **kwargs):
                return SimpleNamespace(output_text=json.dumps(parent.next_payload))

        return _Interactions()


class TestBatchDeductionAgent(unittest.TestCase):
    def setUp(self):
        self.temp_dir = tempfile.TemporaryDirectory()
        self.db_path = str(Path(self.temp_dir.name) / "test_ops.duckdb")
        self.settings = Settings(
            spreadsheet_id="test_sheet_id",
            stock_sheet_name="Stock",
            log_sheet_name="Log",
            service_account_file="",
            service_account_json="",
            oauth_credentials_file="",
            oauth_token_file="",
            col_batch="Batch",
            col_product="Product",
            col_quantity="Available Labels",
            gemini_api_key="test-key",
            gemini_ocr_model="gemini-4-hydrogen",
            duckdb_path=self.db_path,
            sync_ttl_seconds=30,
            sheets_batch_chunk_size=500,
            host="127.0.0.1",
            port=8000,
        )
        initial_rows = [
            ["Batch", "Product", "Available Labels"],
            ["B101", "Product A", 5000],
            ["B102", "Product B", 3000],
            ["B103", "Product C", 8000],
        ]
        self.fake_sheet_service = FakeGoogleSheetsService(initial_rows)
        self.fake_ocr_client = FakeGeminiClient()
        self.db = DuckDBStore(self.db_path)
        self.sheets = GoogleSheetsClient(self.settings, service=self.fake_sheet_service)
        self.ocr = SlipOCRService(self.settings, client=self.fake_ocr_client)
        self.app = create_app(
            settings=self.settings,
            db=self.db,
            sheets=self.sheets,
            ocr=self.ocr,
        )
        self.client_ctx = TestClient(self.app)
        self.client = self.client_ctx.__enter__()

    def tearDown(self):
        self.client_ctx.__exit__(None, None, None)
        self.db.close()
        self.temp_dir.cleanup()

    def test_a1_column_helper(self):
        self.assertEqual(col_index_to_a1(0), "A")
        self.assertEqual(col_index_to_a1(25), "Z")
        self.assertEqual(col_index_to_a1(26), "AA")

    def test_prompt_example_end_to_end_order_and_sync(self):
        """Matches exact prompt example: B101(5000->4500), B102(3000->2700), B103(8000->7000)."""
        self.fake_ocr_client.next_payload = {
            "slip_reference": "CH-101",
            "entries": [
                {"seq_order": 1, "batch_number": "B101", "product_name": "Product A", "quantity_raw": "500", "quantity": 500, "quantity_unclear": False, "confidence": "high", "notes": ""},
                {"seq_order": 2, "batch_number": "B102", "product_name": "Product B", "quantity_raw": "300", "quantity": 300, "quantity_unclear": False, "confidence": "high", "notes": ""},
                {"seq_order": 3, "batch_number": "B103", "product_name": "Product C", "quantity_raw": "1000", "quantity": 1000, "quantity_unclear": False, "confidence": "high", "notes": ""},
            ],
            "warnings": [],
        }

        up = self.client.post("/api/slips/upload", files={"file": ("slip1.jpg", b"slip-image-bytes-1", "image/jpeg")})
        self.assertEqual(up.status_code, 200)
        slip = up.json()
        self.assertTrue(slip["ready_to_confirm"])
        self.assertEqual(slip["total_entries"], 3)
        self.assertEqual(slip["total_labels"], 1800)
        self.assertIn("Slip read successfully.", slip["messages"])
        self.assertIn("All batches matched.", slip["messages"])

        conf = self.client.post(f"/api/slips/{slip['slip_id']}/confirm")
        self.assertEqual(conf.status_code, 200)
        res = conf.json()
        self.assertTrue(res["success"])
        self.assertEqual(res["status"], "COMPLETED")
        self.assertIn("500 labels deducted from B101.", res["messages"])
        self.assertIn("Google Sheets synced successfully.", res["messages"])

        # Verify actual Google Sheets cell values updated in-place
        sheet_rows = self.fake_sheet_service.values_api.sheets["Stock"]
        self.assertEqual(sheet_rows[1][2], 4500)
        self.assertEqual(sheet_rows[2][2], 2700)
        self.assertEqual(sheet_rows[3][2], 7000)

        # Verify DuckDB stock stays synchronized
        stock = self.client.get("/api/stock").json()["items"]
        stock_by_batch = {r["batch_id"]: r["available_labels"] for r in stock}
        self.assertEqual(stock_by_batch, {"B101": 4500, "B102": 2700, "B103": 7000})

        # Verify Dashboard & History Search by batch, product, slip ID
        self.assertEqual(self.client.get("/api/history?q=B102").json()["count"], 1)
        self.assertEqual(self.client.get("/api/history?q=Product%20C").json()["count"], 1)
        self.assertEqual(self.client.get(f"/api/history?q={slip['slip_id']}").json()["count"], 3)
        self.assertEqual(self.client.get("/").status_code, 200)

    def test_sequential_cumulative_over_deduction_prevented(self):
        """Multiple lines on the same batch must simulate cumulatively in slip order."""
        self.fake_sheet_service.values_api.sheets["Stock"][1][2] = 700
        self.client.post("/api/sync?force=true")

        self.fake_ocr_client.next_payload = {
            "slip_reference": "CH-102",
            "entries": [
                {"seq_order": 1, "batch_number": "B101", "product_name": "Product A", "quantity_raw": "500", "quantity": 500, "quantity_unclear": False, "confidence": "high", "notes": ""},
                {"seq_order": 2, "batch_number": "B101", "product_name": "Product A", "quantity_raw": "300", "quantity": 300, "quantity_unclear": False, "confidence": "high", "notes": ""},
            ],
            "warnings": [],
        }

        slip = self.client.post("/api/slips/upload", files={"file": ("slip2.jpg", b"slip-image-bytes-2", "image/jpeg")}).json()
        self.assertFalse(slip["ready_to_confirm"])
        self.assertEqual(slip["entries"][0]["validation_status"], "VALID")
        self.assertEqual(slip["entries"][1]["validation_status"], "INSUFFICIENT_STOCK")
        self.assertEqual(self.client.post(f"/api/slips/{slip['slip_id']}/confirm").status_code, 400)
        self.assertEqual(self.fake_sheet_service.values_api.sheets["Stock"][1][2], 700)

    def test_unclear_quantity_and_unmatched_must_verify_before_confirm(self):
        """Unclear quantities and unmatched items are flagged, never silently skipped."""
        self.fake_ocr_client.next_payload = {
            "slip_reference": "CH-103",
            "entries": [
                {"seq_order": 1, "batch_number": "B101", "product_name": "Product A", "quantity_raw": "500?", "quantity": None, "quantity_unclear": True, "confidence": "low", "notes": "Smudged digit"},
                {"seq_order": 2, "batch_number": "B102", "product_name": "Prodct B", "quantity_raw": "300", "quantity": 300, "quantity_unclear": False, "confidence": "medium", "notes": ""},
            ],
            "warnings": [],
        }

        slip = self.client.post("/api/slips/upload", files={"file": ("slip3.jpg", b"slip-image-bytes-3", "image/jpeg")}).json()
        self.assertFalse(slip["ready_to_confirm"])
        self.assertEqual(slip["needs_verification_count"], 1)
        self.assertEqual(slip["unmatched_count"], 1)
        self.assertEqual(self.client.post(f"/api/slips/{slip['slip_id']}/confirm").status_code, 400)

        # Operator corrects both entries and validates
        edits = [
            {"entry_id": slip["entries"][0]["entry_id"], "quantity": 500, "verified": True},
            {"entry_id": slip["entries"][1]["entry_id"], "batch_number": "B102", "product_name": "Product B", "verified": True},
        ]
        val_res = self.client.post(f"/api/slips/{slip['slip_id']}/validate", json={"entries": edits}).json()
        self.assertTrue(val_res["ready_to_confirm"])

        conf = self.client.post(f"/api/slips/{slip['slip_id']}/confirm")
        self.assertEqual(conf.status_code, 200)
        self.assertEqual(conf.json()["status"], "COMPLETED")

    def test_duplicate_slip_blocked_on_image_and_id(self):
        """Never deduct the same slip twice (neither by slip_id nor re-uploading the same image)."""
        self.fake_ocr_client.next_payload = {
            "slip_reference": "CH-104",
            "entries": [
                {"seq_order": 1, "batch_number": "B101", "product_name": "Product A", "quantity_raw": "100", "quantity": 100, "quantity_unclear": False, "confidence": "high", "notes": ""},
            ],
            "warnings": [],
        }
        img_bytes = b"unique-slip-bytes-104"
        slip = self.client.post("/api/slips/upload", files={"file": ("slip4.jpg", img_bytes, "image/jpeg")}).json()
        self.assertEqual(self.client.post(f"/api/slips/{slip['slip_id']}/confirm").status_code, 200)

        # Replay confirm
        self.assertEqual(self.client.post(f"/api/slips/{slip['slip_id']}/confirm").status_code, 400)
        # Re-upload exact same image
        self.assertEqual(self.client.post("/api/slips/upload", files={"file": ("slip4_copy.jpg", img_bytes, "image/jpeg")}).status_code, 400)
        self.assertEqual(self.fake_sheet_service.values_api.sheets["Stock"][1][2], 4900)

    def test_manual_sheet_edit_detection_prevents_stale_deduction(self):
        """Detects manual edits in Google Sheets and blocks stale over-deduction."""
        self.fake_ocr_client.next_payload = {
            "slip_reference": "CH-105",
            "entries": [
                {"seq_order": 1, "batch_number": "B101", "product_name": "Product A", "quantity_raw": "500", "quantity": 500, "quantity_unclear": False, "confidence": "high", "notes": ""},
            ],
            "warnings": [],
        }
        slip = self.client.post("/api/slips/upload", files={"file": ("slip5.jpg", b"slip-image-bytes-5", "image/jpeg")}).json()
        self.assertTrue(slip["ready_to_confirm"])

        # External user manually lowers B101 in Google Sheets to 200
        self.fake_sheet_service.values_api.sheets["Stock"][1][2] = 200

        conf = self.client.post(f"/api/slips/{slip['slip_id']}/confirm")
        self.assertEqual(conf.status_code, 400)
        self.assertEqual(self.fake_sheet_service.values_api.sheets["Stock"][1][2], 200)

        # Verify DuckDB synced to the manual edit
        stock = self.client.get("/api/stock?q=B101").json()["items"]
        self.assertEqual(stock[0]["available_labels"], 200)

    def test_partial_failure_and_reconciliation_no_double_deduction(self):
        """Partial update records per-row status, reconciles Sheets vs DuckDB, and avoids double deduction."""
        # Force 1 cell per chunk so chunk 1 succeeds and chunk 2 fails
        self.app.state.settings = Settings(**{**self.settings.__dict__, "sheets_batch_chunk_size": 1})
        self.app.state.engine.settings = self.app.state.settings
        self.app.state.sheets.settings = self.app.state.settings

        self.fake_ocr_client.next_payload = {
            "slip_reference": "CH-106",
            "entries": [
                {"seq_order": 1, "batch_number": "B101", "product_name": "Product A", "quantity_raw": "500", "quantity": 500, "quantity_unclear": False, "confidence": "high", "notes": ""},
                {"seq_order": 2, "batch_number": "B102", "product_name": "Product B", "quantity_raw": "300", "quantity": 300, "quantity_unclear": False, "confidence": "high", "notes": ""},
            ],
            "warnings": [],
        }
        slip = self.client.post("/api/slips/upload", files={"file": ("slip6.jpg", b"slip-image-bytes-6", "image/jpeg")}).json()

        # Case A: C3 fails before reaching Google Sheets
        self.fake_sheet_service.values_api.fail_on_cells["C3"] = "Simulated network timeout"
        conf = self.client.post(f"/api/slips/{slip['slip_id']}/confirm").json()
        self.assertFalse(conf["success"])
        self.assertEqual(conf["status"], "PARTIAL_SYNC")
        self.assertEqual(conf["processed_entries"], 1)
        self.assertEqual(conf["failed_entries"], 1)
        self.assertEqual(self.fake_sheet_service.values_api.sheets["Stock"][1][2], 4500)
        self.assertEqual(self.fake_sheet_service.values_api.sheets["Stock"][2][2], 3000)

        # Re-confirm must be rejected while PARTIAL_SYNC
        self.assertEqual(self.client.post(f"/api/slips/{slip['slip_id']}/confirm").status_code, 400)

        # Clear failure and retry via reconciliation -> updates ONLY C3, leaves C2 at 4500
        self.fake_sheet_service.values_api.fail_on_cells.clear()
        retry = self.client.post(f"/api/slips/{slip['slip_id']}/retry-sync").json()
        self.assertTrue(retry["success"])
        self.assertEqual(self.fake_sheet_service.values_api.sheets["Stock"][1][2], 4500)
        self.assertEqual(self.fake_sheet_service.values_api.sheets["Stock"][2][2], 2700)
        slip_after = self.client.get(f"/api/slips/{slip['slip_id']}").json()
        self.assertEqual(slip_after["status"], "COMPLETED")

    def test_reconcile_already_landed_write_after_timeout(self):
        """If a write landed on Google Sheets before returning an error, reconcile marks RECONCILED without re-deducting."""
        self.fake_sheet_service.values_api.write_then_raise_cells["C2"] = "Connection dropped after write"
        self.fake_ocr_client.next_payload = {
            "slip_reference": "CH-107",
            "entries": [
                {"seq_order": 1, "batch_number": "B101", "product_name": "Product A", "quantity_raw": "500", "quantity": 500, "quantity_unclear": False, "confidence": "high", "notes": ""},
            ],
            "warnings": [],
        }
        slip = self.client.post("/api/slips/upload", files={"file": ("slip7.jpg", b"slip-image-bytes-7", "image/jpeg")}).json()
        conf = self.client.post(f"/api/slips/{slip['slip_id']}/confirm").json()
        self.assertEqual(conf["status"], "SYNC_FAILED")
        # Live Sheet already has 4500!
        self.assertEqual(self.fake_sheet_service.values_api.sheets["Stock"][1][2], 4500)

        self.fake_sheet_service.values_api.write_then_raise_cells.clear()
        updates_before = self.fake_sheet_service.values_api.batch_update_calls
        retry = self.client.post(f"/api/slips/{slip['slip_id']}/retry-sync").json()
        self.assertTrue(retry["success"])
        # Reconcile recognized 4500 on sheet and did NOT execute a second batchUpdate write!
        self.assertEqual(self.fake_sheet_service.values_api.batch_update_calls, updates_before)
        self.assertEqual(self.fake_sheet_service.values_api.sheets["Stock"][1][2], 4500)

    def test_duplicate_rows_in_sheet_and_multi_line_same_batch_success(self):
        """Duplicate rows in sheet are flagged safely; valid multi-line deductions on same batch collapse to final cell balance."""
        # 1. Valid multi-line deduction on same batch B101 (5000 -> 4500 -> 4200)
        self.fake_ocr_client.next_payload = {
            "slip_reference": "CH-108",
            "entries": [
                {"seq_order": 1, "batch_number": "B101", "product_name": "Product A", "quantity_raw": "500", "quantity": 500, "quantity_unclear": False, "confidence": "high", "notes": ""},
                {"seq_order": 2, "batch_number": "B101", "product_name": "Product A", "quantity_raw": "300", "quantity": 300, "quantity_unclear": False, "confidence": "high", "notes": ""},
            ],
            "warnings": [],
        }
        slip = self.client.post("/api/slips/upload", files={"file": ("slip8.jpg", b"slip-image-bytes-8", "image/jpeg")}).json()
        self.assertTrue(slip["ready_to_confirm"])
        self.assertEqual(slip["entries"][0]["remaining_after"], 4500)
        self.assertEqual(slip["entries"][1]["available_before"], 4500)
        self.assertEqual(slip["entries"][1]["remaining_after"], 4200)

        conf = self.client.post(f"/api/slips/{slip['slip_id']}/confirm").json()
        self.assertTrue(conf["success"])
        self.assertEqual(self.fake_sheet_service.values_api.sheets["Stock"][1][2], 4200)

        # 2. Incremental sync detects no change when sheet matches DuckDB
        sync_unchanged = self.client.post("/api/sync").json()
        self.assertTrue(sync_unchanged["synced"])
        self.assertFalse(sync_unchanged["changed"])

        # 3. Duplicate row added directly in Google Sheet -> flagged DUPLICATE_IN_SHEET
        self.fake_sheet_service.values_api.sheets["Stock"].append(["B101", "Product A", 100])
        sync_dup = self.client.post("/api/sync?force=true").json()
        self.assertTrue(sync_dup["synced"])
        self.fake_ocr_client.next_payload = {
            "slip_reference": "CH-109",
            "entries": [
                {"seq_order": 1, "batch_number": "B101", "product_name": "Product A", "quantity_raw": "50", "quantity": 50, "quantity_unclear": False, "confidence": "high", "notes": ""},
            ],
            "warnings": [],
        }
        slip_dup = self.client.post("/api/slips/upload", files={"file": ("slip9.jpg", b"slip-image-bytes-9", "image/jpeg")}).json()
        self.assertFalse(slip_dup["ready_to_confirm"])
        self.assertEqual(slip_dup["entries"][0]["validation_status"], "DUPLICATE_IN_SHEET")

    def test_grouped_handwritten_slip_volume_matching(self):
        """Grouped slips (batch header + volume rows) resolve prefix+volume via batch_id and flag missing SKUs."""
        self.fake_sheet_service.values_api.sheets["Stock"] = [
            ["Batch", "Product", "Available Labels"],
            ["LL-2601", "LL - 1000mL", 8500],
            ["LL-2601", "LL - 250mL", 4000],
            ["TZ-2603", "TZ - 250 mL", 3280],
            ["TZ-2603", "TZ - 100 mL", 4820],
        ]
        self.client.post("/api/sync?force=true")

        # Simulate OCR returning volume-only product names under batch headers (TZ - 500 mL missing from sheet)
        self.fake_ocr_client.next_payload = {
            "slip_reference": "HAND-01",
            "entries": [
                {"seq_order": 1, "batch_number": "LL-2601", "product_name": "1000ml", "quantity_raw": "87", "quantity": 87, "quantity_unclear": False, "confidence": "high", "notes": ""},
                {"seq_order": 2, "batch_number": "LL-2601", "product_name": "250ml", "quantity_raw": "45", "quantity": 45, "quantity_unclear": False, "confidence": "high", "notes": ""},
                {"seq_order": 3, "batch_number": "TZ-2603", "product_name": "250ml", "quantity_raw": "90", "quantity": 90, "quantity_unclear": False, "confidence": "high", "notes": ""},
                {"seq_order": 4, "batch_number": "TZ-2603", "product_name": "500ml", "quantity_raw": "25", "quantity": 25, "quantity_unclear": False, "confidence": "high", "notes": ""},
                {"seq_order": 5, "batch_number": "TZ-2603", "product_name": "100ml", "quantity_raw": "300", "quantity": 300, "quantity_unclear": False, "confidence": "high", "notes": ""},
            ],
            "warnings": [],
        }

        slip = self.client.post("/api/slips/upload", files={"file": ("hand_slip.jpg", b"handwritten-slip-bytes", "image/jpeg")}).json()
        self.assertFalse(slip["ready_to_confirm"])
        self.assertEqual(slip["total_entries"], 5)
        self.assertEqual(slip["entries"][0]["matched_product"], "LL - 1000mL")
        self.assertEqual(slip["entries"][1]["matched_product"], "LL - 250mL")
        self.assertEqual(slip["entries"][2]["matched_product"], "TZ - 250 mL")
        self.assertEqual(slip["entries"][3]["validation_status"], "UNMATCHED")
        self.assertEqual(slip["entries"][4]["matched_product"], "TZ - 100 mL")


if __name__ == "__main__":
    unittest.main()
