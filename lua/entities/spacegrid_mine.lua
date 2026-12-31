-- SpaceGrid: a mine of the mine layer (spacegrid_minelayer.lua). It floats where it was dropped (no gravity; the push
-- out of the chute dies away), arms after 2 s (its red light blinks from then on) and blows up when something it
-- should go for comes within 160 units: another player's ship (a SpaceGrid hull, a StarCore ship, a moving contraption
-- of another player), a player or an NPC - never its own ship, the owner's other ships, the owner, his prop
-- protection friends or NPCs that like him. Its blast hurts everything within 320 (a ship once, on its wall nearest the
-- mine: a heavy hit there may tear a hole, sv_breach.lua), less with distance, never its own ship.
-- It can be shot (point defence, guns: 30 health; a small burst, no blast) and goes by itself after 3 minutes. A
-- player may have spacegrid_mines_max floating at once (sh_weapons.lua): a new one takes the oldest one's place.
-- While the weapons are switched off (spacegrid_weapons 0) the mines hold too.
-- For point defence: SpaceGrid.Mine.Live = the mines; m.SGShip = the layer's ship, m.SGHull = its hull.
AddCSLuaFile()

ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "SpaceGrid Mine"
ENT.Author = "SpaceGrid"
ENT.Spawnable = false
ENT.DoNotDuplicate = true
ENT.DisableDuplicator = true
ENT.PhysgunDisabled = true
ENT.m_tblToolsAllowed = {}
ENT.RenderGroup = RENDERGROUP_BOTH
ENT.SGMine = true

SpaceGrid.Mine = SpaceGrid.Mine or {}
local M = SpaceGrid.Mine
M.model = "models/spacegrid/w_mine.mdl"
M.health = 30          -- (one point defence hit, four of the twin gun)
M.life = 180           -- seconds, then it goes by itself
M.arm = 2              -- seconds after the drop until it is armed
M.trigger = 160        -- it goes off when a target comes this near
M.radius, M.blast = 320, 520       -- its blast (the most at its middle, nothing at the edge)
M.scan = 0.1           -- seconds between two looks round
M.Live = M.Live or {}

local BUBBLE = { shield = true, ship_shield = true, shield_core_buble = true }

function ENT:SetupDataTables()
	self:NetworkVar("Float", 0, "ArmAt")        -- when it is armed (its light blinks from then on)
end

if SERVER then
	local live = M.Live

	local function W() return SpaceGrid.Weapons end
	local function shipOf(e) return W() and W().ShipOf and W().ShipOf(e) end
	-- one key per ship for the blast: StarCore marks the parts in its list with the core, but the devices parented to a
	-- SpaceGrid hull have the hull as their top - both mean the same ship (so it is hit once, not once per kind of part)
	local function shipKey(e)
		local s = shipOf(e) or e
		if IsValid(s) and s.SpaceGridHull and IsValid(s.SGCore) then return s.SGCore end
		return s
	end

	-- prop protection friends (as StarCore's IFF counts them)
	local function friends(a, b)
		if not (IsValid(a) and IsValid(b)) then return false end
		if a == b then return true end
		for _, p in ipairs({ { a, b }, { b, a } }) do
			if p[1].CPPIGetFriends then
				local f = p[1]:CPPIGetFriends()
				if istable(f) and table.HasValue(f, p[2]) then return true end
			end
		end
		return false
	end

	function ENT:Initialize()
		self:SetModel(M.model)
		self:SetSkin(0)
		self:PhysicsInitBox(Vector(-14, -15, -15), Vector(16, 15, 15))
		self:SetMoveType(MOVETYPE_VPHYSICS)
		self:SetSolid(SOLID_VPHYSICS)
		self:SetCustomCollisionCheck(true)   -- (its own ship passes through it: the ShouldCollide hook below)
		self:DrawShadow(false)
		local ph = self:GetPhysicsObject()
		if IsValid(ph) then
			ph:SetMass(20)
			ph:EnableGravity(false)
			ph:EnableDrag(false)           -- (no drag, no damping in VPhysics: PhysicsUpdate below slows it)
			ph:Wake()
		end
		self.SGHealth = M.health
	end

	-- it drifts to a stop: the push dies away within a few seconds, a slow turn stays a while. (By hand: VPhysics'
	-- SetDamping does nothing with drag off - a test mine kept its full push for good.) Only while it moves: a mine at
	-- rest falls asleep and costs nothing here.
	local DAMP, DAMP_TURN = 0.9, 0.3   -- (per second)
	function ENT:PhysicsUpdate(ph)
		local dt = engine.TickInterval()
		local v = ph:GetVelocity()
		if v:LengthSqr() > 0.25 then ph:SetVelocity(v * math.exp(-DAMP * dt)) end
		local a = ph:GetAngleVelocity()
		if a:LengthSqr() > 1 then ph:AddAngleVelocity(a * (math.exp(-DAMP_TURN * dt) - 1)) end
	end

	-- a thing of the layer's own ship: its hull, its parts and devices, its core, its own shield, its other shots
	function ENT:SGOwn(e)
		if not IsValid(e) then return false end
		local hull = self.SGHull
		if e == hull or e == self.SGLayer or e == self then return true end
		-- (the same ship's mines lay inside each other in a minefield. Now two mines pass through each other only while
		-- one of them is just out of the chute; settled ones bump, a mine never counts a mine as a target)
		if e.SGMine and self.SGSettled and e.SGSettled then return false end
		if e.SGPhase or e.SGMissile or e.SGMine then return IsValid(hull) and e.SGHull == hull end
		if e.SpaceGridKeel and IsValid(e.SGHull) then e = e.SGHull if e == hull then return true end end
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

	-- what it goes for, for a thing e found near it: nil, or the target (a ship stands as its top: hull, core or body)
	function ENT:SGTargetOf(e)
		if not IsValid(e) or e:IsWorld() or e == self or e.SGDead then return nil end
		if e.SGMine or e.SGPhase or e.SGMissile or BUBBLE[e:GetClass()] then return nil end
		local owner = self.SGOwner
		if e:IsPlayer() then
			if not e:Alive() or (IsValid(owner) and friends(owner, e)) then return nil end
			if e:InVehicle() and self:SGOwn(e:GetVehicle()) then return nil end   -- (aboard the own ship)
			return e
		end
		if e:IsNPC() or e:IsNextBot() then
			if IsValid(owner) and e.Disposition and e:Disposition(owner) == D_LI then return nil end
			return e
		end
		-- a ship: its top (a keel stands for its hull)
		local top = e
		for _ = 1, 16 do
			local p = top:GetParent()
			if not IsValid(p) then break end
			top = p
		end
		if top.SpaceGridKeel and IsValid(top.SGHull) then top = top.SGHull end
		if self:SGOwn(top) or self:SGOwn(e) then return nil end
		local ship = top.SpaceGridHull or top:GetClass() == "starcore"
			or (StarCore and StarCore.PartCore and IsValid(StarCore.PartCore[top]))
		local o = W().OwnerOf(top)
		if not ship then
			-- (another player's contraption that flies: a prop ship)
			local ph = top:GetPhysicsObject()
			ship = IsValid(o) and IsValid(ph) and top:GetMoveType() == MOVETYPE_VPHYSICS and ph:IsMotionEnabled()
				and top:GetVelocity():LengthSqr() > 80 * 80
		end
		if not ship then return nil end
		if IsValid(owner) and IsValid(o) and friends(owner, o) then return nil end   -- (the owner's own ships, his friends')
		return top
	end

	-- is e (a target's top t) within the trigger distance of pos? A SpaceGrid hull: its parts' boxes, else e's box
	local function near(e, t, pos)
		if t.SpaceGridHull and t.SG then return SpaceGrid.StatePartAt(t.SG, t:WorldToLocal(pos), M.trigger) ~= nil end
		return e:NearestPoint(pos):DistToSqr(pos) <= M.trigger * M.trigger
	end

	-- a look round: the first target within the trigger distance
	function ENT:SGScan()
		local pos = self:GetPos()
		local seen
		for _, e in ipairs(ents.FindInSphere(pos, M.trigger)) do
			local t = e ~= self and not e.SGMine and self:SGTargetOf(e)
			if t and not (seen and seen[t]) then
				if t.SpaceGridHull then seen = seen or {} seen[t] = true end   -- (a hull's parts are checked at once)
				if near(e, t, pos) then return t end
			end
		end
		return nil
	end

	-- bumped into: an armed mine goes off when what it met is a target (handled in the Tick hook: not in physics)
	function ENT:PhysicsCollide(data)
		if self.SGDead or CurTime() < self:GetArmAt() then return end
		local e = data.HitEntity
		if IsValid(e) and self:SGTargetOf(e) then self.SGBumped = e end
	end

	-- what its blast counts as: the layer (StarCore and AGP know whose ship it is), the owner as attacker
	function ENT:SGDamageFrom()
		local inf = IsValid(self.SGLayer) and self.SGLayer or self
		local att = IsValid(self.SGOwner) and self.SGOwner or inf
		return inf, att
	end

	local function sounds() local w = SpaceGrid.Sounds and SpaceGrid.Sounds.weapons return w and w.spacegrid_minelayer end

	-- the blast: everything within M.radius that is not the own ship, each ship once - on its hull body when it is a
	-- SpaceGrid ship (the hull takes the hits of all its parts; a hole may tear there), at the place where the blast meets
	-- its wall
	function ENT:SGDetonate(target)
		if self.SGDead then return end
		self.SGDead = true
		local pos = self:GetPos()
		local inf, att = self:SGDamageFrom()
		local best = {}
		for _, e in ipairs(ents.FindInSphere(pos, M.radius)) do
			if IsValid(e) and e ~= self and not e.SGDead and not e.SpaceGridKeel and not BUBBLE[e:GetClass()]
				and (e:IsPlayer() or e:IsNPC() or e:IsSolid()) and not (e:IsWeapon() and IsValid(e:GetOwner())) and not self:SGOwn(e) then
				local key = shipKey(e)
				local dist = e:NearestPoint(pos):Distance(pos)
				local pref = e.SpaceGridHull and 0 or 1
				local b = best[key]
				if not b or pref < b[3] or (pref == b[3] and dist < b[2]) then best[key] = { e, dist, pref } end
			end
		end
		for key, b in pairs(best) do
			local e, dist = b[1], b[2]
			local hp = e:NearestPoint(pos)
			-- where the blast meets it: a ray toward its nearest point (inside its box: toward its middle)
			local to = hp:DistToSqr(pos) > 1 and pos + (hp - pos):GetNormalized() * (pos:Distance(hp) + 64) or e:WorldSpaceCenter()
			local tr = util.TraceLine({ start = pos, endpos = to, filter = self, mask = MASK_SHOT })
			if tr.Hit and IsValid(tr.Entity) and (tr.Entity == e or shipKey(tr.Entity) == key) then
				hp, dist = tr.HitPos, pos:Distance(tr.HitPos)
			end
			local f = 1 - dist / M.radius
			if f > 0 then
				local dir = hp - pos
				if dir:LengthSqr() < 1 then dir = e:WorldSpaceCenter() - pos end
				dir:Normalize()
				local d = DamageInfo()
				d:SetDamage(W().Dmg(M.blast * f))
				d:SetDamageType(DMG_BLAST)
				d:SetAttacker(att)
				d:SetInflictor(inf)
				d:SetDamagePosition(hp)
				d:SetDamageForce(dir * M.blast * f * 60)
				e:TakeDamageInfo(d)
			end
		end
		local fx = EffectData()
		fx:SetOrigin(pos)
		local n = IsValid(target) and (pos - target:WorldSpaceCenter()) or Vector(0, 0, 1)
		fx:SetNormal(n:GetNormalized())
		fx:SetScale(1.3)
		util.Effect("spacegrid_missile_blast", fx, true, true)
		local snd = sounds()
		if snd and snd.hit then SpaceGrid.Play(pos, snd.hit, 95, 1) end
		hook.Run("SpaceGrid.MineGone", self, "boom", pos, target)
		self:Remove()
	end

	-- a small burst, no blast: shot, its time is up, or the player's limit took it
	function ENT:SGBurst(how)
		if self.SGDead then return end
		self.SGDead = true
		local pos = self:GetPos()
		local fx = EffectData()
		fx:SetOrigin(pos)
		fx:SetNormal(Vector(0, 0, 1))
		fx:SetScale(0.35)
		util.Effect("spacegrid_missile_blast", fx, true, true)
		local snd = sounds()
		if snd and snd.hit then SpaceGrid.Play(pos, snd.hit, 80, 0.45) end
		hook.Run("SpaceGrid.MineGone", self, how, pos)
		self:Remove()
	end

	function ENT:OnTakeDamage(dmg)
		if self.SGDead then return end
		local inf = dmg:GetInflictor()
		if IsValid(inf) and inf ~= dmg:GetAttacker() and self:SGOwn(inf) then return end   -- (a sister's blast, the own ship)
		self.SGHealth = self.SGHealth - dmg:GetDamage()
		if self.SGHealth <= 0 then self:SGBurst("down") end
	end

	function ENT:OnRemove()
		self.SGDead = true
	end

	-- the own ship passes through its mines (as AGP's MarkShot does for its shots when AGP is there)
	hook.Add("ShouldCollide", "SpaceGrid.MineOwnShip", function(a, b)
		if a.SGMine and a.SGOwn and a:SGOwn(b) then return false end
		if b.SGMine and b.SGOwn and b:SGOwn(a) then return false end
	end)

	-- a mine leaves a layer: at `pos` with angles `ang`, moving `vel`. o: hull, ship
	function M.Drop(layer, pos, ang, vel, o)
		local m = ents.Create("spacegrid_mine")
		if not IsValid(m) then return nil end
		m:SetPos(pos)
		m:SetAngles(ang)
		m.SGLayer, m.SGLauncher, m.SGHull, m.SGShip, m.SGOwner = layer, layer, o.hull, o.ship or o.hull, o.owner
		m.SGKey = IsValid(o.owner) and o.owner or layer
		if StarGate and StarGate.MarkShot and IsValid(layer) then StarGate.MarkShot(m, layer) end
		m:Spawn()
		m:Activate()
		if IsValid(o.owner) and m.CPPISetOwner then m:CPPISetOwner(o.owner) end
		local now = CurTime()
		m.SGBorn, m.SGScanAt = now, now + M.arm
		m:SetArmAt(now + M.arm)
		local ph = m:GetPhysicsObject()
		if IsValid(ph) then
			ph:SetVelocity(vel)
			ph:AddAngleVelocity(VectorRand() * 25)
		end
		live[#live + 1] = m
		-- out of the chute: solid to the other mines from now on (the physics keeps a collision answer until told)
		timer.Simple(1.5, function()
			if IsValid(m) then m.SGSettled = true m:CollisionRulesChanged() end
		end)
		-- the player's limit: the oldest ones go
		local max = W().CV.mines and W().CV.mines:GetInt() or 0
		if max > 0 then
			local mine = {}
			for _, x in ipairs(live) do
				if IsValid(x) and not x.SGDead and x.SGKey == m.SGKey then mine[#mine + 1] = x end
			end
			if #mine > max then
				table.sort(mine, function(p, q) return p.SGBorn < q.SGBorn end)
				for i = 1, #mine - max do mine[i]:SGBurst("limit") end
			end
		end
		return m
	end

	-- all mines, one hook: the old ones go, the armed ones look round (each 10 times a second, spread over the ticks)
	hook.Add("Tick", "SpaceGrid.Mines", function()
		local n = #live
		if n == 0 then return end
		local now, j = CurTime(), 0
		local on = W().On()
		for i = 1, n do
			local m = live[i]
			if IsValid(m) and not m.SGDead then
				if not m.SGBeeped and now >= m:GetArmAt() then   -- (one beep when it is armed)
					m.SGBeeped = true
					local snd = sounds()
					if snd and snd.armed then SpaceGrid.Play(m, snd.armed, 65, 0.6) end
				end
				if now - m.SGBorn > M.life then
					m:SGBurst("expired")
				elseif on and now >= m:GetArmAt() and (m.SGBumped or now >= m.SGScanAt) then
					m.SGScanAt = now + M.scan
					local t = IsValid(m.SGBumped) and m:SGTargetOf(m.SGBumped) or m:SGScan()
					m.SGBumped = nil
					if t then m:SGDetonate(t) end
				end
				if IsValid(m) and not m.SGDead then
					j = j + 1
					live[j] = m
				end
			end
		end
		for i = j + 1, n do live[i] = nil end
	end)
else
	local GLOW = Material("sprites/light_glow02_add")
	local cRed, cCore = Color(255, 60, 30), Color(255, 200, 170)
	local LIGHT = Vector(15.5, 0, 0)

	function ENT:Initialize()
		self:SetRenderBounds(Vector(-30, -30, -30), Vector(40, 30, 30))
	end

	-- armed: the red light blinks (on 0.3 s of every second), skin 1 = the light red
	function ENT:SGBlink()
		local arm = self:GetArmAt()
		local now = CurTime()
		return arm > 0 and now >= arm and (now - arm) % 1 < 0.3
	end

	function ENT:Draw()
		local s = self:SGBlink() and 1 or 0
		if self:GetSkin() ~= s then self:SetSkin(s) end
		self:DrawModel()
	end

	function ENT:DrawTranslucent()
		if not self:SGBlink() then return end
		local p = self:LocalToWorld(LIGHT)
		render.SetMaterial(GLOW)
		render.DrawSprite(p, 34, 34, cRed)
		render.DrawSprite(p, 9, 9, cCore)
	end
end
