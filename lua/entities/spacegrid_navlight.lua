-- SpaceGrid: a navigation light. It belongs to a part of a hull (lua/spacegrid/sv_devices.lua makes and removes it with
-- the part) and rides on the ship. Unpainted it takes its colour from where it sits, as ships' lights do: red on the
-- left side, green on the right, white in the middle line; painted (outside colour, the paint tool), it shines in that
-- colour. White ones flash, the others blink slowly, all of a ship together. Use on it switches it (who may build on
-- the ship); Wiremod: input On, output IsOn. Looks only: it lights nothing.
AddCSLuaFile()

ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "SpaceGrid Navigation Light"
ENT.Author = "SpaceGrid"
ENT.Spawnable = false
ENT.DoNotDuplicate = true      -- a pasted hull makes its devices itself
ENT.PhysgunDisabled = true
ENT.SpaceGridDoor = true       -- for the build tool and the Remover it stands for its ship, as a door does
ENT.RenderGroup = RENDERGROUP_TRANSLUCENT

function ENT:SetupDataTables()
	self:NetworkVar("Bool", 0, "On")
	self:NetworkVar("Int", 0, "Wide")
	self:NetworkVar("Int", 1, "Tall")
	self:NetworkVar("Float", 0, "Fwd")   -- (the ship's front: sv_devices.lua sets it for its instruments)
end

function ENT:Initialize()
	self:EnableCustomCollisions(true)
	if SERVER then
		self:SetModel("models/spacegrid/door_leaf_s.mdl")   -- (never drawn: the lamp is the part)
		self:SetMoveType(MOVETYPE_NONE)
		self:SetSolid(SOLID_OBB)
		self:SetUseType(SIMPLE_USE)
		self:DrawShadow(false)
		self:SetOn(true)
		local w, h = self:GetWide(), self:GetTall()
		self:SetCollisionBounds(Vector(-3, -w / 2, -h / 2), Vector(3, w / 2, h / 2))
		if WireLib then
			self.Inputs = WireLib.CreateInputs(self, { "On" })
			self.Outputs = WireLib.CreateOutputs(self, { "IsOn" })
			WireLib.TriggerOutput(self, "IsOn", 1)
		end
	end
end

function ENT:TestCollision(start, delta, isbox, extents)
	local mn, mx = self:GetCollisionBounds()
	return SpaceGrid.BoxHit(self, start, delta, isbox, extents, mn, mx)   -- (a touching player goes free: sh_core.lua)
end

-- a spot on the ship's middle line: its cockpit's or bridge's middle, without one the middle of the hull (a single wing or
-- mast on one side moves that). Looked up anew every two seconds, for all its lights together.
local function middle(hull)
	if CurTime() < (hull.SGMidAt or 0) and hull.SGMid then return hull.SGMid end
	local at
	for _, p in pairs(hull.SG.parts) do
		if string.find(p.t, "_cockpit") or string.find(p.t, "_bridge") then
			local c = p.mn and p.mx and (p.mn + p.mx) / 2 or p.pos
			if not at or c.x > at.x or (c.x == at.x and c.y < at.y) then at = c end
		end
	end
	local mn, mx = hull.SGMins, hull.SGMaxs
	hull.SGMid, hull.SGMidAt = at or (mn and mx and (mn + mx) / 2) or vector_origin, CurTime() + 2
	return hull.SGMid
end

-- its colour now (r, g, b) and whether it flashes
function ENT:SGColor()
	local hull = self:GetParent()
	local part = IsValid(hull) and hull.SG and hull.SG.parts[self:GetNWInt("SGPid")]
	local c = part and part.paint and part.paint.o
	if c then
		local r, g, b = SpaceGrid.IntColor(c)
		return r, g, b, math.min(r, g, b) > 170
	end
	if part then
		-- left or right of the ship's middle line, seen the way it flies
		local fwd = Angle(0, self:GetFwd(), 0)
		local side = (part.pos - middle(hull)):Dot(fwd:Right())
		if side > 40 then return 40, 255, 90, false end
		if side < -40 then return 255, 40, 30, false end
	end
	return 235, 242, 255, true
end

if SERVER then
	function ENT:SGSetOn(on)
		if self:GetOn() == on then return end
		self:SetOn(on)
		if WireLib and self.Outputs then WireLib.TriggerOutput(self, "IsOn", on and 1 or 0) end
	end

	function ENT:Use(ply)
		if not IsValid(ply) or not ply:IsPlayer() then return end
		if SpaceGrid.ToolHasUse(ply) then return end   -- a held Use is the tool's; a tap is a Use (sv_use.lua)
		local hull = self:GetParent()
		if IsValid(hull) and hull.CPPICanTool and hull:CPPICanTool(ply, "spacegrid_build") == false then return end
		self:SGSetOn(not self:GetOn())
	end

	function ENT:TriggerInput(name, value)
		if name == "On" then self:SGSetOn(value ~= 0) end
	end

	function ENT:OnRemove()
		if WireLib and WireLib.Remove then WireLib.Remove(self) end
	end
	return
end

local GLOW = Material("sprites/light_glow02_add")
local col = Color(255, 255, 255)

function ENT:Draw() end

local lens = Color(255, 255, 255)
function ENT:DrawTranslucent()
	local eye = EyePos()
	local far = eye:DistToSqr(self:GetPos())
	if far > 12000 * 12000 or SpaceGrid.PastGate(self:GetParent(), self:GetPos()) then return end
	if CurTime() >= (self.SGColAt or 0) then   -- (the colour is looked up twice a second: a part moved, painted)
		self.SGColAt = CurTime() + 0.5
		self.SGCol = { self:SGColor() }
	end
	local c = self.SGCol
	local t = CurTime() % 2
	local k = 0
	if self:GetOn() then
		if c[4] then k = (t < 0.08 or (t > 0.22 and t < 0.30)) and 1 or 0.12   -- a double flash
		else k = t < 1.1 and 1 or 0.15 end
	end
	-- its lens in the light's colour (the part's own is the kit's blue), dark while it is off
	local mid = self:GetPos() - self:GetForward() * 7.8   -- (in the clear dome)
	if far < 3500 * 3500 then
		local b = 0.25 + 0.75 * k
		lens.r, lens.g, lens.b = c[1] * b, c[2] * b, c[3] * b
		render.SetColorMaterial()
		render.DrawSphere(mid, 7, 18, 18, lens)
	end
	if k == 0 then return end
	col.r, col.g, col.b, col.a = c[1], c[2], c[3], 255 * k
	render.SetMaterial(GLOW)
	local at = mid + (eye - mid):GetNormalized() * 11   -- (before the lens, from wherever one looks)
	local s = 40 + 50 * k
	render.DrawSprite(at, s, s, col)
	render.DrawSprite(at, s * 0.4, s * 0.4, col)
end
