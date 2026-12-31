-- SpaceGrid: engines set the speed (server setting spacegrid_engine_speed, off = StarCore's speed as before).
-- On, a ship's top speed comes from its engines' thrust against its weight: more and bigger engines, faster; without
-- engines, or out of ship energy (sv_power.lua), it only crawls (it never strands anybody). StarCore asks through
-- its hook StarCore.SpeedLimit (StarCore 1.0.10 on; an older StarCore simply flies as before).
local CV = GetConVar("spacegrid_engine_speed")

-- thrust per engine part
local THRUST = {
	s_engine = 400, s_engine2 = 450, m_engine = 900, m_engine2 = 900, l_engine = 1800, l_engine2 = 2000,
	xl_engine = 3600, xxl_engine = 7000, xxxl_engine = 16000, o_nacelle = 600, o_nacelle_m = 1500, o_nacelle_l = 4000, o_ring = 1200, o_thruster = 80,
}
SpaceGrid.EngineThrust = THRUST
local TOP, WEIGHT, CRAWL = 2500, 0.35, 120

-- a hull's thrust and mass
function SpaceGrid.EngineStats(hull)
	local thrust, mass = 0, 0
	for _, part in pairs(hull.SG and hull.SG.parts or {}) do
		thrust = thrust + (THRUST[part.t] or 0)
		local def = SpaceGrid.Parts[part.t]
		mass = mass + (def and def.mass or 100)
	end
	return thrust, mass
end

-- the top speed its engines give (units a second), or nil when the setting is off
function SpaceGrid.EngineSpeed(hull)
	if not (CV and CV:GetBool()) or not IsValid(hull) then return nil end
	if SpaceGrid.Powered and not SpaceGrid.Powered(hull) then return CRAWL end
	local thrust, mass = SpaceGrid.EngineStats(hull)
	if thrust <= 0 then return CRAWL end
	return math.max(CRAWL, TOP * thrust / (thrust + mass * WEIGHT))
end

local hullOf = setmetatable({}, { __mode = "k" })
local function findHull(core)
	local c = hullOf[core]
	if c and c.t > CurTime() then return c.h end
	local h
	for _, e in ipairs(core.Parts or {}) do
		if IsValid(e) and e.SpaceGridHull then h = e break end
	end
	if not h then
		local p = core:GetParent()
		if IsValid(p) and p.SpaceGridHull then h = p end
	end
	hullOf[core] = { h = h, t = CurTime() + 1 }
	return h
end

hook.Add("StarCore.SpeedLimit", "SpaceGrid.Engines", function(core, speed)
	if not (CV and CV:GetBool()) then return end
	local hull = findHull(core)
	if not IsValid(hull) then return end
	return SpaceGrid.EngineSpeed(hull)
end)
