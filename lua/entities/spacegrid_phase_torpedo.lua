-- SpaceGrid: a phase torpedo of the phase torpedo launcher (spacegrid_phasetube.lua). A real entity - point defence,
-- guns and players can shoot it down (150 health: three point defence hits, a small burst, no blast) - that the server
-- flies itself, all torpedoes in one Tick hook (no physics). Slow on purpose (600 units a second, the missile 2000): out
-- of its tube straight for half a second, then it steers lightly onto its target (35 degrees a second). Target: the
-- launcher's Wire Entity, else the ship's StarCore target, else the Wire Vector point (followed as it changes), else
-- straight on. After 15 s it bursts by itself.
-- It passes every shield bubble (shield, ship_shield, shield_core_buble): no hit on the shield, a violet ripple where
-- it goes through. Its own ship it passes as well; anything else it meets takes a heavy hit (the launcher's tier,
-- sh_weapons.lua W.HullBalance), the things round it a small blast.
-- For point defence: SpaceGrid.Phase.Live = the torpedoes in flight; t.SGShip = the launcher's ship (StarCore core or
-- hull, as SpaceGrid.Weapons.ShipOf gives it), t.SGHull = its hull, t:GetVelocity() = its velocity.
AddCSLuaFile()

ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "SpaceGrid Phase Torpedo"
ENT.Author = "SpaceGrid"
ENT.Spawnable = false
ENT.DoNotDuplicate = true
ENT.DisableDuplicator = true
ENT.PhysgunDisabled = true
ENT.m_tblToolsAllowed = {}
ENT.RenderGroup = RENDERGROUP_BOTH
ENT.SGPhase = true
ENT.IgnoreShield = true        -- (AGP's shield bubbles: their Touch leaves it alone - it phases through)
ENT.AGPShieldKind = "-"        -- (AGP's shield guard: not a shot it stops)

SpaceGrid.Phase = SpaceGrid.Phase or {}
local P = SpaceGrid.Phase
P.model = "models/spacegrid/w_phase_torpedo.mdl"
P.health = 150         -- (three point defence hits, five Pulse bolts, one rail slug)
P.life = 15            -- seconds, then it bursts by itself
P.boost = 0.5          -- seconds straight out of the tube
P.v0, P.accel, P.vmax = 250, 500, 600       -- units a second, units a second squared
P.turn = 35            -- degrees a second (it steers a little: a fast target can get away)
P.damage = 400         -- the hit (heavy: x the launcher's hull factor)
P.radius, P.blast = 160, 100       -- the blast round it, for what is near (the most at its middle)
P.fuse = 40            -- it goes off this near its point (a point in empty space)
P.speed = 560          -- the average speed (StarCore's aim ahead)
P.Live = P.Live or {}

local BUBBLE = { shield = true, ship_shield = true, shield_core_buble = true }

if SERVER then
	local live = P.Live

	local function shipOf(e) return SpaceGrid.Weapons and SpaceGrid.Weapons.ShipOf and SpaceGrid.Weapons.ShipOf(e) end
	-- one key per ship for the blast: StarCore marks the parts in its list with the core, the devices parented to a
	-- SpaceGrid hull have the hull as their top - both are the same ship
	local function shipKey(e)
		local s = shipOf(e) or e
		if IsValid(s) and s.SpaceGridHull and IsValid(s.SGCore) then return s.SGCore end
		return s
	end

	function ENT:Initialize()
		self:SetModel(P.model)
		self:SetSkin(0)        -- (the core lit)
		self:SetMoveType(MOVETYPE_NONE)
		self:SetSolid(SOLID_OBB)
		self:SetCollisionBounds(Vector(-34, -10, -10), Vector(34, 10, 10))
		self:DrawShadow(false)
		self.SGHealth = P.health
	end

	-- a thing of the launcher's own ship: its hull, its parts and devices, its core, its own shield, its other shots
	function ENT:SGOwn(e)
		if not IsValid(e) then return false end
		local hull = self.SGHull
		if e == hull or e == self.SGTube or e == self then return true end
		if e.SGPhase or e.SGMissile or e.SGMine then return IsValid(hull) and e.SGHull == hull end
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

	-- what its hits count as: the launcher (StarCore and AGP know whose ship it is), the owner as attacker
	function ENT:SGDamageFrom()
		local inf = IsValid(self.SGTube) and self.SGTube or self
		local att = IsValid(self.SGOwner) and self.SGOwner or inf
		return inf, att
	end

	-- where it steers to now: the target (aimed ahead), the point, or nothing (straight on)
	function ENT:SGAim()
		local e = self.SGTarget
		if e ~= nil then
			if IsValid(e) and not self:SGOwn(e) then
				local p = e:LocalToWorld(e:OBBCenter())
				local t = math.min(p:Distance(self.SGPos) / math.max(self.SGSpeed, 300), 4)
				p:Add(e:GetVelocity() * t)
				self.SGPoint = p
				return p
			end
			self.SGTarget = nil   -- (gone: on to where it was last)
		end
		if self.SGFollow then
			local r = self.SGTube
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

	local function sounds() local w = SpaceGrid.Sounds and SpaceGrid.Sounds.weapons return w and w.spacegrid_phasetube end

	-- it goes through a shield bubble: a ripple there (once per bubble), the shield takes nothing
	function ENT:SGPhaseThrough(bubble, pos, normal)
		local fx = EffectData()
		fx:SetOrigin(pos)
		fx:SetNormal(normal)
		fx:SetScale(1)
		util.Effect("spacegrid_phase_ripple", fx, true, true)
		local snd = sounds()
		if snd and snd.phase then SpaceGrid.Play(pos, snd.phase, 80, 0.7) end
		hook.Run("SpaceGrid.PhaseCrossed", self, bubble, pos)
	end

	-- the trace of one tick: through the own ship and through every shield, to the first other thing
	function ENT:SGTrace(from, to)
		local filter = self.SGFilter
		for _ = 1, 8 do
			local tr
			if StarGate and StarGate.Trace and StarGate.Trace.New then
				tr = StarGate.Trace:New(from, to - from, filter)
			else
				tr = util.TraceLine({ start = from, endpos = to, filter = filter, mask = MASK_SHOT })
			end
			if not tr or not tr.Hit then return nil end
			local e = tr.Entity
			if not IsValid(e) then return tr end
			if BUBBLE[e:GetClass()] then
				filter[#filter + 1] = e
				if not self.SGPhased[e] and not self:SGOwn(e) then
					self.SGPhased[e] = true
					local n = tr.HitNormal
					if not n or n:IsZero() then n = -self.SGDir end
					self:SGPhaseThrough(e, tr.HitPos, n)
				end
			elseif self:SGOwn(e) then
				filter[#filter + 1] = e
			else
				return tr
			end
		end
		return nil
	end

	-- one tick of flight; false = it is gone
	function ENT:SGFly(dt, now)
		local age = now - self.SGBorn
		if age > P.life then self:SGBurst("expired") return false end
		local d = self.SGDir
		self.SGSpeed = math.min(self.SGSpeed + P.accel * dt, P.vmax)
		if age >= P.boost then
			local aim = self:SGAim()
			if aim then
				local want = aim - self.SGPos
				local dist = want:Length()
				if dist < self.SGSpeed * dt + P.fuse then
					self:SGExplode(aim, -d, nil, "fuse")
					return false
				end
				want:Mul(1 / dist)
				d = turnToward(d, want, math.rad(P.turn) * dt)
				self.SGDir = d
			end
		end
		local vel = d * self.SGSpeed
		local carry = self.SGCarry
		if carry then
			-- (the launching ship's own speed, fading out)
			vel:Add(carry)
			carry:Mul(math.exp(-dt * 1.2))
			if carry:LengthSqr() < 4 then self.SGCarry = nil end
		end
		local from = self.SGPos
		local to = from + vel * dt
		local tr = self:SGTrace(from, to)
		if tr then
			if tr.HitSky then self:SGRemove() return false end
			self:SGExplode(tr.HitPos, tr.HitNormal, IsValid(tr.Entity) and tr.Entity or nil, "hit")
			return false
		end
		self.SGPos = to
		self:SetPos(to)
		self:SetAngles(d:Angle())
		self:SetLocalVelocity(vel)
		return true
	end

	-- the small blast round the hit: everything near that is not the own ship, each ship once (its nearest part)
	function ENT:SGBlast(pos, skip)
		local inf, att = self:SGDamageFrom()
		local best = {}
		for _, e in ipairs(ents.FindInSphere(pos, P.radius)) do
			if IsValid(e) and not e.SGDead and not BUBBLE[e:GetClass()] and (e:IsPlayer() or e:IsNPC() or e:IsSolid())
				and not (e:IsWeapon() and IsValid(e:GetOwner())) and not self:SGOwn(e) then
				local key = shipKey(e)
				if key ~= skip then
					local dist = e:NearestPoint(pos):Distance(pos)
					local b = best[key]
					if not b or dist < b[2] then best[key] = { e, dist } end
				end
			end
		end
		for _, b in pairs(best) do
			local e, f = b[1], 1 - b[2] / P.radius
			if f > 0 and IsValid(e) then
				local d = DamageInfo()
				d:SetDamage(SpaceGrid.Weapons.Dmg(P.blast * f))
				d:SetDamageType(DMG_BLAST)
				d:SetAttacker(att)
				d:SetInflictor(inf)
				d:SetDamagePosition(pos)
				d:SetDamageForce((e:WorldSpaceCenter() - pos):GetNormalized() * P.blast * f * 60)
				e:TakeDamageInfo(d)
			end
		end
	end

	-- the hit: `e` takes the torpedo (an explosion inside every shield: the shields' blast guards see it inside), the
	-- things round it the blast
	function ENT:SGExplode(pos, normal, e, how)
		if self.SGDead then return end
		self.SGDead = true
		local inf, att = self:SGDamageFrom()
		local skip
		if IsValid(e) and not e:IsWorld() then
			local d = DamageInfo()
			d:SetDamage(SpaceGrid.Weapons.Dmg(P.damage))
			d:SetDamageType(DMG_BLAST)
			d:SetAttacker(att)
			d:SetInflictor(inf)
			d:SetDamagePosition(pos)
			d:SetDamageForce(self.SGDir * P.damage * 60)
			e:TakeDamageInfo(d)
			skip = shipKey(e)
		end
		self:SGBlast(pos, skip)
		local fx = EffectData()
		fx:SetOrigin(pos)
		fx:SetNormal(normal or -self.SGDir)
		fx:SetScale(1)
		util.Effect("spacegrid_phase_blast", fx, true, true)
		local snd = sounds()
		if snd and snd.hit then SpaceGrid.Play(pos, snd.hit, 95, 1) end
		hook.Run("SpaceGrid.PhaseGone", self, how, pos, e)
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
		util.Effect("spacegrid_phase_blast", fx, true, true)
		local snd = sounds()
		if snd and snd.hit then SpaceGrid.Play(pos, snd.hit, 80, 0.45) end
		hook.Run("SpaceGrid.PhaseGone", self, how, pos)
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
		if IsValid(inf) and inf ~= dmg:GetAttacker() and self:SGOwn(inf) then return end   -- (the own ship's things)
		self.SGHealth = self.SGHealth - dmg:GetDamage()
		if self.SGHealth <= 0 then self:SGBurst("down") end
	end

	function ENT:OnRemove()
		self.SGDead = true
		if self.SGLoop then self.SGLoop:Stop() self.SGLoop = nil end
	end

	-- a torpedo leaves a tube: at `pos` (its middle), heading `dir`. o: ent (target), point (Vector), follow (the point
	-- is the tube's live Vector input), hull, ship, carry (the ship's velocity)
	function P.Launch(tube, pos, dir, o)
		local t = ents.Create("spacegrid_phase_torpedo")
		if not IsValid(t) then return nil end
		t:SetPos(pos)
		t:SetAngles(dir:Angle())
		t.SGTube, t.SGLauncher, t.SGHull, t.SGShip, t.SGOwner = tube, tube, o.hull, o.ship or o.hull, o.owner
		if StarGate and StarGate.MarkShot and IsValid(tube) then StarGate.MarkShot(t, tube) end
		t:Spawn()
		t:Activate()
		t.SGPos, t.SGDir, t.SGSpeed, t.SGBorn = pos, dir, P.v0, CurTime()
		t.SGCarry = o.carry and not o.carry:IsZero() and Vector(o.carry) or nil
		t.SGTarget, t.SGPoint, t.SGFollow = o.ent, o.point, o.follow
		t.SGFilter = { t, tube, o.hull }
		t.SGPhased = {}
		t:SetLocalVelocity(dir * P.v0)
		local snd = sounds()
		if snd and snd.fly then
			t.SGLoop = CreateSound(t, snd.fly)
			t.SGLoop:SetSoundLevel(75)
			t.SGLoop:PlayEx(0.55, 100)
		end
		live[#live + 1] = t
		return t
	end

	-- all torpedoes in flight, one hook (the list is kept in place: no new table each tick)
	hook.Add("Tick", "SpaceGrid.PhaseTorpedoes", function()
		local n = #live
		if n == 0 then return end
		local dt, now, j = engine.TickInterval(), CurTime(), 0
		for i = 1, n do
			local t = live[i]
			if IsValid(t) and not t.SGDead and t:SGFly(dt, now) then
				j = j + 1
				live[j] = t
			end
		end
		for i = j + 1, n do live[i] = nil end
	end)
else
	local GLOW = Material("sprites/light_glow02_add")
	local cGlow, cCore, cTail = Color(165, 85, 255), Color(240, 215, 255), Color(200, 140, 255)
	-- the echoes behind it ("only half here"): how far behind, how strong
	local ECHO = { 78, 156, 234 }
	local ECHO_A = { 0.38, 0.22, 0.1 }

	function ENT:Initialize()
		self:SetRenderBounds(Vector(-280, -45, -45), Vector(60, 45, 45))
		self.SGSeen = CurTime()
	end

	function ENT:Draw()
		self:DrawModel()
	end

	function ENT:DrawTranslucent()
		local pos, fwd = self:GetPos(), self:GetForward()
		local far = pos:DistToSqr(EyePos()) > 6000 * 6000
		if not far then
			-- the fading echoes: the model again behind it, violet and see-through (only as far as it has flown)
			local flown = (CurTime() - self.SGSeen) * 480
			render.SetColorModulation(0.75, 0.45, 1)
			for i = 1, 3 do
				if flown > ECHO[i] then
					render.SetBlend(ECHO_A[i])
					self:SetRenderOrigin(pos - fwd * ECHO[i])
					self:InvalidateBoneCache()
					self:SetupBones()
					self:DrawModel()
				end
			end
			render.SetBlend(1)
			render.SetColorModulation(1, 1, 1)
			self:SetRenderOrigin()
			self:InvalidateBoneCache()
		end
		-- the soft glow round it, its core and the tail light
		local fl = 0.9 + math.sin(CurTime() * 23 + self:EntIndex()) * 0.08
		render.SetMaterial(GLOW)
		render.DrawSprite(pos, 92 * fl, 60 * fl, cGlow)
		render.DrawSprite(pos, 34 * fl, 34 * fl, cCore)
		render.DrawSprite(pos - fwd * 34.3, 22, 22, cTail)
	end
end
