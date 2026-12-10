// Movement Probe (debug) for Thief: The Dark Project Remastered
//
// Research for Parts 2 and 3 of the Movement mod (docs/DESIGN.md):
//  R2 what an engine mantle looks like (height, speed, camera over time) and how high a ledge it takes
//  R3 whether scripts can tell the player is on a ladder or rope (Physics.GetClimbingObject)
//  R5 the vertical speed of a normal jump
//  R1 whether any script message shows a jump press (every player message is logged)
// v0.2: hunts for failed mantles. Every jump/fall ends with one line:
//   "MANTLE OK" (the engine grabbed a ledge), "*** MISS?" (a reachable ledge 1-8 ft above the
//   take-off floor was within 2 ft but no mantle happened), or "LAND" (nothing to mantle).
// Each carries: closest wall, ledge height, peak, headroom, approach angle, camera pitch, speed.
// Everything goes to darkscript.log as "[MoveProbe]" lines. Nothing in the game is changed.
//
// Units are feet. "feet" = the bottom of the player (centre minus the floor distance, ~3.0 ft).

const MP_SAMPLE_MS = 50;     // log interval while in the air / climbing / near a ledge
const MP_GROUND = 3.4;       // floor within this below the centre = on the ground (standing ~3.0)
const MP_FEET = 3.0;         // centre-to-feet when no floor is found
const MP_WALL_RAY = 3.0;     // how far ahead to look for a wall
const MP_MSG_MS = 300;       // same message name logged at most this often

function MPLog(s)
{
	print("[MoveProbe] " + Engine.SimTime() + " " + s);
}

function MPf(v)
{
	if (v == null)
		return "-";
	return format("%.2f", v);
}

class MoveProbe
{
	m_name = "MoveProbe";
	m_player = 0;
	m_hit = null;
	m_hitObj = null;
	m_vel = null;
	m_climbObj = null;
	m_climbApi = null;     // null = not tried yet, true/false = Physics.GetClimbingObject works
	m_wasGround = true;
	m_wasClimb = false;
	m_takeoffT = 0;
	m_takeoffZ = 0.0;
	m_peakZ = 0.0;
	m_maxVz = 0.0;
	m_lastSample = 0;
	m_air = null;          // per jump/fall: what was seen in the air
	m_lastHs = 0.0;

	constructor()
	{
		m_hit = vector();
		m_hitObj = object();
		m_vel = vector();
		m_climbObj = object();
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

	// First hit along from->to: distance, or null.
	function Ray(from, to)
	{
		m_hit = vector(to.x, to.y, to.z);
		local r = Engine.ObjRaycast(from, to, m_hit, m_hitObj, 0, 1, m_player, 0);
		if (r == 0)
			return null;
		local dx = m_hit.x - from.x, dy = m_hit.y - from.y, dz = m_hit.z - from.z;
		return sqrt(dx * dx + dy * dy + dz * dz);
	}

	// Physics.GetClimbingObject: v0.1 showed it exists; the climbed object comes back as the return value.
	function Climbing()
	{
		if (m_climbApi == false)
			return "n/a";
		try
		{
			local r = Physics.GetClimbingObject(m_player, m_climbObj);
			m_climbApi = true;
			local id = 0;
			try { id = r.tointeger(); } catch (e) { try { id = m_climbObj.tointeger(); } catch (e2) { id = 0; } }
			if (id != 0)
				return "" + id + " " + Object.GetName(Object.Archetype(id));
			if (r != null && ("" + r).find("null") == null)
				return "raw:" + r;
			return "no";
		}
		catch (e)
		{
			m_climbApi = false;
			MPLog("Physics.GetClimbingObject not available: " + e);
			return "n/a";
		}
	}

	function Pitch()
	{
		try { return Camera.GetFacing().y; } catch (e) { return 0.0; }
	}

	// Look along horizontal (dx, dy) from chest height: wall distance, ledge top above the feet,
	// headroom on the ledge, and how far off straight-on the approach is (degrees, from two side rays).
	function Probe(pos, feetZ, dx, dy)
	{
		local chest = vector(pos.x, pos.y, pos.z + 0.5);
		local wall = Ray(chest, vector(chest.x + dx * MP_WALL_RAY, chest.y + dy * MP_WALL_RAY, chest.z));
		if (wall == null)
			return null;
		local res = { wall = wall, ledge = null, room = null, angle = null };
		local ax = pos.x + dx * (wall + 0.4), ay = pos.y + dy * (wall + 0.4);
		local top = feetZ + 9.0;
		local d = Ray(vector(ax, ay, top), vector(ax, ay, feetZ - 0.5));
		if (d != null && d > 0.05)
		{
			res.ledge = (top - d) - feetZ;
			local up = Ray(vector(ax, ay, top - d + 0.1), vector(ax, ay, top - d + 6.0));
			res.room = (up == null) ? 6.0 : up;
		}
		// Side rays 0.4 ft left and right: the wall's direction gives the approach angle.
		local px = -dy * 0.4, py = dx * 0.4;
		local l = vector(chest.x + px, chest.y + py, chest.z), r = vector(chest.x - px, chest.y - py, chest.z);
		local dl = Ray(l, vector(l.x + dx * MP_WALL_RAY, l.y + dy * MP_WALL_RAY, l.z));
		local hl = vector(m_hit.x, m_hit.y, m_hit.z);
		local dr = Ray(r, vector(r.x + dx * MP_WALL_RAY, r.y + dy * MP_WALL_RAY, r.z));
		if (dl != null && dr != null)
		{
			local tx = m_hit.x - hl.x, ty = m_hit.y - hl.y;
			local tl = sqrt(tx * tx + ty * ty);
			if (tl > 0.01)
			{
				local c = fabs(dx * tx / tl + dy * ty / tl);
				if (c > 1.0) c = 1.0;
				res.angle = asin(c) * 180.0 / PI;   // 0 = straight at the wall, 90 = along it
			}
		}
		return res;
	}

	function OnFrameUpdate(deltaTime = 0.0)
	{
		m_player = Player();
		if (!m_player)
			return;
		local t = Engine.SimTime();
		local pos = Object.Position(m_player);
		Physics.GetVelocity(m_player, m_vel);
		local vx = m_vel.x, vy = m_vel.y, vz = m_vel.z;
		local hs = sqrt(vx * vx + vy * vy);
		local cam = Camera.GetPosition();
		local camOff = cam.z - pos.z;

		local floor = Ray(pos, vector(pos.x, pos.y, pos.z - 8.0));
		local ground = floor != null && floor < MP_GROUND;
		local feetZ = pos.z - (ground ? floor : MP_FEET);

		local climb = Climbing();
		local climbing = climb != "no" && climb != "n/a";
		if (climbing != m_wasClimb)
		{
			MPLog(climbing ? ("CLIMB START on " + climb) : "CLIMB END");
			m_wasClimb = climbing;
		}

		// Ground <-> air.
		if (m_wasGround && !ground)
		{
			m_takeoffT = t; m_takeoffZ = feetZ; m_peakZ = feetZ; m_maxVz = vz;
			m_air = { freeze = false, best = null, bestRel = null, bestPitch = 0.0, bestHs = 0.0, bestGap = null,
				bumps = 0, takeHs = hs, takeVz = vz, takeCam = camOff };
			MPLog(format("TAKEOFF %s vz=%.2f hs=%.2f cam=%.2f pitch=%.1f",
				vz > 1.0 ? "jump" : "walk-off", vz, hs, camOff, Pitch()));
		}

		if (!ground && m_air != null)
		{
			if (feetZ > m_peakZ) m_peakZ = feetZ;
			if (vz > m_maxVz) m_maxVz = vz;
			if (fabs(vz) < 0.01 && hs < 0.01 && !m_air.freeze)
			{
				m_air.freeze = true;
				MPLog(format("GRAB (engine mantle starts) dz=%.2f", feetZ - m_takeoffZ));
			}
			if (m_lastHs > 3.0 && hs < m_lastHs * 0.5 && !m_air.freeze)
				m_air.bumps++;
			// Look both where you move and where you face; keep the closest wall with a ledge.
			local probes = [];
			if (hs > 0.5)
				probes.append(Probe(pos, feetZ, vx / hs, vy / hs));
			try
			{
				local h = Camera.GetFacing().z * PI / 180.0;
				probes.append(Probe(pos, feetZ, cos(h), sin(h)));
			}
			catch (e) {}
			foreach (pr in probes)
			{
				if (pr == null || pr.ledge == null)
					continue;
				if (m_air.best == null || pr.wall < m_air.best.wall)
				{
					m_air.best = pr;
					m_air.bestRel = feetZ + pr.ledge - m_takeoffZ;   // ledge top above the take-off floor
					m_air.bestPitch = Pitch();
					m_air.bestHs = hs;
				}
			}
			if (m_air.best != null && t - m_lastSample >= MP_SAMPLE_MS)
			{
				m_lastSample = t;
				local b = probes.len() > 0 ? probes[probes.len() - 1] : null;
				MPLog(format("S dz=%.2f vz=%.2f hs=%.2f cam=%.2f pitch=%.1f wall=%s ledge=%s angle=%s",
					feetZ - m_takeoffZ, vz, hs, camOff, Pitch(),
					b ? MPf(b.wall) : "-", b ? MPf(b.ledge) : "-", b ? MPf(b.angle) : "-"));
			}
		}
		m_lastHs = hs;

		if (!m_wasGround && ground && m_air != null)
		{
			local a = m_air;
			local summary = format("after %d ms: peak %.2f, end %.2f, take-off vz %.2f hs %.2f",
				(t - m_takeoffT).tointeger(), m_peakZ - m_takeoffZ, feetZ - m_takeoffZ, a.takeVz, a.takeHs);
			local near = "";
			if (a.best != null)
				near = format(" | closest wall %.2f, ledge %.2f above take-off floor (peak was %.2f), room %s, angle %s, pitch %.1f, hs there %.2f, bumps %d",
					a.best.wall, a.bestRel, m_peakZ - m_takeoffZ, MPf(a.best.room), MPf(a.best.angle), a.bestPitch, a.bestHs, a.bumps);
			if (a.freeze)
				MPLog("MANTLE OK " + summary + near);
			else if (a.best != null && a.best.wall <= 2.0 && a.bestRel >= 1.0 && a.bestRel <= 8.0 && (a.best.room == null || a.best.room >= 2.0) && !climbing)
				MPLog("*** MISS? " + summary + near);
			else
				MPLog("LAND " + summary + near);
			m_air = null;
		}
		m_wasGround = ground;
	}
}

class MoveProbeOverlay extends IDarkOverlayHandler
{
	function DrawHUD()
	{
		::g_MoveProbe.OnFrameUpdate();
	}
}

g_MoveProbe <- MoveProbe();
g_MoveProbeOverlay <- null;
g_MPMsgLast <- {};

function MoveProbeConfig(name)
{
	try { return name + "=" + (Engine.ConfigIsDefined(name) ? "defined" : "undefined"); }
	catch (e) { return name + "=?"; }
}

function MoveProbeRegister()
{
	if ("ND" in getroottable() && "g_PlayerCore" in ::ND)
	{
		if (!("moveprobe_core" in ::ND) || ::ND.moveprobe_core != ::ND.g_PlayerCore)
		{
			::ND.moveprobe_core <- ::ND.g_PlayerCore;
			::ND.g_PlayerCore.AddHandler(::g_MoveProbe);
			MPLog("running through the player core");
		}
	}
	else if (::g_MoveProbeOverlay == null)
	{
		::g_MoveProbeOverlay = MoveProbeOverlay();
		DarkOverlay.AddHandler(::g_MoveProbeOverlay);
		MPLog("running through its own overlay handler");
	}
	MPLog(MoveProbeConfig("new_mantle") + " " + MoveProbeConfig("new_mantle_fwd") + " "
		+ MoveProbeConfig("jump_speed_boost") + " " + MoveProbeConfig("climb_touch"));
}

// On the player ("Avatar", see dbmods/moveprobe.dml). Logs every message (R1: is there a jump message?).
class MoveProbePlayer extends SqRootScript
{
	function LogMessage()
	{
		local name = "?";
		try { name = message().message; } catch (e) {}
		local t = Engine.SimTime();
		if (name in ::g_MPMsgLast && t >= ::g_MPMsgLast[name] && t - ::g_MPMsgLast[name] < MP_MSG_MS)
			return;
		::g_MPMsgLast[name] <- t;
		MPLog("player got " + name);
	}

	function OnBeginScript()
	{
		MoveProbeRegister();
		LogMessage();
	}

	function OnMessage()
	{
		LogMessage();
	}
}
