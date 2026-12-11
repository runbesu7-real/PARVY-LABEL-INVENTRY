"""Deterministic Inventory Validation Module independent of LLM inference."""

from __future__ import annotations

import logging
import re
from typing import Any, Dict, List, Optional
from schemas.orchestration_schemas import ExtractedEntities, ValidationResult
from sheets_bridge import GoogleSheetsBridge

logger = logging.getLogger("inventory_rules")

MAX_SINGLE_DEDUCTION_LIMIT = 50000
ALLOWED_UNITS = {"units", "bottles", "boxes", "vials", "nos", "pieces", "packs"}
AUTHORIZED_ROLES = {"admin", "pharmacist", "operator", "doctor", "supervisor"}


class InventoryRuleValidator:
    """Performs deterministic validation on inventory operations against Google Sheets ground truth."""

    def __init__(self, sheets_bridge: Optional[GoogleSheetsBridge] = None):
        self.sheets = sheets_bridge or GoogleSheetsBridge()

    def validate_deduction_request(
        self,
        entities: ExtractedEntities,
        user_role: str = "pharmacist",
        idempotency_record: Optional[Dict[str, Any]] = None,
    ) -> ValidationResult:
        """Validate deduction parameters against deterministic business rules."""
        errors: List[str] = []
        warnings: List[str] = []

        # 1. RBAC User Authorization Check
        if user_role.lower() not in AUTHORIZED_ROLES:
            return ValidationResult(
                is_valid=False,
                errors=[f"PERMISSION_DENIED: Role '{user_role}' is not authorized to execute inventory deductions."],
                code="PERMISSION_DENIED",
            )

        # 2. Idempotency / Duplicate Submission Check
        if idempotency_record and idempotency_record.get("status") == "COMPLETED":
            return ValidationResult(
                is_valid=False,
                errors=["DUPLICATE_TRANSACTION: This transaction has already been committed to the ledger."],
                code="DUPLICATE_TRANSACTION",
            )

        # 3. Mandatory Batch ID Check (No guessing allowed!)
        if not entities.batch_id or not entities.batch_id.strip():
            return ValidationResult(
                is_valid=False,
                errors=["MISSING_BATCH_ID: Batch ID is mandatory for batch-level inventory deductions."],
                code="MISSING_BATCH_ID",
            )

        clean_batch = entities.batch_id.strip().upper()
        if not re.match(r"^[A-Za-z0-9\-/\s]{2,40}$", clean_batch):
            return ValidationResult(
                is_valid=False,
                errors=[f"INVALID_BATCH_ID: Batch ID '{clean_batch}' contains illegal characters."],
                code="INVALID_BATCH_ID",
            )

        # 4. Mandatory Product Name Check
        if not entities.product_name or not entities.product_name.strip():
            return ValidationResult(
                is_valid=False,
                errors=["MISSING_PRODUCT_NAME: Product name is required for deduction."],
                code="MISSING_PRODUCT_NAME",
            )

        # 5. Product Existence Check against Live Google Sheet
        product_info = self.sheets.get_product_stock(entities.product_name)
        if not product_info.get("found"):
            return ValidationResult(
                is_valid=False,
                errors=[f"PRODUCT_NOT_FOUND: Product '{entities.product_name}' not recognized in 101 catalog."],
                code="PRODUCT_NOT_FOUND",
            )

        # 6. Product-to-Batch Prefix Compatibility Check
        matched_name = product_info["name"]
        prod_prefix = re.sub(r"[^a-zA-Z0-9]", "", matched_name.split("-")[0]).lower()
        # If batch ID starts with an SKU code (e.g. "Rx-1002" vs "FM - 250 mL")
        if "-" in clean_batch or "/" in clean_batch:
            sep = "-" if "-" in clean_batch else "/"
            batch_prefix = re.sub(r"[^a-zA-Z0-9]", "", clean_batch.split(sep)[0]).lower()
            known_prefixes = ["fm", "rx", "bs", "az", "hz", "cg", "pp", "bht", "im", "lq", "l15", "lt", "ld", "nb", "lv", "tm", "vs", "zd", "nd", "bh", "eq", "ll", "onl", "tz"]
            if batch_prefix in known_prefixes and prod_prefix in known_prefixes:
                if batch_prefix != prod_prefix:
                    return ValidationResult(
                        is_valid=False,
                        errors=[f"PRODUCT_BATCH_MISMATCH: Batch prefix '{clean_batch.split(sep)[0]}' does not belong to product '{matched_name}'."],
                        code="PRODUCT_BATCH_MISMATCH",
                        matched_product=product_info,
                    )

        # 7. Quantity Validity (Numeric, Positive, Configured Bounds)
        if entities.quantity is None:
            return ValidationResult(
                is_valid=False,
                errors=["MISSING_QUANTITY: Deduction quantity must be specified."],
                code="MISSING_QUANTITY",
                matched_product=product_info,
            )

        try:
            qty = int(entities.quantity)
        except (ValueError, TypeError):
            return ValidationResult(
                is_valid=False,
                errors=["INVALID_QUANTITY: Quantity must be a valid integer."],
                code="INVALID_QUANTITY",
                matched_product=product_info,
            )

        if qty <= 0:
            return ValidationResult(
                is_valid=False,
                errors=[f"INVALID_QUANTITY: Quantity must be greater than zero (received {qty})."],
                code="INVALID_QUANTITY",
                matched_product=product_info,
            )

        if qty > MAX_SINGLE_DEDUCTION_LIMIT:
            return ValidationResult(
                is_valid=False,
                errors=[f"EXCESSIVE_QUANTITY: Quantity {qty} exceeds maximum single transaction limit ({MAX_SINGLE_DEDUCTION_LIMIT})."],
                code="EXCESSIVE_QUANTITY",
                matched_product=product_info,
            )

        # 8. Unit Compatibility Check
        clean_unit = (entities.unit or "units").strip().lower()
        if clean_unit not in ALLOWED_UNITS:
            warnings.append(f"Unit '{clean_unit}' normalized to standard packaging units.")

        # 9. Stock Sufficiency Check
        curr_stock = product_info["current"]
        if curr_stock < qty:
            return ValidationResult(
                is_valid=False,
                errors=[f"INSUFFICIENT_STOCK: Requested {qty} units, but only {curr_stock} units are currently in rack for '{matched_name}'."],
                code="INSUFFICIENT_STOCK",
                current_stock=curr_stock,
                projected_remaining=curr_stock,
                matched_product=product_info,
            )

        projected = curr_stock - qty

        # 10. Low Stock Warning
        if projected < 500:
            warnings.append(f"Projected balance ({projected} units) falls below safety buffer (500 units).")

        return ValidationResult(
            is_valid=True,
            errors=[],
            warnings=warnings,
            current_stock=curr_stock,
            projected_remaining=projected,
            matched_product=product_info,
            code="VALIDATION_PASSED",
        )
