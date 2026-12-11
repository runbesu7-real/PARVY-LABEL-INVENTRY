"""Tamper-resistant audit logger and idempotency manager backed by SQLite."""

from __future__ import annotations

import json
import logging
import sqlite3
from contextlib import contextmanager
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Dict, Generator, List, Optional

logger = logging.getLogger("audit_logger")


class AuditLogger:
    """Manages immutable audit logging and idempotency checking in SQLite."""

    def __init__(self, db_path: str = "agent_memory.db"):
        self.db_path = Path(db_path)
        self._init_db()

    @contextmanager
    def _get_connection(self) -> Generator[sqlite3.Connection, None, None]:
        conn = sqlite3.connect(self.db_path, check_same_thread=False)
        conn.row_factory = sqlite3.Row
        conn.execute("PRAGMA journal_mode=WAL;")
        conn.execute("PRAGMA foreign_keys=ON;")
        try:
            yield conn
            conn.commit()
        except Exception:
            conn.rollback()
            raise
        finally:
            conn.close()

    def _init_db(self) -> None:
        """Create audit log and idempotency tables with indexing."""
        with self._get_connection() as conn:
            conn.executescript(
                """
                CREATE TABLE IF NOT EXISTS audit_logs (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    trace_id TEXT NOT NULL,
                    request_id TEXT NOT NULL,
                    transaction_id TEXT,
                    user_id TEXT NOT NULL,
                    operation TEXT NOT NULL,
                    parameters_json TEXT NOT NULL,
                    validation_outcome TEXT NOT NULL,
                    risk_level TEXT NOT NULL,
                    risk_codes_json TEXT NOT NULL,
                    risk_explanation TEXT,
                    confirmation_status TEXT NOT NULL,
                    execution_status TEXT NOT NULL,
                    execution_result_json TEXT,
                    error_message TEXT,
                    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
                );

                CREATE INDEX IF NOT EXISTS idx_audit_trace ON audit_logs (trace_id);
                CREATE INDEX IF NOT EXISTS idx_audit_request ON audit_logs (request_id);
                CREATE INDEX IF NOT EXISTS idx_audit_user ON audit_logs (user_id, created_at);
                CREATE INDEX IF NOT EXISTS idx_audit_tx ON audit_logs (transaction_id);

                CREATE TABLE IF NOT EXISTS idempotency_records (
                    idempotency_key TEXT PRIMARY KEY,
                    request_id TEXT NOT NULL,
                    user_id TEXT NOT NULL,
                    operation TEXT NOT NULL,
                    parameters_hash TEXT NOT NULL,
                    status TEXT NOT NULL,
                    response_json TEXT,
                    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
                );

                CREATE INDEX IF NOT EXISTS idx_idempotency_created ON idempotency_records (created_at);
                """
            )

    @staticmethod
    def _sanitize_data(data: Dict[str, Any]) -> Dict[str, Any]:
        """Strip sensitive credentials, passwords, and API keys before logging."""
        sanitized = {}
        sensitive_patterns = ["key", "token", "password", "secret", "auth", "credential"]
        for k, v in data.items():
            if any(p in k.lower() for p in sensitive_patterns):
                sanitized[k] = "[REDACTED]"
            elif isinstance(v, dict):
                sanitized[k] = AuditLogger._sanitize_data(v)
            else:
                sanitized[k] = v
        return sanitized

    def log_audit(
        self,
        trace_id: str,
        request_id: str,
        user_id: str,
        operation: str,
        parameters: Dict[str, Any],
        validation_outcome: str,
        risk_level: str,
        risk_codes: List[str],
        confirmation_status: str,
        execution_status: str,
        risk_explanation: Optional[str] = None,
        transaction_id: Optional[str] = None,
        execution_result: Optional[Dict[str, Any]] = None,
        error_message: Optional[str] = None,
    ) -> int:
        """Record an immutable audit log entry."""
        sanitized_params = json.dumps(self._sanitize_data(parameters))
        risk_codes_json = json.dumps(risk_codes or [])
        res_json = json.dumps(self._sanitize_data(execution_result)) if execution_result else None
        now_iso = datetime.now(timezone.utc).isoformat()

        with self._get_connection() as conn:
            cursor = conn.execute(
                """
                INSERT INTO audit_logs (
                    trace_id, request_id, transaction_id, user_id, operation,
                    parameters_json, validation_outcome, risk_level, risk_codes_json,
                    risk_explanation, confirmation_status, execution_status,
                    execution_result_json, error_message, created_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    trace_id,
                    request_id,
                    transaction_id,
                    user_id,
                    operation,
                    sanitized_params,
                    validation_outcome,
                    risk_level,
                    risk_codes_json,
                    risk_explanation,
                    confirmation_status,
                    execution_status,
                    res_json,
                    error_message,
                    now_iso,
                ),
            )
            log_id = cursor.lastrowid or 0
            logger.info("Audit record logged: id=%d trace=%s op=%s status=%s", log_id, trace_id, operation, execution_status)
            return log_id

    def check_idempotency(self, idempotency_key: str) -> Optional[Dict[str, Any]]:
        """Check if an idempotency key has already been processed or is pending."""
        if not idempotency_key:
            return None
        with self._get_connection() as conn:
            row = conn.execute(
                "SELECT * FROM idempotency_records WHERE idempotency_key = ?",
                (idempotency_key,),
            ).fetchone()
            if not row:
                return None
            return {
                "idempotency_key": row["idempotency_key"],
                "request_id": row["request_id"],
                "user_id": row["user_id"],
                "operation": row["operation"],
                "parameters_hash": row["parameters_hash"],
                "status": row["status"],
                "response": json.loads(row["response_json"]) if row["response_json"] else None,
                "created_at": row["created_at"],
            }

    def register_idempotency(
        self,
        idempotency_key: str,
        request_id: str,
        user_id: str,
        operation: str,
        parameters_hash: str,
        status: str = "PENDING",
        response: Optional[Dict[str, Any]] = None,
    ) -> bool:
        """Register or update an idempotency record."""
        resp_json = json.dumps(response) if response else None
        now_iso = datetime.now(timezone.utc).isoformat()
        with self._get_connection() as conn:
            conn.execute(
                """
                INSERT INTO idempotency_records (
                    idempotency_key, request_id, user_id, operation,
                    parameters_hash, status, response_json, created_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(idempotency_key) DO UPDATE SET
                    status = excluded.status,
                    response_json = excluded.response_json
                """,
                (idempotency_key, request_id, user_id, operation, parameters_hash, status, resp_json, now_iso),
            )
            return True

    def get_audit_trail(
        self,
        limit: int = 50,
        trace_id: Optional[str] = None,
        user_id: Optional[str] = None,
        transaction_id: Optional[str] = None,
    ) -> List[Dict[str, Any]]:
        """Retrieve recent audit logs for compliance, testing, and debugging."""
        query = "SELECT * FROM audit_logs WHERE 1=1"
        params: List[Any] = []
        if trace_id:
            query += " AND trace_id = ?"
            params.append(trace_id)
        if user_id:
            query += " AND user_id = ?"
            params.append(user_id)
        if transaction_id:
            query += " AND transaction_id = ?"
            params.append(transaction_id)
        query += " ORDER BY id DESC LIMIT ?"
        params.append(limit)

        with self._get_connection() as conn:
            rows = conn.execute(query, params).fetchall()
            return [dict(r) for r in rows]

    def get_recent_logs(self, limit: int = 50, user_id: Optional[str] = None) -> List[Dict[str, Any]]:
        """Convenience alias for get_audit_trail with decoded risk codes."""
        logs = self.get_audit_trail(limit=limit, user_id=user_id)
        for log in logs:
            if "risk_codes_json" in log and log["risk_codes_json"]:
                try:
                    log["risk_codes"] = json.loads(log["risk_codes_json"])
                except Exception:
                    log["risk_codes"] = []
            else:
                log["risk_codes"] = []
        return logs
