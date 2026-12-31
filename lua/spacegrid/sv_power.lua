-- SpaceGrid: ship energy (server). The hull is the ship's one power unit: its reactor, core and generator rooms make
-- power, solar panels make it while nothing blocks the sky, tanks store it, radiators let the reactors run at full
-- output. With PowerGrid running, the hull joins PowerGrid's network (resource "energy"), so PowerGrid generators feed
-- the ship and the ship feeds PowerGrid devices linked or welded to it; without PowerGrid it keeps its own store.
-- The server setting spacegrid_energy (Settings > SpaceGrid):
--   0 = off: every ship always has power (energy parts only show their numbers)
--   1 = sandbox (default): a ship without energy parts has free power as before; one with them runs on them
--   2 = strict: every ship needs energy parts
-- Other code asks SpaceGrid.Powered(hull) and pays with SpaceGrid.UsePower(hull, amount).
local MODE = GetConVar("spacegrid_energy")
local TICK = 1

-- per part kind: make = per second, store = capacity, hot = a reactor (needs a radiator for full output; a number: that many),
-- sun = only while the sky is free, cool = how much it cools (a radiator 1; a fan 0.5,: a room's air comes back at
-- once after a patch, so the fan helps the reactors instead)
local KIND = {
	xxl_reactor = { make = 2500, store = 40000, hot = 3 },   -- (the reactor hall: three radiators for full output)
	r2_reactor = { make = 400, store = 8000, hot = true },
	r_core = { make = 250, store = 5000, hot = true },
	r_generator = { make = 150, store = 3000 },
	o_solar = { make = 40, sun = true },
	o_solar2 = { make = 100, sun = true },
	o_tank = { store = 20000 },
	r_tanks = { store = 40000 },
	o_radiator = { cool = 1 },
	o_vent = { cool = 0.5 },
}
SpaceGrid.PowerKinds = KIND

-- what a ship uses per second: a little per piece (lights, air, screens), more while it is flown
local PER_PART, FLOWN = 0.4, 40

local function mode() return MODE and MODE:GetInt() or 1 end
local function grid() return PowerGrid and PowerGrid.Active and AGP and AGP.Power and AGP.Power.AddResource and true or false end

-- count the energy parts of a hull (called by SpaceGrid.Commit after every change)
function SpaceGrid.PowerRecount(hull)
	if not IsValid(hull) or not hull.SG then return end
	local p = { make = 0, store = 0, hot = 0, cool = 0, sun = {}, any = false, parts = 0 }
	for _, part in pairs(hull.SG.parts) do
		p.parts = p.parts + 1
		local k = KIND[part.t]
		if k then
			-- (only a part that makes or stores energy ends the ship's own power: a radiator or fan alone does not)
			if k.make or k.store then p.any = true end
			p.store = p.store + (k.store or 0)
			if k.hot then p.hot = p.hot + (k.hot == true and 1 or k.hot) end
			if k.cool then p.cool = p.cool + k.cool end
			if k.sun then p.sun[#p.sun + 1] = { pos = part.pos, make = k.make }
			elseif k.make then p.make = p.make + k.make end
		end
	end
	local old = hull.SGPower
	hull.SGPower = p
	-- new store comes filled: a new ship starts full, a tank built on adds its whole capacity
	local oldStore = old and old.store or 0
	local have = old and old.amount or 0
	if grid() and old then have = AGP.Power.GetUnitCapacity(hull, "energy", 0) > 0 and (hull.AGPRes.energy.amount or 0) or have end
	have = math.min(have + math.max(0, p.store - oldStore), p.store)
	p.amount = have
	if grid() then
		AGP.Power.AddResource(hull, "energy", p.store, have)
		local r = hull.AGPRes and hull.AGPRes.energy
		if r then r.amount = math.min(have, r.max) end   -- (AddResource keeps an old entry's amount)
	end
	hull:SetNWBool("SGPowerParts", p.any)
	if IsValid(hull.SGOwner) then hull:SetNWEntity("SGOwnerEnt", hull.SGOwner) end   -- (the screens tell crew from boarders, cl_status.lua)
	hull:SetNWFloat("SGPowerMax", p.store)
end

-- does this ship run on free power (no energy needed)?
function SpaceGrid.FreePower(hull)
	local m = mode()
	if m == 0 then return true end
	local p = hull.SGPower
	if m == 1 then return not (p and p.any) end
	return false
end

local function amountOf(hull)
	local p = hull.SGPower
	if not p then return 0 end
	if grid() then return AGP.Power.GetResource(hull, "energy", 0) end
	return p.amount or 0
end

function SpaceGrid.Energy(hull)
	if not IsValid(hull) then return 0, 0 end
	local p = hull.SGPower
	return amountOf(hull), p and p.store or 0
end

function SpaceGrid.Powered(hull)
	if not IsValid(hull) then return false end
	if SpaceGrid.FreePower(hull) then return true end
	return amountOf(hull) > 0
end

-- take energy; true when it was paid (free power always pays)
function SpaceGrid.UsePower(hull, amount)
	if not IsValid(hull) then return false end
	if SpaceGrid.FreePower(hull) then return true end
	local p = hull.SGPower
	if not p then return false end
	amount = math.max(0, tonumber(amount) or 0)
	if grid() then
		return AGP.Power.ConsumeResource(hull, "energy", amount) >= amount - 1e-3
	end
	if (p.amount or 0) < amount then p.amount = 0 return false end
	p.amount = p.amount - amount
	return true
end

local function skyFree(hull, lpos)
	local from = hull:LocalToWorld(lpos)
	local tr = util.TraceLine({ start = from + Vector(0, 0, 40), endpos = from + Vector(0, 0, 32768), mask = MASK_SOLID, filter = hull })
	return not tr.Hit or tr.HitSky
end

-- what the ship makes per second now
function SpaceGrid.PowerMake(hull)
	local p = hull.SGPower
	if not p then return 0 end
	local make = p.make
	if p.hot > 0 and p.cool < p.hot then
		-- reactors without enough radiators: the hot share runs at half
		local hotMake = 0
		for _, part in pairs(hull.SG.parts) do
			local k = KIND[part.t]
			if k and k.hot then hotMake = hotMake + k.make end
		end
		make = make - hotMake * 0.5 * (1 - p.cool / p.hot)
	end
	for _, s in ipairs(p.sun) do
		if skyFree(hull, s.pos) then make = make + s.make end
	end
	return make
end

local WARN = { { 0.25, "say.energy_low" }, { 0.10, "say.energy_verylow" } }

local SND = { ["say.energy_low"] = "low", ["say.energy_verylow"] = "low", ["say.energy_empty"] = "empty", ["say.energy_back"] = "back" }
local function tell(hull, key)
	SpaceGrid.Play(hull, SpaceGrid.Sounds and SpaceGrid.Sounds.energy and SpaceGrid.Sounds.energy[SND[key]], 80)
	local ply = hull.SGOwner
	if IsValid(ply) and SpaceGrid.Say then SpaceGrid.Say(ply, key) end
end

local function tick(hull)
	local p = hull.SGPower
	if not p then SpaceGrid.PowerRecount(hull) p = hull.SGPower end
	if not p then return end
	local free = SpaceGrid.FreePower(hull)
	local make = SpaceGrid.PowerMake(hull) * TICK
	local use = (PER_PART * p.parts + (IsValid(hull.SGCore) and FLOWN or 0)) * TICK
	hull.SGPowerUse = use / TICK
	if p.store > 0 then
		if grid() then
			AGP.Power.SupplyResource(hull, "energy", make)
			if not free then AGP.Power.ConsumeResource(hull, "energy", use) end
			p.amount = AGP.Power.GetResource(hull, "energy", 0)   -- (kept for a recount and for PowerGrid going away)
		else
			p.amount = math.Clamp((p.amount or 0) + make - (free and 0 or use), 0, p.store)
		end
	end
	local have = amountOf(hull)
	local frac = p.store > 0 and have / p.store or 0
	hull:SetNWFloat("SGPower", have)
	hull:SetNWFloat("SGPowerMax", p.store)
	hull:SetNWFloat("SGPowerMake", make / TICK)
	hull:SetNWFloat("SGPowerUse", use / TICK)
	local on = free or have > 0
	hull:SetNWBool("SGNoPower", not on)
	if free then hull.SGPowerWarn = nil return end
	-- warnings once on the way down, cleared when it fills again; "empty" and "back" on the change
	local w = hull.SGPowerWarn or 0
	for i, x in ipairs(WARN) do
		if frac <= x[1] and w < i and have > 0 then w = i tell(hull, x[2]) end
	end
	if frac > 0.3 then w = 0 end
	hull.SGPowerWarn = w
	if hull.SGPowerOn ~= nil and hull.SGPowerOn ~= on then
		tell(hull, on and "say.energy_back" or "say.energy_empty")
		hook.Run("SpaceGrid.PowerChanged", hull, on)
	end
	hull.SGPowerOn = on
	if WireLib and hull.Outputs and hull.Outputs.Energy then
		WireLib.TriggerOutput(hull, "Energy", have)
		WireLib.TriggerOutput(hull, "EnergyMax", p.store)
	end
end

timer.Create("SpaceGrid.Power", TICK, 0, function()
	for _, hull in ipairs(ents.FindByClass("spacegrid_hull")) do
		if hull.SG then tick(hull) end
	end
end)
