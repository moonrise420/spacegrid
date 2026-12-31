-- SpaceGrid: the parts, their ports and the maths of joining (shared: server and client must agree, both build the
-- same collision body from it).
--
-- A part  = a model + collision pieces + ports, in part space (x forward, y left, z up).
-- A port  = the middle of an opening: pos, dir (pointing out of the part), up, type (the opening's size class).
-- A hull  = one entity holding a list of parts { id, t = part id, pos, ang } in hull space, and which ports are joined.
-- The hull's state (ent.SG) is a plain table, so the same functions run on both sides.

SpaceGrid.Parts = SpaceGrid.Parts or {}        -- part id -> definition
SpaceGrid.PartIds = SpaceGrid.PartIds or {}    -- sorted ids; the position is the number sent over the network
SpaceGrid.PartNum = SpaceGrid.PartNum or {}    -- part id -> that number
SpaceGrid.MaxParts = 6000                      -- per hull

-- port types: the opening, in units (width x height); square ones may be joined turned by a quarter
SpaceGrid.PortTypes = SpaceGrid.PortTypes or {
	S = { w = 128, h = 128, square = true },
	M = { w = 256, h = 128 },
	L = { w = 256, h = 256, square = true },
	XL = { w = 512, h = 256 },
	XXL = { w = 1024, h = 512 },
	XXXL = { w = 2048, h = 1024 },   -- (the titan halls,: an XL ship parks inside)
	C = { w = 64, h = 64, square = true },      -- crawl ways: a player ducks through
}
-- H = a mount, no opening: one in the middle of every cell of plain wall, roof and underside. Wings, fins, landing
-- legs, dishes go onto them; and two parts that lie wall to wall or deck on deck are joined through them. Nobody
-- walks through a mount: it never counts as an open end.
SpaceGrid.PortTypes.H = SpaceGrid.PortTypes.H or { w = 128, h = 128, square = true, mount = true }
SpaceGrid.PortTypes.C = SpaceGrid.PortTypes.C or { w = 64, h = 64, square = true }
-- V = a lift shaft's opening in its floor or roof: the shaft pieces of the decks stand on each other through it
SpaceGrid.PortTypes.V = SpaceGrid.PortTypes.V or { w = 128, h = 128, square = true }
-- U = the same for ladder shafts (its own type: a ladder shaft's floors would stand in a lift's way)
SpaceGrid.PortTypes.U = SpaceGrid.PortTypes.U or { w = 128, h = 128, square = true }
-- W = the same for stairwells and spiral stairs (2 x 2 cells): the stair hole in their floor and roof
-- G = a freight lift's shaft (2 x 2 cells)
SpaceGrid.PortTypes.G = SpaceGrid.PortTypes.G or { w = 256, h = 256, square = true }
SpaceGrid.PortTypes.W = SpaceGrid.PortTypes.W or { w = 256, h = 256, square = true }
-- F = an edge to step over (a flight of stairs' foot and top, a landing's sides), T = the column of a spiral stair on which
-- the next one stands (sh_steps.lua). Mounts too: no openings
SpaceGrid.PortTypes.F = SpaceGrid.PortTypes.F or { w = 96, h = 8, mount = true }
SpaceGrid.PortTypes.T = SpaceGrid.PortTypes.T or { w = 200, h = 200, square = true, mount = true }
-- (How the menus sort the parts: sh_menu.lua.)

function SpaceGrid.IsMount(ptype)
	local t = SpaceGrid.PortTypes[ptype]
	return t ~= nil and t.mount == true
end

-- how many of a part's ports the tool may use as "its own" one: its openings; a part with mounts only (a wing): those.
-- (The generator lists the openings first.)
function SpaceGrid.OwnPorts(def)
	local n = 0
	for _, p in ipairs(def.ports) do
		if not SpaceGrid.IsMount(p.type) then n = n + 1 end
	end
	return n > 0 and n or #def.ports
end

local function boxPoints(a, b)
	return {
		Vector(a.x, a.y, a.z), Vector(b.x, a.y, a.z), Vector(a.x, b.y, a.z), Vector(b.x, b.y, a.z),
		Vector(a.x, a.y, b.z), Vector(b.x, a.y, b.z), Vector(a.x, b.y, b.z), Vector(b.x, b.y, b.z),
	}
end

-- def: { name, model, mass, class = "S", family = "hull", boxes = { { mins, maxs }, ... }, hulls = { { points }, ... },
--        ports = { { pos, dir, up, type }, ... }, rooms = { { mins, maxs }, ... } }
function SpaceGrid.RegisterPart(id, def)
	def.id = id
	def.mass = def.mass or 100
	def.convex = {}
	for i, b in ipairs(def.boxes or {}) do def.convex[i] = boxPoints(b[1], b[2]) end
	for _, c in ipairs(def.hulls or {}) do def.convex[#def.convex + 1] = c end
	local mn, mx = Vector(math.huge, math.huge, math.huge), Vector(-math.huge, -math.huge, -math.huge)
	for _, c in ipairs(def.convex) do
		for _, v in ipairs(c) do
			mn.x, mn.y, mn.z = math.min(mn.x, v.x), math.min(mn.y, v.y), math.min(mn.z, v.z)
			mx.x, mx.y, mx.z = math.max(mx.x, v.x), math.max(mx.y, v.y), math.max(mx.z, v.z)
		end
	end
	def.mins, def.maxs = def.mins or mn, def.maxs or mx
	def.ports = def.ports or {}
	for _, p in ipairs(def.ports) do
		p.dir = p.dir:GetNormalized()
		p.up = p.up or (math.abs(p.dir.z) > 0.9 and Vector(1, 0, 0) or Vector(0, 0, 1))
		p.ang = p.dir:AngleEx(p.up)
	end
	SpaceGrid.Parts[id] = def
	local ids = table.GetKeys(SpaceGrid.Parts)
	table.sort(ids)
	SpaceGrid.PartIds = ids
	SpaceGrid.PartNum = {}
	for i, k in ipairs(ids) do SpaceGrid.PartNum[k] = i end
	return def
end

-- angles on the lattice: every component a multiple of 90
local function snap90(a)
	return Angle(math.Round(a.p / 90) % 4 * 90, math.Round(a.y / 90) % 4 * 90, math.Round(a.r / 90) % 4 * 90)
end
local function snapPos(v) return Vector(math.Round(v.x), math.Round(v.y), math.Round(v.z)) end
SpaceGrid.Snap90, SpaceGrid.SnapPos = snap90, snapPos

-- Where part `def` must sit so that its port number `own` meets a port at (tpos, tdir, tup) - all in one space
-- (hull space, or the world for a ghost). twist = quarter turns round the port's axis.
function SpaceGrid.Mate(def, own, tpos, tdir, tup, twist)
	local p = def.ports[own]
	if not p then return nil end
	local want = (-tdir):AngleEx(tup)
	if twist and twist % 4 ~= 0 then want:RotateAroundAxis(tdir, 90 * (twist % 4)) end
	local ip, ia = WorldToLocal(vector_origin, angle_zero, p.pos, p.ang)   -- the part's origin, seen from its port
	local pos, ang = LocalToWorld(ip, ia, tpos, want)
	return pos, ang
end

-- the ports of a part sitting at (pos, ang): { { pos, dir, up, type }, ... }
function SpaceGrid.PortFrames(def, pos, ang)
	local out = {}
	for i, p in ipairs(def.ports) do
		local wp, wa = LocalToWorld(p.pos, p.ang, pos, ang)
		out[i] = { pos = wp, dir = wa:Forward(), up = wa:Up(), type = p.type }
	end
	return out
end

-- do two ports (in one space) fit: same opening, same spot, facing each other, the opening the same way round
function SpaceGrid.PortsFit(a, b)
	if a.type ~= b.type then return false end
	if a.pos:DistToSqr(b.pos) > 4 then return false end
	if a.dir:Dot(b.dir) > -0.99 then return false end
	local d = math.abs(a.up:Dot(b.up))
	if d > 0.99 then return true end
	local t = SpaceGrid.PortTypes[a.type]
	return d < 0.01 and t ~= nil and t.square == true
end

-- may a part be joined there at all: is a quarter twist allowed for this opening
function SpaceGrid.TwistAllowed(ptype, twist)
	twist = (twist or 0) % 4
	if twist == 0 then return true end
	local t = SpaceGrid.PortTypes[ptype]
	if t and t.square then return true end
	return twist == 2
end

-- the box a part fills in hull space (parts turn in quarter steps, so the box is exact)
local function boxBounds(a, b, pos, ang)
	local f, r, u = ang:Forward(), ang:Right(), ang:Up()
	local mn, mx = Vector(math.huge, math.huge, math.huge), Vector(-math.huge, -math.huge, -math.huge)
	for i = 0, 7 do
		local x = bit.band(i, 1) == 0 and a.x or b.x
		local y = bit.band(i, 2) == 0 and a.y or b.y
		local z = bit.band(i, 4) == 0 and a.z or b.z
		local vx = pos.x + f.x * x - r.x * y + u.x * z
		local vy = pos.y + f.y * x - r.y * y + u.y * z
		local vz = pos.z + f.z * x - r.z * y + u.z * z
		mn.x, mn.y, mn.z = math.min(mn.x, vx), math.min(mn.y, vy), math.min(mn.z, vz)
		mx.x, mx.y, mx.z = math.max(mx.x, vx), math.max(mx.y, vy), math.max(mx.z, vz)
	end
	return mn, mx
end
SpaceGrid.BoxBounds = boxBounds
local function partBounds(def, pos, ang) return boxBounds(def.mins, def.maxs, pos, ang) end
-- the boxes a part takes (hull space): a round part (a quarter ring, a saucer section) has a list of them in its data
-- (`bounds`) - one box round a quarter ring would take its whole square, the saucer inside the ring with it. Others: one.
local function partBoxes(def, pos, ang)
	if not def.bounds then return nil end
	local out = {}
	for i, b in ipairs(def.bounds) do
		local mn, mx = boxBounds(b[1], b[2], pos, ang)
		out[i] = { mn, mx }
	end
	return out
end
SpaceGrid.PartBoxes = partBoxes
local function boxesMeet(a, b, m)
	return a[1].x < b[2].x - m and a[2].x > b[1].x + m and a[1].y < b[2].y - m and a[2].y > b[1].y + m and a[1].z < b[2].z - m and a[2].z > b[1].z + m
end

-- A part set on a deck inside a room (cargo, free-standing stairs) stays inside that room: a stair one deck high is
-- refused under a one-deck ceiling, it would reach through it (the part's own room is not counted as in its way).
-- slack: how far it may reach past the room's box (a room kit's floor piece: its room goes on into the next piece)
function SpaceGrid.InsideRoomFits(host, def, pos, ang, slack)
	local e = slack or 2
	local hd = SpaceGrid.Parts[host.t]
	if not (hd and hd.rooms) then return true end
	local mn, mx = partBounds(def, pos, ang)
	for _, r in ipairs(hd.rooms) do
		local a, b = boxBounds(r[1], r[2], host.pos, host.ang)
		if mn.x > a.x - e and mn.y > a.y - e and mn.z > a.z - 2 and mx.x < b.x + e and mx.y < b.y + e and mx.z < b.z + 2 then return true end
	end
	return false
end
SpaceGrid.PartBounds = partBounds

local function portKey(v)
	return math.Round(v.x / 4) .. "," .. math.Round(v.y / 4) .. "," .. math.Round(v.z / 4)
end

-- ---------------------------------------------------------------------------------------------------------------
-- the state of a hull
function SpaceGrid.NewState()
	return { parts = {}, map = {}, count = 0, nextId = 1, open = {}, ends = {} }
end

-- would a part at (pos, ang) sit inside another part of this hull? (touching faces are fine)
function SpaceGrid.StateOverlap(st, def, pos, ang, ignore)
	if def.set then return SpaceGrid.SetOverlap(st, def, pos, ang, ignore) end   -- (a ready-made room: each of its parts, sh_sets.lua)
	local mn, mx = partBounds(def, pos, ang)
	local mine = partBoxes(def, pos, ang) or { { mn, mx } }
	local stairs = SpaceGrid.HatchStairs[def.id or ""]
	for _, o in pairs(st.parts) do
		if o ~= ignore and mn.x < o.mx.x - 2 and mx.x > o.mn.x + 2 and mn.y < o.mx.y - 2 and mx.y > o.mn.y + 2 and mn.z < o.mx.z - 2 and mx.z > o.mn.z + 2 then
			-- (the whole boxes meet: with a round part on either side, its own boxes decide)
			local theirs = o.bb or { { o.mn, o.mx } }
			-- (stairs and landings over each other: a railing may stand in the space over its deck, sh_steps.lua)
			local steps = SpaceGrid.IsStepPart(def) and SpaceGrid.IsStepPart(SpaceGrid.Parts[o.t])
			for _, a in ipairs(mine) do
				for _, b in ipairs(theirs) do
					if boxesMeet(a, b, 2) and not (steps and SpaceGrid.StepsApart(def, pos, o)) then
						-- (stairs and the rooms they lead through: below, hatches)
						local through
						if stairs then
							through = SpaceGrid.StairsThrough(def.id, pos, ang, o)
						elseif SpaceGrid.HatchStairs[o.t] then
							through = SpaceGrid.StairsThrough(o.t, o.pos, o.ang, { t = def.id, pos = pos, ang = ang, mn = mn, mx = mx, ports = SpaceGrid.PortFrames(def, pos, ang) })
						end
						-- (and what stands on decks inside: anywhere in the free space of rooms, over the seam of two hall pieces too)
						if not through and SpaceGrid.MayStandInside(def) then
							through = SpaceGrid.RoomThrough(mn, mx, o)
						elseif not through and SpaceGrid.MayStandInside(SpaceGrid.Parts[o.t]) then
							through = SpaceGrid.RoomThrough(o.mn, o.mx, { t = def.id, pos = pos, ang = ang, mn = mn, mx = mx, ports = SpaceGrid.PortFrames(def, pos, ang) })
						end
						if not through then return o end
					end
				end
			end
		end
	end
	return nil
end

-- add a part; every port of it that meets a fitting free port of the hull is joined. Returns the part, or nil + why.
-- paint: the part's paint (sh_paint.lua), or nil
function SpaceGrid.StateAdd(st, typ, pos, ang, pid, paint)
	local def = SpaceGrid.Parts[typ]
	if not def then return nil, "unknown part" end
	if st.count >= SpaceGrid.MaxParts then return nil, "hull is full" end
	pid = pid or st.nextId
	if st.parts[pid] then return nil, "id taken" end
	local part = { id = pid, t = typ, pos = pos, ang = ang, links = {}, paint = SpaceGrid.PaintNorm and SpaceGrid.PaintNorm(paint) or nil }
	part.mn, part.mx = partBounds(def, pos, ang)
	part.bb = partBoxes(def, pos, ang)
	part.ports = SpaceGrid.PortFrames(def, pos, ang)
	for i, f in ipairs(part.ports) do
		local key = portKey(f.pos)
		local list = st.map[key]
		if not list then list = {}; st.map[key] = list end
		for _, o in ipairs(list) do
			local op = st.parts[o[1]]
			if op and not op.links[o[2]] and not part.links[i] and SpaceGrid.PortsFit(f, op.ports[o[2]]) then
				part.links[i] = { op.id, o[2] }
				op.links[o[2]] = { pid, i }
			end
		end
		list[#list + 1] = { pid, i }
	end
	st.parts[pid] = part
	st.count = st.count + 1
	if pid >= st.nextId then st.nextId = pid + 1 end
	SpaceGrid.LinkWallDoors(st, part)   -- (doorways in walls: below)
	SpaceGrid.LinkLoose(st, part)   -- (small things beside the mounts: below)
	st.rev = (st.rev or 0) + 1
	if SpaceGrid.HatchStairs[typ] then st.stairs = st.stairs or {} st.stairs[pid] = part end
	if SpaceGrid.IsStepPart(def) then st.steps = st.steps or {} st.steps[pid] = part end
	-- the server keeps a journal of changes (st.log) so that a click sends one part, not the whole ship
	if st.log then st.log[#st.log + 1] = part end
	return part
end

function SpaceGrid.StateRemove(st, pid)
	local part = st.parts[pid]
	if not part then return false end
	for i, l in pairs(part.links) do
		local o = st.parts[l[1]]
		if o then
			if l.wall then   -- (a doorway in a wall: every cell of it names this part)
				for k, ol in pairs(o.links) do
					if ol[1] == pid then o.links[k] = nil end
				end
			else
				o.links[l[2]] = nil
				if l.loose and o.links[l[2]] == nil and isnumber(l[2]) then st.loose = st.loose or {} st.loose[o.id] = o end   -- (it waits for the next wall there)
			end
		end
		part.links[i] = nil
	end
	for i, f in ipairs(part.ports) do
		local key = portKey(f.pos)
		local list = st.map[key]
		if list then
			for k = #list, 1, -1 do
				if list[k][1] == pid and list[k][2] == i then table.remove(list, k) end
			end
			if #list == 0 then st.map[key] = nil end
		end
	end
	st.parts[pid] = nil
	st.rev = (st.rev or 0) + 1
	if st.stairs then st.stairs[pid] = nil end
	if st.steps then st.steps[pid] = nil end
	if st.loose then st.loose[pid] = nil end
	st.count = st.count - 1
	if st.log then st.log[#st.log + 1] = pid end
	return true
end

-- ---------------------------------------------------------------------------------------------------------------
-- Doorways in walls. An opening of a part (S, M, L, XL) may also sit on the plain wall of another part: on the
-- mounts (H) of the wall cells it covers - one cell for S, two side by side for M, 2 x 2 for L, 4 x 2 for XL. So a
-- corridor joins a great hall anywhere along its wall, not only in the middle of its end. The wall is cut open only
-- there (the body: StateCollision; the look: cl_mesh.lua, with a frame round it), the rest of the wall stays shut,
-- and taking the corridor away shuts it again. The link is a plain joint with wall = true: the opening's link names
-- the first cell, each cell's link names the opening.
-- Only where it makes sense: the opening stands upright on an upright wall, and the deck inside runs on at the
-- opening's foot (a door high up in a hall's wall would open into the air). Walls with furniture, lift and ladder
-- shafts and plugs take none.
local WALL_T = 8                  -- the wall's thickness (the generator's T)
local WALL_DOOR = { S = true, M = true, L = true, XL = true }
SpaceGrid.WallDoorTypes = WALL_DOOR
SpaceGrid.WallThick = WALL_T

function SpaceGrid.WallDoorHost(def)
	if not def then return false end
	if def.wallHost == nil then
		local id, c = def.id or "", def.class
		local ok = def.family == "hull" and (c == "S" or c == "M" or c == "L" or c == "XL" or c == "XXL" or c == "XXXL"
			or (c == "R" and (string.find(id, "_edge$") or string.find(id, "_corner$")) ~= nil))
			and not SpaceGrid.IsPlug(id) and not string.find(id, "lift", 1, true) and not string.find(id, "ladder", 1, true)
		def.wallHost = ok and true or false
	end
	return def.wallHost
end

-- the wall cells an opening at frame f (hull space: pos, dir, up, type) would sit on: the host part and the numbers
-- of its mounts there - or nil. self: the opening's own part.
local function wallCells(st, f, self)
	local t = WALL_DOOR[f.type] and SpaceGrid.PortTypes[f.type]
	if not t then return nil end
	local nw, nh = math.Round(t.w / 128), math.Round(t.h / 128)
	local right = f.dir:Cross(f.up)
	local host, cells = nil, {}
	for i = 0, nw - 1 do
		for j = 0, nh - 1 do
			local c = f.pos + right * ((i - (nw - 1) / 2) * 128) + f.up * ((j - (nh - 1) / 2) * 128)
			local hit
			for _, o in ipairs(st.map[portKey(c)] or {}) do
				local op = st.parts[o[1]]
				local g = op and op.id ~= self and (not host or op == host) and op.ports[o[2]]
				if g and g.type == "H" and not op.links[o[2]] and g.dir:Dot(f.dir) < -0.99 and g.pos:DistToSqr(c) < 4 then
					hit, host = o[2], op
					break
				end
			end
			if not hit then return nil end
			cells[#cells + 1] = hit
		end
	end
	local hdef = SpaceGrid.Parts[host.t]
	if not SpaceGrid.WallDoorHost(hdef) then return nil end
	if f.up:Dot(host.ang:Up()) < 0.99 then return nil end
	-- (a small thing beside a mount there would hang in the doorway)
	for _, l in pairs(host.links) do
		local g = l.loose and st.parts[l[1]] and st.parts[l[1]].ports[l[2]]
		if g then
			local q = g.pos - f.pos
			if math.abs(q:Dot(f.dir)) < 2 and math.abs(q:Dot(right)) < t.w / 2 and math.abs(q:Dot(f.up)) < t.h / 2 then return nil end
		end
	end
	-- the deck inside runs on at the opening's foot: a box of the host whose top lies a wall's thickness above it
	local q = WorldToLocal(f.pos - f.up * (t.h / 2) + f.dir * (WALL_T + 8), angle_zero, host.pos, host.ang)
	for _, b in ipairs(hdef.boxes or {}) do
		local a, z = b[1], b[2]
		if math.abs(math.max(a.z, z.z) - (q.z + WALL_T)) < 1 and q.x > math.min(a.x, z.x) and q.x < math.max(a.x, z.x)
			and q.y > math.min(a.y, z.y) and q.y < math.max(a.y, z.y) then
			return host, cells
		end
	end
	return nil
end

local function linkWall(op, oi, host, cells)
	op.links[oi] = { host.id, cells[1], wall = true }
	for _, h in ipairs(cells) do host.links[h] = { op.id, oi, wall = true } end
end

-- after a part is added (StateAdd): its free openings onto the walls of other parts, and the free openings of other
-- parts onto its own walls - the same whichever of the two came first (saves, copies and the clients add in any order)
function SpaceGrid.LinkWallDoors(st, part)
	for i, f in ipairs(part.ports) do
		if not part.links[i] and WALL_DOOR[f.type] then
			local host, cells = wallCells(st, f, part.id)
			if host then linkWall(part, i, host, cells) end
		end
	end
	if not SpaceGrid.WallDoorHost(SpaceGrid.Parts[part.t]) then return end
	local up = part.ang:Up()
	for i, g in ipairs(part.ports) do
		if g.type == "H" and not part.links[i] and math.abs(g.dir:Dot(up)) < 0.01 then
			local right = g.dir:Cross(up)
			for dx = -192, 192, 64 do
				for dz = -64, 64, 64 do
					for _, o in ipairs(st.map[portKey(g.pos + right * dx + up * dz)] or {}) do
						local op = st.parts[o[1]]
						local f = op and op ~= part and not op.links[o[2]] and op.ports[o[2]]
						if f and WALL_DOOR[f.type] and f.dir:Dot(g.dir) < -0.99 then
							local host, cells = wallCells(st, f, op.id)
							if host == part then linkWall(op, o[2], host, cells) end
						end
					end
				end
			end
		end
	end
end

-- Small things stand anywhere on a wall, a roof or a deck, not only on its mounts (one every 128 units): on a grid of 32
-- round each mount. Such a part's link names the mount's part and a name of its own there ("m<id>:<port>"), so the mount
-- itself stays free. What works through the hull, and what goes on from cell to cell (catwalks, pipes, plates), keeps to
-- the mounts.
local FINE = 32
local GRIDBOUND = { "^o_pod", "^o_boarding$", "^o_arm$", "^o_hatch$", "^o_lance_", "^o_harpoon$", "^o_minelayer$", "^o_phasetube$", "^o_missiles$",
	"^o_ring$", "^o_catwalk$", "^o_ridge$", "^o_slope$", "^o_pipes$", "^o_plate$", "^o_ladder$", "^o_tower" }
function SpaceGrid.MayStandLoose(def)
	if not def then return false end
	if def.loose == nil then
		local ok = def.class == "O" and def.ports[1] ~= nil and not def.set and not SpaceGrid.IsStepPart(def)
		for _, p in ipairs(def.ports) do if p.type ~= "H" then ok = false end end
		for _, pat in ipairs(GRIDBOUND) do if (def.id or ""):find(pat) then ok = false end end
		def.loose = ok
	end
	return def.loose
end
local function looseHost(def) return def and def.class ~= "O" and def.class ~= "X" end

-- the mount whose cell a frame (hull space: pos, dir out of the small part) stands on: part, port number - or nil
local function looseAt(st, f, self)
	local right = f.dir:Cross(f.up)
	local best, bi, bd
	for i = -64, 64, FINE do
		for j = -64, 64, FINE do
			for _, o in ipairs(st.map[portKey(f.pos + right * i + f.up * j)] or {}) do
				local op = st.parts[o[1]]
				local g = op and op.id ~= self and op.ports[o[2]]
				if g and g.type == "H" and g.dir:Dot(f.dir) < -0.99 and math.abs((g.pos - f.pos):Dot(f.dir)) < 1.5 and looseHost(SpaceGrid.Parts[op.t])
					and not (op.links[o[2]] and op.links[o[2]].wall) then
					local d = i * i + j * j
					if not bd or d < bd or (d == bd and op.id < best.id) then best, bi, bd = op, o[2], d end
				end
			end
		end
	end
	return best, bi
end

-- after a part is added (StateAdd): it stands beside a mount, or it is what small parts wait for that came before it
function SpaceGrid.LinkLoose(st, part)
	local function try(p)
		local all = true
		for i, f in ipairs(p.ports) do
			if not p.links[i] then
				local host = looseAt(st, f, p.id)
				if host then
					local name = "m" .. p.id .. ":" .. i
					p.links[i] = { host.id, name, loose = true }
					host.links[name] = { p.id, i, loose = true }
				else
					all = false
				end
			end
		end
		return all
	end
	local def = SpaceGrid.Parts[part.t]
	if SpaceGrid.MayStandLoose(def) then
		if not try(part) then st.loose = st.loose or {} st.loose[part.id] = part end
	elseif looseHost(def) and st.loose then
		for id, p in pairs(st.loose) do if try(p) then st.loose[id] = nil end end
	end
end

-- where a small part would stand for the place aimed at (hull space): the mount's part, its port and the place - or nil
function SpaceGrid.LoosePlace(st, def, own, hit)
	if not SpaceGrid.MayStandLoose(def) then return nil end
	local best, bi, bat, bd
	for _, p in pairs(st.parts) do
		if looseHost(SpaceGrid.Parts[p.t]) and hit.x > p.mn.x - 12 and hit.x < p.mx.x + 12 and hit.y > p.mn.y - 12 and hit.y < p.mx.y + 12 and hit.z > p.mn.z - 12 and hit.z < p.mx.z + 12 then
			for i, g in ipairs(p.ports) do
				if g.type == "H" and not (p.links[i] and p.links[i].wall) then
					local q, right = hit - g.pos, g.dir:Cross(g.up)
					local h, u, v = math.abs(q:Dot(g.dir)), q:Dot(right), q:Dot(g.up)
					if h < 6 and math.abs(u) <= 65 and math.abs(v) <= 65 then
						local d = h * 100 + u * u + v * v
						if not bd or d < bd then
							best, bi, bd = p, i, d
							bat = g.pos + right * (math.Round(u / FINE) * FINE) + g.up * (math.Round(v / FINE) * FINE)
						end
					end
				end
			end
		end
	end
	return best, bi, bat
end

-- the doorways cut into a part's walls, in the part's own space: { { c = the opening's middle on the wall's outer
-- face, n = out of the wall, u = up, s = along the wall, hw / hh = half width / half height of the way through }, ...,
-- sig = the same text for the same doorways } - or nil
function SpaceGrid.PartWallDoors(st, part)
	local seen, out
	for i, l in pairs(part.links) do
		local g = l.wall and part.ports[i]
		if g and g.type == "H" then
			local key = l[1] .. ":" .. l[2]
			seen = seen or {}
			if not seen[key] then
				seen[key] = true
				local op = st.parts[l[1]]
				local f = op and op.ports[l[2]]
				local t = f and SpaceGrid.PortTypes[f.type]
				if t then
					local c = WorldToLocal(f.pos, angle_zero, part.pos, part.ang)
					local n = WorldToLocal(-f.dir, angle_zero, vector_origin, part.ang)
					local u = WorldToLocal(f.up, angle_zero, vector_origin, part.ang)
					n, u = snapPos(n), snapPos(u)
					out = out or {}
					out[#out + 1] = { c = snapPos(c), n = n, u = u, s = n:Cross(u), hw = t.w / 2 - WALL_T, hh = t.h / 2 - WALL_T }
				end
			end
		end
	end
	out = SpaceGrid.PartHatches(st, part, out)   -- (and the hatches over stairs in its ceiling or floor: below)
	local fit = SpaceGrid.PartFittings(st, part)   -- (what the ship adds to stairs and landings: sh_steps.lua)
	if fit and not out then return { fit = fit, sig = fit.sig } end
	if not out then return nil end
	local function k(d)
		return string.format("%d,%d,%d/%d,%d,%d/%d,%d", d.c.x, d.c.y, d.c.z, d.n.x, d.n.y, d.n.z, d.hw, d.hh)
			.. (d.hatch and string.format("/%d,%d,%d,%d%s", d.u.x, d.u.y, d.u.z, d.hatch, d.frame and "f" or "") or "")
	end
	table.sort(out, function(a, b) return k(a) < k(b) end)
	local sig = {}
	for i, d in ipairs(out) do sig[i] = k(d) end
	out.sig = table.concat(sig, ";") .. (fit and fit.sig or "")
	out.fit = fit
	return out
end

-- the box a doorway takes out of its wall (part space: mins, maxs): from `out` units outside the wall's face to
-- `depth` units in
function SpaceGrid.WallDoorBox(d, out, depth)
	local mn, mx = Vector(math.huge, math.huge, math.huge), Vector(-math.huge, -math.huge, -math.huge)
	for _, a in ipairs({ out, -depth }) do
		for _, b in ipairs({ -d.hw, d.hw }) do
			for _, e in ipairs({ -d.hh, d.hh }) do
				local v = d.c + d.n * a + d.s * b + d.u * e
				mn.x, mn.y, mn.z = math.min(mn.x, v.x), math.min(mn.y, v.y), math.min(mn.z, v.z)
				mx.x, mx.y, mx.z = math.max(mx.x, v.x), math.max(mx.y, v.y), math.max(mx.z, v.z)
			end
		end
	end
	return mn, mx
end

-- ---------------------------------------------------------------------------------------------------------------
-- Hatches over free-standing stairs. Stairs set in a room whose ceiling is one deck (two for the double ones) above
-- their foot lead up through it: the ceiling opens over the climb, and the floor of what is built above it, framed in
-- gold (cl_mesh.lua). Nothing is stored: a hatch follows from where the stairs stand, and is gone with them. Where
-- nothing is built above, it leads onto the roof and a force field lies in it that holds the air and lets people
-- through (sv_doors.lua).
-- Stairs set under a ship lead up into it the same way: only the floor over them opens, a field lies in it (`under`).
-- STAIRS: x0, x1 = the hatch along the climb (part space; from where a head would meet the ceiling to behind the top
-- platform), y0, y1 = its sides, f = the space under it that has to be free (x0, y0, x1, y1), rise = how high they lead
-- (127 and 255, not whole decks: the mounts on a deck lie 1 over it)
local STAIRS = {
	o_stairs = { x0 = -36, x1 = 184, y0 = -50, y1 = 50, f = { -64, -48, 184, 48 }, rise = 127 },
	o_stairs2 = { x0 = 220, x1 = 440, y0 = -50, y1 = 50, f = { -64, -48, 440, 48 }, rise = 255 },
	o_spiral = { x0 = -42, x1 = 184, y0 = -42, y1 = 120, f = { -38, -38, 184, 168 }, rise = 127 },
}
SpaceGrid.HATCH_RAIL = 36   -- the railing round a hatch in the room above, over its deck (drawn: cl_mesh.lua; solid: StateCollision)
SpaceGrid.HatchStairs = STAIRS

-- can the part's floor and ceiling be opened: a plain room of boxes (no lift, ladder, staircase, dome, no round part)
function SpaceGrid.HatchHost(def)
	if not def then return false end
	if def.hatchHost == nil then
		local id, ok = def.id or "", false
		if def.family == "hull" and not def.bounds and def.rooms and def.rooms[1] and not SpaceGrid.IsPlug(id) then
			ok = true
			for _, no in ipairs({ "lift", "ladder", "stair", "spiral", "dome", "round", "engine", "nose" }) do
				if string.find(id, no, 1, true) then ok = false end
			end
		end
		def.hatchHost = ok
	end
	return def.hatchHost
end

-- does the box lo..hi (hull space), as far as it lies in part o, stay in one of its rooms? Past a room's side it may
-- reach the wall's thickness where the part is open to that side.
local function boxInRoom(o, lo, hi)
	local def = SpaceGrid.Parts[o.t]
	local ax, ay, bx, by = math.max(lo.x, o.mn.x), math.max(lo.y, o.mn.y), math.min(hi.x, o.mx.x), math.min(hi.y, o.mx.y)
	-- (a pillar, a table, a console standing in the way)
	for _, b in ipairs(def.boxes or {}) do
		local u, v = boxBounds(b[1], b[2], o.pos, o.ang)
		if u.x < bx - 2 and v.x > ax + 2 and u.y < by - 2 and v.y > ay + 2 and u.z < hi.z - 2 and v.z > lo.z + 2 then return false end
	end
	local function open(dx, dy, a0, a1)
		for _, f in ipairs(o.ports) do
			local t = SpaceGrid.PortTypes[f.type]
			if t and not t.mount and f.dir.x * dx + f.dir.y * dy > 0.9 then
				local c = dx ~= 0 and f.pos.y or f.pos.x
				if a0 > c - t.w / 2 + 7 and a1 < c + t.w / 2 - 7 then return true end
			end
		end
		return false
	end
	for _, r in ipairs(def.rooms) do
		local a, b = boxBounds(r[1], r[2], o.pos, o.ang)
		if ax > a.x - 8.5 and bx < b.x + 8.5 and ay > a.y - 8.5 and by < b.y + 8.5 and lo.z > a.z - 2 and hi.z < b.z + 2
			and (ax > a.x - 0.5 or open(-1, 0, ay, by)) and (bx < b.x + 0.5 or open(1, 0, ay, by))
			and (ay > a.y - 0.5 or open(0, -1, ax, bx)) and (by < b.y + 0.5 or open(0, 1, ax, bx)) then
			return true
		end
	end
	return false
end

-- the hatch's box (hull space, from the ceiling's lower face to the next deck), and the stairs' foot below it
local function hatchBox(typ, pos, ang)
	local s = STAIRS[typ]
	local mn, mx = boxBounds(Vector(s.x0, s.y0, s.rise - 2 * WALL_T), Vector(s.x1, s.y1, s.rise), pos, ang)
	local fn, fx = boxBounds(Vector(s.f[1], s.f[2], 2), Vector(s.f[3], s.f[4], s.rise - 2 * WALL_T - 1), pos, ang)
	return mn, mx, fn, fx
end

-- may a thing that stands inside (its box mn..mx, hull space) and part o share their space: what of it is in o lies in
-- the free space of one of its rooms
function SpaceGrid.RoomThrough(mn, mx, o)
	if not SpaceGrid.HatchHost(SpaceGrid.Parts[o.t]) then return false end
	return boxInRoom(o, Vector(mn.x + 1, mn.y + 1, math.max(mn.z + 2, o.mn.z)), Vector(mx.x - 1, mx.y - 1, math.min(mx.z - 1, o.mx.z)))
end

-- may stairs (typ at pos, ang) and part o share their space: o is a room under the hatch or one over it, and what of
-- the stairs is in it keeps clear of its walls
function SpaceGrid.StairsThrough(typ, pos, ang, o)
	if not STAIRS[typ] or not SpaceGrid.HatchHost(SpaceGrid.Parts[o.t]) then return false end
	local mn, mx, fn, fx = hatchBox(typ, pos, ang)
	if math.abs(o.mn.z - (mn.z + WALL_T)) < 1 then
		return boxInRoom(o, Vector(mn.x, mn.y, mx.z + 1), Vector(mx.x, mx.y, mx.z + 40))
	end
	return boxInRoom(o, fn, fx)
end

-- the parts of a hull a hatch goes through, or nil when these stairs need none (no ceiling over them) or it has no
-- place there: below = the rooms whose ceiling it opens, above = those whose floor; open = some of it leads outside
local function hatchAt(st, typ, pos, ang)
	local mn, mx, fn, fx = hatchBox(typ, pos, ang)
	local near = {}
	for _, o in pairs(st.parts) do
		if not STAIRS[o.t] and o.mn.x < fx.x and o.mx.x > fn.x and o.mn.y < mx.y and o.mx.y > mn.y and o.mn.z < mx.z + 1 and o.mx.z > fn.z and SpaceGrid.HatchHost(SpaceGrid.Parts[o.t]) then
			near[#near + 1] = o
		end
	end
	local h = { mn = mn, mx = mx, below = {}, above = {}, open = false }
	local function cover(list, seen, x, y, z)
		for _, o in ipairs(near) do
			if x > o.mn.x and x < o.mx.x and y > o.mn.y and y < o.mx.y and z > o.mn.z and z < o.mx.z then
				local q = WorldToLocal(Vector(x, y, z), angle_zero, o.pos, o.ang)
				for _, b in ipairs(SpaceGrid.Parts[o.t].boxes or {}) do
					if q.x > math.min(b[1].x, b[2].x) and q.x < math.max(b[1].x, b[2].x) and q.y > math.min(b[1].y, b[2].y) and q.y < math.max(b[1].y, b[2].y)
						and q.z > math.min(b[1].z, b[2].z) and q.z < math.max(b[1].z, b[2].z) then
						if not seen[o.id] then seen[o.id] = true; list[#list + 1] = o end
						return true
					end
				end
			end
		end
		return false
	end
	local sb, sa = {}, {}
	local all, nb, na = 0, 0, 0
	for i = 0, 4 do
		for j = 0, 2 do
			local x, y = Lerp(i / 4, mn.x + 3, mx.x - 3), Lerp(j / 2, mn.y + 3, mx.y - 3)
			all = all + 1
			if cover(h.below, sb, x, y, mn.z + WALL_T / 2) then nb = nb + 1 end
			if cover(h.above, sa, x, y, mx.z - WALL_T / 2) then na = na + 1 end
		end
	end
	if nb < all then
		-- (nothing over their climb but a floor of the ship: they lead up into it from outside)
		if nb > 0 or na < all then return nil end
		h.under, h.open = true, true
		return h
	end
	if na < all then h.open = true end
	-- (the foot, too, stands in those rooms: not through a wall, not out of an open end)
	for _, x in ipairs({ fn.x + 1, fx.x - 1 }) do
		for _, y in ipairs({ fn.y + 1, fx.y - 1 }) do
			local ok = false
			for _, o in ipairs(near) do
				if x > o.mn.x and x < o.mx.x and y > o.mn.y and y < o.mx.y and math.abs(o.mx.z - (mn.z + WALL_T)) < 1 then ok = true break end
			end
			if not ok then return nil end
		end
	end
	return h
end
SpaceGrid.HatchAt = hatchAt

-- all hatches of a hull, found again only after a part came or went: { list = { hatch (hatchAt) + stairs = the part,
-- u = the way the stairs climb }, ... }, of = { [part id] = { hatch, ... } } }
local NONE = { list = {}, of = {} }
-- do these stairs fit the ship's decks there: where a floor or a ceiling lies over their climb a whole hatch opens in it
function SpaceGrid.StairsFit(st, typ, pos, ang)
	if not STAIRS[typ] then return true end
	local mn, mx = hatchBox(typ, pos, ang)
	for _, o in pairs(st.parts) do
		if o.mn.x < mx.x - 2 and o.mx.x > mn.x + 2 and o.mn.y < mx.y - 2 and o.mx.y > mn.y + 2 and SpaceGrid.HatchHost(SpaceGrid.Parts[o.t])
			and (math.abs(o.mx.z - mn.z - WALL_T) < 1 or math.abs(o.mn.z - mn.z - WALL_T) < 1) then
			return hatchAt(st, typ, pos, ang) ~= nil
		end
	end
	return true
end

function SpaceGrid.StateHatches(st)
	if not next(st.stairs or NONE.list) then return NONE end
	local c = st.hatches
	if c and c.rev == st.rev then return c end
	c = { rev = st.rev, list = {}, of = {} }
	st.hatches = c
	for _, p in SortedPairs(st.stairs) do
		local h = p.ang:Up().z > 0.99 and hatchAt(st, p.t, p.pos, p.ang)
		if h then
			h.stairs, h.u = p, snapPos(p.ang:Forward())
			c.list[#c.list + 1] = h
			for _, l in ipairs({ h.below, h.above }) do
				for _, o in ipairs(l) do
					c.of[o.id] = c.of[o.id] or {}
					table.insert(c.of[o.id], h)
				end
			end
		end
	end
	return c
end

-- the hatches of a part as openings in its ceiling or floor, in the way PartWallDoors gives doorways (added to `out`)
function SpaceGrid.PartHatches(st, part, out)
	for _, h in ipairs(SpaceGrid.StateHatches(st).of[part.id] or {}) do
		local up = math.abs(part.mx.z - (h.mn.z + WALL_T)) < 1
		local c = (h.mn + h.mx) / 2
		c.z = h.mn.z + WALL_T
		local n = Vector(0, 0, up and 1 or -1)
		local along = math.abs(h.u.x) > 0.5
		n = snapPos(WorldToLocal(n, angle_zero, vector_origin, part.ang))
		local u = snapPos(WorldToLocal(h.u, angle_zero, vector_origin, part.ang))
		out = out or {}
		out[#out + 1] = { c = snapPos(WorldToLocal(c, angle_zero, part.pos, part.ang)), n = n, u = u, s = n:Cross(u),
			hw = (along and h.mx.y - h.mn.y or h.mx.x - h.mn.x) / 2, hh = (along and h.mx.x - h.mn.x or h.mx.y - h.mn.y) / 2,
			hatch = h.under and 3 or h.open and 2 or 1, frame = up and h.below[1] == part or h.under and h.above[1] == part }
	end
	return out
end

-- Where a part goes with its opening `own` on the wall aimed at (hitLocal, hull space): on the free wall cell aimed
-- at and its neighbours, so that the opening covers the spot (its foot on a deck; aimed too high: the deck below).
-- Returns pos, ang, host - nil when no wall cell is aimed at - or nil, why (, pos, ang) when nothing fits there.
function SpaceGrid.WallDoorPlacement(st, typ, own, hitLocal)
	local def = SpaceGrid.Parts[typ]
	local p = def and def.ports[own]
	local t = p and WALL_DOOR[p.type] and SpaceGrid.PortTypes[p.type]
	if not t then return nil end
	local h = hitLocal
	local bp, bi, bd
	for _, o in pairs(st.parts) do
		if h.x > o.mn.x - 16 and h.x < o.mx.x + 16 and h.y > o.mn.y - 16 and h.y < o.mx.y + 16 and h.z > o.mn.z - 16 and h.z < o.mx.z + 16
			and SpaceGrid.WallDoorHost(SpaceGrid.Parts[o.t]) then
			local up = o.ang:Up()
			for i, g in ipairs(o.ports) do
				if g.type == "H" and not o.links[i] and math.abs(g.dir:Dot(up)) < 0.01 then
					local off = h - g.pos
					local dn = off:Dot(g.dir)
					if dn > -(WALL_T + 8) and dn < 6 and math.abs(off:Dot(g.dir:Cross(up))) <= 64.5 and math.abs(off:Dot(up)) <= 64.5
						and (not bd or math.abs(dn) < bd) then
						bp, bi, bd = o, i, math.abs(dn)
					end
				end
			end
		end
	end
	if not bp then return nil end
	local g, up = bp.ports[bi], bp.ang:Up()
	local fdir = -g.dir
	local right = fdir:Cross(up)
	local nw, nh = math.Round(t.w / 128), math.Round(t.h / 128)
	local best, bestD, inAim
	for a = -(nw - 1), 0 do
		for b = -(nh - 1) - 3, 0 do
			local c = g.pos + right * ((a + (nw - 1) / 2) * 128) + up * ((b + (nh - 1) / 2) * 128)
			if wallCells(st, { pos = c, dir = fdir, up = up, type = p.type }) then
				local covers = b >= -(nh - 1)
				local d = c:DistToSqr(h)
				if not best or (covers and not inAim) or (covers == inAim and d < bestD) then best, bestD, inAim = c, d, covers end
			end
		end
	end
	if not best then return nil, "no room" end
	local pos, ang = SpaceGrid.Mate(def, own, best, g.dir, up, 0)
	pos, ang = snapPos(pos), snap90(ang)
	if SpaceGrid.StateOverlap(st, def, pos, ang) then return nil, "no room", pos, ang end
	return pos, ang, bp
end

-- the groups of parts that hang together through joined ports: { { pid, pid, ... }, ... } (biggest first)
function SpaceGrid.StateIslands(st)
	local seen, out = {}, {}
	for pid in pairs(st.parts) do
		if not seen[pid] then
			local group, queue, head = {}, { pid }, 1
			seen[pid] = true
			while head <= #queue do
				local p = st.parts[queue[head]]; head = head + 1
				group[#group + 1] = p.id
				for _, l in pairs(p.links) do
					if not seen[l[1]] and st.parts[l[1]] then seen[l[1]] = true; queue[#queue + 1] = l[1] end
				end
				for _, id in ipairs(SpaceGrid.StateSteps(st).near[p.id] or {}) do   -- (stairs at an opening, sh_steps.lua)
					if not seen[id] and st.parts[id] then seen[id] = true; queue[#queue + 1] = id end
				end
			end
			out[#out + 1] = group
		end
	end
	table.sort(out, function(a, b) return #a > #b end)
	return out
end

-- Boxes that continue each other (same cross-section, touching or overlapping along one axis) become one box: a row of
-- corridor floors is one long plate, a deck of them one slab. The body covers exactly the same space with far fewer
-- pieces. Why: the game's physics rebuilds the whole body on every change (82 ms at 512 pieces), and the game crashed by
-- chance when a hull of more than 1000 pieces was unfrozen - SBEP never had a body above 91 pieces. boxes: { x0,
-- y0, z0, x1, y1, z1 } in whole raster steps. The result does not depend on the order of the input.
local RASTER = 8
SpaceGrid.CollisionRaster = RASTER
local AXES = { { 1, 2, 3 }, { 2, 3, 1 }, { 3, 1, 2 } }
function SpaceGrid.MergeBoxes(boxes)
	local changed, pass = true, 0
	while changed and pass < 8 do
		changed, pass = false, pass + 1
		for _, ax in ipairs(AXES) do
			local a, b, c = ax[1], ax[2], ax[3]
			local groups, order = {}, {}
			for _, bx in ipairs(boxes) do
				local key = bx[b] .. "," .. bx[b + 3] .. "," .. bx[c] .. "," .. bx[c + 3]
				local g = groups[key]
				if not g then
					g = {}
					groups[key] = g
					order[#order + 1] = g
				end
				g[#g + 1] = bx
			end
			local out, n = {}, 0
			for _, g in ipairs(order) do
				if #g > 1 then table.sort(g, function(p, r) return p[a] < r[a] end) end
				local cur = g[1]
				for i = 2, #g do
					local nx = g[i]
					if nx[a] <= cur[a + 3] then
						if nx[a + 3] > cur[a + 3] then cur[a + 3] = nx[a + 3] end
						changed = true
					else
						n = n + 1
						out[n] = cur
						cur = nx
					end
				end
				n = n + 1
				out[n] = cur
			end
			boxes = out
		end
	end
	return boxes
end

-- Closed by default. Every opening of a ship that nothing is joined to is shut by an end wall: the end cap of its
-- size stands there by itself - drawn, solid, airtight. Joining a part there takes it away. The build tool's Reload
-- on a wall opens that end for good (st.open, by the opening's place), Reload aimed at the opening shuts it again.
-- No wall where a door of the part already closes the way (the outer side of a doorway, an airlock, a gate: a way
-- in). Where another part is in the way the wall stands inside the opening (InnerCap). Switch: spacegrid_closedends 0
-- (server) - ends stay open as they were before.
SpaceGrid.EndCap = { S = "s_cap", M = "m_cap", L = "l_cap", XL = "xl_cap", XXL = "xxl_cap", XXXL = "xxxl_cap", C = "c_cap", V = "s_cap", U = "s_cap", W = "l_cap", G = "l_cap" }
-- the wall that stands inside the opening, for an end with something right before it (such an end stayed open, the room
-- let its air out and one saw out past the part in the way)
SpaceGrid.InnerCap = { S = "s_capin", M = "m_capin", L = "l_capin", XL = "xl_capin", XXL = "xxl_capin", XXXL = "xxxl_capin", C = "c_capin", V = "s_capin", U = "s_capin", W = "l_capin", G = "l_capin" }
local cvClosed = CreateConVar("spacegrid_closedends", "1", bit.bor(FCVAR_ARCHIVE, FCVAR_REPLICATED, FCVAR_NOTIFY), "SpaceGrid: every open end of a ship is shut by a wall by itself (1) or stays open (0)")
SpaceGrid.PortKey = portKey
-- the outside parts that may also stand on the deck inside a room (on its inside mounts)
SpaceGrid.InsideParts = { o_crate = true, o_tank = true, o_stairs = true, o_stairs2 = true, o_spiral = true, o_landing = true }
-- Everything else that is set on a wall or a roof may stand on a deck inside too, where the room is big enough for it
-- (a lamp, an antenna, a gun, a truss in a hall) - not what works through the hull or leaves it
local OUTSIDE = { "^o_leg", "^o_skid$", "^o_pod", "^o_boarding$", "^o_arm$", "^o_hatch$", "^o_lance_", "^o_harpoon$", "^o_minelayer$", "^o_phasetube$", "^o_missiles$",
	"^o_nacelle", "^o_ring$", "^o_thruster$", "^o_intake$" }
function SpaceGrid.MayStandInside(def)
	if def.inroom == nil then
		def.inroom = SpaceGrid.InsideParts[def.id or ""] == true
		if not def.inroom and def.ports[1] and not def.set then
			def.inroom = true
			for _, p in ipairs(def.ports) do if not SpaceGrid.IsMount(p.type) then def.inroom = false end end
			for _, pat in ipairs(OUTSIDE) do if (def.id or ""):find(pat) then def.inroom = false end end
		end
	end
	return def.inroom
end
-- parts that stand only on a floor or a roof (a mount facing up), never sideways on a wall or under a hull
SpaceGrid.UprightParts = { o_stairs = true, o_stairs2 = true, o_spiral = true, o_landing = true }

-- does a port (part space) lie behind one of the part's doors, seen from the part's middle?
local function behindDoor(def, p)
	local list = def.doors or (def.door and { def.door })
	if not list then return false end
	local mid = (def.mins + def.maxs) / 2
	for _, d in ipairs(list) do
		local a = Angle(0, d.yaw or 0, 0)
		local n, t = a:Forward(), a:Right()
		local sp, sm = (p.pos - d.pos):Dot(n), (mid - d.pos):Dot(n)
		if math.abs(sp) > 2 and math.abs((p.pos - d.pos):Dot(t)) <= (d.w or 64) / 2 + 40 and (math.abs(sm) < 2 or (sp > 0) ~= (sm > 0)) then return true end
	end
	return false
end

-- does this opening of a ship stand open: opened by hand, or a bare end while the ends get no walls (spacegrid_closedends 0)?
function SpaceGrid.PortBare(st, part, i)
	local f = part.ports[i]
	if part.links[i] or not f then return false end
	local key = portKey(f.pos)
	if st.open and st.open[key] then return true end
	local def = SpaceGrid.Parts[part.t]
	if cvClosed:GetBool() or def.noends or not SpaceGrid.EndCap[f.type] or st.ends and st.ends[key] then return false end
	local here = st.map[key]
	return not (here and #here > 1) and not behindDoor(def, def.ports[i])
end

-- the end walls of a hull: key (SpaceGrid.PortKey of the opening) -> { t = the cap's part id, pos, ang (hull space),
-- part, port }. Kept in st.ends (the body, the air and the drawing all read it).
-- Walls in joints (two Gate Halls joined at the big opening and at the corridors - the big opening shall be shut,
-- the corridors stay the way through). A plug (end cap, glass or force-field plug) set into a joint is kept in
-- st.open as "<key>=<plug id>" - so it is saved, copied and sent with the opened ends, nothing new on the way -
-- and stands in st.ends like an end wall, with joint = true: on the part of the joint with the lower id,
-- reaching into the other one by its own thickness.
function SpaceGrid.JointSeals(st)
	local out = {}
	for k in pairs(st.open or {}) do
		local key, cap = string.match(k, "^(.-)=(.+)$")
		if key then out[key] = cap end
	end
	return out
end

-- the carrier of a joint: the joined port at that place on the part with the lowest id (part, port number)
local function jointAt(st, key)
	local bp, bi
	for _, o in ipairs(st.map[key] or {}) do
		local p = st.parts[o[1]]
		-- (a mount is never the carrier: a doorway in a wall is carried by its opening)
		if p and p.links[o[2]] and not SpaceGrid.IsMount(p.ports[o[2]].type) and (not bp or p.id < bp.id) then bp, bi = p, o[2] end
	end
	return bp, bi
end
SpaceGrid.StateJointAt = jointAt

-- may this part go into a joint as its wall: a plug of the joint's size
function SpaceGrid.IsPlug(id)
	return id ~= nil and (string.find(id, "_cap$") or string.find(id, "_glasscap$") or string.find(id, "_fieldcap$")
		or string.find(id, "_shuttercap$") or string.find(id, "_blastcap$") or string.find(id, "_jawscap$") or string.find(id, "_autocap$") or string.find(id, "_rampcap$")) ~= nil   -- (the flat hangar doors)
end

-- parts that are an open frame, not a hull: a room joined to one is shut by a wall inside its opening (a corridor with a
-- lance on its end was open to space beside the barrel, and counted as airtight)
SpaceGrid.OpenFrames = { o_lance_cap = true, o_lance_barrel = true, o_lance_emitter = true }
function SpaceGrid.StateEnds(st)
	local ends = {}
	st.ends = ends
	for key, cap in pairs(SpaceGrid.JointSeals(st)) do
		local cdef = SpaceGrid.Parts[cap]
		local bp, bi = jointAt(st, key)
		local f = bp and bp.ports[bi]
		if cdef and f and cdef.ports[1] and cdef.ports[1].type == f.type then
			local pos, ang = SpaceGrid.Mate(cdef, 1, f.pos, f.dir, f.up, 0)
			ends[key] = { t = cap, pos = snapPos(pos), ang = snap90(ang), part = bp.id, port = bi, joint = true }
		end
	end
	-- a round stair tower joined to a square shaft: a plate shuts the four corners. It is no wall: kept under a key of its
	-- own, so the air goes through the joint and the tool passes it by (plate = true)
	local pdef = SpaceGrid.Parts.m_shaftplate
	for _, part in pairs(pdef and st.parts or {}) do
		if string.find(part.t, "^m_spiral_round") then
			for i, f in ipairs(part.ports) do
				local l = part.links[i]
				local o = l and f.type == "W" and st.parts[l[1]]
				if o and not string.find(o.t, "^m_spiral_round") then
					local pos, ang = SpaceGrid.Mate(pdef, 1, f.pos, f.dir, f.up, 0)
					ends["plate" .. portKey(f.pos)] = { t = "m_shaftplate", pos = snapPos(pos), ang = snap90(ang), part = part.id, port = i, plate = true }
				end
			end
		end
	end
	if not cvClosed:GetBool() then return ends end
	local open = st.open or {}
	local steps = SpaceGrid.StateSteps(st).at
	for _, part in pairs(st.parts) do
		local def = SpaceGrid.Parts[part.t]
		for i, f in ipairs(part.ports) do
			local cap = not part.links[i] and not def.noends and SpaceGrid.EndCap[f.type]   -- (noends: a force-field plug)
			local o = part.links[i] and not SpaceGrid.OpenFrames[part.t] and st.parts[part.links[i][1]]
			if o and SpaceGrid.OpenFrames[o.t] and SpaceGrid.InnerCap[f.type] then
				local key, w = portKey(f.pos), SpaceGrid.InnerCap[f.type]
				if not open[key] and not ends[key] and not behindDoor(def, def.ports[i]) then
					local pos, ang = SpaceGrid.Mate(SpaceGrid.Parts[w], 1, f.pos, f.dir, f.up, 0)
					ends[key] = { t = w, pos = snapPos(pos), ang = snap90(ang), part = part.id, port = i }
				end
			end
			local cdef = cap and SpaceGrid.Parts[cap]
			if cdef then
				local key = portKey(f.pos)
				local here = st.map[key]
				local fcap = steps[key] and SpaceGrid.StepField[f.type]
				if fcap and not open[key] and not behindDoor(def, def.ports[i]) then
					-- stairs or a landing stand at this end: a force field one walks through holds the air
					local pos, ang = SpaceGrid.Mate(SpaceGrid.Parts[fcap], 1, f.pos, f.dir, f.up, 0)
					ends[key] = { t = fcap, pos = snapPos(pos), ang = snap90(ang), part = part.id, port = i, step = true }
				elseif not open[key] and not behindDoor(def, def.ports[i]) then
					local pos, ang = SpaceGrid.Mate(cdef, 1, f.pos, f.dir, f.up, 0)
					pos, ang = snapPos(pos), snap90(ang)
					if (here and #here > 1) or SpaceGrid.StateOverlap(st, cdef, pos, ang, part) then
						-- something stands before it: the wall inside the opening. Two openings that meet and do not fit: one wall,
						-- in the bigger one (as big: in the part with the lower id - both sides of the net must agree)
						cap = SpaceGrid.InnerCap[f.type]
						cdef = SpaceGrid.Parts[cap]
						local e, pt = ends[key], SpaceGrid.PortTypes[f.type]
						local a = pt.w * pt.h
						if cdef and not (e and (e.joint or (e.area or 0) > a or e.area == a and e.part < part.id)) then
							pos, ang = SpaceGrid.Mate(cdef, 1, f.pos, f.dir, f.up, 0)
							ends[key] = { t = cap, pos = snapPos(pos), ang = snap90(ang), part = part.id, port = i, area = a }
						end
					else
						ends[key] = { t = cap, pos = pos, ang = ang, part = part.id, port = i }
					end
				end
			end
		end
	end
	return ends
end

-- Guard. The game's physics crashed by chance when a frozen body of more than 1000 pieces was set moving (seen at
-- 1001, 1216 and 2048 pieces, never at 513 or below). Merged bodies stay far below that (2197 corridor
-- cells = 200 pieces), but a very big, very mixed ship could get there. Above MaxPieces a hull stays frozen: it can
-- be built on, not moved (sv_hull.lua, cl_hull.lua and the entity ask SpaceGrid.TooBig).
-- The trace test of the small entities that ride on a ship and answer traces themselves (ENT:TestCollision of the
-- doors, fields, lifts, lamps, switches, nav boxes): their box mn..mx in the entity's space. A box that starts on or
-- in it - a player touching it, or one a door shut on - is stopped only going into it through the face he is
-- nearest to; every other way he goes free. (by a flat door's control panel he stuck and could not move - the plain
-- ray test said "hit at once" for every way out of a touch.)
local BOX_EPS = 0.5
local BOX_FACES = { { 1, -1 }, { 1, 1 }, { 2, -1 }, { 2, 1 }, { 3, -1 }, { 3, 1 } }
-- (measured in the game: for the box of a player `start` is his FEET, not the middle of the box. Taken for the
-- middle, everything was solid half a player too high and open half a player too low. Only the boxes of people are
-- lifted here, from a crouching player's up: a small one is a melee hit or the like, sent from its middle)
SpaceGrid.BoxFeet = 17
local boxHit
function SpaceGrid.BoxHit(ent, start, delta, isbox, extents, mn, mx)
	if not (isbox and extents and extents.z >= SpaceGrid.BoxFeet) then return boxHit(ent, start, delta, isbox, extents, mn, mx) end
	local lift = Vector(0, 0, extents.z)
	local h = boxHit(ent, start + lift, delta, isbox, extents, mn, mx)
	if h then h.HitPos = h.HitPos - lift end
	return h
end
function boxHit(ent, start, delta, isbox, extents, mn, mx)
	if isbox and extents then mn, mx = mn - extents, mx + extents end
	local pos, ang = ent:GetPos(), ent:GetAngles()
	local ls = WorldToLocal(start, angle_zero, pos, ang)
	if ls.x > mn.x - BOX_EPS and ls.x < mx.x + BOX_EPS and ls.y > mn.y - BOX_EPS and ls.y < mx.y + BOX_EPS and ls.z > mn.z - BOX_EPS and ls.z < mx.z + BOX_EPS then
		-- how deep in it a place is (0 or less: outside or on its face), and the face it is nearest to
		local function depth(q)
			local best, n = math.huge, nil
			for _, f in ipairs(BOX_FACES) do
				local d = f[2] < 0 and q[f[1]] - mn[f[1]] or mx[f[1]] - q[f[1]]
				if d < best then
					best = d
					n = Vector(0, 0, 0)
					n[f[1]] = f[2]
				end
			end
			return best, n
		end
		local d0, n = depth(ls)
		local ld = WorldToLocal(delta, angle_zero, vector_origin, ang)
		-- only a move that goes deeper in is stopped: one who stands right in the middle of a shut door goes out either
		-- way (the nearest face alone stopped him going out of the other one)
		local d1 = depth(ls + ld)
		if d1 <= math.max(d0, 0) + 0.01 then return nil end
		return { HitPos = start, Fraction = 0, Normal = LocalToWorld(n, angle_zero, vector_origin, ang) }
	end
	local hit, normal, frac = util.IntersectRayWithOBB(start, delta, pos, ang, mn, mx)
	if hit then return { HitPos = hit, Fraction = frac, Normal = normal } end
end

-- The same for a box that lies at a slope (a cargo ramp's leaf) and a player's upright box: exact, by every axis that can
-- part the two (separating axes). BoxHit with the player's size laid along the leaf's own axes gave the leaf a sharp ledge
-- of 17 units at both ends: on some slopes that was too high to step on, people stood before the ramp or went under it.
local SWEEP_GAP = 0.03125
function SpaceGrid.BoxSweep(ent, start, delta, extents, mn, mx)
	local pos, ang = ent:GetPos(), ent:GetAngles()
	local f, l, u = ang:Forward(), -ang:Right(), ang:Up()
	local h = (mx - mn) / 2
	local rel = start - LocalToWorld((mn + mx) / 2, angle_zero, pos, ang)
	if extents.z >= SpaceGrid.BoxFeet then rel.z = rel.z + extents.z end   -- (his feet are given, as in BoxHit)
	local own = { f, l, u }
	local world = { Vector(1, 0, 0), Vector(0, 1, 0), Vector(0, 0, 1) }
	local axes = { world[1], world[2], world[3], f, l, u }
	for i = 1, 3 do
		for k = 1, 3 do
			local c = own[i]:Cross(world[k])
			if c:LengthSqr() > 1e-4 then c:Normalize() axes[#axes + 1] = c end
		end
	end
	local t0, t1, normal, close = -math.huge, math.huge, nil, 0
	local d0, d1, out = math.huge, math.huge, nil     -- how deep in it he is now and would be, and the shortest way out
	for i = 1, #axes do
		local a = axes[i]
		local reach = math.abs(a.x) * extents.x + math.abs(a.y) * extents.y + math.abs(a.z) * extents.z
			+ math.abs(a:Dot(f)) * h.x + math.abs(a:Dot(l)) * h.y + math.abs(a:Dot(u)) * h.z
		local s, v = a:Dot(rel), a:Dot(delta)
		local p0, p1 = reach - math.abs(s), reach - math.abs(s + v)
		if p0 < d0 then d0, out = p0, s < 0 and -a or a end
		if p1 < d1 then d1 = p1 end
		if math.abs(v) < 1e-9 then
			if p0 <= 0 then return end
		else
			local e, x = (-reach - s) / v, (reach - s) / v
			if e > x then e, x = x, e end
			if e > t0 then t0, close, normal = e, math.abs(v), v > 0 and -a or a end
			if x < t1 then t1 = x end
		end
	end
	if d0 > 0 then
		-- (touching or in it: only a move that goes deeper in is stopped, as in BoxHit)
		if d1 <= d0 + 0.01 then return nil end
		return { HitPos = start, Fraction = 0, Normal = out }
	end
	if t0 >= t1 or t0 > 1 or t1 < 0 or not normal then return nil end
	t0 = math.max(t0 - SWEEP_GAP / close, 0)
	return { HitPos = start + delta * t0, Fraction = t0, Normal = normal }
end

-- (the cause was the physics' pair list of a moving body; a hull now follows its keel as a shadow and has no such
-- list - sv_keel.lua. The guard stays for very big ships, where building and drawing get slow.)
SpaceGrid.MaxPieces = SpaceGrid.MaxPieces or 4000
function SpaceGrid.TooBig(ent)
	return IsValid(ent) and ent.SpaceGridHull == true and (ent.SGPieces or 0) > SpaceGrid.MaxPieces
end

-- A body of many pieces is made without a single pair (stairs of several ships set into each other, R on an end wall:
-- the game crashed). While a body is made it is not frozen yet, and the physics lists every piece of it with every
-- piece of whatever moves around it - lists that are safe up to 32,767 pairs, then the game is gone (sv_crowd.lua; 306
-- pieces among 306 moving ones were enough). So the game is told that it touches nothing until it is frozen: then the
-- lists stay short. Its mass is set here too (server): SetMass on a frozen body sets it free for a moment, and in that
-- moment it was listed with everything around it - two big ships side by side, or a keel on a carrier of 1000 pieces.
-- Returns what PhysicsInitMultiConvex returns; the body is frozen.
function SpaceGrid.MakeBody(e, conv, mass)
	if SpaceGrid.MakeBodyPlain then   -- (the old way, for the tests)
		local ok = e:PhysicsInitMultiConvex(conv, "metal")
		local p = e:GetPhysicsObject()
		if IsValid(p) then p:EnableMotion(false) if mass then p:SetMass(mass) end end
		return ok
	end
	-- (the body it has until now may live on for a moment beside the new one, and nobody is asked about two bodies of the
	-- same thing: 330 old pieces with 340 new ones filled the list as well. Switched off it is met by nothing.)
	local last = e:GetPhysicsObject()
	if IsValid(last) and not SpaceGrid.MakeBodyKeepOld then last:EnableCollisions(false) end
	local had = e:GetCustomCollisionCheck()
	local was = SpaceGrid.Making
	SpaceGrid.Making = e   -- (for our own rules, which may be asked before this one: sv_keel.lua)
	hook.Add("ShouldCollide", "SpaceGrid.MakeBody", function(a, b) if a == e or b == e then return false end end)
	e:SetCustomCollisionCheck(true)
	local fine, ok = pcall(e.PhysicsInitMultiConvex, e, conv, "metal")
	local p = e:GetPhysicsObject()
	if IsValid(p) then
		p:EnableMotion(false)
		-- (with no collisions at all for that: the pieces of the map round it would be listed, hills triangle by triangle)
		if mass then p:EnableCollisions(false) p:SetMass(mass) p:EnableCollisions(true) end
	end
	hook.Remove("ShouldCollide", "SpaceGrid.MakeBody")
	SpaceGrid.Making = was
	e:SetCustomCollisionCheck(had)
	e:CollisionRulesChanged()
	if not fine then ErrorNoHalt("[SpaceGrid] " .. tostring(ok) .. "\n") return false end
	return ok
end

local function axisOnly(x, y, z)
	local ax, ay, az = math.abs(x), math.abs(y), math.abs(z)
	return (ax < 0.001 or ax > 0.999) and (ay < 0.001 or ay > 0.999) and (az < 0.001 or az > 0.999)
end

-- the boxes (raster numbers x0 y0 z0 x1 y1 z1) less the cut-outs: each box a cut-out reaches is split into the up to six
-- pieces round it (the openings a boarding tube cut into a wall, sv_breach.lua B.Cut: st.cuts, the same numbers)
local function cutBoxes(boxes, nb, cuts)
	for _, c in ipairs(cuts) do
		local out, n = {}, 0
		for i = 1, nb do
			local b = boxes[i]
			if b[1] >= c[4] or b[4] <= c[1] or b[2] >= c[5] or b[5] <= c[2] or b[3] >= c[6] or b[6] <= c[3] then
				n = n + 1
				out[n] = b
			else
				local x0, x1 = math.max(b[1], c[1]), math.min(b[4], c[4])
				local y0, y1 = math.max(b[2], c[2]), math.min(b[5], c[5])
				local pieces = {
					{ b[1], b[2], b[3], x0, b[5], b[6] }, { x1, b[2], b[3], b[4], b[5], b[6] },
					{ x0, b[2], b[3], x1, y0, b[6] }, { x0, y1, b[3], x1, b[5], b[6] },
					{ x0, y0, b[3], x1, y1, math.max(b[3], c[3]) }, { x0, y0, math.min(b[6], c[6]), x1, y1, b[6] },
				}
				for _, q in ipairs(pieces) do
					if q[4] > q[1] and q[5] > q[2] and q[6] > q[3] then
						n = n + 1
						out[n] = q
					end
				end
			end
		end
		boxes, nb = out, n
	end
	return boxes, nb
end

-- every collision piece of the hull as point lists in hull space, its bounds, its mass, and the number of pieces
-- before merging. SpaceGrid.MergeCollision = false keeps every part's own boxes (for measurements).
function SpaceGrid.StateCollision(st)
	local conv, n, mass, raw = {}, 0, 0, 0
	local boxes, nb = {}, 0
	local merge = SpaceGrid.MergeCollision ~= false
	local floor, min, max = math.floor, math.min, math.max
	local mn, mx = Vector(math.huge, math.huge, math.huge), Vector(-math.huge, -math.huge, -math.huge)
	for _, part in pairs(st.parts) do
		local def = SpaceGrid.Parts[part.t]
		local f, r, u = part.ang:Forward(), part.ang:Right(), part.ang:Up()
		local fx, fy, fz, rx, ry, rz, ux, uy, uz = f.x, f.y, f.z, r.x, r.y, r.z, u.x, u.y, u.z
		local px, py, pz = part.pos.x, part.pos.y, part.pos.z
		local first = 1
		-- (stairs and landings: legs and railings that are not there, and what the ship adds - sh_steps.lua)
		local fit = SpaceGrid.PartFittings(st, part)
		local function gone(k)
			for _, c in ipairs(fit and fit.cuts or {}) do
				local all = true
				for _, v in ipairs(def.convex[k]) do
					if v.x < c[1].x - 3 or v.x > c[2].x + 3 or v.y < c[1].y - 3 or v.y > c[2].y + 3 or v.z < c[1].z - 3 or v.z > c[2].z + 7 then all = false break end
				end
				if all then return true end
			end
			return false
		end
		for _, a in ipairs(fit and fit.adds or {}) do
			if a[4] then
				local lo, hi = boxBounds(a[2], a[3], part.pos, part.ang)
				n = n + 1
				conv[n] = boxPoints(lo, hi)
				mn.x, mn.y, mn.z = min(mn.x, lo.x), min(mn.y, lo.y), min(mn.z, lo.z)
				mx.x, mx.y, mx.z = max(mx.x, hi.x), max(mx.y, hi.y), max(mx.z, hi.z)
			end
		end
		-- a part that stands square in the hull (the normal case): its boxes stay boxes and can be merged
		if merge and not (fit and fit.cuts[1]) and def.boxes and axisOnly(fx, fy, fz) and axisOnly(rx, ry, rz) and axisOnly(ux, uy, uz) then
			for _, b in ipairs(def.boxes) do
				local p, q = b[1], b[2]
				local x0, y0, z0 = px + fx * p.x - rx * p.y + ux * p.z, py + fy * p.x - ry * p.y + uy * p.z, pz + fz * p.x - rz * p.y + uz * p.z
				local x1, y1, z1 = px + fx * q.x - rx * q.y + ux * q.z, py + fy * q.x - ry * q.y + uy * q.z, pz + fz * q.x - rz * q.y + uz * q.z
				nb = nb + 1
				boxes[nb] = {
					floor(min(x0, x1) * RASTER + 0.5), floor(min(y0, y1) * RASTER + 0.5), floor(min(z0, z1) * RASTER + 0.5),
					floor(max(x0, x1) * RASTER + 0.5), floor(max(y0, y1) * RASTER + 0.5), floor(max(z0, z1) * RASTER + 0.5),
				}
			end
			first = #def.boxes + 1
			raw = raw + #def.boxes
		end
		for k = first, #def.convex do
			if not (fit and gone(k)) then
				local out = {}
				for i, v in ipairs(def.convex[k]) do
					local x, y, z = v.x, v.y, v.z
					out[i] = Vector(px + fx * x - rx * y + ux * z, py + fy * x - ry * y + uy * z, pz + fz * x - rz * y + uz * z)
				end
				n = n + 1
				conv[n] = out
				raw = raw + 1
			end
		end
		mass = mass + def.mass
		mn.x, mn.y, mn.z = math.min(mn.x, part.mn.x), math.min(mn.y, part.mn.y), math.min(mn.z, part.mn.z)
		mx.x, mx.y, mx.z = math.max(mx.x, part.mx.x), math.max(mx.y, part.mx.y), math.max(mx.z, part.mx.z)
	end
	-- the end walls (StateEnds): their boxes are part of the body as a part's are
	for _, e in pairs(SpaceGrid.StateEnds(st)) do
		local def = SpaceGrid.Parts[e.t]
		local f, r, u = e.ang:Forward(), e.ang:Right(), e.ang:Up()
		for _, b in ipairs(def.boxes or {}) do
			local p, q = b[1], b[2]
			local a = e.pos + f * p.x - r * p.y + u * p.z
			local c = e.pos + f * q.x - r * q.y + u * q.z
			if merge then
				nb = nb + 1
				boxes[nb] = {
					floor(min(a.x, c.x) * RASTER + 0.5), floor(min(a.y, c.y) * RASTER + 0.5), floor(min(a.z, c.z) * RASTER + 0.5),
					floor(max(a.x, c.x) * RASTER + 0.5), floor(max(a.y, c.y) * RASTER + 0.5), floor(max(a.z, c.z) * RASTER + 0.5),
				}
			else
				n = n + 1
				conv[n] = boxPoints(Vector(min(a.x, c.x), min(a.y, c.y), min(a.z, c.z)), Vector(max(a.x, c.x), max(a.y, c.y), max(a.z, c.z)))
			end
			raw = raw + 1
		end
		for k = #(def.boxes or {}) + 1, #def.convex do   -- (the corner plate is made of slanted pieces, no boxes)
			local out = {}
			for i, v in ipairs(def.convex[k]) do out[i] = e.pos + f * v.x - r * v.y + u * v.z end
			n = n + 1
			conv[n] = out
			raw = raw + 1
		end
		local cmn, cmx = partBounds(def, e.pos, e.ang)
		mn.x, mn.y, mn.z = min(mn.x, cmn.x), min(mn.y, cmn.y), min(mn.z, cmn.z)
		mx.x, mx.y, mx.z = max(mx.x, cmx.x), max(mx.y, cmx.y), max(mx.z, cmx.z)
	end
	-- the doorways in walls (above) are cut out of the walls as the boarding tubes' openings are
	local cuts = st.cuts
	if nb > 0 then
		for _, part in pairs(st.parts) do
			local doors = SpaceGrid.PartWallDoors(st, part)
			if doors then
				if cuts == st.cuts then cuts = { unpack(st.cuts or {}) } end
				local f, r, u = part.ang:Forward(), part.ang:Right(), part.ang:Up()
				for _, d in ipairs(doors) do
					local a, b = SpaceGrid.WallDoorBox(d, 0, WALL_T + 0.5)
					local p = part.pos + f * a.x - r * a.y + u * a.z
					local q = part.pos + f * b.x - r * b.y + u * b.z
					cuts[#cuts + 1] = {
						floor(min(p.x, q.x) * RASTER + 0.5), floor(min(p.y, q.y) * RASTER + 0.5), floor(min(p.z, q.z) * RASTER + 0.5),
						floor(max(p.x, q.x) * RASTER + 0.5), floor(max(p.y, q.y) * RASTER + 0.5), floor(max(p.z, q.z) * RASTER + 0.5),
					}
				end
			end
		end
	end
	if nb > 0 and cuts and #cuts > 0 then boxes, nb = cutBoxes(boxes, nb, cuts) end
	-- the railing round a hatch over stairs, in the room above: its two sides and the end behind the climb
	for _, h in ipairs(SpaceGrid.StateHatches(st).list) do
		if not h.open or h.under then
			local a, b, z0, z1 = h.mn, h.mx, h.mx.z, h.mx.z + 1 + SpaceGrid.HATCH_RAIL
			local function bar(x0, y0, x1, y1) n = n + 1 conv[n] = boxPoints(Vector(x0, y0, z0), Vector(x1, y1, z1)) end
			if math.abs(h.u.x) > 0.5 then
				bar(a.x - 2.4, a.y - 2.4, b.x, a.y) bar(a.x - 2.4, b.y, b.x, b.y + 2.4)
				if h.u.x > 0 then bar(a.x - 2.4, a.y, a.x, b.y) else bar(b.x, a.y, b.x + 2.4, b.y) end
			else
				bar(a.x - 2.4, a.y, a.x, b.y) bar(b.x, a.y, b.x + 2.4, b.y)
				if h.u.y > 0 then bar(a.x, a.y - 2.4, b.x, a.y) else bar(a.x, b.y, b.x, b.y + 2.4) end
			end
		end
	end
	if nb > 0 then
		for _, b in ipairs(SpaceGrid.MergeBoxes(boxes)) do
			n = n + 1
			conv[n] = boxPoints(Vector(b[1] / RASTER, b[2] / RASTER, b[3] / RASTER), Vector(b[4] / RASTER, b[5] / RASTER, b[6] / RASTER))
		end
	end
	return conv, mn, mx, mass, raw
end

-- the part at a point of the hull (hull space), e.g. where a trace hit: the part whose box holds the point, the
-- nearest middle winning
-- (roomy: only parts one can be in - not the stairs or the crate standing in a room)
function SpaceGrid.StatePartAt(st, lpos, slack, roomy)
	slack = slack or 3
	local best, bd
	for _, p in pairs(st.parts) do
		local inside = not (roomy and not (SpaceGrid.Parts[p.t].rooms or {})[1]) and lpos.x > p.mn.x - slack and lpos.x < p.mx.x + slack and lpos.y > p.mn.y - slack and lpos.y < p.mx.y + slack and lpos.z > p.mn.z - slack and lpos.z < p.mx.z + slack
		if inside and p.bb then   -- (a round part: in one of its own boxes - the hollow of a ring is not the ring)
			inside = false
			for _, b in ipairs(p.bb) do
				if lpos.x > b[1].x - slack - 8 and lpos.x < b[2].x + slack + 8 and lpos.y > b[1].y - slack - 8 and lpos.y < b[2].y + slack + 8
					and lpos.z > b[1].z - slack - 8 and lpos.z < b[2].z + slack + 8 then inside = true break end
			end
		end
		if inside then
			local d = lpos:DistToSqr((p.mn + p.mx) / 2)
			if not bd or d < bd then best, bd = p, d end
		end
	end
	return best
end

-- the free port of the hull nearest to a point (hull space), not farther than maxDist: part, port number
function SpaceGrid.StateFreePort(st, lpos, maxDist, ptype)
	local best, bi, bd = nil, nil, (maxDist or 200) ^ 2
	local mount = SpaceGrid.IsMount
	for _, p in pairs(st.parts) do
		for i, f in ipairs(p.ports) do
			-- (without a size asked for: an open end, never a mount)
			if not p.links[i] and ((ptype and f.type == ptype) or (not ptype and not mount(f.type))) then
				local d = lpos:DistToSqr(f.pos)
				if d < bd then best, bi, bd = p, i, d end
			end
		end
	end
	return best, bi
end

-- The open end a ray passes through (hull space): from `start` along the unit vector `dir`, not farther than maxT.
-- An opening the ray leaves the ship through wins over one it enters through (the new part then appears where the
-- player looks, not round their head); among equals the nearer one. ptype: only openings of that size count.
-- Returns part, port number, distance, leaving - and as fifth value the size of an opening of another size the ray
-- went through (for the "wrong size" message).
function SpaceGrid.StateRayPort(st, start, dir, maxT, ptype)
	local best, bi, bt, bout, other
	for _, p in pairs(st.parts) do
		for i, f in ipairs(p.ports) do
			local dn = not p.links[i] and dir:Dot(f.dir) or 0
			if dn > 0.05 or dn < -0.05 then
				local t = (f.pos - start):Dot(f.dir) / dn
				local pt = SpaceGrid.PortTypes[f.type]
				if pt and not pt.mount and t > 0 and t <= maxT then   -- (a mount is no opening to look through)
					local off = start + dir * t - f.pos
					if math.abs(off:Dot(f.up)) <= pt.h / 2 and math.abs(off:Dot(f.dir:Cross(f.up))) <= pt.w / 2 then
						local out = dn > 0
						if ptype and f.type ~= ptype then
							other = other or f.type
						elseif not best or (out and not bout) or (out == bout and t < bt) then
							best, bi, bt, bout = p, i, t, out
						end
					end
				end
			end
		end
	end
	return best, bi, bt, bout, other
end

-- The joint a ray passes through (hull space; a joint = two joined openings at one place), nearest first, of the
-- size `ptype` if given: its key, the carrier part and port (StateJointAt), the distance - or nil.
function SpaceGrid.StateRayJoint(st, start, dir, maxT, ptype)
	local bkey, bp, bi, bt
	for _, p in pairs(st.parts) do
		for i, f in ipairs(p.ports) do
			local pt = p.links[i] and (not ptype or f.type == ptype) and SpaceGrid.PortTypes[f.type]
			local dn = pt and not pt.mount and dir:Dot(f.dir) or 0
			if math.abs(dn) > 0.05 then
				local t = (f.pos - start):Dot(f.dir) / dn
				if t > 0 and t <= maxT and (not bt or t < bt - 0.5) then
					local off = start + dir * t - f.pos
					if math.abs(off:Dot(f.up)) <= pt.h / 2 and math.abs(off:Dot(f.dir:Cross(f.up))) <= pt.w / 2 then
						local key = portKey(f.pos)
						local cp, ci = jointAt(st, key)
						if cp then bkey, bp, bi, bt = key, cp, ci, t end
					end
				end
			end
		end
	end
	return bkey, bp, bi, bt
end

-- The joint (two parts joined at an opening) of type ptype nearest to a point (hull space), within maxDist of the
-- opening's middle. Returns key, carrier part, port, distance - or nil. (a plug aimed from outside at the seam of two
-- joined halls was refused - "no free port of that size here" - though the joint was right there.)
function SpaceGrid.StateNearJoint(st, pos, maxDist, ptype)
	local bkey, bp, bi, bd
	for _, p in pairs(st.parts) do
		for i, f in ipairs(p.ports) do
			if p.links[i] and (not ptype or f.type == ptype) and not SpaceGrid.IsMount(f.type) then
				local d = f.pos:Distance(pos)
				if d <= maxDist and (not bd or d < bd - 0.5) then
					local key = portKey(f.pos)
					local cp, ci = jointAt(st, key)
					if cp then bkey, bp, bi, bd = key, cp, ci, d end
				end
			end
		end
	end
	return bkey, bp, bi, bd
end

-- how many ports are open (nothing joined there)
function SpaceGrid.StateOpenPorts(st)
	local n = 0
	for _, p in pairs(st.parts) do
		for i, f in ipairs(p.ports) do
			if not p.links[i] and not SpaceGrid.IsMount(f.type) then n = n + 1 end
		end
	end
	return n
end

-- Where the chosen part would go when the player aims at `hitLocal` (hull space) of a hull: the nearest free port
-- that the part's port `own` fits. Returns pos, ang (hull space), target part, target port - or nil + why.
function SpaceGrid.Placement(st, typ, own, twist, hitLocal)
	local def = SpaceGrid.Parts[typ]
	if not def then return nil, "unknown part" end
	if #def.ports == 0 then return nil, "part has no ports" end
	own = (own - 1) % #def.ports + 1
	if def.set then twist = 0 end   -- (a ready-made room stays upright)
	-- stairs and landings on each other and at the ship's openings (sh_steps.lua)
	do
		local a, b, c, d = SpaceGrid.StepPlacement(st, typ, twist, hitLocal)
		if a or b then return a, b, c, d end
		if SpaceGrid.IsStepPart(def) then own = 1 end
	end
	local tp, ti = SpaceGrid.StateFreePort(st, hitLocal, 260, def.ports[own].type)
	-- aimed right at an open end of another size that the part has too (a stair or shaft piece aimed at the hole in
	-- the roof below it): that opening of the part goes on, without choosing it first; of two, the one that keeps the
	-- part upright (its floor opening onto a roof opening)
	local ap, ai = SpaceGrid.StateFreePort(st, hitLocal, 128)
	if ap and ap.ports[ai].type ~= def.ports[own].type
		and (not tp or tp.ports[ti].pos:DistToSqr(hitLocal) > ap.ports[ai].pos:DistToSqr(hitLocal)) then
		local f, best, bs = ap.ports[ai], nil, -math.huge
		for i, q in ipairs(def.ports) do
			if q.type == f.type then
				local s = -q.dir.z * f.dir.z
				if s > bs + 0.01 then best, bs = i, s end
			end
		end
		if best then own, tp, ti = best, ap, ai
		else
			-- (an open end of another size right there: the wall between the two sizes comes along)
			local p, a, bp, bi, via = SpaceGrid.BridgePlacement(st, typ, own, twist, ap, ai)
			if p then return p, a, bp, bi, via end
		end
	end
	-- aimed at a wall, not right at an open end: a doorway in that wall (doorways in walls, above)
	if not tp or tp.ports[ti].pos:DistToSqr(hitLocal) > 128 * 128 then
		local pos, ang, host, x = SpaceGrid.WallDoorPlacement(st, typ, own, hitLocal)
		if pos or (ang and not tp) then return pos, ang, host, x end
	end
	if not tp then return nil, "no free port of that size here" end
	-- a round piece set on the end of one of its own kind (a curved corridor, a saucer quarter): its first end goes on
	-- so that it goes on round the same middle (four make a ring), its end that does that is the first choice; the key
	-- for the part's end swaps the two, for an S bend
	if def.bounds and tp.t == typ then
		local first, round
		for i, q in ipairs(def.ports) do
			if q.type == def.ports[own].type then
				first = first or i
				if not round then
					local lp = SpaceGrid.PlacementAt(st, typ, i, twist, tp, ti)
					if lp and lp:DistToSqr(tp.pos) < 4 then round = i end
				end
			end
		end
		if round and own == first then own = round elseif round and own == round then own = first end
	end
	-- a drive set on a mount that lets it turn (an engine pod on a pylon or a wall): first offered pointing the way the
	-- ship's other drives point (their flames backwards), or with its flame to the hull's back (-x) on a ship without
	-- one, so two pods on the two sides do not point opposite ways; the turn key goes on from there
	-- (a small thing: where one aims, on a finer grid than the mounts)
	local lp, li, lat = SpaceGrid.LoosePlace(st, def, own, hitLocal)
	if def.glow and def.glow[1] then
		local ref = Vector(0, 0, 0)
		for _, p in pairs(st.parts) do
			local pd = SpaceGrid.Parts[p.t]
			if pd and pd.glow and pd.glow[1] then
				local d = Vector(pd.glow[1].dir)
				d:Rotate(p.ang)
				ref = ref + d
			end
		end
		if ref:LengthSqr() < 0.01 then ref = Vector(-1, 0, 0) end
		ref:Normalize()
		local best, bs
		for t = 0, 3 do
			local tried, la = SpaceGrid.PlacementAt(st, typ, own, t, lp or tp, li or ti, lat)
			if tried then
				local d = Vector(def.glow[1].dir)
				d:Rotate(la)
				local s = d:Dot(ref)
				if not bs or s > bs + 0.01 then best, bs = t, s end
			end
		end
		if best then twist = (twist or 0) + best end
	end
	if lp then
		local a, b, c, d = SpaceGrid.PlacementAt(st, typ, own, twist, lp, li, lat)
		if a then return a, b, c, d end
	end
	return SpaceGrid.PlacementAt(st, typ, own, twist, tp, ti)
end

-- the same for a given open end (part tp, its port ti)
-- Two sizes that meet: the wall that has both openings comes in between by itself - a small corridor or a room at the end
-- of a big hall, a hall at the end of a corridor. (Two walls where no single one leads from one size to the other.) Not
-- for doors, plugs and end walls: those stay the size of their opening. Returns pos, ang, tp, ti, via = the walls, each
-- { t, pos, ang } - or nil.
local walls
local function wallsFor()
	if walls then return walls end
	walls = {}
	for id, d in SortedPairs(SpaceGrid.Parts) do
		if id:find("_wall$") and #d.ports == 2 and d.ports[1].type ~= "C" and d.ports[2].type ~= "C" then
			walls[#walls + 1] = { id, 1, 2, d.ports[1].type, d.ports[2].type }
			walls[#walls + 1] = { id, 2, 1, d.ports[2].type, d.ports[1].type }
		end
	end
	return walls
end
function SpaceGrid.BridgePlacement(st, typ, own, twist, tp, ti)
	local def, f = SpaceGrid.Parts[typ], tp.ports[ti]
	own = (own - 1) % #def.ports + 1
	local to = def.ports[own].type
	if SpaceGrid.IsMount(to) or not f or SpaceGrid.IsMount(f.type) or f.type == to or f.type == "C" or to == "C" then return nil end
	if SpaceGrid.IsDoorPart(typ) or SpaceGrid.MenuGroup(typ).key == "flatdoors" then return nil end
	if math.abs(f.dir.z) > 0.1 then return nil end
	local function on(w, at, ai)
		local p, a = SpaceGrid.PlacementAt(st, w[1], w[2], 0, at, ai)
		if not p or not a or type(a) == "string" then return nil end
		local d = SpaceGrid.Parts[w[1]]
		local mn, mx = partBounds(d, p, a)
		return { t = w[1], pos = p, ang = a }, { t = w[1], ports = SpaceGrid.PortFrames(d, p, a), links = {}, mn = mn, mx = mx }
	end
	for _, w in ipairs(wallsFor()) do
		if w[4] == f.type and w[5] == to then
			local v, fake = on(w, tp, ti)
			if v then
				local p, a = SpaceGrid.PlacementAt(st, typ, own, twist, fake, w[3])
				if p then return p, a, tp, ti, { v } end
				return nil
			end
		end
	end
	for _, w in ipairs(wallsFor()) do
		if w[4] == f.type then
			for _, q in ipairs(wallsFor()) do
				if q[4] == w[5] and q[5] == to then
					local v, fake = on(w, tp, ti)
					local v2, fake2
					if v then v2, fake2 = on(q, fake, w[3]) end
					if v2 then
						local p, a = SpaceGrid.PlacementAt(st, typ, own, twist, fake2, q[3])
						if p then return p, a, tp, ti, { v, v2 } end
					end
				end
			end
		end
	end
	return nil
end

local UNDER_AT = { { 0, 0 }, { 64, 0 }, { -64, 0 }, { 0, 64 }, { 0, -64 }, { 64, 64 }, { -64, 64 }, { 64, -64 }, { -64, -64 }, { 128, 0 }, { -128, 0 }, { 0, 128 }, { 0, -128 } }
-- does the part fit in the room `inside`, turned like this
local function turnFits(st, typ, def, pos, ang, inside, slack)
	local mn, mx = SpaceGrid.PartBounds(def, pos, ang)
	return (SpaceGrid.InsideRoomFits(inside, def, pos, ang, slack) or SpaceGrid.RoomThrough(mn, mx, inside)
		or (SpaceGrid.HatchStairs[typ] and SpaceGrid.StairsThrough(typ, pos, ang, inside) and SpaceGrid.HatchAt(st, typ, pos, ang)))
		and not SpaceGrid.StateOverlap(st, def, pos, ang, inside)
end
-- the turns in which stairs fit on the deck mount f of the room `inside`, the best to walk first: { pos, ang, n }
local function stepTurns(st, typ, def, own, f, fpos, inside)
	local list = {}
	for k = 0, 3 do
		local pos, ang = SpaceGrid.Mate(def, own, fpos, f.dir, f.up, k)
		pos, ang = snapPos(pos), snap90(ang)
		if turnFits(st, typ, def, pos, ang, inside, 2) then
			list[#list + 1] = { pos = pos, ang = ang, n = SpaceGrid.StepsBlocked(st, def, pos, ang, inside), k = k }
		end
	end
	table.sort(list, function(a, b) if a.n ~= b.n then return a.n < b.n end return a.k < b.k end)
	return list
end
-- (at: a place beside that mount, for a small thing: LoosePlace)
function SpaceGrid.PlacementAt(st, typ, own, twist, tp, ti, at)
	local def = SpaceGrid.Parts[typ]
	if not def then return nil, "unknown part" end
	if #def.ports == 0 then return nil, "part has no ports" end
	own = (own - 1) % #def.ports + 1
	if def.set then twist = 0 end
	local ptype = def.ports[own].type
	local f = tp.ports[ti]
	if not f or (tp.links[ti] and not at) or f.type ~= ptype then return nil, "no free port of that size here" end
	if not SpaceGrid.TwistAllowed(ptype, twist) then twist = 0 end
	local fpos = at or f.pos
	--
	--
	--
	--
	local sq = SpaceGrid.PortTypes[ptype] and SpaceGrid.PortTypes[ptype].square
	local base, upBest = 0, -2
	for b = 0, 3, sq and 1 or 2 do
		local _, a = SpaceGrid.Mate(def, own, f.pos, f.dir, f.up, b)
		local u = a:Up().z
		if u > upBest + 0.01 then base, upBest = b, u end
	end
	twist = (base + (twist or 0)) % 4
	local pos, ang = SpaceGrid.Mate(def, own, fpos, f.dir, f.up, twist)
	pos, ang = snapPos(pos), snap90(ang)
	-- a mount on a deck inside a room (cargo stands there): the part it stands in is not in its way
	local inside
	-- stairs set against the underside of a ship: they stand under it and lead up through its floor
	local s = STAIRS[typ]
	if s and ptype == "H" and f.dir.z < -0.9 then
		local up, first = Vector(f.pos.x, f.pos.y, f.pos.z + WALL_T - s.rise), nil
		up = snapPos(up)
		-- (at the edge of a floor the hatch would reach the wall: then a step further in)
		for _, o in ipairs(UNDER_AT) do
			local p2 = Vector(up.x + o[1], up.y + o[2], up.z)
			for k = 0, 3 do
				local a2 = Angle(0, 90 * ((twist + k) % 4), 0)
				first = first or a2
				local h = hatchAt(st, typ, p2, a2)
				if h and h.under and not SpaceGrid.StateOverlap(st, def, p2, a2) then return p2, a2, tp, ti end
			end
		end
		return nil, "no room", up, first
	end
	if SpaceGrid.UprightParts[typ] and f.dir.z < 0.9 then return nil, "no room", pos, ang end
	if SpaceGrid.IsMount(ptype) then
		local q = fpos + f.dir * 8
		if q.x > tp.mn.x and q.x < tp.mx.x and q.y > tp.mn.y and q.y < tp.mx.y and q.z > tp.mn.z and q.z < tp.mx.z then inside = tp end
	end
	-- only what belongs in a room stands on a deck inside: a wing or a truss there would reach through the walls
	-- into the next parts (and bodies that cross each other are what the game's physics is touchy about)
	if inside and not SpaceGrid.MayStandInside(def) then return nil, "no room", pos, ang end
	if inside then
		-- turned the way it fits: cargo or a stair that does not fit the room as aimed (a container across a narrow
		-- corridor, a stair against the hall's end wall) turns by itself, the ghost shows it; the player's turn first
		-- (first strictly inside the room; only if no turn fits, up to 8 past its box - as cargo always stood)
		local fits
		-- (stairs: the turns that fit, the best to walk first; the player's turns go on from there)
		if ptype == "H" and SpaceGrid.IsStepPart(def) then
			local own4 = stepTurns(st, typ, def, own, f, fpos, inside)
			local t = (twist - base) % 4
			if own4[1] and own4[1].n >= 4 and not at then
				-- (at the end of a hall none can be walked: the spot beside it, if that has one)
				if t == 0 then
					local near, best = nil, 130 * 130
					for i, g in ipairs(tp.ports) do
						if i ~= ti and g.type == "H" and not tp.links[i] and g.dir:Dot(f.dir) > 0.99 and math.abs(g.pos.z - f.pos.z) < 4 and g.pos:DistToSqr(f.pos) < best then
							local o = stepTurns(st, typ, def, own, g, g.pos, inside)[1]
							if o and o.n < 4 then near, best = { o, i }, g.pos:DistToSqr(f.pos) end
						end
					end
					if near then return near[1].pos, near[1].ang, tp, near[2] end
				else t = t - 1 end
			end
			local o = own4[1] and own4[t % #own4 + 1]
			if o then return o.pos, o.ang, tp, ti end
		end
		for _, slack in ipairs({ 2, 8 }) do
			local k = 0
			while not fits and k < 4 do
				local p2, a2 = pos, ang
				if k > 0 then
					p2, a2 = SpaceGrid.Mate(def, own, fpos, f.dir, f.up, (twist + k) % 4)
					p2, a2 = snapPos(p2), snap90(a2)
				end
				if turnFits(st, typ, def, p2, a2, inside, slack) then
					pos, ang, fits = p2, a2, true
				end
				k = k + (sq and 1 or 2)
			end
			if fits then break end
		end
		if not fits then return nil, "no room", pos, ang end
	end
	if SpaceGrid.StateOverlap(st, def, pos, ang, inside) then return nil, "no room", pos, ang end
	return pos, ang, tp, ti
end
