-- SpaceGrid: SpaceGrid Point Defence - shoots down what flies at its own ship: the missile rack's missiles, AGP's drones,
-- HL2 rockets, crossbow bolts and grenades (SpaceGrid.Weapons.ThreatClasses), never those of its own ship. It works by
-- itself: it is no ship's gun (no Fire input, so StarCore's fire control leaves it alone). Of the threats within 3000
-- units whose path passes the ship it takes the one that gets there first (SpaceGrid.Weapons.PickThreat), turns fast,
-- spins its six barrels up and fires short bursts of tracers; a tracer that meets the threat kills it
-- (SpaceGrid.Weapons.KillThreat), anything else it hits takes a scratch. The sensor eye looks at the target.
-- Wiremod: input On (1 = on; unwired = on); outputs Target (entity), Kills, Active (1 = it has a target).
-- Turning, aiming and the tracers' flight are the guns' own (spacegrid_weapon.lua, lua/spacegrid/sh_weapons.lua).
AddCSLuaFile()
ENT.Type = "anim"
ENT.Base = "spacegrid_weapon"
ENT.PrintName = "SpaceGrid Point Defence"
ENT.Author = "SpaceGrid"
ENT.Spawnable = false

if SERVER then
	function ENT:SGWire()
		self.SGInput = { On = 1 }
		self.SGKills = 0
		if not WireLib then return end
		self.Inputs = WireLib.CreateInputs(self, { "On" })
		self.Outputs = WireLib.CreateSpecialOutputs(self, { "Target", "Kills", "Active" }, { "ENTITY", "NORMAL", "NORMAL" })
	end

	-- on unless a wire says 0 (an input without a wire is on: the default)
	function ENT:SGOn()
		local W = SpaceGrid.Weapons
		if not (W.On() and W.CV.pd:GetBool()) then return false end
		local inp = self.Inputs and self.Inputs.On
		if inp and not IsValid(inp.Src) then return true end
		return (tonumber(self.SGInput.On) or 0) ~= 0
	end

	-- the line from the muzzle to the target is free of the own ship (checked 10 times a second)
	function ENT:SGClear(mouth, t, now)
		if now < (self.SGClearAt or 0) then return self.SGClearOk end
		self.SGClearAt = now + 0.1
		local W = SpaceGrid.Weapons
		local hull, own = self:GetParent(), W.ShipOf(self)
		local tr = util.TraceLine({ start = mouth, endpos = t:WorldSpaceCenter(), filter = self, mask = MASK_SHOT })
		local e = tr.Entity
		local blocked = tr.Hit and IsValid(e) and e ~= t and (e == hull or W.ShipOf(e) == own or W.ShipOf(e) == hull)
		self.SGClearOk = not blocked
		return self.SGClearOk
	end

	-- the spin loop: it runs up when the barrels start, runs down and fades when they stop
	function ENT:SGSpinSound(on)
		local snd = self:SGSounds()
		if not (snd and snd.spin) then return end
		if on and not self.SGSpinOn then
			self.SGSpinOn = true
			if not self.SGSpinLoop then
				self.SGSpinLoop = CreateSound(self, snd.spin)
				self.SGSpinLoop:SetSoundLevel(70)
			end
			self.SGSpinLoop:PlayEx(0.5, 60)
			self.SGSpinLoop:ChangePitch(100, 0.3)
		elseif not on and self.SGSpinOn then
			self.SGSpinOn = nil
			self.SGSpinLoop:ChangePitch(60, 0.6)
			self.SGSpinLoop:FadeOut(0.6)
		end
	end

	function ENT:Think()
		local k = self:SGKind()
		if not k then return end
		local W = SpaceGrid.Weapons
		local now, dt = CurTime(), FrameTime()
		local pos, base = self:GetPos(), self:GetAngles()
		local on = self:SGOn()
		if self:GetOff() == on then self:SetOff(not on) end
		-- the target: looked for 10 times a second, dropped at once when it is gone or shot down
		local t = self.SGTarget
		if not on or not IsValid(t) or t.SGPDDead then t = nil end
		if now >= (self.SGScan or 0) then
			self.SGScan = now + 0.1
			t = on and W.PickThreat(self, k, t) or nil
		end
		if t ~= self.SGTarget then
			self.SGTarget = t
			self:SetTarget(t or NULL)
			self.SGBurst, self.SGClearAt = 0, 0
			if t then
				local snd = self:SGSounds()
				if snd and snd.found then SpaceGrid.Play(self, snd.found, 70, 0.6) end
			end
		end
		-- aim where the target will be when a tracer gets there; without one it holds still a moment, then rests
		local gy, gp
		if t then
			self.SGIdle = nil
			local at, v = t:WorldSpaceCenter(), W.ThreatVel(t)
			local aim = at
			for _ = 1, 2 do aim = at + v * (pos:Distance(aim) / k.speed) end
			self.SGAim = aim
			gy, gp = W.AimAngles(k, pos, base, aim)
		else
			self.SGIdle = self.SGIdle or now
			if now - self.SGIdle > 2 then gy, gp = 0, 0 else gy, gp = self:GetYaw(), self:GetPitch() end
		end
		gp = math.Clamp(gp, k.pitchMin, k.pitchMax)
		local y = W.Approach(self:GetYaw(), gy, k.yawSpeed * dt)
		local p = W.Approach(self:GetPitch(), gp, k.pitchSpeed * dt)
		local turning = y ~= self:GetYaw() or p ~= self:GetPitch()
		if y ~= self:GetYaw() then self:SetYaw(y) end
		if p ~= self:GetPitch() then self:SetPitch(p) end
		self:SGTurnSound(turning)
		-- the barrels spin while it has a target (and a moment between two)
		if t then
			self.SGSpinLast = now
			self.SGSpinSince = self.SGSpinSince or now
		elseif self.SGSpinSince and now - (self.SGSpinLast or 0) > 0.6 then
			self.SGSpinSince = nil
		end
		self:SGSpinSound(self.SGSpinSince ~= nil)
		-- fire: spun up, the barrels on the aim (within 2 degrees), nothing of the own ship in the way; bursts
		if t and now - self.SGSpinSince >= k.spinUp and now >= (self.SGNext or 0) then
			local _, dir, mouth = W.Barrel(k, pos, base, y, p, 1)
			local want = (self.SGAim - mouth):GetNormalized()
			if dir:Dot(want) > 0.9994 and self:SGClear(mouth, t, now) and self:SGPay(k) then
				W.Fire(self, k, mouth, (want + VectorRand() * k.spread):GetNormalized(), t)
				self.SGBurst = (self.SGBurst or 0) + 1
				if self.SGBurst >= k.burst then
					self.SGBurst = 0
					self.SGNext = now + k.burstPause
				else
					self.SGNext = now + k.interval
				end
				self.SGShots = self.SGShots + 1
				self:SetLastShot(now)
				local snd = self:SGSounds()
				if snd then SpaceGrid.Play(mouth, (snd.fire2 and self.SGShots % 2 == 0) and snd.fire2 or snd.fire, 80, 0.6) end
			end
		end
		if WireLib and self.Outputs then
			local te = t or NULL
			if self.SGOutT ~= te then self.SGOutT = te WireLib.TriggerOutput(self, "Target", te) end
			if self.SGOutK ~= self.SGKills then self.SGOutK = self.SGKills WireLib.TriggerOutput(self, "Kills", self.SGKills) end
			local act = t and 1 or 0
			if self.SGOutA ~= act then self.SGOutA = act WireLib.TriggerOutput(self, "Active", act) end
		end
		self:NextThink(now)
		return true
	end

	function ENT:OnRemove()
		if self.SGTurnLoop then self.SGTurnLoop:Stop() self.SGTurnLoop = nil end
		if self.SGSpinLoop then self.SGSpinLoop:Stop() self.SGSpinLoop = nil end
	end
else
	local function drawAt(ent, pos, ang)
		ent:SetRenderOrigin(pos); ent:SetRenderAngles(ang)
		ent:InvalidateBoneCache(); ent:SetupBones(); ent:DrawModel()
	end

	local function model(self, key, mdl)
		local m = self[key]
		if not IsValid(m) then
			m = ClientsideModel(mdl, RENDERGROUP_OPAQUE)
			if not IsValid(m) then return nil end
			m:SetNoDraw(true)
			self[key] = m
		end
		return m
	end

	-- how the game turns an angle round an axis (+1: right-handed), found once
	local RS
	local function rotSign()
		if RS then return RS end
		local a = Angle(0, 0, 0)
		a:RotateAroundAxis(Vector(0, 0, 1), 90)
		RS = a:Forward().y > 0 and 1 or -1
		return RS
	end

	function ENT:Draw()
		local k = self:SGKind()
		if not k then return end
		local gun, spin, eye = model(self, "SGGun", k.gun), model(self, "SGSpin", k.spin), model(self, "SGEye", k.eye)
		if not (gun and spin and eye) then return end
		local ft = FrameTime()
		-- smooth between the server's ticks (quicker than the big guns: it turns fast)
		local f = math.min(ft * 20, 1)
		self.SGY = self.SGY and math.NormalizeAngle(self.SGY + math.NormalizeAngle(self:GetYaw() - self.SGY) * f) or self:GetYaw()
		self.SGP = self.SGP and (self.SGP + (self:GetPitch() - self.SGP) * f) or self:GetPitch()
		local pos, base = self:GetPos(), self:GetAngles()
		local pv, dir, _, head, ga = SpaceGrid.Weapons.Barrel(k, pos, base, self.SGY, self.SGP, 1)
		drawAt(self, pos, head)
		drawAt(gun, pv, ga)
		-- the six barrels: spin up while it has a target, run down after
		local t = self:GetTarget()
		local busy = IsValid(t)
		local r = self.SGSpinRate or 0
		if busy then r = math.min(1, r + ft / k.spinUp) else r = math.max(0, r - ft * 0.8) end
		self.SGSpinRate = r
		self.SGSpinAng = ((self.SGSpinAng or 0) + r * 1000 * ft) % 360
		local sa = Angle(ga.p, ga.y, ga.r)
		sa:RotateAroundAxis(dir, self.SGSpinAng)
		drawAt(spin, pv, sa)
		-- the eye: on the target (it is there before the barrels), else a slow look round while switched on
		local ep = LocalToWorld(k.eyePos, angle_zero, pv, ga)
		local want
		if busy then
			want = t:WorldSpaceCenter() - ep
			want:Normalize()
		elseif not self:GetOff() then
			local a = math.rad(math.sin(CurTime() * 0.9) * 25)
			want = dir * math.cos(a) + ga:Up() * math.sin(a)
		else
			want = dir
		end
		local ed = self.SGEyeDir or dir
		ed = ed + (want - ed) * math.min(ft * 10, 1)
		ed:Normalize()
		self.SGEyeDir = ed
		local ea = Angle(ga.p, ga.y, ga.r)
		local deg = math.deg(math.acos(math.Clamp(dir:Dot(ed), -1, 1)))
		if deg > 0.2 then
			local axis = dir:Cross(ed)
			axis:Normalize()
			ea:RotateAroundAxis(axis, math.min(deg, 40) * rotSign())
		end
		drawAt(eye, ep, ea)
		self:SetRenderOrigin(); self:SetRenderAngles()
	end

	function ENT:OnRemove()
		for _, key in ipairs({ "SGGun", "SGSpin", "SGEye" }) do
			if IsValid(self[key]) then self[key]:Remove() end
			self[key] = nil
		end
	end
end
