"""Long-term persistence and fact storage using SQLite."""

from __future__ import annotations

import json
import sqlite3
from contextlib import contextmanager
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Dict, Generator, List, Optional
from memory.models import Message, UserFact


class DatabaseManager:
    """Manages SQLite storage for chat history and persistent user facts."""

    def __init__(self, db_path: str = "agent_memory.db"):
        self.db_path = Path(db_path)
        self._init_db()

    @contextmanager
    def _get_connection(self) -> Generator[sqlite3.Connection, None, None]:
        """Provide a transactional SQLite database connection."""
        conn = sqlite3.connect(self.db_path, check_same_thread=False)
        conn.row_factory = sqlite3.Row
        conn.execute("PRAGMA journal_mode=WAL;")
        conn.execute("PRAGMA foreign_keys=ON;")
        try:
            yield conn
            conn.commit()
        except Exception:
            conn.rollback()
            raise
        finally:
            conn.close()

    def _init_db(self) -> None:
        """Create necessary tables and indices if they do not exist."""
        with self._get_connection() as conn:
            conn.executescript(
                """
                CREATE TABLE IF NOT EXISTS chat_history (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    session_id TEXT NOT NULL,
                    user_id TEXT NOT NULL,
                    role TEXT NOT NULL,
                    content TEXT NOT NULL,
                    name TEXT,
                    metadata_json TEXT DEFAULT '{}',
                    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
                );

                CREATE INDEX IF NOT EXISTS idx_chat_session ON chat_history (session_id, created_at);
                CREATE INDEX IF NOT EXISTS idx_chat_user ON chat_history (user_id);

                CREATE TABLE IF NOT EXISTS user_facts (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    user_id TEXT NOT NULL,
                    key TEXT NOT NULL,
                    value TEXT NOT NULL,
                    category TEXT DEFAULT 'general',
                    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
                    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
                    UNIQUE(user_id, key)
                );

                CREATE INDEX IF NOT EXISTS idx_facts_user ON user_facts (user_id, category);

                CREATE TABLE IF NOT EXISTS conversation_states (
                    conversation_id TEXT NOT NULL,
                    user_id TEXT NOT NULL,
                    active_intent TEXT,
                    pending_action TEXT,
                    product_name TEXT,
                    batch_id TEXT,
                    quantity INTEGER,
                    operator_notes TEXT,
                    awaiting_field TEXT,
                    awaiting_confirmation INTEGER DEFAULT 0,
                    confirmation_token TEXT,
                    idempotency_key TEXT,
                    last_updated TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
                    PRIMARY KEY(conversation_id, user_id)
                );
                """
            )

    # -------------------------------------------------------------
    # User Fact Operations (Semantic Long-Term Memory)
    # -------------------------------------------------------------

    def save_fact(
        self,
        user_id: str,
        key: str,
        value: str,
        category: str = "general",
    ) -> UserFact:
        """Upsert a user preference, profile datum, or behavioral rule."""
        now_iso = datetime.now(timezone.utc).isoformat()
        clean_key = key.strip().lower()
        clean_val = value.strip()

        with self._get_connection() as conn:
            conn.execute(
                """
                INSERT INTO user_facts (user_id, key, value, category, created_at, updated_at)
                VALUES (?, ?, ?, ?, ?, ?)
                ON CONFLICT(user_id, key) DO UPDATE SET
                    value = excluded.value,
                    category = excluded.category,
                    updated_at = excluded.updated_at
                """,
                (user_id, clean_key, clean_val, category, now_iso, now_iso),
            )

        return UserFact(
            user_id=user_id,
            key=clean_key,
            value=clean_val,
            category=category,
            updated_at=datetime.fromisoformat(now_iso),
        )

    def get_facts(self, user_id: str, category: Optional[str] = None) -> List[UserFact]:
        """Fetch all stored facts for a user, optionally filtered by category."""
        with self._get_connection() as conn:
            if category:
                rows = conn.execute(
                    "SELECT user_id, key, value, category, updated_at FROM user_facts WHERE user_id = ? AND category = ? ORDER BY key ASC",
                    (user_id, category),
                ).fetchall()
            else:
                rows = conn.execute(
                    "SELECT user_id, key, value, category, updated_at FROM user_facts WHERE user_id = ? ORDER BY category, key ASC",
                    (user_id,),
                ).fetchall()

            facts: List[UserFact] = []
            for r in rows:
                ts = datetime.fromisoformat(r["updated_at"]) if r["updated_at"] else datetime.now(timezone.utc)
                facts.append(
                    UserFact(
                        user_id=r["user_id"],
                        key=r["key"],
                        value=r["value"],
                        category=r["category"],
                        updated_at=ts,
                    )
                )
            return facts

    def get_fact(self, user_id: str, key: str) -> Optional[UserFact]:
        """Fetch a specific fact key for a user."""
        with self._get_connection() as conn:
            row = conn.execute(
                "SELECT user_id, key, value, category, updated_at FROM user_facts WHERE user_id = ? AND key = ?",
                (user_id, key.strip().lower()),
            ).fetchone()
            if not row:
                return None
            ts = datetime.fromisoformat(row["updated_at"]) if row["updated_at"] else datetime.now(timezone.utc)
            return UserFact(
                user_id=row["user_id"],
                key=row["key"],
                value=row["value"],
                category=row["category"],
                updated_at=ts,
            )

    def delete_fact(self, user_id: str, key: str) -> bool:
        """Remove a fact key for a user."""
        with self._get_connection() as conn:
            cursor = conn.execute(
                "DELETE FROM user_facts WHERE user_id = ? AND key = ?",
                (user_id, key.strip().lower()),
            )
            return cursor.rowcount > 0

    # -------------------------------------------------------------
    # Chat History Operations (Persistent Session Logs)
    # -------------------------------------------------------------

    def save_chat_message(self, session_id: str, user_id: str, message: Message) -> int:
        """Persist a single chat message record."""
        meta_json = json.dumps(message.metadata or {})
        ts_iso = message.timestamp.isoformat()

        with self._get_connection() as conn:
            cursor = conn.execute(
                """
                INSERT INTO chat_history (session_id, user_id, role, content, name, metadata_json, created_at)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """,
                (session_id, user_id, message.role, message.content, message.name, meta_json, ts_iso),
            )
            return cursor.lastrowid or 0

    def save_chat_messages(self, session_id: str, user_id: str, messages: List[Message]) -> int:
        """Persist multiple chat messages in a single transaction."""
        if not messages:
            return 0
        records = [
            (
                session_id,
                user_id,
                m.role,
                m.content,
                m.name,
                json.dumps(m.metadata or {}),
                m.timestamp.isoformat(),
            )
            for m in messages
        ]
        with self._get_connection() as conn:
            cursor = conn.executemany(
                """
                INSERT INTO chat_history (session_id, user_id, role, content, name, metadata_json, created_at)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """,
                records,
            )
            return cursor.rowcount

    def load_session_history(
        self,
        session_id: str,
        limit: Optional[int] = None,
    ) -> List[Message]:
        """Load conversation log for a specific session on startup."""
        query = "SELECT role, content, name, metadata_json, created_at FROM chat_history WHERE session_id = ? ORDER BY id ASC"
        params: List[Any] = [session_id]
        if limit is not None:
            # When limit is applied, fetch the most recent turns
            query = (
                "SELECT role, content, name, metadata_json, created_at FROM ("
                "  SELECT id, role, content, name, metadata_json, created_at FROM chat_history WHERE session_id = ? ORDER BY id DESC LIMIT ?"
                ") sub ORDER BY id ASC"
            )
            params.append(limit)

        with self._get_connection() as conn:
            rows = conn.execute(query, params).fetchall()

            messages: List[Message] = []
            for r in rows:
                meta = {}
                if r["metadata_json"]:
                    try:
                        meta = json.loads(r["metadata_json"])
                    except Exception:
                        meta = {}
                ts = datetime.fromisoformat(r["created_at"]) if r["created_at"] else datetime.now(timezone.utc)
                messages.append(
                    Message(
                        role=r["role"],
                        content=r["content"],
                        name=r["name"],
                        metadata=meta,
                        timestamp=ts,
                    )
                )
            return messages

    def get_user_sessions(self, user_id: str) -> List[str]:
        """List distinct session IDs associated with a user."""
        with self._get_connection() as conn:
            rows = conn.execute(
                "SELECT DISTINCT session_id FROM chat_history WHERE user_id = ? ORDER BY created_at DESC",
                (user_id,),
            ).fetchall()
            return [r["session_id"] for r in rows]

    def clear_session(self, session_id: str) -> int:
        """Purge all logs for a specific session."""
        with self._get_connection() as conn:
            cursor = conn.execute("DELETE FROM chat_history WHERE session_id = ?", (session_id,))
            return cursor.rowcount

    # -------------------------------------------------------------
    # Conversation State Operations (Multi-Turn Operational Memory)
    # -------------------------------------------------------------

    def save_conversation_state(self, state: Dict[str, Any]) -> None:
        """Persist or update multi-turn conversation state."""
        conv_id = state.get("conversation_id", "default")
        user_id = state.get("user_id", "default")
        now_iso = datetime.now(timezone.utc).isoformat()

        with self._get_connection() as conn:
            conn.execute(
                """
                INSERT INTO conversation_states (
                    conversation_id, user_id, active_intent, pending_action,
                    product_name, batch_id, quantity, operator_notes,
                    awaiting_field, awaiting_confirmation, confirmation_token,
                    idempotency_key, last_updated
                )
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(conversation_id, user_id) DO UPDATE SET
                    active_intent = excluded.active_intent,
                    pending_action = excluded.pending_action,
                    product_name = excluded.product_name,
                    batch_id = excluded.batch_id,
                    quantity = excluded.quantity,
                    operator_notes = excluded.operator_notes,
                    awaiting_field = excluded.awaiting_field,
                    awaiting_confirmation = excluded.awaiting_confirmation,
                    confirmation_token = excluded.confirmation_token,
                    idempotency_key = excluded.idempotency_key,
                    last_updated = excluded.last_updated
                """,
                (
                    conv_id,
                    user_id,
                    state.get("active_intent"),
                    state.get("pending_action"),
                    state.get("product_name"),
                    state.get("batch_id"),
                    state.get("quantity"),
                    state.get("operator_notes"),
                    state.get("awaiting_field"),
                    1 if state.get("awaiting_confirmation") else 0,
                    state.get("confirmation_token"),
                    state.get("idempotency_key"),
                    now_iso,
                ),
            )

    def get_conversation_state(self, conversation_id: str, user_id: str) -> Optional[Dict[str, Any]]:
        """Retrieve multi-turn conversation state for a specific session and user."""
        with self._get_connection() as conn:
            row = conn.execute(
                """
                SELECT conversation_id, user_id, active_intent, pending_action,
                       product_name, batch_id, quantity, operator_notes,
                       awaiting_field, awaiting_confirmation, confirmation_token,
                       idempotency_key, last_updated
                FROM conversation_states
                WHERE conversation_id = ? AND user_id = ?
                """,
                (conversation_id, user_id),
            ).fetchone()
            if not row:
                return None
            return {
                "conversation_id": row["conversation_id"],
                "user_id": row["user_id"],
                "active_intent": row["active_intent"],
                "pending_action": row["pending_action"],
                "product_name": row["product_name"],
                "batch_id": row["batch_id"],
                "quantity": row["quantity"],
                "operator_notes": row["operator_notes"],
                "awaiting_field": row["awaiting_field"],
                "awaiting_confirmation": bool(row["awaiting_confirmation"]),
                "confirmation_token": row["confirmation_token"],
                "idempotency_key": row["idempotency_key"],
                "last_updated": row["last_updated"],
            }

    def clear_conversation_state(self, conversation_id: str, user_id: str) -> bool:
        """Clear conversation state when finished or cancelled."""
        with self._get_connection() as conn:
            cursor = conn.execute(
                "DELETE FROM conversation_states WHERE conversation_id = ? AND user_id = ?",
                (conversation_id, user_id),
            )
            return cursor.rowcount > 0
