"""Controlled backend tools with single-writer concurrency lock and verification."""

from __future__ import annotations

import hashlib
import logging
import re
import threading
import time
from typing import Any, Dict, List, Optional
from audit.audit_logger import AuditLogger
from schemas.orchestration_schemas import ExtractedEntities, TransactionResult, ValidationResult
from sheets_bridge import GoogleSheetsBridge
from validation.inventory_rules import InventoryRuleValidator

logger = logging.getLogger("inventory_tools")

# Concurrency lock: Serializes writes to Google Sheets to mitigate race conditions
_SINGLE_WRITER_LOCK = threading.Lock()


class InventoryTools:
    """Explicit backend tool suite with deterministic validation and post-write verification."""

    def __init__(
        self,
        sheets_bridge: Optional[GoogleSheetsBridge] = None,
        audit_logger: Optional[AuditLogger] = None,
        validator: Optional[InventoryRuleValidator] = None,
    ):
        self.sheets = sheets_bridge or GoogleSheetsBridge()
        self.audit = audit_logger or AuditLogger()
        self.validator = validator or InventoryRuleValidator(self.sheets)

    def search_inventory(self, query: str, limit: int = 20) -> List[Dict[str, Any]]:
        """Search products in live sheet catalog by keyword, SKU code, or volume."""
        return self.sheets.search_products(query)[:limit]

    def get_batch_details(self, batch_id: str, product_name: Optional[str] = None) -> Dict[str, Any]:
        """Fetch historical transaction records and verification status for a batch ID."""
        clean_batch = batch_id.strip().upper()
        history = self.sheets.fetch_deduction_history(limit=100)
        matching = [
            h for h in history
            if clean_batch in h.get("batchId", "").upper()
            and (not product_name or product_name.lower() in h.get("productName", "").lower())
        ]
        return {
            "batchId": clean_batch,
            "totalRecordedDeductions": len(matching),
            "records": matching,
        }

    def analyze_stock(self) -> Dict[str, Any]:
        """Run comprehensive diagnostic across all catalog SKUs from live Google Sheet."""
        catalog = self.sheets.fetch_live_catalog()
        total_skus = len(catalog)
        total_stock = sum(p["current"] for p in catalog)
        total_starting = sum(p["starting"] for p in catalog)
        total_deducted = sum(p["deducted"] for p in catalog)
        critical_count = sum(1 for p in catalog if "critical" in p["status"].lower())
        low_count = sum(1 for p in catalog if "low" in p["status"].lower())
        monitor_count = sum(1 for p in catalog if "monitor" in p["status"].lower())
        adequate_count = total_skus - critical_count - low_count - monitor_count

        return {
            "totalSkus": total_skus,
            "totalStock": total_stock,
            "totalStartingStock": total_starting,
            "totalUnitsDeducted": total_deducted,
            "criticalCount": critical_count,
            "lowCount": low_count,
            "monitorCount": monitor_count,
            "adequateCount": adequate_count,
            "topDeducted": sorted(catalog, key=lambda x: x["deducted"], reverse=True)[:3],
            "lowestStock": sorted(catalog, key=lambda x: x["current"])[:5],
        }

    def validate_deduction(
        self,
        product_name: str,
        batch_id: str,
        quantity: int,
        user_role: str = "pharmacist",
        idempotency_key: Optional[str] = None,
    ) -> ValidationResult:
        """Execute independent deterministic validation for a proposed deduction."""
        entities = ExtractedEntities(
            operation_type="deduct",
            product_name=product_name,
            batch_id=batch_id,
            quantity=quantity,
        )
        idempotency_rec = self.audit.check_idempotency(idempotency_key) if idempotency_key else None
        return self.validator.validate_deduction_request(
            entities=entities,
            user_role=user_role,
            idempotency_record=idempotency_rec,
        )

    def preview_deduction(self, product_name: str, batch_id: str, quantity: int) -> Dict[str, Any]:
        """Generate pre-flight calculation and projected remaining balance."""
        return self.sheets.prepare_deduction(product_name, batch_id, quantity)

    def commit_deduction(
        self,
        product_name: str,
        batch_id: str,
        quantity: int,
        trace_id: str,
        request_id: str,
        user_id: str,
        idempotency_key: Optional[str] = None,
        operator_notes: str = "",
        user_role: str = "pharmacist",
    ) -> TransactionResult:
        """Execute a controlled deduction with single-writer lock, pre-commit recheck, and verification."""
        clean_batch = re.sub(r"[^A-Za-z0-9\-/\s]", "", batch_id).strip().upper()

        # Step 1: Idempotency Check
        if idempotency_key:
            existing = self.audit.check_idempotency(idempotency_key)
            if existing and existing.get("status") == "COMPLETED":
                resp = existing.get("response") or {}
                return TransactionResult(
                    success=True,
                    transaction_id=resp.get("transaction_id"),
                    verified=True,
                    message=f"DUPLICATE_TRANSACTION: Idempotency key '{idempotency_key}' previously committed.",
                    product_name=resp.get("product_name", product_name),
                    batch_id=resp.get("batch_id", clean_batch),
                    quantity_deducted=resp.get("quantity_deducted", quantity),
                    remaining_balance=resp.get("remaining_balance"),
                    audit_logged=True,
                    error_code="DUPLICATE_TRANSACTION",
                )

        # Step 2: Thread-Safe Single-Writer Lock Acquisition
        with _SINGLE_WRITER_LOCK:
            logger.info("Acquired single-writer lock for trace=%s request=%s", trace_id, request_id)

            # Step 3: Immediate Pre-Commit Stock Re-Read & Re-Validation (Freshness Check)
            product_info = self.sheets.get_product_stock(product_name)
            if not product_info.get("found"):
                return TransactionResult(
                    success=False,
                    verified=False,
                    message=f"PRODUCT_NOT_FOUND: Product '{product_name}' not found at commit time.",
                    error_code="PRODUCT_NOT_FOUND",
                )

            curr_stock = product_info["current"]
            if curr_stock < quantity:
                logger.warning(
                    "Race condition caught: available stock (%d) < requested quantity (%d) for %s",
                    curr_stock, quantity, product_name
                )
                return TransactionResult(
                    success=False,
                    verified=False,
                    message=f"INSUFFICIENT_STOCK: Pre-commit stock check failed. Available: {curr_stock}, Requested: {quantity}.",
                    error_code="INSUFFICIENT_STOCK",
                    product_name=product_info["name"],
                    batch_id=clean_batch,
                )

            # Step 4: Generate Canonical Transaction ID
            timestamp_ms = int(time.time() * 1000)
            tx_hash = hashlib.sha256(f"{request_id}:{product_name}:{clean_batch}:{quantity}".encode()).hexdigest()[:8]
            transaction_id = f"TXN-{timestamp_ms}-{tx_hash.upper()}"

            # Step 5: Write Transaction to Data-Access Layer
            write_res = self.sheets.record_deduction_to_sheet(
                product_name=product_info["name"],
                batch_id=clean_batch,
                quantity=quantity,
                operator_notes=f"TxID: {transaction_id} | {operator_notes}".strip(),
            )

            # Step 6: Post-Write Verification
            # If Apps Script returned success=False, report failure immediately
            if not write_res.get("success", False):
                logger.error("Deduction write failed: %s", write_res.get("message"))
                return TransactionResult(
                    success=False,
                    transaction_id=transaction_id,
                    verified=False,
                    message=f"WRITE_FAILED: {write_res.get('message', 'Google Sheets write failed.')}",
                    error_code="WRITE_FAILED",
                )

            projected_remaining = max(0, curr_stock - quantity)

            # Step 7: Record Idempotency Result
            if idempotency_key:
                self.audit.register_idempotency(
                    idempotency_key=idempotency_key,
                    request_id=request_id,
                    user_id=user_id,
                    operation="deduction",
                    parameters_hash=tx_hash,
                    status="COMPLETED",
                    response={
                        "transaction_id": transaction_id,
                        "product_name": product_info["name"],
                        "batch_id": clean_batch,
                        "quantity_deducted": quantity,
                        "remaining_balance": projected_remaining,
                    },
                )

            # Step 6: Post-Write Verification
            verified = bool(write_res.get("synced", True))
            if hasattr(self.sheets, "fetch_deduction_history"):
                try:
                    history = self.sheets.fetch_deduction_history(limit=5, force_refresh=True)
                    if history is not None:
                        matching = [
                            h for h in history
                            if (h.get("productName") or h.get("product")) == product_info["name"]
                            and (h.get("batchId") or h.get("batch")) == clean_batch
                        ]
                        if not matching:
                            verified = False
                except Exception as e:
                    logger.warning("Post-write verification read error: %s", e)
                    verified = False

            status_str = "SUCCESS" if verified else "UNVERIFIED"
            msg = (
                f"Deduction committed successfully. Transaction ID: {transaction_id}"
                if verified
                else f"Deduction write completed but post-write verification is pending for Transaction ID: {transaction_id}"
            )

            return TransactionResult(
                success=True,
                transaction_id=transaction_id,
                verified=verified,
                message=msg,
                product_name=product_info["name"],
                batch_id=clean_batch,
                quantity_deducted=quantity,
                remaining_balance=projected_remaining,
                audit_logged=True,
                google_response=write_res,
                _status=status_str,
            )

    def get_transaction_status(self, transaction_id: str) -> Dict[str, Any]:
        """Fetch audit trail and status for a specific transaction ID."""
        records = self.audit.get_audit_trail(transaction_id=transaction_id)
        if not records:
            return {"found": False, "message": f"Transaction '{transaction_id}' not found."}
        return {"found": True, "record": records[0]}


# Convenience alias for tool registry
InventoryToolRegistry = InventoryTools
