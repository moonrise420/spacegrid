-- SpaceGrid: more than one part with one click. Alt + click sets a row: the part goes on at its far opening, as many
-- times as the tool's slider says. "Both sides": what is set on one side of the ship comes on the other side too, turned
-- as in a mirror. The build tool places with this on the server and draws its ghosts with it on the client.

-- the opening on the far side of a part from its opening `own`: the same size, straight on, the same way up - or nil
local function farPort(def, own)
	local a = def.ports[own]
	if not a or SpaceGrid.IsMount(a.type) then return nil end
	local f, u = a.ang:Forward(), a.ang:Up()
	for i, b in ipairs(def.ports) do
		if i ~= own and b.type == a.type and b.ang:Forward():Dot(f) < -0.99 and b.ang:Up():Dot(u) > 0.99 then return i end
	end
	return nil
end

-- the part's port that meets a free one of the ship at this place (own = the tool's choice, when none does)
local function meets(st, def, own, lpos, lang)
	for i, f in ipairs(SpaceGrid.PortFrames(def, lpos, lang)) do
		if not SpaceGrid.IsMount(f.type) then
			for _, o in ipairs(st and st.map[SpaceGrid.PortKey(f.pos)] or {}) do
				local op = st.parts[o[1]]
				if op and not op.links[o[2]] and SpaceGrid.PortsFit(f, op.ports[o[2]]) then return i end
			end
		end
	end
	return own
end

-- the places after the first of a row of n parts: { { lpos, lang }, ... } (up to the first that has no room)
function SpaceGrid.RowPlaces(st, typ, own, lpos, lang, n)
	local def, out = SpaceGrid.Parts[typ], {}
	if not def or def.set or #def.ports < 2 or SpaceGrid.IsPlug(typ) then return out end
	own = meets(st, def, (own - 1) % #def.ports + 1, lpos, lang)
	local far = farPort(def, own)
	if not far then return out end
	local step = def.ports[far].pos - def.ports[own].pos
	step = Vector(step.x, step.y, step.z)
	step:Rotate(lang)
	for k = 1, n - 1 do
		local p = SpaceGrid.SnapPos(lpos + step * k)
		if st and SpaceGrid.StateOverlap(st, def, p, lang) then break end
		out[k] = { p, lang }
	end
	return out
end

-- the ship's middle plane: a point on it and the axis across (hull space). The nose tells which way across is: the
-- cockpit, else a bridge, else the first part.
function SpaceGrid.MiddlePlane(st)
	local best, rank
	for id, p in pairs(st.parts) do
		local r = (p.t:find("cockpit", 1, true) and 0 or p.t:find("bridge", 1, true) and 1 or 2) * 100000 + id
		if not rank or r < rank then best, rank = p, r end
	end
	if not best then return nil end
	local f = best.ang:Forward()
	return best.pos, math.abs(f.y) > math.abs(f.x) and "x" or "y"
end

-- the same part on the other side: lpos, lang, via (the walls between two sizes) - or nil (no other side, no room there).
-- hit: the place aimed at, in hull space.
function SpaceGrid.MirrorPlace(st, typ, lpos, lang, hit)
	local def = SpaceGrid.Parts[typ]
	local mid, ax = SpaceGrid.MiddlePlane(st)
	if not def or not mid or def.set then return nil end
	local function flip(v, c) local r = Vector(v.x, v.y, v.z) r[ax] = 2 * c - r[ax] return r end
	local f, u = flip(lang:Forward(), 0), flip(lang:Up(), 0)
	-- (a part's middle need not be its origin: its box tells where it stands)
	local a, b = SpaceGrid.PartBounds(def, lpos, lang)
	local ma, mb = flip(a, mid[ax]), flip(b, mid[ax])
	ma[ax], mb[ax] = mb[ax], ma[ax]
	local c = (ma + mb) / 2
	-- (its openings where the mirror shows them: a corner turns the other way there)
	local ports = {}
	for i, q in ipairs(SpaceGrid.PortFrames(def, lpos, lang)) do ports[i] = { pos = flip(q.pos, mid[ax]), dir = flip(q.dir, 0), type = q.type } end
	local function same(p, g)
		local n = 0
		for _, q in ipairs(SpaceGrid.PortFrames(def, p, g)) do
			for _, w in ipairs(ports) do
				if w.type == q.type and w.pos:DistToSqr(q.pos) < 16 and w.dir:Dot(q.dir) > 0.9 then n = n + 1 break end
			end
		end
		return n
	end
	local best, bs
	for own = 1, SpaceGrid.OwnPorts(def) do
		-- (a small part stands on a grid: asked near the spot where it really stands, not at the spot aimed at beside it -
		-- near, not on it: right on a wall's edge the roof would be as good a place)
		local at = flip(hit, mid[ax])
		if SpaceGrid.IsMount(def.ports[own].type) and at:DistToSqr(ports[own].pos) < 48 * 48 then at = ports[own].pos + (at - ports[own].pos) * 0.4 end
		for t = 0, 3 do
			local p, g, _, _, via = SpaceGrid.Placement(st, typ, own, t, at)
			if p then
				local a2, b2 = SpaceGrid.PartBounds(def, p, g)
				local off = ((a2 + b2) / 2):Distance(c)
				if off < 20 then
					-- (its shape first - a swept wing sweeps back on both sides - then its openings, then the way up)
					local d = 0
					for _, k in ipairs({ "x", "y", "z" }) do d = d + math.abs(a2[k] - ma[k]) + math.abs(b2[k] - mb[k]) end
					local s = (d < 6 and 100 or 0) - d / 100 + same(p, g) * 10 + g:Forward():Dot(f) + g:Up():Dot(u) - off / 100
					if not bs or s > bs + 0.01 then best, bs = { p, g, via }, s end
				end
			end
		end
	end
	if not best then return nil end
	local a2, b2 = SpaceGrid.PartBounds(def, best[1], best[2])
	-- (on the middle itself, or reaching over it: there is no other side)
	if a.x < b2.x - 1 and b.x > a2.x + 1 and a.y < b2.y - 1 and b.y > a2.y + 1 and a.z < b2.z - 1 and b.z > a2.z + 1 then return nil end
	return best[1], best[2], best[3]
end

-- all that comes along with the part at t (the tool's target): { { lpos, lang, via }, ... } in hull space, or - for a new ship -
-- from the part's own place. row = how many in a row, both = on the other side too
function SpaceGrid.ToolExtras(t, typ, own, row, both, hit)
	local out = {}
	if not t or not t.ok or t.joint then return out end
	local hull = t.hull
	local st = IsValid(hull) and hull.SG or nil
	local lpos, lang = t.lpos or Vector(0, 0, 0), t.lang or Angle(0, 0, 0)
	if row > 1 then for _, q in ipairs(SpaceGrid.RowPlaces(st, typ, own, lpos, lang, row)) do out[#out + 1] = q end end
	if both and st then
		local p, a, via = SpaceGrid.MirrorPlace(st, typ, lpos, lang, hit or lpos)
		if p then
			out[#out + 1] = { p, a, via }
			if row > 1 then for _, q in ipairs(SpaceGrid.RowPlaces(st, typ, own, p, a, row)) do out[#out + 1] = q end end
		end
	end
	return out
end
