-- SpaceGrid: cheaper drawing of big ships. One model per part costs a handful of draw calls each: 512 parts halve the
-- frame rate, 2197 parts leave 35 fps (measured). So a ship that has been left alone for a moment is "baked":
-- the parts of one block of space (CELL units) become a few merged meshes, one per material, and their single
-- models go away. A part that is touched (added to, taken off) turns its block back into single models at once,
-- so building never waits for a bake; baking runs in small slices of a frame.
-- Switch: spacegrid_mesh 0 / 1 (client), on by default: measured 45 -> 249 fps at 2197 parts, 148 -> 254 fps
-- on 256 real kit parts, close-up pictures compared with the single models.
local cv = CreateClientConVar("spacegrid_mesh", "1", true, false, "SpaceGrid: draw ships that are left alone as a few merged meshes (1) or one model per part (0)")

local CELL = 512         -- a block of space that is baked as one (64 S cells)
local MAXV = 24000       -- vertices per mesh (the engine's limit is 65535; smaller = shorter single hitch)
local CALM = 1.5         -- seconds without a change before a hull is baked
local SLICE = 0.003      -- seconds of baking per frame
local ROOT_MODEL = "models/props_junk/popcan01a.mdl"
local TRANSLUCENT = 2097152   -- MATERIAL_VAR_TRANSLUCENT

-- the direction in which the texture's u grows across a triangle (model space)
local function faceTangent(a, b, c)
	if not (a and b and c) then return 1, 0, 0 end
	local e1x, e1y, e1z = b.pos.x - a.pos.x, b.pos.y - a.pos.y, b.pos.z - a.pos.z
	local e2x, e2y, e2z = c.pos.x - a.pos.x, c.pos.y - a.pos.y, c.pos.z - a.pos.z
	local dv1, dv2 = (b.v or 0) - (a.v or 0), (c.v or 0) - (a.v or 0)
	local det = ((b.u or 0) - (a.u or 0)) * dv2 - ((c.u or 0) - (a.u or 0)) * dv1
	if math.abs(det) < 1e-12 then return e1x, e1y, e1z end
	return (e1x * dv2 - e2x * dv1) / det, (e1y * dv2 - e2y * dv1) / det, (e1z * dv2 - e2z * dv1) / det
end

-- A model's triangles as plain numbers, 12 per corner: position, normal, u v, tangent (x y z, handedness). Kept as
-- numbers, not as the game's tables of vectors: hundreds of thousands of small objects made the Lua garbage collector
-- stall frames for 40-60 ms while a big ship was baked (measured; with the collector paused: 25 ms). The
-- bump-mapped materials need a tangent on every corner (a missing one draws black): taken from the model where it has
-- one, else from the triangle's texture directions; then made square to the normal.
local VS = 12
local function flatten(tris)
	local out, o = {}, 0
	local tx, ty, tz
	for i = 1, #tris do
		local v = tris[i]
		local nx, ny, nz = v.normal.x, v.normal.y, v.normal.z
		if i % 3 == 1 then tx, ty, tz = faceTangent(tris[i], tris[i + 1], tris[i + 2]) end
		local ax, ay, az, aw = tx, ty, tz, 1
		local ud, vt = v.userdata, v.tangent
		if ud and ud[1] * ud[1] + ud[2] * ud[2] + ud[3] * ud[3] > 0.25 then
			ax, ay, az = ud[1], ud[2], ud[3]
			if ud[4] and ud[4] ~= 0 then aw = ud[4] end
		elseif vt and vt.x * vt.x + vt.y * vt.y + vt.z * vt.z > 0.25 then
			ax, ay, az = vt.x, vt.y, vt.z
		end
		local d = ax * nx + ay * ny + az * nz
		ax, ay, az = ax - nx * d, ay - ny * d, az - nz * d
		local l = math.sqrt(ax * ax + ay * ay + az * az)
		if l < 0.001 then
			if math.abs(nz) < 0.9 then ax, ay, az = -ny, nx, 0 else ax, ay, az = 0, -nz, ny end
			l = math.sqrt(ax * ax + ay * ay + az * az)
		end
		out[o + 1], out[o + 2], out[o + 3] = v.pos.x, v.pos.y, v.pos.z
		out[o + 4], out[o + 5], out[o + 6] = nx, ny, nz
		out[o + 7], out[o + 8] = v.u or 0, v.v or 0
		out[o + 9], out[o + 10], out[o + 11], out[o + 12] = ax / l, ay / l, az / l, aw
		o = o + VS
	end
	return out, #tris
end

-- the triangles of a part model, per material (kept for the session)
local modelCache = {}
local function modelData(model, skin)
	local id = model .. "#" .. (skin or 0)
	local d = modelCache[id]
	if d == nil then
		d = false
		local meshes = util.GetModelMeshes(model, 0, 0, skin or 0)
		if meshes then
			d = {}
			for _, m in ipairs(meshes) do
				local mat = Material(m.material)
				if mat and not mat:IsError() and m.triangles and #m.triangles > 0 then
					-- (a ceiling / floor material that looks like the hull or deck goes into that mesh while unpainted, sh_paint.lua)
					local twin = SpaceGrid.PaintTwinOf and SpaceGrid.PaintTwinOf(m.material)
					local tmat = twin and Material(twin)
					if tmat and tmat:IsError() then twin, tmat = nil, nil end
					local buf, nv = flatten(m.triangles)
					d[#d + 1] = { name = twin or m.material, mat = tmat or mat, buf = buf, nv = nv, trans = bit.band(mat:GetInt("$flags") or 0, TRANSLUCENT) ~= 0,
						surf = SpaceGrid.PaintSurfaceOf and SpaceGrid.PaintSurfaceOf(m.material) }
				end
			end
			if #d == 0 then d = false end
			-- the box the model is drawn in (things flickered "when moving the mouse left right" - a block's render box came from
			-- its parts' collision boxes, and 265 of 292 parts are drawn past theirs: a whip antenna 110 units, a dome 60,
			-- engine bands and door frames 9. That piece vanished as the box left the screen.)
			if d then
				local a, z = Vector(math.huge, math.huge, math.huge), Vector(-math.huge, -math.huge, -math.huge)
				for _, md in ipairs(d) do
					local s = md.buf
					for q = 0, (md.nv - 1) * VS, VS do
						local x, y, w = s[q + 1], s[q + 2], s[q + 3]
						if x < a.x then a.x = x end if y < a.y then a.y = y end if w < a.z then a.z = w end
						if x > z.x then z.x = x end if y > z.y then z.y = y end if w > z.z then z.z = w end
					end
				end
				d.vmn, d.vmx = a, z
			end
		end
		modelCache[id] = d
	end
	return d
end

-- ---- doorways cut into walls (sh_core.lua, doorways in walls): a part's triangles less its doorways, and a frame round
-- each - a gold frame like the room kit's doorways and a deck plate over the threshold. Made once per model and set of
-- doorways; the baker and the part's own drawing (PartMeshHelper) use it.
local CUT_OUT, CUT_IN = 2.5, 4.6       -- the wall is taken away from 2.5 outside its face (bands, lines) to its thickness + 4.6 in
local EPS = 0.01

-- a convex polygon (corners: arrays of VS numbers) split at coordinate `axis` = v: the part below, the part above
local function splitPoly(poly, axis, v)
	local lo, hi, n = {}, {}, #poly
	for i = 1, n do
		local a, b = poly[i], poly[i % n + 1]
		local da, db = a[axis] - v, b[axis] - v
		if da <= 0 then lo[#lo + 1] = a end
		if da >= 0 then hi[#hi + 1] = a end
		if (da < 0 and db > 0) or (da > 0 and db < 0) then
			local t, m = da / (da - db), {}
			for k = 1, VS do m[k] = a[k] + (b[k] - a[k]) * t end
			lo[#lo + 1] = m
			hi[#hi + 1] = m
		end
	end
	return lo, hi
end

-- the pieces of a polygon outside a box (mn, mx: arrays x y z), added to `out`
local function subtractBox(poly, mn, mx, out)
	local rest = poly
	for axis = 1, 3 do
		local lo, hi = splitPoly(rest, axis, mn[axis] + EPS)
		if #lo >= 3 then out[#out + 1] = lo end
		if #hi < 3 then return end
		lo, rest = splitPoly(hi, axis, mx[axis] - EPS)
		if #rest >= 3 then out[#out + 1] = rest end
		rest = lo
		if #rest < 3 then return end
	end
	-- (what is left lies in the box: taken away)
end

-- texture coordinates of a deck face as the model has them: u, v as straight functions of x, y (read off one of its
-- triangles; nil when it has none facing up)
local function deckUV(md)
	local s = md and md.buf
	if not s then return nil end
	for q = 0, (md.nv - 3) * VS, VS * 3 do
		if s[q + 6] > 0.9 then
			local x1, y1, x2, y2, x3, y3 = s[q + 1], s[q + 2], s[q + VS + 1], s[q + VS + 2], s[q + 2 * VS + 1], s[q + 2 * VS + 2]
			local det = x1 * (y2 - y3) - y1 * (x2 - x3) + (x2 * y3 - x3 * y2)
			if math.abs(det) > 1 then
				local function fit(k)
					local a1, a2, a3 = s[q + k], s[q + VS + k], s[q + 2 * VS + k]
					local a = (a1 * (y2 - y3) - y1 * (a2 - a3) + (a2 * y3 - a3 * y2)) / det
					local b = (x1 * (a2 - a3) - a1 * (x2 - x3) + (x2 * a3 - x3 * a2)) / det
					local c = (x1 * (y2 * a3 - y3 * a2) - y1 * (x2 * a3 - x3 * a2) + a1 * (x2 * y3 - x3 * y2)) / det
					return { a, b, c }
				end
				return { fit(7), fit(8) }
			end
		end
	end
	return nil
end

-- which way round the model's triangles go: +1 when (b - a) x (c - a) points along the normal
local function windingOf(data)
	for _, md in ipairs(data) do
		local s = md.buf
		for q = 0, (md.nv - 3) * VS, VS * 3 do
			local ax, ay, az = s[q + VS + 1] - s[q + 1], s[q + VS + 2] - s[q + 2], s[q + VS + 3] - s[q + 3]
			local bx, by, bz = s[q + 2 * VS + 1] - s[q + 1], s[q + 2 * VS + 2] - s[q + 2], s[q + 2 * VS + 3] - s[q + 3]
			local cx, cy, cz = ay * bz - az * by, az * bx - ax * bz, ax * by - ay * bx
			local d = cx * s[q + 4] + cy * s[q + 5] + cz * s[q + 6]
			if math.abs(d) > 1 then return d > 0 and 1 or -1 end
		end
	end
	return 1
end

-- the triangles of a box (part space, mins / maxs), as corner tables for flatten; uvFor(x, y, z, normal) -> u, v
local FACES = {
	{ Vector(1, 0, 0), { { 2, 1, 1 }, { 2, 2, 1 }, { 2, 2, 2 }, { 2, 1, 2 } } },
	{ Vector(-1, 0, 0), { { 1, 2, 1 }, { 1, 1, 1 }, { 1, 1, 2 }, { 1, 2, 2 } } },
	{ Vector(0, 1, 0), { { 2, 2, 1 }, { 1, 2, 1 }, { 1, 2, 2 }, { 2, 2, 2 } } },
	{ Vector(0, -1, 0), { { 1, 1, 1 }, { 2, 1, 1 }, { 2, 1, 2 }, { 1, 1, 2 } } },
	{ Vector(0, 0, 1), { { 1, 1, 2 }, { 2, 1, 2 }, { 2, 2, 2 }, { 1, 2, 2 } } },
	{ Vector(0, 0, -1), { { 1, 2, 1 }, { 2, 2, 1 }, { 2, 1, 1 }, { 1, 1, 1 } } },
}
local function boxTris(mn, mx, uvFor, wind, tris)
	local c = { mn, mx }
	for _, f in ipairs(FACES) do
		local n, q = f[1], {}
		for i, k in ipairs(f[2]) do
			local p = Vector(c[k[1]].x, c[k[2]].y, c[k[3]].z)
			local u, v = uvFor(p, n)
			q[i] = { pos = p, normal = n, u = u, v = v }
		end
		-- (corners listed counter-clockwise seen from outside; the model's own order wins)
		local order = wind > 0 and { 1, 2, 3, 1, 3, 4 } or { 1, 3, 2, 1, 4, 3 }
		for _, i in ipairs(order) do tris[#tris + 1] = q[i] end
	end
end
local function tileUV(tile)
	return function(p, n)
		if math.abs(n.z) > 0.5 then return (p.x + 64) / tile, (p.y + 64) / tile end
		if math.abs(n.x) > 0.5 then return (p.y + 64) / tile, (p.z + 64) / tile end
		return (p.x + 64) / tile, (p.z + 64) / tile
	end
end

local cutCache = {}
local function groupNamed(data, tail)
	for _, md in ipairs(data) do
		if string.sub(string.lower(md.name), -#tail) == tail then return md end
	end
end

-- the triangles of part p (of def) as they are drawn: its model's, or - with doorways in its walls - those less the
-- doorways plus their frames (the same tables as modelData)
function SpaceGrid.PartModelData(hull, p, def)
	local base = modelData(def.model, def.skin)
	if not base then return base end
	local doors = hull and hull.SG and SpaceGrid.PartWallDoors(hull.SG, p)
	if not doors then return base end
	local id = def.model .. "#" .. (def.skin or 0) .. "#" .. doors.sig
	local d = cutCache[id]
	if d ~= nil then return d end
	local T = SpaceGrid.WallThick or 8
	-- the boxes taken away (part space)
	local cuts = {}
	for i, w in ipairs(doors) do
		local mn, mx = SpaceGrid.WallDoorBox(w, CUT_OUT, T + CUT_IN)
		cuts[i] = { { mn.x, mn.y, mn.z }, { mx.x, mx.y, mx.z } }
	end
	for _, c in ipairs(doors.fit and doors.fit.cuts or {}) do   -- (stairs, landings: sh_steps.lua)
		cuts[#cuts + 1] = { { c[1].x, c[1].y, c[1].z }, { c[2].x, c[2].y, c[2].z } }
	end
	d = {}
	for gi, md in ipairs(base) do
		local src, buf, n = md.buf, {}, 0
		for q = 0, (md.nv - 3) * VS, VS * 3 do
			-- the triangle's box against the cuts: most triangles are far from them and are copied as they are
			local hit = false
			for _, c in ipairs(cuts) do
				local a, b = c[1], c[2]
				local x1, x2, x3 = src[q + 1], src[q + VS + 1], src[q + 2 * VS + 1]
				local y1, y2, y3 = src[q + 2], src[q + VS + 2], src[q + 2 * VS + 2]
				local z1, z2, z3 = src[q + 3], src[q + VS + 3], src[q + 2 * VS + 3]
				if math.max(x1, x2, x3) > a[1] + EPS and math.min(x1, x2, x3) < b[1] - EPS and math.max(y1, y2, y3) > a[2] + EPS
					and math.min(y1, y2, y3) < b[2] - EPS and math.max(z1, z2, z3) > a[3] + EPS and math.min(z1, z2, z3) < b[3] - EPS then
					hit = true
					break
				end
			end
			if not hit then
				for k = 1, VS * 3 do buf[n * VS + k] = src[q + k] end
				n = n + 3
			else
				local polys = { { {}, {}, {} } }
				for c = 0, 2 do
					local v = polys[1][c + 1]
					for k = 1, VS do v[k] = src[q + c * VS + k] end
				end
				for _, c in ipairs(cuts) do
					local nxt = {}
					for _, pg in ipairs(polys) do subtractBox(pg, c[1], c[2], nxt) end
					polys = nxt
				end
				for _, pg in ipairs(polys) do
					for i = 2, #pg - 1 do
						for _, v in ipairs({ pg[1], pg[i], pg[i + 1] }) do
							for k = 1, VS do buf[n * VS + k] = v[k] end
							n = n + 1
						end
					end
				end
			end
		end
		d[gi] = { name = md.name, mat = md.mat, buf = buf, nv = n, trans = md.trans, surf = md.surf }
	end
	-- the frames: gold jambs and lintel standing a little into the opening and out of the wall, a deck plate on the
	-- threshold
	local wind = windingOf(base)
	local function own(tail)
		local md = groupNamed(d, tail)
		if md then return md end
		local name = "models/spacegrid/" .. tail
		local mat = Material(name)
		if not mat or mat:IsError() then return nil end
		md = { name = name, mat = mat, buf = {}, nv = 0, trans = false, surf = SpaceGrid.PaintSurfaceOf and SpaceGrid.PaintSurfaceOf(name) }
		d[#d + 1] = md
		return md
	end
	local trim, deck = own("sg_trim"), groupNamed(d, "sg_floor") or own("sg_deck")
	local duv = deckUV(deck)
	local deckFn = duv and function(pp, nn)
		if math.abs(nn.z) > 0.5 then
			return duv[1][1] * pp.x + duv[1][2] * pp.y + duv[1][3], duv[2][1] * pp.x + duv[2][2] * pp.y + duv[2][3]
		end
		return tileUV(128)(pp, nn)
	end or tileUV(128)
	local adds = {}
	local function add(md, mn, mx, uv)
		if not md then return end
		adds[md] = adds[md] or {}
		boxTris(mn, mx, uv, wind, adds[md])
	end
	for _, q in ipairs(doors.fit and doors.fit.adds or {}) do
		if q[1] then add(own(q[1]), q[2], q[3], q[1] == "sg_deck" and tileUV(128) or tileUV(64)) end
	end
	for _, w in ipairs(doors) do
		local function box(n0, n1, s0, s1, u0, u1)
			local mn, mx = Vector(math.huge, math.huge, math.huge), Vector(-math.huge, -math.huge, -math.huge)
			for _, a in ipairs({ n0, n1 }) do
				for _, b in ipairs({ s0, s1 }) do
					for _, e in ipairs({ u0, u1 }) do
						local v = w.c + w.n * a + w.s * b + w.u * e
						mn.x, mn.y, mn.z = math.min(mn.x, v.x), math.min(mn.y, v.y), math.min(mn.z, v.z)
						mx.x, mx.y, mx.z = math.max(mx.x, v.x), math.max(mx.y, v.y), math.max(mx.z, v.z)
					end
				end
			end
			return mn, mx
		end
		local hw, hh, dn = w.hw, w.hh, -(T + 5)
		local tuv = tileUV(64)
		local a, b
		if w.hatch then
			-- a hatch over stairs: one gold frame through ceiling and floor, drawn by the room below; onto a roof it stands
			-- up to the force field in it
			if w.frame then
				local top = T + (w.hatch == 2 and 4 or 1.3)
				if w.hatch == 3 then dn, top = -(T + 1.3), 1.3 end   -- (into the ship from below: its floor's frame)
				a, b = box(dn, top, hw - 0.4, hw + 2.4, -hh - 2.4, hh + 2.4) add(trim, a, b, tuv)
				a, b = box(dn, top, -hw - 2.4, -hw + 0.4, -hh - 2.4, hh + 2.4) add(trim, a, b, tuv)
				a, b = box(dn, top - 0.4, -hw + 0.4, hw - 0.4, -hh - 2.4, -hh + 0.4) add(trim, a, b, tuv)
				a, b = box(dn, w.hatch == 3 and 0.9 or T + 1.3 - 0.4, -hw + 0.4, hw - 0.4, hh - 0.4, hh + 2.4) add(trim, a, b, tuv)
				-- in a room above: a railing on the frame, open where the stairs come out
				local bar = w.hatch ~= 2 and own("sg_frame")
				if bar then
					local flat = box
					-- (a floor's own opening is measured from its underside, downwards)
					local box = w.hatch == 3 and function(n0, n1, ...) return flat(-n1, -n0, ...) end or flat
					local s1, u0, foot, z = hw + 1.2, -hh - 1.2, T + 1, T + (SpaceGrid.HATCH_RAIL or 36)
					for _, sd in ipairs({ -1, 1 }) do
						for _, k in ipairs({ 0, 1 / 3, 2 / 3, 1 }) do
							local u = Lerp(k, u0, hh - 1)
							a, b = box(foot, z - 0.6, sd * s1 - 1, sd * s1 + 1, u - 1, u + 1) add(bar, a, b, tuv)
						end
						a, b = box(z - 1, z + 1, sd * s1 - 1.4, sd * s1 + 1.4, u0 - 1.4, hh + 0.4) add(bar, a, b, tuv)
						a, b = box(T + 18, T + 19.4, sd * s1 - 0.6, sd * s1 + 0.6, u0, hh - 1) add(bar, a, b, tuv)
					end
					a, b = box(z - 0.8, z + 0.8, -s1, s1, u0 - 1.1, u0 + 1.1) add(bar, a, b, tuv)
					a, b = box(T + 18.2, T + 19.2, -s1, s1, u0 - 0.5, u0 + 0.5) add(bar, a, b, tuv)
				end
			end
		else
			-- (1.4 proud of the wall outside: level with it, the two flickered between two doorways side by side)
			a, b = box(dn, 1.4, hw - 0.4, hw + 2.4, -hh, hh + 2.4) add(trim, a, b, tuv)            -- jambs
			a, b = box(dn, 1.4, -hw - 2.4, -hw + 0.4, -hh, hh + 2.4) add(trim, a, b, tuv)
			a, b = box(dn, 1.4, -hw - 2.4, hw + 2.4, hh - 0.4, hh + 2.4) add(trim, a, b, tuv)            -- lintel
			a, b = box(-(T + CUT_IN), 0, -hw + 0.4, hw - 0.4, -hh, -hh + 0.8) add(deck, a, b, deckFn)      -- threshold
		end
		-- (no light of its own over it: the hall's light strip at the deck line runs right over the lintel - a lamp there
		-- lay in that strip)
	end
	for md, tris in pairs(adds) do
		local buf, nv = flatten(tris)
		local o = md.nv * VS
		for k = 1, nv * VS do md.buf[o + k] = buf[k] end
		md.nv = md.nv + nv
	end
	for i = #d, 1, -1 do if d[i].nv == 0 then table.remove(d, i) end end
	d.vmn, d.vmx = base.vmn, base.vmx
	cutCache[id] = d
	return d
end

-- a part with doorways in its walls is drawn, while it is not baked, by a helper with its own meshes (a model cannot
-- be cut): one mesh per material, made once per model and set of doorways; nil when its model cannot be read
local function singleMeshes(data)
	if data.single then return data.single end
	local list = {}
	for _, md in ipairs(data) do
		local done = 0
		while done < md.nv do
			local n = math.min(md.nv - done, MAXV - MAXV % 3)
			local im = Mesh(md.mat)
			local s = md.buf
			mesh.Begin(im, MATERIAL_TRIANGLES, n / 3)
			local ok, err = pcall(function()
				local P, N = Vector(), Vector()
				for q = done * VS, (done + n - 1) * VS, VS do
					P:SetUnpacked(s[q + 1], s[q + 2], s[q + 3])
					mesh.Position(P)
					N:SetUnpacked(s[q + 4], s[q + 5], s[q + 6])
					mesh.Normal(N)
					mesh.TexCoord(0, s[q + 7], s[q + 8])
					mesh.UserData(s[q + 9], s[q + 10], s[q + 11], s[q + 12])
					mesh.Color(255, 255, 255, 255)
					mesh.AdvanceVertex()
				end
			end)
			mesh.End()
			if not ok then ErrorNoHalt("[spacegrid] doorway mesh: " .. tostring(err) .. "\n") end
			list[#list + 1] = { im = im, mat = md.mat, surf = md.surf, trans = md.trans, r = {} }
			done = done + n
		end
	end
	data.single = list
	return list
end

function SpaceGrid.PartMeshHelper(hull, p, def)
	local data = SpaceGrid.PartModelData(hull, p, def)
	if not data or data == modelData(def.model, def.skin) then return nil end
	local e = ents.CreateClientside("spacegrid_mesh")
	if not IsValid(e) then return nil end
	e:SetModel(ROOT_MODEL)
	e:SetPos(hull:LocalToWorld(p.pos))
	e:SetAngles(hull:LocalToWorldAngles(p.ang))
	e:SetParent(hull)
	e:Spawn()
	e:SetLocalPos(p.pos)
	e:SetLocalAngles(p.ang)
	e.SGMulti = singleMeshes(data)
	e.SGHull, e.SGPid = hull, p.id
	if data.vmn then e:SetRenderBounds(data.vmn - Vector(8, 8, 8), data.vmx + Vector(8, 8, 8)) end
	e:DrawShadow(false)
	return e
end

local floor = math.floor
local function keyOf(pos)
	-- (+ 0: a part at -0 must not get a block of its own)
	return (floor(pos.x / CELL) + 0) .. "," .. (floor(pos.y / CELL) + 0) .. "," .. (floor(pos.z / CELL) + 0)
end

--
--
--
local function dropChunk(c)
	for _, e in ipairs(c.ents) do
		if IsValid(e) then
			e.SGRender = nil
			e:SetNoDraw(true)
			e:Remove()
		end
	end
	local meshes = c.meshes
	c.ents, c.meshes = {}, {}
	timer.Simple(0.5, function()
		for _, im in ipairs(meshes) do
			if im and im.IsValid and im:IsValid() then im:Destroy() end
		end
	end)
end

-- a baked block back to single models
local function unbake(hull, key)
	local c = hull.SGChunks and hull.SGChunks[key]
	if not c then return end
	hull.SGChunks[key] = nil
	dropChunk(c)
	for pid in pairs(c.pids) do hull.SGBaked[pid] = nil end
	for pid in pairs(c.pids) do SpaceGrid.SyncPart(hull, pid) end
end

-- cl_hull.lua calls this for every part it makes, moves or removes
function SpaceGrid.MeshTouch(hull, pid)
	hull.SGBaked = hull.SGBaked or {}
	hull.SGChunks = hull.SGChunks or {}
	hull.SGChange = (hull.SGChange or 0) + 1
	hull.SGCalmAt = RealTime() + CALM
	hull.SGLoose = true
	local key = hull.SGBaked[pid]
	if key then unbake(hull, key) end
end

function SpaceGrid.MeshUnbakeAll(hull)
	for key in pairs(hull.SGChunks or {}) do unbake(hull, key) end
end

-- blocks whose paint changed (sh_paint.lua, many parts at once - a whole ship): baked anew where they are, at once,
-- without first going back to single models; each block keeps its old look until its new one is ready
function SpaceGrid.MeshRebake(hull, keys)
	hull.SGRepaint = hull.SGRepaint or {}
	for key in pairs(keys) do hull.SGRepaint[key] = true end
	hull.SGChange = (hull.SGChange or 0) + 1
	hull.SGCalmAt = 0
	hull.SGLoose = true
end

-- for tests and for the curious: what is baked
function SpaceGrid.MeshInfo(hull)
	local chunks, meshes, baked, loose = 0, 0, 0, 0
	for _, c in pairs(hull.SGChunks or {}) do
		chunks = chunks + 1
		meshes = meshes + #c.meshes
	end
	for _ in pairs(hull.SGBaked or {}) do baked = baked + 1 end
	for _, m in pairs(hull.SGModels or {}) do
		if IsValid(m) then loose = loose + 1 end
	end
	return { chunks = chunks, meshes = meshes, baked = baked, loose = loose }
end

-- ---- the baker (a coroutine that gives the frame back when its slice is used up)
local deadline = 0
local vecP, vecN = Vector(), Vector()
-- the corner buffers, used again from block to block: made new for every block, the thrown-away buffers (70-100 MB of
-- numbers for a 400-part ship) were freed in one go and stalled a frame for up to 50 ms. The values past a buffer's
-- count are old and never read.
local pool = {}
local function takeBuf() return table.remove(pool) or {} end
local function giveBuf(b) if b and #pool < 24 then pool[#pool + 1] = b end end
local function breathe()
	if SysTime() > deadline then coroutine.yield() end
end

local function bakeChunk(hull, key, change)
	local st = hull.SG
	local ix, iy, iz = string.match(key, "^(-?%d+),(-?%d+),(-?%d+)$")
	local cx, cy, cz = (tonumber(ix) + 0.5) * CELL, (tonumber(iy) + 0.5) * CELL, (tonumber(iz) + 0.5) * CELL   -- (moved below)
	local groups, order, pids = {}, {}, {}
	local built = { ents = {}, meshes = {}, pids = pids }
	local mn, mx = Vector(math.huge, math.huge, math.huge), Vector(-math.huge, -math.huge, -math.huge)
	-- (corners done since the last look at the clock: counted across parts and materials - counted per material of one
	-- part, a block of small parts never looked and took 40-50 ms in one frame when a 400-part ship was repainted)
	local done = 0
	local function release()
		for _, g in ipairs(order) do giveBuf(g.buf) g.buf = nil end
	end

	local function flush(g)
		if g.n == 0 then return end
		local im = Mesh(g.mat)
		local b, n = g.buf, g.n
		-- (written straight into the mesh, two vectors used over and over: no table or vector per corner)
		local P, N = vecP, vecN
		mesh.Begin(im, MATERIAL_TRIANGLES, n / 3)
		local ok, err = pcall(function()
			local pos, nrm, tc, ud, col, adv = mesh.Position, mesh.Normal, mesh.TexCoord, mesh.UserData, mesh.Color, mesh.AdvanceVertex
			for o = 0, (n - 1) * VS, VS do
				P:SetUnpacked(b[o + 1], b[o + 2], b[o + 3])
				pos(P)
				N:SetUnpacked(b[o + 4], b[o + 5], b[o + 6])
				nrm(N)
				tc(0, b[o + 7], b[o + 8])
				ud(b[o + 9], b[o + 10], b[o + 11], b[o + 12])
				col(255, 255, 255, 255)
				adv()
			end
		end)
		mesh.End()
		if not ok then ErrorNoHalt("[spacegrid] mesh build: " .. tostring(err) .. "\n") end
		built.meshes[#built.meshes + 1] = im
		built.draw = built.draw or {}
		built.draw[#built.draw + 1] = { im = im, mat = g.mat, trans = g.trans }
		g.n = 0
		deadline = 0   -- building a mesh is the long step: give the frame back after it
		breathe()
	end

	-- the block's parts first, in one go: the list may change while the baker is waiting for its next slice
	-- (the part the paint tool shows a new paint on stays a single model: sh_paint.lua, the preview)
	local list = {}
	local skip = SpaceGrid.PaintPreviewPid and SpaceGrid.PaintPreviewPid(hull)
	for _, p in pairs(st.parts) do
		if keyOf(p.pos) == key and p.id ~= skip then list[#list + 1] = p end
	end
	--
	--
	--
	--
	--
	if #list > 0 then
		local sx, sy, sz = 0, 0, 0
		for _, p in ipairs(list) do sx, sy, sz = sx + p.pos.x, sy + p.pos.y, sz + p.pos.z end
		cx, cy, cz = sx / #list, sy / #list, sz / #list
	end
	for _, p in ipairs(list) do
		-- (a look at the clock before every part)
		breathe()
		if not IsValid(hull) or hull.SGChange ~= change then release() dropChunk(built) return false end
		do
			local pid = p.id
			local def = SpaceGrid.Parts[p.t]
			local data = def and SpaceGrid.PartModelData(hull, p, def)   -- (with doorways in its walls: cut, above)
			-- a part whose model cannot be read stays a single model
			if data then
				pids[pid] = true
				local f, r, u = p.ang:Forward(), p.ang:Right(), p.ang:Up()
				local fx, fy, fz, rx, ry, rz, ux, uy, uz = f.x, f.y, f.z, r.x, r.y, r.z, u.x, u.y, u.z
				local paint = p.paint
				local px, py, pz = p.pos.x - cx, p.pos.y - cy, p.pos.z - cz
				mn.x, mn.y, mn.z = math.min(mn.x, p.mn.x - cx), math.min(mn.y, p.mn.y - cy), math.min(mn.z, p.mn.z - cz)
				mx.x, mx.y, mx.z = math.max(mx.x, p.mx.x - cx), math.max(mx.y, p.mx.y - cy), math.max(mx.z, p.mx.z - cz)
				-- (and the box its model is drawn in: see modelData)
				if data.vmn then
					local a, z = data.vmn, data.vmx
					for c = 0, 7 do
						local x = bit.band(c, 1) == 0 and a.x or z.x
						local y = bit.band(c, 2) == 0 and a.y or z.y
						local w = bit.band(c, 4) == 0 and a.z or z.z
						local vx, vy, vz = px + fx * x - rx * y + ux * w, py + fy * x - ry * y + uy * w, pz + fz * x - rz * y + uz * w
						mn.x, mn.y, mn.z = math.min(mn.x, vx), math.min(mn.y, vy), math.min(mn.z, vz)
						mx.x, mx.y, mx.z = math.max(mx.x, vx), math.max(mx.y, vy), math.max(mx.z, vz)
					end
				end
				for _, md in ipairs(data) do
					-- a painted surface goes into the mesh of its painted material (sh_paint.lua)
					local gname, gmat = md.name, md.mat
					if paint and md.surf then
						local pm, pn = SpaceGrid.PaintSurfaceMaterial(paint, md.surf)
						if pm then gmat, gname = pm, pn end
					end
					local g = groups[gname]
					if not g then
						g = { mat = gmat, trans = md.trans, buf = takeBuf(), n = 0 }
						groups[gname] = g
						order[#order + 1] = g
					end
					local out, n = g.buf, g.n
					local src = md.buf
					for i = 1, md.nv do
						-- A mesh may not pass the engine's limit of 65535 corners: the game crashed when a block with the
						-- command deck and the great glass dome grew one material's mesh past it (the split used to come
						-- only between two whole models). So: split between two triangles.
						if i % 3 == 1 and n + 3 > MAXV then
							g.n = n
							flush(g)
							if not IsValid(hull) or hull.SGChange ~= change then release() dropChunk(built) return false end
							out, n = g.buf, 0
						end
						local q = (i - 1) * VS
						local x, y, z = src[q + 1], src[q + 2], src[q + 3]
						local nx, ny, nz = src[q + 4], src[q + 5], src[q + 6]
						local tx, ty, tz = src[q + 9], src[q + 10], src[q + 11]
						local o = n * VS
						out[o + 1] = px + fx * x - rx * y + ux * z
						out[o + 2] = py + fy * x - ry * y + uy * z
						out[o + 3] = pz + fz * x - rz * y + uz * z
						out[o + 4] = fx * nx - rx * ny + ux * nz
						out[o + 5] = fy * nx - ry * ny + uy * nz
						out[o + 6] = fz * nx - rz * ny + uz * nz
						out[o + 7], out[o + 8] = src[q + 7], src[q + 8]
						out[o + 9] = fx * tx - rx * ty + ux * tz
						out[o + 10] = fy * tx - ry * ty + uy * tz
						out[o + 11] = fz * tx - rz * ty + uz * tz
						out[o + 12] = src[q + 12]
						n = n + 1
						done = done + 1
						if done >= 400 then
							done = 0
							g.n = n
							breathe()
							if not IsValid(hull) or hull.SGChange ~= change then release() dropChunk(built) return false end
						end
					end
					g.n = n
				end
			end
		end
	end
	for _, g in ipairs(order) do flush(g) end
	release()
	if not IsValid(hull) or hull.SGChange ~= change then release() dropChunk(built) return false end
	if not built.draw then return true end

	-- one helper entity per mesh; it stands in the middle of the block's parts so the game lights the block from there
	local centre = Vector(cx, cy, cz)
	for _, d in ipairs(built.draw) do
		local e = ents.CreateClientside("spacegrid_mesh")
		if IsValid(e) then
			e:SetModel(ROOT_MODEL)
			e:SetPos(hull:LocalToWorld(centre))
			e:SetAngles(hull:GetAngles())
			e:SetParent(hull)
			e:Spawn()
			e:SetLocalPos(centre)
			e:SetLocalAngles(angle_zero)
			e.SGRender = { Mesh = d.im, Material = d.mat }
			e.SGTrans = d.trans
			e:SetRenderBounds(mn, mx)
			e:DrawShadow(false)
			e:SetNoDraw(hull:IsDormant())
			built.ents[#built.ents + 1] = e
		end
	end
	built.draw = nil
	-- (a pause between making the block's helpers and the swap; a change meanwhile drops the new block)
	breathe()
	if not IsValid(hull) or hull.SGChange ~= change then release() dropChunk(built) return false end
	-- swap: the old bake of this block (if any) and the single models of its parts go
	local old = hull.SGChunks[key]
	if old then
		dropChunk(old)
		for pid in pairs(old.pids) do hull.SGBaked[pid] = nil end
	end
	hull.SGChunks[key] = built
	-- a part of the old bake that is not in the new one (the paint preview's part) gets its single model back
	if old then
		for pid in pairs(old.pids) do
			if not pids[pid] and st.parts[pid] and SpaceGrid.SyncPartModel then SpaceGrid.SyncPartModel(hull, pid) end
		end
	end
	for _, e in ipairs(built.ents) do SpaceGrid.OwnModel(e, hull, built, key, centre, angle_zero) end   -- (cl_hull.lua: the sweep)
	for pid in pairs(pids) do
		hull.SGBaked[pid] = key
		local m = hull.SGModels[pid]
		if IsValid(m) then m:Remove() end
		hull.SGModels[pid] = nil
	end
	return true
end

local function bakeHull(hull)
	local change = hull.SGChange
	local keys = {}
	local skip = SpaceGrid.PaintPreviewPid and SpaceGrid.PaintPreviewPid(hull)
	for pid, p in pairs(hull.SG.parts) do
		if not hull.SGBaked[pid] and pid ~= skip then keys[keyOf(p.pos)] = true end
	end
	-- and the blocks to be baked anew in their new paint (MeshRebake)
	local repaint = hull.SGRepaint
	hull.SGRepaint = nil
	for key in pairs(repaint or {}) do keys[key] = true end
	for key in pairs(keys) do
		-- (stopped by a new change: the blocks not yet baked anew wait for the next round)
		local function keepRest()
			if not IsValid(hull) or not repaint then return end
			hull.SGRepaint = hull.SGRepaint or {}
			for k in pairs(repaint) do hull.SGRepaint[k] = true end
		end
		if not IsValid(hull) or hull.SGChange ~= change then keepRest() return end
		if not bakeChunk(hull, key, change) then keepRest() return end
		if repaint then repaint[key] = nil end
		breathe()
	end
	if IsValid(hull) and hull.SGChange == change then hull.SGLoose = false end
end

local co, nextLook = nil, 0
hook.Add("Think", "SpaceGrid.MeshBake", function()
	if not cv:GetBool() then return end
	if co then
		deadline = SysTime() + SLICE
		local ok, err = coroutine.resume(co)
		if not ok then ErrorNoHalt("[spacegrid] mesh bake: " .. tostring(err) .. "\n") end
		if coroutine.status(co) == "dead" then co = nil end
		return
	end
	local now = RealTime()
	if now < nextLook then return end
	nextLook = now + 0.25
	for _, hull in ipairs(ents.FindByClass("spacegrid_hull")) do
		if hull.SGLoose and hull.SG and hull.SGModels and hull.SGBaked and (hull.SGCalmAt or 0) < now and not hull:IsDormant() then
			co = coroutine.create(bakeHull)
			deadline = SysTime() + SLICE
			local ok, err = coroutine.resume(co, hull)
			if not ok then
				ErrorNoHalt("[spacegrid] mesh bake: " .. tostring(err) .. "\n")
				hull.SGLoose = false
			end
			if coroutine.status(co) == "dead" then co = nil end
			return
		end
	end
end)

cvars.AddChangeCallback("spacegrid_mesh", function(_, _, new)
	for _, hull in ipairs(ents.FindByClass("spacegrid_hull")) do
		if tonumber(new) == 1 then
			if hull.SGBaked then hull.SGLoose, hull.SGCalmAt = true, 0 end
		else
			SpaceGrid.MeshUnbakeAll(hull)
		end
	end
end, "SpaceGrid.Mesh")

-- out of sight with the hull, gone with the hull
hook.Add("NotifyShouldTransmit", "SpaceGrid.Mesh", function(ent, should)
	if not ent.SpaceGridHull or not ent.SGChunks then return end
	for _, c in pairs(ent.SGChunks) do
		for _, e in ipairs(c.ents) do
			if IsValid(e) then e:SetNoDraw(not should) end
		end
	end
end)

hook.Add("EntityRemoved", "SpaceGrid.Mesh", function(ent)
	if not ent.SpaceGridHull or not ent.SGChunks then return end
	local chunks = ent.SGChunks
	-- (a full update removes and re-creates the entity: only clean up when it is really gone)
	timer.Simple(0, function()
		if IsValid(ent) then return end
		for _, c in pairs(chunks) do dropChunk(c) end
	end)
end)
