#!/bin/sh
# Builds winmm.dll (Thief Movement DLL part).
#   ./build.sh           -> build/winmm.dll
#   ./build.sh install   -> also copy winmm.dll + ThiefMovement.ini (overwritten) into the game (game must be closed)
set -e
cd "$(dirname "$0")"
TC="$HOME/.local/opt/llvm-mingw-20261117-ucrt-ubuntu-22.04-x86_64/bin"
GAME="${THIEF_DIR:-$HOME/.local/share/Steam/steamapps/common/Thief The Dark Project Remastered}"
mkdir -p build
# winmm_funcs.h + winmm.def from the export list
{ printf '#define WINMM_FUNCS(X)'; while read -r n || [ -n "$n" ]; do [ -n "$n" ] && printf ' \\\n    X(%s)' "$n"; done < winmm_exports.txt; printf '\n'; } > build/winmm_funcs.h
{ echo "LIBRARY winmm"; echo "EXPORTS"; while read -r n || [ -n "$n" ]; do [ -n "$n" ] && echo "    $n"; done < winmm_exports.txt; } > build/winmm.def
# the shipped ThiefMovement.ini, built in: the DLL's only defaults
python3 -I -c 'import sys,json; print("static const char INI_DEFAULTS[] = " + json.dumps(open(sys.argv[1]).read()) + ";")' ThiefMovement.ini > build/ini_defaults.h
"$TC/x86_64-w64-mingw32-clang++" -std=c++17 -O2 -Wall -shared -static -Ibuild -o build/winmm.dll movement.cpp build/winmm.def
echo "built $(pwd)/build/winmm.dll"
if [ "$1" = install ]; then
	if pgrep -f '[T]hief1Remastered' >/dev/null; then echo "game is running - close it first"; exit 1; fi
	cp build/winmm.dll "$GAME/.winmm.dll.tmp" && mv -f "$GAME/.winmm.dll.tmp" "$GAME/winmm.dll"
	cp ThiefMovement.ini "$GAME/ThiefMovement.ini"   # our settings always win (overwrites player edits)
	echo "installed to $GAME"
fi
