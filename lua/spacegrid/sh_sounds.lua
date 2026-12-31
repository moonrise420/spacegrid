--
--
--
--
SpaceGrid.Sounds = {
	-- one set for each kind of door: first = with the first movement (bolts), open / close = the movement,
	-- stop = when it has come to rest, hiss = air (airlock)
	door = {
		slide = { open = "doors/doormove2.wav", close = "doors/doormove2.wav" },            -- as Spacebuild's sliding doors
		slide_wide = { open = "doors/doormove3.wav", close = "doors/doormove3.wav" },
		quad = { first = "doors/metal_stop1.wav", open = "doors/heavy_metal_move1.wav", close = "doors/heavy_metal_move1.wav" },
		-- for the kinds to come
		hatch = { open = "doors/door_metal_medium_open1.wav", close = "doors/door_metal_medium_close1.wav" },
		gate = { open = "doors/garage_move1.wav", close = "doors/garage_move1.wav", stop = "doors/garage_stop1.wav" },
		gate2 = { open = "doors/drawbridge_move1.wav", close = "doors/drawbridge_move1.wav", stop = "doors/drawbridge_stop1.wav" },
		gate3 = { open = "ambient/machines/floodgate_move_short1.wav", close = "ambient/machines/floodgate_move_short1.wav", stop = "ambient/machines/floodgate_stop1.wav" },
		airlock = { open = "doors/door_metal_large_open1.wav", close = "doors/door_metal_large_chamber_close1.wav", hiss = "ambient/gas/steam2.wav" },
		fold = { open = "ambient/machines/wall_ambient1.wav", close = "ambient/machines/wall_ambient1.wav" },
		-- swinging door: nothing chosen
	},
	lock = "buttons/lever7.wav",          -- locking and unlocking a door
	denied = "buttons/button8.wav",       -- Use by someone who may not
	field = {
		on = "ambient/levels/citadel/zapper_warmup1.wav",
		off = "ambient/levels/citadel/weapon_disintegrate1.wav",
		hum = "ambient/levels/citadel/field_loop1.wav",      -- a loop, while the field is on
		hit = "ambient/energy/weld1.wav",                    -- something is thrown back
	},
	tool = {
		place = "physics/metal/metal_solid_impact_hard1.wav",
		take = "doors/vent_open2.wav",
		join = "doors/drawbridge_stop1.wav",
		cut = "doors/vent_open1.wav",
		-- the paint tool and window (sh_paint.lua): paint = one part, paint_ship = the whole ship, paint_default = back
		-- to the kit's look, paint_take = a part's paint taken. Picked on the paint sound board; none picked = silence.
		-- (game sounds; a table { file, volume, pitch } plays a sound softer, louder or higher than its file)
		paint = { "player/sprayer.wav", 0.3 },   -- (softer: it is heard often)
		paint_ship = "ambient/gas/steam2.wav",
		paint_default = "ambient/water/water_spray3.wav",
		paint_take = "buttons/blip1.wav",
	},
	-- quiet loops heard standing next to a piece (cl_hum.lua). Sleep pods and the ship's own background: nothing chosen.
	hum = {
		machine = "ambient/machines/lab_loop1.wav",
		column = "ambient/levels/labs/machine_ring_resonance_loop1.wav",
		fan = "ambient/machines/city_ventpump_loop1.wav",
		desk = "ambient/machines/combine_terminal_idle1.wav",
	},
	-- light: the light switch and a floodlight, by hand; gear: the legs come out / fold in
	light = "buttons/button1.wav",
	lift = { move = "plats/elevator_move_loop1.wav", stop = "plats/elevator_stop1.wav" },
	gear = { out = "npc/turret_floor/deploy.wav", back = "npc/turret_floor/retract.wav" },
	-- (the hull breach was picked again on the new parts board: breach below)
	alarm = "ambient/alarms/combine_bank_alarm_loop4.wav",
	-- the guns (spacegrid_weapon.lua, sh_weapons.lua), picked on the gun sound board: fire = a shot (fire2: every
	-- second shot, the other barrel), hit = where it hits, charged = ready again, turn = a loop while it turns
	weapons = {
		spacegrid_gun_pulse = { fire = "weapons/airboat/airboat_gun_energy1.wav", fire2 = "weapons/airboat/airboat_gun_energy2.wav",
			hit = "weapons/stunstick/stunstick_impact1.wav" },
		spacegrid_gun_twin = { fire = "npc/strider/strider_minigun.wav", hit = "physics/metal/metal_solid_impact_bullet1.wav" },
		spacegrid_gun_rail = { fire = "npc/strider/fire.wav", hit = "weapons/mortar/mortar_explode1.wav",
			charged = "weapons/physcannon/physcannon_charge.wav" },
		-- the new weapons, picked on the second gun board. Their hits were not on that board: each takes the hit of the gun
		-- of its family picked on the first board
		spacegrid_gun_pulse_s = { fire = "weapons/airboat/airboat_gun_energy1.wav", hit = "weapons/stunstick/stunstick_impact1.wav" },
		spacegrid_gun_pulse_l = { fire = "weapons/airboat/airboat_gun_energy2.wav", hit = "weapons/stunstick/stunstick_impact1.wav" },
		spacegrid_gun_railbat = { fire = "npc/strider/fire.wav", hit = "weapons/mortar/mortar_explode1.wav" },
		spacegrid_gun_pd = { fire = "npc/turret_floor/shoot1.wav", fire2 = "npc/turret_floor/shoot3.wav",
			hit = "physics/metal/metal_solid_impact_bullet1.wav", spin = "ambient/machines/spin_loop.wav", found = "npc/turret_floor/active.wav" },
		spacegrid_missile_rack = { hatch = "plats/hall_elev_door.wav", fire = "weapons/rpg/rocketfire1.wav", fly = "weapons/rpg/rocket1.wav",
			hit = "ambient/explosions/explode_8.wav" },
		spacegrid_lance = { charge = "weapons/cguard/charging.wav", fire = "weapons/mortar/mortar_explode3.wav",
			hit = "weapons/physcannon/energy_disintegrate4.wav" },
		spacegrid_harpoon = { fire = "weapons/crossbow/fire1.wav", grab = "weapons/crossbow/hit1.wav", reel = "plats/elevator_move_loop1.wav",
			release = "buttons/lever7.wav" },
		spacegrid_boarding = { out = "ambient/machines/catapult_throw.wav", grab = "doors/drawbridge_stop1.wav", seal = "ambient/gas/steam2.wav",
			back = "doors/garage_move1.wav" },
		-- picked on the new parts board. charge and fly are loops
		spacegrid_phasetube = { charge = "weapons/gauss/chargeloop.wav", fire = "npc/strider/fire.wav",
			loaded = "weapons/ar2/ar2_reload_push.wav", fly = "ambient/levels/citadel/zapper_ambient_loop1.wav",
			phase = "weapons/physcannon/energy_disintegrate4.wav", hit = "weapons/mortar/mortar_explode1.wav" },
		spacegrid_minelayer = { door = "plats/hall_elev_door.wav", drop = "ambient/machines/catapult_throw.wav",
			armed = "npc/roller/mine/rmine_blip3.wav", hit = { "ambient/explosions/explode_8.wav", "ambient/explosions/explode_1.wav" } },
	},
	-- the other new parts, same board. A list of several files = one of them at random each time; the entries
	-- named loop are loops, kept running while it lasts
	breach = {
		tear = { "physics/metal/metal_box_break1.wav", "ambient/explosions/explode_7.wav" },
		air_loop = "ambient/gas/cannister_loop.wav",
		spark = { "ambient/energy/spark1.wav", "ambient/energy/spark5.wav" },
		weld_loop = { "ambient/machines/electric_machine.wav", "ambient/energy/electric_loop.wav" },
		patched = "doors/heavy_metal_stop1.wav",
	},
	pod = {
		board = "ambient/levels/citadel/pod_close1.wav",
		ready = "buttons/button17.wav",
		claws = "doors/doormove3.wav",
		launch = "ambient/levels/labs/teleport_postblast_thunder1.wav",
		drive_loop = "ambient/levels/labs/machine_moving_loop4.wav",
		slabs = "plats/crane/vertical_stop.wav",
		brake_loop = "weapons/flaregun/burn.wav",
		land = "physics/metal/metal_large_debris2.wav",
		clamp = "plats/railstop1.wav",
	},
	landguide = {
		start = "ambient/machines/spinup.wav",
		take = { "ambient/levels/citadel/zapper_warmup1.wav", "ambient/machines/teleport4.wav" },
		hum_loop = { "ambient/levels/citadel/field_loop1.wav", "ambient/machines/combine_shield_loop3.wav" },
		touchdown = "plats/platstop1.wav",
		free = "ambient/machines/spindown.wav",
	},
	shieldmod = {
		up = "ambient/levels/citadel/zapper_warmup1.wav",
		off = "ambient/machines/spindown.wav",
		collapse = "ambient/levels/labs/electric_explosion4.wav",
		hit = "weapons/physcannon/energy_bounce1.wav",
		no_power = "buttons/combine_button_locked.wav",
		ring_loop = "ambient/levels/labs/machine_ring_resonance_loop1.wav",
	},
	gun_turn = "vehicles/tank_turret_loop1.wav",
	-- the working parts (sound board): an entry missing here is silent. pad: send, arrive, deny; clamp: grab,
	-- pull_loop, hold, free; yard: work, hole, done; crew: med, galley, armoury, cryo, cryo_out;
	-- energy: low, empty, back
	pad = {
		send = "ambient/machines/teleport1.wav",
		arrive = "ambient/machines/teleport4.wav",
		deny = "buttons/combine_button_locked.wav",
	},
	clamp = {
		grab = "doors/drawbridge_stop1.wav",
		pull_loop = "doors/heavy_metal_move1.wav",           -- (no loop of its own: started again as long as it pulls)
		hold = "doors/door_metal_large_chamber_close1.wav",
		free = "ambient/levels/citadel/pod_open1.wav",
	},
	yard = {
		work = "ambient/energy/spark1.wav",
		hole = "plats/hall_elev_door.wav",
		done = "buttons/button14.wav",
	},
	crew = {
		med = "items/medcharge4.wav",                        -- (loops: played for a moment only, SpaceGrid.PlayFor)
		galley = "npc/barnacle/barnacle_gulp1.wav",
		armoury = "items/ammo_pickup.wav",
		cryo = "ambient/levels/citadel/pod_close1.wav",
		cryo_out = "ambient/levels/citadel/pod_open1.wav",
	},
	energy = {
		low = "npc/turret_floor/ping.wav",
		empty = "ambient/machines/thumper_shutdown1.wav",
		back = "ambient/machines/thumper_startup1.wav",
	},
}

-- an entry as file, volume, pitch: a list of files gives one of them at random, { file, volume, pitch } its own values
local function pick(snd, volume)
	if not istable(snd) then return snd, volume, 100 end
	if isstring(snd[2]) then return snd[math.random(#snd)], volume, 100 end
	return snd[1], snd[2] or volume, snd[3] or 100
end

-- play one of them on an entity, or at a place; no file = silence
function SpaceGrid.Play(where, snd, level, volume)
	if not snd then return end
	local pitch
	snd, volume, pitch = pick(snd, volume)
	if isvector(where) then
		sound.Play(snd, where, level or 70, pitch, volume or 0.6)
	elseif IsValid(where) then
		where:EmitSound(snd, level or 65, pitch, volume or 0.6)
	end
end

-- a file that loops by itself, played on an entity for secs seconds, then faded out
function SpaceGrid.PlayFor(ent, snd, secs, level, volume)
	if not snd or not IsValid(ent) then return end
	local file, vol, pitch = pick(snd, volume)
	local s = CreateSound(ent, file)
	s:SetSoundLevel(level or 65)
	s:PlayEx(vol or 0.6, pitch)
	timer.Simple(secs, function() if IsValid(ent) then s:FadeOut(0.3) end end)
end

-- a looping sound kept on an entity under `key`: on = start it (once), off = stop it; no file = silence.
-- (the entity's OnRemove stops it with SpaceGrid.Loop(ent, key))
function SpaceGrid.Loop(ent, key, snd, on, level, volume)
	local s = ent[key]
	if on then
		if s or not snd or not IsValid(ent) then return end
		local file, vol, pitch = pick(snd, volume)
		s = CreateSound(ent, file)
		s:SetSoundLevel(level or 65)
		s:PlayEx(vol or 0.5, pitch)
		ent[key] = s
	elseif s then
		s:Stop()
		ent[key] = nil
	end
end
