#!/bin/zsh
# Build and install to ~/.local/bin/mac-screen
set -e
cd "${0:h}"
swiftc -O mac-screen.swift -o ~/.local/bin/mac-screen.new
mv -f ~/.local/bin/mac-screen.new ~/.local/bin/mac-screen
echo "installed ~/.local/bin/mac-screen"
