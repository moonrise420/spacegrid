-- SpaceGrid: hull breaches. A heavy hit on a ship tears a hole in the wall it hits: the
-- room behind loses its air (sv_air.lua, SealedAt), its doors shut and lock by themselves (the rest of the ship
-- keeps its air; E on a door unlocks it), and the crew patches the hole by holding E on it. Admin switch
-- spacegrid_breaches (SpaceGrid settings
-- page). Breaches go with their part; a copy of the ship has none. A boarding tube's opening (B.Cut,
-- spacegrid_boarding.lua) is a breach too, a square one (cut = true) that is also left out of the ship's collision
-- (st.cuts, sh_core.lua): one walks through it. While the tube holds on it is sealed by it (no air lost, nothing to
-- patch); when the tube lets go or is shot off it is a hole like the others. A pod dock's inside
-- hatch while it is open (B.Hatch, spacegrid_pod_dock.lua) is a record here too (hatch = true): only the look -
-- the wall cut open round the way into the pod. No air lost, nothing to patch, not in the collision, not counted as a
-- hole.

local CV = SpaceGrid.Weapons.CV.breaches   -- (sh_weapons.lua: a replicated server setting, on the settings page)

local B = SpaceGrid.Breach or {}
SpaceGrid.Breach = B
B.MIN = 1500       -- a hit's damage on the hull (after AGP's balance factor) from which it may tear a hole
B.SURE = 8000      -- from here it always does
B.CHANCE = 0.35    -- below that, the chance a hit tears one
B.MAX = 6          -- holes per ship at most
B.APART = 150      -- a new hole at least this far from the others
B.DEPTH = 32       -- the room is looked for this far in from the hit, along the shot
B.PATCH = 4        -- seconds of E to patch one
B.REACH = 110      -- E reaches a hole from this far
B.MARKS = 12       -- patch plates that stay on a ship as marks (the oldest goes first)

util.AddNetworkString("SpaceGrid.Breach")

-- the breaches of a ship as keys of its air search (part id * 65536 + air section), for sv_air.lua
-- the openings cut into the ship's walls, as the collision leaves them out (raster numbers): rebuilt when they change
local function setCuts(hull, cuts)
	local st = hull.SG
	if not st then return end
	local R = SpaceGrid.CollisionRaster or 8
	local list, sig = {}, ""
	for i, c in ipairs(cuts or {}) do
		local q = { math.floor(c[1].x * R + 0.5), math.floor(c[1].y * R + 0.5), math.floor(c[1].z * R + 0.5),
			math.floor(c[2].x * R + 0.5), math.floor(c[2].y * R + 0.5), math.floor(c[2].z * R + 0.5) }
		list[i] = q
		sig = sig .. table.concat(q, ",") .. ";"
	end
	if (hull.SGCutSig or "") == sig then return end
	hull.SGCutSig = sig
	st.cuts = #list > 0 and list or nil
	if hull.SGRebuild and st.count and st.count > 0 then SpaceGrid.RebuildBody(hull) end   -- (mind what is welded on: sv_hull.lua)
end

local function rekey(hull)
	local keys, cuts
	for _, b in ipairs(hull.SGBreaches or {}) do
		if not (b.cut and IsValid(b.seal)) and not b.hatch then
			keys = keys or {}
			keys[b.key] = true
		end
		if b.cut and b.mn then
			cuts = cuts or {}
			cuts[#cuts + 1] = { b.mn, b.mx }
		end
	end
	hull.SGBreachKeys = keys
	hull.SGAirCache = nil
	setCuts(hull, cuts)
end

local function send(hull, to)
	net.Start("SpaceGrid.Breach")
	net.WriteEntity(hull)
	local list = hull.SGBreaches or {}
	local count = math.min(#list, 15)
	net.WriteUInt(count, 4)
	for i = 1, count do
		local b = list[i]
		net.WriteVector(b.lpos)
		net.WriteNormal(b.n)
		net.WriteFloat(b.patch or 0)
		net.WriteUInt(b.seed or 0, 8)
		net.WriteBool(b.thin or false)
		net.WriteBool(b.cut or false)
		net.WriteBool(b.cut and IsValid(b.seal) or false)
		if b.cut then net.WriteVector(b.mn or vector_origin) net.WriteVector(b.mx or vector_origin) end
		net.WriteBool(b.hatch or false)
		net.WriteBool(b.deep or false)
	end
	-- the patch plates that stay as marks where a hole was welded shut (the look only, cl_breach.lua)
	local marks = hull.SGPatches or {}
	net.WriteUInt(#marks, 4)
	for _, m in ipairs(marks) do
		net.WriteVector(m.lpos)
		net.WriteNormal(m.n)
		net.WriteUInt(m.seed or 0, 8)
		net.WriteBool(m.cut or false)
		net.WriteBool(m.deep or false)
	end
	if to then net.Send(to) else net.Broadcast() end
end

-- shut every open door of the room a place belongs to (the same search as SealedAt, but a door stops it and shuts)
local function sealRoom(hull, startKey, locked)
	local st = hull.SG
	local seen, queue, head, shut = { [startKey] = true }, { startKey }, 1, 0
	while head <= #queue and head < 400 do
		local key = queue[head]; head = head + 1
		local pid, sec = math.floor(key / 65536), key % 65536
		local p = st.parts[pid]
		if p then
			local def = SpaceGrid.Parts[p.t]
			local air = def.SGAir
			if air then
				for i, port in ipairs(def.ports) do
					if air.port[i] == sec and (not SpaceGrid.IsMount(port.type) or (p.links[i] and p.links[i].wall)) then
						local l = p.links[i]
						local o = l and st.parts[l[1]]
						if o then
							local odef = SpaceGrid.Parts[o.t]
							SpaceGrid.AirSection(odef, odef.ports[l[2]].pos)
							local k2 = o.id * 65536 + odef.SGAir.port[l[2]]
							if not seen[k2] then seen[k2] = true; queue[#queue + 1] = k2 end
						end
					end
				end
				for _, k2 in ipairs(SpaceGrid.HatchWays(hull, st, p, sec) or {}) do
					if not seen[k2] then seen[k2] = true; queue[#queue + 1] = k2 end
				end
				for _, pl in ipairs(air.planes) do
					if pl.kind == "door" then
						local g = hull.SGDoors and hull.SGDoors[pid]
						local d = g and g[pl.i]
						-- every door of the room shuts and locks (the door lock: E on it unlocks it again, so going in
						-- to patch the hole - and letting the air out behind - is a choice, never an accident)
						if IsValid(d) and d.SGSetOpen then
							if d.SGSetLocked and not d:GetLocked() then d:SGSetLocked(true) locked[#locked + 1] = d end
							if d:GetOpen() then d:SGSetOpen(false) end
							shut = shut + 1
						end
					end
				end
			end
		end
	end
	return shut
end

-- The wall a shot goes through, for the hole's look (cl_breach.lua sets a hole model on it and cuts the wall open):
-- the box of the part the shot enters nearest to the hit -> the place on its outside face (moved in from the wall's
-- edges so the hole lies whole on it), the face's normal, whether it is a thin wall (a hole can be cut through it) and
-- whether only the small hole fits; last: true when no hole fits there at all (a beam: a door's frame, a gate's post, a
-- bulkhead's edge). All in hull space; nil when the part has no such box there.
local WALL_BACK = 48
local AXES = { "x", "y", "z" }

-- The flat plates of a part (its own space): { n = out of the plate's face, pts = the face's corners in turn }, two for
-- each thin body (both faces). A sloping wall, a ramp's roof, a pane of glass are bodies with corners, not boxes.
local PLATE_THICK = 10
local function faceOf(pts, n, at)
	-- the corners that lie on the face, in turn round its middle
	local on, mid = {}, Vector(0, 0, 0)
	for _, v in ipairs(pts) do if math.abs(v:Dot(n) - at) < 0.8 then on[#on + 1] = v mid:Add(v) end end
	if #on < 3 then return nil end
	mid:Div(#on)
	local s = (on[1] - mid):GetNormalized()
	local u = n:Cross(s)
	table.sort(on, function(a, c) return math.atan2((a - mid):Dot(u), (a - mid):Dot(s)) < math.atan2((c - mid):Dot(u), (c - mid):Dot(s)) end)
	return { n = n, at = at, pts = on }
end
local function plates(def)
	if def.SGPlates then return def.SGPlates end
	local out = {}
	local function body(pts, thickest)
		local bn, bt, ba
		for i = 1, #pts - 2 do for j = i + 1, #pts - 1 do for k = j + 1, #pts do
			local n = (pts[j] - pts[i]):Cross(pts[k] - pts[i])
			if n:LengthSqr() > 1 then
				n:Normalize()
				local a, lo, hi = pts[i]:Dot(n), 0, 0
				for _, v in ipairs(pts) do local d = v:Dot(n) - a lo, hi = math.min(lo, d), math.max(hi, d) end
				if hi < 0.05 or lo > -0.05 then   -- (all on one side: a face of the body)
					if hi >= 0.05 then n, a, lo = -n, -a, -hi end
					if -lo <= thickest and (not bt or -lo < bt) then bn, bt, ba = n, -lo, a end
				end
			end
		end end end
		if not bn then return end
		out[#out + 1] = faceOf(pts, bn, ba)
		-- the other face: the one that looks the other way (a pane can be a little thicker at one end)
		local far = {}
		for _, v in ipairs(pts) do if v:Dot(bn) < ba - 0.8 then far[#far + 1] = v end end
		if #far >= 3 then
			local n = (far[2] - far[1]):Cross(far[3] - far[1]):GetNormalized()
			if n:Dot(bn) > 0 then n = -n end
			if n:Dot(bn) < -0.98 then out[#out + 1] = faceOf(far, n, far[1]:Dot(n)) end
		end
	end
	for _, h in ipairs(def.hulls or {}) do if #h <= 12 then body(h, PLATE_THICK) end end
	for _, bx in ipairs(def.boxes or {}) do
		local a, c = bx[1], bx[2]
		if math.min(math.abs(a.x - c.x), math.abs(a.y - c.y), math.abs(a.z - c.z)) <= PLATE_THICK then
			local pts = {}
			for i = 0, 7 do pts[i + 1] = Vector(i % 2 == 0 and a.x or c.x, math.floor(i / 2) % 2 == 0 and a.y or c.y, i < 4 and a.z or c.z) end
			body(pts, PLATE_THICK)
			out[#out].box = true
			if out[#out - 1] then out[#out - 1].box = true end
		end
	end
	def.SGPlates = out
	return out
end
-- how far a point on a plate's plane lies inside its nearest edge (below 0: beside the plate), and that edge's way in
local function inPlate(pl, q)
	local worst, way = math.huge, nil
	for i, a in ipairs(pl.pts) do
		local e = (pl.pts[i % #pl.pts + 1] - a)
		if e:LengthSqr() > 0.01 then
			local w = pl.n:Cross(e) w:Normalize()
			local d = (q - a):Dot(w)
			if d < worst then worst, way = d, w end
		end
	end
	return worst, way
end
-- the place nearest to q where a hole with this rim lies whole on the plate, or nil
local function fitOn(pl, q, rim)
	q = q - pl.n * (q:Dot(pl.n) - pl.at)
	for _ = 1, 40 do
		local d, way = inPlate(pl, q)
		if d >= rim - 0.5 then return q end
		q = q + way * (rim - d)
	end
	return nil
end
local RIM, RIM_SMALL = 46, 22

local function wallAt(part, def, lpos, dir)
	if not (def.boxes or def.hulls) then return nil end
	local o = WorldToLocal(lpos - dir * WALL_BACK, angle_zero, part.pos, part.ang)
	local d = WorldToLocal(dir, angle_zero, vector_origin, part.ang)
	local best, bt, bax, bsign
	for _, bx in ipairs(def.boxes or {}) do
		local mn, mx = bx[1], bx[2]
		local t0, t1, ax, sg = -math.huge, math.huge, nil, 0
		for _, k in ipairs(AXES) do
			local lo, hi = math.min(mn[k], mx[k]), math.max(mn[k], mx[k])
			if math.abs(d[k]) < 1e-6 then
				if o[k] < lo or o[k] > hi then t0 = math.huge end
			else
				local a, b, s = (lo - o[k]) / d[k], (hi - o[k]) / d[k], -1
				if a > b then a, b, s = b, a, 1 end
				if a > t0 then t0, ax, sg = a, k, s end
				if b < t1 then t1 = b end
			end
		end
		if ax and t0 <= t1 and t0 >= 0 and t0 <= WALL_BACK + B.DEPTH then
			local off = math.abs(t0 - WALL_BACK)
			if not bt or off < bt then best, bt, bax, bsign = { bx, t0 }, off, ax, sg end
		end
	end
	-- a sloping wall or a pane nearer to the hit than any box (they stand between the boxes)
	local pbest, pt
	for _, pl in ipairs(plates(def)) do
		local dn = d:Dot(pl.n)
		if not pl.box and dn < -0.05 then
			local t = (pl.at - o:Dot(pl.n)) / dn
			local off = math.abs(t - WALL_BACK)
			if t >= 0 and t <= WALL_BACK + B.DEPTH and (not bt or off < bt) and (not pt or off < pt) and inPlate(pl, o + d * t) > -2 then pbest, pt = pl, off end
		end
	end
	local function give(q, n, thin, small, beam)
		return LocalToWorld(q, angle_zero, part.pos, part.ang), (LocalToWorld(n, angle_zero, vector_origin, part.ang)), thin, small, beam
	end
	-- the place nearest to q on a plate of this side (n) that a hole fits on: here, or on the one next to it
	local function onPlate(q, n, first)
		for _, rim in ipairs({ RIM, RIM_SMALL }) do
			local bq, bn, bd
			if first then bq, bn = fitOn(first, q, rim), first.n end
			if not bq then
				for _, pl in ipairs(plates(def)) do
					if pl.n:Dot(n) > 0.99 and math.abs(pl.at - q:Dot(pl.n)) < 5 then
						local f = fitOn(pl, q, rim)
						local dist = f and f:DistToSqr(q)
						if f and dist < 160 * 160 and (not bd or dist < bd) then bq, bn, bd = f, pl.n, dist end
					end
				end
			end
			if bq then return give(bq, bn, true, rim == RIM_SMALL) end
		end
	end
	if pbest then
		local q = o + d * ((pbest.at - o:Dot(pbest.n)) / d:Dot(pbest.n))
		local w, wn, thin, small = onPlate(q, pbest.n, pbest)
		if w then return w, wn, thin, small end
		return give(q, pbest.n, false, true, true)
	end
	if not best then return nil end
	local mn, mx = best[1][1], best[1][2]
	local q = o + d * best[2]
	local hit = q * 1
	local thin = math.abs(mx[bax] - mn[bax]) <= PLATE_THICK
	local small, beam, strip = false, false, false
	-- Where on the wall: the hole's rim (up to 40 from its middle) whole on this wall plate and 6 clear of the room's
	-- other walls, its soot (58) whole on the part's side; on a narrow wall the small hole (22 / 26 / 52); else the
	-- plate's middle and no cut. Then towards the middle of the wall panel (a mount place of that side): the ribs
	-- between the panels stay whole. A ceiling too (it was left out for its lamps: a roof hole then lay across a rib and
	-- half over a lamp - now it takes the panel's lamp out whole).
	local ext = def.SGBreachExt
	if not ext then
		local emn, emx = Vector(math.huge, math.huge, math.huge), Vector(-math.huge, -math.huge, -math.huge)
		for _, bx in ipairs(def.boxes) do
			for _, k in ipairs(AXES) do
				emn[k] = math.min(emn[k], bx[1][k], bx[2][k])
				emx[k] = math.max(emx[k], bx[1][k], bx[2][k])
			end
		end
		ext = { emn, emx }
		def.SGBreachExt = ext
	end
	local inner = q + d * 20
	local room
	for _, r in ipairs(def.rooms or {}) do
		if inner:WithinAABox(r[1], r[2]) then room = r break end
	end
	local port, pd
	do
		for _, f in ipairs(def.ports) do
			if SpaceGrid.IsMount(f.type) and f.dir[bax] * bsign > 0.99 and math.abs(f.pos[bax] - q[bax]) < 2 then
				local dist = f.pos:DistToSqr(q)
				if not pd or dist < pd then port, pd = f, dist end
			end
		end
	end
	for _, k in ipairs(AXES) do
		if k ~= bax then
			local function range(rim, wall, soot)
				local lo, hi = math.min(mn[k], mx[k]) + rim, math.max(mn[k], mx[k]) - rim
				lo, hi = math.max(lo, ext[1][k] + soot), math.min(hi, ext[2][k] - soot)
				if room then lo, hi = math.max(lo, room[1][k] + wall), math.min(hi, room[2][k] - wall) end
				return lo, hi
			end
			local lo, hi = range(40, 46, 58)
			if lo > hi then small = true lo, hi = range(22, 26, 52) end
			-- (a door's or gate's own strip of wall: its drawn frame covers all of it, a small hole would lie behind the frame)
			if lo > hi and def.door and ext[2][k] - ext[1][k] <= 104 then strip = true end
			if lo > hi then thin, beam = false, true lo = (math.min(mn[k], mx[k]) + math.max(mn[k], mx[k])) / 2 hi = lo end
			if port then
				-- (right on the panel's middle: a ceiling's lamp is torn out whole, and the long hole kept clear of the ribs -
				-- 12 off the middle, it reached the rib of a hangar wall)
				local plo, phi = math.max(lo, port.pos[k]), math.min(hi, port.pos[k])
				if plo <= phi then lo, hi = plo, phi end
			end
			q[k] = math.Clamp(q[k], lo, hi)
		end
	end
	local n = Vector(0, 0, 0)
	n[bax] = bsign
	-- (too narrow a wall for any hole, as beside a cockpit's glass: the nearest one of that side it fits on)
	if not thin and not strip then
		local w, wn, th, sm = onPlate(hit, n)
		if w then return w, wn, th, sm end
	end
	return give(q, n, thin, small, beam)
end

-- A hit on a beam: the wall beside it that tears instead - of another part of the ship, on the same side of it and in
-- line with it, the nearest one within BESIDE. (a hole drawn on a gate's post was splinters sticking out of a whole beam,
-- on a bulkhead's edge its soot hung in the air beside the ship.) -> the place, that part; nil: none.
local BESIDE = 220
local function wallBeside(st, part, at, n)
	local best, bpart, bd
	for pid, o in pairs(st.parts) do
		if pid ~= part.id and o.mn and at:WithinAABox(o.mn - Vector(BESIDE, BESIDE, BESIDE), o.mx + Vector(BESIDE, BESIDE, BESIDE)) then
			local odef = SpaceGrid.Parts[o.t]
			local q = WorldToLocal(at, angle_zero, o.pos, o.ang)
			local ln = WorldToLocal(n, angle_zero, vector_origin, o.ang)
			for _, pl in ipairs((odef.boxes or odef.hulls) and plates(odef) or {}) do
				if pl.n:Dot(ln) > 0.99 and math.abs(pl.at - q:Dot(pl.n)) < 24 then
					local f = fitOn(pl, q, RIM) or fitOn(pl, q, RIM_SMALL)
					local dist = f and f:DistToSqr(q)
					if f and dist < BESIDE * BESIDE and (not bd or dist < bd) then
						-- (a wall with a room behind it, not a wing's or a tower's)
						local w = LocalToWorld(f, angle_zero, o.pos, o.ang)
						if SpaceGrid.StatePartAt(st, w - n * B.DEPTH, 0) == o then best, bpart, bd = w, o, dist end
					end
				end
			end
		end
	end
	return best, bpart
end

-- A hole that lies on no wall plate of its part (an end wall, a dome's glass, a thick wall): looked for on the hull's real
-- surface, square to it, with flat wall all round it - at the hit, else a little beside it, else the small hole. -> the
-- place, the way out, whether only the small one fits, and how thick the wall is there; nil: it fits nowhere there.
local RING = {}
for k = 0, 7 do RING[k + 1] = { math.cos(k * math.pi / 4), math.sin(k * math.pi / 4) } end
local function onSurface(hull, lpos, dir)
	local function hit(from, to)
		local tr = util.TraceLine({ start = hull:LocalToWorld(from), endpos = hull:LocalToWorld(to), filter = function(e) return e == hull end })
		if tr.Hit and not tr.StartSolid then return tr end
	end
	local tr = hit(lpos - dir * 40, lpos + dir * 40)
	if not tr then return nil end
	local at = hull:WorldToLocal(tr.HitPos)
	local n = hull:WorldToLocal(hull:GetPos() + tr.HitNormal)
	local a = n:Angle()
	local r, u = a:Right(), a:Up()
	local function flat(c, rad)
		for _, o in ipairs(RING) do
			local q = c + r * (o[1] * rad) + u * (o[2] * rad)
			local t = hit(q + n * 24, q - n * 24)
			if not t or math.abs(t.Fraction * 48 - 24) > 3 then return false end
		end
		return true
	end
	for _, rad in ipairs({ 44, 22 }) do
		for _, off in ipairs({ 0, 14, 28, 42 }) do
			for i = 1, off == 0 and 1 or 8 do
				local c = at + r * (RING[i][1] * off) + u * (RING[i][2] * off)
				if flat(c, rad) then
					-- measured from the room's side; not the same all round (or the room is full there): nil
					local thick
					for k = 0, 8, 2 do
						local q = k == 0 and c or c + r * (RING[k][1] * 18) + u * (RING[k][2] * 18)
						local t = hit(q - n * 34, q)
						local d = t and (1 - t.Fraction) * 34 or 0
						if d < 0.5 or thick and math.abs(d - thick) > 1.5 then thick = nil break end
						thick = thick or d
					end
					return c, n, rad == 22, thick
				end
			end
		end
	end
	return nil
end

-- does a place in a wall (hull space) lie in one of the ship's end walls? (They come and go with what is joined there.)
local function inEndWall(st, p)
	for _, e in pairs(SpaceGrid.StateEnds(st)) do
		local def = SpaceGrid.Parts[e.t]
		local q = WorldToLocal(p, angle_zero, e.pos, e.ang)
		for _, bx in ipairs(def and def.boxes or {}) do
			if q:WithinAABox(bx[1] - Vector(0.5, 0.5, 0.5), bx[2] + Vector(0.5, 0.5, 0.5)) then return true end
		end
	end
	return false
end
local function endGone(st, b) return b.wall and not inEndWall(st, b.lpos - b.n * 4) end

-- tear a hole at a place of the hull (hull space) for a shot travelling along dir (hull space); nil when it can not be
-- (look: 0..254 picks the hole's shape and turn - for tests; random without)
function B.Tear(hull, lpos, dir, look)
	local st = hull.SG
	if not (st and CV:GetBool()) then return nil end
	local list = hull.SGBreaches or {}
	local holes = 0
	for _, b in ipairs(list) do
		if not b.hatch then
			holes = holes + 1
			if b.lpos:DistToSqr(lpos) < B.APART * B.APART then return nil end
		end
	end
	if holes >= B.MAX then return nil end
	dir = dir:GetNormalized()
	local inner = lpos + dir * B.DEPTH
	local part = SpaceGrid.StatePartAt(st, inner, 0)
	if not part then return nil end
	-- (only a wall with a room behind it: SealedAt answers nil for no part, and a room that is already open counts too)
	if SpaceGrid.SealedAt(hull, inner) == nil then return nil end
	local def = SpaceGrid.Parts[part.t]
	local q = WorldToLocal(inner, angle_zero, part.pos, part.ang)
	-- the hole sits on the wall's outside face, square to it; its look: one of three shapes and a turn (seed)
	local wpos, wn, thin, small, beam = wallAt(part, def, lpos, dir)
	if beam then
		local at, o = wallBeside(st, part, wpos, wn)
		if not o then return nil end   -- (nothing but beams here: they hold)
		part, def, dir = o, SpaceGrid.Parts[o.t], -wn
		wpos, wn, thin, small, beam = wallAt(part, def, at, dir)
		if not wpos or beam then return nil end
		inner = wpos + dir * B.DEPTH
		if SpaceGrid.SealedAt(hull, inner) == nil then return nil end
		q = WorldToLocal(inner, angle_zero, part.pos, part.ang)
	end
	if wpos then
		for _, o in ipairs(list) do if not o.hatch and o.lpos:DistToSqr(wpos) < B.APART * B.APART then return nil end end
		-- not in or right beside a doorway cut into this wall (sh_core.lua): there is no wall to tear there
		local lw = WorldToLocal(wpos, angle_zero, part.pos, part.ang)
		for _, d in ipairs(SpaceGrid.PartWallDoors(st, part) or {}) do
			local r = lw - d.c
			if math.abs(r:Dot(d.n)) < 16 and math.abs(r:Dot(d.s)) < d.hw + 50 and math.abs(r:Dot(d.u)) < d.hh + 50 then return nil end
		end
		lpos = wpos
	end
	local deep
	if not (wpos and thin) then
		local at, n, sm, thick = onSurface(hull, lpos, wpos and -wn or dir)
		if not at then
			if not wpos then return nil end
			at, n, sm = wpos, wn, small
		end
		-- (a plate as thin as a side wall or an end wall's thickness is cut through, any other shows the dark sheet)
		thin = thick ~= nil and (thick < 10.5 or thick > 15 and thick < 17.8)
		deep = thin and thick > 10.5
		for _, o in ipairs(list) do if not o.hatch and o.lpos:DistToSqr(at) < B.APART * B.APART then return nil end end
		lpos, wn, small = at, n, sm
	end
	local seed = look or math.random(0, 254)
	if small then seed = seed - seed % 3 + 2 end   -- (shape = seed % 3 + 1: only the small puncture fits a narrow wall)
	local b = { pid = part.id, lpos = lpos, n = wn or -dir, key = part.id * 65536 + SpaceGrid.AirSection(def, q), t = CurTime(), patch = 0,
		seed = seed, thin = thin or false, deep = deep or nil }
	b.wall = inEndWall(st, lpos - b.n * 4) or nil
	if b.wall and not b.thin then b.deep = true end   -- (not cut through: that model's dark sheet lies over the end wall's lamps)
	-- (a patch plate that was here is torn off with the wall)
	local marks = hull.SGPatches
	if marks then for i = #marks, 1, -1 do if marks[i].lpos:DistToSqr(lpos) < 110 * 110 then table.remove(marks, i) end end end
	list[#list + 1] = b
	hull.SGBreaches = list
	b.locked = {}
	sealRoom(hull, b.key, b.locked)
	rekey(hull)
	send(hull)
	local snd = SpaceGrid.Sounds and SpaceGrid.Sounds.breach
	if snd then SpaceGrid.Play(hull:LocalToWorld(lpos), snd.tear, 90, 1) end
	hook.Run("SpaceGrid.Breached", hull, b)
	return b
end

-- a boarding tube's opening (spacegrid_boarding.lua): part, the middle of the opening on the wall's outside face and its
-- normal out of the ship (hull space), the box the collision leaves out (hull space), the tube that seals it
function B.Cut(hull, part, lpos, n, mn, mx, seal)
	local st = hull.SG
	if not (st and part) then return nil end
	local def = SpaceGrid.Parts[part.t]
	local q = WorldToLocal(lpos - n * 24, angle_zero, part.pos, part.ang)
	local list = hull.SGBreaches or {}
	local b = { pid = part.id, lpos = lpos, n = n, key = part.id * 65536 + SpaceGrid.AirSection(def, q), t = CurTime(), patch = 0,
		seed = 0, thin = true, cut = true, mn = mn, mx = mx, seal = seal, locked = {} }
	list[#list + 1] = b
	hull.SGBreaches = list
	rekey(hull)
	send(hull)
	return b
end

-- a pod dock's inside hatch (spacegrid_pod_dock.lua): open = the wall cut open round the way for the look only (the
-- hull, the dock's part id, the way's middle on the wall's outside face and its normal out of the ship, hull space);
-- returns the record. Shut: B.Hatch(hull, nil, nil, nil, rec) takes that record away again.
function B.Hatch(hull, pid, lpos, n, rec)
	if not IsValid(hull) then return nil end
	local list = hull.SGBreaches or {}
	if rec then
		local i = table.KeyFromValue(list, rec)
		if i then
			table.remove(list, i)
			send(hull)
		end
		return nil
	end
	if not (pid and lpos and n) then return nil end
	local b = { pid = pid, lpos = lpos, n = n, key = 0, t = CurTime(), patch = 0, seed = 0, thin = true, hatch = true, locked = {} }
	list[#list + 1] = b
	hull.SGBreaches = list
	send(hull)
	return b
end

-- the tube let go of its opening: a hole like the others now (the room loses its air, its doors lock), or - breaches
-- switched off by the admin - the wall is whole again at once
function B.Unseal(hull, b)
	if not (IsValid(hull) and b) then return end
	b.seal = nil
	local list = hull.SGBreaches or {}
	local i = table.KeyFromValue(list, b)
	if not i then return end
	if not CV:GetBool() then
		B.Remove(hull, i)
		return
	end
	b.t = CurTime()
	sealRoom(hull, b.key, b.locked)
	rekey(hull)
	send(hull)
	local snd = SpaceGrid.Sounds and SpaceGrid.Sounds.breach
	if snd then SpaceGrid.Play(hull:LocalToWorld(b.lpos), snd.tear, 85, 1) end
end

-- the doors a hole that is gone had locked open up again (unless another hole still holds them)
local function unlockOf(list, b)
	for _, d in ipairs(b.locked or {}) do
		local held = false
		for _, o in ipairs(list) do for _, d2 in ipairs(o.locked or {}) do if d2 == d then held = true end end end
		if IsValid(d) and not held and d:GetLocked() then d:SGSetLocked(false) end
	end
end

function B.Remove(hull, i)
	local list = hull.SGBreaches
	if not (list and list[i]) then return end
	local b = table.remove(list, i)
	unlockOf(list, b)
	rekey(hull)
	send(hull)
end

-- after a rebuild: holes of parts that are gone go too; the others keep their place (part ids stay)
function B.Check(hull)
	local list, st = hull.SGBreaches, hull.SG
	if not st then return end
	local marks, gone = hull.SGPatches, false
	-- (an end wall is gone once something is joined there, or the end was opened: its hole and its patch plate too)
	if marks then
		for i = #marks, 1, -1 do if not st.parts[marks[i].pid] or endGone(st, marks[i]) then table.remove(marks, i) gone = true end end
	end
	if not list then
		if gone then send(hull) end
		return
	end
	local n = #list
	-- (a part taken off or cut away takes its hole along: the doors that hole locked unlock, as when it is patched)
	local dropped = {}
	for i = n, 1, -1 do if not st.parts[list[i].pid] or endGone(st, list[i]) then dropped[#dropped + 1] = table.remove(list, i) end end
	for _, b in ipairs(dropped) do unlockOf(list, b) end
	if #list ~= n then rekey(hull) send(hull) elseif gone then send(hull) end
end

-- a ship cut in two (sv_hull.lua splitOff): the holes and patch plates of the cut-off parts go with them to the new
-- piece (newId: old part id -> the piece's part id; at, ang: where the piece's origin sat in the old ship). The old ship
-- drops them itself (B.Check at its Commit). The piece's doors are made at its Commit: its holes shut them a moment later.
-- join: the other way round, a ship joined onto another one (sv_hull.lua MergeAt) - at, ang is where the joined ship's
-- origin sits in the other's space. `from` may be a table with the two lists (the joined ship itself is gone by then).
function B.Carry(from, to, newId, at, ang, join)
	if not (from and IsValid(to)) then return end
	local into = join and LocalToWorld or WorldToLocal
	local function move(e)
		local id = newId[e.pid]
		if not id then return nil end
		local lp = into(e.lpos, angle_zero, at, ang)
		local n = into(e.n, angle_zero, vector_origin, ang)
		return id, lp, n
	end
	local holes, marks = {}, {}
	for _, b in ipairs(from.SGBreaches or {}) do
		local id, lp, n = move(b)
		if id and not b.hatch then   -- (an open hatch is its dock's: the dock shuts it, the piece does not take it along)
			local h = { pid = id, lpos = lp, n = n, key = id * 65536 + b.key % 65536, t = b.t, patch = b.patch,
				seed = b.seed, thin = b.thin, deep = b.deep, wall = b.wall, locked = {} }
			if b.cut and b.mn then
				local p1, p2 = into(b.mn, angle_zero, at, ang), into(b.mx, angle_zero, at, ang)
				h.cut, h.seal = true, b.seal
				h.mn = Vector(math.min(p1.x, p2.x), math.min(p1.y, p2.y), math.min(p1.z, p2.z))
				h.mx = Vector(math.max(p1.x, p2.x), math.max(p1.y, p2.y), math.max(p1.z, p2.z))
				if IsValid(b.seal) and b.seal.SGMoved then b.seal:SGMoved(b, to, h) end
			end
			if not endGone(to.SG, h) then holes[#holes + 1] = h end
		end
	end
	for _, m in ipairs(from.SGPatches or {}) do
		local id, lp, n = move(m)
		if id then
			local k = { pid = id, lpos = lp, n = n, seed = m.seed, cut = m.cut, deep = m.deep, wall = m.wall }
			if not endGone(to.SG, k) then marks[#marks + 1] = k end
		end
	end
	if #holes == 0 and #marks == 0 then return end
	-- (what the other ship has already stays)
	local had, hadMarks = to.SGBreaches or {}, to.SGPatches or {}
	for i, b in ipairs(holes) do table.insert(had, i, b) end
	table.Add(hadMarks, marks)
	while #hadMarks > B.MARKS do table.remove(hadMarks, 1) end
	to.SGBreaches = #had > 0 and had or nil
	to.SGPatches = #hadMarks > 0 and hadMarks or nil
	rekey(to)
	send(to)
	if #holes > 0 then
		timer.Simple(0, function()
			if not IsValid(to) then return end
			for _, b in ipairs(to.SGBreaches or {}) do
				if not b.hatch and not (b.cut and IsValid(b.seal)) then sealRoom(to, b.key, b.locked) end
			end
		end)
	end
end

-- heavy hits on a ship (its hull body takes the hits of all its parts)
hook.Add("EntityTakeDamage", "SpaceGrid.Breach", function(ent, dmg)
	if not ent.SpaceGridHull or not CV:GetBool() or ent.SGWreck then return end
	local f = StarGate and StarGate.HullFactor and StarGate.HullFactor(dmg)
		or (SpaceGrid.Weapons and SpaceGrid.Weapons.HullFactor and SpaceGrid.Weapons.HullFactor(dmg)) or 1
	local eff = dmg:GetDamage() * f
	if eff < B.MIN then return end
	if eff < B.SURE and math.random() > B.CHANCE then return end
	local pos = dmg:GetDamagePosition()
	if pos == vector_origin then return end
	local force = dmg:GetDamageForce()
	local dir = force:LengthSqr() > 1 and force or (ent:WorldSpaceCenter() - pos)
	local lpos = ent:WorldToLocal(pos)
	local ldir = ent:WorldToLocal(ent:GetPos() + dir:GetNormalized()) -- (a direction into hull space)
	B.Tear(ent, lpos, ldir)
end)

-- patching: hold E on a hole
local function aimed(ply)
	local eye, aim = ply:EyePos(), ply:GetAimVector()
	for _, hull in ipairs(ents.FindByClass("spacegrid_hull")) do
		local list = hull.SGBreaches
		if list and #list > 0 then
			for i, b in ipairs(list) do
				if (b.cut and IsValid(b.seal)) or b.hatch then continue end   -- (a tube's opening while the tube holds it, an open pod hatch: nothing to patch)
				local wp = hull:LocalToWorld(b.lpos)
				local to = wp - eye
				local d = to:Length()
				if d < B.REACH and to:GetNormalized():Dot(aim) > 0.9 then return hull, i, b end
			end
		end
	end
end

local working = {}
hook.Add("KeyPress", "SpaceGrid.BreachPatch", function(ply, key)
	if key ~= IN_USE then return end
	local hull, _, b = aimed(ply)
	if hull then working[ply] = { hull = hull, b = b, last = CurTime() } end
end)
hook.Add("KeyRelease", "SpaceGrid.BreachPatch", function(ply, key)
	if key == IN_USE then working[ply] = nil end
end)
local nextThink = 0
hook.Add("Think", "SpaceGrid.BreachPatch", function()
	if not next(working) then return end
	local now = CurTime()
	if now < nextThink then return end
	nextThink = now + 0.1
	for ply, w in pairs(working) do
		local hull = w.hull
		if not (IsValid(ply) and ply:Alive() and IsValid(hull) and ply:KeyDown(IN_USE)) then working[ply] = nil else
			local h2, i, b = aimed(ply)
			if h2 ~= hull or b ~= w.b then working[ply] = nil else
				local first = (b.patch or 0) <= 0
				b.patch = (b.patch or 0) + (now - w.last) / B.PATCH
				w.last = now
				-- (the welding sparks are the client's, along the plate's seam: cl_breach.lua)
				if b.patch >= 1 then
					working[ply] = nil
					-- the plate stays on the wall as a mark until the part is rebuilt
					local marks = hull.SGPatches or {}
					hull.SGPatches = marks
					if #marks >= B.MARKS then table.remove(marks, 1) end
					marks[#marks + 1] = { pid = b.pid, lpos = b.lpos, n = b.n, seed = b.seed, cut = b.cut, deep = b.deep, wall = b.wall }
					B.Remove(hull, i)
					local snd = SpaceGrid.Sounds and SpaceGrid.Sounds.breach
					if snd then SpaceGrid.Play(hull:LocalToWorld(b.lpos), snd.patched, 70, 0.7) end
					hook.Run("SpaceGrid.BreachPatched", hull, b, ply)
				elseif first or math.floor(b.patch * 4) ~= (b.sentQ or -1) then
					-- (the progress: at the start and at every quarter. The quarter that was sent is kept - guessing it from
					-- one step back missed a quarter when a step came late, and the plate stood still near the end)
					b.sentQ = math.floor(b.patch * 4)
					send(hull)
				end
			end
		end
	end
end)

-- the holes of one ship to one player, with the parts list his game asked for (sv_hull.lua): a ship made this instant (a
-- piece cut off) is not known to the players' games yet, and they throw away what is sent about it
function B.SendTo(hull, ply)
	if (hull.SGBreaches and #hull.SGBreaches > 0) or (hull.SGPatches and #hull.SGPatches > 0) then send(hull, ply) end
end

-- a player who joins late sees the holes
hook.Add("PlayerInitialSpawn", "SpaceGrid.Breach", function(ply)
	timer.Simple(5, function()
		if not IsValid(ply) then return end
		for _, hull in ipairs(ents.FindByClass("spacegrid_hull")) do
			if (hull.SGBreaches and #hull.SGBreaches > 0) or (hull.SGPatches and #hull.SGPatches > 0) then send(hull, ply) end
		end
	end)
end)
