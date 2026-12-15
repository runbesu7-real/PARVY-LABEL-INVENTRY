"""Cognitive memory (working, episodic, semantic), verification log, and read-only SQL store mixin."""

from __future__ import annotations

import datetime
import json
import re
import uuid
from typing import Any, Dict, List, Optional


class CognitiveStoreMixin:
    """Cognitive memory and safe SQL query persistence methods."""

    def add_working_turn(
        self,
        session_id: str,
        role: str,
        content: str,
        evidence: Optional[List[Dict[str, Any]]] = None,
    ) -> None:
        from backend.db import utc_now

        now = utc_now()
        turn_id = f"trn_{uuid.uuid4().hex[:12]}"
        ev_json = json.dumps(evidence or [], default=str)
        with self._lock:
            self._conn.execute(
                """
                INSERT INTO cognitive_working_memory (turn_id, session_id, role, content, evidence_json, created_at)
                VALUES (?, ?, ?, ?, ?, ?)
                """,
                [turn_id, session_id, role, content, ev_json, now],
            )

    def get_working_memory(
        self,
        session_id: str,
        limit: int = 10,
    ) -> List[Dict[str, Any]]:
        from backend.db import iso_utc

        with self._lock:
            rows = self._conn.execute(
                """
                SELECT role, content, created_at
                FROM cognitive_working_memory
                WHERE session_id = ?
                ORDER BY created_at DESC, rowid DESC
                LIMIT ?
                """,
                [session_id, limit],
            ).fetchall()
            rows.reverse()
            return [
                {
                    "role": r[0],
                    "content": r[1],
                    "created_at": iso_utc(r[2]),
                }
                for r in rows
            ]

    def add_episodic_memory(
        self,
        event_type: str,
        summary: str,
        details: Optional[Dict[str, Any]] = None,
        outcome: str = "OK",
    ) -> str:
        from backend.db import utc_now

        now = utc_now()
        ep_id = f"ep_{uuid.uuid4().hex[:12]}"
        with self._lock:
            self._conn.execute(
                """
                INSERT INTO cognitive_episodic_memory (episode_id, event_type, summary, details_json, outcome, created_at)
                VALUES (?, ?, ?, ?, ?, ?)
                """,
                [ep_id, event_type, summary, json.dumps(details or {}, default=str), outcome, now],
            )
        return ep_id

    def get_episodic_memories(self, limit: int = 15) -> List[Dict[str, Any]]:
        from backend.db import iso_utc

        with self._lock:
            rows = self._conn.execute(
                """
                SELECT episode_id, event_type, summary, details_json, outcome, created_at
                FROM cognitive_episodic_memory
                ORDER BY created_at DESC
                LIMIT ?
                """,
                [limit],
            ).fetchall()
            return [
                {
                    "episode_id": r[0],
                    "event_type": r[1],
                    "summary": r[2],
                    "details": json.loads(r[3] or "{}"),
                    "outcome": r[4],
                    "created_at": iso_utc(r[5]),
                }
                for r in rows
            ]

    def upsert_semantic_memory(
        self,
        mem_key: str,
        mem_value: str,
        category: str = "domain",
        confidence: float = 0.9,
        source: str = "user",
    ) -> None:
        from backend.db import utc_now

        now = utc_now()
        clean_key = re.sub(r"[^a-zA-Z0-9_\-\.\s]", "", mem_key).strip().lower()[:80]
        if not clean_key or not mem_value.strip():
            return
        with self._lock:
            self._conn.execute(
                """
                INSERT INTO cognitive_semantic_memory (
                    mem_key, mem_value, category, confidence, access_count, source, updated_at
                )
                VALUES (?, ?, ?, ?, 1, ?, ?)
                ON CONFLICT (mem_key) DO UPDATE SET
                    mem_value = excluded.mem_value,
                    category = excluded.category,
                    confidence = GREATEST(cognitive_semantic_memory.confidence, excluded.confidence),
                    access_count = cognitive_semantic_memory.access_count + 1,
                    source = excluded.source,
                    updated_at = excluded.updated_at
                """,
                [clean_key, mem_value.strip()[:500], category, float(confidence), source, now],
            )

    def get_semantic_memories(self, query: str = "", limit: int = 30) -> List[Dict[str, Any]]:
        from backend.db import iso_utc

        q = (query or "").strip()
        with self._lock:
            if not q:
                rows = self._conn.execute(
                    """
                    SELECT mem_key, mem_value, category, confidence, access_count, source, updated_at
                    FROM cognitive_semantic_memory
                    ORDER BY confidence DESC, access_count DESC, updated_at DESC
                    LIMIT ?
                    """,
                    [limit],
                ).fetchall()
            else:
                like_q = f"%{q}%"
                rows = self._conn.execute(
                    """
                    SELECT mem_key, mem_value, category, confidence, access_count, source, updated_at
                    FROM cognitive_semantic_memory
                    WHERE mem_key ILIKE ? OR mem_value ILIKE ? OR category ILIKE ?
                    ORDER BY confidence DESC, access_count DESC, updated_at DESC
                    LIMIT ?
                    """,
                    [like_q, like_q, like_q, limit],
                ).fetchall()
            return [
                {
                    "mem_key": r[0],
                    "mem_value": r[1],
                    "category": r[2],
                    "confidence": float(r[3]),
                    "access_count": int(r[4]),
                    "source": r[5],
                    "updated_at": iso_utc(r[6]),
                }
                for r in rows
            ]

    def delete_semantic_memory(self, mem_key: str) -> bool:
        clean_key = mem_key.strip().lower()
        with self._lock:
            existing = self._conn.execute(
                "SELECT 1 FROM cognitive_semantic_memory WHERE mem_key = ?",
                [clean_key],
            ).fetchone()
            if not existing:
                return False
            self._conn.execute(
                "DELETE FROM cognitive_semantic_memory WHERE mem_key = ?",
                [clean_key],
            )
            return True

    def log_verification(
        self,
        session_id: str,
        user_question: str,
        draft_answer: str,
        is_verified: bool,
        confidence: float,
        issues: List[str],
        final_answer: str,
    ) -> str:
        from backend.db import utc_now

        now = utc_now()
        vid = f"ver_{uuid.uuid4().hex[:12]}"
        with self._lock:
            self._conn.execute(
                """
                INSERT INTO cognitive_verification_log (
                    verify_id, session_id, user_question, draft_answer,
                    is_verified, confidence, issues_json, final_answer, created_at
                )
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                [
                    vid,
                    session_id,
                    user_question,
                    draft_answer,
                    bool(is_verified),
                    float(confidence),
                    json.dumps(issues, default=str),
                    final_answer,
                    now,
                ],
            )
        return vid

    def run_readonly_sql(self, sql: str, max_rows: int = 100) -> Dict[str, Any]:
        """Execute a strictly read-only SELECT/WITH analytical query against DuckDB."""
        from backend.db import iso_utc

        cleaned = (sql or "").strip()
        no_comments = re.sub(r"--[^\n]*", " ", cleaned)
        no_comments = re.sub(r"/\*.*?\*/", " ", no_comments, flags=re.DOTALL).strip()
        if not no_comments:
            raise ValueError("SQL query is empty.")
        trimmed = no_comments.rstrip(";").strip()
        if ";" in trimmed:
            raise ValueError("Multiple SQL statements are not allowed.")

        upper_head = trimmed.lstrip("(").upper()
        if not (upper_head.startswith("SELECT") or upper_head.startswith("WITH")):
            raise ValueError("Only read-only SELECT or WITH queries are permitted.")

        forbidden = re.compile(
            r"\b(INSERT|UPDATE|DELETE|DROP|ALTER|CREATE|REPLACE|TRUNCATE|MERGE|ATTACH|DETACH|COPY|EXPORT|IMPORT|PRAGMA|CALL|LOAD|INSTALL)\b",
            re.IGNORECASE,
        )
        if forbidden.search(trimmed):
            raise ValueError("Mutating or administrative SQL keywords are prohibited.")

        with self._lock:
            self._conn.execute("BEGIN TRANSACTION")
            try:
                cur = self._conn.execute(trimmed)
                cols = [d[0] for d in (cur.description or [])]
                fetched = cur.fetchmany(max_rows + 1)
                truncated = len(fetched) > max_rows
                rows_slice = fetched[:max_rows]
                records = [
                    {
                        col: (iso_utc(val) if isinstance(val, datetime.datetime) else val)
                        for col, val in zip(cols, row)
                    }
                    for row in rows_slice
                ]
                return {
                    "columns": cols,
                    "row_count": len(records),
                    "truncated": truncated,
                    "rows": records,
                }
            finally:
                self._conn.execute("ROLLBACK")
