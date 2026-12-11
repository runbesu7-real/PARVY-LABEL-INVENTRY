"""Environment-driven settings for the Batch Label Deduction Agent."""

from __future__ import annotations

import os
from dataclasses import dataclass
from dotenv import load_dotenv

load_dotenv()


@dataclass(frozen=True)
class Settings:
    spreadsheet_id: str
    stock_sheet_name: str
    log_sheet_name: str
    service_account_file: str
    service_account_json: str
    oauth_credentials_file: str
    oauth_token_file: str
    col_batch: str
    col_product: str
    col_quantity: str
    gemini_api_key: str
    gemini_ocr_model: str
    duckdb_path: str
    sync_ttl_seconds: int
    sheets_batch_chunk_size: int
    host: str
    port: int


def load_settings() -> Settings:
    """Load runtime configuration from environment variables."""
    return Settings(
        spreadsheet_id=os.getenv("GOOGLE_SPREADSHEET_ID", "").strip(),
        stock_sheet_name=os.getenv("GOOGLE_STOCK_SHEET_NAME", "Stock").strip() or "Stock",
        log_sheet_name=os.getenv("GOOGLE_LOG_SHEET_NAME", "").strip(),
        service_account_file=os.getenv("GOOGLE_SERVICE_ACCOUNT_FILE", "").strip(),
        service_account_json=os.getenv("GOOGLE_SERVICE_ACCOUNT_JSON", "").strip(),
        oauth_credentials_file=os.getenv("GOOGLE_OAUTH_CREDENTIALS_FILE", "").strip(),
        oauth_token_file=os.getenv("GOOGLE_OAUTH_TOKEN_FILE", "token.json").strip() or "token.json",
        col_batch=os.getenv("SHEET_COL_BATCH", "Batch").strip() or "Batch",
        col_product=os.getenv("SHEET_COL_PRODUCT", "Product").strip() or "Product",
        col_quantity=os.getenv("SHEET_COL_QUANTITY", "Available Labels").strip() or "Available Labels",
        gemini_api_key=os.getenv("GEMINI_API_KEY", "").strip(),
        gemini_ocr_model=os.getenv("GEMINI_OCR_MODEL", "gemini-4-hydrogen").strip() or "gemini-4-hydrogen",
        duckdb_path=os.getenv("DUCKDB_PATH", "operations.duckdb").strip() or "operations.duckdb",
        sync_ttl_seconds=max(0, int(os.getenv("SYNC_TTL_SECONDS", "30") or "30")),
        sheets_batch_chunk_size=max(1, int(os.getenv("SHEETS_BATCH_CHUNK_SIZE", "500") or "500")),
        host=os.getenv("HOST", "127.0.0.1").strip() or "127.0.0.1",
        port=int(os.getenv("PORT", "8000") or "8000"),
    )
