"""Google Sheets Live Bridge for Parvy Pharma RDA Application.

Directly connects to Google Spreadsheet:
Spreadsheet ID: 1PsnSG2QzWWaBf8V7nYXviUGqhH4crNPCNlk15m5hfFU
- Master Tracker GID: 0 (Live 101 SKU stock balance & shortage radar)
- Batch Deduction Log GID: 975697915 (Historical transaction ledger)
- Google Apps Script Web App: For appending live deduction rows
"""

from __future__ import annotations

import csv
import datetime
import io
import json
import logging
import os
import re
import time
import urllib.parse
import urllib.request
from typing import Any, Dict, List, Optional

from inventory_catalog import load_master_catalog, match_catalog_sku

logger = logging.getLogger("sheets_bridge")

DEFAULT_SPREADSHEET_ID = "1PsnSG2QzWWaBf8V7nYXviUGqhH4crNPCNlk15m5hfFU"


class GoogleSheetsBridge:
    """Connects AI Agent to live Google Spreadsheet."""

    def __init__(
        self,
        spreadsheet_id: str = DEFAULT_SPREADSHEET_ID,
        apps_script_url: Optional[str] = None,
        cache_ttl_seconds: int = 120,
    ):
        self.spreadsheet_id = spreadsheet_id
        self.apps_script_url = apps_script_url or os.getenv("APPS_SCRIPT_URL", "")
        self.cache_ttl_seconds = cache_ttl_seconds

        self.master_csv_url = (
            f"https://docs.google.com/spreadsheets/d/{self.spreadsheet_id}/export?format=csv&gid=0"
        )
        self.deductions_csv_url = (
            f"https://docs.google.com/spreadsheets/d/{self.spreadsheet_id}/export?format=csv&gid=975697915"
        )

        self._cached_catalog: List[Dict[str, Any]] = []
        self._last_catalog_fetch: float = 0
        self._cached_deductions: List[Dict[str, Any]] = []
        self._last_deductions_fetch: float = 0

    # -------------------------------------------------------------
    # 1. Fetch Live 101 Master SKU Catalog
    # -------------------------------------------------------------

    def fetch_live_catalog(self, force_refresh: bool = False) -> List[Dict[str, Any]]:
        """Fetch real-time catalog records directly from Google Sheets Master Tracker."""
        now = time.time()
        if not force_refresh and self._cached_catalog and (now - self._last_catalog_fetch < self.cache_ttl_seconds):
            return self._cached_catalog

        try:
            req = urllib.request.Request(self.master_csv_url, headers={"User-Agent": "ParvyAI-Agent/2.0"})
            with urllib.request.urlopen(req, timeout=12) as response:
                content = response.read().decode("utf-8")

            reader = csv.reader(io.StringIO(content))
            rows = list(reader)

            # Locate header row containing 'Product Name'
            header_idx = -1
            prod_col = -1
            for idx, r in enumerate(rows[:10]):
                for c_idx, cell in enumerate(r):
                    if "product name" in cell.lower():
                        header_idx = idx
                        prod_col = c_idx
                        break
                if header_idx != -1:
                    break

            if header_idx == -1:
                header_idx = 3
                prod_col = 1

            products: List[Dict[str, Any]] = []
            for r in rows[header_idx + 1:]:
                if len(r) > prod_col and r[prod_col].strip():
                    name = r[prod_col].strip()
                    try:
                        starting = int(r[prod_col + 1].replace(",", "").strip() or "0")
                    except (IndexError, ValueError):
                        starting = 0
                    try:
                        deducted = int(r[prod_col + 2].replace(",", "").strip() or "0")
                    except (IndexError, ValueError):
                        deducted = 0
                    try:
                        current = int(r[prod_col + 3].replace(",", "").strip() or "0")
                    except (IndexError, ValueError):
                        current = 0

                    status = r[prod_col + 4].strip() if len(r) > prod_col + 4 and r[prod_col + 4].strip() else "Adequate Stock"
                    alert = r[prod_col + 5].strip() if len(r) > prod_col + 5 and r[prod_col + 5].strip() else "In Stock"

                    products.append({
                        "name": name,
                        "starting": starting,
                        "deducted": deducted,
                        "current": current,
                        "status": status,
                        "alert": alert,
                    })

            if products:
                self._cached_catalog = products
                self._last_catalog_fetch = now
                logger.info("Successfully fetched %d live SKUs from Google Sheet Master Tracker", len(products))
                return products

        except Exception as e:
            logger.error("Failed to fetch live master catalog from Google Sheets: %s", e)

        # Fallback to local catalog if network fetch fails
        if self._cached_catalog:
            return self._cached_catalog
        return self._get_fallback_catalog()

    # -------------------------------------------------------------
    # 2. Fetch Live Batch Deduction Log History
    # -------------------------------------------------------------

    def fetch_deduction_history(self, limit: int = 50, force_refresh: bool = False) -> List[Dict[str, Any]]:
        """Fetch live transaction log rows from Google Sheet 'Batch Deduction Log' tab."""
        now = time.time()
        if not force_refresh and self._cached_deductions and (now - self._last_deductions_fetch < self.cache_ttl_seconds):
            return self._cached_deductions[:limit]

        try:
            req = urllib.request.Request(self.deductions_csv_url, headers={"User-Agent": "ParvyAI-Agent/2.0"})
            with urllib.request.urlopen(req, timeout=12) as response:
                content = response.read().decode("utf-8")

            reader = csv.reader(io.StringIO(content))
            rows = list(reader)

            deductions: List[Dict[str, Any]] = []
            for r in rows[1:]:  # Skip CSV header
                if len(r) >= 4 and r[0].strip() and r[1].strip():
                    date_val = r[0].strip()
                    batch_val = r[1].strip()
                    prod_val = r[2].strip()
                    try:
                        qty_val = int(r[3].replace(",", "").strip() or "0")
                    except ValueError:
                        qty_val = 0
                    try:
                        rem_val = int(r[4].replace(",", "").strip() or "0") if len(r) > 4 else 0
                    except ValueError:
                        rem_val = 0
                    notes_val = r[5].strip() if len(r) > 5 else ""

                    deductions.append({
                        "date": date_val,
                        "batchId": batch_val,
                        "productName": prod_val,
                        "quantityDeducted": qty_val,
                        "remainingBalance": rem_val,
                        "operatorNotes": notes_val,
                    })

            # Sort latest first (assuming descending or append order)
            deductions.reverse()
            self._cached_deductions = deductions
            self._last_deductions_fetch = now
            return deductions[:limit]

        except Exception as e:
            logger.error("Failed to fetch live deductions history from Google Sheets: %s", e)
            return self._cached_deductions[:limit]

    # -------------------------------------------------------------
    # 3. Tactical Inventory Queries (Real-Time Sheet Data)
    # -------------------------------------------------------------

    def get_product_stock(self, sku_query: str) -> Dict[str, Any]:
        """Query real-time stock balance for a product from the live Google Sheet."""
        catalog = self.fetch_live_catalog()
        if not (sku_query or "").strip():
            return {"found": False, "message": "No product query provided."}
        matched = match_catalog_sku(sku_query, catalog)
        if matched:
            return {"found": True, **matched}
        return {"found": False, "message": f"SKU '{sku_query}' not recognized in live catalog."}

    def get_shortages(self) -> Dict[str, Any]:
        """Categorize live catalog into Critical, Low, and Monitor Stock tiers."""
        catalog = self.fetch_live_catalog()

        critical = [p for p in catalog if "critical" in p["status"].lower()]
        low = [p for p in catalog if "low" in p["status"].lower()]
        monitor = [p for p in catalog if "monitor" in p["status"].lower()]

        return {
            "totalSkus": len(catalog),
            "criticalCount": len(critical),
            "lowCount": len(low),
            "monitorCount": len(monitor),
            "criticalItems": critical,
            "lowItems": low,
            "monitorItems": monitor,
        }

    def search_products(self, query: str) -> List[Dict[str, Any]]:
        """Search products in live sheet catalog by keyword or volume."""
        catalog = self.fetch_live_catalog()
        clean = query.strip().lower()
        if not clean:
            return catalog[:20]
        return [p for p in catalog if clean in p["name"].lower()]

    def prepare_deduction(self, product_name: str, batch_id: str, quantity: int) -> Dict[str, Any]:
        """Validate deduction against live Google Sheet stock balance."""
        stock_info = self.get_product_stock(product_name)
        if not stock_info.get("found"):
            return {
                "readyToLog": False,
                "error": f"SKU '{product_name}' not found in live 101 catalog.",
                "code": "PRODUCT_NOT_FOUND",
            }

        clean_batch = re.sub(r"[^A-Za-z0-9\-]", "", batch_id).strip().upper()
        if not clean_batch:
            return {
                "readyToLog": False,
                "error": "Batch ID is mandatory for pharmaceutical deduction.",
                "code": "MISSING_BATCH_ID",
            }

        curr = stock_info["current"]
        if quantity <= 0:
            return {
                "readyToLog": False,
                "error": f"Deduction quantity must be a positive integer, received {quantity}.",
                "code": "INVALID_QUANTITY",
            }
        if quantity > curr:
            return {
                "readyToLog": False,
                "error": f"Insufficient stock: requested {quantity} units but only {curr} available in rack.",
                "code": "INSUFFICIENT_STOCK",
            }

        remaining = max(0, curr - quantity)
        today = datetime.date.today().strftime("%d-%m-%Y")

        return {
            "readyToLog": True,
            "productName": stock_info["name"],
            "batchId": clean_batch,
            "quantityDeducted": quantity,
            "currentStock": curr,
            "projectedRemaining": remaining,
            "stockStatus": stock_info["status"],
            "date": today,
        }

    # -------------------------------------------------------------
    # 4. Write Deduction to Google Apps Script Web App
    # -------------------------------------------------------------

    def record_deduction_to_sheet(
        self,
        product_name: str,
        batch_id: str,
        quantity: int,
        operator_notes: str = "",
        idempotency_key: str = "",
    ) -> Dict[str, Any]:
        """Send deduction row (batchId, productName, quantityDeducted only) to Google Apps Script Web App."""
        clean_batch = re.sub(r"[^A-Za-z0-9\-]", "", batch_id).strip().upper()
        if not clean_batch:
            return {
                "success": False,
                "synced": False,
                "message": "Batch ID is required and cannot be empty.",
            }

        payload: Dict[str, Any] = {
            "action": "record",
            "batchId": clean_batch,
            "productName": product_name,
            "quantityDeducted": quantity,
        }
        if operator_notes.strip():
            payload["operatorNotes"] = operator_notes.strip()
        if idempotency_key.strip():
            payload["idempotencyKey"] = idempotency_key.strip()

        # If Apps Script URL is configured, execute live HTTP POST
        if self.apps_script_url and self.apps_script_url.startswith("https://script.google.com/macros/s/"):
            try:
                data_bytes = json.dumps(payload).encode("utf-8")
                req = urllib.request.Request(
                    self.apps_script_url,
                    data=data_bytes,
                    headers={"Content-Type": "application/json", "User-Agent": "ParvyAI-Agent/2.0"},
                    method="POST",
                )
                with urllib.request.urlopen(req, timeout=25) as response:
                    res_body = response.read().decode("utf-8")
                    res_json = json.loads(res_body)

                # Invalidate cached catalog so next read reflects newly subtracted stock
                self._last_catalog_fetch = 0
                ok = res_json.get("status") == "success"
                return {
                    "success": ok,
                    "synced": ok,
                    "message": res_json.get("message") or (
                        "Deduction logged directly to Google Sheet!"
                        if ok
                        else "Google Apps Script rejected deduction."
                    ),
                    "entry": payload,
                    "googleResponse": res_json,
                }
            except Exception as e:
                logger.error("Error posting deduction to Apps Script: %s", e)
                return {
                    "success": False,
                    "synced": False,
                    "message": f"Apps Script sync failed: {e}",
                    "entry": payload,
                }

        # Fallback if no Apps Script Web App URL is provided
        return {
            "success": True,
            "synced": False,
            "message": "Prepared and validated. Ready to sync when Apps Script Web App URL is connected.",
            "entry": payload,
        }

    # -------------------------------------------------------------
    # 5. Fallback Catalog
    # -------------------------------------------------------------

    def _get_fallback_catalog(self) -> List[Dict[str, Any]]:
        """Embedded fallback in case network connection to Google Sheet is temporarily lost."""
        return load_master_catalog()
