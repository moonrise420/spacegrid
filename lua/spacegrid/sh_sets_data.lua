-- SpaceGrid: the ready-made rooms (sh_sets.lua). Each line: part, x, y, z, turn. A cell is 128 wide; a wall stands on the
-- -y side of its cell when it is not turned (90 = +x side, 180 = +y side, 270 = -x side).
-- Checked by a build script (no holes, nothing in each other, every deck and seat can be walked to); the menu
-- pictures: The plans show the lower deck from above, +y at the top.

-- Bunks for eight on both walls, lockers and a store corner, a dining table in the middle beside the glass ceiling, a bench round the far corner and a wash place.
--   c/NW            bunk/N          bunk/N          locker/N        corner_rack/NE
--   d/W             skylight        dining          x               wash/E
--   c/SW            bunk/S          bunk/S          sofa/S          corner_seat/SE
SpaceGrid.RegisterSet("set_quarters", { name = "Crew quarters", order = 10, parts = {
	{ "r_corner", 0, 256, 0, 270 }, { "r_bunk", 128, 256, 0, 180 }, { "r_bunk", 256, 256, 0, 180 }, { "r_locker", 384, 256, 0, 180 },
	{ "r_corner_rack", 512, 256, 0, 180 }, { "r_door", 0, 128, 0, 270 }, { "r_skylight", 128, 128, 0, 0 }, { "r_dining", 256, 128, 0, 0 },
	{ "r_centre", 384, 128, 0, 0 }, { "r_wash", 512, 128, 0, 90 }, { "r_corner", 0, 0, 0, 0 }, { "r_bunk", 128, 0, 0, 0 },
	{ "r_bunk", 256, 0, 0, 0 }, { "r_sofa", 384, 0, 0, 0 }, { "r_corner_seat", 512, 0, 0, 90 },
} })

-- L-shaped: the sleeping corner with bed, wardrobe and wash place, the living arm with windows, bench, a small bar, plants and the desk in its corner; a glass dome where they meet.
--   corner_rack/NW   c/NE             .                .                .
--   bed/W            locker/E         .                .                .
--   wash/W           dome             w/N              w/N              corner_plant/NE
--   c/SW             d/S              sofa/S           bar/S            corner_desk/SE
SpaceGrid.RegisterSet("set_cabin", { name = "Captain's cabin", order = 20, parts = {
	{ "r_corner_rack", 0, 384, 0, 270 }, { "r_corner", 128, 384, 0, 180 }, { "r_bed", 0, 256, 0, 270 }, { "r_locker", 128, 256, 0, 90 },
	{ "r_wash", 0, 128, 0, 270 }, { "r_dome", 128, 128, 0, 0 }, { "r_window", 256, 128, 0, 180 }, { "r_window", 384, 128, 0, 180 },
	{ "r_corner_plant", 512, 128, 0, 180 }, { "r_corner", 0, 0, 0, 0 }, { "r_door", 128, 0, 0, 0 }, { "r_sofa", 256, 0, 0, 0 },
	{ "r_bar", 384, 0, 0, 0 }, { "r_corner_desk", 512, 0, 0, 90 },
} })

-- Galley and bar on the back wall with a store corner, a row of dining tables at the windows, benches round both corners; the way between the doorways stays free under a glass ceiling.
--   c/NW            galley/N        galley/N        bar/N           corner_rack/NE
--   d/W             x               skylight        x               d/E
--   sofa/W          dining          dining          dining          sofa/E
--   corner_seat/SW  w/S             w/S             w/S             corner_seat/SE
SpaceGrid.RegisterSet("set_mess", { name = "Mess with galley", order = 30, parts = {
	{ "r_corner", 0, 384, 0, 270 }, { "r_galley", 128, 384, 0, 180 }, { "r_galley", 256, 384, 0, 180 }, { "r_bar", 384, 384, 0, 180 },
	{ "r_corner_rack", 512, 384, 0, 180 }, { "r_door", 0, 256, 0, 270 }, { "r_centre", 128, 256, 0, 0 }, { "r_skylight", 256, 256, 0, 0 },
	{ "r_centre", 384, 256, 0, 0 }, { "r_door", 512, 256, 0, 90 }, { "r_sofa", 0, 128, 0, 270 }, { "r_dining", 128, 128, 0, 0 },
	{ "r_dining", 256, 128, 0, 0 }, { "r_dining", 384, 128, 0, 0 }, { "r_sofa", 512, 128, 0, 90 }, { "r_corner_seat", 0, 0, 0, 0 },
	{ "r_window", 128, 0, 0, 0 }, { "r_window", 256, 0, 0, 0 }, { "r_window", 384, 0, 0, 0 }, { "r_corner_seat", 512, 0, 0, 90 },
} })

-- A long room: panorama windows on one side with plants in both corners, benches on the other, tables and a small garden between, the bar at the far end.
--   corner_plant/NW  w/N              w/N              w/N              w/N              corner_plant/NE
--   d/W              table            garden           skylight         table            bar/E
--   c/SW             sofa/S           sofa/S           d/S              sofa/S           corner_seat/SE
SpaceGrid.RegisterSet("set_lounge", { name = "Lounge", order = 40, parts = {
	{ "r_corner_plant", 0, 256, 0, 270 }, { "r_window", 128, 256, 0, 180 }, { "r_window", 256, 256, 0, 180 }, { "r_window", 384, 256, 0, 180 },
	{ "r_window", 512, 256, 0, 180 }, { "r_corner_plant", 640, 256, 0, 180 }, { "r_door", 0, 128, 0, 270 }, { "r_table", 128, 128, 0, 0 },
	{ "r_garden", 256, 128, 0, 0 }, { "r_skylight", 384, 128, 0, 0 }, { "r_table", 512, 128, 0, 0 }, { "r_bar", 640, 128, 0, 90 },
	{ "r_corner", 0, 0, 0, 0 }, { "r_sofa", 128, 0, 0, 0 }, { "r_sofa", 256, 0, 0, 0 }, { "r_door", 384, 0, 0, 0 },
	{ "r_sofa", 512, 0, 0, 0 }, { "r_corner_seat", 640, 0, 0, 90 },
} })

-- Three treatment beds, two laboratory tables, a desk with screens, medicine lockers with a store corner, a wash place and a corner to wait in.
--   c/NW            medbed/N        medbed/N        corner_rack/NE
--   d/W             x               lab/N           wash/E
--   locker/W        lab/N           x               d/E
--   corner_seat/SW  medbed/S        console/S       c/SE
SpaceGrid.RegisterSet("set_medbay", { name = "Medical bay", order = 50, parts = {
	{ "r_corner", 0, 384, 0, 270 }, { "r_medbed", 128, 384, 0, 180 }, { "r_medbed", 256, 384, 0, 180 }, { "r_corner_rack", 384, 384, 0, 180 },
	{ "r_door", 0, 256, 0, 270 }, { "r_centre", 128, 256, 0, 0 }, { "r_lab", 256, 256, 0, 90 }, { "r_wash", 384, 256, 0, 90 },
	{ "r_locker", 0, 128, 0, 270 }, { "r_lab", 128, 128, 0, 90 }, { "r_centre", 256, 128, 0, 0 }, { "r_door", 384, 128, 0, 90 },
	{ "r_corner_seat", 0, 0, 0, 0 }, { "r_medbed", 128, 0, 0, 0 }, { "r_console", 256, 0, 0, 0 }, { "r_corner", 384, 0, 0, 90 },
} })

-- Two laboratory tables, specimen tubes, computer racks, a control desk and a workbench, a store corner and a writing corner; one corner is cut off.
--   corner_rack/NW  cryo/N          console/N       servers/N       c/NE
--   d/W             lab/N           x               lab/N           corner_desk/SE
--   c/SW            bench/S         d/S             c/SE            .
SpaceGrid.RegisterSet("set_lab", { name = "Laboratory", order = 60, parts = {
	{ "r_corner_rack", 0, 256, 0, 270 }, { "r_cryo", 128, 256, 0, 180 }, { "r_console", 256, 256, 0, 180 }, { "r_servers", 384, 256, 0, 180 },
	{ "r_corner", 512, 256, 0, 180 }, { "r_door", 0, 128, 0, 270 }, { "r_lab", 128, 128, 0, 90 }, { "r_centre", 256, 128, 0, 0 },
	{ "r_lab", 384, 128, 0, 90 }, { "r_corner_desk", 512, 128, 0, 90 }, { "r_corner", 0, 0, 0, 0 }, { "r_bench", 128, 0, 0, 0 },
	{ "r_door", 256, 0, 0, 0 }, { "r_corner", 384, 0, 0, 90 },
} })

-- In front the helm desk between two windows; behind it the captain, with the holo projector on one hand and the map table on the other; navigation left, a second desk right, seats for the watch at the back between the doorways. The helm desk, the side desk and the captain fly the ship.
--   c/NW            w/N             console/N       w/N             c/NE
--   nav/W           holo            captain/N       table           console/E
--   corner_desk/SW  d/S             seats/S         d/S             corner_desk/SE
SpaceGrid.RegisterSet("set_bridge", { name = "Command centre", order = 70, parts = {
	{ "r_corner", 0, 256, 0, 270 }, { "r_window", 128, 256, 0, 180 }, { "r_console", 256, 256, 0, 180 }, { "r_window", 384, 256, 0, 180 },
	{ "r_corner", 512, 256, 0, 180 }, { "r_nav", 0, 128, 0, 270 }, { "r_holo", 128, 128, 0, 0 }, { "r_captain", 256, 128, 0, 90 },
	{ "r_table", 384, 128, 0, 0 }, { "r_console", 512, 128, 0, 90 }, { "r_corner_desk", 0, 0, 0, 0 }, { "r_door", 128, 0, 0, 0 },
	{ "r_seats", 256, 0, 0, 0 }, { "r_door", 384, 0, 0, 0 }, { "r_corner_desk", 512, 0, 0, 90 },
} })

-- The holo projector between two map tables, the large screen at the head, seats along the walls and round both corners beside it.
--   corner_seat/NW  seats/N         screen/N        seats/N         corner_seat/NE
--   d/W             table           holo            table           d/E
--   c/SW            console/S       seats/S         console/S       c/SE
SpaceGrid.RegisterSet("set_warroom", { name = "War room", order = 80, parts = {
	{ "r_corner_seat", 0, 256, 0, 270 }, { "r_seats", 128, 256, 0, 180 }, { "r_screen", 256, 256, 0, 180 }, { "r_seats", 384, 256, 0, 180 },
	{ "r_corner_seat", 512, 256, 0, 180 }, { "r_door", 0, 128, 0, 270 }, { "r_table", 128, 128, 0, 0 }, { "r_holo", 256, 128, 0, 0 },
	{ "r_table", 384, 128, 0, 0 }, { "r_door", 512, 128, 0, 90 }, { "r_corner", 0, 0, 0, 0 }, { "r_console", 128, 0, 0, 0 },
	{ "r_seats", 256, 0, 0, 0 }, { "r_console", 384, 0, 0, 0 }, { "r_corner", 512, 0, 0, 90 },
} })

-- Weapon racks on the walls and back to back in the middle, the guard desk at the door, lockers, two store corners and a workbench.
--   corner_rack/NW  armoury/N       armoury/N       corner_rack/NE
--   locker/W        armoury/S       armoury/S       locker/E
--   d/W             armoury/N       armoury/N       bench/E
--   c/SW            desk/S          d/S             c/SE
SpaceGrid.RegisterSet("set_armoury", { name = "Armoury", order = 90, parts = {
	{ "r_corner_rack", 0, 384, 0, 270 }, { "r_armoury", 128, 384, 0, 180 }, { "r_armoury", 256, 384, 0, 180 }, { "r_corner_rack", 384, 384, 0, 180 },
	{ "r_locker", 0, 256, 0, 270 }, { "r_armoury", 128, 256, 0, 0 }, { "r_armoury", 256, 256, 0, 0 }, { "r_locker", 384, 256, 0, 90 },
	{ "r_door", 0, 128, 0, 270 }, { "r_armoury", 128, 128, 0, 180 }, { "r_armoury", 256, 128, 0, 180 }, { "r_bench", 384, 128, 0, 90 },
	{ "r_corner", 0, 0, 0, 0 }, { "r_desk", 128, 0, 0, 0 }, { "r_door", 256, 0, 0, 0 }, { "r_corner", 384, 0, 0, 90 },
} })

-- One guarded way in: the guard desk and its screens at the door with lockers and a bench in the corners, five holding cells along the aisle behind.
--   c/NW            brig/N          c/NE
--   brig/W          x               brig/E
--   brig/W          x               brig/E
--   desk/W          x               console/E
--   corner_rack/SW  d/S             corner_seat/SE
SpaceGrid.RegisterSet("set_brig", { name = "Prison block", order = 100, parts = {
	{ "r_corner", 0, 512, 0, 270 }, { "r_brig", 128, 512, 0, 180 }, { "r_corner", 256, 512, 0, 180 }, { "r_brig", 0, 384, 0, 270 },
	{ "r_centre", 128, 384, 0, 0 }, { "r_brig", 256, 384, 0, 90 }, { "r_brig", 0, 256, 0, 270 }, { "r_centre", 128, 256, 0, 0 },
	{ "r_brig", 256, 256, 0, 90 }, { "r_desk", 0, 128, 0, 270 }, { "r_centre", 128, 128, 0, 0 }, { "r_console", 256, 128, 0, 90 },
	{ "r_corner_rack", 0, 0, 0, 0 }, { "r_door", 128, 0, 0, 0 }, { "r_corner_seat", 256, 0, 0, 90 },
} })

-- The reactor column in a hall two decks high, machines and workbenches round it. At one end an upper deck: stairs along the wall lead up to it, a railing runs along its edge, a desk stands in its corner.
--   c/NW+corner_rack/NW        breakers/N+balcony_head/N  2stairs/N                  2bench/N                   2rack/N                    2corner/NE
--   generator/W+pipes/W        x+balcony/E                2x                         2reactor                   2x                         2door/E
--   c/SW+corner_desk/SW        d/S+balcony_end/E          2bench/S                   2console/S                 2locker/S                  2corner/SE
SpaceGrid.RegisterSet("set_engine", { name = "Engine room", order = 110, parts = {
	{ "r_corner", 0, 256, 0, 270 }, { "r_corner_rack", 0, 256, 128, 270 }, { "r_breakers", 128, 256, 0, 180 }, { "r_balcony_head", 128, 256, 128, 180 },
	{ "r2_stairs", 256, 256, 0, 180 }, { "r2_bench", 384, 256, 0, 180 }, { "r2_rack", 512, 256, 0, 180 }, { "r2_corner", 640, 256, 0, 180 },
	{ "r_generator", 0, 128, 0, 270 }, { "r_pipes", 0, 128, 128, 270 }, { "r_centre", 128, 128, 0, 0 }, { "r_balcony", 128, 128, 128, 90 },
	{ "r2_centre", 256, 128, 0, 0 }, { "r2_reactor", 384, 128, 0, 0 }, { "r2_centre", 512, 128, 0, 0 }, { "r2_door", 640, 128, 0, 90 },
	{ "r_corner", 0, 0, 0, 0 }, { "r_corner_desk", 0, 0, 128, 0 }, { "r_door", 128, 0, 0, 0 }, { "r_balcony_end", 128, 0, 128, 90 },
	{ "r2_bench", 256, 0, 0, 0 }, { "r2_console", 384, 0, 0, 0 }, { "r2_locker", 512, 0, 0, 0 }, { "r2_corner", 640, 0, 0, 90 },
} })

-- Racks all round, tanks at the far end, five stacks of cargo with free aisles from both wide doors, a desk for the cargo master in one corner.
--   c/NW            rack/N          rack/N          rack/N          rack/N          corner_rack/NE
--   door2/W         x               cargo           pillar          cargo           tanks/E
--   rack/W          cargo           x               cargo           cargo           tanks/E
--   corner_desk/SW  rack/S          door2/S         rack/S          rack/S          c/SE
SpaceGrid.RegisterSet("set_cargo", { name = "Cargo store", order = 120, parts = {
	{ "r_corner", 0, 384, 0, 270 }, { "r_rack", 128, 384, 0, 180 }, { "r_rack", 256, 384, 0, 180 }, { "r_rack", 384, 384, 0, 180 },
	{ "r_rack", 512, 384, 0, 180 }, { "r_corner_rack", 640, 384, 0, 180 }, { "r_door2", 0, 256, 0, 270 }, { "r_centre", 128, 256, 0, 0 },
	{ "r_cargo", 256, 256, 0, 0 }, { "r_pillar", 384, 256, 0, 0 }, { "r_cargo", 512, 256, 0, 0 }, { "r_tanks", 640, 256, 0, 90 },
	{ "r_rack", 0, 128, 0, 270 }, { "r_cargo", 128, 128, 0, 0 }, { "r_centre", 256, 128, 0, 0 }, { "r_cargo", 384, 128, 0, 0 },
	{ "r_cargo", 512, 128, 0, 0 }, { "r_tanks", 640, 128, 0, 90 }, { "r_corner_desk", 0, 0, 0, 0 }, { "r_rack", 128, 0, 0, 0 },
	{ "r_door2", 256, 0, 0, 0 }, { "r_rack", 384, 0, 0, 0 }, { "r_rack", 512, 0, 0, 0 }, { "r_corner", 640, 0, 0, 90 },
} })

-- L-shaped: workbenches, a parts rack, a store corner and tanks in the long arm, the machine block, the switch cabinets and a desk corner in the short one.
--   corner_rack/NW  bench/N         c/NE            .               .
--   rack/W          cargo           tanks/E         .               .
--   d/W             x               x               generator/N     c/NE
--   c/SW            bench/S         d/S             breakers/S      corner_desk/SE
SpaceGrid.RegisterSet("set_workshop", { name = "Workshop", order = 130, parts = {
	{ "r_corner_rack", 0, 384, 0, 270 }, { "r_bench", 128, 384, 0, 180 }, { "r_corner", 256, 384, 0, 180 }, { "r_rack", 0, 256, 0, 270 },
	{ "r_cargo", 128, 256, 0, 0 }, { "r_tanks", 256, 256, 0, 90 }, { "r_door", 0, 128, 0, 270 }, { "r_centre", 128, 128, 0, 0 },
	{ "r_centre", 256, 128, 0, 0 }, { "r_generator", 384, 128, 0, 180 }, { "r_corner", 512, 128, 0, 180 }, { "r_corner", 0, 0, 0, 0 },
	{ "r_bench", 128, 0, 0, 0 }, { "r_door", 256, 0, 0, 0 }, { "r_breakers", 384, 0, 0, 0 }, { "r_corner_desk", 512, 0, 0, 90 },
} })

-- Four rows of sleep pods, two of them back to back in the middle; a treatment bed with a store corner and the monitoring desk with a writing corner at the ends.
--   c/NW            cryo/N          cryo/N          cryo/N          corner_desk/NE
--   d/W             cryo/S          cryo/S          cryo/S          console/E
--   medbed/W        cryo/N          cryo/N          cryo/N          d/E
--   corner_rack/SW  cryo/S          cryo/S          cryo/S          c/SE
SpaceGrid.RegisterSet("set_cryo", { name = "Cryo ward", order = 140, parts = {
	{ "r_corner", 0, 384, 0, 270 }, { "r_cryo", 128, 384, 0, 180 }, { "r_cryo", 256, 384, 0, 180 }, { "r_cryo", 384, 384, 0, 180 },
	{ "r_corner_desk", 512, 384, 0, 180 }, { "r_door", 0, 256, 0, 270 }, { "r_cryo", 128, 256, 0, 0 }, { "r_cryo", 256, 256, 0, 0 },
	{ "r_cryo", 384, 256, 0, 0 }, { "r_console", 512, 256, 0, 90 }, { "r_medbed", 0, 128, 0, 270 }, { "r_cryo", 128, 128, 0, 180 },
	{ "r_cryo", 256, 128, 0, 180 }, { "r_cryo", 384, 128, 0, 180 }, { "r_door", 512, 128, 0, 90 }, { "r_corner_rack", 0, 0, 0, 0 },
	{ "r_cryo", 128, 0, 0, 0 }, { "r_cryo", 256, 0, 0, 0 }, { "r_cryo", 384, 0, 0, 0 }, { "r_corner", 512, 0, 0, 90 },
} })

-- Three transport pads in a row, the control desk opposite between the two doorways, machinery on the wall behind the pads, seats and a bench corner to wait, lockers.
--   corner_seat/NW  pipes/N         breakers/N      pipes/N         corner_rack/NE
--   seats/W         pad             pad             pad             locker/E
--   c/SW            d/S             console/S       d/S             c/SE
SpaceGrid.RegisterSet("set_transporter", { name = "Transporter room", order = 150, parts = {
	{ "r_corner_seat", 0, 256, 0, 270 }, { "r_pipes", 128, 256, 0, 180 }, { "r_breakers", 256, 256, 0, 180 }, { "r_pipes", 384, 256, 0, 180 },
	{ "r_corner_rack", 512, 256, 0, 180 }, { "r_seats", 0, 128, 0, 270 }, { "r_pad", 128, 128, 0, 0 }, { "r_pad", 256, 128, 0, 0 },
	{ "r_pad", 384, 128, 0, 0 }, { "r_locker", 512, 128, 0, 90 }, { "r_corner", 0, 0, 0, 0 }, { "r_door", 128, 0, 0, 0 },
	{ "r_console", 256, 0, 0, 0 }, { "r_door", 384, 0, 0, 0 }, { "r_corner", 512, 0, 0, 90 },
} })

-- Glass all round: windows on every wall, glass ceilings and the great dome (r_dome2, 2 x 2) over the middle; tables, two small gardens, plants in two corners, benches round the other two, two lit pillars.
--   corner_plant/NW  w/N              w/N              w/N              w/N              corner_plant/NE
--   w/W              skylight         garden           table            skylight         w/E
--   sofa/W           pillar           .                .                pillar           sofa/E
--   d/W              x                .                .                x                d/E
--   w/W              skylight         table            garden           skylight         w/E
--   corner_seat/SW   w/S              sofa/S           seats/S          w/S              corner_seat/SE
SpaceGrid.RegisterSet("set_observation", { name = "Observation dome", order = 160, parts = {
	{ "r_corner_plant", 0, 640, 0, 270 }, { "r_window", 128, 640, 0, 180 }, { "r_window", 256, 640, 0, 180 }, { "r_window", 384, 640, 0, 180 },
	{ "r_window", 512, 640, 0, 180 }, { "r_corner_plant", 640, 640, 0, 180 }, { "r_window", 0, 512, 0, 270 }, { "r_skylight", 128, 512, 0, 0 },
	{ "r_garden", 256, 512, 0, 0 }, { "r_table", 384, 512, 0, 0 }, { "r_skylight", 512, 512, 0, 0 }, { "r_window", 640, 512, 0, 90 },
	{ "r_sofa", 0, 384, 0, 270 }, { "r_pillar", 128, 384, 0, 0 }, { "r_pillar", 512, 384, 0, 0 }, { "r_sofa", 640, 384, 0, 90 },
	{ "r_door", 0, 256, 0, 270 }, { "r_centre", 128, 256, 0, 0 }, { "r_centre", 512, 256, 0, 0 }, { "r_door", 640, 256, 0, 90 },
	{ "r_window", 0, 128, 0, 270 }, { "r_skylight", 128, 128, 0, 0 }, { "r_table", 256, 128, 0, 0 }, { "r_garden", 384, 128, 0, 0 },
	{ "r_skylight", 512, 128, 0, 0 }, { "r_window", 640, 128, 0, 90 }, { "r_corner_seat", 0, 0, 0, 0 }, { "r_window", 128, 0, 0, 0 },
	{ "r_sofa", 256, 0, 0, 0 }, { "r_seats", 384, 0, 0, 0 }, { "r_window", 512, 0, 0, 0 }, { "r_corner_seat", 640, 0, 0, 90 },
	{ "r_dome2", 320, 320, 0, 0 },
} })

-- A crossing with a doorway on every side, round a column of light; plants in one corner, a bench in the one opposite.
--   c/NW             d/N              corner_plant/NE
--   d/W              core             d/E
--   corner_seat/SW   d/S              c/SE
SpaceGrid.RegisterSet("set_hub", { name = "Hub", order = 170, parts = {
	{ "r_corner", 0, 256, 0, 270 }, { "r_door", 128, 256, 0, 180 }, { "r_corner_plant", 256, 256, 0, 180 }, { "r_door", 0, 128, 0, 270 },
	{ "r_core", 128, 128, 0, 0 }, { "r_door", 256, 128, 0, 90 }, { "r_corner_seat", 0, 0, 0, 0 }, { "r_door", 128, 0, 0, 0 },
	{ "r_corner", 256, 0, 0, 90 },
} })

-- A hall two decks high round a tall tree. At one end an upper deck with windows, plants and a bench corner; stairs along the wall lead up to it, a railing runs along its edge. Under it a cafe with a bar; doorways at both ends below and one above.
--   corner_seat/NW+corner_plant/NW  bar/N+w/N                       d/N+d/N                         sofa/N+w/N                      corner_plant/NE+corner_seat/NE
--   sofa/W+balcony_end/S            dining+balcony/S                x+balcony/S                     dining+balcony/S                seats/E+balcony_head/E
--   2window/W                       2x                              2x                              2x                              2stairs/E
--   2window/W                       2table                          2garden                         2table                          2window/E
--   2corner/SW                      2window/S                       2door/S                         2window/S                       2corner/SE
SpaceGrid.RegisterSet("set_atrium", { name = "Atrium, two decks", order = 180, parts = {
	{ "r_corner_seat", 0, 512, 0, 270 }, { "r_corner_plant", 0, 512, 128, 270 }, { "r_bar", 128, 512, 0, 180 }, { "r_window", 128, 512, 128, 180 },
	{ "r_door", 256, 512, 0, 180 }, { "r_door", 256, 512, 128, 180 }, { "r_sofa", 384, 512, 0, 180 }, { "r_window", 384, 512, 128, 180 },
	{ "r_corner_plant", 512, 512, 0, 180 }, { "r_corner_seat", 512, 512, 128, 180 }, { "r_sofa", 0, 384, 0, 270 }, { "r_balcony_end", 0, 384, 128, 0 },
	{ "r_dining", 128, 384, 0, 0 }, { "r_balcony", 128, 384, 128, 0 }, { "r_centre", 256, 384, 0, 0 }, { "r_balcony", 256, 384, 128, 0 },
	{ "r_dining", 384, 384, 0, 0 }, { "r_balcony", 384, 384, 128, 0 }, { "r_seats", 512, 384, 0, 90 }, { "r_balcony_head", 512, 384, 128, 90 },
	{ "r2_window", 0, 256, 0, 270 }, { "r2_centre", 128, 256, 0, 0 }, { "r2_centre", 256, 256, 0, 0 }, { "r2_centre", 384, 256, 0, 0 },
	{ "r2_stairs", 512, 256, 0, 90 }, { "r2_window", 0, 128, 0, 270 }, { "r2_table", 128, 128, 0, 0 }, { "r2_garden", 256, 128, 0, 0 },
	{ "r2_table", 384, 128, 0, 0 }, { "r2_window", 512, 128, 0, 90 }, { "r2_corner", 0, 0, 0, 0 }, { "r2_window", 128, 0, 0, 0 },
	{ "r2_door", 256, 0, 0, 0 }, { "r2_window", 384, 0, 0, 0 }, { "r2_corner", 512, 0, 0, 90 },
} })
