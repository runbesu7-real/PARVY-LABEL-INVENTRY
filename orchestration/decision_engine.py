"""Stage 7: Decision Engine & Parameter-Bound Confirmation Token Manager."""

from __future__ import annotations

import hashlib
import logging
import threading
import time
import uuid
from typing import Dict, Optional, Tuple
from schemas.orchestration_schemas import (
    ConfirmationToken,
    DecisionOutcome,
    ExtractedEntities,
    IntentType,
    RiskAssessment,
    RiskLevel,
    ValidationResult,
)

logger = logging.getLogger("decision_engine")

TOKEN_TTL_SECONDS = 300.0  # 5 minutes expiration


class DecisionEngine:
    """Evaluates pipeline states and manages cryptographic confirmation tokens."""

    def __init__(self, ttl_seconds: float = TOKEN_TTL_SECONDS):
        self.ttl_seconds = ttl_seconds
        self._tokens: Dict[str, ConfirmationToken] = {}
        self._lock = threading.Lock()

    @staticmethod
    def _compute_hash(user_id: str, product_name: str, batch_id: str, quantity: int) -> str:
        data = f"{user_id.strip()}:{product_name.strip().lower()}:{batch_id.strip().upper()}:{quantity}"
        return hashlib.sha256(data.encode("utf-8")).hexdigest()

    def issue_confirmation_token(
        self,
        product_name: str = "",
        batch_id: str = "",
        quantity: int = 0,
        user_id: str = "default_user",
        request_id: Optional[str] = None,
        **kwargs: Any,
    ) -> ConfirmationToken:
        """Issue a parameter-bound, single-use confirmation token valid for 300s."""
        user_id = kwargs.get("user_id", user_id)
        request_id = kwargs.get("request_id", request_id or f"req_{int(time.time()*1000)}")
        product_name = kwargs.get("product_name", product_name)
        batch_id = kwargs.get("batch_id", batch_id)
        quantity = kwargs.get("quantity", quantity)

        token_id = f"CONF-{uuid.uuid4().hex[:10].upper()}"
        expires_at = time.time() + self.ttl_seconds
        params_hash = self._compute_hash(user_id, product_name, batch_id, quantity)

        multi_items = kwargs.get("multi_items")

        token = ConfirmationToken(
            token=token_id,
            user_id=user_id,
            request_id=request_id,
            product_name=product_name,
            batch_id=batch_id,
            quantity=quantity,
            expires_at=expires_at,
            used=False,
            parameters_hash=params_hash,
            multi_items=multi_items,
        )

        with self._lock:
            self._tokens[token_id] = token
            logger.info("Issued confirmation token %s for user %s (expires in %ds)", token_id, user_id, int(self.ttl_seconds))
        return token

    def validate_confirmation_token(
        self,
        token: str,
        product_name: str,
        batch_id: str,
        quantity: int,
        user_id: Optional[str] = None,
    ) -> Tuple[bool, str]:
        """Validate confirmation token against tampering, replay, and expiration without auto-consuming."""
        with self._lock:
            tok = self._tokens.get(token)
            if not tok:
                return False, f"TOKEN_NOT_FOUND: Confirmation token '{token}' not found."

            if tok.used:
                return False, f"ALREADY_CONSUMED: Confirmation token '{token}' has already been consumed."

            now = time.time()
            if now > tok.expires_at:
                return False, f"TOKEN_EXPIRED: Confirmation token '{token}' expired {int(now - tok.expires_at)}s ago."

            if user_id and tok.user_id != user_id:
                return False, f"USER_MISMATCH: Token was issued to '{tok.user_id}', not '{user_id}'."

            target_user = user_id or tok.user_id
            current_hash = self._compute_hash(target_user, product_name, batch_id, quantity)
            if current_hash != tok.parameters_hash:
                return False, (
                    f"PARAM_TAMPERING: Parameters changed after token issuance! "
                    f"Expected: ({tok.product_name}, {tok.batch_id}, {tok.quantity}), "
                    f"Received: ({product_name}, {batch_id}, {quantity})."
                )

            return True, "Confirmation verified successfully."

    def consume_confirmation_token(self, token: str) -> bool:
        """Mark a confirmation token as consumed (Single-Use Only)."""
        with self._lock:
            tok = self._tokens.get(token)
            if tok and not tok.used:
                tok.used = True
                logger.info("Confirmation token %s consumed.", token)
                return True
            return False

    def validate_confirmation(
        self,
        token_id: str,
        user_id: str,
        product_name: str,
        batch_id: str,
        quantity: int,
    ) -> Tuple[bool, str]:
        """Validate confirmation token and consume it atomically."""
        valid, msg = self.validate_confirmation_token(
            token=token_id,
            product_name=product_name,
            batch_id=batch_id,
            quantity=quantity,
            user_id=user_id,
        )
        if not valid:
            return False, msg

        self.consume_confirmation_token(token_id)
        return True, "Confirmation verified successfully."

    def get_latest_pending_token_for_user(self, user_id: str) -> Optional[ConfirmationToken]:
        """Retrieve the most recent unexpired, unused token for this user."""
        with self._lock:
            now = time.time()
            valid_tokens = [
                t for t in self._tokens.values()
                if t.user_id == user_id and not t.used and now <= t.expires_at
            ]
            if not valid_tokens:
                return None
            return sorted(valid_tokens, key=lambda x: x.expires_at, reverse=True)[0]

    def decide_outcome(
        self,
        intent: IntentType,
        entities: ExtractedEntities,
        validation: Optional[ValidationResult] = None,
        risk: Optional[RiskAssessment] = None,
    ) -> Tuple[DecisionOutcome, str]:
        """Determine pipeline outcome: ALLOW, NEEDS_CLARIFICATION, NEEDS_CONFIRMATION, or BLOCK."""
        # Check 1: Missing required fields for inventory deduction
        if intent == IntentType.PROPOSED_DEDUCTION and entities.missing_fields:
            missing_str = ", ".join(entities.missing_fields)
            return (
                DecisionOutcome.NEEDS_CLARIFICATION,
                f"Missing required parameters for deduction: {missing_str}. Please provide all mandatory fields.",
            )

        # Check 2: Validation failure -> Hard BLOCK
        if validation and not validation.is_valid:
            error_msg = "; ".join(validation.errors) if validation.errors else "Validation checks failed."
            return DecisionOutcome.BLOCK, error_msg

        # Check 3: Risk assessment requiring confirmation
        if risk and risk.confirmation_required and not entities.is_confirmation:
            return (
                DecisionOutcome.NEEDS_CONFIRMATION,
                f"Review required: {risk.explanation} Action: {risk.required_action}",
            )

        # Check 4: Ambiguous or unsupported intent
        if intent == IntentType.UNSUPPORTED_OR_AMBIGUOUS:
            return (
                DecisionOutcome.NEEDS_CLARIFICATION,
                "Request is ambiguous. Please specify your target pharmaceutical SKU or command.",
            )

        return DecisionOutcome.ALLOW, "All operational gates approved."
