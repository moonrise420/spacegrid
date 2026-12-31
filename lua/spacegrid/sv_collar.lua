-- SpaceGrid: docking collars dock (server). Two ships of the same collar size (parts s_dock, m_dock) that stand collar
-- to collar, within REACH and roughly facing each other: StarCore's dock key in the smaller ship docks it. It is drawn in
-- and turned until the two openings meet exactly, then the end walls in both openings go away and one walks across; the
-- air holds while both ships' rooms hold it. Undocked, both ends shut again and the ship backs off a little.
-- StarCore carries the docked ship (starcore sv_dock.lua); without StarCore the build tool still joins two collars.
local REACH, FACE, LEVEL = 160, 0.85, 0.85   -- units between the openings; how well they face each other / stand upright
local SPEED, TURN = 50, 12                   -- drawn in: units and degrees a second
local COLLAR = { s_dock = true, m_dock = true }
SpaceGrid.CollarParts = COLLAR

local function hullOf(core)
	for _, h in ipairs(ents.FindByClass("spacegrid_hull")) do
		if h.SG and SpaceGrid.CoreOf(h) == core then return h end
	end
end

-- the free openings of a hull's collars (hull space), kept until the ship is built on
local function collars(hull)
	local st = hull.SG
	local c = hull.SGCollarList
	if c and c.rev == st.rev and c.count == st.count then return c.list end
	c = { rev = st.rev, count = st.count, list = {} }
	for pid, p in pairs(st.parts) do
		if COLLAR[p.t] then
			for i, f in ipairs(p.ports) do
				if not p.links[i] and not SpaceGrid.IsMount(f.type) then
					c.list[#c.list + 1] = { pid = pid, i = i, pos = f.pos, dir = f.dir, up = f.up, type = f.type, key = SpaceGrid.PortKey(f.pos) }
				end
			end
		end
	end
	hull.SGCollarList = c
	return c.list
end

local function world(hull, v) return hull:LocalToWorld(v) - hull:GetPos() end

-- the two collars that could meet: of this ship's core, with a ship that can carry it. Returns the carrier's core and
-- { hull, a, other, b }
local function match(core)
	local hull = hullOf(core)
	local mine = hull and collars(hull)
	if not mine or #mine == 0 then return end
	local best, bd, bc
	for _, other in ipairs(ents.FindByClass("spacegrid_hull")) do
		if other ~= hull and other.SG and other:GetPos():DistToSqr(hull:GetPos()) < 12000 * 12000 then
			local list = collars(other)
			local oc = #list > 0 and SpaceGrid.CoreOf(other)
			if IsValid(oc) and oc ~= core and not oc.DockedTo and not oc.Sleeping and not oc.TooBig and not oc.Destroyed
				and other.SG.count >= hull.SG.count then
				for _, a in ipairs(mine) do
					local ap, ad, au = hull:LocalToWorld(a.pos), world(hull, a.dir), world(hull, a.up)
					for _, b in ipairs(list) do
						if a.type == b.type and not (other.SGCollars and other.SGCollars[b.key]) then
							local d = ap:Distance(other:LocalToWorld(b.pos))
							if d < REACH and (not bd or d < bd) and ad:Dot(world(other, b.dir)) < -FACE and au:Dot(world(other, b.up)) > LEVEL then
								best, bd, bc = { hull = hull, a = a, other = other, b = b }, d, oc
							end
						end
					end
				end
			end
		end
	end
	return bc, best
end
SpaceGrid.CollarMatch = match

-- where this ship's hull has to be so that its collar a sits on b (world)
local function meet(m)
	local ip, ia = WorldToLocal(vector_origin, angle_zero, m.a.pos, m.a.dir:AngleEx(m.a.up))
	local dir, up = world(m.other, m.b.dir), world(m.other, m.b.up)
	return LocalToWorld(ip, ia, m.other:LocalToWorld(m.b.pos), (-dir):AngleEx(up))
end

-- A ship docked at one that is frozen in place (a station held by the physics gun): StarCore moves a docked ship only
-- with a big ship that can move, a loose one would fall. Held at its place here, every tick (the docking arm asks too).
function SpaceGrid.HoldDocked(core)
	local root = core.DockRoot
	if not core.DockRel or not IsValid(root) then return end
	local rp = root:GetPhysicsObject()
	if IsValid(rp) and rp:IsMotionEnabled() then return end
	local pos, ang = root:GetPos(), root:GetAngles()
	for e, r in pairs(core.DockRel) do
		local p = IsValid(e) and e:GetPhysicsObject()
		if IsValid(p) and p:IsMotionEnabled() then
			local tp, ta = LocalToWorld(r.pos, r.ang, pos, ang)
			if e:GetPos():DistToSqr(tp) > 1 then e:SetPos(tp) end
			local a = e:GetAngles()
			if a:Forward():Dot(ta:Forward()) < 0.99999 or a:Up():Dot(ta:Up()) < 0.99999 then e:SetAngles(ta) end
			p:EnableGravity(false)
			p:SetVelocity((tp - e:GetPos()) * 4)
			p:SetAngleVelocity(vector_origin)
		end
	end
end

local LINKS = {}   -- core -> { hull, a, other, b, from, to, t, len, met }
SpaceGrid.CollarLinks = LINKS

local function start(core, m)
	if not core.DockRel or not IsValid(core.DockRoot) then return end
	local root = core.DockRoot
	local pos, ang = meet(m)
	m.from, m.to = {}, {}
	for e, r in pairs(core.DockRel) do
		if IsValid(e) then
			local lp, la = WorldToLocal(e:GetPos(), e:GetAngles(), m.hull:GetPos(), m.hull:GetAngles())
			local wp, wa = LocalToWorld(lp, la, pos, ang)
			local tp, ta = WorldToLocal(wp, wa, root:GetPos(), root:GetAngles())
			m.from[e] = { pos = Vector(r.pos), ang = Angle(r.ang) }
			m.to[e] = { pos = tp, ang = ta }
		end
	end
	local gap = m.hull:LocalToWorld(m.a.pos):Distance(m.other:LocalToWorld(m.b.pos))
	local _, turn = WorldToLocal(vector_origin, ang, vector_origin, m.hull:GetAngles())
	local most = math.max(math.abs(turn.p), math.abs(turn.y), math.abs(turn.r))
	m.t, m.len = 0, math.max(0.8, gap / SPEED, most / TURN)
	LINKS[core] = m
end

local function ends(m, open)
	for _, s in ipairs({ { m.hull, m.a }, { m.other, m.b } }) do
		local h, c = s[1], s[2]
		if IsValid(h) and h.SG then
			h.SGCollars = h.SGCollars or {}
			if open then
				local shut = h.SG.ends and h.SG.ends[c.key]
				h.SGCollars[c.key] = { hull = h == m.hull and m.other or m.hull, at = (h == m.hull and m.b or m.a), was = not shut }
				if shut then SpaceGrid.SetEndOpen(h, c.key, true) end
			else
				local rec = h.SGCollars[c.key]
				h.SGCollars[c.key] = nil
				if rec and not rec.was then SpaceGrid.SetEndOpen(h, c.key, false) end
			end
			h.SGAirCache = nil
		end
	end
end

-- let go, a ship backs off a little (BACK_V units a second for BACK_T), then its helm stops it
local BACK, BACK_T, BACK_V = {}, 0.9, 45
local function backOff()
	for core, b in pairs(BACK) do
		local h = IsValid(core) and not core.DockedTo and core.Helm
		if not h or not h.on or not IsValid(b.other) or CurTime() > b.till then
			BACK[core] = nil
		else
			local body = SpaceGrid.Body(b.other)
			local v = IsValid(body) and body:IsMotionEnabled() and body:GetVelocity() or vector_origin
			h.vel = v + world(b.other, b.dir) * BACK_V
			h.targetZ, h.idle = nil, 0
		end
	end
end

local function drop(core)
	local m = LINKS[core]
	if not m then return end
	LINKS[core] = nil
	if m.met then
		ends(m, false)
		if IsValid(core) and IsValid(m.other) then BACK[core] = { other = m.other, dir = m.b.dir, till = CurTime() + BACK_T } end
	end
end

-- does the room behind an open, docked collar hold its air? (asked by SpaceGrid.SealedAt for an opening of this hull)
local asking = false
function SpaceGrid.CollarHolds(hull, key)
	local c = hull.SGCollars and hull.SGCollars[key]
	if not c or not IsValid(c.hull) or not c.hull.SG then return false end
	if asking then return true end   -- (the way back to the ship that asks)
	asking = true
	local keep = c.hull.SGAirCache   -- (this answer leaves the asking ship out: not one to keep)
	c.hull.SGAirCache = nil
	local ok, sealed = pcall(SpaceGrid.SealedAt, c.hull, c.at.pos - c.at.dir * 16)
	c.hull.SGAirCache = keep
	asking = false
	return ok and sealed == true
end

-- StarCore's docking asks for the bigger ship a ship is in: standing collar to collar counts as well, and first
local function wrap()
	if not (StarCore and StarCore.FindCarrier) or StarCore.SGCollarCarrier then return end
	local find = StarCore.FindCarrier
	StarCore.SGCollarCarrier = find
	function StarCore.FindCarrier(core) return (match(core)) or find(core) end
end
hook.Add("InitPostEntity", "SpaceGrid.Collar", wrap)

hook.Add("StarCore.Event", "SpaceGrid.Collar", function(core, what)
	if what == "docked" then
		local oc, m = match(core)
		if m and oc == core.DockedTo then start(core, m) end
	elseif what == "undocked" then
		drop(core)
	end
end)

local function gone(m)
	for _, s in ipairs({ { m.hull, m.a }, { m.other, m.b } }) do
		local p = IsValid(s[1]) and s[1].SG and s[1].SG.parts[s[2].pid]
		if not p or not COLLAR[p.t] or p.links[s[2].i] then return true end
	end
end

local last = 0
hook.Add("Think", "SpaceGrid.Collar", function()
	local now = CurTime()
	local dt = math.min(now - last, 0.1)
	last = now
	if next(BACK) then backOff() end
	for core, m in pairs(LINKS) do
		if not IsValid(core) or not core.DockedTo then drop(core)
		elseif gone(m) then StarCore.Undock(core) drop(core)
		elseif not m.met and IsValid(core.DockRoot) then
			m.t = math.min(m.t + dt / m.len, 1)
			local k = m.t * m.t * (3 - 2 * m.t)
			local rp, ra = core.DockRoot:GetPos(), core.DockRoot:GetAngles()
			for e, r in pairs(core.DockRel) do
				local a, b = m.from[e], m.to[e]
				if a and IsValid(e) then
					r.pos, r.ang = LerpVector(k, a.pos, b.pos), LerpAngle(k, a.ang, b.ang)
					local p, g = LocalToWorld(r.pos, r.ang, rp, ra)
					e:SetPos(p) e:SetAngles(g)
				end
			end
			if m.t >= 1 then
				m.met = true
				ends(m, true)
				local sn = SpaceGrid.Sounds and SpaceGrid.Sounds.clamp
				SpaceGrid.Play(m.other:LocalToWorld(m.b.pos), sn and sn.hold, 80)
			end
			SpaceGrid.HoldDocked(core)
		elseif m.met then
			SpaceGrid.HoldDocked(core)
		end
	end
end)

-- a pilot who comes into reach is told once
timer.Create("SpaceGrid.Collar", 0.5, 0, function()
	if not (StarCore and StarCore.Dock) then return end
	wrap()
	for _, core in ipairs(ents.FindByClass("starcore")) do
		local seat = core.PilotSeat
		local ply = IsValid(seat) and seat.GetDriver and seat:GetDriver()
		if IsValid(ply) and not core.DockedTo then
			local oc = match(core)
			if oc and core.SGCollarTold ~= oc then SpaceGrid.Say(ply, "say.collar_ready") end
			core.SGCollarTold = oc
		end
	end
end)
