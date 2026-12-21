-- SpaceGrid: the boarding tube (part o_boarding, the end piece of a corridor S). It belongs to its part of a hull
-- (lua/spacegrid/sv_devices.lua makes and removes it with the part) and rides on the ship.
-- Fire: the head shoots out along the piece (part +x, out of the ship), the bellows unfold behind it, up to ~1000
-- units. It stops at the first surface of another ship (or any big solid thing that is not the own ship); there the
-- four claws spread and bite and the tube seals. If the head meets the closed end of another SpaceGrid ship (an end
-- cap, or an end already open) whose floor lines up with the tube's, that end opens and the shutter in the head
-- opens: players walk through. On a plain wall it only holds. Nothing in reach: it folds back.
-- The ships are not tied together: while the other ship stays where it was to this one (the tube follows a little
-- give in its length) the tube holds; pulled apart, turned away, or either ship gone or destroyed, the claws let go and
-- the tube folds back - as on Retract. The other ship's end is shut again when it lets go (once nobody stands in it).
-- Walkable: nothing of the tube is a physics body (a parented body does not collide). The entity is the tube's floor,
-- walls, roof and the head's frame and shutter: boxes for traces and walking players (TestCollision with
-- SpaceGrid.BoxHit, as doors and lifts), sized to the tube's length. Who stands on it while the ship flies is carried
-- with it (below: SetupMove), where StarCore's walk does not already do it.
-- Wiremod: inputs Fire, Retract; outputs Extended, Attached, Length (how far the head is out).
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
local MDL_CLAW = "models/spacegrid/w_boarding_claw.mdl"
local MDL_SEG = "models/spacegrid/w_boarding_seg.mdl"
local MDL_FOLD = "models/spacegrid/w_boarding_fold.mdl"
local MDL_DOOR = "models/spacegrid/w_boarding_door.mdl"
local X0 = 40            -- the tube begins at the collar's face
local HEAD0 = 84         -- the head's back at rest
local LIP = 103          -- the head's sealing lip at rest (the head is 19 deep)
local SEG = 128          -- a segment's length
local DMAX = 980         -- the farthest the head goes out (the lip at 1083)
local OUT, BACK = 700, 300           -- units a second, out and back
local CLAW_T = 0.4                   -- seconds for the claws to spread or close
local SEAL_T = 0.5                   -- from the bite to the seal (and the shutter opening)
local IN_W, FLOOR, CEIL = 56, -55.2, 56   -- inside: as a corridor S's
local OPEN_H = 47                    -- the head's opening: 94 x 94
local CLAWS = { Vector(8, 0, 67), Vector(8, -67, 0), Vector(8, 0, -67), Vector(8, 67, 0) }   -- hinges in head space
local GIVE = 30                      -- how far the ships may shift sideways at the head before it lets go
local TURN = math.cos(math.rad(12))  -- ... or turn against each other

local FOLDED, OUTS, ATTACHED, BACKS = 0, 1, 2, 3

function ENT:SetupDataTables()
	self:NetworkVar("Int", 0, "State")
	self:NetworkVar("Float", 0, "D0")       -- how far out the head was when the state began
	self:NetworkVar("Float", 1, "T0")       -- when the state began
	self:NetworkVar("Float", 2, "DGoal")    -- where it goes (attached: where it is)
	self:NetworkVar("Float", 3, "ClawAt")   -- when the claws began to spread or close
	self:NetworkVar("Bool", 0, "ClawOpen")
	self:NetworkVar("Bool", 1, "Open")      -- the shutter open, the way into the other ship free
end

-- how far the head is out now (both sides work it out the same way from the state's start)
function ENT:SGD(now)
	local st = self:GetState()
	if st == FOLDED then return 0 end
	if st == ATTACHED then return self:GetDGoal() end
	local t = math.max((now or CurTime()) - self:GetT0(), 0)
	return math.Approach(self:GetD0(), self:GetDGoal(), (st == OUTS and OUT or BACK) * t)
end

-- the solid boxes (part space) for a head `d` out: floor, roof, the two walls, the head's frame round its opening, its
-- shutter while it is shut, and a short step over the gap into the other ship while the way is open
local function makeBoxes(d, open)
	local back, lip = HEAD0 + d, LIP + d
	local list = {
		{ Vector(X0, -64, -64), Vector(lip, 64, FLOOR) },
		{ Vector(X0, -64, CEIL), Vector(lip, 64, 64) },
		{ Vector(X0, IN_W, FLOOR), Vector(lip, 64, CEIL) },
		{ Vector(X0, -64, FLOOR), Vector(lip, -IN_W, CEIL) },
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
	local key = math.floor(d * 4) * 2 + (open and 1 or 0)
	if self.SGBoxKey ~= key or not self.SGBoxList then
		self.SGBoxKey = key
		self.SGBoxList = makeBoxes(d, open)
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
		self.SGInput = { Fire = 0, Retract = 0 }
		self.SGOut = {}
		if WireLib then
			self.Inputs = WireLib.CreateInputs(self, { "Fire", "Retract" })
			self.Outputs = WireLib.CreateOutputs(self, { "Extended", "Attached", "Length" })
		end
	end
	if CLIENT then self:SetRenderBounds(Vector(-2, -110, -110), Vector(150, 110, 110)) end
end

-- rays and walking players alike (a parented entity's plain box is not seen by rays: spacegrid_field.lua); the
-- nearest of the boxes
-- (measured in the game: for a player's hull trace `start` is his FEET, not the middle of his box - so the boxes are
-- tested with the middle of a feet-standing hull: start + extents.z up, and the hit put back down the same)
local lift = Vector()
function ENT:TestCollision(start, delta, isbox, extents)
	local best
	local st = start
	if isbox and extents then lift.z = extents.z st = start + lift end
	for _, b in ipairs(self:SGBoxes()) do
		local h = SpaceGrid.BoxHit(self, st, delta, isbox, extents, b[1], b[2])
		if h and (not best or h.Fraction < best.Fraction) then best = h end
	end
	if best and st ~= start then best.HitPos = best.HitPos - lift end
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
		self:SetCollisionBounds(Vector(X0, -64, -64), Vector(LIP + d + 20, 64, 64))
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
		local ends, open = h.SG.ends or {}, h.SG.open or {}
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
				local score = key and (shut or open[key]) and try(f, shut)
				if score and (not best or score < best) then best, bkey, bshut, bport = score, key, shut, { pos = f.pos, dir = f.dir } end
			end
		end
		return bkey, bshut, bport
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
		self:SGState(OUTS, 0, DMAX)
		self.SGPrevD = 0
		-- an end of another ship already open on the way: the head stops in it (it does not fly in)
		self.SGOpenStop = nil
		local from, to = self:LocalToWorld(Vector(LIP, 0, 0)), self:LocalToWorld(Vector(LIP + DMAX + 200, 0, 0))
		local tr = util.TraceLine({ start = from, endpos = to, filter = function(e) return self:SGStopsAt(e) end, mask = MASK_SOLID })
		local h = tr.Hit and IsValid(tr.Entity) and topOf(tr.Entity)
		if h and h.SpaceGridHull and h.SG and SpaceGrid.OpenEndOnRay then
			local key = SpaceGrid.OpenEndOnRay(h, from, self:GetForward(), DMAX + 200)
			if key then self.SGOpenStop = { h = h, key = key } end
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
		if not key then return end
		-- (the hiss of the seal only where a way opens: on a plain wall it sounded as if air got out)
		local snd = self:SGSounds()
		if snd then SpaceGrid.Play(self:LocalToWorld(Vector(LIP + a.d, 0, 0)), snd.seal, 75, 0.7) end
		if shut then
			SpaceGrid.SetEndOpen(h, key, true)
			a.entry = { h = h, key = key, port = port }
		end
		self:SetOpen(true)
	end

	-- let go: the claws close, the tube folds back; the other ship's end is shut again once nobody stands in it
	function ENT:SGLetGo()
		local a = self.SGA
		local d = self:SGD()
		self.SGA = nil
		self:SetOpen(false)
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
				local key, t = SpaceGrid.OpenEndOnRay(os.h, self:LocalToWorld(Vector(LIP, 0, 0)), self:GetForward(), DMAX + 200)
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
		end
		self:NextThink(now)
		return true
	end

	function ENT:OnRemove()
		-- (the own ship gone: the other ship's end shut at once)
		local a = self.SGA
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

	-- the claws: 0 = shut, 1 = spread
	function ENT:SGClaw(now)
		local at = self:GetClawAt()
		if at <= 0 then return 0 end
		local f = math.Clamp((now - at) / CLAW_T, 0, 1)
		return self:GetClawOpen() and f or 1 - f
	end

	function ENT:Think()
		local d = self:SGD()
		local w = math.floor(d)
		if self.SGBoundD ~= w then
			self.SGBoundD = w
			self:SetRenderBounds(Vector(-2, -110, -110), Vector(LIP + w + 40, 110, 110))
		end
	end

	local scale = Matrix()
	function ENT:Draw()
		local seg, last, fold = model(self, "SGSeg", MDL_SEG), model(self, "SGSegLast", MDL_SEG), model(self, "SGFold", MDL_FOLD)
		local door, claw = model(self, "SGDoor", MDL_DOOR), model(self, "SGClawM", MDL_CLAW)
		if not (seg and last and fold and door and claw) then return end
		local now = CurTime()
		local d = self:SGD(now)
		local ang = self:GetAngles()
		-- the bellows: packed at rest, else segments of 128 from the collar to the head, the last one cut to fit
		if d < 0.5 then
			drawAt(fold, self:LocalToWorld(Vector(X0, 0, 0)), ang)
		else
			local L = HEAD0 - X0 + d
			local n = math.ceil(L / SEG)
			for i = 0, n - 2 do drawAt(seg, self:LocalToWorld(Vector(X0 + SEG * i, 0, 0)), ang) end
			local s = (L - SEG * (n - 1)) / SEG
			if self.SGLastScale ~= s then
				self.SGLastScale = s
				scale:SetScale(Vector(s, 1, 1))
				last:EnableMatrix("RenderMultiply", scale)
			end
			drawAt(last, self:LocalToWorld(Vector(X0 + SEG * (n - 1), 0, 0)), ang)
		end
		-- the head, its shutter, its four claws
		local hp = self:LocalToWorld(Vector(HEAD0 + d, 0, 0))
		drawAt(self, hp, ang)
		if not self:GetOpen() then drawAt(door, hp, ang) end
		local f = self:SGClaw(now)
		for k = 0, 3 do
			local a = Angle(ang.p, ang.y, ang.r)
			rot(a, a:Forward(), k * 90)   -- (claw k: claw 0 turned k quarters round the head's axis)
			local hinge = LocalToWorld(CLAWS[k + 1], angle_zero, hp, ang)
			if f > 0 then rot(a, -a:Right(), -90 * f) end   -- (round its own y: the arm from along the tube to out)
			drawAt(claw, hinge, a)
		end
		self:SetRenderOrigin(); self:SetRenderAngles()
	end

	function ENT:OnRemove()
		for _, k in ipairs({ "SGSeg", "SGSegLast", "SGFold", "SGDoor", "SGClawM" }) do
			if IsValid(self[k]) then self[k]:Remove() end
		end
	end
end
