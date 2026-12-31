-- SpaceGrid: the Use key with the tool gun in hand. The build tool uses Use as a modifier (Use + click), so a held
-- Use belongs to the tool: seats, landing legs, lifts, doors, lamps and switches ignore it. But a player who builds
-- has the tool gun in hand most of the time, and "E does nothing on my landing legs" is no answer. So: a short tap
-- of Use - pressed and let go again without a click in between - is a plain Use on what he looks at, tool gun or
-- not.
local TAP = 0.35      -- seconds between press and release that still count as a tap
local TAP_DOOR = 1.5  -- (on a door, a gate or a switch)
local REACH = 220
local BIG, BIG_REACH = 900, 300   -- (doors and fields this wide - the great halls' - answer from further away, tool gun or not)
local USE_REACH = 128   -- (E without the tool gun: the game's own Use reached a field that was on 104 away)

-- (and E did nothing on an iris hatch) A field that is off and an open door keep only a thin strip one had to hit
-- exactly (on the sill, over the doorway); a door opens as one comes near. So E - and R of the build tool - take
-- the door or field whose opening the line from the eyes goes through, within reach, when nothing else stands in the
-- way before it. Returns it and how far it is.
--
local SHEETS = { "spacegrid_door", "spacegrid_field" }
function SpaceGrid.SheetOnRay(start, dir, reach, filter)
	local best, bt
	for _, cls in ipairs(SHEETS) do
		for _, e in ipairs(ents.FindByClass(cls)) do
			if e.SGSheetBounds then
				local far = e:GetWide() >= BIG and math.max(reach, BIG_REACH) or reach
				local r = far + math.max(e:GetWide(), e:GetTall(), 96)
				if e:GetPos():DistToSqr(start) < r * r then
					local mn, mx = e:SGSheetBounds()
					local hit = util.IntersectRayWithOBB(start, dir * far, e:GetPos(), e:GetAngles(), mn, mx)
					local t = hit and hit:Distance(start)
					if t and (not bt or t < bt) then best, bt = e, t end
				end
			end
		end
	end
	if not best then return end
	local tr = util.TraceLine({ start = start, endpos = start + dir * bt, filter = filter, mask = MASK_SHOT })
	if tr.Hit and tr.Entity ~= best and tr.Fraction < 0.98 then return end   -- (a wall, a thing before it)
	return best, bt
end

-- E without the tool gun: what the game found stays (a seat, a button); found nothing, or only the ship's wall
hook.Add("FindUseEntity", "SpaceGrid.Sheet", function(ply, ent)
	if IsValid(ent) and not ent.SpaceGridHull then return end
	local s = SpaceGrid.SheetOnRay(ply:EyePos(), ply:GetAimVector(), USE_REACH, ply)
	if s then return s end
end)

-- Put a player on a spot of a ship (world): the pad, the hatch, the bunk. On a server StarCore carries somebody who was just moved
-- only from his next own move on; until then a flying ship leaves him behind, 36 units at 800 a second (flyuse) and farther in
-- boost. For the first few ticks he is put back on his spot, and StarCore's carrying is told the ship's place of that moment:
-- from the older one it knew, it carried him a tick's way too far.
local PUT = 6   -- ticks
local putting = {}
local function place(ply, at)
	ply:SetPos(at)
	local last = ply.StarCoreWalkLast
	if last and IsValid(last.base) then last.pos, last.ang, last.tick = last.base:GetPos(), last.base:GetAngles(), engine.TickCount() end
	ply.StarCoreEnd = nil
	if ply.StarCoreWalkSpot then ply.StarCoreWalkSpot = at end
end
function SpaceGrid.PutAboard(ply, hull, at)
	place(ply, at)
	putting[ply] = { hull = hull, lp = hull:WorldToLocal(at), till = engine.TickCount() + PUT }
end
hook.Add("Tick", "SpaceGrid.PutAboard", function()
	for ply, q in pairs(putting) do
		if not IsValid(ply) or not IsValid(q.hull) or not ply:Alive() or ply:InVehicle() or ply:GetMoveType() ~= MOVETYPE_WALK or engine.TickCount() > q.till then
			putting[ply] = nil
		else
			local d = q.hull:WorldToLocal(ply:GetPos()) - q.lp
			d.z = 0
			if d:LengthSqr() > 4 * 4 then place(ply, q.hull:LocalToWorld(q.lp)) end
		end
	end
end)

-- may this Use be ignored because the tool has the key? (asked by everything that answers Use)
function SpaceGrid.ToolHasUse(ply)
	if ply.SGTapUse then return false end
	local wep = ply:GetActiveWeapon()
	return IsValid(wep) and wep:GetClass() == "gmod_tool"
end

hook.Add("KeyPress", "SpaceGrid.TapUse", function(ply, key)
	if key == IN_USE then
		ply.SGUseAt = CurTime()
	elseif key == IN_ATTACK or key == IN_ATTACK2 or key == IN_RELOAD then
		ply.SGUseAt = nil      -- Use + click: the tool's
	end
end)

hook.Add("KeyRelease", "SpaceGrid.TapUse", function(ply, key)
	if key ~= IN_USE then return end
	local at = ply.SGUseAt
	ply.SGUseAt = nil
	-- (a door or gate takes a longer press too - E on a gate seemed to do nothing)
	if not at or ply:InVehicle() then return end
	local held = CurTime() - at
	local wep = ply:GetActiveWeapon()
	if not (IsValid(wep) and wep:GetClass() == "gmod_tool") then return end   -- (any other weapon: the game's own Use has done it)
	local tr = ply:GetEyeTrace()
	local e = tr.Entity
	local near = IsValid(e) and tr.HitPos:DistToSqr(ply:EyePos()) <= REACH * REACH
	if not (near and e.SpaceGridDoor) then
		local s = SpaceGrid.SheetOnRay(ply:EyePos(), ply:GetAimVector(), REACH, ply)
		if s then e, near = s, true end
	end
	if not near then return end
	if not (e.SpaceGridHull or e.SpaceGridDoor) or not e.Use then return end
	if held > (e.SpaceGridDoor and TAP_DOOR or TAP) then return end
	ply.SGTapUse = true
	e:Use(ply, ply, USE_ON, 1)
	ply.SGTapUse = nil
end)
