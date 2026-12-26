#!/usr/bin/python3 -I
"""Claude Code PreToolUse hook: ask the user before mac-screen answers a macOS security dialog.

The question quotes the dialog and the button, read from the screen here, not taken from Claude.
Whatever goes wrong while reading, it still asks.
"""
import json, os, re, subprocess, sys

raw = sys.stdin.read()
try:
    command = str(json.loads(raw).get("tool_input", {}).get("command", ""))
except Exception:
    command = raw
# Only real clicks and key presses, not previews or commands that just mention the flag.
acts = re.search(
    r"mac-screen[\"']?[\s\\]+[\"']?(?:click|dclick|rclick|key)\b"
    r"|\b(?:click|dclick|rclick)[\"']?[\s\\]+[\"']?[\d$.{`+]"
    r"|\bkey\s[^\n;|&]*--dialog", command)
if "mac-screen" in command and "--dialog" in command and acts:
    clicks = re.findall(r"\b(?:click|dclick|rclick)\s+(\d+(?:\.\d+)?)\s+(\d+(?:\.\d+)?)", command)
    keys = re.findall(r"\bkey\s+(\S+)", command)
    try:
        tool = os.path.expanduser("~/.local/bin/mac-screen")
        args = list(clicks[0]) if len(clicks) == 1 and not keys else []
        p = subprocess.run([tool, "arm", *args], capture_output=True, text=True, timeout=8)
        seen = (p.stdout if p.returncode == 0 else p.stderr).strip()[:1200]
    except Exception as e:
        seen = f"The dialog could not be read ({type(e).__name__})."
    if keys or len(clicks) != 1:
        seen = f"Actions: {len(clicks)} click(s), keys: {', '.join(keys) or 'none'}\n" + seen
    print(json.dumps({"hookSpecificOutput": {
        "hookEventName": "PreToolUse",
        "permissionDecision": "ask",
        "permissionDecisionReason": "mac-screen wants to answer a macOS security dialog.\n" + seen,
    }}))
