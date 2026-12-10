#!/bin/sh
# Build mods/weaponprobe.kpf (debug probe) and optionally install it.
#   ./build.sh install   -> also copy into the game's mods folder (atomic)
set -e
cd "$(dirname "$0")"
GAME="${THIEF_DIR:-$HOME/.local/share/Steam/steamapps/common/Thief The Dark Project Remastered}"
mkdir -p build
rm -f build/weaponprobe.kpf
python3 -I tools_pack.py build/weaponprobe.kpf
unzip -l build/weaponprobe.kpf
if [ "$1" = install ]; then
	cp build/weaponprobe.kpf "$GAME/mods/.weaponprobe.kpf.tmp" && mv -f "$GAME/mods/.weaponprobe.kpf.tmp" "$GAME/mods/weaponprobe.kpf"
	echo "Installed to $GAME/mods/weaponprobe.kpf"
fi
