// Thief Movement for Thief: The Dark Project Remastered — script part
//
// Sticky jump (Part 2, "forgiving mantle"): the engine only mantles while the jump key is HELD, so a
// tapped jump at a ledge often doesn't mantle. Scripts can't see the jump key, but they can see a
// jump happen: the player leaves the ground at the jump speed (~12.4 ft/s up). From that moment this
// script holds jump for the player (console command), so the engine's own mantle check stays on for
// the whole jump. It lets go just before landing, when the mantle is done, or after a time limit.
// The engine does the mantle itself, with its own rules and animation.
//
// Design and measurements: docs/DESIGN.md in the thief-movement repo.

const MV_DEBUG = 1;

const MV_JUMP_VZ = 9.0;        // leaving the ground faster than this upward = a jump (jumps measured 10.1-12.9)
const MV_GROUND = 3.4;         // floor within this below the player's centre = on the ground (standing ~3.0)
const MV_FEET = 3.0;           // centre-to-feet distance
const MV_GROUND_GRACE = 150;   // ms: the jump must start within this of being on the ground
const MV_LAND_GAP = 0.6;       // falling: let go when the feet are this close to the floor (+ speed lead)...
const MV_LAND_LEAD = 0.06;     // ...plus this many seconds of fall speed, so jump is up before touch-down
const MV_AFTER_GRAB = 1500;    // ms: let go this long after the engine grabbed a ledge at the latest
const MV_MAX_HOLD = 3000;      // ms: never hold longer than this

// Test build: the jump command form isn't known yet, so jumps alternate between two forms and the
// log says which one each jump used. 0 = "+jump"/"-jump", 1 = "jump 1"/"jump 0".
const MV_ALTERNATE = 1;

// Test build: 4 s after loading (standing still on the ground), press jump once with each command
// form, 2.5 s apart, and log whether the player hopped. Tells us if script jump commands work at all.
const MV_SELFTEST = 1;
const MV_FORMS = 3;            // 0 "+jump"/"-jump", 1 Command("jump", "1"/"0"), 2 "jump 1"/"jump 0" as one string

class ThiefMovement
{
	m_name = "ThiefMovement";
	m_player = 0;
	m_hit = null;
	m_hitObj = null;
	m_vel = null;
	m_lastGroundT = -100000;
	m_hold = false;
	m_holdT = 0;
	m_usedThisJump = false;
	m_grabbed = false;
	m_grabT = 0;
	m_releaseT = -100000;
	m_form = 2;                // (MV_FORMS - 1) advanced before each jump, so the first jump uses form 0
	m_holdForm = 0;
	m_testForm = 0;            // self-test: next form to try (MV_FORMS = done)
	m_testPhase = 0;           // 0 waiting, 1 pressed, 2 watching
	m_testNext = null;         // time of the next press
	m_testT = 0;
	m_testHop = false;

	constructor()
	{
		m_hit = vector();
		m_hitObj = object();
		m_vel = vector();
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

	// Distance from the player's centre down to the floor, or null.
	function FloorBelow(pos)
	{
		local to = vector(pos.x, pos.y, pos.z - 12.0);
		m_hit = vector(to.x, to.y, to.z);
		if (Engine.ObjRaycast(pos, to, m_hit, m_hitObj, 0, 1, m_player, 0) == 0)
			return null;
		return pos.z - m_hit.z;
	}

	function JumpKeyForm(form, down)
	{
		try
		{
			if (form == 0)
				Debug.Command(down ? "+jump" : "-jump");
			else if (form == 1)
				Debug.Command("jump", down ? "1" : "0");
			else
				Debug.Command(down ? "jump 1" : "jump 0");
		}
		catch (e)
		{
			print("[ThiefMovement] jump command failed (form " + form + "): " + e);
		}
	}

	function JumpKey(down)
	{
		JumpKeyForm(m_holdForm, down);
	}

	// Returns true while the self-test owns the jump key (sticky jump stays off meanwhile).
	function SelfTest(t, ground, vz, hs)
	{
		if (m_testNext == null)
			m_testNext = t + 4000;
		if (m_testPhase == 0)
		{
			if (t < m_testNext || !ground || hs > 0.3)
				return false;
			m_testPhase = 1;
			m_testT = t;
			m_testHop = false;
			print("[ThiefMovement] " + t + " self-test: pressing jump with form " + m_testForm);
			JumpKeyForm(m_testForm, true);
			return true;
		}
		if (vz > 4.0)
			m_testHop = true;
		if (m_testPhase == 1 && t - m_testT >= 200)
		{
			JumpKeyForm(m_testForm, false);
			m_testPhase = 2;
		}
		else if (m_testPhase == 2 && t - m_testT >= 900)
		{
			print("[ThiefMovement] " + t + " self-test: form " + m_testForm + " -> "
				+ (m_testHop ? "HOPPED (this form works)" : "no hop (this form does nothing)"));
			m_testForm++;
			m_testPhase = 0;
			m_testNext = t + 2500;
			m_usedThisJump = true;   // don't treat a test hop as a real jump
		}
		return true;
	}

	function Press(t, vz, hs)
	{
		if (MV_ALTERNATE)
			m_form = (m_form + 1) % MV_FORMS;
		else
			m_form = 0;
		m_holdForm = m_form;
		m_hold = true;
		m_holdT = t;
		m_grabbed = false;
		m_usedThisJump = true;
		JumpKey(true);
		Log(format("jump seen (vz %.2f, hs %.2f): holding jump with form %d (%s)%s", vz, hs, m_holdForm,
			m_holdForm == 0 ? "+jump/-jump" : (m_holdForm == 1 ? "jump, 1/0" : "\"jump 1\"/\"jump 0\""),
			(t - m_releaseT < 400) ? " -- NOTE: only " + (t - m_releaseT) + " ms after the last release (bounce?)" : ""));
	}

	function Release(why)
	{
		if (!m_hold)
			return;
		JumpKey(false);
		m_hold = false;
		m_releaseT = Engine.SimTime();
		Log("let go of jump (" + why + ") after " + (m_releaseT - m_holdT) + " ms, form " + m_holdForm
			+ (m_grabbed ? ", engine MANTLED" : ", no mantle"));
	}

	function OnFrameUpdate(deltaTime = 0.0)
	{
		m_player = Player();
		if (!m_player)
			return;
		local t = Engine.SimTime();
		local pos = Object.Position(m_player);
		Physics.GetVelocity(m_player, m_vel);
		local vz = m_vel.z;
		local hs = sqrt(m_vel.x * m_vel.x + m_vel.y * m_vel.y);
		local floor = FloorBelow(pos);
		local ground = floor != null && floor < MV_GROUND;
		if (ground)
		{
			m_lastGroundT = t;
			if (!m_hold)
				m_usedThisJump = false;
		}

		if (MV_SELFTEST && m_testForm < MV_FORMS && !m_hold)
		{
			if (SelfTest(t, ground, vz, hs))
			{
				m_usedThisJump = true;
				return;
			}
		}

		if (!m_hold)
		{
			if (!ground && !m_usedThisJump && vz >= MV_JUMP_VZ && t - m_lastGroundT <= MV_GROUND_GRACE)
				Press(t, vz, hs);
			return;
		}

		// Holding.
		if (!ground && !m_grabbed && fabs(vz) < 0.01 && hs < 0.01)
		{
			m_grabbed = true;
			m_grabT = t;
			Log("engine grabbed a ledge");
		}
		if (ground)
			Release(m_grabbed ? "mantle done, on the ledge" : "landed");
		else if (!m_grabbed && vz < 0.0 && floor != null && floor - MV_FEET < MV_LAND_GAP + (-vz) * MV_LAND_LEAD)
			Release("about to land");
		else if (m_grabbed && t - m_grabT > MV_AFTER_GRAB)
			Release("time limit after grab");
		else if (t - m_holdT > MV_MAX_HOLD)
			Release("time limit");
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

	// Never leave jump held when the level or game ends.
	function OnEndScript()
	{
		::g_ThiefMovement.Release("scripts ending");
	}
}
