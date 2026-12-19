-- SpaceGrid: a missile leaves its tube (spacegrid_missile_rack.lua): a short flash at the tube's mouth and a puff of
-- smoke blown out sideways along the plate.
local GLOW = Material("sprites/light_glow02_add")
local LIFE = 0.16
local cFlash, cCore = Color(255, 190, 120), Color(255, 250, 235)

function EFFECT:Init(fx)
	self.Pos, self.Normal = fx:GetOrigin(), fx:GetNormal()
	self.Born = CurTime()
	self:SetRenderBoundsWS(self.Pos - Vector(80, 80, 80), self.Pos + Vector(80, 80, 80))
	local em = ParticleEmitter(self.Pos)
	if not em then return end
	local n = self.Normal
	for _ = 1, 6 do
		local p = em:Add("particle/smokesprites_000" .. math.random(1, 9), self.Pos + n * 4)
		if p then
			-- (out of the tube and spreading over the plate)
			local side = VectorRand()
			side:Sub(n * side:Dot(n))
			side:Normalize()
			p:SetVelocity(n * math.Rand(40, 120) + side * math.Rand(60, 160))
			p:SetAirResistance(80)
			p:SetDieTime(math.Rand(0.6, 1.0))
			p:SetStartAlpha(140)
			p:SetEndAlpha(0)
			p:SetStartSize(8)
			p:SetEndSize(math.Rand(26, 36))
			p:SetRoll(math.Rand(0, 360))
			p:SetRollDelta(math.Rand(-1, 1))
			local g = math.random(175, 210)
			p:SetColor(g, g, g)
		end
	end
	em:Finish()
end

function EFFECT:Think()
	return CurTime() - self.Born < LIFE
end

function EFFECT:Render()
	local f = 1 - (CurTime() - self.Born) / LIFE
	if f <= 0 then return end
	local s = 70 * (0.4 + 0.6 * f)
	cFlash.a, cCore.a = 255 * f, 255 * f
	render.SetMaterial(GLOW)
	render.DrawSprite(self.Pos + self.Normal * 14, s, s, cFlash)
	render.DrawSprite(self.Pos + self.Normal * 10, s * 0.4, s * 0.4, cCore)
end
