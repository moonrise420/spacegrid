-- SpaceGrid: a gun's shot hits (lua/spacegrid/sh_weapons.lua): a flash in the gun's colour, sparks, a short light.
local GLOW = Material("sprites/light_glow02_add")

function EFFECT:Init(fx)
	local class = SpaceGrid.Weapons.ClassOf[math.Round(fx:GetScale())]
	self.K = class and SpaceGrid.Weapons.Kinds[class]
	self.Pos, self.Normal = fx:GetOrigin(), fx:GetNormal()
	self.Born = CurTime()
	if not self.K then return end
	local c, big = self.K.color, self.K.rail and 2.2 or (self.K.size / 6)
	self.Life = 0.18 + 0.12 * big
	self:SetRenderBoundsWS(self.Pos - Vector(64, 64, 64) * big, self.Pos + Vector(64, 64, 64) * big)
	local dl = DynamicLight(math.random(8192, 16000))
	if dl then
		dl.pos, dl.r, dl.g, dl.b, dl.brightness = self.Pos + self.Normal * 8, c.r, c.g, c.b, 3
		dl.size, dl.decay, dl.dietime = 160 * big, 1500, CurTime() + 0.2
	end
	local em = ParticleEmitter(self.Pos)
	if em then
		for _ = 1, math.Round(6 * big) do
			local p = em:Add("effects/spark", self.Pos)
			if p then
				p:SetVelocity((self.Normal + VectorRand() * 0.8):GetNormalized() * math.Rand(120, 380) * big)
				p:SetDieTime(math.Rand(0.2, 0.5))
				p:SetStartAlpha(255); p:SetEndAlpha(0)
				p:SetStartSize(2 * big); p:SetEndSize(0)
				p:SetStartLength(10 * big); p:SetEndLength(2)
				p:SetColor(c.r, c.g, c.b)
				p:SetGravity(Vector(0, 0, -300))
			end
		end
		em:Finish()
	end
end

function EFFECT:Think()
	return self.K ~= nil and CurTime() - self.Born < self.Life
end

function EFFECT:Render()
	local c = self.K.color
	local f = 1 - (CurTime() - self.Born) / self.Life
	local s = (self.K.rail and 90 or self.K.size * 7) * (0.5 + f * 0.5)
	render.SetMaterial(GLOW)
	render.DrawSprite(self.Pos + self.Normal * 2, s, s, Color(c.r, c.g, c.b, 255 * f))
	render.DrawSprite(self.Pos + self.Normal * 2, s * 0.4, s * 0.4, Color(255, 255, 255, 255 * f))
end
