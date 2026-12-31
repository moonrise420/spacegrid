-- SpaceGrid: a hull - every part joined into it is one piece of ONE collision body (no welds). The parts list
-- lives in self.SG (lua/spacegrid/sh_core.lua); the clients get it from the server and build the same body, so
-- walking on it is smooth, and they draw the part models.
AddCSLuaFile()

ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "SpaceGrid Hull"
ENT.Author = "SpaceGrid"
ENT.Spawnable = false
ENT.RenderGroup = RENDERGROUP_BOTH
ENT.SpaceGridHull = true

local ROOT_MODEL = "models/props_junk/popcan01a.mdl"   -- never drawn: an entity needs some model

function ENT:SetupDataTables()
	self:NetworkVar("Int", 0, "SGRev")   -- counts the changes of the part list; the clients ask for the list when it moved
	self:NetworkVar("Float", 0, "SGCame")   -- when it came out of a gate: told together with its new place (cl_gate.lua)
end

function ENT:Initialize()
	if SERVER then
		self:SetModel(ROOT_MODEL)
		-- (what moves where it is made keeps its motion when it is frozen: sv_hull.lua KeepMotion)
		local giveBack = SpaceGrid.KeepMotion and SpaceGrid.KeepMotion(self, Vector(-4, -4, -4), Vector(4, 4, 4))
		self:PhysicsInitBox(Vector(-4, -4, -4), Vector(4, 4, 4))
		self:SetMoveType(MOVETYPE_VPHYSICS)
		self:SetSolid(SOLID_VPHYSICS)
		self:SetUseType(SIMPLE_USE)
		if SpaceGrid.WatchTouch then SpaceGrid.WatchTouch(self) end   -- (sv_crowd.lua)
		local phys = self:GetPhysicsObject()
		if IsValid(phys) then phys:EnableMotion(false) end   -- a new hull is frozen: building stays calm
		if giveBack then giveBack() end
		self.SG = self.SG or SpaceGrid.NewState()
		if self.SGDupe and self.SG.count == 0 then self:SGLoad(self.SGDupe) end
	else
		self.SG = SpaceGrid.NewState()
		self.SGModels = self.SGModels or {}   -- (kept when a full update re-creates the entity)
		self.SGRevHave = -1
		self.SGAsk = 0
	end
end

-- (re)build the one collision body from all parts. Keeps frozen / moving as it was.
function ENT:SGRebuild()
	local conv, mn, mx, mass, raw = SpaceGrid.StateCollision(self.SG)
	if #conv == 0 then return false end
	self.SGPiecesRaw = raw
	-- (server: how the ship moved - its keel's body, or its own before it had a keel; a ship that StarCore flies has no
	-- gravity: it must not start to sink when a part is added)
	local state = SERVER and SpaceGrid.KeelState and SpaceGrid.KeelState(self) or nil
	-- (what moves where the new body is made keeps its motion when it is frozen: sv_hull.lua KeepMotion)
	local giveBack = SERVER and SpaceGrid.KeepMotion and SpaceGrid.KeepMotion(self, mn, mx)
	-- (its size and pieces are known before its body is there: as soon as it is, the game asks what may touch it, and the
	-- answer counts them - sv_crowd.lua)
	self.SGMins, self.SGMaxs, self.SGPieces = mn, mx, #conv
	if SERVER then
		self.SGConv, self.SGSpots = conv, nil
		self:SetCustomCollisionCheck(self.SGHeldBy ~= nil or #conv >= SpaceGrid.CROWD_ASK)
	end
	local ok = SpaceGrid.MakeBody(self, conv, SERVER and math.Clamp(mass, 1, 50000) or nil)
	self.SGPhysOk = ok
	if SERVER then
		self:SetMoveType(MOVETYPE_VPHYSICS)
		self:SetSolid(SOLID_VPHYSICS)
	end
	self:EnableCustomCollisions(true)
	self:SetCollisionBounds(mn, mx)
	local phys = self:GetPhysicsObject()
	if IsValid(phys) then
		if SERVER then
			-- the ship one sees stays a frozen body that is put where its keel is after every physics step; the keel flies,
			-- falls and lands (sv_keel.lua). A frozen body is the one thing the physics' pair lists never count.
			phys:EnableMotion(false)
			if giveBack then giveBack() end
			self.StarCoreFollower = true   -- (StarCore moves the keel, not this)
			SpaceGrid.SyncKeel(self, state, mass)
		else
			phys:EnableMotion(false)
			phys:SetPos(self:GetPos())
			phys:SetAngles(self:GetAngles())
		end
	end
	if CLIENT then self:SetRenderBounds(mn, mx) end
	return ok
end

if SERVER then
	-- Use on the ship: sit down on the seat one looks at (sv_doors.lua); looking at a landing leg: fold or unfold
	-- the legs (sv_gear.lua)
	-- held with the physgun it is a moving body: what is welded to it goes with it (sv_keel.lua)
	function ENT:PhysicsUpdate(phys)
		if self.SGHeldBy then SpaceGrid.HeldStep(self, phys) end
	end
	function ENT:Use(ply)
		if ply.SGCryo and SpaceGrid.UseCrew and SpaceGrid.UseCrew(self, ply) then return end   -- (asleep in a cryo pod: Use only wakes)
		if SpaceGrid.UseSeat and SpaceGrid.UseSeat(self, ply) then return end
		if SpaceGrid.UsePad and SpaceGrid.UsePad(self, ply) then return end   -- standing on a transport pad (spacegrid_pad.lua)
		if SpaceGrid.UseGear and SpaceGrid.UseGear(self, ply) then return end
		if SpaceGrid.UseHatch and SpaceGrid.UseHatch(self, ply) then return end   -- a maintenance hatch: in or out (sv_hatch.lua)
		if SpaceGrid.UseCrew and SpaceGrid.UseCrew(self, ply) then return end   -- in a crew room: heal, eat, ... (sv_crew.lua)
		if SpaceGrid.UseLift then SpaceGrid.UseLift(self, ply) end   -- looking at a lift shaft: the lift comes (sv_devices.lua)
	end

	-- the part list as plain data (duplicator, saves)
	-- (the keys a surface's paint is saved under: colour, texture, size; o and i as since the first paint)
	local function paintKeys(s) return "p" .. s, "p" .. s .. "t", s == "i" and "pis" or ("p" .. s .. "s2") end

	function ENT:SGSave()
		local out = {}
		for _, p in pairs(self.SG.parts) do
			local d = { t = p.t, x = p.pos.x, y = p.pos.y, z = p.pos.z, p = p.ang.p, w = p.ang.y, r = p.ang.r }
			if p.paint then   -- (its paint, sh_paint.lua)
				local q = p.paint
				for _, s in ipairs(SpaceGrid.PaintSurfaces) do
					local kc, kt, kz = paintKeys(s)
					d[kc], d[kt], d[kz] = q[s], q[s .. "t"], q[s .. "s"]
				end
			end
			out[#out + 1] = d
		end
		return out
	end

	function ENT:SGLoad(list)
		self.SG = SpaceGrid.NewState()
		for _, d in ipairs(list or {}) do
			if SpaceGrid.Parts[d.t] then
				local q = {}
				for _, s in ipairs(SpaceGrid.PaintSurfaces) do
					local kc, kt, kz = paintKeys(s)
					q[s], q[s .. "t"], q[s .. "s"] = tonumber(d[kc]), d[kt], tonumber(d[kz])
				end
				local paint = SpaceGrid.PaintNorm(q)
				SpaceGrid.StateAdd(self.SG, d.t, Vector(d.x, d.y, d.z), Angle(d.p, d.w, d.r), nil, paint)
			end
		end
		for _, k in ipairs(self.SGDupeOpen or {}) do self.SG.open[k] = true end   -- (the ends that were opened by hand)
		self.SGDupeOpen = nil
		self.SGDupe = nil
		if self.SG.count > 0 then SpaceGrid.Commit(self) end
	end

	-- duplicator / saves: the live tables stay here, the copy carries the plain list; a pasted hull is made by the
	-- function below (the list is on the entity before it spawns, Initialize builds it)
	function ENT:OnEntityCopyTableFinish(data)
		data.SG, data.SGMins, data.SGMaxs, data.SGOwner = nil, nil, nil, nil
		data.SGDupe = self:SGSave()
		data.SGDupeOpen = {}
		-- (an end a docked ship holds open is not saved open: sv_collar.lua)
		for k in pairs(self.SG.open or {}) do
			local c = self.SGCollars and self.SGCollars[k]
			if not c or c.was then data.SGDupeOpen[#data.SGDupeOpen + 1] = k end
		end
		-- (frozen or not is the keel's: the hull itself is a shadow that always "moves")
		local body = SpaceGrid.Body(self)
		data.SGFrozen = not (IsValid(body) and body:IsMotionEnabled())
	end

	duplicator.Allow("spacegrid_hull")
	duplicator.RegisterEntityClass("spacegrid_hull", function(ply, data)
		if IsValid(ply) and not gamemode.Call("PlayerSpawnSENT", ply, "spacegrid_hull") then return end
		-- (a pasted ship's parts count against the part limit, sv_hull.lua)
		if IsValid(ply) and SpaceGrid.OverLimit and SpaceGrid.OverLimit(ply, 0, istable(data.SGDupe) and #data.SGDupe or 0) then return end
		local e = ents.Create("spacegrid_hull")
		if not IsValid(e) then return end
		e:SetPos(data.Pos or vector_origin)
		e:SetAngles(data.Angle or angle_zero)
		e.SGDupe = data.SGDupe
		e.SGDupeOpen = data.SGDupeOpen
		e:Spawn()
		e:Activate()
		if IsValid(ply) then
			e.SGOwner = ply
			if e.CPPISetOwner then e:CPPISetOwner(ply) end
			gamemode.Call("PlayerSpawnedSENT", ply, e)
			local k = e.SGKeel
			if IsValid(k) then
				k.SGOwner = ply
				if k.CPPISetOwner then k:CPPISetOwner(ply) end
			end
		end
		local po = data.PhysicsObjects and data.PhysicsObjects[0]
		local phys = SpaceGrid.Body(e)   -- (the keel: it moves the ship)
		if IsValid(phys) and (po or data.SGFrozen ~= nil) then
			local frozen = SpaceGrid.TooBig(e)
			if data.SGFrozen ~= nil then frozen = frozen or data.SGFrozen else frozen = frozen or po.Frozen end
			-- (by the keel's own way: a new keel is held until its links are made, then let go - set moving at once, it moved in
			-- its own hull in that tick, a former crash)
			if SpaceGrid.KeelWant then SpaceGrid.KeelWant(e, not frozen) else phys:EnableMotion(not frozen) if not frozen then phys:Wake() end end
		end
		-- pasted into another ship (a player pastes where he looks; the copy of a flying ship onto it): the two keels lay in
		-- each other and threw both ships at 1500-1800 - they do not meet until apart, as the two halves of a cut
		--
		if SpaceGrid.KeelApartOverlap then SpaceGrid.KeelApartOverlap(e) end
		return e
	end, "Data")
else
	-- the kill notice when a ship (or a closing door, a lift platform) hits a player: the game's own prop icon. Without
	-- it the notice had no icon and the console said "killicon not found 'spacegrid_hull'" (multiplayer test).
	for _, class in ipairs({ "spacegrid_hull", "spacegrid_door", "spacegrid_lift" }) do
		if not killicon.Exists(class) then killicon.AddAlias(class, "prop_physics") end
	end

	function ENT:Think()
		-- the client's copy of the body follows the entity (it does not simulate by itself)
		local phys = self:GetPhysicsObject()
		if IsValid(phys) then
			phys:SetPos(self:GetPos())
			phys:SetAngles(self:GetAngles())
		end
		-- behind the server's revision for a quarter of a second (the list or the changes are normally already on
		-- their way): ask for the whole list
		if self:GetSGRev() ~= self.SGRevHave then
			local now = RealTime()
			self.SGBehind = self.SGBehind or now
			if now - self.SGBehind > 0.25 and self.SGAsk < now then
				self.SGAsk = now + 0.5
				net.Start("SpaceGrid.Req")
				net.WriteEntity(self)
				net.SendToServer()
			end
		else
			self.SGBehind = nil
		end
		self:SetNextClientThink(CurTime())
		return true
	end

	function ENT:Draw() end              -- the parts are drawn as models of their own (cl_hull.lua)
	function ENT:DrawTranslucent() end

	function ENT:OnRemove()
		local models = table.Add(table.ClearKeys(table.Copy(self.SGModels or {})), table.ClearKeys(table.Copy(self.SGEndModels or {})))
		-- (a full update removes and re-creates the entity: only clean up when it is really gone)
		timer.Simple(0, function()
			if IsValid(self) then return end
			for _, m in pairs(models or {}) do
				if IsValid(m) then m:Remove() end
			end
		end)
	end
end
