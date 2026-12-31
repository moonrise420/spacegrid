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

	-- The cable's way: straight while nothing is between drum and bolt; else bent once round what is in the way (the
	-- own hull when the load hangs under the ship, another ship, a prop; round a hull with as many bends as it needs) -, a test showed it straight through
	-- the hull. Looked for every 0.1 s: from where the straight line hits, out to the sides square to the cable,
	-- the nearest point from which both halves are clear, then drawn in close to that edge.
	-- SpaceGrid hulls: on the client a line trace goes through them (: the cable still straight through the
	-- hull with the trace alone), so the line is also tried against each hull's collision boxes - the same pieces its
	-- body is made of (SpaceGrid.StateCollision), each as its box in hull space, kept until the hull changes. 1
	-- unit smaller all round: a cable along a wall does not count as through it.
	local hullList, hullListAt = {}, 0
	local function hullBoxes(h)
		local st = h.SG
		if not (st and st.count and st.count > 0) then return {} end
		local key = (h.GetSGRev and h:GetSGRev() or 0) .. ":" .. st.count .. ":" .. (st.cuts and #st.cuts or 0)
		if h.SGCableKey == key then return h.SGCableBoxes end
		local list, flat = {}, {}
		for i, pts in ipairs((SpaceGrid.StateCollision(st))) do
			local mn, mx = Vector(pts[1]), Vector(pts[1])
			for _, v in ipairs(pts) do
				mn.x, mn.y, mn.z = math.min(mn.x, v.x), math.min(mn.y, v.y), math.min(mn.z, v.z)
				mx.x, mx.y, mx.z = math.max(mx.x, v.x), math.max(mx.y, v.y), math.max(mx.z, v.z)
			end
			list[i] = { mn + Vector(1, 1, 1), mx - Vector(1, 1, 1) }
			local n = i * 6
			flat[n - 5], flat[n - 4], flat[n - 3], flat[n - 2], flat[n - 1], flat[n] = mn.x + 1, mn.y + 1, mn.z + 1, mx.x - 1, mx.y - 1, mx.z - 1
		end
		-- (the box round the big pieces: walls, floors, roofs - without what stands on the hull)
		local mn, mx
		for _, bx in ipairs(list) do
			local v = bx[2] - bx[1]
			if math.max(v.x, v.y, v.z) >= 100 then
				mn, mx = mn or Vector(bx[1]), mx or Vector(bx[2])
				mn.x, mn.y, mn.z = math.min(mn.x, bx[1].x), math.min(mn.y, bx[1].y), math.min(mn.z, bx[1].z)
				mx.x, mx.y, mx.z = math.max(mx.x, bx[2].x), math.max(mx.y, bx[2].y), math.max(mx.z, bx[2].z)
			end
		end
		list.body = mn and { mn, mx }
		list.flat = flat   -- (the same as plain numbers: a big ship has a thousand pieces, see boxesHit)
		h.SGCableKey, h.SGCableBoxes = key, list
		return list
	end
	local function inBox(q, mn, mx)
		return q.x > mn.x and q.x < mx.x and q.y > mn.y and q.y < mx.y and q.z > mn.z and q.z < mx.z
	end
	-- set by bend: the pieces that never count (the harpoon's own mount), and what a line trace leaves out - what is
	-- skipped and all hulls: those are looked at by their boxes alone (the trace saw the mount, the boxes did not, and
	-- the cable went the long way round the ship; a test)
	local ignored, traceSkip = {}, {}
	-- is the place x, y, z (hull space) inside one of the boxes
	local function inBoxes(list, x, y, z)
		local f = list.flat
		for n = 1, #list do
			local k = n * 6
			if x > f[k - 5] and x < f[k - 2] and y > f[k - 4] and y < f[k - 1] and z > f[k - 3] and z < f[k] and not ignored[list[n]] then return true end
		end
		return false
	end
	-- is q inside one of a hull's boxes
	local function hullInside(q, skip)
		for _, h in ipairs(hullList) do
			if IsValid(h) and h.SGMins and not (skip and table.HasValue(skip, h)) then
				local lq = WorldToLocal(q, angle_zero, h:GetPos(), h:GetAngles())
				if inBox(lq, h.SGMins, h.SGMaxs) and inBoxes(hullBoxes(h), lq.x, lq.y, lq.z) then return true end
			end
		end
		return false
	end
	-- the boxes the line o..o+d (hull space) goes through: with out all of them, added to it; returns the nearest and
	-- where on the line. A box the line starts in does not count.
	local function boxesHit(list, o, d, out, h)
		local f = list.flat
		local ox, oy, oz = o.x, o.y, o.z
		local ix, iy, iz = 1 / (d.x ~= 0 and d.x or 1e-9), 1 / (d.y ~= 0 and d.y or 1e-9), 1 / (d.z ~= 0 and d.z or 1e-9)
		local min, max = math.min, math.max
		local best, bt
		for n = 1, #list do
			local k = n * 6
			local x0, y0, z0, x1, y1, z1 = f[k - 5], f[k - 4], f[k - 3], f[k - 2], f[k - 1], f[k]
			local ax, bx, ay, by, az, bz = (x0 - ox) * ix, (x1 - ox) * ix, (y0 - oy) * iy, (y1 - oy) * iy, (z0 - oz) * iz, (z1 - oz) * iz
			local t0 = max(min(ax, bx), min(ay, by), min(az, bz))
			local t1 = min(max(ax, bx), max(ay, by), max(az, bz))
			if t0 <= t1 and t0 >= 0 and t0 <= 1 and not ignored[list[n]] then
				if out then out[#out + 1] = { h, list[n][1], list[n][2] } end
				if not bt or t0 < bt then best, bt = list[n], t0 end
			end
		end
		return best, bt
	end
	-- the nearest place where a..b enters a hull's box (out: every box on the way, { hull, mn, mx })
	local function hullHit(a, b, skip, out)
		local now = RealTime()
		if now - hullListAt > 1 then hullListAt, hullList = now, ents.FindByClass("spacegrid_hull") end
		local bf, bh
		for _, h in ipairs(hullList) do
			if IsValid(h) and h.SGMins and not (skip and table.HasValue(skip, h)) then
				local pos, ang = h:GetPos(), h:GetAngles()
				local la = WorldToLocal(a, angle_zero, pos, ang)
				local ld = WorldToLocal(b, angle_zero, pos, ang) - la
				if inBox(la, h.SGMins, h.SGMaxs) or util.IntersectRayWithOBB(la, ld, vector_origin, angle_zero, h.SGMins, h.SGMaxs) then
					local hit, t = boxesHit(hullBoxes(h), la, ld, out, h)
					if hit and (not bf or t < bf) then bf, bh = t, h end
				end
			end
		end
		return bf and a + (b - a) * bf, bh
	end
	SpaceGrid.CableHullHit = hullHit   --
	--
	local function clear(a, b, skip, exact)
		local near = exact and 0.01 or 100
		local tr = util.TraceLine({ start = a, endpos = b, mask = MASK_SOLID, filter = traceSkip })
		if tr.StartSolid then
			-- (the drum sits inside its own mount's box on the hull - a debug run,: every way counted as blocked at its
			-- start. Out of that first, if it is left within 40 units)
			-- (FractionLeftSolid is not given for an entity's box: stepped out, 4 units at a time)
			local dir = (b - a):GetNormalized()
			local a0 = a
			for k = 1, 10 do
				a = a0 + dir * (4 * k)
				tr = util.TraceLine({ start = a, endpos = b, mask = MASK_SOLID, filter = traceSkip })
				if not tr.StartSolid then break end
			end
			if tr.StartSolid then return false, tr end
		end
		if tr.Hit and tr.HitPos:DistToSqr(b) >= near then return false, tr end   -- (within 10 of its end: what the bolt holds)
		local hp = hullHit(a, b, skip)
		if hp and hp:DistToSqr(b) >= near then return false, { HitPos = hp } end
		return true, tr
	end
	-- the way round the hulls between start and b, as the list of its bends: always over the edges of the pieces that
	-- are in the way (5 units out), the shortest first, up to 4 bends (over the roof's edge, then under the floor's).
	-- (Not the edges of the ship's whole outline: that one is as high as the harpoon on the roof, and the cable bent up
	-- into the air)
	local AX = { "x", "y", "z" }
	local function around(start, b, skip)
		local open, seen, tests = { { at = start, n = 0, l = 0, est = start:Distance(b) } }, {}, 0
		while tests < 120 do
			local bi
			for i, o in ipairs(open) do if not bi or o.est < open[bi].est then bi = i end end
			if not bi then return nil end
			local o = table.remove(open, bi)
			tests = tests + 1
			if not o.from or clear(o.from.at, o.at, skip, true) then
				if o.from and clear(o.at, b, skip) then
					local w = {}
					while o.from do table.insert(w, 1, o.at) o = o.from end
					-- (a bend that is not needed goes)
					for n = #w - 1, 1, -1 do
						if clear(w[n - 1] or start, w[n + 1], skip, true) then table.remove(w, n) end
					end
					return w
				end
				if o.n < 4 then
					local on = {}
					hullHit(o.at, b, skip, on)
					local had = {}
					for n = 1, #on do
						local h = on[n][1]
						local bd = not had[h] and hullBoxes(h).body
						had[h] = true
						if bd then on[#on + 1] = { h, bd[1], bd[2] } end
					end
					for _, x in ipairs(on) do
						local list, pos, ang = hullBoxes(x[1]), x[1]:GetPos(), x[1]:GetAngles()
						local lo, hi = x[2], x[3]
						local ls = WorldToLocal(o.at, angle_zero, pos, ang)
						local v = WorldToLocal(b, angle_zero, pos, ang) - ls
						local vv = v:LengthSqr()
						for a = 1, 3 do   -- (the 4 edges along each axis)
							local A, I, J = AX[a], AX[a % 3 + 1], AX[(a + 1) % 3 + 1]
							for e = 0, 3 do
								local si, sj = e % 2 == 0 and -1 or 1, e < 2 and -1 or 1
								local ei, ej = si < 0 and lo[I] or hi[I], sj < 0 and lo[J] or hi[J]
								-- the place along the edge nearest the line
								local q = Vector()
								q[I], q[J], q[A] = ei + si * 5, ej + sj * 5, lo[A]
								local w = q - ls
								local den, B = vv - v[A] * v[A], v[A]
								local t = den > 1e-6 and (B * v:Dot(w) - vv * w[A]) / den or (hi[A] - lo[A]) / 2
								q[A] = lo[A] + math.Clamp(t, 0, hi[A] - lo[A])
								-- (an edge of the ship, not one where two pieces meet flush: free beside both of its faces)
								local function free(di, dj)
									local p = Vector(q)
									p[I], p[J] = ei + si * di, ej + sj * dj
									return not inBoxes(list, p.x, p.y, p.z)
								end
								if free(5, 5) and free(5, -3) and free(-3, 5) then
									q = LocalToWorld(q, angle_zero, pos, ang)
									local step = o.at:Distance(q)
									local key = math.floor(q.x / 16) .. " " .. math.floor(q.y / 16) .. " " .. math.floor(q.z / 16)
									-- (a place reached before on a shorter way: no use)
									if step > 1 and not (seen[key] and seen[key] <= o.l + step + 0.1) then
										seen[key] = o.l + step
										open[#open + 1] = { at = q, from = o, n = o.n + 1, l = o.l + step, est = o.l + step + q:Distance(b) * 1.3 }   -- (1.3: rather on from what is nearer the end - a third of the tries on a wide ship)
									end
								end
							end
						end
					end
				end
			end
		end
		return nil
	end
	-- the list of the cable's bends, nil = straight. dir: the bolt's way from its tail at b; the second answer is how far
	-- along the bolt the cable's end was found free
	local function bend(a, b, skip, up, dir)
		local d = b - a
		local len = d:Length()
		if len < 40 then return nil end
		d:Div(len)
		local start = a + d * 6   -- (out of the tube first)
		-- (its own mount, the piece the drum sits in or on, is nothing to go round)
		ignored = {}
		if RealTime() - hullListAt > 1 then hullListAt, hullList = RealTime(), ents.FindByClass("spacegrid_hull") end
		traceSkip = {}
		for _, e in ipairs(skip) do traceSkip[#traceSkip + 1] = e end
		for _, h in ipairs(hullList) do
			traceSkip[#traceSkip + 1] = h
			if IsValid(h) and h.SGMins then
				for _, k in ipairs({ 0, 14 }) do
					local la = WorldToLocal(a - (up or vector_origin) * k, angle_zero, h:GetPos(), h:GetAngles())
					if inBox(la, h.SGMins, h.SGMaxs) then
						for _, bx in ipairs(hullBoxes(h)) do if inBox(la, bx[1], bx[2]) then ignored[bx] = true end end
					end
				end
			end
		end
		-- (the drum sits a little inside the hull's collision where the gun stands on it - a test,: then every way from
		-- it counted as blocked, and the cable went straight through the hull. The search starts above the mount,
		-- along the gun's up, where it is free)
		if up then
			for k = 0, 12 do
				local s0 = start + up * (4 * k)
				local t0 = util.TraceLine({ start = s0, endpos = s0 + up, mask = MASK_SOLID, filter = traceSkip })
				if not t0.StartSolid and not hullInside(s0, skip) then start = s0 break end
			end
		end
		-- (a load dragged over the ground, or right under the hull: the bolt's tail dips into it, and every way counted as
		-- blocked at its end, the cable went straight through the ship - tests. The search ends at the first free place
		-- along the bolt then, else just above the ground)
		local function free(q)
			return not util.TraceLine({ start = q, endpos = q + Vector(0, 0, 1), mask = MASK_SOLID, filter = traceSkip }).StartSolid and not hullInside(q, skip)
		end
		local along
		if not free(b) then
			local b1
			for k = 1, dir and 14 or 0 do
				if free(b + dir * (4 * k)) then b1, along = b + dir * (4 * k), 4 * k break end
			end
			for k = 1, b1 and 0 or 12 do
				if free(b + Vector(0, 0, 4 * k)) then b1 = b + Vector(0, 0, 4 * k) break end
			end
			b = b1 or b
		end
		local ok, tr = clear(start, b, skip)
		if ok then return nil, along end
		-- a hull in the way: over the edges of its pieces (see around)
		local w = around(start, b, skip)
		if w then return w, along end
		local p = tr.HitPos
		local u = d:Cross(Vector(0, 0, 1))
		if u:LengthSqr() < 0.01 then u = d:Cross(Vector(1, 0, 0)) end
		u:Normalize()
		local v = d:Cross(u)
		local best, bl
		for k = 0, 7 do
			local w = k * math.pi / 4
			local off = u * math.cos(w) + v * math.sin(w)
			local lo = 0
			for step = 1, 12 do
				local r = step * step * 6 + 8
				local q = p + off * r
				if clear(start, q, skip, true) and clear(q, b, skip) then
					-- drawn in close to the edge: halved between the last blocked and the first clear distance
					local hi = r
					for _ = 1, 5 do
						local mid = (lo + hi) * 0.5
						local m = p + off * mid
						if clear(start, m, skip, true) and clear(m, b, skip) then hi = mid else lo = mid end
					end
					q = p + off * (hi + 3)
					local l = a:Distance(q) + q:Distance(b)
					if not bl or l < bl then best, bl = q, l end
					break
				end
				lo = r
			end
		end
		-- (a way round far out of sight - a cable shooting up into the sky and back - is no way: then the line stays
		-- straight)
		if best and bl > len * 1.6 + 200 then return nil, along end
		return best and { best }, along
	end

	SpaceGrid.CableWay = bend   --

	local function wayLen(at, w, b)
		local l = 0
		for _, q in ipairs(w) do l, at = l + at:Distance(q), q end
		return l + at:Distance(b)
	end
	-- a cable stays on its side of the hull: a new way that leaves the harpoon elsewhere is taken only when the old one is
	-- blocked or more than 15 % longer (with the load under the ship it hopped from side to side)
	local function steady(self, a, b, w)
		local hull, old = self:GetParent(), self.SGBendRel
		if not w or not IsValid(hull) then self.SGBendRel = nil return w end
		if old and old.hull == hull then
			local o = {}
			for n, lp in ipairs(old) do o[n] = hull:LocalToWorld(lp) end
			if o[1]:DistToSqr(w[1]) > 60 * 60 and wayLen(a, o, b) < wayLen(a, w, b) * 1.15 then
				local at, ok = a, true
				for n = 1, #o do
					-- (the first stretch comes out of the harpoon's own mount, bend knows it as free)
					if n > 1 and not clear(at, o[n], nil, true) then ok = false break end
					at = o[n]
				end
				if ok and clear(at, b) then return o end
			end
		end
		local rel = { hull = hull }
		for n, q in ipairs(w) do rel[n] = hull:WorldToLocal(q) end
		self.SGBendRel = rel
		return w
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
		for _, q in ipairs(self.SGBend or {}) do   -- (the cable's bends round something in the way)
			lo = Vector(math.min(lo.x, q.x - 20), math.min(lo.y, q.y - 20), math.min(lo.z, q.z - 20))
			hi = Vector(math.max(hi.x, q.x + 20), math.max(hi.y, q.y + 20), math.max(hi.z, q.z + 20))
		end
		self:SetRenderBoundsWS(lo, hi)
		self.SGWide = true
	end

	function ENT:Draw()
		local tube, drum, bolt = model(self, "SGTube", MDL_TUBE), model(self, "SGDrum", MDL_DRUM), model(self, "SGBoltM", MDL_BOLT)
		if not (tube and drum and bolt) then return end
		-- smooth between the server's ticks
		local ft = math.min(FrameTime() * 12, 1)
		local pos = self:GetPos()
		local yaw, pitch = self:GetYaw(), self:GetPitch()
		-- (a cable round the hull: the tube points where the cable leaves it, at the first bend - it stood with its back to
		-- its own cable when the load hung behind an edge)
		if self.SGBend and self:GetState() == HOOKED then
			yaw, pitch = SpaceGrid.Weapons.AimAngles(K, pos, self:GetAngles(), self.SGBend[1])
			pitch = math.Clamp(pitch, K.pitchMin, K.pitchMax)
		end
		self.SGY = self.SGY and math.NormalizeAngle(self.SGY + math.NormalizeAngle(yaw - self.SGY) * ft) or yaw
		self.SGP = self.SGP and (self.SGP + (pitch - self.SGP) * ft) or pitch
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
			local now = RealTime()
			-- (the way is looked for from the middle of the head, which stays where it is while the tube turns)
			-- (a device's forward is the way out of the hull: up, on a roof)
			local mid = pos + self:GetForward() * K.pivot.x
			-- (again when an end moved more than 2 units, at most every 0.1 s; at least every 0.5 s for what moves round it)
			local moved = not self.SGBendA or self.SGBendA:DistToSqr(mid) > 4 or self.SGBendB:DistToSqr(tail) > 4
			if not self.SGBendAt or (moved and now - self.SGBendAt > 0.1) or now - self.SGBendAt > 0.5 then
				self.SGBendAt, self.SGBendA, self.SGBendB = now, Vector(mid), Vector(tail)
				-- (what the bolt holds is no obstacle: the cable ends in it)
				local held = self:GetState() == HOOKED and self:GetTarget() or nil
				local t = SysTime()
				self.SGBend, self.SGBendIn = bend(mid, tail, { self, LocalPlayer(), IsValid(held) and held or nil }, self:GetForward(), dir)
				self.SGBend = steady(self, mid, tail + dir * (self.SGBendIn or 0), self.SGBend)
				-- (a long search is not repeated every 0.1 s: at most 2 % of the time)
				self.SGBendAt = now + math.min((SysTime() - t) * 50 - 0.1, 0.4)
			end
			render.SetMaterial(cableMaterial())
			local at, l = from, 0
			local function piece(q)
				local n = l + at:Distance(q)
				render.DrawBeam(at, q, 1.6, l / 32, n / 32, CABLE_COLOR)
				at, l = q, n
			end
			for _, q in ipairs(self.SGBend or {}) do piece(q) end
			piece(tail + dir * (self.SGBendIn or 0))   -- (its end at the first bit of the bolt that is out of the hull)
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
