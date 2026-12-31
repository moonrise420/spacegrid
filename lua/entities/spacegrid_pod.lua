-- SpaceGrid: an escape pod - the capsule (one seat), the lifeboat (four seats) or the drop pod (two seats). The pod docks
-- (spacegrid_pod_dock.lua, parts o_pod_capsule / o_pod_lifeboat / o_pod_drop) make them: docked, the pod rides in its
-- dock (parented, no body of its own; the dock answers the Use key and the Wire tool for it).
-- Its seats are real vehicle seats (unseen, parented to the pod): who sits in one sits in the pod, docked or flying.
-- Launched (spacegrid_pod_dock.lua SGRelease): the pod gets its own body, leaves its dock along the dock's outward
-- way with the ship's speed and more, its drive burns a few seconds (the lifeboat first drifts sideways out of its
-- jaws), then it coasts. In space (no gravity where it is) it slowly brakes to a stop and floats. On a planet it comes
-- down gently: the capsule nose up on its drive, the lifeboat level on its skids, both at a slow sink; the drop pod
-- falls heat shield first with its four armour slabs open as air brakes and fires its braking jets just before the
-- ground. Landed upright on the map's ground it stays there (frozen); its sitters get up beside it.
-- For its first second (the lifeboat two) the pod does not touch its own ship (the physics' no-collide link).
-- Its sitters take no knocks or falls while they sit; launched because the ship was destroyed, nothing harms them for
-- a few seconds (spacegrid_pod_dock.lua). A flown pod belongs to the ship's owner (undo removes it) and goes away by
-- itself after some minutes without anybody in it (spacegrid_pod_despawn).
-- The view from its seats (client, below): docked from the window, flying from behind the pod; F switches.
AddCSLuaFile()

ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "SpaceGrid Escape Pod"
ENT.Author = "SpaceGrid"
ENT.Spawnable = false
ENT.DoNotDuplicate = true
ENT.DisableDuplicator = true
ENT.RenderGroup = RENDERGROUP_BOTH
ENT.SGPodBody = true

SpaceGrid.Pod = SpaceGrid.Pod or {}
local P = SpaceGrid.Pod
local DOCKED, BOOST, FLY, LANDED = 0, 1, 2, 3
P.DOCKED, P.BOOST, P.FLY, P.LANDED = DOCKED, BOOST, FLY, LANDED

-- The three pods (section 4). Pod space: the model's own. dock, dockAng: where the pod sits in its dock
--  (dock space = part space); out: the way out of the dock (dock space) seats: the seat's middle, the way its sitter
--  faces (f) and his up (u), pod space v0: the speed it leaves the dock with;
--  drift: seconds before the drive lights; burnDir, accel, burn: the drive flames: the drives' nozzle mouths and
--  radii (flames toward pod -x, while the drive burns; the capsule's also while it brakes its sink); steer: the
--  lifeboat's steering jets (with its drives, smaller); jets: the drop pod's retro rockets (flames forward and out
--  past the heat shield's rim, dir) - concepts_ /contract_models.md section 1 way: the middle of the hatch way on the
--  dock's wall (dock space): the inside hatch (spacegrid_pod_dock.lua) up: the pod's axis that points up while
--  it comes down on a planet; descent: its sink speed there (the drop pod: its fall speed with the slabs open);
--  brake, touch: the drop pod's braking jets and its speed on the ground free: seconds it does not touch its
--  own ship; eye: the window view (just past the nose: the pods have no inside - from within the model one saw loose bits
--  of its shell); mid, cam: the camera from behind rays: the dock's box for the Use key and the
--  Wire tool (dock space: from just inside the wall to the pod's front) solid: the docked pod's own boxes (dock
--  space): a player stands on it and walks against it (spacegrid_pod_dock.lua) level: its window view keeps level and
--  turns freely (the drop pod's sitters look across it: with their own view one saw the armour slabs from within, and
--  a pod on a side wall was seen lying on its side)
local X, Z = Vector(1, 0, 0), Vector(0, 0, 1)
-- (the drop pod's retro rockets: canted 21.8 deg outwards on the diagonals)
local function retro(sy, sz)
	return { pos = Vector(80.07, 33.68 * sy, 33.68 * sz), dir = Vector(0.9285, 0.2626 * sy, 0.2626 * sz), r = 6.5 }
end
P.Kinds = {
	capsule = {
		model = "models/spacegrid/pod_capsule.mdl", mass = 75,
		dock = Vector(5, 0, 0), dockAng = Angle(0, 0, 0), out = Vector(1, 0, 0), way = Vector(0, 0, 0),
		seats = { { pos = Vector(40, 0, -10), f = X, u = Z } },
		v0 = 260, drift = 0, burnDir = X, accel = 750, burn = 2.4,
		flames = { { pos = Vector(10, 20.15, 20.15), r = 6.3 }, { pos = Vector(10, -20.15, 20.15), r = 6.3 },
			{ pos = Vector(10, -20.15, -20.15), r = 6.3 }, { pos = Vector(10, 20.15, -20.15), r = 6.3 } },
		up = X, descent = 140,
		free = 1.0, eye = Vector(92, 0, 0), mid = Vector(40, 0, 0), cam = 240,
		rays = { Vector(-10, -44, -44), Vector(94, 44, 44) },
		solid = { { Vector(12, -22, -22), Vector(78, 22, 22) }, { Vector(78, -14, -14), Vector(91, 14, 14) } },
	},
	lifeboat = {
		model = "models/spacegrid/pod_lifeboat.mdl", mass = 295,
		dock = Vector(44.5, 64, 0), dockAng = Angle(0, 90, 0), out = Vector(1, 0, 0), way = Vector(0, 60, 0),
		seats = {
			{ pos = Vector(12, 13, -16), f = X, u = Z }, { pos = Vector(12, -13, -16), f = X, u = Z },
			{ pos = Vector(-26, 13, -16), f = X, u = Z }, { pos = Vector(-26, -13, -16), f = X, u = Z },
		},
		v0 = 220, drift = 0.9, burnDir = X, accel = 600, burn = 3.0,
		flames = { { pos = Vector(-97, 15.5, 0), r = 13 }, { pos = Vector(-97, -15.5, 0), r = 13 } },
		steer = { { pos = Vector(-88, 0, 19), r = 3.6 }, { pos = Vector(-88, 0, -19), r = 3.6 } },
		up = Z, descent = 140,
		free = 2.0, eye = Vector(94, 0, 8), mid = Vector(0, 0, 0), cam = 400,
		-- (the stern reaches 11 further, to pod x -97 = dock y -33; its engine block is narrower)
		rays = { Vector(-10, -37, -47), Vector(80, 150, 47) },
		solid = { { Vector(12, -18, -31), Vector(77, 104, 29) }, { Vector(12, 104, -31), Vector(77, 146, 6) },
			{ Vector(15, -33, -15), Vector(74, -18, 15) } },
	},
	drop = {
		model = "models/spacegrid/pod_drop.mdl", mass = 385,
		dock = Vector(16, 0, 0), dockAng = Angle(0, 0, 0), out = Vector(1, 0, 0), way = Vector(0, 0, 0),
		-- (upright when it stands: their backs to the hull's side of the pod, heads to the hatch)
		seats = { { pos = Vector(44, 13, 0), f = Z, u = -X }, { pos = Vector(44, -13, 0), f = Z, u = -X } },
		v0 = 320, drift = 0, burnDir = X, accel = 500, burn = 0.8,
		flames = { { pos = Vector(1, 21.92, 21.92), r = 4.6 }, { pos = Vector(1, -21.92, 21.92), r = 4.6 },
			{ pos = Vector(1, -21.92, -21.92), r = 4.6 }, { pos = Vector(1, 21.92, -21.92), r = 4.6 } },
		jets = { retro(1, 1), retro(-1, 1), retro(-1, -1), retro(1, -1) },
		up = -X, descent = 900, brake = 1100, touch = 70, slabs = true,
		free = 1.0, eye = Vector(144, 0, 0), level = true, mid = Vector(55, 0, 0), cam = 330,
		rays = { Vector(-10, -54, -54), Vector(140, 54, 54) },
		solid = { { Vector(14, -32, -32), Vector(56, 32, 32) }, { Vector(56, -41, -41), Vector(104, 41, 41) },
			{ Vector(104, -26, -26), Vector(122, 26, 26) }, { Vector(122, -10, -10), Vector(135, 10, 10) } },
	},
}
for k, K in pairs(P.Kinds) do K.kind = k end

-- the drop pod's slabs (pod space): hinge, the way the slab's outside faces when shut; open 32 degrees
P.SLAB_MODEL = "models/spacegrid/pod_drop_slab.mdl"
P.SLABS = {
	{ Vector(26, 0, 32.61), Vector(0, 0, 1) }, { Vector(26, -32.61, 0), Vector(0, -1, 0) },
	{ Vector(26, 0, -32.61), Vector(0, 0, -1) }, { Vector(26, 32.61, 0), Vector(0, 1, 0) },
}
P.SLAB_DEG, P.SLAB_T = 32, 0.6

-- a hinged piece's angles (its part's or pod's space): its arm along x when shut, turned `deg` toward n round its
-- own y (n = its own +z when shut)
function P.Swing(n, deg)
	local a = math.rad(deg)
	local c, s = math.cos(a), math.sin(a)
	local f = Vector(c, 0, 0) + n * s
	local u = Vector(-s, 0, 0) + n * c
	return f:AngleEx(u)
end

function P.KindOf(e)
	return P.Kinds[e.GetKind and e:GetKind() or ""] or P.Kinds.capsule
end

function ENT:SetupDataTables()
	self:NetworkVar("String", 0, "Kind")
	self:NetworkVar("Int", 0, "State")
	self:NetworkVar("Float", 0, "LaunchAt")
	self:NetworkVar("Float", 1, "SlabAt")      -- when the drop pod's slabs began to open (0: shut)
	self:NetworkVar("Bool", 0, "Brake")        -- braking jets (drop pod) / the drive braking the sink (capsule)
end

if SERVER then
	local cvDespawn = CreateConVar("spacegrid_pod_despawn", "300", FCVAR_ARCHIVE, "SpaceGrid: seconds a launched escape pod stays without anybody in it", 0, 36000)
	P.cvDespawn = cvDespawn
	P.Live = P.Live or {}   -- the launched pods

	function ENT:Initialize()
		local kind = P.Kinds[self.SGKind or ""] and self.SGKind or "capsule"
		local K = P.Kinds[kind]
		self:SetKind(kind)
		self:SetModel(K.model)
		self:SetMoveType(MOVETYPE_NONE)
		self:SetSolid(SOLID_NONE)
		self:DrawShadow(false)
		self:SetUseType(SIMPLE_USE)
		self:SetState(DOCKED)
		self.PhysgunDisabled = true
		self.SGSeats = {}
		for _, sd in ipairs(K.seats) do
			local s = ents.Create("prop_vehicle_prisoner_pod")
			if IsValid(s) then
				s:SetModel("models/nova/airboat_seat.mdl")
				s:SetKeyValue("vehiclescript", "scripts/vehicles/prisoner_pod.txt")
				s:SetKeyValue("limitview", "0")
				-- (the seat model looks a quarter turn away from where its sitter looks, as SpaceGrid's seats)
				s:SetPos(self:LocalToWorld(sd.pos))
				s:SetAngles(self:LocalToWorldAngles(sd.f:Cross(sd.u):AngleEx(sd.u)))
				s:Spawn()
				s:Activate()
				s:SetParent(self)
				s:SetNoDraw(true)
				s:SetNotSolid(true)
				s:DrawShadow(false)
				s:SetThirdPersonMode(false)
				s.SGPod = self
				s.StarCoreRolePreset = "passenger"   -- (never a ship's helm)
				s.DoNotDuplicate = true
				s.PhysgunDisabled = true
				s:SetNWBool("SGPod", true)
				s:SetNWEntity("SGPodEnt", self)
				self:DeleteOnRemove(s)
				self.SGSeats[#self.SGSeats + 1] = s
			end
		end
	end

	function ENT:SGSeated()
		local n = 0
		for _, s in ipairs(self.SGSeats or {}) do
			if IsValid(s) and IsValid(s:GetDriver()) then n = n + 1 end
		end
		return n
	end

	-- a player sits down on the first free seat; true when he did
	function ENT:SGBoard(ply)
		if not (IsValid(ply) and ply:IsPlayer() and ply:Alive()) or ply:InVehicle() then return false end
		for _, s in ipairs(self.SGSeats or {}) do
			if IsValid(s) and not IsValid(s:GetDriver()) then
				ply:EnterVehicle(s)
				return ply:GetVehicle() == s
			end
		end
		return false
	end

	-- E on a launched pod (from outside): get in. (Docked, the dock takes the Use key.)
	function ENT:Use(ply)
		if self:GetState() == DOCKED then
			local d = self.SGDock
			if IsValid(d) and d.Use then d:Use(ply, ply, USE_ON, 1) end
			return
		end
		if CurTime() < (self.SGUseNext or 0) then return end
		self.SGUseNext = CurTime() + 0.4
		self:SGBoard(ply)
	end

	-- the ship's speed where the dock is (the hull rides on its keel: the keel's body moves)
	local function shipVel(hull)
		if not IsValid(hull) then return Vector(0, 0, 0) end
		local body = IsValid(hull.SGKeel) and hull.SGKeel or hull
		local p = body:GetPhysicsObject()
		if IsValid(p) and p:IsMotionEnabled() then return p:GetVelocity() end
		return hull:GetVelocity()
	end

	-- out of the dock: its own body, the ship's speed plus v0 along the dock's way out
	function ENT:SGRelease(dock)
		local K = P.KindOf(self)
		local now = CurTime()
		local hull = IsValid(dock) and dock:GetParent() or nil
		local pos, ang = self:GetPos(), self:GetAngles()
		local out = IsValid(dock) and (dock:LocalToWorld(K.out) - dock:GetPos()) or self:GetForward()
		local vel = shipVel(hull)
		self:SetParent(nil)
		self:SetPos(pos)
		self:SetAngles(ang)
		self:PhysicsInit(SOLID_VPHYSICS)
		self:SetMoveType(MOVETYPE_VPHYSICS)
		self:SetSolid(SOLID_VPHYSICS)
		self:DrawShadow(true)
		self.PhysgunDisabled = false
		local phys = self:GetPhysicsObject()
		if IsValid(phys) then
			phys:SetMass(K.mass)
			phys:EnableGravity(false)   -- (the pod's own gravity: SGGravity, where it is)
			phys:EnableDrag(false)
			phys:Wake()
			phys:SetVelocity(vel + out * K.v0)
		end
		-- not touching its own ship for its first moment
		self.SGNoHit = {}
		for _, e in ipairs({ hull, IsValid(hull) and hull.SGKeel or nil }) do
			if IsValid(e) then
				local c = constraint.NoCollide(self, e, 0, 0)
				if IsValid(c) then self.SGNoHit[#self.SGNoHit + 1] = c end
			end
		end
		self.SGFreeAt = now + K.free
		self.SGDock = nil
		self.SGLastT = now
		self.SGSafeUntil = math.max(self.SGSafeUntil or 0, now + 2)
		self:SetLaunchAt(now)
		self:SetState(BOOST)
		P.Live[#P.Live + 1] = self
		-- the ship's owner may take it away (undo)
		local owner = IsValid(hull) and hull.SGOwner or (self.CPPIGetOwner and self:CPPIGetOwner())
		self.SGOwner = IsValid(owner) and owner or nil
		if IsValid(owner) and owner:IsPlayer() then
			undo.Create("SpaceGrid escape pod")
			undo.AddEntity(self)
			undo.SetPlayer(owner)
			undo.SetCustomUndoText("Undone escape pod")
			undo.Finish()
		end
		self:NextThink(now)
	end

	-- gravity where it is, units a second squared (0: space). Ascension Gates' life support decides where it runs
	-- (planets, space, gravity zones); else the map's own gravity.
	function ENT:SGGravity(now)
		if now < (self.SGGravAt or 0) then return self.SGGrav end
		self.SGGravAt = now + 0.5
		local G = -physenv.GetGravity().z
		if G <= 0 then self.SGGrav = 0 return 0 end
		local f = 1
		local LS = AGP and AGP.LS
		if LS and LS.GravityAt and LS.Mode then
			local m = LS.Mode()
			if m ~= 0 then f = tonumber(LS.GravityAt(self:GetPos(), m ~= 1)) or 1 end
		end
		self.SGGrav = G * math.max(f, 0)
		return self.SGGrav
	end

	-- how far its lowest point is above the ground under it, and whether that ground is the map's
	function ENT:SGGroundDist()
		local mn, mx = self:OBBMins(), self:OBBMaxs()
		local low = math.huge
		for i = 0, 7 do
			local c = Vector(bit.band(i, 1) > 0 and mx.x or mn.x, bit.band(i, 2) > 0 and mx.y or mn.y, bit.band(i, 4) > 0 and mx.z or mn.z)
			local z = self:LocalToWorld(c).z
			if z < low then low = z end
		end
		local from = self:WorldSpaceCenter()
		local filter = { self }
		for _, s in ipairs(self.SGSeats or {}) do
			if IsValid(s) then
				filter[#filter + 1] = s
				if IsValid(s:GetDriver()) then filter[#filter + 1] = s:GetDriver() end
			end
		end
		local tr = util.TraceLine({ start = from, endpos = from - Vector(0, 0, 6000), filter = filter, mask = MASK_SOLID })
		if not tr.Hit then return nil end
		return (low - tr.HitPos.z), tr.HitWorld, tr.HitPos
	end

	-- turn its axis `ax` (pod space) toward the world direction `want` (nil: only stop turning)
	local function steer(phys, ax, want, dt)
		local av = phys:GetAngleVelocity()
		local w = Vector(0, 0, 0)
		if want then
			local cur = phys:LocalToWorldVector(ax)
			local c = cur:Cross(want)
			local s, co = c:Length(), cur:Dot(want)
			if s < 1e-3 and co < 0 then c, s = cur:Cross(Vector(1, 0, 0)), 1 end
			if s >= 1e-3 then
				local deg = math.deg(math.atan2(s, co))
				w = phys:WorldToLocalVector(c * (math.min(deg * 2, 70) / s))
			end
		end
		w:Sub(av)
		w:Mul(math.min(1, dt * 4))
		phys:AddAngleVelocity(w)
	end

	local function sounds() return SpaceGrid.Sounds and SpaceGrid.Sounds.pod end

	-- the loops of a flying pod: its drive while it burns, the braking jets (the capsule: its drive braking the sink)
	function ENT:SGLoops(burn, brake)
		local snd = sounds()
		SpaceGrid.Loop(self, "SGDriveSnd", snd and snd.drive_loop, burn, 85, 0.7)
		SpaceGrid.Loop(self, "SGBrakeSnd", snd and snd.brake_loop, brake, 85, 0.7)
	end

	-- landed: upright on the map's ground it is set straight and stays (frozen); on anything else it only rests
	function ENT:SGLand(phys, world, at)
		local K = P.KindOf(self)
		self:SetState(LANDED)
		self:SetBrake(false)
		self:SGLoops(false, false)
		local snd = sounds()
		if snd then SpaceGrid.Play(at or self:GetPos(), snd.land, 85, 0.9) end
		phys:SetVelocity(Vector(0, 0, 0))
		phys:AddAngleVelocity(-phys:GetAngleVelocity())
		local upW = phys:LocalToWorldVector(K.up)
		if world and upW.z > 0.9 then
			local ang
			if K.up.x ~= 0 then
				-- (the long axis upright; the pod's z keeps its heading)
				local zw = phys:LocalToWorldVector(Z)
				zw.z = 0
				if zw:LengthSqr() < 1e-4 then zw = Vector(1, 0, 0) end
				zw:Normalize()
				ang = Vector(0, 0, K.up.x > 0 and 1 or -1):AngleEx(zw)
			else
				local fw = phys:LocalToWorldVector(X)
				fw.z = 0
				if fw:LengthSqr() < 1e-4 then fw = Vector(1, 0, 0) end
				fw:Normalize()
				ang = fw:AngleEx(Vector(0, 0, 1))
			end
			self:SetAngles(ang)
			local d = self:SGGroundDist()
			if d then self:SetPos(self:GetPos() - Vector(0, 0, d - 0.5)) end
			phys:EnableMotion(false)
			self.SGFrozen = true
		end
		local fx = EffectData()
		fx:SetOrigin(at or self:GetPos())
		fx:SetScale(K.mass > 200 and 1.4 or 1)
		util.Effect("spacegrid_pod_land", fx, true, true)
	end

	-- one tick of flight
	function ENT:SGFly(phys, now)
		local K = P.KindOf(self)
		local dt = math.Clamp(now - (self.SGLastT or now), 0, 0.1)
		self.SGLastT = now
		if dt <= 0 then return end
		local st = self:GetState()
		local t = now - self:GetLaunchAt()
		local g = self:SGGravity(now)
		local vel = phys:GetVelocity()
		local fall = -vel.z
		if g > 0 and now >= (self.SGGroundAt or 0) then
			self.SGGroundAt = now + 0.1
			self.SGGround, self.SGGroundWorld, self.SGGroundAt2 = self:SGGroundDist()
		elseif self.SGGround then
			self.SGGround = self.SGGround - fall * dt   -- (between two looks: where it must be by now)
		end
		local d = g > 0 and self.SGGround or nil
		local add = Vector(0, 0, -g * dt)
		-- the drop pod's stop: how far it still falls with its braking jets on
		local stop = K.brake and fall > K.touch and ((fall * fall - K.touch * K.touch) / (2 * K.brake) + 30) or nil
		if st == BOOST then
			if t >= K.drift then add:Add(phys:LocalToWorldVector(K.burnDir) * (K.accel * dt)) end
			-- (the drive stops early when the ground comes: a launch low over a planet)
			if t >= K.drift + K.burn or (d and fall > 0 and d < (stop or fall * 1.5 + 60)) then
				st = FLY
				self:SetState(FLY)
			end
		end
		local brake = false
		if st == FLY then
			if g > 0 then
				add.x = add.x - vel.x * 0.8 * dt
				add.y = add.y - vel.y * 0.8 * dt
				if K.slabs then
					if self:GetSlabAt() == 0 then
						self:SetSlabAt(now)
						local snd = sounds()
						if snd then SpaceGrid.Play(self, snd.slabs, 80, 0.8) end
					end
					if fall > K.descent then add.z = add.z + math.min((fall - K.descent) * 2, g * 3) * dt end
					if d and stop and d < stop then
						add.z = add.z + (K.brake + g) * dt
						brake = true
					end
				else
					if fall > K.descent then add.z = add.z + math.min((fall - K.descent) * 4, g + 900) * dt end
					brake = K.kind == "capsule" and fall > K.descent * 0.8
				end
				if d and d < 10 and fall < 160 then
					phys:AddVelocity(add)
					self:SGLand(phys, self.SGGroundWorld, self.SGGroundAt2)
					return
				end
			else
				add:Sub(vel * (0.3 * dt))   -- (space: it slowly comes to a stop)
			end
		end
		phys:AddVelocity(add)
		if brake ~= self:GetBrake() then self:SetBrake(brake) end
		self:SGLoops(st == BOOST and t >= K.drift, brake)
		steer(phys, K.up, (st == FLY and g > 0) and vector_up or nil, dt)
	end

	function ENT:Think()
		local now = CurTime()
		local st = self:GetState()
		if st == DOCKED then
			self:NextThink(now + 0.5)
			return true
		end
		-- nobody in it for long: gone
		if self:SGSeated() > 0 then
			self.SGEmptySince = nil
		elseif not self.SGEmptySince then
			self.SGEmptySince = now
		elseif now - self.SGEmptySince > cvDespawn:GetFloat() then
			self:Remove()
			return
		end
		-- clear of its ship: it may touch it again
		if self.SGNoHit and now >= (self.SGFreeAt or 0) then
			for _, c in ipairs(self.SGNoHit) do if IsValid(c) then c:Remove() end end
			self.SGNoHit = nil
		end
		local phys = self:GetPhysicsObject()
		if st == LANDED or not IsValid(phys) or not phys:IsMotionEnabled() then
			self:NextThink(now + 0.25)
			return true
		end
		self:SGFly(phys, now)
		self:NextThink(now)
		return true
	end

	function ENT:OnRemove()
		self:SGLoops(false, false)
		for _, c in ipairs(self.SGNoHit or {}) do if IsValid(c) then c:Remove() end end
		for i = #P.Live, 1, -1 do
			if P.Live[i] == self or not IsValid(P.Live[i]) then table.remove(P.Live, i) end
		end
	end

	-- the launch key of a seated player: Jump
	hook.Add("KeyPress", "SpaceGrid.PodLaunch", function(ply, key)
		if key ~= IN_JUMP then return end
		local v = ply:GetVehicle()
		local pod = IsValid(v) and v.SGPod
		if not IsValid(pod) or pod:GetState() ~= DOCKED then return end
		local dock = pod.SGDock
		if IsValid(dock) and dock.SGLaunch then dock:SGLaunch(false) end
	end)

	-- getting up: docked, back inside the ship by the dock's inner side; flying or landed, beside the pod
	local function fits(at, ply)
		local tr = util.TraceHull({ start = at, endpos = at, mins = Vector(-16, -16, 0), maxs = Vector(16, 16, 72), filter = ply, mask = MASK_PLAYERSOLID })
		return not tr.StartSolid and not tr.Hit
	end
	local function floorUnder(at, ply)
		local tr = util.TraceHull({ start = at, endpos = at - Vector(0, 0, 140), mins = Vector(-16, -16, 0), maxs = Vector(16, 16, 72), filter = ply, mask = MASK_PLAYERSOLID })
		if tr.StartSolid then return nil end
		return tr.HitPos + Vector(0, 0, 1)
	end
	local INSIDE = { Vector(-44, 0, 0), Vector(-44, 28, 0), Vector(-44, -28, 0), Vector(-70, 0, 0), Vector(-44, 0, 28), Vector(-44, 0, -28) }
	hook.Add("PlayerLeaveVehicle", "SpaceGrid.PodSeat", function(ply, veh)
		local pod = IsValid(veh) and veh.SGPod
		if not IsValid(pod) then return end
		local K = P.KindOf(pod)
		local at
		if pod:GetState() == DOCKED and IsValid(pod.SGDock) then
			local dock = pod.SGDock
			local base = K.way
			-- (out through the inside hatch: it opens and shuts behind him)
			if dock.SGHatchPass then dock:SGHatchPass() end
			for _, c in ipairs(INSIDE) do
				local p = floorUnder(dock:LocalToWorld(base + c), ply)
				if p and fits(p, ply) then at = p break end
			end
			at = at or dock:LocalToWorld(base + Vector(-44, 0, 0))
			local hull = dock:GetParent()
			if IsValid(hull) and StarCore and StarCore.PutOutOfSeat then StarCore.PutOutOfSeat(ply, hull, at) else ply:SetPos(at) end
			return
		end
		local mid = pod:LocalToWorld(K.mid)
		local r = pod:BoundingRadius() + 24
		for _, dir in ipairs({ Vector(1, 0, 0), Vector(-1, 0, 0), Vector(0, 1, 0), Vector(0, -1, 0), Vector(0.7, 0.7, 0), Vector(-0.7, -0.7, 0) }) do
			local p = mid + dir * r
			local q = floorUnder(p + Vector(0, 0, 40), ply) or p
			if fits(q, ply) then at = q break end
		end
		ply:SetPos(at or (mid + Vector(0, 0, r)))
		ply:SetVelocity(pod:GetVelocity() - ply:GetVelocity())
	end)

	-- the sitters stay on their seat (the game moves a seated player out of a solid thing it finds him in - the pod's own
	-- body): his spot on the seat is taken once he sits and he is put back there (as sv_doors.lua does for the ship's seats)
	local spots = setmetatable({}, { __mode = "k" })
	hook.Add("PlayerEnteredVehicle", "SpaceGrid.PodSeat", function(ply, veh)
		if IsValid(veh) and IsValid(veh.SGPod) then
			spots[ply] = { seat = veh, at = CurTime() + 0.25 }
			-- in: the hatch shuts; in a docked pod a beep a moment later says it is ready to launch
			local pod, snd = veh.SGPod, sounds()
			if snd then
				SpaceGrid.Play(pod, snd.board, 65, 0.7)
				if pod:GetState() == DOCKED and snd.ready then
					timer.Simple(0.8, function()
						if IsValid(pod) and pod:GetState() == DOCKED and IsValid(ply) and ply:GetVehicle() == veh then
							SpaceGrid.Play(pod, snd.ready, 60, 0.5)
						end
					end)
				end
			end
		end
	end)
	hook.Add("Tick", "SpaceGrid.PodSeat", function()
		if not next(spots) then return end
		for ply, st in pairs(spots) do
			if not (IsValid(ply) and IsValid(st.seat)) or ply:GetVehicle() ~= st.seat then
				spots[ply] = nil
			elseif ply:GetParent() == st.seat then
				local lp = ply:GetLocalPos()
				if not st.spot then
					if CurTime() >= st.at then st.spot = lp:LengthSqr() < 60 * 60 and lp or Vector(0, 0, 0) end
				elseif lp:DistToSqr(st.spot) > 9 then
					ply:SetLocalPos(st.spot)
					st.seat.SGSeatBack = (st.seat.SGSeatBack or 0) + 1   -- (tests read it)
				end
			end
		end
	end)

	-- who sits in a pod takes no knocks or falls; just launched, nothing harms him (the ship blowing up behind him)
	hook.Add("EntityTakeDamage", "SpaceGrid.PodSeat", function(ent, dmg)
		if not ent:IsPlayer() then return end
		local v = ent:GetVehicle()
		local pod = IsValid(v) and v.SGPod
		if not IsValid(pod) then return end
		if CurTime() < (pod.SGSafeUntil or 0) then return true end
		if dmg:IsDamageType(DMG_CRUSH) or dmg:IsDamageType(DMG_FALL) or dmg:IsDamageType(DMG_VEHICLE) then return true end
	end)
else
	local GLOW = Material("sprites/light_glow02_add")
	local SMOKE = {}
	for i = 1, 9 do SMOKE[i] = "particle/smokesprites_000" .. i end
	local cFlame, cCore, cJet = Color(120, 190, 255), Color(235, 248, 255), Color(140, 200, 255)
	local emitter

	function ENT:Initialize()
		self:SetRenderBounds(Vector(-260, -120, -120), Vector(260, 120, 120))
		self.SGPuff = 0
	end

	local function drawAt(ent, pos, ang)
		ent:SetRenderOrigin(pos); ent:SetRenderAngles(ang)
		ent:InvalidateBoneCache(); ent:SetupBones(); ent:DrawModel()
	end

	-- the drop pod's slabs: open by f (0..1)
	function ENT:SGSlabF(now)
		local at = self:GetSlabAt()
		if at <= 0 then return 0 end
		local f = math.Clamp((now - at) / P.SLAB_T, 0, 1)
		return f * f * (3 - 2 * f)
	end

	function ENT:Draw()
		self:DrawModel()
		local K = P.KindOf(self)
		if not K.slabs then return end
		local m = self.SGSlabM
		if not IsValid(m) then
			m = ClientsideModel(P.SLAB_MODEL, RENDERGROUP_OPAQUE)
			if not IsValid(m) then return end
			m:SetNoDraw(true)
			self.SGSlabM = m
		end
		local f = self:SGSlabF(CurTime())
		local la = self.SGSlabA
		if not la or self.SGSlabF0 ~= f then
			la = la or {}
			for i, s in ipairs(P.SLABS) do la[i] = P.Swing(s[2], P.SLAB_DEG * f) end
			self.SGSlabA, self.SGSlabF0 = la, f
		end
		local pos, ang = self:GetPos(), self:GetAngles()
		for i, s in ipairs(P.SLABS) do
			local wp, wa = LocalToWorld(s[1], la[i], pos, ang)
			drawAt(m, wp, wa)
		end
	end

	-- is the drive burning now (the launch), are the brakes on
	function ENT:SGBurning(K, now)
		return self:GetState() == BOOST and now - self:GetLaunchAt() >= K.drift
	end

	-- a drive's flame: a cone of glows along `dir` from the bell, a white core in it (drawn twice: it must show in daylight).
	-- (the glows lie close into each other - one flame, not a row of beads - also for the small nozzles)
	local function flame(pos, dir, r, fl, big)
		render.SetMaterial(GLOW)
		local n = big and 14 or 9
		local len = r * (big and 8 or 4.5) * fl
		for i = 0, n do
			local f = i / n
			local s = r * (big and 3.6 or 2.4) * (1 - 0.65 * f) * fl
			cFlame.a = 255 * (1 - 0.85 * f)
			local at = pos + dir * (len * f)
			render.DrawSprite(at, s, s, cFlame)
			if f < 0.3 then render.DrawSprite(at, s * 0.6, s * 0.6, cFlame) end
		end
		local c = r * (big and 2.2 or 1.3) * fl
		render.DrawSprite(pos + dir * (r * 0.4), c, c, cCore)
		render.DrawSprite(pos + dir * (r * 0.4), c * 0.6, c * 0.6, cCore)
	end

	-- a nozzle's way out in the world (pod space dir, default -x)
	local function jetDir(self, j)
		if not j.dir then return -self:GetForward() end
		local a = self:GetAngles()
		return a:Forward() * j.dir.x - a:Right() * j.dir.y + a:Up() * j.dir.z
	end

	-- (a flame at every nozzle mouth of the new drives - capsule 4, lifeboat 2 + 2 steering jets, drop pod 4 kick
	-- drives and 4 retro rockets)
	function ENT:DrawTranslucent()
		local K = P.KindOf(self)
		local now = CurTime()
		local burning = self:SGBurning(K, now)
		local brake = self:GetBrake()
		if not burning and not brake then return end
		local fl = 0.85 + math.random() * 0.3
		local back = -self:GetForward()
		if burning or (brake and K.kind == "capsule") then
			for _, f in ipairs(K.flames) do flame(self:LocalToWorld(f.pos), back, f.r, fl, burning) end
			if burning and K.steer then
				for _, f in ipairs(K.steer) do flame(self:LocalToWorld(f.pos), back, f.r, fl, false) end
			end
		end
		if brake and K.jets then
			cJet.a = 255
			for _, j in ipairs(K.jets) do flame(self:LocalToWorld(j.pos), jetDir(self, j), j.r, fl, true) end
		end
	end

	-- smoke behind a burning drive (one shared emitter) and its light
	function ENT:Think()
		local K = P.KindOf(self)
		local now = CurTime()
		local burning = self:SGBurning(K, now)
		if not burning and not (self:GetBrake() and K.jets) then return end
		local back = -self:GetForward()
		local first = burning and self:LocalToWorld(K.flames[1].pos) or self:LocalToWorld(K.jets[1].pos)
		local dl = DynamicLight(self:EntIndex())
		if dl then
			dl.pos = first + (burning and back or jetDir(self, K.jets[1])) * 20
			dl.r, dl.g, dl.b = 120, 190, 255
			dl.brightness = 2
			dl.size = burning and 260 or 160
			dl.decay = 1000
			dl.dietime = now + 0.1
		end
		if now < self.SGPuff then return end
		self.SGPuff = now + (self:GetPos():DistToSqr(EyePos()) > 4000 * 4000 and 0.12 or 0.04)
		if not emitter or not emitter:IsValid() then
			emitter = ParticleEmitter(first, false)
			if not emitter then return end
		end
		emitter:SetPos(first)
		local list = burning and K.flames or K.jets
		for _, f in ipairs(list) do
			local dir = burning and back or jetDir(self, f)
			local p = emitter:Add(SMOKE[math.random(1, 9)], self:LocalToWorld(f.pos) + dir * 10)
			if p then
				p:SetVelocity(dir * 140 + self:GetVelocity() * 0.4 + VectorRand() * 20)
				p:SetAirResistance(60)
				p:SetDieTime(math.Rand(0.6, 1.0))
				p:SetStartAlpha(110)
				p:SetEndAlpha(0)
				p:SetStartSize(6)
				p:SetEndSize(math.Rand(26, 38))
				p:SetRoll(math.Rand(0, 360))
				p:SetRollDelta(math.Rand(-1, 1))
				local g = math.random(175, 210)
				p:SetColor(g, g, g)
			end
		end
	end

	function ENT:OnRemove()
		if IsValid(self.SGSlabM) then self.SGSlabM:Remove() end
	end

	-- The view from a pod's seat: docked from the window (as if one looked out of it), flying from behind the pod; F
	-- switches. The camera behind it keeps its own level heading (the mouse turns it round the pod): a pod that turns
	-- nose up to come down does not turn the camera with it. The sitters are not drawn (they would show through the hull).
	local third, lastSeat, lastState = false, nil, nil
	local cam = Angle(18, 0, 0)
	local function podSeat(ply)
		local v = IsValid(ply) and ply:GetVehicle()
		if IsValid(v) and v:GetNWBool("SGPod", false) then return v, v:GetNWEntity("SGPodEnt") end
	end
	-- (behind the pod: the way it flies, else its nose, else its z - level)
	local function headingOf(pod)
		for _, d in ipairs({ pod:GetVelocity(), pod:GetForward(), pod:GetUp() }) do
			local h = Vector(d.x, d.y, 0)
			if h:LengthSqr() > 0.04 * d:LengthSqr() and h:LengthSqr() > 1e-4 then return h:Angle().y end
		end
		return 0
	end
	-- (docked: out of the ship where the dock points sideways, else along the pod's z)
	local function outOf(pod)
		local d = pod:GetForward()
		if d.x * d.x + d.y * d.y < 0.04 then d = pod:GetUp() end
		return Vector(d.x, d.y, 0):Angle().y
	end
	-- does the mouse turn our own level camera now (behind the pod, or a level window view)
	local function ownCam(pod) return third or (IsValid(pod) and P.KindOf(pod).level == true) end
	hook.Add("Think", "SpaceGrid.PodView", function()
		local v, pod = podSeat(LocalPlayer())
		local st = IsValid(pod) and pod:GetState() or nil
		if v ~= lastSeat or (st ~= lastState and (lastState == DOCKED or st == DOCKED)) then
			third = st ~= nil and st ~= DOCKED
			if third then cam = Angle(18, headingOf(pod), 0)
			elseif st == DOCKED then cam = Angle(4, outOf(pod), 0) end
		end
		lastSeat, lastState = v, st
	end)
	local cvYaw, cvPitch = GetConVar("m_yaw"), GetConVar("m_pitch")
	hook.Add("InputMouseApply", "SpaceGrid.PodView", function(cmd, x, y)
		local v, pod = podSeat(LocalPlayer())
		if not v or not ownCam(pod) then return end
		cam.p = math.Clamp(cam.p + y * (cvPitch and cvPitch:GetFloat() or 0.022), -80, 85)
		cam.y = math.NormalizeAngle(cam.y - x * (cvYaw and cvYaw:GetFloat() or 0.022))
		return true
	end)
	hook.Add("PlayerBindPress", "SpaceGrid.PodView", function(ply, bind, pressed)
		if not pressed or not podSeat(ply) then return end
		if bind:find("impulse 100", 1, true) then
			third = not third
			local _, pod = podSeat(ply)
			if IsValid(pod) and ownCam(pod) then
				cam = Angle(third and 18 or 4, pod:GetState() == DOCKED and not third and outOf(pod) or headingOf(pod), 0)
			end
			return true
		end
	end)
	hook.Add("CalcView", "SpaceGrid.PodView", function(ply, origin, angles, fov)
		local v, pod = podSeat(ply)
		if not v or not IsValid(pod) then return end
		local K = P.KindOf(pod)
		local a = cam
		if not third and K.level then
			-- (not into the ground under a ship that stands low)
			local eye = pod:LocalToWorld(K.eye)
			local tr = util.TraceLine({ start = pod:LocalToWorld(K.mid), endpos = eye, mask = MASK_SOLID_BRUSHONLY })
			return { origin = tr.Hit and (tr.HitPos + tr.HitNormal * 6) or eye, angles = a, fov = fov, drawviewer = false }
		end
		if not third then
			return { origin = pod:LocalToWorld(K.eye), angles = angles, fov = fov, drawviewer = false }
		end
		local mid = pod:LocalToWorld(K.mid)
		local want = mid - a:Forward() * K.cam + a:Up() * (K.cam * 0.25)
		local tr = util.TraceLine({ start = mid, endpos = want, mask = MASK_SOLID_BRUSHONLY })
		return { origin = tr.Hit and (tr.HitPos + tr.HitNormal * 10) or want, angles = a, fov = fov, drawviewer = false }
	end)
	hook.Add("VehicleMove", "SpaceGrid.PodView", function(ply, veh)
		if IsValid(veh) and veh:GetNWBool("SGPod", false) then return true end
	end)
	hook.Add("PrePlayerDraw", "SpaceGrid.PodView", function(ply)
		local v = ply:GetVehicle()
		if IsValid(v) and v:GetNWBool("SGPod", false) then return true end
	end)

	-- the launch key, while the pod is docked
	hook.Add("HUDPaint", "SpaceGrid.PodHint", function()
		local _, pod = podSeat(LocalPlayer())
		if not IsValid(pod) or pod:GetState() ~= DOCKED then return end
		local key = input.LookupBinding("+jump", true) or "SPACE"
		local s = SpaceGrid.T("pod.launch")
		if s == "pod.launch" then s = "Launch: %s" end
		draw.SimpleTextOutlined(s:format(string.upper(key)), "DermaLarge", ScrW() / 2, ScrH() * 0.78, color_white, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER, 2, color_black)
	end)
end
