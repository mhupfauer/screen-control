# mac-screen

A small macOS command that lets an AI agent (or a script) see the screen and use the mouse and keyboard.
One Swift file, no dependencies. Built for [Claude Code](https://code.claude.com) on a Mac nobody sits at,
where approving every app by hand isn't practical.

> **Warning:** whoever can run this command controls the whole Mac: every app, every logged-in website, every
> open document. There is no per-app permission. Text on the screen can also try to trick an AI agent into doing
> something. Use it on a machine and with an agent you trust with that, and read the limits below.

## Install

Needs macOS and the Xcode command line tools (`xcode-select --install`).

    git clone https://github.com/mhupfauer/screen-control.git
    cd screen-control
    ./install.sh        # builds to ~/.local/bin, which should be in your PATH
    mac-screen          # prints all commands

Then allow **Accessibility** and **Screen Recording** in System Settings > Privacy & Security for the program that
runs the command, for example Terminal, or the `claude` binary if it runs as a background service.

## Use

    mac-screen shot /tmp/s.png          # 1 image pixel = 1 screen point, so pixels are click coordinates
    mac-screen click 640 380
    mac-screen type "Hello"
    mac-screen key cmd+s
    mac-screen release                  # let another session take over

- **One session at a time:** a lock is held until the session exits, is idle for 2 minutes or runs `release`.
- **Keyboard layout:** characters and shortcuts follow the active layout; without Latin letters, shortcuts
  use the last Latin one.
- **Background windows:** the first click may only bring a window to the front. Take a new `shot` and click again.
- **Main display only.** An app's autocorrect can change typed text or swallow the first key after a word.

## macOS security dialogs

While a macOS password, privacy, location or Gatekeeper dialog is open, or the screen is locked, all input is
refused. A dialog can be answered with a click or a named key and `--dialog`, but only after you confirm it:

1. `mac-screen preview FILE X Y` makes a picture of the dialog with the click position marked, to show you first.
2. `mac-screen-confirm-hook`, a Claude Code hook, makes Claude Code ask you, quoting the dialog and the button.
3. Your confirmation is good for one action on that one dialog, at that position.

Register the hook in `~/.claude/settings.json` (use your full home path). Without it, `--dialog` is refused:

    {"hooks": {"PreToolUse": [{"matcher": "Bash|Monitor", "hooks": [
      {"type": "command", "command": "/Users/YOU/.local/bin/mac-screen-confirm-hook", "timeout": 30}]}]}}

Limits:

- Text can't be typed into these dialogs, so passwords stay with you.
- Dialogs are recognised by a fixed list of system processes. Tested on macOS 27 with a system alert and
  administrator password, contacts, location and Gatekeeper dialogs. The lock screen check is untested.
- This protects against mistakes, not against an agent that is trying to get around it: anything that can run
  commands as you could imitate the confirmation, for example from inside a script.

## Tests

`./test-hook.py` checks which commands lead to a question, `./test-tool.py` checks bad input, screenshots and the lock.
Neither clicks or types.

MIT licensed, see LICENSE.
