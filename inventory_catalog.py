"""Shared pharmaceutical label catalog loader, SKU matcher, and stock tier helper."""

from __future__ import annotations

import json
import logging
import os
import re
from typing import Any, Dict, List, Optional

logger = logging.getLogger("inventory_catalog")

KNOWN_FAMILIES = frozenset({
    "fm", "rx", "bs", "az", "hz", "cg", "pp", "bht", "im", "lq",
    "lk", "l15", "lt", "ld", "nb", "lv", "tm", "vs", "zd", "nd",
    "bh", "eq", "ll", "onl", "tz",
})

# Multi-token patterns sorted longest/most-specific first for natural language prefix detection.
FAMILY_PREFIX_PATTERNS = (
    "l 15", "l15", "fm", "rx", "bs", "az", "hz", "cg", "pp", "bht", "im", "lq",
    "lk", "lt", "ld", "nb", "lv", "tm", "vs", "zd", "nd", "bh", "eq", "ll", "onl", "tz",
)

_FALLBACK_ITEMS: List[Dict[str, Any]] = [
    {"name": "Rx - 500mL", "starting": 450, "deducted": 0, "current": 450, "status": "Critical Shortage", "alert": "Action: Urgent Reorder"},
    {"name": "HZ - 5000 mL", "starting": 1000, "deducted": 0, "current": 1000, "status": "Low Stock", "alert": "Action: Reorder Soon"},
    {"name": "IM - 500 mL", "starting": 1250, "deducted": 0, "current": 1250, "status": "Monitor Stock", "alert": "Prepare Order"},
    {"name": "CG - 5000 mL", "starting": 1500, "deducted": 0, "current": 1500, "status": "Monitor Stock", "alert": "Prepare Order"},
    {"name": "PP - 5000 mL", "starting": 1500, "deducted": 0, "current": 1500, "status": "Monitor Stock", "alert": "Prepare Order"},
    {"name": "BHT - 100 mL", "starting": 1800, "deducted": 220, "current": 1580, "status": "Monitor Stock", "alert": "Prepare Order"},
    {"name": "VS - 250 mL", "starting": 1600, "deducted": 0, "current": 1600, "status": "Monitor Stock", "alert": "Prepare Order"},
    {"name": "BS - 1000 mL", "starting": 2000, "deducted": 0, "current": 2000, "status": "Monitor Stock", "alert": "Prepare Order"},
    {"name": "LQ - 100 mL", "starting": 2000, "deducted": 0, "current": 2000, "status": "Monitor Stock", "alert": "Prepare Order"},
    {"name": "FM - 250 mL", "starting": 8700, "deducted": 1050, "current": 7650, "status": "Adequate Stock", "alert": "In Stock"},
]


def load_master_catalog() -> List[Dict[str, Any]]:
    """Load fallback product catalog from catalog.json or embedded minimal snapshot."""
    cat_file = os.path.join(os.path.dirname(__file__), "catalog.json")
    if os.path.exists(cat_file):
        try:
            with open(cat_file, "r", encoding="utf-8") as f:
                data = json.load(f)
                if isinstance(data, list) and data:
                    return data
        except Exception as exc:
            logger.warning("Failed to load catalog.json: %s", exc)
    return list(_FALLBACK_ITEMS)


def normalize_sku_token(value: str) -> str:
    return re.sub(r"[\s\-_/]", "", (value or "").lower())


def match_catalog_sku(text: str, catalog: List[Dict[str, Any]]) -> Optional[Dict[str, Any]]:
    """Precision SKU matcher preventing false positives across similar families/volumes."""
    clean_text = (text or "").strip().lower()
    if not clean_text or not catalog:
        return None

    sorted_cat = sorted(catalog, key=lambda p: len(p["name"]), reverse=True)

    # 1. Exact or direct substring match (longest SKU name first)
    for p in sorted_cat:
        if p["name"].lower() in clean_text:
            return p

    norm_text = normalize_sku_token(clean_text)

    # 2. Normalized exact equality (e.g. 'fm250ml' == 'FM - 250 mL')
    for p in sorted_cat:
        if normalize_sku_token(p["name"]) == norm_text:
            return p

    # 3. Family prefix + volume match (e.g. 'fm 250' -> fam: 'fm', vol: '250')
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

    # 4. Tokenized prefix + non-unit spec tokens (handles 'L 15 - 1000 mL', 'IM 500')
    for p in sorted_cat:
        parts = p["name"].split("-")
        prefix = re.sub(r"[^a-z0-9]", "", parts[0].lower())
        spec = parts[1].lower() if len(parts) > 1 else ""
        spec_tokens = [t for t in re.findall(r"[0-9]+|[a-z]+", spec) if t not in ("ml", "l")]
        if prefix and (norm_text.startswith(prefix) or re.search(rf"\b{re.escape(prefix)}", clean_text)):
            if spec_tokens and all(tok in norm_text for tok in spec_tokens):
                return p

    # 5. Descriptive variant match (e.g. 'fm pictures', 'rx box')
    if any(kw in clean_text for kw in ("picture", "pic", "label", "box")):
        for p in sorted_cat:
            p_lower = p["name"].lower()
            if "picture" in p_lower or "box" in p_lower:
                parts = re.findall(r"[a-z0-9]+", p_lower)
                if parts and re.search(rf"\b{re.escape(parts[0])}\b", clean_text):
                    return p

    # 6. Normalized substring match with volume safety check
    for p in sorted_cat:
        p_norm = normalize_sku_token(p["name"])
        p_norm_nounit = re.sub(r"(?:ml|l|mg|g)$", "", p_norm)
        if p_norm in norm_text or (len(p_norm_nounit) >= 3 and p_norm_nounit in norm_text) or (norm_text and norm_text in p_norm):
            if vol_match:
                p_vol = re.search(r"\b(\d{2,5})\b", p["name"])
                if p_vol and p_vol.group(1) != vol_match.group(1):
                    continue
            return p

    return None
