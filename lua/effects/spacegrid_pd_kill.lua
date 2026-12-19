-- SpaceGrid: a point defence's tracer meets a threat (lua/spacegrid/sh_weapons.lua W.KillThreat): scale 1 = shot down (a
-- flash, a burst of sparks, a puff of smoke and burning bits), 0 = only hit (a few sparks). No sound here: the server
-- plays the point defence's own hit sound.
local GLOW = Material("sprites/light_glow02_add")
local FLASHCOL = Color(255, 200, 120, 255)

function EFFECT:Init(fx)
	self.Pos, self.Normal = fx:GetOrigin(), fx:GetNormal()
	self.Big = fx:GetScale() >= 1
	self.Born = CurTime()
	self.Life = self.Big and 0.4 or 0.12
	self.Col = Color(FLASHCOL.r, FLASHCOL.g, FLASHCOL.b, 255)
	self:SetRenderBoundsWS(self.Pos - Vector(128, 128, 128), self.Pos + Vector(128, 128, 128))
	if self.Big then
		local dl = DynamicLight(math.random(16001, 20000))
		if dl then
			dl.pos, dl.r, dl.g, dl.b, dl.brightness = self.Pos, 255, 190, 110, 3
			dl.size, dl.decay, dl.dietime = 260, 900, CurTime() + 0.3
		end
	end
	local em = ParticleEmitter(self.Pos)
	if not em then return end
	for _ = 1, self.Big and 16 or 4 do
		local p = em:Add("effects/spark", self.Pos)
		if p then
			p:SetVelocity(VectorRand():GetNormalized() * math.Rand(150, self.Big and 600 or 300))
			p:SetDieTime(math.Rand(0.2, self.Big and 0.7 or 0.35))
			p:SetStartAlpha(255); p:SetEndAlpha(0)
			p:SetStartSize(self.Big and 3 or 1.5); p:SetEndSize(0)
			p:SetStartLength(self.Big and 14 or 6); p:SetEndLength(2)
			p:SetColor(255, 200, 120)
			p:SetGravity(Vector(0, 0, -300))
		end
	end
	if self.Big then
		for _ = 1, 3 do
			local p = em:Add("effects/fire_cloud1", self.Pos + VectorRand() * 6)
			if p then
				p:SetVelocity(VectorRand() * 60)
				p:SetDieTime(math.Rand(0.15, 0.3))
				p:SetStartAlpha(220); p:SetEndAlpha(0)
				p:SetStartSize(math.Rand(14, 22)); p:SetEndSize(4)
				p:SetRoll(math.Rand(0, 360))
			end
		end
		for _ = 1, 4 do
			local p = em:Add("particles/smokey", self.Pos + VectorRand() * 8)
			if p then
				p:SetVelocity(VectorRand() * 40)
				p:SetDieTime(math.Rand(1.2, 2))
				p:SetStartAlpha(110); p:SetEndAlpha(0)
				p:SetStartSize(math.Rand(16, 26)); p:SetEndSize(math.Rand(50, 70))
				p:SetRoll(math.Rand(0, 360)); p:SetRollDelta(math.Rand(-0.5, 0.5))
				p:SetColor(70, 66, 62)
				p:SetAirResistance(60)
			end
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
	local s = (self.Big and 110 or 26) * (0.5 + f * 0.5)
	self.Col.a = 255 * f
	render.SetMaterial(GLOW)
	render.DrawSprite(self.Pos, s, s, self.Col)
	render.DrawSprite(self.Pos, s * 0.35, s * 0.35, Color(255, 255, 255, 255 * f))
end
