-- SpaceGrid: the boarding tube (part o_boarding, the end piece of a corridor S). It belongs to its part of a hull
-- (lua/spacegrid/sv_devices.lua makes and removes it with the part) and rides on the ship.
-- Fire: the head shoots out along the piece (part +x, out of the ship), the bellows unfold behind it, up to ~1000
-- units. It stops at the first surface of another ship (or any big solid thing that is not the own ship); there the
-- four claws spread and bite and the tube seals. If the head meets the closed end of another SpaceGrid ship (an end
-- cap, or an end already open) whose floor lines up with the tube's, that end opens and the shutter in the head
-- opens: players walk through. On a plain wall it only holds. Nothing in reach: it folds back.
-- On any other flat wall of a SpaceGrid ship (docked flat and airtight even at a slant, an opening welded and cut
-- into the other hull): the head turns flat onto the wall (up to TILT degrees), the tube checks
-- the spot (a plain wall plate big enough for the head, a room behind it, its floor in line with the tube's), welds
-- its rim on (WELD_T) and cuts an opening (CUT_T) - a breach of the other ship that is sealed by the tube
-- (sv_breach.lua B.Cut): walkable, no air lost. Anywhere else, or a spot that does not do, it tells the one who fired
-- it why and pulls back. The tube can be shot off (TUBE_HP): it tears loose and folds back, the opening it leaves is a
-- hole in the other ship that loses its air until it is welded shut. Torn off, it fires again after REPAIR_T.
-- The ships are not tied together: while the other ship stays where it was to this one (the tube follows a little
-- give in its length) the tube holds; pulled apart, turned away, or either ship gone or destroyed, the claws let go and
-- the tube folds back - as on Retract. The other ship's end is shut again when it lets go (once nobody stands in it).
-- Walkable: nothing of the tube is a physics body (a parented body does not collide). The entity is the tube's floor,
-- walls, roof and the head's frame and shutter: boxes for traces and walking players (TestCollision with
-- SpaceGrid.BoxHit, as doors and lifts), sized to the tube's length. Who stands on it while the ship flies is carried
-- with it (below: SetupMove), where StarCore's walk does not already do it.
-- Wiremod: inputs Fire, Retract; outputs Extended, Attached, Length (how far the head is out), Health (0..1).
AddCSLuaFile()

ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "SpaceGrid Boarding Tube"
ENT.Author = "SpaceGrid"
ENT.Spawnable = false
ENT.DoNotDuplicate = true      -- a pasted hull makes its devices itself
ENT.PhysgunDisabled = true
ENT.SpaceGridDoor = true       -- for the build tool and the Remover it stands for its ship, as a door does
ENT.SGShipWeapon = false       -- not a gun: StarCore's fire control leaves it alone
ENT.SGCarries = true           -- who stands on it is carried with the ship (SetupMove below)
ENT.RenderGroup = RENDERGROUP_OPAQUE

-- the numbers of the models (section 8), in part space (+x out)
local MDL_HEAD = "models/spacegrid/w_boarding_head.mdl"
local MDL_CLAW_BASE = "models/spacegrid/w_boarding_claw_base.mdl"   -- the four brackets on the head
local MDL_CLAW_ARM = "models/spacegrid/w_boarding_claw_arm.mdl"
local MDL_CLAW_FORE = "models/spacegrid/w_boarding_claw_fore.mdl"
local MDL_CLAW_RAM = "models/spacegrid/w_boarding_claw_ram.mdl"     -- a ram's barrel and its rod: both rams of a claw
local MDL_CLAW_ROD = "models/spacegrid/w_boarding_claw_rod.mdl"
local MDL_SEG = "models/spacegrid/w_boarding_seg.mdl"
local MDL_FOLD = "models/spacegrid/w_boarding_fold.mdl"
local MDL_DOOR = "models/spacegrid/w_boarding_door.mdl"
local MDL_GIMBAL = "models/spacegrid/w_boarding_gimbal.mdl"
local MDL_HOOP = "models/spacegrid/w_boarding_hoop.mdl"
local MDL_NECKF = "models/spacegrid/w_boarding_neck_fold.mdl"
local MDL_STRUT = "models/spacegrid/w_boarding_strut.mdl"
local MDL_ROD = "models/spacegrid/w_boarding_rod.mdl"
local MDL_CUTTER = "models/spacegrid/w_boarding_cutter.mdl"
local MDL_TORN = "models/spacegrid/w_boarding_seg_torn.mdl"
local MDL_PLATE = "models/spacegrid/boarding_cut_plate.mdl"
local X0 = 40            -- the tube begins at the collar's face
-- (models: a gimbal ring and a bending neck sit between the bellows and the head; folded the tube is 33 longer.
-- Going out, the neck unfolds first (NECK_OUT), then the bellows run out. contract_models.md section 3)
local BELLOWS0 = 84      -- the bellows' end at rest
local HEAD0 = 117        -- the head's back at rest (bellows end + ring 6 + packed neck 20 + 7)
local LIP = 136          -- the head's sealing lip at rest (the head is 19 deep)
local NECK_OUT = 36      -- the neck: 20 packed, 56 out
local SEG = 128          -- a segment's length
local DMAX = 980         -- the farthest the head goes out (the lip at 1083)
local OUT, BACK = 700, 300           -- units a second, out and back
local SEAL_T = 0.5                   -- from the bite to the seal (and the shutter opening)
local IN_W, FLOOR, CEIL = 56, -55.2, 56   -- inside: as a corridor S's
local OPEN_H = 47                    -- the head's opening: 94 x 94
local CLAWS = { Vector(8, 0, 67), Vector(8, -67, 0), Vector(8, 0, -67), Vector(8, 67, 0) }   -- hinges in head space
local GIVE = 30                      -- how far the ships may shift sideways at the head before it lets go
local TURN = math.cos(math.rad(12))  -- ... or turn against each other
local TILT = 30                      -- the head lies flat on a wall turned this far against the tube at most
local WELD_T, CUT_T = 3, 2.5         -- seconds: the rim welded on, then the opening cut
local TUBE_HP = 2500                 -- damage (as it counts on a hull) that tears the tube off
local REPAIR_T = 20                  -- seconds after it folded back torn, it can fire again
local CUT_W, CUT_H = 52, 100         -- the opening: half width, height from the other ship's floor (breach4 of the kit)
local STEP = 16                      -- the other ship's floor this far above or below the tube's at most
local NONE, WELD, CUT, THROUGH = 0, 1, 2, 3   -- the work at the head (Phase)

local FOLDED, OUTS, ATTACHED, BACKS = 0, 1, 2, 3

function ENT:SetupDataTables()
	self:NetworkVar("Int", 0, "State")
	self:NetworkVar("Float", 0, "D0")       -- how far out the head was when the state began
	self:NetworkVar("Float", 1, "T0")       -- when the state began
	self:NetworkVar("Float", 2, "DGoal")    -- where it goes (attached: where it is)
	self:NetworkVar("Float", 3, "ClawAt")   -- when the claws began to spread or close
	self:NetworkVar("Bool", 0, "ClawOpen")
	self:NetworkVar("Bool", 1, "Open")      -- the shutter open, the way into the other ship free
	self:NetworkVar("Int", 1, "Phase")      -- welding, cutting, cut through (NONE..THROUGH)
	self:NetworkVar("Float", 5, "PhaseAt")  -- when the phase began
	self:NetworkVar("Float", 6, "Hp")       -- 1 whole .. 0 torn off
	self:NetworkVar("Angle", 0, "HeadAng")  -- the head against the tube (turned flat onto a slanted wall)
	self:NetworkVar("Float", 7, "Reach")    -- how far the tube's floor and walls go on past the lip to the slanted wall
end

-- how far the head is out now (both sides work it out the same way from the state's start)
function ENT:SGD(now)
	local st = self:GetState()
	if st == FOLDED then return 0 end
	if st == ATTACHED then return self:GetDGoal() end
	local t = math.max((now or CurTime()) - self:GetT0(), 0)
	return math.Approach(self:GetD0(), self:GetDGoal(), (st == OUTS and OUT or BACK) * t)
end

-- The claws' linkage: two joints each - the arm on the head's bracket, the forearm with the teeth on the arm - and a
-- ram on each joint. Claw space: x along the head's axis, z away from it, the origin = the shoulder pin (CLAWS).
-- The lengths and pins are the models' (tools/sg_models.py, WPN_BC_*). Angles in degrees: a = the arm out of its
-- rest along the tube, b = the forearm against the arm. The server knows only "open since ClawAt": the movement is
-- drawn from these numbers.
local CL = {
	L1 = 27, L2 = 22,                 -- shoulder pin to elbow pin, elbow pin to the teeth's points
	A1X = -17.5, A1Z = 1,             -- ram 1: its barrel's pin on the bracket (claw space) ...
	B1X = 4.157, B1Z = 2.4,           -- ... its rod's pin on the arm (arm space: x to the elbow)
	A2X = 9.5, A2Z = 2.2,             -- ram 2: its barrel's pin on the arm ...
	HX = -4.432, HZ = 0.781,          -- ... its rod's pin on the forearm's heel (forearm space: x to the points)
	WALL = 11,                        -- the lip's plane (the other ship's wall) in claw space
	FOLD_A = 0, FOLD_B = -125,        -- at rest round the head
	OPEN_A = 104, OPEN_B = -55,       -- spread while the head flies
	TOUCH_A = 111, TOUCH_B = -131,    -- the points on the wall ...
	BITE_A = 93.3, BITE_B = -135.3,   -- ... and sunk into it (3.8 deep)
	FREE_A = 113, FREE_B = -117,      -- pulled out again
	LIFT = 6,                         -- the arm leans this far back while the forearm swings down to the wall
	STEP = 0.08,                      -- the four touch down one after the other, this far apart
	REACH_AT = 0.04, REACH_T = 0.22,  -- after the head stopped: when the reach forward begins, how long it takes
	HOME_AT = 0.45, HOME_T = 0.6,     -- letting go: when the fold home begins, how long it takes
	SKIP = 0.6,                       -- nothing bitten: the way home begins this far into the letting go
	ORDER = { [0] = 0, 2, 1, 3 },     -- which claw comes when (opposite ones after each other)
}
SpaceGrid.BoardingClaw = CL
local msin, mcos, mexp, mrad = math.sin, math.cos, math.exp, math.rad
local atan2 = math.atan2 or math.atan

-- 0 -> 1 as a damped spring answers a push (w = how fast, z = how damped: below 1 it swings over and settles)
local function spring(t, w, z)
	if t <= 0 then return 0 end
	local wd = w * math.sqrt(1 - z * z)
	return 1 - mexp(-z * w * t) * (mcos(wd * t) + z * w / wd * msin(wd * t))
end

local function ease(u)
	if u <= 0 then return 0 elseif u >= 1 then return 1 end
	return u * u * (3 - 2 * u)
end

-- spread: the arm swings out and over and settles, the forearm opens a moment later
local function clawOpened(t, k)
	return CL.OPEN_A * spring(t - 0.04 - 0.02 * k, 14, 0.65),
		CL.FOLD_B + (CL.OPEN_B - CL.FOLD_B) * spring(t - 0.1 - 0.02 * k, 15, 0.7)
end

-- the pose that brings the teeth's points to (x, z) of claw space, the elbow up - nil = out of the claw's reach
local function clawReach(x, z)
	local d = math.sqrt(x * x + z * z)
	if d > CL.L1 + CL.L2 - 2 or d < 17.5 then return nil end
	local a = atan2(z, x) + math.acos(math.Clamp((CL.L1 * CL.L1 + d * d - CL.L2 * CL.L2) / (2 * CL.L1 * d), -1, 1))
	return math.deg(a), math.deg(atan2(z - CL.L1 * msin(a), x - CL.L1 * mcos(a)) - a)
end

-- What a claw bites into, as the poses { TA, TB, BA, BB, FA, FB, tz } (touching, bitten, pulled out; tz = where it touches):
-- the wall it stands before (x = how far away), or - a ship no bigger than the head - its edge: over it, down onto its roof
-- (x, z = the point on the roof). false = out of reach: that claw stays spread.
function SpaceGrid.BoardingClawGoal(x, z)
	local ta, tb, ba, bb, fa, fb
	if z then
		ta, tb = clawReach(x + 1, z + 6)
		ba, bb = clawReach(x, z)
		fa, fb = clawReach(x + 1, z + 11)
	else
		ta, tb = clawReach(x, 17.7)
		ba, bb = clawReach(x + 3.8, 12.2)
		fa, fb = clawReach(x + 0.4, 23.3)
	end
	if not (ta and ba and fa) then return false end
	return { TA = ta, TB = tb, BA = ba, BB = bb, FA = fa, FB = fb, tz = z or 17.7 }
end
local WALL_GOAL = { TA = CL.TOUCH_A, TB = CL.TOUCH_B, BA = CL.BITE_A, BB = CL.BITE_B, FA = CL.FREE_A, FB = CL.FREE_B, tz = 17.7 }

-- The pose (a, b) of claw k (0..3), t seconds into a phase (goal: what it bites into, BoardingClawGoal; nil = a wall at the lip):
-- 0 = the head flies out, the claws spread; 1 = the bite (t since the head stopped, lead = how long it flew before);
-- 2 = letting go and folding home; 3 = the way home with nothing bitten. Pure maths (tests and films call it too).
function SpaceGrid.BoardingClawPose(phase, t, k, lead, goal)
	k = k or 0
	if goal == nil then goal = WALL_GOAL end
	if phase == 0 then return clawOpened(t, k) end
	if phase == 1 then
		local a, b = clawOpened((lead or 9) + t, k)
		-- the head stopped at once: the spread arms nod forward and swing back
		a = a - 5 * (a / CL.OPEN_A) * mexp(-9 * t) * msin(36 * t)
		local s = t - CL.REACH_AT - CL.ORDER[k] * CL.STEP
		if s <= 0 or not goal then return a, b end
		-- the reach forward: the arm leans back while the forearm swings down (its points pass the wall's line before
		-- it), then the arm pushes them onto the wall, faster and faster
		local u = math.min(s / CL.REACH_T, 1)
		local w = math.max(u - 0.45, 0) / 0.55
		local f = a + b
		a = a + (goal.TA + CL.LIFT * (1 - w * w) - a) * ease(u / 0.55)
		b = f + (goal.TA + goal.TB - f) * ease(u / 0.85) - a
		s = s - CL.REACH_T
		if s <= 0 then return a, b end
		-- touched: a short shudder; then the arm pushes, the forearm closes, the points sink in with a jerk and settle
		local c = spring(s - 0.03, 40, 0.5)
		return a + (goal.BA - goal.TA) * c + 1.1 * mexp(-16 * s) * msin(60 * s), b + (goal.BB - goal.TB) * c
	end
	if phase == 3 then t = t + CL.SKIP end
	-- the points pull free first (the last to bite first), the arms open, then they fold home one after the other
	local r = (3 - CL.ORDER[k]) * 0.05
	local u = ease((t - r) / 0.12)
	local a, b = CL.OPEN_A, CL.OPEN_B
	if goal then a, b = goal.BA + (goal.FA - goal.BA) * u, goal.BB + (goal.FB - goal.BB) * u end
	u = ease((t - 0.1 - r) / 0.3)
	a, b = a + (CL.OPEN_A - a) * u, b + (CL.OPEN_B - b) * u
	local h = t - CL.HOME_AT - CL.ORDER[k] * 0.09
	if h > 0 then
		a = a + (CL.FOLD_A - a) * ease(h / CL.HOME_T)
		b = b + (CL.FOLD_B - b) * ease((h + 0.05) / (CL.HOME_T * 0.8))
		h = h - CL.HOME_T
		if h > 0 then a = a + 1.6 * mexp(-11 * h) * math.abs(msin(26 * h)) end   -- (it drops onto its rest and settles)
	end
	return a, b
end

-- where a pose puts the joints (claw space): the elbow, the forearm's angle, the rams' pins on the arm and on the heel
local function clawSolve(a, b)
	local f = a + b
	local ca, sa, cf, sf = mcos(mrad(a)), msin(mrad(a)), mcos(mrad(f)), msin(mrad(f))
	local ex, ez = CL.L1 * ca, CL.L1 * sa
	return ex, ez, f, CL.B1X * ca - CL.B1Z * sa, CL.B1X * sa + CL.B1Z * ca, CL.A2X * ca - CL.A2Z * sa, CL.A2X * sa + CL.A2Z * ca,
		ex + CL.HX * cf - CL.HZ * sf, ez + CL.HX * sf + CL.HZ * cf
end

-- for tests: the elbow (x, z), the teeth's points (x, z; x - CL.WALL = how deep in the wall), the two rams' lengths
function SpaceGrid.BoardingClawSolve(a, b)
	local ex, ez, f, b1x, b1z, a2x, a2z, b2x, b2z = clawSolve(a, b)
	local x1, z1, x2, z2 = b1x - CL.A1X, b1z - CL.A1Z, b2x - a2x, b2z - a2z
	return ex, ez, ex + CL.L2 * mcos(mrad(f)), ez + CL.L2 * msin(mrad(f)), math.sqrt(x1 * x1 + z1 * z1), math.sqrt(x2 * x2 + z2 * z2)
end

-- when claw k touches the wall, in seconds after the head stopped
function SpaceGrid.BoardingClawTouch(k)
	return CL.REACH_AT + CL.ORDER[k] * CL.STEP + CL.REACH_T
end
-- (end of the claws' linkage)

-- the solid boxes (part space) for a head `d` out: floor, roof, the two walls, the head's frame round its opening, its
-- shutter while it is shut, and a short step over the gap into the other ship while the way is open
local function makeBoxes(d, open, reach)
	local back, lip = HEAD0 + d, LIP + d
	local far = lip + (reach or 0)
	local list = {
		{ Vector(X0, -64, -64), Vector(far, 64, FLOOR) },
		{ Vector(X0, -64, CEIL), Vector(far, 64, 64) },
		{ Vector(X0, IN_W, FLOOR), Vector(far, 64, CEIL) },
		{ Vector(X0, -64, FLOOR), Vector(far, -IN_W, CEIL) },
		{ Vector(back, -IN_W, FLOOR), Vector(lip, IN_W, -OPEN_H) },
		{ Vector(back, -IN_W, OPEN_H), Vector(lip, IN_W, CEIL) },
		{ Vector(back, OPEN_H, -OPEN_H), Vector(lip, IN_W, OPEN_H) },
		{ Vector(back, -IN_W, -OPEN_H), Vector(lip, -OPEN_H, OPEN_H) },
	}
	if open then
		list[#list + 1] = { Vector(lip, -OPEN_H, -64), Vector(lip + 20, OPEN_H, -56) }
	else
		list[#list + 1] = { Vector(back + 4, -OPEN_H, -OPEN_H), Vector(back + 12, OPEN_H, OPEN_H) }
	end
	return list
end

function ENT:SGBoxes()
	local d = self:SGD()
	local open = self:GetOpen()
	local reach = self:GetReach()
	local key = (math.floor(d * 4) * 2 + (open and 1 or 0)) * 256 + math.floor(reach)
	if self.SGBoxKey ~= key or not self.SGBoxList then
		self.SGBoxKey = key
		self.SGBoxList = makeBoxes(d, open, reach)
	end
	return self.SGBoxList, d
end

function ENT:Initialize()
	self:EnableCustomCollisions(true)
	if SERVER then
		self:SetModel(MDL_HEAD)
		self:SetMoveType(MOVETYPE_NONE)
		self:SetSolid(SOLID_OBB)
		self:DrawShadow(false)
		self:SGBounds(0)
		self:SetUseType(SIMPLE_USE)
		self:SetHp(1)
		self.SGHp = TUBE_HP
		self.SGInput = { Fire = 0, Retract = 0 }
		self.SGOut = {}
		if WireLib then
			self.Inputs = WireLib.CreateInputs(self, { "Fire", "Retract" })
			self.Outputs = WireLib.CreateOutputs(self, { "Extended", "Attached", "Length", "Health" })
		end
	end
	if CLIENT then self:SetRenderBounds(Vector(-2, -110, -110), Vector(150, 110, 110)) end
end

-- rays and walking players alike (a parented entity's plain box is not seen by rays: spacegrid_field.lua); the
-- nearest of the boxes
function ENT:TestCollision(start, delta, isbox, extents)
	local best
	for _, b in ipairs(self:SGBoxes()) do
		local h = SpaceGrid.BoxHit(self, start, delta, isbox, extents, b[1], b[2])
		if h and (not best or h.Fraction < best.Fraction) then best = h end
	end
	return best
end

-- Who stands on the tube is carried with it while the ship moves (the tube rides on the hull: nothing else moves him).
-- In the ship's own box StarCore's walk (sh_walk.lua) already carries him with the hull - the same move, so not twice.
-- (on the server only: a player's own game in a hosted game is corrected by it, as for a lift)
if SERVER then hook.Add("SetupMove", "SpaceGrid.BoardingWalk", function(ply, mv)
	local g = ply:GetGroundEntity()
	local last = ply.SGTubeWalk
	if not (IsValid(g) and g.SGCarries) or ply:InVehicle() or ply:GetMoveType() ~= MOVETYPE_WALK then
		if last then ply.SGTubeWalk = nil end
		return
	end
	local pos, ang = g:GetPos(), g:GetAngles()
	local walk = StarCore and StarCore.WalkShipOf
	local byCore = walk and IsValid(walk(ply))
	if last and last.e == g and not byCore and (last.pos ~= pos or last.ang ~= ang) then
		local o = mv:GetOrigin()
		local np = LocalToWorld(WorldToLocal(o, angle_zero, last.pos, last.ang), angle_zero, pos, ang)
		local dd = np:DistToSqr(o)
		if dd > 1e-4 and dd < 300 * 300 then mv:SetOrigin(np) end
	end
	if last then last.e, last.pos, last.ang = g, pos, ang else ply.SGTubeWalk = { e = g, pos = pos, ang = ang } end
end) end

if SERVER then
	local function topOf(e)
		local n = 0
		while IsValid(e:GetParent()) and n < 8 do e, n = e:GetParent(), n + 1 end
		if e.SpaceGridKeel and IsValid(e.SGHull) then e = e.SGHull end
		return e
	end

	function ENT:SGSounds()
		local w = SpaceGrid.Sounds and SpaceGrid.Sounds.weapons
		return w and w[self:GetClass()]
	end

	function ENT:SGBounds(d)
		self:SetCollisionBounds(Vector(X0, -64, -64), Vector(LIP + d + 20 + self:GetReach(), 64, 64))
	end

	-- a thing of the own ship
	function ENT:SGIsOwn(e)
		if e == self then return true end
		local hull = self:GetParent()
		if IsValid(hull) and (topOf(e) == hull or e == hull.SGKeel) then return true end
		local W = SpaceGrid.Weapons
		local ship = W and W.ShipOf and W.ShipOf(self)
		return ship ~= nil and IsValid(ship) and W.ShipOf(e) == ship
	end

	-- what stops the head: another ship, the map, a big solid thing - not the own ship, people, small loose things
	function ENT:SGStopsAt(e)
		if not IsValid(e) then return true end
		if self:SGIsOwn(e) or e:IsPlayer() or e:IsNPC() or e:IsWeapon() then return false end
		local top = topOf(e)
		if top.SpaceGridHull then return true end
		if StarCore and StarCore.PartCore and IsValid(StarCore.PartCore[e]) then return true end
		local cls = e:GetClass()
		if cls == "shield" or cls == "ship_shield" or cls == "shield_core_buble" or cls == "event_horizon" then return false end
		return e:BoundingRadius() >= 80
	end

	-- the head going from d0 to d1: the first stop on five lines (the middle and the four sides of its lip)
	local LINES = { { 0, 0 }, { 52, 0 }, { -52, 0 }, { 0, 52 }, { 0, -52 } }
	function ENT:SGProbe(d0, d1)
		local filter = function(e) return self:SGStopsAt(e) end
		local best, btr
		for _, l in ipairs(LINES) do
			local s = self:LocalToWorld(Vector(LIP + d0 - 2, l[1], l[2]))
			local e = self:LocalToWorld(Vector(LIP + d1 + 2, l[1], l[2]))
			local tr = util.TraceLine({ start = s, endpos = e, filter = filter, mask = MASK_SOLID })
			if tr.Hit and not tr.HitSky then
				local hd = d0 - 2 + (d1 - d0 + 4) * tr.Fraction
				if not best or hd < best then best, btr = hd, tr end
			end
		end
		return best, btr
	end

	-- an opening of another SpaceGrid ship in front of the head, a lip `d` out: its key and whether it is shut (an end
	-- cap). It must face the head, its floor must line up with the tube's (one steps over), the head's opening must
	-- lie inside it.
	function ENT:SGFindEntry(h, d)
		if not (IsValid(h) and h.SpaceGridHull and h.SG and h.SG.parts and not h.SGWreck) then return nil end
		local P = self:LocalToWorld(Vector(LIP + d, 0, 0))
		local D, U, R = self:GetForward(), self:GetUp(), -self:GetRight()
		local ours = P + U * FLOOR
		local hang = h:GetAngles()
		local ends = h.SG.ends or {}
		local best, bkey, bshut, bport
		-- (one opening: its score, or nil)
		local function try(f, shut)
			local pt = SpaceGrid.PortTypes[f.type]
			if not pt or pt.mount or not f.up then return nil end
			local Wd = LocalToWorld(f.dir, angle_zero, vector_origin, hang)
			local Wu = LocalToWorld(f.up, angle_zero, vector_origin, hang)
			if Wd:Dot(D) >= -0.9 or Wu:Dot(U) <= 0.9 then return nil end
			local W = h:LocalToWorld(f.pos)
			local rel = W - P
			local along = rel:Dot(D)   -- (shut: the cap lies before the opening, 16 deep)
			local up = (W - Wu * (pt.h / 2 - 8) - ours):Dot(U)
			local side = rel:Dot(R)
			if along <= -8 or along >= (shut and 40 or 20) or math.abs(up) > 12 or math.abs(side) > pt.w / 2 - OPEN_H + 8 then return nil end
			return math.abs(along) + math.abs(side)
		end
		for _, part in pairs(h.SG.parts) do
			for i, f in ipairs(part.ports or {}) do
				local key = not part.links[i] and SpaceGrid.PortKey(f.pos)
				local e = key and ends[key]
				local shut = (e and not e.joint) and true or false   -- (a linked port has no key: e is false then, not an end)
				local score = key and (shut or SpaceGrid.PortBare(h.SG, part, i)) and try(f, shut)
				if score and (not best or score < best) then best, bkey, bshut, bport = score, key, shut, { pos = f.pos, dir = f.dir } end
			end
		end
		return bkey, bshut, bport
	end

	-- tell the one who fired the tube (E on it, else the ship's owner) a message key
	function ENT:SGTell(key)
		local ply = self.SGUser
		if not (IsValid(ply) and ply:IsPlayer()) then
			local W = SpaceGrid.Weapons
			ply = W and W.OwnerOf and W.OwnerOf(self)
		end
		if IsValid(ply) and ply:IsPlayer() then SpaceGrid.Say(ply, key) end
	end

	-- a thin wall plate of one of h's parts at q (hull space, just inside the wall) whose outside face lies at `face` on
	-- axis k (the face looking towards sgn): the part and the plate's box in hull space
	local AX = { "x", "y", "z" }
	local function wallBox(h, q, k, sgn, face, any)
		for _, p in pairs(h.SG.parts) do
			if q.x > p.mn.x - 1 and q.x < p.mx.x + 1 and q.y > p.mn.y - 1 and q.y < p.mx.y + 1 and q.z > p.mn.z - 1 and q.z < p.mx.z + 1 then
				local def = SpaceGrid.Parts[p.t]
				for _, b in ipairs(def and def.boxes or {}) do
					local c1 = LocalToWorld(b[1], angle_zero, p.pos, p.ang)
					local c2 = LocalToWorld(b[2], angle_zero, p.pos, p.ang)
					local mn = Vector(math.min(c1.x, c2.x), math.min(c1.y, c2.y), math.min(c1.z, c2.z))
					local mx = Vector(math.max(c1.x, c2.x), math.max(c1.y, c2.y), math.max(c1.z, c2.z))
					if q:WithinAABox(mn, mx) and (any or mx[k] - mn[k] <= 12) and math.abs((sgn > 0 and mx[k] or mn[k]) - face) < 1.5 then
						return p, mn, mx
					end
				end
			end
		end
	end

	-- where the head lies on a plain wall of ship h (head `d` out): the opening to cut, or nil and why (a message key).
	-- The wall must stand square in its ship, be one flat plate wherever the head's lip and the opening lie, have a room
	-- behind it whose floor is in line with the tube's (one steps over), and that room must be free just inside.
	function ENT:SGCutPlan(h, d)
		if not (IsValid(h) and h.SpaceGridHull and h.SG and h.SG.parts and not h.SGWreck) then return nil, "say.boarding_no_wall" end
		local D, U = self:GetForward(), self:GetUp()
		local P = self:LocalToWorld(Vector(LIP + d, 0, 0))
		local only = function(e) return topOf(e) == h end
		local tr = util.TraceLine({ start = P - D * 40, endpos = P + D * 60, filter = only, mask = MASK_SOLID })
		if not tr.Hit then return nil, "say.boarding_no_wall" end
		if tr.HitNormal:Dot(-D) < math.cos(math.rad(TILT + 2)) then return nil, "say.boarding_steep" end
		local hp = h:GetPos()
		local ln = h:WorldToLocal(hp + tr.HitNormal)
		local k, best = nil, 0
		for _, a in ipairs(AX) do if math.abs(ln[a]) > best then k, best = a, math.abs(ln[a]) end end
		if best < 0.99 then return nil, "say.boarding_no_wall" end
		local sgn = ln[k] > 0 and 1 or -1
		local n = Vector(0, 0, 0)
		n[k] = sgn
		local lp = h:WorldToLocal(tr.HitPos)
		local face = lp[k]
		-- up and across on the wall: the ship's axis nearest to the tube's up, and the other one
		local hu = h:WorldToLocal(hp + U)
		local av, ah, bv = nil, nil, -1
		for _, a in ipairs(AX) do if a ~= k and math.abs(hu[a]) > bv then av, bv = a, math.abs(hu[a]) end end
		for _, a in ipairs(AX) do if a ~= k and a ~= av then ah = a end end
		local su = hu[av] > 0 and 1 or -1
		local up = Vector(0, 0, 0)
		up[av] = su
		-- the room behind, and its floor
		local rp = lp - n * 40
		if SpaceGrid.SealedAt(h, rp) == nil then return nil, "say.boarding_no_room" end
		local ftr = util.TraceLine({ start = h:LocalToWorld(rp), endpos = h:LocalToWorld(rp - up * 170), filter = only, mask = MASK_SOLID })
		if not ftr.Hit then return nil, "say.boarding_no_room" end
		local fl = h:WorldToLocal(ftr.HitPos)[av]
		local tf = h:WorldToLocal(P + U * FLOOR)[av]
		if math.abs(fl - tf) > STEP then return nil, "say.boarding_floor" end
		-- the opening: from that floor up, either side of the head's middle; a plain plate wherever it and the lip lie
		local c = Vector(lp)
		c[k] = face
		c[av] = fl + su * CUT_H / 2
		local thick = 0
		-- (the opening only through a thin plate; the lip needs only a flat face - above and below a corridor's side wall
		-- it lies on the thick floor and roof plates)
		local function plate(base, u, v, lip)
			local q = Vector(base)
			q[ah] = base[ah] + u
			q[av] = base[av] + su * v
			q[k] = face - sgn * 2
			local p, mn, mx = wallBox(h, q, k, sgn, face, lip)
			if p and not lip then thick = math.max(thick, mx[k] - mn[k]) end
			return p
		end
		for _, u in ipairs({ -CUT_W + 4, -CUT_W / 2, 0, CUT_W / 2, CUT_W - 4 }) do
			for _, v in ipairs({ -CUT_H / 2 + 3, -CUT_H / 4, 0, CUT_H / 4, CUT_H / 2 - 3 }) do
				if not plate(c, u, v) then return nil, "say.boarding_small" end
			end
		end
		local hc = Vector(lp)
		hc[k] = face
		for _, o in ipairs({ { -60, -60 }, { 60, -60 }, { -60, 60 }, { 60, 60 }, { 0, 60 }, { 0, -60 }, { 60, 0 }, { -60, 0 } }) do
			if not plate(hc, o[1], o[2], true) then return nil, "say.boarding_small" end
		end
		-- free just inside (no furniture, no other wall in the way)
		for _, u in ipairs({ -CUT_W + 12, 0, CUT_W - 12 }) do
			for _, v in ipairs({ -CUT_H / 2 + 10, 0, CUT_H / 2 - 10 }) do
				local q = Vector(c)
				q[ah] = c[ah] + u
				q[av] = c[av] + su * v
				q = q - n * (thick + 3)
				local t2 = util.TraceLine({ start = h:LocalToWorld(q), endpos = h:LocalToWorld(q - n * 36), filter = only, mask = MASK_SOLID })
				if t2.Hit then return nil, "say.boarding_blocked" end
			end
		end
		local part = SpaceGrid.StatePartAt(h.SG, c - n * 30, 0)
		if not part then return nil, "say.boarding_no_room" end
		local mn, mx = Vector(c), Vector(c)
		local a1, a2 = face - sgn * (thick + 2), face + sgn * 2
		mn[k], mx[k] = math.min(a1, a2), math.max(a1, a2)
		mn[ah], mx[ah] = c[ah] - CUT_W, c[ah] + CUT_W
		local v0, v1 = fl, fl + su * CUT_H
		mn[av], mx[av] = math.min(v0, v1), math.max(v0, v1)
		return { part = part, c = c, n = n, mn = mn, mx = mx }
	end

	-- shot at: torn off when it has taken TUBE_HP (counted as on a hull); only while it is out
	function ENT:OnTakeDamage(dmg)
		if self:GetState() == FOLDED or self.SGTorn then return end
		local W = SpaceGrid.Weapons
		local f = (StarGate and StarGate.HullFactor and StarGate.HullFactor(dmg)) or (W and W.HullFactor and W.HullFactor(dmg)) or 1
		self.SGHp = (self.SGHp or TUBE_HP) - dmg:GetDamage() * f
		self:SetHp(math.Clamp(self.SGHp / TUBE_HP, 0, 1))
		if self.SGHp <= 0 then self:SGTear() end
	end

	function ENT:SGTear()
		local d = self:SGD()
		for i = 1, 4 do
			local fx = EffectData()
			fx:SetOrigin(self:LocalToWorld(Vector(X0 + (HEAD0 + d - X0) * i / 4, math.Rand(-40, 40), math.Rand(-40, 40))))
			fx:SetNormal(VectorRand())
			fx:SetMagnitude(3)
			fx:SetScale(2)
			util.Effect(i % 2 == 0 and "ManhackSparks" or "MetalSpark", fx, true, true)
		end
		local fx = EffectData()
		fx:SetOrigin(self:LocalToWorld(Vector(HEAD0 + d * 0.5, 0, 0)))
		util.Effect("cball_explode", fx, true, true)
		self.SGTorn = CurTime() + REPAIR_T
		self:SGTell("say.boarding_torn")
		self:SGLetGo()
	end

	-- the other ship was cut in two and the opening went with its piece (sv_breach.lua B.Carry)
	function ENT:SGMoved(oldB, hull, newB)
		local a = self.SGA
		if a and a.cutB == oldB then a.cutB, a.cutH = newB, hull end
	end

	function ENT:TriggerInput(name, value)
		if self.SGInput then self.SGInput[name] = value end
	end

	-- E on the tube (from inside at its mouth, or on its head from outside): folded, it goes out; out or holding on,
	-- it comes back - the same as Wire's Fire and Retract, without Wire
	function ENT:Use(ply)
		if not (IsValid(ply) and ply:IsPlayer()) then return end
		local now = CurTime()
		if now < (self.SGUseNext or 0) then return end
		self.SGUseNext = now + 0.5
		local st = self:GetState()
		self.SGUser = ply
		if st == FOLDED then
			local hull = self:GetParent()
			self.SGWreck0 = IsValid(hull) and hull.SGWreck == true
			self:SGShoot()
		elseif st == OUTS or st == ATTACHED then
			self:SGLetGo()
		end
	end

	function ENT:SGState(st, d0, goal)
		self:SetState(st)
		self:SetD0(d0)
		self:SetDGoal(goal)
		self:SetT0(CurTime())
	end

	function ENT:SGShoot()
		local hull = self:GetParent()
		if not IsValid(hull) or hull.SGWreck or not SpaceGrid.Weapons.On() then return end
		if self.SGTorn then
			if CurTime() < self.SGTorn then self:SGTell("say.boarding_repair") return end
			self.SGTorn = nil
		end
		self.SGHp = TUBE_HP
		self:SetHp(1)
		self:SetHeadAng(angle_zero)
		self:SetReach(0)
		self:SetPhase(NONE)
		self:SGState(OUTS, 0, DMAX)
		self.SGPrevD = 0
		-- an end of another ship already open on the way: the head stops in it (it does not fly in)
		self.SGOpenStop = nil
		local from, to = self:LocalToWorld(Vector(LIP, 0, 0)), self:LocalToWorld(Vector(LIP + DMAX + 200, 0, 0))
		local tr = util.TraceLine({ start = from, endpos = to, filter = function(e) return self:SGStopsAt(e) end, mask = MASK_SOLID })
		-- (every ship on the way is asked, not only the one the line hits: through a corridor open at both ends it hits nothing, and
		-- the head flew right through the ship)
		local far = tr.Hit and from:Distance(tr.HitPos) + 2 or DMAX + 200
		for _, h in ipairs(ents.FindByClass("spacegrid_hull")) do
			if h.SG and not self:SGIsOwn(h) then
				local key, t = SpaceGrid.OpenEndOnRay(h, from, self:GetForward(), DMAX + 200, true)
				if key and t <= far then self.SGOpenStop, far = { h = h, key = key }, t end
			end
		end
		local snd = self:SGSounds()
		if snd then SpaceGrid.Play(self:LocalToWorld(Vector(LIP, 0, 0)), snd.out, 80, 0.8) end
	end

	-- the claws bite: held where the lip touches, relative to what it touches
	function ENT:SGAttach(d, tr, other)
		-- (another player's ship only when the server allows it: else the head turns back)
		local W = SpaceGrid.Weapons
		local o0 = other or (tr and IsValid(tr.Entity) and topOf(tr.Entity)) or nil
		if IsValid(o0) and not W.MayTouchShip(W.CV.boarding, W.OwnerOf(self), o0) then
			self:SGLetGo()
			return false
		end
		d = math.Clamp(d, 0, DMAX)
		-- on a ship's wall the head goes on till its middle touches, and lies flat on it (a wall a little slanted)
		self:SetHeadAng(angle_zero)
		self:SetReach(0)
		if not other and IsValid(o0) and o0.SpaceGridHull then
			local D = self:GetForward()
			local P = self:LocalToWorld(Vector(LIP + d, 0, 0))
			local ct = util.TraceLine({ start = P - D * 4, endpos = P + D * 90, filter = function(e) return topOf(e) == o0 end, mask = MASK_SOLID })
			local cos = ct.Hit and ct.HitNormal:Dot(-D) or 0
			if ct.Hit and cos >= math.cos(math.rad(TILT + 2)) then
				d = math.Clamp(d - 4 + 94 * ct.Fraction, 0, DMAX)
				local la = self:WorldToLocal(self:GetPos() - ct.HitNormal):Angle()
				if cos < 0.9999 then
					self:SetHeadAng(Angle(math.NormalizeAngle(la.p), math.NormalizeAngle(la.y), 0))
					self:SetReach(64 * math.tan(math.acos(math.Clamp(cos, -1, 1))) + 4)
				end
			end
		end
		local now = CurTime()
		self:SGState(ATTACHED, d, d)
		self:SGBounds(d)
		self:SetClawOpen(true)
		self:SetClawAt(now)
		local lip = self:LocalToWorld(Vector(LIP + d, 0, 0))
		local o = other or (tr and IsValid(tr.Entity) and topOf(tr.Entity)) or nil
		local a = { at = now, d = d, wreck = IsValid(o) and o.SGWreck == true }
		if IsValid(o) then
			a.o = o
			a.lp = o:WorldToLocal(lip)
			local _, ra = WorldToLocal(vector_origin, self:GetAngles(), o:GetPos(), o:GetAngles())
			a.ra = ra
		else
			a.lp = lip   -- (the map)
		end
		self.SGA = a
		local snd = self:SGSounds()
		if snd then SpaceGrid.Play(lip, snd.grab, 85, 0.9) end
		local fx = EffectData()
		fx:SetOrigin(lip)
		fx:SetNormal(-self:GetForward())
		fx:SetMagnitude(2)
		util.Effect("MetalSpark", fx, true, true)
	end

	-- the seal: the tube is shut, and the way into the other ship opened where there is one
	function ENT:SGSeal()
		local a = self.SGA
		a.sealed = true
		local h = a.o
		local key, shut, port
		if a.openKey then
			key, shut = a.openKey, false
		else
			key, shut, port = self:SGFindEntry(h, a.d)
		end
		if not key then
			-- no end of a ship here: an opening is cut into the wall, where the spot does
			local plan, why = self:SGCutPlan(h, a.d)
			if not plan then
				self:SGTell(why)
				self:SGLetGo()
				return
			end
			a.plan = plan
			self:SetPhase(WELD)
			self:SetPhaseAt(CurTime())
			return
		end
		-- (the hiss of the seal only where a way opens: on a plain wall it sounded as if air got out)
		local snd = self:SGSounds()
		if snd then SpaceGrid.Play(self:LocalToWorld(Vector(LIP + a.d, 0, 0)), snd.seal, 75, 0.7) end
		if shut then
			SpaceGrid.SetEndOpen(h, key, true)
			a.entry = { h = h, key = key, port = port }
		elseif key then
			a.bare = { h = h, key = key, port = port }   -- (a bare end: sv_hull.lua, the setting for the end walls)
		end
		if IsValid(h) and h.SpaceGridHull then a.follow = CurTime() end
		self:SetOpen(true)
	end

	-- the end wall it bit into is gone (16 thick): the claws pull the head on to the frame behind it, no gap stays open
	function ENT:SGFollow()
		local a, now = self.SGA, CurTime()
		if not a.pull then
			if now - a.follow > 1 then a.follow = nil return end
			local _, ha = LocalToWorld(vector_origin, self:GetHeadAng(), vector_origin, self:GetAngles())
			local lip, F = self:LocalToWorld(Vector(LIP + a.d, 0, 0)), ha:Forward()
			local best
			for y = -1, 1 do
				for z = -1, 1 do
					if y ~= 0 or z ~= 0 then
						local s = lip + ha:Right() * (y * 60) + ha:Up() * (z * 60)
						local tr = util.TraceLine({ start = s - F * 6, endpos = s + F * 34, filter = function(e) return topOf(e) == a.o end, mask = MASK_SOLID })
						local x = tr.StartSolid and 0 or tr.Hit and tr.Fraction * 40 - 6 or nil
						if x and (not best or x < best) then best = x end
					end
				end
			end
			if not best or best < 2 then return end   -- (the ship's body is made anew a moment after its end opened)
			a.pull = { len = (best - 0.5) / math.max(F:Dot(self:GetForward()), 0.5), at = now }
			a.pull.lp = a.lp
			a.pull.dir = a.o:WorldToLocal(a.o:GetPos() + self:GetForward())
		end
		local f = math.min((now - a.pull.at) / 0.5, 1)
		a.lp = a.pull.lp + a.pull.dir * (a.pull.len * f * f * (3 - 2 * f))
		if f >= 1 then a.follow = nil end
	end

	-- let go: the claws close, the tube folds back; the other ship's end is shut again once nobody stands in it
	function ENT:SGLetGo()
		local a = self.SGA
		local d = self:SGD()
		self.SGA = nil
		self:SetOpen(false)
		self:SetPhase(NONE)
		self:SetHeadAng(angle_zero)
		self:SetReach(0)
		if a and a.cutB and SpaceGrid.Breach then SpaceGrid.Breach.Unseal(a.cutH, a.cutB) end
		if self:GetClawOpen() then
			self:SetClawOpen(false)
			self:SetClawAt(CurTime())
		end
		if a and a.entry then self.SGShut = { h = a.entry.h, key = a.entry.key, port = a.entry.port, since = CurTime() } end
		self:SGState(BACKS, d, 0)
		local snd = self:SGSounds()
		if snd then SpaceGrid.Play(self:LocalToWorld(Vector(LIP + d, 0, 0)), snd.back, 80, 0.8) end
	end

	-- is the other ship still where it was to this one? Else nil: let go. The head follows its length.
	function ENT:SGHolds()
		local a = self.SGA
		local hull = self:GetParent()
		if not IsValid(hull) or (hull.SGWreck and not self.SGWreck0) then return false end
		local A
		if a.o ~= nil then
			if not IsValid(a.o) or (a.o.SGWreck and not a.wreck) then return false end
			A = a.o:LocalToWorld(a.lp)
			local _, ra = WorldToLocal(vector_origin, self:GetAngles(), a.o:GetPos(), a.o:GetAngles())
			if ra:Forward():Dot(a.ra:Forward()) < TURN or ra:Up():Dot(a.ra:Up()) < TURN then return false end
		else
			A = a.lp
		end
		local l = self:WorldToLocal(A)
		if l.y * l.y + l.z * l.z > GIVE * GIVE then return false end
		local nd = l.x - LIP
		if nd < -12 or nd > DMAX + 12 then return false end
		nd = math.Clamp(nd, 0, DMAX)
		if math.abs(nd - self:GetDGoal()) > 0.5 then
			a.d = nd
			self:SetD0(nd)
			self:SetDGoal(nd)
			self:SGBounds(nd)
		end
		return true
	end

	-- folding back: who is in the tube beyond its shrinking end is taken back with it (never left in space)
	function ENT:SGKeepIn(d, was)
		local far = HEAD0 + d - 18
		for _, ply in ipairs(player.GetAll()) do
			if ply:Alive() and not ply:InVehicle() then
				local l = self:WorldToLocal(ply:GetPos())
				if l.x > X0 and l.x < LIP + was + 4 and l.x > far and math.abs(l.y) < 64 and l.z > -72 and l.z < 64 then
					local to = self:LocalToWorld(Vector(math.max(far, 16), math.Clamp(l.y, -40, 40), math.max(l.z, FLOOR + 1)))
					ply:SetPos(to)
				end
			end
		end
	end

	-- the other ship's end, shut again when nobody stands in its opening (at the latest after 8 s)
	function ENT:SGShutLater()
		local s = self.SGShut
		local h = s.h
		if not (IsValid(h) and h.SG) or not (h.SG.open and h.SG.open[s.key]) then self.SGShut = nil return end
		if CurTime() - s.since < 8 and s.port then
			local mid = h:LocalToWorld(s.port.pos + s.port.dir * 8)
			for _, ply in ipairs(player.GetAll()) do
				if ply:Alive() and (ply:GetPos() + Vector(0, 0, 36)):DistToSqr(mid) < 80 * 80 then return end
			end
		end
		self.SGShut = nil
		SpaceGrid.SetEndOpen(h, s.key, false)
	end

	function ENT:Think()
		local now = CurTime()
		local inp = self.SGInput
		local fire = (tonumber(inp.Fire) or 0) ~= 0
		local fireNow = fire and not self.SGFireWas
		self.SGFireWas = fire
		local back = (tonumber(inp.Retract) or 0) ~= 0
		local backNow = back and not self.SGBackWas
		self.SGBackWas = back
		local st = self:GetState()
		if st == FOLDED then
			if fireNow then
				local hull = self:GetParent()
				self.SGWreck0 = IsValid(hull) and hull.SGWreck == true
				self:SGShoot()
			end
		elseif st == OUTS then
			local d = self:SGD(now)
			local prev = self.SGPrevD or 0
			local hd, tr = self:SGProbe(prev, d)
			local os = self.SGOpenStop
			-- (an end already open on the way: the head stops in its opening)
			if os and IsValid(os.h) and SpaceGrid.OpenEndOnRay then
				local key, t = SpaceGrid.OpenEndOnRay(os.h, self:LocalToWorld(Vector(LIP, 0, 0)), self:GetForward(), DMAX + 200, true)
				if key == os.key and t and t <= d + 2 and (not hd or t < hd) then
					if self:SGAttach(t, nil, os.h) ~= false then self.SGA.openKey = key end
					self.SGOpenStop = nil
					hd = nil
				end
			end
			if self:GetState() == OUTS then
				if backNow then
					self:SGLetGo()
				elseif hd then
					self:SGAttach(hd, tr)
				elseif d >= DMAX then
					self:SGLetGo()   -- (nothing in reach)
				else
					self.SGPrevD = d
					self:SGBounds(d)
				end
			end
		elseif st == ATTACHED then
			local a = self.SGA
			if not a or backNow or not self:SGHolds() then
				self:SGLetGo()
			elseif not a.sealed and now - a.at >= SEAL_T then
				self:SGSeal()
			elseif a.follow then
				self:SGFollow()
			elseif a.plan then
				local ph, since = self:GetPhase(), now - self:GetPhaseAt()
				if ph == WELD and since >= WELD_T then
					self:SetPhase(CUT)
					self:SetPhaseAt(now)
				elseif ph == CUT and since >= CUT_T then
					local p, h = a.plan, a.o
					local b = IsValid(h) and h.SG and h.SG.parts[p.part.id] == p.part and SpaceGrid.Breach and SpaceGrid.Breach.Cut(h, p.part, p.c, p.n, p.mn, p.mx, self)
					a.plan = nil
					if not b then
						self:SGTell("say.boarding_no_wall")
						self:SGLetGo()
					else
						a.cutB, a.cutH = b, h
						-- the piece cut out falls into the room (debris: players walk through it; gone after a while)
						local plate = ents.Create("prop_physics")
						if IsValid(plate) then
							plate:SetModel(MDL_PLATE)
							plate:SetPos(h:LocalToWorld(p.c - p.n * 14))   -- (fully inside: at the wall it overlapped the tube and was pushed out)
							plate:SetAngles(h:LocalToWorldAngles(p.n:Angle()))
							plate:Spawn()
							plate:SetBodygroup(1, 1)
							plate:SetCollisionGroup(COLLISION_GROUP_WEAPON)   -- (players pass it; it still lies on the deck)
							local ph = plate:GetPhysicsObject()
							if IsValid(ph) then
								ph:SetVelocity(h:GetVelocity() - (h:LocalToWorld(p.n) - h:GetPos()):GetNormalized() * 90)
								ph:AddAngleVelocity(Vector(0, math.Rand(-40, 40), 0))
							end
							SafeRemoveEntityDelayed(plate, 90)
						end
						self:SetPhase(THROUGH)
						self:SetPhaseAt(now)
						self:SetOpen(true)
						local snd = self:SGSounds()
						if snd then SpaceGrid.Play(self:LocalToWorld(Vector(LIP + a.d, 0, 0)), snd.seal, 75, 0.7) end
					end
				end
			end
		elseif st == BACKS then
			local d = self:SGD(now)
			local was = self.SGPrevD or d
			self:SGKeepIn(d, was)
			self.SGPrevD = d
			self:SGBounds(d)
			if d <= 0 then self:SGState(FOLDED, 0, 0) end
		end
		if self.SGShut then self:SGShutLater() end
		if WireLib and self.Outputs then
			local o = self.SGOut
			st = self:GetState()
			local ext = st ~= FOLDED and 1 or 0
			local att = st == ATTACHED and self.SGA and self.SGA.sealed and 1 or 0
			local len = math.floor(self:SGD(now))
			if o.ext ~= ext then o.ext = ext WireLib.TriggerOutput(self, "Extended", ext) end
			if o.att ~= att then o.att = att WireLib.TriggerOutput(self, "Attached", att) end
			if o.len ~= len then o.len = len WireLib.TriggerOutput(self, "Length", len) end
			local hp = math.Round(self:GetHp(), 2)
			if o.hp ~= hp then o.hp = hp WireLib.TriggerOutput(self, "Health", hp) end
		end
		self:NextThink(now)
		return true
	end

	function ENT:OnRemove()
		-- (the own ship gone: the other ship's end shut at once)
		local a = self.SGA
		if a and a.cutB and SpaceGrid.Breach then SpaceGrid.Breach.Unseal(a.cutH, a.cutB) end
		local e = a and a.entry or self.SGShut
		if e and IsValid(e.h) and e.h.SG and e.h.SG.open and e.h.SG.open[e.key] then
			local h, key = e.h, e.key
			timer.Simple(0, function() if IsValid(h) then SpaceGrid.SetEndOpen(h, key, false) end end)
		end
		self.SGA, self.SGShut = nil, nil
	end
else
	local function drawAt(ent, pos, ang)
		ent:SetRenderOrigin(pos); ent:SetRenderAngles(ang)
		ent:InvalidateBoneCache(); ent:SetupBones(); ent:DrawModel()
	end

	local function model(self, key, mdl)
		local m = self[key]
		if not IsValid(m) then
			m = ClientsideModel(mdl, RENDERGROUP_OPAQUE)
			if not IsValid(m) then return nil end
			m:SetNoDraw(true)
			self[key] = m
		end
		return m
	end

	-- how the game turns an angle round an axis, found once (right-handed or not)
	local RHS
	local function rot(a, axis, deg)
		if not RHS then
			local t = Angle(0, 0, 0)
			t:RotateAroundAxis(Vector(0, 0, 1), 90)
			RHS = t:Forward().y > 0 and 1 or -1
		end
		a:RotateAroundAxis(axis, deg * RHS)
	end

	-- the claws: which phase of SpaceGrid.BoardingClawPose runs, how long already, and how long the head flew before
	function ENT:SGClaw(now)
		local st, at = self:GetState(), self:GetClawAt()
		if self:GetClawOpen() then return 1, now - at, self:GetDGoal() / OUT end
		if st == OUTS then return 0, now - self:GetT0() end
		if at > 0 and (st ~= BACKS or at >= self:GetT0() - 0.1) then return 2, now - at end
		if st == BACKS then return 3, now - self:GetT0() end
		return 2, 99
	end

	-- a spark at a point of the head's plane (y across, z up, in head space at its lip)
	local function spark(self, hp, ha, y, z, big)
		local fx = EffectData()
		fx:SetOrigin(LocalToWorld(Vector(LIP - HEAD0 + 1, y, z), angle_zero, hp, ha))
		fx:SetNormal(-ha:Forward())
		fx:SetMagnitude(big and 2 or 1)
		fx:SetScale(1)
		fx:SetRadius(big and 3 or 1)
		util.Effect(big and "ManhackSparks" or "MetalSpark", fx)
	end

	-- the head's place and angle now (turned flat onto a slanted wall)
	function ENT:SGHead(d)
		local ang = self:GetAngles()
		local _, ha = LocalToWorld(vector_origin, self:GetHeadAng(), vector_origin, ang)
		return self:LocalToWorld(Vector(HEAD0 + d, 0, 0)), ha
	end

	function ENT:Think()
		local d = self:SGD()
		local w = math.floor(d + self:GetReach())
		if self.SGBoundD ~= w then
			self.SGBoundD = w
			self:SetRenderBounds(Vector(-2, -118, -118), Vector(LIP + w + 40, 118, 118))   -- (the spread claws reach 112 from the axis)
		end
		local now = CurTime()
		local ph = self:GetPhase()
		local near = self:GetPos():DistToSqr(EyePos()) < 2500 * 2500 and not self:IsDormant()
		-- welding the rim on, then cutting: sparks, and the welding sound of the kit's hull patches
		local working = near and self:GetState() == ATTACHED and (ph == WELD or ph == CUT)
		local snd = SpaceGrid.Sounds and SpaceGrid.Sounds.breach
		if working and not self.SGWeldSnd and snd and snd.weld_loop then
			local path = snd.weld_loop
			if istable(path) then path = path[math.random(#path)] end
			self.SGWeldSnd = CreateSound(self, path)
			self.SGWeldSnd:PlayEx(0.55, 100)
		elseif not working and self.SGWeldSnd then
			self.SGWeldSnd:Stop()
			self.SGWeldSnd = nil
		end
		if working and now >= (self.SGFxNext or 0) then
			self.SGFxNext = now + 0.07
			local hp, ha = self:SGHead(d)
			local since = now - self:GetPhaseAt()
			if ph == WELD then
				-- round the lip, the weld running round it once
				local t = (since / WELD_T) * 4 % 4
				local side, f = math.floor(t), (t % 1) * 2 - 1
				local y, z
				if side == 0 then y, z = f * 62, 62 elseif side == 1 then y, z = 62, -f * 62 elseif side == 2 then y, z = -f * 62, -62 else y, z = -62, f * 62 end
				spark(self, hp, ha, y, z, math.random(3) == 1)
			else
				-- the cutter running round the opening from its bottom middle, both ways at once
				local p = math.Clamp(since / CUT_T, 0, 1)
				local B, T = FLOOR + 1, FLOOR + 1 + CUT_H
				local per = CUT_W * 2 + (T - B) * 2
				for _, s in ipairs({ 1, -1 }) do
					local l = p * per / 2
					local y, z
					if l < CUT_W then y, z = s * l, B
					elseif l < CUT_W + (T - B) then y, z = s * CUT_W, B + (l - CUT_W)
					else y, z = s * (CUT_W - (l - CUT_W - (T - B))), T end
					spark(self, hp, ha, y, z, true)
				end
			end
		end
		-- shot at: sparks out of the torn bellows, more the worse it is
		local hp01 = self:GetHp()
		if near and hp01 < 0.6 and self:GetState() ~= FOLDED and now >= (self.SGHurtNext or 0) then
			self.SGHurtNext = now + (hp01 < 0.3 and 0.25 or 0.7) * math.Rand(0.6, 1.4)
			local fx = EffectData()
			fx:SetOrigin(self:LocalToWorld(Vector(math.Rand(X0, HEAD0 + d), math.Rand(-60, 60), math.Rand(-60, 60))))
			fx:SetNormal(VectorRand())
			fx:SetMagnitude(1)
			fx:SetScale(1)
			fx:SetRadius(2)
			util.Effect("ManhackSparks", fx)
		end
		-- a claw's teeth hit the wall: a puff of sparks there (one claw a frame, in their order; not for a bite long ago)
		if near and self:GetClawOpen() then
			local at = self:GetClawAt()
			if self.SGBiteAt ~= at then self.SGBiteAt, self.SGBiteN = at, 0 end
			local n = self.SGBiteN
			for k = 0, 3 do
				if CL.ORDER[k] == n and now >= at + SpaceGrid.BoardingClawTouch(k) then
					self.SGBiteN = n + 1
					if now - at - SpaceGrid.BoardingClawTouch(k) < 0.3 then
						local goal = self:SGClawGoal(k)
						if goal == false then break end
						local hp, ha = self:SGHead(d)
						local c = CLAWS[k + 1]
						local r = 1 + (goal or WALL_GOAL).tz / 67   -- (the hinge is 67 from the axis, the points tz beyond it)
						spark(self, hp, ha, c.y * r, c.z * r, true)
						spark(self, hp, ha, c.y * r, c.z * r, false)
					end
					break
				end
			end
		end
	end

	-- a claw's piece at (x, z) of its claw space, turned deg out of the tube's line (H = the shoulder pin, F and U =
	-- the claw space's x and z in the world, axis = its hinge line)
	local cPos, cAng = Vector(), Angle()
	local function clawPiece(m, H, F, U, axis, aK, x, z, deg)
		cPos:SetUnpacked(H.x + F.x * x + U.x * z, H.y + F.y * x + U.y * z, H.z + F.z * x + U.z * z)
		cAng:Set(aK)
		rot(cAng, axis, -deg)
		drawAt(m, cPos, cAng)
	end

	-- what claw k finds before it, looked for once per bite: the wall before its teeth, else - past a ship's edge - the
	-- roof under them (own = this tube's ship, which it never bites)
	local function find(a, b, own)
		return util.TraceLine({ start = a, endpos = b, mask = MASK_SOLID, filter = function(e)
			return e ~= own and e:GetParent() ~= own and not e:IsPlayer() and not e:IsNPC()
		end })
	end
	local function lookFor(self, H, F, U)
		local own = self:GetParent()
		local t = find(H + U * 14 - F * 4, H + U * 14 + F * 46, own)
		if t.Hit and not t.StartSolid then return SpaceGrid.BoardingClawGoal(t.Fraction * 50 - 4) end
		-- (down to 26 under the hinge: a ship that lies turned against the tube stands further in on one side)
		for x = CL.WALL + 2, 43, 1.5 do
			t = find(H + F * x + U * 26, H + F * x - U * 26, own)
			if t.Hit and not t.StartSolid then
				-- not onto the very corner: into the middle of the frame round that ship's end, as far as the claw reaches
				-- (the frame stands a little out of the body)
				for deep = 6, 0, -2 do
					local q = deep == 0 and t or find(H + F * (x + deep) + U * 26, H + F * (x + deep) - U * 26, own)
					local goal = q.Hit and not q.StartSolid and SpaceGrid.BoardingClawGoal(x + deep, 26 - q.Fraction * 52 + 1.5)
					if goal then return goal end
				end
				return false
			end
		end
		return false
	end
	function ENT:SGClawGoal(k)
		return self.SGClawG and self.SGClawG[k]
	end

	-- the four claws: each pose from the phase's clock; a ram's barrel sits on its pin and looks at the rod's pin,
	-- the rod the other way round - its free end slides in the barrel
	local CLAW_RATE = 900   -- degrees a second at most: a state that jumps (seen late, fired again at once) does not make them jump
	local function drawClaws(self, hp, ha, now, arm, fore, ram, rod)
		local phase, t, lead = self:SGClaw(now)
		local S = self.SGClawS
		if not S then S = {} self.SGClawS = S end
		local dt = now - (self.SGClawT or -1)
		self.SGClawT = now
		local lim = (dt >= 0 and dt < 0.25) and CLAW_RATE * dt or 1e9
		-- (a new bite looks anew; while it lets go it still knows what it held)
		local goals = self.SGClawG
		if not goals or (phase == 1 and goals.at ~= self:GetClawAt()) then goals = { at = self:GetClawAt() } self.SGClawG = goals end
		for k = 0, 3 do
			local aK = Angle(ha.p, ha.y, ha.r)
			rot(aK, aK:Forward(), k * 90)   -- (claw k: claw 0 turned k quarters round the head's axis)
			local H = LocalToWorld(CLAWS[k + 1], angle_zero, hp, ha)
			local F, U, axis = aK:Forward(), aK:Up(), -aK:Right()
			if phase == 1 and t >= CL.REACH_AT and goals[k] == nil then goals[k] = lookFor(self, H, F, U) end
			local a, b = SpaceGrid.BoardingClawPose(phase, t, k, lead, goals[k])
			local pa, pb = S[k * 2 + 1], S[k * 2 + 2]
			if pa then a, b = math.Clamp(a, pa - lim, pa + lim), math.Clamp(b, pb - lim, pb + lim) end
			S[k * 2 + 1], S[k * 2 + 2] = a, b
			local ex, ez, f, b1x, b1z, a2x, a2z, b2x, b2z = clawSolve(a, b)
			clawPiece(arm, H, F, U, axis, aK, 0, 0, a)
			clawPiece(fore, H, F, U, axis, aK, ex, ez, f)
			local w = math.deg(atan2(b1z - CL.A1Z, b1x - CL.A1X))
			clawPiece(ram, H, F, U, axis, aK, CL.A1X, CL.A1Z, w)
			clawPiece(rod, H, F, U, axis, aK, b1x, b1z, w + 180)
			w = math.deg(atan2(b2z - a2z, b2x - a2x))
			clawPiece(ram, H, F, U, axis, aK, a2x, a2z, w)
			clawPiece(rod, H, F, U, axis, aK, b2x, b2z, w + 180)
		end
	end

	local scale, rodScale = Matrix(), Matrix()
	local STRUTS = { { 1, 1 }, { -1, 1 }, { -1, -1 }, { 1, -1 } }
	local CUT_REST = { -20, 14, 26, -8 }
	-- turn `a` (the tube's angles) so its forward becomes `to` (the shortest turn: the roll stays the tube's)
	local function aimed(a, fwd, to)
		local r = Angle(a.p, a.y, a.r)
		local axis = fwd:Cross(to)
		local l = axis:Length()
		if l > 1e-4 then rot(r, axis / l, math.deg(math.atan2(l, fwd:Dot(to)))) end
		return r
	end
	function ENT:Draw()
		local seg, last, fold = model(self, "SGSeg", MDL_SEG), model(self, "SGSegLast", MDL_SEG), model(self, "SGFold", MDL_FOLD)
		local door, claw = model(self, "SGDoor", MDL_DOOR), model(self, "SGClawB", MDL_CLAW_BASE)
		local carm, cfore = model(self, "SGClawA", MDL_CLAW_ARM), model(self, "SGClawF", MDL_CLAW_FORE)
		local cram, crod = model(self, "SGClawR", MDL_CLAW_RAM), model(self, "SGClawP", MDL_CLAW_ROD)
		local gim, hoop, neckf = model(self, "SGGim", MDL_GIMBAL), model(self, "SGHoop", MDL_HOOP), model(self, "SGNeckF", MDL_NECKF)
		local strut, rod, cutter, torn = model(self, "SGStrut", MDL_STRUT), model(self, "SGRod", MDL_ROD), model(self, "SGCutter", MDL_CUTTER), model(self, "SGTornM", MDL_TORN)
		if not (seg and last and fold and door and claw and gim and hoop and neckf and strut and rod and cutter and torn) then return end
		if not (carm and cfore and cram and crod) then return end
		local now = CurTime()
		local d = self:SGD(now)
		local ang = self:GetAngles()
		local fwd = ang:Forward()
		-- the bellows: packed at rest, else segments of 128 from the collar to its end, the last one cut to fit
		-- (shot badly: the first segment torn open)
		local bx = BELLOWS0 + math.max(d - NECK_OUT, 0)
		local L = bx - X0
		if L <= BELLOWS0 - X0 + 0.5 then
			drawAt(fold, self:LocalToWorld(Vector(X0, 0, 0)), ang)
		else
			local n = math.ceil(L / SEG)
			local hurt = self:GetHp() < 0.35
			for i = 0, n - 2 do drawAt((hurt and i == 0) and torn or seg, self:LocalToWorld(Vector(X0 + SEG * i, 0, 0)), ang) end
			local s = (L - SEG * (n - 1)) / SEG
			if self.SGLastScale ~= s then
				self.SGLastScale = s
				scale:SetScale(Vector(s, 1, 1))
				last:EnableMatrix("RenderMultiply", scale)
			end
			drawAt(last, self:LocalToWorld(Vector(X0 + SEG * (n - 1), 0, 0)), ang)
		end
		-- the gimbal ring on the bellows' end; the head (turned flat onto a slanted wall)
		local gp = self:LocalToWorld(Vector(bx, 0, 0))
		drawAt(gim, gp, ang)
		local hp, ha = self:SGHead(d)
		local hf = ha:Forward()
		-- the neck from the ring to the head's back: packed, or seven hoops (bent: more) along a curve (leaving along the tube,
		-- arriving along the head)
		local p0 = gp + fwd * 6
		local p1 = hp - hf * 7
		local len = p0:Distance(p1)
		if d < 0.5 then
			drawAt(neckf, p0, ang)
		else
			local c0, c1 = p0 + fwd * (len / 3), p1 - hf * (len / 3)
			-- (bent, the hoops stand apart on the outer side: more of them the more it bends. They overlap then, so each
			-- lies a hair beside the one before - two floors in one plane flicker)
			local bend = math.deg(math.acos(math.Clamp(fwd:Dot(hf), -1, 1)))
			local n = bend > 2 and 7 + math.ceil(bend / 4) or 7
			local side = n > 7 and (ang:Up() + ang:Right()) * 0.2 or vector_origin
			for i = 0, n - 1 do
				local t = i / n
				local u = 1 - t
				local pos = p0 * (u * u * u) + c0 * (3 * u * u * t) + c1 * (3 * u * t * t) + p1 * (t * t * t)
				local tan = (c0 - p0) * (3 * u * u) + (c1 - c0) * (6 * u * t) + (p1 - c1) * (3 * t * t)
				tan:Normalize()
				drawAt(hoop, pos + side * (i % 3), aimed(ang, fwd, tan))
			end
		end
		drawAt(self, hp, ha)
		if not self:GetOpen() then drawAt(door, hp, ha) end
		-- the four struts: a sleeve from the ring's ball towards the head's, the rod out of it from the head's
		for _, c in ipairs(STRUTS) do
			local g = LocalToWorld(Vector(7, 60 * c[1], 60 * c[2]), angle_zero, gp, ang)
			local h = LocalToWorld(Vector(-8, 60 * c[1], 60 * c[2]), angle_zero, hp, ha)
			local dir = h - g
			local l = dir:Length()
			if l > 0.01 then
				dir:Div(l)
				drawAt(strut, g, aimed(ang, fwd, dir))
				if l >= 32 then
					local k = (l - 30) / 32
					if self.SGRodScale ~= k then
						self.SGRodScale = k
						rodScale:SetScale(Vector(k, 1, 1))
						rod:EnableMatrix("RenderMultiply", rodScale)
					end
					drawAt(rod, h, aimed(ang, fwd, -dir))
				end
			end
		end
		-- the cutters on the head's rim: hot and running round while it cuts, at rest otherwise
		local cutting = self:GetState() == ATTACHED and self:GetPhase() == CUT
		local f01 = cutting and math.Clamp((now - self:GetPhaseAt()) / CUT_T, 0, 1) or 0
		cutter:SetSkin(cutting and 1 or 0)
		for k = 0, 3 do
			local a = Angle(ha.p, ha.y, ha.r)
			rot(a, a:Forward(), k * 90)
			local u = cutting and (-41 + 82 * f01) or CUT_REST[k + 1]
			drawAt(cutter, LocalToWorld(Vector(16, u, 48.3), angle_zero, hp, a), a)
		end
		drawAt(claw, hp, ha)
		drawClaws(self, hp, ha, now, carm, cfore, cram, crod)
		self:SetRenderOrigin(); self:SetRenderAngles()
	end

	function ENT:OnRemove()
		if self.SGWeldSnd then self.SGWeldSnd:Stop() self.SGWeldSnd = nil end
		for _, k in ipairs({ "SGSeg", "SGSegLast", "SGFold", "SGDoor", "SGClawB", "SGClawA", "SGClawF", "SGClawR", "SGClawP", "SGGim", "SGHoop", "SGNeckF", "SGStrut", "SGRod", "SGCutter", "SGTornM" }) do
			if IsValid(self[k]) then self[k]:Remove() end
		end
	end
end
