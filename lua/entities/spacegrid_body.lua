-- SpaceGrid: a solid box that goes along with a moving thing of a ship - a lowered cargo ramp, a freight lift's
-- platform - so that crates, props and vehicles rest on it. What rides on a ship as its child has no body of its own
-- for the game's physics; this one is a still body put where its thing is, every tick, as the hull is put where its keel
-- is (lua/spacegrid/sv_keel.lua). Nothing sees it: no trace hits it (players, shots and the tools meet the thing
-- itself), it touches neither its own ship nor the map. Server only: SpaceGrid.BodyFor.
AddCSLuaFile()

ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "SpaceGrid Body"
ENT.Author = "SpaceGrid"
ENT.Spawnable = false
ENT.DoNotDuplicate = true
ENT.PhysgunDisabled = true
ENT.SpaceGridKeel = true       -- (everything that passes a ship's keel over passes this over too)
ENT.SpaceGridBody = true
ENT.StarCoreNoDamage = true
ENT.NoDissolve = true

function ENT:Initialize()
	if SERVER then
		self:SetModel("models/props_junk/popcan01a.mdl")   -- never drawn: an entity needs some model
		self:PhysicsInitBox(self.SGMn or Vector(-4, -4, -4), self.SGMx or Vector(4, 4, 4), "metal")
		self:SetMoveType(MOVETYPE_VPHYSICS)
		self:SetSolid(SOLID_VPHYSICS)
		local phys = self:GetPhysicsObject()
		if IsValid(phys) then phys:EnableMotion(false) end
	end
	self:SetNoDraw(true)
	self:DrawShadow(false)
	self:EnableCustomCollisions(true)
	self:SetCustomCollisionCheck(true)
end

function ENT:TestCollision() end

if CLIENT then
	function ENT:Draw() end
	return
end

function ENT:Think()
	local e, hull = self.SGFollow, self.SGHull
	if not (IsValid(e) and IsValid(hull)) then self:Remove() return end
	-- (the keel's body is a new one after every change of the ship: the link that keeps the two apart is made anew)
	local k = hull.SGKeel
	local kp, p = IsValid(k) and k:GetPhysicsObject(), self:GetPhysicsObject()
	if not IsValid(p) then self:Remove() return end
	-- (a body that is gone may not even be compared with)
	if IsValid(kp) and not (IsValid(self.SGPairOf) and self.SGPairOf == kp) then
		if IsValid(self.SGPair) then self.SGPair:Remove() end
		self.SGPair, self.SGPairOf = SpaceGrid.BodyPair(self, k), kp
	end
	self:SGPlace(e, p)
	self:NextThink(CurTime())
	return true
end

-- (a lift calls it as well, in the step it moves its load in: a load set down before the body under it was pressed into it
-- on the way down and slid off sideways)
-- (put anew only when its thing has moved, or when it strayed itself: something touching it makes the game write its place back
-- a hair's breadth off, and put right for that in every tick it gave wheels no hold - a jeep slid back down a big ramp)
local function off(a, b, d)
	return a:DistToSqr(b) > d * d
end
local function turned(a, b, t)
	return math.abs(math.AngleDifference(a.p, b.p)) > t or math.abs(math.AngleDifference(a.y, b.y)) > t or math.abs(math.AngleDifference(a.r, b.r)) > t
end
function ENT:SGPlace(e, p)
	local pos, ang = e:GetPos(), e:GetAngles()
	local lp, la = self.SGLastPos, self.SGLastAng
	if not lp or off(lp, pos, 0.02) or turned(la, ang, 0.01) or off(self:GetPos(), pos, 0.25) or turned(self:GetAngles(), ang, 0.1) then
		self.SGLastPos, self.SGLastAng = pos, ang
		self:SetPos(pos) self:SetAngles(ang)
		p:SetPos(pos) p:SetAngles(ang)
		p:EnableMotion(false)
	end
end

-- the body of e (a thing of hull): the box mn .. mx in e's own space
function SpaceGrid.BodyFor(e, hull, mn, mx)
	local b = ents.Create("spacegrid_body")
	if not IsValid(b) then return nil end
	b.SGFollow, b.SGHull, b.SGMn, b.SGMx = e, hull, mn, mx
	b:SetPos(e:GetPos()) b:SetAngles(e:GetAngles())
	b:Spawn()
	e:DeleteOnRemove(b)
	return b
end
