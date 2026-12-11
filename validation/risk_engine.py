"""Configurable Risk Detection Engine for inventory operations."""

from __future__ import annotations

import logging
from typing import Any, Dict, Optional
from schemas.orchestration_schemas import RiskAssessment, RiskLevel, ValidationResult

logger = logging.getLogger("risk_engine")

# Configurable thresholds
LARGE_QUANTITY_ABS_THRESHOLD = 1000  # units
LARGE_QUANTITY_RATIO_THRESHOLD = 0.50  # 50% of available stock


class RiskEngine:
    """Evaluates inventory operations and classifies risk levels with actionable remedies."""

    def __init__(
        self,
        large_qty_threshold: int = LARGE_QUANTITY_ABS_THRESHOLD,
        ratio_threshold: float = LARGE_QUANTITY_RATIO_THRESHOLD,
    ):
        self.large_qty_threshold = large_qty_threshold
        self.ratio_threshold = ratio_threshold

    def evaluate_risk(
        self,
        validation: ValidationResult,
        quantity: Optional[int],
        product_name: Optional[str] = None,
        batch_id: Optional[str] = None,
    ) -> RiskAssessment:
        """Analyze validation output and transaction parameters to compute risk assessment."""
        # Case 1: Validation failed on hard security / mandatory rules -> CRITICAL / HIGH
        if not validation.is_valid:
            if validation.code == "PERMISSION_DENIED":
                return RiskAssessment(
                    level=RiskLevel.CRITICAL,
                    codes=["PERMISSION_DENIED", "RBAC_DENIED"],
                    explanation=validation.errors[0] if validation.errors else "Unauthorized operation",
                    required_action="Authorization denied. Operation blocked.",
                    confirmation_required=False,
                )
            if validation.code == "INSUFFICIENT_STOCK":
                return RiskAssessment(
                    level=RiskLevel.CRITICAL,
                    codes=["INSUFFICIENT_STOCK"],
                    explanation=validation.errors[0] if validation.errors else "Insufficient stock balance.",
                    required_action="Adjust deduction quantity or initiate emergency replenishment order.",
                    confirmation_required=False,
                )
            if validation.code == "MISSING_BATCH_ID":
                return RiskAssessment(
                    level=RiskLevel.CRITICAL,
                    codes=["MISSING_BATCH_ID"],
                    explanation="Batch ID is mandatory for pharmaceutical batch tracking compliance.",
                    required_action="Provide verified Batch ID to proceed.",
                    confirmation_required=False,
                )
            if validation.code == "PRODUCT_BATCH_MISMATCH":
                return RiskAssessment(
                    level=RiskLevel.HIGH,
                    codes=["PRODUCT_BATCH_MISMATCH"],
                    explanation=validation.errors[0] if validation.errors else "Product and Batch ID mismatch.",
                    required_action="Verify batch documentation against product formulation line.",
                    confirmation_required=False,
                )
            if validation.code == "DUPLICATE_TRANSACTION":
                return RiskAssessment(
                    level=RiskLevel.HIGH,
                    codes=["DUPLICATE_TRANSACTION"],
                    explanation="Transaction has already been executed.",
                    required_action="Do not re-commit. Check historical transaction log.",
                    confirmation_required=False,
                )

            # Generic validation failure
            return RiskAssessment(
                level=RiskLevel.HIGH,
                codes=[validation.code or "VALIDATION_FAILED"],
                explanation="; ".join(validation.errors),
                required_action="Correct validation errors and retry.",
                confirmation_required=False,
            )

        # Case 2: Validation passed, now evaluate operational risks & anomaly thresholds
        matched = validation.matched_product or {}
        curr_stock = validation.current_stock or 0
        qty = quantity or 0

        # Risk Rule A: Unusually large single deduction (> 1000 units or > 50% available stock)
        is_large_abs = qty >= self.large_qty_threshold
        is_large_ratio = curr_stock > 0 and (qty / curr_stock) >= self.ratio_threshold

        if is_large_abs or is_large_ratio:
            ratio_pct = int((qty / curr_stock) * 100) if curr_stock > 0 else 100
            return RiskAssessment(
                level=RiskLevel.HIGH,
                codes=["LARGE_QUANTITY_THRESHOLD"],
                explanation=(
                    f"Deduction of {qty} units represents {ratio_pct}% of total in-rack stock "
                    f"({curr_stock} units) for '{matched.get('name', product_name)}'."
                ),
                required_action="Explicit supervisor/operator pre-flight confirmation required before execution.",
                confirmation_required=True,
            )

        # Risk Rule B: Drawdown on SKU already in Shortage or Low Stock
        status = matched.get("status", "").lower()
        if "critical" in status or "low" in status:
            return RiskAssessment(
                level=RiskLevel.MEDIUM,
                codes=["DRAWDOWN_ON_LOW_STOCK"],
                explanation=f"Item is currently in '{matched.get('status')}' tier (Balance: {curr_stock} units).",
                required_action="Verify urgent necessity and review with inventory supervisor.",
                confirmation_required=True,
            )

        # Default: Low risk, standard operational deduction
        return RiskAssessment(
            level=RiskLevel.LOW,
            codes=["STANDARD_TRANSACTION"],
            explanation="Parameters verified within standard operational variance.",
            required_action="Proceed to standard pre-flight preview.",
            confirmation_required=False,
        )
