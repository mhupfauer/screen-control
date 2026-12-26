#!/usr/bin/python3 -I
"""Checks which commands make confirm-dialog-hook.py ask. Touches nothing on screen."""
import json, os, subprocess, sys

HOOK = os.path.join(os.path.dirname(os.path.abspath(__file__)), "confirm-dialog-hook.py")
ASK = [
    "mac-screen click 910 360 --dialog",
    "~/.local/bin/mac-screen dclick 1 2 --dialog",
    "sleep 1; mac-screen rclick 10.5 20 --dialog && echo ok",
    "mac-screen key return --dialog",
    "mac-screen key tab 2 --dialog",
    'mac-screen click "$X" "$Y" --dialog',
    "mac-screen click $X $Y --dialog",
    "M=mac-screen; $M click 1 2 --dialog",
    "F=--dialog; mac-screen click 1 2 $F",
    "F=--dialog; mac-screen key return $F",
    "mac-screen click \\\n 1 2 --dialog",
    "mac-screen 'click' 1 2 --dialog",
    '"mac-screen" "key" "esc" --dialog',
    "mac-screen click {5,6} --dialog",
    "mac-screen click `echo 1` 2 --dialog",
    "mac-screen click .5 .5 --dialog",
    "echo 1 2 --dialog | xargs mac-screen click",
    "for i in 1; do mac-screen click 1 2 --dialog; done",
]
SILENT = [
    "ls",
    "mac-screen shot /tmp/a.png",
    "mac-screen preview /tmp/a.png 910 360",
    "mac-screen describe 910 360",
    "mac-screen click 910 360",
    "mac-screen key cmd+s",
    "mac-screen preview /tmp/a.png 1 2 # before the click with --dialog",
    "git commit -m 'mac-screen: explain --dialog, then run the single click as its own command'",
    "grep -n -- --dialog mac-screen.swift",
]
bad = 0
for want, commands in ((True, ASK), (False, SILENT)):
    for c in commands:
        out = subprocess.run([HOOK], input=json.dumps({"tool_input": {"command": c}}), capture_output=True, text=True).stdout
        got = bool(out.strip()) and json.loads(out)["hookSpecificOutput"]["permissionDecision"] == "ask"
        if got != want:
            bad += 1
            print("WRONG", "asked" if got else "did not ask", repr(c))
# Broken input must neither crash the hook nor silence it when a dialog click is in there
for raw, want in (("", False), ("{", False), ("null", False), ('{"tool_input": null}', False),
                  ('{"tool_input": {"command": 5}}', False), ('broken mac-screen click 1 2 --dialog', True)):
    p = subprocess.run([HOOK], input=raw, capture_output=True, text=True)
    if p.returncode != 0 or bool(p.stdout.strip()) != want:
        bad += 1
        print("WRONG broken input", repr(raw), p.returncode, p.stderr[-200:])
print(f"{len(ASK) + len(SILENT)} commands, {bad} wrong")
sys.exit(bad > 0)
