-- SpaceGrid: hulls on the server - making them, adding and taking off parts, splitting, merging, sending the part
-- list to the clients.
util.AddNetworkString("SpaceGrid.Hull")
util.AddNetworkString("SpaceGrid.Req")
util.AddNetworkString("SpaceGrid.Delta")

local CHUNK = 2000   -- parts per message (a part is ~10 bytes; a message holds 64 KB)
local DELTA_MAX = 64 -- up to this many changes go out as changes, more as the whole list

-- a new, empty hull (frozen). Add parts, then SpaceGrid.Commit(hull).
function SpaceGrid.CreateHull(pos, ang, ply)
	local e = ents.Create("spacegrid_hull")
	if not IsValid(e) then return nil end
	e:SetPos(pos)
	e:SetAngles(ang or angle_zero)
	e:Spawn()
	e:Activate()
	if IsValid(ply) then
		e.SGOwner = ply
		if e.CPPISetOwner then e:CPPISetOwner(ply) end
	end
	return e
end

-- the server's limits per player (settings page: spacegrid_max_ships / spacegrid_max_parts, 0 = none).
-- SpaceGrid.OverLimit(ply, ships, parts): would `ships` more ships and `parts` more parts go past a limit? Then it tells
-- the player and gives true. Counted: the ships the player owns and their parts.
local cvMaxShips, cvMaxParts = GetConVar("spacegrid_max_ships"), GetConVar("spacegrid_max_parts")
function SpaceGrid.Owned(ply)
	local ships, parts = 0, 0
	for _, h in ipairs(ents.FindByClass("spacegrid_hull")) do
		if h.SGOwner == ply then
			ships = ships + 1
			parts = parts + (h.SG and h.SG.count or 0)
		end
	end
	return ships, parts
end
-- (and the map's own limit: the game takes a little over 8000 things and makes no more after that - a ship would come out
-- without its seats and doors, or without the body it flies on. So nothing new is built when only a few places are left.)
local MAP_FULL = 7850
function SpaceGrid.OverLimit(ply, ships, parts)
	if ents.GetEdictCount() > MAP_FULL then
		if IsValid(ply) then SpaceGrid.Say(ply, "say.map_full") end
		return true
	end
	if not IsValid(ply) then return false end
	local ms, mp = cvMaxShips and cvMaxShips:GetInt() or 0, cvMaxParts and cvMaxParts:GetInt() or 0
	if ms <= 0 and mp <= 0 then return false end
	local hs, hp = SpaceGrid.Owned(ply)
	if ms > 0 and (ships or 0) > 0 and hs + ships > ms then SpaceGrid.Say(ply, "say.limit_ships", ms) return true end
	if mp > 0 and (parts or 0) > 0 and hp + parts > mp then SpaceGrid.Say(ply, "say.limit_parts", mp) return true end
	return false
end
-- a new ship from the spawn menu, the builder or a paste: the ship limit
hook.Add("PlayerSpawnSENT", "SpaceGrid.Limit", function(ply, class)
	if class == "spacegrid_hull" and SpaceGrid.OverLimit(ply, 1, 0) then return false end
end)

-- add a part at (lpos, lang) in hull space. The collision body is rebuilt by Commit.
function SpaceGrid.AddPart(hull, typ, lpos, lang, pid)
	local part, why = SpaceGrid.StateAdd(hull.SG, typ, lpos, lang, pid)
	if part then hull.SGDirty = true end
	return part, why
end

-- What is welded to a hull (a StarCore core, a Wire chip, a lamp) must stay on it, and a new collision body drops
-- the constraints of the old one. So the welds to other entities are taken off before the body is rebuilt and made
-- again after it (as StarCore does for its core when its model changes).
-- (pick: only the welds to the entities it says yes to - splitOff hands the cut-off half's own things on)
local function takeWelds(hull, pick)
	local list = {}
	for _, c in ipairs(constraint.FindConstraints(hull, "Weld") or {}) do
		local other, bone = c.Ent2, c.Bone2
		if other == hull then other, bone = c.Ent1, c.Bone1 end
		if IsValid(other) and other ~= hull and (not pick or pick(other)) then
			list[#list + 1] = { ent = other, bone = bone or 0, force = c.forcelimit or 0, nocollide = c.nocollide == true }
			-- The old weld is only gone at the end of this tick, and while both entities still list it the new weld
			-- is refused as a second one (seen: a ship's core came loose with the first part added). So it is struck
			-- from their lists here.
			local old = c.Constraint
			if IsValid(old) then
				for _, e in ipairs({ hull, other }) do
					local t = e.Constraints
					if t then
						for k, v in pairs(t) do
							if v == old then t[k] = nil end
						end
					end
				end
				old:Remove()
			end
		end
	end
	return list
end
local function giveWelds(hull, list)
	for _, w in ipairs(list) do
		if IsValid(w.ent) then constraint.Weld(w.ent, hull, w.bone, 0, w.force, w.nocollide, false) end
	end
end

-- A wall that comes where a player stands (a joint shut, an end made by taking a part away) held him in it (standing
-- in the hangar joint of two halls, the second hall taken away - stuck in the first one's new hangar wall).
-- So after a new body, a player standing in one of the ship's end walls is moved to the nearest free spot
-- beside it. Only players at the walls are looked at; noclip and seated players are left alone. (an end cap built
-- where a player and a citizen stood - both stayed inside its wall, the player could not move. So the parts
-- just built are looked at too (`added`, from the list of changes), and NPCs as well. A loose crate there was held
-- in the wall for 1.5 s, then thrown out of the ship: loose props too - only those neither welded, frozen nor
-- parented; a prop put into a wall on purpose is fixed in place and stays. One the ship holds still in flight because it
-- lies at rest (sv_keel.lua) is loose too: in the wall 203 ticks, single player.) (a citizen who stood where the
-- new body came was moved out of it - and 0.3 s later fell through the deck and out of the ship. The game's own unstick
-- helper for NPCs (physics_npc_solver), made because the body came around him, switches off his collisions with the
-- ship and keeps them off while his box touches it: as he falls, all the way through the floor. Moved clear, his
-- helper is taken away, which switches them on again - looked for over a second, the game makes it a step later.)
--
local function dropSolvers(hull, npcs)
	local name = "SpaceGrid.Solvers" .. hull:EntIndex()
	timer.Create(name, 0.05, 20, function()
		if not IsValid(hull) then timer.Remove(name) return end
		for _, s in ipairs(ents.FindByClass("physics_npc_solver")) do
			if npcs[s:GetInternalVariable("m_hNPC")] and s:GetInternalVariable("m_hEntity") == hull then s:Remove() end
		end
	end)
end

-- A hull's new body is made where things already are (a cut: inside the old ship's keel, which still has the whole ship's
-- shape; a seat or a jeep standing on the seam), and when the game froze it, it shoved every moving body it was made in
-- out of it in the same moment: the front half of a ship cut in flight shot away at 3333 with a spin of 70 deg/s, a
-- chair on the seam at 3300. So each moving body in the new body's box keeps the motion it had; who stands in a new wall
-- is moved out of it the normal way (freePlayers, below). Returns a function that gives them their
-- motion back.
function SpaceGrid.KeepMotion(hull, mn, mx, pad)
	local lo, hi = Vector(math.huge, math.huge, math.huge), Vector(-math.huge, -math.huge, -math.huge)
	for n = 0, 7 do
		local c = hull:LocalToWorld(Vector(bit.band(n, 1) > 0 and mx.x or mn.x, bit.band(n, 2) > 0 and mx.y or mn.y, bit.band(n, 4) > 0 and mx.z or mn.z))
		lo = Vector(math.min(lo.x, c.x), math.min(lo.y, c.y), math.min(lo.z, c.z))
		hi = Vector(math.max(hi.x, c.x), math.max(hi.y, c.y), math.max(hi.z, c.z))
	end
	pad = Vector(pad or 16, pad or 16, pad or 16)
	local kept = {}
	for _, e in ipairs(ents.FindInBox(lo - pad, hi + pad)) do
		if e ~= hull and not e:IsPlayer() and not e:IsNPC() then
			for i = 0, e:GetPhysicsObjectCount() - 1 do
				local p = e:GetPhysicsObjectNum(i)
				if IsValid(p) and p:IsMotionEnabled() then kept[#kept + 1] = { p, p:GetVelocity(), p:GetAngleVelocity() } end
			end
		end
	end
	return function()
		for _, k in ipairs(kept) do
			local p = k[1]
			if IsValid(p) and p:IsMotionEnabled() then
				p:SetVelocity(k[2])
				p:AddAngleVelocity(k[3] - p:GetAngleVelocity())
			end
		end
	end
end

local function freePlayers(hull, added)
	if not IsValid(hull) or not hull.SG then return end
	local ends = SpaceGrid.StateEnds(hull.SG)   -- (fresh: the list of the last change is older than this body)
	local near = {}
	for _, e in pairs(ends) do near[#near + 1] = e end
	for _, e in ipairs(added or {}) do near[#near + 1] = e end
	if not near[1] then return end
	local onlyHull = function(e) return e == hull end
	local who = player.GetAll()
	local loose, npcs = {}, nil
	for _, e in ents.Iterator() do
		if e:IsNPC() then who[#who + 1] = e
		-- (and a car or chair from the spawn menu, standing free - whoever sits in it goes along; the ship's own seats are
		-- parented to it: a jeep parked in an opened end stayed inside the new end cap)
		elseif (string.StartWith(e:GetClass(), "prop_physics") or e:IsVehicle() and not e.SpaceGridSeat) and not IsValid(e:GetParent()) and not constraint.HasConstraints(e) then
			local ph = e:GetPhysicsObject()
			-- (a car on a moving ship's deck is held frozen on its spot, sv_keel.lua)
			if IsValid(ph) and (ph:IsMotionEnabled() or SpaceGrid.Resting and SpaceGrid.Resting[e] or e.SGCarAt and e.SGCarAt.held) then who[#who + 1] = e loose[e] = true end
		end
	end
	for _, p in ipairs(who) do
		-- (no distance check first: a hull's own bounds are its small first body, not the ship)
		if IsValid(p) and (loose[p] or p:IsNPC() and p:Health() > 0 or p:IsPlayer() and p:Alive() and not p:InVehicle() and p:GetMoveType() == MOVETYPE_WALK) then
			local mn, mx = p:OBBMins(), p:OBBMaxs()
			local lp = hull:WorldToLocal(p:WorldSpaceCenter())
			local atWall = false
			for _, e in ipairs(near) do
				local def = SpaceGrid.Parts[e.t]
				if def then
					local a, b = SpaceGrid.PartBounds(def, e.pos, e.ang)
					if lp.x > a.x - 40 and lp.x < b.x + 40 and lp.y > a.y - 40 and lp.y < b.y + 40 and lp.z > a.z - 48 and lp.z < b.z + 48 then atWall = true break end
				end
			end
			-- (2 units up: standing on the floor is no wall)
			-- (a new spot for a car is judged by its whole box, wheels and all: the game's trace of a car found a spot "free" with
			-- the jeep half in the cap, and the physics threw it at 1861. Whether it is in a wall now stays the game's trace - its
			-- whole box meets the deck wherever it stands)
			local amin, amax
			if p:IsVehicle() then local a, z = p:WorldSpaceAABB() amin, amax = a - p:GetPos(), z - p:GetPos() end
			local function solid(pos, filter, spot)
				local q = pos + Vector(0, 0, 2)
				if amin and spot then return util.TraceHull({ start = q, endpos = q, mins = amin, maxs = amax, filter = filter, mask = MASK_SOLID }).StartSolid end
				if loose[p] then return util.TraceEntity({ start = q, endpos = q, filter = filter, mask = MASK_SOLID }, p).StartSolid end
				return util.TraceHull({ start = q, endpos = q, mins = mn, maxs = mx, filter = filter, mask = MASK_PLAYERSOLID }).StartSolid
			end
			if atWall and solid(p:GetPos(), onlyHull) then
				-- (never down: under the floor a jeep was "free" and fell out of the ship, on a roof the crew went under the roof
				-- into the hall. A loose thing may be lifted up to 48 at a spot, it falls back on the deck: a car's box reaches down
				-- past its wheels and met the floor everywhere.)
				local dirs = { hull:GetForward(), -hull:GetForward(), hull:GetRight(), -hull:GetRight(), hull:GetUp() }
				local lifts = loose[p] and { 0, 12, 24, 48 } or { 0, 12 }
				local moved = false
				for d = 16, 192, 16 do
					for _, dir in ipairs(dirs) do
						-- (feet in the new floor - a ship pasted onto people on the ground: every spot to the side is in the
						-- floor too, so each is tried a step higher as well)
						local q
						for _, l in ipairs(lifts) do
							local c = p:GetPos() + dir * d + hull:GetUp() * l
							if not solid(c, p, true) then q = c break end
						end
						if q then
							if loose[p] and SpaceGrid.Resting and SpaceGrid.Resting[p] and SpaceGrid.Unrest then SpaceGrid.Unrest(p) end
							-- (a car: with its wheels, sv_keel.lua; its spot on the deck is taken anew where it stands now)
							if p:IsVehicle() and p:GetClass() ~= "prop_vehicle_prisoner_pod" and SpaceGrid.CarMoveTo then SpaceGrid.CarMoveTo(p, q + Vector(0, 0, 2), hull) else p:SetPos(q + Vector(0, 0, 2)) p.SGCarAt = nil end
							-- (the carry's memory of where it was last: moved out through the new wall, a carried chair was put back into
							-- it each step as "gone out through the hull" - 194 ticks)
							p.SGCarryAt, p.SGCarryGood, p.SGFlyGood = nil, nil, nil
							if loose[p] then p:GetPhysicsObject():Wake() end
							if p:IsNPC() then npcs = npcs or {} npcs[p] = true end
							moved = true
							break
						end
					end
					if moved then break end
				end
			end
		end
	end
	if npcs then dropSolvers(hull, npcs) end
end

-- A new collision body for a ship, whatever changed it (parts built, an opening cut into a wall: sv_breach.lua).
-- Something welded to the ship (its StarCore core, a Wire chip): the weld must be gone for real before the old
-- body is. A removed weld only goes at the end of the tick; rebuilt at once, the body left the old weld pointing
-- at a destroyed physics object - the game crashed in vphysics (access violation, the crash dumps say so). So
-- then the body is rebuilt a tick later, and the welds are made again on the new one. (added: the parts just
-- built, freePlayers)
function SpaceGrid.RebuildBody(hull, added)
	local welds = takeWelds(hull)
	if #welds == 0 and not hull.SGRebuildQueued then
		local ok = hull:SGRebuild()
		if added then freePlayers(hull, added) end
		return ok
	end
	hull.SGPendingWelds = hull.SGPendingWelds or {}
	for _, w in ipairs(welds) do table.insert(hull.SGPendingWelds, w) end
	if added then
		hull.SGPendingAdded = hull.SGPendingAdded or {}
		table.Add(hull.SGPendingAdded, added)
	end
	if not hull.SGRebuildQueued then
		hull.SGRebuildQueued = true
		timer.Simple(0, function()
			if not IsValid(hull) then return end
			local pending, parts = hull.SGPendingWelds or {}, hull.SGPendingAdded
			hull.SGRebuildQueued, hull.SGPendingWelds, hull.SGPendingAdded = nil, nil, nil
			hull:SGRebuild()
			giveWelds(hull, pending)
			if parts then freePlayers(hull, parts) end
		end)
	end
	return true
end

-- rebuild the collision body and tell the clients (call once after a batch of changes)
-- (keepCore: the change is no building - the landing legs folding or unfolding, sv_gear.lua: the ship's StarCore core
-- stays even with nobody at the helm: a pilot got up in fast flight, the parked ship slowed down, the legs came out
-- and took the core with its tractor beam, shields, weapons and crew)
function SpaceGrid.Commit(hull, keepCore)
	if not IsValid(hull) then return false end
	if hull.SG.count == 0 then hull:Remove() return false end
	local t0 = SysTime()
	-- an end opened by hand stays open only while it is an open end (joined since: forgotten); a wall in a joint
	-- ("<key>=<plug>", sh_core.lua) only while the joint is there
	local open = hull.SG.open
	if open and next(open) then
		local free, joint = {}, {}
		for _, p in pairs(hull.SG.parts) do
			for i, f in ipairs(p.ports) do
				if p.links[i] then joint[SpaceGrid.PortKey(f.pos)] = true else free[SpaceGrid.PortKey(f.pos)] = true end
			end
		end
		for k in pairs(open) do
			local jk = string.match(k, "^(.-)=")
			if jk then
				if not joint[jk] then open[k] = nil end
			elseif not free[k] then
				open[k] = nil
			end
		end
	end
	if not keepCore and SpaceGrid.DropIdleCore then SpaceGrid.DropIdleCore(hull) end   -- (building: the automatic StarCore core goes, sv_flight.lua)
	local added = {}   -- (the parts built in this change: who stands where they come is moved out, freePlayers)
	for _, e in ipairs(hull.SG.log or {}) do if istable(e) and e.t then added[#added + 1] = e end end
	-- (a ship's first build - pasted with the duplicator, loaded from a save - has no list of changes yet: all its parts are
	-- new: a ship pasted onto a citizen, a crate and a player left all three in its walls.)
	if not hull.SG.log then for _, p in pairs(hull.SG.parts) do added[#added + 1] = p end end
	local ok = SpaceGrid.RebuildBody(hull, added)
	hull.SGBuildMs = (SysTime() - t0) * 1000
	hull.SGDirty = false
	hull:SetSGRev(hull:GetSGRev() + 1)
	-- a few changes since the last list: send only those (a click = one part); else the whole list
	local log = hull.SG.log
	hull.SG.log = {}
	-- (an end opened or shut changes no part: an empty list of changes carries the opened ends -, R on an end cap sent
	-- the whole ship to every player each time, and fast R presses made the game lag)
	if log and hull.SGSent == hull.SG and #log <= DELTA_MAX then
		SpaceGrid.SendDelta(hull, log)
	else
		SpaceGrid.SendHull(hull)
	end
	hull.SGSent = hull.SG
	if SpaceGrid.SyncDoors then SpaceGrid.SyncDoors(hull) end   -- doorways get their doors (sv_doors.lua)
	if SpaceGrid.PowerRecount then SpaceGrid.PowerRecount(hull) end   -- its energy parts (sv_power.lua)
	if SpaceGrid.SyncDevices then SpaceGrid.SyncDevices(hull) end -- furnished pieces get their devices (sv_devices.lua)
	if SpaceGrid.SyncCore then SpaceGrid.SyncCore(hull) end     -- a ship with a pilot seat flies with StarCore (sv_flight.lua)
	hull.SGAirCache = nil                                       -- its rooms are other rooms now (sv_air.lua)
	if SpaceGrid.Breach then SpaceGrid.Breach.Check(hull) end   -- holes of parts that are gone go too (sv_breach.lua)
	return ok
end

-- the ends opened by hand (sh_core.lua, StateEnds): the clients build the same walls
local function writeOpen(hull)
	local keys = table.GetKeys(hull.SG.open or {})
	net.WriteUInt(#keys, 12)
	for _, k in ipairs(keys) do net.WriteString(k) end
end

local function writePart(p, pal)
	net.WriteUInt(SpaceGrid.PartNum[p.t], 12)
	net.WriteUInt(p.id, 16)
	net.WriteInt(p.pos.x, 16); net.WriteInt(p.pos.y, 16); net.WriteInt(p.pos.z, 16)
	net.WriteUInt(math.Round(p.ang.p / 90) % 4, 2); net.WriteUInt(math.Round(p.ang.y / 90) % 4, 2); net.WriteUInt(math.Round(p.ang.r / 90) % 4, 2)
	SpaceGrid.WritePaint(p.paint, pal)   -- (sh_paint.lua: one bit when unpainted; a texture = its number in the palette)
end

-- the changes of one Commit, in order: a part table = added, a number = that part id taken off. A client applies
-- them only if it has the list of the revision before; otherwise it asks for the whole list (ENT:Think).
function SpaceGrid.SendDelta(hull, log)
	net.Start("SpaceGrid.Delta")
	net.WriteUInt(hull:EntIndex(), 16)
	net.WriteUInt(hull:GetSGRev(), 32)
	net.WriteUInt(#log, 8)
	local added = {}
	for _, e in ipairs(log) do if not isnumber(e) then added[#added + 1] = e end end
	local pal = SpaceGrid.PaintWritePalette(added)   -- (the textures of these parts, each name once)
	for _, e in ipairs(log) do
		if isnumber(e) then
			net.WriteBool(false)
			net.WriteUInt(e, 16)
		else
			net.WriteBool(true)
			writePart(e, pal)
		end
	end
	writeOpen(hull)
	net.Broadcast()
end

-- the part list to one player or to everybody
function SpaceGrid.SendHull(hull, ply)
	local list = {}
	for _, p in pairs(hull.SG.parts) do list[#list + 1] = p end
	local total, rev = #list, hull:GetSGRev()
	local at = 1
	repeat
		local n = math.min(CHUNK, total - at + 1)
		net.Start("SpaceGrid.Hull")
		net.WriteUInt(hull:EntIndex(), 16)
		net.WriteUInt(rev, 32)
		net.WriteUInt(total, 16)
		net.WriteUInt(at, 16)
		net.WriteUInt(n, 16)
		local pal = SpaceGrid.PaintWritePalette(list, at, at + n - 1)
		for i = at, at + n - 1 do
			writePart(list[i], pal)
		end
		writeOpen(hull)
		if ply then net.Send(ply) else net.Broadcast() end
		at = at + n
	until at > total
end

net.Receive("SpaceGrid.Req", function(_, ply)
	local hull = net.ReadEntity()
	if not IsValid(hull) or hull:GetClass() ~= "spacegrid_hull" or not hull.SG then return end
	ply.SGAsked = ply.SGAsked or {}
	local now = CurTime()
	if (ply.SGAsked[hull] or 0) > now then return end
	ply.SGAsked[hull] = now + 0.2
	SpaceGrid.SendHull(hull, ply)
	if SpaceGrid.Breach and SpaceGrid.Breach.SendTo then SpaceGrid.Breach.SendTo(hull, ply) end   -- (and its holes)
end)

-- a hull above SpaceGrid.MaxPieces stays frozen: no unfreezing, no physgun (which unfreezes what it picks up)
local told = setmetatable({}, { __mode = "k" })
local function refuseTooBig(ply, ent)
	if not SpaceGrid.TooBig(ent) then return end
	if IsValid(ply) and (told[ply] or 0) < CurTime() then
		told[ply] = CurTime() + 4
		SpaceGrid.Say(ply, "say.too_complex", ent.SGPieces, SpaceGrid.MaxPieces)
	end
	return false
end
hook.Add("CanPlayerUnfreeze", "SpaceGrid.TooBig", refuseTooBig)
hook.Add("PhysgunPickup", "SpaceGrid.TooBig", refuseTooBig)

-- a hull space transform -> the world
local function toWorld(hull, lpos, lang) return LocalToWorld(lpos, lang, hull:GetPos(), hull:GetAngles()) end

-- The ends opened by hand and the walls in joints (st.open, keyed by the opening's place) of some parts, carried to
-- another hull's space: move(pos) gives an opening's place there. (a ship joined onto another one, or a piece that
-- fell off, lost its opened ends and the plugs in its joints - their keys were left behind.)
local function carryOpen(st, parts, move, into)
	local open = st.open
	if not open or not next(open) then return end
	local seals = SpaceGrid.JointSeals(st)
	for _, p in ipairs(parts) do
		for _, f in ipairs(p.ports) do
			local k = SpaceGrid.PortKey(f.pos)
			if open[k] or seals[k] then
				local nk = SpaceGrid.PortKey(SpaceGrid.SnapPos(move(f.pos)))
				if open[k] then into[nk] = true end
				if seals[k] then into[nk .. "=" .. seals[k]] = true end
			end
		end
	end
end

-- A person let go by the ship in flight keeps its speed there, as anything let go does (carried along, they have no speed of
-- their own - the floor taken off, a citizen fell straight down and the rear hall flying on ran him down, -287 health; on
-- a server a player stood in a piece that flew off and was left in the air behind it). `to`: the piece without a
-- core he stands in - it carries him (StarCore's walk code, by the body it is told), no speed of his own
local function handOff(e, vel, core, to)
	if not IsValid(e) then return end
	if e:IsPlayer() then
		-- (StarCore's walk code: the core's box is the ship as it was until it looks again - for a second only the hull's own
		-- box counts for him, sh_walk.lua; it looks at once. A player's SetVelocity adds to his speed)
		if IsValid(core) then e:SetNW2Entity("StarCoreLetGo", core) e:SetNW2Float("StarCoreLetGoT", CurTime() + 1) end
		e:SetNW2Entity("StarCoreLetGoTo", IsValid(to) and to or NULL)
		e.StarCoreWalkLast, e.StarCoreWalkCheck, e.StarCoreEnd = nil, 0, nil
		-- (given the speed in the piece, held still a moment as it comes off: he slid along its floor, the floor took his speed,
		-- and the piece flew off under him - left in the air)
		if not IsValid(to) then e:SetVelocity(vel - e:GetVelocity()) end
	else
		e:SetGroundEntity(NULL)
		e:SetVelocity(vel)
	end
end

-- A new hull from some parts of another (they keep their place in the world). Used when a hull falls apart.
local function splitOff(hull, pids)
	local first = hull.SG.parts[pids[1]]
	local wpos, wang = toWorld(hull, first.pos, first.ang)
	local n = SpaceGrid.CreateHull(wpos, wang, hull.SGOwner)
	if not IsValid(n) then return nil end
	n.SGCutOf = { hull = hull, pos = Vector(first.pos), ang = Angle(first.ang) }   -- (where it sat: SpaceGrid.UndoCut)
	local list, newId = {}, {}
	for _, pid in ipairs(pids) do
		local p = hull.SG.parts[pid]
		list[#list + 1] = p
		local lp, la = WorldToLocal(p.pos, p.ang, first.pos, first.ang)
		local np = SpaceGrid.StateAdd(n.SG, p.t, SpaceGrid.SnapPos(lp), SpaceGrid.Snap90(la), nil, p.paint)
		if istable(np) then newId[pid] = np.id end
	end
	n.SG.open = n.SG.open or {}
	carryOpen(hull.SG, list, function(v) return (WorldToLocal(v, angle_zero, first.pos, first.ang)) end, n.SG.open)
	-- what is welded on inside or on the cut-off parts (a crate, a lamp, a Wire chip) is welded to the new ship
	-- (round 5: it stayed welded to the old one and hung in the air when the cut-off ship flew away)
	local mine = takeWelds(hull, function(e)
		local lp = hull:WorldToLocal(e:WorldSpaceCenter())
		for _, p in ipairs(list) do
			local mn, mx = SpaceGrid.PartBounds(SpaceGrid.Parts[p.t], p.pos, p.ang)
			if mn and lp.x > mn.x - 48 and lp.x < mx.x + 48 and lp.y > mn.y - 48 and lp.y < mx.y + 48 and lp.z > mn.z - 48 and lp.z < mx.z + 48 then return true end
		end
		return false
	end)
	-- a ship docked in this one that sits in the cut-off parts comes off the dock: the dock holds it to the core, and the core
	-- stays with the other piece - held to it, it was dragged through the walls of the piece it sits in (a carrier cut in two in
	-- flight: a corner 28 deep, shoved back and forth). The piece has no core to dock to.
	local letGo = {}
	local core = SpaceGrid.CoreOf and SpaceGrid.CoreOf(hull)
	if IsValid(core) and StarCore and StarCore.DockedShips and StarCore.Undock and StarCore.ShipCenter then
		for _, dc in ipairs(StarCore.DockedShips(core)) do
			local lp = hull:WorldToLocal(StarCore.ShipCenter(dc))
			for _, p in ipairs(list) do
				local mn, mx = SpaceGrid.PartBounds(SpaceGrid.Parts[p.t], p.pos, p.ang)
				if mn and lp:WithinAABox(mn, mx) then letGo[#letGo + 1] = dc break end
			end
		end
	end
	-- a ship parked in or on the cut-off parts (in a hall, on the roof) is let go by this hull: the new piece takes it up
	local unstow = {}
	for oh in pairs(hull.SGStowShips or {}) do
		local lp = IsValid(oh) and hull:WorldToLocal(oh:WorldSpaceCenter())
		for _, p in ipairs(lp and list or {}) do
			local mn, mx = SpaceGrid.PartBounds(SpaceGrid.Parts[p.t], p.pos, p.ang)
			if mn and lp.x > mn.x and lp.x < mx.x and lp.y > mn.y and lp.y < mx.y and lp.z > mn.z and lp.z < mx.z + 400 then unstow[#unstow + 1] = oh break end
		end
	end
	for _, pid in ipairs(pids) do SpaceGrid.StateRemove(hull.SG, pid) end
	-- it moves on like the hull it came from
	local op = SpaceGrid.Body(hull)   -- (the keel moves the ship: sv_keel.lua)
	local frozen = not IsValid(op) or not op:IsMotionEnabled()
	local vel = IsValid(op) and op:GetVelocity() or nil
	-- (the old ship's keel is held still while a cut is made, sv_keel.lua KeelApart: how it moved before that)
	local ok = hull.SGKeel
	if IsValid(ok) and (ok.SGHolds or 0) > 0 and ok.SGWant ~= nil then
		frozen = ok.SGWant == false
		vel = ok.SGWant and ok.SGWant.vel or nil
	end
	-- (nobody at the helm: the ship parks as it is built on, sv_flight.lua - the piece parks with it)
	if SpaceGrid.WillPark and SpaceGrid.WillPark(hull) then frozen, vel = true, nil end
	for _, oh in ipairs(unstow) do if SpaceGrid.StowRelease then SpaceGrid.StowRelease(hull, oh, vel) end end
	SpaceGrid.Commit(n)
	-- the holes in the cut-off parts go with them (sv_breach.lua; the old ship drops them at its Commit)
	if SpaceGrid.Breach and SpaceGrid.Breach.Carry then SpaceGrid.Breach.Carry(hull, n, newId, first.pos, first.ang) end
	-- (welded a moment later, held still until then: welded in the tick the new body was made, the crate was crushed
	-- by its own ship as soon as it flew -; a weld to a hull that stood a while held)
	if #mine > 0 then
		local held = {}
		for _, w in ipairs(mine) do
			local ph = IsValid(w.ent) and w.ent:GetPhysicsObject()
			if IsValid(ph) and ph:IsMotionEnabled() then ph:EnableMotion(false); held[#held + 1] = w.ent end
		end
		timer.Simple(0.2, function()
			if IsValid(n) then giveWelds(n, mine) end
			timer.Simple(0.2, function()
				for _, e in ipairs(held) do
					local ph = IsValid(e) and e:GetPhysicsObject()
					if IsValid(ph) then ph:EnableMotion(true); ph:Wake() end
				end
			end)
		end)
	end
	frozen = frozen or SpaceGrid.TooBig(n)
	SpaceGrid.KeelWant(n, not frozen, vel)
	-- who stands in a piece that flies on goes with it: no core carries him there (StarCore's walk code carries in a ship with
	-- one, or by the body it is told), and the old ship's walk code, its core's box not yet looked at again, let go of him
	-- standing still in the air
	if not frozen and vel and vel:LengthSqr() > 50 * 50 and n.SGMins then
		local mn, mx = n.SGMins, n.SGMaxs
		for _, ply in ipairs(player.GetAll()) do
			if ply:Alive() and not ply:InVehicle() and ply:GetMoveType() == MOVETYPE_WALK and not IsValid(ply:GetParent()) then
				local lp = n:WorldToLocal(ply:GetPos())
				if lp.x > mn.x - 16 and lp.x < mx.x + 16 and lp.y > mn.y - 16 and lp.y < mx.y + 16 and lp.z > mn.z - 16 and lp.z < mx.z + 96 then handOff(ply, vel, core, n) end
			end
		end
	end
	-- the two halves lie in each other's keels for a moment: they do not touch until apart (sv_keel.lua)
	SpaceGrid.KeelApart(hull, n)
	-- (engine off: parked where it sits, it rides along in the piece as any ship parked in a hall - StarCore's undock starts it
	-- hovering, and hovering still in the air it was run into by the piece's walls flying on and falling)
	for _, dc in ipairs(letGo) do
		if IsValid(dc) and dc.DockedTo then
			StarCore.Undock(dc)
			if StarCore.HelmSetOn then StarCore.HelmSetOn(dc, false) end
		end
	end
	return n
end

-- Who stands in a part that is taken off in flight (handOff, above)
local function standingIn(hull, pid)
	local p = hull.SG.parts[pid]
	local def = p and SpaceGrid.Parts[p.t]
	if not def then return {} end
	local a, b = SpaceGrid.PartBounds(def, p.pos, p.ang)
	local op = SpaceGrid.Body(hull)
	if not (a and b) or not IsValid(op) or not op:IsMotionEnabled() then return {} end
	-- (the keel held still while a cut is made, sv_keel.lua KeelApart: how it moved before that)
	local held = IsValid(hull.SGKeel) and (hull.SGKeel.SGHolds or 0) > 0 and hull.SGKeel.SGWant
	local out = {}
	local mid = hull:LocalToWorld((a + b) / 2)
	for _, e in ipairs(ents.FindInSphere(mid, (b - a):Length() / 2 + 120)) do
		local person = e:IsPlayer() and e:Alive() and not e:InVehicle() and e:GetMoveType() == MOVETYPE_WALK or (e:IsNPC() or e.IsNextBot and e:IsNextBot()) and e:Health() > 0
		if person and not IsValid(e:GetParent()) then
			local lp = hull:WorldToLocal(e:GetPos())
			if lp.x > a.x - 16 and lp.x < b.x + 16 and lp.y > a.y - 16 and lp.y < b.y + 16 and lp.z > a.z - 16 and lp.z < b.z + 96 then
				local v = held and (held.vel or vector_origin) or op:GetVelocityAtPoint(e:GetPos())
				if v:LengthSqr() > 50 * 50 then out[#out + 1] = { e = e, vel = v, core = SpaceGrid.CoreOf and SpaceGrid.CoreOf(hull) } end
			end
		end
	end
	return out
end
local function letFall(list)
	for _, r in ipairs(list) do handOff(r.e, r.vel, r.core) end
end

-- take a part off. What no longer hangs together becomes hulls of its own. Returns the new hulls.
function SpaceGrid.RemovePart(hull, pid)
	-- (looking for them never stops the part from coming off)
	local riders = {}
	if hull.SG.parts[pid] and not (SpaceGrid.WillPark and SpaceGrid.WillPark(hull)) then
		local ok, r = pcall(standingIn, hull, pid)
		if ok then riders = r else ErrorNoHalt("SpaceGrid: " .. tostring(r) .. "\n") end
	end
	if not SpaceGrid.StateRemove(hull.SG, pid) then return nil end
	local made = {}
	if hull.SG.count == 0 then letFall(riders) hull:Remove() return made end
	local islands = SpaceGrid.StateIslands(hull.SG)
	for i = 2, #islands do
		local n = splitOff(hull, islands[i])
		if n then made[#made + 1] = n end
	end
	SpaceGrid.Commit(hull)
	letFall(riders)
	return made
end

-- take several parts off at once (the undo of a ready-made room): one change, one new body
function SpaceGrid.RemoveParts(hull, ids)
	local riders = {}
	for _, pid in ipairs(ids) do
		if hull.SG.parts[pid] and not (SpaceGrid.WillPark and SpaceGrid.WillPark(hull)) then
			local ok, r = pcall(standingIn, hull, pid)
			if ok then for _, e in ipairs(r) do if not table.HasValue(riders, e) then riders[#riders + 1] = e end end end
		end
	end
	local any = false
	for _, pid in ipairs(ids) do any = SpaceGrid.StateRemove(hull.SG, pid) or any end
	if not any then return nil end
	if hull.SG.count == 0 then letFall(riders) hull:Remove() return {} end
	local made = {}
	local islands = SpaceGrid.StateIslands(hull.SG)
	for i = 2, #islands do
		local n = splitOff(hull, islands[i])
		if n then made[#made + 1] = n end
	end
	SpaceGrid.Commit(hull)
	letFall(riders)
	return made
end

-- Cut a ship in two along a joint: the joint of part `pid` at its port `port` and every other joint in the same
-- plane are undone (a ship of two corridors side by side is cut through both). What no longer hangs together
-- becomes hulls of its own, exactly where it is. Returns the new hulls, or nil + why.
function SpaceGrid.CutJoint(hull, pid, port)
	local st = hull.SG
	local part = st.parts[pid]
	local f = part and part.ports[port]
	if not f or not part.links[port] then return nil, "no joint here" end
	local n, at = f.dir, f.pos
	for _, p in pairs(st.parts) do
		for i, g in ipairs(p.ports) do
			local l = p.links[i]
			if l and math.abs(g.dir:Dot(n)) > 0.99 and math.abs((g.pos - at):Dot(n)) < 1 then
				local o = st.parts[l[1]]
				if o then o.links[l[2]] = nil end
				p.links[i] = nil
			end
		end
	end
	local islands = SpaceGrid.StateIslands(st)
	local made = {}
	-- (a damaged ship was back at 100 % later) the pieces cut off keep the ship's damage
	local core = SpaceGrid.CoreOf and SpaceGrid.CoreOf(hull)
	local frac = hull.SGHullFrac
	if IsValid(core) and core.HullMax and core.HullMax > 0 and core.Hull then frac = math.Clamp(core.Hull / core.HullMax, 0, 1) end
	for i = 2, #islands do
		local h = splitOff(hull, islands[i])
		if h then made[#made + 1] = h; h.SGHullFrac = frac end
	end
	SpaceGrid.Commit(hull)
	return made
end

-- Join hull `a` to hull `b`: a's part `pa` port `ia` goes onto b's part `pb` port `ib`; all of a's parts move into
-- b's list and a is removed. Returns true, or false + why.
function SpaceGrid.MergeHulls(a, pa, ia, b, pb, ib, twist)
	if a == b then return false, "same hull" end
	local A, B = a.SG.parts[pa], b.SG.parts[pb]
	if not A or not B then return false, "no such part" end
	local fa, fb = A.ports[ia], B.ports[ib]
	if not fa or not fb or A.links[ia] or B.links[ib] then return false, "port is not free" end
	if fa.type ~= fb.type then return false, "the openings differ" end
	if not SpaceGrid.TwistAllowed(fa.type, twist) then twist = 0 end
	if b.SG.count + a.SG.count > SpaceGrid.MaxParts then return false, "hull is full" end
	-- where a's own frame lands in b's space: a's port frame (in a space) is mated to b's port
	local want = (-fb.dir):AngleEx(fb.up)
	if twist and twist % 4 ~= 0 then want:RotateAroundAxis(fb.dir, 90 * (twist % 4)) end
	local ip, ia2 = WorldToLocal(vector_origin, angle_zero, fa.pos, fa.dir:AngleEx(fa.up))
	local opos, oang = LocalToWorld(ip, ia2, fb.pos, want)
	return SpaceGrid.MergeAt(a, b, opos, oang)
end

-- Who and what is loose inside hull `a` goes along when a is joined to another ship (a joined hall came to rest 1 unit
-- higher than it had stood, its floor in the crates that lay on it - the physics pushed them out through the walls at
-- 600; and a hall joined from further away left its crew and its cargo behind in the air). Not what is tied
-- to something outside, what a player holds, or `skip` (welded to a: that goes along by its own way).
local function looseIn(a, skip)
	local mn, mx = a.SGMins, a.SGMaxs
	if not (mn and mx) then return {} end
	local near, cand = {}, {}
	local function inside(e) return SpaceGrid.StatePartAt(a.SG, a:WorldToLocal(e:WorldSpaceCenter())) ~= nil end
	-- (a prop frozen in a room is its furniture; one that reaches out - the plate the ship stands on - is not)
	local function wholly(e)
		local lo, hi = e:OBBMins(), e:OBBMaxs()
		for n = 0, 7 do
			local c = e:LocalToWorld(Vector(bit.band(n, 1) > 0 and hi.x or lo.x, bit.band(n, 2) > 0 and hi.y or lo.y, bit.band(n, 4) > 0 and hi.z or lo.z))
			if not SpaceGrid.StatePartAt(a.SG, a:WorldToLocal(c), 12) then return false end
		end
		return true
	end
	for _, e in ipairs(ents.FindInSphere(a:LocalToWorld((mn + mx) / 2), (mx - mn):Length() / 2 + 32)) do
		if e ~= a and e ~= a.SGKeel and not skip[e] and not IsValid(e:GetParent()) and not e.SpaceGridKeel then near[#near + 1] = e end
	end
	for _, e in ipairs(near) do
		if e:IsPlayer() then
			if e:Alive() and not e:InVehicle() and e:GetMoveType() ~= MOVETYPE_NOCLIP and e:GetObserverMode() == OBS_MODE_NONE and inside(e) then cand[e] = "person" end
		elseif e:IsNPC() or e.IsNextBot and e:IsNextBot() then
			if e:Health() > 0 and inside(e) then cand[e] = "person" end
		elseif e.SpaceGridHull then
			-- (a ship parked in the hall: all of it; one with its engine on flies by itself)
			local core, k = e.SGCore, e.SGKeel
			if IsValid(k) and not e.SGMergedInto and not (IsValid(core) and (core.Helm and core.Helm.on or core.DockedTo)) and inside(e) then
				cand[e], cand[k] = "thing", "thing"
				for _, o in pairs(constraint.GetAllConstrainedEntities(k) or {}) do
					if IsValid(o) and not o:IsWorld() and not IsValid(o:GetParent()) then cand[o] = "thing" end
				end
			end
		elseif e:GetMoveType() == MOVETYPE_VPHYSICS and not e.SGHeldBy and not e:IsPlayerHolding() then
			local p = e:GetPhysicsObject()
			local still = SpaceGrid.Resting and SpaceGrid.Resting[e] or e.SGCarAt and e.SGCarAt.held or a.SGRiders and a.SGRiders[e] and a.SGRiders[e].stow
			if IsValid(p) and inside(e) and (p:IsMotionEnabled() or still or not e:CreatedByMap() and wholly(e)) then cand[e] = "thing" end
		end
	end
	-- (tied to something that stays: it stays too)
	for e, kind in pairs(cand) do
		if kind == "thing" and not e.SpaceGridHull and not e.SpaceGridKeel then
			for _, c in ipairs(constraint.GetTable(e) or {}) do
				for _, o in ipairs({ c.Ent1, c.Ent2 }) do
					if c.Type ~= "NoCollide" and isentity(o) and o ~= e and (o:IsWorld() or IsValid(o) and not cand[o]) then cand[e] = nil end
				end
			end
		end
	end
	return cand
end
-- ... from a's place (ap, aa) to where a is joined (wp, wa), a hair above the floor, moving as the ship it joins
local function moveAlong(e, kind, a, b, ap, aa, wp, wa, vel)
	local up = wa:Up() * 0.5
	local function to(pos, ang)
		local lp, la = WorldToLocal(pos, ang, ap, aa)
		local np, na = LocalToWorld(lp, la, wp, wa)
		return np + up, na
	end
	-- (the carry's memory of its last spot, and StarCore's walk code's: they belong to the ship that is gone)
	e.SGCarryAt, e.SGCarryGood, e.SGFlyGood = nil, nil, nil
	if kind == "person" then
		local turn = math.AngleDifference(wa.y, aa.y)
		e:SetPos((to(e:GetPos(), angle_zero)))
		if e:IsPlayer() then
			e.StarCoreWalkLast, e.StarCoreWalkCheck, e.StarCoreEnd = nil, 0, nil
			if math.abs(turn) > 0.5 then e:SetEyeAngles(e:EyeAngles() + Angle(0, turn, 0)) end
		elseif math.abs(turn) > 0.5 then
			e:SetAngles(Angle(0, e:GetAngles().y + turn, 0))
		end
		return
	end
	if SpaceGrid.Resting and SpaceGrid.Resting[e] and SpaceGrid.Unrest then SpaceGrid.Unrest(e) end
	if a.SGRiders and a.SGRiders[e] and SpaceGrid.RiderLetGo then a.SGRiders[e] = nil SpaceGrid.RiderLetGo(e, a) end
	if e:IsVehicle() and e:GetClass() ~= "prop_vehicle_prisoner_pod" and SpaceGrid.CarMoveTo then
		local np, na = to(e:GetPos(), e:GetAngles())
		SpaceGrid.CarMoveTo(e, np, b, na)
		return
	end
	-- (every body's place is read before the first one moves: a ragdoll's limbs)
	local bodies = {}
	for i = 0, e:GetPhysicsObjectCount() - 1 do
		local p = e:GetPhysicsObjectNum(i)
		if IsValid(p) then local np, na = to(p:GetPos(), p:GetAngles()) bodies[#bodies + 1] = { p, np, na } end
	end
	if not e:IsRagdoll() then
		local np, na = to(e:GetPos(), e:GetAngles())
		e:SetPos(np)
		e:SetAngles(na)
	end
	for _, q in ipairs(bodies) do
		local p = q[1]
		p:SetAngles(q[3])   -- (the place last: SetAngles puts a body back to where it was before SetPos in the same step)
		p:SetPos(q[2], true)
		if p:IsMotionEnabled() then
			p:SetVelocity(vel or vector_origin)
			p:SetAngleVelocity(vector_origin)
			p:Wake()
		end
	end
	e.SGCarAt = nil
end

-- Join hull `a` into hull `b` with a's own frame at opos, oang in b's space (MergeHulls; undoing a cut). Returns true
-- and the ids of a's parts in b, or false + why.
function SpaceGrid.MergeAt(a, b, opos, oang)
	if a == b then return false, "same hull" end
	if b.SG.count + a.SG.count > SpaceGrid.MaxParts then return false, "hull is full" end
	local moved, list = {}, {}
	for _, p in pairs(a.SG.parts) do
		local lp, la = LocalToWorld(p.pos, p.ang, opos, oang)
		lp, la = SpaceGrid.SnapPos(lp), SpaceGrid.Snap90(la)
		if SpaceGrid.StateOverlap(b.SG, SpaceGrid.Parts[p.t], lp, la) then return false, "no room" end
		moved[#moved + 1] = { p.t, lp, la, p.paint }
		list[#list + 1] = p
	end
	local pids, newId = {}, {}
	for i, m in ipairs(moved) do
		local np = SpaceGrid.StateAdd(b.SG, m[1], m[2], m[3], nil, m[4])
		if np then
			pids[#pids + 1] = np.id
			newId[list[i].id] = np.id
		end
	end
	local torn = { SGBreaches = a.SGBreaches, SGPatches = a.SGPatches }
	b.SG.open = b.SG.open or {}
	carryOpen(a.SG, list, function(v) return (LocalToWorld(v, angle_zero, opos, oang)) end, b.SG.open)
	-- What is welded to a (crates, a lamp on them, a StarCore core, a Wire chip) goes along with a's parts
	-- to where they are joined, and is welded to b (round 5: the welds went with a, the crates stayed behind in the air,
	-- loose). Not moved when it also hangs on another ship.
	local group = constraint.GetAllConstrainedEntities(a) or {}
	local welds = takeWelds(a)
	local toShip = true
	for e in pairs(group) do
		if IsValid(e) and e ~= a and e:GetClass() == "spacegrid_hull" then toShip = false end
	end
	-- (held still until they are welded on again: loose for the tick the new body takes, a wooden crate fell into the
	-- new floor and broke - seen)
	local thaw = {}
	local ap, aa = a:GetPos(), a:GetAngles()
	local wp, wa = LocalToWorld(opos, oang, b:GetPos(), b:GetAngles())
	do
		local skip = { [b] = true }
		if IsValid(b.SGKeel) then skip[b.SGKeel] = true end
		for e in pairs(group) do skip[e] = true end
		local body = SpaceGrid.Body(b)
		local vel = IsValid(body) and body:IsMotionEnabled() and body:GetVelocity() or nil
		-- (a's body is there until the end of the tick)
		local old = a:GetPhysicsObject()
		local loose = looseIn(a, skip)
		if IsValid(old) and next(loose) then old:EnableCollisions(false) end
		for e, kind in pairs(loose) do moveAlong(e, kind, a, b, ap, aa, wp, wa, vel) end
	end
	if toShip then
		for e in pairs(group) do
			if IsValid(e) and e ~= a and not e:IsPlayer() then
				local lp, la = WorldToLocal(e:GetPos(), e:GetAngles(), ap, aa)
				local np, na = LocalToWorld(lp, la, wp, wa)
				local ph = e:GetPhysicsObject()
				if IsValid(ph) and ph:IsMotionEnabled() then
					ph:EnableMotion(false)
					thaw[#thaw + 1] = e
				end
				e:SetPos(np)
				e:SetAngles(na)
				if IsValid(ph) then ph:SetPos(np); ph:SetAngles(na); ph:SetVelocity(vector_origin) end
			end
		end
	end
	a.SGMergedInto = b   -- (sv_keel.lua: its welded things are not let go, they go over to b)
	a:Remove()
	SpaceGrid.Commit(b)
	-- (its holes and patch plates come along: joining does not repair a ship, nor does undoing a cut)
	if SpaceGrid.Breach and SpaceGrid.Breach.Carry then SpaceGrid.Breach.Carry(torn, b, newId, opos, oang, true) end
	if b.SGRebuildQueued then
		b.SGPendingWelds = b.SGPendingWelds or {}
		for _, w in ipairs(welds) do table.insert(b.SGPendingWelds, w) end
	else
		giveWelds(b, welds)
	end
	if #thaw > 0 then
		timer.Simple(0.3, function()
			for _, e in ipairs(thaw) do
				local ph = IsValid(e) and e:GetPhysicsObject()
				if IsValid(ph) then ph:EnableMotion(true); ph:Wake() end
			end
		end)
	end
	return true, pids
end

-- Undo, the way the game's own undo of a weld goes: undoing a join cuts the ships apart again where they are now
-- (the parts that came with the join become a ship of their own); undoing a cut puts the cut-off pieces back onto
-- the ship where they were - wherever they flew since - with what is welded to them. Each returns true, or false +
-- why.
function SpaceGrid.UndoJoin(hull, pids)
	if not IsValid(hull) or not hull.SG then return false, "no such part" end
	local alive = {}
	for _, pid in ipairs(pids) do if hull.SG.parts[pid] then alive[#alive + 1] = pid end end
	if #alive == 0 or #alive >= hull.SG.count then return false, "no joint here" end
	local n = splitOff(hull, alive)
	if not n then return false, "no joint here" end
	-- (what was built since may now hang on nothing: a ship of its own, as when a part is taken off)
	local islands = SpaceGrid.StateIslands(hull.SG)
	for i = 2, #islands do splitOff(hull, islands[i]) end
	SpaceGrid.Commit(hull)
	return true, n
end

function SpaceGrid.UndoCut(hull, made)
	if not IsValid(hull) or not hull.SG then return false, "no such part" end
	local any, why = false, nil
	for _, n in ipairs(made) do
		local from = IsValid(n) and n.SG and n.SGCutOf
		if from and from.hull == hull then
			local ok, w = SpaceGrid.MergeAt(n, hull, from.pos, from.ang)
			if ok then any = true else why = w end
		end
	end
	if any then return true end
	return false, why or "no such part"
end

-- the part of a hull at a world position (e.g. a trace's HitPos, pushed in a little along the hit normal)
-- open or shut an end by hand (key: SpaceGrid.PortKey of the opening)
function SpaceGrid.SetEndOpen(hull, key, open)
	if not IsValid(hull) or not hull.SG then return end
	hull.SG.open = hull.SG.open or {}
	hull.SG.open[key] = open and true or nil
	SpaceGrid.Commit(hull, true)   -- (no building: a parked ship keeps its StarCore core)
end

-- the setting "open ends get a wall" switched while there are ships: their ends are made anew. (Without it a player's own game drew
-- walls the server did not have - one walked through them - or one ran into walls that were not drawn.) An end a docking
-- collar or a boarding tube holds stays open, and is shut when they let go.
cvars.AddChangeCallback("spacegrid_closedends", function(_, old, new)
	if tobool(old) == tobool(new) then return end
	timer.Create("SpaceGrid.ClosedEnds", 0.1, 1, function()
		if GetConVar("spacegrid_closedends"):GetBool() then
			for _, h in ipairs(ents.FindByClass("spacegrid_hull")) do
				for key, rec in pairs(h.SG and h.SGCollars or {}) do
					if rec.was then rec.was = false h.SG.open = h.SG.open or {} h.SG.open[key] = true end
				end
			end
			for _, t in ipairs(ents.FindByClass("spacegrid_boarding")) do
				local b = t.SGA and not t.SGA.entry and t.SGA.bare
				if b and IsValid(b.h) and b.h.SG then
					b.h.SG.open = b.h.SG.open or {}
					b.h.SG.open[b.key] = true
					t.SGA.entry = b
				end
			end
		end
		for _, h in ipairs(ents.FindByClass("spacegrid_hull")) do if h.SG and h.SG.count > 0 then SpaceGrid.Commit(h, true) end end
	end)
end, "SpaceGrid.ClosedEnds")

-- set a plug into a joint as its wall, or take it out (cap = nil); key: SpaceGrid.PortKey of the joint
function SpaceGrid.SetJointSeal(hull, key, cap)
	if not IsValid(hull) or not hull.SG then return end
	local open = hull.SG.open or {}
	hull.SG.open = open
	for k in pairs(open) do
		if string.sub(k, 1, #key + 1) == key .. "=" then open[k] = nil end
	end
	if cap then open[key .. "=" .. cap] = true end
	SpaceGrid.Commit(hull, true)
end

-- the end wall a spot of the ship lies on (world), or nil: its key
function SpaceGrid.EndAtWorld(hull, wpos)
	local lp = hull:WorldToLocal(wpos)
	for key, e in pairs(hull.SG.ends or {}) do
		local mn, mx = SpaceGrid.PartBounds(SpaceGrid.Parts[e.t], e.pos, e.ang)
		if not e.plate and lp.x > mn.x - 2 and lp.x < mx.x + 2 and lp.y > mn.y - 2 and lp.y < mx.y + 2 and lp.z > mn.z - 2 and lp.z < mx.z + 2 then return key end
	end
end

--
--
--
--
--
local RIM = 12
function SpaceGrid.OpenEndOnRay(hull, wstart, wdir, reach, bare)
	local open = hull.SG and hull.SG.open
	if not hull.SG or not bare and not (open and next(open)) then return end
	local ls = hull:WorldToLocal(wstart)
	local ld = hull:WorldToLocal(wstart + wdir) - ls
	reach = reach or 250
	local bkey, bt
	for _, p in pairs(hull.SG.parts) do
		for i, f in ipairs(p.ports) do
			local key = not p.links[i] and SpaceGrid.PortKey(f.pos)
			local pt = key and (open and open[key] or bare and SpaceGrid.PortBare(hull.SG, p, i)) and SpaceGrid.PortTypes[f.type]
			local dn = pt and ld:Dot(f.dir) or 0
			if math.abs(dn) > 0.05 then
				local t = (f.pos - ls):Dot(f.dir) / dn
				if t > 0 and t <= reach and (not bt or t < bt) then
					local off = ls + ld * t - f.pos
					if math.abs(off:Dot(f.up)) <= pt.h / 2 + RIM and math.abs(off:Dot(f.dir:Cross(f.up))) <= pt.w / 2 + RIM then
						bkey, bt = key, t
					end
				end
			end
		end
	end
	return bkey, bt
end

function SpaceGrid.PartAtWorld(hull, wpos, normal)
	if normal then wpos = wpos - normal * 2 end
	return SpaceGrid.StatePartAt(hull.SG, hull:WorldToLocal(wpos))
end

-- the stock Remover on a hull takes the one part aimed at, not the whole ship
-- (left click only: button 1, or nil on game versions that do not pass it; a player a prop protection would stop
-- is left to that protection)
hook.Add("CanTool", "SpaceGrid.Remover", function(ply, tr, mode, _, button)
	if mode ~= "remover" or (button ~= nil and button ~= 1) then return end
	local door = IsValid(tr.Entity) and tr.Entity.SpaceGridDoor
	local hull = door and tr.Entity:GetParent() or tr.Entity   -- a door stands for its doorway part
	if not IsValid(hull) or hull:GetClass() ~= "spacegrid_hull" or not hull.SG then return end
	if hull.CPPICanTool and hull:CPPICanTool(ply, "remover") == false then
		if door then return false end   -- not his ship: its door stays too
		return
	end
	-- a wall in a joint (sh_core.lua, JointSeals): only the wall goes, the two parts stay
	local jkey = SpaceGrid.EndAtWorld(hull, tr.HitPos)
	if jkey and hull.SG.ends[jkey] and hull.SG.ends[jkey].joint then
		SpaceGrid.SetJointSeal(hull, jkey, nil)
		return false
	end
	-- a door or field of a room (a Gate Hall's own doors): not the whole room for it, as with the build tool's R
	if door then
		local p = SpaceGrid.PartAtWorld(hull, tr.HitPos, tr.HitNormal)
		if p and not SpaceGrid.IsDoorPart(p.t) then
			SpaceGrid.Say(ply, "say.door_of_room")
			return false
		end
	end
	if hull.SG.count <= 1 then
		if not door then return end   -- the last part: the stock Remover takes the hull
		hull:Remove()                 -- (aimed at its door: the same, not the door alone)
		return false
	end
	local part = SpaceGrid.PartAtWorld(hull, tr.HitPos, tr.HitNormal)
	if not part then return end
	SpaceGrid.RemovePart(hull, part.id)
	return false
end)


-- Crossbow bolts. A bolt that hits a ship is taken away by the game at once, without a mark (the game treats the
-- ship as a body that takes damage: a thwack, gone) - in a map's wall a bolt sticks. So it looked as if it flew
-- through. Now a bolt that hits a ship, its glass, a door or a field of it sticks in it as in a wall: the
-- crossbow's own bolt model where it hit, riding on the ship, and the wall's sound. The damage it does is not
-- changed.
local BOLT_MODEL, BOLT_KEEP, BOLT_MAX = "models/crossbow_bolt.mdl", 20, 24
local stuckBolts = {}
hook.Add("EntityTakeDamage", "SpaceGrid.BoltSticks", function(ent, dmg)
	if not IsValid(ent) then return end
	local bolt = dmg:GetInflictor()
	if not IsValid(bolt) or bolt:GetClass() ~= "crossbow_bolt" or bolt.SGStuck then return end
	local hull = ent.SpaceGridHull and ent or nil
	if not hull then
		local par = ent:GetParent()
		if IsValid(par) and par.SpaceGridHull then hull = par end
	end
	if not hull then return end
	bolt.SGStuck = true
	local dir = bolt:GetVelocity()
	if dir:LengthSqr() < 1 then dir = bolt:GetForward() end
	dir:Normalize()
	local p = bolt:GetPos()
	local tr = util.TraceLine({ start = p - dir * 48, endpos = p + dir * 48, filter = function(e) return e == ent end })
	local at = tr.Hit and tr.HitPos or p
	timer.Simple(0, function()
		if IsValid(bolt) then bolt:Remove() end   -- (with several players the game leaves it hanging where it hit)
		if not IsValid(hull) then return end
		local s = ents.Create("prop_dynamic")
		if not IsValid(s) then return end
		s:SetModel(BOLT_MODEL)
		s:SetPos(at - dir * 6)
		s:SetAngles(dir:Angle())
		s:Spawn()
		s:SetSolid(SOLID_NONE)
		s:SetMoveType(MOVETYPE_NONE)
		s:SetParent(hull)
		s.DoNotDuplicate = true
		s.PhysgunDisabled = true
		s:EmitSound("Weapon_Crossbow.BoltHitWorld")
		hull:DeleteOnRemove(s)
		stuckBolts[#stuckBolts + 1] = s
		while #stuckBolts > BOLT_MAX do
			local old = table.remove(stuckBolts, 1)
			if IsValid(old) then old:Remove() end
		end
		timer.Simple(BOLT_KEEP, function()
			if IsValid(s) then s:Remove() end
			table.RemoveByValue(stuckBolts, s)
		end)
	end)
end)