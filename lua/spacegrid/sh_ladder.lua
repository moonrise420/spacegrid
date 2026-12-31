-- SpaceGrid: ladders one can climb. A part whose data has `ladder = { mins, maxs }` (a box in part space: the
-- climbing space before its rungs - the ladder shaft pieces) holds whoever is in that box: he does not fall, and
-- "forward" moves him where he looks - up the rungs when he looks up, down when he looks down, off the ladder onto
-- the deck when he looks along it. Back does the opposite, left and right shift him, Jump lets go.
-- (a player ran against an outside ladder and nothing happened): who looks at the rungs climbs with "forward"
-- without looking up. `ladder.out = true` (the ladder on an outside wall): nobody is held by passing or falling
-- by - only who walks at its rungs, and then until he lets go; it must stand upright in the world. Shared:
-- the player's own game moves him the same way the server does, so climbing does not stutter.
local SPEED = 150       -- units per second on the rungs
local REACH = 40        -- the box holds a player this far above a ladder's upper end (he climbs out over the edge)

-- the ladders of a hull, kept until its part list changes
local function ladders(hull)
	local rev = SERVER and hull:GetSGRev() or hull.SGRevHave
	if hull.SGLadders and hull.SGLaddersRev == rev then return hull.SGLadders end
	local list = {}
	for _, p in pairs(hull.SG.parts) do
		local l = SpaceGrid.Parts[p.t] and SpaceGrid.Parts[p.t].ladder
		if l then list[#list + 1] = { part = p, a = l[1], b = l[2], out = l.out } end
	end
	-- the uppermost piece of a shaft: a ladder under it, none above (its rungs run on to the ceiling, its deck is below)
	for _, l in ipairs(list) do
		if not l.out then
			local up = LocalToWorld(Vector(0, 0, 128), angle_zero, vector_origin, l.part.ang)
			local over, under = false, false
			for _, o in ipairs(list) do
				if o.part.pos:DistToSqr(l.part.pos + up) < 4 then over = true end
				if o.part.pos:DistToSqr(l.part.pos - up) < 4 then under = true end
			end
			l.last = under and not over
		end
	end
	hull.SGLadders, hull.SGLaddersRev = list, rev
	return list
end

-- the hull whose ladder holds a point (a player's middle), or nil
function SpaceGrid.LadderAt(pos)
	for _, hull in ipairs(ents.FindByClass("spacegrid_hull")) do
		local mn, mx = hull.SGMins, hull.SGMaxs
		if hull.SG and mn then
			local lp = hull:WorldToLocal(pos)
			-- (REACH round it: an outside ladder's climbing space stands out of the ship's box)
			if lp.x > mn.x - REACH - 8 and lp.x < mx.x + REACH + 8 and lp.y > mn.y - REACH - 8 and lp.y < mx.y + REACH + 8 and lp.z > mn.z - REACH and lp.z < mx.z + REACH then
				for _, l in ipairs(ladders(hull)) do
					local q = WorldToLocal(lp, angle_zero, l.part.pos, l.part.ang)
					if q.x > l.a.x and q.x < l.b.x and q.y > l.a.y and q.y < l.b.y and q.z > l.a.z - 8 and q.z < l.b.z + REACH then return hull, l end
				end
			end
		end
	end
	return nil
end

local cvGravity = GetConVar("sv_gravity")

hook.Add("Move", "SpaceGrid.Ladder", function(ply, mv)
	if ply:GetMoveType() ~= MOVETYPE_WALK then return end
	if mv:KeyDown(IN_JUMP) then ply.SGLadderT = nil return end
	local origin = mv:GetOrigin()
	local hull, lad = SpaceGrid.LadderAt(origin + Vector(0, 0, 36))
	if not hull then return end
	local ang = mv:GetAngles()
	local f = (mv:KeyDown(IN_FORWARD) and 1 or 0) - (mv:KeyDown(IN_BACK) and 1 or 0)
	local s = (mv:KeyDown(IN_MOVERIGHT) and 1 or 0) - (mv:KeyDown(IN_MOVELEFT) and 1 or 0)
	-- the way to the rungs (part -x) and up the ladder (its z, whichever end is up), in the world
	local _, wa = LocalToWorld(vector_origin, lad.part.ang, hull:GetPos(), hull:GetAngles())
	local toRungs, upL = -wa:Forward(), wa:Up()
	if upL.z < 0 then upL = -upL end
	local look = Angle(0, ang.y, 0):Forward()
	local facing = look:Dot(Vector(toRungs.x, toRungs.y, 0):GetNormalized()) > 0.6
	if lad.out then
		-- (lying on a roof or an underside it is no way up)
		if upL.z < 0.6 then return end
		-- (either way round: the player's own game goes through the last ticks again and again, with the time of then)
		local on = math.abs(CurTime() - (ply.SGLadderT or -1)) < 0.25
		if not on and not (f > 0 and facing) then return end
		if ply:OnGround() and f <= 0 then return end
		ply.SGLadderT = CurTime()
	end
	local v = ang:Forward() * (f * SPEED) + Angle(0, ang.y, 0):Right() * (s * SPEED * 0.5)
	-- Looking steeply up or down he climbs straight, kept in the middle of the shaft (test deckflight: he drifted forward
	-- while he climbed, and in a ship that does not stand along the map's axes his square box met the opening's edge)
	if f ~= 0 and facing and ang.p > -45 and ang.p < 30 then
		-- looking at the rungs: up with forward, down with back; the push against them takes him over the upper edge
		-- (in a shaft: not on to the ceiling over the upper deck, and down in the middle of the shaft, clear of the deck's
		-- edge - walking at the rungs up there lifted him, and "back" set him on the deck again)
		local rise = f * SPEED
		local side = toRungs * (f > 0 and 60 or 0)
		if not lad.out then
			local feet = WorldToLocal(hull:WorldToLocal(origin), angle_zero, lad.part.pos, lad.part.ang)
			if f > 0 and lad.last and feet.z > -48 and wa:Up().z > 0 then rise = 0 end
			if f < 0 then
				local to = hull:LocalToWorld((LocalToWorld((lad.a + lad.b) / 2, angle_zero, lad.part.pos, lad.part.ang))) - origin
				side = (to - upL * to:Dot(upL)) * 4
				-- (first over the opening in the deck, then down: in a turned ship his square box met its edge)
				if feet.z > -62 and feet.z < 0 and wa:Up().z > 0 and side:Length() > 24 then rise = 0 end
				if side:Length() > 80 then side = side:GetNormalized() * 80 end
			end
		end
		v = upL * rise + side + Angle(0, ang.y, 0):Right() * (s * SPEED * 0.5)
	elseif f ~= 0 and math.abs(ang.p) > 45 then
		local up = hull:GetUp()
		local mid = (lad.a + lad.b) / 2
		local axis = hull:LocalToWorld((LocalToWorld(mid, angle_zero, lad.part.pos, lad.part.ang)))
		local to = axis - origin
		to = to - up * to:Dot(up)
		local pull = to * 4
		if pull:Length() > 80 then pull = pull:GetNormalized() * 80 end
		v = up * (f * SPEED * (ang.p < 0 and 1 or -1)) + pull
	end
	if ply:OnGround() then
		-- standing on a deck by the ladder: he walks as ever, unless he starts to climb up
		if v.z < 30 then return end
		mv:SetOrigin(origin + Vector(0, 0, 3))
		ply:SetGroundEntity(NULL)
	end
	-- (the game pulls him down by half a tick's gravity before it moves him: that much is given back - the whole tick's
	-- made him rise 5 units a second while he only held on)
	v.z = v.z + (cvGravity and cvGravity:GetFloat() or 600) * FrameTime() * 0.5
	mv:SetVelocity(v)
end)

-- asleep in a cryo pod (sv_crew.lua): no step, no jump, no crouching - but still a walking player, so the flying ship carries
-- him along. On server and client alike.
local STILL = bit.bnot(bit.bor(IN_FORWARD, IN_BACK, IN_MOVELEFT, IN_MOVERIGHT, IN_JUMP, IN_DUCK))
hook.Add("SetupMove", "SpaceGrid.CryoStill", function(ply, mv)
	if not ply:GetNW2Bool("SGCryo") then return end
	mv:SetForwardSpeed(0) mv:SetSideSpeed(0) mv:SetUpSpeed(0)
	mv:SetButtons(bit.band(mv:GetButtons(), STILL))
end)
