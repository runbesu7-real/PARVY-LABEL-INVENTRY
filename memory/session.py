"""Short-term session history manager for active LLM conversational flow."""

from __future__ import annotations

import json
from typing import Any, Dict, List, Optional
from memory.models import Message, Role


class SessionManager:
    """Manages active conversational session messages for LLM context assembly.

    Keeps track of:
    - Dedicated system prompt (pinned at index 0)
    - Active conversational turns (user inputs, assistant responses, tool events)
    """

    def __init__(self, session_id: str = "default_session", system_prompt: Optional[str] = None):
        self.session_id = session_id
        self._messages: List[Message] = []
        if system_prompt:
            self.set_system_prompt(system_prompt)

    @property
    def messages(self) -> List[Message]:
        """Return a shallow copy of the active message list."""
        return list(self._messages)

    def set_system_prompt(self, content: str, metadata: Optional[Dict[str, Any]] = None) -> Message:
        """Set or update the system prompt pinned at index 0."""
        sys_msg = Message(
            role=Role.SYSTEM.value,
            content=content,
            metadata=metadata or {"is_pinned": True},
        )
        if self._messages and self._messages[0].role == Role.SYSTEM.value:
            self._messages[0] = sys_msg
        else:
            self._messages.insert(0, sys_msg)
        return sys_msg

    def get_system_prompt(self) -> Optional[Message]:
        """Retrieve current system prompt if present."""
        if self._messages and self._messages[0].role == Role.SYSTEM.value:
            return self._messages[0]
        return None

    def add_user_message(self, content: str, metadata: Optional[Dict[str, Any]] = None) -> Message:
        """Append a user message to the active session."""
        msg = Message(
            role=Role.USER.value,
            content=content,
            metadata=metadata or {},
        )
        self._messages.append(msg)
        return msg

    def add_assistant_message(self, content: str, metadata: Optional[Dict[str, Any]] = None) -> Message:
        """Append an assistant response to the active session."""
        msg = Message(
            role=Role.ASSISTANT.value,
            content=content,
            metadata=metadata or {},
        )
        self._messages.append(msg)
        return msg

    def add_message(self, message: Message) -> None:
        """Append a generic message object. Preserves primary system prompt at index 0."""
        if message.role == Role.SYSTEM.value and (not self._messages or self._messages[0].role != Role.SYSTEM.value):
            self.set_system_prompt(message.content, message.metadata)
        else:
            self._messages.append(message)

    def get_api_payload(self) -> List[Dict[str, Any]]:
        """Format active message array for LLM completions (OpenAI/Anthropic/Gemini compatible)."""
        return [m.to_dict() for m in self._messages]

    def total_estimated_tokens(self) -> int:
        """Calculate total approximate tokens for all active messages in the session."""
        return sum(m.estimate_tokens() for m in self._messages)

    def count(self) -> int:
        """Total number of active messages in session."""
        return len(self._messages)

    def clear(self, keep_system_prompt: bool = True) -> None:
        """Clear active messages. Optionally preserves system prompt."""
        sys = self.get_system_prompt() if keep_system_prompt else None
        self._messages.clear()
        if sys:
            self._messages.append(sys)

    def load_from_messages(self, messages: List[Message], preserve_system: bool = True) -> None:
        """Replace current active list with provided messages."""
        current_sys = self.get_system_prompt() if preserve_system else None
        has_sys = bool(messages and messages[0].role == Role.SYSTEM.value)

        self._messages = list(messages)
        if current_sys and not has_sys:
            self._messages.insert(0, current_sys)

    def export_json(self, indent: int = 2) -> str:
        """Export session messages as JSON string."""
        data = [m.to_storage_dict() for m in self._messages]
        return json.dumps(data, indent=indent)

    def __len__(self) -> int:
        return len(self._messages)

    def __repr__(self) -> str:
        return f"<SessionManager id='{self.session_id}' messages={len(self._messages)} tokens~{self.total_estimated_tokens()}>"
