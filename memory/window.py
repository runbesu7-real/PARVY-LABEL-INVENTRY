"""Context window pruning and sliding window implementation."""

from __future__ import annotations

from dataclasses import dataclass
from typing import Callable, List, Optional
from memory.models import Message, Role
from memory.session import SessionManager


@dataclass
class PruneResult:
    """Metadata result after a sliding window pruning operation."""

    pruned: bool
    messages_removed_count: int
    tokens_before: int
    tokens_after: int
    summary_injected: bool = False


class SlidingWindowPruner:
    """Sliding window context manager.

    Enforces bounds on active conversational turns:
    - Pins the System prompt at index 0.
    - Prunes oldest conversational turns (user/assistant) when exceeding max_messages or max_tokens.
    - Optionally creates a running conversation summary marker of pruned dialogue.
    """

    def __init__(
        self,
        max_messages: int = 20,
        max_tokens: int = 4000,
        preserve_system_prompt: bool = True,
        summarizer: Optional[Callable[[List[Message]], str]] = None,
    ):
        """Initialize the SlidingWindowPruner.

        Args:
            max_messages: Maximum total messages allowed in the active window (including system prompt).
            max_tokens: Approximate token ceiling across the entire active window.
            preserve_system_prompt: If True, always guarantees system prompt stays at index 0.
            summarizer: Optional callback accepting pruned messages and returning a summary string.
        """
        self.max_messages = max_messages
        self.max_tokens = max_tokens
        self.preserve_system_prompt = preserve_system_prompt
        self.summarizer = summarizer or self._default_summarizer

    def _default_summarizer(self, pruned_messages: List[Message]) -> str:
        """Lightweight default summarization placeholder."""
        topics = []
        for m in pruned_messages:
            snippet = m.content[:40].replace("\n", " ").strip()
            if snippet:
                topics.append(f"{m.role}: {snippet}...")
        sample = " | ".join(topics[:3])
        return f"[System Note: Earlier dialogue ({len(pruned_messages)} turns) pruned. Key topics: {sample}]"

    def prune_messages(self, messages: List[Message]) -> tuple[List[Message], PruneResult]:
        """Apply sliding window pruning to an arbitrary list of messages."""
        if not messages:
            return [], PruneResult(False, 0, 0, 0)

        initial_tokens = sum(m.estimate_tokens() for m in messages)
        has_system = messages[0].role == Role.SYSTEM.value if self.preserve_system_prompt else False
        system_msg: Optional[Message] = messages[0] if has_system else None
        conversation_turns: List[Message] = messages[1:] if has_system else list(messages)

        messages_to_prune: List[Message] = []

        # 1. Prune by max_messages threshold
        allowed_turns = self.max_messages - (1 if has_system else 0)
        allowed_turns = max(1, allowed_turns)

        while len(conversation_turns) > allowed_turns:
            removed = conversation_turns.pop(0)
            messages_to_prune.append(removed)

        # 2. Prune by max_tokens threshold
        def calculate_total_tokens(turns: List[Message]) -> int:
            sys_tok = system_msg.estimate_tokens() if system_msg else 0
            return sys_tok + sum(m.estimate_tokens() for m in turns)

        while conversation_turns and calculate_total_tokens(conversation_turns) > self.max_tokens:
            removed = conversation_turns.pop(0)
            messages_to_prune.append(removed)

        # 3. Optional summary insertion if any turns were pruned
        summary_injected = False
        if messages_to_prune and self.summarizer:
            summary_text = self.summarizer(messages_to_prune)
            if summary_text:
                summary_msg = Message(
                    role=Role.SYSTEM.value,
                    content=summary_text,
                    metadata={"is_prune_summary": True, "pruned_count": len(messages_to_prune)},
                )
                # Insert summary right after the main system prompt (or at top)
                conversation_turns.insert(0, summary_msg)
                summary_injected = True

        # 4. Reassemble output list
        result_messages: List[Message] = []
        if system_msg:
            result_messages.append(system_msg)
        result_messages.extend(conversation_turns)

        final_tokens = sum(m.estimate_tokens() for m in result_messages)
        result_meta = PruneResult(
            pruned=len(messages_to_prune) > 0,
            messages_removed_count=len(messages_to_prune),
            tokens_before=initial_tokens,
            tokens_after=final_tokens,
            summary_injected=summary_injected,
        )
        return result_messages, result_meta

    def prune(self, session: SessionManager) -> PruneResult:
        """Prune a SessionManager instance in-place."""
        pruned_list, meta = self.prune_messages(session.messages)
        if meta.pruned:
            session.load_from_messages(pruned_list, preserve_system=False)
        return meta
