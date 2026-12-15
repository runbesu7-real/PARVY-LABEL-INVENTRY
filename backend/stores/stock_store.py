"""Stock snapshot import, matching, search, and hash calculation store mixin."""

from __future__ import annotations

import hashlib
from typing import Any, Dict, List, Optional, Tuple


class StockStoreMixin:
    """Stock snapshot and batch/product matching persistence methods."""

    def replace_stock_snapshot(
        self,
        rows: List[Dict[str, Any]],
        sheet_hash: str,
    ) -> Dict[str, Any]:
        """Atomically import Google Sheets rows into DuckDB and detect manual edits."""
        from backend.db import iso_utc, normalize_token, utc_now

        now = utc_now()
        with self._lock:
            existing_rows = self._conn.execute(
                "SELECT batch_id, product_name, available_labels, raw_row_hash FROM stock_batches"
            ).fetchall()
            existing_map = {
                (r[0], r[1]): {"available_labels": r[2], "raw_row_hash": r[3]}
                for r in existing_rows
            }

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

                self._upsert_meta("sheet_content_hash", sheet_hash, now)
                self._upsert_meta("last_sync_at", iso_utc(now) or "", now)
                self._conn.execute("COMMIT")
            except Exception:
                self._conn.execute("ROLLBACK")
                raise

        return {
            "total_rows": len(seen_keys),
            "manual_changes": manual_changes,
            "synced_at": iso_utc(now),
        }

    def match_batch_and_product(
        self,
        raw_batch: str,
        raw_product: str,
    ) -> Dict[str, Any]:
        """Use DuckDB SQL for fast exact + normalized + candidate matching."""
        from backend.db import normalize_token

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

    def search_stock(self, query: str = "", limit: int = 200) -> List[Dict[str, Any]]:
        from backend.db import iso_utc, normalize_token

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
            if any(r[2] or int(r[3]) <= 0 for r in rows):
                return None
            hasher = hashlib.sha256()
            for sheet_row, r_hash, _, _ in rows:
                hasher.update(f"{sheet_row}:{r_hash}|".encode("utf-8"))
            return hasher.hexdigest()
