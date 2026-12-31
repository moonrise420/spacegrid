-- SpaceGrid: the ship's status on its screens. The large screen of the briefing wall (r_screen) shows the ship's
-- energy (sv_power.lua: store, made, used; free power; empty), the engines' speed and who is aboard; the holo
-- projector (r_holo) shows the ship from above, its pieces and the people aboard (own crew cyan, others red).
-- Sensors (antenna mast and tower, dish, sensor dome) find other ships in their range: the screen counts them, the holo
-- marks them on the rim of its globe in their direction, nearer = larger and further in. Open hull breaches: counted
-- on the screen, blinking red on the holo map.
local NEAR = 1500
local function T(k, ...)
	local s = SpaceGrid.T and SpaceGrid.T(k) or k
	if select("#", ...) > 0 then s = s:format(...) end
	return s
end

local SCREEN_POS, SCREEN_W, SCREEN_H = Vector(0, -52.0, 4), 102, 59   -- (0.4 proud of the screen: no flicker)   -- the screen's middle in its room cell, its size
local WHITE = Material("vgui/white")
local SENSOR = { o_mast = 3000, o_mast2 = 5000, o_dish = 8000, o_radome = 12000 }   -- how far each part sees
SpaceGrid.SensorRange = SENSOR
local HOLO_POS, HOLO_R = Vector(0, 0, -2), 20                         -- the globe's middle and radius

surface.CreateFont("SpaceGrid.Status", { font = "Roboto", size = 64, weight = 700 })
surface.CreateFont("SpaceGrid.StatusS", { font = "Roboto", size = 46, weight = 500 })

-- a plane (part space point, its normal and up) as cam.Start3D2D's place and angle
local function plane(hull, part, lp, n, up)
	local wp = hull:LocalToWorld(LocalToWorld(lp, angle_zero, part.pos, part.ang))
	local a = hull:LocalToWorldAngles(part.ang)
	local function dir(v) local w = Vector(v) w:Rotate(a) return w end
	local wn, wu = dir(n), dir(up)
	local ang = wn:AngleEx(wu)
	ang:RotateAroundAxis(ang:Up(), 90)
	ang:RotateAroundAxis(ang:Forward(), 90)
	return wp, ang
end

local function aboard(hull)
	local own, other = 0, 0
	local mn, mx = hull.SGMins, hull.SGMaxs
	if not mn then return 0, 0, {} end
	local list = {}
	for _, p in ipairs(player.GetAll()) do
		local lp = hull:WorldToLocal(p:GetPos() + Vector(0, 0, 10))
		if lp:WithinAABox(mn, mx) then
			-- (crew: whoever owns the ship and their team; the others are boarders)
			local o = hull:GetNWEntity("SGOwnerEnt", NULL)
			local mine = p == o or (IsValid(o) and p:Team() == o:Team() and p:Team() ~= TEAM_UNASSIGNED and p:Team() ~= TEAM_SPECTATOR)
			if mine then own = own + 1 else other = other + 1 end
			list[#list + 1] = { lp = lp, mine = mine }
		end
	end
	return own, other, list
end

-- other ships in sensor range: SpaceGrid ships and StarCore ships (a StarCore core on a SpaceGrid ship is that ship)
local function contacts(hull)
	local range = hull.SGSensor or 0
	if range <= 0 then return {} end
	local now = CurTime()
	if hull.SGContactsAt and now - hull.SGContactsAt < 0.5 then return hull.SGContacts end
	local me, list, hulls = hull:GetPos(), {}, {}
	for _, o in ipairs(ents.FindByClass("spacegrid_hull")) do
		if o ~= hull and IsValid(o) then
			hulls[#hulls + 1] = o:GetPos()
			local d = o:GetPos():Distance(me)
			if d < range then list[#list + 1] = { pos = o:GetPos(), d = d } end
		end
	end
	for _, c in ipairs(ents.FindByClass("starcore")) do
		local cp, mine = c:GetPos(), false
		if hull.SGMins and hull:WorldToLocal(cp):WithinAABox(hull.SGMins, hull.SGMaxs) then mine = true end
		for _, hp in ipairs(hulls) do if hp:DistToSqr(cp) < 800 * 800 then mine = true end end
		local d = cp:Distance(me)
		if not mine and d < range then list[#list + 1] = { pos = cp, d = d } end
	end
	hull.SGContacts, hull.SGContactsAt = list, now
	return list
end

-- the open breaches of a ship (not patched, not sealed by a boarding tube, not an open hatch)
local function openHoles(hull)
	local l = {}
	for _, b in ipairs(hull.SGHoleList or {}) do
		if not b.hatch and not b.sealed then l[#l + 1] = b end
	end
	return l
end

local function drawScreen(hull, part)
	local pos, ang = plane(hull, part, SCREEN_POS, Vector(0, 1, 0), Vector(0, 0, 1))
	local s = 0.1
	local W, H = SCREEN_W / s, SCREEN_H / s
	cam.Start3D2D(pos, ang, s)
		-- (a plain rectangle as the first thing drawn did not show: a solid textured one does)
		surface.SetMaterial(WHITE)
		surface.SetDrawColor(4, 10, 18, 255)
		surface.DrawTexturedRect(-W / 2, -H / 2, W, H)
		local x, y = -W / 2 + 30, -H / 2 + 24
		local cyan, red, white = Color(90, 220, 255), Color(255, 70, 50), Color(220, 235, 245)
		draw.SimpleText(T("scr.title"), "SpaceGrid.Status", x, y, cyan)
		y = y + 96
		local has = hull:GetNWBool("SGPowerParts", false)
		local max = hull:GetNWFloat("SGPowerMax", 0)
		local have = hull:GetNWFloat("SGPower", 0)
		if hull:GetNWBool("SGNoPower", false) then
			draw.SimpleText(T("scr.empty"), "SpaceGrid.Status", x, y, red)
			y = y + 84
		elseif not has then
			draw.SimpleText(T("scr.free"), "SpaceGrid.Status", x, y, white)
			y = y + 84
		end
		if max > 0 then
			local f = math.Clamp(have / max, 0, 1)
			draw.SimpleText(T("scr.energy", math.floor(f * 100 + 0.5)), "SpaceGrid.StatusS", x, y, white)
			y = y + 60
			surface.SetDrawColor(30, 50, 70, 255)
			surface.DrawRect(x, y, W - 60, 40)
			local c = f < 0.1 and red or (f < 0.25 and Color(255, 190, 60) or cyan)
			surface.SetDrawColor(c.r, c.g, c.b, 255)
			surface.DrawRect(x + 3, y + 3, (W - 66) * f, 34)
			y = y + 64
			draw.SimpleText(T("scr.flow", math.floor(hull:GetNWFloat("SGPowerMake", 0)), math.floor(hull:GetNWFloat("SGPowerUse", 0))), "SpaceGrid.StatusS", x, y, white)
			y = y + 64
		end
		local own, other = aboard(hull)
		draw.SimpleText(T("scr.aboard", own + other), "SpaceGrid.StatusS", x, y, white)
		if other > 0 then
			draw.SimpleText(T("scr.boarders", other), "SpaceGrid.StatusS", x + 420, y, red)
		end
		y = y + 64
		local holes = #openHoles(hull)
		if holes > 0 then
			draw.SimpleText(T("scr.breaches", holes), "SpaceGrid.StatusS", x, y, red)
			y = y + 64
		end
		if (hull.SGSensor or 0) > 0 then
			local c = contacts(hull)
			draw.SimpleText(T("scr.contacts", #c), "SpaceGrid.StatusS", x, y, #c > 0 and Color(255, 190, 60) or white)
		else
			draw.SimpleText(T("scr.nosensor"), "SpaceGrid.StatusS", x, y, Color(130, 150, 165))
		end
	cam.End3D2D()
end

local function drawHolo(hull, part, now)
	local mn, mx = hull.SGMins, hull.SGMaxs
	if not (mn and hull.SG) then return end
	local span = math.max(mx.x - mn.x, mx.y - mn.y, 1)
	local k = (HOLO_R * 1.8) / span                  -- hull units to globe units
	local mid = (mn + mx) * 0.5
	local pos, ang = plane(hull, part, HOLO_POS, Vector(0, 0, 1), Vector(1, 0, 0))
	local s = 0.05
	local f = k / s
	cam.Start3D2D(pos, ang, s)
		draw.NoTexture()
		surface.SetDrawColor(90, 220, 255, 130)
		for _, p in pairs(hull.SG.parts) do
			local x, y = (p.pos.x - mid.x) * f, -(p.pos.y - mid.y) * f
			surface.DrawRect(x - 60 * f, y - 60 * f, 120 * f, 120 * f)
		end
		-- the other ships: marks on the globe's rim, in their direction seen from above
		local range = hull.SGSensor or 0
		if range > 0 then
			surface.SetDrawColor(255, 190, 60, 230)
			local rim = HOLO_R / s
			for _, c in ipairs(contacts(hull)) do
				local lp = hull:WorldToLocal(c.pos) - mid
				local dir = Vector(lp.x, lp.y, 0)
				if dir:LengthSqr() < 1 then dir = Vector(1, 0, 0) end
				dir:Normalize()
				local near = 1 - math.Clamp(c.d / range, 0, 1)
				local r = rim * (0.98 - 0.25 * near)
				local sz = 50 + 70 * near   -- (2.5 to 6 units across)
				surface.DrawRect(dir.x * r - sz / 2, -dir.y * r - sz / 2, sz, sz)
			end
		end
		local pulse = 0.6 + 0.4 * math.sin(now * 6)
		for _, b in ipairs(openHoles(hull)) do
			local x, y = (b.lpos.x - mid.x) * f, -(b.lpos.y - mid.y) * f
			surface.SetDrawColor(255, 40, 30, 255 * pulse)
			surface.DrawRect(x - 30, y - 30, 60, 60)
		end
		local _, _, list = aboard(hull)
		for _, q in ipairs(list) do
			local x, y = (q.lp.x - mid.x) * f, -(q.lp.y - mid.y) * f
			if q.mine then surface.SetDrawColor(120, 240, 255, 255) else surface.SetDrawColor(255, 60, 40, 255 * pulse) end
			surface.DrawRect(x - 9, y - 9, 18, 18)
		end
	cam.End3D2D()
end

-- the screens after the glowing screen face (else its pictures shine through); the holo maps before the translucent
-- things (its globe of light glows over them)
local function each(holo)
	local eye, now = EyePos(), CurTime()
	for _, hull in ipairs(ents.FindByClass("spacegrid_hull")) do
		if hull.SG and not hull:IsDormant() and hull.SGStatusParts ~= false and not hull.SGUnseen then
			-- (the status pieces of a ship, found again when its pieces change)
			if hull.SGStatusCount ~= hull.SG.count then
				hull.SGStatusCount = hull.SG.count
				local l, sense = {}, 0
				for _, p in pairs(hull.SG.parts) do
					if p.t == "r_screen" or p.t == "r_holo" then l[#l + 1] = p end
					sense = math.max(sense, SENSOR[p.t] or 0)
				end
				hull.SGStatusList, hull.SGSensor = l, sense
			end
			for _, p in ipairs(hull.SGStatusList or {}) do
				if hull:LocalToWorld(p.pos):DistToSqr(eye) < NEAR * NEAR and SpaceGrid.LightsOn(hull) and not SpaceGrid.PastGate(hull, hull:LocalToWorld(p.pos)) then
					if p.t == "r_screen" then
						if not holo then drawScreen(hull, p) end
					elseif holo then
						drawHolo(hull, p, now)
					end
				end
			end
		end
	end
end
hook.Add("PostDrawTranslucentRenderables", "SpaceGrid.Status", function(depth, sky) if not (sky or depth) then each(false) end end)
hook.Add("PreDrawTranslucentRenderables", "SpaceGrid.Status", function(depth, sky) if not (sky or depth) then each(true) end end)
