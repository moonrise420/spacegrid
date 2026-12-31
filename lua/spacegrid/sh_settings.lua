-- SpaceGrid: the settings page. One page in the SpaceGrid tab, Settings > SpaceGrid: the server's settings (only
-- admins change them, every player sees them) and each player's own. The server settings are replicated ConVars, so
-- the page shows the server's values; a change goes to the server (net "spacegrid_set"), which takes it only from
-- an admin and logs it. a row: { console name, text } = a tick box; + { min, max, decimals } = a slider; + choice =
-- { texts } = a drop-down list of the values 0, 1, 2 ...; { head = text } = a heading. Each row's help when the mouse
-- rests on it: text .. "_tip". (the energy mode was a 0-2 slider; help showed only the console name; no way back to the
-- defaults; no limit of ships or parts per player for public servers)
--
local SERVER_CV = {
	{ head = "set.building" },
	{ "spacegrid_closedends", "set.closedends" },
	{ "spacegrid_autocore", "set.autocore" },
	{ "spacegrid_max_ships", "set.max_ships", 0, 50, 0 },
	{ "spacegrid_max_parts", "set.max_parts", 0, 2000, 0 },
	{ head = "set.weapons" },
	{ "spacegrid_weapons", "set.weapons_on" },
	{ "spacegrid_weapons_damage", "set.weapons_damage", 0, 10, 2 },
	{ "spacegrid_weapons_balance", "set.weapons_balance", noAGP = true },
	{ "spacegrid_breaches", "set.breaches" },
	{ "spacegrid_pointdefence", "set.pd" },
	{ "spacegrid_missiles_max", "set.missiles_max", 0, 200, 0 },
	{ "spacegrid_mines_max", "set.mines_max", 0, 200, 0 },
	{ "spacegrid_harpoon_ships", "set.harpoon_ships" },
	{ "spacegrid_boarding_ships", "set.boarding_ships" },
	{ head = "set.pods" },
	{ "spacegrid_pod_autolaunch", "set.pod_autolaunch" },
	{ "spacegrid_pod_return", "set.pod_return", 0, 600, 0 },
	{ "spacegrid_pod_max", "set.pod_max", 1, 100, 0 },
	{ "spacegrid_pod_despawn", "set.pod_despawn", 0, 3600, 0 },
	{ head = "set.energy" },
	{ "spacegrid_energy", "set.energy_mode", 0, 2, 0, choice = { "set.energy_0", "set.energy_1", "set.energy_2" } },
	{ "spacegrid_engine_speed", "set.engine_speed" },
}
local PLAYER_CV = {
	{ "spacegrid_view", "set.view" },
	{ "spacegrid_glow", "set.glow" },
	{ "spacegrid_hum", "set.hum" },
	{ "spacegrid_roomlights", "set.roomlights" },
	{ "spacegrid_mesh", "set.mesh" },
	{ "spacegrid_chat", "set.chat" },
	{ "spacegrid_breach_holes", "set.breach_holes" },
}

-- (made here, before sv_flight.lua asks for it: replicated, so the page shows the server's value)
CreateConVar("spacegrid_autocore", "1", bit.bor(FCVAR_ARCHIVE, FCVAR_REPLICATED), "A SpaceGrid ship with a pilot seat gets a StarCore core by itself (needs the StarCore addon)", 0, 1)
-- (ship energy, sv_power.lua: 0 off, 1 sandbox, 2 strict)
CreateConVar("spacegrid_energy", "1", bit.bor(FCVAR_ARCHIVE, FCVAR_REPLICATED), "SpaceGrid ship energy: 0 = off (every ship has power), 1 = sandbox (ships without reactors, solar panels or tanks have free power; with them they run on them), 2 = strict (every ship needs them)", 0, 2)
CreateConVar("spacegrid_engine_speed", "0", bit.bor(FCVAR_ARCHIVE, FCVAR_REPLICATED), "SpaceGrid: a ship's top speed comes from its engines against its weight (1; without engines or energy it only crawls) or is StarCore's speed as before (0)", 0, 1)
-- (the escape pods' settings: made here, before the entities, so they are replicated and the page shows them;
-- spacegrid_pod_dock.lua / spacegrid_pod.lua get these same ConVars back from their own CreateConVar)
local PODF = bit.bor(FCVAR_ARCHIVE, FCVAR_REPLICATED)
-- (limits per player, sv_hull.lua SpaceGrid.OverLimit: 0 = none)
CreateConVar("spacegrid_max_ships", "0", PODF, "SpaceGrid: ships a player may have at once (0 = no limit)", 0, 1000)
CreateConVar("spacegrid_max_parts", "0", PODF, "SpaceGrid: parts a player may have in all their ships together (0 = no limit)", 0, 100000)
CreateConVar("spacegrid_pod_autolaunch", "1", PODF, "SpaceGrid: escape pods with someone in them launch by themselves when their ship is destroyed (1) or not (0)", 0, 1)
CreateConVar("spacegrid_pod_return", "60", PODF, "SpaceGrid: seconds until a launched escape pod's dock gets a new pod", 0, 3600)
CreateConVar("spacegrid_pod_max", "8", PODF, "SpaceGrid: launched escape pods a player may have at once (the oldest empty one goes)", 1, 100)
CreateConVar("spacegrid_pod_despawn", "300", PODF, "SpaceGrid: seconds a launched escape pod stays without anybody in it", 0, 36000)

if SERVER then
	util.AddNetworkString("spacegrid_set")
	local allowed = {}
	for _, it in ipairs(SERVER_CV) do if it[1] then allowed[it[1]] = it end end
	net.Receive("spacegrid_set", function(_, ply)
		local name, v = net.ReadString(), tonumber(net.ReadString())
		local it = allowed[name]
		if not (IsValid(ply) and ply:IsAdmin()) or not it or not v then return end   -- (a listen server's host is an admin)
		if it[3] then
			v = math.Clamp(v, it[3], it[4])
			v = (it[5] or 0) > 0 and math.Round(v, it[5]) or math.Round(v)
		else
			v = v ~= 0 and 1 or 0
		end
		RunConsoleCommand(name, tostring(v))
		MsgN("SpaceGrid settings: " .. ply:Nick() .. " (" .. ply:SteamID() .. ") set " .. name .. " = " .. tostring(v))
	end)
	return
end

local function build(form)
	local T = SpaceGrid.T
	local head = form:Help(T("set.server"))
	head:SetFont("DermaDefaultBold")
	local isAdmin = LocalPlayer():IsAdmin()
	if not isAdmin then form:Help(T("set.not_admin")) end
	local boxes = {}
	local function send(name, v)
		net.Start("spacegrid_set")
		net.WriteString(name)
		net.WriteString(tostring(v))
		net.SendToServer()
	end
	-- the row's help: what it does, and its console name for admins who type it
	local function tip(it) return T(it[2] .. "_tip") .. "\n(" .. it[1] .. ")" end
	for _, it in ipairs(SERVER_CV) do
		local cv = it[1] and GetConVar(it[1])
		-- (a row only for servers without Ascension Gates: with it, its own setting decides)
		if it.noAGP and file.Exists("autorun/client/agp_ship_settings_cl.lua", "LUA") then cv = nil end
		if it.head then
			local h = form:Help(T(it.head))
			h:SetFont("DermaDefaultBold")
		elseif cv and it.choice then
			-- a drop-down list: one named choice per value
			form:Help(T(it[2]))
			local c = form:ComboBox("")
			for v, key in ipairs(it.choice) do c:AddChoice(T(key), v - 1) end
			c:ChooseOptionID(math.Clamp(cv:GetInt(), 0, #it.choice - 1) + 1)
			c:SetTooltip(tip(it))
			c.OnSelect = function(_, _, _, v)
				if c.SGSet then return end
				send(it[1], v)
			end
			if not isAdmin then c:SetEnabled(false) end
			boxes[#boxes + 1] = { c, cv, choice = #it.choice }
		elseif cv and it[3] then
			-- a slider: sent once it stands still a moment (not every step of a drag)
			-- (its words on a line of their own above it: beside the slider long ones are cut off)
			form:Help(T(it[2]))
			local s = form:NumSlider("", nil, it[3], it[4], it[5])
			if IsValid(s.Label) then s.Label:SetVisible(false) end
			s:SetValue(cv:GetFloat())
			s:SetTooltip(tip(it))
			local tn = "SpaceGridSet_" .. it[1]
			s.OnValueChanged = function(_, v)
				if s.SGSet then return end
				timer.Create(tn, 0.4, 1, function() send(it[1], v) end)
			end
			if not isAdmin then s:SetEnabled(false) end
			boxes[#boxes + 1] = { s, cv, true }
		elseif cv then
			local c = form:CheckBox(T(it[2]))
			c:SetChecked(cv:GetBool())
			c:SetTooltip(tip(it))
			c.OnChange = function(_, on)
				if c.SGSet then return end
				send(it[1], on and 1 or 0)
			end
			if not isAdmin then c:SetEnabled(false) end
			boxes[#boxes + 1] = { c, cv }
		end
	end
	-- every server setting back to how SpaceGrid comes (asked first)
	if isAdmin then
		local b = form:Button(T("set.reset"))
		b:SetTooltip(T("set.reset_tip"))
		b.DoClick = function()
			Derma_Query(T("set.reset_ask"), "SpaceGrid", T("set.yes"), function()
				for _, it in ipairs(SERVER_CV) do
					local cv = it[1] and GetConVar(it[1])
					if cv and (not it.noAGP or not file.Exists("autorun/client/agp_ship_settings_cl.lua", "LUA")) then send(it[1], cv:GetDefault()) end
				end
			end, T("set.no"))
		end
	end
	head = form:Help(T("set.player"))
	head:SetFont("DermaDefaultBold")
	for _, it in ipairs(PLAYER_CV) do
		if GetConVar(it[1]) then
			local c = form:CheckBox(T(it[2]), it[1])
			c:SetTooltip(tip(it))
		end
	end
	-- the server's values change (another admin, the console): the page follows them
	local tn = "SpaceGridSettings_" .. tostring(form)
	timer.Create(tn, 1, 0, function()
		if not IsValid(form) then timer.Remove(tn) return end
		for _, b in ipairs(boxes) do
			local c, cv = b[1], b[2]
			if IsValid(c) and b.choice then
				local want = math.Clamp(cv:GetInt(), 0, b.choice - 1) + 1
				if c:GetSelectedID() ~= want and not c:IsMenuOpen() then c.SGSet = true; c:ChooseOptionID(want); c.SGSet = nil end
			elseif IsValid(c) and b[3] then
				if not c:IsEditing() and math.abs(c:GetValue() - cv:GetFloat()) > 0.001 then c.SGSet = true; c:SetValue(cv:GetFloat()); c.SGSet = nil end
			elseif IsValid(c) and c:GetChecked() ~= cv:GetBool() then c.SGSet = true; c:SetChecked(cv:GetBool()); c.SGSet = nil end
		end
	end)
end

SpaceGrid.SettingsPanel = build   -- (the test opens the page in a window of its own)

hook.Add("AddToolMenuCategories", "SpaceGrid.Settings", function()
	spawnmenu.AddToolCategory("SpaceGridKit", "Settings", " " .. SpaceGrid.T("set.category"))
end)
hook.Add("PopulateToolMenu", "SpaceGrid.Settings", function()
	spawnmenu.AddToolMenuOption("SpaceGridKit", "Settings", "spacegrid_settings", "SpaceGrid", "", "", build)
end)
