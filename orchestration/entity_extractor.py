"""Stage 3: Entity Extraction Module with strict no-guessing policy."""

from __future__ import annotations

import logging
import re
from typing import Any, Dict, List, Optional
from inventory_catalog import FAMILY_PREFIX_PATTERNS, match_catalog_sku
from schemas.orchestration_schemas import ExtractedEntities, IntentType
from sheets_bridge import GoogleSheetsBridge

logger = logging.getLogger("entity_extractor")


class EntityExtractor:
    """Extracts structured fields from user requests without hallucinating or guessing missing data."""

    def __init__(self, sheets_bridge: Optional[GoogleSheetsBridge] = None):
        self.sheets = sheets_bridge or GoogleSheetsBridge()

    def extract_entities(
        self,
        text: str,
        intent: IntentType,
        context_batch_id: Optional[str] = None,
        context_sku_family: Optional[str] = None,
        context_product_name: Optional[str] = None,
        context_quantity: Optional[int] = None,
        context_multi_items: Optional[List[Dict[str, Any]]] = None,
    ) -> ExtractedEntities:
        """Extract inventory entities from text. Never guess missing required fields."""
        clean = text.strip()
        clean_lower = clean.lower()
        catalog = self.sheets.fetch_live_catalog()

        entities = ExtractedEntities(raw_entities={"original_text": text})
        if context_sku_family and intent in (IntentType.PROPOSED_DEDUCTION, IntentType.INVENTORY_UPDATE):
            entities.raw_entities["detected_family"] = context_sku_family.upper()

        # 1. Confirmation check
        if intent == IntentType.INVENTORY_UPDATE or any(c in clean_lower for c in ["confirm", "log it", "yes", "proceed"]):
            entities.is_confirmation = True
            token_match = re.search(r"\b(CONF-[A-Za-z0-9]{8,16})\b", text)
            if token_match:
                entities.confirmation_token = token_match.group(1).upper()

        # 2. Extract Product Name via Master Catalog Matcher FIRST
        matched_prod = match_catalog_sku(clean_lower, catalog)
        if matched_prod:
            entities.product_name = matched_prod["name"]
        else:
            # Check if text contains an SKU family prefix (e.g. "L15", "FM", "Rx", "TZ")
            for pfx in FAMILY_PREFIX_PATTERNS:
                # Match standalone word or prefix followed by separator/digit (never substring of another word like 'health')
                pattern = rf"\b{re.escape(pfx)}(?:\b|\s*[-_0-9])"
                if re.search(pattern, clean_lower):
                    entities.raw_entities["detected_family"] = pfx.replace(" ", "").upper()
                    break

        # Text without the matched product name to avoid extracting volume as batch
        text_for_batch = clean
        if matched_prod:
            text_for_batch = re.sub(re.escape(matched_prod["name"]), "", text_for_batch, flags=re.IGNORECASE)

        # 3. Extract Batch ID (Strict Regex - No Guessing!)
        batch_match = re.search(
            r"\bbatch(?:\s+(?:id|no|num|number))?\s*[:#-]?\s*([A-Za-z0-9]+(?:\s*[-/]\s*[A-Za-z0-9]+)?)",
            clean,
            re.IGNORECASE,
        )
        if not batch_match:
            # Only match standalone batch prefix + 3 to 6 digits, avoiding volumetric numbers
            batch_match = re.search(r"\b([A-Za-z]{1,4}\s*[-/]\s*\d{3,6})(?!\s*(?:ml|l\b))\b", text_for_batch, re.IGNORECASE)

        if batch_match:
            candidate_batch = batch_match.group(1).upper().strip()
            # Verify candidate batch is not simply the product's own name or volume spec
            if not matched_prod or candidate_batch not in matched_prod["name"].upper():
                entities.batch_id = candidate_batch
                if "-" in candidate_batch or "/" in candidate_batch:
                    sep = "-" if "-" in candidate_batch else "/"
                    batch_fam = candidate_batch.split(sep)[0].strip().upper()
                    if batch_fam:
                        entities.raw_entities["detected_family"] = batch_fam
        elif context_batch_id and intent in (IntentType.PROPOSED_DEDUCTION, IntentType.INVENTORY_UPDATE):
            # Inherit active batch only during ongoing deduction flow
            entities.batch_id = context_batch_id

        # Multi-Item Volume & Quantity Breakdown (e.g. "TZ -250ML 100, 500ML 200, 100ML 300")
        effective_fam = entities.raw_entities.get("detected_family") or context_sku_family
        multi_segments = re.findall(r"(?:([A-Za-z]{1,4})\s*[-_])?\s*(\d+)\s*(?:ml|l)\s*[:=,-]?\s*(\d+)", clean_lower)
        if len(multi_segments) > 1:
            multi_items = []
            for seg_fam, seg_vol, seg_qty in multi_segments:
                fam = (seg_fam.upper() if seg_fam else effective_fam) or ""
                vol = int(seg_vol)
                qty = int(seg_qty)
                matched_seg = match_catalog_sku(f"{fam} {vol}", catalog) if fam else None
                multi_items.append({
                    "family": fam,
                    "volume": vol,
                    "quantity": qty,
                    "matched_product": matched_seg,
                    "product_name": matched_seg["name"] if matched_seg else f"{fam} - {vol} mL".strip(),
                    "found": matched_seg is not None,
                })
            entities.raw_entities["multi_items"] = multi_items
            valid_items = [it for it in multi_items if it["found"]]
            if valid_items:
                entities.product_name = valid_items[0]["product_name"]
                entities.quantity = valid_items[0]["quantity"]
        elif len(multi_segments) == 1 and effective_fam and not entities.product_name:
            seg_fam, seg_vol, seg_qty = multi_segments[0]
            fam = (seg_fam.upper() if seg_fam else effective_fam) or ""
            vol = int(seg_vol)
            qty = int(seg_qty)
            matched_single = match_catalog_sku(f"{fam} {vol}", catalog) if fam else None
            if matched_single:
                entities.product_name = matched_single["name"]
                entities.quantity = qty
        elif context_multi_items and intent in (IntentType.PROPOSED_DEDUCTION, IntentType.INVENTORY_UPDATE):
            entities.raw_entities["multi_items"] = context_multi_items
            valid_items = [it for it in context_multi_items if it.get("found")]
            if valid_items:
                entities.product_name = valid_items[0]["product_name"]
                entities.quantity = valid_items[0]["quantity"]

        # 4. Extract Quantity
        # Strip matched batch ID from text when extracting quantity so batch numbers (e.g. '2601') are not mistaken for quantity!
        text_for_qty = clean_lower
        if entities.batch_id:
            text_for_qty = re.sub(re.escape(entities.batch_id.lower()), "", text_for_qty)
            batch_num_part = re.sub(r"[^0-9]", "", entities.batch_id)
            if batch_num_part and len(batch_num_part) >= 3:
                text_for_qty = re.sub(rf"\b{batch_num_part}\b", "", text_for_qty)

        # Only extract standalone quantity if not already resolved via multi-item breakdown
        if entities.quantity is None:
            # First priority: explicit unit suffix (e.g. "50 units", "-10 units", "100 bottles")
            qty_match = re.search(r"(?:^|[\s(])(-?\d+)\s*(?:units?|bottles?|boxes?|vials?|nos?|pieces?|packs?)\b", text_for_qty)
            if not qty_match:
                # Second priority: explicit quantity prefix (e.g. "qty: 50", "quantity = 100", "deduct 50", "deduct -10")
                qty_match = re.search(r"(?:qty|quantity|count)\s*[:=]?\s*(-?\d+)", text_for_qty)
            if not qty_match:
                qty_match = re.search(r"(?:deduct|deducting)\s+(-?\d+)", text_for_qty)
            if not qty_match:
                # Third priority: standalone integer not followed by volumetric units (ml, l, mg, g)
                for m in re.finditer(r"(?:^|[\s(])(-?\d+)(?!\s*(?:ml|l\b|litre|liter|mg|g\b))\b", text_for_qty):
                    qty_match = m
                    break

            if qty_match:
                try:
                    entities.quantity = int(qty_match.group(1))
                except (ValueError, TypeError):
                    entities.quantity = None

        # Inherit single product and quantity if available in context
        if not entities.product_name and context_product_name and intent in (IntentType.PROPOSED_DEDUCTION, IntentType.INVENTORY_UPDATE):
            entities.product_name = context_product_name
        if entities.quantity is None and context_quantity is not None and intent in (IntentType.PROPOSED_DEDUCTION, IntentType.INVENTORY_UPDATE):
            entities.quantity = context_quantity

        # 5. Extract Unit
        unit_match = re.search(r"\b(units?|bottles?|boxes?|vials?|nos?|pieces?|packs?)\b", clean_lower)
        if unit_match:
            entities.unit = unit_match.group(1).lower()

        # 6. Check for missing required fields for proposed deductions
        if intent == IntentType.PROPOSED_DEDUCTION:
            entities.operation_type = "deduct"
            if not entities.product_name:
                entities.missing_fields.append("product_name")
            if not entities.batch_id:
                entities.missing_fields.append("batch_id")
            if entities.quantity is None:
                entities.missing_fields.append("quantity")

        return entities
