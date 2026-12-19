-- SpaceGrid: the landing guide of a hangar XL. One entity class for the two pieces (lua/spacegrid/sv_devices.lua makes
-- it with the part, e.SGKind): "pad" (part xl_guide: the platform, the wall lamp columns, the tractor emitter on its
-- ceiling beam) and "lane" (part xl_guide_lane: arrow heads and lamp rows that chase towards the pad). The numbers of
-- the models:, section 3.
--
--  * The pad finds its hangar along its own axis: the lane pieces in a row, the gate XL at the mouth (or an open end).
--  * A small ship (another SpaceGrid ship, a StarCore ship of props, a vehicle or a prop craft with a seat) that fits
--    through the gate and comes near the open mouth: the lane, wall and gate frame lamps chase inwards, the pad and
--    the tractor emitter light up.
--  * Inside, over the lane or the pad, and slow (its pilot let go, or got up): the tractor takes it. It is held as a
--    parked ship is held in a flying one (frozen, put on its place in the carrier every step - sv_keel.lua's riders and
--    stowed ships; the physics never pushes it): it glides to the pad's middle, levels and sets down on the pad. Its
--    speed when caught runs out softly; nothing is ever faster than a walk. Where the carrier's own code already holds
--    it (a stowed ship, a stowed rider), only its place there is changed - the two never pull against each other.
--  * Landed it stays there, frozen, and goes with the carrier when it flies (the carrier's stowing does that).
--  * The pilot takes it back with any flight key (or Wire flight input): the ship is let go with the carrier's speed and
--    flies. Someone who sits down at its helm, or picks it up with the physgun, has it at once too.
-- Use (E) on the pad switches the guide on and off. Wiremod: input On; outputs Busy (a ship comes or is pulled in),
-- Landed (a ship sits on the pad).
AddCSLuaFile()

ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "SpaceGrid Landing Guide"
ENT.Author = "SpaceGrid"
ENT.Spawnable = false
ENT.DoNotDuplicate = true      -- a pasted hull makes its devices itself
ENT.PhysgunDisabled = true
ENT.SpaceGridDoor = true       -- for the build tool and the Remover it stands for its ship, as a door does
ENT.RenderGroup = RENDERGROUP_BOTH

local IDLE, COMING, PULLING, LANDED = 0, 1, 2, 3
local PAD_Z, LANE_Z = 52.2, 55.2          -- the device sits on the pad's top / the lane's floor: part origin this far up
local PAD_MIN, PAD_MAX = Vector(-136, -136, -4), Vector(136, 136, 0.6)   -- the platform, for Use and the Wire tool
local LENS_Z = 155.2 + PAD_Z               -- the emitter's lens over the device
local BEAM = 165                           -- a ship's top stays under the emitter's ceiling beam (part z 170)
local LIFT = 0.3                           -- landed: its lowest point this far over the pad's top

function ENT:SetupDataTables()
	self:NetworkVar("Int", 0, "State")
	self:NetworkVar("Bool", 0, "Off")
	self:NetworkVar("Bool", 1, "Lane")
	self:NetworkVar("Bool", 2, "Rev")       -- (a lane piece turned against the hangar: its groups run the other way)
	self:NetworkVar("Bool", 3, "HasGate")
	self:NetworkVar("Entity", 0, "Pad")     -- (a lane piece: the pad it chases for)
	self:NetworkVar("Vector", 0, "GatePos") -- (the pad: the gate's frame lamps, in the pad device's space)
	self:NetworkVar("Angle", 0, "GateAng")
	self:NetworkVar("Float", 0, "Since")    -- (when the state began)
end

function ENT:Initialize()
	self:EnableCustomCollisions(true)
	if SERVER then
		self:SetModel("models/spacegrid/door_leaf_s.mdl")   -- (never drawn: the client draws the lit lamps)
		self:SetMoveType(MOVETYPE_NONE)
		self:DrawShadow(false)
		local lane = self.SGKind == "lane"
		self:SetLane(lane)
		if lane then
			self:SetSolid(SOLID_NONE)
		else
			self:SetSolid(SOLID_OBB)
			self:SetCollisionBounds(PAD_MIN, PAD_MAX)
			self:SetUseType(SIMPLE_USE)
			self.SGOn = true
			if WireLib then
				self.Inputs = WireLib.CreateInputs(self, { "On" })
				self.Outputs = WireLib.CreateOutputs(self, { "Busy", "Landed" })
			end
		end
	end
	if CLIENT then self:SGBounds() end
end

-- (rays - the Use key's aim, the Wire tool's - find the platform; nobody bumps into it, the part's floor is the solid one)
function ENT:TestCollision(start, delta, isbox, extents)
	if isbox or self:GetLane() then return end
	return SpaceGrid.BoxHit(self, start, delta, isbox, extents, PAD_MIN, PAD_MAX)
end

if SERVER then
	local GATE = { xl_gate = true, xl_shutter = true, xl_blast = true, xl_jaws = true, xl_auto = true }
	local APPROACH = 1600     -- how far before the mouth a ship counts as coming
	local SCAN = 0.25         -- seconds between looks for ships
	local VMAX, VDOWN, ACC = 90, 32, 80        -- the tractor's speed (along, down) and how fast it changes, units a second
	local V0 = 80             -- a caught ship's own speed against the carrier, at most
	local LEVEL = 18          -- degrees a second while it levels
	local SLOW, SLOW_TURN = 70, 20             -- caught only slower than this against the carrier (units, degrees a second)
	local KEYS = bit.bor(IN_FORWARD, IN_BACK, IN_MOVELEFT, IN_MOVERIGHT, IN_JUMP, IN_DUCK, IN_SPEED)

	local guided = setmetatable({}, { __mode = "k" })   -- ship -> the pad that pulls it or holds it landed
	local freed = setmetatable({}, { __mode = "k" })    -- ship -> the pad its pilot took it back from (not caught again at once)
	SpaceGrid.LandGuided = guided   -- (tests read it)

	-- ---------------------------------------------------------------------------------------------------------------
	-- the hangar: from the pad along its axis the lane pieces, then the gate (or the open end) = the mouth
	local function across(part, i)
		local f = part.ports[i]
		for j, g in ipairs(part.ports) do
			if j ~= i and g.type == "XL" and g.dir:Dot(f.dir) < -0.99 then return j end
		end
	end
	local function walk(st, pad, i)
		local out = { lanes = {}, n = 0 }
		local cur, port = pad, i
		for _ = 1, 16 do
			local l = cur.links[port]
			if not l then out.endPart, out.endPort = cur, port return out end
			local nb = st.parts[l[1]]
			if not nb then return out end
			if GATE[nb.t] then out.gate = nb return out end
			local j = nb.t ~= "xl_guide" and across(nb, l[2])
			if not j then out.blocked = true return out end   -- (another guide's hangar, a corner, a tee: no mouth this way)
			if nb.t == "xl_guide_lane" then out.lanes[#out.lanes + 1] = nb end
			out.n = out.n + 1
			cur, port = nb, j
		end
		out.blocked = true
		return out
	end

	function ENT:SGRefresh() self.SGDirty = true end   -- (sv_devices.lua: the ship was built on)

	function ENT:SGHangar()
		if self.SGH and not self.SGDirty then return self.SGH end
		self.SGDirty = nil
		local hull, pad = self:GetParent(), self.SGPart
		if not (IsValid(hull) and hull.SG and pad and hull.SG.parts[pad.id] == pad) then self.SGH = nil return nil end
		local st = hull.SG
		local best
		for i, f in ipairs(pad.ports) do
			if f.type == "XL" then
				local w = walk(st, pad, i)
				w.port, w.dir = i, f.dir
				-- (the way with a gate; else with lane pieces; else an open end)
				w.score = (w.gate and 4 or 0) + (#w.lanes > 0 and 2 or 0) + ((not w.blocked and w.endPart) and 1 or 0)
				if not best or w.score > best.score then best = w end
			end
		end
		if not best or best.score == 0 then
			self.SGH = nil
			self:SetHasGate(false)
			return nil
		end
		local h = { s = pad.ang:Forward():Dot(best.dir) > 0 and 1 or -1, gate = best.gate, lanes = best.lanes }
		-- the mouth along the pad's axis (pad part space)
		local mouthAt
		if best.gate then
			mouthAt = best.gate.pos
			-- (its outer end: an end wall there shuts it)
			for i, f in ipairs(best.gate.ports) do
				if not best.gate.links[i] then h.endKey = SpaceGrid.PortKey(f.pos) end
			end
		elseif best.endPart then
			local f = best.endPart.ports[best.endPort]
			mouthAt = f.pos
			h.endKey = SpaceGrid.PortKey(f.pos)
		end
		if not mouthAt then self.SGH = nil return nil end
		h.mouth = WorldToLocal(mouthAt, angle_zero, pad.pos, pad.ang).x * h.s
		-- the lane pieces chase for this pad (turned against the hangar: the other way round)
		local fwd = pad.ang:Forward() * h.s
		local mine = {}
		for _, lp in ipairs(best.lanes) do
			local g = hull.SGDevices and hull.SGDevices[lp.id]
			local e = g and g[1]
			if IsValid(e) and e:GetClass() == "spacegrid_landguide" then
				e:SetPad(self)
				e:SetRev(lp.ang:Forward():Dot(fwd) < 0)
				mine[e] = true
			end
		end
		for e in pairs(self.SGLanes or {}) do if IsValid(e) and not mine[e] and e:GetPad() == self then e:SetPad(NULL) end end
		self.SGLanes = mine
		-- the gate's frame lamps (on its outside: turned round when its +x looks into the hangar)
		if best.gate then
			local g = best.gate
			local ga = Angle(g.ang.p, g.ang.y, g.ang.r)
			if g.ang:Forward():Dot(fwd) < 0 then ga:RotateAroundAxis(g.ang:Up(), 180) end
			local dp, da = LocalToWorld(Vector(0, 0, -PAD_Z), angle_zero, pad.pos, pad.ang)
			local lp, la = WorldToLocal(g.pos, ga, dp, da)
			self:SetGatePos(lp)
			self:SetGateAng(la)
			self:SetHasGate(true)
		else
			self:SetHasGate(false)
		end
		self.SGH = h
		return h
	end

	-- is the mouth open: the gate's door open, its field off or passable; an open end
	function ENT:SGMouthOpen(h)
		local hull = self:GetParent()
		local wall = h.endKey and hull.SG.ends and hull.SG.ends[h.endKey]
		if wall and not wall.joint then return false end
		if h.gate then
			local g = hull.SGDoors and hull.SGDoors[h.gate.id]
			local d = g and g[1]
			if IsValid(d) then return d:GetOpen() end
			for _, f in ipairs(hull.SGFields and hull.SGFields[h.gate.id] or {}) do
				if IsValid(f) and f:GetOn() and not f:GetPassable() then return false end
			end
			return true
		end
		return true
	end

	-- ---------------------------------------------------------------------------------------------------------------
	-- frames: the carrier's hull (what is seen, and what the carrier's own stowing places by - its keel can be a tick
	-- ahead: placed by the keel, a landed ship stood 4 units off in a flying carrier), the pad part in the world; the
	-- keel's body for its speed while it flies
	local function carrierFrame(hull)
		local k = hull.SGKeel
		local kp = IsValid(k) and k:GetPhysicsObject()
		return hull:GetPos(), hull:GetAngles(), (IsValid(kp) and kp:IsMotionEnabled()) and kp or nil
	end
	function ENT:SGFrames()
		local hull, pad = self:GetParent(), self.SGPart
		local cp, ca, kp = carrierFrame(hull)
		local pp, pa = LocalToWorld(pad.pos, pad.ang, cp, ca)
		return pp, pa, cp, ca, kp
	end
	-- the carrier's speed at a point (0 while it stands)
	local function carrierVel(kp, at)
		if not IsValid(kp) then return Vector(0, 0, 0) end
		local w = kp:LocalToWorldVector(kp:GetAngleVelocity()) * (math.pi / 180)
		return kp:GetVelocity() + w:Cross(at - kp:LocalToWorld(kp:GetMassCenter()))
	end

	-- ---------------------------------------------------------------------------------------------------------------
	-- the ships: a SpaceGrid ship ("sg": its hull), a StarCore ship of props ("core": its core), a vehicle or a prop craft
	-- with a seat ("gen": the vehicle). Their frame C: the ship's level frame; their box in C.
	local function sgCore(core)
		local w = core:GetNWEntity("starcore_walk_on")
		if IsValid(w) and w.SpaceGridHull then return true end
		for _, e in ipairs(core.PhysParts or {}) do
			if IsValid(e) and (e.SpaceGridKeel or e.SpaceGridHull) then return true end
		end
		return false
	end
	local function coreOf(c)
		if c.kind == "core" then return c.key end
		if c.kind == "sg" then return IsValid(c.key.SGCore) and c.key.SGCore or (SpaceGrid.CoreOf and SpaceGrid.CoreOf(c.key)) end
	end
	-- the body that tells where the ship is and how it moves
	local function bodyOf(c)
		if c.kind == "sg" then return SpaceGrid.Body(c.key) end
		return c.key:GetPhysicsObject()
	end
	-- the ship's level frame in the world
	local function frameOf(c)
		local e = c.key
		if c.kind == "sg" then
			local p = SpaceGrid.Body(e)
			if IsValid(p) then return p:GetPos(), p:GetAngles() end
			return e:GetPos(), e:GetAngles()
		end
		if c.kind == "core" then return e:GetPos(), e:LocalToWorldAngles(e.Helm and e.Helm.refAng or angle_zero) end
		return e:GetPos(), e:GetAngles()
	end
	local function corners(a, b)
		return { Vector(a.x, a.y, a.z), Vector(b.x, a.y, a.z), Vector(a.x, b.y, a.z), Vector(b.x, b.y, a.z),
			Vector(a.x, a.y, b.z), Vector(b.x, a.y, b.z), Vector(a.x, b.y, b.z), Vector(b.x, b.y, b.z) }
	end
	-- the ship's box in its frame C (a SpaceGrid ship's changes with its legs: read anew)
	local function boxOf(c)
		if c.kind == "sg" then return c.key.SGMins, c.key.SGMaxs end
		if c.mn then return c.mn, c.mx end
		local fp, fa = frameOf(c)
		local lo, hi = Vector(math.huge, math.huge, math.huge), Vector(-math.huge, -math.huge, -math.huge)
		local function add(e, a, b)
			for _, q in ipairs(corners(a, b)) do
				local l = WorldToLocal(e:LocalToWorld(q), angle_zero, fp, fa)
				lo = Vector(math.min(lo.x, l.x), math.min(lo.y, l.y), math.min(lo.z, l.z))
				hi = Vector(math.max(hi.x, l.x), math.max(hi.y, l.y), math.max(hi.z, l.z))
			end
		end
		if c.kind == "core" then
			add(c.key, c.key.LocalMins, c.key.LocalMaxs)
		else
			for e in pairs(c.bodies or { [c.key] = true }) do if IsValid(e) then add(e, e:OBBMins(), e:OBBMaxs()) end end
		end
		if c.bodies then c.mn, c.mx = lo, hi end
		return lo, hi
	end
	-- the bodies that are moved: a SpaceGrid ship's keel and what is welded to it (its hull follows its keel by
	-- itself, what is welded to the hull rides on it); a StarCore ship's parts; a craft's parts
	local function bodyList(c)
		local list = {}
		local function add(e)
			if IsValid(e) and not e:IsWorld() and not e:IsPlayer() and not e:IsNPC() and not IsValid(e:GetParent()) and IsValid(e:GetPhysicsObject()) then list[#list + 1] = e end
		end
		if c.kind == "sg" then
			local k = IsValid(c.key.SGKeel) and c.key.SGKeel or c.key
			add(k)
			for _, o in pairs(constraint.GetAllConstrainedEntities(k) or {}) do
				if o ~= k and o ~= c.key and not o.SpaceGridHull and not o.SpaceGridKeel then add(o) end
			end
		elseif c.kind == "core" then
			local seen = {}
			for _, e in ipairs(c.key.PhysParts or {}) do if not seen[e] then seen[e] = true add(e) end end
			if not seen[c.key] then add(c.key) end
		else
			for _, o in pairs(constraint.GetAllConstrainedEntities(c.key) or { c.key }) do
				if not o.SpaceGridHull and not o.SpaceGridKeel then add(o) end
			end
		end
		return list
	end
	local function seatsOf(c)
		local out = {}
		if c.kind == "sg" then
			for _, g in pairs(c.key.SGSeats or {}) do for _, s in ipairs(g) do if IsValid(s) and s.SGPilot then out[#out + 1] = s end end end
		elseif c.kind == "core" then
			if IsValid(c.key.PilotSeat) then out[1] = c.key.PilotSeat end
		else
			for e in pairs(c.bodies or { [c.key] = true }) do if IsValid(e) and e:IsVehicle() then out[#out + 1] = e end end
		end
		return out
	end
	local function hasDriver(c)
		for _, s in ipairs(seatsOf(c)) do if IsValid(s:GetDriver()) then return true end end
		return false
	end
	local function driverKeys(c)
		for _, s in ipairs(seatsOf(c)) do
			local d = s:GetDriver()
			if IsValid(d) and d:IsPlayer() and bit.band(d:GetCurrentCommand():GetButtons(), KEYS) ~= 0 then return true end
		end
		return false
	end
	-- does the pilot fly (helm off while the tractor holds it: StarCore's own reading of the keys, Wire flight inputs,
	-- or a test's)
	local function pilotFlies(c, core)
		if IsValid(core) and core.Helm and StarCore and StarCore.ReadInput then
			local ok, inp = pcall(StarCore.ReadInput, core)
			if ok and istable(inp) then
				if (inp.fwd or 0) ~= 0 or (inp.up or 0) ~= 0 or (inp.strafe or 0) ~= 0 or math.abs(inp.turn or 0) > 0.15 or inp.boost == true then return true end
				if inp.free and ((inp.yawRate or 0) ~= 0 or (inp.pitchRate or 0) ~= 0 or (inp.roll or 0) ~= 0) then return true end
			end
			return false
		end
		return driverKeys(c)
	end

	-- ---------------------------------------------------------------------------------------------------------------
	-- the ships near this hangar
	function ENT:SGCandidates(hull, h, pp, pa)
		local list = {}
		for _, oh in ipairs(ents.FindByClass("spacegrid_hull")) do
			if oh ~= hull and oh.SGMins and not oh.SGWreck then list[#list + 1] = { kind = "sg", key = oh } end
		end
		local coreParts
		if StarCore and StarCore.Cores then
			for core in pairs(StarCore.Cores) do
				if IsValid(core) and not core.SGAuto and core.LocalMins and not core.DockedTo and not sgCore(core) then
					list[#list + 1] = { kind = "core", key = core }
					coreParts = coreParts or {}
					for _, e in ipairs(core.PhysParts or {}) do coreParts[e] = true end
				end
			end
		end
		-- vehicles in the hangar and before its mouth
		local lo, hi = Vector(math.huge, math.huge, math.huge), Vector(-math.huge, -math.huge, -math.huge)
		for _, q in ipairs(corners(Vector(math.min(-256 * h.s, (h.mouth + APPROACH) * h.s), -700, -560), Vector(math.max(-256 * h.s, (h.mouth + APPROACH) * h.s), 700, 700))) do
			local w = LocalToWorld(q, angle_zero, pp, pa)
			lo = Vector(math.min(lo.x, w.x), math.min(lo.y, w.y), math.min(lo.z, w.z))
			hi = Vector(math.max(hi.x, w.x), math.max(hi.y, w.y), math.max(hi.z, w.z))
		end
		for _, e in ipairs(ents.FindInBox(lo, hi)) do
			if e:IsVehicle() and not IsValid(e:GetParent()) and not e.SpaceGridSeat and not (coreParts and coreParts[e]) and not (e.SGRiderOf == hull and not (hull.SGRiders and hull.SGRiders[e] and hull.SGRiders[e].stow)) then
				list[#list + 1] = { kind = "gen", key = e }
			end
		end
		return list
	end

	-- where a ship is against this hangar: "in" (over the lane or the pad), "near" (before the open mouth) or nil;
	-- with its middle in pad space, its speed and turn against the carrier, and whether it fits
	function ENT:SGWhere(c, h, pp, pa, kp)
		local mn, mx = boxOf(c)
		if not (mn and mx) then return nil end
		local fp, fa = frameOf(c)
		local mid = LocalToWorld((mn + mx) * 0.5, angle_zero, fp, fa)
		local l = WorldToLocal(mid, angle_zero, pp, pa)
		local x = l.x * h.s
		local where
		if x > -250 and x < h.mouth - 20 and math.abs(l.y) < 244 and l.z > -60 and l.z < 184 then where = "in"
		elseif x >= h.mouth - 20 and x < h.mouth + APPROACH and math.abs(l.y) < 700 and l.z > -560 and l.z < 700 then where = "near" end
		if not where then return nil end
		-- (fits through the gate: 472 x 228)
		local sz = mx - mn
		local d = { sz.x, sz.y, sz.z }
		table.sort(d)
		if d[1] > 226 or d[2] > 470 then return nil end
		local p = bodyOf(c)
		local moving = IsValid(p) and p:IsMotionEnabled()
		local v = moving and p:GetVelocity() or Vector(0, 0, 0)
		local rel = v - carrierVel(kp, mid)
		local turn = 0
		if moving then
			local w = p:LocalToWorldVector(p:GetAngleVelocity())
			if IsValid(kp) then w = w - kp:LocalToWorldVector(kp:GetAngleVelocity()) end
			turn = w:Length()
		end
		-- (lands on this pad: under the beam, within the room whichever way it points)
		local hx, hy = sz.x * 0.5, sz.y * 0.5
		local fits = sz.z < BEAM + PAD_Z - 2 and math.sqrt(hx * hx + hy * hy) < 244
		return where, l, rel, turn, moving, fits
	end

	-- ---------------------------------------------------------------------------------------------------------------
	-- holding a ship: its frame C in pad space (Cp, Ca), its speed there (v); every body's place in C
	local function put(e, np, na)
		if e:GetPos():DistToSqr(np) > 512 * 512 then e:SetPos(np) e:SetAngles(na) else e:SetLocalPos(np) e:SetLocalAngles(na) end
		local p = e:GetPhysicsObject()
		if IsValid(p) then p:SetPos(np, not e.SpaceGridKeel) p:SetAngles(na) end
	end
	-- the places the carrier's own code keeps for it: a stowed ship's list, stowed riders
	local function stowOf(hull, c)
		if c.kind == "sg" then return hull.SGStowShips and hull.SGStowShips[c.key] end
	end
	-- (and the new place written there, so both put it on the same spot)
	local function keepIn(c, e, rr, t, np, na, cp, ca)
		local lp, la = WorldToLocal(np, na, cp, ca)
		if t then t[2], t[3] = lp, la end
		if not (rr and rr.stow) then return end
		rr.lp, rr.la, rr.wp, rr.wa, rr.hp, rr.ha = lp, la, np, na, cp, ca
	end
	function ENT:SGPlace(c, pp, pa, cp, ca)
		local hull = self:GetParent()
		local Pw, Aw = LocalToWorld(c.Cp, c.Ca, pp, pa)
		-- (what the carrier stowed meanwhile that is not in the list yet - a new keel after a rebuild: its place in C as
		-- it stands, against where C was last put)
		-- (a SpaceGrid ship's new keel - its legs came out and its body was made anew: held as the old one was)
		local k = c.kind == "sg" and c.key.SGKeel
		if IsValid(k) and not c.rel[k] and c.Pw then
			local rp, ra = WorldToLocal(k:GetPos(), k:GetAngles(), c.Pw, c.Aw)
			c.rel[k] = { rp, ra }
			local p = k:GetPhysicsObject()
			if IsValid(p) and p:IsMotionEnabled() then p:EnableMotion(false) c.froze[k] = true end
		end
		local stow, byEnt = stowOf(hull, c), nil
		if stow then
			byEnt = {}
			for _, t in ipairs(stow) do
				local o = t[1]
				if IsValid(o) then
					byEnt[o] = t
					if not c.rel[o] then
						local rp, ra = WorldToLocal(o:GetPos(), o:GetAngles(), c.Pw or Pw, c.Aw or Aw)
						c.rel[o] = { rp, ra }
					end
					-- (its motion is the tractor's now: the carrier must not let it fall when it parks)
					if t[5] then c.froze[o] = true t[5] = false end
				end
			end
		end
		local riders = hull.SGRiders
		for e, r in pairs(c.rel) do
			if IsValid(e) then
				local np, na = LocalToWorld(r[1], r[2], Pw, Aw)
				put(e, np, na)
				local rr = riders and riders[e]
				local t = byEnt and byEnt[e]
				if (rr and rr.stow) or t then keepIn(c, e, rr, t, np, na, cp, ca) end
			end
		end
		c.Pw, c.Aw = Pw, Aw
		c.at, c.atAng = cp, ca
	end

	local function sounds() return SpaceGrid.Sounds and SpaceGrid.Sounds.landguide end

	function ENT:SGState(st)
		local was = self:GetState()
		if was == st then return end
		-- sounds: the lamps start (a ship comes), the tractor's hum while it pulls
		local snd = sounds()
		if snd then
			-- (not again when a ship at the mouth's edge comes and goes in a few seconds)
			if was == IDLE and (st == COMING or st == PULLING) and CurTime() > (self.SGStartSndAt or 0) then
				self.SGStartSndAt = CurTime() + 6
				SpaceGrid.Play(self, snd.start, 70, 0.6)
			end
			SpaceGrid.Loop(self, "SGHumSnd", snd.hum_loop, st == PULLING, 70, 0.5)
		end
		self:SetState(st)
		self:SetSince(CurTime())
		if WireLib and self.Outputs then
			WireLib.TriggerOutput(self, "Busy", (st == COMING or st == PULLING) and 1 or 0)
			WireLib.TriggerOutput(self, "Landed", st == LANDED and 1 or 0)
		end
	end

	-- the tractor takes the ship
	function ENT:SGCatch(c, rel)
		local core = coreOf(c)
		if IsValid(core) and core.Helm then
			if core.Autopilot and StarCore.AutopilotSet then StarCore.AutopilotSet(core, nil) end
			if core.Helm.on then StarCore.HelmSetOn(core, false) end
		end
		c.bodies = {}
		for _, e in ipairs(bodyList(c)) do c.bodies[e] = true end
		local pp, pa, cp, ca = self:SGFrames()
		local fp, fa = frameOf(c)
		c.Cp, c.Ca = WorldToLocal(fp, fa, pp, pa)
		c.rel, c.froze = {}, {}
		for e in pairs(c.bodies) do
			local rp, ra = WorldToLocal(e:GetPos(), e:GetAngles(), fp, fa)
			c.rel[e] = { rp, ra }
			local p = e:GetPhysicsObject()
			if IsValid(p) and p:IsMotionEnabled() then
				c.froze[e] = true
				p:EnableMotion(false)
			end
		end
		boxOf(c)
		local v = WorldToLocal(rel, angle_zero, vector_origin, pa)
		if v:Length() > V0 then v = v * (V0 / v:Length()) end
		c.v = v
		c.phase = 1
		c.t0 = CurTime()
		c.core = core
		guided[c.key] = self
		freed[c.key] = nil
		self.SGCraft = c
		self.SGCatchN = (self.SGCatchN or 0) + 1   -- (tests read it)
		local snd = sounds()
		if snd then SpaceGrid.Play(fp, snd.take, 75, 0.7) end
		self:SGPlace(c, pp, pa, cp, ca)
	end

	-- the tractor lets go. how: "fly" (the pilot flies off: free, with the carrier's speed), else it stays as it is
	function ENT:SGLetGo(how)
		local c = self.SGCraft
		self.SGCraft = nil
		if not c then return end
		if guided[c.key] == self then guided[c.key] = nil end
		if not IsValid(c.key) then return end
		local hull = self:GetParent()
		if how == "fly" then
			local _, _, _, _, kp = self:SGFrames()
			local fp = frameOf(c)
			local vel = carrierVel(kp, fp)
			if IsValid(hull) and SpaceGrid.StowRelease then SpaceGrid.StowRelease(hull, c.key, vel) end
			for e in pairs(c.rel) do
				local p = IsValid(e) and e:GetPhysicsObject()
				if IsValid(p) then p:EnableMotion(true) p:SetVelocity(vel) p:Wake() end
			end
			local core = c.core
			if IsValid(core) and core.Helm and not core.Helm.on then
				StarCore.HelmSetOn(core, true)
				core.Helm.vel = Vector(vel)   -- (on with the carrier's speed, not standing in the world)
			end
			freed[c.key] = self
			self.SGFlyN = (self.SGFlyN or 0) + 1   -- (tests read it)
			local snd = sounds()
			if snd then SpaceGrid.Play(fp, snd.free, 70, 0.6) end
		end
		if IsValid(hull) then hull.SGRidersAt = 0 end   -- (the carrier looks at what it stows anew)
	end

	-- one step of the tractor
	local function tiltOf(a)
		local up = a:Up()
		local s = math.min(up:Cross(Vector(0, 0, 1)):Length(), 1)
		local t = math.deg(math.asin(s))
		if up.z < 0 then t = 180 - t end
		return t
	end
	function ENT:SGPull(c, dt)
		local pp, pa, cp, ca = self:SGFrames()
		local mn, mx = boxOf(c)
		local yawA = Angle(0, c.Ca.y, 0)
		local off = Vector((mn.x + mx.x) * 0.5, (mn.y + mx.y) * 0.5, 0)
		off:Rotate(yawA)
		local landZ = -PAD_Z + LIFT - mn.z
		local high = math.max(BEAM - mx.z, landZ + 6)
		local tp, under = nil, true
		if c.phase == 1 then
			if c.Cp.z + mx.z > BEAM + 1 then
				tp, under = Vector(c.Cp.x, c.Cp.y, high), false   -- (first down, under the emitter's beam)
			else
				-- (kept a little over the pad on the way, unless it is over its middle already)
				local over = math.abs(c.Cp.x + off.x) + math.abs(c.Cp.y + off.y) > 2 and 6 or 0
				tp = Vector(-off.x, -off.y, math.Clamp(c.Cp.z, landZ + over, high))
			end
		else
			tp = Vector(-off.x, -off.y, landZ)
		end
		local d = tp - c.Cp
		local dist = d:Length()
		local vmax = c.phase == 2 and VDOWN or VMAX
		local want = dist > 0.001 and d * (math.min(vmax, math.sqrt(2 * ACC * 0.8 * dist), dist * 3) / dist) or Vector(0, 0, 0)
		local dv = want - c.v
		local lim = ACC * dt
		local dl = dv:Length()
		if dl > lim then dv:Mul(lim / dl) end
		c.v:Add(dv)
		c.Cp = c.Cp + c.v * dt
		-- level: its up turns to the pad's up, its heading stays
		local tilt = tiltOf(c.Ca)
		if tilt < 0.05 then
			c.Ca = Angle(0, c.Ca.y, 0)
		else
			local up = c.Ca:Up()
			local ax = up:Cross(Vector(0, 0, 1))
			if ax:LengthSqr() < 1e-8 then ax = c.Ca:Right() end
			ax:Normalize()
			local step = math.min(tilt, LEVEL * dt)
			local a = Angle(c.Ca.p, c.Ca.y, c.Ca.r)
			a:RotateAroundAxis(ax, step)
			if tiltOf(a) > tilt then a = Angle(c.Ca.p, c.Ca.y, c.Ca.r) a:RotateAroundAxis(ax, -step) end
			c.Ca = a
		end
		local left = (tp - c.Cp):Length()
		if c.phase == 1 and under and left < 0.5 and tiltOf(c.Ca) < 0.1 then
			c.phase = 2
		elseif c.phase == 2 and left < 0.05 then
			c.Cp, c.v = tp, Vector(0, 0, 0)
			c.Ca = Angle(0, c.Ca.y, 0)
			c.phase = 3
			c.landZ = landZ
			self.SGLandN = (self.SGLandN or 0) + 1   -- (tests read it)
			local snd = sounds()
			if snd then SpaceGrid.Play(self, snd.touchdown, 70, 0.7) end
		end
		self:SGPlace(c, pp, pa, cp, ca)
	end

	-- landed: on its spot while the carrier flies (until the carrier's stowing holds it: then only its place there)
	function ENT:SGHold(c)
		local pp, pa, cp, ca = self:SGFrames()
		-- (its legs came out or went in: it stands on them anew)
		if c.kind == "sg" then
			local mn = boxOf(c)
			if mn and math.abs((-PAD_Z + LIFT - mn.z) - (c.landZ or 0)) > 0.5 then c.phase = 2 return end
		end
		if c.at ~= cp or c.atAng ~= ca or (c.placedAt or 0) < CurTime() - 1 then
			c.placedAt = CurTime()
			self:SGPlace(c, pp, pa, cp, ca)
		end
	end

	-- is the held ship still the tractor's? nil = yes, else how it goes: "fly", "taken" (gone, held, its helm on)
	local function stillHeld(c)
		if not IsValid(c.key) then return "taken" end
		if c.kind == "sg" then
			if c.key.SGWreck or c.key.SGHeldBy then return "taken" end
			c.core = IsValid(c.key.SGCore) and c.key.SGCore or c.core
		end
		local core = IsValid(c.core) and c.core or nil
		if core and core.Helm and core.Helm.on then return "taken" end   -- (someone sat down at its helm: his)
		for e in pairs(c.rel) do
			if IsValid(e) and e:IsPlayerHolding() then return "taken" end
		end
		if CurTime() - c.t0 > 0.3 and pilotFlies(c, core) then return "fly" end
		return nil
	end

	-- ---------------------------------------------------------------------------------------------------------------
	function ENT:Think()
		if self:GetLane() then return end
		local now = CurTime()
		local hull = self:GetParent()
		local h = IsValid(hull) and self:SGHangar()
		if not h or not self.SGOn or hull.SGWreck then
			if self.SGCraft then self:SGLetGo() end
			self:SGState(IDLE)
			self:SetOff(not self.SGOn)
			self:NextThink(now + 0.5)
			return true
		end
		self:SetOff(false)
		local c = self.SGCraft
		if c then
			local why = stillHeld(c)
			if why then
				self:SGLetGo(why)
				c = nil
			elseif c.phase == 3 then
				self:SGHold(c)
				self:SGState(LANDED)
			else
				self:SGPull(c, engine.TickInterval())
				self:SGState(c.phase == 3 and LANDED or PULLING)
			end
		end
		-- look for ships (a few times a second)
		if now >= (self.SGScanAt or 0) then
			self.SGScanAt = now + SCAN
			self:SGScan(hull, h)
		end
		self:NextThink(now)
		return true
	end

	-- one ship near the hangar: is it coming (the lamps), may it be caught, is it caught now
	function ENT:SGLook(c, h, pp, pa, kp, look)
		local key, now, came = c.key, look.now, look.came
		local other = guided[key]
		if (IsValid(other) and other ~= self) or (self.SGCraft and self.SGCraft.key == key) then return end
		local where, _, rel, turn, moving, fits = self:SGWhere(c, h, pp, pa, kp)
		if where == "near" and look.open then
			came[key] = now
			if rel:Length() < 2500 then look.coming = true end
		end
		if where ~= "in" then
			if freed[key] == self then freed[key] = nil end
			return
		end
		if look.all then came[key] = now end   -- (switched on by hand: what stands in here now is meant)
		if not ((came[key] or -99) > now - 60 or freed[key] == self) then return end
		look.coming = true
		came[key] = now
		-- (taken back by its pilot: not caught again while he sits at the helm in here)
		if freed[key] and hasDriver(c) then return end
		if self.SGCraft or not fits then return end
		local docked = (c.kind == "sg" and ((IsValid(key.SGKeel) and key.SGKeel.StarCoreDockOn) or key.StarCoreDockOn)) or (c.kind == "core" and key.DockedTo)
		local held = (c.kind == "sg" and key.SGHeldBy) or key:IsPlayerHolding()
		if docked or held then return end
		local slow = (not moving) or (rel:Length() < SLOW and turn < SLOW_TURN)
		if not slow or driverKeys(c) then return end
		look.slow[key] = (self.SGSlow or {})[key] or now
		if now - look.slow[key] >= (moving and 0.5 or 0.2) then self:SGCatch(c, rel) end
	end

	function ENT:SGScan(hull, h)
		local pp, pa, _, _, kp = self:SGFrames()
		-- (only what came in through the mouth, or was set down here before: a ship built or parked on the lane is no
		-- landing ship, and a chair standing in the hangar is no craft)
		local came = self.SGCame or setmetatable({}, { __mode = "k" })
		self.SGCame = came
		local look = { now = CurTime(), came = came, open = self:SGMouthOpen(h), coming = false, slow = {}, all = self.SGAll }
		self.SGAll = nil
		for _, c in ipairs(self:SGCandidates(hull, h, pp, pa)) do self:SGLook(c, h, pp, pa, kp, look) end
		self.SGSlow = look.slow
		if self.SGCraft then
			self:SGState(self.SGCraft.phase == 3 and LANDED or PULLING)
		else
			self:SGState(look.coming and COMING or IDLE)
		end
	end

	-- ---------------------------------------------------------------------------------------------------------------
	function ENT:SGSetOn(on)
		if self.SGOn == on then return end
		self.SGOn = on
		self:SetOff(not on)
		self.SGAll = on or nil
		if not on then
			-- (switched off: a ship in the tractor stays where it is, parked; a landed one stays on the pad)
			self:SGLetGo()
			self:SGState(IDLE)
		end
	end

	-- E on the pad: the guide on or off (who may build on the ship)
	function ENT:Use(ply)
		if not IsValid(ply) or not ply:IsPlayer() or self:GetLane() then return end
		if SpaceGrid.ToolHasUse(ply) then return end   -- a held Use is the tool's; a tap is a Use (sv_use.lua)
		local now = CurTime()
		if now < (self.SGUseNext or 0) then return end
		self.SGUseNext = now + 0.4
		local hull = self:GetParent()
		if IsValid(hull) and hull.CPPICanTool and hull:CPPICanTool(ply, "spacegrid_build") == false then return end
		self:SGSetOn(not self.SGOn)
		SpaceGrid.Say(ply, self.SGOn and "say.landguide_on" or "say.landguide_off")
	end

	function ENT:TriggerInput(name, value)
		if name == "On" then self:SGSetOn((tonumber(value) or 0) ~= 0) end
	end

	function ENT:OnRemove()
		SpaceGrid.Loop(self, "SGHumSnd")
		if not self:GetLane() then
			local c = self.SGCraft
			self.SGCraft = nil
			if c and guided[c.key] == self then guided[c.key] = nil end
			for e in pairs(self.SGLanes or {}) do if IsValid(e) and e:GetPad() == self then e:SetPad(NULL) end end
		end
		if WireLib and WireLib.Remove then WireLib.Remove(self) end
	end
	return
end

-- -------------------------------------------------------------------------------------------------------------------
-- the client: the lit lamps over the dark ones of the parts (props 0.3 bigger, at the part's origin with its angles),
-- the chase (one group lit, the one before it half), the tractor's cone
local MDL = "models/spacegrid/"
local LANE = { MDL .. "guide_lane_a.mdl", MDL .. "guide_lane_b.mdl", MDL .. "guide_lane_c.mdl", MDL .. "guide_lane_d.mdl" }
local GATEL = { MDL .. "guide_gate_a.mdl", MDL .. "guide_gate_b.mdl", MDL .. "guide_gate_c.mdl", MDL .. "guide_gate_d.mdl" }
local GATE0, PADL, TRACT = MDL .. "guide_gate.mdl", MDL .. "guide_pad_lit.mdl", MDL .. "guide_tractor_lit.mdl"
local CHASE = 7        -- steps a second (a, b, c, d: from the mouth towards the pad)
local TRAIL = 0.35     -- the group lit before it

function ENT:SGBounds()
	if self:GetLane() then
		self:SetRenderBounds(Vector(-132, -260, -6), Vector(132, 260, 245))
		return
	end
	local g = self:GetHasGate() and self:GetGatePos() or vector_origin
	self.SGBoundsAt = g
	self:SetRenderBounds(Vector(math.min(-262, g.x - 40), -270, -10), Vector(math.max(262, g.x + 40), 270, 262))
end

local function model(self, key, mdl)
	local list = self.SGM
	if not list then list = {} self.SGM = list end
	local m = list[key]
	if not IsValid(m) then
		m = ClientsideModel(mdl, RENDERGROUP_OPAQUE)
		if not IsValid(m) then return end
		m:SetNoDraw(true)
		list[key] = m
	end
	return m
end
local function drawAt(m, pos, ang, blend)
	if not m then return end
	m:SetRenderOrigin(pos)
	m:SetRenderAngles(ang)
	m:InvalidateBoneCache()
	m:SetupBones()
	if blend then render.SetBlend(blend) end
	m:DrawModel()
	if blend then render.SetBlend(1) end
end
-- the chase: which group is lit now and which half
local function chase(rev)
	local n = math.floor(CurTime() * CHASE)
	local g, b = n % 4 + 1, (n - 1) % 4 + 1
	if rev then g, b = 5 - g, 5 - b end
	return g, b
end
local function busy(st) return st == 1 or st == 2 end

function ENT:Draw()
	local pos, ang = self:GetPos(), self:GetAngles()
	if self.SGIsLane ~= self:GetLane() then self.SGIsLane = self:GetLane() self:SGBounds() end
	if self:GetLane() then
		local pad = self:GetPad()
		if not (IsValid(pad) and not pad:GetOff() and busy(pad:GetState())) then return end
		local at = pos + ang:Up() * LANE_Z
		local g, b = chase(self:GetRev())
		drawAt(model(self, "l" .. g, LANE[g]), at, ang)
		drawAt(model(self, "l" .. b, LANE[b]), at, ang, TRAIL)
		return
	end
	if self:GetHasGate() then
		if self.SGBoundsAt ~= self:GetGatePos() then self:SGBounds() end
		local gp, ga = LocalToWorld(self:GetGatePos(), self:GetGateAng(), pos, ang)
		drawAt(model(self, "g0", GATE0), gp, ga)
		if not self:GetOff() and busy(self:GetState()) then
			local g, b = chase(false)
			drawAt(model(self, "g" .. g, GATEL[g]), gp, ga)
			drawAt(model(self, "g" .. b, GATEL[b]), gp, ga, TRAIL)
		end
	end
	local st = self:GetState()
	if self:GetOff() or not busy(st) then return end
	local at = pos + ang:Up() * PAD_Z
	drawAt(model(self, "pad", PADL), at, ang)
	drawAt(model(self, "tr", TRACT), at, ang)
end

-- the tractor's cone: a soft light from the lens down to the pad (radius 29 -> 100), rings that sink down it
local CONE_MAT = CreateMaterial("sg_tractor_cone", "UnlitGeneric", {
	["$basetexture"] = "vgui/white", ["$vertexcolor"] = "1", ["$vertexalpha"] = "1", ["$additive"] = "1", ["$nocull"] = "1",
})
local coneMesh, ringMesh
local CR, CG, CB = 95, 195, 255
local function buildMeshes()
	local N = 40
	local tris = {}
	local function quad(r0, r1, z0, z1, i0, i1)
		for k = 0, N - 1 do
			local a0, a1 = k / N * math.pi * 2, (k + 1) / N * math.pi * 2
			local c0, s0, c1, s1 = math.cos(a0), math.sin(a0), math.cos(a1), math.sin(a1)
			local A = { Vector(c0 * r0, s0 * r0, z0), i0 }
			local B = { Vector(c1 * r0, s1 * r0, z0), i0 }
			local C = { Vector(c1 * r1, s1 * r1, z1), i1 }
			local D = { Vector(c0 * r1, s0 * r1, z1), i1 }
			tris[#tris + 1] = A tris[#tris + 1] = B tris[#tris + 1] = C
			tris[#tris + 1] = A tris[#tris + 1] = C tris[#tris + 1] = D
		end
	end
	-- an outer soft cone and a brighter core, fading towards the pad
	quad(29, 100, LENS_Z - 6, 0, 0.26, 0.06)
	quad(17, 58, LENS_Z - 6, 0, 0.22, 0.05)
	local function make(list)
		local m = Mesh()
		mesh.Begin(m, MATERIAL_TRIANGLES, #list / 3)
		for _, v in ipairs(list) do
			mesh.Position(v[1])
			mesh.Color(CR * v[2], CG * v[2], CB * v[2], 255)
			mesh.TexCoord(0, 0.5, 0.5)
			mesh.AdvanceVertex()
		end
		mesh.End()
		return m
	end
	coneMesh = make(tris)
	tris = {}
	-- a ring of radius 1 (scaled when drawn): bright at its line, soft inwards
	quad(0.86, 1, 0, 0, 0, 0.55)
	ringMesh = make(tris)
end

local M = Matrix()
local SCALE = Vector(1, 1, 1)
local TINT = Vector(1, 1, 1)
local function fade(f)
	TINT.x, TINT.y, TINT.z = f, f, f
	CONE_MAT:SetVector("$color", TINT)
end
function ENT:DrawTranslucent()
	if self:GetLane() then return end
	local want = (not self:GetOff() and self:GetState() == 2) and 1 or 0
	local a = math.Approach(self.SGConeA or 0, want, FrameTime() * 2.2)
	self.SGConeA = a
	if a <= 0.005 then return end
	if not coneMesh then buildMeshes() end
	local pos, ang = self:GetPos(), self:GetAngles()
	fade(a)
	render.SetMaterial(CONE_MAT)
	M:Identity()
	M:SetTranslation(pos)
	M:SetAngles(ang)
	cam.PushModelMatrix(M)
	coneMesh:Draw()
	cam.PopModelMatrix()
	local up = ang:Up()
	for k = 0, 2 do
		local t = (CurTime() * 0.5 + k / 3) % 1
		local r = Lerp(t, 29, 100)
		local f = math.sin(t * math.pi) * a
		fade(f)
		render.SetMaterial(CONE_MAT)
		M:Identity()
		M:SetTranslation(pos + up * Lerp(t, LENS_Z - 8, 2))
		M:SetAngles(ang)
		SCALE.x, SCALE.y = r, r
		M:Scale(SCALE)
		cam.PushModelMatrix(M)
		ringMesh:Draw()
		cam.PopModelMatrix()
	end
end

function ENT:OnRemove()
	for _, m in pairs(self.SGM or {}) do if IsValid(m) then m:Remove() end end
	self.SGM = nil   -- (made anew if it is drawn again: a full update calls this too)
end
