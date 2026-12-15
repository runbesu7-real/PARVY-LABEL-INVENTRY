"""FastAPI application for the Batch Label Deduction Operations Agent."""

from __future__ import annotations

import asyncio
from contextlib import asynccontextmanager
from pathlib import Path
from typing import Any, Optional

from fastapi import FastAPI, File, HTTPException, Query, Request, UploadFile
from fastapi.responses import FileResponse
from fastapi.staticfiles import StaticFiles

from backend.cognitive_agent import CognitiveAgent
from backend.config import Settings, load_settings
from backend.db import DuckDBStore
from backend.deduction_engine import DeductionEngine
from backend.models import (
    AgentChatRequest,
    AgentChatResponse,
    ConfirmResponseView,
    ConfirmSlipRequest,
    DashboardSummaryView,
    SlipSummaryView,
    SyncResultView,
    ValidateSlipRequest,
)
from backend.ocr import SlipOCRService
from backend.sheets_client import GoogleSheetsClient

STATIC_DIR = Path(__file__).resolve().parent / "static"


def create_app(
    settings: Optional[Settings] = None,
    db: Optional[DuckDBStore] = None,
    sheets: Optional[GoogleSheetsClient] = None,
    ocr: Optional[SlipOCRService] = None,
    agent_client: Any = None,
) -> FastAPI:
    """Create and wire the FastAPI operations app (dependency-injectable for testing)."""
    cfg = settings or load_settings()

    @asynccontextmanager
    async def lifespan(app: FastAPI):
        store = db or DuckDBStore(cfg.duckdb_path)
        sheets_client = sheets or GoogleSheetsClient(cfg)
        ocr_service = ocr or SlipOCRService(cfg)
        engine = DeductionEngine(cfg, store, sheets_client, ocr_service)
        cognitive_agent = CognitiveAgent(cfg, store, engine, client=agent_client)

        app.state.settings = cfg
        app.state.db = store
        app.state.sheets = sheets_client
        app.state.ocr = ocr_service
        app.state.engine = engine
        app.state.cognitive_agent = cognitive_agent

        bg_sync_task: Optional[asyncio.Task[Any]] = None
        if sheets_client.is_configured:
            async def _safe_startup_sync() -> None:
                try:
                    await engine.sync_stock(force=False)
                except Exception:
                    pass

            try:
                metrics = await asyncio.to_thread(store.get_dashboard_metrics)
                if metrics["total_stock_rows"] == 0:
                    await engine.sync_stock(force=False)
                else:
                    bg_sync_task = asyncio.create_task(_safe_startup_sync())
            except Exception:
                # Non-fatal on startup; dashboard displays exact sync state
                pass

        yield

        if bg_sync_task is not None and not bg_sync_task.done():
            bg_sync_task.cancel()
            try:
                await bg_sync_task
            except (asyncio.CancelledError, Exception):
                pass

        if db is None:
            store.close()

    app = FastAPI(
        title="Batch Label Deduction Agent",
        version="1.0.0",
        lifespan=lifespan,
    )

    if STATIC_DIR.exists():
        app.mount("/static", StaticFiles(directory=str(STATIC_DIR)), name="static")

    def _engine(request: Request) -> DeductionEngine:
        return request.app.state.engine

    def _db(request: Request) -> DuckDBStore:
        return request.app.state.db

    @app.get("/", include_in_schema=False)
    async def index() -> FileResponse:
        index_path = STATIC_DIR / "index.html"
        if not index_path.exists():
            raise HTTPException(status_code=404, detail="Dashboard UI not found.")
        return FileResponse(str(index_path))

    @app.get("/api/health")
    async def health(request: Request):
        eng = _engine(request)
        metrics = await asyncio.to_thread(eng.db.get_dashboard_metrics)
        return {
            "status": "ok",
            "sheets_configured": eng.sheets.is_configured,
            "ocr_configured": eng.ocr.is_configured,
            "total_stock_rows": metrics["total_stock_rows"],
            "pending_sync_count": metrics["pending_sync_count"],
            "last_sync_time": metrics["last_sync_time"],
        }

    @app.get("/api/dashboard", response_model=DashboardSummaryView)
    async def dashboard(
        request: Request,
        slip_id: Optional[str] = Query(default=None),
    ) -> DashboardSummaryView:
        return await _engine(request).get_dashboard(active_slip_id=slip_id)

    @app.post("/api/sync", response_model=SyncResultView)
    async def sync_now(
        request: Request,
        force: bool = Query(default=False),
    ) -> SyncResultView:
        try:
            return await _engine(request).sync_stock(force=force)
        except Exception as exc:
            raise HTTPException(status_code=502, detail=str(exc)) from exc

    @app.get("/api/stock")
    async def search_stock(
        request: Request,
        q: str = Query(default=""),
        limit: int = Query(default=200, ge=1, le=2000),
    ):
        rows = await asyncio.to_thread(_db(request).search_stock, q, limit)
        return {"count": len(rows), "items": rows}

    @app.get("/api/history")
    async def search_history(
        request: Request,
        q: str = Query(default=""),
        limit: int = Query(default=100, ge=1, le=1000),
    ):
        rows = await asyncio.to_thread(_db(request).search_history, q, limit)
        return {"count": len(rows), "items": rows}

    @app.post("/api/slips/upload", response_model=SlipSummaryView)
    async def upload_slip(
        request: Request,
        file: UploadFile = File(...),
    ) -> SlipSummaryView:
        image_bytes = await file.read()
        try:
            return await _engine(request).ingest_slip(
                image_bytes=image_bytes,
                filename=file.filename,
                mime_type=file.content_type or "image/jpeg",
            )
        except ValueError as exc:
            raise HTTPException(status_code=400, detail=str(exc)) from exc
        except RuntimeError as exc:
            raise HTTPException(status_code=503, detail=str(exc)) from exc

    @app.get("/api/slips/{slip_id}", response_model=SlipSummaryView)
    async def get_slip(request: Request, slip_id: str) -> SlipSummaryView:
        try:
            eng = _engine(request)
            slip = await asyncio.to_thread(eng.db.get_slip, slip_id)
            if not slip:
                raise KeyError(f"Slip '{slip_id}' not found.")
            return await asyncio.to_thread(
                eng._build_slip_summary,
                slip,
                messages=[slip["status_message"]] if slip.get("status_message") else [],
            )
        except KeyError as exc:
            raise HTTPException(status_code=404, detail=str(exc)) from exc

    @app.post("/api/slips/{slip_id}/validate", response_model=SlipSummaryView)
    async def validate_slip(
        request: Request,
        slip_id: str,
        body: ValidateSlipRequest,
    ) -> SlipSummaryView:
        try:
            return await _engine(request).validate_slip(slip_id, edits=body.entries)
        except KeyError as exc:
            raise HTTPException(status_code=404, detail=str(exc)) from exc
        except ValueError as exc:
            raise HTTPException(status_code=400, detail=str(exc)) from exc

    @app.post("/api/slips/{slip_id}/confirm", response_model=ConfirmResponseView)
    async def confirm_slip(
        request: Request,
        slip_id: str,
        body: Optional[ConfirmSlipRequest] = None,
    ) -> ConfirmResponseView:
        try:
            edits = body.entries if body else None
            return await _engine(request).confirm_slip(slip_id, edits=edits)
        except KeyError as exc:
            raise HTTPException(status_code=404, detail=str(exc)) from exc
        except ValueError as exc:
            raise HTTPException(status_code=400, detail=str(exc)) from exc
        except RuntimeError as exc:
            raise HTTPException(status_code=503, detail=str(exc)) from exc

    @app.post("/api/slips/{slip_id}/retry-sync")
    async def retry_sync(request: Request, slip_id: str):
        try:
            return await _engine(request).reconcile_and_retry(slip_id=slip_id)
        except Exception as exc:
            raise HTTPException(status_code=502, detail=str(exc)) from exc

    @app.post("/api/sync/reconcile")
    async def reconcile_all(request: Request):
        try:
            return await _engine(request).reconcile_and_retry(slip_id=None)
        except Exception as exc:
            raise HTTPException(status_code=502, detail=str(exc)) from exc

    @app.post("/api/agent/chat", response_model=AgentChatResponse)
    async def agent_chat(request: Request, body: AgentChatRequest) -> AgentChatResponse:
        agent: CognitiveAgent = request.app.state.cognitive_agent
        try:
            return await agent.chat(body.message, session_id=body.session_id)
        except ValueError as exc:
            raise HTTPException(status_code=400, detail=str(exc)) from exc
        except RuntimeError as exc:
            raise HTTPException(status_code=503, detail=str(exc)) from exc

    @app.get("/api/agent/memories")
    async def agent_memories(request: Request, q: str = Query(default="")):
        store = _db(request)
        semantic = await asyncio.to_thread(store.get_semantic_memories, q, 30)
        episodic = await asyncio.to_thread(store.get_episodic_memories, 15)
        return {"semantic": semantic, "episodic": episodic}

    @app.delete("/api/agent/memories/{mem_key}")
    async def delete_agent_memory(request: Request, mem_key: str):
        deleted = await asyncio.to_thread(_db(request).delete_semantic_memory, mem_key)
        if not deleted:
            raise HTTPException(status_code=404, detail=f"Memory '{mem_key}' not found.")
        return {"deleted": True, "mem_key": mem_key}

    return app


app = create_app()
