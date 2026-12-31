-- SpaceGrid: the repair halls work (server). A ship parked inside a ship workshop (xxl_workshop) or a dry dock
-- (xxxl_dock) is repaired: any ship with a StarCore gets its hull back, a SpaceGrid ship also gets its holes closed one
-- by one. The ship has to rest in the hall and must not have been hit just now. The work costs the hall's ship energy
-- (sv_power.lua; free power pays always). One start and one end message for the ship's owner.
local YARD = {   -- part of the hull per second, seconds per hole, energy per second
	xxl_workshop = { rate = 0.015, hole = 5, cost = 60 },
	xxxl_dock = { rate = 0.03, hole = 3, cost = 120 },
}
SpaceGrid.YardKinds = YARD
local REST, CALM = 60, 5   -- at most this fast against the hall, and this long without a hit

local function velocityAt(e, pos)
	local root = e.SGKeel and IsValid(e.SGKeel) and e.SGKeel or e
	local ph = root:GetPhysicsObject()
	if not IsValid(ph) or not ph:IsMotionEnabled() then return vector_origin end
	return ph:GetVelocityAtPoint(pos)
end

-- the hall a ship lies in: its hull, the part and its kind; middle = the ship's middle in the world
function SpaceGrid.YardAt(middle, except)
	for _, hull in ipairs(ents.FindByClass("spacegrid_hull")) do
		if hull ~= except and hull.SG then
			local lp
			for _, part in pairs(hull.SG.parts) do
				local kind = YARD[part.t]
				if kind then
					lp = lp or hull:WorldToLocal(middle)
					local q = WorldToLocal(lp, angle_zero, part.pos, part.ang)
					for _, r in ipairs(SpaceGrid.Parts[part.t].rooms or {}) do
						if q:WithinAABox(r[1], r[2]) then return hull, part, kind end
					end
				end
			end
		end
	end
end

local function S(k) return SpaceGrid.Sounds and SpaceGrid.Sounds.yard and SpaceGrid.Sounds.yard[k] end

local function openHole(hull)
	for i, b in ipairs(hull and hull.SGBreaches or {}) do
		if not b.seal and not b.hatch then return i end
	end
end

local function spark(at, size)
	local fx = EffectData()
	fx:SetOrigin(at)
	fx:SetNormal(VectorRand())
	fx:SetMagnitude(size) fx:SetScale(1) fx:SetRadius(4)
	util.Effect("Sparks", fx, true, true)
end

-- one second of work on a ship; returns true while there is something to do
local function work(core)
	local own                                       -- the SpaceGrid hull this core flies, if it is one
	for _, h in ipairs(ents.FindByClass("spacegrid_hull")) do if SpaceGrid.CoreOf(h) == core then own = h break end end
	local hole = openHole(own)
	local hurt = core.HullMax and core.Hull and core.Hull < core.HullMax
	local busy = core.SGYard
	if not hurt and not hole then
		if busy then
			core.SGYard = nil
			SpaceGrid.Say(core:GetNWEntity("starcore_owner"), "say.yard_done")
			SpaceGrid.Play(own or core, S("done"), 75)
		end
		return
	end
	local middle = own and own:LocalToWorld(own:OBBCenter()) or core:WorldSpaceCenter()
	local hall, part, kind = SpaceGrid.YardAt(middle, own)
	if not hall then core.SGYard = nil return end
	if CurTime() - (core.LastHit or -math.huge) < CALM then return end
	local body = own or core
	if (velocityAt(body, middle) - velocityAt(hall, middle)):Length() > REST then return end
	local owner = core:GetNWEntity("starcore_owner")
	if SpaceGrid.UsePower and not SpaceGrid.UsePower(hall, kind.cost) then
		if busy ~= "nopower" then SpaceGrid.Say(owner, "say.yard_nopower") end
		core.SGYard = "nopower"
		return
	end
	if busy ~= "work" then
		SpaceGrid.Say(owner, "say.yard_start")
		core.SGYard, core.SGYardHole = "work", CurTime() + kind.hole
	end
	if hurt then
		local amount = core.HullMax * kind.rate + (core.SGYardCarry or 0)
		local whole = math.floor(amount)
		core.SGYardCarry = amount - whole
		StarCore.HullRepair(core, whole)
		local r = body:OBBMaxs() - body:OBBMins()
		spark(middle + Vector(math.Rand(-0.4, 0.4) * r.x, math.Rand(-0.4, 0.4) * r.y, math.Rand(-0.4, 0.4) * r.z), 2)
		SpaceGrid.Play(body, S("work"), 70, 0.4)
	end
	if hole and CurTime() >= (core.SGYardHole or 0) then
		spark(own:LocalToWorld(own.SGBreaches[hole].lpos), 4)
		SpaceGrid.Play(own:LocalToWorld(own.SGBreaches[hole].lpos), S("hole"), 75)
		SpaceGrid.Breach.Remove(own, hole)
		core.SGYardHole = CurTime() + kind.hole
	end
	return true
end
SpaceGrid.YardWork = work

timer.Create("SpaceGrid.Yard", 1, 0, function()
	if not (StarCore and StarCore.HullRepair) then return end
	local any
	for _, hull in ipairs(ents.FindByClass("spacegrid_hull")) do
		for _, part in pairs(hull.SG and hull.SG.parts or {}) do if YARD[part.t] then any = true break end end
		if any then break end
	end
	if not any then return end
	for _, core in ipairs(ents.FindByClass("starcore")) do work(core) end
end)
