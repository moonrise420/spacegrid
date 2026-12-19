-- SpaceGrid: a phase torpedo goes off (spacegrid_phase_torpedo.lua). Scale 1: a hit - a violet flash, a ring, violet
-- sparks and glowing bits, a short light; less (0.35): shot down or burnt out - a small burst.
local GLOW = Material("sprites/light_glow02_add")
local RING = Material("effects/select_ring")
local cFlash, cCore, cRing = Color(175, 95, 255), Color(245, 225, 255), Color(200, 140, 255)

function EFFECT:Init(fx)
	self.Pos = fx:GetOrigin()
	local n = fx:GetNormal()
	if n:LengthSqr() < 0.01 then n = Vector(0, 0, 1) end
	self.Normal = n
	local big = math.Clamp(fx:GetScale(), 0.2, 2)
	self.Big = big
	self.Born = CurTime()
	self.Life = 0.2 + 0.3 * big
	self.Roll = math.Rand(0, 360)
	self:SetRenderBoundsWS(self.Pos - Vector(220, 220, 220) * big, self.Pos + Vector(220, 220, 220) * big)
	if big >= 0.6 then
		local dl = DynamicLight(math.random(24001, 28000))
		if dl then
			dl.pos, dl.r, dl.g, dl.b, dl.brightness = self.Pos + n * 16, 175, 95, 255, 5
			dl.size, dl.decay, dl.dietime = 460 * big, 1600, CurTime() + 0.4
		end
	end
	local em = ParticleEmitter(self.Pos)
	if not em then return end
	-- glowing violet bits
	for _ = 1, math.Round(10 * big) + 1 do
		local p = em:Add("sprites/light_glow02_add", self.Pos + VectorRand() * 8 * big)
		if p then
			p:SetVelocity((n * 0.5 + VectorRand()):GetNormalized() * math.Rand(80, 260) * big)
			p:SetAirResistance(150)
			p:SetDieTime(math.Rand(0.35, 0.7))
			p:SetStartAlpha(255)
			p:SetEndAlpha(0)
			p:SetStartSize(math.Rand(20, 34) * big)
			p:SetEndSize(math.Rand(50, 80) * big)
			p:SetColor(170, 95, 255)
		end
	end
	-- sparks
	for _ = 1, math.Round(12 * big) + 2 do
		local p = em:Add("effects/spark", self.Pos)
		if p then
			p:SetVelocity((n + VectorRand() * 1.1):GetNormalized() * math.Rand(250, 700) * big)
			p:SetDieTime(math.Rand(0.3, 0.7))
			p:SetStartAlpha(255)
			p:SetEndAlpha(0)
			p:SetStartSize(3 * big)
			p:SetEndSize(0)
			p:SetStartLength(18 * big)
			p:SetEndLength(3)
			p:SetColor(215, 160, 255)
		end
	end
	-- a little dark smoke after it
	for _ = 1, math.Round(4 * big) do
		local p = em:Add("particle/smokesprites_000" .. math.random(1, 9), self.Pos + VectorRand() * 10 * big)
		if p then
			p:SetVelocity((n * 0.5 + VectorRand()):GetNormalized() * math.Rand(30, 100) * big)
			p:SetAirResistance(70)
			p:SetDieTime(math.Rand(1.0, 1.6))
			p:SetStartAlpha(110)
			p:SetEndAlpha(0)
			p:SetStartSize(math.Rand(18, 28) * big)
			p:SetEndSize(math.Rand(60, 90) * big)
			p:SetRoll(math.Rand(0, 360))
			p:SetRollDelta(math.Rand(-0.6, 0.6))
			p:SetColor(70, 60, 85)
		end
	end
	em:Finish()
end

function EFFECT:Think()
	return CurTime() - self.Born < self.Life
end

function EFFECT:Render()
	local t = (CurTime() - self.Born) / self.Life
	local f = 1 - t
	if f <= 0 then return end
	local pos = self.Pos + self.Normal * 6
	local s = 300 * self.Big * (0.45 + 0.55 * f)
	cFlash.a, cCore.a = 255 * f, 255 * f
	render.SetMaterial(GLOW)
	render.DrawSprite(pos, s, s, cFlash)
	render.DrawSprite(pos, s * 0.4, s * 0.4, cCore)
	-- the ring, growing across the surface it hit
	local r = (40 + 260 * t) * self.Big
	cRing.a = 220 * f
	render.SetMaterial(RING)
	render.DrawQuadEasy(pos, self.Normal, r, r, cRing, self.Roll)
	render.DrawQuadEasy(pos, -self.Normal, r, r, cRing, self.Roll)
end
