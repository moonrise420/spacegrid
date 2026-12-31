-- SpaceGrid: the ready-made ships. Each line: part, x, y, z, turn (yaw), then pitch and roll for what stands on a wall, a roof
-- or a belly (engine order Angle(pitch, yaw, roll)). The first part is the cockpit or bridge at 0, 0, 0, not turned: +x is the nose.
-- WRITTEN by a build script from ships_designs.lua; checked by ships_check.py there. The plans show a deck from above,
-- the nose to the right (+x), +y at the top.

-- One seat. In by a side ramp, past the core's column of light into the cockpit. Two engine pods on pylons over the long
-- swept wings, a tall fin, a cannon on the back and a twin gun under the belly.
--   .                   wing      pod
--   ramp
--   engine  -  corridor  -  corridor  -  core  -  cockpit >
--   ramp
--   .                   wing      pod
SpaceGrid.RegisterSet("ship_dart", { name = "Dart fighter", order = 10, ship = true, parts = {
	{ "s_cockpit2", 0, 0, 0, 0 }, { "r_core", -128, 0, 0, 0 }, { "s_rampcap", -128, 72, 0, 90 }, { "s_rampcap", -128, -72, 0, 270 },
	{ "s_straight", -256, 0, 0, 0 }, { "s_straight", -384, 0, 0, 0 }, { "s_engine2", -512, 0, 0, 180 }, { "o_pylon", -256, 64, 0, 90 },
	{ "o_pylon", -256, -64, 0, 270 }, { "o_nacelle", -256, 192, 128, 90, 0, 180 }, { "o_nacelle", -256, -192, 128, 270 }, { "o_wing2", -384, 64, 0, 90, 0, 180 },
	{ "o_wing2", -384, -64, 0, 270 }, { "o_fin2", -384, 0, 64, 270, 270, 0 }, { "o_cannon", -128, 0, 64, 270, 270, 0 }, { "o_radiator", -256, 0, 64, 270, 270, 0 },
	{ "o_gun2", -256, 0, -64, 0, 90, 0 }, { "o_leg", -128, 0, -64, 0, 90, 0 }, { "o_skid", -384, 0, -64, 0, 90, 0 },
} })

-- Eight seats under a glass roof, lockers and a bench by the cockpit door, the ramp at the back between the two engines.
--   engine  generator/N   seats/N    lockers/NE
--   ramp    x             skylight   door/E      cockpit >
--   engine  generator/S   seats/S    bench/SE
SpaceGrid.RegisterSet("ship_hopper", { name = "Hopper shuttle", order = 20, ship = true, parts = {
	{ "s_cockpit", 0, 0, 0, 0 }, { "r_door", -128, 0, 0, 90 }, { "r_corner_rack", -128, 128, 0, 180 }, { "r_corner_seat", -128, -128, 0, 90 },
	{ "r_skylight", -256, 0, 0, 0 }, { "r_seats", -256, 128, 0, 180 }, { "r_seats", -256, -128, 0, 0 }, { "r_centre", -384, 0, 0, 0 },
	{ "r_generator", -384, 128, 0, 180 }, { "r_generator", -384, -128, 0, 0 }, { "s_engine", -512, 128, 0, 180 }, { "s_engine", -512, -128, 0, 180 },
	{ "s_rampcap", -456, 0, 0, 180 }, { "o_slope", -64, 128, 0, 0, 0, 180 }, { "o_slope", -64, -128, 0, 0 }, { "o_wing3", -384, 192, 0, 90, 0, 180 },
	{ "o_wing3", -384, -192, 0, 270 }, { "o_fin", -384, 128, 64, 270, 270, 0 }, { "o_fin", -384, -128, 64, 270, 270, 0 }, { "o_dish", -128, 0, 64, 0, 270, 0 },
	{ "o_navlight", -128, 128, 64, 0, 270, 0 }, { "o_navlight", -128, -128, 64, 0, 270, 0 }, { "o_thruster", -128, 192, 0, 90 }, { "o_thruster", -128, -192, 0, 270 },
	{ "o_lamp", -128, 0, -64, 0, 90, 0 }, { "o_whips", -384, 0, 64, 0, 270, 0 }, { "o_leg", -128, 128, -64, 0, 90, 0 }, { "o_leg", -128, -128, -64, 0, 90, 0 },
	{ "o_leg", -384, 128, -64, 0, 90, 0 }, { "o_leg", -384, -128, -64, 0, 90, 0 },
} })

-- Two cockpits side by side, a crew cabin for a long trip behind them, two curved blades for wings.
--   engine  generator/N  galley/N  bunks/N  nav/N      x (ramp N)  cockpit >
--   engine  switches/S   bench/S   bunks/S  console/S  x (ramp S)  cockpit >
SpaceGrid.RegisterSet("ship_swift", { name = "Swift scout", order = 30, ship = true, parts = {
	{ "s_cockpit", 0, 0, 0, 0 }, { "s_cockpit", 0, 128, 0, 0 }, { "r_centre", -128, 128, 0, 0 }, { "r_centre", -128, 0, 0, 0 },
	{ "s_rampcap", -128, 200, 0, 90 }, { "s_rampcap", -128, -72, 0, 270 }, { "r_nav", -256, 128, 0, 180 }, { "r_console", -256, 0, 0, 0 },
	{ "r_bunk", -384, 128, 0, 180 }, { "r_bunk", -384, 0, 0, 0 }, { "r_galley", -512, 128, 0, 180 }, { "r_sofa", -512, 0, 0, 0 },
	{ "r_generator", -640, 128, 0, 180 }, { "r_breakers", -640, 0, 0, 0 }, { "s_engine", -768, 128, 0, 180 }, { "s_engine", -768, 0, 0, 180 },
	{ "o_blade", -640, 192, 0, 90, 0, 180 }, { "o_blade", -640, -64, 0, 270 }, { "o_fin2", -640, 128, 64, 270, 270, 0 }, { "o_fin2", -640, 0, 64, 270, 270, 0 },
	{ "o_radome", -256, 64, 64, 0, 270, 0 }, { "o_mast", -512, 64, 64, 0, 270, 0 }, { "o_leg", -128, 128, -64, 0, 90, 0 }, { "o_leg", -128, 0, -64, 0, 90, 0 },
	{ "o_leg", -640, 128, -64, 0, 90, 0 }, { "o_leg", -640, 0, -64, 0, 90, 0 },
} })

-- The bridge sits high on a neck; behind and below it the long hold with the cargo ramp at its end, containers on its flanks,
-- a walk-in reactor pod with its own engine on either side.
--   side view:    bridge >
--            neck
--   ramp  hold  hold  hold
--   from above, at the hold's end:   engine  core  nose
--                                    ramp    hold  hold ...
--                                    engine  core  nose
SpaceGrid.RegisterSet("ship_packmule", { name = "Packmule freighter", order = 40, ship = true, parts = {
	{ "l_bridge", 0, 0, 0, 0 }, { "xl_neck", -320, 0, -256, 0 }, { "l_straight2", -704, 0, -256, 0 }, { "l_window2", -960, 0, -256, 0 },
	{ "l_straight2", -1216, 0, -256, 0 }, { "l_rampcap", -1352, 0, -256, 180 }, { "r_core", -1152, 192, -256, 0 }, { "r_core", -1152, -192, -256, 0 },
	{ "s_endwin", -1152, 264, -256, 90 }, { "s_endwin", -1152, -264, -256, 270 }, { "s_engine", -1280, 192, -256, 180 }, { "s_engine", -1280, -192, -256, 180 },
	{ "s_nose", -1024, 192, -256, 0 }, { "s_nose", -1024, -192, -256, 0 }, { "o_nacelle_m", -1280, 128, -128, 90, 0, 180 }, { "o_nacelle_m", -1280, -128, -128, 270 },
	{ "o_crate", -768, 128, -256, 90 }, { "o_crate", -768, -128, -256, 270 }, { "o_crate", -768, 128, -128, 90 }, { "o_crate", -768, -128, -128, 270 },
	{ "o_crate", -640, 128, -256, 90 }, { "o_crate", -640, -128, -256, 270 }, { "o_crate", -640, 128, -128, 90 }, { "o_crate", -640, -128, -128, 270 },
	{ "o_radiator", -1152, 64, -64, 0, 270, 0 }, { "o_radiator", -1152, -64, -64, 0, 270, 0 }, { "o_dish", -704, 0, -64, 0, 270, 0 }, { "o_leg2", -640, 64, -320, 0, 90, 0 },
	{ "o_leg2", -640, -64, -320, 0, 90, 0 }, { "o_leg2", -1280, 64, -320, 0, 90, 0 }, { "o_leg2", -1280, -64, -320, 0, 90, 0 }, { "o_crate", -896, 64, -311, 270, 270, 0 },
	{ "o_crate", -896, -64, -311, 270, 270, 0 }, { "o_tank", -1024, 64, -311, 270, 270, 0 }, { "o_tank", -1024, -64, -311, 270, 270, 0 },
} })

-- An armoured spine between two pods: each pod carries a spinal lance beside the cockpit, a ramp, a reactor core behind a window
-- and its own engine; turrets, missiles and two shield modules on top.
--   engine  core  cross (ramp N)  lance  lance  lance >
--   engine  spine    spine    spine    spine    bridge front >
--   engine  core  cross (ramp S)  lance  lance  lance >
SpaceGrid.RegisterSet("ship_bastion", { name = "Bastion gunship", order = 50, ship = true, parts = {
	{ "m_cockpit2", 0, 0, 0, 0 }, { "m_straight2", -192, 0, 0, 0 }, { "m_straight2", -448, 0, 0, 0 }, { "m_engine", -640, 0, 0, 180 },
	{ "s_cross", -256, 192, 0, 0 }, { "s_cross", -256, -192, 0, 0 }, { "o_lance_cap", -128, 192, 0, 180 }, { "o_lance_cap", -128, -192, 0, 180 },
	{ "o_lance_barrel", 0, 192, 0, 180 }, { "o_lance_barrel", 0, -192, 0, 180 }, { "o_lance_emitter", 128, 192, 0, 0 }, { "o_lance_emitter", 128, -192, 0, 0 },
	{ "s_rampcap", -256, 264, 0, 90 }, { "s_rampcap", -256, -264, 0, 270 }, { "r_core", -384, 192, 0, 0 }, { "r_core", -384, -192, 0, 0 },
	{ "s_endwin", -384, 264, 0, 90 }, { "s_endwin", -384, -264, 0, 270 }, { "s_engine", -512, 192, 0, 180 }, { "s_engine", -512, -192, 0, 180 },
	{ "o_turret_l", -224, 0, 64, 0, 270, 0 }, { "o_railbat", -448, 0, 64, 270, 270, 0 }, { "o_missiles", -256, 192, 64, 0, 270, 0 }, { "o_missiles", -256, -192, 64, 0, 270, 0 },
	{ "o_shield", -384, 192, 64, 0, 270, 0 }, { "o_shield", -384, -192, 64, 0, 270, 0 }, { "o_pd", -320, 64, 64, 0, 270, 0 }, { "o_pd", -320, -64, 64, 0, 270, 0 },
	{ "o_fin2", -512, 64, 64, 270, 270, 0 }, { "o_fin2", -512, -64, 64, 270, 270, 0 }, { "o_turret", -192, 0, -64, 0, 90, 0 }, { "o_radiator", -128, 64, 64, 0, 270, 0 },
	{ "o_radiator", -128, -64, 64, 180, 270, 0 }, { "o_leg", -128, 64, -64, 0, 90, 0 }, { "o_leg", -128, -64, -64, 0, 90, 0 }, { "o_leg", -384, 192, -64, 0, 90, 0 },
	{ "o_leg", -384, -192, -64, 0, 90, 0 }, { "o_crate", -512, 64, -55, 270, 270, 0 }, { "o_crate", -512, -64, -55, 270, 270, 0 }, { "o_tank", -128, 64, -55, 270, 270, 0 },
	{ "o_tank", -128, -64, -55, 270, 270, 0 }, { "o_navlight", -256, 192, -64, 0, 90, 0 }, { "o_navlight", -256, -192, -64, 0, 90, 0 },
} })

-- A work ship: two docking arms reach forward past the cockpit, a glass floor to look down at the rock, the workshop
-- with generator, bench and store, behind it the ore bay with the cargo ramp.
--   .     .     lockers/NW  generator/N  rack/NE
--   ramp  bay   x           cargo        door/E   glass floor  bridge front >
--   .     .     bench/SW    tanks/S      desk/SE
SpaceGrid.RegisterSet("ship_prospector", { name = "Prospector mining ship", order = 60, ship = true, parts = {
	{ "m_cockpit", 0, 0, 0, 0 }, { "m_glassfloor", -128, 0, 0, 0 }, { "ms_wall", -200, 0, 0, 180 }, { "r_door", -272, 0, 0, 90 },
	{ "r_corner_rack", -272, 128, 0, 180 }, { "r_corner_desk", -272, -128, 0, 90 }, { "r_cargo", -400, 0, 0, 0 }, { "r_generator", -400, 128, 0, 180 },
	{ "r_tanks", -400, -128, 0, 0 }, { "r_centre", -528, 0, 0, 0 }, { "r_corner_rack", -528, 128, 0, 270 }, { "r_corner_seat", -528, -128, 0, 0 },
	{ "ls_wall", -600, 0, 0, 0 }, { "l_straight2", -736, 0, 0, 0 }, { "l_rampcap", -872, 0, 0, 180 }, { "o_nacelle_m", -800, 128, 128, 90, 0, 180 },
	{ "o_nacelle_m", -800, -128, 128, 270 }, { "o_pylon_top", -272, 192, 0, 90, 0, 90 }, { "o_pylon_top", -272, -192, 0, 270, 0, 270 }, { "o_arm", -80, 384, 0, 0 },
	{ "o_arm", -80, -384, 0, 0 }, { "o_lamp", -208, 128, -64, 0, 90, 0 }, { "o_lamp", -208, -128, -64, 0, 90, 0 }, { "o_harpoon", -272, 0, -64, 0, 90, 0 },
	{ "o_solar", -528, 192, 0, 90 }, { "o_solar", -528, -192, 0, 270 }, { "o_tank", -400, 192, 0, 90 }, { "o_tank", -400, -192, 0, 270 },
	{ "o_radome", -400, 0, 64, 0, 270, 0 }, { "o_mast", -528, 128, 64, 0, 270, 0 }, { "o_mast", -528, -128, 64, 0, 270, 0 }, { "o_leg2", -272, 128, -64, 0, 90, 0 },
	{ "o_leg2", -272, -128, -64, 0, 90, 0 }, { "o_leg2", -800, 64, -64, 0, 90, 0 }, { "o_leg2", -800, -64, -64, 0, 90, 0 }, { "o_crate", -672, 64, -55, 270, 270, 0 },
	{ "o_crate", -672, -64, -55, 270, 270, 0 }, { "o_tank", -800, 64, -55, 270, 270, 0 }, { "o_tank", -800, -64, -55, 270, 270, 0 },
} })

-- A glass-domed hub in the middle: the bridge ahead of it, the laboratory wing to the left, the sick bay to the right,
-- the ramp behind. Each wing ends in two engines.
--   engine  servers/N    window/N   plants/NE
--   engine  generator/S  door/S     desk/SE
--           ramp    hub with dome      skylight corridor   bridge >
--   engine  bed/N        door/N     lockers/NE
--   engine  bed/S        sleep pods/S  bench/SE
SpaceGrid.RegisterSet("ship_lantern", { name = "Lantern science ship", order = 70, ship = true, parts = {
	{ "r_bridge", 0, 0, 0, 0 }, { "ms_wall", -200, 0, 0, 0 }, { "m_skylight", -272, 0, 0, 0 }, { "m_hub", -592, 0, 0, 0 },
	{ "m_rampcap", -856, 0, 0, 180 }, { "ms_wall", -592, 264, 0, 90 }, { "ms_wall", -592, -264, 0, 270 }, { "r_door", -592, 336, 0, 0 },
	{ "r_door", -592, -336, 0, 180 }, { "r_corner_desk", -464, 336, 0, 90 }, { "r_corner_rack", -464, -336, 0, 180 }, { "r_generator", -720, 336, 0, 0 },
	{ "r_medbed", -720, -336, 0, 180 }, { "r_window", -592, 464, 0, 180 }, { "r_cryo", -592, -464, 0, 0 }, { "r_corner_plant", -464, 464, 0, 180 },
	{ "r_corner_seat", -464, -464, 0, 90 }, { "r_servers", -720, 464, 0, 180 }, { "r_medbed", -720, -464, 0, 0 }, { "s_engine", -848, 336, 0, 180 },
	{ "s_engine", -848, -336, 0, 180 }, { "s_engine", -848, 464, 0, 180 }, { "s_engine", -848, -464, 0, 180 }, { "o_solar", -464, 528, 0, 90 },
	{ "o_solar", -464, -528, 0, 270 }, { "o_dish", -592, 336, 64, 0, 270, 0 }, { "o_dish", -592, -336, 64, 0, 270, 0 }, { "o_truss3", -400, 464, 0, 0 },
	{ "o_truss3", -400, -464, 0, 0 }, { "o_radome", 112, 464, 0, 0 }, { "o_radome", 112, -464, 0, 0 }, { "o_navlight", -720, 528, 0, 90 },
	{ "o_navlight", -720, -528, 0, 270 }, { "o_mast2", -128, 0, 64, 0, 270, 0 }, { "o_leg", -464, 464, -64, 0, 90, 0 }, { "o_leg", -464, -464, -64, 0, 90, 0 },
	{ "o_leg", -720, 464, -64, 0, 90, 0 }, { "o_leg", -720, -464, -64, 0, 90, 0 }, { "o_leg", 64, 64, -64, 0, 90, 0 }, { "o_leg", 64, -64, -64, 0, 90, 0 },
} })

-- Two decks. Upper deck: the bridge ahead, the mess behind it. Lower deck: the quarters. Both open into the engine room, two decks
-- high, with the reactor column in its middle, stairs and galleries on both walls; behind its door the hangar with the cargo ramp.
--   upper deck:                              galley/N   bench/NE
--                                            window/W   door/E     bridge >
--                                            sofa/S     desk/SE
--   lower deck and the engine room (2 decks):
--                          corner/NW  stairs/N   gallery/N     bunks/N    lockers/NE
--   ramp  hangar  hangar   door/W     reactor    tall window/E window/W   window/E
--                          corner/SW  stairs/S   gallery/S     bunks/S    wash/SE
SpaceGrid.RegisterSet("ship_wayfarer", { name = "Wayfarer explorer", order = 80, ship = true, parts = {
	{ "r_bridge", 0, 0, 0, 0 }, { "r_door", -256, 0, 0, 90 }, { "r_corner_seat", -256, 128, 0, 180 }, { "r_corner_desk", -256, -128, 0, 90 },
	{ "r_window", -384, 0, 0, 270 }, { "r_galley", -384, 128, 0, 180 }, { "r_sofa", -384, -128, 0, 0 }, { "r_window", -256, 0, -128, 90 },
	{ "r_corner_rack", -256, 128, -128, 180 }, { "r_corner_plant", -256, -128, -128, 90 }, { "r_window", -384, 0, -128, 270 }, { "r_bunk", -384, 128, -128, 180 },
	{ "r_bunk", -384, -128, -128, 0 }, { "r2_window", -512, 0, -128, 90 }, { "r2_gallery", -512, 128, -128, 180 }, { "r2_gallery", -512, -128, -128, 0 },
	{ "r2_reactor", -640, 0, -128, 0 }, { "r2_stairs", -640, 128, -128, 180 }, { "r2_stairs", -640, -128, -128, 0 }, { "r2_door", -768, 0, -128, 270 },
	{ "r2_corner", -768, 128, -128, 270 }, { "r2_corner", -768, -128, -128, 0 }, { "ls_wall", -840, 0, -128, 0 }, { "l_window2", -976, 0, -128, 0 },
	{ "l_straight2", -1232, 0, -128, 0 }, { "l_rampcap", -1368, 0, -128, 180 }, { "o_pylon_m", -1168, 128, 0, 90 }, { "o_pylon_m", -1168, -128, 0, 270 },
	{ "o_nacelle_m", -1168, 384, 256, 90, 0, 180 }, { "o_nacelle_m", -1168, -384, 256, 270 }, { "o_tower", -640, 0, 64, 0, 270, 0 }, { "o_radiator", -768, 128, 64, 270, 270, 0 },
	{ "o_radiator", -768, -128, 64, 270, 270, 0 }, { "o_dish", -384, 0, 64, 0, 270, 0 }, { "o_slope", -192, 128, -128, 0, 0, 90 }, { "o_slope", -192, -128, -128, 0, 0, 90 },
	{ "o_thruster", -640, 192, 0, 90 }, { "o_thruster", -640, -192, 0, 270 }, { "o_navlight", -256, 192, 0, 90 }, { "o_navlight", -256, -192, 0, 270 },
	{ "o_mast2", -912, 0, 64, 0, 270, 0 }, { "o_leg2", -256, 128, -192, 0, 90, 0 }, { "o_leg2", -256, -128, -192, 0, 90, 0 }, { "o_leg2", -1296, 64, -192, 0, 90, 0 },
	{ "o_leg2", -1296, -64, -192, 0, 90, 0 }, { "o_crate", -912, 64, -183, 270, 270, 0 }, { "o_crate", -912, -64, -183, 270, 270, 0 }, { "o_tank", -1168, 64, -183, 270, 270, 0 },
	{ "o_tank", -1168, -64, -183, 270, 270, 0 }, { "o_navlight", -1296, 128, -128, 90 }, { "o_navlight", -1296, -128, -128, 270 },
} })

-- A carrier: small ships fly in through the force field at the stern and land on the pad of the long hangar. Broad stairs lead up
-- from the hangar to the hall behind the bridge. Under the bridge two decks - engineering below, the crew deck above - joined to
-- the hall by a lift on either side. An engine gondola with a tank room on each flank of the stern.
--   side view:                                  hall   bridge >
--                                      stairs   crew deck
--   gate  lane  pad  landing guide  stairs      engineering
--   the two decks under the bridge (the nose to the right; L = lift):
--     engineering:  L bench/W  tanks/N      corner/NE       crew:  L galley/W  bunks/N   bench/NE
--                   x (ramp)   core         pipes/E                lockers/W   dining    window/E
--                   x (ramp)   core         switches/E             bed/W       map table window/E
--                   L rack/W   generator/S  corner/SE              L wash/W    bunks/S   desk/SE
SpaceGrid.RegisterSet("ship_haven", { name = "Haven carrier", order = 90, ship = true, parts = {
	{ "xl_bridge", 0, 0, 0, 0 }, { "xl_straight", -128, 0, 0, 0 }, { "xl_stairs", -320, 0, -128, 0 }, { "xl_stairs", -576, 0, -256, 0 },
	{ "xl_guide", -960, 0, -256, 0 }, { "xl_pad", -1472, 0, -256, 0 }, { "xl_guide_lane", -1856, 0, -256, 0 }, { "xl_gate", -2016, 0, -256, 0 },
	{ "r_corner", 128, 192, -256, 180 }, { "r_corner", 128, -192, -256, 90 }, { "r_pipes", 128, 64, -256, 90 }, { "r_breakers", 128, -64, -256, 90 },
	{ "r_tanks", 0, 192, -256, 180 }, { "r_generator", 0, -192, -256, 0 }, { "r_core", 0, 64, -256, 0 }, { "r_core", 0, -64, -256, 0 },
	{ "r_bench", -128, 192, -256, 270 }, { "r_rack", -128, -192, -256, 270 }, { "r_centre", -128, 64, -256, 0 }, { "r_centre", -128, -64, -256, 0 },
	{ "s_rampcap", -200, 64, -256, 180 }, { "s_rampcap", -200, -64, -256, 180 }, { "r_corner_seat", 128, 192, -128, 180 }, { "r_corner_desk", 128, -192, -128, 90 },
	{ "r_window", 128, 64, -128, 90 }, { "r_window", 128, -64, -128, 90 }, { "r_bunk", 0, 192, -128, 180 }, { "r_bunk", 0, -192, -128, 0 },
	{ "r_dining", 0, 64, -128, 0 }, { "r_table", 0, -64, -128, 0 }, { "r_galley", -128, 192, -128, 270 }, { "r_wash", -128, -192, -128, 270 },
	{ "r_locker", -128, 64, -128, 270 }, { "r_medbed", -128, -64, -128, 270 }, { "s_lift_base", -128, 320, -256, 270 }, { "s_lift_base", -128, -320, -256, 90 },
	{ "s_lift", -128, 320, -128, 270 }, { "s_lift", -128, -320, -128, 90 }, { "s_lift_top", -128, 320, 0, 270 }, { "s_lift_top", -128, -320, 0, 90 },
	{ "l_tee", -1856, 384, -256, 180 }, { "l_tee", -1856, -384, -256, 0 }, { "l_engine2", -2048, 384, -256, 180 }, { "l_engine2", -2048, -384, -256, 180 },
	{ "l_nose", -1664, 384, -256, 0 }, { "l_nose", -1664, -384, -256, 0 }, { "o_tank", -1920, 448, -311, 90, 270, 0 }, { "o_tank", -1920, -448, -311, 270, 270, 0 },
	{ "o_tank", -1792, 448, -311, 90, 270, 0 }, { "o_tank", -1792, -448, -311, 270, 270, 0 }, { "o_turret_l", -832, 192, -64, 0, 270, 0 }, { "o_turret_l", -832, -192, -64, 0, 270, 0 },
	{ "o_turret_l", -1600, 192, -64, 0, 270, 0 }, { "o_turret_l", -1600, -192, -64, 0, 270, 0 }, { "o_pd", -1216, 192, -64, 0, 270, 0 }, { "o_pd", -1216, -192, -64, 0, 270, 0 },
	{ "o_shield", -1216, 64, -64, 0, 270, 0 }, { "o_shield", -1216, -64, -64, 0, 270, 0 }, { "o_missiles", -1792, 192, -64, 0, 270, 0 }, { "o_missiles", -1792, -192, -64, 0, 270, 0 },
	{ "o_radiator", -1856, 448, -64, 270, 270, 0 }, { "o_radiator", -1856, -448, -64, 270, 270, 0 }, { "o_thruster", -1856, 512, -128, 90 }, { "o_thruster", -1856, -512, -128, 270 },
	{ "o_mast2", -128, 192, 192, 0, 270, 0 }, { "o_mast2", -128, -192, 192, 0, 270, 0 }, { "o_tower", -128, 64, 192, 0, 270, 0 }, { "o_tower", -128, -64, 192, 0, 270, 0 },
	{ "o_lamp", -1920, 192, -320, 0, 90, 0 }, { "o_lamp", -1920, -192, -320, 0, 90, 0 }, { "o_radome", -768, 0, -64, 0, 270, 0 }, { "o_crate", -832, 192, -311, 270, 270, 0 },
	{ "o_crate", -832, -192, -311, 270, 270, 0 }, { "o_crate", -960, 192, -311, 270, 270, 0 }, { "o_crate", -960, -192, -311, 270, 270, 0 }, { "o_tank", -1088, 192, -311, 270, 270, 0 },
	{ "o_tank", -1088, -192, -311, 270, 270, 0 }, { "o_navlight", 128, 256, -128, 90 }, { "o_navlight", 128, -256, -128, 270 }, { "o_nameplate_l", -1216, 256, -256, 90 },
	{ "o_nameplate_l", -1216, -256, -256, 270 }, { "o_navlight", -1920, 512, -256, 90 }, { "o_navlight", -1920, -512, -256, 270 }, { "o_leg", 128, 192, -320, 0, 90, 0 },
	{ "o_leg", 128, -192, -320, 0, 90, 0 }, { "o_leg", -832, 192, -320, 0, 90, 0 }, { "o_leg", -832, -192, -320, 0, 90, 0 }, { "o_leg", -1600, 192, -320, 0, 90, 0 },
	{ "o_leg", -1600, -192, -320, 0, 90, 0 }, { "o_leg", -1920, 448, -320, 0, 90, 0 }, { "o_leg", -1920, -448, -320, 0, 90, 0 },
} })

-- A small cockpit head, raised and far ahead on a sloping neck; behind it a fat body: the cargo bay below, with a round glass bow
-- under the neck and a ramp on either side, and the crew deck on top of it - a corridor down the middle, galley and benches on
-- one side, bunks on the other, the generators at the back. A lift on either side joins bay and deck. Behind the bay the engine
-- room and one big engine; an engine pod on a short arm on either side.
--   crew deck (the cargo bay lies under it):
--   locker corner  generator  LIFT  bench   galley  seat corner
--   window  ======== corridor ====================  -- neck, sloping up --  cockpit >
--   corner         generator  LIFT  bunks   bunks   desk corner
--   below:  big engine | engine room | cargo bay, three halls long, ramps at the sides | round bow
SpaceGrid.RegisterSet("ship_drifter", { name = "Drifter transport", order = 95, ship = true, parts = {
	{ "s_cockpit", 0, 0, 0, 0 }, { "s_window2", -192, 0, 0, 0 }, { "s_ramp", -448, 0, -128, 0 }, { "sm_adapter", -608, 0, -128, 0 },
	{ "m_straight4", -896, 0, -128, 0 }, { "m_straight2", -1280, 0, -128, 0 }, { "m_endwin", -1416, 0, -128, 180 }, { "r_corner_seat", -704, 192, -128, 180 },
	{ "r_corner_desk", -704, -192, -128, 90 }, { "r_galley", -832, 192, -128, 180 }, { "r_bunk", -832, -192, -128, 0 }, { "r_sofa", -960, 192, -128, 180 },
	{ "r_bunk", -960, -192, -128, 0 }, { "r_centre", -1088, 192, -128, 0 }, { "r_centre", -1088, -192, -128, 0 }, { "r_generator", -1216, 192, -128, 180 },
	{ "r_generator", -1216, -192, -128, 0 }, { "r_corner_rack", -1344, 192, -128, 270 }, { "r_corner", -1344, -192, -128, 0 }, { "xl_straight2", -768, 0, -384, 0 },
	{ "xl_straight2", -1024, 0, -384, 0 }, { "xl_window2", -1280, 0, -384, 0 }, { "xl_roundend", -640, 0, -384, 0 }, { "m_rampcap", -768, 264, -384, 90 },
	{ "m_rampcap", -768, -264, -384, 270 }, { "xll_wall", -1416, 0, -384, 180 }, { "l_straight2", -1552, 0, -384, 0 }, { "l_engine", -1744, 0, -384, 180 },
	{ "s_lift_base", -1088, 320, -384, 270 }, { "s_lift_base", -1088, -320, -384, 90 }, { "s_lift", -1088, 320, -256, 180 }, { "s_lift", -1088, -320, -256, 180 },
	{ "s_endwin", -1160, 320, -256, 180 }, { "s_endwin", -1160, -320, -256, 180 }, { "s_lift_top", -1088, 320, -128, 270 }, { "s_lift_top", -1088, -320, -128, 90 },
	{ "o_truss", -832, 256, -128, 90 }, { "o_truss", -832, -256, -128, 270 }, { "o_nacelle_m", -832, 384, -128, 90, 0, 180 }, { "o_nacelle_m", -832, -384, -128, 270 },
	{ "o_slope", -640, 192, -128, 0, 0, 270 }, { "o_slope", -640, -192, -128, 0, 0, 270 }, { "o_slope", -704, 192, -64, 180, 270, 0 }, { "o_slope", -704, -192, -64, 0, 270, 0 },
	{ "o_slope", -832, 192, -64, 180, 270, 0 }, { "o_slope", -832, -192, -64, 0, 270, 0 }, { "o_slope", -960, 192, -64, 180, 270, 0 }, { "o_slope", -960, -192, -64, 0, 270, 0 },
	{ "o_slope", -1088, 192, -64, 180, 270, 0 }, { "o_slope", -1088, -192, -64, 0, 270, 0 }, { "o_slope", -1216, 192, -64, 180, 270, 0 }, { "o_slope", -1216, -192, -64, 0, 270, 0 },
	{ "o_slope", -1344, 192, -64, 180, 270, 0 }, { "o_slope", -1344, -192, -64, 0, 270, 0 }, { "o_leg", -704, 192, -448, 0, 90, 0 }, { "o_leg", -704, -192, -448, 0, 90, 0 },
	{ "o_leg", -1344, 192, -448, 0, 90, 0 }, { "o_leg", -1344, -192, -448, 0, 90, 0 }, { "o_dish", -960, 0, -64, 0, 270, 0 }, { "o_radiator", -1488, 64, -192, 270, 270, 0 },
	{ "o_radiator", -1488, -64, -192, 270, 270, 0 }, { "o_crate", -960, 128, -439, 0, 270, 0 }, { "o_crate", -960, -128, -439, 0, 270, 0 }, { "o_crate", -1216, 128, -439, 0, 270, 0 },
	{ "o_crate", -1216, -128, -439, 0, 270, 0 }, { "o_tank", -1552, 64, -439, 270, 270, 0 }, { "o_tank", -1552, -64, -439, 270, 270, 0 },
} })

-- A long slim hull between curved blades that sweep forward round it. Ahead the command deck: the bridge front and a pointed pod
-- on either side - navigation and consoles, a bunk room on the left, the sick bay on the right, a ramp down from each pod. Behind
-- them only the corridor spine, slim to the engines at its end.
--   .                              tail  generator  bunks  ramp  console  nav      nose
--   engine  ====== spine ================ corridor ============================  bridge >
--   .                              tail  generator  bed    ramp  bed      console  nose
--   (the great blades stand on the spine near the engine, the small ones on the pods)
SpaceGrid.RegisterSet("ship_crescent", { name = "Crescent cruiser", order = 100, ship = true, parts = {
	{ "m_cockpit", 0, 0, 0, 0 }, { "m_straight4", -320, 0, 0, 0 }, { "m_straight2", -704, 0, 0, 0 }, { "m_window2", -960, 0, 0, 0 },
	{ "m_straight2", -1216, 0, 0, 0 }, { "m_straight4", -1600, 0, 0, 0 }, { "m_engine2", -1920, 0, 0, 180 }, { "r_nav", -128, 192, 0, 180 },
	{ "r_console", -128, -192, 0, 0 }, { "r_console", -256, 192, 0, 180 }, { "r_medbed", -256, -192, 0, 0 }, { "r_centre", -384, 192, 0, 0 },
	{ "r_centre", -384, -192, 0, 0 }, { "r_bunk", -512, 192, 0, 180 }, { "r_medbed", -512, -192, 0, 0 }, { "r_generator", -640, 192, 0, 180 },
	{ "r_generator", -640, -192, 0, 0 }, { "s_nose", 0, 192, 0, 0 }, { "s_nose", 0, -192, 0, 0 }, { "s_tail", -768, 192, 0, 180 },
	{ "s_tail", -768, -192, 0, 180 }, { "s_rampcap", -384, 264, 0, 90 }, { "s_rampcap", -384, -264, 0, 270 }, { "o_blade_l", -1792, 128, 0, 90, 0, 180 },
	{ "o_blade_l", -1792, -128, 0, 270 }, { "o_blade", -256, 256, 0, 90, 0, 180 }, { "o_blade", -256, -256, 0, 270 }, { "o_blade", -1792, 0, 64, 270, 270, 0 },
	{ "o_nacelle", -1664, 64, 64, 270, 270, 0 }, { "o_nacelle", -1664, -64, 64, 270, 270, 0 }, { "o_slope", -128, 64, 64, 180, 270, 0 }, { "o_slope", -128, -64, 64, 0, 270, 0 },
	{ "o_slope", -256, 64, 64, 180, 270, 0 }, { "o_slope", -256, -64, 64, 0, 270, 0 }, { "o_slope", -384, 64, 64, 180, 270, 0 }, { "o_slope", -384, -64, 64, 0, 270, 0 },
	{ "o_slope", -512, 64, 64, 180, 270, 0 }, { "o_slope", -512, -64, 64, 0, 270, 0 }, { "o_slope", -640, 64, 64, 180, 270, 0 }, { "o_slope", -640, -64, 64, 0, 270, 0 },
	{ "o_slope", -768, 64, 64, 180, 270, 0 }, { "o_slope", -768, -64, 64, 0, 270, 0 }, { "o_slope", -896, 64, 64, 180, 270, 0 }, { "o_slope", -896, -64, 64, 0, 270, 0 },
	{ "o_slope", -1024, 64, 64, 180, 270, 0 }, { "o_slope", -1024, -64, 64, 0, 270, 0 }, { "o_slope", -1152, 64, 64, 180, 270, 0 }, { "o_slope", -1152, -64, 64, 0, 270, 0 },
	{ "o_slope", -1280, 64, 64, 180, 270, 0 }, { "o_slope", -1280, -64, 64, 0, 270, 0 }, { "o_turret", -384, 192, 64, 0, 270, 0 }, { "o_turret", -384, -192, 64, 0, 270, 0 },
	{ "o_crate", -1408, 64, -55, 270, 270, 0 }, { "o_crate", -1408, -64, -55, 270, 270, 0 }, { "o_tank", -1536, 64, -55, 270, 270, 0 }, { "o_tank", -1536, -64, -55, 270, 270, 0 },
	{ "o_leg", -128, 192, -64, 0, 90, 0 }, { "o_leg", -128, -192, -64, 0, 90, 0 }, { "o_leg", -640, 192, -64, 0, 90, 0 }, { "o_leg", -640, -192, -64, 0, 90, 0 },
	{ "o_leg", -1664, 64, -64, 0, 90, 0 }, { "o_leg", -1664, -64, -64, 0, 90, 0 },
} })
