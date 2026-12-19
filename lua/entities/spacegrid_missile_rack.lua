-- SpaceGrid: the missile rack (part o_missiles) - a flat plate with eight tubes, each under its own hatch. It belongs to
-- a part of a hull (lua/spacegrid/sv_devices.lua makes and removes it with the part) and rides on the ship; the
-- missiles are entities of their own (spacegrid_missile.lua).
-- Fire (held or a pulse): the hatches swing open (0.4 s), then every loaded tube launches, one after another 0.3 s
-- apart - a pulse launches the whole salvo; held, each tube launches again as soon as it has reloaded (8 s). Fire 0
-- after the salvo: the hatches shut.
-- Wiremod: inputs Fire, Entity (the target), Vector (a target point); outputs Loaded (missiles in the tubes), Ready,
-- Launched (missiles launched so far). A ship weapon for StarCore (ENT.SGShipWeapon): its fire control and the ship's
-- pilot and gunners fire it like the guns.
AddCSLuaFile()

ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "SpaceGrid Missile Rack"
ENT.Author = "SpaceGrid"
ENT.Spawnable = false
ENT.DoNotDuplicate = true      -- a pasted hull makes its devices itself
ENT.PhysgunDisabled = true
ENT.SpaceGridDoor = true       -- for the build tool and the Remover it stands for its ship, as a door does
ENT.RenderGroup = RENDERGROUP_OPAQUE
ENT.SGShipWeapon = true        -- (sv_flight.lua giveGuns: StarCore's weapon)
ENT.StarCoreGuided = true      -- (its missiles turn: no barrel to aim - for StarCore, see StarCoreBarrel)

local HATCH_MODEL = "models/spacegrid/w_missile_hatch.mdl"
local TIP_MODEL = "models/spacegrid/w_missile_tip.mdl"
local HATCH_TIME = 0.4         -- seconds for the hatches to swing open or shut
local HATCH_DEG = 110
local SPACING = 0.3            -- seconds between two launches
local RELOAD = 8               -- seconds until a tube is loaded again
local ENERGY = 300             -- what a missile costs (Ascension Gates' settings decide whether it costs anything)
local TURN_AT = 200            -- how far out of the plate the missiles start to turn (the end of their boost)

-- the tubes (part space, contract.md): launch point on the plate, the hatch's hinge, the row (+1: z = +20, -1: z = -20)
local TUBES = {}
for i, y in ipairs({ -36, -12, 12, 36, -36, -12, 12, 36 }) do
	local row = i <= 4 and 1 or -1
	TUBES[i] = { launch = Vector(16.6, y, 20 * row), hinge = Vector(19.3, y, 32 * row), mid = Vector(0, y, 20 * row), row = row }
end
local ORDER = { 1, 5, 2, 6, 3, 7, 4, 8 }   -- (the rows take turns)
local ALL = 255

function ENT:SetupDataTables()
	self:NetworkVar("Bool", 0, "Open")
	self:NetworkVar("Float", 0, "HatchT")       -- when the hatches last began to move
	self:NetworkVar("Float", 1, "HatchFrom")    -- how far open they were then (0..1)
	self:NetworkVar("Float", 2, "LastLaunch")
	self:NetworkVar("Int", 0, "Loaded")         -- the loaded tubes, one bit each (tube 1 = bit 0)
	self:NetworkVar("Int", 1, "LastTube")
end

-- how far open the hatches are now: 0 shut .. 1 open
function ENT:SGHatch(now)
	local d = ((now or CurTime()) - self:GetHatchT()) / HATCH_TIME
	if self:GetOpen() then return math.min(1, self:GetHatchFrom() + d) end
	return math.max(0, self:GetHatchFrom() - d)
end

local function isLoaded(mask, i) return bit.band(mask, bit.lshift(1, i - 1)) ~= 0 end
local function countBits(mask)
	local n = 0
	for i = 1, 8 do if isLoaded(mask, i) then n = n + 1 end end
	return n
end

function ENT:Initialize()
	self:EnableCustomCollisions(true)
	if SERVER then
		self:SetModel(HATCH_MODEL)
		self:SetMoveType(MOVETYPE_NONE)
		self:SetSolid(SOLID_OBB)
		self:DrawShadow(false)
		-- (the plate's room: the Wire tool and the Use key find the rack there; the part's own box is the solid one)
		self:SetCollisionBounds(Vector(0, -58, -58), Vector(22, 58, 58))
		self.SGInput = { Fire = 0, Vector = nil, Entity = NULL }
		self.SGReload, self.SGSalvo, self.SGNext, self.SGLaunched = {}, 0, 0, 0
		self:SetLoaded(ALL)
		self:SetHatchT(0)
		self:SetHatchFrom(0)
		if WireLib then
			self.Inputs = WireLib.CreateSpecialInputs(self, { "Fire", "Entity", "Vector" }, { "NORMAL", "ENTITY", "VECTOR" })
			self.Outputs = WireLib.CreateOutputs(self, { "Loaded", "Ready", "Launched" })
			WireLib.TriggerOutput(self, "Loaded", 8)
			WireLib.TriggerOutput(self, "Ready", 1)
		end
	end
	if CLIENT then self:SetRenderBounds(Vector(-2, -62, -62), Vector(46, 62, 62)) end
end

-- (rays - the Use key's aim, the Wire tool's - do not see the plain box of an entity that rides on a ship: see
-- spacegrid_field.lua)
function ENT:TestCollision(start, delta, isbox, extents)
	if isbox then return end   -- (no player or prop bumps into it: the part's own box is the solid one)
	local mn, mx = self:GetCollisionBounds()
	return SpaceGrid.BoxHit(self, start, delta, isbox, extents, mn, mx)
end

if SERVER then
	local function shipOf(e) return SpaceGrid.Weapons and SpaceGrid.Weapons.ShipOf and SpaceGrid.Weapons.ShipOf(e) end
	local function wired(self, name)
		local i = self.Inputs and self.Inputs[name]
		return i ~= nil and IsValid(i.Src)
	end

	function ENT:TriggerInput(name, value)
		if not self.SGInput then return end
		self.SGInput[name] = value
		if name == "Fire" and (tonumber(value) or 0) ~= 0 then self.SGPressed = true end   -- (a one-tick pulse counts too)
		self:NextThink(CurTime())
	end

	-- what the missiles go for: the Entity input; else the target StarCore's fire control shoots at (when it drives the
	-- Vector input, not a wire); else the Vector point. Returns ent, point, follow (the point is the live input)
	function ENT:SGTarget()
		local inp = self.SGInput
		if IsValid(inp.Entity) then return inp.Entity end
		local core = shipOf(self)
		if IsValid(core) and core:GetClass() == "starcore" and not wired(self, "Vector") then
			local t = core:GetNWEntity("starcore_firing_at")
			if IsValid(t) then return t end
		end
		local v = inp.Vector
		if isvector(v) and not v:IsZero() then return nil, Vector(v), true end
		return nil
	end

	-- for StarCore (sv_combat.lua): its "barrel" - where the missiles start to turn (out of the plate) and the way to the
	-- target from there. The missiles turn, so the rack is never "still turning" toward its aim: StarCore's aimed check
	-- passes for targets anywhere round; its clear-line check still runs from that point (see the report: a guided
	-- weapon needs no line - ENT.StarCoreGuided)
	function ENT:StarCoreBarrel()
		local from = self:LocalToWorld(Vector(16.6 + TURN_AT, 0, 0))
		local ent, point = self:SGTarget()
		local goal = IsValid(ent) and ent:LocalToWorld(ent:OBBCenter()) or point
		local dir = goal and (goal - from):GetNormalized() or self:GetForward()
		return self, from, dir
	end
	ENT.StarCoreShotSpeed = function() return SpaceGrid.Missile and SpaceGrid.Missile.speed or 1700 end

	function ENT:SGSounds()
		local w = SpaceGrid.Sounds and SpaceGrid.Sounds.weapons
		return w and w[self:GetClass()]
	end

	function ENT:SGSetOpen(on)
		if self:GetOpen() == on then return end
		local now = CurTime()
		self:SetHatchFrom(self:SGHatch(now))
		self:SetHatchT(now)
		self:SetOpen(on)
		local snd = self:SGSounds()
		if snd and snd.hatch then SpaceGrid.Play(self, snd.hatch, 70, 0.6) end
	end

	function ENT:SGPay()
		local W = SpaceGrid.Weapons
		if not W.On() then return false end
		local max = W.CV.missiles:GetInt()
		if max > 0 and SpaceGrid.Missile and SpaceGrid.Missile.Live then
			-- (the server's limit of missiles one player has in the air)
			local hull = self:GetParent()
			local owner = IsValid(hull) and hull.SGOwner
			if not IsValid(owner) then owner = self.CPPIGetOwner and self:CPPIGetOwner() end
			if IsValid(owner) then
				local n = 0
				for _, m in ipairs(SpaceGrid.Missile.Live) do
					if IsValid(m) and not m.SGDead and m.SGOwner == owner then n = n + 1 end
				end
				if n >= max then return false end
			end
		end
		if StarGate and StarGate.WeaponEnergy then return StarGate.WeaponEnergy(self, ENERGY) ~= false end
		return true
	end

	-- tube i launches its missile
	function ENT:SGLaunch(i, now)
		local t = TUBES[i]
		local out = self:GetForward()
		local mouth = self:LocalToWorld(t.launch)
		local hull = self:GetParent()
		local ent, point, follow = self:SGTarget()
		local owner = IsValid(hull) and hull.SGOwner
		if not IsValid(owner) then owner = self.CPPIGetOwner and self:CPPIGetOwner() end
		-- (it appears with its tail at the launch point: the fins are wider than the tube)
		local m = SpaceGrid.Missile and SpaceGrid.Missile.Launch and SpaceGrid.Missile.Launch(self, mouth + out * 23, out, {
			ent = ent, point = point, follow = follow, hull = hull, ship = shipOf(self) or hull,
			owner = IsValid(owner) and owner or nil, carry = IsValid(hull) and hull:GetVelocity() or nil,
		})
		local fx = EffectData()
		fx:SetOrigin(mouth)
		fx:SetNormal(out)
		util.Effect("spacegrid_missile_launch", fx, true, true)
		local snd = self:SGSounds()
		if snd and snd.fire then SpaceGrid.Play(mouth, snd.fire, 85, 0.8) end
		self.SGLaunched = self.SGLaunched + 1
		self:SetLastLaunch(now)
		self:SetLastTube(i)
		return m
	end

	function ENT:Think()
		local now = CurTime()
		local inp = self.SGInput
		local fire = (tonumber(inp.Fire) or 0) ~= 0
		local loaded = self:GetLoaded()
		-- the tubes reload
		for i = 1, 8 do
			local at = self.SGReload[i]
			if at and now >= at then
				self.SGReload[i] = nil
				loaded = bit.bor(loaded, bit.lshift(1, i - 1))
			end
		end
		-- a press: every loaded tube is in this salvo (it goes on when Fire is let go); held: each reloaded tube too
		if fire or self.SGPressed then self.SGSalvo = bit.bor(self.SGSalvo, loaded) end
		self.SGPressed = nil
		self.SGSalvo = bit.band(self.SGSalvo, loaded)
		if self.SGSalvo ~= 0 then
			self:SGSetOpen(true)
			if self:SGHatch(now) >= 1 and now >= self.SGNext then
				local i
				for _, k in ipairs(ORDER) do if isLoaded(self.SGSalvo, k) then i = k break end end
				if i and self:SGPay() then
					local b = bit.bnot(bit.lshift(1, i - 1))
					loaded = bit.band(loaded, b)
					self.SGSalvo = bit.band(self.SGSalvo, b)
					self.SGReload[i] = now + RELOAD
					self:SGLaunch(i, now)
					self.SGNext = now + SPACING
				elseif i then
					self.SGSalvo = 0   -- (no energy: the salvo stops; held, it tries again in a moment)
					self.SGNext = now + 0.5
				end
			end
		elseif not fire and not self.SGStayOpen and self:GetOpen() and now - self:GetLastLaunch() > 0.5 then
			self:SGSetOpen(false)
		end
		if loaded ~= self:GetLoaded() then self:SetLoaded(loaded) end
		if WireLib and self.Outputs then
			local n = countBits(loaded)
			if n ~= self.SGOutLoaded then
				self.SGOutLoaded = n
				WireLib.TriggerOutput(self, "Loaded", n)
				WireLib.TriggerOutput(self, "Ready", n > 0 and 1 or 0)
			end
			if self.SGLaunched ~= self.SGOutLaunched then
				self.SGOutLaunched = self.SGLaunched
				WireLib.TriggerOutput(self, "Launched", self.SGLaunched)
			end
		end
		-- every tick while something happens, else 10 times a second (an input wakes it at once)
		local moving = self:SGHatch(now) ~= (self:GetOpen() and 1 or 0)
		local busy = fire or self.SGSalvo ~= 0 or moving or (self:GetOpen() and not self.SGStayOpen)
		self:NextThink(busy and now or now + 0.1)
		return true
	end

	-- Ascension Gates: a ship weapon - its missiles' hits never count on its own ship, also not through AGP's hooks
	-- (stargate/server/ship_weapons.lua), and its own shield lets them out
	local function register()
		if StarGate and StarGate.ShipWeapons then StarGate.ShipWeapons.spacegrid_missile_rack = true end
	end
	hook.Add("InitPostEntity", "SpaceGrid.MissileRackAGP", register)
	timer.Simple(0, register)
else
	local function drawAt(ent, pos, ang)
		ent:SetRenderOrigin(pos); ent:SetRenderAngles(ang)
		ent:InvalidateBoneCache(); ent:SetupBones(); ent:DrawModel()
	end

	-- the hatches' angles in part space, open by f (0..1): each turns round its hinge (its own y) so that its leaf
	-- (its -z) swings out of the hull and away from the spine (contract.md: open, the leaf points (0.94, 0, +-0.34))
	local function hatchAngles(list, f)
		local e = f * f * (3 - 2 * f)
		local a = math.rad(HATCH_DEG * e)
		local c, s = math.cos(a), math.sin(a)
		local up = Vector(c, 0, s):AngleEx(Vector(-s, 0, c))          -- (row z = +20)
		local down = Vector(c, 0, -s):AngleEx(Vector(-s, 0, -c))      -- (row z = -20: turned 180 round x)
		for i, t in ipairs(TUBES) do list[i] = t.row > 0 and up or down end
	end

	function ENT:Draw()
		local h, tip = self.SGHatchM, self.SGTipM
		if not IsValid(h) then
			h = ClientsideModel(HATCH_MODEL, RENDERGROUP_OPAQUE)
			if not IsValid(h) then return end
			h:SetNoDraw(true)
			self.SGHatchM = h
		end
		if not IsValid(tip) then
			tip = ClientsideModel(TIP_MODEL, RENDERGROUP_OPAQUE)
			if not IsValid(tip) then return end
			tip:SetNoDraw(true)
			self.SGTipM = tip
		end
		local f = self:SGHatch()
		local la = self.SGLA
		if not la then la = {} self.SGLA = la end
		if f ~= self.SGF then
			self.SGF = f
			hatchAngles(la, f)
		end
		local pos, ang = self:GetPos(), self:GetAngles()
		for i = 1, 8 do
			local wp, wa = LocalToWorld(TUBES[i].hinge, la[i], pos, ang)
			drawAt(h, wp, wa)
		end
		-- the waiting missiles (under a shut hatch nothing of them shows)
		if f > 0 then
			local loaded = self:GetLoaded()
			for i = 1, 8 do
				if isLoaded(loaded, i) then drawAt(tip, LocalToWorld(TUBES[i].mid, angle_zero, pos, ang), ang) end
			end
		end
	end

	function ENT:OnRemove()
		if IsValid(self.SGHatchM) then self.SGHatchM:Remove() end
		if IsValid(self.SGTipM) then self.SGTipM:Remove() end
	end
end
