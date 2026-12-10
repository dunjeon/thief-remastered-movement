#!/bin/sh
# Thief Movement - uninstaller for Thief: The Dark Project Remastered (Linux / Steam Deck)
# Usage: ./uninstall_linux.sh [game folder]
cd "$(dirname "$0")"
command -v python3 >/dev/null || { echo "python3 is required."; exit 1; }
exec python3 -I installer/install.py uninstall "$@"
