#!/bin/zsh
# Build and install mac-screen and its confirmation hook to ~/.local/bin
set -e
cd "${0:h}"
mkdir -p ~/.local/bin ~/.local/state
swiftc -O mac-screen.swift -o ~/.local/bin/mac-screen.new
install -m 755 confirm-dialog-hook.py ~/.local/bin/mac-screen-confirm-hook
mv -f ~/.local/bin/mac-screen.new ~/.local/bin/mac-screen
echo "installed ~/.local/bin/mac-screen and mac-screen-confirm-hook"
