"""Unit tests for multi-layered memory architecture."""

import tempfile
import unittest
from pathlib import Path

from agent import Agent
from memory.database import DatabaseManager
from memory.models import Message, Role, UserFact
from memory.session import SessionManager
from memory.window import SlidingWindowPruner


class TestMemoryArchitecture(unittest.TestCase):
    def setUp(self):
        self.temp_dir = tempfile.TemporaryDirectory()
        self.db_path = str(Path(self.temp_dir.name) / "test_memory.db")

    def tearDown(self):
        self.temp_dir.cleanup()

    # -------------------------------------------------------------
    # 1. Short-Term Session History Manager Tests
    # -------------------------------------------------------------

    def test_session_manager_flow(self):
        session = SessionManager(session_id="s1", system_prompt="You are a helpful assistant.")

        # Ensure system prompt is at index 0
        self.assertEqual(len(session), 1)
        self.assertEqual(session.messages[0].role, Role.SYSTEM.value)
        self.assertEqual(session.messages[0].content, "You are a helpful assistant.")

        # Append turns
        session.add_user_message("Hello!")
        session.add_assistant_message("Hi there! How can I help you today?")

        self.assertEqual(len(session), 3)
        self.assertEqual(session.messages[1].role, Role.USER.value)
        self.assertEqual(session.messages[2].role, Role.ASSISTANT.value)

        # Check API payload format
        payload = session.get_api_payload()
        self.assertEqual(len(payload), 3)
        self.assertEqual(payload[0], {"role": "system", "content": "You are a helpful assistant."})
        self.assertEqual(payload[1], {"role": "user", "content": "Hello!"})

        # Overwrite system prompt, verify it remains pinned at index 0
        session.set_system_prompt("Updated prompt.")
        self.assertEqual(len(session), 3)
        self.assertEqual(session.messages[0].content, "Updated prompt.")

    # -------------------------------------------------------------
    # 2. Context Window Pruning & Sliding Window Tests
    # -------------------------------------------------------------

    def test_sliding_window_pruning(self):
        pruner = SlidingWindowPruner(max_messages=5, max_tokens=2000, preserve_system_prompt=True)
        session = SessionManager(session_id="s2", system_prompt="Pinned System Prompt")

        # Add 8 turns (total = 1 system + 8 turns = 9 messages)
        for i in range(4):
            session.add_user_message(f"User message {i}")
            session.add_assistant_message(f"Assistant reply {i}")

        self.assertEqual(len(session), 9)

        # Apply pruning
        result = pruner.prune(session)
        self.assertTrue(result.pruned)
        self.assertGreater(result.messages_removed_count, 0)

        # Check that system prompt is still at index 0
        self.assertEqual(session.messages[0].role, Role.SYSTEM.value)
        self.assertIn("Pinned System Prompt", session.messages[0].content)

        # Active messages must respect max_messages threshold (or max + 1 for summary)
        self.assertLessEqual(len(session), 6)

        # The newest messages should be retained
        last_turn = session.messages[-1]
        self.assertEqual(last_turn.content, "Assistant reply 3")

    # -------------------------------------------------------------
    # 3. Long-Term Persistence & Fact Storage Tests
    # -------------------------------------------------------------

    def test_database_persistence_and_facts(self):
        db = DatabaseManager(db_path=self.db_path)

        # Save facts
        db.save_fact(user_id="user_42", key="preferred_language", value="Python", category="coding")
        db.save_fact(user_id="user_42", key="framework", value="Flutter", category="ui")

        # Fetch facts
        facts = db.get_facts(user_id="user_42")
        self.assertEqual(len(facts), 2)
        fact_dict = {f.key: f.value for f in facts}
        self.assertEqual(fact_dict["preferred_language"], "Python")
        self.assertEqual(fact_dict["framework"], "Flutter")

        # Upsert fact
        db.save_fact(user_id="user_42", key="preferred_language", value="TypeScript", category="coding")
        updated = db.get_fact(user_id="user_42", key="preferred_language")
        self.assertIsNotNone(updated)
        self.assertEqual(updated.value, "TypeScript")

        # Save chat messages
        msg1 = Message(role=Role.USER.value, content="Save this message")
        msg2 = Message(role=Role.ASSISTANT.value, content="Message saved successfully")
        db.save_chat_message(session_id="sess_100", user_id="user_42", message=msg1)
        db.save_chat_message(session_id="sess_100", user_id="user_42", message=msg2)

        # Load session history
        history = db.load_session_history("sess_100")
        self.assertEqual(len(history), 2)
        self.assertEqual(history[0].content, "Save this message")
        self.assertEqual(history[1].content, "Message saved successfully")

    # -------------------------------------------------------------
    # 4. Agent Integration Loop Tests
    # -------------------------------------------------------------

    def test_agent_integration_loop(self):
        custom_responses = {
            "hello": "Greetings! I remember our conversations.",
            "who am i": "You are a senior engineer.",
        }

        def mock_llm(payload):
            latest = payload[-1]["content"].lower()
            for k, v in custom_responses.items():
                if k in latest:
                    return v
            return f"Processed: {payload[-1]['content']}"

        agent = Agent(
            user_id="alice",
            session_id="session_alpha",
            base_system_prompt="Base System Instructions.",
            db_path=self.db_path,
            max_messages=6,
            llm_client=mock_llm,
        )

        # 1. Save user facts
        agent.remember("tech_stack", "Python and Dart", category="profile")

        # 2. Chat with agent
        reply = agent.chat("Hello there!")
        self.assertEqual(reply, "Greetings! I remember our conversations.")

        # Verify fact was injected into active system prompt
        active_sys = agent.session.get_system_prompt()
        self.assertIsNotNone(active_sys)
        self.assertIn("tech_stack: Python and Dart", active_sys.content)

        # Verify messages stored in SQLite
        db_history = agent.get_full_database_history()
        self.assertEqual(len(db_history), 2)  # 1 user + 1 assistant

        # 3. Test sliding window limits in agent
        for i in range(10):
            agent.chat(f"Turn {i}")

        # SQLite retains the full conversation history
        total_db_turns = agent.get_full_database_history()
        self.assertGreaterEqual(len(total_db_turns), 20)

        # Active context respects max_messages bound
        active_context = agent.get_active_context()
        self.assertLessEqual(len(active_context), 7)
        self.assertEqual(active_context[0]["role"], "system")
        self.assertIn("tech_stack", active_context[0]["content"])

        # 4. Resume existing session with a new Agent instance
        new_agent = Agent(
            user_id="alice",
            session_id="session_alpha",
            base_system_prompt="Base System Instructions.",
            db_path=self.db_path,
            max_messages=6,
            llm_client=mock_llm,
            load_existing_session=True,
        )
        # Should have restored active context and injected facts
        restored_context = new_agent.get_active_context()
        self.assertGreater(len(restored_context), 1)
        self.assertEqual(restored_context[0]["role"], "system")
        self.assertIn("tech_stack: Python and Dart", restored_context[0]["content"])


if __name__ == "__main__":
    unittest.main()
