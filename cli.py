"""Interactive Terminal Shell for Sai AI Assistant.

Allows testing natural conversational inventory operations, memory layers,
and authoritative Google Sheets deduction workflows live in your terminal.

Usage:
    .venv\\Scripts\\python.exe cli.py
    .venv\\Scripts\\python.exe cli.py --user Dr_Rajesh --session shift_01
    .venv\\Scripts\\python.exe cli.py --apps-script "https://script.google.com/macros/s/.../exec"
"""

from __future__ import annotations

import argparse
import os
import sys
import time

# Ensure UTF-8 output on Windows terminals
if hasattr(sys.stdout, "reconfigure") and sys.stdout:
    try:
        sys.stdout.reconfigure(encoding="utf-8")
    except Exception:
        pass

from agent import SaiAgent


def print_banner(user_id: str, session_id: str):
    print("\n" + "=" * 78)
    print("  💬 SAI AI ASSISTANT — INVENTORY CONVERSATION TERMINAL")
    print(f"  User: [{user_id}] | Session: [{session_id}]")
    print("=" * 78)
    print("  Type any natural question or request:")
    print("  • 'How many labels are left for FM - 250 mL?'")
    print("  • 'Deduct 50 labels for FM - 250 mL, batch FM-2604'")
    print("  • 'Show me critical stock shortages'")
    print("  Diagnostic commands: /status, /memory, /facts, /remember <k>=<v>, /clear, /exit")
    print("=" * 78 + "\n")


def print_status_report(report: dict):
    print("\n" + "-" * 78)
    print("  📡 LIVE SYSTEM CONNECTIVITY REPORT")
    print("-" * 78)

    # 1. Sheets Master Tracker
    tr = report.get("sheets_tracker", {})
    if tr.get("status") == "connected":
        print(f"  ✅ Google Sheets Master Tracker : CONNECTED ({tr.get('sku_count')} SKUs, {tr.get('latency_ms')}ms)")
    else:
        print(f"  ⚠️  Google Sheets Master Tracker : {tr.get('status', 'ERROR').upper()} ({tr.get('error', 'unknown')})")

    # 2. Sheets Deductions Log
    ded = report.get("sheets_deductions", {})
    if ded.get("status") == "connected":
        print(f"  ✅ Google Sheets Deduction Log  : CONNECTED ({ded.get('entry_count')} historical entries, {ded.get('latency_ms')}ms)")
    else:
        print(f"  ℹ️  Google Sheets Deduction Log  : {ded.get('status', 'EMPTY').upper()}")

    # 3. Gemini LLM
    llm = report.get("gemini_llm", {})
    if llm.get("status") == "connected":
        print(f"  ✅ Gemini AI (LLM)              : CONNECTED [{llm.get('model')}] ({llm.get('latency_ms')}ms)")
    else:
        print(f"  ⚠️  Gemini AI (LLM)              : {llm.get('status', 'DISCONNECTED').upper()} ({llm.get('error', llm.get('message', ''))})")

    # 4. Google Apps Script
    app = report.get("apps_script", {})
    if app.get("status") == "connected":
        print(f"  ✅ Google Apps Script Web App   : CONNECTED ({app.get('url')}, {app.get('latency_ms')}ms)")
    elif app.get("status") == "configured":
        print(f"  ℹ️  Google Apps Script Web App   : CONFIGURED ({app.get('url')})")
    else:
        print(f"  📦 Google Apps Script Web App   : OFFLINE LEDGER MODE (Deductions queue safely locally)")
    print("-" * 78 + "\n")


def print_help():
    print("""
Commands:
  /status          Run live connectivity tests for Google Sheets, Gemini LLM & Apps Script
  /memory          Show current active conversation context turns & estimated tokens
  /facts           Inspect all persistent long-term memories in SQLite (user_facts)
  /remember <k>=<v> Explicitly teach Sai a new memory/preference
  /forget <k>      Delete a saved user memory from SQLite
  /clear           Start a brand-new conversation session
  /help            Show this help guide
  /exit or exit    Quit the interactive terminal
""")


def main():
    parser = argparse.ArgumentParser(description="Sai AI Assistant Interactive Terminal")
    parser.add_argument("--user", default="operator_rajesh", help="User ID")
    parser.add_argument("--session", default="terminal_session_01", help="Session ID")
    parser.add_argument("--db", default="agent_memory.db", help="Path to SQLite memory database")
    parser.add_argument("--apps-script", default=os.getenv("APPS_SCRIPT_URL", ""), help="Google Apps Script Web App URL")
    parser.add_argument("--api-key", default=os.getenv("GEMINI_API_KEY", ""), help="Gemini API Key override")
    parser.add_argument("--model", default=os.getenv("GEMINI_MODEL", ""), help="Gemini Model override")
    parser.add_argument("--skip-diagnostics", action="store_true", help="Skip startup connectivity diagnostics")
    args = parser.parse_args()

    user_id = args.user
    session_id = args.session
    db_path = args.db

    print(f"Connecting to Sai Assistant (Memory DB: '{db_path}')...")
    sai = SaiAgent(
        user_id=user_id,
        session_id=session_id,
        db_path=db_path,
        load_existing_session=True,
        apps_script_url=args.apps_script if args.apps_script else None,
        gemini_api_key=args.api_key if args.api_key else None,
        gemini_model=args.model if args.model else None,
    )

    print_banner(user_id, session_id)

    if not args.skip_diagnostics:
        print("Checking live system connections...")
        report = sai.test_connectivity()
        print_status_report(report)

    while True:
        try:
            prompt = input(f"You > ").strip()
            if not prompt:
                continue

            # Command handling
            if prompt.lower() in ("exit", "quit", "/exit", "/quit"):
                print("\nGood bye! Have a productive shift.\n")
                break

            if prompt.lower() in ("/help", "help"):
                print_help()
                continue

            if prompt.lower() in ("/status", "/test", "status", "test"):
                print("\nTesting live connectivity to Google Sheets, Gemini LLM, and Apps Script...")
                report = sai.test_connectivity()
                print_status_report(report)
                continue

            if prompt.lower() == "/memory":
                context = sai.session.get_api_payload()
                print(f"\n🧠 Active Conversation Memory ({len(context)} turns):")
                for i, m in enumerate(context):
                    role = m["role"].upper()
                    snippet = m["content"].replace("\n", " ")[:80]
                    print(f"  [{i:02d}] {role:9s} : {snippet}...")
                print(f"  Total Estimated Tokens: ~{sai.session.total_estimated_tokens()} / 4000 max\n")
                continue

            if prompt.lower() == "/facts":
                facts = sai.get_memories()
                print(f"\n💾 Persistent Saved Memories for '{user_id}' ({len(facts)} entries):")
                if not facts:
                    print("  (No saved memories yet. Say 'Remember that my department is Sterile Packing')")
                for f in facts:
                    print(f"  • {f.key}: {f.value} [{f.category}] (Updated: {f.updated_at.strftime('%Y-%m-%d %H:%M')})")
                print()
                continue

            if prompt.lower().startswith("/remember "):
                fact_str = prompt[10:].strip()
                if "=" in fact_str:
                    k, v = fact_str.split("=", 1)
                    sai.save_memory(k.strip(), v.strip())
                    print(f"  -> Saved memory: '{k.strip()}' = '{v.strip()}'\n")
                else:
                    print("  Usage: /remember <key>=<value>\n")
                continue

            if prompt.lower().startswith("/forget "):
                k = prompt[8:].strip()
                if k:
                    deleted = sai.delete_memory(k)
                    if deleted:
                        print(f"  -> Deleted memory '{k}'.\n")
                    else:
                        print(f"  -> No memory found matching '{k}'.\n")
                continue

            if prompt.lower() in ("/clear", "clear"):
                sai.clear_conversation()
                print("  -> Conversation memory cleared. Started fresh session.\n")
                continue

            # Natural Conversation Loop
            t0 = time.time()
            reply = sai.chat(prompt)
            elapsed_ms = int((time.time() - t0) * 1000)

            print(f"\nSai ({elapsed_ms}ms) > {reply}\n")

        except KeyboardInterrupt:
            print("\nType /exit to quit.")
        except Exception as e:
            print(f"\n[Error]: {e}\n")


if __name__ == "__main__":
    main()
