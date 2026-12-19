-- SpaceGrid: hull breaches. A heavy hit on a ship tears a hole in the wall it hits: the
-- room behind loses its air (sv_air.lua, SealedAt), its doors shut and lock by themselves (the rest of the ship
-- keeps its air; E on a door unlocks it), and the crew patches the hole by holding E on it. Admin switch
-- spacegrid_breaches (SpaceGrid settings
-- page). Breaches go with their part; a copy of the ship has none.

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
local function rekey(hull)
	local keys
	for _, b in ipairs(hull.SGBreaches or {}) do
		keys = keys or {}
		keys[b.key] = true
	end
	hull.SGBreachKeys = keys
	hull.SGAirCache = nil
end

local function send(hull, to)
	net.Start("SpaceGrid.Breach")
	net.WriteEntity(hull)
	local list = hull.SGBreaches or {}
	net.WriteUInt(#list, 4)
	for _, b in ipairs(list) do
		net.WriteVector(b.lpos)
		net.WriteNormal(b.n)
		net.WriteFloat(b.patch or 0)
		net.WriteUInt(b.seed or 0, 8)
		net.WriteBool(b.thin or false)
	end
	-- the patch plates that stay as marks where a hole was welded shut (the look only, cl_breach.lua)
	local marks = hull.SGPatches or {}
	net.WriteUInt(#marks, 4)
	for _, m in ipairs(marks) do
		net.WriteVector(m.lpos)
		net.WriteNormal(m.n)
		net.WriteUInt(m.seed or 0, 8)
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
					if air.port[i] == sec and not SpaceGrid.IsMount(port.type) then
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
-- whether only the small hole fits. All in hull space; nil when the part has no such box there.
local WALL_BACK = 48
local AXES = { "x", "y", "z" }
local function wallAt(part, def, lpos, dir)
	if not def.boxes then return nil end
	local o = WorldToLocal(lpos - dir * WALL_BACK, angle_zero, part.pos, part.ang)
	local d = WorldToLocal(dir, angle_zero, vector_origin, part.ang)
	local best, bt, bax, bsign
	for _, bx in ipairs(def.boxes) do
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
	if not best then return nil end
	local mn, mx = best[1][1], best[1][2]
	local q = o + d * best[2]
	local thin = math.abs(mx[bax] - mn[bax]) <= 10
	local small = false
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
			if lo > hi then thin = false lo = (math.min(mn[k], mx[k]) + math.max(mn[k], mx[k])) / 2 hi = lo end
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
	return LocalToWorld(q, angle_zero, part.pos, part.ang), (LocalToWorld(n, angle_zero, vector_origin, part.ang)), thin, small
end

-- tear a hole at a place of the hull (hull space) for a shot travelling along dir (hull space); nil when it can not be
-- (look: 0..254 picks the hole's shape and turn - for tests; random without)
function B.Tear(hull, lpos, dir, look)
	local st = hull.SG
	if not (st and CV:GetBool()) then return nil end
	local list = hull.SGBreaches or {}
	if #list >= B.MAX then return nil end
	for _, b in ipairs(list) do if b.lpos:DistToSqr(lpos) < B.APART * B.APART then return nil end end
	dir = dir:GetNormalized()
	local inner = lpos + dir * B.DEPTH
	local part = SpaceGrid.StatePartAt(st, inner, 0)
	if not part then return nil end
	-- (only a wall with a room behind it: SealedAt answers nil for no part, and a room that is already open counts too)
	if SpaceGrid.SealedAt(hull, inner) == nil then return nil end
	local def = SpaceGrid.Parts[part.t]
	local q = WorldToLocal(inner, angle_zero, part.pos, part.ang)
	-- the hole sits on the wall's outside face, square to it; its look: one of three shapes and a turn (seed)
	local wpos, wn, thin, small = wallAt(part, def, lpos, dir)
	if wpos then
		for _, o in ipairs(list) do if o.lpos:DistToSqr(wpos) < B.APART * B.APART then return nil end end
		lpos = wpos
	end
	local seed = look or math.random(0, 254)
	if small then seed = seed - seed % 3 + 2 end   -- (shape = seed % 3 + 1: only the small puncture fits a narrow wall)
	local b = { pid = part.id, lpos = lpos, n = wn or -dir, key = part.id * 65536 + SpaceGrid.AirSection(def, q), t = CurTime(), patch = 0,
		seed = seed, thin = thin or false }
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
	if marks then
		for i = #marks, 1, -1 do if not st.parts[marks[i].pid] then table.remove(marks, i) gone = true end end
	end
	if not list then
		if gone then send(hull) end
		return
	end
	local n = #list
	-- (a part taken off or cut away takes its hole along: the doors that hole locked unlock, as when it is patched)
	local dropped = {}
	for i = n, 1, -1 do if not st.parts[list[i].pid] then dropped[#dropped + 1] = table.remove(list, i) end end
	for _, b in ipairs(dropped) do unlockOf(list, b) end
	if #list ~= n then rekey(hull) send(hull) elseif gone then send(hull) end
end

-- a ship cut in two (sv_hull.lua splitOff): the holes and patch plates of the cut-off parts go with them to the new
-- piece (newId: old part id -> the piece's part id; at, ang: where the piece's origin sat in the old ship). The old ship
-- drops them itself (B.Check at its Commit). The piece's doors are made at its Commit: its holes shut them a moment later.
function B.Carry(from, to, newId, at, ang)
	if not (IsValid(from) and IsValid(to)) then return end
	local function move(e)
		local id = newId[e.pid]
		if not id then return nil end
		local lp = WorldToLocal(e.lpos, angle_zero, at, ang)
		local n = WorldToLocal(e.n, angle_zero, vector_origin, ang)
		return id, lp, n
	end
	local holes, marks = {}, {}
	for _, b in ipairs(from.SGBreaches or {}) do
		local id, lp, n = move(b)
		if id then
			holes[#holes + 1] = { pid = id, lpos = lp, n = n, key = id * 65536 + b.key % 65536, t = b.t, patch = b.patch,
				seed = b.seed, thin = b.thin, locked = {} }
		end
	end
	for _, m in ipairs(from.SGPatches or {}) do
		local id, lp, n = move(m)
		if id then marks[#marks + 1] = { pid = id, lpos = lp, n = n, seed = m.seed } end
	end
	if #holes == 0 and #marks == 0 then return end
	to.SGBreaches = #holes > 0 and holes or nil
	to.SGPatches = #marks > 0 and marks or nil
	rekey(to)
	send(to)
	if #holes > 0 then
		timer.Simple(0, function()
			if not IsValid(to) then return end
			for _, b in ipairs(to.SGBreaches or {}) do sealRoom(to, b.key, b.locked) end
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
					marks[#marks + 1] = { pid = b.pid, lpos = b.lpos, n = b.n, seed = b.seed }
					B.Remove(hull, i)
					local snd = SpaceGrid.Sounds and SpaceGrid.Sounds.breach
					if snd then SpaceGrid.Play(hull:LocalToWorld(b.lpos), snd.patched, 70, 0.7) end
					hook.Run("SpaceGrid.BreachPatched", hull, b, ply)
				elseif first or math.floor(b.patch * 4) ~= math.floor((b.patch - 0.1 / B.PATCH) * 4) then
					send(hull)   -- (the progress: at the start and a few times while patching)
				end
			end
		end
	end
end)

-- a player who joins late sees the holes
hook.Add("PlayerInitialSpawn", "SpaceGrid.Breach", function(ply)
	timer.Simple(5, function()
		if not IsValid(ply) then return end
		for _, hull in ipairs(ents.FindByClass("spacegrid_hull")) do
			if (hull.SGBreaches and #hull.SGBreaches > 0) or (hull.SGPatches and #hull.SGPatches > 0) then send(hull, ply) end
		end
	end)
end)
