# Thief Movement

Movement and combat feel tweaks for Thief: The Dark Project Remastered.
Design, research notes and every changed game value: [docs/DESIGN.md](docs/DESIGN.md).

## Parts

| Feature | Where | State |
|---|---|---|
| Forgiving mantle: a tapped jump at a reachable ledge still gets you onto it | `mod/` (movement.kpf) | done |
| Ladder catch: falling past a ladder grabs it | `mod/` (movement.kpf) | done |
| Bigger player sword/blackjack hit spheres (0.15 -> 0.25 ft) | `dll/` (winmm.dll) | done |
| Coyote time (150 ms) + jump buffer (100 ms) | `dll/` (winmm.dll) | done |
| Rope catch: falling past a rope grabs it; let go, drop 6 ft, it catches you again | `dll/` (winmm.dll) | done |

Current: movement.kpf v0.15, winmm.dll v0.11, debug off. Not released.

## Layout

- `dll/` - `winmm.dll` proxy that patches the engine at start-up. No fixed addresses: it finds the
  engine code by byte patterns (`dll/sigs.h`, made by `tools/mksig.py`); anything not recognised
  after a game update is switched off and logged. `./build.sh install`
  (needs llvm-mingw). Settings: `ThiefMovement.ini`, log: `ThiefMovement.log` (game folder).
  `dll/ThiefMovement.ini` is the one source of settings: it is built into the DLL as the defaults
  (a key missing from the game folder's ini takes this value) and install always copies it over.
  Proton/Wine: `WINEDLLOVERRIDES="winmm=n,b" %command%` or a per-app DllOverride.
- `mod/` - the Squirrel part (movement.kpf). `./build.sh install`.
- `probes/` - debug-only Squirrel mods that log to `darkscript.log` (not for release).
- `tools/gamdump.py` - dumps names, archetypes, links and properties from `dark.gam`.
