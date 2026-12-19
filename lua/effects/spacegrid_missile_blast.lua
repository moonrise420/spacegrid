-- SpaceGrid: a missile explodes (spacegrid_missile.lua). Scale 1: a hit - a fireball, smoke, sparks, a short light;
-- less (0.35): shot down or burnt out - a small burst.
local GLOW = Material("sprites/light_glow02_add")
local cFlash, cCore = Color(255, 170, 80), Color(255, 245, 220)

function EFFECT:Init(fx)
	self.Pos, self.Normal = fx:GetOrigin(), fx:GetNormal()
	local big = math.Clamp(fx:GetScale(), 0.2, 2)
	self.Big = big
	self.Born = CurTime()
	self.Life = 0.15 + 0.2 * big
	self:SetRenderBoundsWS(self.Pos - Vector(200, 200, 200) * big, self.Pos + Vector(200, 200, 200) * big)
	if big >= 0.6 then
		local dl = DynamicLight(math.random(8192, 16000))
		if dl then
			dl.pos, dl.r, dl.g, dl.b, dl.brightness = self.Pos + self.Normal * 16, 255, 160, 70, 4
			dl.size, dl.decay, dl.dietime = 420 * big, 1600, CurTime() + 0.35
		end
	end
	local em = ParticleEmitter(self.Pos)
	if not em then return end
	local n = self.Normal
	-- the fireball
	for _ = 1, math.Round(8 * big) + 1 do
		local p = em:Add("particles/flamelet" .. math.random(1, 5), self.Pos + VectorRand() * 10 * big)
		if p then
			p:SetVelocity((n * 0.6 + VectorRand()):GetNormalized() * math.Rand(60, 220) * big)
			p:SetAirResistance(120)
			p:SetDieTime(math.Rand(0.35, 0.6))
			p:SetStartAlpha(255)
			p:SetEndAlpha(0)
			p:SetStartSize(math.Rand(18, 30) * big)
			p:SetEndSize(math.Rand(50, 70) * big)
			p:SetRoll(math.Rand(0, 360))
			p:SetRollDelta(math.Rand(-2, 2))
		end
	end
	-- the smoke after it
	for _ = 1, math.Round(7 * big) + 1 do
		local p = em:Add("particle/smokesprites_000" .. math.random(1, 9), self.Pos + VectorRand() * 14 * big)
		if p then
			p:SetVelocity((n * 0.5 + VectorRand()):GetNormalized() * math.Rand(40, 140) * big)
			p:SetAirResistance(70)
			p:SetDieTime(math.Rand(1.2, 2.0))
			p:SetStartAlpha(150)
			p:SetEndAlpha(0)
			p:SetStartSize(math.Rand(20, 34) * big)
			p:SetEndSize(math.Rand(80, 110) * big)
			p:SetRoll(math.Rand(0, 360))
			p:SetRollDelta(math.Rand(-0.6, 0.6))
			local g = math.random(60, 95)
			p:SetColor(g, g, g)
		end
	end
	-- sparks and bits flying off
	for _ = 1, math.Round(10 * big) + 2 do
		local p = em:Add("effects/spark", self.Pos)
		if p then
			p:SetVelocity((n + VectorRand() * 1.1):GetNormalized() * math.Rand(250, 650) * big)
			p:SetDieTime(math.Rand(0.3, 0.7))
			p:SetStartAlpha(255)
			p:SetEndAlpha(0)
			p:SetStartSize(3 * big)
			p:SetEndSize(0)
			p:SetStartLength(18 * big)
			p:SetEndLength(3)
			p:SetColor(255, 200, 120)
			p:SetGravity(Vector(0, 0, -400))
		end
	end
	em:Finish()
end

function EFFECT:Think()
	return CurTime() - self.Born < self.Life
end

function EFFECT:Render()
	local f = 1 - (CurTime() - self.Born) / self.Life
	if f <= 0 then return end
	local s = 260 * self.Big * (0.45 + 0.55 * f)
	cFlash.a, cCore.a = 255 * f, 255 * f
	render.SetMaterial(GLOW)
	render.DrawSprite(self.Pos + self.Normal * 6, s, s, cFlash)
	render.DrawSprite(self.Pos + self.Normal * 6, s * 0.4, s * 0.4, cCore)
end
