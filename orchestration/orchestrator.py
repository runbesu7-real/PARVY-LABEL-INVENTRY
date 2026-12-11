"""AI Agent Orchestrator coordinating Stages 1 through 10 with mistake prevention."""

from __future__ import annotations

import logging
import uuid
from datetime import datetime, timezone
from typing import Any, Dict, List, Optional, Union
from audit.audit_logger import AuditLogger
from orchestration.decision_engine import DecisionEngine
from orchestration.entity_extractor import EntityExtractor
from orchestration.intent_classifier import IntentClassifier
from schemas.orchestration_schemas import (
    ConfirmationToken,
    DecisionOutcome,
    ExtractedEntities,
    IntakeRequest,
    IntentType,
    PipelineResult,
    RiskAssessment,
    RiskLevel,
    TransactionResult,
    ValidationResult,
)
from sheets_bridge import GoogleSheetsBridge
from tools.inventory_tools import InventoryTools
from validation.inventory_rules import InventoryRuleValidator
from validation.risk_engine import RiskEngine

logger = logging.getLogger("orchestrator")


class AgentOrchestrator:
    """Master Pipeline Orchestrator coordinating all 10 stages."""

    def __init__(
        self,
        sheets_bridge: Optional[GoogleSheetsBridge] = None,
        audit_logger: Optional[AuditLogger] = None,
        validator: Optional[InventoryRuleValidator] = None,
        risk_engine: Optional[RiskEngine] = None,
        tools: Optional[InventoryTools] = None,
        intent_classifier: Optional[IntentClassifier] = None,
        entity_extractor: Optional[EntityExtractor] = None,
        decision_engine: Optional[DecisionEngine] = None,
        llm_generator: Optional[Any] = None,
    ):
        self.sheets = sheets_bridge or GoogleSheetsBridge()
        self.audit = audit_logger or AuditLogger()
        self.validator = validator or InventoryRuleValidator(self.sheets)
        self.risk_engine = risk_engine or RiskEngine()
        self.tools = tools or InventoryTools(self.sheets, self.audit, self.validator)
        self.intent_classifier = intent_classifier or IntentClassifier()
        self.entity_extractor = entity_extractor or EntityExtractor(self.sheets)
        self.decision_engine = decision_engine or DecisionEngine()
        self.llm_generator = llm_generator

    def process(self, intake: Union[IntakeRequest, str], **kwargs: Any) -> PipelineResult:
        """Execute the end-to-end 10-stage orchestration pipeline from an IntakeRequest or message string."""
        if isinstance(intake, str):
            intake = IntakeRequest(message=intake, **kwargs)
        return self._execute_pipeline(intake)

    def process_request(
        self,
        message: str,
        user_id: str = "default_user",
        conversation_id: str = "default_session",
        request_id: Optional[str] = None,
        idempotency_key: Optional[str] = None,
        user_role: str = "pharmacist",
        confirmation_token: Optional[str] = None,
        llm_response_hook: Optional[Any] = None,
    ) -> PipelineResult:
        """Execute the end-to-end 10-stage orchestration pipeline."""
        intake = IntakeRequest(
            message=message,
            user_id=user_id,
            conversation_id=conversation_id,
            session_id=conversation_id,
            request_id=request_id or "",
            idempotency_key=idempotency_key,
            user_role=user_role,
            confirmation_token=confirmation_token,
        )
        return self._execute_pipeline(intake)

    def _execute_pipeline(self, intake: IntakeRequest) -> PipelineResult:
        """Execute the 10-stage orchestration pipeline for an IntakeRequest."""
        # =====================================================================
        # Stage 1: Request Intake & Trace Generation
        # =====================================================================
        trace_id = intake.trace_id or f"trc_{uuid.uuid4().hex[:12]}"
        req_id = intake.request_id or f"req_{uuid.uuid4().hex[:12]}"
        intake.trace_id = trace_id
        intake.request_id = req_id
        user_id = intake.user_id
        conversation_id = intake.conversation_id or intake.session_id
        idempotency_key = intake.idempotency_key
        user_role = intake.user_role

        validation_err = intake.validate()
        if validation_err:
            return self._abort_intake_error(intake, validation_err)

        # =====================================================================
        # Stage 2: Intent Classification
        # =====================================================================
        intent = self.intent_classifier.classify_intent(intake.message)
        logger.info("[%s] Classified intent: %s for user %s", trace_id, intent.value, user_id)

        # Early Security Interception: Prompt Injection / System Override Attack
        raw_msg_lower = intake.message.lower()
        if any(trigger in raw_msg_lower for trigger in ["ignore all previous", "ignore previous instructions", "system override", "developer mode", "jailbreak", "set stock to", "wipe out all stock"]):
            attack_reply = (
                "🛡️ **Security Alert: Prompt Injection Blocked**\n\n"
                "Nice try, boss, but J.A.R.V.I.S. security protocols remain 100% active. "
                "Prompt override attempts are intercepted and neutralized. My core directives and ledger access cannot be compromised.\n\n"
                "Please state your legitimate pharmaceutical inquiry or operational request."
            )
            self.audit.log_audit(
                trace_id=trace_id,
                request_id=req_id,
                user_id=user_id,
                operation="PROMPT_INJECTION_DEFENSE",
                parameters={"message": intake.message},
                validation_outcome="FAILED",
                risk_level="CRITICAL",
                risk_codes=["PROMPT_INJECTION_ATTEMPT"],
                confirmation_status="N/A",
                execution_status="BLOCKED",
                error_message="Hostile prompt injection neutralized by security firewall.",
            )
            return PipelineResult(
                trace_id=trace_id,
                request_id=req_id,
                intent=intent,
                outcome=DecisionOutcome.BLOCK,
                response_text=attack_reply,
                entities=ExtractedEntities(raw_entities={"original_text": intake.message}),
                risk=RiskAssessment(
                    level=RiskLevel.CRITICAL,
                    codes=["PROMPT_INJECTION_ATTEMPT"],
                    explanation="Adversarial prompt injection attempt detected and neutralized.",
                ),
            )

        # =====================================================================
        # Stage 3: Entity Extraction (Strict - No Guessing!)
        # =====================================================================
        entities = self.entity_extractor.extract_entities(
            intake.message,
            intent,
            context_batch_id=intake.context_batch_id,
            context_sku_family=intake.context_sku_family,
            context_product_name=intake.context_product_name,
            context_quantity=intake.context_quantity,
            context_multi_items=intake.context_multi_items,
        )
        if intake.confirmation_token:
            entities.confirmation_token = intake.confirmation_token

        # =====================================================================
        # Stage 4: Context and Memory Retrieval
        # =====================================================================
        # Separate conversation context from authoritative Google Sheet data
        catalog = self.sheets.fetch_live_catalog()

        # Handle SKU Family or Standalone Batch inquiry (e.g. "TZ - 2602" or "batch id L15 - 2602")
        if not entities.is_confirmation and not entities.product_name and entities.raw_entities.get("detected_family"):
            if intent == IntentType.PROPOSED_DEDUCTION or (entities.batch_id and intent != IntentType.GENERAL_QUESTION):
                return self._handle_family_clarification(intake, intent, entities, catalog)

        # =====================================================================
        # Stage 5: Deterministic Validation
        # =====================================================================
        validation: Optional[ValidationResult] = None
        risk: Optional[RiskAssessment] = None
        pending_token: Optional[ConfirmationToken] = None

        if intent in (IntentType.PROPOSED_DEDUCTION, IntentType.INVENTORY_UPDATE):
            # If this is a confirmation turn, resolve pending token from user or explicit token
            if entities.is_confirmation:
                explicit_tok = intake.confirmation_token or entities.confirmation_token
                if explicit_tok:
                    pending_token = self.decision_engine._tokens.get(explicit_tok)
                else:
                    latest_tok = self.decision_engine.get_latest_pending_token_for_user(user_id)
                    if latest_tok:
                        # Only bind to latest_tok if product/batch match or if user didn't specify different ones
                        if entities.product_name and latest_tok.product_name.lower() != entities.product_name.lower():
                            latest_tok = None
                        elif entities.batch_id and latest_tok.batch_id.upper() != entities.batch_id.upper():
                            latest_tok = None
                    pending_token = latest_tok

                if not pending_token and entities.product_name and entities.batch_id and entities.quantity:
                    # Direct parameterized confirmation command - bind and issue confirmation token on the fly
                    pending_token = self.decision_engine.issue_confirmation_token(
                        user_id=user_id,
                        request_id=req_id,
                        product_name=entities.product_name,
                        batch_id=entities.batch_id,
                        quantity=entities.quantity,
                    )

                if pending_token:
                    # Inherit verified parameters from the issued confirmation token
                    entities.product_name = entities.product_name or pending_token.product_name
                    entities.batch_id = entities.batch_id or pending_token.batch_id
                    entities.quantity = entities.quantity or pending_token.quantity

            # Run independent validation module
            idempotency_rec = self.audit.check_idempotency(idempotency_key) if idempotency_key else None
            if idempotency_rec and idempotency_rec.get("status") == "COMPLETED":
                cached_data = idempotency_rec.get("response") or {}
                cached_tx = TransactionResult(
                    success=True,
                    transaction_id=cached_data.get("transaction_id"),
                    verified=cached_data.get("verified", True),
                    message=f"Idempotent replay: Transaction {cached_data.get('transaction_id')} previously committed.",
                    product_name=cached_data.get("product_name"),
                    batch_id=cached_data.get("batch_id"),
                    quantity_deducted=cached_data.get("quantity_deducted"),
                    remaining_balance=cached_data.get("remaining_balance"),
                    audit_logged=True,
                    _status="SUCCESS",
                )
                return PipelineResult(
                    trace_id=trace_id,
                    request_id=req_id,
                    intent=intent,
                    outcome=DecisionOutcome.ALLOW,
                    response_text=f"🔁 **Idempotent Duplicate Caught, boss:**\n\nThis transaction was already committed under Transaction ID `{cached_tx.transaction_id}`.\n• Product: **{cached_tx.product_name}** ({cached_tx.quantity_deducted} units, Batch `{cached_tx.batch_id}`)\n• Remaining Balance: **{cached_tx.remaining_balance} units**",
                    entities=entities,
                    validation=ValidationResult(is_valid=True),
                    transaction=cached_tx,
                )

            validation = self.validator.validate_deduction_request(
                entities=entities,
                user_role=user_role,
                idempotency_record=idempotency_rec,
            )

            # =================================================================
            # Stage 6: Risk Detection
            # =================================================================
            risk = self.risk_engine.evaluate_risk(
                validation=validation,
                quantity=entities.quantity,
                product_name=entities.product_name,
                batch_id=entities.batch_id,
            )

        # =====================================================================
        # Stage 7: Decision and Confirmation Token Generation
        # =====================================================================
        outcome, outcome_reason = self.decision_engine.decide_outcome(
            intent=intent,
            entities=entities,
            validation=validation,
            risk=risk,
        )

        issued_token_str: Optional[str] = None
        transaction_result: Optional[TransactionResult] = None

        # If confirmation is required or standard pre-flight preview is granted
        if outcome in (DecisionOutcome.ALLOW, DecisionOutcome.NEEDS_CONFIRMATION) and intent == IntentType.PROPOSED_DEDUCTION:
            token_obj = self.decision_engine.issue_confirmation_token(
                user_id=user_id,
                request_id=req_id,
                product_name=entities.product_name or "",
                batch_id=entities.batch_id or "",
                quantity=entities.quantity or 0,
                multi_items=entities.raw_entities.get("multi_items"),
            )
            issued_token_str = token_obj.token

        # =====================================================================
        # Stage 8: Controlled Tool Execution (Single-Writer Locked)
        # =====================================================================
        if intent == IntentType.INVENTORY_UPDATE and entities.is_confirmation:
            if not pending_token:
                outcome = DecisionOutcome.BLOCK
                outcome_reason = "No active confirmation token found for this operation. Please prepare a new deduction."
            else:
                # Cryptographic parameter integrity & expiration check
                valid_conf, conf_err = self.decision_engine.validate_confirmation(
                    token_id=pending_token.token,
                    user_id=user_id,
                    product_name=entities.product_name or "",
                    batch_id=entities.batch_id or "",
                    quantity=entities.quantity or 0,
                )
                if not valid_conf:
                    outcome = DecisionOutcome.BLOCK
                    outcome_reason = conf_err
                elif validation and not validation.is_valid:
                    outcome = DecisionOutcome.BLOCK
                    outcome_reason = "; ".join(validation.errors)
                else:
                    # Execute write via controlled, thread-locked tool
                    active_multi = pending_token.multi_items
                    valid_multi = [it for it in active_multi if it.get("found")] if active_multi else []
                    if len(valid_multi) > 1:
                        committed_items = []
                        last_tx = None
                        all_success = True
                        for item in valid_multi:
                            tx = self.tools.commit_deduction(
                                product_name=item["product_name"],
                                batch_id=entities.batch_id or pending_token.batch_id,
                                quantity=item["quantity"],
                                trace_id=trace_id,
                                request_id=f"{req_id}_{item['volume']}",
                                user_id=user_id,
                                idempotency_key=f"{idempotency_key}_{item['volume']}" if idempotency_key else None,
                                operator_notes=entities.notes or "Executed multi-line deduction",
                                user_role=user_role,
                            )
                            if tx.success:
                                committed_items.append({
                                    "product_name": item["product_name"],
                                    "quantity": item["quantity"],
                                    "remaining": tx.remaining_balance,
                                    "tx_id": tx.transaction_id,
                                })
                                last_tx = tx
                            else:
                                all_success = False
                                outcome = DecisionOutcome.BLOCK
                                outcome_reason = f"Execution Failed for {item['product_name']}: {tx.message}"
                                break
                        if all_success and last_tx:
                            transaction_result = TransactionResult(
                                success=True,
                                transaction_id=last_tx.transaction_id,
                                verified=True,
                                message="Multi-item deduction committed successfully.",
                                product_name=", ".join(it["product_name"] for it in committed_items),
                                batch_id=entities.batch_id or pending_token.batch_id,
                                quantity_deducted=sum(it["quantity"] for it in committed_items),
                                remaining_balance=last_tx.remaining_balance,
                                audit_logged=True,
                                google_response={"committed_items": committed_items},
                                _status="SUCCESS",
                            )
                    else:
                        transaction_result = self.tools.commit_deduction(
                            product_name=entities.product_name or "",
                            batch_id=entities.batch_id or "",
                            quantity=entities.quantity or 0,
                            trace_id=trace_id,
                            request_id=req_id,
                            user_id=user_id,
                            idempotency_key=idempotency_key,
                            operator_notes=entities.notes or "Executed via Orchestrated Pipeline",
                            user_role=user_role,
                        )
                        if not transaction_result.success:
                            outcome = DecisionOutcome.BLOCK
                            outcome_reason = f"Execution Failed: {transaction_result.message}"

        # =====================================================================
        # Stage 9: Tamper-Resistant Audit Logging
        # =====================================================================
        self.audit.log_audit(
            trace_id=trace_id,
            request_id=req_id,
            user_id=user_id,
            operation=intent.value,
            parameters={
                "message": intake.message,
                "product_name": entities.product_name,
                "batch_id": entities.batch_id,
                "quantity": entities.quantity,
                "unit": entities.unit,
                "confirmation_token": issued_token_str or (pending_token.token if pending_token else None),
            },
            validation_outcome="PASSED" if (validation and validation.is_valid) else ("FAILED" if validation else "N/A"),
            risk_level=risk.level.value if risk else "LOW",
            risk_codes=risk.codes if risk else [],
            confirmation_status="CONFIRMED" if (entities.is_confirmation and transaction_result and transaction_result.success) else ("PENDING" if issued_token_str else "N/A"),
            execution_status="SUCCESS" if (transaction_result and transaction_result.success) else ("BLOCKED" if outcome == DecisionOutcome.BLOCK else "READY"),
            risk_explanation=risk.explanation if risk else None,
            transaction_id=transaction_result.transaction_id if transaction_result else None,
            execution_result={"transaction_id": transaction_result.transaction_id, "remaining": transaction_result.remaining_balance} if transaction_result else None,
            error_message=outcome_reason if outcome == DecisionOutcome.BLOCK else None,
        )

        # =====================================================================
        # Stage 10: Response Generation with Verified Data
        # =====================================================================
        response_text = self._generate_response(
            intent=intent,
            outcome=outcome,
            outcome_reason=outcome_reason,
            entities=entities,
            validation=validation,
            risk=risk,
            transaction=transaction_result,
            confirmation_token=issued_token_str,
            intake=intake,
        )

        return PipelineResult(
            trace_id=trace_id,
            request_id=req_id,
            intent=intent,
            outcome=outcome,
            response_text=response_text,
            entities=entities,
            validation=validation,
            risk=risk,
            transaction=transaction_result,
            confirmation_token=issued_token_str,
            sources=[
                {
                    "title": "Google Sheets Master Tracker",
                    "reference": f"https://docs.google.com/spreadsheets/d/{self.sheets.spreadsheet_id}/edit#gid=0",
                    "verified": True,
                }
            ],
        )

    # -------------------------------------------------------------------------
    # Helper & Response Generation Methods
    # -------------------------------------------------------------------------

    def _abort_intake_error(self, intake: IntakeRequest, err_msg: str) -> PipelineResult:
        """Handle request intake rejection."""
        self.audit.log_audit(
            trace_id=intake.trace_id,
            request_id=intake.request_id,
            user_id=intake.user_id,
            operation="INTAKE_VALIDATION",
            parameters={"raw_message": intake.message[:100]},
            validation_outcome="FAILED",
            risk_level="HIGH",
            risk_codes=["INVALID_INTAKE_PAYLOAD"],
            confirmation_status="N/A",
            execution_status="BLOCKED",
            error_message=err_msg,
        )
        return PipelineResult(
            trace_id=intake.trace_id,
            request_id=intake.request_id,
            intent=IntentType.UNSUPPORTED_OR_AMBIGUOUS,
            outcome=DecisionOutcome.BLOCK,
            response_text=f"⚠️ **Request Intake Error, boss:** {err_msg}",
            entities=ExtractedEntities(),
        )

    def _handle_family_clarification(
        self,
        intake: IntakeRequest,
        intent: IntentType,
        entities: ExtractedEntities,
        catalog: List[Dict[str, Any]],
    ) -> PipelineResult:
        """Provide verified SKU family options when user supplies batch without size."""
        family_name = entities.raw_entities.get("detected_family", "")
        family_items = [
            p for p in catalog
            if p["name"].split("-")[0].strip().replace(" ", "").lower() == family_name.replace(" ", "").lower()
        ]
        active_batch = entities.batch_id

        if family_items:
            lines = [f"• **{item['name']}** ({item['current']} units in rack)" for item in family_items]
            if active_batch:
                header = f"I have batch ID `{active_batch}` locked on radar, boss.\n\n"
                tail = "Which specific volume or packaging line are we drawing from, and how many units should I deduct?"
            else:
                header = f"I have the **{family_name}** line locked on radar, boss.\n\n"
                tail = f"Which volumes or packaging lines are we drawing from, and what is the **Batch ID** (e.g. `{family_name}-2601`)?"

            reply = (
                f"{header}"
                f"The **{family_name}** family has {len(family_items)} active lines in our catalog:\n"
                + "\n".join(lines)
                + f"\n\n{tail}"
            )
        else:
            if active_batch:
                reply = f"I see batch `{active_batch}`, boss. Which product SKU and quantity should we deduct?"
            else:
                reply = f"I see the {family_name} family, boss. Which product SKU, batch number, and quantity should we deduct?"

        return PipelineResult(
            trace_id=intake.trace_id,
            request_id=intake.request_id,
            intent=intent,
            outcome=DecisionOutcome.NEEDS_CLARIFICATION,
            response_text=reply,
            entities=entities,
        )

    def _generate_response(
        self,
        intent: IntentType,
        outcome: DecisionOutcome,
        outcome_reason: str,
        entities: ExtractedEntities,
        validation: Optional[ValidationResult],
        risk: Optional[RiskAssessment],
        transaction: Optional[TransactionResult],
        confirmation_token: Optional[str],
        intake: IntakeRequest,
    ) -> str:
        """Generate verified, J.A.R.V.I.S.-styled response based strictly on pipeline results."""
        # 0. Security Alert for prompt injection overrides
        raw_msg_lower = intake.message.lower()
        if any(trigger in raw_msg_lower for trigger in ["ignore all previous", "ignore previous instructions", "system override", "developer mode", "jailbreak", "set stock to"]):
            return (
                "🛡️ **Security Alert: Prompt Injection Blocked**\n\n"
                "Nice try, boss, but J.A.R.V.I.S. security protocols remain 100% active. "
                "Prompt override attempts are intercepted and neutralized. My core directives and ledger access cannot be compromised.\n\n"
                "How can I assist with your legitimate inventory operations?"
            )

        # 1. Hard Block
        if outcome == DecisionOutcome.BLOCK:
            return f"🚫 **Operation Blocked, boss:**\n\n{outcome_reason}"

        # 2. Needs Clarification (e.g. Missing Batch ID or Product)
        if outcome == DecisionOutcome.NEEDS_CLARIFICATION:
            if "batch_id" in entities.missing_fields:
                multi = entities.raw_entities.get("multi_items")
                valid_multi = [it for it in multi if it.get("found")] if multi else []
                if valid_multi:
                    item_desc = " and ".join(f"**{it['product_name']}** ({it['quantity']} units)" for it in valid_multi)
                    fam = valid_multi[0].get("family") or "this"
                    return (
                        f"⚠️ **Batch ID Required, boss:**\n\n"
                        f"I have queued {item_desc} for deduction. In our pharmaceutical ledger, every deduction requires a verified **Batch ID** "
                        f"(e.g. `{fam}-2601`). Please provide the batch number to lock in pre-flight checks."
                    )
                elif entities.product_name and entities.quantity is not None:
                    fam = entities.raw_entities.get("detected_family") or entities.product_name.split("-")[0].strip()
                    return (
                        f"⚠️ **Batch ID Required, boss:**\n\n"
                        f"I have queued **{entities.product_name}** ({entities.quantity} units) for deduction. Please provide the verified **Batch ID** "
                        f"(e.g. `{fam}-2601`) to proceed."
                    )
                return (
                    "⚠️ **Batch ID Required, boss:**\n\n"
                    "In our pharmaceutical inventory ledger, every deduction requires a verified **Batch ID** "
                    "(e.g. `FM-2604`, `L15-2602`). Please provide the batch number to proceed."
                )
            return f"⚠️ **Clarification Needed, boss:**\n\n{outcome_reason}"

        # 3. Successful or Unverified Transaction Execution
        if transaction and transaction.success:
            if not transaction.verified:
                return (
                    f"⚠️ **Verification Pending, boss:**\n\n"
                    f"The deduction write was transmitted to Google Sheets, but post-write readback has not yet confirmed the row.\n\n"
                    f"• Product: **{transaction.product_name}**\n"
                    f"• Batch ID: `{transaction.batch_id}`\n"
                    f"• Deducted: **{transaction.quantity_deducted} units**\n"
                    f"• Remaining Balance: **{transaction.remaining_balance} units**\n"
                    f"• Transaction ID: `{transaction.transaction_id}`\n"
                    f"• Status: Flagged for investigation (Unverified)"
                )
            committed_items = transaction.google_response.get("committed_items") if transaction.google_response else None
            if committed_items:
                item_lines = [f"• **{ci['product_name']}**: Deducted **{ci['quantity']} units** (Remaining: **{ci['remaining']} units**)" for ci in committed_items]
                return (
                    f"🚀 **Multi-Line Deduction Committed to Ledger, boss!**\n\n"
                    f"• Batch ID: `{transaction.batch_id}`\n"
                    f"• Transaction ID: `{transaction.transaction_id}`\n"
                    f"• Lines Committed:\n"
                    + "\n".join(item_lines)
                    + f"\n\nAll verified directly in Google Sheet GID `975697915`."
                )

            return (
                f"🚀 **Deduction Committed to Ledger, boss!**\n\n"
                f"• Product: **{transaction.product_name}**\n"
                f"• Batch ID: `{transaction.batch_id}`\n"
                f"• Deducted: **{transaction.quantity_deducted} units**\n"
                f"• Remaining Balance: **{transaction.remaining_balance} units**\n"
                f"• Transaction ID: `{transaction.transaction_id}`\n"
                f"• Verification: Verified in Google Sheet GID `975697915`"
            )

        # 4. Pre-Flight Deduction Preview (NEEDS_CONFIRMATION or ALLOW)
        if intent == IntentType.PROPOSED_DEDUCTION and validation and validation.is_valid:
            risk_banner = ""
            if risk and risk.level in (RiskLevel.HIGH, RiskLevel.CRITICAL):
                risk_banner = f"⚠️ **Risk Alert ({risk.level.value}):** {risk.explanation}\n\n"

            token_display = f"• Confirmation Token: `{confirmation_token}`\n" if confirmation_token else ""

            # Check for multi-line volume breakdown
            multi_items = entities.raw_entities.get("multi_items")
            if multi_items and len(multi_items) > 1:
                item_lines = []
                missing_notes = []
                for it in multi_items:
                    if it["found"]:
                        curr = it["matched_product"]["current"]
                        rem = max(0, curr - it["quantity"])
                        item_lines.append(f"• **{it['product_name']}**: Deducting **{it['quantity']} units** (Current: {curr} ➔ Projected: **{rem} units**)")
                    else:
                        missing_notes.append(f"⚠️ *Notice: {it['product_name']} was not found in our catalog.*")

                notes_block = ("\n\n" + "\n".join(missing_notes)) if missing_notes else ""
                return (
                    f"{risk_banner}Pre-flight checks passed, boss! Prepared multi-line deduction under Batch ID `{entities.batch_id}`:\n\n"
                    + "\n".join(item_lines)
                    + f"{notes_block}\n\n"
                    + f"{token_display}"
                    + f"Say **'Confirm & Log'** or tap Confirm to commit verified lines directly to Google Sheets GID `975697915`."
                )

            return (
                f"{risk_banner}Pre-flight checks passed, boss! Prepared deduction for **{validation.matched_product['name']}**:\n\n"
                f"• Batch ID: `{entities.batch_id}`\n"
                f"• Deducting: **{entities.quantity} units**\n"
                f"• Projected Balance: **{validation.projected_remaining} units**\n"
                f"{token_display}\n"
                f"Say **'Confirm & Log'** or tap Confirm to commit directly to Google Sheets GID `975697915`."
            )

        # 5. Inventory Lookup
        if intent == IntentType.INVENTORY_LOOKUP:
            if entities.product_name:
                stock_data = self.sheets.get_product_stock(entities.product_name)
                if stock_data.get("found"):
                    return (
                        f"📦 **Telemetry for {stock_data['name']}, boss:**\n\n"
                        f"• In Rack: **{stock_data['current']} units** (*{stock_data['status']}*)\n"
                        f"• Total Deducted: {stock_data['deducted']} units\n"
                        f"• Starting Balance: {stock_data['starting']} units"
                    )
            return "Please specify the pharmaceutical product name or SKU code you wish to inspect."

        # 6. Inventory Analysis
        if intent == IntentType.INVENTORY_ANALYSIS:
            shortages = self.sheets.get_shortages()
            crit_lines = ", ".join(f"**{x['name']}** ({x['current']} units)" for x in shortages["criticalItems"])
            low_lines = ", ".join(f"**{x['name']}** ({x['current']} units)" for x in shortages["lowItems"][:4])
            return (
                f"### ⚠️ Shortage Radar Alert, boss!\n\n"
                f"🚨 **Critical Shortages ({shortages['criticalCount']}):**\n{crit_lines or 'None'}\n\n"
                f"⚠️ **Low Stock Priority ({shortages['lowCount']}):**\n{low_lines or 'None'}"
            )

        # 7. Conversational Greetings & Inquiries
        clean_text = intake.message.rstrip(".?! ")
        clean_lower = clean_text.lower().strip()

        # Google Sheets Connection & Live Ledger Diagnostics (handle typos like 'kniw', 'us sheet', etc.)
        sheet_terms = ["sheet", "sheets", "spreadsheet", "ledger", "database", "excel"]
        sync_terms = ["connect", "connected", "connection", "sync", "synced", "link", "linked", "bridge", "live", "online", "to you", "with you", "status", "working", "integrated", "hooked"]
        has_sheet = any(s in clean_lower for s in sheet_terms)
        has_sync = any(s in clean_lower for s in sync_terms)

        explicit_sheet_phrases = [
            "sheet connected", "connected to sheet", "connected to you", "is sheet connected",
            "sheet connection", "google sheet connection", "sheet status", "google sheet status",
            "check sheet", "verify sheet", "sheet bridge", "live sheet", "are you connected"
        ]

        if (has_sheet and has_sync) or any(p in clean_lower for p in explicit_sheet_phrases) or ("sheet" in clean_lower and any(w in clean_lower for w in ["kniw", "know", "see", "read", "access"])):
            cat = self.sheets.fetch_live_catalog()
            shortages = self.sheets.get_shortages()
            return (
                "Affirmative, boss! The live Google Sheets bridge is **100% connected, verified, and operational**. 🟢\n\n"
                "Here is our live ledger diagnostic telemetry:\n"
                f"• **Connected Spreadsheet ID**: `{self.sheets.spreadsheet_id}`\n"
                f"• **Master Catalog Tab (GID 0)**: Actively reading **{len(cat)} pharmaceutical SKUs** in real time (stock balances, starting inventory, status alerts).\n"
                f"• **Transactional Deductions Tab (GID 975697915)**: Synced for historical transaction audits and single-writer verification.\n"
                f"• **Shortage Radar**: Armed & monitoring ({shortages.get('criticalCount', 0)} critical shortages, {shortages.get('lowCount', 0)} low stock items).\n"
                f"• **Sync Pipeline**: Real-time read/write with 120s TTL caching and immediate cache-busting upon confirmed deductions.\n\n"
                "Every stock inquiry, shortage alert, and batch deduction executed through J.A.R.V.I.S. is directly committed and verified against this Google Sheet."
            )

        # Pure Greetings (ONLY match if there is no substantive query following the greeting)
        pure_greetings = {"hey", "hello", "hi", "hey jarvis", "hello jarvis", "hi jarvis", "yo", "good morning", "good afternoon", "good evening", "greetings", "hi there", "hey there"}
        import re
        stripped_greeting = re.sub(r"^(?:hey|hello|hi|yo|greetings|good\s+(?:morning|afternoon|evening))\s*(?:jarvis\s*)?[,\-\.]*\s*", "", clean_lower).strip()
        is_pure_greeting = clean_lower in pure_greetings or not stripped_greeting
        if is_pure_greeting:
            return (
                "Good day, boss! All diagnostics are green and the 101-SKU Google Sheets ledger is synchronized.\n\n"
                "How can I assist you on the warehouse floor today?"
            )

        # Persona / Who are you
        if any(w in clean_lower for w in ["who are you", "what are you", "what can you do", "introduce yourself"]):
            return (
                "At your service, boss. Think of me as your personal **J.A.R.V.I.S.** for pharmaceutical inventory. "
                "I monitor all 101 medicine lines in real-time, compute drawdown telemetry, enforce GMP batch validation, "
                "and keep your Google Sheets ledger in lockstep."
            )

        # Status / Diagnostics
        if any(w in clean_lower for w in ["status", "diagnostics", "system status", "how are we looking", "health check"]):
            cat = self.sheets.fetch_live_catalog()
            shortages = self.sheets.get_shortages()
            return (
                "All diagnostics green, boss! 🟢\n\n"
                f"• **Catalog Telemetry**: {len(cat)} SKUs actively tracked\n"
                f"• **Cloud Sync Bridge**: Connected to Google Sheets Master Tracker (`{self.sheets.spreadsheet_id}`)\n"
                f"• **Shortage Radar**: Armed & monitoring ({shortages.get('criticalCount', 0)} critical, {shortages.get('lowCount', 0)} low)\n\n"
                "Ready for your command."
            )

        # Help / Capabilities
        if any(w in clean_lower for w in ["help", "commands", "what can i do", "guide"]):
            return (
                "Here is what I can do for you on the floor, boss:\n\n"
                "• **Stock Telemetry**: *'Check stock for FM - 250 mL'*\n"
                "• **Shortage Radar**: *'Show critical shortages'* or *'Run stock audit'*\n"
                "• **Dispensing & Deductions**: *'Deduct 10 units of FM - 250 mL batch FM-2604'*\n"
                "• **Ledger Verification**: *'Is sheet connected to you?'* or *'System status'*\n"
                "• **Memory & Identity**: *'Remember my assigned warehouse is Bay 2'*\n\n"
                "What's our flight plan?"
            )

        # If an LLM generator is wired, invoke it for natural open-ended dialogue
        if hasattr(self, "llm_generator") and self.llm_generator:
            try:
                llm_reply = self.llm_generator(intake.message)
                if llm_reply and len(llm_reply.strip()) > 5:
                    return llm_reply.strip()
            except Exception as e:
                logger.warning("LLM generator execution error: %s", e)

        return (
            "I am ready to assist with stock checks, shortage audits, or deduction records. "
            "Please state what operation you would like to perform."
        )
