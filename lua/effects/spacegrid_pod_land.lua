-- SpaceGrid: an escape pod touches down (spacegrid_pod.lua): a ring of dust thrown out flat round where it stands.
-- Scale: 1 the capsule, 1.4 the lifeboat and the drop pod.
function EFFECT:Init(fx)
	local pos = fx:GetOrigin()
	local sc = math.max(fx:GetScale(), 0.5)
	self.Born = CurTime()
	local em = ParticleEmitter(pos)
	if not em then return end
	for _ = 1, 16 do
		local a = math.Rand(0, math.pi * 2)
		local side = Vector(math.cos(a), math.sin(a), 0)
		local p = em:Add("particle/smokesprites_000" .. math.random(1, 9), pos + side * 24 * sc + Vector(0, 0, 6))
		if p then
			p:SetVelocity(side * math.Rand(120, 260) * sc + Vector(0, 0, math.Rand(10, 40)))
			p:SetAirResistance(110)
			p:SetDieTime(math.Rand(1.0, 1.6))
			p:SetStartAlpha(130)
			p:SetEndAlpha(0)
			p:SetStartSize(12 * sc)
			p:SetEndSize(math.Rand(40, 60) * sc)
			p:SetRoll(math.Rand(0, 360))
			p:SetRollDelta(math.Rand(-0.6, 0.6))
			p:SetColor(math.random(150, 175), math.random(135, 155), math.random(110, 130))
		end
	end
	em:Finish()
end

function EFFECT:Think() return false end
function EFFECT:Render() end
