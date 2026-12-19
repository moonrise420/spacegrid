-- SpaceGrid: the phase torpedo launcher (part o_phasetube) - a fixed tube on a roof, wall or underside cell, its axis
-- along the part's +y (the builder turns the part so that it looks where the ship should shoot). It belongs to a part of
-- a hull (lua/spacegrid/sv_devices.lua makes and removes it with the part) and rides on the ship; the torpedoes are
-- entities of their own (spacegrid_phase_torpedo.lua): slow, they pass every shield and hit the hull behind it hard,
-- and point defence or guns can shoot them down on their way.
-- Fire (held or a pulse): the three coils light one after another from the breech to the muzzle (0.9 s), then the
-- torpedo leaves; the tube reloads in 5 s (the next one shows in the muzzle again). Held, it fires as soon as it is
-- loaded. Fired by StarCore (a pilot, a gunner, the fire control: Fire not wired) it holds while its target lies more
-- than 15 degrees off its axis, as any fixed weapon; a wired Fire always fires (the torpedo steers a little).
-- Wiremod: inputs Fire, Entity (the target), Vector (a target point); outputs Ready (1 = loaded), Launched (so far).
AddCSLuaFile()

ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "SpaceGrid Phase Torpedo Launcher"
ENT.Author = "SpaceGrid"
ENT.Spawnable = false
ENT.DoNotDuplicate = true      -- a pasted hull makes its devices itself
ENT.PhysgunDisabled = true
ENT.SpaceGridDoor = true       -- for the build tool and the Remover it stands for its ship, as a door does
ENT.RenderGroup = RENDERGROUP_BOTH
ENT.SGShipWeapon = true        -- (sv_flight.lua giveGuns: StarCore's weapon)

-- the numbers of the models (section 1), in part space
local COIL_MODEL = "models/spacegrid/w_phasetube_coil.mdl"
local TORP_MODEL = "models/spacegrid/w_phase_torpedo.mdl"
local COILS = { Vector(28, 47.5, 0), Vector(28, 53.5, 0), Vector(28, 59.5, 0) }   -- (breech to muzzle)
local WAIT_POS, WAIT_ANG = Vector(28, 56, 0), Angle(0, 90, 0)   -- the loaded torpedo: its +x along the tube (+y)
local MUZZLE = Vector(28, 66, 0)
local CHARGE = 0.9             -- seconds the coils charge before the launch
local RELOAD = 5               -- seconds from a launch until the next torpedo is loaded
local ENERGY = 600             -- what a torpedo costs (Ascension Gates' settings decide whether it costs anything)
local CONE = math.cos(math.rad(15))   -- (fired by StarCore: only at a target this near its axis)

function ENT:SetupDataTables()
	self:NetworkVar("Bool", 0, "Loaded")
	self:NetworkVar("Float", 0, "ChargeT")      -- when the coils began to charge (0: never)
	self:NetworkVar("Float", 1, "LastLaunch")
end

function ENT:Initialize()
	self:EnableCustomCollisions(true)
	if SERVER then
		self:SetModel(COIL_MODEL)
		self:SetMoveType(MOVETYPE_NONE)
		self:SetSolid(SOLID_OBB)
		self:DrawShadow(false)
		-- (the launcher's room: the Wire tool and the Use key find it there; the part's own box is the solid one)
		self:SetCollisionBounds(Vector(0, -60, -42), Vector(52, 66, 42))
		self.SGInput = { Fire = 0, Vector = nil, Entity = NULL }
		self.SGReloadAt, self.SGLaunched = 0, 0
		self:SetLoaded(true)
		if WireLib then
			self.Inputs = WireLib.CreateSpecialInputs(self, { "Fire", "Entity", "Vector" }, { "NORMAL", "ENTITY", "VECTOR" })
			self.Outputs = WireLib.CreateOutputs(self, { "Ready", "Launched" })
			WireLib.TriggerOutput(self, "Ready", 1)
		end
	end
	if CLIENT then self:SetRenderBounds(Vector(-2, -62, -44), Vector(54, 92, 44)) end
end

-- (rays - the Use key's aim, the Wire tool's - do not see the plain box of an entity that rides on a ship: see
-- spacegrid_field.lua)
function ENT:TestCollision(start, delta, isbox, extents)
	if isbox then return end   -- (no player or prop bumps into it: the part's own box is the solid one)
	local mn, mx = self:GetCollisionBounds()
	return SpaceGrid.BoxHit(self, start, delta, isbox, extents, mn, mx)
end

-- the tube's axis in the world (the part's +y)
function ENT:SGAxis()
	return self:LocalToWorldAngles(WAIT_ANG):Forward()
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

	-- what the torpedo goes for: the Entity input; else the target StarCore's fire control shoots at (when it drives the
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

	-- for StarCore (sv_combat.lua): the barrel = the tube, its muzzle and its axis (StarCore holds fire while the target
	-- is not in front of it, and while the own ship is in the way)
	function ENT:StarCoreBarrel()
		-- (4 units out of the mouth: MUZZLE lies exactly on the part's box face (y = 66), and a trace that starts there
		-- counted as inside the own hull on a Linux server - StarCore never fired the tube there.)
		local axis = self:SGAxis()
		return self, self:LocalToWorld(MUZZLE) + axis * 4, axis
	end
	ENT.StarCoreShotSpeed = function() return SpaceGrid.Phase and SpaceGrid.Phase.speed or 560 end

	-- may it fire now: a wired Fire always; fired by StarCore only at a target within 15 degrees of the axis
	function ENT:SGAimOk()
		if wired(self, "Fire") then return true end
		local ent, point = self:SGTarget()
		local goal = IsValid(ent) and ent:LocalToWorld(ent:OBBCenter()) or point
		if not goal then return true end
		local d = goal - self:LocalToWorld(MUZZLE)
		if d:LengthSqr() < 1 then return true end
		d:Normalize()
		return d:Dot(self:SGAxis()) >= CONE
	end

	function ENT:SGSounds()
		local w = SpaceGrid.Sounds and SpaceGrid.Sounds.weapons
		return w and w[self:GetClass()]
	end

	function ENT:SGPay()
		if not SpaceGrid.Weapons.On() then return false end
		if StarGate and StarGate.WeaponEnergy then return StarGate.WeaponEnergy(self, ENERGY) ~= false end
		return true
	end

	function ENT:SGLaunch(now)
		local hull = self:GetParent()
		local owner = IsValid(hull) and hull.SGOwner
		if not IsValid(owner) then owner = self.CPPIGetOwner and self:CPPIGetOwner() end
		local ent, point, follow = self:SGTarget()
		local axis = self:SGAxis()
		-- (it starts where the loaded one lay, its nose out of the muzzle: the same picture, now moving)
		local t = SpaceGrid.Phase and SpaceGrid.Phase.Launch and SpaceGrid.Phase.Launch(self, self:LocalToWorld(WAIT_POS), axis, {
			ent = ent, point = point, follow = follow, hull = hull, ship = shipOf(self) or hull,
			owner = IsValid(owner) and owner or nil, carry = IsValid(hull) and hull:GetVelocity() or nil,
		})
		local fx = EffectData()
		fx:SetOrigin(self:LocalToWorld(MUZZLE))
		fx:SetNormal(axis)
		fx:SetScale(0.3)
		util.Effect("spacegrid_phase_ripple", fx, true, true)
		local snd = self:SGSounds()
		if snd and snd.fire then SpaceGrid.Play(self:LocalToWorld(MUZZLE), snd.fire, 85, 0.8) end
		self.SGLaunched = self.SGLaunched + 1
		self.SGReloadAt = now + RELOAD
		self:SetLoaded(false)
		self:SetLastLaunch(now)
		return t
	end

	function ENT:Think()
		local now = CurTime()
		local fire = (tonumber(self.SGInput.Fire) or 0) ~= 0 or self.SGPressed
		self.SGPressed = nil
		if not self:GetLoaded() and now >= self.SGReloadAt then
			self:SetLoaded(true)
			local snd = self:SGSounds()
			if snd and snd.loaded then SpaceGrid.Play(self, snd.loaded, 65, 0.5) end
		end
		-- a press (or held): the coils charge, then it launches
		if not self.SGChargeAt and fire and self:GetLoaded() and now >= (self.SGNoTry or 0) and self:SGAimOk() then
			if self:SGPay() then
				self.SGChargeAt = now
				self:SetChargeT(now)
				local snd = self:SGSounds()
				if snd then SpaceGrid.Loop(self, "SGChargeSnd", snd.charge, true, 75, 0.7) end   -- (a loop: until it launches)
			else
				self.SGNoTry = now + 0.5   -- (no energy, or the weapons are off: again in a moment)
			end
		end
		if self.SGChargeAt and now - self.SGChargeAt >= CHARGE then
			self.SGChargeAt = nil
			SpaceGrid.Loop(self, "SGChargeSnd")
			self:SGLaunch(now)
		end
		if WireLib and self.Outputs then
			local r = (self:GetLoaded() and not self.SGChargeAt) and 1 or 0
			if r ~= self.SGOutReady then self.SGOutReady = r WireLib.TriggerOutput(self, "Ready", r) end
			if self.SGLaunched ~= self.SGOutLaunched then
				self.SGOutLaunched = self.SGLaunched
				WireLib.TriggerOutput(self, "Launched", self.SGLaunched)
			end
		end
		-- every tick while it charges or Fire is held, else 10 times a second (an input wakes it at once)
		self:NextThink((self.SGChargeAt or fire) and now or now + 0.1)
		return true
	end

	-- Ascension Gates: a ship weapon - its torpedoes' hits never count on its own ship, also not through AGP's hooks
	-- (stargate/server/ship_weapons.lua)
	local function register()
		if StarGate and StarGate.ShipWeapons then StarGate.ShipWeapons.spacegrid_phasetube = true end
	end
	hook.Add("InitPostEntity", "SpaceGrid.PhaseTubeAGP", register)
	timer.Simple(0, register)

	function ENT:OnRemove()
		SpaceGrid.Loop(self, "SGChargeSnd")
	end
else
	local GLOW = Material("sprites/light_glow02_add")
	local cGlow, cCore = Color(170, 90, 255), Color(235, 205, 255)

	local function drawAt(ent, pos, ang)
		ent:SetRenderOrigin(pos); ent:SetRenderAngles(ang)
		ent:InvalidateBoneCache(); ent:SetupBones(); ent:DrawModel()
	end

	local function model(self, key, mdl)
		local m = self[key]
		if not IsValid(m) then
			m = ClientsideModel(mdl, RENDERGROUP_OPAQUE)
			if not IsValid(m) then return nil end
			m:SetNoDraw(true)
			self[key] = m
		end
		return m
	end

	-- how far the charge is: nil (not charging), else 0..1
	function ENT:SGCharge(now)
		local ct = self:GetChargeT()
		if ct <= 0 or ct <= self:GetLastLaunch() then return nil end
		return math.Clamp((now - ct) / CHARGE, 0, 1)
	end

	function ENT:Draw()
		local coil, torp = model(self, "SGCoilM", COIL_MODEL), model(self, "SGTorpM", TORP_MODEL)
		if not (coil and torp) then return end
		local now = CurTime()
		local pos, ang = self:GetPos(), self:GetAngles()
		-- the coils light one after another from the breech to the muzzle; at the launch all three, then dark
		local c = self:SGCharge(now)
		local lit = 0
		if c then
			lit = math.min(3, math.floor(c * 3) + 1)
		elseif now - self:GetLastLaunch() < 0.35 then
			lit = 3
		end
		for i = 1, lit do drawAt(coil, LocalToWorld(COILS[i], angle_zero, pos, ang), ang) end
		-- the loaded torpedo in the tube, its nose out of the muzzle: its core dark until it charges
		if self:GetLoaded() then
			local s = c and 0 or 1
			if torp:GetSkin() ~= s then torp:SetSkin(s) end
			local wp, wa = LocalToWorld(WAIT_POS, WAIT_ANG, pos, ang)
			drawAt(torp, wp, wa)
		end
	end

	-- while it charges: a violet glow grows at the muzzle
	function ENT:DrawTranslucent()
		local c = self:SGCharge(CurTime())
		if not c then return end
		local p = self:LocalToWorld(Vector(28, 64, 0))
		local fl = 0.9 + math.random() * 0.15
		render.SetMaterial(GLOW)
		render.DrawSprite(p, (24 + 70 * c) * fl, (24 + 70 * c) * fl, cGlow)
		render.DrawSprite(p, (8 + 22 * c) * fl, (8 + 22 * c) * fl, cCore)
	end

	function ENT:OnRemove()
		for _, key in ipairs({ "SGCoilM", "SGTorpM" }) do
			if IsValid(self[key]) then self[key]:Remove() end
			self[key] = nil   -- (made anew if it is drawn again: a full update calls this too)
		end
	end
end
