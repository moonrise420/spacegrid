-- SpaceGrid: the spinal lance fires (lua/entities/spacegrid_lance.lua): one thick straight beam with a bright core
-- from the emitter to where it hit, a flash at both ends, sparks where it hit. Short-lived; it follows the emitter
-- while the ship moves. Data: Start = the emitter's throat, Origin = the end, Magnitude = the beam's width,
-- Flags 1 = it hit something (2 = a shield), Entity = the lance.
local GLOW = Material("sprites/light_glow02_add")
local BEAM = Material("effects/laser1")                 -- (a thin bright line: only the core)
local BODY = Material("effects/blueblacklargebeam")     -- (fills its width: the beam itself)
local C = Color(130, 205, 255)
local BLUE, WHITE = Color(130, 205, 255), Color(255, 255, 255)   -- (their alpha set per draw: no new colours each frame)
local LIFE = 0.85

function EFFECT:Init(fx)
	self.Start, self.End = fx:GetStart(), fx:GetOrigin()
	self.W = math.max(fx:GetMagnitude(), 8)
	local flags = fx:GetFlags()
	self.Hit = bit.band(flags, 1) ~= 0
	self.Shield = bit.band(flags, 2) ~= 0
	self.Born = CurTime()
	self.Len = (self.End - self.Start):Length()
	self.Lance = fx:GetEntity()
	if IsValid(self.Lance) then self.LStart = self.Lance:WorldToLocal(self.Start) end
	self.Pad = Vector(self.W * 3, self.W * 3, self.W * 3)
	self:SetRenderBoundsWS(self.Start, self.End, self.Pad)
	local dl = DynamicLight(math.random(16001, 20000))
	if dl then
		dl.pos, dl.r, dl.g, dl.b, dl.brightness = self.Start, C.r, C.g, C.b, 5
		dl.size, dl.decay, dl.dietime = 300 + self.W * 6, 900, CurTime() + 0.35
	end
	if not self.Hit then return end
	local back = (self.Start - self.End):GetNormalized()
	local dh = DynamicLight(math.random(20001, 24000))
	if dh then
		dh.pos, dh.r, dh.g, dh.b, dh.brightness = self.End + back * 16, C.r, C.g, C.b, 6
		dh.size, dh.decay, dh.dietime = 350 + self.W * 8, 900, CurTime() + 0.4
	end
	local em = ParticleEmitter(self.End)
	if em then
		local big = self.W / 30
		for _ = 1, math.Clamp(math.Round(10 * big), 8, 24) do
			local p = em:Add("effects/spark", self.End)
			if p then
				p:SetVelocity((back + VectorRand() * 0.9):GetNormalized() * math.Rand(250, 700) * big)
				p:SetDieTime(math.Rand(0.3, 0.8))
				p:SetStartAlpha(255); p:SetEndAlpha(0)
				p:SetStartSize(3 * big); p:SetEndSize(0)
				p:SetStartLength(20 * big); p:SetEndLength(3)
				p:SetColor(C.r, C.g, C.b)
				p:SetGravity(Vector(0, 0, -250))
			end
		end
		em:Finish()
	end
end

function EFFECT:Think()
	if CurTime() - self.Born > LIFE then return false end
	-- the beam's root stays in the emitter while the ship moves; a beam that hit nothing moves along with it
	local l = self.Lance
	if IsValid(l) and self.LStart then
		self.Start = l:LocalToWorld(self.LStart)
		if not self.Hit then self.End = self.Start + l:GetForward() * self.Len end
	end
	self:SetRenderBoundsWS(self.Start, self.End, self.Pad)
	return true
end

function EFFECT:Render()
	local age = CurTime() - self.Born
	local f = math.Clamp(age / LIFE, 0, 1)
	local a = (1 - f) ^ 1.5
	local flash = age < 0.12 and (1 - age / 0.12) or 0
	local w = self.W * (0.55 + 0.45 * (1 - f) ^ 0.5) * (1 + 0.4 * flash)
	render.SetMaterial(GLOW)
	BLUE.a = 110 * a
	render.DrawBeam(self.Start, self.End, w * 2.6, 0, 1, BLUE)     -- the glow round it
	BLUE.a, WHITE.a = 255 * a, 255 * a
	render.SetMaterial(BODY)
	render.DrawBeam(self.Start, self.End, w, 0, self.Len / 256, BLUE)   -- the beam
	render.SetMaterial(BEAM)
	render.DrawBeam(self.Start, self.End, w * 0.5, 0, 1, WHITE)    -- its white core
	render.DrawBeam(self.Start, self.End, w * 0.5, 0, 1, WHITE)
	render.SetMaterial(GLOW)
	local s = self.W * (2.5 + 5 * flash) * (0.4 + 0.6 * a)
	render.DrawSprite(self.Start, s * 1.6, s * 1.6, BLUE)
	render.DrawSprite(self.Start, s * 0.6, s * 0.6, WHITE)
	if self.Hit then
		local h = self.W * (self.Shield and 4 or 3) * (1 + 2.5 * flash) * (0.5 + 0.5 * a)
		render.DrawSprite(self.End, h * 1.8, h * 1.8, BLUE)
		render.DrawSprite(self.End, h * 0.7, h * 0.7, WHITE)
	end
end
