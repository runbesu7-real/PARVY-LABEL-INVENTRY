"""Orchestration schemas, enums, and typed data transfer objects."""

from __future__ import annotations

import enum
from dataclasses import dataclass, field
from datetime import datetime, timezone
from typing import Any, Dict, List, Optional


class IntentType(str, enum.Enum):
    GENERAL_QUESTION = "GENERAL_QUESTION"
    INVENTORY_LOOKUP = "INVENTORY_LOOKUP"
    INVENTORY_ANALYSIS = "INVENTORY_ANALYSIS"
    PROPOSED_DEDUCTION = "PROPOSED_DEDUCTION"
    INVENTORY_UPDATE = "INVENTORY_UPDATE"
    CONVERSATION_MEMORY = "CONVERSATION_MEMORY"
    UNSUPPORTED_OR_AMBIGUOUS = "UNSUPPORTED_OR_AMBIGUOUS"


class RiskLevel(str, enum.Enum):
    LOW = "LOW"
    MEDIUM = "MEDIUM"
    HIGH = "HIGH"
    CRITICAL = "CRITICAL"


class DecisionOutcome(str, enum.Enum):
    ALLOW = "ALLOW"
    NEEDS_CLARIFICATION = "NEEDS_CLARIFICATION"
    NEEDS_CONFIRMATION = "NEEDS_CONFIRMATION"
    BLOCK = "BLOCK"


@dataclass
class IntakeRequest:
    message: str
    user_id: str = "default_user"
    session_id: str = "default_session"
    conversation_id: str = "default_session"
    trace_id: str = ""
    request_id: str = ""
    idempotency_key: Optional[str] = None
    user_role: str = "pharmacist"
    confirmation_token: Optional[str] = None
    context_batch_id: Optional[str] = None
    context_sku_family: Optional[str] = None
    context_product_name: Optional[str] = None
    context_quantity: Optional[int] = None
    context_multi_items: Optional[List[Dict[str, Any]]] = None
    timestamp: datetime = field(default_factory=lambda: datetime.now(timezone.utc))

    def __post_init__(self):
        import time
        now_ms = int(time.time() * 1000)
        if not self.trace_id:
            self.trace_id = f"trc_{now_ms}"
        if not self.request_id:
            self.request_id = f"req_{now_ms}"
        if self.session_id and not self.conversation_id:
            self.conversation_id = self.session_id

    def validate(self) -> Optional[str]:
        """Validate input boundaries and return error message if invalid."""
        if not self.message or not self.message.strip():
            return "Message payload cannot be empty."
        if len(self.message) > 4000:
            return f"Message length exceeds 4000 character limit (got {len(self.message)})."
        if not self.user_id or not self.user_id.strip():
            return "user_id is required."
        return None


@dataclass
class ExtractedEntities:
    operation_type: Optional[str] = None
    product_name: Optional[str] = None
    batch_id: Optional[str] = None
    quantity: Optional[int] = None
    unit: str = "units"
    is_confirmation: bool = False
    confirmation_token: Optional[str] = None
    notes: Optional[str] = None
    missing_fields: List[str] = field(default_factory=list)
    raw_entities: Dict[str, Any] = field(default_factory=dict)


@dataclass
class ValidationResult:
    is_valid: bool
    errors: List[str] = field(default_factory=list)
    warnings: List[str] = field(default_factory=list)
    current_stock: Optional[int] = None
    projected_remaining: Optional[int] = None
    matched_product: Optional[Dict[str, Any]] = None
    code: Optional[str] = None


@dataclass
class RiskAssessment:
    level: RiskLevel = RiskLevel.LOW
    codes: List[str] = field(default_factory=list)
    explanation: str = ""
    required_action: str = ""
    confirmation_required: bool = False


@dataclass
class ConfirmationToken:
    token: str
    user_id: str
    request_id: str
    product_name: str
    batch_id: str
    quantity: int
    expires_at: float
    used: bool = False
    parameters_hash: str = ""
    multi_items: Optional[List[Dict[str, Any]]] = None


@dataclass
class TransactionResult:
    success: bool
    transaction_id: Optional[str] = None
    verified: bool = False
    message: str = ""
    product_name: Optional[str] = None
    batch_id: Optional[str] = None
    quantity_deducted: Optional[int] = None
    remaining_balance: Optional[int] = None
    audit_logged: bool = False
    error_code: Optional[str] = None
    google_response: Optional[Dict[str, Any]] = None
    _status: Optional[str] = None

    @property
    def status(self) -> str:
        if self._status:
            return self._status
        if not self.success:
            return "FAILED"
        if not self.verified:
            return "UNVERIFIED"
        return "SUCCESS"

    @status.setter
    def status(self, val: str) -> None:
        self._status = val


@dataclass
class PipelineResult:
    trace_id: str
    request_id: str
    intent: IntentType
    outcome: DecisionOutcome
    response_text: str
    entities: ExtractedEntities
    validation: Optional[ValidationResult] = None
    risk: Optional[RiskAssessment] = None
    transaction: Optional[TransactionResult] = None
    confirmation_token: Optional[str] = None
    sources: List[Dict[str, Any]] = field(default_factory=list)

    @property
    def assistant_reply(self) -> str:
        return self.response_text

    @property
    def risk_level(self) -> RiskLevel:
        return self.risk.level if self.risk else RiskLevel.LOW
