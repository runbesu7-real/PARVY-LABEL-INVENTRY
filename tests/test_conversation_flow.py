import unittest
from agent import Agent

class TestConversationFlow(unittest.TestCase):
    def test_jarvis_deduction_and_label_followup(self):
        agent = Agent(user_id="tony_stark", session_id="test_flow_session", load_existing_session=False)

        # Turn 1: Deduct FM - 250 mL
        r1 = agent.chat("Deduct 200 units of FM - 250 mL under batch FM-2604")
        self.assertIn("Pre-flight checks passed, boss!", r1)
        self.assertIn("FM - 250 mL", r1)
        self.assertIn("200 units", r1)
        self.assertIn("7450 units", r1)

        # Turn 2: Follow-up question: "is label deducted"
        r2 = agent.chat("is label deducted")
        self.assertIn("Negative, boss.", r2)
        self.assertIn("FM - pictures", r2)
        self.assertIn("**not** deducted", r2)
        self.assertNotIn("L 15 - 90 mL Boxes", r2)

        # Turn 3: User says "confirm both"
        r3 = agent.chat("confirm both")
        self.assertIn("Deduction Committed to Ledger, boss!", r3)
        self.assertIn("FM - 250 mL", r3)
        self.assertIn("FM - pictures", r3)

if __name__ == "__main__":
    unittest.main()
