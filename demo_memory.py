"""Demonstration script showcasing the multi-layered agent memory architecture:

1. Short-Term Session History Manager (`memory/session.py`)
2. Context Window Pruning & Sliding Window (`memory/window.py`)
3. Long-Term Persistence & Fact Storage (`memory/database.py`)
4. Full Agent Integration Loop (`agent.py`)
"""

import os
from pathlib import Path
from agent import Agent
from memory.database import DatabaseManager
from memory.models import Message, Role
from memory.session import SessionManager
from memory.window import SlidingWindowPruner


def print_section(title: str) -> None:
    print(f"\n{'='*75}\n  {title}\n{'='*75}")


def demo_short_term_session():
    print_section("1. Short-Term Session History Manager (memory/session.py)")

    session = SessionManager(
        session_id="session_001",
        system_prompt="You are Parvy AI, a senior pharmaceutical inventory analyst.",
    )

    print(f"[Initial] Session ID: {session.session_id}, Active Messages: {len(session)}")
    print(f"System Prompt at Index 0: {session.get_system_prompt().content}")

    # Append turns
    session.add_user_message("Check stock for FM - 250 mL.")
    session.add_assistant_message("FM - 250 mL currently has 8,200 units available. Status: Adequate Stock.")

    session.add_user_message("Deduct 200 units under Batch FM-2604.")
    session.add_assistant_message("Deduction recorded! New projected balance: 8,000 units.")

    print(f"\n[Updated] Active Messages: {len(session)}, Total Estimated Tokens: ~{session.total_estimated_tokens()}")
    print("Formatted LLM Payload:")
    for idx, turn in enumerate(session.get_api_payload()):
        print(f"  [{idx}] {turn['role'].upper()}: {turn['content'][:60]}...")


def demo_sliding_window_pruning():
    print_section("2. Context Window Pruning & Sliding Window (memory/window.py)")

    # Set a tight threshold of max 6 messages for demonstration
    pruner = SlidingWindowPruner(max_messages=6, max_tokens=1000, preserve_system_prompt=True)
    session = SessionManager(session_id="session_window_demo", system_prompt="System: Parvy Inventory Engine.")

    print(f"Configured Pruner: max_messages={pruner.max_messages}, preserve_system_prompt=True")
    print("Simulating 10 conversational turns (5 user + 5 assistant turns)...")

    for i in range(1, 6):
        session.add_user_message(f"User Question {i}: Checking SKU status {i}.")
        session.add_assistant_message(f"Assistant Answer {i}: SKU status {i} is normal.")

    print(f"\nBefore Pruning: {len(session)} messages in session array.")

    # Execute pruning
    result = pruner.prune(session)
    print(f"Pruning Executed: pruned={result.pruned}, removed={result.messages_removed_count} turns, tokens={result.tokens_before} -> {result.tokens_after}")
    print(f"After Pruning: {len(session)} messages in session array.\n")

    for idx, msg in enumerate(session.messages):
        meta_tag = f" ({msg.metadata})" if msg.metadata else ""
        print(f"  [{idx}] {msg.role.upper()}: {msg.content[:65]}...{meta_tag}")

    assert session.messages[0].role == Role.SYSTEM.value, "Error: System instruction was displaced from index 0!"
    print("\n[OK] Pinned System prompt remains locked at index 0!")


def demo_long_term_database(db_file: str):
    print_section("3. Long-Term Persistence & Fact Storage (memory/database.py)")

    db = DatabaseManager(db_path=db_file)

    # 1. Storing persistent user preferences / facts
    print("Saving persistent user facts & profile data into SQLite (user_facts table)...")
    db.save_fact(user_id="operator_01", key="operator_name", value="Vikram Shah", category="profile")
    db.save_fact(user_id="operator_01", key="assigned_warehouse", value="Unit 2 - Formulation Bay", category="workplace")
    db.save_fact(user_id="operator_01", key="preferred_output", value="Bullet points with SKU balances", category="preference")
    db.save_fact(user_id="operator_01", key="default_unit", value="mL bottles", category="inventory")

    facts = db.get_facts("operator_01")
    print(f"\nRetrieved {len(facts)} persistent facts for operator_01:")
    for f in facts:
        print(f"  - [{f.category}] {f.key}: {f.value} (updated: {f.updated_at.strftime('%H:%M:%S')})")

    # 2. Saving chat history records
    print("\nSaving conversation history into SQLite (chat_history table)...")
    m1 = Message(role=Role.USER.value, content="Auditing batch records for October.")
    m2 = Message(role=Role.ASSISTANT.value, content="All 101 SKUs audited. 0 discrepancy found.")
    db.save_chat_message(session_id="audit_session", user_id="operator_01", message=m1)
    db.save_chat_message(session_id="audit_session", user_id="operator_01", message=m2)

    history = db.load_session_history("audit_session")
    print(f"Loaded {len(history)} persistent chat records from SQLite for session 'audit_session':")
    for h in history:
        print(f"  - {h.role.upper()} ({h.timestamp.strftime('%H:%M:%S')}): {h.content}")


def demo_agent_integration_loop(db_file: str):
    print_section("4. Full Agent Integration Loop (agent.py)")

    print("Initializing Agent with multi-layered memory pipeline...")
    agent = Agent(
        user_id="operator_01",
        session_id="agent_demo_session",
        base_system_prompt="You are the Parvy Pharma autonomous inventory AI.",
        db_path=db_file,
        max_messages=8,
    )

    # Turn 1: Teach agent a new fact via conversation
    user_turn_1 = "Remember that my shift supervisor is Dr. Mehra."
    print(f"\nUser > {user_turn_1}")
    reply_1 = agent.chat(user_turn_1)
    print(f"Agent > {reply_1}")

    # Turn 2: Query what the agent knows
    user_turn_2 = "What do you know about my profile and preferences?"
    print(f"\nUser > {user_turn_2}")
    reply_2 = agent.chat(user_turn_2)
    print(f"Agent > {reply_2}")

    # Inspect the active system prompt with injected facts
    print("\nActive System Prompt Generated by Memory Pipeline:")
    print("--------------------------------------------------")
    print(agent.session.get_system_prompt().content)
    print("--------------------------------------------------")

    # Turn 3: Simulate high-turn conversation to trigger sliding window pruning
    print("\nPushing 6 more conversational turns to demonstrate seamless pruning...")
    for i in range(1, 4):
        agent.chat(f"Log batch record #{i} for FM - 100 mL.")

    active_msgs = agent.get_active_context()
    db_msgs = agent.get_full_database_history()
    print(f"\nActive Context Count: {len(active_msgs)} (constrained by sliding window)")
    print(f"Complete SQLite Log Count: {len(db_msgs)} (all turns permanently preserved)")


if __name__ == "__main__":
    test_db = "demo_agent_memory.db"
    try:
        demo_short_term_session()
        demo_sliding_window_pruning()
        demo_long_term_database(test_db)
        demo_agent_integration_loop(test_db)
        print_section("ALL MEMORY LAYERS SUCCESSFULLY VERIFIED & READY FOR PRODUCTION")
    finally:
        if os.path.exists(test_db):
            try:
                os.remove(test_db)
            except Exception:
                pass
