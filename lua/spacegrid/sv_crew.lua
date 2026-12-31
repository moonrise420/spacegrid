-- SpaceGrid: the crew rooms work. E inside such a room (not at a seat, door or lift): medical bed
--   (r_medbed, r2_medbed): heals; galley (r_galley, r2_galley): a meal, a little health; armoury (r_armoury): ammo and armour
--   refilled; bunk / bed (r_bunk, r2_bunk, r_bed): the one who uses it respawns there while the ship and the room are there;
--   cryo pod (r_cryo): stasis - the sleeper cannot move and is safe from air loss (PowerGrid's life support asks
--   AGP.LS.PlayerSealed) until Use or Jump wakes him. Each
-- use costs a little ship energy (sv_power.lua; free power pays always).
local CREW = {
	r_medbed = "med", r2_medbed = "med", r_galley = "galley", r2_galley = "galley", r_armoury = "armoury",
	r_bunk = "bunk", r2_bunk = "bunk", r_bed = "bunk", r_cryo = "cryo",
}
local COST = { med = 60, galley = 10, armoury = 40, bunk = 0, cryo = 20 }
local WAIT = { med = 2, galley = 30, armoury = 10, bunk = 1, cryo = 1 }
SpaceGrid.CrewKinds = CREW

-- the crew room the player stands in (hull space), or nil
local function roomOf(hull, ply)
	if not hull.SG then return end
	local lp = hull:WorldToLocal(ply:GetPos() + Vector(0, 0, 8))
	for pid, part in pairs(hull.SG.parts) do
		local kind = CREW[part.t]
		local def = kind and SpaceGrid.Parts[part.t]
		if def and def.rooms then
			local q = WorldToLocal(lp, angle_zero, part.pos, part.ang)
			for _, r in ipairs(def.rooms) do
				if q:WithinAABox(r[1], r[2]) then return kind, pid, part end
			end
		end
	end
end

local function tell(ply, key) if SpaceGrid.Say then SpaceGrid.Say(ply, key) end end

local function wake(ply, quiet)
	local c = ply.SGCryo
	if not c then return end
	ply.SGCryo = nil
	ply:SetNW2Bool("SGCryo", false)
	if not quiet then
		tell(ply, "say.crew_cryo_out")
		SpaceGrid.Play(ply, SpaceGrid.Sounds and SpaceGrid.Sounds.crew and SpaceGrid.Sounds.crew.cryo_out, 65)
	end
end

local function crewSound(ply, k)
	local snd = SpaceGrid.Sounds and SpaceGrid.Sounds.crew and SpaceGrid.Sounds.crew[k]
	if k == "med" then SpaceGrid.PlayFor(ply, snd, 1.5, 65) else SpaceGrid.Play(ply, snd, 65) end
end

local ACT = {}
function ACT.med(ply)
	local max = ply:GetMaxHealth()
	if ply:Health() >= max then tell(ply, "say.crew_healthy") return false end
	ply:SetHealth(math.min(max, ply:Health() + 40))
	tell(ply, "say.crew_healed")
	return true
end
function ACT.galley(ply)
	ply:SetHealth(math.min(ply:GetMaxHealth(), ply:Health() + 15))
	tell(ply, "say.crew_meal")
	return true
end
function ACT.armoury(ply)
	ply:SetArmor(math.max(ply:Armor(), 100))
	for _, w in ipairs(ply:GetWeapons()) do
		local a = w:GetPrimaryAmmoType()
		if a and a >= 0 then
			local clip = w:GetMaxClip1()
			ply:GiveAmmo(math.max(clip > 0 and clip * 2 or 10, 1), a, true)
		end
	end
	tell(ply, "say.crew_armoury")
	return true
end
function ACT.bunk(ply, hull, pid)
	ply.SGBunk = { hull = hull, pid = pid }
	tell(ply, "say.crew_bunk")
	return true
end
function ACT.cryo(ply, hull, pid)
	-- (held still by sh_ladder.lua's SetupMove, not by a move type: only who can walk is carried along by a flying ship, and a
	-- sleeper with MOVETYPE_NONE was left hanging where the ship had been)
	ply.SGCryo = { hull = hull, pid = pid, at = hull:WorldToLocal(ply:GetPos()) }
	ply:SetNW2Bool("SGCryo", true)
	ply:SetMoveType(MOVETYPE_WALK)
	ply:SetLocalVelocity(vector_origin)
	tell(ply, "say.crew_cryo_in")
	return true
end

-- E on the ship inside a crew room (called by the hull's Use); true when it was used
function SpaceGrid.UseCrew(hull, ply)
	if not (IsValid(ply) and ply:IsPlayer() and ply:Alive()) then return false end
	if ply.SGCryo then wake(ply) return true end
	local kind, pid = roomOf(hull, ply)
	if not kind then return false end
	local now = CurTime()
	ply.SGCrewNext = ply.SGCrewNext or {}
	if now < (ply.SGCrewNext[kind] or 0) then
		if kind == "galley" then tell(ply, "say.crew_wait") end
		return true
	end
	ply.SGCrewNext[kind] = now + WAIT[kind]
	if COST[kind] > 0 and SpaceGrid.UsePower and not SpaceGrid.UsePower(hull, COST[kind]) then
		tell(ply, "say.crew_nopower")
		return true
	end
	if ACT[kind](ply, hull, pid) then crewSound(ply, kind) end
	return true
end

hook.Add("KeyPress", "SpaceGrid.Cryo", function(ply, key)
	if ply.SGCryo and (key == IN_JUMP) then wake(ply) end
end)

-- the cryo sleeper: kept in his pod, safe from air loss; woken when the pod or the ship goes, or when something took him out
-- of it (noclip, a seat, a teleport)
local function outOfPod(ply, c)
	if ply.SGGateHeld then return false end   -- (on his way through a gate with the ship)
	return ply:GetMoveType() == MOVETYPE_NOCLIP or ply:InVehicle() or c.hull:WorldToLocal(ply:GetPos()):DistToSqr(c.at) > 120 * 120
end
hook.Add("AGP.LS.PlayerSealed", "SpaceGrid.Cryo", function(ply)
	if ply.SGCryo then return true end
end)
timer.Create("SpaceGrid.Cryo", 0.5, 0, function()
	for _, ply in ipairs(player.GetAll()) do
		local c = ply.SGCryo
		if c and (not ply:Alive() or not IsValid(c.hull) or not c.hull.SG or not c.hull.SG.parts[c.pid] or outOfPod(ply, c)) then wake(ply, not ply:Alive()) end
	end
end)
hook.Add("PlayerDeath", "SpaceGrid.Cryo", function(ply) wake(ply, true) end)

-- the bunk: respawn in its room, on its floor
hook.Add("PlayerSpawn", "SpaceGrid.Bunk", function(ply)
	if ply.AGPShipLeaving then return end   -- (out of a gate, a ship, a remote camera: the same life goes on, AGP.ShipRespawnPilot)
	local b = ply.SGBunk
	if not b then return end
	timer.Simple(0, function()
		if not IsValid(ply) or not ply:Alive() then return end
		local hull = b.hull
		local part = IsValid(hull) and hull.SG and hull.SG.parts[b.pid]
		-- (nor in a destroyed ship: he came back in the burning wreck, again and again)
		if not part or not CREW[part.t] or hull.SGWreck then ply.SGBunk = nil return end
		-- (a step out from the beds at its wall: in the middle of the room he stood in the single bed, in a turned ship in the bunk)
		SpaceGrid.PutAboard(ply, hull, hull:LocalToWorld((LocalToWorld(Vector(0, 16, -54), angle_zero, part.pos, part.ang))))
		ply:SetVelocity(hull:GetVelocity() - ply:GetVelocity())
	end)
end)
