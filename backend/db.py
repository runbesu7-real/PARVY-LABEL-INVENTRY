"""DuckDB analytical and transactional persistence layer."""

from __future__ import annotations

import datetime
import hashlib
import re
import threading
from typing import Any, Optional

import duckdb

from backend.stores.cognitive_store import CognitiveStoreMixin
from backend.stores.slip_store import SlipStoreMixin
from backend.stores.stock_store import StockStoreMixin


def normalize_token(value: str) -> str:
    """Normalize batch IDs and product names for resilient matching."""
    return re.sub(r"[^a-z0-9]", "", (value or "").strip().lower())


def compute_row_hash(batch_id: str, product_name: str, available_labels: int) -> str:
    raw = f"{batch_id.strip()}|{product_name.strip()}|{int(available_labels)}"
    return hashlib.sha256(raw.encode("utf-8")).hexdigest()


def utc_now() -> datetime.datetime:
    return datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None)


def iso_utc(value: Any) -> Optional[str]:
    if value is None:
        return None
    if isinstance(value, datetime.datetime):
        if value.tzinfo is None:
            value = value.replace(tzinfo=datetime.timezone.utc)
        return value.isoformat()
    return str(value)


class DuckDBStore(StockStoreMixin, SlipStoreMixin, CognitiveStoreMixin):
    """Thread-safe DuckDB store composing stock, slip/ledger, and cognitive stores."""

    def __init__(self, db_path: str = "operations.duckdb"):
        self.db_path = db_path
        self._lock = threading.RLock()
        self._conn = duckdb.connect(self.db_path)
        self._init_schema()

    def close(self) -> None:
        with self._lock:
            self._conn.close()

    def _init_schema(self) -> None:
        with self._lock:
            self._conn.execute(
                """
                CREATE TABLE IF NOT EXISTS stock_batches (
                    batch_id VARCHAR NOT NULL,
                    product_name VARCHAR NOT NULL,
                    batch_norm VARCHAR NOT NULL,
                    product_norm VARCHAR NOT NULL,
                    available_labels INTEGER NOT NULL CHECK (available_labels >= 0),
                    sheet_row INTEGER NOT NULL,
                    qty_col_letter VARCHAR NOT NULL,
                    sheet_cell_a1 VARCHAR NOT NULL,
                    raw_row_hash VARCHAR NOT NULL,
                    has_duplicate_in_sheet BOOLEAN NOT NULL DEFAULT FALSE,
                    synced_at TIMESTAMP NOT NULL,
                    PRIMARY KEY (batch_id, product_name)
                );

                CREATE TABLE IF NOT EXISTS slips (
                    slip_id VARCHAR PRIMARY KEY,
                    image_sha256 VARCHAR UNIQUE,
                    slip_reference VARCHAR,
                    source_filename VARCHAR,
                    status VARCHAR NOT NULL,
                    total_entries INTEGER NOT NULL DEFAULT 0,
                    total_labels INTEGER NOT NULL DEFAULT 0,
                    processed_entries INTEGER NOT NULL DEFAULT 0,
                    failed_entries INTEGER NOT NULL DEFAULT 0,
                    status_message VARCHAR,
                    created_at TIMESTAMP NOT NULL,
                    confirmed_at TIMESTAMP,
                    synced_at TIMESTAMP
                );

                CREATE TABLE IF NOT EXISTS slip_entries (
                    entry_id VARCHAR PRIMARY KEY,
                    slip_id VARCHAR NOT NULL,
                    seq_order INTEGER NOT NULL,
                    raw_batch VARCHAR NOT NULL DEFAULT '',
                    raw_product VARCHAR NOT NULL DEFAULT '',
                    raw_quantity VARCHAR NOT NULL DEFAULT '',
                    requested_qty INTEGER,
                    quantity_unclear BOOLEAN NOT NULL DEFAULT FALSE,
                    matched_batch VARCHAR,
                    matched_product VARCHAR,
                    available_before INTEGER,
                    remaining_after INTEGER,
                    validation_status VARCHAR NOT NULL DEFAULT 'UNMATCHED',
                    validation_message VARCHAR NOT NULL DEFAULT '',
                    execution_status VARCHAR NOT NULL DEFAULT 'PENDING',
                    sync_error VARCHAR,
                    updated_at TIMESTAMP NOT NULL
                );

                CREATE TABLE IF NOT EXISTS deduction_ledger (
                    tx_id VARCHAR PRIMARY KEY,
                    slip_id VARCHAR NOT NULL,
                    seq_order INTEGER NOT NULL,
                    batch_id VARCHAR NOT NULL,
                    product_name VARCHAR NOT NULL,
                    quantity_deducted INTEGER NOT NULL CHECK (quantity_deducted > 0),
                    available_before INTEGER NOT NULL,
                    remaining_after INTEGER NOT NULL CHECK (remaining_after >= 0),
                    sheet_cell_a1 VARCHAR NOT NULL,
                    sync_status VARCHAR NOT NULL,
                    sync_error VARCHAR,
                    created_at TIMESTAMP NOT NULL,
                    synced_at TIMESTAMP
                );

                CREATE TABLE IF NOT EXISTS sync_metadata (
                    key VARCHAR PRIMARY KEY,
                    value VARCHAR NOT NULL,
                    updated_at TIMESTAMP NOT NULL
                );

                CREATE TABLE IF NOT EXISTS cognitive_working_memory (
                    turn_id VARCHAR PRIMARY KEY,
                    session_id VARCHAR NOT NULL,
                    role VARCHAR NOT NULL,
                    content VARCHAR NOT NULL,
                    evidence_json VARCHAR DEFAULT '[]',
                    created_at TIMESTAMP NOT NULL
                );

                CREATE TABLE IF NOT EXISTS cognitive_episodic_memory (
                    episode_id VARCHAR PRIMARY KEY,
                    event_type VARCHAR NOT NULL,
                    summary VARCHAR NOT NULL,
                    details_json VARCHAR DEFAULT '{}',
                    outcome VARCHAR NOT NULL DEFAULT 'OK',
                    created_at TIMESTAMP NOT NULL
                );

                CREATE TABLE IF NOT EXISTS cognitive_semantic_memory (
                    mem_key VARCHAR PRIMARY KEY,
                    mem_value VARCHAR NOT NULL,
                    category VARCHAR NOT NULL DEFAULT 'domain',
                    confidence DOUBLE NOT NULL DEFAULT 0.9,
                    access_count INTEGER NOT NULL DEFAULT 1,
                    source VARCHAR NOT NULL DEFAULT 'user',
                    updated_at TIMESTAMP NOT NULL
                );

                CREATE TABLE IF NOT EXISTS cognitive_verification_log (
                    verify_id VARCHAR PRIMARY KEY,
                    session_id VARCHAR NOT NULL,
                    user_question VARCHAR NOT NULL,
                    draft_answer VARCHAR NOT NULL,
                    is_verified BOOLEAN NOT NULL,
                    confidence DOUBLE NOT NULL DEFAULT 1.0,
                    issues_json VARCHAR DEFAULT '[]',
                    final_answer VARCHAR NOT NULL,
                    created_at TIMESTAMP NOT NULL
                );
                """
            )

    def _upsert_meta(self, key: str, value: str, now: datetime.datetime) -> None:
        self._conn.execute(
            """
            INSERT INTO sync_metadata (key, value, updated_at)
            VALUES (?, ?, ?)
            ON CONFLICT (key) DO UPDATE SET
                value = excluded.value,
                updated_at = excluded.updated_at
            """,
            [key, value, now],
        )

    def get_meta(self, key: str) -> Optional[str]:
        with self._lock:
            row = self._conn.execute(
                "SELECT value FROM sync_metadata WHERE key = ?",
                [key],
            ).fetchone()
            return row[0] if row else None

    def set_meta(self, key: str, value: str) -> None:
        now = utc_now()
        with self._lock:
            self._upsert_meta(key, value, now)
