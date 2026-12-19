-- SpaceGrid: a point defence's tracer (lua/spacegrid/sh_weapons.lua, spacegrid_gun_pd.lua): a short bright streak from the
-- muzzle, as far as its target (the server says how far: magnitude) - no traces here, the server decides the hits.
local CORE = Material("effects/laser1")
local GLOW = Material("sprites/light_glow02_add")
local FLASH = Material("effects/muzzleflash1")
local WHITE = Color(255, 255, 255, 255)

function EFFECT:Init(fx)
	local class = SpaceGrid.Weapons.ClassOf[math.Round(fx:GetScale())]
	local k = class and SpaceGrid.Weapons.Kinds[class]
	if not k then self.Dead = true return end
	self.K = k
	self.Col = Color(k.color.r, k.color.g, k.color.b, 255)
	self.Start, self.Dir = fx:GetOrigin(), fx:GetNormal()
	self.Reach = math.max(fx:GetMagnitude(), 1)
	self.Born = CurTime()
	self.Life = self.Reach / k.speed
	self:SetRenderBoundsWS(self.Start, self.Start + self.Dir * self.Reach, Vector(16, 16, 16))
end

function EFFECT:Think()
	return not self.Dead and CurTime() - self.Born < self.Life + 0.02
end

function EFFECT:Render()
	local k = self.K
	if not k then return end
	local age = CurTime() - self.Born
	if age < 0.03 then
		render.SetMaterial(FLASH)
		local s = k.size * 5 * (1 - age / 0.03)
		render.DrawSprite(self.Start + self.Dir * s * 0.4, s, s, self.Col)
	end
	local d = math.min(k.speed * age, self.Reach)
	local tip = self.Start + self.Dir * d
	local tail = self.Start + self.Dir * math.max(0, d - k.len)
	render.SetMaterial(CORE)
	render.DrawBeam(tail, tip, k.size, 0, 1, self.Col)
	render.SetMaterial(GLOW)
	render.DrawSprite(tip, k.size * 3, k.size * 3, self.Col)
	render.DrawSprite(tip, k.size * 1.2, k.size * 1.2, WHITE)
end
