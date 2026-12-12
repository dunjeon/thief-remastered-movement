# Thief Movement

Movement and combat feel tweaks for Thief: The Dark Project Remastered.
Design, research notes and every changed game value: [docs/DESIGN.md](docs/DESIGN.md).

## Parts

| Feature | Where | State |
|---|---|---|
| Forgiving mantle: a tapped jump at a reachable ledge still gets you onto it | `mod/` (movement.kpf) | done |
| Ladder catch: falling past a ladder grabs it | `mod/` (movement.kpf) | done |
| Bigger player sword/blackjack hit spheres (0.15 -> 0.25 ft) | `dll/` (winmm.dll) | done |
| Coyote time (175 ms) + jump buffer (100 ms) | `dll/` (winmm.dll) | done |
| Higher jump (x1.10 height) | `dll/` (winmm.dll) | done |
| Air control: steer with the stick/keys in mid-air | `dll/` (winmm.dll) | done |
| Rope catch: falling past a rope grabs it; let go, drop 6 ft, it catches you again | `dll/` (winmm.dll) | done |

Current: release v0.22 = movement.kpf v0.22 + winmm.dll v0.22, debug off. Works on game version 1.1.7352 (Dec 2026 update) and 1.1.7314.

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

### Install by hand (without the installer)
1. Quit the game. Copy `mods/movement.kpf` from the zip into the game's `mods` folder, e.g.
   `C:\Program Files (x86)\Steam\steamapps\common\Thief The Dark Project Remastered\mods\`
2. Copy `game/winmm.dll` and `game/ThiefMovement.ini` from the zip into the game folder itself (next to
   `Thief1Remastered.exe`).
3. Open `cam_mod.ini` in a text editor:
   - Windows: `%USERPROFILE%\Saved Games\Nightdive Studios\Thief Remastered\cam_mod.ini`
     (paste that into the File Explorer address bar)
   - Linux / Steam Deck: `steamapps/compatdata/4200960/pfx/drive_c/users/steamuser/Saved Games/Nightdive Studios/Thief Remastered/cam_mod.ini`

   If it isn't there yet, start the game once and quit. Add `+kpf:/mods/movement` to the end of the line
   starting with `mod_path`, e.g. `mod_path kpf:/mods/t1fixed+kpf:/mods/movement`
   (or tick it under Extras > Mods > Installed Mods instead).
4. Linux / Steam Deck only: in Steam, right-click the game > Properties > Launch Options and enter
   `WINEDLLOVERRIDES="winmm=n,b" %command%` (without it, Proton uses its own winmm.dll and the
   DLL features stay off).

To remove by hand: delete those three files and take `+kpf:/mods/movement` off `mod_path`
(and the launch option on Linux).

## Settings
`ThiefMovement.ini` in the game folder (edit with the game closed). Installing or updating puts the
shipped values back.

| Setting | Default | What it does |
|---|---|---|
| `[Weapon] SphereRadius` | 0.25 | sword/blackjack hit radius in ft (game: 0.15) |
| `[Jump] HeightScale` | 1.10 | jump height multiplier (game: 1.0, about 2.4 ft); also off ladders/ropes |
| `[Jump] CoyoteMs` | 175 | a jump this many ms after walking off an edge still jumps (0 = off) |
| `[Jump] BufferMs` | 100 | a jump this many ms before landing jumps on touch-down (0 = off) |
| `[Air] Control` | 1 | after a jump, steer toward the held direction until you land (not when walking off a ledge, not in water; 0 = off) |
| `[Air] Accel` | 25 | how fast mid-air steering changes your speed, ft/s per second |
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
