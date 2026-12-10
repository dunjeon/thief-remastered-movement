#!/bin/sh
# Build mods/movement.kpf (Thief Movement script mod) and optionally install it.
#   ./build.sh install   -> also copy into the game's mods folder (atomic)
set -e
cd "$(dirname "$0")"
GAME="${THIEF_DIR:-$HOME/.local/share/Steam/steamapps/common/Thief The Dark Project Remastered}"
mkdir -p build
rm -f build/movement.kpf
python3 -I tools_pack.py build/movement.kpf
unzip -l build/movement.kpf
if [ "$1" = install ]; then
	cp build/movement.kpf "$GAME/mods/.movement.kpf.tmp" && mv -f "$GAME/mods/.movement.kpf.tmp" "$GAME/mods/movement.kpf"
	echo "Installed to $GAME/mods/movement.kpf"
fi
