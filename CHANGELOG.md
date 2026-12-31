# Changelog

## 0.5.0
The biggest update so far, with over 130 new parts. StarCore is required for flying (1.0.10 or newer).

**Ready-made ships** (Ship shapes > Ready-made ships)
- Dart fighter, Hopper shuttle, Swift scout, Packmule freighter, Bastion gunship, Prospector mining ship, Lantern science ship, Wayfarer explorer, Haven carrier, Drifter transport, Crescent cruiser.
- One click builds the whole ship out of normal parts, one undo takes it back. Every part can be changed afterwards.

**Ready-made rooms** (Rooms > Complete rooms)
- Crew quarters, captain's cabin, mess with galley, lounge, medical bay, laboratory, command centre, war room, armoury, prison block, engine room, cargo store, workshop, cryo ward, transporter room, observation dome, hub, two-deck atrium.

**New halls**
- Titan halls XXXL: straight, long, corner, T-piece, crossing, with windows, with glass roof, with bridge, two storeys with ramp, dry dock, plaza, arena.
- For them: titan bridge, nose and nine-bell engine, gates and flat doors of every kind, force field and glass plugs, bulkheads down to XXL, XL and L.
- Great halls XXL with galleries, with a bridge, as garden, reactor hall, storage hall and ship workshop. Automatic great gate XXL.

**Up and down**
- Free-standing stairs, spirals and landings: they stack, lead up through a ship's floor and open a hatch in the ceiling. R on a railing opens that side.
- Stairwells and spiral stairs M (square and round) in three stacking pieces, turning stairs S, wide stairs L and XL.
- Freight lift M in three stacking pieces. Cargo ramps S to XXL that fold down; vehicles from size L.

**Round and outside**
- Curved corridors and rings in sizes S and M, saucer sections, round ends M, L and XL, neck XL.
- Engine pod M, pylons S and M, large command tower, hull blades, sensor dish noses, navigation lights, ship name plates.

**Furniture**
- Corners with bench, desk, lockers or plants, dining table, planters with trees, five balcony pieces.

**Building**
- An opening takes a part of any size: the wall between the two sizes comes along. Doors, plugs and end walls keep the size of their opening.
- Corridors join anywhere along a hall's wall. Small parts stand where you aim, on a grid of 32 units. Lamps and guns may stand on a hall's deck, outside parts may start a ship.
- Alt + click sets a row of 2 to 8 parts, "Build both sides" mirrors, Use + right click goes on with the part you aim at.
- A saved look for new parts: paint tool, builder's panel or the C menu's paint window. Off by default.
- Spawn menu sorted anew, with a group for what you used last.
- Admin settings: the most ships and the most parts a player may have (no limit by default). A map that is full refuses to build with a message.

**On board**
- Crew rooms work with E: medbay, galley, armoury, bunk (respawn point), cryo.
- Ship energy: off, sandbox (default: a ship without energy parts has its own power) or strict. Shared with PowerGrid's network. Without energy: red emergency light, doors by hand.
- Sensors, status screen and holo map: energy, crew, hull breaches, boarders, ships in range.
- Setting "Engines set the speed" (off by default): thrust against weight.
- The maintenance hatch is a real way in and out, pod docks have an inside hatch, the boarding tube cuts its own opening and can be shot off. Open hatches show the real other side.

**Fixed**
- Crashes: big ships changed while others stood in them, many loose ships over hills, fast spins, ships placed into each other, things tied to or jammed in a ship.
- Flicker of surfaces, room lamps and status lights, also at the joints between parts and on the largest parts from far away. Closed backs and gaps on many parts.
- People, crates, ragdolls and vehicles keep their place in a flying ship; who stands on a crate stays on it. Ropes and winches work in flight.
- The physics gun carries ships of any size, with what is welded to them. A ship that is stuck and shakes is stopped and frozen, with a message.
- Hull breaches are kept through cutting, undoing and joining and open in sloping walls, glass and end walls.
- "Open ends get a wall" counts at once for ships that are already there. Undo skips what is gone.
- Standing on a lift in a climbing or sinking ship: the feet stay on the platform. A lift also comes through a shaft piece that is built in upside down.
- A ship slides out of the far gate instead of standing there at once, and its engine flames end at the horizon; the pilot of a small ship sees where it goes.
- A long ship flies through a Stargate. It could stop half way and carry the gate off with it.
- A Stargate on board keeps its ring and chevrons when the ship goes through a gate.

## 0.4.1
**Fixed**
- Docked escape pods are solid: a player stands on them and rides along when the ship moves.
- The drop pod has a clear, level view while it is still docked; before, the view sat inside its own armour.
- Outside ladders can be climbed: walk at the rungs and hold forward, back goes down, Jump lets go. Ladders above each other run on. Ladder shafts climb this way too, no need to look up or down any more; there, hold Jump to let go.
- Glass domes are solid: the hub's dome and the small dome room had no solid glass, the big domes were open at the very top.
- The boarding tube hisses only when a way really opens, not on a plain wall.

**Changed**
- Menu: all engines in one main group (Stern, Add-on). New groups for noses, escape pods, docking and security.
- The three escape pods are named by what they are, with their seats: Escape pod, Lifeboat, Drop pod.
- The old escape pod that was only decoration is no longer in the menu. Ships that have it keep it.

## 0.4.0
**Paint**
- New Paint tool (Build category, or hold C and right-click a part): colour, any texture of the game, or both.
- Outside plates, inside walls, ceilings and floors can be painted apart, or all at once with "Same look everywhere".
- Paint is saved, duplicated and kept when a ship is cut or joined. Weapons and devices take their part's paint on their hull plates.

**Weapons**
- The pulse turret, light twin gun and rail cannon really fire now.
- New: pulse turrets S and L, rail battery, point defence, missile rack, mine layer, spinal lance (built from parts), phase torpedo launcher, grapple harpoon and boarding tube.
- Fired by the pilot, StarCore's gunners or Wire. Server settings to limit them.

**Shields, damage and escape**
- Shield modules raise one bubble round the whole ship (needs Ascension Gates).
- Heavy hits tear holes in the hull and the room loses its air; holes can be welded shut.
- Escape pods: capsule, lifeboat and drop pod.
- Landing guide hangar: chasing lights, and a tractor pulls the ship onto the pad.

**Changed**
- A destroyed ship falls and lies where it lands instead of being flung and tumbling; one shot down in flight keeps its speed as it falls.
- A ship too big for a Stargate's opening meets its ring instead of flying through it.

**Fixed**
- Cutting a moving ship no longer flings a half away, and cut halves no longer pass through each other or bounce apart.
- No more flicker on outside parts where two faces lay on one plane.

## 0.3.2
**Fixed**
- Bombs exploding inside a ship no longer crash the game.

**Changed**
- The F view key is listed in StarCore's F1 key list in the pilot seat.

## 0.3.1
**Ships in ships**
- A ship pasted into a flying one (duplicator) no longer throws either ship, its shut doors no longer stop or push the flying one, and it doesn't take the flying ship's crates or crew with it.
- A ship cut in two with nobody at the helm parks whole. A ship docked or parked in the cut-off piece stays with that piece instead of being dragged through the walls.
- A ship coming out of a Stargate no longer shakes its welded parts and docked ships.
- A ship landing on another ship's roof rests on it instead of hanging in the air above it.

**Building**
- Building a part where someone stands, or a crate, car or chair, moves them out of the new wall (whoever sits in the car goes along). A ship pasted or loaded onto people does the same.
- People standing where a part comes off in flight keep the ship's speed.

**Looks**
- No more flicker where you look through bulkheads, at the seams between end caps and at the back of the engines.

**Doors and force fields**
- E switches a force field that was turned off back on, and locks a door also while it stands open (an iris hatch could not be locked).
- R on a force-field plug, door or gate takes it away and leaves the opening open; R again shuts it with its end wall. Before, R put a cap behind the field and the field stayed.

**Settings**
- New player setting "Messages in chat" (Settings > SpaceGrid) turns SpaceGrid's chat messages off.
- The "too big for the physgun" hint is one short sentence now.

## 0.3.0
**New**
- A ship can hit people and NPCs. Slow it does nothing, at around 300 units a second it hurts, fast it kills.

**Ships and the world**
- Ships hit everything solid: frozen and welded props, buildings, ramps, DHDs, big moving things, other ships, and shields that are up. They used to only bump into the map and other ships.
- Loose barrels and crates in the way get knocked aside.
- A Stargate's ring never catches a ship, and a ship comes out of a gate fully in front of it, over the ramp.

**Everything on board**
- Frozen props, things built from several parts, cars, ragdolls, NPCs and smaller ships parked inside stay where they are while the ship flies. Before, the walls went right through them.
- Nothing aboard shakes anymore, on the lift either. NPCs and cars stand still in turns and climbs.
- A smaller ship standing in a hall doesn't push its carrier away, and rides along through gates and hyperspace.
- A hoverball keeps its height, turrets stay on the deck, and people or NPCs who die aboard stay in the ship. If you die aboard, your body stays in the ship too.
- Ragdolls don't stick a limb through the deck or a wall anymore.
- A smaller ship parked on the roof of a flying carrier rides along on its spot.
- If a ship's hull is destroyed (by a kawoosh or the remover), the things welded in it fall down instead of hanging in the air.
- Welded things come along on a hyperspace jump.
- NPCs beamed or dropped into a flying hall are aboard right away and land where they should.

**People aboard**
- You stand upright in a flying ship. Before, you leaned with the ship's speed, up to 45 degrees in flight.
- Other people aboard don't jump around when drawn anymore, also in boost.

**Performance**
- Things lying still in a flying ship cost almost nothing. A hall full of stuff went from 46 to 180 fps.

**Also**
- If a ship gets cut in two in flight, the front half keeps its speed, and nobody gets run over by it.

**Gates**
- Loose cargo and the people standing in a ship go through a Stargate with it. Before, crates fell out under the ship and people were left behind.
- If a ship gets lost in a gate (closed iris, gate shuts on the way), everything in it is lost with it.

**Other**
- The pilot stays in the seat whatever the ship flies into, and the view from the seat follows the nose (ALT to look around).
- The physgun can't pull welded parts around on their weld anymore.
- The build tool's preview disappears while you sit.

## 0.2.1
**New**
- Settings page in the spawn menu's SpaceGrid tab (Settings > SpaceGrid): the server settings "Open ends shut by themselves" and "Ships with a pilot seat get a StarCore core" (only admins change them, everybody sees them) and your own view, glow, machine sounds, room light and fast drawing settings. Texts in all 12 languages.
- Undo for joining and cutting: undo after joining takes the two ships apart again where they are; undo after a cut puts the cut-off pieces back onto the ship where they were - wherever they flew since - with what is welded to them.

**Fixed**
- A shut door, gate or holding force field is now a wall for other SpaceGrid ships too: a ship flying into another ship's shut hangar gate stops at it instead of passing through. Things that drive themselves (cars, Ascension Gates ships, props pushed every tick) are put back out of the sheet, so they no longer push through either.
- A ship stops at a Stargate's ramp or DHD instead of flying through it (not at one welded on the ship). A ship that comes out of a Stargate with its bottom in the ground is lifted out of it.

## 0.2.0
**New**
- Gate halls and a Gate hall bridge with room for a Stargate. With Ascension Gates a ship flies through a Stargate.
- Glass and force-field plugs for every corridor and hall size, also as the wall in a joint.
- Flat hangar doors XL / XXL for the joint of two halls; R shuts or opens that joint.
- Captain's chairs (Gate hall bridge, Bridge XL, Great bridge XXL) and crew roles on every cockpit and bridge: pilot, gunner, engineer for StarCore.
- A destroyed ship looks destroyed: dark hull, fires, then smoke.

**Better**
- Big ships no longer crash the game when they move: the hull follows a hidden keel.
- Welded weapons and props move exactly with the ship; loose crates and props stay where they lie, also in hard turns, and no longer slide on a hovering ship's deck.
- Joining and cutting ships keeps opened ends, plugs and welded things; landing legs keep the StarCore core.
- The pilot camera follows and tilts with the ship's nose and sits higher, so the crosshair is above the ship; in free flight it rolls with the ship.
- Right click turns every part every way, and new parts start upright. Menu order: cockpits, rooms, corridors. Clearer part names and texts in 12 languages.

**Fixed**
- Cutting a ship apart (E+R) no longer crashes the game; sitting down on uneven ground no longer throws the ship into the air.
- Things spawned or frozen inside a ship stay inside; the physgun can't push props through the hull.
- Things another addon moves on a ship keep their place (an Ascension Gates ZPM hub's ZPMs sit in their slots and slide with E).
- Seated crew no longer open and shut the ship's own doors and airlocks.
- The hull keeps its damage when the core is lost; a core removed while the pilot sits is remade at once, so the ship does not fall.
- R on a door, gate or hangar door in an opening removes it; R pressed fast no longer lags; R and the remover no longer take off the wrong thing.
- Gates: E works at once and as often as you like, turns the gate back mid-move; a player beside it no longer keeps it open.
- Players standing where a new wall appears are moved out; area damage no longer hits a ship twice; a part's model no longer stays after its ship is deleted; a big hall's rooms keep their own air.

## 0.1.0
First release (early version).

- About 250 parts that snap into one solid ship: corridors, halls, hangars, rooms, bridges, engines, doors, airlocks
- Every open end closes itself: whatever you build is airtight
- Flies with StarCore, holds air for PowerGrid, Wire inputs and outputs
- All texts in 12 languages
