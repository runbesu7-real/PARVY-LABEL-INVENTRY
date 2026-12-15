"""Cognitive Operations & Reasoning Agent backed by DuckDB and Google Sheets."""

from __future__ import annotations

import ast
import asyncio
import json
import operator
import re
from concurrent.futures import ThreadPoolExecutor
from typing import Any, Dict, List

from backend.config import Settings
from backend.db import DuckDBStore, iso_utc, utc_now
from backend.deduction_engine import DeductionEngine
from backend.models import AgentChatResponse, VerificationVerdict

_SAFE_BIN_OPS = {
    ast.Add: operator.add,
    ast.Sub: operator.sub,
    ast.Mult: operator.mul,
    ast.Div: operator.truediv,
    ast.FloorDiv: operator.floordiv,
    ast.Mod: operator.mod,
    ast.Pow: operator.pow,
}
_SAFE_UNARY_OPS = {ast.UAdd: operator.pos, ast.USub: operator.neg}


def safe_eval_math(expression: str) -> float:
    """Safely evaluate basic arithmetic expressions without arbitrary code execution."""
    node = ast.parse((expression or "").strip(), mode="eval")

    def _eval(n: ast.AST) -> float:
        if isinstance(n, ast.Expression):
            return _eval(n.body)
        if isinstance(n, ast.Constant) and isinstance(n.value, (int, float)):
            return float(n.value)
        if isinstance(n, ast.BinOp) and type(n.op) in _SAFE_BIN_OPS:
            return float(_SAFE_BIN_OPS[type(n.op)](_eval(n.left), _eval(n.right)))
        if isinstance(n, ast.UnaryOp) and type(n.op) in _SAFE_UNARY_OPS:
            return float(_SAFE_UNARY_OPS[type(n.op)](_eval(n.operand)))
        raise ValueError(f"Unsupported expression element: {type(n).__name__}")

    return _eval(node)


AGENT_ROLE_PROMPT = """You are the Parvy Pharma Batch Label Operations & Analytical Reasoning Agent.

YOUR ROLE & ARCHITECTURE:
You sit in the live loop: Google Sheets (Source of Truth) <-> DuckDB (Fast Analytical Brain & Cognitive Memory) <-> You <-> Operator.
You have two core responsibilities:
1. Paper Slip Deductions: Help the operator understand slip extractions, batch/product mismatches, unclear quantities, cumulative stock impact, partial sync issues, and reconciliation.
2. Data Reasoning & Problem Solving: Answer natural questions, comparisons, shortage projections, burn-rate math, audit checks, and "why / what-if" questions about the live spreadsheet data stored in DuckDB.

STRICT OPERATING RULES:
- Speak naturally, clearly, and concisely like a sharp operations specialist. Never sound robotic or use canned templates.
- NEVER guess or invent any batch ID, product name, quantity, date, or sync state. Always query DuckDB (`query_duckdb_sql`) first when a question depends on sheet stock, slips, or deduction history.
- Use DuckDB SQL aggregations (SUM, COUNT, arithmetic, sorting, ratios) directly in `query_duckdb_sql` to minimize round-trips; reserve `evaluate_math` for complex follow-up calculations.
- Use `sync_with_google_sheets` only when the user asks to refresh live Google Sheets data.
- Use `remember_fact` whenever the operator teaches a rule, preference, alias, or operational note worth keeping across sessions.
- If data is missing from DuckDB/Sheets or ambiguous, say so honestly instead of making up an answer.

DUCKDB SCHEMA YOU CAN QUERY (read-only SELECT / WITH):
- `stock_batches(batch_id, product_name, batch_norm, product_norm, available_labels, sheet_row, sheet_cell_a1, has_duplicate_in_sheet, synced_at)`
- `slips(slip_id, slip_reference, source_filename, status, total_entries, total_labels, processed_entries, failed_entries, status_message, created_at, confirmed_at, synced_at)`
- `slip_entries(entry_id, slip_id, seq_order, raw_batch, raw_product, raw_quantity, requested_qty, quantity_unclear, matched_batch, matched_product, available_before, remaining_after, validation_status, validation_message, execution_status, sync_error)`
- `deduction_ledger(tx_id, slip_id, seq_order, batch_id, product_name, quantity_deducted, available_before, remaining_after, sheet_cell_a1, sync_status, sync_error, created_at, synced_at)`
- `cognitive_episodic_memory(episode_id, event_type, summary, details_json, outcome, created_at)`
- `cognitive_semantic_memory(mem_key, mem_value, category, confidence, access_count, source, updated_at)`
- `sync_metadata(key, value, updated_at)`"""


VERIFICATION_SYSTEM_PROMPT = """You are the Agent's Metacognitive Verification Critic (human-brain fact-checker).
Before the agent sends its draft reply to the user, verify strictly against the retrieved DuckDB SQL / tool evidence:
1. Every batch ID, product name, stock quantity, deduction count, slip status, and timestamp in the draft must match the tool evidence.
2. Every calculation, comparison, and reasoning conclusion must follow logically and arithmetically from the evidence.
3. If the draft makes an unsupported claim, wrong calculation, or contradicts the evidence, set `is_correct = false`, list the exact `issues`, and write a clean, natural `corrected_answer` grounded strictly in the evidence.
4. If the draft is accurate and grounded (or appropriately states what is unknown/missing), set `is_correct = true`."""


AGENT_TOOLS = [
    {
        "type": "function",
        "name": "query_duckdb_sql",
        "description": "Execute a read-only SELECT or WITH SQL query on DuckDB to inspect live stock, slips, deduction history, or cognitive memories.",
        "parameters": {
            "type": "object",
            "properties": {
                "sql": {"type": "string", "description": "Valid DuckDB read-only SELECT or WITH query."},
            },
            "required": ["sql"],
        },
    },
    {
        "type": "function",
        "name": "sync_with_google_sheets",
        "description": "Synchronize DuckDB with Google Sheets (primary source of truth) and detect any direct manual sheet edits.",
        "parameters": {
            "type": "object",
            "properties": {
                "force": {"type": "boolean", "description": "Force full refresh from Google Sheets."},
            },
        },
    },
    {
        "type": "function",
        "name": "recall_memories",
        "description": "Search cognitive semantic and episodic memories for learned rules, preferences, SKU aliases, or past events.",
        "parameters": {
            "type": "object",
            "properties": {
                "query": {"type": "string", "description": "Optional keyword filter."},
            },
        },
    },
    {
        "type": "function",
        "name": "remember_fact",
        "description": "Store a learned operational rule, user preference, or product/batch note in DuckDB semantic memory.",
        "parameters": {
            "type": "object",
            "properties": {
                "mem_key": {"type": "string", "description": "Short descriptive snake_case key."},
                "mem_value": {"type": "string", "description": "Fact or rule to remember."},
                "category": {"type": "string", "description": "Category such as rule, alias, preference, or alert."},
            },
            "required": ["mem_key", "mem_value"],
        },
    },
    {
        "type": "function",
        "name": "evaluate_math",
        "description": "Evaluate exact arithmetic expressions when solving reasoning or stock projection problems.",
        "parameters": {
            "type": "object",
            "properties": {
                "expression": {"type": "string", "description": "Arithmetic expression like '(5000 - 500) / 300'."},
            },
            "required": ["expression"],
        },
    },
]


class CognitiveAgent:
    """Natural-language reasoning agent with DuckDB cognitive memory and self-verification."""

    def __init__(
        self,
        settings: Settings,
        db: DuckDBStore,
        engine: DeductionEngine,
        client: Any = None,
    ):
        self.settings = settings
        self.db = db
        self.engine = engine
        self._client = client

    def _get_client(self) -> Any:
        if self._client is not None:
            return self._client
        if not self.settings.gemini_api_key:
            raise RuntimeError("GEMINI_API_KEY is not configured for natural AI reasoning.")
        from google import genai

        self._client = genai.Client(api_key=self.settings.gemini_api_key)
        return self._client

    async def chat(self, message: str, session_id: str = "default") -> AgentChatResponse:
        clean_msg = (message or "").strip()
        if not clean_msg:
            raise ValueError("Message cannot be empty.")

        return await asyncio.to_thread(self._chat_sync, clean_msg, session_id)

    def _build_cognitive_context(self, session_id: str) -> str:
        metrics = self.db.get_dashboard_metrics()
        semantic = self.db.get_semantic_memories(limit=8)
        episodic = self.db.get_episodic_memories(limit=4)

        sem_lines = "\n".join(
            f"- [{m['category']}] {m['mem_key']}: {m['mem_value']} (conf={m['confidence']:.2f})"
            for m in semantic
        ) or "- None stored yet."
        ep_lines = "\n".join(
            f"- {e['created_at']} [{e['event_type']}/{e['outcome']}]: {e['summary'][:160]}"
            for e in episodic
        ) or "- No recorded episodes yet."

        return (
            f"{AGENT_ROLE_PROMPT}\n\n"
            f"[LIVE DUCKDB STATUS]\n"
            f"- Stock rows cached: {metrics['total_stock_rows']} ({metrics['total_available_labels']} total labels)\n"
            f"- Pending sync entries: {metrics['pending_sync_count']}\n"
            f"- Last sync: {metrics['last_sync_time'] or 'Never'}\n\n"
            f"[COGNITIVE SEMANTIC MEMORY]\n{sem_lines}\n\n"
            f"[RECENT EPISODIC MEMORY]\n{ep_lines}"
        )

    def _execute_tool(
        self,
        name: str,
        args: Dict[str, Any],
        sql_log: List[str],
        learned_log: List[str],
    ) -> Dict[str, Any]:
        if name == "query_duckdb_sql":
            sql = str(args.get("sql", ""))
            sql_log.append(sql)
            try:
                return self.db.run_readonly_sql(sql)
            except Exception as exc:
                return {"error": str(exc)}

        if name == "sync_with_google_sheets":
            force = bool(args.get("force", False))
            try:
                with self.engine._state_rlock:
                    res = self.engine._sync_stock_sync(force=force)
                return res.model_dump()
            except Exception as exc:
                return {"synced": False, "error": str(exc)}

        if name == "recall_memories":
            query = str(args.get("query", ""))
            return {
                "semantic": self.db.get_semantic_memories(query=query, limit=20),
                "episodic": self.db.get_episodic_memories(limit=10),
            }

        if name == "remember_fact":
            key = str(args.get("mem_key", "")).strip()
            val = str(args.get("mem_value", "")).strip()
            cat = str(args.get("category", "domain")).strip() or "domain"
            self.db.upsert_semantic_memory(key, val, category=cat, confidence=0.95, source="agent")
            learned_log.append(f"{key}={val}")
            return {"saved": True, "mem_key": key, "mem_value": val, "category": cat}

        if name == "evaluate_math":
            expr = str(args.get("expression", ""))
            try:
                val = safe_eval_math(expr)
                return {"expression": expr, "result": int(val) if val.is_integer() else round(val, 6)}
            except Exception as exc:
                return {"expression": expr, "error": str(exc)}

        return {"error": f"Unknown tool '{name}'"}

    def _compact_evidence_json(self, evidence_records: List[Dict[str, Any]]) -> str:
        compact = []
        for rec in evidence_records:
            item = dict(rec)
            res = item.get("result")
            if isinstance(res, dict) and isinstance(res.get("rows"), list) and len(res["rows"]) > 30:
                item["result"] = {**res, "rows": res["rows"][:30], "truncated_for_critic": True}
            raw = json.dumps(item, default=str)
            if len(raw) <= 3500:
                compact.append(item)
            else:
                compact.append({"tool": item.get("tool"), "args": item.get("args"), "result_preview": raw[:3000]})
        return json.dumps(compact, default=str)

    def _verify_draft_answer(
        self,
        client: Any,
        question: str,
        draft_answer: str,
        evidence_records: List[Dict[str, Any]],
    ) -> VerificationVerdict:
        """Metacognitive critic pass verifying draft against DuckDB tool evidence."""
        # Skip critic only for non-numeric conversational replies without inventory/status claims
        has_digits = bool(re.search(r"\d", draft_answer))
        has_domain_claim = bool(
            re.search(
                r"\b(stock|shortage|critical|monitor|adequate|deduct\w*|sync\w*|batch|labels?|remaining|balance|slip)\b",
                draft_answer,
                re.IGNORECASE,
            )
        )
        if not evidence_records and not has_digits and not has_domain_claim:
            return VerificationVerdict(is_correct=True, confidence=0.95, issues=[])

        evidence_blob = self._compact_evidence_json(evidence_records)
        critic_prompt = (
            f"USER QUESTION:\n{question}\n\n"
            f"RETRIEVED DUCKDB / TOOL EVIDENCE:\n{evidence_blob}\n\n"
            f"DRAFT ANSWER TO VERIFY:\n{draft_answer}\n\n"
            "Verify whether every factual claim, stock count, batch ID, product name, and calculation "
            "in the draft answer is accurately supported by the evidence."
        )
        verdict_interaction = client.interactions.create(
            model=self.settings.gemini_critic_model,
            system_instruction=VERIFICATION_SYSTEM_PROMPT,
            input=critic_prompt,
            generation_config={
                "thinking_level": self.settings.gemini_critic_thinking_level,
                "max_output_tokens": 512,
            },
            response_format={
                "type": "text",
                "mime_type": "application/json",
                "schema": VerificationVerdict.model_json_schema(),
            },
            store=False,
        )
        if not verdict_interaction.output_text:
            return VerificationVerdict(is_correct=True, confidence=0.85, issues=[])
        return VerificationVerdict.model_validate_json(verdict_interaction.output_text)

    def _chat_sync(self, message: str, session_id: str) -> AgentChatResponse:
        client = self._get_client()
        system_prompt = self._build_cognitive_context(session_id)

        # Build working memory history + current question
        working_turns = self.db.get_working_memory(session_id, limit=6, include_evidence=False)
        history: List[Dict[str, Any]] = []
        for t in working_turns:
            if t["role"] == "user":
                history.append({"type": "user_input", "content": [{"type": "text", "text": t["content"]}]})
            else:
                history.append({"type": "model_output", "content": [{"type": "text", "text": t["content"][:600]}]})
        history.append({"type": "user_input", "content": [{"type": "text", "text": message}]})

        tools_used: List[str] = []
        sql_queries: List[str] = []
        memories_learned: List[str] = []
        evidence_records: List[Dict[str, Any]] = []
        draft_answer = ""

        for _ in range(5):
            interaction = client.interactions.create(
                model=self.settings.gemini_agent_model,
                system_instruction=system_prompt,
                input=history,
                tools=AGENT_TOOLS,
                generation_config={
                    "thinking_level": self.settings.gemini_agent_thinking_level,
                    "max_output_tokens": 2048,
                },
                store=False,
            )

            steps = getattr(interaction, "steps", None) or []
            for step in steps:
                history.append(step.model_dump() if hasattr(step, "model_dump") else step)

            fc_steps = [s for s in steps if getattr(s, "type", None) == "function_call"]
            if not fc_steps:
                draft_answer = (getattr(interaction, "output_text", None) or "").strip()
                break
            draft_answer = ""

            if len(fc_steps) > 1:
                def _run_fc(fc_item: Any) -> Dict[str, Any]:
                    fn_name_i = fc_item.name
                    fn_args_i = dict(fc_item.arguments or {})
                    loc_sql: List[str] = []
                    loc_mem: List[str] = []
                    res_i = self._execute_tool(fn_name_i, fn_args_i, loc_sql, loc_mem)
                    return {
                        "fc": fc_item,
                        "name": fn_name_i,
                        "args": fn_args_i,
                        "res": res_i,
                        "sql": loc_sql,
                        "mem": loc_mem,
                    }

                with ThreadPoolExecutor(max_workers=min(4, len(fc_steps))) as pool:
                    results_list = list(pool.map(_run_fc, fc_steps))
                for item in results_list:
                    tools_used.append(item["name"])
                    sql_queries.extend(item["sql"])
                    memories_learned.extend(item["mem"])
                    evidence_records.append({"tool": item["name"], "args": item["args"], "result": item["res"]})
                    history.append(
                        {
                            "type": "function_result",
                            "name": item["name"],
                            "call_id": item["fc"].id,
                            "result": [{"type": "text", "text": json.dumps(item["res"], default=str)}],
                        }
                    )
            else:
                for fc in fc_steps:
                    fn_name = fc.name
                    fn_args = dict(fc.arguments or {})
                    tools_used.append(fn_name)
                    tool_res = self._execute_tool(fn_name, fn_args, sql_queries, memories_learned)
                    evidence_records.append({"tool": fn_name, "args": fn_args, "result": tool_res})
                    history.append(
                        {
                            "type": "function_result",
                            "name": fn_name,
                            "call_id": fc.id,
                            "result": [{"type": "text", "text": json.dumps(tool_res, default=str)}],
                        }
                    )

            if getattr(interaction, "output_text", None):
                draft_answer = interaction.output_text.strip()

        if not draft_answer and tools_used:
            final_interaction = client.interactions.create(
                model=self.settings.gemini_agent_model,
                system_instruction=system_prompt,
                input=history,
                generation_config={
                    "thinking_level": self.settings.gemini_agent_thinking_level,
                    "max_output_tokens": 2048,
                },
                store=False,
            )
            draft_answer = (getattr(final_interaction, "output_text", None) or "").strip()

        if not draft_answer:
            raise RuntimeError("Agent model returned an empty response.")

        # Metacognitive verification pass before sending to user
        verdict = self._verify_draft_answer(client, message, draft_answer, evidence_records)
        final_answer = draft_answer
        self_corrected = False
        cleaned_correction = (verdict.corrected_answer or "").strip()
        if not verdict.is_correct and cleaned_correction:
            final_answer = cleaned_correction
            self_corrected = True

        self.db.log_verification(
            session_id=session_id,
            user_question=message,
            draft_answer=draft_answer,
            is_verified=verdict.is_correct or self_corrected,
            confidence=verdict.confidence,
            issues=verdict.issues,
            final_answer=final_answer,
        )

        # Persist to cognitive working & episodic memory
        self.db.add_working_turn(session_id, "user", message)
        self.db.add_working_turn(session_id, "assistant", final_answer, evidence=evidence_records)
        if memories_learned or self_corrected:
            ep_summary = (
                f"Answered '{message[:80]}' (self-corrected: {self_corrected}, learned: {len(memories_learned)})"
            )
            self.db.add_episodic_memory("reasoning_turn", ep_summary, {"tools": tools_used}, outcome="OK")

        return AgentChatResponse(
            session_id=session_id,
            answer=final_answer,
            verified=verdict.is_correct or self_corrected,
            self_corrected=self_corrected,
            confidence=verdict.confidence,
            issues_caught=verdict.issues,
            tools_used=tools_used,
            sql_queries=sql_queries,
            memories_learned=memories_learned,
            created_at=iso_utc(utc_now()),
        )
