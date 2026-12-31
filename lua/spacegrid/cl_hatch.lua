-- SpaceGrid: the inside of a maintenance hatch (o_hatch, sv_hatch.lua) - the pods' inside hatch: its frame on the wall,
-- the ceiling (with a ladder down when the deck is one or two floors below) or the deck, and its lid, which swings
-- open when someone goes through (SGHatchAt<part id> on the hull) and shuts again.
local OPEN, HOLD, SHUT, LID_DEG = 0.6, 1.3, 0.7, 165
local NEAR = 1500
local HATCH_M = { [0] = "models/spacegrid/pod_hatch.mdl", "models/spacegrid/pod_hatch_roof.mdl", "models/spacegrid/pod_hatch.mdl" }
local LADDER_M = { "models/spacegrid/pod_hatch_ladder_s.mdl", "models/spacegrid/pod_hatch_ladder_l.mdl" }
local LID_M = "models/spacegrid/pod_hatch_lid.mdl"
-- the lid outside (the part itself is its frame with the way through it): its hinge in part space, how far it opens
local OUT_M, OUT_HINGE, OUT_DEG = "models/spacegrid/o_hatch_lid.mdl", Vector(8, -35, 0), 125
local OUT_FAR = 7000
SpaceGrid.HatchLid = { model = OUT_M, hinge = OUT_HINGE }   -- (the build tool's preview)
local DEPTH = { [0] = 8.6, 8.0, 8.8 }
local LID_X = { [0] = 5.3, 7.4, 5.3 }
local LID_Y = -27.6

local pieces = {}
local function piece(path)
	local m = pieces[path]
	if IsValid(m) then return m end
	m = ClientsideModel(path, RENDERGROUP_OPAQUE)
	if not IsValid(m) then return nil end
	m:SetNoDraw(true)
	pieces[path] = m
	return m
end

local function drawAt(m, pos, ang)
	m:SetRenderOrigin(pos); m:SetRenderAngles(ang)
	m:InvalidateBoneCache(); m:SetupBones(); m:DrawModel()
end

-- the lid outside, in the paint of its part: one model per paint
local lids = {}
local function outLid(hull, id)
	local paint = SpaceGrid.PartPaint and SpaceGrid.PartPaint(hull, id)
	local key = SpaceGrid.PaintKey and SpaceGrid.PaintKey(paint) or ""
	local m = lids[key]
	if IsValid(m) then return m end
	if table.Count(lids) > 24 then   -- (trying out colours: the old ones go)
		for k, o in pairs(lids) do if IsValid(o) then o:Remove() end lids[k] = nil end
	end
	m = ClientsideModel(OUT_M, RENDERGROUP_OPAQUE)
	if not IsValid(m) then return nil end
	m:SetNoDraw(true)
	if SpaceGrid.PaintModel then SpaceGrid.PaintModel(m, paint) end
	lids[key] = m
	return m
end

-- how far open a hatch's lid is (0 shut .. 1 open)
local function openF(hull, id, now)
	local at = hull:GetNWFloat("SGHatchAt" .. id, -100)
	local t = now - at
	if t < 0 or t > OPEN + HOLD + SHUT then return 0 end
	if t < OPEN then return t / OPEN end
	if t < OPEN + HOLD then return 1 end
	return 1 - (t - OPEN - HOLD) / SHUT
end

-- a ship's hatches in hull space: place (0 wall, 1 ceiling, 2 deck), ladder, the inside hatch's place and angles
local function hatches(hull)
	if hull.SGHatchList and hull.SGHatchCount == hull.SG.count then return hull.SGHatchList end
	local list = {}
	for _, p in pairs(hull.SG.parts) do
		if p.t == "o_hatch" then
			local fwd = p.ang:Forward()
			local d = fwd.z
			local place = d > 0.7 and 1 or (d < -0.7 and 2 or 0)
			-- hatch space, as the pod dock's: its x into the room (the part's -x); on a wall turned round its x so that
			-- its z is the ship's up
			local up = Vector(0, 0, 1)
			if place == 0 then
				local u = WorldToLocal(Vector(0, 0, 1), angle_zero, vector_origin, p.ang)
				u.x = 0
				if u:LengthSqr() > 0.01 then
					u:Normalize()
					up = u
				end
			end
			local pos, ang = LocalToWorld(Vector(-(DEPTH[place] or 8.6), 0, 0), Vector(-1, 0, 0):AngleEx(up), p.pos, p.ang)
			list[#list + 1] = { id = p.id, place = place, pos = pos, ang = ang, ladder = -1, ppos = p.pos, pang = p.ang }
		end
	end
	hull.SGHatchList, hull.SGHatchCount = list, hull.SG.count
	return list
end

-- under a roof hatch: a ladder when the deck is one floor (111.4) or two (239.4) below
local function ladderOf(hull, h)
	if h.place ~= 1 then return 0 end
	local o = hull:LocalToWorld(h.pos + h.ang:Forward() * 1)
	local tr = util.TraceLine({ start = o, endpos = o - hull:GetUp() * 320, mask = MASK_SOLID, ignoreworld = true,
		filter = function(e) return e == hull end })
	local dist = tr.Hit and tr.HitPos:Distance(o) + 1 or -1
	if math.abs(dist - 111.4) < 14 then return 1 elseif math.abs(dist - 239.4) < 14 then return 2 end
	return 0
end

hook.Add("PostDrawOpaqueRenderables", "SpaceGrid.Hatch", function(depth, sky)
	if depth or sky then return end
	local eye, now = EyePos(), CurTime()
	for _, hull in ipairs(ents.FindByClass("spacegrid_hull")) do
		if hull.SG and not hull:IsDormant() and not hull.SGUnseen and hull:GetPos():DistToSqr(eye) < (OUT_FAR + 2000) ^ 2 then
			-- (cut off at the horizon of a gate it flies through, unseen in the wormhole: cl_gate.lua)
			local cut = SpaceGrid.GateCut(hull)
			for _, h in ipairs(hatches(hull)) do
				local hp, ha = LocalToWorld(h.pos, h.ang, hull:GetPos(), hull:GetAngles())
				if hp:DistToSqr(eye) < OUT_FAR * OUT_FAR then
					local m = outLid(hull, h.id)
					if m then
						local f = openF(hull, h.id, now)
						local op, oa = LocalToWorld(h.ppos, h.pang, hull:GetPos(), hull:GetAngles())
						drawAt(m, LocalToWorld(OUT_HINGE, Angle(0, -OUT_DEG * f * f * (3 - 2 * f), 0), op, oa))
					end
				end
				if hp:DistToSqr(eye) < NEAR * NEAR then
					local m = piece(HATCH_M[h.place] or HATCH_M[0])
					if m then drawAt(m, hp, ha) end
					local f = openF(hull, h.id, now)
					local e = f * f * (3 - 2 * f)
					local lp, la = LocalToWorld(Vector(LID_X[h.place] or 5.3, LID_Y, 0), Angle(0, -LID_DEG * e, 0), hp, ha)
					m = piece(LID_M)
					if m then drawAt(m, lp, la) end
					if h.ladder < 0 then h.ladder = ladderOf(hull, h) end
					if LADDER_M[h.ladder] then
						m = piece(LADDER_M[h.ladder])
						if m then drawAt(m, hp, ha) end
					end
					hull.SGHatchDrawn = FrameNumber()   -- (tests read it)
				end
			end
			if cut then SpaceGrid.GateCutEnd() end
		end
	end
end)
