#!/usr/bin/python3 -I
"""Claude Code PreToolUse hook: ask the user before mac-screen answers a macOS security dialog."""
import json, sys

command = str(json.load(sys.stdin).get("tool_input", {}).get("command", ""))
if "mac-screen" in command and "--dialog" in command:
    print(json.dumps({"hookSpecificOutput": {
        "hookEventName": "PreToolUse",
        "permissionDecision": "ask",
        "permissionDecisionReason": "mac-screen wants to answer a macOS security dialog on the Mac. Allow?",
    }}))
