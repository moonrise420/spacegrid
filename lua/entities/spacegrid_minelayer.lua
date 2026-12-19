-- SpaceGrid: the mine layer (part o_minelayer) - a magazine box on a roof, wall or underside cell with a round chute
-- along the part's +y (the builder turns the part so that the chute looks backwards). It belongs to a part of a hull
-- (lua/spacegrid/sv_devices.lua makes and removes it with the part) and rides on the ship; the mines are entities of
-- their own (spacegrid_mine.lua): they float where they were dropped and blow up when another player's ship, a player
-- or an NPC comes near.
-- Fire (a pulse: one mine; held: one every 1.2 s): the chute's two doors swing open, the red arming lamp lights, the
-- mine slides out and stays behind the ship; Fire let go, the doors shut. The magazine holds 4 (the four "mines left"
-- lamps on top) and takes one more every 10 s. Fired by StarCore (a pilot, a gunner, the fire control: Fire not
-- wired) it drops only while the target or the crosshair's point lies behind, on the chute's side - firing forward
-- fires the guns, not the mines; a wired Fire always drops.
-- Wiremod: inputs Fire, Entity, Vector (only for that check); outputs Mines (in the magazine), Ready, Dropped (so far),
-- Out (this layer's mines still floating).
AddCSLuaFile()

ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "SpaceGrid Mine Layer"
ENT.Author = "SpaceGrid"
ENT.Spawnable = false
ENT.DoNotDuplicate = true      -- a pasted hull makes its devices itself
ENT.PhysgunDisabled = true
ENT.SpaceGridDoor = true       -- for the build tool and the Remover it stands for its ship, as a door does
ENT.RenderGroup = RENDERGROUP_OPAQUE
ENT.SGShipWeapon = true        -- (sv_flight.lua giveGuns: StarCore's weapon)
ENT.StarCoreGuided = true      -- (no line to the target needed: the mines stay where they are dropped)

-- the numbers of the models (section 2), in part space
local DOOR_MODEL = "models/spacegrid/w_minelayer_door.mdl"
local LAMP_MODEL = "models/spacegrid/w_minelayer_light.mdl"
local ARM_MODEL = "models/spacegrid/w_minelayer_arm.mdl"
local MINE_MODEL = "models/spacegrid/w_mine.mdl"
local HINGE_A, HINGE_B = Vector(29, 52, 27), Vector(29, 52, -27)
local LAMPS = { Vector(66.3, -28, 0), Vector(66.3, -21, 0), Vector(66.3, -14, 0), Vector(66.3, -7, 0) }
local ARM_POS = Vector(58, 27.3, 0)
-- (a mine waiting in the chute, with the part's angles. - at y 42 its spikes, 20.3 out along y, reached y 62 and the shut
-- leaves lie at y 51-53. At 30 its tips end at 50.3, inside)
local WAIT_POS = Vector(29, 30, 0)
local MOUTH = Vector(29, 51, 0)
local MAG = 4                  -- mines in the magazine
local REFILL = 10              -- seconds for one more
local INTERVAL = 1.2           -- seconds between two drops (Fire held)
local DOOR_TIME = 0.35         -- seconds for the doors to swing open or shut
local DOOR_DEG = 105
local PUSH = 140               -- units a second the mine leaves the chute with (it slows down and floats)
local ENERGY = 300             -- what a mine costs (Ascension Gates' settings decide whether it costs anything)
local BEHIND = 0.3             -- (fired by StarCore: the target within about 70 degrees of the chute's axis)

function ENT:SetupDataTables()
	self:NetworkVar("Bool", 0, "Open")
	self:NetworkVar("Float", 0, "DoorT")        -- when the doors last began to move
	self:NetworkVar("Float", 1, "DoorFrom")     -- how far open they were then (0..1)
	self:NetworkVar("Float", 2, "LastDrop")
	self:NetworkVar("Int", 0, "Mines")          -- in the magazine
end

-- how far open the doors are now: 0 shut .. 1 open
function ENT:SGDoor(now)
	local d = ((now or CurTime()) - self:GetDoorT()) / DOOR_TIME
	if self:GetOpen() then return math.min(1, self:GetDoorFrom() + d) end
	return math.max(0, self:GetDoorFrom() - d)
end

-- the chute's axis in the world (the part's +y)
function ENT:SGChute()
	return self:LocalToWorldAngles(Angle(0, 90, 0)):Forward()
end

function ENT:Initialize()
	self:EnableCustomCollisions(true)
	if SERVER then
		self:SetModel(DOOR_MODEL)
		self:SetMoveType(MOVETYPE_NONE)
		self:SetSolid(SOLID_OBB)
		self:DrawShadow(false)
		-- (the box's room: the Wire tool and the Use key find it there; the part's own box is the solid one)
		self:SetCollisionBounds(Vector(0, -52, -42), Vector(66, 51, 42))
		self.SGInput = { Fire = 0, Vector = nil, Entity = NULL }
		self.SGNext, self.SGDropped, self.SGQueue = 0, 0, 0
		self:SetMines(MAG)
		self:SetDoorT(0)
		self:SetDoorFrom(0)
		if WireLib then
			self.Inputs = WireLib.CreateSpecialInputs(self, { "Fire", "Entity", "Vector" }, { "NORMAL", "ENTITY", "VECTOR" })
			self.Outputs = WireLib.CreateOutputs(self, { "Mines", "Ready", "Dropped", "Out" })
			WireLib.TriggerOutput(self, "Mines", MAG)
			WireLib.TriggerOutput(self, "Ready", 1)
		end
	end
	if CLIENT then self:SetRenderBounds(Vector(-2, -58, -56), Vector(70, 82, 56)) end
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
		if name == "Fire" and (tonumber(value) or 0) ~= 0 then self.SGQueue = 1 end   -- (a one-tick pulse drops one too)
		self:NextThink(CurTime())
	end

	-- for StarCore (sv_combat.lua): the "barrel" = the chute's mouth and its axis (StarCoreGuided: no aim check)
	function ENT:StarCoreBarrel()
		return self, self:LocalToWorld(MOUTH), self:SGChute()
	end
	ENT.StarCoreShotSpeed = function() return PUSH end

	-- may it drop now: a wired Fire always; fired by StarCore only when the target or the point lies behind (chute side)
	function ENT:SGAimOk()
		if wired(self, "Fire") then return true end
		local inp = self.SGInput
		local goal
		if IsValid(inp.Entity) then
			goal = inp.Entity:LocalToWorld(inp.Entity:OBBCenter())
		elseif isvector(inp.Vector) and not inp.Vector:IsZero() then
			goal = inp.Vector
		end
		if not goal then return true end
		local d = goal - self:LocalToWorld(MOUTH)
		if d:LengthSqr() < 1 then return true end
		d:Normalize()
		return d:Dot(self:SGChute()) >= BEHIND
	end

	function ENT:SGSounds()
		local w = SpaceGrid.Sounds and SpaceGrid.Sounds.weapons
		return w and w[self:GetClass()]
	end

	function ENT:SGSetOpen(on)
		if self:GetOpen() == on then return end
		local now = CurTime()
		self:SetDoorFrom(self:SGDoor(now))
		self:SetDoorT(now)
		self:SetOpen(on)
		local snd = self:SGSounds()
		if snd and snd.door then SpaceGrid.Play(self, snd.door, 70, 0.6) end
	end

	function ENT:SGPay()
		if not SpaceGrid.Weapons.On() then return false end
		if StarGate and StarGate.WeaponEnergy then return StarGate.WeaponEnergy(self, ENERGY) ~= false end
		return true
	end

	function ENT:SGDrop(now)
		local hull = self:GetParent()
		local owner = IsValid(hull) and hull.SGOwner
		if not IsValid(owner) then owner = self.CPPIGetOwner and self:CPPIGetOwner() end
		-- a little spread each time (a field, not a stack: from a ship at rest every mine would stop in the same spot,
		-- one inside the other)
		local ch, out = self:SGChute(), self:GetForward()
		local vel = ch * PUSH * math.Rand(0.8, 1.2) + out * math.Rand(-10, 30) + ch:Cross(out) * math.Rand(-30, 30)
		local m = SpaceGrid.Mine and SpaceGrid.Mine.Drop and SpaceGrid.Mine.Drop(self, self:LocalToWorld(WAIT_POS), self:GetAngles(),
			vel, { hull = hull, ship = shipOf(self) or hull, owner = IsValid(owner) and owner or nil })
		local snd = self:SGSounds()
		if snd and snd.drop then SpaceGrid.Play(self:LocalToWorld(MOUTH), snd.drop, 75, 0.7) end
		self.SGDropped = self.SGDropped + 1
		self:SetLastDrop(now)
		self:SetMines(self:GetMines() - 1)
		if not self.SGRefillAt then self.SGRefillAt = now + REFILL end
		return m
	end

	-- this layer's mines still floating
	function ENT:SGOut()
		local n = 0
		for _, m in ipairs(SpaceGrid.Mine and SpaceGrid.Mine.Live or {}) do
			if IsValid(m) and not m.SGDead and m.SGLayer == self then n = n + 1 end
		end
		return n
	end

	function ENT:Think()
		local now = CurTime()
		local fire = (tonumber(self.SGInput.Fire) or 0) ~= 0
		-- the magazine refills, one at a time
		if self.SGRefillAt and now >= self.SGRefillAt then
			self:SetMines(math.min(MAG, self:GetMines() + 1))
			self.SGRefillAt = self:GetMines() < MAG and now + REFILL or nil
		end
		local want = (fire or self.SGQueue > 0) and self:GetMines() > 0 and self:SGAimOk()
		if not want then self.SGQueue = 0 end
		if want then
			self:SGSetOpen(true)
			if self:SGDoor(now) >= 1 and now >= self.SGNext then
				if self:SGPay() then
					self:SGDrop(now)
					self.SGNext = now + INTERVAL
				else
					self.SGNext = now + 0.5   -- (no energy, or the weapons are off: again in a moment)
				end
				self.SGQueue = 0
			end
		elseif not self.SGStayOpen and self:GetOpen() and now - self:GetLastDrop() > 0.6 then
			self:SGSetOpen(false)
		end
		if WireLib and self.Outputs then
			local mines = self:GetMines()
			if mines ~= self.SGOutMines then
				self.SGOutMines = mines
				WireLib.TriggerOutput(self, "Mines", mines)
				WireLib.TriggerOutput(self, "Ready", mines > 0 and 1 or 0)
			end
			if self.SGDropped ~= self.SGOutDropped then
				self.SGOutDropped = self.SGDropped
				WireLib.TriggerOutput(self, "Dropped", self.SGDropped)
			end
			if now >= (self.SGOutAt or 0) then
				self.SGOutAt = now + 1
				local out = self:SGOut()
				if out ~= self.SGOutN then self.SGOutN = out WireLib.TriggerOutput(self, "Out", out) end
			end
		end
		-- every tick while something happens, else 5 times a second (an input wakes it at once)
		local moving = self:SGDoor(now) ~= (self:GetOpen() and 1 or 0)
		local busy = want or moving or (self:GetOpen() and not self.SGStayOpen)
		self:NextThink(busy and now or now + 0.2)
		return true
	end

	-- Ascension Gates: a ship weapon - its mines' blasts never count on its own ship (stargate/server/ship_weapons.lua)
	local function register()
		if StarGate and StarGate.ShipWeapons then StarGate.ShipWeapons.spacegrid_minelayer = true end
	end
	hook.Add("InitPostEntity", "SpaceGrid.MineLayerAGP", register)
	timer.Simple(0, register)
else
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

	-- the doors' angles in part space, open by f (0..1). Each turns round its hinge (its own x); its leaf (its -z) swings
	-- from lying across the chute's mouth out along the chute (+y) and away from the axis (contract.md: open 105 deg,
	-- A points (0, 0.966, 0.259), B (0, 0.966, -0.259)). B is A turned 180 deg round the part's y.
	local function doorAngles(f)
		local e = f * f * (3 - 2 * f)
		local a = math.rad(DOOR_DEG * e)
		local c, s = math.cos(a), math.sin(a)
		local A = Vector(1, 0, 0):AngleEx(Vector(0, -s, c))
		local B = Vector(-1, 0, 0):AngleEx(Vector(0, -s, -c))
		return A, B
	end

	function ENT:Draw()
		local door, lamp, arm, mine = model(self, "SGDoorM", DOOR_MODEL), model(self, "SGLampM", LAMP_MODEL),
			model(self, "SGArmM", ARM_MODEL), model(self, "SGMineM", MINE_MODEL)
		if not (door and lamp and arm and mine) then return end
		local now = CurTime()
		local f = self:SGDoor(now)
		if f ~= self.SGF then
			self.SGF = f
			self.SGDA, self.SGDB = doorAngles(f)
		end
		local pos, ang = self:GetPos(), self:GetAngles()
		local wp, wa = LocalToWorld(HINGE_A, self.SGDA, pos, ang)
		drawAt(door, wp, wa)
		wp, wa = LocalToWorld(HINGE_B, self.SGDB, pos, ang)
		drawAt(door, wp, wa)
		-- "mines left": one lamp per mine in the magazine
		local n = self:GetMines()
		for i = 1, math.min(n, #LAMPS) do drawAt(lamp, LocalToWorld(LAMPS[i], angle_zero, pos, ang), ang) end
		-- the red arming lamp while the doors are open (a mine goes out)
		if f > 0 then drawAt(arm, LocalToWorld(ARM_POS, angle_zero, pos, ang), ang) end
		-- the next mine waiting in the chute (a moment after a drop it has slid down into place)
		if n > 0 and now - self:GetLastDrop() > 0.7 then
			drawAt(mine, LocalToWorld(WAIT_POS, angle_zero, pos, ang), ang)
		end
	end

	function ENT:OnRemove()
		for _, key in ipairs({ "SGDoorM", "SGLampM", "SGArmM", "SGMineM" }) do
			if IsValid(self[key]) then self[key]:Remove() end
			self[key] = nil   -- (made anew if it is drawn again: a full update calls this too)
		end
	end
end
