# Thief Movement (work in progress)

Movement and combat feel tweaks for Thief: The Dark Project Remastered.
Design, research notes and every changed game value: [docs/DESIGN.md](docs/DESIGN.md).

## Parts

| Part | State |
|---|---|
| 1. Bigger player weapon hit spheres (0.15 -> 0.25 ft) | done: `dll/` (winmm.dll) |
| 2. Forgiving mantle: after a jump, the mod mantles onto a reachable ledge the engine skipped | done: `mod/` (Squirrel), v0.8 |
| 3. Coyote time (150 ms) + jump buffer (100 ms) | done: `dll/` (winmm.dll v0.2) |
| 4. Engine mantle/jump patch | only if needed |

## Layout

- `dll/` - `winmm.dll` proxy that patches the engine at start-up. No fixed addresses: it finds the
  engine code by byte patterns (`dll/sigs.h`, made by `tools/mksig.py`); anything not recognised
  after a game update is switched off and logged. `./build.sh install`
  (needs llvm-mingw). Settings: `ThiefMovement.ini`, log: `ThiefMovement.log` (game folder).
  Proton/Wine: `WINEDLLOVERRIDES="winmm=n,b" %command%` or a per-app DllOverride.
- `mod/` - the Squirrel part (movement.kpf). `./build.sh install`.
- `probes/` - debug-only Squirrel mods that log to `darkscript.log` (not for release).
- `tools/gamdump.py` - dumps names, archetypes, links and properties from `dark.gam`.
