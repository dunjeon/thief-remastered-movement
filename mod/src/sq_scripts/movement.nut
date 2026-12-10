// Thief Movement for Thief: The Dark Project Remastered — script part
//
// Forgiving mantle (Part 2). The engine only mantles while the jump key is HELD; a tapped jump at a
// ledge just bumps the wall and drops. Scripts can't press or hold jump (tested: the jump console
// commands do nothing from a script), so this mantles for the player instead:
//   - only during a real jump (the player left the ground at jump speed), never a walk-off or fall
//   - moving into a wall, with a ledge top within reach above the feet and room to stand/crouch on it
//   - not while on a ladder or rope (a jump OFF one counts), and only if the engine hasn't grabbed the ledge
// Then the player is lifted onto the ledge in two quick moves (up, then forward). The engine's own
// mantle also moves the player ~3.4 ft in one frame, so this looks the same.
//
// Design and measurements: docs/DESIGN.md in the thief-movement repo.

const MV_DEBUG = 1;

const MV_JUMP_VZ = 9.0;        // leaving the ground faster than this upward = a jump (measured 10.1-12.9)
const MV_GROUND = 3.4;         // floor within this below the player's centre = on the ground (standing ~3.0)
const MV_FEET = 3.0;           // centre-to-feet distance
const MV_GROUND_GRACE = 150;   // ms: the jump must start within this of being on the ground
const MV_WALL_REACH = 1.6;     // ft: a wall this close ahead (from the centre, at chest height) counts
const MV_LEDGE_MIN = 1.0;      // ft above the feet: lower than this is a step, not a ledge
const MV_LEDGE_MAX = 5.0;      // ft above the feet: highest ledge we lift onto (engine ~4.4 at a jump peak, + fall during the wait)
const MV_ROOM_CROUCH = 3.6;    // ft of headroom on the ledge needed at least (crouch height)
const MV_ONTO = 1.1;           // ft past the wall face where the player is put down
const MV_CONFIRM_MS = 50;      // wait this long after first seeing the ledge for an engine grab (held jump grabs at once)
const MV_CONFIRM_LADDER_MS = 200; // jumps off a ladder/rope: the engine's own climb-off mantle comes ~0.1-0.15 s later
const MV_LIFT_MS = 200;        // the smooth lift up (fast at first, easing off at the top)
const MV_ONTO_MS = 120;        // the smooth move forward onto the ledge
const MV_SETTLE_MS = 250;      // after landing on the ledge, hold the player still this long (like the engine's mantle)

class ThiefMovement
{
	m_name = "ThiefMovement";
	m_player = 0;
	m_hit = null;
	m_hitObj = null;
	m_vel = null;
	m_climbObj = null;
	m_climbApi = true;
	m_lastGroundT = -100000;
	m_wasGround = true;
	m_wasClimb = false;        // on a ladder/rope last frame
	m_lastClimbT = -100000;
	m_confirmMs = 50;          // MV_CONFIRM_MS or MV_CONFIRM_LADDER_MS for this airtime
	m_jumped = false;          // this airtime started with a jump
	m_done = false;            // already assisted (or the engine grabbed) this airtime
	m_seenT = -1;              // when the current ledge was first seen (for MV_CONFIRM_MS)
	m_seen = null;             // that first sighting (kept even if a later check fails: we're falling past it)
	m_why = "";                // why FindLedge last said no (debug)
	m_dirX = 1.0;              // last real movement direction (kept when the wall stops us)
	m_dirY = 0.0;
	m_stepT = -1;              // assist in progress: start time (-1 = none)
	m_from = null;             // where the assist started
	m_dest = null;
	m_settleUntil = -1;        // hold the player on the ledge spot until this time

	constructor()
	{
		m_hit = vector();
		m_hitObj = object();
		m_vel = vector();
		m_climbObj = object();
	}

	function Log(s)
	{
		if (MV_DEBUG)
			print("[ThiefMovement] " + Engine.SimTime() + " " + s);
	}

	function Player()
	{
		if ("ND" in getroottable() && "g_PlayerCore" in ::ND)
		{
			local p = ::ND.g_PlayerCore.GetPlayer();
			if (p)
				return p;
		}
		return Object.Named("Player");
	}

	// First hit along from -> to: distance (hit point in m_hit), or null.
	function Ray(from, to)
	{
		m_hit = vector(to.x, to.y, to.z);
		if (Engine.ObjRaycast(from, to, m_hit, m_hitObj, 0, 1, m_player, 0) == 0)
			return null;
		local dx = m_hit.x - from.x, dy = m_hit.y - from.y, dz = m_hit.z - from.z;
		return sqrt(dx * dx + dy * dy + dz * dz);
	}

	// On a ladder or rope? (Physics.GetClimbingObject returns the climbed object; probe-tested.)
	function Climbing()
	{
		if (!m_climbApi)
			return false;
		try
		{
			local r = Physics.GetClimbingObject(m_player, m_climbObj);
			local id = 0;
			try { id = r.tointeger(); } catch (e) { try { id = m_climbObj.tointeger(); } catch (e2) { id = 0; } }
			return id != 0;
		}
		catch (e)
		{
			m_climbApi = false;
			print("[ThiefMovement] Physics.GetClimbingObject not available: " + e);
			return false;
		}
	}

	// Is there a ledge we can put the player on, along (dx, dy)? Returns a table with the destination
	// centre, or null.
	function FindLedge(pos, feetZ, dx, dy)
	{
		// Wall ahead at chest height or at the waist (low ledges only meet the legs); take the nearer.
		local wall = null;
		foreach (oz in [0.5, -1.2])
		{
			local from = vector(pos.x, pos.y, pos.z + oz);
			local w = Ray(from, vector(from.x + dx * MV_WALL_REACH, from.y + dy * MV_WALL_REACH, from.z));
			if (w != null && (wall == null || w < wall))
				wall = w;
		}
		if (wall == null)
		{
			m_why = "no wall within " + MV_WALL_REACH + " ft";
			return null;
		}
		// Ledge top: look down just past the wall face, from above the highest ledge we take.
		local ax = pos.x + dx * (wall + 0.5), ay = pos.y + dy * (wall + 0.5);
		local start = feetZ + MV_LEDGE_MAX + 0.6;
		local d = Ray(vector(ax, ay, start), vector(ax, ay, feetZ));
		if (d == null || d < 0.05)
		{
			m_why = d == null ? "no ledge top found" : "wall goes higher than " + MV_LEDGE_MAX + " ft above the feet";
			return null;
		}
		local topZ = start - d;
		local h = topZ - feetZ;
		if (h < MV_LEDGE_MIN || h > MV_LEDGE_MAX)
		{
			m_why = format("ledge %.2f ft above the feet (allowed %.1f-%.1f)", h, MV_LEDGE_MIN, MV_LEDGE_MAX);
			return null;
		}
		// Where the player will stand: a bit further in, on the ledge's surface.
		local ox = pos.x + dx * (wall + MV_ONTO), oy = pos.y + dy * (wall + MV_ONTO);
		local floorThere = Ray(vector(ox, oy, topZ + 0.5), vector(ox, oy, topZ - 0.5));
		if (floorThere == null)
		{
			m_why = "nothing to stand on " + MV_ONTO + " ft past the wall face (too narrow)";
			return null;
		}
		local standZ = topZ + 0.5 - floorThere;
		local room = Ray(vector(ox, oy, standZ + 0.1), vector(ox, oy, standZ + 6.5));
		if (room != null && room < MV_ROOM_CROUCH)
		{
			m_why = format("headroom %.2f ft (< %.1f)", room, MV_ROOM_CROUCH);
			return null;
		}
		local dest = vector(ox, oy, standZ + MV_FEET + 0.05);
		// The path: straight up from here to that height, then across onto the ledge, both clear.
		if (!PathClear(pos, dest))
			return null;
		return { dest = dest, h = h, wall = wall, room = room };
	}

	// Straight up from pos to the destination's height, then across to it: both clear?
	function PathClear(pos, dest)
	{
		local up = vector(pos.x, pos.y, dest.z);
		if (Ray(pos, up) != null)
		{
			m_why = "something above blocks the lift";
			return false;
		}
		if (Ray(up, dest) != null)
		{
			m_why = "something blocks the way onto the ledge";
			return false;
		}
		return true;
	}

	function OnFrameUpdate(deltaTime = 0.0)
	{
		m_player = Player();
		if (!m_player)
			return;
		local t = Engine.SimTime();

		// Assist in progress: a small move every frame, up (ease-out) then onto the ledge (smoothstep).
		if (m_stepT >= 0)
		{
			local e = t - m_stepT;
			local at;
			if (e < MV_LIFT_MS)
			{
				local u = e.tofloat() / MV_LIFT_MS;
				local k = 1.0 - (1.0 - u) * (1.0 - u);
				at = vector(m_from.x, m_from.y, m_from.z + (m_dest.z - m_from.z) * k);
			}
			else if (e < MV_LIFT_MS + MV_ONTO_MS)
			{
				local u = (e - MV_LIFT_MS).tofloat() / MV_ONTO_MS;
				local k = u * u * (3.0 - 2.0 * u);
				at = vector(m_from.x + (m_dest.x - m_from.x) * k, m_from.y + (m_dest.y - m_from.y) * k, m_dest.z);
			}
			else
			{
				at = m_dest;
				m_stepT = -1;
				m_settleUntil = t + MV_SETTLE_MS;
				Log("assist: on the ledge after " + e + " ms, holding still " + MV_SETTLE_MS + " ms");
			}
			Object.Teleport(m_player, at, Object.Facing(m_player));
			Physics.SetVelocity(m_player, vector(0, 0, 0));
			return;
		}

		// Settle: no sideways movement for a moment, so pushing forward doesn't carry you on.
		if (m_settleUntil >= 0)
		{
			if (t >= m_settleUntil)
			{
				m_settleUntil = -1;
				Log("assist: done, control back");
			}
			else
			{
				local p = Object.Position(m_player);
				local ddx = p.x - m_dest.x, ddy = p.y - m_dest.y;
				if (ddx * ddx + ddy * ddy > 0.0004)
					Object.Teleport(m_player, vector(m_dest.x, m_dest.y, p.z), Object.Facing(m_player));
				Physics.GetVelocity(m_player, m_vel);
				Physics.SetVelocity(m_player, vector(0, 0, m_vel.z < 0.0 ? m_vel.z : 0.0));
				return;
			}
		}

		local pos = Object.Position(m_player);
		Physics.GetVelocity(m_player, m_vel);
		local vz = m_vel.z;
		local hs = sqrt(m_vel.x * m_vel.x + m_vel.y * m_vel.y);
		local floor = Ray(pos, vector(pos.x, pos.y, pos.z - 8.0));
		local ground = floor != null && floor < MV_GROUND;
		if (hs > 2.0)
		{
			m_dirX = m_vel.x / hs;
			m_dirY = m_vel.y / hs;
		}

		if (ground)
		{
			m_lastGroundT = t;
			m_wasGround = true;
			m_wasClimb = false;
			m_jumped = false;
			m_done = false;
			m_seenT = -1;
			m_seen = null;
			return;
		}
		// On a ladder or rope: no assist while climbing; a jump off it counts like a jump off the ground.
		if (Climbing())
		{
			m_lastClimbT = t;
			m_wasClimb = true;
			m_wasGround = false;
			m_jumped = false;
			m_done = false;
			m_seenT = -1;
			m_seen = null;
			return;
		}
		if (m_wasGround || m_wasClimb)
		{
			local fromClimb = m_wasClimb;
			m_wasGround = false;
			m_wasClimb = false;
			local since = t - (fromClimb ? m_lastClimbT : m_lastGroundT);
			m_jumped = vz >= MV_JUMP_VZ && since <= MV_GROUND_GRACE;
			m_confirmMs = fromClimb ? MV_CONFIRM_LADDER_MS : MV_CONFIRM_MS;
			if (hs <= 2.0)
			{
				// Standing jump: no movement direction yet, use where the player faces.
				try
				{
					local hd = Camera.GetFacing().z * PI / 180.0;
					m_dirX = cos(hd);
					m_dirY = sin(hd);
				}
				catch (e) {}
			}
			if (m_jumped)
				Log(format("jump%s (vz %.2f, hs %.2f): watching for a ledge", fromClimb ? " off a ladder/rope" : "", vz, hs));
		}
		if (!m_jumped || m_done)
			return;
		if (fabs(vz) < 0.01 && hs < 0.01)
		{
			m_done = true;             // the engine grabbed the ledge itself: leave it alone
			Log("engine grabbed the ledge itself");
			return;
		}
		local feetZ = pos.z - MV_FEET;
		local found = FindLedge(pos, feetZ, m_dirX, m_dirY);
		if (m_seen == null)
		{
			if (found == null)
				return;
			m_seen = found;
			m_seenT = t;
			Log(format("ledge %.2f ft above the feet, wall %.2f, room %s, vz %.2f: waiting %d ms for the engine",
				found.h, found.wall, found.room == null ? "6+" : format("%.2f", found.room), vz, m_confirmMs));
			return;
		}
		if (t - m_seenT < m_confirmMs)
			return;
		if (found == null)
		{
			// We've fallen past the first check's limits; the first sighting's spot is still good if
			// the path to it is clear from here.
			local why = m_why;
			if (!PathClear(pos, m_seen.dest))
			{
				m_done = true;
				Log("no assist: ledge lost (" + why + ") and " + m_why);
				return;
			}
			Log("ledge check now says: " + why + "; using the first sighting");
			found = m_seen;
		}

		// Assist: from here, smoothly straight up to standing height over the ledge, then onto it
		// (the frames that follow do the moving; the path was checked clear).
		m_done = true;
		m_dest = found.dest;
		m_from = vector(pos.x, pos.y, pos.z);
		Physics.SetVelocity(m_player, vector(0, 0, 0));
		m_stepT = t;
		Log(format("assist: lifting %.2f ft (ledge %.2f above the feet, vz was %.2f)", m_dest.z - pos.z, found.h, vz));
	}
}

class ThiefMovementOverlay extends IDarkOverlayHandler
{
	function DrawHUD()
	{
		::g_ThiefMovement.OnFrameUpdate();
	}
}

g_ThiefMovement <- ThiefMovement();
g_ThiefMovementOverlay <- null;

function ThiefMovementRegister()
{
	if ("ND" in getroottable() && "g_PlayerCore" in ::ND)
	{
		if (!("thiefmovement_core" in ::ND) || ::ND.thiefmovement_core != ::ND.g_PlayerCore)
		{
			::ND.thiefmovement_core <- ::ND.g_PlayerCore;
			::ND.g_PlayerCore.AddHandler(::g_ThiefMovement);
			print("[ThiefMovement] running through the player core");
		}
	}
	else if (::g_ThiefMovementOverlay == null)
	{
		::g_ThiefMovementOverlay = ThiefMovementOverlay();
		DarkOverlay.AddHandler(::g_ThiefMovementOverlay);
		print("[ThiefMovement] running through its own overlay handler");
	}
}

// On the player (added to "Avatar" by dbmods/movement.dml).
class ThiefMovementPlayer extends SqRootScript
{
	function OnBeginScript()
	{
		ThiefMovementRegister();
	}
}
