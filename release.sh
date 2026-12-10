#!/bin/sh
# Make dist/Thief-Movement-v<kpf version>.zip: mods/movement.kpf + game/winmm.dll + game/ThiefMovement.ini + installers.
set -e
cd "$(dirname "$0")"
VER=$(python3 -c 'import json; print(json.load(open("mod/src/modinfo.json"))["version"])')
mod/build.sh >/dev/null
dll/build.sh >/dev/null
STAGE=dist/Thief-Movement-v$VER
rm -rf "$STAGE" "$STAGE.zip"
mkdir -p "$STAGE/mods" "$STAGE/game"
cp mod/build/movement.kpf "$STAGE/mods/"
cp dll/build/winmm.dll dll/ThiefMovement.ini "$STAGE/game/"
cp -r release/INSTALL.txt release/INSTALL.bat release/UNINSTALL.bat release/install_linux.sh release/uninstall_linux.sh release/installer LICENSE "$STAGE/"
rm -rf "$STAGE/installer/__pycache__"
(cd "$STAGE" && python3 -m zipfile -c "../Thief-Movement-v$VER.zip" INSTALL.txt INSTALL.bat UNINSTALL.bat install_linux.sh uninstall_linux.sh installer LICENSE mods game)
rm -rf "$STAGE"
python3 -m zipfile -l "dist/Thief-Movement-v$VER.zip"
echo "Release: $PWD/dist/Thief-Movement-v$VER.zip"
