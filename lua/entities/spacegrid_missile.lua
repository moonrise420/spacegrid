-- SpaceGrid: a missile of the missile rack (spacegrid_missile_rack.lua). A real, light entity - point defence and players
-- can shoot it down (20 health: a small burst, no blast) - that the server flies itself, all missiles in one Tick hook
-- (no physics): out of its tube straight for 0.3 s, then onto its target with a limited turn, so it curves. Target: the
-- rack's Wire Entity, else the ship's StarCore target, else the rack's Wire Vector point (followed as it changes), else
-- straight on. After 10 s it bursts by itself. Its way is traced each tick from where it was to where it goes: through
-- its own ship and its own shield, stopped by other shields (bubble:Hit), and a hit explodes with blast damage to
-- everything near that is not its own ship (StarCore's hull damage hook turns it into hull damage).
-- For point defence: SpaceGrid.Missile.Live = the missiles in flight; m.SGShip = the launcher's ship (StarCore core or
-- hull, as SpaceGrid.Weapons.ShipOf gives it), m.SGHull = its hull, m:GetVelocity() = its velocity.
AddCSLuaFile()

ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "SpaceGrid Missile"
ENT.Author = "SpaceGrid"
ENT.Spawnable = false
ENT.DoNotDuplicate = true
ENT.DisableDuplicator = true
ENT.PhysgunDisabled = true
ENT.m_tblToolsAllowed = {}
ENT.RenderGroup = RENDERGROUP_BOTH
ENT.SGMissile = true

SpaceGrid.Missile = SpaceGrid.Missile or {}
local M = SpaceGrid.Missile
M.model = "models/spacegrid/w_missile.mdl"
M.health = 20          -- (point defence or a few bullets bring it down)
M.life = 10            -- seconds, then it bursts by itself
M.boost = 0.3          -- seconds straight out of the tube
M.v0, M.boostAccel = 450, 2600     -- units a second, units a second squared (1230 at the end of the boost)
M.accel, M.vmax = 1400, 2000
M.turn, M.turnGrow, M.turnMax = 110, 45, 320   -- degrees a second; it turns harder the longer it flies (no orbits)
M.damage = 200         -- the direct hit
M.radius, M.blast = 220, 120       -- the blast round it (the most at its middle, nothing at the edge)
M.shield = 8           -- a hit's strength on an Ascension Gates shield (1..20)
M.fuse = 40            -- it goes off this near its point (a point in empty space, or a target its trace missed)
M.speed = 1700         -- the average speed to a target ~2500 away (StarCore's aim ahead)
M.Live = M.Live or {}

if SERVER then
	local BUBBLE = { shield = true, ship_shield = true, shield_core_buble = true }
	local live = M.Live

	local function shipOf(e) return SpaceGrid.Weapons and SpaceGrid.Weapons.ShipOf and SpaceGrid.Weapons.ShipOf(e) end

	function ENT:Initialize()
		self:SetModel(M.model)
		self:SetMoveType(MOVETYPE_NONE)
		self:SetSolid(SOLID_OBB)
		self:SetCollisionBounds(Vector(-22, -7, -7), Vector(22, 7, 7))
		self:DrawShadow(false)
		self.SGHealth = M.health
	end

	-- a thing of the launcher's own ship: its hull, its parts and devices, its core, its own shield, its other missiles
	function ENT:SGOwn(e)
		if not IsValid(e) then return false end
		local hull = self.SGHull
		if e == hull or e == self.SGRack or e == self then return true end
		if e.SGMissile then return e.SGHull == hull end
		local s = shipOf(e)
		if s ~= nil and (s == self.SGShip or s == hull or (IsValid(hull) and s == hull.SGCore)) then return true end
		if BUBBLE[e:GetClass()] then
			local gen = e.Parent
			if not (isentity(gen) and IsValid(gen)) then gen = e:GetParent() end
			if not IsValid(gen) then gen = e:GetOwner() end
			return IsValid(gen) and self:SGOwn(gen)
		end
		return false
	end

	-- what its explosions count as: the rack (the device: StarCore and AGP know whose ship it is), the owner as attacker
	function ENT:SGDamageFrom()
		local inf = IsValid(self.SGRack) and self.SGRack or self
		local att = IsValid(self.SGOwner) and self.SGOwner or inf
		return inf, att
	end

	-- where it flies to now: the target (aimed ahead), the point, or nothing (straight on)
	function ENT:SGAim()
		local e = self.SGTarget
		if e ~= nil then
			if IsValid(e) and not self:SGOwn(e) then
				local p = e:LocalToWorld(e:OBBCenter())
				local t = math.min(p:Distance(self.SGPos) / math.max(self.SGSpeed, 600), 2)
				p:Add(e:GetVelocity() * t)
				self.SGPoint = p
				return p
			end
			self.SGTarget = nil   -- (gone: on to where it was last)
		end
		if self.SGFollow then
			-- the rack's Vector input as it is now (StarCore's crosshair point moves: the missiles follow it)
			local r = self.SGRack
			local v = IsValid(r) and r.SGInput and r.SGInput.Vector
			if isvector(v) and not v:IsZero() then self.SGPoint = v end
		end
		return self.SGPoint
	end

	-- turn the heading d toward w by at most `max` radians (the short way round)
	local function turnToward(d, w, max)
		local th = math.acos(math.Clamp(d:Dot(w), -1, 1))
		if th <= max then return w end
		if th > 3.1 then
			-- (straight behind it: round one side)
			local side = d:Cross(vector_up)
			if side:LengthSqr() < 0.01 then side = d:Cross(Vector(1, 0, 0)) end
			side:Normalize()
			w, th = side, math.pi / 2
		end
		local s = math.sin(th)
		local r = d * (math.sin(th - max) / s) + w * (math.sin(max) / s)
		r:Normalize()
		return r
	end

	-- the trace of one tick: through the own ship and its shield, to the first other thing
	function ENT:SGTrace(from, to)
		local filter = self.SGFilter
		for _ = 1, 6 do
			local tr
			if StarGate and StarGate.Trace and StarGate.Trace.New then
				tr = StarGate.Trace:New(from, to - from, filter)
			else
				tr = util.TraceLine({ start = from, endpos = to, filter = filter, mask = MASK_SHOT })
			end
			if not tr or not tr.Hit then return nil end
			local e = tr.Entity
			if not IsValid(e) then return tr end
			if self:SGOwn(e) then filter[#filter + 1] = e else return tr end
		end
		return nil
	end

	-- one tick of flight; false = it is gone
	function ENT:SGFly(dt, now)
		local age = now - self.SGBorn
		if age > M.life then self:SGBurst("expired") return false end
		local d = self.SGDir
		if age < M.boost then
			self.SGSpeed = self.SGSpeed + M.boostAccel * dt
		else
			self.SGSpeed = math.min(self.SGSpeed + M.accel * dt, M.vmax)
			local aim = self:SGAim()
			if aim then
				local want = aim - self.SGPos
				local dist = want:Length()
				if dist < self.SGSpeed * dt + M.fuse then
					-- the fuse: there (nothing was hit on the way)
					self:SGExplode(aim, -d, nil, "fuse")
					return false
				end
				want:Mul(1 / dist)
				d = turnToward(d, want, math.rad(math.min(M.turn + M.turnGrow * age, M.turnMax)) * dt)
				self.SGDir = d
			end
		end
		local vel = d * self.SGSpeed
		local carry = self.SGCarry
		if carry then
			-- (the launching ship's own speed, fading out)
			vel:Add(carry)
			carry:Mul(math.exp(-dt * 1.5))
			if carry:LengthSqr() < 4 then self.SGCarry = nil end
		end
		local from = self.SGPos
		local to = from + vel * dt
		local tr = self:SGTrace(from, to)
		if tr then
			if tr.HitSky then self:SGRemove() return false end
			if self:SGHit(tr) then return false end
		end
		self.SGPos = to
		self.SGVel = vel
		self:SetPos(to)
		self:SetAngles(d:Angle())
		self:SetLocalVelocity(vel)
		return true
	end

	-- it reached something; true = it is gone (a shield that is down lets it pass)
	function ENT:SGHit(tr)
		local e, pos = tr.Entity, tr.HitPos
		if IsValid(e) and BUBBLE[e:GetClass()] and e.Hit then
			local inf = self:SGDamageFrom()
			if e:Hit(inf, pos, M.shield, -self.SGDir) == false then
				self.SGFilter[#self.SGFilter + 1] = e
				return false
			end
			self:SGExplode(pos, tr.HitNormal, e, "shield")
			return true
		end
		self:SGExplode(pos, tr.HitNormal, IsValid(e) and e or nil, "hit")
		return true
	end

	-- the blast: everything near that is not the own ship, each ship once (its nearest part), less with distance
	function ENT:SGBlast(pos, skip)
		local inf, att = self:SGDamageFrom()
		local best = {}
		for _, e in ipairs(ents.FindInSphere(pos, M.radius)) do
			if IsValid(e) and not e.SGDead and not BUBBLE[e:GetClass()] and (e:IsPlayer() or e:IsNPC() or e:IsSolid())
				and not (e:IsWeapon() and IsValid(e:GetOwner())) and not self:SGOwn(e) then
				local key = shipOf(e) or e
				if key ~= skip then
					local dist = e:NearestPoint(pos):Distance(pos)
					local b = best[key]
					if not b or dist < b[2] then best[key] = { e, dist } end
				end
			end
		end
		for _, b in pairs(best) do
			local e, f = b[1], 1 - b[2] / M.radius
			if f > 0 and IsValid(e) then
				local d = DamageInfo()
				d:SetDamage(SpaceGrid.Weapons.Dmg(M.blast * f))
				d:SetDamageType(DMG_BLAST)
				d:SetAttacker(att)
				d:SetInflictor(inf)
				d:SetDamagePosition(pos)
				d:SetDamageForce((e:WorldSpaceCenter() - pos):GetNormalized() * M.blast * f * 60)
				e:TakeDamageInfo(d)
			end
		end
	end

	local function sounds() local w = SpaceGrid.Sounds and SpaceGrid.Sounds.weapons return w and w.spacegrid_missile_rack end

	-- the explosion: a direct hit on `e`, the blast round it (not behind a shield: the shield took it)
	function ENT:SGExplode(pos, normal, e, how)
		if self.SGDead then return end
		self.SGDead = true
		if how ~= "shield" then
			local inf, att = self:SGDamageFrom()
			local skip
			if IsValid(e) and not e:IsWorld() then
				local d = DamageInfo()
				d:SetDamage(SpaceGrid.Weapons.Dmg(M.damage))
				d:SetDamageType(DMG_BLAST)
				d:SetAttacker(att)
				d:SetInflictor(inf)
				d:SetDamagePosition(pos)
				d:SetDamageForce(self.SGDir * M.damage * 60)
				e:TakeDamageInfo(d)
				skip = shipOf(e) or e
			end
			self:SGBlast(pos, skip)
		end
		local fx = EffectData()
		fx:SetOrigin(pos)
		fx:SetNormal(normal or -self.SGDir)
		fx:SetScale(1)
		util.Effect("spacegrid_missile_blast", fx, true, true)
		local snd = sounds()
		if snd and snd.hit then SpaceGrid.Play(pos, snd.hit, 95, 1) end
		hook.Run("SpaceGrid.MissileGone", self, how, pos, e)
		self:SGRemove()
	end

	-- a small burst, no blast: shot down, or its time is up
	function ENT:SGBurst(how)
		if self.SGDead then return end
		self.SGDead = true
		local pos = self.SGPos or self:GetPos()
		local fx = EffectData()
		fx:SetOrigin(pos)
		fx:SetNormal(-(self.SGDir or self:GetForward()))
		fx:SetScale(0.35)
		util.Effect("spacegrid_missile_blast", fx, true, true)
		local snd = sounds()
		if snd and snd.hit then SpaceGrid.Play(pos, snd.hit, 80, 0.45) end
		hook.Run("SpaceGrid.MissileGone", self, how, pos)
		self:SGRemove()
	end

	function ENT:SGRemove()
		self.SGDead = true
		if self.SGLoop then self.SGLoop:Stop() self.SGLoop = nil end
		self:Remove()
	end

	function ENT:OnTakeDamage(dmg)
		if self.SGDead then return end
		local inf = dmg:GetInflictor()
		if IsValid(inf) and inf.SGMissile and inf.SGHull == self.SGHull then return end   -- (a sister's blast)
		self.SGHealth = self.SGHealth - dmg:GetDamage()
		if self.SGHealth <= 0 then self:SGBurst("down") end
	end

	function ENT:OnRemove()
		self.SGDead = true
		if self.SGLoop then self.SGLoop:Stop() self.SGLoop = nil end
	end

	-- a missile leaves a rack: at `pos` (its middle), heading `dir`. o: ent (target), point (Vector), follow (the
	-- point is the rack's live Vector input), hull, ship, carry (the ship's velocity)
	function M.Launch(rack, pos, dir, o)
		local m = ents.Create("spacegrid_missile")
		if not IsValid(m) then return nil end
		m:SetPos(pos)
		m:SetAngles(dir:Angle())
		m.SGRack, m.SGHull, m.SGShip, m.SGOwner = rack, o.hull, o.ship or o.hull, o.owner
		if StarGate and StarGate.MarkShot and IsValid(rack) then StarGate.MarkShot(m, rack) end
		m:Spawn()
		m:Activate()
		m.SGPos, m.SGDir, m.SGSpeed, m.SGBorn = pos, dir, M.v0, CurTime()
		m.SGCarry = o.carry and not o.carry:IsZero() and Vector(o.carry) or nil
		m.SGTarget, m.SGPoint, m.SGFollow = o.ent, o.point, o.follow
		m.SGFilter = { m, rack, o.hull }
		m:SetLocalVelocity(dir * M.v0)
		local snd = sounds()
		if snd and snd.fly then
			m.SGLoop = CreateSound(m, snd.fly)
			m.SGLoop:SetSoundLevel(75)
			m.SGLoop:PlayEx(0.55, 100)
		end
		live[#live + 1] = m
		return m
	end

	-- all missiles in flight, one hook (the list is kept in place: no new table each tick)
	hook.Add("Tick", "SpaceGrid.Missiles", function()
		local n = #live
		if n == 0 then return end
		local dt, now, j = engine.TickInterval(), CurTime(), 0
		for i = 1, n do
			local m = live[i]
			if IsValid(m) and not m.SGDead and m:SGFly(dt, now) then
				j = j + 1
				live[j] = m
			end
		end
		for i = j + 1, n do live[i] = nil end
	end)
else
	local GLOW = Material("sprites/light_glow02_add")
	local SMOKE = {}
	for i = 1, 9 do SMOKE[i] = "particle/smokesprites_000" .. i end
	local count, emitter = 0, nil
	local cFlame, cCore = Color(255, 170, 90), Color(255, 245, 225)

	function ENT:Initialize()
		self:SetRenderBounds(Vector(-80, -40, -40), Vector(40, 40, 40))
		self.SGNextPuff = 0
		count = count + 1
		self.SGCounted = true
	end

	function ENT:Draw()
		self:DrawModel()
	end

	-- the engine's glow at the tail
	function ENT:DrawTranslucent()
		local tail = self:GetPos() - self:GetForward() * 25
		local fl = 0.85 + math.random() * 0.3
		render.SetMaterial(GLOW)
		render.DrawSprite(tail, 46 * fl, 46 * fl, cFlame)
		render.DrawSprite(tail, 18 * fl, 18 * fl, cCore)
	end

	-- the smoke trail: one shared emitter, fewer puffs the more missiles fly and the farther away they are
	function ENT:Think()
		local now = CurTime()
		if now < self.SGNextPuff then return end
		local pos = self:GetPos()
		local far = pos:DistToSqr(EyePos()) > 5000 * 5000
		self.SGNextPuff = now + 0.035 * math.max(1, count / 4) * (far and 3 or 1)
		if not emitter or not emitter:IsValid() then
			emitter = ParticleEmitter(pos, false)
			if not emitter then return end
		end
		emitter:SetPos(pos)
		local back = -self:GetForward()
		local p = emitter:Add(SMOKE[math.random(1, 9)], pos + back * 26)
		if p then
			p:SetVelocity(back * 60 + VectorRand() * 14)
			p:SetAirResistance(40)
			p:SetDieTime(math.Rand(0.8, 1.1))
			p:SetStartAlpha(120)
			p:SetEndAlpha(0)
			p:SetStartSize(5)
			p:SetEndSize(math.Rand(20, 28))
			p:SetRoll(math.Rand(0, 360))
			p:SetRollDelta(math.Rand(-1, 1))
			local g = math.random(170, 205)
			p:SetColor(g, g, g)
		end
	end

	function ENT:OnRemove()
		if self.SGCounted then count = math.max(count - 1, 0) self.SGCounted = nil end
	end
end
