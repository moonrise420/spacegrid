--
--
--
--
--
--
--
--
--
--
--
--
--
SpaceGrid.MenuHidden = {
	o_pod = true,                                            -- the old pod that was only looks: the three real pods took its place
	o_leg_up = true, o_leg2_up = true, o_leg3_up = true,     -- the folded state of the landing legs (sv_gear.lua swaps them)
	s_capin = true, m_capin = true, l_capin = true, xl_capin = true, xxl_capin = true, xxxl_capin = true, c_capin = true,   -- the end walls the ship sets inside an opening itself (sh_core.lua, InnerCap)
	o_stairs2 = true,                                        -- two decks of stairs in one piece: single flights stand on each other
	m_shaftplate = true,                                     -- and the corners between a round and a square stair shaft (StateEnds)
}
SpaceGrid.Menu = {
	{ key = "ships", title = "Ship shapes", groups = {
		{ key = "ready", title = "Ready-made ships", ids = { "^ship_" } },   -- (whole ships in one click)
		{ key = "fronts", title = "Cockpits", ids = { "_cockpit2?$", "_bridge$", "^r_gatebridge$" } },   -- (the bridges of whole rooms too: they fly the ship)
		{ key = "noses", title = "Noses", ids = { "_nose$", "^x?l_dish$" } },
	} },
	{ key = "rooms", title = "Rooms", groups = {
		{ key = "complete", title = "Complete rooms", ids = { "^set_", "^r_gate" }, also = { "^r4?_bridge$", "^r_gatebridge$" } },   -- (r_gate...: the Gate Halls) (the big
		-- halls that come furnished are whole rooms too)
		{ key = "bighalls", title = "Furnished halls", ids = { "^xxl_gallery$", "^xxl_catwalk$", "^xxl_garden$", "^xxl_reactor$", "^xxl_cargo$", "^xxl_workshop$",
			"^xxxl_catwalk$", "^xxxl_dock$", "^xxxl_plaza$", "^xxxl_arena$", "^xxxl_decks$" } },
		{ key = "domes", title = "Domes", ids = { "^r_dome", "^m_hub$", "^dome%d" } },
	} },
	{ key = "updown", title = "Up and down", groups = {
		-- (stairs of every kind together - the turning, wide, stacking and free-standing ones)
		{ key = "stairs", title = "Stairs", ids = { "_ramp$", "_stairs", "_stairwell", "_spiral", "^o_landing$", "_neck$" } },
		{ key = "lifts", title = "Lifts and ladders", ids = { "_lift$", "_lift_", "_ladder" }, no = { "^o_" }, also = { "^o_ladder$", "^r_pad$" } },
	} },
	{ key = "corridors", title = "Corridors, halls", groups = {
		{ key = "round", title = "Round", ids = { "_curve%d$", "_ring%d$", "_saucer%d$", "_roundend$" } },
		{ key = "corr_s", title = "Size S", ids = { "^s_straight", "^s_half$", "^s_corner$", "^s_tee$", "^s_cross$" } },
		{ key = "corr_m", title = "Size M", ids = { "^m_straight", "^m_half$", "^m_corner$", "^m_tee$", "^m_cross$", "^m_branch$" } },
		{ key = "hall_l", title = "Halls L", ids = { "^l_straight", "^l_corner$", "^l_tee$", "^l_cross$" } },
		{ key = "hall_xl", title = "Hangars XL", ids = { "^xl_straight", "^xl_corner$", "^xl_tee$", "^xl_cross$", "^xl_pad$", "^xl_guide" } },
		{ key = "hall_xxl", title = "Great halls XXL", ids = { "^xxl_straight", "^xxl_corner$", "^xxl_tee$", "^xxl_cross$" } },
		{ key = "hall_xxxl", title = "Titan halls XXXL", ids = { "^xxxl_straight", "^xxxl_corner$", "^xxxl_tee$", "^xxxl_cross$" } },
		{ key = "crawl", title = "Crawl ways", ids = { "^c_" } },
	} },
	{ key = "engines", title = "Engines, energy", groups = {
		{ key = "engines", title = "Stern", ids = { "^%a+_engine2?$", "_tail$" }, no = { "^o_" } },
		{ key = "o_drive", title = "Add-on", ids = { "^o_nacelle", "^o_ring$", "^o_thruster$" } },
		{ key = "energy", title = "Energy", ids = {}, also = { "^r_generator$", "^r_core$", "^r2_reactor$", "^xxl_reactor$", "^o_solar", "^o_tank$", "^r_tanks$", "^o_radiator$", "^o_vent$" } },
	} },
	{ key = "glass", title = "Glass", groups = {
		{ key = "glass", title = "Windows", ids = { "_window2?$", "_skylight$", "_glass$", "_glassfloor$", "_endwin$" }, no = { "^r" }, also = { "^r_window$", "^r2_window$", "^r4_window$", "^r_skylight$" } },
		{ key = "glassplugs", title = "Glass plugs", ids = {}, also = { "_glasscap$" } },
		{ key = "glassdomes", title = "Glass domes", ids = {}, also = { "^r_dome", "^dome%d" } },
	} },
	{ key = "doors", title = "Doors", groups = {
		{ key = "doors", title = "Doors", ids = { "^[sm]_door2?$", "^[sm]_hatch$", "^[sm]_airlock$" } },
		{ key = "gates", title = "Gates", ids = { "_gate$", "_shutter$", "_blast$", "_jaws$", "_auto$" } },
		-- (a door that sits flat in the joint of two halls, its own group)
		{ key = "flatdoors", title = "Flat hangar doors", ids = { "_rampcap$", "_shuttercap$", "_blastcap$", "_jawscap$", "_autocap$" } },
		{ key = "fields", title = "Force fields", ids = {}, also = { "_fieldcap$", "_gate$" } },
	} },
	{ key = "ends", title = "Ends", groups = {
		{ key = "ends", title = "End caps", ids = { "_cap$", "_glasscap$", "_fieldcap$" }, no = { "^o_" } },
		{ key = "adapters", title = "Adapters", ids = { "_adapter$", "_wall$" } },
	} },
	{ key = "outside", title = "Outside", groups = {
		{ key = "o_wings", title = "Wings", ids = { "^o_wing", "^o_fin" } },
		{ key = "o_gear", title = "Landing gear", ids = { "^o_leg", "^o_skid$" } },
		{ key = "o_weapons", title = "Weapons", ids = { "^o_turret$", "^o_cannon$", "^o_gun", "^o_turret_", "^o_railbat$", "^o_missiles$", "^o_pd$", "^o_harpoon$", "^o_lance_", "^o_phasetube$", "^o_minelayer$" } },
		{ key = "o_pods", title = "Escape pods", ids = { "^o_pod_" } },
		{ key = "o_dock", title = "Docking", ids = { "^[sm]_dock$", "^o_boarding$", "^o_arm$" }, also = { "^xl_guide", "^xl_pad$", "_rampcap$" } },
		{ key = "o_sensors", title = "Antennas", ids = { "^o_dish$", "^o_mast", "^o_whips$", "^o_radome$" } },
		{ key = "o_struct", title = "Structure", ids = { "^o_truss", "^o_pylon", "^o_plate$", "^o_slope$", "^o_ridge$", "^o_blister$", "^o_catwalk$", "^o_ladder$", "^o_hatch$", "^o_intake$" }, also = { "^o_stairs$", "^o_spiral$", "^o_landing$" } },
		{ key = "o_util", title = "Utility", ids = { "^o_shield$", "^o_solar", "^o_radiator$", "^o_lamp$", "^o_navlight$", "^o_nameplate", "^o_tank$", "^o_crate$", "^o_vent$", "^o_pod$" } },
		{ key = "o_decor", title = "Decoration", ids = { "^o_blade", "^o_tower", "^o_pipes$" } },   -- (looks only)
	} },
	{ key = "advanced", title = "Room kit", groups = {
		{ key = "room1", title = "One deck", ids = { "^r_centre", "^r_edge$", "^r_corner$", "^r_window$", "^r_door2?$", "^r_skylight$", "^r_pillar$" }, also = { "^r_corner_" } },   -- (the furnished corners stand with the furniture, and here too)
		{ key = "room2", title = "Two decks", ids = { "^r2_centre$", "^r2_edge$", "^r2_corner$", "^r2_window$", "^r2_door$", "^r2_gallery", "^r2_stairs$", "^r_balcony" } },   -- (r_balcony...: the railed edge of an upper deck beside a two-deck hall)
		{ key = "room4", title = "Four decks", ids = { "^r4_" } },
	} },
	{ key = "furniture", title = "Furniture", groups = {
		{ key = "f_command", title = "Command", ids = { "^r2?_console$", "^r2?_table$", "^r_captain$", "^r_nav$", "^r_holo$", "^r_desk$", "^r_corner_desk$", "^r_screen$", "^r_servers$" } },
		{ key = "f_crew", title = "Crew", ids = { "^r2?_bunk$", "^r2?_locker$", "^r_bed$", "^r2?_sofa$", "^r2?_galley$", "^r_bar$", "^r_wash$", "^r_seats$", "^r_cryo$", "^r_corner_seat$", "^r_corner_rack$", "^r_corner_plant$", "^r_dining$", "^r2?_garden$" } },
		{ key = "f_med", title = "Medical", ids = { "^r2?_medbed$", "^r_lab$" } },
		{ key = "f_security", title = "Security", ids = { "^r_brig$", "^r_armoury$" } },
		{ key = "f_engine", title = "Engineering", ids = { "^r_core$", "^r_generator$", "^r2?_bench$", "^r_pipes$", "^r_tanks$", "^r_breakers$", "^r_pad$", "^r2_reactor$" } },
		{ key = "f_cargo", title = "Cargo", ids = { "^r2?_rack$", "^r_cargo$" } },
	} },
}
local OTHER = { key = "other", title = "Other parts", ids = {} }

-- the group of a part (its table of SpaceGrid.Menu, or the "Other parts" one)
function SpaceGrid.MenuGroup(id)
	for _, sec in ipairs(SpaceGrid.Menu) do
		for _, g in ipairs(sec.groups) do
			local skip = false
			for _, pat in ipairs(g.no or {}) do
				if id:find(pat) then skip = true end
			end
			if not skip then
				for _, pat in ipairs(g.ids) do
					if id:find(pat) then return g end
				end
			end
		end
	end
	return OTHER
end

-- what a working part does, in one line (the language files' "hint." texts): shown under its name in the menus
local HINTS = {
	{ "^set_", "set" }, { "^ship_", "ship" },
	{ "_dock$", "collar", no = "^xxxl" }, { "^o_arm$", "arm" }, { "^xxl_workshop$", "yard" }, { "^xxxl_dock$", "yard" }, { "^xxl_reactor$", "reactor3" },
	{ "^r2_reactor$", "reactor" }, { "^r_core$", "reactor" }, { "^r_generator$", "power" }, { "^o_solar", "sun" }, { "^o_tank$", "store" }, { "^r_tanks$", "store" },
	{ "^o_radiator$", "cool" }, { "^o_vent$", "cool" }, { "_rampcap$", "ramp" }, { "^m_lift", "freight" }, { "^s_lift", "lift" }, { "^r_pad$", "pad" },
	{ "_medbed$", "med" }, { "^r2?_galley$", "galley" }, { "^r_armoury$", "armoury" }, { "^r2?_bunk$", "bunk" }, { "^r_bed$", "bunk" }, { "^r_cryo$", "cryo" },
	{ "^o_stairs", "hatchstairs" }, { "^o_spiral$", "hatchstairs" }, { "^o_landing$", "landing" }, { "^m_stairwell", "stack" }, { "^m_spiral", "stack" }, { "^o_pylon", "pylon" }, { "_engine2?$", "engine" }, { "^o_nacelle", "engine" },
	{ "^o_ring$", "engine" }, { "^o_navlight$", "navlight" }, { "^o_nameplate", "nameplate" }, { "_cockpit2?$", "pilot" }, { "_bridge$", "pilot" }, { "^r_gatebridge$", "pilot" },
	{ "^o_shield$", "shield" }, { "^o_boarding$", "boarding" }, { "^o_harpoon$", "harpoon" }, { "^o_hatch$", "maint" }, { "^xl_guide", "guide" }, { "^o_pod_", "pod" },
	{ "^o_leg", "gear" },
	{ "^o_turret", "gun" }, { "^o_cannon$", "gun" }, { "^o_gun2?$", "gun" }, { "^o_railbat$", "gun" }, { "^o_missiles$", "missiles" }, { "^o_pd$", "pd" },
	{ "^o_lance_", "lance" }, { "^o_phasetube$", "phase" }, { "^o_minelayer$", "mines" }, { "^o_dish$", "sensor" }, { "^o_mast", "sensor" }, { "^o_radome$", "sensor" },
	{ "^r_screen$", "status" }, { "^r_holo$", "status" }, { "^r_nav$", "nav" }, { "_airlock$", "airlock" }, { "^o_lamp$", "lamp" }, { "^s_ladder", "stack" },
	{ "_gate$", "field" }, { "_fieldcap$", "field" }, { "_shutter$", "gate" }, { "_blast$", "gate" }, { "_jaws$", "gate" },
	{ "_shuttercap$", "gate" }, { "_blastcap$", "gate" }, { "_jawscap$", "gate" }, { "_auto$", "autogate" }, { "_autocap$", "autogate" },
}
function SpaceGrid.PartHint(id)
	for _, h in ipairs(HINTS) do
		if id:find(h[1]) and not (h.no and id:find(h.no)) then return "hint." .. h[2] end
	end
end
-- (engines only set the speed when the server's setting says so; some parts need another addon: said when it is missing)
local ENGINES = GetConVar("spacegrid_engine_speed")
local NEEDS = { collar = "StarCore", arm = "StarCore", pilot = "StarCore", nameplate = "StarCore", shield = "Ascension Gates" }
function SpaceGrid.PartTip(def)
	local k, tip = SpaceGrid.PartHint(def.id or ""), SpaceGrid.PartName(def)
	ENGINES = ENGINES or GetConVar("spacegrid_engine_speed")
	if not k or k == "hint.engine" and not (ENGINES and ENGINES:GetBool()) then return tip end
	tip = tip .. "\n" .. SpaceGrid.T(k)
	local need = NEEDS[k:sub(6)]
	if need == "StarCore" and not StarCore or need == "Ascension Gates" and not StarGate then tip = tip .. "\n" .. SpaceGrid.T("hint.needs"):format(need) end
	return tip
end

-- is the part a door itself - a doorway, a gate, a plug (its door or field is the part), not a room that has doors
function SpaceGrid.IsDoorPart(id)
	local k = SpaceGrid.MenuGroup(id).key
	return k == "doors" or k == "gates" or k == "ends" or id:find("^[sm]_dock$") ~= nil
end

-- (The titles here are the English ones; what a player reads comes from the language files: SpaceGrid.T("sec." ..
-- section.key) and SpaceGrid.T("grp." .. group.key), see sh_lang.lua.)
-- The menus' content: { { title, groups = { { key, title, parts = { def, ... } }, ... } }, ... } - only groups that
-- hold a part, each sorted by size (S, M, L, XL, XXL, XXXL) and then as the kit lists them.
local RANK = { S = 1, M = 2, L = 3, XL = 4, XXL = 5, XXXL = 6, C = 7, X = 8, R = 9, O = 10 }
local SIZE = { s = 1, m = 2, l = 3, xl = 4, xxl = 5, xxxl = 6, xxxlxxl = 6 }
function SpaceGrid.MenuList()
	local by = {}
	for id, def in pairs(SpaceGrid.Parts) do
		if (def.family == "hull" or def.family == "set") and not SpaceGrid.MenuHidden[id] then   -- (set: a ready-made room, sh_sets.lua)
			local g = SpaceGrid.MenuGroup(id)
			by[g.key] = by[g.key] or {}
			table.insert(by[g.key], def)
			for _, sec in ipairs(SpaceGrid.Menu) do   -- (its second places)
				for _, o in ipairs(sec.groups) do
					for _, pat in ipairs(o ~= g and o.also or {}) do
						if id:find(pat) then
							by[o.key] = by[o.key] or {}
							table.insert(by[o.key], def)
							break
						end
					end
				end
			end
		end
	end
	local function rank(def)
		-- (ship shapes are all of class X: their size is in the id's first letters)
		return (RANK[def.class] or 10) * 10 + (SIZE[def.id:match("^(%a+)_") or ""] or 0)
	end
	local out = {}
	local function add(key, title, groups)
		local sec = { key = key, title = title, groups = {} }
		for _, g in ipairs(groups) do
			local list = by[g.key]
			if list then
				table.sort(list, function(a, b)
					local ra, rb = rank(a), rank(b)
					if ra ~= rb then return ra < rb end
					if (a.order or 0) ~= (b.order or 0) then return (a.order or 0) < (b.order or 0) end
					return a.id < b.id
				end)
				sec.groups[#sec.groups + 1] = { key = g.key, title = g.title, sec = key, parts = list }
			end
		end
		if #sec.groups > 0 then out[#out + 1] = sec end
	end
	for _, sec in ipairs(SpaceGrid.Menu) do add(sec.key, sec.title, sec.groups) end
	add("other", "Other", { OTHER })
	return out
end
