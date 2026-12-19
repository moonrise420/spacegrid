-- SpaceGrid: the grapple harpoon (part o_harpoon). It belongs to its part of a hull (lua/spacegrid/sv_devices.lua makes
-- and removes it with the part) and rides on the ship. The head turns round the part's axis out of the hull, the tube
-- rises round the drum's axle (the aim math of lua/spacegrid/sh_weapons.lua); the bolt flies out of the tube on its
-- cable, grabs the first thing it meets that is not the own ship - a ship, a wreck, a prop - and holds that spot. The
-- cable is as long as it was at the grab; Reel shortens or lengthens it and the drum turns with it.
-- Pulling: what hangs on the cable is moved through its physics bodies (as StarCore's tractor beam moves things): a
-- loose prop is held at the cable's length and drawn in; a SpaceGrid ship is moved by its keel (its hull stays frozen,
-- sv_keel.lua), with the StarCore core welded to it. A parked ship (frozen) is driven while the cable is taut or the own
-- ship moves, and frozen again where it comes to rest; speeds are capped, ships are never spun.
-- No entity per bolt: the server flies it in the device's Think, the clients draw it from the networked start, way and time.
-- Wiremod: inputs Fire (shoot; again while hooked = let go), Vector / Entity (aim), Reel (1 = pull in, -1 = let out),
-- Release; outputs Hooked, Length (the cable out), Target. StarCore's fire control drives Fire and Vector like a gun's.
AddCSLuaFile()

ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "SpaceGrid Grapple Harpoon"
ENT.Author = "SpaceGrid"
ENT.Spawnable = false
ENT.DoNotDuplicate = true      -- a pasted hull makes its devices itself
ENT.PhysgunDisabled = true
ENT.SpaceGridDoor = true       -- for the build tool and the Remover it stands for its ship, as a door does
ENT.SGShipWeapon = true        -- handed to the ship's StarCore core with the guns (sv_flight.lua)
ENT.RenderGroup = RENDERGROUP_OPAQUE

-- the numbers of the models (section 6), in the form W.Barrel / W.AimAngles take: pivot = the drum's axle, muzzle = the
-- tube's mouth (gun space)
local K = {
	pivot = Vector(29, -8, 0), muzzles = { Vector(9.4, 44, 0) },
	yawSpeed = 90, pitchSpeed = 70, pitchMin = -5, pitchMax = 85,
}
local MDL_HEAD = "models/spacegrid/w_harpoon_head.mdl"
local MDL_TUBE = "models/spacegrid/w_harpoon_tube.mdl"
local MDL_DRUM = "models/spacegrid/w_harpoon_drum.mdl"
local MDL_BOLT = "models/spacegrid/w_harpoon_bolt.mdl"
local REST_TAIL = Vector(9.4, 20, 0)    -- the bolt's tail at rest (gun space); it points along gun +y
local CABLE_FROM = Vector(9.4, 18, 0)   -- where the cable leaves the drum, inside the tube (gun space)
local BOLT_LEN, BOLT_IN = 46, 12        -- the bolt's length; how deep its point goes into what it grabs
local DRUM_R = 9.4                      -- the wound cable's radius: the drum turns by length / 9.4 radians
local SPEED, BACK = 2500, 3000          -- the bolt out, and back on its cable (units a second)
local RANGE = 3000                      -- how far it flies; the longest cable
local REEL = 160                        -- reeling, units a second
local MIN_LEN = 90                      -- the shortest cable (the bolt stops before the mouth)
local PULL = 4                          -- pull speed per unit of cable stretched over its length ...
local PULL_MAX = 450                    -- ... and at most that much (units a second, on top of the own ship's speed)
local TOW_MAX = 2000                    -- nothing on the cable goes faster
local BREAK = 700                       -- stretched this much over its length (yanked away, held fast) the cable breaks
local ENERGY = 100                      -- what a shot costs (AGP's settings decide, see SGPay)
local BOUNDS = { Vector(-2, -75, -75), Vector(100, 75, 75) }

local REST, FLY, HOOKED, BACKS = 0, 1, 2, 3

function ENT:SetupDataTables()
	self:NetworkVar("Float", 0, "Yaw")
	self:NetworkVar("Float", 1, "Pitch")
	self:NetworkVar("Float", 2, "T0")      -- when the state began
	self:NetworkVar("Float", 3, "Len")     -- hooked: the cable's length; back: how far the bolt was when it turned back
	self:NetworkVar("Int", 0, "State")
	self:NetworkVar("Vector", 0, "From")   -- flying: the tail's start; back: where it turned back (world)
	self:NetworkVar("Vector", 1, "Dir")    -- flying: its way (world)
	self:NetworkVar("Vector", 2, "Anchor") -- hooked: the grabbed spot, in the target's space
	self:NetworkVar("Vector", 3, "ADir")   -- hooked: the bolt's way, in the target's space
	self:NetworkVar("Entity", 0, "Target")
end

function ENT:Initialize()
	self:EnableCustomCollisions(true)
	if SERVER then
		self:SetModel(MDL_HEAD)
		self:SetMoveType(MOVETYPE_NONE)
		self:SetSolid(SOLID_OBB)
		self:DrawShadow(false)
		-- (the head's room: the Wire tool and the Use key find it there; the part's own box is the solid one)
		self:SetCollisionBounds(Vector(0, -27, -27), Vector(45, 27, 27))
		self.SGInput = { Fire = 0, Reel = 0, Release = 0, Vector = nil, Entity = NULL }
		self.SGOut = {}
		if WireLib then
			self.Inputs = WireLib.CreateSpecialInputs(self, { "Fire", "Vector", "Entity", "Reel", "Release" }, { "NORMAL", "VECTOR", "ENTITY", "NORMAL", "NORMAL" })
			self.Outputs = WireLib.CreateSpecialOutputs(self, { "Hooked", "Length", "Target" }, { "NORMAL", "NORMAL", "ENTITY" })
		end
	end
	if CLIENT then self:SetRenderBounds(BOUNDS[1], BOUNDS[2]) end
end

-- (rays - the Use key's aim, the Wire tool's - do not see the plain box of an entity that rides on a ship: see
-- spacegrid_field.lua; no player or prop bumps into it, the part's own box is the solid one)
function ENT:TestCollision(start, delta, isbox, extents)
	if isbox then return end
	local mn, mx = self:GetCollisionBounds()
	return SpaceGrid.BoxHit(self, start, delta, isbox, extents, mn, mx)
end

-- the tube's pivot, its way, the mouth, the head's and the tube's angles
local function barrel(self, yaw, pitch)
	return SpaceGrid.Weapons.Barrel(K, self:GetPos(), self:GetAngles(), yaw, pitch, 1)
end

if SERVER then
	local BUBBLE = { shield = true, ship_shield = true, shield_core_buble = true }
	local NO_GRAB = { "^stargate_", "^dhd_", "ramp", "^func_", "^prop_door", "^prop_dynamic", "^env_", "^info_", "^trigger_", "^event_horizon", "^kawoosh" }

	local function topOf(e)
		local n = 0
		while IsValid(e:GetParent()) and n < 8 do e, n = e:GetParent(), n + 1 end
		return e
	end

	-- a thing of the own ship (its hull and what rides on it, its StarCore parts)
	function ENT:SGIsOwn(e)
		if not IsValid(e) then return false end
		if e == self then return true end
		local hull = self:GetParent()
		if IsValid(hull) and (topOf(e) == hull or e == hull.SGKeel) then return true end
		local W = SpaceGrid.Weapons
		local ship = W.ShipOf and W.ShipOf(self)
		return ship ~= nil and IsValid(ship) and W.ShipOf(e) == ship
	end

	-- a shield bubble made by the own ship's generator: the bolt goes out through it
	local function ownShield(self, e)
		if not BUBBLE[e:GetClass()] then return false end
		local gen = e.Parent
		if not IsValid(gen) then gen = e:GetParent() end
		if not IsValid(gen) then gen = e:GetOwner() end
		return IsValid(gen) and self:SGIsOwn(gen)
	end

	-- the first thing on the way from `from` to `to` that is not the own ship (shield-aware where Ascension Gates is)
	function ENT:SGTrace(from, to)
		local filter = self.SGFilter
		for _ = 1, 8 do
			local tr
			if StarGate and StarGate.Trace and StarGate.Trace.New then
				tr = StarGate.Trace:New(from, to - from, filter)
			else
				tr = util.TraceLine({ start = from, endpos = to, filter = filter, mask = MASK_SHOT })
			end
			if not tr or not tr.Hit then return nil end
			local e = tr.Entity
			if not IsValid(e) then return tr end
			if self:SGIsOwn(e) or ownShield(self, e) then
				filter[#filter + 1] = e
			elseif BUBBLE[e:GetClass()] and e.Hit and e:Hit(self, tr.HitPos, 1, (from - to):GetNormalized()) == false then
				filter[#filter + 1] = e   -- (another ship's shield that is down: through it)
			else
				return tr   -- (a shield that holds stops the bolt: it bounces off)
			end
		end
		return nil
	end

	function ENT:SGOwner()
		local hull = self:GetParent()
		local o = self.CPPIGetOwner and self:CPPIGetOwner()
		if not IsValid(o) and IsValid(hull) then o = hull.SGOwner end
		return o
	end

	-- what the bolt holds when it hits `e`: the ship's hull for a part of a SpaceGrid ship, the thing itself for a loose
	-- one; nil = it does not hold (the map, people, gates, what the map placed, someone else's prop without permission)
	function ENT:SGGrabOf(e)
		if not IsValid(e) or e:IsWorld() or e:IsPlayer() or e:IsNPC() or BUBBLE[e:GetClass()] then return nil end
		local top = topOf(e)
		-- (another player's ship only when the server allows it)
		local W = SpaceGrid.Weapons
		local ship = top.SpaceGridHull and top or (top.SpaceGridKeel and IsValid(top.SGHull) and top.SGHull)
			or (StarCore and StarCore.PartCore and IsValid(StarCore.PartCore[top]) and top) or nil
		if ship and not W.MayTouchShip(W.CV.harpoon, self:SGOwner(), ship) then return nil end
		if top.SpaceGridHull then return top end
		if top.SpaceGridKeel and IsValid(top.SGHull) then return top.SGHull end
		e = top
		if e:CreatedByMap() or e.GateSpawnerSpawned or e.IsStargate or e.IsDHD or e.IsRamp then return nil end
		local cls = e:GetClass()
		for _, pat in ipairs(NO_GRAB) do if cls:find(pat) then return nil end end
		if not IsValid(e:GetPhysicsObject()) then return nil end
		-- (someone else's loose prop: only with the physgun's permission, as the tractor beam; ships are fair game)
		local core = StarCore and StarCore.PartCore and StarCore.PartCore[e]
		local o = self:SGOwner()
		if not IsValid(core) and e.CPPICanPhysgun and IsValid(o) and o:IsPlayer() and e:CPPICanPhysgun(o) == false then return nil end
		return e
	end

	-- the bodies that move what hangs on the cable: a SpaceGrid ship's keel and what is welded to it (its StarCore
	-- core), a prop and what is constrained to it. Empty: it is held, not moved (a ship too big for its keel, or
	-- something tied to the own ship).
	function ENT:SGBodies(t)
		local list, seen = {}, {}
		local root = t
		if t.SpaceGridHull then
			if IsValid(t.SGKeel) then root = t.SGKeel
			elseif (t.SGPieces or 0) > 80 then return list end
		end
		local own = false
		local function add(e)
			if seen[e] or #list >= 48 then return end
			seen[e] = true
			if self:SGIsOwn(e) then own = true return end
			if (e.SpaceGridHull and e ~= root) or IsValid(e:GetParent()) or e:IsPlayer() or e:IsNPC() then return end
			local p = e:GetPhysicsObject()
			if IsValid(p) then list[#list + 1] = { e = e, p = p, frozen = not p:IsMotionEnabled() } end
		end
		add(root)
		for _, e in pairs(constraint.GetAllConstrainedEntities(root) or {}) do if IsValid(e) then add(e) end end
		if own then return {}, root end
		return list, root
	end

	function ENT:TriggerInput(name, value)
		if self.SGInput then self.SGInput[name] = value end
	end

	-- for StarCore (sv_combat.lua): the tube, its mouth and the way it points
	function ENT:StarCoreBarrel()
		local _, dir, mouth = barrel(self, self:GetYaw(), self:GetPitch())
		return self, mouth, dir
	end
	ENT.StarCoreShotSpeed = function() return SPEED end

	function ENT:SGSounds()
		local w = SpaceGrid.Sounds and SpaceGrid.Sounds.weapons
		return w and w[self:GetClass()]
	end

	function ENT:SGPay()
		if not SpaceGrid.Weapons.On() then return false end
		if StarGate and StarGate.WeaponEnergy then return StarGate.WeaponEnergy(self, ENERGY) ~= false end
		return true
	end

	local function goalOf(self)
		local inp = self.SGInput
		local e = inp.Entity
		if IsValid(e) then return e:LocalToWorld(e:OBBCenter()) end
		local v = inp.Vector
		if isvector(v) and not v:IsZero() then return v end
		return nil
	end

	-- a loop while something turns (the head: the guns' turn sound; the drum: the harpoon's reel); off a moment after
	local function loop(self, key, file, on, level, vol)
		if not file then return end
		local now = CurTime()
		local s = self[key]
		if on then
			self[key .. "Until"] = now + 0.15
			if not s then
				s = CreateSound(self, file)
				s:SetSoundLevel(level)
				s:PlayEx(vol, 100)
				self[key] = s
			end
		elseif s and now > (self[key .. "Until"] or 0) then
			s:Stop()
			self[key] = nil
		end
	end

	-- out goes the bolt
	function ENT:SGShoot(y, p)
		if not self:SGPay() then return end
		local pv, dir, mouth, _, gun = barrel(self, y, p)
		local tail = LocalToWorld(REST_TAIL, angle_zero, pv, gun)
		local hull = self:GetParent()
		self.SGFilter = { self, hull, IsValid(hull) and hull.SGKeel or nil }
		self.SGBolt = { pos = tail, dir = dir, flown = 0 }
		self:SetFrom(tail)
		self:SetDir(dir)
		self:SetT0(CurTime())
		self:SetState(FLY)
		local snd = self:SGSounds()
		if snd then SpaceGrid.Play(mouth, snd.fire, 80, 0.8) end
	end

	-- back to the tube on its cable, from where the bolt is (world)
	function ENT:SGBack(from)
		local pv, _, _, _, gun = barrel(self, self:GetYaw(), self:GetPitch())
		local rest = LocalToWorld(REST_TAIL, angle_zero, pv, gun)
		self.SGBolt = nil
		self:SetFrom(from)
		self:SetLen(from:Distance(rest))
		self:SetT0(CurTime())
		self:SetState(BACKS)
	end

	function ENT:SGFly()
		local b = self.SGBolt
		if not b then self:SetState(REST) return end
		local step = SPEED * FrameTime()
		local tip = b.pos + b.dir * BOLT_LEN
		local tr = self:SGTrace(tip, tip + b.dir * step)
		if tr then
			local e = tr.Entity
			local hold = IsValid(e) and self:SGGrabOf(e)
			if hold then
				self:SGHook(hold, tr.HitPos, b.dir)
			else
				self:SGBack(tr.HitPos - b.dir * BOLT_LEN)
			end
			return
		end
		b.pos = b.pos + b.dir * step
		b.flown = b.flown + step
		if b.flown >= RANGE then self:SGBack(b.pos) end
	end

	function ENT:SGHook(t, hitPos, dir)
		local now = CurTime()
		local _, _, mouth = barrel(self, self:GetYaw(), self:GetPitch())
		local len = math.Clamp(mouth:Distance(hitPos), MIN_LEN, RANGE)
		local bodies, root = self:SGBodies(t)
		self.SGHold = {
			ent = t, lp = t:WorldToLocal(hitPos), lastAt = hitPos, bodies = bodies, root = root, wreck = t.SGWreck == true,
			parked = bodies[1] ~= nil and bodies[1].frozen, asleep = bodies[1] ~= nil and bodies[1].frozen, still = now,
		}
		self.SGBolt = nil
		self.SGLen = len
		self.SGPosAt = self:GetPos()
		self:SetTarget(t)
		self:SetAnchor(self.SGHold.lp)
		local ld = WorldToLocal(dir, angle_zero, vector_origin, t:GetAngles())
		self:SetADir(ld)
		self:SetLen(len)
		self:SetT0(now)
		self:SetState(HOOKED)
		local snd = self:SGSounds()
		if snd then SpaceGrid.Play(hitPos, snd.grab, 80, 0.8) end
		local fx = EffectData()
		fx:SetOrigin(hitPos)
		fx:SetNormal(-dir)
		fx:SetMagnitude(1)
		util.Effect("MetalSpark", fx, true, true)
	end

	-- what was frozen at the grab is frozen again where it is
	local function freeze(h)
		for _, b in ipairs(h.bodies) do
			if b.frozen and IsValid(b.p) then
				b.p:SetVelocity(vector_origin)
				b.p:AddAngleVelocity(-b.p:GetAngleVelocity())
				b.p:EnableMotion(false)
			end
		end
	end

	-- let go (Release, Fire again) or the cable broke: the bolt comes back from where it held
	function ENT:SGLetGo()
		local h = self.SGHold
		local at = self:GetFrom()
		if h then
			if not h.asleep then freeze(h) end
			if IsValid(h.ent) then at = h.ent:LocalToWorld(h.lp) elseif h.lastAt then at = h.lastAt end
		end
		self.SGHold = nil
		self:SetTarget(NULL)
		local snd = self:SGSounds()
		if snd then SpaceGrid.Play(at, snd.release, 75, 0.7) end
		self:SGBack(at)
	end

	-- the StarCore core of what hangs on the cable, while its helm flies it (it is told the new speed, or it fights it)
	local function helmOf(h)
		local core = StarCore and StarCore.PartCore and (StarCore.PartCore[h.ent] or IsValid(h.root) and StarCore.PartCore[h.root])
		if not IsValid(core) and h.ent.SpaceGridHull and SpaceGrid.CoreOf then core = SpaceGrid.CoreOf(h.ent) end
		local helm = IsValid(core) and core.Helm
		return helm and helm.on and not helm.frozen and helm or nil
	end

	-- the pull, once a tick: what hangs on the cable is held at its length and follows the own ship
	function ENT:SGPull(h, anchor, mouth, dist, vOwn)
		local bodies = h.bodies
		if not bodies[1] then return end
		local first = bodies[1]
		if not IsValid(first.p) or (IsValid(h.root) and (h.root.SGHolds or 0) > 0) then return end   -- (a keel held for a rebuild)
		for _, b in ipairs(bodies) do
			if IsValid(b.e) and b.e:IsPlayerHolding() then return end   -- (in someone's physgun: his)
		end
		local excess = dist - self.SGLen
		local u = (mouth - anchor) / math.max(dist, 1)
		local want = math.Clamp(excess * PULL, 0, PULL_MAX)
		local dt = FrameTime()
		local now = CurTime()
		if h.parked then
			-- a parked thing (a ship standing in space, a frozen prop): driven while the cable is taut, and along with the
			-- own ship while the cable is nearly taut (the slacker, the less); frozen again where it came to rest
			local follow = math.Clamp(1 + excess / 40, 0, 1)
			local active = excess > 1 or (follow > 0 and vOwn:LengthSqr() > 25)
			if active then h.still = now end
			if h.asleep then
				if not active then return end
				h.asleep = false
				for _, b in ipairs(bodies) do if IsValid(b.p) then b.p:EnableMotion(true) b.p:Wake() end end
			elseif not active and now - h.still > 0.5 then
				h.asleep = true
				freeze(h)
				return
			end
			local v = vOwn * follow + u * want
			if v:LengthSqr() > TOW_MAX * TOW_MAX then v = v:GetNormalized() * TOW_MAX end
			local g = physenv.GetGravity() * dt
			for _, b in ipairs(bodies) do
				local p = b.p
				if IsValid(p) then
					p:SetVelocity(p:IsGravityEnabled() and v - g or v)
					p:AddAngleVelocity(-p:GetAngleVelocity())   -- (a towed ship never spins)
				end
			end
			local helm = helmOf(h)
			if helm then helm.vel = Vector(v.x, v.y, v.z) end
			return
		end
		-- a free thing: only the cable's pull, when it is taut; its own motion stays
		if excess <= 0 then return end
		local rel = first.p:GetVelocity() - vOwn
		local radial = rel:Dot(u)
		if radial >= want then return end
		local add = u * (want - radial)
		for _, b in ipairs(bodies) do
			local p = b.p
			if IsValid(p) then
				local v = p:GetVelocity() + add
				if v:LengthSqr() > TOW_MAX * TOW_MAX then v = v:GetNormalized() * TOW_MAX end
				p:SetVelocity(v)
				p:Wake()
			end
		end
		local helm = helmOf(h)
		if helm then
			local v = first.p:GetVelocity()
			helm.vel = Vector(v.x, v.y, v.z)
		end
	end

	function ENT:SGHolding(mouth, at)
		local h = self.SGHold
		if not h then self:SetState(REST) return end
		local t = h.ent
		-- the cable breaks when what it holds is gone or destroyed
		if not IsValid(t) or (t.SGWreck and not h.wreck) or (t:IsPlayer() or t:IsNPC()) then self:SGLetGo() return end
		-- (the ship was built on: its keel is a new body)
		if t.SpaceGridHull and IsValid(t.SGKeel) and h.root ~= t.SGKeel then
			h.bodies, h.root = self:SGBodies(t)
			h.parked = h.bodies[1] ~= nil and h.bodies[1].frozen
			h.asleep = h.parked
		end
		local dt = FrameTime()
		-- reeling
		local r = tonumber(self.SGInput.Reel) or 0
		local was = self.SGLen
		if r > 0 then self.SGLen = math.max(MIN_LEN, was - REEL * dt) elseif r < 0 then self.SGLen = math.min(RANGE, was + REEL * dt) end
		local reeling = self.SGLen ~= was
		if reeling then self:SetLen(self.SGLen) end
		local snd = self:SGSounds()
		loop(self, "SGReelLoop", snd and snd.reel, reeling, 65, 0.5)
		-- the own ship's motion where the harpoon stands (its turn too; not the tube's own turning)
		local last = self.SGPosAt or at
		local vOwn = (at - last) / math.max(dt, 0.001)
		if vOwn:LengthSqr() > TOW_MAX * TOW_MAX then vOwn = vector_origin end   -- (a jump: not a speed)
		self.SGPosAt = at
		local anchor = t:LocalToWorld(h.lp)
		h.lastAt = anchor
		local dist = anchor:Distance(mouth)
		if dist > self.SGLen + BREAK or dist > RANGE + BREAK then self:SGLetGo() return end
		self:SGPull(h, anchor, mouth, dist, vOwn)
	end

	function ENT:Think()
		local now = CurTime()
		local dt = FrameTime()
		local pos, base = self:GetPos(), self:GetAngles()
		local st = self:GetState()
		local inp = self.SGInput
		-- aim: at the grabbed spot while hooked, else where Wire / StarCore says
		local goal
		if st == HOOKED and self.SGHold and IsValid(self.SGHold.ent) then goal = self.SGHold.ent:LocalToWorld(self.SGHold.lp) else goal = goalOf(self) end
		local W = SpaceGrid.Weapons
		local y, p = self:GetYaw(), self:GetPitch()
		if goal then
			local gy, gp = W.AimAngles(K, pos, base, goal)
			gp = math.Clamp(gp, K.pitchMin, K.pitchMax)
			y = W.Approach(y, gy, K.yawSpeed * dt)
			p = W.Approach(p, gp, K.pitchSpeed * dt)
		end
		local turning = y ~= self:GetYaw() or p ~= self:GetPitch()
		if y ~= self:GetYaw() then self:SetYaw(y) end
		if p ~= self:GetPitch() then self:SetPitch(p) end
		loop(self, "SGTurnLoop", SpaceGrid.Sounds and SpaceGrid.Sounds.gun_turn, turning, 60, 0.35)
		-- the triggers: a press, not a hold (StarCore holds Fire while it engages)
		local fire = (tonumber(inp.Fire) or 0) ~= 0
		local fireNow = fire and not self.SGFireWas
		self.SGFireWas = fire
		local rel = (tonumber(inp.Release) or 0) ~= 0
		local relNow = rel and not self.SGRelWas
		self.SGRelWas = rel
		if st == REST then
			if fireNow then self:SGShoot(y, p) end
		elseif st == FLY then
			self:SGFly()
		elseif st == HOOKED then
			if relNow or (fireNow and now - self:GetT0() > 0.6) then
				self:SGLetGo()
			else
				local _, _, mouth = barrel(self, y, p)
				self:SGHolding(mouth, pos)
			end
		elseif st == BACKS then
			if now - self:GetT0() >= self:GetLen() / BACK then self:SetState(REST) end
		end
		if self.SGReelLoop and self:GetState() ~= HOOKED then self.SGReelLoop:Stop() self.SGReelLoop = nil end
		-- Wire
		if WireLib and self.Outputs then
			local o = self.SGOut
			local hooked = self:GetState() == HOOKED and 1 or 0
			local len = 0
			st = self:GetState()
			if st == HOOKED then len = self.SGLen or 0
			elseif st == FLY and self.SGBolt then len = self.SGBolt.flown
			elseif st == BACKS then len = math.max(self:GetLen() - BACK * (now - self:GetT0()), 0) end
			len = math.floor(len)
			local tgt = hooked == 1 and self:GetTarget() or NULL
			if o.hooked ~= hooked then o.hooked = hooked WireLib.TriggerOutput(self, "Hooked", hooked) end
			if o.len ~= len then o.len = len WireLib.TriggerOutput(self, "Length", len) end
			if o.tgt ~= tgt then o.tgt = tgt WireLib.TriggerOutput(self, "Target", tgt) end
		end
		self:NextThink(now)
		return true
	end

	function ENT:OnRemove()
		if self.SGHold and not self.SGHold.asleep then freeze(self.SGHold) end
		self.SGHold = nil
		for _, k in ipairs({ "SGTurnLoop", "SGReelLoop" }) do
			if self[k] then self[k]:Stop() self[k] = nil end
		end
	end
else
	local function drawAt(ent, pos, ang)
		ent:SetRenderOrigin(pos); ent:SetRenderAngles(ang)
		ent:InvalidateBoneCache(); ent:SetupBones(); ent:DrawModel()
	end

	local cable
	local function cableMaterial()
		if not cable then
			cable = CreateMaterial("spacegrid_harpoon_cable", "UnlitGeneric", { ["$basetexture"] = "models/spacegrid/sg_deck", ["$vertexcolor"] = "1" })
		end
		return cable
	end
	local CABLE_COLOR = Color(70, 70, 76)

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

	-- where the bolt's tail is and how it points, and how much cable is out; nil = in the tube
	function ENT:SGBoltAt(rest)
		local st = self:GetState()
		local now = CurTime()
		if st == FLY then
			local out = math.Clamp(SPEED * (now - self:GetT0()), 0, RANGE)
			local dir = self:GetDir()
			return self:GetFrom() + dir * out, dir, out
		elseif st == HOOKED then
			local t = self:GetTarget()
			if not IsValid(t) then return nil end
			local dir = LocalToWorld(self:GetADir(), angle_zero, vector_origin, t:GetAngles())
			return t:LocalToWorld(self:GetAnchor()) - dir * (BOLT_LEN - BOLT_IN), dir, self:GetLen()
		elseif st == BACKS then
			local v = self:GetFrom() - rest
			local l = v:Length()
			local left = math.min(self:GetLen() - BACK * (now - self:GetT0()), l)
			if left <= 0.5 or l < 1 then return nil end
			local dir = v / l
			return rest + dir * left, dir, left
		end
	end

	-- the bolt and its cable can be far out: the bounds reach them, or the game leaves the harpoon undrawn
	function ENT:Think()
		local st = self:GetState()
		if st == REST then
			if self.SGWide then self.SGWide = nil self:SetRenderBounds(BOUNDS[1], BOUNDS[2]) end
			return
		end
		local pv, _, _, _, gun = barrel(self, self:GetYaw(), self:GetPitch())
		local tail = self:SGBoltAt(LocalToWorld(REST_TAIL, angle_zero, pv, gun))
		if not tail then return end
		local pos = self:GetPos()
		local lo = Vector(math.min(pos.x, tail.x) - 120, math.min(pos.y, tail.y) - 120, math.min(pos.z, tail.z) - 120)
		local hi = Vector(math.max(pos.x, tail.x) + 120, math.max(pos.y, tail.y) + 120, math.max(pos.z, tail.z) + 120)
		self:SetRenderBoundsWS(lo, hi)
		self.SGWide = true
	end

	function ENT:Draw()
		local tube, drum, bolt = model(self, "SGTube", MDL_TUBE), model(self, "SGDrum", MDL_DRUM), model(self, "SGBoltM", MDL_BOLT)
		if not (tube and drum and bolt) then return end
		-- smooth between the server's ticks
		local ft = math.min(FrameTime() * 12, 1)
		self.SGY = self.SGY and math.NormalizeAngle(self.SGY + math.NormalizeAngle(self:GetYaw() - self.SGY) * ft) or self:GetYaw()
		self.SGP = self.SGP and (self.SGP + (self:GetPitch() - self.SGP) * ft) or self:GetPitch()
		local pos = self:GetPos()
		local pv, _, _, head, gun = barrel(self, self.SGY, self.SGP)
		local rest = LocalToWorld(REST_TAIL, angle_zero, pv, gun)
		local tail, dir, out = self:SGBoltAt(rest)
		-- the drum turns with the cable paid out or reeled in
		local da = Angle(head.p, head.y, head.r)
		da:RotateAroundAxis(da:Up(), math.deg((out or 0) / DRUM_R) % 360)
		drawAt(self, pos, head)
		drawAt(tube, pv, gun)
		drawAt(drum, pv, da)
		if tail then
			drawAt(bolt, tail, dir:Angle())
			local from = LocalToWorld(CABLE_FROM, angle_zero, pv, gun)
			render.SetMaterial(cableMaterial())
			render.DrawBeam(from, tail, 1.6, 0, from:Distance(tail) / 32, CABLE_COLOR)
		else
			local _, ra = LocalToWorld(vector_origin, Angle(0, 90, 0), vector_origin, gun)   -- (its +x along the tube's +y)
			drawAt(bolt, rest, ra)
		end
		self:SetRenderOrigin(); self:SetRenderAngles()
	end

	function ENT:OnRemove()
		for _, k in ipairs({ "SGTube", "SGDrum", "SGBoltM" }) do
			if IsValid(self[k]) then self[k]:Remove() end
		end
	end
end
