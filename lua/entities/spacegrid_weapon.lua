-- SpaceGrid: a gun's turning head and barrels (the base of spacegrid_gun_pulse, _twin, _rail, _pulse_s, _pulse_l,
-- _railbat, _pd). It belongs to a part of a hull (lua/spacegrid/sv_devices.lua makes and removes it with the part) and
-- rides on the ship; its kind's data and the aiming and the shots are in lua/spacegrid/sh_weapons.lua.
-- Wiremod: inputs Fire, Active, Vector, Entity (as StarCore drives ship weapons: a ship's pilot and gunners fire it);
-- outputs Ready, Shots, Yaw, Pitch, Aim (where the barrels point now, 1 = on the goal). The point defence has its own
-- (spacegrid_gun_pd.lua).
-- A kind with `charge` (the rail battery) charges each barrel on its own: they fire in turn, each only when charged;
-- with `guns` each barrel is a model of its own and kicks back on its own; `light`/`lights` show the charged barrels.
AddCSLuaFile()

ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "SpaceGrid Gun"
ENT.Author = "SpaceGrid"
ENT.Spawnable = false
ENT.DoNotDuplicate = true      -- a pasted hull makes its devices itself
ENT.PhysgunDisabled = true
ENT.SpaceGridDoor = true       -- for the build tool and the Remover it stands for its ship, as a door does
ENT.RenderGroup = RENDERGROUP_OPAQUE

function ENT:SetupDataTables()
	self:NetworkVar("Float", 0, "Yaw")
	self:NetworkVar("Float", 1, "Pitch")
	self:NetworkVar("Float", 2, "LastShot")
	self:NetworkVar("Int", 0, "ShotBarrel")
	self:NetworkVar("Int", 1, "Charged")       -- (a kind with charge: bit i-1 = barrel i is charged)
	self:NetworkVar("Entity", 0, "Target")     -- (the point defence: what it shoots at)
	self:NetworkVar("Bool", 0, "Off")          -- (the point defence: switched off by Wire)
end

function ENT:SGKind() return SpaceGrid.Weapons.Kinds[self:GetClass()] end

function ENT:Initialize()
	local k = self:SGKind()
	self:EnableCustomCollisions(true)
	if SERVER then
		self:SetModel(k and k.head or "models/spacegrid/door_leaf_s.mdl")
		self:SetMoveType(MOVETYPE_NONE)
		self:SetSolid(SOLID_OBB)
		self:DrawShadow(false)
		-- (the head's room: the Wire tool and the Use key find the gun there; shots are stopped by the part's own box)
		if k and k.box then
			self:SetCollisionBounds(k.box[1], k.box[2])
		else
			self:SetCollisionBounds(Vector(0, -24, -24), Vector(34, 24, 24))
		end
		self.SGInput = { Fire = 0, Active = 1, Vector = nil, Entity = NULL }
		self.SGNext, self.SGShots, self.SGBarrel = 0, 0, 0
		if k and k.charge then
			-- every barrel charged at the start
			self.SGReadyAt = {}
			for i = 1, #k.muzzles do self.SGReadyAt[i] = 0 end
			self.SGMask = 2 ^ #k.muzzles - 1
			self:SetCharged(self.SGMask)
		end
		self:SGWire()
	end
	if CLIENT and k then self:SetRenderBounds(k.bounds[1], k.bounds[2]) end
end

-- the Wire inputs and outputs (the point defence has others: spacegrid_gun_pd.lua)
function ENT:SGWire()
	if not WireLib then return end
	self.Inputs = WireLib.CreateSpecialInputs(self, { "Fire", "Active", "Vector", "Entity" }, { "NORMAL", "NORMAL", "VECTOR", "ENTITY" })
	self.Outputs = WireLib.CreateOutputs(self, { "Ready", "Shots", "Yaw", "Pitch", "Aim" })
	WireLib.TriggerOutput(self, "Ready", 1)
end

-- (rays - the Use key's aim, the Wire tool's - do not see the plain box of an entity that rides on a ship: see
-- spacegrid_field.lua)
function ENT:TestCollision(start, delta, isbox, extents)
	if isbox then return end   -- (no player or prop bumps into it: the part's own box is the solid one)
	local mn, mx = self:GetCollisionBounds()
	return SpaceGrid.BoxHit(self, start, delta, isbox, extents, mn, mx)
end

if SERVER then
	function ENT:TriggerInput(name, value)
		if self.SGInput then self.SGInput[name] = value end
	end

	-- for StarCore (sv_combat.lua): the barrel, the muzzle and the way it points - it holds fire while the barrel still
	-- turns toward the aim, or while the shot would go into the own ship
	function ENT:StarCoreBarrel()
		local k = self:SGKind()
		if not k then return nil end
		local _, dir, mouth = SpaceGrid.Weapons.Barrel(k, self:GetPos(), self:GetAngles(), self:GetYaw(), self:GetPitch(), 1)
		return self, mouth, dir
	end
	ENT.StarCoreShotSpeed = function(self) local k = self:SGKind() return k and k.speed end

	local function goalOf(self, k)
		local inp = self.SGInput
		if (tonumber(inp.Active) or 0) == 0 then return nil end
		local e = inp.Entity
		if IsValid(e) then
			-- a moving target: where it will be when the shot gets there
			local pos = e:LocalToWorld(e:OBBCenter())
			local aim = pos
			for _ = 1, 2 do aim = pos + e:GetVelocity() * (self:GetPos():Distance(aim) / k.speed) end
			return aim
		end
		local v = inp.Vector
		if isvector(v) and not v:IsZero() then return v end
		return nil
	end

	function ENT:Think()
		local k = self:SGKind()
		if not k then return end
		local dt = FrameTime()
		local pos, base = self:GetPos(), self:GetAngles()
		local goal = goalOf(self, k)
		local gy, gp = 0, 0
		if goal then gy, gp = SpaceGrid.Weapons.AimAngles(k, pos, base, goal) end
		gp = math.Clamp(gp, k.pitchMin, k.pitchMax)
		local y = SpaceGrid.Weapons.Approach(self:GetYaw(), gy, k.yawSpeed * dt)
		local p = SpaceGrid.Weapons.Approach(self:GetPitch(), gp, k.pitchSpeed * dt)
		local turning = y ~= self:GetYaw() or p ~= self:GetPitch()
		if y ~= self:GetYaw() then self:SetYaw(y) end
		if p ~= self:GetPitch() then self:SetPitch(p) end
		self:SGTurnSound(turning)
		local on = goal and math.abs(math.NormalizeAngle(gy - y)) < 2 and math.abs(gp - p) < 2
		-- fire: along the barrel, wherever it points now (a hand on the trigger is a hand on the trigger)
		local now = CurTime()
		local ready = now >= self.SGNext
		local charge = self.SGReadyAt
		if charge then
			-- barrels that charge on their own: the next in turn must be charged; the lights show which are
			local mask = 0
			for i = 1, #charge do if now >= charge[i] then mask = mask + 2 ^ (i - 1) end end
			if mask ~= self.SGMask then self.SGMask = mask self:SetCharged(mask) end
			ready = ready and now >= charge[self.SGBarrel % #k.muzzles + 1]
		end
		if (tonumber(self.SGInput.Fire) or 0) ~= 0 and ready and self:SGPay(k) then
			self.SGBarrel = self.SGBarrel % #k.muzzles + 1
			local _, dir, mouth = SpaceGrid.Weapons.Barrel(k, pos, base, y, p, self.SGBarrel)
			SpaceGrid.Weapons.Fire(self, k, mouth, dir)
			self.SGNext = now + k.interval
			if charge then
				charge[self.SGBarrel] = now + k.charge
				self.SGMask = self.SGMask - 2 ^ (self.SGBarrel - 1)
				self:SetCharged(self.SGMask)
			end
			self.SGShots = self.SGShots + 1
			self:SetLastShot(now)
			self:SetShotBarrel(self.SGBarrel)
			local snd = self:SGSounds()
			if snd then SpaceGrid.Play(mouth, (snd.fire2 and self.SGShots % 2 == 0) and snd.fire2 or snd.fire, 85, 0.8) end
			ready = false
			self.SGCharging = true
		elseif ready and self.SGCharging then
			-- ready again after a shot (the rail cannon's "charged")
			self.SGCharging = nil
			local snd = self:SGSounds()
			if snd and snd.charged and k.interval >= 1 then SpaceGrid.Play(self, snd.charged, 70, 0.6) end
		end
		if WireLib and self.Outputs then
			WireLib.TriggerOutput(self, "Ready", ready and 1 or 0)
			WireLib.TriggerOutput(self, "Shots", self.SGShots)
			WireLib.TriggerOutput(self, "Yaw", y)
			WireLib.TriggerOutput(self, "Pitch", p)
			WireLib.TriggerOutput(self, "Aim", on and 1 or 0)
		end
		self:NextThink(now)
		return true
	end

	function ENT:SGSounds()
		local w = SpaceGrid.Sounds and SpaceGrid.Sounds.weapons
		return w and w[self:GetClass()]
	end

	-- a quiet loop while the head turns, gone a moment after it stops
	function ENT:SGTurnSound(turning)
		local file = SpaceGrid.Sounds and SpaceGrid.Sounds.gun_turn
		if not file then return end
		local now = CurTime()
		if turning then
			self.SGTurnUntil = now + 0.15
			if not self.SGTurnLoop then
				self.SGTurnLoop = CreateSound(self, file)
				self.SGTurnLoop:SetSoundLevel(60)
				self.SGTurnLoop:PlayEx(0.35, 100)
			end
		elseif self.SGTurnLoop and now > (self.SGTurnUntil or 0) then
			self.SGTurnLoop:Stop()
			self.SGTurnLoop = nil
		end
	end

	function ENT:OnRemove()
		if self.SGTurnLoop then self.SGTurnLoop:Stop() self.SGTurnLoop = nil end
	end

	-- what a shot costs: Ascension Gates' settings decide ("Weapons use energy", "Weapons use the ship's power"):
	-- StarGate.WeaponEnergy pays from what the ship holds when the gun is part of a StarCore ship; else it is free
	function ENT:SGPay(k)
		if not SpaceGrid.Weapons.On() then return false end
		if StarGate and StarGate.WeaponEnergy then return StarGate.WeaponEnergy(self, k.energy) ~= false end
		return true
	end
else
	local function drawAt(ent, pos, ang)
		ent:SetRenderOrigin(pos); ent:SetRenderAngles(ang)
		ent:InvalidateBoneCache(); ent:SetupBones(); ent:DrawModel()
	end

	-- a kind whose barrels are models of their own (the rail battery): each kicks back when it fires, the lights of the
	-- charged ones lit
	local function drawBarrels(self, k)
		local models = self.SGGuns
		if not models or not IsValid(models[1]) then
			models = {}
			for i, mdl in ipairs(k.guns) do
				local m = ClientsideModel(mdl, RENDERGROUP_OPAQUE)
				if not IsValid(m) then
					for _, o in ipairs(models) do o:Remove() end
					return
				end
				m:SetNoDraw(true)
				models[i] = m
			end
			if k.light then
				local l = ClientsideModel(k.light, RENDERGROUP_OPAQUE)
				if IsValid(l) then l:SetNoDraw(true) self.SGLight = l end
			end
			self.SGGuns, self.SGKick = models, {}
		end
		local ft = math.min(FrameTime() * 12, 1)
		self.SGY = self.SGY and math.NormalizeAngle(self.SGY + math.NormalizeAngle(self:GetYaw() - self.SGY) * ft) or self:GetYaw()
		self.SGP = self.SGP and (self.SGP + (self:GetPitch() - self.SGP) * ft) or self:GetPitch()
		local pos, base = self:GetPos(), self:GetAngles()
		local pv, dir, _, head, ga = SpaceGrid.Weapons.Barrel(k, pos, base, self.SGY, self.SGP, 1)
		-- which barrel fired when (the server says the last shot and its barrel; they come one after another)
		local last = self:GetLastShot()
		if last ~= self.SGSeen then
			self.SGSeen = last
			self.SGKick[self:GetShotBarrel()] = last
		end
		local now, rt = CurTime(), k.recoilTime or 0.25
		drawAt(self, pos, head)
		for i, m in ipairs(models) do
			local since = now - (self.SGKick[i] or -99)
			local kick = since >= 0 and since < rt and k.recoil * (1 - since / rt) ^ 2 or 0
			drawAt(m, pv - dir * kick, ga)
		end
		local light = self.SGLight
		if IsValid(light) then
			local mask = self:GetCharged()
			for i, lp in ipairs(k.lights) do
				if bit.band(mask, 2 ^ (i - 1)) ~= 0 then drawAt(light, LocalToWorld(lp, angle_zero, pos, head), head) end
			end
		end
		self:SetRenderOrigin(); self:SetRenderAngles()
	end

	function ENT:Draw()
		local k = self:SGKind()
		if not k then return end
		if k.guns then return drawBarrels(self, k) end
		local gun = self.SGGun
		if not IsValid(gun) then
			gun = ClientsideModel(k.gun, RENDERGROUP_OPAQUE)
			if not IsValid(gun) then return end
			gun:SetNoDraw(true)
			self.SGGun = gun
		end
		-- smooth between the server's ticks
		local ft = math.min(FrameTime() * 12, 1)
		self.SGY = self.SGY and math.NormalizeAngle(self.SGY + math.NormalizeAngle(self:GetYaw() - self.SGY) * ft) or self:GetYaw()
		self.SGP = self.SGP and (self.SGP + (self:GetPitch() - self.SGP) * ft) or self:GetPitch()
		local pos, base = self:GetPos(), self:GetAngles()
		local pv, dir, _, head, ga = SpaceGrid.Weapons.Barrel(k, pos, base, self.SGY, self.SGP, 1)
		-- the recoil: the barrels kick back along themselves and come forward again
		local since = CurTime() - self:GetLastShot()
		local kick = since >= 0 and since < 0.25 and k.recoil * (1 - since / 0.25) ^ 2 or 0
		drawAt(self, pos, head)
		drawAt(gun, pv - dir * kick, ga)
		self:SetRenderOrigin(); self:SetRenderAngles()
	end

	function ENT:OnRemove()
		if IsValid(self.SGGun) then self.SGGun:Remove() end
		for _, m in ipairs(self.SGGuns or {}) do if IsValid(m) then m:Remove() end end
		if IsValid(self.SGLight) then self.SGLight:Remove() end
		self.SGGuns, self.SGLight = nil, nil   -- (made anew if it is drawn again: a full update calls this too)
	end
end
