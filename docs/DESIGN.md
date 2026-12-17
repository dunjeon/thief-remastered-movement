# Thief Movement — design (current state)

Thief: The Dark Project Remastered. Makes movement and combat more forgiving without adding moves.
Current: **release v0.22** = **movement.kpf v0.22** (script) + **winmm.dll v0.22** (DLL).
How each part was found and every failed attempt: [HISTORY.md](HISTORY.md).

## The two pieces

| Piece | What it is | How it loads |
|---|---|---|
| `mod/` → `movement.kpf` | Squirrel script mod | the game's mod system (`mods/`, `mod_path`) |
| `dll/` → `winmm.dll` + `ThiefMovement.ini` | native DLL (winmm proxy) | game folder; SDL3.dll imports winmm, so it loads first. Proton/Wine also needs `WINEDLLOVERRIDES="winmm=n,b" %command%` |

The DLL exists because a script cannot see a jump press, cannot change the weapon hit spheres (writing
them from a script crashed the game), and could not make rope catches reliable.

## Features

### 1. Forgiving mantle (script)
The engine mantles only while jump is HELD; a tapped jump at a ledge bumps the wall and drops.
- Only after a real jump (left the ground or a ladder/rope at > 9 ft/s up within 150 ms).
- Moving into a wall (1.6 ft ahead), a ledge top 1.0–5.6 ft above the feet (v0.19; was 5.0: with the x1.10 jump a ledge the engine grabs on a held jump at 5.2–5.5 ft was refused on a tap), 3.6 ft headroom, floor 1.1 ft past the wall face.
- Waits 50 ms (200 ms after a jump off a ladder/rope) for the engine's own mantle; only if that doesn't happen:
  lifts the player (200 ms ease-out), moves onto the ledge (120 ms), holds still 250 ms.
- Engine does: the normal held-jump mantle. Script does: the lift (teleports, smoothed).

### 2. Ladder catch (script)
- Falling (< −2 ft/s) within 2.5 ft of a ladder's box: slid over 120 ms to 1.3 ft in front of its climbable
  face, facing it, then pushed in at 4 ft/s. Max 4 tries per fall. Not within 500 ms of jumping off / 300 ms of
  letting go of a ladder.
- Ladders found by scanning object ids 1–12000: 200 per frame for one pass after a
  mission start/load (caches cleared then), 10 per frame afterwards (rays don't hit ladders). Highest object id in
  any installed mission (stock + The Thief's Mission + 2 small FMs): 4815.
- Engine does: the grab itself (its first-touch grab). Script does: lines the player up.

### 3. Bigger weapon hit spheres (DLL)
Player sword/blackjack (creature `armsw2`): 4 spheres, radius **0.15 → 0.25 ft** (`[Weapon] SphereRadius`,
0.05–0.6). Guards use 0.40. Written once at start-up.

### 4. Coyote time + jump buffer (DLL)
- Wraps the `jump` and `jumpblock` input callbacks.
- Coyote: a press up to **175 ms** (150 until v0.20; user found presses at 167/184 ms just missed) after walking off an edge (`[Jump] CoyoteMs`) jumps.
- Buffer: a press up to **100 ms** before landing (`[Jump] BufferMs`) jumps on touch-down.
- Both call the engine's own jump function; its ground-contact check is routed through the DLL, which reports
  full contact only during these jumps.

### 4b. Higher jump (DLL, v0.12)
- Jump height x**1.10** (`[Jump] HeightScale`, 1.0–2.0; v0.12–v0.18 shipped x1.25). Game: strength 14.0 (take-off vz ~12.4 ft/s measured,
  gravity 32 → ~2.4 ft); x1.10 height = strength x sqrt(1.10) = 14.68 (~2.6 ft); x1.25 was 15.65 (~3.0 ft).
- The `jump` and `jumpblock` callbacks load the strength with `movss xmm1,[rip+d]` from a SHARED .rdata
  constant (14.0, other code may use it: not written). Both displacements are re-pointed at our own float in
  an int3 gap. The jump function has no other callers, so only player jumps change (incl. jumping off
  ladders/ropes, and the DLL's coyote/buffer jumps).
- User: height feels ok (x1.25); later compared x1.0 and x1.10 in game and chose x1.10 (v0.19). Not checked: fall damage / landing noise from the higher jump.

### 4c. Air control (DLL, v0.15)
- Probe v0.13 (standing jumps, stick forward mid-air): the engine keeps setting the control velocity in the air
  (axis 0 = 11 ft/s with full stick) but horizontal velocity stays 0.00: vanilla has no air control.
- v0.15 (user): only in a jump, from an accepted jump (ground/ladder/rope/coyote/buffer) until landing, fall included;
  walking off a ledge = no steering. (Tried "only while rising" first; user chose the whole jump.) Swimming: mode 2
  confirmed in game (log), air control idle there; the faster swim-hopping is the engine jump's x1.4 horizontal carry.
- Every frame in the air (not climbing/mantling; player mode not 2/3/5/7, assumed swim/climb/slide/dead from the
  Dark enum, untested), horizontal velocity is pushed toward the control velocity, rotated by the player's
  heading, at `[Air] Accel` = 25 ft/s², never past that speed in that direction (momentum kept, no speed gain).
- Heading: script binding "Facing" (found by its name pointer in the binding table, pattern OBJ_FACING) → object
  service, vtable +0xA0 (out vec3, obj). Convention seen in game (z = heading in degrees, + sidestep = left) is used from the start; walking on the
  ground keeps checking it and switches air control off if movement clearly disagrees (v0.14: waited for a
  ground confirmation first, so the first mid-air moves did nothing; the user noticed). "Clearly" (DLL 0.18):
  a frame counts only at full walk speed (within 0.3 ft/s, so sliding along a wall never counts) and is a miss
  only beyond 60 degrees off; off after 120 misses that outnumber good frames 4:1. DLL 0.16 counted 20+ degrees
  at 1.0 ft/s, and a sidestep along a slanted wall (26 degrees off) switched air control off 28 s into a new
  game (user log, 2026-12-10); retest with 0.18 (new game, sidestepping along walls): stayed on.
- Control block layout (+0x1DC axis on, +0x1E8 speed) checked by the SET_CTL pattern (from MODE_FN).

### 5. Rope catch (DLL)
- Falling (> 2 ft/s) within **2.0 ft** (`[Rope] CatchReach`) of a rope's line at the player's height: the DLL
  attaches the player, repeating the engine's grab: player model +0xC4 = rope, +0xDC = segment below the
  player, the engine's attach function, the rope push (player's sideways speed added to the segment, engine's
  factors 5.0 / 0.1), player state → climbing.
- The rope just left (let go or jumped off) catches again only **6 ft** lower (`[Rope] ReCatchDrop`);
  0.15 s on the ground clears that.
- Stuck rescue: in the air near a rope with |vertical speed| < 1 ft/s for 400 ms → attached.
- The engine's own rope grab-on-touch also still works as normal.

## No fixed addresses (DLL)
Everything is found at start-up; nothing depends on the exe build number.
- `tools/mksig.py` (dev only) turns 15 engine functions into byte patterns in `dll/sigs.h`; every call target,
  RIP-relative address, image-base-relative table offset (e.g. `0xf76ff4(%rsi,%r13)`) and switch jump table
  inside is a wildcard; named "picks" say which addresses to read.
- Start points from data: the `jump`/`jumpblock` input records (by name, callback at +0x68), the import table
  (`SDL3.dll!SDL_PollEvent`), the `armsw2` string. Everything else is reached from those and must match its
  pattern; shared globals are cross-checked.
- Anything not found → that feature is off, logged in `ThiefMovement.log`, game unchanged.
- Game update 1.1.7314 -> 1.1.7352 (2026-12-11): 14 of 15 patterns still matched. `CTL_FN` failed only because
  its table offsets and jump table moved (code itself unchanged), which switched rope catch and air control off.
  Since DLL 0.20 those are wildcards too; the new patterns match 1.1.7352 and keep every fixed byte of the old
  ones (checked offline), so 1.1.7314 still matches. A real code change to one of the functions still switches
  its feature off.

| Hook | Since |
|---|---|
| `armsw2` weapon-sphere rows (data write) | v0.1 |
| `jump` + `jumpblock` callback pointers | v0.2 |
| jump function's ground-contact call → 14 bytes of int3 padding → DLL | v0.2 |
| jump strength load in both callbacks (disp32) → float in int3 padding | v0.12 |
| import slot `SDL_PollEvent` (once per frame) | v0.2 |
| rope attach + push (calls engine functions, writes player model / state) | v0.6, push v0.11 |

## Settings
`dll/ThiefMovement.ini` is the only source: built into the DLL as the defaults (a key missing from the game
folder's ini takes the shipped value) and the dev install (`dll/build.sh install`) always copies it over the
game's. `[Jump] Log=1` writes coyote/buffer/rope-catch events to `ThiefMovement.log`; start-up lines are
always written. Script debug: `MV_DEBUG` in `movement.nut` (0 in anything released).

## Test evidence (one machine, Proton)
| Feature | Evidence |
|---|---|
| Mantle | user: "nailed it" (tapped gap), "worked great" (smooth), works off ladder and rope; one mission |
| Ladder catch | 22/22 in one session, one mission (miss7); code unchanged since |
| Hit spheres | user: "felt ok"; value confirmed after 20 s |
| Coyote / buffer | coyote fired in 4 sessions; buffer confirmed once (66 ms); `jumpblock` binding never seen in a log |
| Rope catch | one rope, one mission: 5/5, 0/1 (2 ft above the floor), 3/3 let-go re-catches; user: "seems better". Stuck rescue and rope push (v0.11) not yet tested |
| Higher jump | log: strength 14.00 -> 15.65 applied every session since v0.12, take-off vz 14.5 (was ~12.4); user: "height feels ok" at x1.25. Fall damage / landing noise not checked |
| Air control | v0.14 log: forward 11 / back 5.5 / sidestep 7.7 ft/s reached, running jumps keep speed, works from the first jump; user: "feels pretty good" (Accel 25). v0.15 log (43 airborne stretches): jumps steer through the fall; walk-offs/drops (engine mode 6 too, but no jump press, vz 0 at take-off) and swimming (mode 2) get none; user: "seems ok now". Ladder catch + air control after a jump: user tested, "ok" (debug log was off, no log evidence) |
| Sweep fixes (v0.16 DLL) | swim test: 8 coyote/buffer jumps skipped while swimming, top swim speed 9.2 ft/s (was 19.9 with spam-jumping); coyote + buffer still fired on land; user: "feels good". Air control with CoyoteMs=0 + BufferMs=0: tested, steering 0 -> 3.8..10 ft/s in 5 jumps. Load-mid-air reset: not tested (user: non-issue) |
| Kill switch fix (v0.18 DLL) | v0.17 log: air control switched off 28 s into a new game (sidestep 26 degrees off, a slanted wall). v0.18 log: new game, sidestepping along walls, no switch-off; user: "that worked". |
| Mantle limit 5.6 ft (v0.19) | x1.10 jump, debug log: standing jumps steered into a wall the engine mantles on a held jump (grabbed at 5.17 / 5.52 ft) were refused on a tap at 5.1-5.5 ft ("ledge ... above the feet (allowed 1.0-5.0)"). With 5.6: 4 assists at 5.10-5.50 ft, including a standing jump + air control; user: "it works well". |
| DLL on Windows | never run |

## Known gaps
- Rope catch tested on one rope only; stuck rescue never triggered; cause of the one 15 s "resting on the rope" hang unknown.
- No player install method yet (Workshop can carry the .kpf; nothing delivers the DLL).
- Ladder catch and mantle tested in one mission each; not in fan missions.

## Non-goals
No new moves (wall jumps, double jumps, sprint). No auto-aim. Doesn't depend on other mods.
