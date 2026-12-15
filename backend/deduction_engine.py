"""Transactional batch label deduction, validation, and Google Sheets reconciliation engine."""

from __future__ import annotations

import asyncio
import hashlib
import logging
import re
import threading
import time
import uuid
from typing import Any, Dict, List, Optional, Tuple

from backend.config import Settings
from backend.db import DuckDBStore, iso_utc, utc_now
from backend.models import (
    ConfirmResponseView,
    DashboardSummaryView,
    EntryCorrection,
    SlipEntryView,
    SlipSummaryView,
    StockCandidate,
    SyncResultView,
)
from backend.ocr import SlipOCRService
from backend.sheets_client import GoogleSheetsClient
from backend.stores.slip_store import LOCKED_SLIP_STATUSES

logger = logging.getLogger(__name__)


class DeductionEngine:
    """Coordinates OCR extraction, DuckDB SQL validation, atomic deductions, and Sheets sync."""

    def __init__(
        self,
        settings: Settings,
        db: DuckDBStore,
        sheets: GoogleSheetsClient,
        ocr: SlipOCRService,
    ):
        self.settings = settings
        self.db = db
        self.sheets = sheets
        self.ocr = ocr
        self._write_lock = asyncio.Lock()
        self._state_rlock = threading.RLock()
        self._last_check_monotonic: float = 0.0

    # ------------------------------------------------------------------
    # Synchronization & Stale-Data Guard
    # ------------------------------------------------------------------

    async def sync_stock(self, force: bool = False) -> SyncResultView:
        """Incremental sync from Google Sheets to DuckDB with manual-change detection."""
        async with self._write_lock:
            return await asyncio.to_thread(self.sync_stock_sync, force)

    def sync_stock_sync(self, force: bool = False) -> SyncResultView:
        with self._state_rlock:
            return self._sync_stock_sync_locked(force=force)

    def get_slip_summary(self, slip_id: str) -> SlipSummaryView:
        """Return a public view summary for a persisted slip."""
        slip = self.db.get_slip(slip_id)
        if not slip:
            raise KeyError(f"Slip '{slip_id}' not found.")
        return self._build_slip_summary(
            slip,
            messages=[slip["status_message"]] if slip.get("status_message") else [],
        )

    def _refresh_sheet_hash(self) -> None:
        try:
            local_hash = self.db.compute_local_sheet_hash()
            if local_hash is None:
                local_hash = self.sheets.fetch_stock_snapshot()["sheet_hash"]
            self.db.set_meta("sheet_content_hash", local_hash)
            self._last_check_monotonic = time.monotonic()
        except Exception as exc:
            logger.warning("Could not refresh sheet content hash after sync: %s", exc)

    def _sync_stock_sync_locked(self, force: bool = False) -> SyncResultView:
        if not self.sheets.is_configured:
            return SyncResultView(
                connected=False,
                configured=False,
                synced=False,
                last_sync_time=self.db.get_meta("last_sync_at"),
                message="Google Sheets is not connected. Add Spreadsheet ID and credentials in .env.",
            )

        now_mono = time.monotonic()
        last_sync = self.db.get_meta("last_sync_at")
        if (
            not force
            and self.settings.sync_ttl_seconds > 0
            and last_sync is not None
            and (now_mono - self._last_check_monotonic) < self.settings.sync_ttl_seconds
            and not self.db.get_pending_ledger_items()
        ):
            metrics = self.db.get_dashboard_metrics()
            return SyncResultView(
                connected=True,
                configured=True,
                synced=True,
                changed=False,
                total_rows=metrics["total_stock_rows"],
                last_sync_time=last_sync,
                message="DuckDB cache is up to date.",
            )

        # Reconcile any pending/failed local deductions before pulling sheet snapshot
        reconciled_count = 0
        pending = self.db.get_pending_ledger_items()
        if pending:
            rec_res = self._reconcile_and_retry_sync(slip_id=None)
            reconciled_count = rec_res.get("reconciled_or_synced", 0)
            still_pending = self.db.get_pending_ledger_items()
            if still_pending:
                return SyncResultView(
                    connected=True,
                    configured=True,
                    synced=False,
                    reconciled_count=reconciled_count,
                    last_sync_time=self.db.get_meta("last_sync_at"),
                    message=f"{len(still_pending)} pending sync entries must be reconciled before refreshing stock.",
                    details=[
                        f"{p['batch_id']} ({p['product_name']}): {p['sync_status']}"
                        for p in still_pending[:10]
                    ],
                )

        snapshot = self.sheets.fetch_stock_snapshot()
        remote_hash = snapshot["sheet_hash"]
        local_hash = self.db.get_meta("sheet_content_hash")
        self._last_check_monotonic = time.monotonic()

        if not force and local_hash == remote_hash:
            now_iso = iso_utc(utc_now())
            self.db.set_meta("last_sync_at", now_iso)
            return SyncResultView(
                connected=True,
                configured=True,
                synced=True,
                changed=False,
                total_rows=len(snapshot["rows"]),
                reconciled_count=reconciled_count,
                last_sync_time=now_iso,
                message="Google Sheets unchanged. DuckDB is synchronized.",
            )

        res = self.db.replace_stock_snapshot(snapshot["rows"], remote_hash)
        changes = res["manual_changes"]
        msg = (
            f"Google Sheets synced successfully. {len(changes)} manual sheet change(s) detected."
            if changes
            else "Google Sheets synced successfully."
        )
        return SyncResultView(
            connected=True,
            configured=True,
            synced=True,
            changed=True,
            total_rows=res["total_rows"],
            manual_changes_detected=len(changes),
            reconciled_count=reconciled_count,
            last_sync_time=res["synced_at"],
            message=msg,
            details=changes[:20],
        )

    # ------------------------------------------------------------------
    # Slip Ingestion & OCR
    # ------------------------------------------------------------------

    async def ingest_slip(
        self,
        image_bytes: bytes,
        filename: Optional[str] = None,
        mime_type: str = "image/jpeg",
    ) -> SlipSummaryView:
        """Read slip via AI OCR, protect against duplicates, sync if needed, and preview validation."""
        if not image_bytes:
            raise ValueError("Uploaded slip file is empty.")

        image_sha256 = hashlib.sha256(image_bytes).hexdigest()
        existing = await asyncio.to_thread(self.db.find_slip_by_hash, image_sha256)
        if existing and existing["status"] in LOCKED_SLIP_STATUSES:
            raise ValueError(
                f"Duplicate slip blocked: this slip was already processed as {existing['slip_id']} "
                f"(status: {existing['status']})."
            )

        # Overlap live Google Sheets freshness check with Gemini Vision OCR
        stock_rows = await asyncio.to_thread(self.db.search_stock, "", 80)
        hint_lines = [
            f"{r['batch_id']} | {r['product_name']}"
            for r in stock_rows
        ]
        known_hint = "\n".join(hint_lines) if hint_lines else None

        if self.sheets.is_configured:
            ocr_task = asyncio.to_thread(
                self.ocr.extract_slip,
                image_bytes,
                mime_type,
                known_hint,
            )
            sync_task = self.sync_stock(force=False)
            ocr_res, _sync_res = await asyncio.gather(ocr_task, sync_task, return_exceptions=True)
            if isinstance(ocr_res, BaseException):
                raise ocr_res
            ocr_payload = ocr_res
        else:
            ocr_payload = await asyncio.to_thread(
                self.ocr.extract_slip,
                image_bytes,
                mime_type,
                known_hint,
            )

        if not ocr_payload.entries:
            raise ValueError("No deduction rows could be read from this slip image.")

        slip_id = f"SLIP-{utc_now().strftime('%Y%m%d')}-{uuid.uuid4().hex[:6].upper()}"
        entries_dicts = [e.model_dump() for e in ocr_payload.entries]

        async with self._write_lock:
            return await asyncio.to_thread(
                self._ingest_slip_persist_sync,
                slip_id,
                image_sha256,
                ocr_payload.slip_reference,
                filename,
                entries_dicts,
                ocr_payload.warnings,
            )

    def _ingest_slip_persist_sync(
        self,
        slip_id: str,
        image_sha256: str,
        slip_reference: Optional[str],
        filename: Optional[str],
        entries_dicts: List[Dict[str, Any]],
        warnings: Optional[List[str]],
    ) -> SlipSummaryView:
        with self._state_rlock:
            self.db.create_or_replace_unconfirmed_slip(
                slip_id,
                image_sha256,
                slip_reference,
                filename,
                entries_dicts,
                "Slip read successfully.",
            )
            summary = self._validate_slip_sync(slip_id, warnings)
            self.db.add_episodic_memory(
                "slip_uploaded",
                f"Slip {slip_id}: {summary.total_entries} entries, {summary.total_labels} labels (ready={summary.ready_to_confirm})",
                {"slip_id": slip_id, "flagged": summary.needs_verification_count + summary.unmatched_count + summary.insufficient_count},
                "OK" if summary.ready_to_confirm else "NEEDS_REVIEW",
            )
            return summary

    # ------------------------------------------------------------------
    # Sequential Validation & Preview
    # ------------------------------------------------------------------

    async def validate_slip(
        self,
        slip_id: str,
        edits: Optional[List[EntryCorrection]] = None,
    ) -> SlipSummaryView:
        async with self._write_lock:
            return await asyncio.to_thread(self._validate_slip_with_edits_sync, slip_id, edits)

    def _validate_slip_with_edits_sync(
        self,
        slip_id: str,
        edits: Optional[List[EntryCorrection]] = None,
    ) -> SlipSummaryView:
        with self._state_rlock:
            if edits:
                edit_dicts = [e.model_dump() for e in edits]
                self.db.apply_entry_edits(slip_id, edit_dicts)
                self.db.add_episodic_memory(
                    "slip_edited",
                    f"Operator edited {len(edit_dicts)} entry/entries on slip {slip_id}",
                    {"slip_id": slip_id, "edits": edit_dicts},
                    "OK",
                )
            if self.sheets.is_configured:
                self.sync_stock_sync(force=False)
            return self._validate_slip_sync(slip_id, None)

    def _validate_slip_sync(
        self,
        slip_id: str,
        extra_warnings: Optional[List[str]] = None,
    ) -> SlipSummaryView:
        slip = self.db.get_slip(slip_id)
        if not slip:
            raise KeyError(f"Slip '{slip_id}' not found.")

        if slip["status"] in LOCKED_SLIP_STATUSES:
            return self._build_slip_summary(slip, extra_warnings=extra_warnings)

        # Sequential stock simulation in exact slip order (1..N)
        running_stock: Dict[Tuple[str, str], int] = {}
        validated_rows: List[Dict[str, Any]] = []
        total_labels = 0

        for entry in sorted(slip["entries"], key=lambda x: x["seq_order"]):
            raw_batch = entry["raw_batch"]
            raw_product = entry["raw_product"]
            qty = entry["requested_qty"]
            unclear = bool(entry["quantity_unclear"])

            match = self.db.match_batch_and_product(raw_batch, raw_product)
            if not match.get("matched") and not match.get("duplicate_in_sheet") and raw_batch and raw_product:
                pfx_match = re.match(r"^\s*([A-Za-z0-9]{2,5})\s*[-–/]", raw_batch)
                if pfx_match:
                    pfx = pfx_match.group(1)
                    if pfx.lower() not in raw_product.lower():
                        match = self.db.match_batch_and_product(raw_batch, f"{pfx} {raw_product}")
            candidates = [StockCandidate(**c) for c in match.get("candidates", [])]

            if match.get("duplicate_in_sheet"):
                validated_rows.append(
                    {
                        **entry,
                        "matched_batch": match.get("batch_id"),
                        "matched_product": match.get("product_name"),
                        "available_before": None,
                        "remaining_after": None,
                        "validation_status": "DUPLICATE_IN_SHEET",
                        "validation_message": "Duplicate batch/product row exists in Google Sheets. Resolve sheet duplicate first.",
                        "candidates": candidates,
                    }
                )
                continue

            if not match.get("matched"):
                validated_rows.append(
                    {
                        **entry,
                        "matched_batch": None,
                        "matched_product": None,
                        "available_before": None,
                        "remaining_after": None,
                        "validation_status": "UNMATCHED",
                        "validation_message": f"Batch '{raw_batch}' / '{raw_product}' not found in stock sheet.",
                        "candidates": candidates,
                    }
                )
                continue

            batch_id = match["batch_id"]
            product_name = match["product_name"]
            pair = (batch_id, product_name)
            if pair not in running_stock:
                running_stock[pair] = int(match["available_labels"])

            avail_before = running_stock[pair]

            if unclear or qty is None or int(qty) <= 0:
                validated_rows.append(
                    {
                        **entry,
                        "matched_batch": batch_id,
                        "matched_product": product_name,
                        "available_before": avail_before,
                        "remaining_after": avail_before,
                        "validation_status": "NEEDS_VERIFICATION",
                        "validation_message": f"Quantity '{entry['raw_quantity']}' is unclear. Confirm exact label count.",
                        "candidates": [],
                    }
                )
                continue

            qty_int = int(qty)
            total_labels += qty_int

            if qty_int > avail_before:
                validated_rows.append(
                    {
                        **entry,
                        "matched_batch": batch_id,
                        "matched_product": product_name,
                        "available_before": avail_before,
                        "remaining_after": avail_before,
                        "validation_status": "INSUFFICIENT_STOCK",
                        "validation_message": f"Cannot deduct {qty_int} labels: only {avail_before} available.",
                        "candidates": [],
                    }
                )
                continue

            rem_after = avail_before - qty_int
            running_stock[pair] = rem_after
            validated_rows.append(
                {
                    **entry,
                    "matched_batch": batch_id,
                    "matched_product": product_name,
                    "available_before": avail_before,
                    "remaining_after": rem_after,
                    "validation_status": "VALID",
                    "validation_message": f"Ready: {avail_before} -> {rem_after}",
                    "candidates": [],
                }
            )

        needs_ver = sum(1 for r in validated_rows if r["validation_status"] == "NEEDS_VERIFICATION")
        unmatched = sum(1 for r in validated_rows if r["validation_status"] == "UNMATCHED")
        insufficient = sum(1 for r in validated_rows if r["validation_status"] == "INSUFFICIENT_STOCK")
        dup_sheet = sum(1 for r in validated_rows if r["validation_status"] == "DUPLICATE_IN_SHEET")
        issue_count = needs_ver + unmatched + insufficient + dup_sheet

        messages = self._compose_preview_messages(
            total_entries=len(validated_rows),
            needs_ver=needs_ver,
            unmatched=unmatched,
            insufficient=insufficient,
            dup_sheet=dup_sheet,
            extra_warnings=extra_warnings,
        )
        new_status = "VALIDATED" if issue_count == 0 else "NEEDS_REVIEW"
        summary_msg = " ".join(messages)

        self.db.save_validation_results(
            slip_id=slip_id,
            validated_entries=validated_rows,
            new_status=new_status,
            total_labels=total_labels,
            status_message=summary_msg,
        )

        refreshed = self.db.get_slip(slip_id)
        cand_map = {r["entry_id"]: r["candidates"] for r in validated_rows}
        return self._build_slip_summary(refreshed, cand_map=cand_map, messages=messages)

    @staticmethod
    def _compose_preview_messages(
        total_entries: int,
        needs_ver: int,
        unmatched: int,
        insufficient: int,
        dup_sheet: int,
        extra_warnings: Optional[List[str]] = None,
    ) -> List[str]:
        msgs = [
            "Slip read successfully.",
            f"{total_entries} {'entry' if total_entries == 1 else 'entries'} found.",
        ]
        issue_total = needs_ver + unmatched + insufficient + dup_sheet
        if issue_total == 0:
            msgs.append("All batches matched.")
        else:
            if unmatched + dup_sheet > 0:
                msgs.append(f"{unmatched + dup_sheet} entries could not be matched cleanly.")
            if needs_ver > 0:
                msgs.append(f"{needs_ver} entries need verification.")
            if insufficient > 0:
                msgs.append(f"{insufficient} entries exceed available stock.")
        if extra_warnings:
            msgs.extend(extra_warnings)
        return msgs

    def _build_slip_summary(
        self,
        slip: Dict[str, Any],
        cand_map: Optional[Dict[str, List[StockCandidate]]] = None,
        messages: Optional[List[str]] = None,
        extra_warnings: Optional[List[str]] = None,
    ) -> SlipSummaryView:
        cand_map = cand_map or {}
        entries_view: List[SlipEntryView] = []
        needs_ver = unmatched = insufficient = 0

        for e in slip["entries"]:
            st = e["validation_status"]
            if st == "NEEDS_VERIFICATION":
                needs_ver += 1
            elif st in ("UNMATCHED", "DUPLICATE_IN_SHEET"):
                unmatched += 1
            elif st == "INSUFFICIENT_STOCK":
                insufficient += 1

            entries_view.append(
                SlipEntryView(
                    entry_id=e["entry_id"],
                    seq_order=e["seq_order"],
                    raw_batch=e["raw_batch"],
                    raw_product=e["raw_product"],
                    raw_quantity=e["raw_quantity"],
                    requested_qty=e["requested_qty"],
                    quantity_unclear=e["quantity_unclear"],
                    matched_batch=e["matched_batch"],
                    matched_product=e["matched_product"],
                    available_before=e["available_before"],
                    remaining_after=e["remaining_after"],
                    validation_status=st,
                    validation_message=e["validation_message"],
                    execution_status=e["execution_status"],
                    sync_error=e["sync_error"],
                    candidates=cand_map.get(e["entry_id"], []),
                )
            )

        ready = (
            len(entries_view) > 0
            and slip["status"] in ("VALIDATED", "NEEDS_REVIEW", "EXTRACTED")
            and needs_ver == 0
            and unmatched == 0
            and insufficient == 0
            and all(ev.validation_status == "VALID" for ev in entries_view)
        )

        msg_list = messages or ([slip["status_message"]] if slip.get("status_message") else [])
        if extra_warnings:
            msg_list = [*msg_list, *extra_warnings]

        return SlipSummaryView(
            slip_id=slip["slip_id"],
            slip_reference=slip.get("slip_reference"),
            source_filename=slip.get("source_filename"),
            status=slip["status"],
            total_entries=slip["total_entries"],
            total_labels=slip["total_labels"],
            processed_entries=slip["processed_entries"],
            failed_entries=slip["failed_entries"],
            needs_verification_count=needs_ver,
            unmatched_count=unmatched,
            insufficient_count=insufficient,
            ready_to_confirm=ready,
            messages=msg_list,
            entries=entries_view,
            created_at=slip.get("created_at"),
            confirmed_at=slip.get("confirmed_at"),
            synced_at=slip.get("synced_at"),
        )

    # ------------------------------------------------------------------
    # Transactional Deduction & Google Sheets Batch Update
    # ------------------------------------------------------------------

    async def confirm_slip(
        self,
        slip_id: str,
        edits: Optional[List[EntryCorrection]] = None,
    ) -> ConfirmResponseView:
        async with self._write_lock:
            return await asyncio.to_thread(self._confirm_slip_sync, slip_id, edits)

    def _confirm_slip_sync(
        self,
        slip_id: str,
        edits: Optional[List[EntryCorrection]] = None,
    ) -> ConfirmResponseView:
        with self._state_rlock:
            slip = self.db.get_slip(slip_id)
            if not slip:
                raise KeyError(f"Slip '{slip_id}' not found.")

            if slip["status"] == "COMPLETED":
                raise ValueError(f"Slip '{slip_id}' has already been deducted. Duplicate execution blocked.")
            if slip["status"] in ("PARTIAL_SYNC", "SYNC_FAILED"):
                raise ValueError(
                    f"Slip '{slip_id}' was already deducted locally (status: {slip['status']}). "
                    "Use Reconcile & Retry Sync instead of deducting again."
                )

            if not self.sheets.is_configured:
                raise RuntimeError("Google Sheets is not connected. Configure credentials before confirming deductions.")

            if edits:
                self.db.apply_entry_edits(slip_id, [e.model_dump() for e in edits])

            # Force fresh live Google Sheets check immediately before committing to prevent stale deductions
            sync_res = self.sync_stock_sync(force=True)
            if not sync_res.synced:
                raise RuntimeError(sync_res.message)

            preview = self._validate_slip_sync(slip_id)
            if not preview.ready_to_confirm:
                raise ValueError(
                    "Deduction blocked: please resolve all unmatched batches, unclear quantities, or stock errors first."
                )

            # Reload entries in exact slip order and commit atomically inside DuckDB
            fresh_slip = self.db.get_slip(slip_id)
            staged_ledger = self.db.commit_local_deductions(slip_id, fresh_slip["entries"])

            return self._push_ledger_to_sheets(slip_id, staged_ledger)

    @staticmethod
    def _apply_batch_chunk_outcomes(
        chunk_results: List[Dict[str, Any]],
        items_by_cell: Dict[str, List[Dict[str, Any]]],
        outcomes: List[Dict[str, Any]],
        synced_msgs: List[str],
        failed_msgs: List[str],
        *,
        sync_verb: str,
        fail_prefix: str,
        default_error: str,
    ) -> Tuple[int, int]:
        synced_count = 0
        failed_count = 0
        for chunk in chunk_results:
            ok = chunk["ok"]
            err = chunk["error"]
            for cell in chunk["cells"]:
                for item in items_by_cell[cell]:
                    if ok:
                        synced_count += 1
                        outcomes.append(
                            {
                                "tx_id": item["tx_id"],
                                "seq_order": item["seq_order"],
                                "sync_status": "SYNCED",
                                "error": None,
                            }
                        )
                        synced_msgs.append(
                            f"{sync_verb} {item['quantity_deducted']} labels deducted from {item['batch_id']}."
                        )
                    else:
                        failed_count += 1
                        outcomes.append(
                            {
                                "tx_id": item["tx_id"],
                                "seq_order": item["seq_order"],
                                "sync_status": "FAILED",
                                "error": err or default_error,
                            }
                        )
                        failed_msgs.append(
                            f"{fail_prefix} {item['batch_id']} ({item['product_name']}): {err}"
                        )
        return synced_count, failed_count

    def _push_ledger_to_sheets(
        self,
        slip_id: str,
        ledger_items: List[Dict[str, Any]],
    ) -> ConfirmResponseView:
        """Push staged ledger deductions to Google Sheets using deduplicated cell batch updates."""
        # Collapse multiple sequential deductions on the same sheet cell to its final balance
        cell_final_qty: Dict[str, int] = {}
        cell_to_items: Dict[str, List[Dict[str, Any]]] = {}
        for item in sorted(ledger_items, key=lambda x: x["seq_order"]):
            cell = item["sheet_cell_a1"]
            cell_final_qty[cell] = int(item["remaining_after"])
            cell_to_items.setdefault(cell, []).append(item)

        updates = list(cell_final_qty.items())
        chunk_results = self.sheets.batch_update_cells(updates)

        outcomes: List[Dict[str, Any]] = []
        synced_msgs: List[str] = []
        failed_msgs: List[str] = []
        self._apply_batch_chunk_outcomes(
            chunk_results,
            cell_to_items,
            outcomes,
            synced_msgs,
            failed_msgs,
            sync_verb="Synced",
            fail_prefix="Failed syncing",
            default_error="Google Sheets API update failed.",
        )

        # Optional append to secondary history log tab if configured
        log_err: Optional[str] = None
        if not failed_msgs and self.settings.log_sheet_name:
            now_str = iso_utc(utc_now())
            log_rows = [
                [
                    now_str,
                    item["slip_id"],
                    item["seq_order"],
                    item["batch_id"],
                    item["product_name"],
                    item["quantity_deducted"],
                    item["available_before"],
                    item["remaining_after"],
                ]
                for item in sorted(ledger_items, key=lambda x: x["seq_order"])
            ]
            log_err = self.sheets.append_deduction_logs(log_rows)

        if failed_msgs:
            summary_msg = (
                f"Partial sync failure: {len(synced_msgs)} succeeded, {len(failed_msgs)} failed. "
                "Reconcile before retrying."
            )
            messages = [*synced_msgs[:5], *failed_msgs[:5], summary_msg]
        elif log_err:
            summary_msg = f"Stock cells updated, but history log append failed: {log_err}"
            messages = [*synced_msgs[:5], summary_msg]
        else:
            summary_msg = "Google Sheets synced successfully."
            messages = [*synced_msgs[:5], summary_msg]

        status_res = self.db.update_sync_outcomes(slip_id, outcomes, summary_msg)
        self.db.add_episodic_memory(
            "deduction_sync",
            f"Slip {slip_id} -> {status_res['slip_status']} ({status_res['processed_entries']} synced, {status_res['failed_entries']} failed)",
            {"slip_id": slip_id, "status": status_res["slip_status"]},
            "OK" if status_res["slip_status"] == "COMPLETED" else "PARTIAL",
        )
        # Keep sheet_content_hash aligned locally when exact-equivalent, else refresh snapshot
        if status_res["slip_status"] == "COMPLETED":
            self._refresh_sheet_hash()

        updated_slip = self.db.get_slip(slip_id)
        slip_view = self._build_slip_summary(updated_slip, messages=messages)

        return ConfirmResponseView(
            success=(status_res["slip_status"] == "COMPLETED"),
            slip_id=slip_id,
            status=status_res["slip_status"],
            processed_entries=status_res["processed_entries"],
            failed_entries=status_res["failed_entries"],
            pending_sync_entries=status_res["failed_entries"],
            messages=messages,
            slip=slip_view,
        )

    # ------------------------------------------------------------------
    # Reconciliation & Safe Retry on Partial Failure
    # ------------------------------------------------------------------

    async def reconcile_and_retry(self, slip_id: Optional[str] = None) -> Dict[str, Any]:
        async with self._write_lock:
            return await asyncio.to_thread(self._reconcile_and_retry_sync, slip_id)

    def _reconcile_and_retry_sync(self, slip_id: Optional[str] = None) -> Dict[str, Any]:
        with self._state_rlock:
            return self._reconcile_and_retry_sync_locked(slip_id=slip_id)

    def _reconcile_and_retry_sync_locked(self, slip_id: Optional[str] = None) -> Dict[str, Any]:
        pending = self.db.get_pending_ledger_items(slip_id=slip_id)
        if not pending:
            return {
                "success": True,
                "reconciled_or_synced": 0,
                "remaining_pending": 0,
                "message": "No pending sync entries found.",
            }

        if not self.sheets.is_configured:
            raise RuntimeError("Google Sheets is not connected.")

        # Group pending ledger entries by slip and cell so reconciliation checks live Sheet first
        by_slip: Dict[str, List[Dict[str, Any]]] = {}
        all_cells: List[str] = []
        for item in pending:
            by_slip.setdefault(item["slip_id"], []).append(item)
            all_cells.append(item["sheet_cell_a1"])

        live_cells = self.sheets.read_cells(all_cells)
        total_resolved = 0
        total_remaining = 0
        messages: List[str] = []

        for s_id, items in by_slip.items():
            # Aggregate initial before and final after per cell within this slip's pending set
            cell_groups: Dict[str, List[Dict[str, Any]]] = {}
            for it in sorted(items, key=lambda x: x["seq_order"]):
                cell_groups.setdefault(it["sheet_cell_a1"], []).append(it)

            outcomes: List[Dict[str, Any]] = []
            cells_to_push: List[Tuple[str, int]] = []
            push_items_by_cell: Dict[str, List[Dict[str, Any]]] = {}
            slip_remaining = 0

            for cell, grp in cell_groups.items():
                expected_before = int(grp[0]["available_before"])
                expected_after = int(grp[-1]["remaining_after"])
                live_val = live_cells.get(cell)

                if live_val == expected_after:
                    # Already landed in Google Sheets — mark RECONCILED without re-deducting!
                    for it in grp:
                        outcomes.append(
                            {
                                "tx_id": it["tx_id"],
                                "seq_order": it["seq_order"],
                                "sync_status": "RECONCILED",
                                "error": None,
                            }
                        )
                        total_resolved += 1
                    messages.append(
                        f"Reconciled {grp[0]['batch_id']}: sheet already reflects {expected_after} labels."
                    )
                elif live_val == expected_before:
                    cells_to_push.append((cell, expected_after))
                    push_items_by_cell[cell] = grp
                else:
                    err_msg = (
                        f"Reconciliation conflict on {cell}: expected {expected_before} or {expected_after}, "
                        f"found {live_val} in Google Sheets."
                    )
                    for it in grp:
                        outcomes.append(
                            {
                                "tx_id": it["tx_id"],
                                "seq_order": it["seq_order"],
                                "sync_status": "CONFLICT",
                                "error": err_msg,
                            }
                        )
                        slip_remaining += 1
                        total_remaining += 1
                    messages.append(err_msg)

            if cells_to_push:
                chunk_results = self.sheets.batch_update_cells(cells_to_push)
                ok_cnt, fail_cnt = self._apply_batch_chunk_outcomes(
                    chunk_results,
                    push_items_by_cell,
                    outcomes,
                    messages,
                    messages,
                    sync_verb="Synced",
                    fail_prefix="Retry failed for",
                    default_error="Retry update failed.",
                )
                total_resolved += ok_cnt
                slip_remaining += fail_cnt
                total_remaining += fail_cnt

            summary_msg = (
                "Google Sheets synced successfully."
                if slip_remaining == 0
                else "Partial reconciliation: some entries still require attention."
            )
            self.db.update_sync_outcomes(s_id, outcomes, summary_msg)

        if total_remaining == 0:
            self._refresh_sheet_hash()

        return {
            "success": total_remaining == 0,
            "reconciled_or_synced": total_resolved,
            "remaining_pending": total_remaining,
            "message": "Google Sheets synced successfully." if total_remaining == 0 else "Reconciliation finished with unresolved entries.",
            "details": messages,
        }

    # ------------------------------------------------------------------
    # Dashboard & Search Read Models
    # ------------------------------------------------------------------

    async def get_dashboard(self, active_slip_id: Optional[str] = None) -> DashboardSummaryView:
        return await asyncio.to_thread(self._get_dashboard_sync, active_slip_id)

    def _get_dashboard_sync(self, active_slip_id: Optional[str] = None) -> DashboardSummaryView:
        metrics = self.db.get_dashboard_metrics()
        slip_id = active_slip_id or metrics["latest_slip_id"]
        active_slip: Optional[SlipSummaryView] = None
        extracted_entries = 0
        total_labels_to_deduct = 0

        if slip_id:
            slip_dict = self.db.get_slip(slip_id)
            if slip_dict:
                active_slip = self._build_slip_summary(slip_dict)
                extracted_entries = active_slip.total_entries
                total_labels_to_deduct = active_slip.total_labels

        return DashboardSummaryView(
            sheets_configured=self.sheets.is_configured,
            sheets_connected=self.sheets.is_configured and metrics["last_sync_time"] is not None,
            ocr_configured=self.ocr.is_configured,
            last_sync_time=metrics["last_sync_time"],
            pending_sync_count=metrics["pending_sync_count"],
            total_stock_rows=metrics["total_stock_rows"],
            total_available_labels=metrics["total_available_labels"],
            extracted_entries=extracted_entries,
            total_labels_to_deduct=total_labels_to_deduct,
            processed_entries=metrics["processed_entries"],
            failed_entries=metrics["failed_entries"],
            active_slip=active_slip,
            recent_slips=self.db.get_recent_slips(15),
            recent_history=self.db.search_history("", 50),
        )
