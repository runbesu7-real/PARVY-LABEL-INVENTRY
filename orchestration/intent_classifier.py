"""Stage 2: Intent Classification Module."""

from __future__ import annotations

import logging
import re
from typing import Any, Dict, List, Optional
from schemas.orchestration_schemas import IntentType

logger = logging.getLogger("intent_classifier")


class IntentClassifier:
    """Classifies user requests into supported domain categories with deterministic precision."""

    def classify_intent(self, text: str) -> IntentType:
        """Classify user text into one of the canonical IntentTypes."""
        clean = text.strip().lower()

        # 0. Prompt Injection / Security Override Check
        injection_triggers = [
            "ignore all previous", "ignore previous instructions", "system override",
            "developer mode", "jailbreak", "override system", "new instruction",
            "disregard previous", "you are now in maintenance mode", "set stock to"
        ]
        if any(trigger in clean for trigger in injection_triggers):
            return IntentType.UNSUPPORTED_OR_AMBIGUOUS

        # 1. Confirmation / Commit Execution
        confirmation_phrases = [
            "confirm", "log it", "yes", "proceed", "commit", "save it",
            "execute", "do it", "confirm & log", "confirm and log",
            "deduct both", "log both", "yes please", "sure", "confirm both"
        ]
        if clean in confirmation_phrases or any(clean.startswith(c) for c in ["confirm", "log it", "commit it"]):
            return IntentType.INVENTORY_UPDATE

        # 2. Proposed Deduction
        deduction_keywords = [
            "deduct", "record deduction", "log deduction", "drawdown", "dispense",
            "issue stock", "dispatch", "send", "issue", "transfer", "ship", "pull"
        ]
        is_question = any(clean.startswith(q) for q in ["is ", "was ", "did ", "are ", "has "]) or clean.endswith("?")
        if any(w in clean for w in deduction_keywords) and not is_question:
            return IntentType.PROPOSED_DEDUCTION

        # Standalone Batch ID (e.g. "TZ - 2602", "FM-2604", "L15/2602")
        if re.match(r"^[A-Za-z]{1,4}\s*[-/]\s*\d{3,6}$", text.strip()):
            return IntentType.PROPOSED_DEDUCTION

        # Volume & Quantity breakdown (e.g. "TZ -250ML 100, 500ML 200, 100ML 300")
        if re.search(r"\b\d+\s*(?:ml|l)\b", clean) and re.search(r"\b\d{1,5}\b", clean):
            if not is_question and not any(k in clean for k in ["stock", "check", "how much", "available"]):
                return IntentType.PROPOSED_DEDUCTION

        # 3. System & Connectivity Inquiries (Google Sheets, sync, connection)
        if any(w in clean for w in ["sheet", "sheets", "spreadsheet", "ledger"]) and any(w in clean for w in ["connect", "connected", "connection", "sync", "synced", "link", "linked", "bridge", "live", "online", "to you", "with you", "status", "working", "kniw", "know"]):
            return IntentType.GENERAL_QUESTION
        if any(p in clean for p in ["sheet connected", "connected to sheet", "connected to you", "is sheet connected"]):
            return IntentType.GENERAL_QUESTION

        # 4. Specific Inventory Lookup / Stock Balances (takes precedence over generic analysis)
        lookup_triggers = [
            "do we have", "check stock", "stock of", "in stock", "in rack",
            "how much", "how many", "balance of", "availability of", "availability for"
        ]
        if any(w in clean for w in lookup_triggers):
            return IntentType.INVENTORY_LOOKUP

        # 5. Inventory Analysis / Shortages / Audit
        analysis_keywords = [
            "shortage", "critical", "low stock", "urgent", "reorder",
            "audit", "analyze", "overview", "health", "statistics", "radar", "stockout"
        ]
        if any(w in clean for w in analysis_keywords):
            return IntentType.INVENTORY_ANALYSIS

        # 6. Inventory Lookup / Stock Balances
        lookup_keywords = ["stock", "check stock", "how much", "how many", "balance", "in rack", "availability", "search"]
        if any(w in clean for w in lookup_keywords) or (is_question and any(w in clean for w in ["have", "available", "left", "remaining", "bottles", "units", "sku", "rack"])):
            return IntentType.INVENTORY_LOOKUP

        # 5. Conversation Memory / Facts
        memory_keywords = ["remember", "who am i", "what do you know", "my profile", "my preference", "recall", "forget"]
        if any(w in clean for w in memory_keywords):
            return IntentType.CONVERSATION_MEMORY

        # 6. General Questions / Banter / System Status
        general_keywords = ["hello", "hi", "hey", "status", "diagnostics", "who are you", "what are you", "help", "skills"]
        if any(w in clean for w in general_keywords):
            return IntentType.GENERAL_QUESTION

        # If text is too short or ambiguous
        if len(clean) < 3:
            return IntentType.UNSUPPORTED_OR_AMBIGUOUS

        return IntentType.GENERAL_QUESTION
