-- SpaceGrid: a gun's shot in flight (lua/spacegrid/sh_weapons.lua): a glowing bolt, or a rail slug's straight trail,
-- and the flash at the muzzle. It flies as the server's bolt does and stops at the first thing it meets that is not
-- its own ship (the server decides the hit and sends spacegrid_hit).
local GLOW = Material("sprites/light_glow02_add")
local CORE = Material("effects/laser1")
local FLASH = Material("effects/muzzleflash1")

function EFFECT:Init(fx)
	local class = SpaceGrid.Weapons.ClassOf[math.Round(fx:GetScale())]
	self.K = class and SpaceGrid.Weapons.Kinds[class]
	if not self.K then self.Dead = true return end
	self.Start, self.Dir = fx:GetOrigin(), fx:GetNormal()
	self.Pos = self.Start
	self.Born = CurTime()
	self.Gun = fx:GetEntity()
	self.Hull = IsValid(self.Gun) and self.Gun:GetParent() or NULL
	self.Filter = { self.Gun, self.Hull }
	self:SetRenderBoundsWS(self.Start, self.Start + self.Dir * 64)
	local dl = DynamicLight(self:EntIndex() + 4096 + math.random(0, 1000))
	if dl then
		local c = self.K.color
		dl.pos, dl.r, dl.g, dl.b, dl.brightness = self.Start, c.r, c.g, c.b, 2
		dl.size, dl.decay, dl.dietime = 120 + self.K.size * 8, 1200, CurTime() + 0.12
	end
end

-- the own ship's parts (its hull at the top of their parents) do not stop the drawn bolt either
local function ownShip(self, e)
	local top, n = e, 0
	while IsValid(top:GetParent()) and n < 8 do top, n = top:GetParent(), n + 1 end
	return top == self.Hull
end

function EFFECT:Think()
	if self.Dead then return false end
	local k = self.K
	local age = CurTime() - self.Born
	if age > k.life then return false end
	local to = self.Start + self.Dir * (k.speed * age)
	if not self.Stop then
		for _ = 1, 4 do
			local tr = util.TraceLine({ start = self.Pos, endpos = to, filter = self.Filter, mask = MASK_SHOT })
			if tr.Hit and IsValid(tr.Entity) and ownShip(self, tr.Entity) then
				self.Filter[#self.Filter + 1] = tr.Entity
			else
				if tr.Hit then self.Stop = tr.HitPos end
				break
			end
		end
	end
	if self.Stop and (to - self.Start):LengthSqr() >= (self.Stop - self.Start):LengthSqr() then
		self.Pos = self.Stop
		self.Ended = self.Ended or CurTime()
	else
		self.Pos = to
	end
	if self.Ended and CurTime() - self.Ended > (k.rail and 0.25 or 0) then return false end
	self:SetRenderBoundsWS(self.Start, self.Pos, Vector(64, 64, 64))
	return true
end

function EFFECT:Render()
	local k = self.K
	if not k then return end
	local c = k.color
	local age = CurTime() - self.Born
	-- the muzzle flash, the first moment
	if age < 0.06 then
		render.SetMaterial(FLASH)
		local s = k.size * (k.rail and 5 or 3) * (1 - age / 0.06)
		render.DrawSprite(self.Start + self.Dir * s * 0.4, s, s, Color(c.r, c.g, c.b, 255))
	end
	if k.rail then
		-- a straight trail from the muzzle to where the slug is, fading
		local a = self.Ended and math.max(0, 1 - (CurTime() - self.Ended) / 0.25) or 1
		render.SetMaterial(CORE)
		render.DrawBeam(self.Start, self.Pos, k.size * a, 0, 1, Color(c.r, c.g, c.b, 255 * a))
		render.SetMaterial(GLOW)
		render.DrawSprite(self.Pos, k.size * 6, k.size * 6, Color(c.r, c.g, c.b, 255 * a))
		return
	end
	if self.Ended then return end
	local tail = self.Pos - self.Dir * math.min(k.len, (self.Pos - self.Start):Length())
	render.SetMaterial(CORE)
	render.DrawBeam(tail, self.Pos, k.size, 0, 1, Color(c.r, c.g, c.b, 255))
	render.SetMaterial(GLOW)
	render.DrawSprite(self.Pos, k.size * 3.2, k.size * 3.2, Color(c.r, c.g, c.b, 255))
	render.DrawSprite(self.Pos, k.size * 1.4, k.size * 1.4, Color(255, 255, 255, 255))
end
