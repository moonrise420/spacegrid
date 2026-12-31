-- SpaceGrid: light. Three things, all on this client:
--  * a ship's room lights: while they are on, the rooms nearest to the player are lit (the game's own moving
--    lights, a few at a time); spacegrid_roomlights 0 switches that off;
--  * switched off at the ship's main switch (entity spacegrid_switch; the hull's flag "SGLightsOff"), the light
--    strips of the whole ship are drawn dark and the rooms' light is out;
--  * the floodlights (entity spacegrid_lamp) nearest to the player throw real light ahead.
local cvRoom = CreateClientConVar("spacegrid_roomlights", "1", true, false, "SpaceGrid: the rooms of a ship near you are lit by its lamps (1) or not (0)")

-- (two rooms: the game lights a model with four lights at most, the map's own among them. With four or three of ours one of them
-- dropped out and came back where a map has two lights - walls a third darker from one frame to the next, sb_origins_v2; to
-- the eye four and two look the same)
local ROOMS, ROOM_RANGE = 2, 560      -- so many rooms are lit at once, the nearest within this range
local LAMPS, LAMP_RANGE = 3, 4000     -- so many floodlights throw real light, the nearest within this range

function SpaceGrid.LightsOn(hull) return not hull:GetNWBool("SGLightsOff", false) and not hull:GetNWBool("SGWreck", false) end   -- (a wreck: dark, sv_flight.lua)

-- the dark twin of the light strips' material
local OFF
function SpaceGrid.LightOffMaterial(name)
	if not OFF and name then
		local base = Material(name):GetString("$basetexture")
		OFF = CreateMaterial("spacegrid_light_off", "VertexLitGeneric", { ["$basetexture"] = base or "models/debug/debugwhite", ["$color2"] = "[0.06 0.08 0.12]" })
	end
	return OFF
end

local function isStrip(name) return name ~= nil and name:find("sg_light$") ~= nil end

-- draw a hull's light strips dark or as they are: its baked blocks and its single part models
local function strips(hull, off)
	local n = 0
	for _, c in pairs(hull.SGChunks or {}) do
		for _, e in ipairs(c.ents or {}) do
			local r = IsValid(e) and e.SGRender
			if r then
				r.MatOn = r.MatOn or r.Material
				local name = r.MatOn:GetName()
				if isStrip(name) then
					r.Material = off and SpaceGrid.LightOffMaterial(name) or r.MatOn
					n = n + 1
				end
			end
		end
	end
	local models = {}
	for _, m in pairs(hull.SGModels or {}) do models[#models + 1] = m end
	for _, m in pairs(hull.SGEndModels or {}) do models[#models + 1] = m end   -- (the end walls: cl_hull.lua)
	for _, m in ipairs(models) do
		if IsValid(m) then
			for i, name in ipairs(m:GetMaterials()) do
				if isStrip(name) then
					SpaceGrid.LightOffMaterial(name)
					m:SetSubMaterial(i - 1, off and "!spacegrid_light_off" or "")
					n = n + 1
				end
			end
		end
	end
	hull.SGStripsOff = off and n or 0
end

-- the lamps of a hull's rooms in hull space (under the ceiling of each part's room), kept until its parts change
local function roomLamps(hull)
	local rev = hull.SGRevHave
	if hull.SGLamps and hull.SGLampsRev == rev then return hull.SGLamps end
	local list = {}
	for _, p in pairs(hull.SG.parts) do
		local def = SpaceGrid.Parts[p.t]
		local room = def and def.rooms and def.rooms[1]
		if room then
			local a, b = room[1], room[2]
			list[#list + 1] = LocalToWorld(Vector((a.x + b.x) / 2, (a.y + b.y) / 2, b.z - 14), angle_zero, p.pos, p.ang)
		end
	end
	hull.SGLamps, hull.SGLampsRev = list, rev
	return list
end

-- The lit rooms: which ones is looked at ten times a second; their lamps are put on their places in the ship every frame,
-- and each keeps its own light from first to last (moved ten times a second only, a lamp fell 80 units behind in a
-- ship at 800 and jumped back, and two lamps took each other's light - the walls flickered in fast flight).
-- One that comes or goes fades over a quarter of a second. (In
-- PreRender, not in Think: there the ship still stands where the last frame drew it, the lamps were behind by speed x
-- frame time and the light wobbled with every longer or shorter frame.)
local KEEP = 90         -- a lit room stays lit until another one is nearer by this much
local FADE = 4          -- per second
-- (how strong the red emergency light is, each step twice the one before: at 0.45 the walls got no redder than one could tell)
SpaceGrid.EmergencyLight = 3
local lit = {}          -- key -> { hull, lp, red, slot, f (how bright, 0-1), on }
local function lightRooms(near)
	for _, l in pairs(lit) do l.on = false end
	for i = 1, math.min(SpaceGrid.RoomLampsMax or ROOMS, #near) do
		local q = near[i]
		local l = lit[q.key]
		if not l then
			local used = {}
			for _, o in pairs(lit) do used[o.slot] = true end
			for s = 1, ROOMS * 2 do
				if not used[s] then l = { slot = s, f = 0 } lit[q.key] = l break end
			end
		end
		if l then l.hull, l.lp, l.red, l.on = q.hull, q.lp, q.red, true end
	end
end
hook.Add("PreRender", "SpaceGrid.RoomLamps", function()
	if SpaceGrid.GateSlide then SpaceGrid.GateSlide() end
	if not next(lit) then return end
	local now, step = CurTime(), FrameTime() * FADE
	for key, l in pairs(lit) do
		l.f = math.Clamp(l.f + (l.on and step or -step), 0, 1)
		if not IsValid(l.hull) or (l.f <= 0 and not l.on) then
			lit[key] = nil
		else
			local dl = DynamicLight(28800 + l.slot)
			if dl then
				dl.pos = l.hull:LocalToWorld(l.lp)
				if l.red then
					dl.r, dl.g, dl.b = 255 * l.f, 30 * l.f, 18 * l.f
					dl.brightness = SpaceGrid.EmergencyLight
				else
					dl.r, dl.g, dl.b = 150 * l.f, 190 * l.f, 255 * l.f
					dl.brightness = 1
				end
				dl.Size = 330
				dl.Decay = 0
				dl.DieTime = now + 0.2
			end
		end
	end
end)

timer.Create("SpaceGrid.Lights", 0.1, 0, function()
	local ply = LocalPlayer()
	if not IsValid(ply) then return end
	local eye, now = ply:EyePos(), CurTime()
	local near = {}
	for _, hull in ipairs(ents.FindByClass("spacegrid_hull")) do
		if hull.SG and not hull:IsDormant() then
			-- (out of energy, sv_power.lua: the strips dark, the rooms in a dim red emergency light)
			local on = SpaceGrid.LightsOn(hull)
			local red = on and hull:GetNWBool("SGNoPower", false)
			local off = not on or red
			-- the strips: a ship that is dark (or just was) is gone over again and again - blocks are baked and
			-- single models come and go while it is built on
			if (off or hull.SGWasOff) and (hull.SGStripAt or 0) < now then
				hull.SGStripAt = now + 0.5
				strips(hull, off)
				hull.SGWasOff = off
			end
			if on and cvRoom:GetBool() and hull.SGMins then
				local r = (hull.SGMaxs - hull.SGMins):Length() / 2 + ROOM_RANGE
				if hull:LocalToWorld((hull.SGMins + hull.SGMaxs) / 2):DistToSqr(eye) < r * r then
					local id = hull:EntIndex()
					for _, lp in ipairs(roomLamps(hull)) do
						local d = hull:LocalToWorld(lp):Distance(eye)
						if d < ROOM_RANGE then
							local key = ("%d %d %d %d"):format(id, lp.x, lp.y, lp.z)
							near[#near + 1] = { d = lit[key] and lit[key].on and d - KEEP or d, key = key, hull = hull, lp = lp, red = red }
						end
					end
				end
			end
		end
	end
	table.sort(near, function(a, b) return a.d < b.d end)
	lightRooms(near)

	-- the floodlights: the nearest ones that are on get a real light, the others lose theirs
	local lamps = {}
	for _, e in ipairs(ents.FindByClass("spacegrid_lamp")) do
		local d = e:GetPos():DistToSqr(eye)
		-- (joining a server, a lamp may be there a moment before its own functions are: an error here ended this timer, and
		-- all ships stayed dark for that player)
		if e.GetOn and e:GetOn() and not e:IsDormant() and d < LAMP_RANGE * LAMP_RANGE then
			lamps[#lamps + 1] = { e = e, d = d }
		elseif IsValid(e.SGProj) then
			e.SGProj:Remove()
			e.SGProj = nil
		end
	end
	table.sort(lamps, function(a, b) return a.d < b.d end)
	for i, q in ipairs(lamps) do
		local e = q.e
		if i <= LAMPS then
			if not IsValid(e.SGProj) then
				local pt = ProjectedTexture()
				if pt then
					pt:SetTexture("effects/flashlight001")
					pt:SetFOV(80)
					pt:SetNearZ(8)
					pt:SetFarZ(1600)
					pt:SetBrightness(5)
					pt:SetColor(Color(215, 230, 255))
					pt:SetEnableShadows(false)
					e.SGProj = pt
				end
			end
		elseif IsValid(e.SGProj) then
			e.SGProj:Remove()
			e.SGProj = nil
		end
	end
end)

-- a lamp's real light rides with its ship
hook.Add("PreRender", "SpaceGrid.Lamps", function()
	if SpaceGrid.GateSlide then SpaceGrid.GateSlide() end
	for _, e in ipairs(ents.FindByClass("spacegrid_lamp")) do
		local pt = e.SGProj
		if IsValid(pt) then
			pt:SetPos(e:GetPos() + e:GetForward() * 6)
			pt:SetAngles(e:GetAngles())
			pt:Update()
		end
	end
end)
