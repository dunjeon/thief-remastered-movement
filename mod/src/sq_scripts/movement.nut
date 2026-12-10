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
// Ladder/rope catch: while falling, a ladder or rope within reach (rays around the player) gets the
// player eased against it, facing it, so the engine's grab (called every airborne frame by the
// optional winmm.dll; otherwise the engine's own first-touch grab) catches it.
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
const MV_CATCH_REACH = 2.5;    // ft from the centre: a ladder/rope this close while falling gets caught (touching ~1.2-1.3)
const MV_CATCH_STAND = 1.3;    // ft from the centre to the ladder face / rope after the ease (just short of touching)
const MV_CATCH_STAND_ROPE = 1.6; // ft from the rope line: just outside touching (the engine grabs at ~1.2), so the push is a NEW touch
const MV_CATCH_ROPE_VZ = -2.0; // ft/s: a rope catch slows the fall to this (DLL v0.5 log: rope grabs only
                               // happened from slow falls, -2..-4; at -10..-23 the player passed through the rope)
const MV_CATCH_PUSH = 4.0;     // ft/s sideways into the ladder/rope after the ease, so the physics registers a real touch
const MV_CATCH_FALL_VZ = -2.0; // only while falling faster than this
const MV_CATCH_JUMPOFF_MS = 500; // no catch this long after jumping off a ladder/rope
const MV_CATCH_DROP_MS = 300;  // ... or after letting go of one (a short drop still lands; a long fall catches again)
const MV_CATCH_MS = 120;       // the ease against the ladder/rope
const MV_SCAN_PER_FRAME = 200; // object ids looked at per frame (finds ladders/ropes; rays don't hit ladders)
const MV_SCAN_MAX_ID = 12000;  // highest object id scanned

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
	m_climbable = null;        // object id -> "ladder"/"rope"/false (cache)
	m_noCatchUntil = -100000;  // no ladder/rope catch before this time
	m_catchT = -1;             // catch ease in progress: start time
	m_catchFrom = null;
	m_catchTo = null;
	m_catchFace = null;
	m_catchDir = null;
	m_climbId = 0;             // what Climbing() last found the player on
	m_lastClimbId = 0;         // the ladder/rope of the last climb
	m_climbStartT = -1;        // debug: when the current climb started (rope position logging)
	m_climbLogged = 0;         // debug: rope position lines written for this climb
	m_catchId = 0;             // what we're catching
	m_catchKind = "";
	m_catchObjAt = null;       // its position when the catch started (debug: do ropes move?)         // horizontal unit vector from the player into the ladder/rope
	m_catchTries = 0;          // catches tried this airtime
	m_skipCatchId = -1;        // the ladder/rope just left: never re-caught until ground or another climb
	m_scanLogT = -1;           // debug: last "catch scan" line
	m_climbList = null;        // known ladders/ropes: id -> { kind, size (ladder box) or len (rope) }
	m_lastCount = -1;          // debug: ladders/ropes known at the last "pass done" line
	m_archIds = null;          // archetype name -> id (cache)
	m_scanId = 1;              // next object id to look at (the scan runs a few hundred ids per frame)

	constructor()
	{
		m_hit = vector();
		m_hitObj = object();
		m_vel = vector();
		m_climbObj = object();
		m_climbable = {};
		m_climbList = {};
		m_archIds = {};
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
			m_climbId = id;
			return id != 0;
		}
		catch (e)
		{
			m_climbApi = false;
			print("[ThiefMovement] Physics.GetClimbingObject not available: " + e);
			return false;
		}
	}

	function HitId()
	{
		try { return m_hitObj.tointeger(); } catch (e) {}
		try { return m_hitObj.id; } catch (e2) {}
		return 0;
	}

	// "ladder" (box with climbable sides), "rope", or false. Debug log says what each test returned.
	function ClimbKind(id)
	{
		if (id <= 0)
			return false;
		if (id in m_climbable)
			return m_climbable[id];
		local kind = false, notes = "";
		// Archetypes: stock ladders inherit "climbable"; ropes/vines carry PhysRope on the archetype.
		foreach (arch in ["PlacedRope", "RopeArrowRope", "climbable"])
		{
			try
			{
				if (!(arch in m_archIds))
					m_archIds[arch] <- Object.Named(arch);
				local a = m_archIds[arch];
				local r = a != 0 && Object.InheritsFrom(id, a);
				notes += format(" inherits %s=%s", arch, r ? "yes" : "no");
				if (r && !kind)
					kind = arch == "climbable" ? "ladder" : "rope";
			}
			catch (e) { notes += " inherits " + arch + " error: " + e.tostring(); }
		}
		try
		{
			local r = Property.Possessed(id, "PhysRope");
			notes += " PhysRope=" + (r ? "yes" : "no");
			if (r)
				kind = "rope";             // ropes inherit "climbable" too: PhysRope decides
		}
		catch (e) { notes += " PhysRope error: " + e.tostring(); }
		try
		{
			local sides = Property.Get(id, "PhysAttr", "Climbable Sides");
			notes += " sides=" + (sides == null ? "null" : sides.tostring());
			if (!kind && sides != null && sides.tointeger() != 0)
				kind = "ladder";
		}
		catch (e) { notes += " sides error: " + e.tostring(); }
		m_climbable[id] <- kind;
		local nm = "";
		try { nm = Object.GetName(id) + ""; } catch (e) {}
		try { nm += " / " + Object.GetName(Object.Archetype(id)); } catch (e) {}
		if (kind)
			Log(format("object %d (%s): %s |%s", id, nm, kind, notes));
		return kind;
	}

	// Background scan: a few hundred object ids per frame, forever (new rope arrows get found too).
	function ScanStep()
	{
		for (local n = 0; n < MV_SCAN_PER_FRAME; ++n)
		{
			local id = m_scanId;
			m_scanId = m_scanId >= MV_SCAN_MAX_ID ? 1 : m_scanId + 1;
			if (m_scanId == 1 && m_climbList.len() != m_lastCount)
			{
				m_lastCount = m_climbList.len();
				Log(format("scan: pass done, %d ladders/ropes known", m_lastCount));
			}
			local exists = false;
			try { exists = Object.Exists(id); } catch (e) {}
			if (!exists)
			{
				if (id in m_climbList)
					delete m_climbList[id];
				if (id in m_climbable)
					delete m_climbable[id];
				continue;
			}
			if (id in m_climbList)
				continue;
			local kind = ClimbKind(id);
			if (!kind)
				continue;
			local info = { kind = kind, size = null, len = null };
			if (kind == "ladder")
			{
				try
				{
					local v = Property.Get(id, "PhysDims", "Size");
					info.size = vector(v.x.tofloat(), v.y.tofloat(), v.z.tofloat());
				}
				catch (e) { info.size = null; }
				if (info.size == null || info.size.x <= 0.0 || info.size.y <= 0.0 || info.size.z <= 0.0)
				{
					Log(format("scan: ladder %d has no usable PhysDims Size, using 0.5 x 1.5 x 12", id));
					info.size = vector(0.5, 1.5, 12.0);
				}
			}
			else
			{
				try { info.len = Property.Get(id, "PhysRope", "Desired Length").tofloat(); } catch (e) { info.len = null; }
				if (info.len == null || info.len <= 0.0)
				{
					Log(format("scan: rope %d has no usable PhysRope Desired Length, using 20", id));
					info.len = 20.0;
				}
			}
			m_climbList[id] <- info;
			Log(format("scan: %s %d, %s", kind, id, kind == "ladder"
				? format("box %.2f x %.2f x %.2f", info.size.x, info.size.y, info.size.z) : format("length %.1f", info.len)));
		}
	}

	// While falling: nearest ladder/rope within reach, measured from the player's centre to its
	// surface (ladder box) or line (rope). Returns { d, dx, dy, id, kind } or null.
	function FindClimbable(pos, dbg = false)
	{
		local best = null, near = null;
		foreach (id, info in m_climbList)
		{
			local o = null, hd = 0.0;
			try { o = Object.Position(id); hd = Object.Facing(id).z * PI / 180.0; } catch (e) { o = null; }
			// Ropes are caught by the DLL (winmm.dll v0.6+): it attaches the player like the engine's own
			// grab. Pushing into a rope here was unreliable (the engine often doesn't register the touch).
			if (o == null || id == m_skipCatchId || info.kind == "rope")
				continue;
			local rx = pos.x - o.x, ry = pos.y - o.y, rz = pos.z - o.z;
			local cx, cy, d, tgt = null, fdx = 1.0, fdy = 0.0;
			if (info.kind == "ladder")
			{
				// Into the box's frame (ladders stand upright: heading only), clamp, back out.
				local c = cos(hd), sn = sin(hd);
				local lx = rx * c + ry * sn, ly = -rx * sn + ry * c;
				local hx = info.size.x / 2.0, hy = info.size.y / 2.0, hz = info.size.z / 2.0;
				if (dbg)
				{
					local hd2 = sqrt(rx * rx + ry * ry);
					if (near == null || hd2 < near.d)
						near = { d = hd2, s = format("ladder %d: %.2f ft away (centre), local x %.2f y %.2f (half %.2f %.2f), height %.2f vs half %.2f, heading %.0f",
							id, hd2, lx, ly, hx, hy, rz, hz, hd * 180.0 / PI) };
				}
				if (rz < -hz - 1.0 || rz > hz + 1.0)
					continue;
				local qx = lx < -hx ? -hx : (lx > hx ? hx : lx);
				local qy = ly < -hy ? -hy : (ly > hy ? hy : ly);
				cx = o.x + qx * c - qy * sn;
				cy = o.y + qx * sn + qy * c;
				// Where to put the player: in front of the thick face on the player's side (climbable on
				// stock ladders), away from the edges, facing the ladder.
				local sg = lx >= 0.0 ? 1.0 : -1.0;
				local my = hy - 0.3 > 0.0 ? hy - 0.3 : 0.0;
				local ty = ly < -my ? -my : (ly > my ? my : ly);
				local tlx = sg * (hx + MV_CATCH_STAND);
				tgt = vector(o.x + tlx * c - ty * sn, o.y + tlx * sn + ty * c, pos.z);
				fdx = -sg * c;
				fdy = -sg * sn;
			}
			else
			{
				if (dbg)
				{
					local hd2 = sqrt(rx * rx + ry * ry);
					if (near == null || hd2 < near.d)
						near = { d = hd2, s = format("rope %d: %.2f ft away, %.2f below its top (length %.1f)", id, hd2, -rz, info.len) };
				}
				if (rz > 1.0 || rz < -info.len - 1.0)
					continue;
				cx = o.x;
				cy = o.y;
				local rd = sqrt(rx * rx + ry * ry);
				if (rd > 0.4)
				{
					fdx = -rx / rd;
					fdy = -ry / rd;
				}
				else
				{
					// Almost on the rope's line: the direction to it means nothing; come at it from
					// where the player faces.
					local ph = 0.0;
					try { ph = Camera.GetFacing().z * PI / 180.0; } catch (e) {}
					fdx = cos(ph);
					fdy = sin(ph);
				}
				tgt = vector(o.x - fdx * MV_CATCH_STAND_ROPE, o.y - fdy * MV_CATCH_STAND_ROPE, pos.z);
			}
			local ex = cx - pos.x, ey = cy - pos.y;
			d = sqrt(ex * ex + ey * ey);
			if (d > MV_CATCH_REACH || d < 0.01 || (best != null && d >= best.d))
				continue;
			best = { d = d, id = id, kind = info.kind, tgt = tgt, fdx = fdx, fdy = fdy };
		}
		if (dbg)
			Log("catch scan: nearest " + (near == null ? "none" : near.s) + (best == null ? ", nothing in reach" : format(", in reach: %s %d at %.2f", best.kind, best.id, best.d)));
		return best;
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
		ScanStep();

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

		// Ladder/rope catch ease in progress: a few frames sliding against it, turned to face it.
		if (m_catchT >= 0)
		{
			if (Climbing())
			{
				Log(format("catch: climbing after %d ms", t - m_catchT));
				m_catchT = -1;
				return;
			}
			local e = t - m_catchT;
			if (e >= MV_CATCH_MS + 250)
			{
				m_catchT = -1;
				local moved = "";
				try
				{
					local ro = Object.Position(m_catchId);
					if (m_catchObjAt != null)
						moved = format(", %s moved %.2f ft during the catch", m_catchKind,
							sqrt((ro.x - m_catchObjAt.x) * (ro.x - m_catchObjAt.x) + (ro.y - m_catchObjAt.y) * (ro.y - m_catchObjAt.y)));
				}
				catch (e3) {}
				Log("catch: no grab after the ease and push (no contact with a climbable side?)" + moved);
				return;
			}
			if (e < MV_CATCH_MS)
			{
				local u = e.tofloat() / MV_CATCH_MS;
				local k = u * u * (3.0 - 2.0 * u);
				local p = Object.Position(m_player);
				Object.Teleport(m_player, vector(m_catchFrom.x + (m_catchTo.x - m_catchFrom.x) * k,
					m_catchFrom.y + (m_catchTo.y - m_catchFrom.y) * k, p.z), m_catchFace);
			}
			// Then move into it (keeping the fall speed) so the physics makes a real contact. A rope
			// is followed: push toward where its line is now.
			if (m_catchKind == "rope" && e >= MV_CATCH_MS)
			{
				try
				{
					local ro = Object.Position(m_catchId), pp = Object.Position(m_player);
					local qx = ro.x - pp.x, qy = ro.y - pp.y, qd = sqrt(qx * qx + qy * qy);
					if (qd > 0.3)
						m_catchDir = vector(qx / qd, qy / qd, 0);
				}
				catch (e2) {}
			}
			Physics.GetVelocity(m_player, m_vel);
			local cvz = m_vel.z;
			if (m_catchKind == "rope" && cvz < MV_CATCH_ROPE_VZ)
				cvz = MV_CATCH_ROPE_VZ;
			Physics.SetVelocity(m_player, vector(m_catchDir.x * MV_CATCH_PUSH, m_catchDir.y * MV_CATCH_PUSH, cvz));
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
			m_catchTries = 0;
			m_skipCatchId = -1;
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
			if (!m_wasClimb)
			{
				m_climbStartT = t;
				m_climbLogged = 0;
			}
			// Debug: where the player really is relative to a rope's object position (its anchor?),
			// at the grab and 0.3 s / 1 s later, so the rope catch can aim where ropes really hang.
			if (MV_DEBUG && m_climbLogged < 3 && t - m_climbStartT >= [0, 300, 1000][m_climbLogged])
			{
				++m_climbLogged;
				local kind = m_climbId in m_climbList ? m_climbList[m_climbId].kind : "unknown";
				try
				{
					local o = Object.Position(m_climbId);
					local dx = pos.x - o.x, dy = pos.y - o.y;
					Log(format("on %s %d (+%d ms): player is %.2f ft sideways from its position (dx %.2f dy %.2f), %.2f ft below it; vz %.2f",
						kind, m_climbId, t - m_climbStartT, sqrt(dx * dx + dy * dy), dx, dy, o.z - pos.z, vz));
				}
				catch (e) {}
			}
			m_catchTries = 0;
			m_skipCatchId = -1;
			m_lastClimbId = m_climbId;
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
			if (fromClimb)                   // jumped off or let go: not caught by that one again until the ground
				m_skipCatchId = m_lastClimbId;   // m_climbId is already 0 here
			if (fromClimb)
				m_noCatchUntil = t + (m_jumped ? MV_CATCH_JUMPOFF_MS : MV_CATCH_DROP_MS);
		}
		// Falling next to a ladder or rope: ease against it (not during a ledge assist / sighting).
		if (vz < MV_CATCH_FALL_VZ && t >= m_noCatchUntil && m_seen == null && m_catchTries < 4)
		{
			local dbg = MV_DEBUG && (m_scanLogT < 0 || t - m_scanLogT > 250);
			if (dbg)
			{
				m_scanLogT = t;
				Log(format("catch scan: falling vz %.2f", vz));
			}
			local c = FindClimbable(pos, dbg);
			if (c != null)
			{
				++m_catchTries;
				m_catchFrom = vector(pos.x, pos.y, pos.z);
				m_catchTo = c.tgt;
				m_catchId = c.id;
				m_catchKind = c.kind;
				try { m_catchObjAt = Object.Position(c.id); } catch (e) { m_catchObjAt = null; }
				m_catchDir = vector(c.fdx, c.fdy, 0);
				local f = Object.Facing(m_player);
				m_catchFace = vector(f.x, f.y, atan2(c.fdy, c.fdx) * 180.0 / PI);
				m_catchT = t;
				local mx = c.tgt.x - pos.x, my = c.tgt.y - pos.y;
				Log(format("catch: %s %d at %.2f ft while falling (vz %.2f), easing %.2f ft in front of it, then pushing in",
					c.kind, c.id, c.d, vz, sqrt(mx * mx + my * my)));
				return;
			}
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
