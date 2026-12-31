-- SpaceGrid: the lettering of a name plate. It belongs to a part of a hull (lua/spacegrid/sv_devices.lua makes and
-- removes it with the part) and shows the ship's name and hull number as its ship core has them (StarCore: the Ship tab
-- of its menu) - nothing to type here, a renamed ship has its new name on every plate within a second. Without a core
-- the plate stays blank.
AddCSLuaFile()

ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "SpaceGrid Name Plate"
ENT.Author = "SpaceGrid"
ENT.Spawnable = false
ENT.DoNotDuplicate = true      -- a pasted hull makes its devices itself
ENT.PhysgunDisabled = true
ENT.SpaceGridDoor = true       -- for the build tool and the Remover it stands for its ship, as a door does
ENT.RenderGroup = RENDERGROUP_TRANSLUCENT

function ENT:SetupDataTables()
	self:NetworkVar("Int", 0, "Wide")
	self:NetworkVar("Int", 1, "Tall")
	self:NetworkVar("String", 0, "ShipName")
	self:NetworkVar("String", 1, "ShipNo")
end

if SERVER then
	function ENT:Initialize()
		self:SetModel("models/spacegrid/door_leaf_s.mdl")   -- (never drawn: the plate is the part)
		self:SetMoveType(MOVETYPE_NONE)
		self:SetSolid(SOLID_NONE)
		self:DrawShadow(false)
	end

	function ENT:Think()
		local hull = self:GetParent()
		local core = IsValid(hull) and SpaceGrid.CoreOf and SpaceGrid.CoreOf(hull)
		local s = IsValid(core) and istable(core.Settings) and core.Settings or {}
		local name, no = isstring(s.name) and s.name or "", isstring(s.regno) and s.regno or ""
		if self:GetShipName() ~= name then self:SetShipName(name) end
		if self:GetShipNo() ~= no then self:SetShipNo(no) end
		self:NextThink(CurTime() + 1)
		return true
	end
	return
end

surface.CreateFont("SpaceGrid.NamePlate", { font = "Roboto", size = 128, weight = 800, extended = true })
local DARK, LIGHT = Color(18, 16, 14), Color(236, 226, 200)
local SCALE = 0.25

function ENT:Initialize()
	local r = math.max(self:GetWide(), 64) / 2 + 8
	self:SetRenderBounds(Vector(-r, -r, -r), Vector(r, r, r))
end

function ENT:Draw() end

-- one line of text, as high as asked, narrower when it would not fit the width
local function line(text, x, y, tall, width, col)
	surface.SetFont("SpaceGrid.NamePlate")
	local tw, th = surface.GetTextSize(text)
	if tw < 1 then return end
	local k = tall / th
	local kx = math.min(k, width / tw)
	local m = Matrix()
	m:Translate(Vector(x - tw * kx / 2, y - tall / 2, 0))
	m:Scale(Vector(kx, k, 1))
	cam.PushModelMatrix(m, true)
	surface.SetTextColor(col)
	surface.SetTextPos(0, 0)
	surface.DrawText(text)
	cam.PopModelMatrix()
end

function ENT:DrawTranslucent()
	local name, no = self:GetShipName(), self:GetShipNo()
	if name == "" and no == "" or SpaceGrid.PastGate(self:GetParent(), self:GetPos()) then return end
	local at = EyePos() - self:GetPos()
	if at:Dot(self:GetForward()) < 0 or at:LengthSqr() > 5000 * 5000 then return end
	-- dark letters on a light plate, light ones on a dark one (its paint)
	local hull = self:GetParent()
	local part = IsValid(hull) and hull.SG and hull.SG.parts[self:GetNWInt("SGPid")]
	local c = part and part.paint and part.paint.o
	local col = LIGHT
	if c then
		local r, g, b = SpaceGrid.IntColor(c)
		if r * 0.3 + g * 0.59 + b * 0.11 > 140 then col = DARK end
	end
	local w, h = self:GetWide() / SCALE, self:GetTall() / SCALE
	local a = self:GetAngles()
	a:RotateAroundAxis(a:Up(), 90)
	a:RotateAroundAxis(a:Forward(), 90)
	cam.Start3D2D(self:GetPos() + self:GetForward() * 0.4, a, SCALE)
	if name == "" then line(no, 0, 0, h * 0.72, w * 0.92, col)
	elseif no == "" then line(name, 0, 0, h * 0.8, w * 0.92, col)
	else
		line(name, 0, -h * 0.15, h * 0.62, w * 0.92, col)
		line(no, 0, h * 0.33, h * 0.26, w * 0.6, col)
	end
	cam.End3D2D()
end
