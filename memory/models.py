"""Data models and type definitions for multi-layered agent memory."""

from __future__ import annotations

import json
from dataclasses import dataclass, field
from datetime import datetime, timezone
from enum import Enum
from typing import Any, Dict, Optional


class Role(str, Enum):
    """Standard message roles across LLM providers."""

    SYSTEM = "system"
    USER = "user"
    ASSISTANT = "assistant"
    TOOL = "tool"


@dataclass
class Message:
    """Represents a single conversational turn in memory."""

    role: str
    content: str
    name: Optional[str] = None
    metadata: Dict[str, Any] = field(default_factory=dict)
    timestamp: datetime = field(default_factory=lambda: datetime.now(timezone.utc))

    def to_dict(self) -> Dict[str, Any]:
        """Convert to standard OpenAI/Gemini/Anthropic-compatible payload dictionary."""
        payload: Dict[str, Any] = {
            "role": self.role,
            "content": self.content,
        }
        if self.name:
            payload["name"] = self.name
        return payload

    def to_storage_dict(self) -> Dict[str, Any]:
        """Convert to full representation for database and serialization."""
        return {
            "role": self.role,
            "content": self.content,
            "name": self.name,
            "metadata": self.metadata,
            "timestamp": self.timestamp.isoformat(),
        }

    @classmethod
    def from_dict(cls, data: Dict[str, Any]) -> Message:
        """Create a Message from a dictionary."""
        ts_raw = data.get("timestamp")
        if isinstance(ts_raw, str):
            try:
                timestamp = datetime.fromisoformat(ts_raw)
            except ValueError:
                timestamp = datetime.now(timezone.utc)
        elif isinstance(ts_raw, datetime):
            timestamp = ts_raw
        else:
            timestamp = datetime.now(timezone.utc)

        metadata = data.get("metadata", {})
        if isinstance(metadata, str):
            try:
                metadata = json.loads(metadata)
            except Exception:
                metadata = {}

        return cls(
            role=str(data.get("role", Role.USER.value)),
            content=str(data.get("content", "")),
            name=data.get("name"),
            metadata=metadata if isinstance(metadata, dict) else {},
            timestamp=timestamp,
        )

    def estimate_tokens(self) -> int:
        """Estimate token count using the standard ~4 characters per token heuristic."""
        # Baseline overhead per message formatting: role, delimiters (~4 tokens)
        char_count = len(self.content) + len(self.role)
        if self.name:
            char_count += len(self.name)
        return max(1, (char_count // 4) + 4)


@dataclass
class UserFact:
    """Represents an item of long-term semantic knowledge or preference about a user."""

    user_id: str
    key: str
    value: str
    category: str = "general"
    updated_at: datetime = field(default_factory=lambda: datetime.now(timezone.utc))

    def to_dict(self) -> Dict[str, Any]:
        return {
            "user_id": self.user_id,
            "key": self.key,
            "value": self.value,
            "category": self.category,
            "updated_at": self.updated_at.isoformat(),
        }
