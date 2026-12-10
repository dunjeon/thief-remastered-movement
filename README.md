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

Current: movement.kpf v0.15, winmm.dll v0.11, debug off. Not released yet.

## Download & install
1. Download **Thief-Movement-v<version>.zip** from [Releases](https://github.com/dunjeon/thief-remastered-movement/releases/latest) and unzip it anywhere.
2. Quit the game, then run the installer:
   - **Windows:** double-click `INSTALL.bat`
   - **Linux / Steam Deck:** run `./install_linux.sh` (needs python3, which SteamOS has)
3. Done. It finds the game through Steam and:
   - copies `movement.kpf` into the game's `mods` folder and adds it to `mod_path` in `cam_mod.ini`
     (backup kept as `cam_mod.ini.bak-movement`)
   - copies `winmm.dll` and `ThiefMovement.ini` into the game folder (a `winmm.dll` from another mod
     is never replaced)
   - Linux only: tells Proton to load the mod's `winmm.dll` for this game (backup kept as
     `user.reg.bak-movement` in the game's Proton prefix). Nothing to add to the launch options.

If the game isn't found, drag the game folder onto `INSTALL.bat`, or run
`./install_linux.sh "/path/to/game"`. Start the game once before installing if you never have.
To remove it: `UNINSTALL.bat` / `./uninstall_linux.sh`. To update: run the new version's installer.
Manual steps are in the zip's `INSTALL.txt`.

## Settings
`ThiefMovement.ini` in the game folder (edit with the game closed). Installing or updating puts the
shipped values back.

| Setting | Default | What it does |
|---|---|---|
| `[Weapon] SphereRadius` | 0.25 | sword/blackjack hit radius in ft (game: 0.15) |
| `[Jump] CoyoteMs` | 150 | a jump this many ms after walking off an edge still jumps (0 = off) |
| `[Jump] BufferMs` | 100 | a jump this many ms before landing jumps on touch-down (0 = off) |
| `[Rope] Catch` | 1 | 0 turns the rope catch off |
| `[Rope] CatchReach` | 2.0 | how close (ft) you must fall past a rope to grab it |
| `[Rope] ReCatchDrop` | 6 | after letting go of a rope, it catches you again only this many ft lower |

## Layout

- `dll/` - `winmm.dll` proxy that patches the engine at start-up. No fixed addresses: it finds the
  engine code by byte patterns (`dll/sigs.h`, made by `tools/mksig.py`); anything not recognised
  after a game update is switched off and logged. `./build.sh install`
  (needs llvm-mingw). Settings: `ThiefMovement.ini`, log: `ThiefMovement.log` (game folder).
  `dll/ThiefMovement.ini` is the one source of settings: it is built into the DLL as the defaults
  (a key missing from the game folder's ini takes this value) and install always copies it over.
- `mod/` - the Squirrel part (movement.kpf). `./build.sh install`.
- `probes/` - debug-only Squirrel mods that log to `darkscript.log` (not for release).
- `release/` - installers (`installer/install.ps1` for Windows via `INSTALL.bat`, `installer/install.py`
  for Linux, same logic) and `INSTALL.txt`. `./release.sh` builds both parts and makes the zip in `dist/`.
- `tools/gamdump.py` - dumps names, archetypes, links and properties from `dark.gam`.

## License
MIT, see [LICENSE](LICENSE). Covers the scripts, the DLL source and the tools; no game files are included.
