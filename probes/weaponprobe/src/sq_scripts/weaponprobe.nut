// Weapon Probe (debug) for Thief: The Dark Project Remastered
//
// Research R4 of the Movement mod (docs/DESIGN.md): where does the engine keep the hit shape of the
// player's sword and blackjack? The gamesys gives those weapons no physics, so this logs, to
// darkscript.log:
//  - the weapon in hand (DarkUI.InvWeapon) and its physics state, whenever that changes
//  - objects that appear while you play (the engine may create an arm or hit object on draw/swing),
//    with their physics state, position relative to the camera, and when they go away
//  - every script message the weapon and the player get (rate-limited per message name)
// Nothing in the game is changed.

const WP_SCAN_MS = 100;     // how often to look for new objects
const WP_OBJ_MAX = 4096;    // highest concrete object id (obj_max)
const WP_MSG_MS = 300;      // the same message name is logged at most this often per object
const WP_RADIUS = 0.0;      // 0 = off. Test 2 (0.3, set inside PhysMadePhysical) CRASHED the game: see docs/DESIGN.md R4

function WPLog(s)
{
	print("[WeaponProbe] " + Engine.SimTime() + " " + s);
}

function WPVec(v)
{
	try { return format("(%.2f,%.2f,%.2f)", v.x, v.y, v.z); }
	catch (e) { return "" + v; }
}

function WPName(o)
{
	local n = "?";
	local a = "?";
	try { n = Object.GetName(o); } catch (e) {}
	try { a = Object.GetName(Object.Archetype(o)); } catch (e) {}
	return n + "/" + a;
}

function WPProp(o, p, f)
{
	try
	{
		if (!Property.Possessed(o, p))
			return "-";
		local v = Property.Get(o, p, f);
		if (v == null)
			return "null";
		if (typeof v == "float" || typeof v == "integer" || typeof v == "string" || typeof v == "bool")
			return "" + v;
		return WPVec(v);
	}
	catch (e) { return "ERR"; }
}

function WPPhys(o)
{
	local has = "?", sph = "?", obb = "?";
	try { has = Physics.HasPhysics(o); } catch (e) {}
	try { sph = Physics.IsSphere(o); } catch (e) {}
	try { obb = Physics.IsOBB(o); } catch (e) {}
	return "phys=" + has + " sphere=" + sph + " obb=" + obb
		+ " PhysType=" + WPProp(o, "PhysType", "Type") + "/" + WPProp(o, "PhysType", "# Submodels")
		+ " Radius=" + WPProp(o, "PhysDims", "Radius 1") + "," + WPProp(o, "PhysDims", "Radius 2")
		+ " Offset1=" + WPProp(o, "PhysDims", "Offset 1")
		+ " Size=" + WPProp(o, "PhysDims", "Size");
}

// Position relative to the camera, in feet.
function WPWhere(o)
{
	try
	{
		local p = Object.Position(o);
		local c = Camera.GetPosition();
		local dx = p.x - c.x, dy = p.y - c.y, dz = p.z - c.z;
		return format("rel=(%.2f,%.2f,%.2f) dist=%.2f", dx, dy, dz, sqrt(dx * dx + dy * dy + dz * dz));
	}
	catch (e) { return "rel=?"; }
}

class WeaponProbe
{
	m_name = "WeaponProbe";
	m_weapon = -1;
	m_weaponSig = "";
	m_known = null;      // object ids that existed at the first scan (or were already reported)
	m_new = null;        // id -> last logged signature, for objects that appeared later
	m_lastScan = 0;

	constructor()
	{
		m_known = {};
		m_new = {};
	}

	function OnFrameUpdate(deltaTime = 0.0)
	{
		local w = 0;
		try { w = DarkUI.InvWeapon(); } catch (e) { w = -2; }
		local sig = (w > 0) ? WPPhys(w) : "";
		if (w != m_weapon || sig != m_weaponSig)
		{
			if (w > 0)
				WPLog("weapon in hand: " + w + " " + WPName(w) + " " + sig + " " + WPWhere(w));
			else
				WPLog("no weapon in hand (" + w + ")");
			m_weapon = w;
			m_weaponSig = sig;
		}

		local t = Engine.SimTime();
		if (t - m_lastScan < WP_SCAN_MS)
			return;
		m_lastScan = t;
		Scan();
	}

	function Scan()
	{
		local first = (m_known.len() == 0);
		if (!first)
		{
			// Lots of unknown objects at once = a different level or a loaded save: start over quietly.
			local unknown = 0;
			for (local o = 1; o <= WP_OBJ_MAX && unknown <= 200; ++o)
				if (Object.Exists(o) && !(o in m_known) && !(o in m_new))
					++unknown;
			if (unknown > 200)
			{
				WPLog("many new objects (level change or save load): rebuilding the object list");
				m_known = {};
				m_new = {};
				first = true;
			}
		}
		for (local o = 1; o <= WP_OBJ_MAX; ++o)
		{
			if (!Object.Exists(o))
			{
				if (o in m_new)
				{
					WPLog("object gone: " + o);
					delete m_new[o];
				}
				continue;
			}
			if (o in m_known)
				continue;
			if (first)
			{
				m_known[o] <- true;
				continue;
			}
			local sig = WPPhys(o);
			if (!(o in m_new) || m_new[o] != sig)
			{
				WPLog((o in m_new ? "object changed: " : "new object: ") + o + " " + WPName(o) + " "
					+ sig + " " + WPWhere(o));
				m_new[o] <- sig;
			}
		}
		if (first)
			WPLog("first scan: " + m_known.len() + " objects existed");
	}

	// Called on a new level / save load so the object list is rebuilt.
	function Reset()
	{
		m_known = {};
		m_new = {};
		m_weapon = -1;
		m_weaponSig = "";
	}

	function DrawHUD()
	{
		OnFrameUpdate();
	}
}

class WeaponProbeOverlay extends IDarkOverlayHandler
{
	function DrawHUD()
	{
		::g_WeaponProbe.OnFrameUpdate();
	}
}

g_WeaponProbe <- WeaponProbe();
g_WeaponProbeOverlay <- null;
g_WPMsgLast <- {};

function WeaponProbeConfig(name)
{
	try { return name + "=" + (Engine.ConfigIsDefined(name) ? "defined" : "undefined"); }
	catch (e) { return name + "=?"; }
}

function WeaponProbeRegister()
{
	::g_WeaponProbe.Reset();
	if ("ND" in getroottable() && "g_PlayerCore" in ::ND)
	{
		if (!("weaponprobe_core" in ::ND) || ::ND.weaponprobe_core != ::ND.g_PlayerCore)
		{
			::ND.weaponprobe_core <- ::ND.g_PlayerCore;
			::ND.g_PlayerCore.AddHandler(::g_WeaponProbe);
			WPLog("running through the player core");
		}
	}
	else if (::g_WeaponProbeOverlay == null)
	{
		::g_WeaponProbeOverlay = WeaponProbeOverlay();
		DarkOverlay.AddHandler(::g_WeaponProbeOverlay);
		WPLog("running through its own overlay handler");
	}
	WPLog(WeaponProbeConfig("no_swing_assist") + " " + WeaponProbeConfig("new_mantle") + " "
		+ WeaponProbeConfig("climb_touch"));
}

// Logs every message an object gets, at most once per WP_MSG_MS per message name.
class WeaponProbeMessages extends SqRootScript
{
	function LogMessage(who)
	{
		local name = "?";
		try { name = message().message; } catch (e) {}
		local key = self + ":" + name;
		local t = Engine.SimTime();
		if (key in ::g_WPMsgLast && t - ::g_WPMsgLast[key] < WP_MSG_MS && t >= ::g_WPMsgLast[key])
			return;
		::g_WPMsgLast[key] <- t;
		WPLog(who + " " + self + " " + WPName(self) + " got " + name);
	}
}

// On the player ("Avatar", see dbmods/weaponprobe.dml).
class WeaponProbePlayer extends WeaponProbeMessages
{
	function OnBeginScript()
	{
		WeaponProbeRegister();
		LogMessage("player");
	}

	function OnMessage()
	{
		LogMessage("player");
	}
}

// Is this weapon carried by the player (not an AI's sword)?
function WPPlayerOwns(obj)
{
	local player = 0;
	if ("ND" in getroottable() && "g_PlayerCore" in ::ND)
		try { player = ::ND.g_PlayerCore.GetPlayer(); } catch (e) {}
	if (!player)
		player = Object.Named("Player");
	try { return player && Link.AnyExist("Contains", player, obj); }
	catch (e) { return false; }
}

// On every weapon ("Weapon" archetype: sword, blackjack).
class WeaponProbeWeapon extends WeaponProbeMessages
{
	// Test 2: the engine just gave the weapon its hit spheres; make the player's bigger.
	function OnPhysMadePhysical()
	{
		local mine = WPPlayerOwns(self);
		WPLog("weapon " + self + " " + WPName(self) + " got PhysMadePhysical, player's=" + mine
			+ " before: " + WPPhys(self));
		if (!mine || WP_RADIUS <= 0.0)
			return;
		local o1 = null, o2 = null;
		try { o1 = Property.Get(self, "PhysDims", "Offset 1"); o2 = Property.Get(self, "PhysDims", "Offset 2"); } catch (e) {}
		try
		{
			Property.Set(self, "PhysDims", "Radius 1", WP_RADIUS);
			Property.Set(self, "PhysDims", "Radius 2", WP_RADIUS);
			if (o1 != null) Property.Set(self, "PhysDims", "Offset 1", o1);
			if (o2 != null) Property.Set(self, "PhysDims", "Offset 2", o2);
		}
		catch (e) { WPLog("setting the radius failed: " + e); }
		WPLog("weapon " + self + " after: " + WPPhys(self) + " Offset2=" + WPProp(self, "PhysDims", "Offset 2"));
	}

	function OnPhysMadeNonPhysical()
	{
		WPLog("weapon " + self + " " + WPName(self) + " got PhysMadeNonPhysical");
	}

	function OnBeginScript()
	{
		LogMessage("weapon");
	}

	function OnMessage()
	{
		LogMessage("weapon");
	}
}
