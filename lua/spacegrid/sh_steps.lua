-- SpaceGrid: free-standing stairs, spiral stairs and landings go on at each other and at the ship's openings.
-- Their connection points are ports of two types of their own (both mounts: no opening, no air goes through them):
--   F = an edge to step over, at the height of its deck: a flight's foot and top, the four sides of a landing
--   T = the column of a spiral stair: the next spiral stands on it
-- Two that meet are joined as all ports are (StateAdd). At an opening of a ship (a corridor's or a hall's end) an edge is
-- set at the opening's foot, up or down: nothing is stored for that either, it follows from where the piece stands
-- (StateSteps); such an end holds the air with a force field one walks through, no door is needed.
-- What stands between them follows as well (PartFittings): the lip to the neighbour, a railing on every free side of a
-- landing, legs down to the deck below - or no legs where a flight hangs in the air on the one before it.
local snapPos, snap90, portKey = SpaceGrid.SnapPos, SpaceGrid.Snap90, SpaceGrid.PortKey
local OPENING = { S = true, M = true, L = true, XL = true, XXL = true, XXXL = true }
SpaceGrid.StepField = { S = "s_fieldcap", M = "m_fieldcap", L = "l_fieldcap", XL = "xl_fieldcap", XXL = "xxl_fieldcap", XXXL = "xxxl_fieldcap" }
local SIDE = 60          -- so far an edge's middle stays inside an opening's side

-- is the part one of these: it has an edge (or a column) to go on from
function SpaceGrid.IsStepPart(def)
	if not def then return false end
	if def.step == nil then
		def.step = false
		for _, p in ipairs(def.ports) do
			if p.type == "F" or p.type == "T" then def.step = true end
		end
	end
	return def.step
end

-- does one of two of these stand at or over the other's deck: its railings reach higher than that
function SpaceGrid.StepsApart(def, pos, o)
	local od = SpaceGrid.Parts[o.t]
	local function deck(d) return d.id == "o_stairs2" and 256 or 128 end
	return pos.z > o.pos.z + deck(od) - 3 or o.pos.z > pos.z + deck(def) - 3
end

-- is the spot q (hull space) in a part, and in the free space of one of its rooms
local function whereIs(st, q)
	local part = false
	for _, o in pairs(st.parts) do
		if q.x > o.mn.x and q.x < o.mx.x and q.y > o.mn.y and q.y < o.mx.y and q.z > o.mn.z and q.z < o.mx.z then
			part = true
			for _, r in ipairs(SpaceGrid.Parts[o.t].rooms or {}) do
				local a, b = LocalToWorld(r[1], angle_zero, o.pos, o.ang), LocalToWorld(r[2], angle_zero, o.pos, o.ang)
				if q.x > math.min(a.x, b.x) and q.x < math.max(a.x, b.x) and q.y > math.min(a.y, b.y) and q.y < math.max(a.y, b.y)
					and q.z > math.min(a.z, b.z) and q.z < math.max(a.z, b.z) then return true, true end
			end
		end
	end
	return part, false
end

-- how badly stairs at pos, ang in the room `host` stand: 8 for an end out of the ship (through a closed end wall), 4 for a
-- foot with no room to step on, 1 for a top with no room to step off. What is over the room's ceiling leads out through a
-- hatch: that is free
function SpaceGrid.StepsBlocked(st, def, pos, ang, host)
	local n = 0
	for _, g in ipairs(SpaceGrid.PortFrames(def, pos, ang)) do
		if g.type == "F" then
			local top = g.pos.z > pos.z + 60
			local q = g.pos - g.dir * 40
			q.z = q.z + (top and -20 or 10)
			if q.z < host.mx.z and not whereIs(st, q) then n = n + 8 end
			q = g.pos + g.dir * 28
			q.z = q.z + 40
			if q.z < host.mx.z and not select(2, whereIs(st, q)) then n = n + (top and 1 or 4) end
		end
	end
	return n
end

-- the place at an opening's foot where an edge goes: the middle of the opening, or beside it by `lat` along the wall
local function footOf(f, lat)
	local t = SpaceGrid.PortTypes[f.type]
	return f.pos - f.up * (t.h / 2 - 9) + f.dir:Cross(f.up) * (lat or 0)
end
local function upright(f) return OPENING[f.type] and f.up.z > 0.99 and math.abs(f.dir.z) < 0.01 end

-- which edges stand at which openings: { at = { [PortKey of the opening] = { part, port } }, of = { [part id] = { [port] =
-- true } }, near = { [part id] = { part id, ... } }, low = the lowest foot of the ship } - found again after every change
local NONE = { at = {}, of = {}, near = {}, low = 0 }
function SpaceGrid.StateSteps(st)
	if not next(st.steps or NONE.at) then return NONE end
	local c = st.stepsAt
	if c and c.rev == st.rev then return c end
	c = { rev = st.rev, at = {}, of = {}, near = {}, low = math.huge }
	st.stepsAt = c
	for _, o in pairs(st.parts) do c.low = math.min(c.low, o.mn.z) end
	local function near(a, b)
		c.near[a] = c.near[a] or {}
		c.near[b] = c.near[b] or {}
		table.insert(c.near[a], b)
		table.insert(c.near[b], a)
	end
	for pid, p in SortedPairs(st.steps) do
		for i, g in ipairs(p.ports) do
			if g.type == "F" and not p.links[i] then
				for oid, o in pairs(st.parts) do
					if oid ~= pid and g.pos.x > o.mn.x - 8 and g.pos.x < o.mx.x + 8 and g.pos.y > o.mn.y - 8 and g.pos.y < o.mx.y + 8 and g.pos.z > o.mn.z - 8 and g.pos.z < o.mx.z + 8 then
						for k, f in ipairs(o.ports) do
							if not o.links[k] and upright(f) and f.dir:Dot(g.dir) < -0.99 then
								local d = g.pos - footOf(f)
								if math.abs(d:Dot(f.dir)) < 2 and math.abs(d.z) < 3 and math.abs(d:Dot(f.dir:Cross(f.up))) <= SpaceGrid.PortTypes[f.type].w / 2 - SIDE then
									c.at[portKey(f.pos)] = c.at[portKey(f.pos)] or { p, i }
									c.of[pid] = c.of[pid] or {}
									c.of[pid][i] = true
									near(pid, oid)
								end
							end
						end
					end
				end
			end
		end
	end
	-- (stairs that lead up into the ship from below it hold on to the floor they come out of)
	for _, h in ipairs(SpaceGrid.StateHatches(st).list) do
		if h.under then
			for _, o in ipairs(h.above) do near(h.stairs.id, o.id) end
		end
	end
	return c
end

-- Where a flight, a spiral or a landing goes when it is aimed at another one or at an opening of the ship: pos, ang, part,
-- port - nil when nothing of that kind is aimed at, or nil, why, pos, ang when there is no room. The turn key goes through
-- the ways that fit (up or down; a spiral: on the column or on from its landing).
function SpaceGrid.StepPlacement(st, typ, twist, h)
	local def = SpaceGrid.Parts[typ]
	if not SpaceGrid.IsStepPart(def) then return nil end
	local foot, top, side, col                                       -- its own ports
	for i, p in ipairs(def.ports) do
		if p.type == "T" and p.dir.z < 0 then col = i end
		if p.type == "F" then
			if p.dir.x < -0.9 and p.pos.z < 1 then foot = i elseif not top then top = i end
		end
	end
	if typ == "o_landing" then foot, top, side = nil, nil, top end
	local ways = {}
	local function way(own, pos, dir, up, p, i) if own then ways[#ways + 1] = { own, pos, dir, up, p, i } end end
	-- the piece aimed at
	local tp, bd
	for _, p in pairs(st.steps or {}) do
		if h.x > p.mn.x - 10 and h.x < p.mx.x + 10 and h.y > p.mn.y - 10 and h.y < p.mx.y + 10 and h.z > p.mn.z - 10 and h.z < p.mx.z + 50 then
			local d = h:DistToSqr((p.mn + p.mx) / 2)
			if not bd or d < bd then tp, bd = p, d end
		end
	end
	if tp then
		-- (onto the middle of a landing's plate: a landing, a spiral goes on top of it, by its mount)
		local mid = tp.t == "o_landing" and h.z > tp.mx.z - 12 and math.abs(h.x - tp.pos.x) < 24 and math.abs(h.y - tp.pos.y) < 24
		if mid and (side or not foot) then return nil end
		if col then
			for i, f in ipairs(tp.ports) do
				if f.type == "T" and f.dir.z > 0 and not tp.links[i] then way(col, f.pos, f.dir, f.up, tp, i) end
			end
		end
		local bi, best
		for i, f in ipairs(tp.ports) do
			if f.type == "F" and not tp.links[i] then
				local d = f.pos:DistToSqr(h)
				if not best or d < best then bi, best = i, d end
			end
		end
		if bi then
			local f = tp.ports[bi]
			local low = tp.t ~= "o_landing" and f.pos.z < tp.pos.z + 1          -- the foot of a flight: down from there first
			for _, own in ipairs(low and { top or 0, foot or 0, side or 0 } or { foot or 0, side or 0, top or 0 }) do
				if own > 0 then way(own, f.pos, f.dir, f.up, tp, bi) end
			end
		end
	else
		-- an opening of the ship: down from its foot first, else up
		for _, p in pairs(st.parts) do
			for i, f in ipairs(p.ports) do
				if not p.links[i] and upright(f) then
					local t, off = SpaceGrid.PortTypes[f.type], h - f.pos
					local lat = off:Dot(f.dir:Cross(f.up))
					if math.abs(off:Dot(f.dir)) < 20 and math.abs(lat) < t.w / 2 and math.abs(off.z) < t.h / 2 + 4 and (not bd or off:LengthSqr() < bd) then
						bd = off:LengthSqr()
						ways = {}
						local m = math.floor((t.w / 2 - SIDE) / 64) * 64
						local at = footOf(f, math.Clamp(math.Round(lat / 64) * 64, -m, m))
						for _, own in ipairs({ top or 0, side or 0, foot or 0 }) do
							if own > 0 then way(own, at, f.dir, f.up, p, i) end
						end
					end
				end
			end
		end
	end
	if not ways[1] then return nil end
	local fits, bp, ba = {}, nil, nil
	for _, w in ipairs(ways) do
		local pos, ang = SpaceGrid.Mate(def, w[1], w[2], w[3], w[4], 0)
		pos, ang = snapPos(pos), snap90(ang)
		if ang:Up().z > 0.99 then
			if not bp then bp, ba = pos, ang end
			if not SpaceGrid.StateOverlap(st, def, pos, ang) and SpaceGrid.StairsFit(st, typ, pos, ang) then fits[#fits + 1] = { pos, ang, w[5], w[6] } end
		end
	end
	if not fits[1] then return nil, "no room", bp, ba end
	return unpack(fits[(twist or 0) % #fits + 1])
end

-- ---------------------------------------------------------------------------------------------------------------
-- What the ship adds to these pieces, in the part's own space: { cuts = { { mins, maxs }, ... } (taken out of its model and
-- its body: legs that would hang in the air, a railing in the way), adds = { { material, mins, maxs, solid }, ... }, sig = a
-- text that is the same for the same pieces } - or nil. Material: "sg_frame", "sg_trim", "sg_deck", "sg_light"; nil = unseen.
local LEGS = {
	o_stairs = { { 176, -39 }, { 176, 39 }, cut = { { 168.5, -48, -1, 183.5, 48, 112.9 } }, top = 113 },
	o_landing = { { -45, -45 }, { -45, 45 }, { 45, -45 }, { 45, 45 }, cut = { { -53, -53, -1, 53, 53, 112.9 } }, top = 113 },
	o_spiral = { { 176, 19 }, { 176, 109 }, { 0, 0, 61.2 }, cut = { { 168.5, 11.5, -1, 183.5, 26.5, 112.9 }, { 168.5, 101.5, -1, 183.5, 116.5, 112.9 }, { -7, -7, -1, 7, 7, 61.2 } }, top = 113 },
}
local RAIL = 42
local REACH = 640        -- so far down legs reach for a deck

-- how far below a place (hull space) the next floor lies, or nil: the flat pieces of the other parts
local function floorBelow(st, part, at, reach)
	local best
	for id, o in pairs(st.parts) do
		if id ~= part.id and at.x > o.mn.x and at.x < o.mx.x and at.y > o.mn.y and at.y < o.mx.y and o.mn.z < at.z + 2 and o.mx.z > at.z - reach then
			for _, b in ipairs(SpaceGrid.Parts[o.t].boxes or {}) do
				local lo, hi = SpaceGrid.BoxBounds(b[1], b[2], o.pos, o.ang)
				if at.x > lo.x and at.x < hi.x and at.y > lo.y and at.y < hi.y and hi.z < at.z + 3 and hi.z > at.z - reach and (not best or hi.z > best) then best = hi.z end
			end
		end
	end
	return best and math.max(at.z - best, 0) or nil
end

local function fittingsOf(st, part)
	local typ = part.t
	local legs = LEGS[typ]
	if not legs then return nil end
	local steps = SpaceGrid.StateSteps(st)
	local def = SpaceGrid.Parts[typ]
	local cuts, adds = {}, {}
	local function box(m, x0, y0, z0, x1, y1, z1, solid) adds[#adds + 1] = { m, Vector(x0, y0, z0), Vector(x1, y1, z1), solid } end
	local function world(x, y, z) return (LocalToWorld(Vector(x, y, z), angle_zero, part.pos, part.ang)) end
	local joined, stands, on = false, false, {}                       -- on[i]: something goes on at port i
	for i, p in ipairs(def.ports) do
		local l = part.links[i]
		if p.type == "F" and (l or steps.of[part.id] and steps.of[part.id][i]) then on[i] = l and "part" or "end" joined = true end
		if p.type == "T" and l then
			on[i] = "part"
			if p.dir.z < 0 then joined = true end
		end
		if p.type == "H" and p.dir.z < 0 and l then stands = true end
	end
	-- the legs: on a deck, on the ground (nothing of the ship is lower) or on the platform below as they are; over a deck
	-- further down longer ones; else none
	if joined and not stands and part.pos.z > steps.low + 8 then
		for i, c in ipairs(legs.cut) do
			local group = #legs.cut == 1 and legs or { legs[i] }
			local deep, all = 0, true
			for _, l in ipairs(group) do
				local d = floorBelow(st, part, world(l[1], l[2], 0), REACH)
				if d then deep = math.max(deep, d) else all = false end
			end
			-- (a spiral on a spiral: its two outer legs stand on the landing below, the inner one would hang over the steps)
			local below = typ == "o_spiral" and on[4] and true
			if below and i < 3 then all, deep = true, 0 elseif below then all = false end
			if not all then
				cuts[#cuts + 1] = { Vector(c[1], c[2], c[3]), Vector(c[4], c[5], c[6]) }
			elseif deep > 1.5 then
				for _, l in ipairs(group) do
					local d = floorBelow(st, part, world(l[1], l[2], 0), REACH)
					box("sg_frame", l[1] - 2.8, l[2] - 2.8, -d, l[1] + 2.8, l[2] + 2.8, 1, true)
					box("sg_frame", l[1] - 6, l[2] - 6, -d, l[1] + 6, l[2] + 6, -d + 2)
					for z = 64, d - 32, 128 do box("sg_trim", l[1] - 3.4, l[2] - 3.4, -z - 3, l[1] + 3.4, l[2] + 3.4, -z + 3) end
				end
			end
		end
	end
	-- a lip from the platform's end to the border of its cell, `n` = the way it goes: 1 = +x, 2 = +y, 3 = -x, 4 = -y
	local function turned(n, x0, y0, x1, y1)
		if n == 1 then return x0, y0, x1, y1 end
		if n == 2 then return -y1, x0, -y0, x1 end
		if n == 3 then return -x1, -y1, -x0, -y0 end
		return y0, -x1, y1, -x0
	end
	local function flat(m, n, x0, y0, x1, y1, z0, z1, solid, cx, cy)
		local a, b, c, d = turned(n, x0, y0, x1, y1)
		box(m, a + (cx or 0), b + (cy or 0), z0, c + (cx or 0), d + (cy or 0), z1, solid)
	end
	local function lip(n, from, to, hw, cy)
		flat("sg_deck", n, from, -hw + 3.6, to, hw - 3.6, 119.4, 127.8, true, 0, cy)
		flat("sg_frame", n, from, -hw - 0.2, to, -hw + 3.6, 113.4, 127.5, false, 0, cy)
		flat("sg_frame", n, from, hw - 3.6, to, hw + 0.2, 113.4, 127.5, false, 0, cy)
	end
	-- is there a floor beside an edge at its height (a gallery, a roof, a deck): the way goes on there, no railing
	local function level(i)
		local p = def.ports[i]
		local d = floorBelow(st, part, world(p.pos.x + p.dir.x * 14, p.pos.y + p.dir.y * 14, p.pos.z + 2), 5)
		return d ~= nil
	end
	if typ == "o_landing" then
		local rail, n = {}, 0
		for i, p in ipairs(def.ports) do
			if p.type == "F" then
				n = n + 1
				local key = portKey(part.ports[i].pos)
				if on[i] == "part" or not on[i] and level(i) then lip(n, 54.2, 64, 48)
				elseif not on[i] and not (st.open and st.open[key]) then rail[n] = true end
			end
		end
		for k = 1, 4 do
			if rail[k] then
				flat("sg_frame", k, 50, -50, 54, 50, 166, 170)
				flat("sg_frame", k, 51, -50, 53, 50, 148, 150)
				flat("sg_trim", k, 50.6, -1.4, 53.4, 1.4, 127.4, 166.5)
				flat(nil, k, 49.5, -54, 54.5, 54, 128, 128 + RAIL, true)
			end
			if rail[k] or rail[k % 4 + 1] then                             -- the corner between this side and the next
				flat("sg_trim", k, 50.4, 50.4, 53.6, 53.6, 127.4, 166.5)
				flat("sg_frame", k, 49.8, 49.8, 54.2, 54.2, 165.8, 170.2)
			end
		end
	elseif typ == "o_stairs" then
		if on[3] == "part" or not on[3] and level(3) then lip(1, 181.7, 192, 48) end
	elseif typ == "o_spiral" then
		if on[2] == "part" or not on[2] and level(2) then lip(1, 181.7, 192, 50, 64) end
		-- another spiral stands on its column, in the open: the way from the landing round to its first step
		local l = part.links[3]
		local o = l and st.parts[l[1]]
		if o and not o.links[1] then
			cuts[#cuts + 1] = { Vector(78.5, 71, 128.1), Vector(190, 118, 175) }
			box("sg_deck", 84, 70, 118.7, 181.6, 84.2, 127.6, true)
			box("sg_deck", 72, 84.2, 118.7, 181.6, 166, 127.6, true)
			box("sg_frame", 72, 166, 113.4, 182.4, 169.4, 128.6)
			box("sg_frame", 181.6, 117.4, 113.4, 185, 169.4, 128.6)
			for _, q in ipairs({ { 104, 167.7 }, { 143, 167.7 }, { 183.3, 167.7 }, { 183.3, 143 }, { 183.3, 119.2 } }) do
				box("sg_trim", q[1] - 1.5, q[2] - 1.5, 128.2, q[1] + 1.5, q[2] + 1.5, 166.5)
			end
			box("sg_frame", 102, 165.7, 166, 185.3, 169.7, 170)
			box("sg_frame", 181.3, 117.4, 166.2, 185.2, 165.7, 169.8)
			box("sg_frame", 102, 166.7, 148, 182.3, 168.7, 150)
			box("sg_frame", 182.3, 118, 148.2, 184.3, 166.7, 149.8)
			box(nil, 102, 165.2, 128, 185.5, 170.2, 128 + RAIL, true)
			box(nil, 180.8, 117.4, 128, 185.8, 165.2, 128 + RAIL, true)
		end
	end
	if not cuts[1] and not adds[1] then return nil end
	local sig = {}
	for i, c in ipairs(cuts) do sig[i] = "c" .. math.Round(c[1].x) .. "," .. math.Round(c[1].y) .. "," .. math.Round(c[1].z) end
	for _, a in ipairs(adds) do
		sig[#sig + 1] = (a[1] or "") .. math.Round(a[2].x) .. "," .. math.Round(a[2].y) .. "," .. math.Round(a[2].z) .. "," .. math.Round(a[3].x) .. "," .. math.Round(a[3].z)
	end
	return { cuts = cuts, adds = adds, sig = table.concat(sig, ";") }
end

-- (kept until the ship changes; an opened railing is a change without a new part: SGOpenRev)
function SpaceGrid.PartFittings(st, part)
	if not (st.steps and st.steps[part.id]) then return nil end
	local c = st.fittings
	if not c or c.rev ~= st.rev then
		c = { rev = st.rev, of = {} }
		st.fittings = c
	end
	local open = ""
	if part.t == "o_landing" and st.open then
		for i, f in ipairs(part.ports) do if f.type == "F" and st.open[portKey(f.pos)] then open = open .. i end end
	end
	local e = c.of[part.id]
	if e and e.open == open then return e.f end
	e = { open = open, f = fittingsOf(st, part) }
	c.of[part.id] = e
	return e.f
end

-- the free side of a landing whose railing a spot of the ship lies on (hull space): its key and whether it is open now
function SpaceGrid.RailAt(st, lpos)
	for _, p in pairs(st.steps or {}) do
		if p.t == "o_landing" and lpos.z > p.pos.z + 112 and lpos.z < p.pos.z + 175 then
			local q = WorldToLocal(lpos, angle_zero, p.pos, p.ang)
			if math.max(math.abs(q.x), math.abs(q.y)) < 58 and math.max(math.abs(q.x), math.abs(q.y)) > (lpos.z > p.pos.z + 129 and 46 or 34) then
				local at = SpaceGrid.StateSteps(st).of[p.id] or {}
				for i, f in ipairs(SpaceGrid.Parts[p.t].ports) do
					if f.type == "F" and not p.links[i] and not at[i] and q:Dot(f.dir) >= math.max(math.abs(q.x), math.abs(q.y)) - 0.01 then
						local key = portKey(p.ports[i].pos)
						return key, st.open ~= nil and st.open[key] == true
					end
				end
			end
		end
	end
	return nil
end
