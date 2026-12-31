--
--
--
-- A hole is a model set on the wall (petals bent outwards, torn lining, cables) AND a real opening: one looks through it
-- into space from the corridor and into the ship from outside. The wall itself is part of the ship's merged meshes
-- (cl_mesh.lua) and cannot get a hole, so it is cut while it is drawn:
--   1. before the solid things of a view are drawn, the plug of every hole near the eye (its mask model: the hole as a
--      closed body through the wall) is written into the stencil buffer, one bit per hole;
--   2. every piece of the ship (merged mesh, single part model, end wall) is drawn only where no bit is set; then, per
--      hole, once more inside that hole's outline with a clip plane on the wall's room side and once with one on its
--      outside: everything of the ship before and behind the wall is there, the wall's own slab is not.
--   The cut is a place in space, the stencil only says where on the screen to look for it: other walls of the ship before
--   or behind the hole, the far side of the room, other ships, the view from outside or of a camera stay right.
--   Two holes that lie behind each other on the screen (one in each wall of a corridor) get four draws with two planes;
--   a third one in the same line, a hole in a wall of another thickness than those two, one far away (STENCIL_DIST) or more than
--   eight at once show the model's dark "void" sheet instead (body group void 0) - never a wrong cut.
-- Switch: spacegrid_breach_holes 0 (client) = the void sheet everywhere.
-- Two thicknesses: the ship's side walls (8.6) and its end walls and bulkheads (16.6: b.deep, the models breach1..3_deep,
-- breach_patch_deep - the same holes, DEEP further through).
-- An open pod hatch (sv_breach.lua B.Hatch, breach5_mask) is cut the same way, but it has no model, no effects,
-- no sounds, no patch bar: the dock draws the hatch itself (spacegrid_pod_dock.lua). It is cut also with
-- spacegrid_breach_holes 0 (there is no sheet to show instead).
--
-- Patching: while E is held the plate grows over the hole from one side to the other, welding sparks on its seam; the
-- plate stays as a mark until the part is rebuilt (the server sends the marks). Air: thin white streaks through the hole
-- and a little vapour outside, sparks at the torn cables' ends - one pooled particle emitter, only near the eye.
-- Sounds (SpaceGrid.Sounds.breach, picked on the new parts board): near a hole the air rushing out while it is open and
-- the welding while it is patched (loops on a helper at the hole), a crackle with the cables' sparks. The tear and the
-- finished patch are the server's (sv_breach.lua).

local S = SpaceGrid
local cvHoles = CreateClientConVar("spacegrid_breach_holes", "1", true, false, "SpaceGrid: cut hull breaches open so one sees through them (1) or show a dark sheet in the hole (0)")

local STENCIL_DIST = 2600   -- holes nearer than this are cut open, the others show the void sheet
local MODEL_DIST = 9000     -- a hole's model exists up to here
local FX_DIST = 1500        -- streaks and sparks up to here
local IN_X, OUT_X = 9.0, 1.2            -- the hole's openings: the lining's cut inside, the rim outside (breach space, contract.md)
local IN_CUT, OUT_CUT = 14, 5           -- the wall is taken away from here to here: with what stands proud of it (a rib, a lamp's frame)
-- (shape 4: the square opening a boarding tube cuts, breach4 / breach4_mask - sv_breach.lua B.Cut; shape 5: a pod
-- dock's open hatch, breach5_mask, round, radius 18.3 - B.Hatch)
local PLUG_Y = { 37, 41, 19, 54, 19 }   -- half sizes of each shape's plug
local PLUG_Z = { 30, 21, 21, 52, 19 }
local HOLE_Y = { 26, 28, 11, 46, 18 }   -- half sizes of the open middle of each shape (streaks start within)
local HOLE_Z = { 20, 11, 13, 44, 18 }
local CABLES = {
	{ Vector(-10.5, 0.9, 8.6), Vector(-10.5, 3.4, 14.6), Vector(-10.5, 13.1, 2.6), Vector(13.0, 19.1, -26.3), Vector(8.0, 10.1, -26.3) },
	{ Vector(-10.5, 15.0, -0.3), Vector(-10.5, 17.5, 5.7), Vector(-10.5, 27.2, -6.3), Vector(13.0, -0.9, -18.0), Vector(8.0, -9.9, -18.0) },
	{ Vector(-10.5, -5.8, 2.1), Vector(-10.5, -3.3, 8.1), Vector(-10.5, 6.4, -3.9), Vector(13.0, 7.6, -17.7), Vector(8.0, -1.4, -17.7) },
	{ Vector(-4, -52, 30), Vector(-4, 52, -20), Vector(-4, 10, 50), Vector(-4, -30, -50), Vector(-4, 52, 40) },   -- (the cut's edge)
}
local CUT_PLATE = 1.25      -- a patch over a cut opening: the plate this much bigger
local PLATE = "models/spacegrid/breach_patch.mdl"
local PLATE_DEEP = "models/spacegrid/breach_patch_deep.mdl"
local DEEP = 8              -- an end wall is this much thicker than a side wall
local WIPE = 58             -- the plate grows from y = -WIPE to +WIPE (its half width is 46 outside)

local list = {}   -- hull -> { holes, marks; per view: act (the holes cut open), slabs (their wall planes), pairs, bits, the eye }
local stats = { masks = 0, draws = 0, cut = 0 }

-- ---- the two openings of each shape as meshes (the mask model's end faces: the rim outside at x = 1.2, the lining's
-- cut inside at x = -9.0), drawn straight with a matrix: no entity, nothing to keep in step
local maskMesh = {}
local matFlat = Material("color")
local hatchM, HATCH_OUT = Matrix(), Vector(1, 0.95, 0.95)   -- (from outside a hatch is cut just inside its frame's lip)
local function getMask(var, deep)
	local id = deep and var .. "_deep" or var
	local m = maskMesh[id]
	if m == nil then
		m = false
		local meshes = util.GetModelMeshes("models/spacegrid/breach" .. id .. "_mask.mdl")
		local caps = { {}, {} }
		for _, part in ipairs(meshes or {}) do
			local t = part.triangles
			for i = 1, #t - 2, 3 do
				local a, b, c = t[i].pos, t[i + 1].pos, t[i + 2].pos
				local to = (a.x > 0 and b.x > 0 and c.x > 0) and caps[1] or ((a.x < -5 and b.x < -5 and c.x < -5) and caps[2]) or nil
				if to then to[#to + 1] = a to[#to + 1] = b to[#to + 1] = c end
			end
		end
		if #caps[1] >= 3 and #caps[2] >= 3 then
			m = {}
			for k = 1, 2 do
				m[k] = Mesh()
				mesh.Begin(m[k], MATERIAL_TRIANGLES, #caps[k] / 3)
				for _, v in ipairs(caps[k]) do
					mesh.Position(v)
					mesh.AdvanceVertex()
				end
				mesh.End()
			end
		end
		maskMesh[id] = m
	end
	return m
end

-- (the models are loaded before the first hole is torn: not a jolt in the middle of a fight)
for i = 1, 4 do util.PrecacheModel("models/spacegrid/breach" .. i .. ".mdl") end
for i = 1, 3 do util.PrecacheModel("models/spacegrid/breach" .. i .. "_deep.mdl") end
util.PrecacheModel(PLATE)
util.PrecacheModel(PLATE_DEEP)
hook.Add("InitPostEntity", "SpaceGrid.Breach", function()
	timer.Simple(8, function() for i = 1, 3 do getMask(i) getMask(i, true) end getMask(5) end)
end)

-- ---- a hole's or a plate's place on the wall
local function snap(n)
	if math.abs(n.x) > 0.999 then return Vector(n.x > 0 and 1 or -1, 0, 0) end
	if math.abs(n.y) > 0.999 then return Vector(0, n.y > 0 and 1 or -1, 0) end
	if math.abs(n.z) > 0.999 then return Vector(0, 0, n.z > 0 and 1 or -1) end
	return n
end
-- the model's +x is the wall's normal, its z stays up on a wall. A hole is turned a little round the normal (its
-- cables must still hang down), on a roof or floor by quarter turns; the plate only by quarter turns (its straps stand upright).
local function wallAngle(n, seed, plate)
	local a = n:Angle()
	if math.abs(n.z) > 0.7 then
		a:RotateAroundAxis(n, (math.floor(seed / 3) % 4) * 90)
	elseif not plate then
		a:RotateAroundAxis(n, ((math.floor(seed / 3) % 15) / 14 - 0.5) * 16)
	end
	return a
end

local function dropModel(m)
	if IsValid(m) then
		m.RenderOverride = nil
		m:SetNoDraw(true)
		m:Remove()
	end
end

-- ---- a hole's loops (air, welding) play on an unseen helper at the hole, so they come from there while the ship flies
local SND_DIST = 1100       -- heard up to about here: the loops start within this, stop a little further out
local SND_HELPER = "models/props_junk/popcan01a.mdl"
local function quiet(b)
	if b.sndAir then b.sndAir:Stop() b.sndAir = nil end
	if b.sndWeld then b.sndWeld:Stop() b.sndWeld = nil end
	if IsValid(b.sndEnt) then b.sndEnt:Remove() end
	b.sndEnt = nil
end
local function holeLoop(b, hull, key, file, on, level, vol)
	local s = b[key]
	if not on then
		if s then s:Stop() b[key] = nil end
		return
	end
	if s or not file then return end
	if not IsValid(b.sndEnt) then
		local e = ClientsideModel(SND_HELPER, RENDERGROUP_OTHER)
		if not IsValid(e) then return end
		e:SetNoDraw(true)
		e:SetParent(hull)
		e:SetLocalPos(b.lpos)
		b.sndEnt = e
	end
	if istable(file) then file = file[math.random(#file)] end
	s = CreateSound(b.sndEnt, file)
	s:SetSoundLevel(level)
	s:PlayEx(vol, 100)
	b[key] = s
end

local function makeModel(hull, path, lpos, lang)
	local m = ClientsideModel(path, RENDERGROUP_BOTH)
	if not IsValid(m) then return nil end
	m:SetParent(hull)
	m:SetLocalPos(lpos)
	m:SetLocalAngles(lang)
	m:DrawShadow(false)
	m:SetNoDraw(hull:IsDormant())
	return m
end

-- ---- the plate growing over a hole: the plate is drawn on one side of a plane that crosses the wall, the hole's model
-- on the other. `rec` is the hole or the mark; rec.disp 0..1 how far the plate has come.
local function wipeDraw(self, rec, isPlate, flags)
	local p = rec.disp or 0
	local pl = rec.plate
	if isPlate and p >= 1 then self:DrawModel(flags) return end
	if not isPlate and (p <= 0 or not IsValid(pl)) then self:DrawModel(flags) return end
	if isPlate and p <= 0 then return end
	local right = pl:GetRight()          -- (the model's +y is its left)
	local w = WIPE * (rec.ps or 1)
	local at = right:Dot(pl:GetPos()) - (-w + p * 2 * w)
	local old = render.EnableClipping(true)
	if isPlate then
		render.PushCustomClipPlane(right, at)
	else
		right:Mul(-1)
		render.PushCustomClipPlane(right, -at)
	end
	self:DrawModel(flags)
	render.PopCustomClipPlane()
	render.EnableClipping(old)
end

local function plateFor(hull, rec)
	if IsValid(rec.plate) then return rec.plate end
	local m = makeModel(hull, rec.deep and PLATE_DEEP or PLATE, rec.lpos, rec.pang)
	rec.plate = m
	if m then
		m.RenderOverride = function(self, flags) wipeDraw(self, rec, true, flags) end
		if rec.ps then
			local M = Matrix()
			M:SetScale(Vector(1, rec.ps, rec.ps))
			m:EnableMatrix("RenderMultiply", M)
		end
	end
	return m
end

-- ---- the ship's pieces: each knows its hull and its ball in hull space (BreachDraw's quick test)
local function ball(m, lpos, lang)
	local mn, mx = m:GetRenderBounds()
	local c = LocalToWorld((mn + mx) / 2, angle_zero, lpos, lang)
	m.SGBx, m.SGBy, m.SGBz = c.x, c.y, c.z
	m.SGBr = (mx - mn):Length() / 2
end
local function looseDraw(self, flags)
	local h = self.SGBHull
	if not (IsValid(h) and h.SGHoles and S.BreachDraw(self, h, flags)) then self:DrawModel(flags) end
end
-- a single model (a part that is not baked, an end wall): cut only while its ship has holes
local function hookLoose(m, hull, lpos, lang, on)
	if not IsValid(m) then return end
	-- (a part with doorways in its walls is drawn by a mesh helper, cl_mesh.lua: it cuts itself, as a merged block does)
	if m.SGMulti then
		m.SGBHull = hull
		ball(m, lpos, lang)
		return
	end
	if on then
		if m.RenderOverride == nil then
			m.SGBHull = hull
			ball(m, lpos, lang)
			m.RenderOverride = looseDraw
		end
	elseif m.RenderOverride == looseDraw then
		m.RenderOverride = nil
	end
end
local function hookChunk(e, hull, lpos)
	if not IsValid(e) then return end
	e.SGBHull = hull
	ball(e, lpos, angle_zero)
end
local function adopt(hull, on)
	local st = hull.SG
	for pid, m in pairs(hull.SGModels or {}) do
		local p = st and st.parts[pid]
		if p then hookLoose(m, hull, p.pos, p.ang, on) end
	end
	for key, m in pairs(hull.SGEndModels or {}) do
		local e = st and st.ends and st.ends[key]
		if e then hookLoose(m, hull, e.pos, e.ang, on) end
	end
	for _, c in pairs(hull.SGChunks or {}) do
		for _, e in ipairs(c.ents) do
			if IsValid(e) and not e.SGBr then hookChunk(e, hull, e:GetLocalPos()) end
		end
	end
end
-- every model and merged mesh made for a hull passes SpaceGrid.OwnModel (cl_hull.lua): the new ones are taken in there
if S.OwnModel and not S.BreachOwnWrapped then
	S.BreachOwnWrapped = S.OwnModel
	function S.OwnModel(m, hull, holder, key, lpos, lang)
		S.BreachOwnWrapped(m, hull, holder, key, lpos, lang)
		if S.BreachOwn then S.BreachOwn(m, hull, holder, lpos, lang) end
	end
end
function S.BreachOwn(m, hull, holder, lpos, lang)
	if holder.ents then
		hookChunk(m, hull, lpos)
	else
		local L = list[hull]
		if L and #L.holes > 0 then hookLoose(m, hull, lpos, lang, true) end
	end
end

-- ---- the list from the server
local function same(a, b) return a:DistToSqr(b) < 1 end

net.Receive("SpaceGrid.Breach", function()
	local hull = net.ReadEntity()
	local holes, marks = {}, {}
	for i = 1, net.ReadUInt(4) do
		local b = { lpos = net.ReadVector(), n = snap(net.ReadNormal()), patch = net.ReadFloat(), seed = net.ReadUInt(8), thin = net.ReadBool() }
		b.cut, b.sealed = net.ReadBool(), net.ReadBool()
		if b.cut then b.mn, b.mx = net.ReadVector(), net.ReadVector() end
		b.hatch, b.deep = net.ReadBool(), net.ReadBool()
		holes[i] = b
	end
	for i = 1, net.ReadUInt(4) do
		marks[i] = { lpos = net.ReadVector(), n = snap(net.ReadNormal()), seed = net.ReadUInt(8), cut = net.ReadBool(), deep = net.ReadBool() }
		if marks[i].cut then marks[i].ps = CUT_PLATE end
	end
	if not IsValid(hull) then return end
	hull.SGHoleList = holes   -- (the ship's screens show the open ones, cl_status.lua)
	-- the openings cut into the walls are left out of the ship's collision here as on the server (sh_core.lua)
	do
		local R = S.CollisionRaster or 8
		local cuts, sig = {}, ""
		for _, b in ipairs(holes) do
			if b.cut then
				local q = { math.floor(b.mn.x * R + 0.5), math.floor(b.mn.y * R + 0.5), math.floor(b.mn.z * R + 0.5),
					math.floor(b.mx.x * R + 0.5), math.floor(b.mx.y * R + 0.5), math.floor(b.mx.z * R + 0.5) }
				cuts[#cuts + 1] = q
				sig = sig .. table.concat(q, ",") .. ";"
			end
		end
		if (hull.SGCutSig or "") ~= sig and hull.SG then
			hull.SGCutSig = sig
			hull.SG.cuts = #cuts > 0 and cuts or nil
			if hull.SGRebuild and hull.SG.count and hull.SG.count > 0 then hull:SGRebuild() end
		end
	end
	local now = RealTime()
	local L = list[hull]
	if not L then
		L = { holes = {}, marks = {}, act = {}, slabs = {}, pairs = {}, hb = {}, nAct = 0, nSlab = 0, nPairs = 0, bits = 0, ex = 0, ey = 0, ez = 0 }
		list[hull] = L
	end
	local hadHoles = #L.holes > 0
	-- holes: the known ones keep their model and how far their plate has come
	for i, b in ipairs(holes) do
		local old
		for _, o in ipairs(L.holes) do if not o.taken and same(o.lpos, b.lpos) then old = o break end end
		if old then
			old.taken = true
			if b.patch > old.patch + 0.0001 then old.recv = CurTime() end
			old.patch = b.patch
			old.sealed = b.sealed
			if old.cut and not b.sealed and old.wasSealed then old.t0, old.burst = now, true end   -- (the tube let go: the air goes)
			old.wasSealed = b.sealed
			holes[i] = old
		else
			b.var = b.hatch and 5 or (b.cut and 4 or b.seed % 3 + 1)
			b.ang = wallAngle(b.n, b.seed, b.cut)
			b.pang = wallAngle(b.n, b.seed, true)
			b.ps = b.cut and CUT_PLATE or nil
			b.wasSealed = b.sealed
			local f, r, u = b.ang:Forward(), b.ang:Right(), b.ang:Up()
			b.fx, b.fy, b.fz, b.lx, b.ly, b.lz, b.ux, b.uy, b.uz = f.x, f.y, f.z, -r.x, -r.y, -r.z, u.x, u.y, u.z
			b.px, b.py, b.pz = b.lpos.x, b.lpos.y, b.lpos.z
			b.nx, b.ny, b.nz = b.n.x, b.n.y, b.n.z
			b.M = Matrix()
			b.disp, b.t0, b.hull = 0, now, hull
			b.recv = b.patch > 0 and CurTime() or 0   -- (the game's clock, as the server's patching: a slowed game slowed the
			-- welding on the server but not the plate here - it hurried to each quarter and waited, in steps) (a hole torn while
			-- watching - not one that was there when the ship came into sight: a burst of sparks and vapour)
			b.burst = b.patch <= 0 and not b.hatch and (L.seen or CurTime() - hull:GetCreationTime() > 8)
			b.nextSpark = now + math.Rand(0.2, 1.2)
		end
	end
	-- marks: a hole that has just been welded shut hands its plate over (it grows on to the end)
	for i, m in ipairs(marks) do
		local old
		for _, o in ipairs(L.marks) do if not o.taken and same(o.lpos, m.lpos) then old = o break end end
		if old then
			old.taken = true
			marks[i] = old
		else
			m.pang = wallAngle(m.n, m.seed, true)
			m.disp = 1
			for _, o in ipairs(L.holes) do
				if not o.taken and same(o.lpos, m.lpos) then
					m.disp = math.max(o.disp, 0.05)
					if IsValid(o.plate) then
						m.plate = o.plate
						m.plate.RenderOverride = function(self, flags) wipeDraw(self, m, true, flags) end
					end
					o.plate = nil
				end
			end
		end
	end
	for _, o in ipairs(L.holes) do
		if o.taken then o.taken = nil else dropModel(o.mdl) dropModel(o.plate) quiet(o) o.mdl, o.plate = nil, nil end
	end
	for _, o in ipairs(L.marks) do
		if o.taken then o.taken = nil else dropModel(o.plate) o.plate = nil end
	end
	L.holes, L.marks = holes, marks
	L.nAct, L.nSlab, L.nPairs, L.bits = 0, 0, 0, 0
	L.seen = true
	L.nextLook = 0
	if #holes > 0 then
		adopt(hull, true)
	elseif hadHoles then
		adopt(hull, false)
		hull.SGHoles = nil
	end
	if #holes == 0 and #marks == 0 then list[hull] = nil end
end)

local function dropAll(L)
	for _, o in ipairs(L.holes) do dropModel(o.mdl) dropModel(o.plate) quiet(o) o.mdl, o.plate = nil, nil end
	for _, o in ipairs(L.marks) do dropModel(o.plate) o.plate = nil end
end

-- ---- effects: one emitter for everything, particles made from numbers (two vectors used over and over)
local emitter
local vP, vV, vG = Vector(), Vector(), Vector(0, 0, -260)
local matSpark, matVapour, matGlow = "effects/spark", "particle/particle_smokegrenade", "sprites/light_glow02_add"
local rand = math.Rand
-- the hull's place and axes as numbers (world): position, forward, left, up
local hb = { 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 }
local function hullBasis(hull)
	local p, a = hull:GetPos(), hull:GetAngles()
	local f, r, u = a:Forward(), a:Right(), a:Up()
	hb[1], hb[2], hb[3] = p.x, p.y, p.z
	hb[4], hb[5], hb[6] = f.x, f.y, f.z
	hb[7], hb[8], hb[9] = -r.x, -r.y, -r.z
	hb[10], hb[11], hb[12] = u.x, u.y, u.z
end
-- breach space (x out of the wall, y, z) -> world, for a hole or mark with its axes as numbers; needs hullBasis
local function toWorld(b, x, y, z, dirOnly)
	local hx = b.fx * x + b.lx * y + b.ux * z
	local hy = b.fy * x + b.ly * y + b.uy * z
	local hz = b.fz * x + b.lz * y + b.uz * z
	if not dirOnly then hx, hy, hz = hx + b.px, hy + b.py, hz + b.pz end
	local wx = hb[4] * hx + hb[7] * hy + hb[10] * hz
	local wy = hb[5] * hx + hb[8] * hy + hb[11] * hz
	local wz = hb[6] * hx + hb[9] * hy + hb[12] * hz
	if dirOnly then return wx, wy, wz end
	return wx + hb[1], wy + hb[2], wz + hb[3]
end

local function spark(b, x, y, z, vx, vy, vz, speed, L)
	vP:SetUnpacked(toWorld(b, x, y, z))
	local p = emitter:Add(matSpark, vP)
	if not p then return end
	local dx, dy, dz = toWorld(b, vx + rand(-0.7, 0.7), vy + rand(-0.7, 0.7), vz + rand(-0.7, 0.7), true)
	vV:SetUnpacked(dx * speed + L.vx, dy * speed + L.vy, dz * speed + L.vz)
	p:SetVelocity(vV)
	p:SetDieTime(rand(0.25, 0.6))
	p:SetStartAlpha(255) p:SetEndAlpha(0)
	p:SetStartSize(rand(0.8, 1.6)) p:SetEndSize(0)
	p:SetStartLength(rand(3, 7)) p:SetEndLength(0)
	p:SetColor(255, rand(190, 235), 130)
	p:SetGravity(vG)
	p:SetAirResistance(40)
end
local function glint(b, x, y, z, size)
	vP:SetUnpacked(toWorld(b, x, y, z))
	local p = emitter:Add(matGlow, vP)
	if not p then return end
	p:SetDieTime(0.07)
	p:SetStartAlpha(220) p:SetEndAlpha(0)
	p:SetStartSize(size) p:SetEndSize(size * 0.4)
	p:SetColor(255, 225, 170)
end
-- air leaving: a thin white streak from the room through the hole's middle and on outside
local function streak(b, L, strong)
	local hy, hz = HOLE_Y[b.var], HOLE_Z[b.var]
	local y, z = rand(-hy, hy), rand(-hz, hz)
	local x = rand(-46, -14)
	vP:SetUnpacked(toWorld(b, x, y, z))
	local p = emitter:Add(matSpark, vP)
	if not p then return end
	local speed = strong and rand(620, 980) or rand(380, 620)
	-- (towards a point outside, a little nearer the middle: the streaks draw together in the hole)
	local tx, ty, tz = 70 - x, -y * 0.45, -z * 0.45
	local l = math.sqrt(tx * tx + ty * ty + tz * tz)
	local dx, dy, dz = toWorld(b, tx / l, ty / l, tz / l, true)
	vV:SetUnpacked(dx * speed + L.vx, dy * speed + L.vy, dz * speed + L.vz)
	p:SetVelocity(vV)
	p:SetDieTime(rand(0.13, 0.22))
	p:SetStartAlpha(strong and 180 or 115) p:SetEndAlpha(0)
	p:SetStartSize(rand(0.45, 0.85)) p:SetEndSize(0.25)
	p:SetStartLength(rand(18, 34)) p:SetEndLength(rand(40, 70))
	p:SetColor(225, 240, 255)
end
local function vapour(b, L, big)
	local hy, hz = HOLE_Y[b.var], HOLE_Z[b.var]
	vP:SetUnpacked(toWorld(b, rand(2, 10), rand(-hy, hy) * 0.6, rand(-hz, hz) * 0.6))
	local p = emitter:Add(matVapour, vP)
	if not p then return end
	local speed = big and rand(120, 420) or rand(140, 260)
	local dx, dy, dz = toWorld(b, 1, rand(-0.35, 0.35), rand(-0.35, 0.35), true)
	vV:SetUnpacked(dx * speed + L.vx, dy * speed + L.vy, dz * speed + L.vz)
	p:SetVelocity(vV)
	p:SetDieTime(big and rand(0.5, 1.1) or rand(0.35, 0.6))
	p:SetStartAlpha(big and 60 or 30) p:SetEndAlpha(0)
	p:SetStartSize(rand(5, 9)) p:SetEndSize(big and rand(40, 70) or rand(22, 34))
	p:SetRoll(rand(0, 6.28)) p:SetRollDelta(rand(-1, 1))
	p:SetColor(215, 228, 240)
	p:SetAirResistance(30)
end

-- ---- slow work (20 times a second): models near the eye come and go, effects
local nextThink = 0
local function slow(now)
	local eye = EyePos()
	if emitter then emitter:SetPos(eye) end
	local holesOn = cvHoles:GetBool()
	for hull, L in pairs(list) do
		if not IsValid(hull) then
			dropAll(L)
			list[hull] = nil
		else
			local dormant = hull:IsDormant()
			hullBasis(hull)
			-- the ship's speed, for the particles (they are the world's, the ship flies on)
			local dt = now - (L.lastT or now)
			if dt > 0.01 and dt < 0.5 then
				L.vx, L.vy, L.vz = (hb[1] - L.lastX) / dt, (hb[2] - L.lastY) / dt, (hb[3] - L.lastZ) / dt
			elseif not L.vx or dt >= 0.5 then
				L.vx, L.vy, L.vz = 0, 0, 0
			end
			L.lastT, L.lastX, L.lastY, L.lastZ = now, hb[1], hb[2], hb[3]
			local look = now >= (L.nextLook or 0)
			if look then L.nextLook = now + 0.25 end
			for _, b in ipairs(L.holes) do
				if b.hatch then continue end   -- (an open pod hatch: no model, no sounds, no effects)
				local wx, wy, wz = toWorld(b, 0, 0, 0)
				local dx, dy, dz = wx - eye.x, wy - eye.y, wz - eye.z
				local d2 = dx * dx + dy * dy + dz * dz
				if look then
					if d2 < MODEL_DIST * MODEL_DIST and not dormant then
						if not IsValid(b.mdl) then
							local m = makeModel(hull, "models/spacegrid/breach" .. b.var .. (b.deep and "_deep" or "") .. ".mdl", b.lpos, b.ang)
							b.mdl = m
							if m then
								b.bgi = m:FindBodygroupByName("void")
								b.bg = nil
								m.RenderOverride = function(self, flags) wipeDraw(self, b, false, flags) end
							end
						elseif b.mdl:GetParent() ~= hull then
							b.mdl:SetParent(hull) b.mdl:SetLocalPos(b.lpos) b.mdl:SetLocalAngles(b.ang)
						end
						if b.patch > 0 or b.disp > 0 then plateFor(hull, b) end
					elseif IsValid(b.mdl) and (d2 > (MODEL_DIST * 1.1) ^ 2 or dormant) then
						dropModel(b.mdl) dropModel(b.plate)
						b.mdl, b.plate = nil, nil
					end
					-- (not cut open: the dark sheet; BreachPre sets it too, per view)
					if IsValid(b.mdl) and not (holesOn and b.thin) and b.bg ~= 0 and b.bgi and b.bgi >= 0 then
						b.mdl:SetBodygroup(b.bgi, 0)
						b.bg = 0
					end
				end
				-- the loops: air while it is open, welding while someone patches it (near the eye, not while out of sight)
				if look then
					local snd = S.Sounds and S.Sounds.breach
					local near = snd and not dormant and d2 < (IsValid(b.sndEnt) and (SND_DIST * 1.15) ^ 2 or SND_DIST * SND_DIST)
					holeLoop(b, hull, "sndAir", snd and snd.air_loop, near and b.disp < 0.92 and not b.sealed, 70, 0.55)
					holeLoop(b, hull, "sndWeld", snd and snd.weld_loop, near and b.patch > 0 and CurTime() - b.recv < 1.1 and b.disp < 1, 65, 0.5)
					if not b.sndAir and not b.sndWeld and IsValid(b.sndEnt) then quiet(b) end
				end
				if d2 < FX_DIST * FX_DIST and not dormant and emitter and not S.BreachFxOff then   -- (BreachFxOff: tests that compare frames)
					local welding = b.patch > 0 and CurTime() - b.recv < 1.1 and b.disp < 1
					local age = now - b.t0
					if b.burst then
						b.burst = nil
						for _ = 1, 14 do spark(b, 4, rand(-20, 20), rand(-16, 16), 1.2, 0, 0, rand(180, 420), L) end
						for _ = 1, 10 do vapour(b, L, true) end
						glint(b, 6, 0, 0, 70)
					end
					-- the air goes through what is still open (less the further the plate has come)
					local open = b.sealed and 0 or 1 - b.disp
					if open > 0.08 then
						local strong = age < 8
						if rand(0, 1) < open then streak(b, L, strong) end
						if strong and rand(0, 1) < open then streak(b, L, true) end
						if rand(0, 1) < (strong and 0.5 or 0.2) * open then vapour(b, L, false) end
					end
					-- the torn cables spark now and then
					if now >= b.nextSpark and not welding and not b.sealed then
						b.nextSpark = now + rand(0.5, 2.6)
						local c = CABLES[b.var][math.random(5)]
						if b.deep and c.x < -5 then c = c - Vector(DEEP, 0, 0) end
						for _ = 1, math.random(3, 6) do spark(b, c.x, c.y, c.z, 0, 0, -0.6, rand(60, 150), L) end
						glint(b, c.x, c.y, c.z, rand(9, 16))
						local snd = S.Sounds and S.Sounds.breach
						if snd and snd.spark then
							local sx, sy, sz = toWorld(b, c.x, c.y, c.z)
							S.Play(Vector(sx, sy, sz), snd.spark, 60, 0.35)
						end
					end
					-- welding: sparks where the plate's edge is just now, on the eye's side of the wall
					if welding then
						local nx, ny, nz = toWorld(b, 1, 0, 0, true)
						local side = dx * nx + dy * ny + dz * nz < 0   -- (the eye outside the wall?)
						local ps = b.ps or 1
						local y = (-WIPE + b.disp * 2 * WIPE) * ps
						if math.abs(y) < 47 * ps then
							local x, hz = side and 3.6 or (b.deep and -12 - DEEP or -12), (side and 41 or 37) * ps
							local z = math.random(2) == 1 and hz or -hz
							if math.random(3) == 1 then z = rand(-hz, hz) end
							for _ = 1, 3 do spark(b, x, y, z, side and 1 or -1, 0, 0, rand(90, 260), L) end
							glint(b, x, y, z, rand(10, 20))
						end
					end
				end
			end
			if look then
				for _, m in ipairs(L.marks) do
					if not m.fx then
						local a = m.pang
						local f, r, u = a:Forward(), a:Right(), a:Up()
						m.fx, m.fy, m.fz, m.lx, m.ly, m.lz, m.ux, m.uy, m.uz = f.x, f.y, f.z, -r.x, -r.y, -r.z, u.x, u.y, u.z
						m.px, m.py, m.pz = m.lpos.x, m.lpos.y, m.lpos.z
					end
					local wx, wy, wz = toWorld(m, 0, 0, 0)
					local dx, dy, dz = wx - eye.x, wy - eye.y, wz - eye.z
					local d2 = dx * dx + dy * dy + dz * dz
					if d2 < MODEL_DIST * MODEL_DIST and not dormant then
						local pl = plateFor(hull, m)
						if pl and pl:GetParent() ~= hull then pl:SetParent(hull) pl:SetLocalPos(m.lpos) pl:SetLocalAngles(m.pang) end
					elseif IsValid(m.plate) and (d2 > (MODEL_DIST * 1.1) ^ 2 or dormant) then
						dropModel(m.plate)
						m.plate = nil
					end
				end
			end
		end
	end
end

hook.Add("Think", "SpaceGrid.Breach", function()
	if not next(list) then return end
	local now = RealTime()
	-- how far each plate has come (every frame: it must grow smoothly). The server tells the progress at the start and at
	-- every quarter; between two messages the plate goes on at the patching speed for as long as a quarter takes.
	local ft, gnow, gft = RealFrameTime(), CurTime(), FrameTime()
	for _, L in pairs(list) do
		for _, b in ipairs(L.holes) do
			if b.patch > 0 and b.disp < 1 then
				local want = math.min(b.patch + math.min(gnow - b.recv, 1.05) / 4, 1)
				if want > b.disp then b.disp = math.min(want, b.disp + gft * 0.6) end
			end
		end
		for _, m in ipairs(L.marks) do
			if m.disp < 1 then m.disp = math.min(1, m.disp + gft * 1.2) end
		end
	end
	if now < nextThink then return end
	nextThink = now + 0.05
	if not emitter or not emitter:IsValid() then
		emitter = ParticleEmitter(EyePos(), false)
	end
	slow(now)
end)

-- ---- the cut (see the top of the file)
local act, nAct = {}, 0        -- the holes cut open in this view
local cand, nCand = {}, 0
local nBits = 0
local mathsqrt, asin, acos, cos = math.sqrt, math.asin, math.acos, math.cos
local PI = math.pi
local TBIT = 128               -- the stencil's work bit (the other seven: one per wall plane with holes)

local function setBody(b, v)
	if b.bg ~= v and IsValid(b.mdl) and b.bgi and b.bgi >= 0 then
		b.mdl:SetBodygroup(b.bgi, v)
		b.bg = v
	end
end

local function drawBoth(m)
	m:Draw()
	render.CullMode(MATERIAL_CULLMODE_CW)
	m:Draw()
	render.CullMode(MATERIAL_CULLMODE_CCW)
end

-- A hole's bit is set where one looks through BOTH of its openings (the rim outside, the lining's cut inside): first
-- the outside opening into the work bit, then the inside opening where the work bit is, then the work bit off again.
-- (The whole plug's outline would be wrong from the side: there one looks at the plug's flank through the wall beside the hole.)
local function writeMasks()
	if nAct == 0 then return end
	render.SetStencilEnable(true)
	render.ClearStencil()
	render.SetStencilPassOperation(STENCIL_REPLACE)
	render.SetStencilFailOperation(STENCIL_KEEP)
	render.SetStencilZFailOperation(STENCIL_REPLACE)
	render.OverrideColorWriteEnable(true, false)
	render.OverrideAlphaWriteEnable(true, false)
	render.OverrideDepthEnable(true, false)
	render.SetMaterial(matFlat)
	for i = 1, nAct do
		local b = act[i]
		local caps = getMask(b.var, b.deep)
		local bitv = b.slab.bit
		cam.PushModelMatrix(b.M)
		render.SetStencilCompareFunction(STENCIL_ALWAYS)
		render.SetStencilTestMask(255)
		if b.hatch then
			-- (a hatch: all of the opening on the eye's side - the hatch's own tube, drawn later, is its sides. Only where one
			-- looks through both, a rim of the wall's panels stood in the tube)
			render.SetStencilWriteMask(bitv)
			render.SetStencilReferenceValue(bitv)
			if b.eyeOut then
				cam.PopModelMatrix()
				hatchM:Set(b.M)
				hatchM:Scale(HATCH_OUT)
				cam.PushModelMatrix(hatchM)
			end
			drawBoth(caps[b.eyeOut and 1 or 2])
			cam.PopModelMatrix()
			continue
		end
		render.SetStencilWriteMask(TBIT)
		render.SetStencilReferenceValue(TBIT)
		drawBoth(caps[1])
		render.SetStencilCompareFunction(STENCIL_EQUAL)
		render.SetStencilTestMask(TBIT)
		render.SetStencilWriteMask(bitv)
		render.SetStencilReferenceValue(TBIT + bitv)
		drawBoth(caps[2])
		render.SetStencilCompareFunction(STENCIL_ALWAYS)
		render.SetStencilTestMask(255)
		render.SetStencilWriteMask(TBIT)
		render.SetStencilReferenceValue(0)
		drawBoth(caps[1])
		cam.PopModelMatrix()
	end
	render.OverrideDepthEnable(false, false)
	render.OverrideAlphaWriteEnable(false, false)
	render.OverrideColorWriteEnable(false, false)
	render.SetStencilWriteMask(255)
	render.SetStencilTestMask(255)
	render.SetStencilReferenceValue(0)
	render.SetStencilCompareFunction(STENCIL_ALWAYS)
	render.SetStencilPassOperation(STENCIL_KEEP)
	render.SetStencilZFailOperation(STENCIL_KEEP)
	render.SetStencilEnable(false)
	stats.masks = stats.masks + nAct
end

-- how big a hole is on the screen: the angle round the direction to its middle that holds all eight corners of its
-- plug (hull space; ex.. the eye). Sets b.hx.. (the direction), b.a, b.near (the eye is in or at the plug: everywhere).
local SX = { OUT_X, -IN_X }   -- (the second one per hole: an end wall is thicker)
local function outline(b, ex, ey, ez)
	local rx, ry, rz = ex - b.px, ey - b.py, ez - b.pz
	local qx = rx * b.fx + ry * b.fy + rz * b.fz
	b.eyeOut = qx > (OUT_X - IN_X) / 2
	local qy = rx * b.lx + ry * b.ly + rz * b.lz
	local qz = rx * b.ux + ry * b.uy + rz * b.uz
	local hy, hz = PLUG_Y[b.var], PLUG_Z[b.var]
	local inX = b.deep and IN_X + DEEP or IN_X
	SX[2] = -inX
	if qx > -inX - 6 and qx < OUT_X + 6 and qy > -hy - 6 and qy < hy + 6 and qz > -hz - 6 and qz < hz + 6 then
		b.near, b.a, b.hx, b.hy, b.hz = true, PI, 1, 0, 0
		return
	end
	local mid = (OUT_X - inX) / 2
	local cx, cy, cz = b.fx * mid - rx, b.fy * mid - ry, b.fz * mid - rz
	local d = mathsqrt(cx * cx + cy * cy + cz * cz)
	cx, cy, cz = cx / d, cy / d, cz / d
	local least = 1
	for i = 1, 2 do
		local x = SX[i]
		for j = -1, 1, 2 do
			for k = -1, 1, 2 do
				local y, z = hy * j, hz * k
				local vx = b.fx * x + b.lx * y + b.ux * z - rx
				local vy = b.fy * x + b.ly * y + b.uy * z - ry
				local vz = b.fz * x + b.lz * y + b.uz * z - rz
				local c = (vx * cx + vy * cy + vz * cz) / mathsqrt(vx * vx + vy * vy + vz * vz)
				if c < least then least = c end
			end
		end
	end
	b.near, b.a, b.hx, b.hy, b.hz = false, acos(least < -1 and -1 or least) + 0.01, cx, cy, cz
end
local function overlap(b, o)
	if b.near or o.near then return true end
	local c = b.hx * o.hx + b.hy * o.hy + b.hz * o.hz
	return acos(c > 1 and 1 or (c < -1 and -1 or c)) < b.a + o.a
end

-- before the solid things of a view: which holes are cut open in it, their planes, their openings into the stencil
-- (not in the 3D skybox's own pass. The second argument, "drawing the skybox", is no use: on a map with a painted sky
-- only - most space maps - it is true in the main view too.)
local function pre(_, _, sky)
	nAct, nBits = 0, 0
	if not next(list) then return end
	for hull, L in pairs(list) do
		L.nAct, L.nSlab, L.nPairs, L.bits = 0, 0, 0, 0
		if IsValid(hull) then hull.SGHoles = nil end
	end
	if sky then return end
	local on = cvHoles:GetBool()
	local eye = EyePos()
	local ex, ey, ez = eye.x, eye.y, eye.z
	nCand = 0
	for hull, L in pairs(list) do
		if IsValid(hull) and #L.holes > 0 and not hull:IsDormant() then
			hullBasis(hull)
			for k = 1, 12 do L.hb[k] = hb[k] end
			-- the eye in hull space (BreachDraw's quick test works there)
			local rx, ry, rz = ex - hb[1], ey - hb[2], ez - hb[3]
			L.ex = rx * hb[4] + ry * hb[5] + rz * hb[6]
			L.ey = rx * hb[7] + ry * hb[8] + rz * hb[9]
			L.ez = rx * hb[10] + ry * hb[11] + rz * hb[12]
			for _, b in ipairs(L.holes) do
				b.slab = nil
				local hx, hy, hz = b.px - L.ex, b.py - L.ey, b.pz - L.ez
				local d = hx * hx + hy * hy + hz * hz
				if (on or b.hatch) and b.thin and d < STENCIL_DIST * STENCIL_DIST and (b.hatch or IsValid(b.mdl)) and getMask(b.var, b.deep) then
					b.d = d
					-- into the row, nearest first
					local k = nCand + 1
					while k > 1 and cand[k - 1].d > d do cand[k] = cand[k - 1] k = k - 1 end
					cand[k] = b
					nCand = nCand + 1
				else
					setBody(b, 0)
				end
			end
		end
	end
	-- Nearest first. Holes in one wall plane share a bit (the wall is cut the same way for all of them). Where holes of
	-- two planes lie behind each other on the screen the ship is drawn with both cuts; a hole that lies behind holes of
	-- two other planes at once, or the eighth plane, shows its dark sheet.
	for i = 1, nCand do
		local b = cand[i]
		cand[i] = nil
		local L = list[b.hull]
		outline(b, L.ex, L.ey, L.ez)
		local slab
		for k = 1, L.nSlab do
			local s = L.slabs[k]
			if s.deep == b.deep and s.nx * b.nx + s.ny * b.ny + s.nz * b.nz > 0.9999 and math.abs(s.pd - (b.px * b.nx + b.py * b.ny + b.pz * b.nz)) < 0.1 then slab = s break end
		end
		local ok, mate = slab ~= nil or nBits < 7, nil
		if ok then
			for j = 1, L.nAct do
				local o = L.act[j]
				if o.slab ~= slab and o.slab ~= mate and overlap(b, o) then
					if mate then ok = false break end
					mate = o.slab
				end
			end
		end
		if ok then
			if not slab then
				L.nSlab = L.nSlab + 1
				slab = L.slabs[L.nSlab]
				if not slab then
					slab = { wn = Vector(), wni = Vector(), holes = {} }
					L.slabs[L.nSlab] = slab
				end
				nBits = nBits + 1
				slab.bit = bit.lshift(1, nBits - 1)
				slab.n = 0
				slab.nx, slab.ny, slab.nz = b.nx, b.ny, b.nz
				slab.pd = b.px * b.nx + b.py * b.ny + b.pz * b.nz
				-- the two planes in the world
				local H = L.hb
				local wx = H[4] * b.nx + H[7] * b.ny + H[10] * b.nz
				local wy = H[5] * b.nx + H[8] * b.ny + H[11] * b.nz
				local wz = H[6] * b.nx + H[9] * b.ny + H[12] * b.nz
				local at = slab.pd + wx * H[1] + wy * H[2] + wz * H[3]
				slab.wn:SetUnpacked(wx, wy, wz)
				slab.wni:SetUnpacked(-wx, -wy, -wz)
				slab.deep = b.deep
				slab.cut = b.deep and IN_CUT + DEEP or IN_CUT
				slab.dOut, slab.dIn = at + OUT_CUT, -at + slab.cut
				L.bits = L.bits + slab.bit
			end
			if mate then
				local known = false
				for k = 1, L.nPairs do
					local p, q = L.pairs[k * 2 - 1], L.pairs[k * 2]
					if (p == slab and q == mate) or (p == mate and q == slab) then known = true break end
				end
				if not known then
					L.nPairs = L.nPairs + 1
					L.pairs[L.nPairs * 2 - 1], L.pairs[L.nPairs * 2] = slab, mate
				end
			end
			slab.n = slab.n + 1
			slab.holes[slab.n] = b
			b.slab = slab
			L.nAct = L.nAct + 1
			L.act[L.nAct] = b
			nAct = nAct + 1
			act[nAct] = b
			b.hull.SGHoles = L
			-- the openings' matrix: the hole's place and axes in the world
			local H = L.hb
			local m = b.M
			local fx, fy, fz = H[4] * b.fx + H[7] * b.fy + H[10] * b.fz, H[5] * b.fx + H[8] * b.fy + H[11] * b.fz, H[6] * b.fx + H[9] * b.fy + H[12] * b.fz
			local lx, ly, lz = H[4] * b.lx + H[7] * b.ly + H[10] * b.lz, H[5] * b.lx + H[8] * b.ly + H[11] * b.lz, H[6] * b.lx + H[9] * b.ly + H[12] * b.lz
			local ux, uy, uz = H[4] * b.ux + H[7] * b.uy + H[10] * b.uz, H[5] * b.ux + H[8] * b.uy + H[11] * b.uz, H[6] * b.ux + H[9] * b.uy + H[12] * b.uz
			m:SetUnpacked(fx, lx, ux, H[1] + H[4] * b.px + H[7] * b.py + H[10] * b.pz,
				fy, ly, uy, H[2] + H[5] * b.px + H[8] * b.py + H[11] * b.pz,
				fz, lz, uz, H[3] + H[6] * b.px + H[9] * b.py + H[12] * b.pz,
				0, 0, 0, 1)
			setBody(b, 1)
		else
			setBody(b, 0)
		end
	end
	writeMasks()
end
hook.Add("PreDrawOpaqueRenderables", "SpaceGrid.Breach", pre)
-- (the see-through things - glass - are drawn later: the openings once more, should something have used the stencil between)
hook.Add("PreDrawTranslucentRenderables", "SpaceGrid.Breach", function(_, _, sky)
	if not sky and nAct > 0 then writeMasks() end
end)

-- one piece of a ship that has holes in this view (spacegrid_mesh.lua's draw, looseDraw): true = drawn here
local EQUAL, KEEP = STENCIL_EQUAL, STENCIL_KEEP
function S.BreachDraw(ent, hull, flags)
	local L = hull.SGHoles
	local n = L.nSlab
	local r = ent.SGBr
	if n == 0 or not r then return false end
	local cx, cy, cz = ent.SGBx, ent.SGBy, ent.SGBz
	local vx, vy, vz = cx - L.ex, cy - L.ey, cz - L.ez
	local d = mathsqrt(vx * vx + vy * vy + vz * vz)
	local inside = d <= r
	local ac = inside and PI or asin(r / d)
	render.SetStencilEnable(true)
	render.SetStencilWriteMask(0)
	render.SetStencilTestMask(L.bits)
	render.SetStencilReferenceValue(0)
	render.SetStencilCompareFunction(EQUAL)
	render.SetStencilPassOperation(KEEP)
	render.SetStencilFailOperation(KEEP)
	render.SetStencilZFailOperation(KEEP)
	ent:DrawModel(flags)
	local draws = 1
	local old
	local slabs = L.slabs
	for i = 1, n do
		local s = slabs[i]
		-- does this piece show anywhere within the outline of one of this wall's holes?
		local rel = inside
		if not rel then
			local holes = s.holes
			for k = 1, s.n do
				local b = holes[k]
				local sum = ac + b.a
				if b.near or sum >= PI or (vx * b.hx + vy * b.hy + vz * b.hz) / d >= cos(sum) then rel = true break end
			end
		end
		s.rel = rel
		if rel then
			-- where the piece lies against the wall (hull space): all of it on the room side, all outside, or both
			local at = cx * s.nx + cy * s.ny + cz * s.nz - s.pd
			s.at = at
			if old == nil then old = render.EnableClipping(true) end
			render.SetStencilReferenceValue(s.bit)
			if at < r - s.cut then
				render.PushCustomClipPlane(s.wni, s.dIn)
				ent:DrawModel(flags)
				render.PopCustomClipPlane()
				draws = draws + 1
			end
			if at > OUT_CUT - r then
				render.PushCustomClipPlane(s.wn, s.dOut)
				ent:DrawModel(flags)
				render.PopCustomClipPlane()
				draws = draws + 1
			end
		end
	end
	-- holes of two walls behind each other on the screen: where both show, neither wall's slab
	local pairs2 = L.pairs
	for i = 1, L.nPairs do
		local s, o = pairs2[i * 2 - 1], pairs2[i * 2]
		if s.rel and o.rel then
			render.SetStencilReferenceValue(s.bit + o.bit)
			for k = 1, 4 do
				local sIn, oIn = k <= 2, k % 2 == 1
				if (sIn and s.at < r - s.cut or not sIn and s.at > OUT_CUT - r) and (oIn and o.at < r - o.cut or not oIn and o.at > OUT_CUT - r) then
					render.PushCustomClipPlane(sIn and s.wni or s.wn, sIn and s.dIn or s.dOut)
					render.PushCustomClipPlane(oIn and o.wni or o.wn, oIn and o.dIn or o.dOut)
					ent:DrawModel(flags)
					render.PopCustomClipPlane()
					render.PopCustomClipPlane()
					draws = draws + 1
				end
			end
		end
	end
	if old ~= nil then render.EnableClipping(old) end
	render.SetStencilWriteMask(255)
	render.SetStencilTestMask(255)
	render.SetStencilCompareFunction(STENCIL_ALWAYS)
	render.SetStencilEnable(false)
	stats.draws = stats.draws + draws
	stats.cut = stats.cut + 1
	return true
end

-- for tests: what is shown (holes, of them with a model, cut open in the last view, marks, extra draws since the last call)
function S.BreachInfo()
	local holes, models, marks, plates = 0, 0, 0, 0
	for _, L in pairs(list) do
		for _, b in ipairs(L.holes) do
			holes = holes + 1
			if IsValid(b.mdl) then models = models + 1 end
		end
		for _, m in ipairs(L.marks) do
			marks = marks + 1
			if IsValid(m.plate) then plates = plates + 1 end
		end
	end
	local r = { holes = holes, models = models, marks = marks, plates = plates, cut = nAct, masks = stats.masks, draws = stats.draws, pieces = stats.cut }
	stats.masks, stats.draws, stats.cut = 0, 0, 0
	return r
end

-- gone with the hull
hook.Add("EntityRemoved", "SpaceGrid.Breach", function(ent)
	local L = list[ent]
	if not L then return end
	-- (a full update removes and re-creates the entity: only clean up when it is really gone)
	timer.Simple(0, function()
		if IsValid(ent) then return end
		dropAll(L)
		if list[ent] == L then list[ent] = nil end
	end)
end)
hook.Add("NotifyShouldTransmit", "SpaceGrid.Breach", function(ent, should)
	local L = list[ent]
	if not L then return end
	for _, b in ipairs(L.holes) do
		if IsValid(b.mdl) then b.mdl:SetNoDraw(not should) end
		if IsValid(b.plate) then b.plate:SetNoDraw(not should) end
	end
	for _, m in ipairs(L.marks) do
		if IsValid(m.plate) then m.plate:SetNoDraw(not should) end
	end
end)

-- ---- the patch bar, while looking at a hole up close
hook.Add("HUDPaint", "SpaceGrid.Breach", function()
	if not next(list) then return end
	local ply = LocalPlayer()
	local eye, aim = ply:EyePos(), ply:GetAimVector()
	for hull, L in pairs(list) do
		if IsValid(hull) and #L.holes > 0 and hull:GetPos():DistToSqr(eye) < 9e6 + hull:BoundingRadius() ^ 2 then
			for _, b in ipairs(L.holes) do
				if b.hatch then continue end
				local to = hull:LocalToWorld(b.lpos)
				to:Sub(eye)
				local len = to:Length()
				-- (not a tube's opening while the tube still holds it: nothing to patch there)
				if len < 110 and to:Dot(aim) > 0.9 * len and not b.sealed then
					local w, h = 220, 10
					local x, y = ScrW() / 2 - w / 2, ScrH() / 2 + 40
					draw.SimpleTextOutlined(S.T and S.T("breach.patch") or "Hull breach - hold E to patch", "DermaDefaultBold", ScrW() / 2, y - 6, color_white, TEXT_ALIGN_CENTER, TEXT_ALIGN_BOTTOM, 1, color_black)
					surface.SetDrawColor(0, 0, 0, 180) surface.DrawRect(x, y, w, h)
					surface.SetDrawColor(90, 220, 255, 230) surface.DrawRect(x + 1, y + 1, (w - 2) * math.Clamp(math.max(b.patch or 0, b.disp or 0), 0, 1), h - 2)
					return
				end
			end
		end
	end
end)
