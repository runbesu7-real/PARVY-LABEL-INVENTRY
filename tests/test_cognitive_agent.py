import json
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from typing import Any, Dict, List

from fastapi.testclient import TestClient

from backend.cognitive_agent import safe_eval_math
from backend.config import Settings
from backend.db import DuckDBStore
from backend.ocr import SlipOCRService
from backend.sheets_client import GoogleSheetsClient
from server import create_app
from tests.test_batch_deduction_agent import FakeGeminiClient, FakeGoogleSheetsService


class FakeReasoningClient:
    """Fake google-genai client returning scripted multi-turn tool calls and critic verdicts."""

    def __init__(self, script: List[SimpleNamespace]):
        self._script = list(script)
        self.calls: List[Dict[str, Any]] = []

    @property
    def interactions(self):
        parent = self

        class _Interactions:
            def create(self, **kwargs):
                parent.calls.append(kwargs)
                if not parent._script:
                    raise RuntimeError("FakeReasoningClient script exhausted")
                return parent._script.pop(0)

        return _Interactions()


class TestCognitiveAgent(unittest.TestCase):
    def setUp(self):
        self.temp_dir = tempfile.TemporaryDirectory()
        self.db_path = str(Path(self.temp_dir.name) / "test_cog.duckdb")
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
        ]
        self.fake_sheet_service = FakeGoogleSheetsService(initial_rows)
        self.fake_ocr_client = FakeGeminiClient()
        self.fake_agent_client = FakeReasoningClient([])
        self.db = DuckDBStore(self.db_path)
        self.sheets = GoogleSheetsClient(self.settings, service=self.fake_sheet_service)
        self.ocr = SlipOCRService(self.settings, client=self.fake_ocr_client)
        self.app = create_app(
            settings=self.settings,
            db=self.db,
            sheets=self.sheets,
            ocr=self.ocr,
            agent_client=self.fake_agent_client,
        )
        self.client_ctx = TestClient(self.app)
        self.client = self.client_ctx.__enter__()
        self.client.post("/api/sync?force=true")

    def tearDown(self):
        self.client_ctx.__exit__(None, None, None)
        self.db.close()
        self.temp_dir.cleanup()

    def test_readonly_sql_enforcement(self):
        res = self.db.run_readonly_sql(
            "SELECT batch_id, product_name, available_labels FROM stock_batches ORDER BY batch_id"
        )
        self.assertEqual(res["row_count"], 2)
        self.assertEqual(res["rows"][0]["available_labels"], 5000)

        for unsafe_sql in [
            "DROP TABLE stock_batches",
            "DELETE FROM stock_batches",
            "INSERT INTO stock_batches VALUES ('X', 'Y', 1)",
            "SELECT * FROM stock_batches; DROP TABLE slips",
            "PRAGMA table_info('stock_batches')",
        ]:
            with self.assertRaises(ValueError):
                self.db.run_readonly_sql(unsafe_sql)

    def test_safe_eval_math(self):
        self.assertEqual(safe_eval_math("(5000 - 500) / 300"), 15.0)
        with self.assertRaises(ValueError):
            safe_eval_math("__import__('os').system('echo nope')")

    def test_reasoning_memory_and_self_correction_pipeline(self):
        step_fc_sql = SimpleNamespace(
            type="function_call",
            id="fc_1",
            name="query_duckdb_sql",
            arguments={"sql": "SELECT batch_id, product_name, available_labels FROM stock_batches WHERE batch_id = 'B101'"},
        )
        step_fc_math = SimpleNamespace(
            type="function_call",
            id="fc_2",
            name="evaluate_math",
            arguments={"expression": "5000 - 1000"},
        )
        step_fc_mem = SimpleNamespace(
            type="function_call",
            id="fc_3",
            name="remember_fact",
            arguments={
                "mem_key": "safety_threshold_a",
                "mem_value": "Alert when Product A drops below 1000 labels",
                "category": "rule",
            },
        )
        self.fake_agent_client._script = [
            # Round 1: query DuckDB + math + persist semantic rule
            SimpleNamespace(steps=[step_fc_sql, step_fc_math, step_fc_mem], output_text=""),
            # Round 2: intentionally flawed draft (wrong stock 4000)
            SimpleNamespace(steps=[], output_text="Product A (B101) currently has 4,000 labels left."),
            # Round 3: critic detects discrepancy against live SQL result 5000 and repairs reply
            SimpleNamespace(
                output_text=json.dumps(
                    {
                        "is_correct": False,
                        "confidence": 0.96,
                        "issues": ["Draft said 4,000 labels, but SQL returned 5,000 available labels."],
                        "corrected_answer": "Batch B101 (Product A) has 5,000 labels available (4,000 labels above your 1,000-label threshold).",
                    }
                )
            ),
        ]

        resp = self.client.post(
            "/api/agent/chat",
            json={"session_id": "op1", "message": "Check B101 stock and remember my 1000 alert threshold"},
        )
        self.assertEqual(resp.status_code, 200)
        body = resp.json()
        self.assertTrue(body["verified"])
        self.assertTrue(body["self_corrected"])
        self.assertIn("5,000", body["answer"])
        self.assertIn("query_duckdb_sql", body["tools_used"])
        self.assertIn("safety_threshold_a=Alert when Product A drops below 1000 labels", body["memories_learned"])

        mems = self.client.get("/api/agent/memories").json()
        self.assertEqual(mems["semantic"][0]["mem_key"], "safety_threshold_a")
        self.assertTrue(any(ep["event_type"] == "reasoning_turn" for ep in mems["episodic"]))

        del_res = self.client.delete("/api/agent/memories/safety_threshold_a")
        self.assertEqual(del_res.status_code, 200)
        self.assertEqual(self.client.delete("/api/agent/memories/safety_threshold_a").status_code, 404)

    def test_verified_pass_without_self_correction(self):
        self.fake_agent_client._script = [
            SimpleNamespace(
                steps=[
                    SimpleNamespace(
                        type="function_call",
                        id="fc_1",
                        name="query_duckdb_sql",
                        arguments={"sql": "SELECT COUNT(*) AS cnt, SUM(available_labels) AS total FROM stock_batches"},
                    )
                ],
                output_text="",
            ),
            SimpleNamespace(steps=[], output_text="You currently track 2 batches totaling 8,000 labels."),
            SimpleNamespace(
                output_text=json.dumps(
                    {
                        "is_correct": True,
                        "confidence": 0.99,
                        "issues": [],
                        "corrected_answer": None,
                    }
                )
            ),
        ]

        resp = self.client.post("/api/agent/chat", json={"session_id": "op2", "message": "Summarize live stock"})
        self.assertEqual(resp.status_code, 200)
        body = resp.json()
        self.assertTrue(body["verified"])
        self.assertFalse(body["self_corrected"])
        self.assertIn("8,000", body["answer"])
        # Verify agent loop used fast gemini-4-argon low-thinking tier and critic used gemini-3.5-flash-lite
        self.assertEqual(self.fake_agent_client.calls[0]["model"], "gemini-4-argon")
        self.assertEqual(self.fake_agent_client.calls[0]["generation_config"]["thinking_level"], "low")
        self.assertEqual(self.fake_agent_client.calls[2]["model"], "gemini-3.5-flash-lite")
        self.assertEqual(self.fake_agent_client.calls[2]["generation_config"]["thinking_level"], "minimal")

    def test_non_numeric_reply_skips_second_critic_llm_call(self):
        self.fake_agent_client._script = [
            SimpleNamespace(steps=[], output_text="Hello! How can I assist you today?"),
        ]

        resp = self.client.post("/api/agent/chat", json={"session_id": "op3", "message": "hello"})
        self.assertEqual(resp.status_code, 200)
        body = resp.json()
        self.assertTrue(body["verified"])
        self.assertFalse(body["self_corrected"])
        self.assertEqual(len(self.fake_agent_client.calls), 1)

    def test_get_slip_endpoint_readonly_returns_summary(self):
        self.fake_ocr_client.next_payload = {
            "slip_reference": "CH-200",
            "entries": [
                {"seq_order": 1, "batch_number": "B101", "product_name": "Product A", "quantity_raw": "50", "quantity": 50, "quantity_unclear": False, "confidence": "high", "notes": ""},
            ],
            "warnings": [],
        }
        slip = self.client.post("/api/slips/upload", files={"file": ("s200.jpg", b"s200-img", "image/jpeg")}).json()
        got = self.client.get(f"/api/slips/{slip['slip_id']}")
        self.assertEqual(got.status_code, 200)
        self.assertEqual(got.json()["slip_id"], slip["slip_id"])


if __name__ == "__main__":
    unittest.main()
