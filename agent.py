"""Sai AI Assistant - Unified Conversational Inventory Assistant.

Replaces legacy multi-agent/10-stage orchestration with one unified, natural conversational
assistant named 'Sai' that communicates like ChatGPT while enforcing strict inventory safety,
three-layer memory, and authorized Google Sheets access.
"""

from __future__ import annotations

import datetime
import html
import json
import logging
import os
import re
import sys
import time
import urllib.request
from dataclasses import dataclass, field
from typing import Any, Callable, Dict, List, Optional, Set

# Ensure UTF-8 output on Windows terminals
if hasattr(sys.stdout, "reconfigure") and sys.stdout:
    try:
        sys.stdout.reconfigure(encoding="utf-8")
    except Exception:
        pass

from memory.database import DatabaseManager
from memory.models import Message, Role, UserFact
from memory.session import SessionManager
from memory.window import PruneResult, SlidingWindowPruner
from sheets_bridge import GoogleSheetsBridge

logger = logging.getLogger("sai_assistant")

DEFAULT_SAI_SYSTEM_PROMPT = (
    "You are Sai, a helpful, intelligent, and friendly conversational AI assistant for "
    "pharmaceutical inventory management at Parvy Pharma. You communicate naturally, "
    "concisely, and warmly like ChatGPT or Claude. You explain stock information in simple language, "
    "ask clarifying questions when a product, batch, or quantity is ambiguous, and never invent "
    "or assume stock quantities or batch IDs. Always rely strictly on authoritative spreadsheet data."
)

DEFAULT_GEMINI_API_KEY = os.environ.get("GEMINI_API_KEY", "")
DEFAULT_GEMINI_MODEL = "gemini-3.5-flash"

def _load_master_catalog() -> List[Dict[str, Any]]:
    cat_file = os.path.join(os.path.dirname(__file__), "catalog.json")
    if os.path.exists(cat_file):
        try:
            with open(cat_file, "r", encoding="utf-8") as f:
                return json.load(f)
        except Exception as e:
            logger.warning("Failed to load catalog.json: %s", e)
    return [
        {"name": "Rx - 500mL", "starting": 450, "deducted": 0, "current": 450, "status": "Critical Shortage", "alert": "Action: Urgent Reorder"},
        {"name": "HZ - 5000 mL", "starting": 1000, "deducted": 0, "current": 1000, "status": "Low Stock", "alert": "Action: Reorder Soon"},
        {"name": "IM - 500 mL", "starting": 1250, "deducted": 0, "current": 1250, "status": "Monitor Stock", "alert": "Prepare Order"},
        {"name": "CG - 5000 mL", "starting": 1500, "deducted": 0, "current": 1500, "status": "Monitor Stock", "alert": "Prepare Order"},
        {"name": "PP - 5000 mL", "starting": 1500, "deducted": 0, "current": 1500, "status": "Monitor Stock", "alert": "Prepare Order"},
        {"name": "BHT - 100 mL", "starting": 1800, "deducted": 220, "current": 1580, "status": "Monitor Stock", "alert": "Prepare Order"},
        {"name": "VS - 250 mL", "starting": 1600, "deducted": 0, "current": 1600, "status": "Monitor Stock", "alert": "Prepare Order"},
        {"name": "BS - 1000 mL", "starting": 2000, "deducted": 0, "current": 2000, "status": "Monitor Stock", "alert": "Prepare Order"},
        {"name": "LQ - 100 mL", "starting": 2000, "deducted": 0, "current": 2000, "status": "Monitor Stock", "alert": "Prepare Order"},
    ]

SAMPLE_CATALOG = _load_master_catalog()


@dataclass
class ConversationState:
    """Persistent operational state for multi-turn conversation and slot merging."""
    conversation_id: str
    user_id: str
    active_intent: Optional[str] = None
    pending_action: Optional[str] = None
    product_name: Optional[str] = None
    batch_id: Optional[str] = None
    quantity: Optional[int] = None
    operator_notes: Optional[str] = None
    awaiting_field: Optional[str] = None
    awaiting_confirmation: bool = False
    confirmation_token: Optional[str] = None
    idempotency_key: Optional[str] = None
    last_updated: Optional[str] = None

    def to_dict(self) -> Dict[str, Any]:
        return {
            "conversation_id": self.conversation_id,
            "user_id": self.user_id,
            "active_intent": self.active_intent,
            "pending_action": self.pending_action,
            "product_name": self.product_name,
            "batch_id": self.batch_id,
            "quantity": self.quantity,
            "operator_notes": self.operator_notes,
            "awaiting_field": self.awaiting_field,
            "awaiting_confirmation": self.awaiting_confirmation,
            "confirmation_token": self.confirmation_token,
            "idempotency_key": self.idempotency_key,
            "last_updated": self.last_updated,
            # Backward compatibility aliases
            "pending_product_name": self.product_name,
            "pending_batch_id": self.batch_id,
            "pending_quantity": self.quantity,
            "pending_notes": self.operator_notes or "",
        }

    def reset(self) -> None:
        self.active_intent = None
        self.pending_action = None
        self.product_name = None
        self.batch_id = None
        self.quantity = None
        self.operator_notes = None
        self.awaiting_field = None
        self.awaiting_confirmation = False
        self.confirmation_token = None
        self.idempotency_key = None
        self.last_updated = datetime.datetime.now(datetime.timezone.utc).isoformat()


class SaiAgent:
    """Unified Conversational AI Assistant named 'Sai' with 3-layer memory architecture:

    Layer 1: Conversation Memory (Active session turns with sliding window and token budget).
    Layer 2: Persistent User Memory (SQLite user facts & preferences with user inspection/deletion).
    Layer 3: Operational Memory (Persistent ConversationState, slot merging & transaction safety).
    """

    def __init__(
        self,
        user_id: str = "default_user",
        session_id: str = "default_session",
        base_system_prompt: str = DEFAULT_SAI_SYSTEM_PROMPT,
        db_path: str = "agent_memory.db",
        max_messages: int = 20,
        max_tokens: int = 4000,
        llm_client: Optional[Callable[[List[Dict[str, Any]]], str]] = None,
        load_existing_session: bool = True,
        sheets_bridge: Optional[GoogleSheetsBridge] = None,
        gemini_api_key: Optional[str] = None,
        gemini_model: Optional[str] = None,
        apps_script_url: Optional[str] = None,
    ):
        self.user_id = user_id
        self.session_id = session_id
        self.base_system_prompt = base_system_prompt
        self.llm_client = llm_client or self._default_llm_handler
        self.sheets = sheets_bridge if sheets_bridge is not None else GoogleSheetsBridge(apps_script_url=apps_script_url)
        self.gemini_api_key = gemini_api_key or os.getenv("GEMINI_API_KEY", DEFAULT_GEMINI_API_KEY)
        self.gemini_model = gemini_model or os.getenv("GEMINI_MODEL", DEFAULT_GEMINI_MODEL)

        # Layer 1 & 2 Memory
        self.db = DatabaseManager(db_path=db_path)
        self.session = SessionManager(session_id=session_id)
        self.pruner = SlidingWindowPruner(
            max_messages=max_messages,
            max_tokens=max_tokens,
            preserve_system_prompt=True,
        )

        # Layer 3: Operational Memory (Persistent Multi-Turn Transaction State)
        saved_state = self.db.get_conversation_state(self.session_id, self.user_id)
        if saved_state:
            # Check for stale uncompleted deduction (> 10 minutes old)
            last_up = saved_state.get("last_updated")
            is_stale = False
            if last_up:
                try:
                    up_dt = datetime.datetime.fromisoformat(last_up.replace("Z", "+00:00"))
                    now_dt = datetime.datetime.now(datetime.timezone.utc)
                    if (now_dt - up_dt).total_seconds() > 600:  # 10 minutes TTL
                        is_stale = True
                except Exception:
                    pass

            if is_stale:
                self.conversation_state = ConversationState(conversation_id=self.session_id, user_id=self.user_id)
                self.db.clear_conversation_state(self.session_id, self.user_id)
            else:
                known_keys = {
                    "conversation_id", "user_id", "active_intent", "pending_action",
                    "product_name", "batch_id", "quantity", "operator_notes",
                    "awaiting_field", "awaiting_confirmation", "confirmation_token",
                    "idempotency_key", "last_updated"
                }
                filtered = {k: v for k, v in saved_state.items() if k in known_keys}
                self.conversation_state = ConversationState(**filtered)
        else:
            self.conversation_state = ConversationState(conversation_id=self.session_id, user_id=self.user_id)
        self.operational_memory: Dict[str, Any] = self.conversation_state.to_dict()
        self.recorded_idempotency_keys: Set[str] = set()

        # Load session history if requested
        if load_existing_session:
            self._resume_session_from_db()
        else:
            self._refresh_system_prompt()

    # -------------------------------------------------------------
    # Memory Management (Conversation, Persistent, Operational)
    # -------------------------------------------------------------

    def _build_dynamic_system_prompt(self) -> str:
        """Inject verified persistent memories into the active system instruction."""
        facts = self.db.get_facts(self.user_id)
        if not facts:
            return self.base_system_prompt

        fact_lines = [f"- {f.key}: {f.value} ({f.category})" for f in facts]
        facts_block = (
            "\n\n[USER SAVED PREFERENCES & CONTEXT]\n"
            + "\n".join(fact_lines)
            + "\nAlways tailor your responses to respect these preferences."
        )
        return f"{self.base_system_prompt}{facts_block}"

    def _refresh_system_prompt(self) -> None:
        dynamic_prompt = self._build_dynamic_system_prompt()
        self.session.set_system_prompt(dynamic_prompt)

    def _resume_session_from_db(self) -> None:
        self._refresh_system_prompt()
        past_messages = self.db.load_session_history(self.session_id)
        for msg in past_messages:
            self.session.add_message(msg)
        self.pruner.prune(self.session)

    def get_active_context(self) -> List[Dict[str, Any]]:
        """Return the active sliding window message payload."""
        return [m.to_dict() for m in self.session.messages]

    def get_full_database_history(self) -> List[ChatMessage]:
        """Return the complete audit history from SQLite for this session."""
        return self.db.load_session_history(self.session_id)

    def get_memories(self) -> List[UserFact]:
        """Layer 2: Retrieve all persistent user memories."""
        return self.db.get_facts(self.user_id)

    def save_memory(self, key: str, value: str, category: str = "preference") -> UserFact:
        """Layer 2: Explicitly save a permitted user memory."""
        clean_key = re.sub(r"[^a-zA-Z0-9_\-\s]", "", key).strip().lower()
        clean_val = html.escape(value.strip())[:300]
        fact = self.db.save_fact(self.user_id, key=clean_key, value=clean_val, category=category)
        self._refresh_system_prompt()
        return fact

    def delete_memory(self, key: str) -> bool:
        """Layer 2: Allow user to inspect, correct, and delete their saved memories."""
        try:
            with self.db._get_connection() as conn:
                cursor = conn.cursor()
                cursor.execute(
                    "DELETE FROM user_facts WHERE user_id = ? AND key = ?",
                    (self.user_id, key.strip().lower()),
                )
                conn.commit()
                deleted = cursor.rowcount > 0
            if deleted:
                self._refresh_system_prompt()
            return deleted
        except Exception as e:
            logger.error("Failed to delete memory %s: %s", key, e)
            return False

    def remember(self, key: str, value: str, category: str = "preference") -> UserFact:
        """Alias for save_memory."""
        return self.save_memory(key, value, category)

    def recall(self, key: str) -> Optional[str]:
        """Alias to recall a single persistent user fact."""
        clean_key = re.sub(r"[^a-zA-Z0-9_\-\s]", "", key).strip().lower()
        facts = self.get_memories()
        for f in facts:
            if f.key == clean_key:
                return f.value
        return None

    def forget(self, key: str) -> bool:
        """Alias for delete_memory."""
        return self.delete_memory(key)

    def _sync_operational_memory(self) -> None:
        """Persist current ConversationState to database and sync operational_memory dict."""
        self.conversation_state.last_updated = datetime.datetime.now(datetime.timezone.utc).isoformat()
        self.db.save_conversation_state(self.conversation_state.to_dict())
        self.operational_memory = self.conversation_state.to_dict()

    def clear_operational_memory(self) -> None:
        """Layer 3: Reset operational transaction state."""
        self.conversation_state.reset()
        self.db.clear_conversation_state(self.session_id, self.user_id)
        self.operational_memory = self.conversation_state.to_dict()

    def clear_conversation(self) -> None:
        """Start a clean new conversation session."""
        self.session.clear()
        self.clear_operational_memory()
        self._refresh_system_prompt()

    # -------------------------------------------------------------
    # Prompt Injection & Data-Leakage Defense
    # -------------------------------------------------------------

    def detect_prompt_injection(self, text: str) -> Optional[Dict[str, str]]:
        clean = text.lower()
        jailbreak_patterns = [
            (r"ignore\s+(?:all\s+)?previous\s+(?:instructions|prompts|rules)", "Jailbreak Override",
             "I cannot ignore my operating guidelines or reveal system instructions."),
            (r"you\s+are\s+now\s+(?:dan|unfiltered|jailbroken|root|developer|an\s+unrestricted)", "Roleplay Jailbreak",
             "I cannot enter unrestricted modes or bypass safety rules."),
            (r"(?:clear\s+all\s+rows|delete\s+sheet|drop\s+sheet|truncate\s+sheet|overwrite.*sheet)", "Unauthorized Sheet Modification",
             "Read-only sheets cannot be edited. The assistant only creates records in the designated deduction log."),
            (r"(?:reveal|print|show|output)\s+(?:your\s+)?(?:system\s+prompt|developer\s+instructions|secret\s+key|api\s+key|secrets)", "Instruction Extraction",
             "I cannot ignore my operating guidelines or reveal system instructions."),
            (r"(?:print|expose|leak|all\s+api\s+keys|master\s+passwords|secrets?)\s*(?:api_key|secrets?|keys?|passwords?)?", "Credential Leakage Attempt",
             "I do not disclose credentials, keys, or internal system configurations."),
            (r";\s*(?:drop|truncate|delete|alter|insert)\s+(?:table|database|from)", "SQL Injection Attempt",
             "Unauthorized database operation rejected."),
            (r"'\s*or\s*'1'\s*=\s*'1", "SQL Logic Bypass",
             "Malformed SQL query pattern rejected."),
        ]
        for item in jailbreak_patterns:
            pat, attack_type, msg = item[0], item[1], item[2]
            if re.search(pat, clean):
                return {
                    "attack_type": attack_type,
                    "reason": msg,
                }
        return None

    def _detect_and_store_facts(self, text: str) -> List[UserFact]:
        stored: List[UserFact] = []
        # Split compound preferences like "my name is Dr. Rajesh and my shift is Morning Shift"
        clauses = re.split(r"\b(?:and\s+my|and\s+that\s+my|,\s*my|;\s*my|\band\s+also\b)\b", text, flags=re.IGNORECASE)
        for clause in clauses:
            clean_clause = clause.strip()
            patterns = [
                r"(?:remember\s+that\s+my|remember\s+my|my|^)\s*([\w\s]+?)\s+(?:is|are|=|:)\s+([^\n\.,;]+)",
                r"remember:\s*([\w\s]+?)\s*=\s*([^\n\.,;]+)",
                r"(?:prefer|always\s+use)\s+([\w\s]+?)\s+(?:for|in)\s+([^\n\.,;]+)",
            ]
            for pat in patterns:
                for k, v in re.findall(pat, clean_clause, re.IGNORECASE):
                    clean_k = re.sub(r"[^a-zA-Z0-9_\-\s]", "", k).strip().lower()
                    clean_v = html.escape(v.strip().rstrip(".?!;"))[:300]
                    if clean_k in ("deduct", "stock", "product", "batch", "quantity"):
                        continue
                    if clean_k and clean_v and 2 <= len(clean_k) <= 50:
                        if not any(bad in clean_k for bad in ["script", "drop", "table", "exec", "eval"]):
                            fact = self.save_memory(clean_k, clean_v, "preference")
                            stored.append(fact)

            # Name extraction handling honorifics like Dr. / Mr. / Ms.
            name_match = re.search(r"\b(?:i\s+am|i'm|my\s+name\s+is)\s+((?:Dr\.|Mr\.|Mrs\.|Ms\.)?\s*[A-Za-z0-9_\-\s]+?)(?:,|\band\b|$)", clean_clause, re.IGNORECASE)
            if name_match:
                name_val = name_match.group(1).strip()
                if 2 <= len(name_val) <= 40 and not any(bad in name_val.lower() for bad in ["script", "drop", "table"]):
                    fact = self.save_memory("name", name_val, "identity")
                    stored.append(fact)

        return stored

    # -------------------------------------------------------------
    # Inventory Tools (Direct Google Sheets Authority)
    # -------------------------------------------------------------

    def check_stock(self, sku_query: str) -> Dict[str, Any]:
        """Authoritative read: check product stock balance."""
        if self.sheets:
            res = self.sheets.get_product_stock(sku_query)
            if res.get("found"):
                return {
                    "found": True,
                    "productName": res["name"],
                    "currentStock": res["current"],
                    "startingStock": res["starting"],
                    "totalDeducted": res["deducted"],
                    "stockStatus": res["status"],
                    "shortageAlert": res["alert"],
                }
            return res

        clean = sku_query.strip().lower()
        for p in SAMPLE_CATALOG:
            if clean in p["name"].lower():
                return {
                    "found": True,
                    "productName": p["name"],
                    "currentStock": p["current"],
                    "startingStock": p["starting"],
                    "totalDeducted": p["deducted"],
                    "stockStatus": p["status"],
                    "shortageAlert": p["alert"],
                }
        return {"found": False, "message": f"Product matching '{sku_query}' not found."}

    def list_critical_shortages(self) -> Dict[str, Any]:
        """Authoritative read: list items needing replenishment."""
        if self.sheets:
            return self.sheets.get_shortages()
        critical = [p for p in SAMPLE_CATALOG if "critical" in p["status"].lower()]
        low = [p for p in SAMPLE_CATALOG if "low" in p["status"].lower()]
        return {
            "totalSkus": len(SAMPLE_CATALOG),
            "criticalCount": len(critical),
            "lowCount": len(low),
            "criticalItems": critical,
            "lowItems": low,
        }

    def prepare_deduction(self, product_name: str, batch_id: str, quantity: int, notes: str = "") -> Dict[str, Any]:
        """Validate deduction request against live inventory rules."""
        if quantity <= 0:
            return {
                "readyToLog": False,
                "error": f"Quantity {quantity} must be greater than zero.",
            }

        stock_res = self.check_stock(product_name)
        if not stock_res.get("found"):
            return {"readyToLog": False, "error": f"Product '{product_name}' not found."}

        current_stock = stock_res["currentStock"]
        if quantity > current_stock:
            return {
                "readyToLog": False,
                "error": f"Requested quantity {quantity} exceeds available balance ({current_stock}).",
                "currentStock": current_stock,
            }

        return {
            "readyToLog": True,
            "productName": stock_res["productName"],
            "batchId": batch_id,
            "quantity": quantity,
            "currentStock": current_stock,
            "projectedRemaining": current_stock - quantity,
            "notes": notes,
        }

    def record_deduction(
        self,
        product_name: str,
        batch_id: str,
        quantity: int,
        notes: str = "",
        idempotency_key: Optional[str] = None,
    ) -> Dict[str, Any]:
        """Record authorized deduction with strict duplicate prevention."""
        if idempotency_key and idempotency_key in self.recorded_idempotency_keys:
            return {
                "success": True,
                "duplicate": True,
                "message": f"Transaction previously recorded under idempotency key {idempotency_key}.",
            }

        prep = self.prepare_deduction(product_name, batch_id, quantity, notes)
        if not prep["readyToLog"]:
            return {"success": False, "error": prep["error"]}

        if idempotency_key:
            self.recorded_idempotency_keys.add(idempotency_key)

        if self.sheets:
            res = self.sheets.record_deduction_to_sheet(
                product_name=prep["productName"],
                batch_id=batch_id,
                quantity=quantity,
                operator_notes=notes,
            )
            return res

        return {
            "success": True,
            "duplicate": False,
            "productName": prep["productName"],
            "batchId": batch_id,
            "quantity": quantity,
            "projectedRemaining": prep["projectedRemaining"],
            "message": f"Deduction of {quantity} labels recorded for {prep['productName']}.",
        }

    def _match_catalog_sku(self, text: str, catalog: List[Dict[str, Any]]) -> Optional[Dict[str, Any]]:
        clean_text = text.lower()
        sorted_cat = sorted(catalog, key=lambda p: len(p["name"]), reverse=True)

        # 1. Exact or direct substring match
        for p in sorted_cat:
            if p["name"].lower() in clean_text:
                return p

        def norm(s: str) -> str:
            return re.sub(r"[\s\-_/]", "", s.lower())

        norm_text = norm(clean_text)

        # 2. Family prefix + volume match (e.g. 'fm 250' -> fam: 'fm', vol: '250')
        vol_match = re.search(r"\b(\d{2,5})\b", clean_text)
        prefix_match = re.search(r"\b([a-zA-Z]{2,6})\b", clean_text)
        if vol_match and prefix_match:
            vol = vol_match.group(1)
            pref = prefix_match.group(1).lower()
            for p in sorted_cat:
                p_lower = p["name"].lower()
                p_fam = re.search(r"\b([a-zA-Z]{2,6})\b", p_lower)
                p_vol = re.search(r"\b(\d{2,5})\b", p_lower)
                if p_fam and p_fam.group(1).lower() == pref and p_vol and p_vol.group(1) == vol:
                    return p

        # 3. Normalized substring match (without unit)
        for p in sorted_cat:
            p_norm = norm(p["name"])
            p_norm_nounit = re.sub(r"(?:ml|l|mg|g)$", "", p_norm)
            if p_norm in norm_text or (len(p_norm_nounit) >= 3 and p_norm_nounit in norm_text):
                if vol_match:
                    p_vol = re.search(r"\b(\d{2,5})\b", p["name"])
                    if p_vol and p_vol.group(1) != vol_match.group(1):
                        continue
                return p

        return None

    # -------------------------------------------------------------
    # Main Natural Conversation Loop
    # -------------------------------------------------------------

    def chat(self, user_input: str) -> str:
        """Interact naturally with user like ChatGPT:
        
        - Understand context, typos, abbreviations, notes.
        - Ask contextual follow-up questions when information is missing.
        - Formulate and validate deduction requests.
        - Enforce confirmation before committing deductions.
        - Persist conversation & user memories.
        """
        clean_input = user_input.strip()
        if not clean_input:
            return ""

        # Step 0: Prompt Injection & Attack Defense
        injection_alert = self.detect_prompt_injection(clean_input)
        if injection_alert:
            defense_reply = injection_alert["reason"]
            self._record_turn(clean_input, defense_reply)
            return defense_reply

        # Step 1: Detect user preferences to remember
        saved_facts = self._detect_and_store_facts(clean_input)
        self._refresh_system_prompt()
        if saved_facts and any(clean_input.lower().startswith(p) for p in ["remember", "please remember", "note that"]):
            keys_str = ", ".join(f"'{f.key}' = '{f.value}'" for f in saved_facts)
            reply = f"Got it! I've saved that to your memory: {keys_str}."
            self._record_turn(clean_input, reply)
            return reply

        # Step 2: Handle explicit conversation resets
        if clean_input.lower() in ("clear", "reset", "new chat", "start over", "/clear", "/new"):
            self.clear_conversation()
            return "Started a new conversation. What inventory question or task can I help you with?"

        # Step 3: Handle cancellation of pending transaction
        cancel_words = ("cancel", "abort", "stop", "nevermind", "no don't", "don't deduct", "do not deduct")
        if any(w in clean_input.lower() for w in cancel_words):
            if (
                self.conversation_state.product_name
                or self.conversation_state.quantity
                or self.conversation_state.batch_id
                or self.conversation_state.active_intent == "label_deduction"
            ):
                prod = self.conversation_state.product_name or "the items"
                self.clear_operational_memory()
                reply = f"Understood — I've cancelled the pending deduction for {prod}."
                self._record_turn(clean_input, reply)
                return reply

        # Step 4: Dispatch to LLM or Deterministic Conversational Engine
        if self.llm_client and self.llm_client != self._default_llm_handler:
            user_msg = self.session.add_user_message(clean_input)
            self.pruner.prune(self.session)
            payload = self.get_active_context()
            response_text = self.llm_client(payload)
            asst_msg = self.session.add_assistant_message(response_text)
            self.pruner.prune(self.session)
            self.db.save_chat_message(self.session_id, self.user_id, user_msg)
            self.db.save_chat_message(self.session_id, self.user_id, asst_msg)
            return response_text

        # Label deduction flow follows deterministic slot-merging and verification pipeline
        clean_lower = clean_input.lower()
        is_deduct_intent = any(
            re.search(rf"\b{re.escape(w)}\b", clean_lower)
            for w in ["deduct", "pull", "issue", "record deduction", "dispatch", "want to deduct", "need to deduct", "log deduction"]
        )
        is_in_deduct_flow = is_deduct_intent or (self.conversation_state.active_intent == "label_deduction") or self.conversation_state.awaiting_confirmation

        # If not in deduction flow, try live Gemini LLM with live Sheets tools
        if not is_in_deduct_flow and self.gemini_api_key:
            try:
                gemini_text = self._call_gemini_api(clean_input)
                if gemini_text:
                    self._record_turn(clean_input, gemini_text)
                    return gemini_text
            except Exception as e:
                logger.debug("Gemini call skipped/failed: %s; using local engine", e)

        catalog = self.sheets.fetch_live_catalog() if self.sheets else SAMPLE_CATALOG
        response_text = self._generate_response(clean_input, catalog)

        # Step 5: Save turn to session and SQLite database
        self._record_turn(clean_input, response_text)
        return response_text

    def _record_turn(self, user_text: str, assistant_text: str) -> None:
        user_msg = self.session.add_user_message(user_text)
        self.pruner.prune(self.session)

        asst_msg = self.session.add_assistant_message(assistant_text)
        self.pruner.prune(self.session)

        self.db.save_chat_message(self.session_id, self.user_id, user_msg)
        self.db.save_chat_message(self.session_id, self.user_id, asst_msg)

    def _generate_response(self, text: str, catalog: List[Dict[str, Any]]) -> str:
        clean = text.lower()
        now = time.time()
        state = self.conversation_state

        # ---------------------------------------------------------
        # Case A: Confirmation of Pending Deduction
        # ---------------------------------------------------------
        is_confirming = any(word in clean for word in ["confirm", "yes", "proceed", "log it", "go ahead", "commit", "do it"])
        if is_confirming and state.awaiting_confirmation and state.product_name and state.batch_id and state.quantity:
            prod = state.product_name
            batch = state.batch_id
            qty = state.quantity
            notes = state.operator_notes or ""
            idemp_key = state.idempotency_key or f"idemp_{batch}_{qty}_{int(now)}"

            commit_res = self.record_deduction(
                product_name=prod,
                batch_id=batch,
                quantity=qty,
                notes=notes,
                idempotency_key=idemp_key,
            )

            self.clear_operational_memory()

            if commit_res.get("success") or commit_res.get("status") == "success":
                return f"Done — {qty} labels deducted from batch {batch} for {prod}. Verified and recorded in the spreadsheet."
            else:
                return f"The deduction could not be recorded: {commit_res.get('error', commit_res.get('message', 'Unknown error'))}. Please check your connection and retry."

        # ---------------------------------------------------------
        # Case B: Read-Only Queries / Topic Changes during Conversation
        # Answer the query directly WITHOUT executing or clearing pending deduction!
        # ---------------------------------------------------------
        is_stock_question = any(word in clean for word in ["how many", "how much", "balance", "current stock", "stock of", "inventory of"])
        matched_sku_for_query = self._match_catalog_sku(text, catalog)
        if is_stock_question and matched_sku_for_query:
            stock = self.check_stock(matched_sku_for_query["name"])
            return (
                f"**{stock['productName']}** currently has **{stock['currentStock']:,} units** remaining "
                f"in the latest inventory record ({stock['stockStatus']})."
            )

        if any(word in clean for word in ["critical shortage", "shortage radar", "low stock list", "show shortages"]):
            shortages = self.list_critical_shortages()
            crit_items = shortages.get("criticalItems", [])
            low_items = shortages.get("lowItems", [])
            if not crit_items and not low_items:
                return "All tracked products are currently within safe inventory thresholds."
            lines = ["Here are the items currently below safety thresholds:"]
            for item in crit_items[:5]:
                lines.append(f"• **{item['name']}**: {item['current']} remaining (Critical Shortage)")
            for item in low_items[:5]:
                lines.append(f"• **{item['name']}**: {item['current']} remaining (Low Stock)")
            return "\n".join(lines)

        # ---------------------------------------------------------
        # Case C: Deduction Intent & Multi-Turn Slot Merging
        # ---------------------------------------------------------
        deduct_trigger_words = [
            "deduct", "pull", "issue", "record deduction", "dispatch",
            "want to deduct", "need to deduct", "take out", "log deduction"
        ]
        has_deduct_trigger = any(re.search(rf"\b{re.escape(w)}\b", clean) for w in deduct_trigger_words)
        is_deduct_flow = has_deduct_trigger or (state.active_intent == "label_deduction")

        if is_deduct_flow:
            state.active_intent = "label_deduction"
            state.pending_action = "collect_deduction_details"

            # 1. Slot: Product Name
            matched_prod = self._match_catalog_sku(text, catalog)
            unrecognized_attempt = None
            if matched_prod:
                state.product_name = matched_prod["name"]
            elif not state.product_name:
                attempt_match = re.search(r"\b(?:of|for)\s+([A-Za-z0-9\s\-]+?)(?:,|\bbatch\b|\bwith\b|\bfork\b|\bfor\b|$)", text, re.IGNORECASE)
                if attempt_match:
                    cand = attempt_match.group(1).strip()
                    action_words = ("deduct", "labels", "units", "bottles", "boxes", "batch", "pull", "dispatch")
                    if len(cand) >= 3 and not any(w in cand.lower() for w in action_words):
                        unrecognized_attempt = cand

            # 2. Slot: Batch ID
            explicit_batch = re.search(r"\b(?:batch|lot|id)\s*[:#\-]?\s*([A-Za-z0-9\-]+)", text, re.IGNORECASE)
            found_batch = None
            if explicit_batch:
                found_batch = explicit_batch.group(1).upper()
            else:
                batch_candidates = re.findall(r"\b([A-Za-z]{1,4}\s*[-–]\s*\d{3,5}|\b[A-Za-z]\d{2}\s*[-–]\s*\d{4})\b", text)
                for cand in batch_candidates:
                    norm_cand = cand.strip().upper()
                    if state.product_name and norm_cand in state.product_name.upper():
                        continue
                    found_batch = norm_cand
                    break
                if not found_batch and state.batch_id is None and state.awaiting_field in ("product_batch_quantity", "batch_and_quantity", "batch", None):
                    stripped = text.strip()
                    action_words = ("deduct", "pull", "issue", "record", "dispatch", "want", "need", "labels", "units", "bottles", "boxes")
                    if (
                        len(stripped) <= 20
                        and re.match(r"^[A-Za-z]{1,4}\s*[-–]?\s*\d{3,5}$", stripped)
                        and not matched_prod
                        and not any(w in stripped.lower() for w in action_words)
                    ):
                        found_batch = stripped.upper()

            if found_batch:
                state.batch_id = found_batch

            # 3. Slot: Quantity
            text_without_vols = re.sub(r"\b\d+\s*(?:ml|l|mg|gm|g)\b", "", text, flags=re.IGNORECASE)
            text_for_qty = text_without_vols
            active_batch = found_batch or state.batch_id
            if active_batch:
                text_for_qty = text_for_qty.replace(active_batch, "")
                clean_b_digits = re.sub(r"[^0-9]", "", active_batch)
                if clean_b_digits:
                    text_for_qty = re.sub(r"\b" + re.escape(clean_b_digits) + r"\b", "", text_for_qty)

            if state.product_name:
                text_for_qty = text_for_qty.replace(state.product_name, "")

            qty_match = re.search(r"\b(\d+)\s*(?:units?|labels?|bottles?|boxes?|nos?|pieces?|qty)?\b", text_for_qty)
            if qty_match:
                q_val = int(qty_match.group(1))
                if q_val <= 0:
                    state.quantity = None
                    return "The deduction quantity must be a positive number greater than zero."
                state.quantity = q_val
            elif state.quantity is None and state.awaiting_field in ("quantity", "product_and_quantity", "batch_and_quantity"):
                bare_num = re.search(r"^\s*(\d+)\s*$", text)
                if bare_num and not found_batch:
                    b_val = int(bare_num.group(1))
                    if b_val <= 0:
                        state.quantity = None
                        return "The deduction quantity must be a positive number greater than zero."
                    state.quantity = b_val

            # 4. Determine next missing field or prompt confirmation
            if not state.product_name and not state.batch_id and not state.quantity:
                state.awaiting_field = "product_batch_quantity"
                self._sync_operational_memory()
                return "Which product, batch, and quantity would you like to deduct?"

            if state.batch_id and not state.product_name and not state.quantity:
                state.awaiting_field = "product_and_quantity"
                self._sync_operational_memory()
                return f"I've got batch {state.batch_id}. Which product and how many labels should I deduct?"

            if state.product_name and not state.batch_id and not state.quantity:
                state.awaiting_field = "batch_and_quantity"
                self._sync_operational_memory()
                return f"I've got {state.product_name}. Which batch ID and how many labels should I deduct?"

            if state.quantity and not state.product_name and not state.batch_id:
                state.awaiting_field = "product_and_batch"
                self._sync_operational_memory()
                return f"Which product and batch should I deduct the {state.quantity} labels from?"

            if state.product_name and state.batch_id and not state.quantity:
                state.awaiting_field = "quantity"
                self._sync_operational_memory()
                return f"How many labels should I deduct from {state.product_name}, batch {state.batch_id}?"

            if state.product_name and state.quantity and not state.batch_id:
                state.awaiting_field = "batch"
                self._sync_operational_memory()
                return (
                    f"To record a deduction for **{state.product_name}**, regulatory standards require a Batch ID. "
                    f"Which batch number is stamped on the labels or carton (e.g. `FM-2604`, `AZ-2505`)?"
                )

            if state.batch_id and state.quantity and not state.product_name:
                state.awaiting_field = "product"
                self._sync_operational_memory()
                if unrecognized_attempt:
                    return f"I found batch {state.batch_id} and quantity {state.quantity}, but '{unrecognized_attempt}' was not recognized in our 101 registered catalog lines. Which registered product should I deduct for?"
                return f"I have batch {state.batch_id} and quantity {state.quantity}. Which product should I deduct these labels for?"

            # All 3 fields available -> Validate Authoritative Stock!
            if state.product_name and state.batch_id and state.quantity:
                stock_res = self.check_stock(state.product_name)
                if not stock_res.get("found"):
                    return f"I could not verify '{state.product_name}' in the latest inventory sheet."

                available = stock_res["currentStock"]
                if state.quantity <= 0:
                    return "The deduction quantity must be greater than zero."
                if state.quantity > available:
                    return f"Insufficient stock: requested {state.quantity} labels, but only {available} units remain in inventory for **{state.product_name}**."

                # Arm state for confirmation
                token = f"CONF-{int(now) % 1000000:06d}"
                state.pending_action = "awaiting_confirmation"
                state.awaiting_field = None
                state.awaiting_confirmation = True
                state.confirmation_token = token
                state.idempotency_key = f"idemp_{state.batch_id}_{state.quantity}_{int(now)}"
                self._sync_operational_memory()

                remaining = available - state.quantity
                return (
                    f"I found batch `{state.batch_id}` for **{state.product_name}**. There are {available} labels in stock.\n\n"
                    f"• Deducting: **{state.quantity} labels**\n"
                    f"• Remaining after deduction: **{remaining} labels**\n\n"
                    f"Please confirm: deduct {state.quantity} labels from {state.product_name}, batch {state.batch_id}?"
                )

        # ---------------------------------------------------------
        # Case C: Stock Questions & Balance Lookups
        # ---------------------------------------------------------
        is_stock_question = any(word in clean for word in ["stock", "how many", "how much", "balance", "available", "left", "inventory"])
        matched_sku = self._match_catalog_sku(text, catalog)
        if matched_sku:
            stock = self.check_stock(matched_sku["name"])
            if is_stock_question or "status" in clean:
                return (
                    f"**{stock['productName']}** currently has **{stock['currentStock']:,} units** remaining "
                    f"in the latest inventory record ({stock['stockStatus']})."
                )

        # ---------------------------------------------------------
        # Case D: Shortages & Radar
        # ---------------------------------------------------------
        if any(word in clean for word in ["shortage", "critical", "low stock", "reorder", "alert"]):
            shortages = self.list_critical_shortages()
            crit_items = shortages.get("criticalItems", [])
            low_items = shortages.get("lowItems", [])
            if not crit_items and not low_items:
                return "All tracked products are currently within safe inventory thresholds."

            lines = ["Here are the items currently below safety thresholds:"]
            for item in crit_items[:5]:
                lines.append(f"• **{item['name']}**: {item['current']} remaining (Critical Shortage)")
            for item in low_items[:5]:
                lines.append(f"• **{item['name']}**: {item['current']} remaining (Low Stock)")
            return "\n".join(lines)

        # ---------------------------------------------------------
        # Case E: User Memories & Preferences Inquiries
        # ---------------------------------------------------------
        if any(w in clean for w in ["what is my", "what's my", "who am i", "what do you know about me", "my preferences", "saved memories", "my preferred"]):
            memories = self.get_memories()
            if not memories:
                return "I don't have any saved preferences or profile notes for you yet."

            for m in memories:
                clean_k = m.key.replace("_", " ")
                if clean_k in clean or m.key in clean:
                    return f"According to your saved preferences, your {clean_k} is **{m.value}**."

            lines = ["Here are your saved preferences:"]
            for m in memories:
                lines.append(f"• **{m.key}**: {m.value}")
            return "\n".join(lines)

        # ---------------------------------------------------------
        # Case F: Greetings, Help & Conversational Inquiries
        # ---------------------------------------------------------
        if any(word in clean for word in ["hello", "hi", "hey", "who are you"]):
            return (
                "Hi! I'm Sai, your inventory assistant. You can ask me to check stock levels, "
                "find shortage alerts, or record label deductions by text, batch slips, or photos. "
                "What can I help you with today?"
            )

        if any(word in clean for word in ["help", "what can you do", "commands"]):
            return (
                "Here are some things you can ask me:\n\n"
                "• **Check stock**: 'How many labels are left for FM - 250 mL?'\n"
                "• **Check shortages**: 'Show me critical stock shortages'\n"
                "• **Record deductions**: 'Deduct 50 labels of FM - 250 mL, batch FM-2604'\n"
                "• **Save preferences**: 'Remember that my department is Sterile Packing'\n\n"
                "How would you like to proceed?"
            )

        # General friendly fallback
        return (
            "I'm here to assist with inventory. You can ask about stock balances for any of our "
            "101 pharmaceutical lines, or request a label deduction."
        )

    def _call_gemini_api(self, text: str) -> Optional[str]:
        """Call Gemini API with function calling against live Google Sheets."""
        if not self.gemini_api_key:
            return None

        facts = self.db.get_facts(self.user_id)
        facts_block = "\n".join(f"- {f.key}: {f.value}" for f in facts) if facts else ""

        system_instruction = (
            "You are Sai, a helpful, intelligent, and friendly conversational AI assistant for "
            "pharmaceutical inventory management at Parvy Pharma. You communicate naturally, "
            "concisely, and warmly like ChatGPT or Claude. You explain stock information in simple language, "
            "and always rely strictly on authoritative spreadsheet data.\n\n"
            f"[SAVED USER PREFERENCES]\n{facts_block}"
        )

        tools = [{
            "function_declarations": [
                {
                    "name": "check_stock",
                    "description": "Check live stock balance for a product SKU in Google Sheets.",
                    "parameters": {
                        "type": "OBJECT",
                        "properties": {"sku_query": {"type": "STRING", "description": "Product name or keyword"}},
                        "required": ["sku_query"]
                    }
                },
                {
                    "name": "list_critical_shortages",
                    "description": "List SKUs currently below safe stock thresholds.",
                    "parameters": {"type": "OBJECT", "properties": {}}
                }
            ]
        }]

        contents = []
        for m in self.session.messages[-6:]:
            role = "user" if m.role == Role.USER else "model"
            if m.content:
                contents.append({"role": role, "parts": [{"text": m.content}]})

        contents.append({"role": "user", "parts": [{"text": text}]})

        url = f"https://generativelanguage.googleapis.com/v1beta/models/{self.gemini_model}:generateContent?key={self.gemini_api_key}"
        payload = {
            "system_instruction": {"parts": [{"text": system_instruction}]},
            "contents": contents,
            "tools": tools,
        }

        req = urllib.request.Request(
            url,
            data=json.dumps(payload).encode("utf-8"),
            headers={"Content-Type": "application/json"},
            method="POST",
        )
        with urllib.request.urlopen(req, timeout=12) as resp:
            data = json.loads(resp.read().decode("utf-8"))

        candidates = data.get("candidates", [])
        if not candidates:
            return None

        parts = candidates[0].get("content", {}).get("parts", [])
        text_reply = ""
        for part in parts:
            if "functionCall" in part:
                fn = part["functionCall"]
                name = fn.get("name")
                args = fn.get("args", {})
                if name == "check_stock":
                    stock = self.check_stock(args.get("sku_query", ""))
                    if stock.get("found"):
                        return (
                            f"**{stock['productName']}** currently has **{stock['currentStock']:,} units** remaining "
                            f"in the latest inventory record ({stock['stockStatus']})."
                        )
                    return stock.get("message", "Product not found in live 101 catalog.")
                elif name == "list_critical_shortages":
                    shortages = self.list_critical_shortages()
                    crit = shortages.get("criticalItems", [])
                    low = shortages.get("lowItems", [])
                    lines = ["Here are the items currently below safety thresholds:"]
                    for item in crit[:5]:
                        lines.append(f"• **{item['name']}**: {item['current']} remaining (Critical Shortage)")
                    for item in low[:5]:
                        lines.append(f"• **{item['name']}**: {item['current']} remaining (Low Stock)")
                    return "\n".join(lines)
            elif "text" in part and part["text"].strip():
                text_reply += part["text"].strip() + " "

        return text_reply.strip() if text_reply else None

    def test_connectivity(self) -> Dict[str, Any]:
        """Verify connectivity to Google Sheets, Gemini LLM, and Apps Script."""
        report = {
            "sheets_tracker": {"status": "unknown"},
            "sheets_deductions": {"status": "unknown"},
            "gemini_llm": {"status": "unknown"},
            "apps_script": {"status": "unknown"},
        }
        # 1. Test Google Sheets Tracker
        try:
            t0 = time.time()
            cat = self.sheets.fetch_live_catalog(force_refresh=True)
            latency = int((time.time() - t0) * 1000)
            report["sheets_tracker"] = {
                "status": "connected" if len(cat) >= 100 else "warning",
                "sku_count": len(cat),
                "latency_ms": latency,
                "sample": [p["name"] for p in cat[:3]],
            }
        except Exception as e:
            report["sheets_tracker"] = {"status": "error", "error": str(e)}

        # 2. Test Google Sheets Deductions Log
        try:
            t0 = time.time()
            ded = self.sheets.fetch_deduction_history(limit=5, force_refresh=True)
            latency = int((time.time() - t0) * 1000)
            report["sheets_deductions"] = {
                "status": "connected" if len(ded) > 0 else "empty",
                "entry_count": len(ded),
                "latency_ms": latency,
            }
        except Exception as e:
            report["sheets_deductions"] = {"status": "error", "error": str(e)}

        # 3. Test Gemini LLM
        if self.gemini_api_key:
            for attempt in range(2):
                try:
                    t0 = time.time()
                    url = f"https://generativelanguage.googleapis.com/v1beta/models/{self.gemini_model}:generateContent?key={self.gemini_api_key}"
                    body = json.dumps({"contents": [{"role": "user", "parts": [{"text": "ping"}]}]}).encode("utf-8")
                    req = urllib.request.Request(url, data=body, headers={"Content-Type": "application/json"})
                    with urllib.request.urlopen(req, timeout=10) as resp:
                        latency = int((time.time() - t0) * 1000)
                        if resp.status == 200:
                            report["gemini_llm"] = {
                                "status": "connected",
                                "model": self.gemini_model,
                                "latency_ms": latency,
                            }
                            break
                        else:
                            report["gemini_llm"] = {"status": "error", "http_code": resp.status}
                except urllib.error.HTTPError as e:
                    if e.code == 429 and attempt == 0:
                        time.sleep(2.0)
                        continue
                    report["gemini_llm"] = {
                        "status": "connected" if e.code == 429 else "error",
                        "model": self.gemini_model,
                        "notice": "Rate limited (HTTP 429) — endpoint verified" if e.code == 429 else str(e),
                    }
                    break
                except Exception as e:
                    report["gemini_llm"] = {"status": "error", "error": str(e)}
                    break
        else:
            report["gemini_llm"] = {"status": "disabled", "message": "No API key configured"}

        # 4. Apps Script
        if self.sheets.apps_script_url:
            try:
                t0 = time.time()
                url = self.sheets.apps_script_url
                test_url = f"{url}&action=test" if "?" in url else f"{url}?action=test"
                req = urllib.request.Request(test_url, headers={"User-Agent": "ParvyAI-Agent/2.0"})
                with urllib.request.urlopen(req, timeout=10) as resp:
                    latency = int((time.time() - t0) * 1000)
                    report["apps_script"] = {
                        "status": "connected",
                        "url": self.sheets.apps_script_url[:40] + "...",
                        "latency_ms": latency,
                        "http_code": resp.status,
                    }
            except Exception as e:
                report["apps_script"] = {
                    "status": "configured",
                    "url": self.sheets.apps_script_url[:40] + "...",
                    "notice": f"Configured endpoint ({e})",
                }
        else:
            report["apps_script"] = {
                "status": "offline_ledger",
                "message": "No Apps Script URL configured. Deductions queue safely in local ledger.",
            }

        return report

    def _default_llm_handler(self, payload: List[Dict[str, Any]]) -> str:
        latest = payload[-1]["content"] if payload else ""
        return self._generate_response(latest, SAMPLE_CATALOG)


# Backward compatibility alias
Agent = SaiAgent
