-- SpaceGrid: the maintenance hatch (o_hatch) is a way in and out. E on it from outside: the hatch inside (the pods'
-- inside hatch, cl_hatch.lua) opens, the wall behind it is cut open while it is open (sv_breach.lua B.Hatch, the look
-- only) and the player comes in - onto the floor of the room behind it (under a roof hatch: down the ladder onto the
-- deck below). E on it from inside: out, onto the hull beside it. Only into a room: a hatch with no room behind
-- it says so. Anyone may use it, as a door.
local OPEN, HOLD, SHUT = 0.6, 1.3, 0.7   -- (as in cl_hatch.lua)
local GO = 0.95   -- he goes through: the lids are open and the other side was to be seen
local REACH = 110

local function sounds() return SpaceGrid.Sounds and SpaceGrid.Sounds.door and SpaceGrid.Sounds.door.hatch end

-- a hatch's places in hull space: its outer face, the middle of its inner face (where the inside hatch is) and its
-- way out (+x of the part, out of the hull)
local function places(p)
	local a = p.ang
	local out = p.pos + a:Forward() * 6
	local inner = p.pos - a:Forward() * 8.6
	return out, inner, a:Forward()
end

-- the hatch a player means: the nearest o_hatch of this hull within reach that he looks at, and from which side
local function aimed(hull, ply)
	local eye, aim = ply:EyePos(), ply:GetAimVector()
	local best, side, bd
	for _, p in pairs(hull.SG.parts) do
		if p.t == "o_hatch" then
			local out, inner = places(p)
			for _, s in ipairs({ { "out", out }, { "in", inner } }) do
				local w = hull:LocalToWorld(s[2])
				local d = w:Distance(eye)
				local to = (w - eye):GetNormalized()
				if d < REACH and to:Dot(aim) > 0.8 and (not bd or d < bd) then best, side, bd = p, s[1], d end
			end
		end
	end
	return best, side
end

-- a free place for a standing player near a point (tries a little higher and to the sides), or nil
local function standAt(pos, ply)
	local mn, mx = ply:OBBMins(), ply:OBBMaxs()
	for _, off in ipairs({ Vector(0, 0, 0), Vector(0, 0, 12), Vector(0, 0, 24), Vector(16, 0, 4), Vector(-16, 0, 4), Vector(0, 16, 4), Vector(0, -16, 4) }) do
		local p = pos + off
		local tr = util.TraceHull({ start = p, endpos = p, mins = mn, maxs = mx, mask = MASK_PLAYERSOLID, filter = ply })
		if not tr.StartSolid then return p end
	end
	return nil
end

-- where a player coming in stands: straight down from a point a little inside the hatch, onto the floor
local function inside(hull, p, ply)
	local _, inner, fwd = places(p)
	local w = hull:LocalToWorld(inner - fwd * 30)
	local tr = util.TraceLine({ start = w, endpos = w - hull:GetUp() * 400, mask = MASK_PLAYERSOLID, filter = ply })
	if not tr.Hit then return nil end
	return standAt(tr.HitPos + hull:GetUp() * 2, ply)
end

-- where a player going out stands: beside the hatch on the hull's outside (on a roof hatch: on the roof)
local function outside(hull, p, ply)
	local out, _, fwd = places(p)
	local wf = hull:LocalToWorld(out + fwd) - hull:LocalToWorld(out)
	local up = hull:GetUp()
	if wf:Dot(up) > 0.7 then
		return standAt(hull:LocalToWorld(out) + up * 4, ply)       -- (out onto the roof, beside the hatch: on it)
	end
	local base = hull:LocalToWorld(out) + wf * 40
	local tr = util.TraceLine({ start = base, endpos = base - up * 200, mask = MASK_PLAYERSOLID, filter = ply })
	return standAt((tr.Hit and tr.HitPos + up * 2) or (base - up * 36), ply)
end

-- the lid opens, the wall is cut, then it shuts again (the clients draw it from SGHatchAt<id>)
local function swing(hull, p)
	local B = SpaceGrid.Breach
	local _, inner, fwd = places(p)
	hull:SetNWFloat("SGHatchAt" .. p.id, CurTime())
	local s = sounds()
	if s and s.open then hull:EmitSound(s.open, 70, 100, 1, CHAN_AUTO) end
	hull.SGHatchCuts = hull.SGHatchCuts or {}
	if not hull.SGHatchCuts[p.id] and B and B.Hatch then
		hull.SGHatchCuts[p.id] = B.Hatch(hull, p.id, inner + fwd * 8.6, fwd, nil)
	end
	local key = "SpaceGrid.Hatch" .. hull:EntIndex() .. "." .. p.id
	timer.Create(key, OPEN + HOLD, 1, function()
		if not IsValid(hull) then return end
		if s and s.close then hull:EmitSound(s.close, 70, 100, 1, CHAN_AUTO) end
		timer.Create(key, SHUT, 1, function()
			if not IsValid(hull) then return end
			local rec = hull.SGHatchCuts and hull.SGHatchCuts[p.id]
			if rec and B and B.Hatch then B.Hatch(hull, nil, nil, nil, rec) end
			if hull.SGHatchCuts then hull.SGHatchCuts[p.id] = nil end
		end)
	end)
end

-- E on a hull: through a hatch it looks at (true when it was a hatch)
function SpaceGrid.UseHatch(hull, ply)
	if not (IsValid(hull) and hull.SG and IsValid(ply) and ply:Alive()) then return false end
	local p, side = aimed(hull, ply)
	if not p then return false end
	if (ply.SGHatchNext or 0) > CurTime() then return true end
	ply.SGHatchNext = CurTime() + OPEN + HOLD
	local _, inner, fwd = places(p)
	if SpaceGrid.SealedAt(hull, inner - fwd * 20) == nil then
		SpaceGrid.Say(ply, "say.hatch_noroom")
		return true
	end
	local to = side == "out" and inside(hull, p, ply) or outside(hull, p, ply)
	if not to then
		SpaceGrid.Say(ply, "say.hatch_blocked")
		return true
	end
	swing(hull, p)
	to = hull:WorldToLocal(to)   -- (kept on the ship: it flies on until the lid is open, and he came out behind it)
	local id = ply:UserID()
	timer.Simple(GO, function()
		local pl = Player(id)
		if not (IsValid(pl) and pl:Alive() and IsValid(hull)) then return end
		SpaceGrid.PutAboard(pl, hull, hull:LocalToWorld(to))
		pl:SetVelocity(-pl:GetVelocity())
		-- (facing into the room coming in, away from the hull going out)
		local face = hull:LocalToWorld(-fwd) - hull:GetPos()
		if side == "in" then face = -face end
		face.z = 0
		if face:LengthSqr() > 0.01 then pl:SetEyeAngles(Angle(0, face:Angle().y, 0)) end
		pl.SGHatchCame = CurTime()   -- (tests read it)
	end)
	return true
end
