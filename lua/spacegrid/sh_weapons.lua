-- SpaceGrid: the kit's own guns. A gun is a part (its fixed foot, drawn with the hull) and a device on it
-- (spacegrid_weapon and its kinds, lua/entities): the head turns round the part's axis out of the hull,
-- the barrels rise on a pivot in the head. A ship's pilot and gunners fire them through StarCore like any ship weapon
-- (Wire inputs Fire, Active, Vector, Entity: crosshair, radar target, auto-defence); Wire alone works too. Shots are
-- bolts the server flies tick by tick (no entity each): they pass the own ship and its
-- shield, stop on other shields (Ascension Gates' shields) and hurt what they hit; the clients draw them (effects
-- spacegrid_bolt, _hit).

SpaceGrid.Weapons = SpaceGrid.Weapons or {}
local W = SpaceGrid.Weapons

-- the server's settings for the weapons (admins; the SpaceGrid settings page, sh_settings.lua)
local CVF = bit.bor(FCVAR_ARCHIVE, FCVAR_REPLICATED, FCVAR_NOTIFY)
W.CV = {
	on = CreateConVar("spacegrid_weapons", "1", CVF, "SpaceGrid weapons can fire (0 = every one holds fire)", 0, 1),
	damage = CreateConVar("spacegrid_weapons_damage", "1", CVF, "SpaceGrid weapons: their damage times this (1 = as made)", 0, 10),
	pd = CreateConVar("spacegrid_pointdefence", "1", CVF, "SpaceGrid point defence shoots down missiles, drones and rockets by itself", 0, 1),
	missiles = CreateConVar("spacegrid_missiles_max", "24", CVF, "SpaceGrid missiles one player may have in the air at once (0 = no limit)", 0, 200),
	mines = CreateConVar("spacegrid_mines_max", "12", CVF, "SpaceGrid mines one player may have floating in space at once (0 = no limit; a new one takes the oldest's place)", 0, 200),
	harpoon = CreateConVar("spacegrid_harpoon_ships", "1", CVF, "SpaceGrid harpoon may grab and tow other players' ships", 0, 1),
	boarding = CreateConVar("spacegrid_boarding_ships", "1", CVF, "SpaceGrid boarding tube may claw onto other players' ships", 0, 1),
	breaches = CreateConVar("spacegrid_breaches", "1", CVF, "SpaceGrid: heavy hits tear holes in a ship's walls; the room behind loses its air until patched (hold E on the hole)", 0, 1),   -- (sv_breach.lua)
	balance = CreateConVar("spacegrid_weapons_balance", "1", CVF, "Without Ascension Gates: SpaceGrid weapons hit ship hulls in the series tiers (1) or with their own damage (0); with it, its setting agp_weapon_balance decides", 0, 1),
}

-- Against ship hulls (StarCore) the weapons rank in Ascension Gates' series tiers (agp_weapon_balance "Series power",
-- stargate/server/ship_weapons.lua): seconds one weapon alone takes to destroy its test ship (Gate hall + cockpit,
-- hull 227,220) - small turrets 6 min, turrets 4 min, heavy turrets 2.5 min, warship guns 80 s. A factor = that hull
-- / (seconds x the weapon's own damage a second). Light twin gun 100/s and Pulse S 140/s: 6 min; Pulse 196/s and Rail
-- cannon 219/s: 4 min; Pulse L 367/s, Rail battery 467/s, Missile rack about 200/s (a missile a second): 2.5 min;
-- Spinal lance 1 barrel 255/s: 80 s (8 barrels 417/s: about 50 s). Not the point defence (a scratch) nor the harpoon.
-- Phase torpedo (passes shields, slow: point defence can catch it) 400 a torpedo every 5 s = 80/s: 2.5 min. Mine layer:
-- a mine's blast 520 at its middle - at its trigger distance about half, so a hit there counts like a torpedo's; its
-- magazine (4, one more every 10 s) about 50/s at most: the 4 - 6 min tiers. The projectiles carry the factor too (their
-- launcher may be gone).
W.HullBalance = {
	spacegrid_gun_twin = 6.3, spacegrid_gun_pulse_s = 4.5,
	spacegrid_gun_pulse = 4.8, spacegrid_gun_rail = 4.3,
	spacegrid_gun_pulse_l = 4.1, spacegrid_gun_railbat = 3.25, spacegrid_missile_rack = 7.6,
	spacegrid_lance = 11.1,
	spacegrid_phasetube = 18.9, spacegrid_phase_torpedo = 18.9, spacegrid_minelayer = 16, spacegrid_mine = 16,
}
-- the hull factor without Ascension Gates (StarCore asks it when StarGate.HullFactor is missing): its own switch
function W.HullFactor(dmg)
	if not W.CV.balance:GetBool() then return 1 end
	local inf = dmg:GetInflictor()
	return IsValid(inf) and W.HullBalance[inf:GetClass()] or 1
end
function W.On() return W.CV.on:GetBool() end
function W.Dmg(x) return x * math.max(0, W.CV.damage:GetFloat()) end

-- who a ship or thing belongs to: a SpaceGrid hull's builder, a StarCore part's core, else prop protection's owner
function W.OwnerOf(e)
	if not IsValid(e) then return nil end
	for _ = 1, 16 do
		local p = e:GetParent()
		if not IsValid(p) then break end
		e = p
	end
	if e.SpaceGridKeel and IsValid(e.SGHull) then e = e.SGHull end
	if IsValid(e.SGOwner) then return e.SGOwner end
	local core = StarCore and StarCore.PartCore and StarCore.PartCore[e]
	if IsValid(core) then e = core end
	local o = e.CPPIGetOwner and e:CPPIGetOwner()
	if IsValid(o) then return o end
	return nil
end

-- may a device of player `own` take hold of ship `e`? Only a setting that is off (cv) and a ship of another player say no.
function W.MayTouchShip(cv, own, e)
	if cv:GetBool() then return true end
	local o = W.OwnerOf(e)
	return not (IsValid(o) and o:IsPlayer() and IsValid(own) and own:IsPlayer() and o ~= own)
end

-- the kinds, by entity class. pivot: where the barrels rise (part space); muzzles: the barrels' mouths round the pivot,
-- barrels at rest along +y. Turn speeds in degrees a second. interval: seconds between shots (the barrels take turns).
-- speed: units a second. damage: a hit's damage (StarCore's hull takes it as it is; Ascension Gates' balance may scale
-- it, see RegisterBalance). shield: a hit's strength on an Ascension Gates shield (1..20). energy: what a shot costs.
W.Kinds = {
	spacegrid_gun_pulse = {
		part = "o_turret", head = "models/spacegrid/w_turret_head.mdl", gun = "models/spacegrid/w_turret_gun.mdl",
		pivot = Vector(21, 16, 0), muzzles = { Vector(0, 42, -7), Vector(0, 42, 7) },
		yawSpeed = 120, pitchSpeed = 90, pitchMin = -4, pitchMax = 82,
		interval = 0.28, speed = 7000, life = 3, damage = 55, shield = 4, energy = 40,
		size = 9, len = 70, color = Color(80, 200, 255), recoil = 2.5, dmgType = DMG_ENERGYBEAM,
		bounds = { Vector(-2, -60, -60), Vector(80, 60, 60) },
	},
	spacegrid_gun_twin = {
		part = "o_gun2", head = "models/spacegrid/w_gun2_head.mdl", gun = "models/spacegrid/w_gun2_gun.mdl",
		pivot = Vector(15, 6, 0), muzzles = { Vector(0, 56, -5), Vector(0, 56, 5) },
		yawSpeed = 200, pitchSpeed = 160, pitchMin = -4, pitchMax = 85,
		interval = 0.09, speed = 9500, life = 1.4, damage = 9, shield = 1, energy = 6,
		size = 4, len = 46, color = Color(255, 180, 80), recoil = 1.2, dmgType = DMG_BULLET,
		bounds = { Vector(-2, -64, -64), Vector(70, 64, 64) },
	},
	spacegrid_gun_rail = {
		part = "o_cannon", head = "models/spacegrid/w_cannon_head.mdl", gun = "models/spacegrid/w_cannon_gun.mdl",
		pivot = Vector(22, 20, 0), muzzles = { Vector(0, 132, 0) },
		yawSpeed = 45, pitchSpeed = 35, pitchMin = -3, pitchMax = 75,
		interval = 3.2, speed = 40000, life = 0.6, damage = 700, shield = 6, energy = 500,
		size = 7, len = 900, color = Color(190, 225, 255), recoil = 10, dmgType = DMG_BULLET, rail = true,
		bounds = { Vector(-2, -160, -160), Vector(170, 160, 160) },
	},
	-- the new weapons (numbers from a build script). box: the head's room for the Wire tool and the Use key (the part's
	-- own collision box); without it the three guns above keep 34 x 48 x 48. Pulse S: one barrel, quick to turn, light
	-- bolts (about 70 % of the Pulse turret's fire)
	spacegrid_gun_pulse_s = {
		part = "o_turret_s", head = "models/spacegrid/w_turret_s_head.mdl", gun = "models/spacegrid/w_turret_s_gun.mdl",
		pivot = Vector(15, 10, 0), muzzles = { Vector(0, 36, 0) },
		yawSpeed = 180, pitchSpeed = 140, pitchMin = -4, pitchMax = 82,
		interval = 0.2, speed = 7500, life = 2.8, damage = 28, shield = 2, energy = 20,
		size = 6, len = 50, color = Color(110, 215, 255), recoil = 1.5, dmgType = DMG_ENERGYBEAM,
		bounds = { Vector(-2, -50, -50), Vector(56, 50, 50) }, box = { Vector(0, -17, -17), Vector(22, 17, 17) },
	},
	-- Pulse L: three barrels firing in turn, slow to turn, heavy bolts (about twice the Pulse turret's fire)
	spacegrid_gun_pulse_l = {
		part = "o_turret_l", head = "models/spacegrid/w_turret_l_head.mdl", gun = "models/spacegrid/w_turret_l_gun.mdl",
		pivot = Vector(34, 28, 0), muzzles = { Vector(0, 74, -15), Vector(0, 74, 0), Vector(0, 74, 15) },
		yawSpeed = 60, pitchSpeed = 45, pitchMin = -4, pitchMax = 80,
		interval = 0.3, speed = 6500, life = 3.2, damage = 110, shield = 7, energy = 90,
		size = 13, len = 100, color = Color(60, 165, 255), recoil = 4, dmgType = DMG_ENERGYBEAM,
		bounds = { Vector(-2, -108, -108), Vector(114, 108, 108) }, box = { Vector(0, -46, -46), Vector(52, 46, 46) },
	},
	-- Rail battery: three rail barrels at one pivot (guns: a model each), fired one after another; each charges on its
	-- own (charge: seconds) and shows it on its light on the head (light, lights: head space); interval = the least gap
	-- between two barrels' shots. Each slug a bit weaker than the Rail cannon's, three of them much more.
	spacegrid_gun_railbat = {
		part = "o_railbat", head = "models/spacegrid/w_railbat_head.mdl", gun = "models/spacegrid/w_railbat_gun1.mdl",
		guns = { "models/spacegrid/w_railbat_gun1.mdl", "models/spacegrid/w_railbat_gun2.mdl", "models/spacegrid/w_railbat_gun3.mdl" },
		light = "models/spacegrid/w_railbat_light.mdl", lights = { Vector(0, 0, -20), Vector(0, 0, 0), Vector(0, 0, 20) },
		pivot = Vector(30, 22, 0), muzzles = { Vector(0, 150, -20), Vector(0, 150, 0), Vector(0, 150, 20) },
		yawSpeed = 35, pitchSpeed = 28, pitchMin = -3, pitchMax = 70,
		interval = 0.35, charge = 3.6, speed = 40000, life = 0.6, damage = 560, shield = 5, energy = 420,
		size = 7, len = 900, color = Color(200, 220, 255), recoil = 18, recoilTime = 0.6, dmgType = DMG_BULLET, rail = true,
		bounds = { Vector(-2, -185, -185), Vector(190, 185, 185) }, box = { Vector(0, -57, -50), Vector(47, 50, 50) },
	},
	-- Point defence: no ship's gun (no Fire input: StarCore leaves it alone). It finds what flies at its own ship by
	-- itself (W.PickThreat), turns fast, spins its barrels (spin) and fires short bursts of tracers (burst shots, then
	-- burstPause) that kill what they meet (W.KillThreat); anything else they hit takes `damage` (a scratch). The
	-- sensor eye (eye, at eyePos in gun space) looks at the target.
	spacegrid_gun_pd = {
		part = "o_pd", head = "models/spacegrid/w_pd_head.mdl", gun = "models/spacegrid/w_pd_gun.mdl",
		spin = "models/spacegrid/w_pd_spin.mdl", eye = "models/spacegrid/w_pd_eye.mdl", eyePos = Vector(19.5, -3, 0),
		pivot = Vector(26, 0, 0), muzzles = { Vector(0, 40, 0) },
		yawSpeed = 540, pitchSpeed = 450, pitchMin = -8, pitchMax = 90,
		interval = 0.05, burst = 6, burstPause = 0.22, spinUp = 0.15, spread = 0.006,
		speed = 14000, life = 0.3, damage = 2, killDamage = 60, shield = 1, energy = 4,
		size = 2.5, len = 70, color = Color(255, 200, 110), recoil = 0, dmgType = DMG_BULLET,
		pd = true, effect = "spacegrid_pd_tracer", range = 4000, margin = 250, hitRadius = 36,
		bounds = { Vector(-2, -48, -48), Vector(70, 48, 48) }, box = { Vector(0, -16, -16), Vector(53, 16, 16) },
	},
}
W.ByPart = {}
for class, k in pairs(W.Kinds) do
	k.class = class
	W.ByPart[k.part] = class
end
W.Index, W.ClassOf = {}, {}
do
	local list = {}
	for class in pairs(W.Kinds) do list[#list + 1] = class end
	table.sort(list)
	for i, class in ipairs(list) do W.Index[class], W.ClassOf[i] = i, class end
end

-- How the game turns an angle round an axis, found once instead of trusted (a sign the wrong way round makes a gun
-- aim away from its target): YS for the head round the part's x axis, PS for the barrels round the head's z axis.
local YS, PS
local function signs()
	if YS then return end
	local a = Angle(0, 0, 0)
	a:RotateAroundAxis(a:Forward(), 90)
	YS = (-a:Right()).z > 0 and 1 or -1        -- (+y turned by +90: up, or down)
	local b = Angle(0, 0, 0)
	b:RotateAroundAxis(b:Up(), 90)
	PS = (-b:Right()).x > 0 and 1 or -1        -- (+y turned by +90: forward, or back)
end

-- the head's and the barrels' angles for a device at `base` (its world angles), turned yaw and raised pitch (degrees)
function W.Angles(base, yaw, pitch)
	signs()
	local head = Angle(base.p, base.y, base.r)
	head:RotateAroundAxis(head:Forward(), yaw * YS)
	local gun = Angle(head.p, head.y, head.r)
	gun:RotateAroundAxis(gun:Up(), pitch * PS)
	return head, gun
end

-- the barrels' pivot in the world, the way they point, and the mouth of barrel i
function W.Barrel(k, pos, base, yaw, pitch, i)
	local head, gun = W.Angles(base, yaw, pitch)
	local pv = LocalToWorld(k.pivot, angle_zero, pos, head)
	local dir = -gun:Right()
	local mouth = LocalToWorld(k.muzzles[i or 1], angle_zero, pv, gun)
	return pv, dir, mouth, head, gun
end

-- the turn and rise that point the barrels at a world point (from the pivot, the head's turn found first)
function W.AimAngles(k, pos, base, target)
	signs()
	local f, l, u = base:Forward(), -base:Right(), base:Up()
	local d = target - pos
	local yaw = math.deg(math.atan2(d:Dot(u), d:Dot(l)))
	local head = Angle(base.p, base.y, base.r)
	head:RotateAroundAxis(head:Forward(), yaw * YS)
	local pv = LocalToWorld(k.pivot, angle_zero, pos, head)
	local e = target - pv
	local flat = math.sqrt(e:Dot(l) ^ 2 + e:Dot(u) ^ 2)
	local pitch = math.deg(math.atan2(e:Dot(f), flat))
	return yaw, pitch
end

-- one step of a turn toward a goal, at most `rate` degrees (the short way round)
function W.Approach(cur, goal, rate)
	local d = math.NormalizeAngle(goal - cur)
	if math.abs(d) <= rate then return goal end
	return math.NormalizeAngle(cur + (d > 0 and rate or -rate))
end

-- ---- the server: bolts in flight
if SERVER then
	W.Bolts = W.Bolts or {}
	local BUBBLE = { shield = true, ship_shield = true, shield_core_buble = true }

	-- the ship a thing belongs to: the hull at the top of its parents, or its StarCore core
	local function shipOf(e)
		if not IsValid(e) then return nil end
		local core = StarCore and StarCore.PartCore and StarCore.PartCore[e]
		if IsValid(core) then return core end
		local top, n = e, 0
		while IsValid(top:GetParent()) and n < 8 do top, n = top:GetParent(), n + 1 end
		return top
	end
	W.ShipOf = shipOf

	-- a shield bubble made by this ship's own generator: shots go out through it
	local function ownShield(b, e)
		if not BUBBLE[e:GetClass()] then return false end
		local gen = e.Parent
		if not IsValid(gen) then gen = e:GetParent() end
		if not IsValid(gen) then gen = e:GetOwner() end
		return IsValid(gen) and shipOf(gen) == b.ship
	end

	-- ---- what the point defence shoots down: flying things that a shot can meet. How each dies: "damage" = a
	-- DamageInfo (it has health and dies by itself), "drone" = AGP's drone goes out (StartRemoving), "remove" = gone.
	-- A thing with SGShootDown(self, weapon, pos) is asked instead (the missile rack's missile may say how it dies).
	W.ThreatClasses = {
		spacegrid_missile = "damage",
		spacegrid_phase_torpedo = "damage", spacegrid_mine = "damage",            -- (the phase torpedo, the mine layer's mines)
		drone = "drone", mini_drone = "drone",                                    -- AGP's drones (launchers, chair)
		["302missile"] = "remove",                                                -- AGP's F-302 / Daedalus missile
		rpg_missile = "remove", apc_missile = "remove", crossbow_bolt = "remove",   -- HL2
		npc_grenade_frag = "remove", grenade_ar2 = "remove", prop_combine_ball = "remove",
		hunter_flechette = "remove", grenade_helicopter = "remove",
	}
	local THREAT = W.ThreatClasses

	-- x is of the own ship: the ship (its core), its hull, or one of their parts
	local function ownRef(x, own, hull)
		if not IsValid(x) then return false end
		if x == own or x == hull then return true end
		local s = shipOf(x)
		return s == own or s == hull
	end
	-- a flying thing of the own ship (its missile, its drone, a grenade of its crew): never shot at, shots pass it.
	-- The missile rack's missiles say their ship (SGShip) or launcher (SGLauncher); AGP's drones their launcher (Parent).
	local function ownThreat(e, own, hull)
		return ownRef(e.SGShip, own, hull) or ownRef(e.SGLauncher, own, hull) or ownRef(e.Launcher, own, hull)
			or ownRef(e.Parent, own, hull) or ownRef(e:GetOwner(), own, hull)
	end
	W.OwnThreat = ownThreat

	-- every threat in the map, kept by the OnEntityCreated hook (no search of the map per point defence)
	W.Threats = {}
	for class in pairs(THREAT) do
		for _, e in ipairs(ents.FindByClass(class)) do W.Threats[#W.Threats + 1] = e end
	end
	hook.Add("OnEntityCreated", "SpaceGrid.PDThreats", function(e)
		if IsValid(e) and THREAT[e:GetClass()] then W.Threats[#W.Threats + 1] = e end
	end)

	-- the living threats (once a tick: the gone ones out, in place; the speed of each measured for those whose
	-- GetVelocity says nothing)
	local listTick = -1
	function W.ThreatList()
		local now = CurTime()
		local list = W.Threats
		if now == listTick then return list end
		listTick = now
		local n = 0
		for i = 1, #list do
			local e = list[i]
			if IsValid(e) and not e.SGPDDead then
				n = n + 1
				list[n] = e
				local p = e:GetPos()
				if e.SGPDT and now > e.SGPDT then e.SGPDVel = (p - e.SGPDPos) / (now - e.SGPDT) end
				e.SGPDPos, e.SGPDT = p, now
			end
		end
		for i = #list, n + 1, -1 do list[i] = nil end
		return list
	end

	-- (the measured one when it is clearly faster: things moved by SetPos - many addons' shots - report next to no
	-- velocity; a test bolt moved so said 5 at 3500 and was never taken for a threat)
	function W.ThreatVel(e)
		local v = e:GetVelocity()
		local m = e.SGPDVel
		if m and m:LengthSqr() > v:LengthSqr() * 4 + 100 then return m end
		return v
	end

	-- the threat a point defence `pd` (kind k) should shoot now: of those within k.range that fly at its ship (their
	-- path passes within the ship's radius + k.margin, relative to the ship), and that its barrels can reach, the one
	-- that gets there first. `cur`: its present target, kept unless another arrives clearly sooner.
	function W.PickThreat(pd, k, cur)
		local list = W.ThreatList()
		if #list == 0 then return nil end
		local hull = pd:GetParent()
		if not IsValid(hull) then return nil end
		local own = shipOf(pd)
		local c = hull:LocalToWorld(hull:OBBCenter())
		local rad = hull:BoundingRadius() + k.margin
		local sv = hull:GetVelocity()
		local pos, base = pd:GetPos(), pd:GetAngles()
		local r2 = k.range * k.range
		-- when e would arrive (relative to the ship, at its nearest), or nil: not at us, too far, out of the barrels' reach
		local function arrives(e)
			local p = e:WorldSpaceCenter()
			if p:DistToSqr(pos) >= r2 or ownThreat(e, own, hull) then return nil end
			local rv = W.ThreatVel(e) - sv
			local d = p - c
			local closing, v2 = -d:Dot(rv), rv:LengthSqr()
			if closing <= 0 or v2 < 2500 then return nil end
			local t = closing / v2
			if (d + rv * t):Length() >= rad then return nil end
			local _, pitch = W.AimAngles(k, pos, base, p)
			if pitch < k.pitchMin or pitch > k.pitchMax then return nil end
			return t
		end
		local best, bestT, curT
		for i = 1, #list do
			local e = list[i]
			local t = arrives(e)
			if t then
				if e == cur then curT = t end
				if not bestT or t < bestT then best, bestT = e, t end
			end
		end
		if curT and bestT and bestT > curT * 0.8 then return cur end
		return best
	end

	-- a shot of weapon w (kind k) meets threat e at pos: it dies (true) or is hurt
	function W.KillThreat(w, k, e, pos, dir, att)
		if not IsValid(e) or e.SGPDDead then return false end
		local how = THREAT[e:GetClass()]
		local killed
		if e.SGShootDown then
			killed = e:SGShootDown(w, pos) ~= false
		elseif how == "damage" then
			local d = DamageInfo()
			d:SetDamage(k.killDamage or k.damage)
			d:SetDamageType(DMG_BULLET)
			d:SetAttacker(IsValid(att) and att or w)
			d:SetInflictor(w)
			d:SetDamagePosition(pos)
			d:SetDamageForce(dir * 2000)
			e:TakeDamageInfo(d)
			killed = not IsValid(e) or e:IsMarkedForDeletion() or (e:GetMaxHealth() > 0 and e:Health() <= 0)
		elseif how == "drone" and e.StartRemoving then
			e:StartRemoving(true)
			killed = true
		else
			SafeRemoveEntity(e)
			killed = true
		end
		local fx = EffectData()
		fx:SetOrigin(pos)
		fx:SetNormal(-dir)
		fx:SetScale(killed and 1 or 0)
		util.Effect("spacegrid_pd_kill", fx, true, true)
		local snd = SpaceGrid.Sounds and SpaceGrid.Sounds.weapons and SpaceGrid.Sounds.weapons[k.class]
		if snd and snd.hit then SpaceGrid.Play(pos, snd.hit, 75, 0.6) end
		if killed then
			if IsValid(e) then e.SGPDDead = true end
			if IsValid(w) then w.SGKills = (w.SGKills or 0) + 1 end
			hook.Run("SpaceGrid.ThreatKilled", w, e, pos)
		end
		return killed
	end

	-- a point defence's tracer passes its target this tick (from b.pos to `to`): near enough is a hit
	local function tracerMeets(b, to)
		local t = b.target
		if not IsValid(t) or t.SGPDDead then return false end
		local c = t:WorldSpaceCenter()
		local seg = to - b.pos
		local l2 = seg:LengthSqr()
		if l2 < 1 then return false end
		local p = b.pos + seg * math.Clamp((c - b.pos):Dot(seg) / l2, 0, 1)
		if p:DistToSqr(c) > b.k.hitRadius * b.k.hitRadius then return false end
		W.KillThreat(b.weapon, b.k, t, p, b.dir, b.owner)
		return true
	end

	local function trace(b, from, to)
		local filter = b.filter
		for _ = 1, 6 do
			local tr
			if StarGate and StarGate.Trace and StarGate.Trace.New then
				tr = StarGate.Trace:New(from, to - from, filter)
			else
				tr = util.TraceLine({ start = from, endpos = to, filter = filter, mask = MASK_SHOT })
			end
			if not tr or not tr.Hit then return nil end
			local e = tr.Entity
			if not IsValid(e) then return tr end
			-- the own ship and its own shield: on through them (and through the own ship's missiles and drones)
			if shipOf(e) == b.ship or e == b.hull or ownShield(b, e) or (THREAT[e:GetClass()] and ownThreat(e, b.ship, b.hull)) then
				filter[#filter + 1] = e
			else
				return tr
			end
		end
		return nil
	end

	local function hit(b, tr)
		local k, e, pos = b.k, tr.Entity, tr.HitPos
		local w = IsValid(b.weapon) and b.weapon or game.GetWorld()
		local att = IsValid(b.owner) and b.owner or w
		if tr.HitSky then return true end   -- (out of the map: gone)
		local stopped = true
		if k.pd and IsValid(e) and THREAT[e:GetClass()] then
			-- the point defence's tracer meets a threat (not its target): shot down as well
			W.KillThreat(b.weapon, k, e, pos, b.dir, b.owner)
			return true
		end
		if IsValid(e) and BUBBLE[e:GetClass()] and e.Hit then
			-- an Ascension Gates shield: it takes the hit (or lets it pass when it is down)
			stopped = e:Hit(w, pos, k.shield, -b.dir) ~= false
			if not stopped then return false end
		elseif IsValid(e) or tr.HitWorld then
			local d = DamageInfo()
			d:SetDamage(W.Dmg(k.damage))
			d:SetDamageType(k.dmgType or DMG_ENERGYBEAM)
			d:SetAttacker(att)
			d:SetInflictor(w)
			d:SetDamagePosition(pos)
			d:SetDamageForce(b.dir * k.damage * 40)
			d:SetReportedPosition(b.start)
			if IsValid(e) then e:TakeDamageInfo(d) end
		end
		local fx = EffectData()
		fx:SetOrigin(pos)
		fx:SetNormal(tr.HitNormal or -b.dir)
		fx:SetScale(W.Index[k.class] or 1)
		util.Effect("spacegrid_hit", fx, true, true)
		local snd = SpaceGrid.Sounds and SpaceGrid.Sounds.weapons and SpaceGrid.Sounds.weapons[k.class]
		if snd and snd.hit then SpaceGrid.Play(pos, snd.hit, k.rail and 95 or 75, k.rail and 1 or 0.6) end
		hook.Run("SpaceGrid.WeaponHit", b.weapon, e, pos, k)
		return true
	end

	-- a shot leaves barrel `i` of a gun (target: the point defence's threat it is meant for; its tracer is drawn only
	-- as far as that, the clients trace nothing)
	function W.Fire(weapon, k, mouth, dir, target)
		local hull = weapon:GetParent()
		local b = {
			weapon = weapon, k = k, pos = mouth, start = mouth, dir = dir, born = CurTime(),
			owner = weapon.SGOwner or (weapon.CPPIGetOwner and weapon:CPPIGetOwner()) or weapon:GetOwner(),
			hull = hull, ship = shipOf(weapon) or hull,
			filter = { weapon, hull }, target = target,
		}
		W.Bolts[#W.Bolts + 1] = b
		local fx = EffectData()
		fx:SetOrigin(mouth)
		fx:SetNormal(dir)
		fx:SetScale(W.Index[k.class] or 1)
		fx:SetEntity(weapon)
		if k.pd then
			local reach = k.speed * k.life
			if IsValid(target) then reach = math.min(reach, mouth:Distance(target:WorldSpaceCenter()) + 30) end
			fx:SetMagnitude(reach)
		end
		util.Effect(k.effect or "spacegrid_bolt", fx, true, true)
		return b
	end

	hook.Add("Tick", "SpaceGrid.Bolts", function()
		local list = W.Bolts
		if #list == 0 then return end
		local dt = engine.TickInterval()
		local now = CurTime()
		local keep = {}
		for _, b in ipairs(list) do
			local to = b.pos + b.dir * (b.k.speed * dt)
			local gone = b.k.pd and tracerMeets(b, to)
			if not gone then
				local tr = trace(b, b.pos, to)
				gone = tr ~= nil and hit(b, tr)
			end
			if not gone and now - b.born < b.k.life then
				b.pos = to
				keep[#keep + 1] = b
			end
		end
		W.Bolts = keep
	end)

	-- Ascension Gates' weapon balance (agp_weapon_balance "Series power"): the kit's guns in its tables, so a hit counts
	-- by the gun's tier like any ship weapon, and the own ship is never hit (stargate/server/ship_weapons.lua)
	function W.RegisterBalance()
		if not StarGate then return end
		for class, k in pairs(W.Kinds) do
			if StarGate.ShipWeapons then StarGate.ShipWeapons[class] = true end
			if StarGate.ShieldBalance and k.shieldBalance then StarGate.ShieldBalance[class] = k.shieldBalance end
		end
		if StarGate.HullBalance then
			for class, f in pairs(W.HullBalance) do StarGate.HullBalance[class] = f end
		end
	end
	hook.Add("InitPostEntity", "SpaceGrid.WeaponBalance", W.RegisterBalance)
	timer.Simple(0, W.RegisterBalance)
end
