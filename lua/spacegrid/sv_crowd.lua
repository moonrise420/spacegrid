-- SpaceGrid: too much round one very big ship. The physics keeps, for every body, a list of pairs: each block of what moves
-- near it with each of its own pieces in reach. A list holds 65,532 pairs, one more and the game is gone (vphysics x64
-- +0xAAFF0,: four loose ships on a carrier of 1000 pieces). And it breaks earlier: the numbers in it are read back with a
-- sign (+0x96AE4), so from pair 32,768 on the next look at the list reads outside it. So the pairs round big ships are counted, and before a list
-- can fill:
--   1. ships that lie still there with nobody flying them are parked (frozen, as with the physgun; flying off frees them)
--   2. the others get a keel of fewer blocks for the time being
--   3. what would still be too many does not touch the big ship (SpaceGrid.Crowded, asked by the keel's collision rule); a tick
--      later it has a keel of one block and touches it, or is parked: it must not sink into the ship it stands on
-- Usual ships never come near this: a keel has one to a few blocks.
-- The map's own pieces count as well (sv_mappieces.lua): they fill the list of what moves among them.
local SOFT = 18000    -- from here on 1 and 2
local OWN = 24000     -- as much may be in a mover's own list
-- And the map has a list like a ship: everything that moves is in it with the pieces round it, all together (1000 blocks, slow, over
-- one spot of gm_construct ended the game). So all loose ships share this much:
local MAP = 26000
local HARD = 26000    -- from here on 3
SpaceGrid.CROWD_ASK = 150   -- hulls of so many pieces ask about everything that comes near, not only about ships
local HELD = 900      -- a ship held in the physgun reaches so much further, whatever its speed is now
local MARGIN = 200    -- how far round a keel the physics looks for pieces (and further for a fast one)

-- the middle and the reach of what moves (a keel, or a held ship's own hull), in its own space, and its number of blocks
local function shape(m)
	if m.SpaceGridKeel then
		local boxes = m.SGBoxes
		if not boxes or #boxes == 0 then return nil end
		if m.SGShapeOf ~= boxes then
			local lo, hi = Vector(math.huge, math.huge, math.huge), Vector(-math.huge, -math.huge, -math.huge)
			for _, bx in ipairs(boxes) do
				lo = Vector(math.min(lo.x, bx[1].x), math.min(lo.y, bx[1].y), math.min(lo.z, bx[1].z))
				hi = Vector(math.max(hi.x, bx[2].x), math.max(hi.y, bx[2].y), math.max(hi.z, bx[2].z))
			end
			m.SGShapeOf, m.SGShapeMid, m.SGShapeRad = boxes, (lo + hi) / 2, (hi - lo):Length() / 2
		end
		return m.SGShapeMid, m.SGShapeRad, m.SGBlocks or #boxes
	end
	if not m.SpaceGridHull then   -- (a thing of another addon: its body's pieces, counted once per model)
		local mdl = m:GetModel() or ""
		if m.SGShapeOf ~= mdl then
			local p = m:GetPhysicsObject()
			local c = IsValid(p) and p:GetMeshConvexes()
			m.SGShapeOf, m.SGShapeN = mdl, c and #c or 1
		end
		return m:OBBCenter(), (m:OBBMaxs() - m:OBBMins()):Length() / 2, m.SGShapeN
	end
	if not m.SGMins then return nil end
	return (m.SGMins + m.SGMaxs) / 2, (m.SGMaxs - m.SGMins):Length() / 2, m.SGPieces or 1
end

-- where a hull's pieces are: { { x, y, z, reach }, ... }
local function spots(hull)
	if hull.SGSpots then return hull.SGSpots end
	local out = {}
	for i, pts in ipairs(hull.SGConv or {}) do
		local lx, ly, lz, hx, hy, hz = math.huge, math.huge, math.huge, -math.huge, -math.huge, -math.huge
		for _, p in ipairs(pts) do
			local x, y, z = p.x, p.y, p.z
			if x < lx then lx = x end if x > hx then hx = x end
			if y < ly then ly = y end if y > hy then hy = y end
			if z < lz then lz = z end if z > hz then hz = z end
		end
		out[i] = { (lx + hx) / 2, (ly + hy) / 2, (lz + hz) / 2, math.sqrt((hx - lx) ^ 2 + (hy - ly) ^ 2 + (hz - lz) ^ 2) / 2 }
	end
	hull.SGSpots = out
	return out
end

-- the pairs of what moves (m) with a hull: its blocks x the hull's pieces in its reach. blocks: with so many instead; further:
-- so much further round it (not kept)
local function pairsOf(m, hull, blocks, further)
	local mid, rad, n = shape(m)
	if not mid then return 0 end
	n = blocks or n
	local p = m:GetPhysicsObject()
	local c = hull:WorldToLocal(m:LocalToWorld(mid))
	local lo, hi = hull.SGMins, hull.SGMaxs
	if not lo then return 0 end
	-- (held in the physgun it is fast from one moment to the next: always as if it were)
	local r = rad + MARGIN + math.max(IsValid(p) and p:GetVelocity():Length() * 0.6 or 0, (m.SGHull or m).SGHeldBy and HELD or 0) + (further or 0)
	local dx, dy, dz = math.max(lo.x - c.x, c.x - hi.x, 0), math.max(lo.y - c.y, c.y - hi.y, 0), math.max(lo.z - c.z, c.z - hi.z, 0)
	if dx * dx + dy * dy + dz * dz > r * r then return 0 end
	-- (counted anew when it has moved a little way, or either was built on)
	m.SGCrowdNear = m.SGCrowdNear or setmetatable({}, { __mode = "k" })
	local q, list = m.SGCrowdNear[hull], spots(hull)
	if not q or q.list ~= list or math.abs(q.r - r) > 48 or q.c:DistToSqr(c) > 48 * 48 then
		local k, x, y, z = 0, c.x, c.y, c.z
		local reach = r + 48
		for _, s in ipairs(list) do
			local a, b, d, e = s[1] - x, s[2] - y, s[3] - z, s[4] + reach
			if a * a + b * b + d * d < e * e then k = k + 1 end
		end
		q = { list = list, r = r, c = c, k = k }
		if not further then m.SGCrowdNear[hull] = q end
	end
	return q.k * n
end

-- (docked with StarCore, or a half of the same cut ship: these two do not meet)
local function apart(m, hull)
	local h = m.SGHull or m
	if h == hull then return true end
	if m.StarCoreDockOn and m.StarCoreDockOn[hull] or hull.StarCoreDockOn and hull.StarCoreDockOn[m] then return true end
	return m.SGApart ~= nil and m.SGApart[hull] ~= nil
end

-- the pieces of all ships together (counted once a tick). A keel's own list takes the pieces of every ship round it: a fleet of
-- small ones fills it as well as one big one (crashfuzz6: 36 blocks among fourteen ships of 60 to 250 pieces)
local fleet, fleetAt = 0, -1
local function fleetPieces()
	local now = engine.TickCount()
	if fleetAt ~= now then
		fleet, fleetAt = 0, now
		for h in pairs(SpaceGrid.Keeled) do if IsValid(h) then fleet = fleet + (h.SGPieces or 0) end end
	end
	return fleet
end

local mapAll, mapNear, mapSum   -- (below)

-- what moves: every keel that is not frozen. The sum of their blocks.
local movers, sum = {}, 0
local function collect()
	movers, sum = {}, 0
	for h in pairs(SpaceGrid.Keeled) do
		if IsValid(h) then
			local k = h.SGKeel
			local m = k
			local p = IsValid(m) and m:GetPhysicsObject()
			if IsValid(p) and p:IsMotionEnabled() then
				local _, _, n = shape(m)
				movers[#movers + 1] = m
				sum = sum + (n or 0)
			end
		end
	end
end

-- Who touches a hull: hull.SGCrowdIn[mover] = when it was let in. Who came first stays in; what comes later and would be too
-- much does not touch it. (By the entities' numbers it went wrong: a number is given again, a later ship had a lower one.)
-- The pairs of all that are in, and those of one of them alone
local function pairsIn(hull, but)
	local all = 0
	for o, t in pairs(hull.SGCrowdIn or {}) do
		local p = IsValid(o) and o:GetPhysicsObject()
		-- (a frozen one has no pairs; one that is just being let go is still frozen while it is asked about)
		if not IsValid(p) or not p:IsMotionEnabled() and CurTime() - t > 1 or apart(o, hull) then hull.SGCrowdIn[o] = nil
		elseif o ~= but then all = all + pairsOf(o, hull) end
	end
	return all
end

-- The game must be told when the answer about two bodies changes (CollisionRulesChanged), and not in the middle of a question.
local function tell(m)
	if m.SGTell then return end
	m.SGTell = true
	timer.Simple(0, function() if IsValid(m) then m.SGTell = nil m:CollisionRulesChanged() end end)
end

-- must m not touch this hull, as a list would fill? (look: the timer below looks whether there is room again - what the game
-- asks in between gets the same answer as before)
function SpaceGrid.Crowded(m, hull, look)
	local pieces = hull.SGPieces or 0
	local _, _, n = shape(m)
	if not n then return false end
	local few = n * fleetPieces() <= HARD   -- (all ships there are cannot fill its own list)
	if few and pieces < 100 and pieces * math.max(sum, n) <= HARD then return false end
	local inside = hull.SGCrowdIn
	if not inside then inside = setmetatable({}, { __mode = "k" }) hull.SGCrowdIn = inside end
	local out = m.SGPassed and m.SGPassed[hull]
	if out and not look then return true end
	-- (let in: nothing to count while all of them together cannot fill it)
	local sumIn = n
	for o in pairs(inside) do if o ~= m and IsValid(o) then local _, _, c = shape(o) sumIn = sumIn + (c or 0) end end
	if few and not out and pieces * sumIn <= HARD and n * pieces <= HARD / 4 then inside[m] = CurTime() return false end
	local own = pairsOf(m, hull)
	local all = own + pairsIn(hull, m)
	-- (its own list too: several big ships round one)
	local mine = own
	for h in pairs(SpaceGrid.Keeled) do if IsValid(h) and h ~= hull and h.SGCrowdIn and h.SGCrowdIn[m] and not apart(m, h) then mine = mine + pairsOf(m, h) end end
	local most = out and HARD * 0.7 or HARD   -- (one that was kept out comes in again only when there is real room)
	if all <= most and mine <= most then
		inside[m] = CurTime()
		return false
	end
	if inside[m] then tell(m) end   -- (it was let in before)
	inside[m] = nil
	m.SGPassed = m.SGPassed or setmetatable({}, { __mode = "k" })
	m.SGPassed[hull] = true
	if m.SpaceGridKeel and not m.SGRefused then
		m.SGRefused = true
		timer.Simple(0, function() SpaceGrid.CrowdRefused(m) end)
	end
	return true
end

-- another addon's thing of many pieces at a very big hull: its share of the list is a quarter
function SpaceGrid.CrowdedThing(e, hull)
	if not IsValid(e) or e:IsWorld() or e:IsNPC() then return false end
	local _, _, n = shape(e)
	if not n or n < 8 or n * (hull.SGPieces or 0) <= HARD / 4 then return false end
	-- (looked at with room to spare, and the answer kept for a while)
	local kept = e.SGCrowdThing
	if not kept then kept = setmetatable({}, { __mode = "k" }) e.SGCrowdThing = kept end
	local q, list = kept[hull], spots(hull)
	if q and q.list == list and CurTime() - q.at < 5 then return q.no end
	local no = pairsOf(e, hull, nil, 300) > HARD / 4
	if q and q.no ~= no then tell(e) end
	kept[hull] = { list = list, at = CurTime(), no = no }
	return no
end

local told = setmetatable({}, { __mode = "k" })
local function flown(hull)
	local core = hull.SGCore
	if hull.SGHeldBy then return true end
	return IsValid(core) and (core.Helm and core.Helm.on or core.DockedTo) and true or false
end
-- a keel that may be made anew right now (not held together with a cut's other half, docked, in a gate)
local function free(hull)
	local k = hull.SGKeel
	return IsValid(k) and (k.SGHolds or 0) == 0 and not k.AGPRideWith and not hull.AGPRideWith and not k.StarCoreDockOn
end
local function setCap(hull, cap)
	if hull.SGKeelCap == cap or not free(hull) then return end
	hull.SGKeelCap = cap
	SpaceGrid.SyncKeel(hull, SpaceGrid.KeelState(hull), hull.SGMassNow)
end

-- (a ship that is shaken, sv_keel.lua: so many blocks for some seconds)
function SpaceGrid.CrowdCap(hull, cap)
	if hull.SGKeelCap and hull.SGKeelCap <= cap then hull.SGCapLook = CurTime() + 4 return end
	hull.SGCapLook = CurTime() + 4
	-- (not at once: who asks is in the middle of the step, with the body in hand)
	timer.Simple(0, function() if IsValid(hull) then setCap(hull, cap) end end)
end

-- the map's pieces a mover can reach: its own radius and the way its tips move in a tenth of a second; more for what it may be
-- given until the next look, and for a hit that spins it
function mapAll() local _, all = SpaceGrid.MapPieces() return all or 0 end
function mapNear(m, vel)
	local mid, rad = shape(m)
	local p = m:GetPhysicsObject()
	if not mid or not IsValid(p) then return 0 end
	local v = math.max(p:GetVelocity():Length(), vel and vel:Length() or 0)
	local r = rad + 250 + v * 0.2 + p:GetAngleVelocity():Length() * math.pi / 180 * rad * 0.1
	local at, q = m:LocalToWorld(mid), m.SGMapNear
	if not q or math.abs(q.r - r) > 64 or q.at:DistToSqr(at) > 64 * 64 then
		q = { at = at, r = r, n = SpaceGrid.MapNear(at, r + 64) }
		m.SGMapNear = q
	end
	return q.n
end

-- What else is loose (props, cars, other addons' things) is in the map's list as well. Counted four times a second at most, the map
-- looked at for so many of them in one go; the others keep their last number until their turn.
local others, othersAt, othersTurn = 0, -1, 0
local LOOKS = 40
local function otherThings()
	if CurTime() < othersAt then return others end
	othersAt, others = CurTime() + 0.25, 0
	local list = {}
	for _, e in ents.Iterator() do
		if e:GetMoveType() == MOVETYPE_VPHYSICS and not e.SpaceGridKeel and not e.SpaceGridHull and not e:IsWorld() and e:IsSolid() then
			local p = e:GetPhysicsObject()
			if IsValid(p) and p:IsMotionEnabled() and not p:IsAsleep() and p:IsCollisionEnabled() then list[#list + 1] = e end
		end
	end
	for i, e in ipairs(list) do
		local _, _, n = shape(e)
		if #list <= LOOKS or (i - 1 - othersTurn) % #list < LOOKS or not e.SGMapNear then e.SGMapShare = (n or 1) * mapNear(e) end
		others = others + (e.SGMapShare or 0)
	end
	othersTurn = #list > LOOKS and (othersTurn + LOOKS) % #list or 0
	return others
end
SpaceGrid.CrowdOthers = otherThings   -- (tests read it)

-- what all that is loose has in the map's list (but one ship)
function mapSum(but)
	local all = otherThings()
	for h in pairs(SpaceGrid.Keeled) do
		local k = IsValid(h) and h.SGKeel
		local p = IsValid(k) and k ~= but and k:GetPhysicsObject()
		if IsValid(p) and p:IsMotionEnabled() then local _, _, n = shape(k) all = all + (n or 0) * mapNear(k) end
	end
	return all
end

-- Things that are tied to a ship, touch it or are stuck in its walls: a rope of 200 to a ship far away pulls each step with all it has,
-- the physics pushes what is jammed out again. A car came to 6,500 degrees a second and flew off at 19,800 units; it was listed with
-- half the map's pieces, and with one ship more let go beside it the map's list was full (crashfuzz6). So as long as they are tied,
-- and for some seconds after a touch, they get no faster than a loose ship may.
local touched = {}
local jams = {}    -- a body of a touched thing -> { o, at, n }
local atShip = setmetatable({}, { __mode = "k" })   -- thing -> the ship it touched or is tied to
local stuck = {}   -- { o, i, hull, at, lp, la, since, hold }: held still in a wall
local JAM_HOLD, JAM_MOST = 2, 16   -- (seconds in a ship that moves, before it may try to come free; twice as long each time it fails)
local cords = {}   -- rope (the constraint) -> { e, ship }
local function touch(ship, data)
	local o = data.HitEntity
	if not IsValid(o) or o:IsWorld() or o.SpaceGridKeel or o.SpaceGridHull or o:IsPlayer() or o:IsNPC() then return end
	touched[o], atShip[o] = CurTime() + 3, ship
end
function SpaceGrid.WatchTouch(e) if not e.SGTouchCall then e.SGTouchCall = e:AddCallback("PhysicsCollide", touch) end end
local function ours(e) return IsValid(e) and (e.SpaceGridKeel or e.SpaceGridHull) end
-- A loose ship tied to something that stands (the map, a parked ship, a frozen prop), straight or by a thing between: the tie can
-- fling it at any speed in a single step, and then each of its blocks is listed with most of the map. A car welded to a loose ship
-- and then into the wall of a parked one ended the game (crashfuzz7). So such a ship has a keel of two blocks.
local MOORED_CAP = 2
local function hullOf(e) return e.SpaceGridHull and e or e.SpaceGridKeel and e.SGHull or nil end
local function holds(c, from, but)   -- what this tie leads to stands
	if not IsValid(c) or c.Type == "NoCollide" or not c.Type then return false end
	local o = c.Ent1 == from and c.Ent2 or c.Ent1
	if not o or o == from then return false end
	if o:IsWorld() then return true end
	if not IsValid(o) or o:GetClass() == "starcore" then return false end
	local h = hullOf(o)
	if h == but then return false end
	if h then
		local k = IsValid(h) and h.SGKeel
		local p = IsValid(k) and k:GetPhysicsObject()
		return not IsValid(p) or not p:IsMotionEnabled()
	end
	local p = o:GetPhysicsObject()
	return IsValid(p) and not p:IsMotionEnabled() and not o.SGJammedIn and not (SpaceGrid.Resting and SpaceGrid.Resting[o]) and o.SGRiderOf ~= but, o
end
function SpaceGrid.Moored(h)
	local k = h.SGKeel
	local kp = IsValid(k) and k:GetPhysicsObject()
	local core = h.SGCore
	if not IsValid(kp) or not kp:IsMotionEnabled() or IsValid(core) and core.DockedTo then return false end
	for _, e in ipairs({ h, k }) do
		for _, c in pairs(e.Constraints or {}) do
			local yes, thing = holds(c, e, h)
			if yes then return true end
			for _, c2 in pairs(thing and thing.Constraints or {}) do if holds(c2, thing, h) then return true end end
		end
	end
	return false
end
local function tied(c)
	if not IsValid(c) then return end
	local a, b = c.Ent1, c.Ent2
	if ours(a) then a, b = b, a end
	if not (ours(b) and IsValid(a) and not ours(a) and not a:IsWorld()) then return end
	-- (a ship's own core is a part of it: at more than 1000 it was fast and did not come off its spot, so it was held as jammed -
	-- and the ship, welded to it, stood still in the air for two seconds)
	if hullOf(b).SGCore == a and not SpaceGrid.JamWorld then return end
	touched[a], atShip[a] = CurTime() + 3, b
	-- (at once, not at the next look)
	for _, x in pairs(a.Constraints or {}) do
		for _, o in ipairs({ x.Ent1, x.Ent2 }) do
			local h = IsValid(o) and hullOf(o)
			if IsValid(h) and not SpaceGrid.NoMoor and SpaceGrid.Moored(h) then SpaceGrid.CrowdCap(h, MOORED_CAP) end
		end
	end
	if c.Type == "Rope" and not cords[c] and c.LPos1 and c.LPos2 then cords[c] = { e = a, ship = b, first = c.Ent1 == a } end
end
-- A rope far too short for the way to its ship (the ship jumped off, or it was tied like that) would pull all of the way in one step,
-- and again in the next. It lets go and the thing is reeled in; near enough, the rope holds again.
local FAR, NEAR = 100, 5
function SpaceGrid.Reeled(c) return cords[c] and cords[c].off or false end   -- (tests read it)
local function reel()
	for c, r in pairs(cords) do
		if not IsValid(c) or not IsValid(r.e) or not IsValid(r.ship) then cords[c] = nil continue end
		local pe = r.e:GetPhysicsObjectNum(r.first and c.Bone1 or c.Bone2 or 0)
		local ps = r.ship:GetPhysicsObjectNum(r.first and c.Bone2 or c.Bone1 or 0)
		if not IsValid(pe) or not IsValid(ps) then continue end
		local from, to = pe:LocalToWorld(r.first and c.LPos1 or c.LPos2), ps:LocalToWorld(r.first and c.LPos2 or c.LPos1)
		local way = to - from
		local over = way:Length() - (c.length or 0) - (c.addlength or 0)
		-- (jammed in a wall it is held, and goes with the ship: nothing to pull)
		if not r.off and (r.e.SGJammedIn or over > FAR and pe:IsMotionEnabled() and not r.e:IsPlayerHolding()) then
			r.off, r.best, r.bestAt = true, over, CurTime()
			c:Input("TurnOff")
		elseif r.off and not r.e.SGJammedIn and (over < NEAR or not pe:IsMotionEnabled()) then
			r.off = nil
			c:Input("TurnOn")
		end
		if r.off and not r.e.SGJammedIn then
			local ship = r.ship.SpaceGridHull and r.ship.SGKeel or r.ship
			local sp = IsValid(ship) and ship:GetPhysicsObject()
			local v = IsValid(sp) and sp:IsMotionEnabled() and sp:GetVelocity() or vector_origin
			-- (a wall is in between: it lets it hang, and tries again in a while)
			local now = CurTime()
			if over < r.best - 10 then r.best, r.bestAt = over, now end
			if now - r.bestAt > 3 then r.best, r.bestAt = over, now end
			if now - r.bestAt < 0.5 and not util.TraceLine({ start = from, endpos = to - way:GetNormalized() * 10, ignoreworld = true, filter = function(x) return x == r.ship end }).Hit then
				pe:Wake()
				pe:SetVelocity(v + way:GetNormalized() * math.min(200 + over * 3, 1500))
				pe:AddAngleVelocity(pe:GetAngleVelocity() * -0.1)
			end
		end
	end
end
hook.Add("OnEntityCreated", "SpaceGrid.Tied", function(c)
	if IsValid(c) and c:GetClass():sub(1, 5) == "phys_" then timer.Simple(0, function() tied(c) end) end
end)
timer.Create("SpaceGrid.Tied", 1, 0, function()
	for h in pairs(SpaceGrid.Keeled) do
		for _, e in ipairs({ h, h.SGKeel }) do
			if IsValid(e) then for _, c in pairs(e.Constraints or {}) do tied(c) end end
		end
		if SpaceGrid.Moored(h) and not SpaceGrid.NoMoor then SpaceGrid.CrowdCap(h, MOORED_CAP) end
	end
end)
local TIP, TIP_MANY = 4000 * 57.3, 1500 * 57.3   -- (how fast its tips may move; of many blocks: less)
-- What is held still holds what it is tied to: it could nail a flying ship to the spot. So its ties to the ship, straight or by one thing between, let go for as long (it is carried along: nothing shifts).
local function loose(o, hull)
	o.SGJamOff = o.SGJamOff or {}
	for _, c in pairs(o.Constraints or {}) do
		if IsValid(c) and c:GetClass():sub(1, 5) == "phys_" and c:GetClass() ~= "phys_spring" and not cords[c] and not o.SGJamOff[c] then
			local t = c.Ent1 == o and c.Ent2 or c.Ent1
			local on = IsValid(t) and t ~= o and hullOf(t) == hull
			if IsValid(t) and t ~= o and not on then
				for _, c2 in pairs(t.Constraints or {}) do
					if IsValid(c2) and (IsValid(c2.Ent1) and hullOf(c2.Ent1) == hull or IsValid(c2.Ent2) and hullOf(c2.Ent2) == hull) then on = true end
				end
			end
			if on then o.SGJamOff[c] = true c:Input("TurnOff") end
		end
	end
end
local function tieAgain(o)
	if not IsValid(o) or not o.SGJamOff then return end
	for c in pairs(o.SGJamOff) do if IsValid(c) then c:Input("TurnOn") end end
	o.SGJamOff = nil
end
local function hold(o, hull, air)   -- (air: not in a wall for sure, so it may try again at a parked ship too)
	-- (came free and is stuck again in no time: longer)
	local n = o.SGJamFree and CurTime() - o.SGJamFree < 1.5 and math.min((o.SGJamHold or JAM_HOLD) * 2, JAM_MOST) or JAM_HOLD
	o.SGJamHold, o.SGJammedIn, hull.SGJammed = n, hull, true
	if not SpaceGrid.NoLoose then loose(o, hull) end   -- (tests switch it off)
	-- (all of it: one limb held and the rest of a body whipped about)
	for i = 0, o:GetPhysicsObjectCount() - 1 do
		local p = o:GetPhysicsObjectNum(i)
		if IsValid(p) and p:IsMotionEnabled() then
			local lp, la = WorldToLocal(p:GetPos(), p:GetAngles(), hull:GetPos(), hull:GetAngles())
			stuck[#stuck + 1] = { o = o, i = i, hull = hull, at = hull:GetPos(), ang = hull:GetAngles(), lp = lp, la = la, since = CurTime(), hold = n, moved = air }
			p:EnableMotion(false)
		end
	end
	o:CollisionRulesChanged()
end
SpaceGrid.HoldJammed = hold   -- (tests use it)
-- Its ship's keel passes it. The rule is never asked about a body that is held still, so the two bodies get a pair of their own, a
-- new one with every new body of the keel. (without it the ship pushed off its own jammed cars, reared up and was parked)
local function unpair(j)
	if isentity(j.pair) and IsValid(j.pair) then j.pair:Input("EnableCollisions", nil, nil, nil) j.pair:Remove() end
	j.pair, j.kp = nil, nil
end
local function pass(j, p)
	local k = j.hull.SGKeel
	local kp = IsValid(k) and k:GetPhysicsObject()
	if not IsValid(kp) or IsValid(j.kp) and j.kp == kp and IsValid(j.pair) then return end
	unpair(j)
	j.kp, j.pair = kp, SpaceGrid.BodyPair(k, j.o, p)
end
-- (the keel has a new body: before it moves - SyncKeel, sv_keel.lua)
function SpaceGrid.PassJammed(hull)
	for _, j in ipairs(stuck) do
		local p = j.hull == hull and IsValid(j.o) and j.o:GetPhysicsObjectNum(j.i)
		if IsValid(p) then pass(j, p) end
	end
end
-- the ship has moved: what is stuck in it goes along (KeelFollow, sv_keel.lua, right after the ship is put)
function SpaceGrid.CarryJammed(hull)
	local pos, ang, any = hull:GetPos(), hull:GetAngles(), false
	for _, j in ipairs(stuck) do
		if j.hull == hull then
			any = true
			local p = IsValid(j.o) and j.o:GetPhysicsObjectNum(j.i)
			if IsValid(p) and not p:IsMotionEnabled() and not j.o:IsPlayerHolding() and (j.at ~= pos or j.ang ~= ang) then
				-- (a jump of the ship: that is no way for it)
				if j.at:DistToSqr(pos) > 512 * 512 then j.hold = 0 end
				local np, na = LocalToWorld(j.lp, j.la, pos, ang)
				j.at, j.ang, j.moved = pos, ang, true
				if j.hold > 0 then
					if j.o:GetPhysicsObjectCount() == 1 then SpaceGrid.PlaceThing(j.o, p, np, na) else p:SetPos(np, true) p:SetAngles(na) end
				end
			end
		end
	end
	if not any then hull.SGJammed = nil end
end
hook.Add("Tick", "SpaceGrid.Touched", function()
	reel()
	for n = #stuck, 1, -1 do
		local j = stuck[n]
		local p = IsValid(j.o) and j.o:GetPhysicsObjectNum(j.i)
		if not IsValid(p) or p:IsMotionEnabled() then
			if IsValid(j.o) then j.o.SGJammedIn = nil tieAgain(j.o) end
			unpair(j)
			table.remove(stuck, n)
		elseif not IsValid(j.hull) or j.o:IsPlayerHolding() or j.moved and CurTime() - j.since > j.hold then
			unpair(j)
			table.remove(stuck, n)
			local kp = IsValid(j.hull) and SpaceGrid.Body(j.hull)
			j.o.SGJammedIn, j.o.SGJamFree = nil, CurTime()
			p:EnableMotion(true)
			j.o:CollisionRulesChanged()
			tieAgain(j.o)
			p:SetVelocity(IsValid(kp) and kp:IsMotionEnabled() and kp:GetVelocity() or vector_origin)
			p:Wake()
			if IsValid(j.hull) then touched[j.o] = CurTime() + 3 end
		else pass(j, p) end
	end
	local now = CurTime()
	for o, till in pairs(touched) do
		if not IsValid(o) or till < now then
			touched[o] = nil
			if next(touched) == nil then jams = {} end
		else
			local _, rad, n = shape(o)
			local turn, top = (n and n >= 16 and TIP_MANY or TIP) / math.max(rad or 0, 30), SpaceGrid.TopSpeed()
			for i = 0, o:GetPhysicsObjectCount() - 1 do
				local p = o:GetPhysicsObjectNum(i)
				local ship = IsValid(atShip[o]) and hullOf(atShip[o])
				if IsValid(p) and p:IsMotionEnabled() then
					local v, w = p:GetVelocity(), p:GetAngleVelocity()
					local s, r = v:Length(), w:Length()
					-- (jammed in a wall: the physics has it at any speed and spin, but it does not come off its spot. Put to sleep the
					-- wall woke it at once. It is held there until somebody takes it, or the ship is gone from there)
					local at, key = p:GetPos(), o:EntIndex() * 32 + i
					local own = s
					if IsValid(ship) then
						-- (as the ship sees it: that one may tumble. Its speed too: in a ship at 1000 a thing that lay still was fast
						-- and did not come off its spot, so it was held. What is carried has its own speed only, what is tied often
						-- the ship's as well: jammed is what is fast either way)
						local kp = SpaceGrid.Body(ship)
						if IsValid(kp) and kp:IsMotionEnabled() then own = SpaceGrid.JamWorld and s or math.min(s, (v - kp:GetVelocityAtPoint(at)):Length()) end
						at = ship:WorldToLocal(at)
					end
					local j = jams[key]
					if not j or j.o ~= o then j = { o = o, n = 0 } jams[key] = j end
					if own > 1000 and j.at and j.at:Distance(at) < own * engine.TickInterval() * 0.2 then j.n = j.n + 1
					elseif o:IsRagdoll() and r > 4000 or r > 5500 and j.at and j.at:Distance(at) < 8 and o:GetClass() == "prop_physics" then j.n = j.n + 0.25   -- (it only spins; not a wheel)
					elseif s > top * 1.5 then j.n, j.air = j.n + 1, true   -- (held back in each step, and as fast again in the next)
					else j.n = math.max(j.n - 0.5, 0) if j.n == 0 then j.air = nil end end
					j.at = at
					if j.n >= 4 then
						j.n = 0
						p:SetVelocityInstantaneous(vector_origin)
						p:SetAngleVelocityInstantaneous(vector_origin)
						s, r = 0, 0
						if IsValid(ship) and not o:IsPlayerHolding() then hold(o, ship, j.air) j.air = nil break end
					end
					if s > top then p:SetVelocity(v * (top / s)) end
					if r > turn then p:AddAngleVelocity(w * (turn / r) - w) end
				end
			end
		end
	end
end)

-- a keel is about to be let go: are its blocks too many for where it is? Then it is made with fewer (it is let go when that one
-- is ready, with the motion it should have) - true: not now. Without this it would be refused and sink into the big ship.
function SpaceGrid.CrowdFit(k, vel, avel)
	local hull = k.SGHull
	local _, _, n = shape(k)
	if not n or n < 2 or not IsValid(hull) or not free(hull) then return false end
	local cap, mine = n, n * mapNear(k, vel)
	for h in pairs(SpaceGrid.Keeled) do
		if IsValid(h) and h ~= hull and not apart(k, h) then
			local own = pairsOf(k, h, nil, 300)   -- (it falls, or flies nearer)
			if own > 0 then
				mine = mine + own
				local room = SOFT - pairsIn(h, k)
				if own > room then cap = math.min(cap, math.floor(n * math.max(room, 0) / own)) end
			end
		end
	end
	if mine > OWN then cap = math.min(cap, math.floor(n * OWN / mine)) end
	local onMap = n * mapNear(k, vel)
	local left = math.max(MAP - mapSum(k), MAP / 10)   -- (never nothing: the others give some up at the next look)
	if onMap > left then cap = math.min(cap, math.floor(n * left / onMap)) end
	cap = math.max(cap, 1)
	if cap >= n or hull.SGKeelCap and hull.SGKeelCap <= cap then return false end
	hull.SGKeelCap = cap
	hull.SGCapLook = CurTime() + 3
	local p = k:GetPhysicsObject()
	local state = { frozen = false, vel = vel, avel = avel, grav = not IsValid(p) or p:IsGravityEnabled() }
	timer.Simple(0, function()
		if IsValid(hull) and IsValid(hull.SGKeel) then SpaceGrid.SyncKeel(hull, state, hull.SGMassNow) end
	end)
	return true
end

-- a keel that was refused by a big ship: one block, and it touches it; that already, it is parked (one that is flown passes)
function SpaceGrid.CrowdRefused(k)
	if not IsValid(k) then return end
	k.SGRefused = nil
	local hull, p = k.SGHull, k:GetPhysicsObject()
	if not IsValid(hull) or not IsValid(p) or not p:IsMotionEnabled() or not free(hull) then return end
	if hull.SGKeelCap ~= 1 and (k.SGBlocks or 1) > 1 then
		hull.SGCapLook = CurTime() + 3
		k.SGPassed = nil
		setCap(hull, 1)
	elseif not flown(hull) then
		k.SGPassed = nil
		SpaceGrid.KeelWant(hull, false)
		if IsValid(hull.SGOwner) then SpaceGrid.Say(hull.SGOwner, "say.parked") end
	end
end

-- the pairs in a mover's own list: its blocks (or so many) with the pieces of all ships round it, and with the map's
local function pairsOwn(m, blocks)
	local _, _, n = shape(m)
	n = blocks or n
	if not n or n * (fleetPieces() + mapAll()) <= OWN * 0.7 then return 0, n end
	local all = n * mapNear(m)
	for h in pairs(SpaceGrid.Keeled) do if IsValid(h) and not apart(m, h) then all = all + pairsOf(m, h, blocks) end end
	return all, n
end

local function relieve(hull)
	local list, all = {}, 0
	for _, m in ipairs(movers) do
		if IsValid(m) and not apart(m, hull) then
			local n = pairsOf(m, hull)
			if n > 0 then list[#list + 1] = { m = m, n = n } all = all + n end
		end
	end
	if all <= SOFT then return end
	table.sort(list, function(a, b) return a.n > b.n end)
	for _, e in ipairs(list) do
		if all <= SOFT then return end
		local h, p = e.m.SGHull, e.m:GetPhysicsObject()
		if IsValid(h) and free(h) and not flown(h) and p:GetVelocity():LengthSqr() < 36 and p:GetAngleVelocity():LengthSqr() < 16 then
			SpaceGrid.KeelWant(h, false)
			all, e.n = all - e.n, 0
			local ply = h.SGOwner
			if IsValid(ply) and (told[ply] or 0) < CurTime() then
				told[ply] = CurTime() + 20
				SpaceGrid.Say(ply, "say.parked")
			end
		end
	end
	if all <= SOFT then return end
	for _, e in ipairs(list) do
		if e.n > 0 and IsValid(e.m.SGHull) then
			local _, _, n = shape(e.m)
			setCap(e.m.SGHull, math.max(1, math.floor(n * SOFT / all)))
		end
	end
end

-- is it in the hull's own space?
local function lies(m, h)
	local mid, rad = shape(m)
	if not mid or not h.SGMins then return false end
	local c = h:WorldToLocal(m:LocalToWorld(mid))
	return c.x > h.SGMins.x - rad and c.x < h.SGMaxs.x + rad and c.y > h.SGMins.y - rad and c.y < h.SGMaxs.y + rad and c.z > h.SGMins.z - rad and c.z < h.SGMaxs.z + rad
end

timer.Create("SpaceGrid.Crowd", 0.25, 0, function()
	if not next(SpaceGrid.Keeled) then return end
	collect()
	local big
	for h in pairs(SpaceGrid.Keeled) do
		if IsValid(h) and (h.SGPieces or 0) * sum > SOFT then
			big = big or {}
			big[#big + 1] = h
		end
	end
	for _, h in ipairs(big or {}) do
		relieve(h)
		-- (those that are in fly on, and lie nearer to more pieces than when they were let in: the last ones go out again)
		if pairsIn(h) > HARD then
			local list = {}
			for o, at in pairs(h.SGCrowdIn) do list[#list + 1] = { o = o, at = at } end
			table.sort(list, function(a, b) return a.at > b.at end)
			for _, e in ipairs(list) do
				h.SGCrowdIn[e.o] = nil
				e.o.SGPassed = e.o.SGPassed or setmetatable({}, { __mode = "k" })
				e.o.SGPassed[h] = true
				e.o:CollisionRulesChanged()
				if pairsIn(h) <= HARD * 0.7 then break end
			end
		end
	end
	-- the map's list: too much in all, and those with the most in it get fewer blocks
	local onMap = sum * mapAll() > MAP and mapSum() or 0
	if onMap > MAP then
		for _, m in ipairs(movers) do
			local _, _, n = shape(m)
			if n and n > 1 and IsValid(m.SGHull) and n * mapNear(m) > MAP * 0.7 / #movers then
				m.SGHull.SGCapLook = CurTime() + 3
				setCap(m.SGHull, math.max(1, math.floor(n * MAP * 0.8 / onMap)))
			end
		end
	end
	for _, m in ipairs(movers) do
		if IsValid(m) then
			-- (its own list: many ships round it)
			local own, blocks = pairsOwn(m)
			if own > OWN and m.SpaceGridKeel and IsValid(m.SGHull) then
				m.SGHull.SGCapLook = CurTime() + 3
				setCap(m.SGHull, math.max(1, math.floor(blocks * OWN * 0.9 / own)))
			end
			-- what passes a big ship touches it again when there is room (not while it lies in it)
			if m.SGPassed and next(m.SGPassed) then
				local now = false
				for h in pairs(m.SGPassed) do
					-- (not while it is in it: it would be thrown out)
					if not IsValid(h) or not lies(m, h) and not SpaceGrid.Crowded(m, h, true) then m.SGPassed[h] = nil now = true
					else h.SGCrowdIn[m] = nil end
				end
				if now then m:CollisionRulesChanged() end
			end
			-- its full keel again
			local hull = m.SGHull
			if IsValid(hull) and hull.SGKeelCap and (hull.SGCapLook or 0) < CurTime() then
				hull.SGCapLook = CurTime() + 2
				local full, room = #SpaceGrid.KeelBoxes(hull.SG) + 12, true
				if pairsOwn(m, full) > OWN * 0.8 then room = false end
				if onMap > 0 and onMap - blocks * mapNear(m) + full * mapNear(m) > MAP * 0.8 then room = false end
				for _, h in ipairs(big or {}) do
					if not apart(m, h) then
						local all = pairsOf(m, h, full)
						if all > 0 then for _, o in ipairs(movers) do if o ~= m and IsValid(o) and not apart(o, h) then all = all + pairsOf(o, h) end end end
						if all > SOFT * 0.7 then room = false break end
					end
				end
				if room then setCap(hull, nil) end
			end
		end
	end
end)
SpaceGrid.CrowdLimits = function(soft, hard) SOFT, HARD = soft or 18000, hard or 26000 end   -- (for the tests)
SpaceGrid.CrowdPairs = function(hull)   -- (for the tests: the pairs counted round a hull now)
	collect()
	local all = 0
	for _, m in ipairs(movers) do if not apart(m, hull) then all = all + pairsOf(m, hull) end end
	return all, #movers, sum
end
