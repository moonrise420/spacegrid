-- SpaceGrid: the settings page. One page in the SpaceGrid tab, Settings > SpaceGrid: the server's settings (only
-- admins change them, every player sees them) and each player's own. The server settings are replicated ConVars, so
-- the page shows the server's values; a change goes to the server (net "spacegrid_set"), which takes it only from
-- an admin and logs it. a row: { console name, text } = a tick box; + { min, max, decimals } = a slider; { head =
-- text } = a heading
local SERVER_CV = {
	{ "spacegrid_closedends", "set.closedends" },
	{ "spacegrid_autocore", "set.autocore" },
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
-- (the escape pods' settings: made here, before the entities, so they are replicated and the page shows them;
-- spacegrid_pod_dock.lua / spacegrid_pod.lua get these same ConVars back from their own CreateConVar)
local PODF = bit.bor(FCVAR_ARCHIVE, FCVAR_REPLICATED)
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
	for _, it in ipairs(SERVER_CV) do
		local cv = it[1] and GetConVar(it[1])
		-- (a row only for servers without Ascension Gates: with it, its own setting decides)
		if it.noAGP and file.Exists("autorun/client/agp_ship_settings_cl.lua", "LUA") then cv = nil end
		if it.head then
			local h = form:Help(T(it.head))
			h:SetFont("DermaDefaultBold")
		elseif cv and it[3] then
			-- a slider: sent once it stands still a moment (not every step of a drag)
			-- (its words on a line of their own above it: beside the slider long ones are cut off)
			form:Help(T(it[2]))
			local s = form:NumSlider("", nil, it[3], it[4], it[5])
			if IsValid(s.Label) then s.Label:SetVisible(false) end
			s:SetValue(cv:GetFloat())
			s:SetTooltip(it[1])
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
			c:SetTooltip(it[1])   -- (the console name, for admins who type it)
			c.OnChange = function(_, on)
				if c.SGSet then return end
				send(it[1], on and 1 or 0)
			end
			if not isAdmin then c:SetEnabled(false) end
			boxes[#boxes + 1] = { c, cv }
		end
	end
	head = form:Help(T("set.player"))
	head:SetFont("DermaDefaultBold")
	for _, it in ipairs(PLAYER_CV) do
		if GetConVar(it[1]) then
			local c = form:CheckBox(T(it[2]), it[1])
			c:SetTooltip(it[1])
		end
	end
	-- the server's values change (another admin, the console): the page follows them
	local tn = "SpaceGridSettings_" .. tostring(form)
	timer.Create(tn, 1, 0, function()
		if not IsValid(form) then timer.Remove(tn) return end
		for _, b in ipairs(boxes) do
			local c, cv = b[1], b[2]
			if IsValid(c) and b[3] then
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
