-- SpaceGrid: an escape pod leaves its dock (spacegrid_pod_dock.lua): a blue flash at the dock's mouth and a ring of
-- white vapour blown out round it (the seal letting go). Scale: 1 the capsule / drop pod, 1.5 the lifeboat.
local GLOW = Material("sprites/light_glow02_add")
local LIFE = 0.25
local cFlash, cCore = Color(130, 195, 255), Color(240, 250, 255)

function EFFECT:Init(fx)
	self.Pos, self.Normal = fx:GetOrigin(), fx:GetNormal()
	self.Scale = math.max(fx:GetScale(), 0.5)
	self.Born = CurTime()
	local r = 120 * self.Scale
	self:SetRenderBoundsWS(self.Pos - Vector(r, r, r), self.Pos + Vector(r, r, r))
	local em = ParticleEmitter(self.Pos)
	if not em then return end
	local n = self.Normal
	for i = 1, 12 do
		-- (round the mouth, out sideways and a little outwards)
		local side = VectorRand()
		side:Sub(n * side:Dot(n))
		side:Normalize()
		local p = em:Add("particle/smokesprites_000" .. math.random(1, 9), self.Pos + side * 20 * self.Scale + n * 6)
		if p then
			p:SetVelocity(side * math.Rand(90, 200) * self.Scale + n * math.Rand(20, 90))
			p:SetAirResistance(90)
			p:SetDieTime(math.Rand(0.7, 1.2))
			p:SetStartAlpha(i <= 4 and 170 or 120)
			p:SetEndAlpha(0)
			p:SetStartSize(10 * self.Scale)
			p:SetEndSize(math.Rand(30, 46) * self.Scale)
			p:SetRoll(math.Rand(0, 360))
			p:SetRollDelta(math.Rand(-1, 1))
			local g = math.random(215, 240)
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
	local s = 110 * self.Scale * (0.4 + 0.6 * f)
	cFlash.a, cCore.a = 255 * f, 255 * f
	render.SetMaterial(GLOW)
	render.DrawSprite(self.Pos + self.Normal * 16, s, s, cFlash)
	render.DrawSprite(self.Pos + self.Normal * 10, s * 0.35, s * 0.35, cCore)
end
