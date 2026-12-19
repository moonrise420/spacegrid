-- SpaceGrid: the phase torpedo's ripple (spacegrid_phase_torpedo.lua, spacegrid_phasetube.lua): three violet rings
-- grow one after another round the point, across `normal`, and fade, with a soft flash. Scale 1: where a torpedo goes
-- through a shield bubble (the shield takes nothing: it only shimmers); less (0.3): the launch at the tube's muzzle.
local RING = Material("effects/select_ring")
local GLOW = Material("sprites/light_glow02_add")
local cRing, cGlow = Color(190, 120, 255), Color(170, 90, 255)

function EFFECT:Init(fx)
	self.Pos = fx:GetOrigin()
	local n = fx:GetNormal()
	if n:LengthSqr() < 0.01 then n = Vector(0, 0, 1) end
	self.Normal = n
	self.Big = math.Clamp(fx:GetScale(), 0.1, 3)
	self.Born = CurTime()
	self.Life = 0.55 + 0.35 * self.Big
	self.Roll = math.Rand(0, 360)
	local r = 160 * self.Big
	self:SetRenderBoundsWS(self.Pos - Vector(r, r, r), self.Pos + Vector(r, r, r))
	if self.Big >= 0.6 then
		local dl = DynamicLight(math.random(20001, 24000))
		if dl then
			dl.pos, dl.r, dl.g, dl.b, dl.brightness = self.Pos + n * 10, 170, 90, 255, 2
			dl.size, dl.decay, dl.dietime = 300 * self.Big, 900, CurTime() + 0.4
		end
	end
end

function EFFECT:Think()
	return CurTime() - self.Born < self.Life
end

function EFFECT:Render()
	local t = CurTime() - self.Born
	local life = self.Life
	local pos, n = self.Pos, self.Normal
	render.SetMaterial(RING)
	for i = 0, 2 do
		local f = (t - i * 0.12 * self.Big) / (life - 0.24 * self.Big)
		if f > 0 and f < 1 then
			local s = (14 + 140 * f) * self.Big
			cRing.a = 255 * (1 - f) ^ 1.5
			-- (both faces: it is seen from inside the bubble too)
			render.DrawQuadEasy(pos, n, s, s, cRing, self.Roll + i * 40)
			render.DrawQuadEasy(pos, -n, s, s, cRing, self.Roll + i * 40)
		end
	end
	local g = 1 - t / life
	if g > 0 then
		cGlow.a = 255 * g
		local s = 110 * self.Big * (0.5 + 0.5 * g)
		render.SetMaterial(GLOW)
		render.DrawSprite(pos, s, s, cGlow)
	end
end
