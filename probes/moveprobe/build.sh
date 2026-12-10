#!/bin/sh
# Build mods/moveprobe.kpf (movement debug probe) and optionally install it.
#   ./build.sh install   -> also copy into the game's mods folder (atomic)
set -e
cd "$(dirname "$0")"
GAME="${THIEF_DIR:-$HOME/.local/share/Steam/steamapps/common/Thief The Dark Project Remastered}"
mkdir -p build
rm -f build/moveprobe.kpf
python3 -I tools_pack.py build/moveprobe.kpf
unzip -l build/moveprobe.kpf
if [ "$1" = install ]; then
	cp build/moveprobe.kpf "$GAME/mods/.moveprobe.kpf.tmp" && mv -f "$GAME/mods/.moveprobe.kpf.tmp" "$GAME/mods/moveprobe.kpf"
	echo "Installed to $GAME/mods/moveprobe.kpf"
fi
