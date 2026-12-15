"""Slip intake, validation, transactional deduction, and history query store mixin."""

from __future__ import annotations

import uuid
from typing import Any, Dict, List, Optional

LOCKED_SLIP_STATUSES = ("COMPLETED", "PROCESSING", "PARTIAL_SYNC", "SYNC_FAILED")


class SlipStoreMixin:
    """Slip lifecycle, ledger commit, and dashboard/history persistence methods."""

    def find_slip_by_hash(self, image_sha256: str) -> Optional[Dict[str, Any]]:
        from backend.db import iso_utc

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
        from backend.db import utc_now

        now = utc_now()
        with self._lock:
            self._conn.execute("BEGIN TRANSACTION")
            try:
                existing = self._conn.execute(
                    "SELECT slip_id, status FROM slips WHERE image_sha256 = ?",
                    [image_sha256],
                ).fetchone()
                if existing:
                    if existing[1] in LOCKED_SLIP_STATUSES:
                        raise ValueError(f"Duplicate slip already processed: {existing[0]}")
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
        from backend.db import iso_utc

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
        from backend.db import utc_now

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
                if slip_row[0] in LOCKED_SLIP_STATUSES:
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
        from backend.db import utc_now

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

    def commit_local_deductions(
        self,
        slip_id: str,
        validated_entries: List[Dict[str, Any]],
    ) -> List[Dict[str, Any]]:
        """Atomically deduct stock in DuckDB and stage PENDING_SYNC ledger records."""
        from backend.db import compute_row_hash, utc_now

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
                if slip_row[0] in LOCKED_SLIP_STATUSES:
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
        from backend.db import iso_utc, utc_now

        now = utc_now()
        with self._lock:
            self._conn.execute("BEGIN TRANSACTION")
            try:
                for out in outcomes:
                    tx_id = out["tx_id"]
                    seq_order = out["seq_order"]
                    sync_status = out["sync_status"]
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
                    self._upsert_meta("last_sync_at", iso_utc(now) or "", now)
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
        from backend.db import iso_utc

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

    def search_history(self, query: str = "", limit: int = 100) -> List[Dict[str, Any]]:
        from backend.db import iso_utc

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
        from backend.db import iso_utc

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
