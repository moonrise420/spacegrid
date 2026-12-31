-- SpaceGrid: a ship going through a Stargate. The event horizon takes a ship when the whole of it has passed its
-- plane (Ascension Gates / CAP); until then the part already through would stick out of the back of the gate.
-- The gate hides it by a clip plane on the entity it buffers - but a hull draws its parts as models of their own
-- (and baked blocks, end walls, doors, devices are entities of their own), so the same plane is put on each of them
-- here while the ship reaches through a horizon. (while the gate said the hull is in its buffer - but since a hidden keel
-- moves the ship it is the keel that the gate buffers, and the hull stuck out again: a player watching a Supergate.
-- Where the ship is tells it without the gate. What is in and on the ship is hidden the same.)
local KINDS = { "spacegrid_door", "spacegrid_field", "spacegrid_nav", "spacegrid_lamp", "spacegrid_lift", "spacegrid_clamp", "spacegrid_ramp" }

local function drawn(hull)
	local out = {}
	for _, m in pairs(hull.SGModels or {}) do out[#out + 1] = m end
	for _, m in pairs(hull.SGEndModels or {}) do out[#out + 1] = m end
	for _, c in pairs(hull.SGChunks or {}) do
		for _, e in ipairs(c.ents or {}) do out[#out + 1] = e end
	end
	for _, cls in ipairs(KINDS) do
		for _, e in ipairs(ents.FindByClass(cls)) do
			if e:GetParent() == hull then out[#out + 1] = e end
		end
	end
	return out
end

-- What is drawn without an entity of its own (a name plate's writing, a light's lens) has no clip plane: is this spot of the
-- ship past the horizon it flies through?
function SpaceGrid.PastGate(hull, pos)
	local eh = IsValid(hull) and hull.SGGoesThrough
	return IsValid(eh) and (pos - eh:GetPos()):Dot(eh:GetForward()) < 0
end

-- The same for what draws itself (door leaves, fields, screens, hatch lids; a clip plane on the entity does not reach those): cut off
-- at the horizon its ship flies through. SpaceGrid.GateCut(hull) -> cut or not; when cut, SpaceGrid.GateCutEnd() after the drawing.
local cutWas = {}
function SpaceGrid.GateCut(hull)
	local eh = IsValid(hull) and hull.SGGoesThrough
	if not IsValid(eh) then return false end
	local n = eh:GetForward()
	cutWas[#cutWas + 1] = render.EnableClipping(true)
	render.PushCustomClipPlane(n, n:Dot(eh:GetPos()))
	return true
end
function SpaceGrid.GateCutEnd()
	render.PopCustomClipPlane()
	render.EnableClipping(table.remove(cutWas) or false)
end
function SpaceGrid.CutAtGate(draw)
	return function(self, flags)
		local cut = SpaceGrid.GateCut(self:GetParent())
		draw(self, flags)
		if cut then SpaceGrid.GateCutEnd() end
	end
end

-- does the ship reach through this horizon?
local function through(hull, eh)
	local mn, mx = hull:OBBMins(), hull:OBBMaxs()
	local n, at = eh:GetForward(), eh:GetPos()
	local c = hull:LocalToWorld((mn + mx) / 2)
	local h = (mx - mn) / 2
	local reach = math.abs(hull:GetForward():Dot(n)) * h.x + math.abs(hull:GetRight():Dot(n)) * h.y + math.abs(hull:GetUp():Dot(n)) * h.z
	local rel = c - at
	local d = rel:Dot(n)
	if math.abs(d) > reach then return false, d end
	return (rel - n * d):LengthSqr() < (eh:BoundingRadius() * 1.1) ^ 2, d
end
-- In the wormhole the gate sets the ship unseen (colour alpha 0) - but its parts are models of their own, which know nothing
-- of it. They are taken out of the picture while it lasts.
local aboard
local function unseen(hull, on, all)
	if on then
		hull.SGUnseen = hull.SGUnseen or {}
		local function no(m)
			if not IsValid(m) then return end
			if hull.SGUnseen[m] == nil then hull.SGUnseen[m] = m:GetNoDraw() end
			if not m:GetNoDraw() then m:SetNoDraw(true) end
		end
		-- (its doors, fields, lamps and lifts draw themselves as well: the film showed the doors alone in the air)
		for _, m in ipairs(drawn(hull)) do no(m) end
		-- (all: what stands and is welded on it too - the gate has shown that again already)
		if all then for _, m in ipairs(aboard(hull, {})) do if hull.SGUnseen[m] ~= nil or not m:GetNoDraw() then no(m) end end end
		for _, cls in ipairs({ "spacegrid_*" }) do
			for _, e in ipairs(ents.FindByClass(cls)) do if e:GetParent() == hull then no(e) end end
		end
	elseif hull.SGUnseen then
		for m, was in pairs(hull.SGUnseen) do if IsValid(m) then m:SetNoDraw(was == true or (m:EntIndex() <= 0 and hull:IsDormant())) end end
		hull.SGUnseen = nil
	end
end
-- is it flying through it? Not a gate on board, not a gate the ship or station stands round or beside (a gate
-- opened in a Gate hall and half of the hall was gone): it was before the horizon, came to it from the front and reaches
-- through it now. What reached through it when it was first seen does not count, until it is out of it.
local function flyingThrough(hull, eh)
	local st = hull.SGHorizons
	if not st then st = {} hull.SGHorizons = st end
	local gate = eh:GetParent()
	local thr, d = through(hull, eh)
	local was = st[eh]
	--
	--
	if not thr and was == "in" and d < 0 and hull.SGHorizonAt and hull:GetPos():DistToSqr(hull.SGHorizonAt) < 500 * 500 then
		hull.SGPast = hull.SGPast or {}
		hull.SGPast[eh] = hull.SGPast[eh] or CurTime()
		if CurTime() - hull.SGPast[eh] < 4 then return true end
	else
		if hull.SGPast then hull.SGPast[eh] = nil end
	end
	local at = hull:GetPos()
	if IsValid(gate) and gate:GetNWEntity("SGRider") == hull then thr = false end
	local now
	if not thr then
		now = "out"
	elseif was == "in" or was == "skip" then
		now = was
	else
		-- (came out of it: seen somewhere else a moment ago - the ride takes 3.2 seconds. A far gate this player never had on
		-- his side before counts too; a ship or station first seen round a gate does not.)
		-- (the server says so as well: a player who waits at the far gate sees the ship there for the first time)
		local jumped = CurTime() - hull:GetNWFloat("SGGateCame", -100) < 4 or hull.SGHorizonAt and CurTime() - (hull.SGHorizonT or 0) < 6 and at:DistToSqr(hull.SGHorizonAt) > 500 * 500
		now = (jumped or (was == "out" and d > 0)) and "in" or "skip"
	end
	st[eh] = now
	return now == "in"
end
-- what is in and on the ship, not parented to it: welded weapons, cargo, people
function aboard(hull, out)
	local mn, mx = hull:OBBMins() - Vector(40, 40, 40), hull:OBBMaxs() + Vector(40, 40, 160)
	for _, e in ipairs(ents.FindInSphere(hull:LocalToWorld((mn + mx) / 2), (mx - mn):Length() / 2 + 200)) do
		local cls = e:GetClass()
		if not (e.SpaceGridHull or e.SpaceGridKeel or e.IsStargate or cls == "event_horizon" or cls == "kawoosh_hurt" or cls:sub(1, 8) == "stargate" or e:IsWorld())
			and e:GetModel() and (e:GetNWEntity("SGRider") == hull or hull:WorldToLocal(e:WorldSpaceCenter()):WithinAABox(mn, mx)) then out[#out + 1] = e end
	end
	return out
end
local function unclip(hull)
	for e in pairs(hull.SGGateClip or {}) do if IsValid(e) then e:SetRenderClipPlaneEnabled(false) end end
	hull.SGGateClip = nil
end

-- Out of the far gate: the server sets a ship down clear of the horizon, all of it at once (it must not stand in the ring). Who looks
-- on saw it there from one picture to the next. So for about a second it is drawn further back and slides out of the horizon to where
-- it is, cut off at the surface. Only a picture: its real place is given back as soon as the frame is drawn. Docked ships, crew
-- and cargo slide with it. Not for who is in it: they come out of the tunnel.
local slides, moved, slideFrame = {}, {}, -1
local aboardOf
local function giveBack()
	for e, p in pairs(moved) do
		if IsValid(e) and e:GetPos():DistToSqr(p[2]) < 1 then e:SetPos(p[1]) end
	end
	moved = {}
end
local function mids(hull) return hull:LocalToWorld((hull:OBBMins() + hull:OBBMaxs()) / 2) end
local function reachOf(hull, n)
	local h = (hull:OBBMaxs() - hull:OBBMins()) / 2
	return math.abs(hull:GetForward():Dot(n)) * h.x + math.abs(hull:GetRight():Dot(n)) * h.y + math.abs(hull:GetUp():Dot(n)) * h.z
end
local function startSlide(hull, ehs)
	local mid, best, bestD = mids(hull), nil, nil
	for _, eh in ipairs(ehs) do
		local n = eh:GetForward()
		local rel = mid - eh:GetPos()
		local d = rel:Dot(n)
		if d > 0 and d < reachOf(hull, n) + 400 and (rel - n * d):LengthSqr() < (eh:BoundingRadius() * 1.1) ^ 2 and (not bestD or d < bestD) then best, bestD = eh, d end
	end
	if not best then return end
	local far = bestD + reachOf(hull, best:GetForward())
	return { eh = best, hull = hull, far = far, t = 0, len = math.Clamp(far / 1300, 0.45, 1.4) }
end
-- every hook that asks for a ship's place before the frame is drawn calls this first (the order of the hooks is not fixed)
function SpaceGrid.GateSlide()
	if slideFrame == FrameNumber() then return end
	slideFrame = FrameNumber()
	if next(moved) then giveBack() end
	local now, ply, fresh = CurTime(), LocalPlayer(), nil
	for _, hull in ipairs(ents.FindByClass("spacegrid_hull")) do
		local came = hull.GetSGCame and hull:GetSGCame() or 0
		hull.SGCameWait = nil
		if came > 0 and hull.SGCameSeen ~= came and not hull:IsDormant() and hull:GetColor().a > 0 then
			if now - came > 1.5 or came > now + 1 then hull.SGCameSeen = came
			elseif next(hull.SGModels or {}) or next(hull.SGChunks or {}) then
				fresh = fresh or {}
				fresh[#fresh + 1] = hull
			end
		end
	end
	if fresh and IsValid(ply) then
		table.sort(fresh, function(a, b) return a:OBBMins():DistToSqr(a:OBBMaxs()) > b:OBBMins():DistToSqr(b:OBBMaxs()) end)
		local ehs = ents.FindByClass("event_horizon")
		local new = {}
		for _, hull in ipairs(fresh) do
			local s
			-- (a ship docked in one that came out in the same moment slides with it)
			for h, st in pairs(new) do if h:WorldToLocal(mids(hull)):WithinAABox(h:OBBMins(), h:OBBMaxs()) then s = st break end end
			s = s or startSlide(hull, ehs)
			-- (for the first pictures the game still moves it over from its old place, and it stands behind the horizon: no slide found
			-- there, and the whole ship was seen behind the gate. Unseen until it has arrived; rcfargate)
			local wait = not s and now - hull:GetSGCame() < 0.35 and not aboardOf(ply, hull)
			-- (the game brings it over on the straight line between the gates: on the last bit of it it stood beside its place, and the tip
			-- of it came out beside the ring. A frame without a leap: it is there. 0.15 s is all that can take)
			local at, last = hull:GetPos(), hull.SGCameLast
			hull.SGCameLast = at
			if now - hull:GetSGCame() < 0.15 and not (last and at:Distance(last) < 40 + 2000 * FrameTime()) and not aboardOf(ply, hull) then wait, s = true, nil end
			for _, h in ipairs(fresh) do if h == hull then break end if h.SGCameWait and h:WorldToLocal(mids(hull)):WithinAABox(h:OBBMins(), h:OBBMaxs()) then wait, s = true, nil end end
			hull.SGCameWait = wait or nil
			if not wait then hull.SGCameSeen, hull.SGCameLast = hull:GetSGCame(), nil end
			new[hull] = s
		end
		for hull, st in pairs(new) do if aboardOf(ply, hull) then st.no = true end end
		for hull, st in pairs(new) do
			if not st.no then
				slides[hull] = st
				-- (what it went into is behind it: the first gate, which it lies behind, hid it again as the slide ended)
				hull.SGPast = nil
				for x in pairs(hull.SGHorizons or {}) do hull.SGHorizons[x] = "out" end
				hull.SGHorizons = hull.SGHorizons or {}
				hull.SGHorizons[st.eh] = "in"
			end
		end
	end
	-- (a slow frame - the game often stalls as a big ship arrives - counts as a short one: the start of the slide would be lost)
	local step, counted = math.min(FrameTime(), 0.04), {}
	for hull, st in pairs(slides) do
		if not counted[st] then counted[st] = true st.t = st.began and st.t + step or 0 st.began = true end
		local u = st.t / st.len
		if not IsValid(hull) or not IsValid(st.eh) or hull:IsDormant() or u >= 1 then
			slides[hull] = nil
			if IsValid(hull) then hull.SGSlide = nil end
		else
			hull.SGSlide = st
		end
	end
	if not next(slides) then return end
	for hull, st in pairs(slides) do st.list = st.list or {} st.list[hull] = aboard(hull, {}) end
	for hull, st in pairs(slides) do
		-- (it may still be on the last bit of that way)
		if st.hull == hull and st.t < 0.2 then st.far = math.max(st.far, (mids(hull) - st.eh:GetPos()):Dot(st.eh:GetForward()) + reachOf(hull, st.eh:GetForward())) end
	end
	for hull, st in pairs(slides) do
		local by = st.eh:GetForward() * (-st.far * (1 - math.Clamp(st.t / st.len, 0, 1)) ^ 2)
		local function back(e)
			if moved[e] or IsValid(e:GetParent()) then return end
			local p = e:GetPos()
			moved[e] = { p, p + by }
			e:SetPos(p + by)
		end
		back(hull)
		-- (who is shown by the ship's own place, cl_aboard.lua, needs nothing)
		for _, e in ipairs(st.list[hull]) do if e ~= ply and not IsValid(e:GetNWEntity("SGAboard")) then back(e) end end
	end
end
hook.Add("PostRender", "SpaceGrid.GateSlide", function() if next(moved) then giveBack() end end)

-- (before each frame is drawn: after the gate's own messages, which put a plane of their own on what touches it)
hook.Add("PreRender", "SpaceGrid.GateClip", function()
	SpaceGrid.GateSlide()
	local ehs = ents.FindByClass("event_horizon")
	for _, hull in ipairs(ents.FindByClass("spacegrid_hull")) do
		local eh
		local slide = hull.SGSlide
		local away, held = hull:GetColor().a == 0, false
		-- (shown again by the gate a moment before the ship has its place there: unseen until it has it)
		if away then
			hull.SGAwayAt, hull.SGAwayCame = CurTime(), hull:GetSGCame()
		elseif hull.SGAwayAt and not slide then
			if CurTime() - hull.SGAwayAt < 0.1 and hull.SGAwayCame == hull:GetSGCame() and not aboardOf(LocalPlayer(), hull) then away, held = true, true else hull.SGAwayAt = nil end
		end
		if hull.SGCameWait then away, held = true, true end
		if away or hull.SGUnseen then unseen(hull, away, held) end
		if slide then
			eh = slide.eh
			hull.SGHorizonAt, hull.SGHorizonT = moved[hull] and moved[hull][1] or hull:GetPos(), CurTime()
		elseif not away and not hull:IsDormant() then
			for _, x in ipairs(ehs) do if IsValid(x) and flyingThrough(hull, x) then eh = eh or x end end
			hull.SGHorizonAt, hull.SGHorizonT = hull:GetPos(), CurTime()
			for x in pairs(hull.SGHorizons or {}) do if not IsValid(x) then hull.SGHorizons[x] = nil end end
		end
		hull.SGGoesThrough = eh
		if eh then
			-- (seen: the front of the gate - a ship that flies in comes from there, one that comes out goes there)
			local norm = eh:GetForward()
			local d = norm:Dot(eh:GetPos())
			local now = {}
			local list = drawn(hull)
			if slide then table.Add(list, slide.list and slide.list[hull] or {}) else aboard(hull, list) end
			for _, e in ipairs(list) do
				if IsValid(e) then
					e:SetRenderClipPlaneEnabled(true)
					e:SetRenderClipPlane(norm, d)
					now[e] = true
				end
			end
			for e in pairs(hull.SGGateClip or {}) do if IsValid(e) and not now[e] then e:SetRenderClipPlaneEnabled(false) end end
			hull.SGGateClip = now
		elseif hull.SGGateClip then
			unclip(hull)
		end
	end
end)
hook.Add("EntityRemoved", "SpaceGrid.GateClip", function(e)
	if e.SGGateClip then unclip(e) end
end)

-- Aboard: the gate takes a ship when the whole of it is past the plane, and what is past it is hidden - who stood in
-- front hung in the open air behind the gate until then. Who is aboard is in the wormhole from the moment the own
-- eyes are past the plane: the tunnel is seen until the gate's own ride shows it.
local tunnel, tunnelFrom, lastEH, lastAt = nil, nil, nil, 0
function aboardOf(ply, hull)
	local v = ply:GetVehicle()
	if IsValid(v) then return v:GetParent() == hull end
	return ply:GetGroundEntity() == hull or hull:WorldToLocal(ply:EyePos()):WithinAABox(hull:OBBMins(), hull:OBBMaxs())
end
hook.Add("HUDDrawScoreBoard", "SpaceGrid.GateTunnel", function()
	local ply, on = LocalPlayer(), false
	if IsValid(ply) and ply:Alive() then
		for _, hull in ipairs(ents.FindByClass("spacegrid_hull")) do
			local eh = hull.SGGoesThrough
			if IsValid(eh) and (EyePos() - eh:GetPos()):Dot(eh:GetForward()) < 6 and aboardOf(ply, hull) then on = true lastEH, lastAt = eh, CurTime() break end
		end
	end
	local hooks = hook.GetTable().HUDDrawScoreBoard
	local ride = hooks and hooks["AGP.WormholeRide"] ~= nil
	-- (the ride's end comes a frame or more before the player's new place: until he is at the far gate the tunnel stays)
	if ride then
		if lastEH then lastAt = CurTime() end
	elseif not on and IsValid(lastEH) and CurTime() - lastAt < 0.7 and (EyePos() - lastEH:GetPos()):Dot(lastEH:GetForward()) < 6 and EyePos():DistToSqr(lastEH:GetPos()) < 3000 * 3000 then
		on = true
	elseif not on and CurTime() - lastAt > 1 then
		lastEH = nil
	end
	SpaceGrid.TunnelOn = on   -- (tests read it)
	if not on or ride then tunnelFrom = nil return end
	tunnelFrom = tunnelFrom or CurTime()
	tunnel = tunnel or Material("!AGPWormholeTravel")
	local tex = tunnel and not tunnel:IsError() and tunnel:GetTexture("$basetexture")
	if tex and not tex:IsError() then
		tunnel:SetInt("$frame", math.floor((CurTime() - tunnelFrom) * 30) % math.max(tex:GetNumAnimationFrames(), 1))
		surface.SetDrawColor(255, 255, 255, 255)
		surface.SetMaterial(tunnel)
		surface.DrawTexturedRect(0, 0, ScrW(), ScrH())
	else
		surface.SetDrawColor(10, 20, 60, 255)
		surface.DrawRect(0, 0, ScrW(), ScrH())
	end
end)
