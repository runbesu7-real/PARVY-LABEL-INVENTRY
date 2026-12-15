"""Pydantic schemas for OCR extraction, validation, deduction preview, and dashboard API."""

from __future__ import annotations

from typing import Any, Dict, List, Literal, Optional
from pydantic import BaseModel, Field


# ------------------------------------------------------------------
# Structured Gemini Vision OCR Schema
# ------------------------------------------------------------------


class OCRExtractedEntry(BaseModel):
    seq_order: int = Field(description="1-based row sequence strictly in the order written on the slip.")
    batch_number: str = Field(description="Batch number or lot code as written on the slip (empty string if unreadable).")
    product_name: str = Field(description="Product name or SKU as written on the slip (empty string if unreadable).")
    quantity_raw: str = Field(description="Exact raw quantity text seen on the slip (e.g. '500', '500?', 'blurred').")
    quantity: Optional[int] = Field(default=None, description="Parsed positive integer quantity if clear, else null.")
    quantity_unclear: bool = Field(
        default=False,
        description="True if quantity handwriting/print is ambiguous, smudged, crossed out, or uncertain.",
    )
    confidence: Literal["high", "medium", "low"] = Field(
        default="high",
        description="Overall confidence in reading this row accurately.",
    )
    notes: str = Field(default="", description="Short note explaining any ambiguity or handwriting issue.")


class OCRSlipPayload(BaseModel):
    slip_reference: Optional[str] = Field(
        default=None,
        description="Printed or written slip/challan number on the paper slip, if visible.",
    )
    entries: List[OCRExtractedEntry] = Field(
        default_factory=list,
        description="All deduction lines strictly in top-to-bottom order as written.",
    )
    warnings: List[str] = Field(
        default_factory=list,
        description="General warnings such as torn corner, low lighting, or smudged numbers.",
    )


# ------------------------------------------------------------------
# API Request & Response Models
# ------------------------------------------------------------------


class StockCandidate(BaseModel):
    batch_id: str
    product_name: str
    available_labels: int


class SlipEntryView(BaseModel):
    entry_id: str
    seq_order: int
    raw_batch: str
    raw_product: str
    raw_quantity: str
    requested_qty: Optional[int] = None
    quantity_unclear: bool = False
    matched_batch: Optional[str] = None
    matched_product: Optional[str] = None
    available_before: Optional[int] = None
    remaining_after: Optional[int] = None
    validation_status: Literal[
        "VALID",
        "UNMATCHED",
        "NEEDS_VERIFICATION",
        "INSUFFICIENT_STOCK",
        "DUPLICATE_IN_SHEET",
    ]
    validation_message: str
    execution_status: str = "PENDING"
    sync_error: Optional[str] = None
    candidates: List[StockCandidate] = Field(default_factory=list)


class SlipSummaryView(BaseModel):
    slip_id: str
    slip_reference: Optional[str] = None
    source_filename: Optional[str] = None
    status: str
    total_entries: int
    total_labels: int
    processed_entries: int
    failed_entries: int
    needs_verification_count: int = 0
    unmatched_count: int = 0
    insufficient_count: int = 0
    ready_to_confirm: bool = False
    messages: List[str] = Field(default_factory=list)
    entries: List[SlipEntryView] = Field(default_factory=list)
    created_at: Optional[str] = None
    confirmed_at: Optional[str] = None
    synced_at: Optional[str] = None


class EntryCorrection(BaseModel):
    entry_id: str
    batch_number: Optional[str] = None
    product_name: Optional[str] = None
    quantity: Optional[int] = None
    verified: bool = False


class ValidateSlipRequest(BaseModel):
    entries: List[EntryCorrection] = Field(default_factory=list)


class ConfirmSlipRequest(BaseModel):
    entries: Optional[List[EntryCorrection]] = None


class SyncResultView(BaseModel):
    connected: bool
    configured: bool
    synced: bool
    changed: bool = False
    total_rows: int = 0
    manual_changes_detected: int = 0
    reconciled_count: int = 0
    last_sync_time: Optional[str] = None
    message: str
    details: List[str] = Field(default_factory=list)


class ConfirmResponseView(BaseModel):
    success: bool
    slip_id: str
    status: str
    processed_entries: int
    failed_entries: int
    pending_sync_entries: int
    messages: List[str]
    slip: SlipSummaryView


class DashboardSummaryView(BaseModel):
    sheets_configured: bool
    sheets_connected: bool
    ocr_configured: bool
    last_sync_time: Optional[str] = None
    pending_sync_count: int = 0
    total_stock_rows: int = 0
    total_available_labels: int = 0
    extracted_entries: int = 0
    total_labels_to_deduct: int = 0
    processed_entries: int = 0
    failed_entries: int = 0
    active_slip: Optional[SlipSummaryView] = None
    recent_slips: List[Dict[str, Any]] = Field(default_factory=list)
    recent_history: List[Dict[str, Any]] = Field(default_factory=list)


# ------------------------------------------------------------------
# Cognitive Agent & Metacognitive Self-Verification Models
# ------------------------------------------------------------------


class VerificationVerdict(BaseModel):
    is_correct: bool = Field(
        description="True only if every number, batch ID, product name, and logical conclusion matches the live DuckDB evidence."
    )
    confidence: float = Field(
        default=1.0,
        description="Confidence score between 0.0 and 1.0 based on the strength of retrieved SQL evidence.",
    )
    issues: List[str] = Field(
        default_factory=list,
        description="Concrete factual, arithmetic, or grounding discrepancies found in the draft answer.",
    )
    corrected_answer: Optional[str] = Field(
        default=None,
        description="If is_correct is false, a concise natural corrected answer grounded strictly in the tool evidence.",
    )


class AgentChatRequest(BaseModel):
    session_id: str = Field(default="default")
    message: str


class AgentChatResponse(BaseModel):
    session_id: str
    answer: str
    verified: bool
    self_corrected: bool = False
    confidence: float = 1.0
    issues_caught: List[str] = Field(default_factory=list)
    tools_used: List[str] = Field(default_factory=list)
    sql_queries: List[str] = Field(default_factory=list)
    memories_learned: List[str] = Field(default_factory=list)
    created_at: Optional[str] = None
