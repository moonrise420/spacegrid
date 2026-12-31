-- SpaceGrid: an escape pod dock - the capsule collar (part o_pod_capsule), the lifeboat dock (o_pod_lifeboat) or the drop
-- pod cradle (o_pod_drop); e.SGKind = "capsule" / "lifeboat" / "drop" (the part's devices entry). It belongs to a part
-- of a hull (lua/spacegrid/sv_devices.lua makes and removes it with the part) and rides on the ship; its pod is an
-- entity of its own (spacegrid_pod.lua) that sits in the dock until it is launched.
-- Boarding: E from inside the ship on the wall (or floor, roof) where the dock sits - or on the pod from outside - seats
-- the player in the pod's first free seat (capsule 1, lifeboat 4, drop pod 2). Getting up while docked puts him back
-- inside the ship.
-- The inside hatch (concepts_ /contract_models.md section 2): a frame with a round lid on the inside of the wall
-- (pod_hatch), the ceiling (pod_hatch_roof, with a ladder down when the room below is one or two decks high) or the
-- deck. E opens the lid, the player sits down in the pod when it is open, it shuts a second later; getting up it
-- opens and shuts too. While it is open the wall behind it is cut open (sv_breach.lua B.Hatch, the look only) and the
-- pod's own hatch is open (its body group "hatch"); shut, the dock's hole shows the plug (pod_hatch_plug). Launch: the
-- seated player's Jump key (the screen shows "Launch: <key>"), or Wire Launch. The capsule's four claws / the
-- lifeboat's four jaws swing open, the pod leaves (spacegrid_pod.lua). The ship destroyed (StarCore's "destroyed", the
-- hull a wreck) while someone sits in a docked pod: it is launched at once and its sitters cannot be harmed for a few
-- seconds (spacegrid_pod_autolaunch). The dock stays empty until a new pod comes after spacegrid_pod_return seconds, or
-- at once on E at the empty dock (not on a wreck).
-- Wiremod: input Launch; outputs Docked (a pod sits in the dock), Seated (players in it).
AddCSLuaFile()

ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "SpaceGrid Escape Pod Dock"
ENT.Author = "SpaceGrid"
ENT.Spawnable = false
ENT.DoNotDuplicate = true      -- a pasted hull makes its devices itself
ENT.PhysgunDisabled = true
ENT.SpaceGridDoor = true       -- for the build tool and the Remover it stands for its ship, as a door does
ENT.SGShipWeapon = false       -- not a gun: StarCore's fire control leaves it alone
ENT.SGCarries = true           -- who stands on it is carried with the ship (spacegrid_boarding.lua, SetupMove)
ENT.RenderGroup = RENDERGROUP_OPAQUE

-- the moving pieces (contract.md section 4): hinge, the way the piece's outside faces when shut; open by OPEN deg
local CLAW_MODEL = "models/spacegrid/w_pod_claw.mdl"
local JAW_MODEL = "models/spacegrid/w_pod_jaw.mdl"
local PIECES = {
	capsule = { model = CLAW_MODEL, open = 40, list = {
		{ Vector(5, 0, 27.15), Vector(0, 0, 1) }, { Vector(5, -27.15, 0), Vector(0, -1, 0) },
		{ Vector(5, 0, -27.15), Vector(0, 0, -1) }, { Vector(5, 27.15, 0), Vector(0, 1, 0) } } },
	lifeboat = { model = JAW_MODEL, open = 38, list = {
		{ Vector(5, 20, 35.75), Vector(0, 0, 1) }, { Vector(5, 108, 35.75), Vector(0, 0, 1) },
		{ Vector(5, 20, -35.75), Vector(0, 0, -1) }, { Vector(5, 108, -35.75), Vector(0, 0, -1) } } },
}
local OPEN_T = 0.35     -- seconds for claws / jaws to swing open or shut
local SLIDE_T = 1.2     -- a new pod slides into its dock
local SLIDE_D = 60
-- the inside hatch: seconds the lid takes to open / to shut, how long it stays open after someone sat down; its swing
local HATCH_OPEN, HATCH_SHUT, HATCH_HOLD = 0.6, 0.7, 1.0
local LID_DEG = 165

local function kinds() return SpaceGrid.Pod and SpaceGrid.Pod.Kinds or {} end

function ENT:SetupDataTables()
	self:NetworkVar("String", 0, "Kind")
	self:NetworkVar("Bool", 0, "Open")
	self:NetworkVar("Float", 0, "OpenT")
	self:NetworkVar("Entity", 0, "Pod")
	self:NetworkVar("Bool", 1, "Hatch")       -- the inside hatch opens (true) / shuts
	self:NetworkVar("Float", 1, "HatchT")     -- since when
	self:NetworkVar("Int", 0, "HatchCfg")     -- 0 not known yet, else 1 + place (0 wall, 1 ceiling, 2 deck) + 4 x ladder (0 none, 1 short, 2 long)
end

-- how far open the claws / jaws are now: 0 shut .. 1 open
function ENT:SGOpenF(now)
	local d = math.Clamp(((now or CurTime()) - self:GetOpenT()) / OPEN_T, 0, 1)
	return self:GetOpen() and d or 1 - d
end

-- how far open the inside hatch's lid is now: 0 shut .. 1 open
function ENT:SGHatchF(now)
	local on = self:GetHatch()
	local d = math.Clamp(((now or CurTime()) - self:GetHatchT()) / (on and HATCH_OPEN or HATCH_SHUT), 0, 1)
	return on and d or 1 - d
end

function ENT:Initialize()
	self:EnableCustomCollisions(true)
	if SERVER then
		local kind = kinds()[self.SGKind or ""] and self.SGKind or "capsule"
		self:SetKind(kind)
		self:SetModel(CLAW_MODEL)
		self:SetMoveType(MOVETYPE_NONE)
		self:SetSolid(SOLID_OBB)
		self:DrawShadow(false)
		local K = kinds()[kind]
		-- (from just inside the wall to the docked pod's front: E from inside, E on the pod, the Wire tool)
		if K then self:SetCollisionBounds(K.rays[1], K.rays[2]) end
		self:SetUseType(SIMPLE_USE)
		self:SetOpenT(-10)
		self:SetHatchT(-10)
		self.SGLaunchWas = false
		if WireLib then
			self.Inputs = WireLib.CreateInputs(self, { "Launch" })
			self.Outputs = WireLib.CreateOutputs(self, { "Docked", "Seated" })
		end
		self:NextThink(CurTime())
	end
end

-- rays (the Use key, the Wire tool): the whole dock. Walking players: the docked pod's own boxes - one can stand on it
-- (a player fell through it); an empty dock, or a pod still sliding in, stops nobody.
function ENT:TestCollision(start, delta, isbox, extents)
	if isbox then
		local pod = self:GetPod()
		local K = kinds()[self:GetKind()]
		if not (extents and K and K.solid and IsValid(pod)) or pod:GetState() ~= SpaceGrid.Pod.DOCKED or pod:GetLocalPos():DistToSqr(K.dock) > 4 then return end
		local best
		for _, b in ipairs(K.solid) do
			local h = SpaceGrid.BoxHit(self, start, delta, isbox, extents, b[1], b[2])
			if h and (not best or h.Fraction < best.Fraction) then best = h end
		end
		return best
	end
	local mn, mx = self:GetCollisionBounds()
	return SpaceGrid.BoxHit(self, start, delta, isbox, extents, mn, mx)
end

if SERVER then
	local cvAuto = CreateConVar("spacegrid_pod_autolaunch", "1", FCVAR_ARCHIVE, "SpaceGrid: escape pods with someone in them launch by themselves when their ship is destroyed (1) or not (0)", 0, 1)
	local cvReturn = CreateConVar("spacegrid_pod_return", "60", FCVAR_ARCHIVE, "SpaceGrid: seconds until a launched escape pod's dock gets a new pod", 0, 3600)
	local cvMax = CreateConVar("spacegrid_pod_max", "8", FCVAR_ARCHIVE, "SpaceGrid: launched escape pods a player may have at once (the oldest empty one goes)", 1, 100)
	local SAFE = 5          -- seconds nothing harms who was launched out of a destroyed ship

	-- StarCore: the Launch input is no ship weapon's
	local function register()
		if StarCore and StarCore.NotShipWeapon then StarCore.NotShipWeapon.spacegrid_pod_dock = true end
	end
	hook.Add("InitPostEntity", "SpaceGrid.PodDock", register)
	timer.Simple(0, register)

	function ENT:SGKindData() return kinds()[self:GetKind()] end

	local function sounds() return SpaceGrid.Sounds and SpaceGrid.Sounds.pod end

	function ENT:SGSetOpen(on)
		if self:GetOpen() == on then return end
		local snd = sounds()
		if on and snd then SpaceGrid.Play(self, snd.claws, 70, 0.6) end   -- (shutting: nothing picked)
		local now = CurTime()
		local f = self:SGOpenF(now)
		self:SetOpenT(now - (on and f or (1 - f)) * OPEN_T)
		self:SetOpen(on)
	end

	-- the docked pod (nil while it is away or still sliding in)
	function ENT:SGDocked()
		local pod = self:GetPod()
		if IsValid(pod) and pod:GetState() == SpaceGrid.Pod.DOCKED and not self.SGSlideAt then return pod end
	end

	-- where the inside hatch is (HatchCfg): from the dock's way out against the ship's up - a wall, the ceiling (the
	-- dock on the roof) or the deck (under the belly); under a ceiling the floor is looked for straight down: one deck
	-- (111.4) or two (239.4) below get a ladder
	function ENT:SGHatchLook()
		local hull = self:GetParent()
		local K = self:SGKindData()
		if not (IsValid(hull) and K) then return end
		local f = self:GetForward()
		local d = f:Dot(hull:GetUp())
		local place = d > 0.7 and 1 or (d < -0.7 and 2 or 0)
		local ladder = 0
		if place == 1 then
			local o = self:LocalToWorld(K.way - Vector(8, 0, 0))
			local tr = util.TraceLine({ start = o - f * 2, endpos = o - f * 320, mask = MASK_SOLID, ignoreworld = true,
				filter = function(e) return e == hull end })
			local dist = tr.Hit and tr.HitPos:Distance(o) or -1
			self.SGHatchFloor = dist   -- (tests read it)
			if math.abs(dist - 111.4) < 14 then ladder = 1 elseif math.abs(dist - 239.4) < 14 then ladder = 2 end
		end
		local cfg = 1 + place + ladder * 4
		if self:GetHatchCfg() ~= cfg then self:SetHatchCfg(cfg) end
	end

	-- the wall behind the hatch cut open (the look: sv_breach.lua B.Hatch) and the pod's own hatch open - or both shut
	function ENT:SGHatchCut(on)
		local B = SpaceGrid.Breach
		if on then
			local hull = self:GetParent()
			local K = self:SGKindData()
			local pid = self.SGPart and self.SGPart.id
			if not self.SGHatchRec and B and B.Hatch and IsValid(hull) and K and pid then
				local n = WorldToLocal(self:GetForward(), angle_zero, vector_origin, hull:GetAngles())
				self.SGHatchRec = B.Hatch(hull, pid, hull:WorldToLocal(self:LocalToWorld(K.way)), n, nil)
				self.SGHatchHull = hull
			end
		elseif self.SGHatchRec then
			if B and B.Hatch and IsValid(self.SGHatchHull) then B.Hatch(self.SGHatchHull, nil, nil, nil, self.SGHatchRec) end
			self.SGHatchRec, self.SGHatchHull = nil, nil
		end
		local pod = self:GetPod()
		if IsValid(pod) then
			local bg = pod:FindBodygroupByName("hatch")
			if bg and bg >= 0 then pod:SetBodygroup(bg, on and 1 or 0) end
		end
	end

	-- the lid opens or shuts from where it is now; the wall stays open until the lid has shut
	function ENT:SGSetHatch(on)
		if self:GetHatch() == on then return end
		local now = CurTime()
		local f = self:SGHatchF(now)
		self:SetHatchT(now - (on and f * HATCH_OPEN or (1 - f) * HATCH_SHUT))
		self:SetHatch(on)
		if on then
			self.SGHatchGoneAt = nil
			self:SGHatchCut(true)
		else
			self.SGHatchGoneAt = now + f * HATCH_SHUT
		end
		self:NextThink(now)
	end

	-- someone gets up out of the docked pod: the hatch opens and shuts behind him
	function ENT:SGHatchPass()
		if not IsValid(self:GetPod()) or self.SGReleaseAt then return end
		self:SGSetHatch(true)
		self.SGHatchShutAt = CurTime() + HATCH_OPEN + HATCH_HOLD * 0.5
	end

	-- the owner's launched pods beyond the server's number: the oldest empty one goes
	local function makeRoom(owner)
		if not IsValid(owner) then return true end
		local mine = {}
		for _, p in ipairs(SpaceGrid.Pod.Live or {}) do
			if IsValid(p) and p.SGOwner == owner then mine[#mine + 1] = p end
		end
		if #mine < cvMax:GetInt() then return true end
		for _, p in ipairs(mine) do
			if p:SGSeated() == 0 then p:Remove() return true end
		end
		return false
	end

	-- a pod into the dock (slide: it comes from outside and the claws shut behind it)
	function ENT:SGSpawnPod(slide)
		local hull = self:GetParent()
		if IsValid(hull) and hull.SGWreck then return end
		local K = self:SGKindData()
		if not K or IsValid(self:GetPod()) then return end
		local owner = IsValid(hull) and hull.SGOwner or (self.CPPIGetOwner and self:CPPIGetOwner())
		if slide and not makeRoom(owner) then return end
		local e = ents.Create("spacegrid_pod")
		if not IsValid(e) then return end
		e.SGKind = self:GetKind()
		local lp = slide and (K.dock + K.out * SLIDE_D) or K.dock
		e:SetPos(self:LocalToWorld(lp))
		e:SetAngles(self:LocalToWorldAngles(K.dockAng))
		e:Spawn()
		e:SetParent(self)
		e:SetLocalPos(lp)
		e:SetLocalAngles(K.dockAng)
		e.SGDock = self
		if IsValid(owner) and e.CPPISetOwner then e:CPPISetOwner(owner) end
		self:DeleteOnRemove(e)
		self:SetPod(e)
		self.SGReturnAt = nil
		if slide then
			self.SGSlideAt = CurTime()
			self:SGSetOpen(true)
		else
			self:SGSetOpen(false)
		end
		self:NextThink(CurTime())
	end

	-- launch the docked pod: claws open, then it goes (auto: at once - the ship is blowing up)
	function ENT:SGLaunch(auto)
		local pod = self:SGDocked()
		if not pod or self.SGReleaseAt then return false end
		self:SGSetOpen(true)
		-- (the inside hatch shuts first: the pod leaves once its lid is down - at once when the ship is blowing up)
		self.SGBoardQ, self.SGHatchShutAt = nil, nil
		local wait = OPEN_T
		if self:GetHatch() or self.SGHatchRec then
			self:SGSetHatch(false)
			wait = math.max(wait, (self.SGHatchGoneAt or 0) - CurTime())
		end
		if auto then
			self:SGRelease()
		else
			self.SGReleaseAt = CurTime() + wait
			self:NextThink(CurTime())
		end
		return true
	end

	function ENT:SGRelease()
		self.SGReleaseAt = nil
		local pod = self:GetPod()
		if not IsValid(pod) or pod:GetState() ~= SpaceGrid.Pod.DOCKED then return end
		local K = self:SGKindData()
		local now = CurTime()
		self:DontDeleteOnRemove(pod)
		local bg = pod:FindBodygroupByName("hatch")
		if bg and bg >= 0 then pod:SetBodygroup(bg, 0) end   -- (flying, its hatch is shut)
		pod:SGRelease(self)
		self:SetPod(NULL)
		self.SGLaunchedAt = now
		self.SGReturnAt = now + cvReturn:GetFloat()
		self.SGCloseAt = now + 1.5
		local fx = EffectData()
		fx:SetOrigin(self:LocalToWorld(K.kind == "lifeboat" and Vector(14, 64, 0) or Vector(10, 0, 0)))
		fx:SetNormal(self:GetForward())
		fx:SetScale(K.mass > 200 and 1.5 or 1)
		util.Effect("spacegrid_pod_launch", fx, true, true)
		local snd = sounds()
		if snd then SpaceGrid.Play(fx:GetOrigin(), snd.launch, 90, 0.9) end
	end

	local function dropFrom(list, set)
		if not istable(list) then return end
		for i = #list, 1, -1 do if set[list[i]] then table.remove(list, i) end end
	end

	-- the ship is destroyed: a pod with someone in it leaves at once, its sitters safe for a moment
	function ENT:SGAutoLaunch(core)
		if not cvAuto:GetBool() then return end
		local pod = self:GetPod()
		if not (IsValid(pod) and pod:GetState() == SpaceGrid.Pod.DOCKED) or pod:SGSeated() == 0 then return end
		local now = CurTime()
		pod.SGSafeUntil = now + SAFE
		local mine = { [pod] = true }
		for _, s in ipairs(pod.SGSeats or {}) do
			mine[s] = true
			local ply = IsValid(s) and s:GetDriver()
			-- (StarCore kills who is aboard a destroyed ship unless he cannot be harmed: for a few seconds he cannot)
			if IsValid(ply) and ply:IsPlayer() and not ply:HasGodMode() then
				ply:GodEnable()
				ply.SGPodGod = now + SAFE
				timer.Simple(SAFE, function()
					if IsValid(ply) and ply.SGPodGod and CurTime() >= ply.SGPodGod - 0.05 then
						ply.SGPodGod = nil
						ply:GodDisable()
					end
				end)
			end
		end
		-- (not part of the dying ship: StarCore must not throw, burn or empty it)
		if core then
			for _, key in ipairs({ "Parts", "Seats", "PhysParts" }) do dropFrom(core[key], mine) end
			core.Excluded = core.Excluded or {}
			for e in pairs(mine) do core.Excluded[e] = true end
		end
		self.SGReleaseAt = nil
		self.SGSlideAt = nil
		self:SGLaunch(true)
	end

	function ENT:TriggerInput(name, value)
		if name ~= "Launch" then return end
		local on = (tonumber(value) or 0) ~= 0
		if on and not self.SGLaunchWas then self:SGLaunch(false) end
		self.SGLaunchWas = on
	end

	-- E: the inside hatch opens and then he sits down in the docked pod; at an empty dock, a new pod comes
	function ENT:Use(ply)
		if not (IsValid(ply) and ply:IsPlayer()) or ply:InVehicle() then return end
		if SpaceGrid.ToolHasUse(ply) then return end   -- a held Use is the tool's; a tap is a Use (sv_use.lua)
		local now = CurTime()
		if now < (self.SGUseNext or 0) then return end
		self.SGUseNext = now + 0.4
		local pod = self:SGDocked()
		if pod then
			if self.SGReleaseAt then return end
			if self:GetHatch() and self:SGHatchF(now) >= 1 then
				pod:SGBoard(ply)
				self.SGHatchShutAt = now + HATCH_HOLD
			else
				self:SGSetHatch(true)
				self.SGHatchShutAt = nil
				self.SGBoardQ = self.SGBoardQ or {}
				self.SGBoardQ[ply] = now + (1 - self:SGHatchF(now)) * HATCH_OPEN
			end
			self:NextThink(now)
			return
		end
		if not IsValid(self:GetPod()) and now >= (self.SGLaunchedAt or 0) + 3 then self:SGSpawnPod(true) end
	end

	function ENT:Think()
		local now = CurTime()
		local K = self:SGKindData()
		if not self.SGStarted then
			self.SGStarted = true
			self:SGSpawnPod(false)
		end
		-- (where the hatch is: now and then again - a room may be built under a roof dock later)
		if now >= (self.SGHatchLookAt or 0) then
			self.SGHatchLookAt = now + 3
			self:SGHatchLook()
		end
		-- the inside hatch: who pressed E sits down once the lid is open; it shuts a moment later; the wall closes behind it
		if self.SGBoardQ then
			local left = false
			for ply, at in pairs(self.SGBoardQ) do
				if now >= at then
					self.SGBoardQ[ply] = nil
					local p = self:SGDocked()
					if p and not self.SGReleaseAt and IsValid(ply) and K and ply:GetPos():DistToSqr(self:LocalToWorld(K.way)) < 260 * 260 then p:SGBoard(ply) end
					self.SGHatchShutAt = now + HATCH_HOLD
				else
					left = true
				end
			end
			if not left then self.SGBoardQ = nil end
		end
		if self.SGHatchShutAt and now >= self.SGHatchShutAt then
			self.SGHatchShutAt = nil
			self:SGSetHatch(false)
		end
		if self.SGHatchGoneAt and now >= self.SGHatchGoneAt then
			self.SGHatchGoneAt = nil
			if not self:GetHatch() then self:SGHatchCut(false) end
		end
		if self.SGReleaseAt and now >= self.SGReleaseAt then self:SGRelease() end
		local pod = self:GetPod()
		-- a new pod sliding in
		if self.SGSlideAt then
			local f = math.Clamp((now - self.SGSlideAt) / SLIDE_T, 0, 1)
			if IsValid(pod) and K then
				local e = f * f * (3 - 2 * f)
				pod:SetLocalPos(K.dock + K.out * (SLIDE_D * (1 - e)))
			end
			if f >= 1 or not IsValid(pod) then
				self.SGSlideAt = nil
				self:SGSetOpen(false)
				local snd = sounds()
				if snd and IsValid(pod) then SpaceGrid.Play(self, snd.clamp, 70, 0.7) end   -- (in, the claws clamp)
			end
		end
		if self.SGCloseAt and now >= self.SGCloseAt then
			self.SGCloseAt = nil
			if not self.SGSlideAt then self:SGSetOpen(false) end
		end
		-- the pod gone (launched, or removed): a new one after a while
		if not IsValid(pod) then
			if not self.SGReturnAt then self.SGReturnAt = now + cvReturn:GetFloat() end
			if now >= self.SGReturnAt then self:SGSpawnPod(true) end
		end
		-- (the Jump key held by a sitter: spacegrid_pod.lua's KeyPress hook launches at once; this is the same, looked at
		-- ten times a second, should a seat not pass the key on)
		local dp = self:SGDocked()
		if dp and not self.SGReleaseAt then
			for _, s in ipairs(dp.SGSeats or {}) do
				local drv = IsValid(s) and s:GetDriver()
				if IsValid(drv) and drv:KeyDown(IN_JUMP) then self:SGLaunch(false) break end
			end
		end
		-- the hull a wreck (another way than StarCore's event): who sits in the pod leaves
		local hull = self:GetParent()
		local wreck = IsValid(hull) and hull.SGWreck == true
		if wreck and not self.SGWreckSeen then self:SGAutoLaunch(nil) end
		self.SGWreckSeen = wreck
		if WireLib and self.Outputs then
			local d = self:SGDocked()
			local docked, seated = d and 1 or 0, d and d:SGSeated() or 0
			if docked ~= self.SGOutDocked then self.SGOutDocked = docked WireLib.TriggerOutput(self, "Docked", docked) end
			if seated ~= self.SGOutSeated then self.SGOutSeated = seated WireLib.TriggerOutput(self, "Seated", seated) end
		end
		local busy = self.SGReleaseAt or self.SGSlideAt or self.SGBoardQ or self.SGHatchShutAt or self.SGHatchGoneAt
		self:NextThink(busy and now or now + 0.1)
		return true
	end

	function ENT:OnRemove()
		self.SGHatchGoneAt = nil
		self:SGHatchCut(false)
	end

	hook.Add("StarCore.Event", "SpaceGrid.PodAuto", function(core, ev)
		if ev ~= "destroyed" then return end
		local docks = {}
		for _, e in ipairs(core.Parts or {}) do
			for _, g in pairs(IsValid(e) and e.SpaceGridHull and e.SGDevices or {}) do
				for _, d in ipairs(g) do if IsValid(d) and d:GetClass() == "spacegrid_pod_dock" then docks[#docks + 1] = d end end
			end
		end
		for _, d in ipairs(docks) do d:SGAutoLaunch(core) end
	end)
else
	-- (its kind may come a moment after the entity: the bounds are set once it is known. They hold the inside hatch
	-- too: its open lid, the long ladder down two decks)
	function ENT:Think()
		if self.SGBounds then return end
		local K = kinds()[self:GetKind()]
		if not K then return end
		self.SGBounds = true
		local a, b = K.rays[1], K.rays[2]
		self:SetRenderBounds(Vector(-260, math.min(a.y - 30, -100), math.min(a.z - 30, -100)), Vector(b.x + 30, math.max(b.y + 30, 100), math.max(b.z + 30, 100)))
	end

	local function drawAt(ent, pos, ang)
		ent:SetRenderOrigin(pos); ent:SetRenderAngles(ang)
		ent:InvalidateBoneCache(); ent:SetupBones(); ent:DrawModel()
	end

	-- ---- the inside hatch (contract_models.md section 2). Hatch space: origin = the way's middle on the inner face of
	-- the wall (dock x -8.6; ceiling -8.0, deck -8.8), +x into the room = dock -x, +z = dock +z - on a wall turned round
	-- its x so that +z is the ship's up (the grab handle above, the lid's hinge upright)
	local HATCH_M = { [0] = "models/spacegrid/pod_hatch.mdl", "models/spacegrid/pod_hatch_roof.mdl", "models/spacegrid/pod_hatch.mdl" }
	local LADDER_M = { "models/spacegrid/pod_hatch_ladder_s.mdl", "models/spacegrid/pod_hatch_ladder_l.mdl" }
	local LID_M, PLUG_M = "models/spacegrid/pod_hatch_lid.mdl", "models/spacegrid/pod_hatch_plug.mdl"
	local DEPTH = { [0] = 8.6, 8.0, 8.8 }
	local LID_X = { [0] = 5.3, 7.4, 5.3 }   -- the lid's hinge: the frame's plate (0.7 / 2.8) + 4.6
	local LID_Y = -27.6

	-- the hatch's place and angles in dock space (nil until the server has said where it is)
	function ENT:SGHatchPlace()
		local cfg = self:GetHatchCfg()
		if cfg <= 0 then return nil end
		local hull = self:GetParent()
		local h = self.SGHP
		if h and h.cfg == cfg and (h.hulled or not IsValid(hull)) then return h end
		local K = kinds()[self:GetKind()]
		if not K then return nil end
		local place, ladder = (cfg - 1) % 4, math.floor((cfg - 1) / 4)
		local up = Vector(0, 0, 1)
		if place == 0 and IsValid(hull) then
			local u = WorldToLocal(hull:GetUp(), angle_zero, vector_origin, self:GetAngles())
			u.x = 0
			if u:LengthSqr() > 0.01 then
				u:Normalize()
				up = u
			end
		end
		h = { cfg = cfg, place = place, ladder = ladder, hulled = IsValid(hull),
			pos = K.way - Vector(DEPTH[place] or 8.6, 0, 0), ang = Vector(-1, 0, 0):AngleEx(up), way = K.way }
		self.SGHP = h
		return h
	end

	-- one clientside model per job, made when first needed (and made anew when its model changes)
	function ENT:SGPiece(key, path)
		local m = self[key]
		if IsValid(m) and m.SGPath == path then return m end
		if IsValid(m) then m:Remove() end
		m = ClientsideModel(path, RENDERGROUP_OPAQUE)
		if not IsValid(m) then return nil end
		m:SetNoDraw(true)
		m.SGPath = path
		self[key] = m
		return m
	end

	function ENT:SGDrawHatch()
		local h = self:SGHatchPlace()
		if not h then return end
		local pos, ang = self:GetPos(), self:GetAngles()
		local hp, ha = LocalToWorld(h.pos, h.ang, pos, ang)
		local f = self:SGHatchF()
		local m = self:SGPiece("SGHatchFrameM", HATCH_M[h.place] or HATCH_M[0])
		if m then drawAt(m, hp, ha) end
		self.SGHatchDrawn = FrameNumber()   -- (tests read it)
		-- the lid: on its hinge, turned by -a round the hatch's z
		local e = f * f * (3 - 2 * f)
		local lp, la = LocalToWorld(Vector(LID_X[h.place] or 5.3, LID_Y, 0), Angle(0, -LID_DEG * e, 0), hp, ha)
		m = self:SGPiece("SGHatchLidM", LID_M)
		if m then drawAt(m, lp, la) end
		if h.place == 1 and LADDER_M[h.ladder] then
			m = self:SGPiece("SGHatchLadderM", LADDER_M[h.ladder])
			if m then drawAt(m, hp, ha) end
		end
		-- the plug in the dock's hole outside: whenever the hatch is shut
		if f <= 0 and not self:GetHatch() then
			m = self:SGPiece("SGHatchPlugM", PLUG_M)
			if m then
				drawAt(m, LocalToWorld(h.way, angle_zero, pos, ang), ang)
				self.SGPlugDrawn = FrameNumber()
			end
		end
	end

	function ENT:Draw()
		self:SGDrawHatch()
		local pc = PIECES[self:GetKind()]
		if not pc then return end   -- (the drop pod's cradle: nothing moves)
		local m = self.SGPieceM
		if not IsValid(m) then
			m = ClientsideModel(pc.model, RENDERGROUP_OPAQUE)
			if not IsValid(m) then return end
			m:SetNoDraw(true)
			self.SGPieceM = m
		end
		local f = self:SGOpenF()
		local la = self.SGLA
		if not la or self.SGF ~= f then
			la = la or {}
			local e = f * f * (3 - 2 * f)
			for i, p in ipairs(pc.list) do la[i] = SpaceGrid.Pod.Swing(p[2], pc.open * e) end
			self.SGLA, self.SGF = la, f
		end
		local pos, ang = self:GetPos(), self:GetAngles()
		for i, p in ipairs(pc.list) do
			local wp, wa = LocalToWorld(p[1], la[i], pos, ang)
			drawAt(m, wp, wa)
		end
	end

	function ENT:OnRemove()
		for _, k in ipairs({ "SGPieceM", "SGHatchFrameM", "SGHatchLidM", "SGHatchLadderM", "SGHatchPlugM" }) do
			if IsValid(self[k]) then self[k]:Remove() end
		end
	end
end
