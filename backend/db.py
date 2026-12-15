"""DuckDB analytical and transactional persistence layer."""

from __future__ import annotations

import datetime
import hashlib
import json
import re
import threading
import uuid
from typing import Any, Dict, List, Optional, Tuple

import duckdb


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


class DuckDBStore:
    """Thread-safe DuckDB store for stock cache, slip intake, validation, and sync ledger."""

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

    # ------------------------------------------------------------------
    # Metadata Helpers
    # ------------------------------------------------------------------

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

    # ------------------------------------------------------------------
    # Stock Snapshot Import & Diff Detection
    # ------------------------------------------------------------------

    def replace_stock_snapshot(
        self,
        rows: List[Dict[str, Any]],
        sheet_hash: str,
    ) -> Dict[str, Any]:
        """Atomically import Google Sheets rows into DuckDB and detect manual edits."""
        now = utc_now()
        with self._lock:
            existing_rows = self._conn.execute(
                "SELECT batch_id, product_name, available_labels, raw_row_hash FROM stock_batches"
            ).fetchall()
            existing_map = {
                (r[0], r[1]): {"available_labels": r[2], "raw_row_hash": r[3]}
                for r in existing_rows
            }

            # Detect duplicate (batch_norm, product_norm) in incoming Google Sheet
            seen_norm: Dict[Tuple[str, str], int] = {}
            for r in rows:
                key = (normalize_token(r["batch_id"]), normalize_token(r["product_name"]))
                seen_norm[key] = seen_norm.get(key, 0) + 1

            manual_changes: List[str] = []
            seen_keys = set()

            self._conn.execute("BEGIN TRANSACTION")
            try:
                self._conn.execute("DELETE FROM stock_batches")
                batch_rows = []
                dup_updates = []
                for r in rows:
                    batch_id = r["batch_id"].strip()
                    product_name = r["product_name"].strip()
                    b_norm = normalize_token(batch_id)
                    p_norm = normalize_token(product_name)
                    has_dup = seen_norm.get((b_norm, p_norm), 0) > 1
                    pair = (batch_id, product_name)

                    if pair in seen_keys:
                        dup_updates.append([batch_id, product_name])
                        continue
                    seen_keys.add(pair)

                    prev = existing_map.get(pair)
                    if prev and prev["available_labels"] != int(r["available_labels"]):
                        manual_changes.append(
                            f"{batch_id} / {product_name}: {prev['available_labels']} -> {r['available_labels']}"
                        )

                    batch_rows.append(
                        [
                            batch_id,
                            product_name,
                            b_norm,
                            p_norm,
                            max(0, int(r["available_labels"])),
                            int(r["sheet_row"]),
                            r["qty_col_letter"],
                            r["sheet_cell_a1"],
                            r["raw_row_hash"],
                            has_dup,
                            now,
                        ]
                    )

                if batch_rows:
                    self._conn.executemany(
                        """
                        INSERT INTO stock_batches (
                            batch_id, product_name, batch_norm, product_norm,
                            available_labels, sheet_row, qty_col_letter, sheet_cell_a1,
                            raw_row_hash, has_duplicate_in_sheet, synced_at
                        )
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                        """,
                        batch_rows,
                    )
                if dup_updates:
                    self._conn.executemany(
                        """
                        UPDATE stock_batches
                        SET has_duplicate_in_sheet = TRUE
                        WHERE batch_id = ? AND product_name = ?
                        """,
                        dup_updates,
                    )

                self._conn.execute(
                    """
                    INSERT INTO sync_metadata (key, value, updated_at)
                    VALUES ('sheet_content_hash', ?, ?)
                    ON CONFLICT (key) DO UPDATE SET value = excluded.value, updated_at = excluded.updated_at
                    """,
                    [sheet_hash, now],
                )
                self._conn.execute(
                    """
                    INSERT INTO sync_metadata (key, value, updated_at)
                    VALUES ('last_sync_at', ?, ?)
                    ON CONFLICT (key) DO UPDATE SET value = excluded.value, updated_at = excluded.updated_at
                    """,
                    [iso_utc(now), now],
                )
                self._conn.execute("COMMIT")
            except Exception:
                self._conn.execute("ROLLBACK")
                raise

        return {
            "total_rows": len(seen_keys),
            "manual_changes": manual_changes,
            "synced_at": iso_utc(now),
        }

    # ------------------------------------------------------------------
    # Fast DuckDB SQL Matching & Stock Queries
    # ------------------------------------------------------------------

    def match_batch_and_product(
        self,
        raw_batch: str,
        raw_product: str,
    ) -> Dict[str, Any]:
        """Use DuckDB SQL for fast exact + normalized + candidate matching."""
        b_norm = normalize_token(raw_batch)
        p_norm = normalize_token(raw_product)

        with self._lock:
            if b_norm and p_norm:
                exact_rows = self._conn.execute(
                    """
                    SELECT batch_id, product_name, available_labels, sheet_cell_a1, has_duplicate_in_sheet
                    FROM stock_batches
                    WHERE batch_norm = ? AND product_norm = ?
                    """,
                    [b_norm, p_norm],
                ).fetchall()
                if len(exact_rows) == 1:
                    r = exact_rows[0]
                    return {
                        "matched": True,
                        "duplicate_in_sheet": bool(r[4]),
                        "batch_id": r[0],
                        "product_name": r[1],
                        "available_labels": int(r[2]),
                        "sheet_cell_a1": r[3],
                        "candidates": [],
                    }
                if len(exact_rows) > 1:
                    return {
                        "matched": False,
                        "duplicate_in_sheet": True,
                        "candidates": [
                            {
                                "batch_id": r[0],
                                "product_name": r[1],
                                "available_labels": int(r[2]),
                            }
                            for r in exact_rows[:5]
                        ],
                    }

                # Fallback SQL matching: exact batch_norm with unit-agnostic / containment product_norm
                relaxed = self._conn.execute(
                    """
                    SELECT batch_id, product_name, available_labels, sheet_cell_a1, has_duplicate_in_sheet
                    FROM stock_batches
                    WHERE batch_norm = ?
                      AND (
                        product_norm = regexp_replace(?, '(ml|l|mg|gm|g)$', '')
                        OR regexp_replace(product_norm, '(ml|l|mg|gm|g)$', '') = ?
                        OR product_norm LIKE '%' || ? || '%'
                        OR ? LIKE '%' || product_norm || '%'
                      )
                    ORDER BY LENGTH(product_name) ASC
                    """,
                    [b_norm, p_norm, p_norm, p_norm, p_norm],
                ).fetchall()
                if len(relaxed) == 1:
                    r = relaxed[0]
                    return {
                        "matched": True,
                        "duplicate_in_sheet": bool(r[4]),
                        "batch_id": r[0],
                        "product_name": r[1],
                        "available_labels": int(r[2]),
                        "sheet_cell_a1": r[3],
                        "candidates": [],
                    }

            # Suggest top candidates via DuckDB SQL similarity
            candidates = self._conn.execute(
                """
                SELECT batch_id, product_name, available_labels,
                       (
                         CASE WHEN batch_norm = ? THEN 2.0 ELSE jaro_winkler_similarity(batch_norm, ?) END
                         + CASE WHEN product_norm = ? THEN 2.0 ELSE jaro_winkler_similarity(product_norm, ?) END
                       ) AS score
                FROM stock_batches
                WHERE ? <> '' OR ? <> ''
                ORDER BY score DESC, batch_id ASC
                LIMIT 5
                """,
                [b_norm, b_norm, p_norm, p_norm, b_norm, p_norm],
            ).fetchall()

            return {
                "matched": False,
                "duplicate_in_sheet": False,
                "candidates": [
                    {
                        "batch_id": c[0],
                        "product_name": c[1],
                        "available_labels": int(c[2]),
                    }
                    for c in candidates
                    if c[3] is not None and c[3] >= 0.85
                ],
            }

    def get_stock_map(self) -> Dict[Tuple[str, str], Dict[str, Any]]:
        with self._lock:
            rows = self._conn.execute(
                """
                SELECT batch_id, product_name, available_labels, sheet_cell_a1, has_duplicate_in_sheet
                FROM stock_batches
                """
            ).fetchall()
            return {
                (r[0], r[1]): {
                    "available_labels": int(r[2]),
                    "sheet_cell_a1": r[3],
                    "has_duplicate_in_sheet": bool(r[4]),
                }
                for r in rows
            }

    def search_stock(self, query: str = "", limit: int = 200) -> List[Dict[str, Any]]:
        q = (query or "").strip()
        q_norm = normalize_token(q)
        with self._lock:
            if not q:
                rows = self._conn.execute(
                    """
                    SELECT batch_id, product_name, available_labels, sheet_cell_a1,
                           has_duplicate_in_sheet, synced_at
                    FROM stock_batches
                    ORDER BY batch_id ASC, product_name ASC
                    LIMIT ?
                    """,
                    [limit],
                ).fetchall()
            else:
                like_q = f"%{q}%"
                like_norm = f"%{q_norm}%"
                rows = self._conn.execute(
                    """
                    SELECT batch_id, product_name, available_labels, sheet_cell_a1,
                           has_duplicate_in_sheet, synced_at
                    FROM stock_batches
                    WHERE batch_id ILIKE ?
                       OR product_name ILIKE ?
                       OR batch_norm LIKE ?
                       OR product_norm LIKE ?
                    ORDER BY batch_id ASC, product_name ASC
                    LIMIT ?
                    """,
                    [like_q, like_q, like_norm, like_norm, limit],
                ).fetchall()
            return [
                {
                    "batch_id": r[0],
                    "product_name": r[1],
                    "available_labels": int(r[2]),
                    "sheet_cell_a1": r[3],
                    "has_duplicate_in_sheet": bool(r[4]),
                    "synced_at": iso_utc(r[5]),
                }
                for r in rows
            ]

    # ------------------------------------------------------------------
    # Slip & Entry Lifecycle
    # ------------------------------------------------------------------

    def find_slip_by_hash(self, image_sha256: str) -> Optional[Dict[str, Any]]:
        with self._lock:
            row = self._conn.execute(
                """
                SELECT slip_id, status, source_filename, created_at
                FROM slips
                WHERE image_sha256 = ?
                """,
                [image_sha256],
            ).fetchone()
            if not row:
                return None
            return {
                "slip_id": row[0],
                "status": row[1],
                "source_filename": row[2],
                "created_at": iso_utc(row[3]),
            }

    def create_or_replace_unconfirmed_slip(
        self,
        slip_id: str,
        image_sha256: str,
        slip_reference: Optional[str],
        source_filename: Optional[str],
        entries: List[Dict[str, Any]],
        status_message: str,
    ) -> None:
        """Persist extracted slip and ordered entries atomically."""
        now = utc_now()
        with self._lock:
            self._conn.execute("BEGIN TRANSACTION")
            try:
                existing = self._conn.execute(
                    "SELECT slip_id, status FROM slips WHERE image_sha256 = ?",
                    [image_sha256],
                ).fetchone()
                if existing:
                    if existing[1] in ("COMPLETED", "PROCESSING", "PARTIAL_SYNC", "SYNC_FAILED"):
                        raise ValueError(f"Duplicate slip already processed: {existing[0]}")
                    # Replace unconfirmed draft for the exact same image
                    self._conn.execute("DELETE FROM slip_entries WHERE slip_id = ?", [existing[0]])
                    self._conn.execute("DELETE FROM slips WHERE slip_id = ?", [existing[0]])

                self._conn.execute(
                    """
                    INSERT INTO slips (
                        slip_id, image_sha256, slip_reference, source_filename, status,
                        total_entries, total_labels, processed_entries, failed_entries,
                        status_message, created_at
                    )
                    VALUES (?, ?, ?, ?, 'EXTRACTED', ?, 0, 0, 0, ?, ?)
                    """,
                    [slip_id, image_sha256, slip_reference, source_filename, len(entries), status_message, now],
                )

                for item in entries:
                    entry_id = f"ent_{uuid.uuid4().hex[:12]}"
                    self._conn.execute(
                        """
                        INSERT INTO slip_entries (
                            entry_id, slip_id, seq_order, raw_batch, raw_product, raw_quantity,
                            requested_qty, quantity_unclear, execution_status, updated_at
                        )
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'PENDING', ?)
                        """,
                        [
                            entry_id,
                            slip_id,
                            int(item["seq_order"]),
                            item.get("batch_number", "").strip(),
                            item.get("product_name", "").strip(),
                            item.get("quantity_raw", "").strip(),
                            item.get("quantity"),
                            bool(item.get("quantity_unclear", False)),
                            now,
                        ],
                    )
                self._conn.execute("COMMIT")
            except Exception:
                self._conn.execute("ROLLBACK")
                raise

    def get_slip(self, slip_id: str) -> Optional[Dict[str, Any]]:
        with self._lock:
            row = self._conn.execute(
                """
                SELECT slip_id, image_sha256, slip_reference, source_filename, status,
                       total_entries, total_labels, processed_entries, failed_entries,
                       status_message, created_at, confirmed_at, synced_at
                FROM slips
                WHERE slip_id = ?
                """,
                [slip_id],
            ).fetchone()
            if not row:
                return None
            entries = self._conn.execute(
                """
                SELECT entry_id, slip_id, seq_order, raw_batch, raw_product, raw_quantity,
                       requested_qty, quantity_unclear, matched_batch, matched_product,
                       available_before, remaining_after, validation_status,
                       validation_message, execution_status, sync_error, updated_at
                FROM slip_entries
                WHERE slip_id = ?
                ORDER BY seq_order ASC
                """,
                [slip_id],
            ).fetchall()
            return {
                "slip_id": row[0],
                "image_sha256": row[1],
                "slip_reference": row[2],
                "source_filename": row[3],
                "status": row[4],
                "total_entries": int(row[5]),
                "total_labels": int(row[6]),
                "processed_entries": int(row[7]),
                "failed_entries": int(row[8]),
                "status_message": row[9],
                "created_at": iso_utc(row[10]),
                "confirmed_at": iso_utc(row[11]),
                "synced_at": iso_utc(row[12]),
                "entries": [
                    {
                        "entry_id": e[0],
                        "slip_id": e[1],
                        "seq_order": int(e[2]),
                        "raw_batch": e[3],
                        "raw_product": e[4],
                        "raw_quantity": e[5],
                        "requested_qty": e[6],
                        "quantity_unclear": bool(e[7]),
                        "matched_batch": e[8],
                        "matched_product": e[9],
                        "available_before": e[10],
                        "remaining_after": e[11],
                        "validation_status": e[12],
                        "validation_message": e[13],
                        "execution_status": e[14],
                        "sync_error": e[15],
                        "updated_at": iso_utc(e[16]),
                    }
                    for e in entries
                ],
            }

    def apply_entry_edits(self, slip_id: str, edits: List[Dict[str, Any]]) -> None:
        """Apply operator corrections before validation/confirmation."""
        now = utc_now()
        with self._lock:
            self._conn.execute("BEGIN TRANSACTION")
            try:
                slip_row = self._conn.execute(
                    "SELECT status FROM slips WHERE slip_id = ?",
                    [slip_id],
                ).fetchone()
                if not slip_row:
                    raise KeyError(f"Slip '{slip_id}' not found.")
                if slip_row[0] in ("COMPLETED", "PROCESSING", "PARTIAL_SYNC", "SYNC_FAILED"):
                    raise ValueError(f"Slip '{slip_id}' is already {slip_row[0]} and cannot be edited.")

                for ed in edits:
                    entry_id = ed["entry_id"]
                    current = self._conn.execute(
                        "SELECT raw_batch, raw_product, requested_qty, raw_quantity, quantity_unclear FROM slip_entries WHERE entry_id = ? AND slip_id = ?",
                        [entry_id, slip_id],
                    ).fetchone()
                    if not current:
                        continue
                    new_batch = ed["batch_number"].strip() if ed.get("batch_number") is not None else current[0]
                    new_prod = ed["product_name"].strip() if ed.get("product_name") is not None else current[1]
                    new_qty = ed["quantity"] if ed.get("quantity") is not None else current[2]
                    new_raw_qty = str(ed["quantity"]) if ed.get("quantity") is not None else current[3]
                    new_unclear = False if ed.get("verified") else bool(current[4])
                    if ed.get("quantity") is not None and ed["quantity"] > 0 and ed.get("verified", True):
                        new_unclear = False

                    self._conn.execute(
                        """
                        UPDATE slip_entries
                        SET raw_batch = ?,
                            raw_product = ?,
                            requested_qty = ?,
                            raw_quantity = ?,
                            quantity_unclear = ?,
                            updated_at = ?
                        WHERE entry_id = ? AND slip_id = ?
                        """,
                        [new_batch, new_prod, new_qty, new_raw_qty, new_unclear, now, entry_id, slip_id],
                    )
                self._conn.execute("COMMIT")
            except Exception:
                self._conn.execute("ROLLBACK")
                raise

    def save_validation_results(
        self,
        slip_id: str,
        validated_entries: List[Dict[str, Any]],
        new_status: str,
        total_labels: int,
        status_message: str,
    ) -> None:
        now = utc_now()
        with self._lock:
            self._conn.execute("BEGIN TRANSACTION")
            try:
                for v in validated_entries:
                    self._conn.execute(
                        """
                        UPDATE slip_entries
                        SET matched_batch = ?,
                            matched_product = ?,
                            available_before = ?,
                            remaining_after = ?,
                            validation_status = ?,
                            validation_message = ?,
                            updated_at = ?
                        WHERE entry_id = ? AND slip_id = ?
                        """,
                        [
                            v.get("matched_batch"),
                            v.get("matched_product"),
                            v.get("available_before"),
                            v.get("remaining_after"),
                            v["validation_status"],
                            v["validation_message"],
                            now,
                            v["entry_id"],
                            slip_id,
                        ],
                    )
                self._conn.execute(
                    """
                    UPDATE slips
                    SET status = ?,
                        total_labels = ?,
                        status_message = ?
                    WHERE slip_id = ?
                    """,
                    [new_status, int(total_labels), status_message, slip_id],
                )
                self._conn.execute("COMMIT")
            except Exception:
                self._conn.execute("ROLLBACK")
                raise

    # ------------------------------------------------------------------
    # Transactional Deduction Execution & Sync State Updates
    # ------------------------------------------------------------------

    def commit_local_deductions(
        self,
        slip_id: str,
        validated_entries: List[Dict[str, Any]],
    ) -> List[Dict[str, Any]]:
        """Atomically deduct stock in DuckDB and stage PENDING_SYNC ledger records."""
        now = utc_now()
        staged_ledger: List[Dict[str, Any]] = []
        with self._lock:
            self._conn.execute("BEGIN TRANSACTION")
            try:
                slip_row = self._conn.execute(
                    "SELECT status FROM slips WHERE slip_id = ?",
                    [slip_id],
                ).fetchone()
                if not slip_row:
                    raise KeyError(f"Slip '{slip_id}' not found.")
                if slip_row[0] in ("COMPLETED", "PROCESSING", "PARTIAL_SYNC", "SYNC_FAILED"):
                    raise ValueError(f"Slip '{slip_id}' cannot be deducted twice (current status: {slip_row[0]}).")

                self._conn.execute(
                    """
                    UPDATE slips
                    SET status = 'PROCESSING', confirmed_at = ?, processed_entries = 0, failed_entries = 0
                    WHERE slip_id = ?
                    """,
                    [now, slip_id],
                )

                for item in sorted(validated_entries, key=lambda x: x["seq_order"]):
                    batch_id = item["matched_batch"]
                    product_name = item["matched_product"]
                    qty = int(item["requested_qty"])
                    if qty <= 0:
                        raise ValueError(f"Invalid quantity {qty} on order {item['seq_order']}.")

                    stock_row = self._conn.execute(
                        """
                        SELECT available_labels, sheet_cell_a1, has_duplicate_in_sheet
                        FROM stock_batches
                        WHERE batch_id = ? AND product_name = ?
                        """,
                        [batch_id, product_name],
                    ).fetchone()
                    if not stock_row:
                        raise ValueError(f"Batch '{batch_id}' / '{product_name}' missing during commit.")
                    if stock_row[2]:
                        raise ValueError(f"Duplicate row detected in Google Sheet for '{batch_id}' / '{product_name}'.")

                    avail_before = int(stock_row[0])
                    if qty > avail_before:
                        raise ValueError(
                            f"Insufficient stock for {batch_id} ({product_name}): requested {qty}, available {avail_before}."
                        )
                    rem_after = avail_before - qty
                    cell_a1 = stock_row[1]

                    new_hash = compute_row_hash(batch_id, product_name, rem_after)
                    self._conn.execute(
                        """
                        UPDATE stock_batches
                        SET available_labels = ?, raw_row_hash = ?, synced_at = ?
                        WHERE batch_id = ? AND product_name = ?
                        """,
                        [rem_after, new_hash, now, batch_id, product_name],
                    )
                    self._conn.execute(
                        """
                        UPDATE slip_entries
                        SET available_before = ?,
                            remaining_after = ?,
                            execution_status = 'APPLIED_LOCAL',
                            sync_error = NULL,
                            updated_at = ?
                        WHERE entry_id = ? AND slip_id = ?
                        """,
                        [avail_before, rem_after, now, item["entry_id"], slip_id],
                    )

                    tx_id = f"tx_{uuid.uuid4().hex[:12]}"
                    self._conn.execute(
                        """
                        INSERT INTO deduction_ledger (
                            tx_id, slip_id, seq_order, batch_id, product_name,
                            quantity_deducted, available_before, remaining_after,
                            sheet_cell_a1, sync_status, created_at
                        )
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 'PENDING_SYNC', ?)
                        """,
                        [
                            tx_id,
                            slip_id,
                            int(item["seq_order"]),
                            batch_id,
                            product_name,
                            qty,
                            avail_before,
                            rem_after,
                            cell_a1,
                            now,
                        ],
                    )

                    staged_ledger.append(
                        {
                            "tx_id": tx_id,
                            "entry_id": item["entry_id"],
                            "slip_id": slip_id,
                            "seq_order": int(item["seq_order"]),
                            "batch_id": batch_id,
                            "product_name": product_name,
                            "quantity_deducted": qty,
                            "available_before": avail_before,
                            "remaining_after": rem_after,
                            "sheet_cell_a1": cell_a1,
                        }
                    )

                self._conn.execute("COMMIT")
                return staged_ledger
            except Exception:
                self._conn.execute("ROLLBACK")
                raise

    def update_sync_outcomes(
        self,
        slip_id: str,
        outcomes: List[Dict[str, Any]],
        status_message: str,
    ) -> Dict[str, Any]:
        """Persist per-entry sync success/failure and derive final slip status."""
        now = utc_now()
        with self._lock:
            self._conn.execute("BEGIN TRANSACTION")
            try:
                for out in outcomes:
                    tx_id = out["tx_id"]
                    seq_order = out["seq_order"]
                    sync_status = out["sync_status"]  # SYNCED, RECONCILED, FAILED, CONFLICT
                    err = out.get("error")

                    if sync_status in ("SYNCED", "RECONCILED"):
                        self._conn.execute(
                            """
                            UPDATE deduction_ledger
                            SET sync_status = ?, sync_error = ?, synced_at = ?
                            WHERE tx_id = ?
                            """,
                            [sync_status, err, now, tx_id],
                        )
                    else:
                        self._conn.execute(
                            """
                            UPDATE deduction_ledger
                            SET sync_status = ?, sync_error = ?
                            WHERE tx_id = ?
                            """,
                            [sync_status, err, tx_id],
                        )
                    entry_exec = "SYNCED" if sync_status in ("SYNCED", "RECONCILED") else "FAILED"
                    self._conn.execute(
                        """
                        UPDATE slip_entries
                        SET execution_status = ?,
                            sync_error = ?,
                            updated_at = ?
                        WHERE slip_id = ? AND seq_order = ?
                        """,
                        [entry_exec, err, now, slip_id, seq_order],
                    )

                counts = self._conn.execute(
                    """
                    SELECT
                        COALESCE(SUM(CASE WHEN sync_status IN ('SYNCED', 'RECONCILED') THEN 1 ELSE 0 END), 0),
                        COALESCE(SUM(CASE WHEN sync_status IN ('FAILED', 'PENDING_SYNC', 'CONFLICT') THEN 1 ELSE 0 END), 0),
                        COUNT(*)
                    FROM deduction_ledger
                    WHERE slip_id = ?
                    """,
                    [slip_id],
                ).fetchone()
                synced_cnt = int(counts[0] or 0)
                unsynced_cnt = int(counts[1] or 0)
                total_cnt = int(counts[2] or 0)

                if total_cnt > 0 and unsynced_cnt == 0:
                    slip_status = "COMPLETED"
                    self._conn.execute(
                        """
                        UPDATE slips
                        SET status = ?,
                            processed_entries = ?,
                            failed_entries = ?,
                            status_message = ?,
                            synced_at = ?
                        WHERE slip_id = ?
                        """,
                        [slip_status, synced_cnt, unsynced_cnt, status_message, now, slip_id],
                    )
                    self._conn.execute(
                        """
                        INSERT INTO sync_metadata (key, value, updated_at)
                        VALUES ('last_sync_at', ?, ?)
                        ON CONFLICT (key) DO UPDATE SET value = excluded.value, updated_at = excluded.updated_at
                        """,
                        [iso_utc(now), now],
                    )
                else:
                    slip_status = "PARTIAL_SYNC" if synced_cnt > 0 else "SYNC_FAILED"
                    self._conn.execute(
                        """
                        UPDATE slips
                        SET status = ?,
                            processed_entries = ?,
                            failed_entries = ?,
                            status_message = ?
                        WHERE slip_id = ?
                        """,
                        [slip_status, synced_cnt, unsynced_cnt, status_message, slip_id],
                    )

                self._conn.execute("COMMIT")
                return {
                    "slip_status": slip_status,
                    "processed_entries": synced_cnt,
                    "failed_entries": unsynced_cnt,
                }
            except Exception:
                self._conn.execute("ROLLBACK")
                raise

    def get_pending_ledger_items(self, slip_id: Optional[str] = None) -> List[Dict[str, Any]]:
        with self._lock:
            if slip_id:
                rows = self._conn.execute(
                    """
                    SELECT tx_id, slip_id, seq_order, batch_id, product_name,
                           quantity_deducted, available_before, remaining_after,
                           sheet_cell_a1, sync_status, sync_error, created_at
                    FROM deduction_ledger
                    WHERE slip_id = ? AND sync_status IN ('PENDING_SYNC', 'FAILED', 'CONFLICT')
                    ORDER BY created_at ASC, seq_order ASC
                    """,
                    [slip_id],
                ).fetchall()
            else:
                rows = self._conn.execute(
                    """
                    SELECT tx_id, slip_id, seq_order, batch_id, product_name,
                           quantity_deducted, available_before, remaining_after,
                           sheet_cell_a1, sync_status, sync_error, created_at
                    FROM deduction_ledger
                    WHERE sync_status IN ('PENDING_SYNC', 'FAILED', 'CONFLICT')
                    ORDER BY created_at ASC, seq_order ASC
                    """
                ).fetchall()
            return [
                {
                    "tx_id": r[0],
                    "slip_id": r[1],
                    "seq_order": int(r[2]),
                    "batch_id": r[3],
                    "product_name": r[4],
                    "quantity_deducted": int(r[5]),
                    "available_before": int(r[6]),
                    "remaining_after": int(r[7]),
                    "sheet_cell_a1": r[8],
                    "sync_status": r[9],
                    "sync_error": r[10],
                    "created_at": iso_utc(r[11]),
                }
                for r in rows
            ]

    # ------------------------------------------------------------------
    # Dashboard & History Queries
    # ------------------------------------------------------------------

    def search_history(self, query: str = "", limit: int = 100) -> List[Dict[str, Any]]:
        q = (query or "").strip()
        with self._lock:
            if not q:
                rows = self._conn.execute(
                    """
                    SELECT l.tx_id, l.slip_id, l.seq_order, l.batch_id, l.product_name,
                           l.quantity_deducted, l.available_before, l.remaining_after,
                           l.sync_status, l.sync_error, l.created_at, l.synced_at,
                           s.status AS slip_status
                    FROM deduction_ledger l
                    LEFT JOIN slips s ON s.slip_id = l.slip_id
                    ORDER BY l.created_at DESC, l.seq_order ASC
                    LIMIT ?
                    """,
                    [limit],
                ).fetchall()
            else:
                like_q = f"%{q}%"
                rows = self._conn.execute(
                    """
                    SELECT l.tx_id, l.slip_id, l.seq_order, l.batch_id, l.product_name,
                           l.quantity_deducted, l.available_before, l.remaining_after,
                           l.sync_status, l.sync_error, l.created_at, l.synced_at,
                           s.status AS slip_status
                    FROM deduction_ledger l
                    LEFT JOIN slips s ON s.slip_id = l.slip_id
                    WHERE l.batch_id ILIKE ?
                       OR l.product_name ILIKE ?
                       OR l.slip_id ILIKE ?
                    ORDER BY l.created_at DESC, l.seq_order ASC
                    LIMIT ?
                    """,
                    [like_q, like_q, like_q, limit],
                ).fetchall()
            return [
                {
                    "tx_id": r[0],
                    "slip_id": r[1],
                    "seq_order": int(r[2]),
                    "batch_id": r[3],
                    "product_name": r[4],
                    "quantity_deducted": int(r[5]),
                    "available_before": int(r[6]),
                    "remaining_after": int(r[7]),
                    "sync_status": r[8],
                    "sync_error": r[9],
                    "created_at": iso_utc(r[10]),
                    "synced_at": iso_utc(r[11]),
                    "slip_status": r[12],
                }
                for r in rows
            ]

    def get_recent_slips(self, limit: int = 15) -> List[Dict[str, Any]]:
        with self._lock:
            rows = self._conn.execute(
                """
                SELECT slip_id, slip_reference, source_filename, status,
                       total_entries, total_labels, processed_entries, failed_entries,
                       status_message, created_at, confirmed_at, synced_at
                FROM slips
                ORDER BY created_at DESC
                LIMIT ?
                """,
                [limit],
            ).fetchall()
            return [
                {
                    "slip_id": r[0],
                    "slip_reference": r[1],
                    "source_filename": r[2],
                    "status": r[3],
                    "total_entries": int(r[4]),
                    "total_labels": int(r[5]),
                    "processed_entries": int(r[6]),
                    "failed_entries": int(r[7]),
                    "status_message": r[8],
                    "created_at": iso_utc(r[9]),
                    "confirmed_at": iso_utc(r[10]),
                    "synced_at": iso_utc(r[11]),
                }
                for r in rows
            ]

    def get_dashboard_metrics(self) -> Dict[str, Any]:
        with self._lock:
            stock_agg = self._conn.execute(
                "SELECT COUNT(*), COALESCE(SUM(available_labels), 0) FROM stock_batches"
            ).fetchone()
            ledger_agg = self._conn.execute(
                """
                SELECT
                    COALESCE(SUM(CASE WHEN sync_status IN ('SYNCED', 'RECONCILED') THEN 1 ELSE 0 END), 0),
                    COALESCE(SUM(CASE WHEN sync_status IN ('FAILED', 'CONFLICT') THEN 1 ELSE 0 END), 0),
                    COALESCE(SUM(CASE WHEN sync_status IN ('PENDING_SYNC', 'FAILED', 'CONFLICT') THEN 1 ELSE 0 END), 0)
                FROM deduction_ledger
                """
            ).fetchone()
            latest_slip = self._conn.execute(
                "SELECT slip_id FROM slips ORDER BY created_at DESC LIMIT 1"
            ).fetchone()

            return {
                "total_stock_rows": int(stock_agg[0] or 0),
                "total_available_labels": int(stock_agg[1] or 0),
                "processed_entries": int(ledger_agg[0] or 0),
                "failed_entries": int(ledger_agg[1] or 0),
                "pending_sync_count": int(ledger_agg[2] or 0),
                "latest_slip_id": latest_slip[0] if latest_slip else None,
                "last_sync_time": self.get_meta("last_sync_at"),
            }

    # ------------------------------------------------------------------
    # Cognitive Memory (Working, Episodic, Semantic) & Metacognitive Log
    # ------------------------------------------------------------------

    def add_working_turn(
        self,
        session_id: str,
        role: str,
        content: str,
        evidence: Optional[List[Dict[str, Any]]] = None,
    ) -> None:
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

    def compute_local_sheet_hash(self) -> Optional[str]:
        """Compute deterministic content hash from locally synced stock_batches if exact-equivalent to Sheets."""
        with self._lock:
            rows = self._conn.execute(
                """
                SELECT sheet_row, raw_row_hash, has_duplicate_in_sheet, available_labels
                FROM stock_batches
                ORDER BY sheet_row ASC
                """
            ).fetchall()
            if not rows:
                return None
            # Duplicate rows or clamped 0 quantities could hash differently from raw Sheet rows
            if any(r[2] or int(r[3]) <= 0 for r in rows):
                return None
            hasher = hashlib.sha256()
            for sheet_row, r_hash, _, _ in rows:
                hasher.update(f"{sheet_row}:{r_hash}|".encode("utf-8"))
            return hasher.hexdigest()

    def get_working_memory(
        self,
        session_id: str,
        limit: int = 10,
        include_evidence: bool = False,
    ) -> List[Dict[str, Any]]:
        with self._lock:
            cols = "role, content, evidence_json, created_at" if include_evidence else "role, content, created_at"
            rows = self._conn.execute(
                f"""
                SELECT {cols}
                FROM cognitive_working_memory
                WHERE session_id = ?
                ORDER BY created_at DESC, rowid DESC
                LIMIT ?
                """,
                [session_id, limit],
            ).fetchall()
            rows.reverse()
            if include_evidence:
                return [
                    {
                        "role": r[0],
                        "content": r[1],
                        "evidence": json.loads(r[2] or "[]"),
                        "created_at": iso_utc(r[3]),
                    }
                    for r in rows
                ]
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
        cleaned = (sql or "").strip()
        # Strip SQL line/block comments before checking safety
        no_comments = re.sub(r"--[^\n]*", " ", cleaned)
        no_comments = re.sub(r"/\*.*?\*/", " ", no_comments, flags=re.DOTALL).strip()
        if not no_comments:
            raise ValueError("SQL query is empty.")
        # Disallow chained statements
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
