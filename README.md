# screen-control

`mac-screen`: a small command that lets any Claude session on this Mac see and control the screen.
It replaces Claude Code's built-in computer use, which asks for approval per app and per session and
so can't run unattended. Plain macOS events, no dependencies.

    ./install.sh        # builds mac-screen.swift to ~/.local/bin/mac-screen
    mac-screen          # prints all commands

Typical loop: `mac-screen shot FILE`, look at the image, `mac-screen click X Y`, take another shot.
Pixels in a `shot` are the click coordinates; with a region, add the printed offset.

- **Permissions:** needs Accessibility and Screen Recording for the program that runs it. Sessions under
  the `claude.remote-control` service have both (granted to `~/.local/opt/claude/claude`).
- **Lock:** one session at a time, until it exits, is idle for 2 minutes or runs `release` (exit code 3).
- **Security dialogs:** while a macOS password, privacy, location or Gatekeeper dialog is open, all input
  is refused (exit code 4). This goes by a fixed list of processes, so it is a safety net, not a guarantee; not yet seen working against a real dialog.
- **No per-app limits:** it can reach every app. The rules for using it are in `~/.claude/CLAUDE.md`.
- **Main display only.** Autocorrect in an app can change typed text or swallow the first key after a word.
