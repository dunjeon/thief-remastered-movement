# Thief Movement — research and development history

The full diary of how each part was found and built (2026-12-10), kept as written. For what the mod
is NOW, read [DESIGN.md](DESIGN.md). Older statements in here may be superseded.

Status (2026-12-10): all parts done, debug off, not released.
- Script mod (movement.kpf v0.14): forgiving mantle; ladder catch while falling.
- DLL (winmm.dll v0.10; settings: the shipped ThiefMovement.ini is built in as the only defaults and install overwrites the game copy): bigger weapon hit spheres; coyote time + jump buffer; rope catch while falling.
  No fixed addresses: finds the engine code by byte patterns (see "No fixed addresses").

## Changed game values

Every engine value this mod changes, with the original. Keep this table current.

| What | Where | Original | Changed to | Since | How |
|---|---|---|---|---|---|
| Player sword + blackjack hit-sphere radius (4 spheres, creature `armsw2`) | exe `.data`: the `armsw2` creature entry's weapon-sphere rows (0x140F5DCAC + n×0x14 in 1.1.7314) | **0.15 ft** | **0.25 ft** (ThiefMovement.ini `[Weapon] SphereRadius`, allowed 0.05-0.6) | winmm.dll v0.1, 2026-12-10 | Written once at load. Found from the `armsw2` string (v0.6+); only if all 4 rows look as expected |

Engine code the DLL hooks (behaviour, no stored values changed). All found by pattern search (v0.6+):

| Hook | What it does | Since |
|---|---|---|
| `jump` + `jumpblock` input callbacks (pointer at input record +0x68) | wrapped: coyote time (150 ms) and jump buffer (100 ms) call the engine's own jump | v0.2 |
| jump function's ground-contact call | sent through 14 bytes of int3 padding to the DLL, which reports full contact only during the DLL's own (coyote/buffer) jumps | v0.2 |
| exe import slot `SDL3.dll!SDL_PollEvent` | once-per-frame tick (ground tracking, rope catch) | v0.2 |
| rope attach | falling within 2 ft of a rope: the engine's own rope-grab steps (player model +0xC4/+0xDC, attach function, player state "climbing") | v0.6 |

For comparison (not changed): guards' and most creatures' weapon spheres are 0.40 ft.

A mod for Thief: The Dark Project Remastered that makes movement and combat feel
more forgiving without changing how the game plays:

1. **Weapon hit shapes**: sword and blackjack hits land when they visibly should.
2. **Mantle assist**: catches ledges the engine's own mantle misses.
3. **Coyote time**: you can still jump just after walking off an edge.
4. **DLL patch** (optional, last): changes the engine's built-in mantle and jump numbers.

Each part has its own on/off switch and can be tested alone.

## Mod behaviour values (no engine value changed)

The script mod (`mod/`, movement.kpf) changes no engine data; it decides when to help. Final
values of the forgiving mantle (Part 2, mod v0.8, 2026-12-10, user-tested at a gap, off
ladders and off a rope arrow):

| Setting | Value | Meaning |
|---|---|---|
| `MV_JUMP_VZ` | 9.0 ft/s | leaving the ground or a ladder/rope faster than this upward = a jump (real jumps 10.1-13.97) |
| `MV_GROUND_GRACE` | 150 ms | the jump must start within this of the ground/ladder |
| `MV_WALL_REACH` | 1.6 ft | wall ahead at chest (+0.5) or waist (-1.2 ft from the centre) |
| `MV_LEDGE_MIN` / `MV_LEDGE_MAX` | 1.0 / 5.0 ft | ledge top above the feet |
| `MV_ONTO` | 1.1 ft | where the player is put, past the wall face (needs floor there) |
| `MV_ROOM_CROUCH` | 3.6 ft | minimum headroom on the ledge |
| `MV_CONFIRM_MS` | 50 ms | wait for an engine grab (held jump grabs at once); first sighting kept |
| `MV_CONFIRM_LADDER_MS` | 200 ms | same, for jumps off a ladder/rope (engine climb-off comes ~0.1-0.15 s later) |
| `MV_LIFT_MS` / `MV_ONTO_MS` | 200 / 120 ms | smooth lift (ease-out), then onto the ledge (smoothstep) |
| `MV_SETTLE_MS` | 250 ms | hold still on the ledge afterwards |
| `MV_DEBUG` | 0 | 1 = log every decision to darkscript.log as `[ThiefMovement]` |

Ladder catch (mod v0.9, 22/22 in test; unchanged since): falling (vz < `MV_CATCH_FALL_VZ` -2 ft/s)
within `MV_CATCH_REACH` 2.5 ft of a ladder -> eased 120 ms to `MV_CATCH_STAND` 1.3 ft in front of its
climbable face, facing it, then pushed in at `MV_CATCH_PUSH` 4 ft/s; the engine's first-touch grab
catches it. Not within 500 ms of jumping off / 300 ms of letting go of a ladder; max 4 tries per fall.

Rope catch (DLL v0.9, user: "seems better", 2026-12-10). `ThiefMovement.ini [Rope]`:

| Setting | Value | Meaning |
|---|---|---|
| `Catch` | 1 | rope catch on |
| `CatchReach` | 2.0 ft | falling (> 2 ft/s) this close to the rope's line at the player's height -> attached |
| `ReCatchDrop` | 6 ft | the rope just left (let go or jumped off) catches again only this far below where it was left; 0.15 s on the ground clears it |
| (fixed) stuck rescue | 400 ms | in the air near a rope but not moving up/down (|vz| < 1 ft/s) -> attached |
| `Log` | 0 | 1 = rope segment debug lines in ThiefMovement.log |

## Non-goals

- No new moves (wall jumps, double jumps, sprint).
- No auto-aim that hits enemies you didn't swing at.
- Stands alone: it doesn't depend on or merge with other mods.

## What we know about the engine (from earlier mods)

Facts confirmed in game while building AutoTool, No Clutter and TDS HUD:

- Mods are `mods/<name>.kpf` zips with `modinfo.json`, `dbmods/*.dml` and
  `sq_scripts/*.nut`, enabled through `mod_path` in `cam_user.cfg`/`cam_mod.ini`.
- Per-frame code: register a handler with `::ND.g_PlayerCore.AddHandler(obj)`, keyed
  to the core object so it re-registers after a level or save load.
- Inside per-frame code, `SqRootScript` members (`ObjID`, `LinkDest`, ...) are not
  available. Use the `Object.*` and `sLink(l)` style APIs.
- `Physics.GetVelocity` works. `Physics.SetVelocity` on the player **only partly
  sticks** (the engine's own movement mixes in).
- `Object.Teleport(player, pos, facing)` works for small corrections.
- `Engine.ObjRaycast` (objects + world) and `Engine.PortalRaycast` (world only)
  work. About 16 rays per frame costs nothing measurable at 60 fps.
- `DarkGame.GetPlayerMode` does **not** exist. Player state has to be inferred
  (camera height, velocity, raycasts).
- Camera eye offset above the player's centre: about 2.6 ft standing, about 0.6 ft
  crouched. The feet are about 3.0 ft below the centre.
- `print()` goes to `darkscript.log`. Always check for the mod's "running" line
  before trusting a test.
- `build.sh install` must write the .kpf atomically (copy to .tmp, then mv), or the
  game can load a half-written file.

### Engine settings (from `base.kpf:defaults/`)

| Setting | Default | Notes |
|---|---|---|
| `new_mantle` | on (`cam_ext.cfg`, "Enhanced mantling") | Keep on. Mantle assist runs on top of it. |
| `climb_touch` | 0 (`dark.bnd`) | 1 = ladders and ropes are grabbed by touch. The player's choice; must not break us. |
| `+crouchhold` | bound to Ctrl | Already exists. |
| `new_mantle_fwd`, `jump_speed_boost`, `lean_unrestricted`, `no_swing_assist`, `scale_player_speed` | not in any cfg | Found only as strings in the exe. Probably developer switches. A curiosity check, not a plan. |

## Shared foundation: the player probe

All script parts read one per-frame snapshot instead of each doing their own raycasts:

- position, velocity, camera eye offset
- **grounded**: a short ray down from the feet (≤ 0.3 ft) hits something
- **time since grounded**, and whether the player left the ground by **walking off**
  or by **jumping** (a sharp rise in vertical speed vs. a plain loss of floor)
- **climbing**: on a ladder or rope (see research R3); all assists stay off while true
- **wall ahead**: chest-height ray along the facing/movement direction

Each part only reads the snapshot and decides. Only one part may move the player in a
given frame (priority: mantle assist > coyote).

## Part 1: weapon hit shapes (data only)

**Problem:** a swing that visibly passes through an enemy sometimes doesn't count.

**Idea:** during a swing the player's weapon has a small physics shape that does the
hit test. Making it slightly larger (or adding a second sphere further out along the
blade) makes hits more forgiving without changing damage or knockout rules.

**Approach** (R4 found no physics data on the weapons; this plan may change, see R4):
1. Find the player sword and blackjack archetypes and their physics properties
   (PhysType / PhysDims, or whatever the weapon uses; see R4).
2. A DML that scales the radius up in small steps (for example ×1.25, then ×1.5).
3. Blackjack knockout rules (target must be unaware, hit near the head) stay as they
   are. Only the contact test gets easier.

**Risks:** a shape that's too big hits walls first and bounces the swing. Test in
tight corridors.

**Switch:** the DML is its own file, so it can be left out of the kpf.

## Part 2: mantle assist (script)

**Problem:** a jump into a ledge that is clearly reachable sometimes doesn't mantle.

**Detection** (all must hold):
- airborne after a jump (not falling from height), or just jumped
- moving or pressing toward a wall: the chest ray hits within about 1.5 ft
- a ledge top exists: a ray down from above the wall (eye height + reach, about
  1 ft past the wall face) hits a surface
- the ledge top is within the engine's normal mantle height, and is flat enough to
  stand on
- there's room to stand or crouch on it: a ray up from the ledge top is clear for the
  player's height (crouch height if standing doesn't fit)
- not climbing

**Hand-off to the engine:** when these first hold, wait about 0.15 s. If the player is
rising in the way an engine mantle rises, do nothing. Only if the engine didn't take
it, assist.

**Assist:** a short series of small `Object.Teleport` steps (up, then forward) over
about 0.3–0.4 s, so it looks like a mantle rather than a pop. Clear the horizontal
velocity at the end. Teleport rather than velocity, because velocity only partly
sticks.

**Tuning knobs:** assist reach above the engine's limit (start at +0 ft: assist only
what the engine should already have done), wait time, step duration.

**Risks:** mantling into places you weren't meant to reach (rooftops in some FMs).
Starting with no extra reach keeps that the same as stock.

## Part 3: coyote time (script)

**Problem:** jumping right as you run off an edge often does nothing, because the
engine already thinks you're falling.

**Rule:** for a short window (start at 0.15 s) after **walking off** (not jumping off),
a jump press gives a normal jump: set the upward speed to the engine's jump speed and
keep the horizontal speed. Applied at most once per fall.

**Blocker: detecting the jump press** (R1). The engine ignores jump while airborne, so
nothing obvious happens that a script can see. Candidates, in order:
1. A key binding that runs two commands (`+jump` plus a command that sets something
   a script can read).
2. A script message or engine event that still fires on an ignored jump.
3. Reading the bound key state from Squirrel, if any API allows it.

**Fallback if R1 fails:** "late drop". For the window, a script keeps you level with
the edge you walked off, so the engine still treats you as grounded and the real jump
works. This gives you the same feel by another route but needs careful testing near
drops (it must never stop an intended fall for more than the window).

**Also worth having:** a jump buffer. A jump pressed up to about 0.1 s before landing
fires on landing. It has the same R1 dependency.

## Part 4: DLL patch (optional)

Only if parts 2 and 3 still leave mantling or jumping feeling short. A proxy DLL that
the game loads at start-up: find the engine constants for mantle height and
reach and jump speed, and patch them in memory at startup.

- Most control, most fragile: any game update can move the constants.
- If done, reduce or turn off the mantle assist's extra reach so they don't stack.

## How the parts share the player

| Situation | Who acts |
|---|---|
| Ladder or rope (with or without `climb_touch`) | Engine only; all assists off |
| Jump into a ledge, engine mantles | Engine only (the assist waits, sees the rise, does nothing) |
| Jump into a ledge, engine misses | Mantle assist |
| Walk off an edge, press jump within the window | Coyote |
| Mid-swing | Hit shapes only (data, no per-frame action) |

## Research checklist (before code)

- **R1. Jump input while airborne:** can a bind run two commands? Is there a
  console variable or script message a script can read? This decides coyote vs.
  late drop.
- **R2. Engine mantle limits:** the maximum ledge height and reach the engine
  mantles at, and what an engine mantle looks like in the probe (velocity/position
  over time). Measure with a debug build that logs during manual mantles.
- **R3. Climbing state:** is "climbing object" (string `GetClimbingObject` in the exe)
  reachable from Squirrel? If not, infer it from velocity patterns near Climbable
  objects.
- **R4. Weapon physics:** which archetypes and properties define the player's sword
  and blackjack hit shapes. Dump them from the game data.
  **Result (2026-12-10, `tools/gamdump.py` on `thief.kpf:dark.gam`):** none of them
  has a physics property. `Weapon` (-235) has only `PhysAICol` and `Collision`;
  `Swords` (-1265), `Sword` (-236) and `Blackjack` (-2430) have inventory, model,
  script, damage and `WpnExposu` props, but no `PhysType`/`PhysDims`/`PhysAttr`. The
  arm motions (`PlayerArm` -1412, `PlayerSword` -1357) only have `MotorCont` and
  `MotPlyrLi` (arm offset 0.2, -0.6, -2.4). So the swing's hit shape is created by
  engine code at runtime (`no_swing_assist` is in the exe too), not read from data.
  Possibly sized from the weapon model, unconfirmed.
  **Probe result (2026-12-10, probes/weaponprobe, test in a stock mission):**
  - Swing events: player gets `StartWindup` → `StartAttack` → `EndAttack`; the weapon
    gets `FrobInvBegin`/`FrobInvEnd`, then `PhysMadePhysical` ... `PhysMadeNonPhysical`.
  - The **player's** sword and blackjack are made physical only for the hit window,
    about 0.5 s after `StartAttack`: sword about 0.15 s, blackjack about 0.23-0.25 s.
    Shape: `PhysType` 1 (sphere) / 12, `PhysDims` Radius 0.15, 0.15 ft, offsets 0.
    Outside the window they have no physics.
  - An **AI's** sword (created per fight) gets the same kind of shape with
    **Radius 0.4**. So the player's hit spheres are under half the AI's size.
  - `Object.Position` of the held weapon = the player's centre (2.4 ft below the eye),
    so the sphere placement isn't visible through position.
  - Scripts on the weapon receive `PhysMadePhysical`, so a script can act at the
    exact start of the hit window.
  - `DarkUI.InvWeapon()` also returns arrows (Water, Broadhead) when the bow is out.
  **Next:** a test that, on the player's weapon `PhysMadePhysical`, sets
  `PhysDims` Radius 1/2 (for example to 0.3) and logs the read-back, then a hit test on
  guards and walls. If the engine honours it, Part 1 is a small script.

  **Test 2 result (probe v0.2): CRASH, do not repeat.** Setting `PhysDims`
  Radius 1/2 = 0.3 inside the weapon's `PhysMadePhysical` handler:
  - the message arrives **before** the model is built ("before" read showed no
    PhysType); our `Property.Set` made the engine build a model right then, which
    sent a second, nested `PhysMadePhysical`;
  - the result was a 1-submodel sphere (`PhysType 1/1`) instead of the engine's
    12-sphere weapon model (`1/12`);
  - the game then crashed (access violation in Thief1Remastered.exe+0x12C68A, a list
    pointer holding the text "bj_body1"): the engine kept a pointer to the model we
    replaced.
  Conclusion: the weapon's `PhysDims` must not be written while the engine owns the
  model. Probe v0.3 has the write turned off (`WP_RADIUS = 0`).
  Remaining routes: (b) a script hit assist that leaves the engine's model alone,
  (c) a DLL patch of the 0.15 constant where the engine builds the 12 spheres.

  **DLL search result (2026-12-10, Thief1Remastered.exe sha256 in
  scratchpad, game version 1.1.7314 / "Patch Final 1.29"):** the engine has a static
  table of creature types in `.rdata` (name pointer, then pointers to joint and
  physics tables). Field +0x50 of each entry points to a *weapon sphere* descriptor
  `{int count; ptr table}`, and each table row is 20 bytes
  `{int jointA; int jointB; float t; float radius; int 0}` (a sphere at `t` of the
  way from jointA to jointB).
  | creature | descriptor | rows |
  |---|---|---|
  | `armsw2` (the player's arm: sword and blackjack) | 0x140F5DB00 | 4 × r **0.15**: joints 3→4 at 0.50, 0.67, 0.84, and joint 4 |
  | `swgard02`, `mguard`, `conbase`, `burrick`, `expappa` | ... | 4 × r 0.40 (joints 15→17) |
  | `crayman`, `bugbeast` | ... | 4 × r 0.40 |
  | `expzom` 0.30, `spidey7` 0.30/0.10, `sweel` 0.50 | ... | |
  The player's 4 radii are the floats at **0x140F5DCAC, 0x140F5DCC0, 0x140F5DCD4,
  0x140F5DCE8** (RVA 0xF5DCAC + n×0x14), in `.data` (writable, so no VirtualProtect
  needed). Matches the probe: player 0.15, guard sword 0.4.
  **Patch plan:** at DLL load, check all four floats are 0.15 (otherwise log "unknown
  game version" and do nothing), then write the new radius (start 0.25, try 0.3).
  **Loader (decided 2026-12-10):** a `winmm.dll` proxy: SDL3.dll and soft_oal.dll import WINMM at startup,
  it isn't a KnownDLL on Windows, and it's the usual mod-loader name. It forwards every
  export to the real system winmm. Windows: drop it in the game folder. Proton/Wine:
  also needs the launch option `WINEDLLOVERRIDES="winmm=n,b" %command%` (or a
  per-app DllOverride).

  **Part 1 DONE (2026-12-10): winmm.dll v0.1, SphereRadius 0.25.** In game: log
  confirmed 0.15 → 0.25 and still 0.25 after 20 s; no crash. The user: "it did feel ok".
  Hit windows now often end at once (sword 8 of 21 swings at 0 ms, most others
  17-100 ms); the user thinks those were mostly parries (the guard's 0.4 spheres meet
  ours sooner), which is fine. Combat is a last resort in Thief, so don't over-tune it.
  Probe removed from mod_path and mods/ afterwards (source kept in probes/weaponprobe).

  **Original plan:** a debug build that logs, while a weapon is in hand
  (`CurWeapon` link from the player), whether the weapon has physics and its
  `PhysType`/`PhysDims` values before, during and after a swing. Then, depending on
  what it shows: (a) an exaggerated `PhysDims` DML on `Sword`/`Blackjack` to see if
  the engine honours it, else (b) a script hit-assist or (c) the DLL patch.
- **R5. Jump speed:** the engine's jump vertical speed (log it from real jumps), so
  coyote jumps match.
- **R6. Curiosity check:** `new_mantle_fwd` and `jump_speed_boost` in the console, 2
  minutes, note anything visible.

### Movement probe v0.1 results (2026-12-10, stock mission, user test)

- **R5 jump:** take-off vz **12.37 ft/s** (10.1-12.9 seen; standing and running alike),
  gravity about **32 ft/s²** (vz drops 1.6 per 50 ms). A jump on flat ground peaks about
  **2.2 ft** up and lasts about **0.77 s**. Running speed about 10 ft/s (up to 14-18).
- **R2 engine mantle signature:** in the air, velocity suddenly becomes exactly 0
  (vz = 0 and hs = 0) and stays there about **0.3 s** (the "grab"); then the player's
  position **jumps up ~3.4 ft in one frame**, and the camera offset dips (to about
  -0.7 ft) and rises back to normal (2.6) over about 0.2 s. Total about 0.55 s.
  Seen mantling a ledge **about 6.2 ft above the floor** from a running jump that
  only peaked 1.8 ft. The highest ledge it takes is not found yet; a 7.25 ft ledge
  was faced but no mantle onto it is in the log.
  So the mantle assist can tell "the engine is mantling" by the freeze (vz = hs = 0 in
  the air) and must stay out of the way then.
- **R3 climbing:** `Physics.GetClimbingObject` exists (no error), but the probe's read
  of its result always said "no" (bug: v0.1 read the out-parameter; the return value
  printed as `(null : 0x0)` while not climbing; check the return value while on a
  ladder). By motion alone, climbing is clear: in the air, horizontal speed about 0,
  steady vertical speed up to about **±4.8 ft/s** for seconds (ladder up 23 ft took
  9.6 s). A climb ends at the top with a mantle (vz 10-13, then the freeze).
- **R1 jump input:** no script message at all on a jump (the player only got
  Damage, Slain, Timer, Sim, mode changes). Messages are a dead end for R1.
- **Second test (2026-12-10): no failed mantle found.** The user tried to make
  mantles fail and couldn't: "if I wanted to make it, I did". About 15 mantles in the
  log (from jumps, walk-offs and standing), ledges from about 3.5 to 8 ft. The only
  jump into a ledge without a mantle faced a 7.4-7.7 ft ledge (too high, as expected).
  The engine's `new_mantle` already does the job; Part 2 has nothing to fix so far.
- **Likely cause of player complaints (user, 2026-12-10):** the engine only mantles
  while **jump is held**. Players who tap jump expect the mantle to happen anyway.
  The user's own tests held jump, so they never failed. Test: tap jump at ledges with
  probe v0.2 and look for `*** MISS?` lines.
  **Fix idea "sticky jump":** a jump take-off is visible to scripts (vz ≈ 12.4 from the
  ground), and that's proof of a jump press. After one, the mod holds jump for the
  player, with `Debug.Command("+jump")` (Debug.Command is proven to work, see AutoTool),
  until landing or the end of the mantle, then `-jump`. The engine then does its own
  real mantle with its own rules and animation. Unknowns: does `+jump` from a script
  count as held? Does holding through the landing cause a second jump?
- **Tap test (probe v0.2, 2026-12-10): first real miss caught.** Running jump
  (vz 12.37, hs 14.7) across a gap; reached the far wall only after the peak (already
  falling, 1 ft below take-off), straight on (angle 1.8°), wall 1.2 ft, ledge top 2.56 ft
  above the take-off floor (about 3.5 ft above the feet at contact), headroom 6+ ft.
  No grab; fell 14 ft. A held-jump mantle grabs ledges up to about 6 ft above the feet,
  even while falling (an earlier MANTLE OK grabbed at dz 0 on the way down), so this
  fits "jump was released". Sticky jump would have kept the mantle check alive.
- **Sticky jump FAILED, dropped (2026-12-10).** Mod v0.1/v0.2: held "jump" by script on
  every detected jump; the tapped gap jump still missed with all three command forms.
  Self-test (standing still, press jump by script): `+jump`/`-jump`,
  `Debug.Command("jump", "1"/"0")` and `Debug.Command("jump 1"/"jump 0")` **never made the
  player hop** (two sessions). Scripts can't press or hold jump.
  Established: held jump mantles, tapped jump doesn't (user's tests, and the logs).
- **Mantle assist v0.3 (mod/, 2026-12-10):** after a real jump (take-off vz ≥ 9 within
  150 ms of the ground), when moving into a wall (chest or waist ray, 1.6 ft) with a ledge
  top 1.0-4.5 ft above the feet, a floor 1.1 ft past the wall face, ≥ 3.6 ft headroom
  there, a clear path up then across, not climbing, and no engine grab for 100 ms:
  teleport straight up to standing height, then 90 ms later onto the ledge, velocity 0.
  `Physics.GetClimbingObject` return value works for climbing (probe v0.2 logged
  `CLIMB START on 183 ladder12`).
- **v0.4 WORKS (2026-12-10):** tapped gap jump: ledge seen 2.71 ft above the feet while
  falling (vz -12.2), 50 ms wait, lifted 3.38 ft (the engine's own step is ~3.4), onto
  the ledge. User: "nailed it".
- **v0.5:** after landing on the ledge, hold the player still for 250 ms (no sideways
  movement, like the engine's mantle settle), so a pushed stick doesn't carry them on.
- **v0.5:** user: "feels good", but "a bit jarring" (two instant pops: up 3.4 ft in one
  frame, then forward).
- **v0.6:** smooth mantle: lift over 200 ms (ease-out), onto the ledge over 120 ms
  (smoothstep), one small teleport per frame, then the 250 ms settle. Total about 0.57 s
  (the engine's own mantle measured about 0.55 s).
- **v0.6 works** ("worked great"). Ladder test: the user climbed down ~7 ft, then
  jumped OFF the ladder (vz 12.9) at a ledge ~4.9 ft above the feet; no assist (v0.6
  only counted jumps from the ground and switched off for any airtime that touched a
  ladder). Fell ~15 ft.
- **v0.7:** a jump off a ladder/rope counts as a jump; no assist only WHILE climbing.
  Jumps off a ladder wait 200 ms for the engine (its top-of-ladder climb-off mantle
  comes ~0.1-0.15 s after the push).
- Probe note: `ledge=8.00` means taller than 8 ft (the downward ray started inside
  the wall).

### Coyote time research: the engine's jump (2026-12-10, exe 1.1.7314)

- Input variables ("ibvars": `jump`, `crouch`, `leanforward`, ...) are records of 0x98 bytes in
  `.data`: `char name[32]`, value string at +0x20 (`"0"`), **callback pointer at +0x68**.
  `jump` record at 0x140F6F0C8, callback pointer at **0x140F6F130** → **0x140497870**.
  The table is writable `.data`, so the DLL can swap in its own callback and call the original.
- Jump callback 0x140497870 (args: rcx ?, rdx = value string):
  - returns at once if `[0x14F722930] != 0` (some "input off" flag);
  - value != 0 and player state `[[0x14F71EB80]+0x24] == 7` → ignored;
  - calls **0x140496320**, which recomputes four globals from the player's physics:
    `0x1419C4ED8` = terrain contact (0x1405170A0(player)),
    `0x1419C4F68` = object contact (0x140517910(player)),
    `0x1419C4FF8` = climbing (ladder/rope state != 0),
    `0x1419C5088` = mantling (state & 0xF in 1..4);
  - **press (value 1.0):** sets **jump-held byte `[[0x14F71EB80]+0x4B] = 1`**; if
    (terrain || object || climbing) and not mantling → **jump: 0x140519AD0(any, xmm1 = 14.0f)**
    (the function finds the player itself via `[0x14F71EB78]` = player object id);
    otherwise the press does nothing (this is the coyote moment).
  - **release:** held byte = 0; if mantling → 0x1404DED80(player, 1).
  - Player object id: `[0x14F71EB78]`. Player state struct: `[0x14F71EB80]`.
- The jump function has only two callers (0x1404474DF and the callback).
- Why script `Debug.Command("jump ...")` did nothing: `jump` is an input variable, not a
  console command (Debug.Command does work for real commands, e.g. `clear_item`).
- A per-frame hook on the game thread is possible by patching the exe's import of
  `SDL_PollEvent` (SDL3.dll), so the DLL can track "time since last on the ground".

**Coyote plan (DLL v0.2):**
1. Per frame (SDL_PollEvent hook): call 0x140496320 and read the contact flags; remember
   the last time the player was on terrain/object (not climbing, not mantling), and whether
   the player has jumped since (set when our callback sees an accepted jump).
2. Jump callback wrapper: call the original. If it was a press, the player is now in the
   air, was on the ground ≤ 150 ms ago, didn't jump since, and isn't mantling/climbing →
   call 0x140519AD0(0, 14.0f) ourselves: a real engine jump, just late.
3. Jump buffer (same hook): a press up to ~100 ms before landing jumps on touch-down.
4. All of it checked against the known build first (record name "jump", callback pointer,
   first bytes of each function); otherwise log and do nothing. Settings in
   ThiefMovement.ini (`[Jump] CoyoteMs`, `BufferMs`, 0 = off).
**DLL v0.2 built (2026-12-10), in test:** wraps BOTH `jump` and `jumpblock` callbacks (any key or
button can be bound to either). Per-frame tick when the exe's SDL_PollEvent returns false (end of
the event drain). Version check = record names, callback pointers, 20 rip-relative instruction
targets, held-byte stores, jump-function prologue, strength 14.0. A press took the jump path if
the callback set the held byte (we clear it first and restore it otherwise, e.g. jumpblock blocking).
Ground contact within 250 ms of a jump counts as the take-off. ini `[Jump] CoyoteMs=150
BufferMs=100 Log=1`.

**v0.2 test 1:** hooks fired (coyote at 50 and 100 ms, buffer once) but no coyote jump happened:
the jump function 0x140519AD0 calls 0x1405191E0(player, float *contact) and returns early if
contact <= 0.5 (mid-air = 0); it also scales the jump velocity by contact (<= 1.0). Fix (same v0.2):
its call at 0x140519B32 goes through a 14-byte `jmp [rip]` in the int3 gap at 0x140497932 to a DLL
wrapper that reports contact 1.0 only while the DLL makes its own jump. The jump itself removes
the vertical velocity and sets the take-off speed, so a coyote jump from a fall is a full jump.

**v0.2 test 2 (2026-12-10): coyote works** ("feels good"): coyote jumps at 34 and 117 ms after
leaving the ground. Jump buffer not exercised in this run (fired once in test 1, before the contact fix).

**v0.2 test 3: jump buffer works** (pressed 66 ms before landing → jumped on touch-down; a press
667 ms before landing correctly did nothing). Part 3 done; `Log=0` by default.

Side note: the native jump-held byte (+0x4B) would also allow a native "sticky jump" for
mantling. Not needed now: Part 2 is done in script.

### Grab ladders/ropes while falling (DLL v0.3, 2026-12-10; REMOVED in DLL v0.4, see the ladder/rope catch below)

User request: "if the user is falling and the object is close they should just stick".
- 0x1404DE780(player id) = engine "grab the climbable I'm touching": scans the player's current
  contacts for an OBB with a climbable side (bitmask +0x264) or a rope, and starts climbing.
- Called on a jump press (from the jump function, 0x140519D7A) and from the contact handler
  (0x1404F2AA7) only if `climb_touch` (global 0x14159A168) is on, or the player had NO other
  contacts (first touch after being fully airborne). Why falls miss: already scraping a wall, ledge
  or the ladder frame → not a first contact → no grab unless jump is pressed.
- v0.3: every frame, while not on terrain/object, not climbing, not mantling, and > 500 ms after
  leaving a ladder/rope (so jumping off doesn't re-grab), the DLL calls 0x1404DE780. Only real
  contact with a climbable side grabs, so the result is the engine's own climb. ini `[Climb]
  GrabWhileFalling=1`.

### Ladder/rope catch while falling (mod v0.9, 2026-12-10)

User: "if the user is falling and the object is close they should just stick".
- DLL v0.3 called the engine try-grab every airborne frame: never caught anything (tried up to 99
  frames per fall, 0 contact frames). The engine grab needs a real physics CONTACT, and for a ladder
  the contact must be on a climbable side the player faces. DLL v0.4 removed it.
- Ray checks (Engine.ObjRaycast) NEVER hit ladders (13 scans, only a plant was hit). So the script
  finds ladders/ropes by scanning object ids (200/frame, 1..12000, forever): ropes first by PhysRope
  / PlacedRope / RopeArrowRope (rope arrows ALSO inherit "climbable"), ladders by inheriting
  "climbable" or PhysAttr "Climbable Sides" != 0. Ladder box = PhysDims "Size" (e.g. 0.25-0.5 x 1.5 x
  12-24), centred on the object position, heading only. miss7: 13 ladders + 2 rope arrows; another
  map 34.
- Catch (falling, vz < -2, not 300 ms after letting go / 500 ms after jumping off, max 4 tries):
  ladder -> slide in front of the thick face on the player's side (MV_CATCH_STAND 1.3 ft from the
  face, 0.3 ft in from the edges), facing it, then push into it at 4 ft/s keeping vz -> the engine's
  own first-touch grab catches it. **Script-only, no DLL needed: 22/22 ladder catches** (most within
  33 ms) with the DLL grab off. Aiming at the nearest point (a corner) failed: no contact.
- Ropes: object position = the fixed ANCHOR (moved 0.00 ft during every catch). While climbing, the
  player is held ~1.0 ft from the anchor's vertical line at every depth (3-27 ft) and any direction,
  so a still rope hangs straight down. Rope catch (0.9 ft from the line, approach along the camera
  heading when within 0.4 ft of the line, push toward the line) works for falls past a still rope,
  but misses after letting go: the player is pushed straight THROUGH the anchor line with no contact
  (likely the rope swings after release; the script can't see rope segments). User: it grabs when
  the rope swings back close.

**Next: Option B (user chose it, 2026-12-10): rope catch from real rope segment positions.**
Known from the try-grab function 0x1404DE780 (see "Grab ladders/ropes while falling"):
- phys model lookup: 0x140040210(&table 0x1419D10BC, &out, (int64)objId) -> out+8 -> **model.
- model+0x1C submodel count; model+0x11C -> submodel array, stride 0x50, position = 3 floats at +0
  (rope branch: `[[rdi+0x11C] + i*0x50 + 0/4/8]` minus the player's submodel position, dotted with
  the player's facing (orientation at model+0x54 via 0x140949E70) must be > 0: rope in FRONT).
- model+0x30 flags: 0x4000 checked for non-OBB climbables (= rope?); model+0xE8 -> [0] type, 3 = OBB.
- model+0x21C: second per-submodel array, stride 0x78 (velocities? used by the contact handler).
- Attach writes model+0xC4 = climbed object id, +0xDC = segment index, then 0x1404E7180(model, sub).
Plan: (1) DLL debug only: for the rope arrows, log submodel count + positions each 0.25 s while the
player is near; check against the 1.0 ft climbing offset and the swing. (2) Choose how the player
gets moved: DLL writes position/velocity, or a channel to the script. (3) Aim the catch at the
nearest segment in front of the player. Ladders stay script-side.

**Step 1 built: DLL v0.5 rope debug (`[Rope] Log=1`, repo default 0).** From the try-grab and
the lookup 0x1400402C0(_, id) -> model: the physics hash tables (0x1419D10BC moving, 0x1419D10DC
stationary) are `{vtable, Node **buckets, uint32 count}`, Node `{Model *, Node *next}`; model +0x18
= object id. Every 2 s the DLL lists models with flag 0x4000 (logged when the list changes); 4x/s,
while climbing, up to 4 s after letting go, or within 10 ft of a rope, it logs the player's
submodel 0, model +0xC4/+0xDC, and the rope's nearest segment, segment 0 and last segment.
Checks: the three table references and the try-grab bytes at 0x1404DEA26/0x1404DEA2F/0x1404DEB80.

**DLL v0.5 test result (2026-12-10, rope 3106, 8 segments, 30 ft):** layout confirmed: segment 0 at
the top, 3.94 ft apart; while climbing the player is exactly 1.00 ft from the nearest segment and
model +0xDC = the segment below the player. **The rope hardly swings**: every segment stayed within
0.1-0.6 ft of the anchor's vertical line, even right after letting go. So Option B's premise was
wrong: the script's anchor line is accurate enough. The real split is **fall speed**: all catches
that worked started at vz -2..-3.7 (one at -14 near the bottom); all misses at vz -10..-23, with the
player passing 0.02-0.2 ft from the line (straight through it) without a grab.
-> **mod v0.10 (test):** during a rope catch the fall is slowed to -2 ft/s (`MV_CATCH_ROPE_VZ`) while
easing and pushing. Ladders unchanged. The DLL rope logger stays on for this test.

**v0.10 result:** many more catches, but typically the 1st try (started ~1.0 ft from the line, already
touching: the engine grabs at ~1.17) failed and a retry from farther out grabbed; one fall failed all
4 tries. Also 2 jump-offs were re-caught by the same rope 500 ms later.
-> v0.11 result: starting 1.6 ft out did not help (pushes go 1.6 -> 0.61 ft past the rope without a
grab; most catches on the 3rd try); the no-re-catch rule had a bug (climb id already 0).
**DLL v0.6 + mod v0.12 (test):** the DLL attaches the player to the rope directly (engine grab steps:
model +0xC4/+0xDC, attach 0x1404E7180(model, 0), player state -> climbing) when falling (> 2 ft/s)
within `[Rope] CatchReach` (2.0 ft) of the rope line at the player's height; not within 300 ms of
leaving a climb, never the rope just jumped off (until ground). The script no longer catches ropes.
**DLL v0.6 test (2026-12-10):** start-up search found everything in 3 ms; spheres, coyote/buffer, rope
catch all on; 5/5 rope attaches -> climbing; jump-off after an attach was normal. Problems: (1) letting go
at the top was re-caught 300 ms later, 3 times (couldn't get off); (2) after a jump-off the player came
down ON the rope (0.36 ft from its line) and rested there for 15 s: not ground, not climbing, not
mantling, sinking ~0.1 ft/s while pushing the rope aside; jump presses = "in the air". Cause unknown
(engine or leftover from the earlier attach).
-> **DLL v0.7 + mod v0.13 (test):** the rope/ladder just left (jump OR let go) is never re-caught until
the ground; "stuck" rescue: airborne, |vz| < 1 ft/s for 400 ms, within reach of a rope -> attach (any
rope, even the one just left).
**v0.7 test:** jump-offs never re-caught; the DLL never re-caught a let-go; but the ENGINE's own touch
grab re-caught 2 of 4 let-gos mid-fall (the player drops straight down at the 1.0 ft grab distance). One
DLL attach ~2 ft above the floor didn't take (harmless). Hover not reproduced. User: the mod should make
it better, not keep engine quirks -> block the engine re-grab too.
**DLL v0.8 (test):** try-grab has 4 callers: the jump function (jump-press grab, kept) and 3 in the touch
handler (rope touching an object -> try-grab(other); generic first-touch). The DLL scans code for E8
calls to the try-grab (found via the jump-function pattern), skips the jump function's, requires
`mov ecx,[reg+0x18]` before each, and routes them through `hookTouchGrab`: refuses the player's grab while
not climbing and within 2.5 ft of the rope just left (until the ground). Climbing clears the block.
**v0.8 test / course correction (2026-12-10):** user felt v0.7/v0.8 regressed: letting go no longer let
them "fall a good bit and maybe catch it again". The no-re-catch rules (jump-off, let-go, engine-grab
block) and the ladder change were never asked for; they came from my reading of logs. GOAL (user's
words): "if the user is falling and the object is close they should just stick".
**DLL v0.9 + mod v0.14 (test):** one rule: falling within CatchReach (2 ft) of a rope -> attach; the rope
just left (let go or jump off) catches again only `ReCatchDrop` (6 ft) below where it was left (ground
for 150 ms clears it). Engine touch-grab hook removed. Stuck rescue kept. Script = mod v0.9 (ladders
22/22) plus one line: ropes skipped (DLL does them).
Earlier: **mod v0.11 (test):** rope stand-off 0.9 -> 1.6 ft (push makes a new touch, like ladders at 1.3 from
the face); after a JUMP off a ladder/rope that same object is never re-caught until ground or another
climb (a drop/let-go still is, after 300 ms).

## No fixed addresses (DLL v0.6, 2026-12-10)

User rule: the mod must NOT be tied to one game build. Since v0.6 the DLL holds no exe addresses:
- `tools/mksig.py` (dev time) disassembles 12 engine functions and writes `dll/sigs.h`: each whole
  function as a byte pattern, every rel32 call/jump target and RIP-relative displacement wildcarded,
  plus named "picks" (which instruction's target to read).
- At start-up the DLL finds: the `jump`/`jumpblock` input records by name in the data sections
  (callback at +0x68 must match its pattern) -> callbacks -> contact flags, player state, flags
  function, jump function -> player id, physics table, contact check, try-grab -> model lookup,
  attach, climb globals; `SDL3.dll!SDL_PollEvent` from the import table; the `armsw2` weapon table
  from the string and a pointer to it; a 16-byte int3 run for the contact detour.
- Cross-checks: jump and jumpblock must agree on shared globals; try-grab / lookup must agree with
  the flags function. Anything missing or different -> that patch is off, logged, game unchanged.
- Offline check (scratch script): the search run over the 1.1.7314 exe found every address exactly
  once, all equal to the old fixed ones.
- Still assumed (inside the patterns, so checked): struct offsets such as model +0x11C/+0xC4/+0xDC,
  player state +0x24/+0x4B, ibvar callback at +0x68 (record layout, not in a pattern: a wrong guess
  just finds nothing).

## Build order

1. Research R4 → **Part 1** (hit shapes). Quick, independent, you feel it right away.
2. Probe + debug logging → research R2, R3, R5.
3. **Part 2** (mantle assist).
4. Research R1 → **Part 3** (coyote, or the late-drop fallback).
5. **Part 4** only if still needed.

## Testing

- A `MV_DEBUG` switch logs the probe and each decision to `darkscript.log`. It must
  be 0 in anything released (release.sh refuses otherwise, as in the other mods).
- Each part is tested alone first, then all together.
- Test spots: low walls and crates (mantle), rooftops and ledges (coyote), ladders
  with `climb_touch` 0 and 1, tight corridors (sword shapes), and a few FMs as well as
  stock missions.
