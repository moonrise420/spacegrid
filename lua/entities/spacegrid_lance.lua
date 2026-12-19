-- SpaceGrid: the spinal lance. Built from pieces that snap in a row like corridor S pieces: a capacitor
-- (o_lance_cap) at the back, any number of barrels (o_lance_barrel), the emitter (o_lance_emitter) at the front. This
-- entity is the emitter's device (lua/spacegrid/sv_devices.lua makes it on the emitter, its forward = the beam's way).
-- It finds its chain through the joined S ports of the same hull: from the emitter backwards through barrels to a
-- capacitor; without a capacitor it cannot fire. More barrels: more damage, range and beam width, a longer charge
-- (counted up to 8 barrels). Fire (Wire,
-- or StarCore's fire control): held, the lance charges - the rings light up one after another from the capacitor
-- to the emitter - and fires the moment it is full. Let go early: the charge is kept a moment, then drains. The shot
-- is one straight beam along the emitter's forward axis (the whole ship aims it): it passes the own ship and its own
-- shield, stops on other shields, and hurts the first other thing it meets.
-- Wiremod: input Fire; outputs Charge (0..1), Ready (1 = it can charge: capacitor there, cooled down), Barrels.
AddCSLuaFile()

ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "SpaceGrid Spinal Lance"
ENT.Author = "SpaceGrid"
ENT.Spawnable = false
ENT.DoNotDuplicate = true      -- a pasted hull makes its devices itself
ENT.PhysgunDisabled = true
ENT.SpaceGridDoor = true       -- for the build tool and the Remover it stands for its ship, as a door does
ENT.SGShipWeapon = true        -- handed to the ship's StarCore core (sv_flight.lua giveGuns)
ENT.RenderGroup = RENDERGROUP_BOTH

local GLOW_MDL = "models/spacegrid/w_lance_glow.mdl"
local RING_MDL = "models/spacegrid/w_lance_rings.mdl"
local THROAT = Vector(40, 0, 0)     -- where the beam leaves (just in front of the throat's mouth at x = 36)
local MUZZLE = Vector(112, 0, 0)    -- for StarCore's clear-line check: beyond the blade tips (x = 108)
local BALL = Vector(72, 0, 0)       -- the ball of light between the blades while charging
local BONUS_MAX = 8                 -- barrels that count
local HOLD = 1.5                    -- seconds a charge is kept after Fire is let go
local FADE = 1.2                    -- seconds the rings take to go dark after a shot
local MAXCHAIN = 64

-- what a lance of n barrels does (n above BONUS_MAX counts as BONUS_MAX)
function ENT:SGStats(n)
	local b = math.min(n or 0, BONUS_MAX)
	return {
		charge = 1.5 + 0.7 * b,           -- seconds from empty to full
		damage = 800 + 400 * b,           -- the hit's damage (StarCore's hull takes it as it is)
		range = 12000 + 2000 * b,
		width = 24 + 8 * b,               -- the beam's drawn width
		shield = math.min(20, 8 + b),     -- a hit's strength on an Ascension Gates shield (1..20)
		energy = 400 + 150 * b,           -- what a shot costs (Ascension Gates' settings decide)
		cool = 2.5,                       -- seconds after a shot before it charges again
	}
end

function ENT:SetupDataTables()
	self:NetworkVar("Float", 0, "Charge")
	self:NetworkVar("Float", 1, "LastShot")
	self:NetworkVar("Int", 0, "Barrels")
	self:NetworkVar("Bool", 0, "Cap")
end

-- the rings in the order they light (from the capacitor forward), as distances along the emitter's x axis. The
-- pieces' places follow from the S ports (each 128 long, joined end to end): barrel k (1 = next to the emitter) has
-- its middle at x = -128 k and its rings at -40, 0, +40 of it (the same both ways round); the capacitor's middle is
-- at -128 (n + 1), its ring 40 toward the emitter; the emitter's ring is at -36.
local function ringCount(n, cap) return (cap and 1 or 0) + 3 * n + 1 end
local function ringX(i, n, cap)
	if i == ringCount(n, cap) then return -36 end
	if cap then
		if i == 1 then return -128 * n - 88 end
		i = i - 1
	end
	local k = n - math.floor((i - 1) / 3)
	return -128 * k - 40 + 40 * ((i - 1) % 3)
end
ENT.SGRingX, ENT.SGRingCount = ringX, ringCount

function ENT:Initialize()
	self:EnableCustomCollisions(true)
	if SERVER then
		self:SetModel(GLOW_MDL)
		self:SetMoveType(MOVETYPE_NONE)
		self:SetSolid(SOLID_OBB)
		self:DrawShadow(false)
		-- (the emitter's body: the Wire tool and the Use key find the lance there; the part's own boxes are the solid ones)
		self:SetCollisionBounds(Vector(-60, -36, -36), Vector(36, 36, 36))
		self.SGFire, self.SGCharge, self.SGNext, self.SGShots, self.SGHeld = 0, 0, 0, 0, 0
		self.SGN, self.SGStat = 0, self:SGStats(0)
		if WireLib then
			self.Inputs = WireLib.CreateInputs(self, { "Fire" })
			self.Outputs = WireLib.CreateOutputs(self, { "Charge", "Ready", "Barrels" })
		end
	end
	if CLIENT then self:SGBounds(0) end
end

-- (rays - the Use key's aim, the Wire tool's - do not see the plain box of an entity that rides on a ship: see
-- spacegrid_field.lua)
function ENT:TestCollision(start, delta, isbox, extents)
	if isbox then return end
	local mn, mx = self:GetCollisionBounds()
	return SpaceGrid.BoxHit(self, start, delta, isbox, extents, mn, mx)
end

if SERVER then
	local BUBBLE = { shield = true, ship_shield = true, shield_core_buble = true }

	function ENT:TriggerInput(name, value)
		if name == "Fire" then self.SGFire = tonumber(value) or 0 end
	end

	-- the chain: from the emitter backwards through the joined S ports of the same hull (sv_devices.lua calls this
	-- after every change of the ship)
	function ENT:SGRefresh(hull)
		local part = self.SGPart
		if not (part and IsValid(hull) and hull.SG) then return end
		local parts = hull.SG.parts
		local port
		for i, f in ipairs(SpaceGrid.Parts[part.t].ports) do if f.type == "S" then port = i break end end
		local n, cap, cur = 0, false, part
		for _ = 1, MAXCHAIN do
			local l = port and cur.links[port]
			local o = l and parts[l[1]]
			if not o then break end
			if o.t == "o_lance_barrel" then
				n = n + 1
				cur, port = o, (l[2] == 1) and 2 or 1   -- (on through its other end, whichever way round it was put in)
			else
				cap = o.t == "o_lance_cap"
				break
			end
		end
		self.SGN, self.SGHasCap, self.SGHull = n, cap, hull
		self.SGStat = self:SGStats(n)
		if self:GetBarrels() ~= n then self:SetBarrels(n) end
		if self:GetCap() ~= cap then self:SetCap(cap) end
	end

	-- for StarCore (sv_combat.lua): a fixed weapon (no Vector input) - it holds Fire 1 while the target is within 15
	-- degrees of GetForward(), which is the beam's way. The muzzle lies beyond the blade tips for its clear-line check.
	function ENT:StarCoreBarrel()
		return self, self:LocalToWorld(MUZZLE), self:GetForward()
	end
	function ENT:StarCoreShotSpeed() return 1e7 end   -- (a beam: no lead)

	function ENT:SGSounds()
		local w = SpaceGrid.Sounds and SpaceGrid.Sounds.weapons
		return w and w[self:GetClass()]
	end

	-- the charging sound: one sound while the charge rises, deeper for a longer lance
	function ENT:SGChargeSound(on)
		if on and not self.SGLoop then
			local snd = self:SGSounds()
			if not (snd and snd.charge) then return end
			self.SGLoop = CreateSound(self, snd.charge)
			self.SGLoop:SetSoundLevel(80)
			self.SGLoop:PlayEx(0.8, 100 - 3 * math.min(self.SGN, BONUS_MAX))
		elseif not on and self.SGLoop then
			self.SGLoop:Stop()
			self.SGLoop = nil
		end
	end

	function ENT:SGPay(amount, checkOnly)
		if not SpaceGrid.Weapons.On() then return false end
		if StarGate and StarGate.WeaponEnergy then return StarGate.WeaponEnergy(self, amount, checkOnly) ~= false end
		return true
	end

	function ENT:SGOwner()
		local o = self.CPPIGetOwner and self:CPPIGetOwner()
		if IsValid(o) then return o end
		local hull = self:GetParent()
		if IsValid(hull) and IsValid(hull.SGOwner) then return hull.SGOwner end
		return self
	end

	-- what belongs to this ship: its hull, its keel, its StarCore core, whatever SpaceGrid.Weapons.ShipOf says
	local function topOf(e)
		local n = 0
		while IsValid(e:GetParent()) and n < 16 do e, n = e:GetParent(), n + 1 end
		return e
	end
	local function shipOf(e)
		local f = SpaceGrid.Weapons and SpaceGrid.Weapons.ShipOf
		if f then return f(e) end
		return IsValid(e) and topOf(e) or nil
	end
	function ENT:SGOwnSet()
		local hull = self:GetParent()
		local set = { [self] = true }
		local function add(e) if IsValid(e) then set[e] = true end end
		add(hull)
		add(shipOf(self))
		if IsValid(hull) then
			add(hull.SGKeel)
			add(hull.SGCore)
			add(shipOf(hull))
			local pc = StarCore and StarCore.PartCore
			if pc then add(pc[hull]) end
		end
		return set
	end
	local function isOwn(set, e)
		if set[e] or set[topOf(e)] then return true end
		local s = shipOf(e)
		if s and set[s] then return true end
		local pc = StarCore and StarCore.PartCore
		return pc ~= nil and pc[e] ~= nil and set[pc[e]] == true
	end
	-- a shield bubble made by this ship's own generator: the beam goes out through it
	local function ownShield(set, e)
		if not BUBBLE[e:GetClass()] then return false end
		local gen = e.Parent
		if not IsValid(gen) then gen = e:GetParent() end
		if not IsValid(gen) then gen = e:GetOwner() end
		return IsValid(gen) and isOwn(set, gen)
	end

	-- the beam's way: the first thing that is not this ship (a shield that takes the hit stops it). Returns the trace
	-- (or nil: nothing in range) and whether a shield stopped it.
	function ENT:SGTrace(from, dir, st)
		local set = self:SGOwnSet()
		local filter = {}
		for e in pairs(set) do filter[#filter + 1] = e end
		local span = dir * st.range
		local useAGP = StarGate and StarGate.Trace and StarGate.Trace.New
		for _ = 1, 16 do
			local tr
			if useAGP then
				tr = StarGate.Trace:New(from, span, filter)
			else
				tr = util.TraceLine({ start = from, endpos = from + span, filter = filter, mask = MASK_SHOT })
			end
			if not tr or not tr.Hit then return nil, false end
			local e = tr.Entity
			if not IsValid(e) then return tr, false end
			if isOwn(set, e) or ownShield(set, e) then
				filter[#filter + 1] = e
			elseif BUBBLE[e:GetClass()] and e.Hit then
				-- an Ascension Gates shield: it takes the hit (or lets the beam pass when it is down)
				if e:Hit(self, tr.HitPos, st.shield, -dir) ~= false then return tr, true end
				filter[#filter + 1] = e
			else
				return tr, false
			end
		end
		return nil, false
	end

	function ENT:SGFireBeam(st)
		local now = CurTime()
		self.SGNext = now + st.cool
		self:SetLastShot(now)
		if not self:SGPay(st.energy) then return false end   -- (no energy: the charge is spent for nothing)
		local dir = self:GetForward()
		local from = self:LocalToWorld(THROAT)
		local tr, shielded = self:SGTrace(from, dir, st)
		local to = tr and tr.HitPos or (from + dir * st.range)
		local e = tr and tr.Entity
		local hitSomething = tr ~= nil and not tr.HitSky
		if hitSomething and not shielded and IsValid(e) then
			local d = DamageInfo()
			d:SetDamage(SpaceGrid.Weapons.Dmg(st.damage))
			d:SetDamageType(DMG_ENERGYBEAM)
			d:SetAttacker(self:SGOwner())
			d:SetInflictor(self)
			d:SetDamagePosition(to)
			d:SetDamageForce(dir * math.min(st.damage, 1500) * 40)
			d:SetReportedPosition(from)
			e:TakeDamageInfo(d)
		end
		self.SGShots = self.SGShots + 1
		self.SGLastHit = { ent = e, pos = to, shield = shielded, hit = hitSomething, damage = st.damage, at = now }
		local fx = EffectData()
		fx:SetStart(from)
		fx:SetOrigin(to)
		fx:SetMagnitude(st.width)
		fx:SetFlags((hitSomething and 1 or 0) + (shielded and 2 or 0))
		fx:SetEntity(self)
		local rf = RecipientFilter()
		rf:AddAllPlayers()   -- (a long beam: its two ends can lie far apart, seen from anywhere)
		util.Effect("spacegrid_lance_beam", fx, true, rf)
		local snd = self:SGSounds()
		if snd then
			SpaceGrid.Play(from, snd.fire, 100, 1)
			if hitSomething then SpaceGrid.Play(to, snd.hit, 95, 1) end
		end
		hook.Run("SpaceGrid.WeaponHit", self, e, to, { class = "spacegrid_lance", damage = st.damage, lance = true, shield = shielded })
		return true
	end

	function ENT:Think()
		local now = CurTime()
		local dt = math.Clamp(now - (self.SGThinkAt or now), 0, 0.2)
		self.SGThinkAt = now
		local st = self.SGStat
		local c = self.SGCharge
		local can = self.SGHasCap and now >= self.SGNext
		local fire = (tonumber(self.SGFire) or 0) ~= 0
		local rising = false
		if self.SGPin then
			c = self.SGPin   -- (tests: the charge held where they want it)
		elseif can and fire and (c > 0 or self:SGPay(st.energy, true)) then
			c = math.min(1, c + dt / st.charge)
			self.SGHeld = now
			rising = c < 1
			if c >= 1 then
				self:SGFireBeam(st)
				c = 0
			end
		elseif c > 0 then
			-- let go (or no capacitor any more): kept a moment, then it drains as fast as it came (at once without a capacitor)
			if not self.SGHasCap then c = math.max(0, c - dt / 0.4)
			elseif now - self.SGHeld > HOLD then c = math.max(0, c - dt / st.charge) end
		end
		self.SGCharge = c
		self:SGChargeSound(rising)
		if math.abs(self:GetCharge() - c) > 0.004 or (c == 0 and self:GetCharge() ~= 0) or (c == 1 and self:GetCharge() ~= 1) then self:SetCharge(c) end
		if WireLib and self.Outputs then
			local ready = can and 1 or 0
			if self.SGOutReady ~= ready then self.SGOutReady = ready WireLib.TriggerOutput(self, "Ready", ready) end
			if self.SGOutCharge ~= c then self.SGOutCharge = c WireLib.TriggerOutput(self, "Charge", c) end
			if self.SGOutN ~= self.SGN then self.SGOutN = self.SGN WireLib.TriggerOutput(self, "Barrels", self.SGN) end
		end
		-- (every tick while something happens; resting, ten times a second)
		self:NextThink((c > 0 or fire) and now or now + 0.1)
		return true
	end

	function ENT:OnRemove()
		self:SGChargeSound(false)
	end

	-- Ascension Gates' weapon tables: a ship weapon like the kit's guns (sh_weapons.lua RegisterBalance)
	local function register()
		if StarGate and StarGate.ShipWeapons then StarGate.ShipWeapons.spacegrid_lance = true end
	end
	hook.Add("InitPostEntity", "SpaceGrid.LanceBalance", register)
	timer.Simple(0, register)
else
	local COL = { 0.55, 0.82, 1 }       -- the ball's and the light's colour (the kit's light strips' blue)
	local GLOW = Material("sprites/light_glow02_add")
	local tmp, lightPos = Vector(), Vector()   -- (reused every frame: no garbage while drawing)
	local BLUE, WHITE = Color(255 * COL[1], 255 * COL[2], 255 * COL[3]), Color(255, 255, 255)

	-- render bounds over the whole lance, from the capacitor to the ball of light
	function ENT:SGBounds(n)
		self.SGBoundsN = n
		self:SetRenderBounds(Vector(-128 * (n + 1) - 70, -70, -70), Vector(150, 70, 70))
	end

	function ENT:Think()
		local n = self:GetBarrels()
		if n ~= self.SGBoundsN then self:SGBounds(n) end
	end

	local function drawAt(ent, pos, ang)
		ent:SetRenderOrigin(pos); ent:SetRenderAngles(ang)
		ent:InvalidateBoneCache(); ent:SetupBones(); ent:DrawModel()
	end

	-- the charge as drawn (smoothed between the server's ticks) and the fade after a shot
	function ENT:SGShown()
		local now = CurTime()
		if self.SGShownAt ~= now then
			self.SGShownAt = now
			local goal = self:GetCharge()
			local c = self.SGC or goal
			c = c + (goal - c) * math.min(FrameTime() * 14, 1)
			if goal == 0 and c < 0.01 then c = 0 end
			local since = now - self:GetLastShot()
			if self:GetLastShot() > 0 and since >= 0 and since < 0.15 then c = 0 end   -- (fired: the fade takes over)
			self.SGC = c
			self.SGFade = (self:GetLastShot() > 0 and since >= 0 and since < FADE) and (1 - since / FADE) ^ 2 or 0
		end
		return self.SGC, self.SGFade
	end

	function ENT:Draw()
		local c, fade = self:SGShown()
		if c <= 0.001 and fade <= 0 then return end
		local ring = self.SGRing
		if not IsValid(ring) then
			ring = ClientsideModel(RING_MDL, RENDERGROUP_OPAQUE)
			if not IsValid(ring) then return end
			ring:SetNoDraw(true)
			self.SGRing = ring
		end
		local n, cap = self:GetBarrels(), self:GetCap()
		local now = CurTime()
		local pos, ang = self:GetPos(), self:GetAngles()
		local fwd = ang:Forward()
		local count = ringCount(n, cap)
		local lit = c * count
		-- the lit rings, in order from the capacitor; the one being lit comes up softly, a slow pulse runs forward
		for i = 1, count do
			local b = math.max(math.Clamp(lit - (i - 1), 0, 1), fade)
			if b > 0.12 then
				b = b * (0.82 + 0.18 * math.sin(now * 5 - i * 0.55))
				tmp:Set(fwd); tmp:Mul(ringX(i, n, cap)); tmp:Add(pos)
				render.SetColorModulation(b, b, b)
				drawAt(ring, tmp, ang)
			end
		end
		-- the emitter: its blades' strips and throat light up once the last rings come on
		local g = math.max(math.Clamp((c - 0.75) / 0.25, 0, 1), fade)
		if g > 0.05 then
			g = g * (0.85 + 0.15 * math.sin(now * 7))
			render.SetColorModulation(g, g, g)
			self:DrawModel()
		end
		render.SetColorModulation(1, 1, 1)
		-- light on the ship round the emitter (one light, only near)
		if c > 0.2 and EyePos():DistToSqr(pos) < 4000 * 4000 then
			local dl = DynamicLight(self:EntIndex())
			if dl then
				lightPos:Set(fwd); lightPos:Mul(BALL.x); lightPos:Add(pos)
				dl.pos = lightPos
				dl.r, dl.g, dl.b = 255 * COL[1], 255 * COL[2], 255 * COL[3]
				dl.brightness = 1 + 3 * c
				dl.size = 150 + 350 * c
				dl.decay = 2000
				dl.dietime = now + 0.1
			end
		end
	end

	-- the ball of light between the blades, growing with the charge
	function ENT:DrawTranslucent()
		local c, fade = self:SGShown()
		local s = math.max(c > 0.1 and c or 0, fade)
		if s <= 0.01 then return end
		local pos, ang = self:GetPos(), self:GetAngles()
		tmp:Set(ang:Forward()); tmp:Mul(BALL.x); tmp:Add(pos)
		local size = (14 + 90 * s ^ 1.5) * (0.9 + 0.1 * math.sin(CurTime() * 11))
		render.SetMaterial(GLOW)
		BLUE.a, WHITE.a = 200 * s, 255 * s
		render.DrawSprite(tmp, size * 1.8, size * 1.8, BLUE)
		render.DrawSprite(tmp, size * 0.7, size * 0.7, WHITE)
	end

	function ENT:OnRemove()
		if IsValid(self.SGRing) then self.SGRing:Remove() end
	end
end
