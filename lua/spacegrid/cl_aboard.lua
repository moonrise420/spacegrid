-- SpaceGrid: who stands in a flying ship is drawn on their place in the ship. The server names the ship (NW "SGAboard",
-- sv_keel.lua) and the place in it; they are drawn there on the ship as the ship is drawn now. Steps of their own are drawn
-- smoothly over a tenth of a second.
local list, nextLook = {}, 0
local state = setmetatable({}, { __mode = "k" })

-- The game keeps a standing foot on its spot in the world: the ship flew on and the legs were drawn out behind it for single
-- frames, up to 30 units. SetIK alone does nothing for who has been drawn before - what the game made for the feet stays until
-- the model is set anew. That takes the animation away too (arms spread out), so it is put back.
local still = setmetatable({}, { __mode = "k" })
local function ownFeet(e, on)
	if (still[e] ~= true) == on then return end
	local mdl = e:GetModel()
	if not mdl then return end
	still[e] = not on or nil
	local seq, cycle, rate, skin, body = e:GetSequence(), e:GetCycle(), e:GetPlaybackRate(), e:GetSkin(), {}
	for i = 0, e:GetNumBodyGroups() - 1 do body[i] = e:GetBodygroup(i) end
	e:SetIK(on)
	e:SetModel("models/props_junk/popcan01a.mdl")
	e:SetModel(mdl)
	e:SetSkin(skin)
	for i, v in pairs(body) do e:SetBodygroup(i, v) end
	e:SetSequence(seq)
	e:SetCycle(cycle)
	e:SetPlaybackRate(rate)
end

-- A car that stands in a ship: the ship takes off, and the server's word that the car is aboard comes a moment later - until
-- then the car hung back and jumped to its place, up to 20 units (jeepview). It is kept on the ship from the first frame the
-- ship moves.
local cars, rest = {}, setmetatable({}, { __mode = "k" })
local function letGo(e)
	if rest[e] and rest[e].on and IsValid(e) then e:SetRenderOrigin(nil) e:SetRenderAngles(nil) end
	rest[e] = nil
end
local function lookCars()
	local new, hulls = {}, ents.FindByClass("spacegrid_hull")
	for _, e in ipairs(ents.FindByClass("prop_vehicle_*")) do
		local on = e:GetNWEntity("SGAboard")
		if IsValid(on) then new[e] = on   -- (in a fast climb its place in the world hangs back, out of the ship)
		elseif not IsValid(e:GetParent()) and not e:IsDormant() and e:GetClass() ~= "prop_vehicle_prisoner_pod" then
			for _, h in ipairs(hulls) do
				if not h:IsDormant() and h:WorldToLocal(e:GetPos()):WithinAABox(h:OBBMins(), h:OBBMaxs()) then new[e] = h break end
			end
		end
	end
	for e in pairs(cars) do if not new[e] then letGo(e) end end
	cars = new
end
local function keepCars(now)
	for e, hull in pairs(cars) do
		if not IsValid(e) or not IsValid(hull) or IsValid(e:GetNWEntity("SGAboard")) then
			rest[e] = nil   -- (from here on it is drawn by the server's word)
			if IsValid(e) and IsValid(hull) then list[e] = true end
		else
			local r, hp, ha = rest[e], hull:GetPos(), hull:GetAngles()
			local moved = r and r.hull == hull and (r.hp:DistToSqr(hp) > 0.0004 or math.abs(math.AngleDifference(r.ha.p, ha.p)) + math.abs(math.AngleDifference(r.ha.y, ha.y)) + math.abs(math.AngleDifference(r.ha.r, ha.r)) > 0.01)
			if moved and r.still and now - (r.since or now) < 0.5 then
				r.since, r.on = r.since or now, true
				local at, ang = LocalToWorld(r.lp, r.la, hp, ha)
				e:SetRenderOrigin(at)
				e:SetRenderAngles(ang)
				e:InvalidateBoneCache()
			else
				if r and r.on then letGo(e) r = nil end
				local lp, la = WorldToLocal(e:GetPos(), e:GetAngles(), hp, ha)
				rest[e] = { hull = hull, hp = hp, ha = ha, lp = lp, la = la, still = r and r.hull == hull and r.lp:DistToSqr(lp) < 0.01 }
			end
		end
	end
end

-- Its wheels: held on a flying ship the game draws them jumping up and down (sv_keel.lua, carHeld). They are drawn as the car
-- stood when it was last free, and go over softly to how it stands when it is let go.
local WHEELS, stance = {}, setmetatable({}, { __mode = "k" })
for i, w in ipairs({ "fl", "fr", "rl", "rr" }) do
	WHEELS[i] = "vehicle_wheel_" .. w .. "_height"
	WHEELS[i + 4] = "vehicle_wheel_" .. w .. "_spin"
end
local function poses(e)
	local t = {}
	for i, n in ipairs(WHEELS) do
		local id = e:LookupPoseParameter(n)
		if id and id >= 0 then
			local lo, hi = e:GetPoseParameterRange(id)
			t[i] = lo + (hi - lo) * e:GetPoseParameter(n)   -- (read as a part of its range here, set as its value)
		end
	end
	return t
end
local function keepWheels(e, hull, now)
	local st = stance[e]
	if not st then st = { hp = hull:GetPos(), ha = hull:GetAngles() } stance[e] = st end
	local hp, ha = hull:GetPos(), hull:GetAngles()
	local moved = st.hp:DistToSqr(hp) > 0.0004 or math.abs(math.AngleDifference(st.ha.p, ha.p)) + math.abs(math.AngleDifference(st.ha.y, ha.y)) + math.abs(math.AngleDifference(st.ha.r, ha.r)) > 0.01
	st.hp, st.ha = hp, ha
	local held = e:GetNWBool("SGCarHeld")
	if held then st.since = 0
	elseif not moved then st.since = nil
	else st.since = st.since or now end   -- (the ship takes off: the server's word comes a moment later)
	if held or moved and now - st.since < 0.5 then
		if not st.pose then
			st.pose = poses(e)
			local v = e:GetNWVector("SGCarWheels")
			if held then st.pose[1], st.pose[2], st.pose[3], st.pose[4] = v.x, v.y, v.z, e:GetNWFloat("SGCarWheel4") end
		end
		st.free = nil
		for i, v in pairs(st.pose) do e:SetPoseParameter(WHEELS[i], v) end
		e:InvalidateBoneCache()
		return
	end
	local is = poses(e)
	st.free = st.free or now
	local f = (now - st.free) / 0.3
	if st.pose and f < 1 and st.was then
		for i, v in pairs(is) do if i <= 4 and st.pose[i] then e:SetPoseParameter(WHEELS[i], Lerp(f, st.pose[i], v)) end end
		e:InvalidateBoneCache()
	else
		st.pose, st.was = is, true
	end
end

local function look()
	nextLook = RealTime() + 0.25
	lookCars()
	local new = {}
	for _, c in ipairs({ "npc_*", "prop_vehicle_*" }) do
		for _, e in ipairs(ents.FindByClass(c)) do
			if IsValid(e:GetNWEntity("SGAboard")) then new[e] = true end
		end
	end
	for e in pairs(list) do
		if not new[e] and IsValid(e) then
			e:SetRenderOrigin(nil)
			e:SetRenderAngles(nil)
			if e:IsNPC() then ownFeet(e, true) end
			state[e] = nil
		end
	end
	list = new
end

hook.Add("PreRender", "SpaceGrid.Aboard", function()
	if SpaceGrid.GateSlide then SpaceGrid.GateSlide() end   -- (a ship just out of a gate is drawn further back)
	local now = RealTime()
	if now > nextLook then look() end
	keepCars(now)
	for e, hull in pairs(cars) do if IsValid(e) and IsValid(hull) and not e:IsDormant() then keepWheels(e, hull, now) end end
	for e in pairs(list) do
		local hull = IsValid(e) and e:GetNWEntity("SGAboard")
		if hull and IsValid(hull) and not e:IsDormant() and not hull:IsDormant() then
			local lp, la = e:GetNWVector("SGAboardAt"), e:GetNWAngle("SGAboardAng")
			local st = state[e]
			if not st or st.hull ~= hull or st.to:DistToSqr(lp) > 200 * 200 then
				st = { hull = hull, from = lp, to = lp, t = now, la = la }
				state[e] = st
			elseif st.to ~= lp then
				st.from = LerpVector(math.Clamp((now - st.t) / 0.1, 0, 1), st.from, st.to)
				st.to, st.t = lp, now
			end
			st.la = LerpAngle(math.Clamp(RealFrameTime() * 12, 0, 1), st.la, la)
			local at, ang = LocalToWorld(LerpVector(math.Clamp((now - st.t) / 0.1, 0, 1), st.from, st.to), st.la, hull:GetPos(), hull:GetAngles())
			e:SetRenderOrigin(at)
			e:SetRenderAngles(e:IsNPC() and Angle(0, ang.y, 0) or ang)
			if e:IsNPC() then ownFeet(e, false) end
			-- (asked for earlier in the frame - a voice, a look - the body is already made at the place of before: a flicker)
			e:InvalidateBoneCache()
		end
	end
end)
-- (the body of a player who died aboard a flying ship is one of the server's ragdolls, sv_keel.lua: it wears that player's colour)
local plain = Vector(62 / 255, 88 / 255, 106 / 255)
hook.Add("OnEntityCreated", "SpaceGrid.BodyColour", function(e)
	if IsValid(e) and e:GetClass() == "prop_ragdoll" and not e.GetPlayerColor then
		e.GetPlayerColor = function(s) return s:GetNWVector("SGPlayerColor", plain) end
	end
end)
