-- SpaceGrid: the leaf of a cargo ramp (the flat doors *_rampcap; spacegrid_door.lua kind "ramp"). Shut it stands in its
-- frame as the ship's wall and the door entity is what is solid; opened it folds outward round the floor's edge until
-- it lies on the ground, whatever height the ship stands at - or level, when there is no ground in reach. Then this
-- entity is solid: people walk up on it, and its body (spacegrid_body.lua) carries vehicles and crates.
AddCSLuaFile()

ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "SpaceGrid Cargo Ramp"
ENT.Author = "SpaceGrid"
ENT.Spawnable = false
ENT.DoNotDuplicate = true      -- a pasted hull makes its doors itself
ENT.PhysgunDisabled = true
ENT.SpaceGridDoor = true       -- for the build tool and the Remover it stands for its ship, as a door does
ENT.RenderGroup = RENDERGROUP_OPAQUE

local MOVE = 3.0               -- seconds from shut to down (spacegrid_door.lua's KIND says the same)
local LEVEL, STEEP = 90, 132   -- degrees from upright: level; the steepest one still walks up
local IN, OUT = -5, 4          -- the leaf's faces: the way one walks on, its outside

function ENT:SetupDataTables()
	self:NetworkVar("Int", 0, "Wide")
	self:NetworkVar("Int", 1, "Tall")
	self:NetworkVar("Bool", 0, "Down")   -- on its way or down: solid
	self:NetworkVar("Entity", 0, "Door")
	self:NetworkVar("Angle", 0, "Base")   -- (ship space) upright, the outside in front
end

function ENT:SGBox() local w, t = self:GetWide(), self:GetTall() return Vector(IN, -w / 2 + 3, 2), Vector(OUT, w / 2 - 3, t - 2) end

function ENT:Initialize()
	self:EnableCustomCollisions(true)
	if SERVER then
		self:SetModel(("models/spacegrid/gate_ramp_%d_%d.mdl"):format(self:GetWide(), self:GetTall()))
		self:SetMoveType(MOVETYPE_NONE)
		self:SetSolid(SOLID_OBB)
		self:SetUseType(SIMPLE_USE)
		self:DrawShadow(false)
		self:SetCollisionBounds(self:SGBox())
		self.SGF, self.SGRest = 0, LEVEL
	end
end

-- (a player's box is upright, the ramp is not: sh_core.lua, BoxSweep)
function ENT:TestCollision(start, delta, isbox, extents)
	if not self:GetDown() then return end
	local mn, mx = self:SGBox()
	if isbox and extents then return SpaceGrid.BoxSweep(self, start, delta, extents, mn, mx) end
	return SpaceGrid.BoxHit(self, start, delta, isbox, extents, mn, mx)
end

local function smooth(x) x = math.Clamp(x, 0, 1) return x * x * (3 - 2 * x) end

if CLIENT then
	local rams = {}
	local PIECE = 48   -- the length of the two models along x
	-- the two hydraulic rams between the frame's lugs and the leaf's ears (tools/sg_models.py ramp_points)
	function ENT:Draw()
		self:DrawModel()
		local par = self:GetParent()
		if not IsValid(par) then return end
		local w, t = self:GetWide(), self:GetTall()
		local zf, zl = math.Round(t * 0.88), math.Round(t * 0.3)
		local base = self:GetBase()
		local home = self:GetLocalPos()
		local piece = (zf - zl) * 0.83
		for _, s in ipairs({ -1, 1 }) do
			local y = s * (w / 2 - 3)
			local a = par:LocalToWorld((LocalToWorld(Vector(-8, y, zf), angle_zero, home, base)))
			local b = self:LocalToWorld(Vector(-8, y, zl))
			local way = b - a
			if SpaceGrid.PastGate(par, a) or SpaceGrid.PastGate(par, b) then continue end
			local len = way:Length()
			local ang = way:Angle()
			for i, mdl in ipairs({ "models/spacegrid/w_ramp_tube.mdl", "models/spacegrid/w_ramp_rod.mdl" }) do
				local m = rams[mdl]
				if not IsValid(m) then
					m = ClientsideModel(mdl, RENDERGROUP_OPAQUE)
					if not IsValid(m) then return end
					m:SetNoDraw(true)
					rams[mdl] = m
				end
				-- (the rod reaches into the tube however far the leaf is down)
				local long = i == 1 and piece or math.max(piece, len - piece * 0.95)
				local mat = Matrix()
				mat:Scale(Vector(long / PIECE, 1, 1))
				m:EnableMatrix("RenderMultiply", mat)
				m:SetRenderOrigin(i == 1 and a or b - way * (long / len))
				m:SetRenderAngles(ang)
				m:InvalidateBoneCache() m:SetupBones() m:DrawModel()
			end
		end
	end
	return
end

-- made with its door (sv_doors.lua)
function SpaceGrid.RampFor(hull, d)
	local e = ents.Create("spacegrid_ramp")
	if not IsValid(e) then return end
	e:SetWide(d:GetWide()) e:SetTall(d:SGTall())
	e:SetPos(d:LocalToWorld(Vector(0, 0, -d:SGTall() / 2)))
	e:SetAngles(d:GetAngles())
	e:Spawn()
	e:SetParent(hull)
	e:SetDoor(d)
	e.SGHome, e.SGHomeAng = hull:WorldToLocal(e:GetPos()), hull:WorldToLocalAngles(e:GetAngles())
	e:SetNWInt("SGPid", d:GetNWInt("SGPid", -1))   -- (it takes its part's paint)
	if IsValid(hull.SGOwner) and e.CPPISetOwner then e:CPPISetOwner(hull.SGOwner) end
	d:DeleteOnRemove(e)
	d.SGRamp = e
	return e
end

-- Use on the leaf is Use on its door
function ENT:Use(ply)
	local d = self:GetDoor()
	if IsValid(d) then d:Use(ply) end
end

-- the base angle (hull space) with the leaf's outside turned to where no part of the ship is
function ENT:SGBase(hull)
	local rev = hull.SG and hull.SG.rev
	if self.SGBaseRev ~= rev or not self.SGBaseAng then
		self.SGBaseRev = rev
		local out = self.SGHomeAng:Forward()
		local mid = self.SGHome + Vector(0, 0, self:GetTall() / 2)
		local front = SpaceGrid.StatePartAt(hull.SG, mid + out * 40, 1, true)
		local back = SpaceGrid.StatePartAt(hull.SG, mid - out * 40, 1, true)
		self.SGBaseAng = Angle(self.SGHomeAng.p, self.SGHomeAng.y + ((front and not back) and 180 or 0), self.SGHomeAng.r)
	end
	return self.SGBaseAng
end

-- how far it folds: until its tip meets the ground (or level, without any)
function ENT:SGFindRest(hull)
	local base = hull:LocalToWorldAngles(self:SGBase(hull))
	local o, f, u = self:GetPos(), base:Forward(), base:Up()
	local len = self:GetTall() - 2
	local function tip(deg)
		local r = math.rad(deg)
		return o + u * (math.cos(r) * len) + f * (math.sin(r) * len)
	end
	local filter = function(e) return e.SpaceGridHull and e ~= hull or e:GetSolid() == SOLID_BSP end
	local last = tip(46)
	for deg = 49, STEEP, 3 do
		local at = tip(deg)
		local tr = util.TraceLine({ start = last, endpos = at, mask = MASK_SOLID, filter = filter })
		if tr.Hit then return deg - 3 + 3 * tr.Fraction end
		last = at
	end
	return LEVEL
end

-- somebody in its way: on it while it goes up, right under it while it comes down
function ENT:SGBlocked(up)
	local w, t = self:GetWide(), self:GetTall()
	local reach = self:GetPos()
	for _, e in ipairs(ents.FindInSphere(reach, t + 60)) do
		if (e:IsPlayer() and e:Alive() and not e:InVehicle() and e:GetMoveType() ~= MOVETYPE_NOCLIP) or e:IsNPC() or e:IsVehicle() then
			local lp = self:WorldToLocal(e:IsVehicle() and e:WorldSpaceCenter() or e:GetPos() + Vector(0, 0, 4))
			if math.abs(lp.y) < w / 2 + 12 and lp.z > 14 and lp.z < t + 10 then
				if up and lp.x < 0 and lp.x > -90 then return true end
				if not up and self.SGF > 0.5 and lp.x > 0 and lp.x < 90 then return true end
			end
		end
	end
	return false
end

function ENT:Think()
	local hull, d = self:GetParent(), self:GetDoor()
	if not (IsValid(hull) and IsValid(d)) then return end
	local now = CurTime()
	local dt = math.min(now - (self.SGLastT or now), 0.1)
	self.SGLastT = now
	local want = d:GetOpen() and 1 or 0
	if want == 1 and now > (self.SGRestAt or 0) then
		self.SGRestAt = now + 0.4
		self.SGRestTo = self:SGFindRest(hull)
		if self.SGF == 0 then self.SGRest = self.SGRestTo end
	end
	if self.SGRestTo then self.SGRest = math.Approach(self.SGRest, self.SGRestTo, dt * 25) end
	local f = self.SGF
	if f ~= want and not self:SGBlocked(want == 0) then
		f = math.Approach(f, want, dt / MOVE)
		self.SGF = f
	end
	local deg = smooth(f) * self.SGRest
	local base = self:SGBase(hull)
	if self.SGDeg ~= deg or self.SGBaseWas ~= base then
		self.SGDeg, self.SGBaseWas = deg, base
		self:SetBase(base)
		local _, a = LocalToWorld(vector_origin, Angle(deg, 0, 0), vector_origin, base)
		self:SetLocalAngles(a)
		-- (what lies on it asleep feels it move)
		if deg > 5 then
			for _, e in ipairs(ents.FindInSphere(self:GetPos(), self:GetTall() + 40)) do
				local p = not IsValid(e:GetParent()) and not e.SpaceGridKeel and not e.SpaceGridHull and e:GetPhysicsObject()
				if IsValid(p) and p:IsMotionEnabled() and p:IsAsleep() then p:Wake() end
			end
		end
	end
	local down = deg > 4
	if self:GetDown() ~= down then self:SetDown(down) end
	if down and not IsValid(self.SGBody) then
		self.SGBody = SpaceGrid.BodyFor(self, hull, self:SGBox())
	elseif not down and IsValid(self.SGBody) then
		self.SGBody:Remove()
		self.SGBody = nil
	end
	self:NextThink(now)
	return true
end
