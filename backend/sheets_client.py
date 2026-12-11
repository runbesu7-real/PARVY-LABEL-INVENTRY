"""Google Sheets API v4 integration with incremental hash sync and batched cell updates."""

from __future__ import annotations

import hashlib
import json
import os
import re
from typing import Any, Dict, List, Optional, Sequence, Tuple

from backend.config import Settings
from backend.db import compute_row_hash, normalize_token

SCOPES = ["https://www.googleapis.com/auth/spreadsheets"]


def col_index_to_a1(col_idx_zero_based: int) -> str:
    """Convert 0-based column index to A1 column letters (0->A, 25->Z, 26->AA)."""
    n = col_idx_zero_based + 1
    letters = []
    while n > 0:
        n, rem = divmod(n - 1, 26)
        letters.append(chr(65 + rem))
    return "".join(reversed(letters))


def _quote_sheet_title(title: str) -> str:
    escaped = title.replace("'", "''")
    return f"'{escaped}'"


def _parse_int(value: Any) -> Optional[int]:
    if value is None:
        return None
    if isinstance(value, (int, float)):
        return int(value)
    cleaned = str(value).replace(",", "").strip()
    if not cleaned:
        return None
    if re.fullmatch(r"-?\d+", cleaned):
        return int(cleaned)
    return None


class GoogleSheetsClient:
    """Direct Google Sheets API v4 client preserving spreadsheet structure."""

    def __init__(self, settings: Settings, service: Any = None):
        self.settings = settings
        self._service = service

    @property
    def is_configured(self) -> bool:
        if self._service is not None and bool(self.settings.spreadsheet_id):
            return True
        if not self.settings.spreadsheet_id:
            return False
        has_sa = bool(self.settings.service_account_file and os.path.exists(self.settings.service_account_file))
        has_sa_json = bool(self.settings.service_account_json)
        has_oauth = bool(
            (self.settings.oauth_token_file and os.path.exists(self.settings.oauth_token_file))
            or (self.settings.oauth_credentials_file and os.path.exists(self.settings.oauth_credentials_file))
        )
        return has_sa or has_sa_json or has_oauth

    def _get_service(self) -> Any:
        if self._service is not None:
            return self._service
        if not self.settings.spreadsheet_id:
            raise RuntimeError("GOOGLE_SPREADSHEET_ID is not configured.")

        from googleapiclient.discovery import build

        creds = self._load_credentials()
        self._service = build("sheets", "v4", credentials=creds, cache_discovery=False)
        return self._service

    def _load_credentials(self) -> Any:
        if self.settings.service_account_file and os.path.exists(self.settings.service_account_file):
            from google.oauth2 import service_account

            return service_account.Credentials.from_service_account_file(
                self.settings.service_account_file,
                scopes=SCOPES,
            )

        if self.settings.service_account_json:
            from google.oauth2 import service_account

            info = json.loads(self.settings.service_account_json)
            return service_account.Credentials.from_service_account_info(info, scopes=SCOPES)

        from google.auth.transport.requests import Request
        from google.oauth2.credentials import Credentials

        creds: Optional[Credentials] = None
        if self.settings.oauth_token_file and os.path.exists(self.settings.oauth_token_file):
            creds = Credentials.from_authorized_user_file(self.settings.oauth_token_file, SCOPES)

        if creds and creds.valid:
            return creds
        if creds and creds.expired and creds.refresh_token:
            creds.refresh(Request())
            with open(self.settings.oauth_token_file, "w", encoding="utf-8") as f:
                f.write(creds.to_json())
            return creds

        if self.settings.oauth_credentials_file and os.path.exists(self.settings.oauth_credentials_file):
            from google_auth_oauthlib.flow import InstalledAppFlow

            flow = InstalledAppFlow.from_client_secrets_file(self.settings.oauth_credentials_file, SCOPES)
            creds = flow.run_local_server(port=0)
            with open(self.settings.oauth_token_file, "w", encoding="utf-8") as f:
                f.write(creds.to_json())
            return creds

        raise RuntimeError(
            "Google Sheets credentials missing. Set GOOGLE_SERVICE_ACCOUNT_FILE or GOOGLE_OAUTH_CREDENTIALS_FILE."
        )

    def _resolve_header_columns(self, rows: List[List[Any]]) -> Tuple[int, int, int, int]:
        """Find header row index and (batch_col, product_col, qty_col) without altering sheet layout."""
        batch_aliases = {
            normalize_token(self.settings.col_batch),
            "batch",
            "batchid",
            "batchno",
            "batchnumber",
            "lot",
            "lotno",
        }
        prod_aliases = {
            normalize_token(self.settings.col_product),
            "product",
            "productname",
            "item",
            "itemname",
            "sku",
        }
        qty_aliases = {
            normalize_token(self.settings.col_quantity),
            "availablelabels",
            "available",
            "remaininglabels",
            "remaining",
            "currentstock",
            "labelstock",
            "labels",
            "quantity",
            "qty",
            "stock",
        }

        for r_idx, row in enumerate(rows[:15]):
            b_col = p_col = q_col = -1
            for c_idx, cell in enumerate(row):
                norm = normalize_token(str(cell))
                if not norm:
                    continue
                if b_col == -1 and norm in batch_aliases:
                    b_col = c_idx
                elif p_col == -1 and norm in prod_aliases:
                    p_col = c_idx
                elif q_col == -1 and norm in qty_aliases:
                    q_col = c_idx
            if b_col != -1 and p_col != -1 and q_col != -1:
                return r_idx, b_col, p_col, q_col

        raise RuntimeError(
            f"Could not locate required headers ({self.settings.col_batch}, "
            f"{self.settings.col_product}, {self.settings.col_quantity}) in sheet '{self.settings.stock_sheet_name}'."
        )

    def fetch_stock_snapshot(self) -> Dict[str, Any]:
        """Read stock sheet values, map A1 cell coordinates, and compute deterministic content hash."""
        service = self._get_service()
        sheet_ref = _quote_sheet_title(self.settings.stock_sheet_name)
        resp = (
            service.spreadsheets()
            .values()
            .get(spreadsheetId=self.settings.spreadsheet_id, range=sheet_ref)
            .execute()
        )
        rows = resp.get("values", [])
        if not rows:
            return {"rows": [], "sheet_hash": hashlib.sha256(b"empty").hexdigest()}

        header_idx, b_col, p_col, q_col = self._resolve_header_columns(rows)
        qty_col_letter = col_index_to_a1(q_col)

        parsed_rows: List[Dict[str, Any]] = []
        hasher = hashlib.sha256()

        for idx in range(header_idx + 1, len(rows)):
            row = rows[idx]
            batch_id = str(row[b_col]).strip() if len(row) > b_col else ""
            product_name = str(row[p_col]).strip() if len(row) > p_col else ""
            raw_qty = row[q_col] if len(row) > q_col else ""

            if not batch_id and not product_name:
                continue
            if not batch_id or not product_name:
                continue

            qty_val = _parse_int(raw_qty)
            if qty_val is None:
                continue

            sheet_row_num = idx + 1  # 1-based sheet row
            cell_a1 = f"{qty_col_letter}{sheet_row_num}"
            r_hash = compute_row_hash(batch_id, product_name, qty_val)
            hasher.update(f"{sheet_row_num}:{r_hash}|".encode("utf-8"))

            parsed_rows.append(
                {
                    "batch_id": batch_id,
                    "product_name": product_name,
                    "available_labels": max(0, qty_val),
                    "sheet_row": sheet_row_num,
                    "qty_col_letter": qty_col_letter,
                    "sheet_cell_a1": cell_a1,
                    "raw_row_hash": r_hash,
                }
            )

        return {
            "rows": parsed_rows,
            "sheet_hash": hasher.hexdigest(),
        }

    def read_cells(self, cell_a1_list: Sequence[str]) -> Dict[str, Optional[int]]:
        """Read specific target cells via values.batchGet to avoid re-downloading the entire sheet."""
        unique_cells = list(dict.fromkeys(c for c in cell_a1_list if c))
        if not unique_cells:
            return {}

        service = self._get_service()
        sheet_prefix = _quote_sheet_title(self.settings.stock_sheet_name)
        ranges = [f"{sheet_prefix}!{c}" for c in unique_cells]
        resp = (
            service.spreadsheets()
            .values()
            .batchGet(spreadsheetId=self.settings.spreadsheet_id, ranges=ranges)
            .execute()
        )
        value_ranges = resp.get("valueRanges", [])
        result: Dict[str, Optional[int]] = {}
        for cell_a1, vr in zip(unique_cells, value_ranges):
            vals = vr.get("values", [])
            raw_val = vals[0][0] if vals and vals[0] else None
            result[cell_a1] = _parse_int(raw_val)
        return result

    def batch_update_cells(
        self,
        updates: Sequence[Tuple[str, int]],
    ) -> List[Dict[str, Any]]:
        """Update only target label quantity cells using chunked values.batchUpdate calls.

        Returns per-chunk outcome records so partial failures are accurately persisted.
        """
        if not updates:
            return []

        service = self._get_service()
        sheet_prefix = _quote_sheet_title(self.settings.stock_sheet_name)
        chunk_size = self.settings.sheets_batch_chunk_size
        chunk_results: List[Dict[str, Any]] = []

        for start in range(0, len(updates), chunk_size):
            chunk = updates[start : start + chunk_size]
            body = {
                "valueInputOption": "RAW",
                "data": [
                    {
                        "range": f"{sheet_prefix}!{cell_a1}",
                        "values": [[int(new_qty)]],
                    }
                    for cell_a1, new_qty in chunk
                ],
            }
            try:
                service.spreadsheets().values().batchUpdate(
                    spreadsheetId=self.settings.spreadsheet_id,
                    body=body,
                ).execute()
                chunk_results.append({"ok": True, "cells": [c for c, _ in chunk], "error": None})
            except Exception as exc:
                chunk_results.append({"ok": False, "cells": [c for c, _ in chunk], "error": str(exc)})

        return chunk_results

    def append_deduction_logs(self, rows: Sequence[List[Any]]) -> Optional[str]:
        """Optionally append audit log rows when GOOGLE_LOG_SHEET_NAME is configured."""
        if not self.settings.log_sheet_name or not rows:
            return None
        service = self._get_service()
        log_ref = _quote_sheet_title(self.settings.log_sheet_name)
        try:
            service.spreadsheets().values().append(
                spreadsheetId=self.settings.spreadsheet_id,
                range=f"{log_ref}!A1",
                valueInputOption="RAW",
                insertDataOption="INSERT_ROWS",
                body={"values": list(rows)},
            ).execute()
            return None
        except Exception as exc:
            return str(exc)
