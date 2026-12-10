// Movement Probe (debug) for Thief: The Dark Project Remastered
//
// Research for Parts 2 and 3 of the Movement mod (docs/DESIGN.md):
//  R2 what an engine mantle looks like (height, speed, camera over time) and how high a ledge it takes
//  R3 whether scripts can tell the player is on a ladder or rope (Physics.GetClimbingObject)
//  R5 the vertical speed of a normal jump
//  R1 whether any script message shows a jump press (every player message is logged)
// Everything goes to darkscript.log as "[MoveProbe]" lines. Nothing in the game is changed.
//
// Units are feet. "feet" = the bottom of the player (centre minus the floor distance, ~3.0 ft).

const MP_SAMPLE_MS = 50;     // log interval while in the air / climbing / near a ledge
const MP_WALL_MS = 500;      // log interval while standing at a wall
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
	m_lastWall = 0;
	m_lastCam = 0.0;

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

	function Climbing()
	{
		if (m_climbApi == false)
			return "n/a";
		try
		{
			local r = Physics.GetClimbingObject(m_player, m_climbObj);
			if (m_climbApi == null)
			{
				m_climbApi = true;
				MPLog("Physics.GetClimbingObject works (returned " + r + ")");
			}
			local id = 0;
			try { id = m_climbObj.tointeger(); } catch (e) { try { id = ("" + m_climbObj).tointeger(); } catch (e2) { id = -1; } }
			return (r && id != 0) ? ("" + id + " " + Object.GetName(Object.Archetype(id))) : "no";
		}
		catch (e)
		{
			m_climbApi = false;
			MPLog("Physics.GetClimbingObject not available: " + e);
			return "n/a";
		}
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

		// Direction: where you're moving, or where you look when standing still.
		local dx, dy;
		if (hs > 0.5)
		{
			dx = vx / hs; dy = vy / hs;
		}
		else
		{
			dx = 1.0; dy = 0.0;
			try
			{
				local h = Camera.GetFacing().z * PI / 180.0;
				dx = cos(h); dy = sin(h);
			}
			catch (e) {}
		}
		// Wall ahead at chest height, then the ledge top just past the wall face.
		local chest = vector(pos.x, pos.y, pos.z + 0.5);
		local wall = Ray(chest, vector(chest.x + dx * MP_WALL_RAY, chest.y + dy * MP_WALL_RAY, chest.z));
		local ledgeH = null, room = null;
		if (wall != null)
		{
			local ax = pos.x + dx * (wall + 0.4), ay = pos.y + dy * (wall + 0.4);
			local top = feetZ + 8.0;
			local d = Ray(vector(ax, ay, top), vector(ax, ay, feetZ - 0.5));
			if (d != null)
			{
				ledgeH = (top - d) - feetZ;
				local up = Ray(vector(ax, ay, top - d + 0.1), vector(ax, ay, top - d + 6.0));
				room = (up == null) ? 6.0 : up;
			}
		}

		// Ground <-> air events.
		if (m_wasGround && !ground)
		{
			m_takeoffT = t; m_takeoffZ = feetZ; m_peakZ = feetZ; m_maxVz = vz;
			MPLog(format("TAKEOFF %s vz=%.2f hspeed=%.2f cam=%.2f wall=%s ledge=%s",
				vz > 1.0 ? "(jump?)" : "(walk-off?)", vz, hs, camOff, MPf(wall), MPf(ledgeH)));
		}
		if (!ground)
		{
			if (feetZ > m_peakZ) m_peakZ = feetZ;
			if (vz > m_maxVz) m_maxVz = vz;
		}
		if (!m_wasGround && ground)
			MPLog(format("LAND after %d ms: peak %.2f above takeoff, end %.2f, max vz %.2f, landing vz %.2f",
				(t - m_takeoffT).tointeger(), m_peakZ - m_takeoffZ, feetZ - m_takeoffZ, m_maxVz, vz));
		m_wasGround = ground;

		// Samples: in the air, climbing, or when the camera moves a lot (mantle) -> every 50 ms;
		// standing at a wall -> every 500 ms (shows ledge heights of what you face).
		local camMoving = fabs(camOff - m_lastCam) > 0.05;
		m_lastCam = camOff;
		local busy = !ground || climbing || fabs(vz) > 0.5 || camMoving;
		if ((busy && t - m_lastSample >= MP_SAMPLE_MS) || (!busy && wall != null && wall < 1.5 && t - m_lastWall >= MP_WALL_MS))
		{
			m_lastSample = t;
			m_lastWall = t;
			MPLog(format("%s %s feetZ=%.2f dz=%s vz=%.2f hs=%.2f cam=%.2f floor=%s wall=%s ledge=%s room=%s climb=%s",
				busy ? "S" : "W", ground ? "ground" : "air", feetZ, ground ? "-" : MPf(feetZ - m_takeoffZ), vz, hs, camOff,
				MPf(floor), MPf(wall), MPf(ledgeH), MPf(room), climb));
		}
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
