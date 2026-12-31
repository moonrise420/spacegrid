-- SpaceGrid: a lift's platform. It belongs to the bottom piece of a lift shaft (lua/spacegrid/sv_devices.lua makes
-- and removes it with the part) and rides on the ship, up and down the shaft pieces that stand on that bottom piece
-- (parts s_lift_base, s_lift, s_lift_top: joined through their openings of type V; the freight lift m_lift...: type G,
-- a platform for crates and vehicles, which it carries on a body of its own - spacegrid_body.lua).
--  * Use on the platform: it goes to the next deck - upwards until the top, then down again.
--  * Use on a shaft from a deck (the hull's Use: SpaceGrid.UseLift): it comes to that deck.
--  * Wiremod: input Deck (1 = the lowest), outputs Deck and Moving.
-- An entity that rides on a ship has no body of its own, so nothing would carry a player who stands on it: the
-- platform moves him along itself, step by step. It waits while somebody stands under it on its way down.
AddCSLuaFile()

ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "SpaceGrid Lift"
ENT.Author = "SpaceGrid"
ENT.Spawnable = false
ENT.DoNotDuplicate = true      -- a pasted hull makes its devices itself
ENT.PhysgunDisabled = true
ENT.SpaceGridDoor = true       -- for the build tool and the Remover it stands for its ship, as a door does
ENT.RenderGroup = RENDERGROUP_OPAQUE

local THICK = 6                -- the platform: 104 x 104 (the freight lift's 232 x 232), 6 thick; the entity's origin is the middle of its top
local SHAFT = { V = true, G = true }
local DECK = 128               -- from deck to deck
local SPEED = 110              -- units per second

function ENT:SetupDataTables()
	self:NetworkVar("Int", 0, "Wide")
	self:NetworkVar("Int", 1, "Tall")
	self:NetworkVar("Int", 2, "Decks")
end

-- half the platform's width
function ENT:SGHalf() return math.max(self:GetWide(), 104) / 2 end

function ENT:Initialize()
	self:EnableCustomCollisions(true)
	if SERVER then
		local half = self:SGHalf()
		self:SetModel(half > 60 and "models/spacegrid/lift_pad_m.mdl" or "models/spacegrid/lift_pad.mdl")
		self:SetMoveType(MOVETYPE_NONE)
		self:SetSolid(SOLID_OBB)
		self:SetUseType(SIMPLE_USE)
		self:DrawShadow(false)
		self:SetCollisionBounds(Vector(-half, -half, -THICK), Vector(half, half, 0))
		self:SetDecks(1)
		self.SGAt, self.SGGoal, self.SGDir = 0, 0, 1     -- height over the lowest deck; the deck it goes to (0 = lowest); which way Use sends it next
		if WireLib then
			self.Inputs = WireLib.CreateInputs(self, { "Deck" })
			self.Outputs = WireLib.CreateOutputs(self, { "Deck", "Moving" })
			WireLib.TriggerOutput(self, "Deck", 1)
		end
	end
end

-- (rays and a walking player's box alike: the plain box of an entity that rides on a ship is not seen by rays)
function ENT:TestCollision(start, delta, isbox, extents)
	local mn, mx = self:GetCollisionBounds()
	return SpaceGrid.BoxHit(self, start, delta, isbox, extents, mn, mx)   -- (a touching player goes free: sh_core.lua)

end

if CLIENT then
	function ENT:Draw() self:DrawModel() end
	return
end

-- called by SpaceGrid.SyncDevices when the platform is made and after every change of the ship: its home (hull
-- space) and how many decks its shaft has (the shaft pieces standing on its bottom piece)
function ENT:SGRefresh(hull)
	local part = self.SGPart
	if not part or not hull.SG then return end
	if not self.SGHome then
		self.SGHome = hull:WorldToLocal(self:GetPos())
		self.SGUp = part.ang:Up()
	end
	local n, cur, from = 1, part, nil
	while n < 64 do
		local nxt
		for i, port in ipairs(SpaceGrid.Parts[cur.t].ports) do
			local l = cur.links[i]
			if SHAFT[port.type] and l and l[1] ~= from then
				local o = hull.SG.parts[l[1]]
				if o and (o.pos - cur.pos):Dot(self.SGUp) > 1 then nxt = o end
			end
		end
		if not nxt then break end
		from, cur, n = cur.id, nxt, n + 1
	end
	self:SetDecks(n)
	if self.SGGoal > n - 1 then self.SGGoal = n - 1 end
end

-- go to a deck (0 = the lowest)
function ENT:SGGo(deck)
	self.SGGoal = math.Clamp(math.floor(deck), 0, self:GetDecks() - 1)
end

-- (no ship energy: it starts no ride, a ride on its way still reaches its deck)
local function powered(self) return not SpaceGrid.Powered or SpaceGrid.Powered(self:GetParent()) end

function ENT:Use(ply)
	if not IsValid(ply) or not ply:IsPlayer() then return end
	if SpaceGrid.ToolHasUse(ply) then return end   -- a held Use is the tool's; a tap is a Use (sv_use.lua)
	local n = self:GetDecks()
	if n < 2 or math.abs(self.SGAt - self.SGGoal * DECK) > 1 then return end   -- one deck only, or still on its way
	if not powered(self) then SpaceGrid.Say(ply, "say.crew_nopower") return end
	if self.SGGoal >= n - 1 then self.SGDir = -1 elseif self.SGGoal <= 0 then self.SGDir = 1 end
	self:SGGo(self.SGGoal + self.SGDir)
end

function ENT:TriggerInput(name, value)
	if name == "Deck" and value >= 1 and powered(self) then self:SGGo(value - 1) end
end

-- In a flying ship the hull has made its step of this tick before the player is carried along with it (StarCore, sh_walk.lua):
-- until then he is a step behind - 4.5 below the platform in a climbing ship. Read like that he had "fallen through", was put
-- back up and then carried on top of it: he hung in the air over the platform all the way up. lagOf: how the
-- ship lay when he was last carried; onIt: where he is on the platform, that step counted in; offIt: the place in the world
-- to put him, so that the step still to come takes him to `lp` on the platform.
local function lagOf(self, ply)
	local hull, last = self:GetParent(), ply.StarCoreWalkLast
	if last and last.base == hull and IsValid(hull) and engine.TickCount() - (last.tick or 0) < 10 and last.pos:DistToSqr(hull:GetPos()) < 300 * 300 then return last, hull end
end
local function onIt(self, ply)
	local last, hull = lagOf(self, ply)
	if not last then return self:WorldToLocal(ply:GetPos()) end
	return self:WorldToLocal(hull:LocalToWorld((WorldToLocal(ply:GetPos(), angle_zero, last.pos, last.ang))))
end
local function offIt(self, ply, lp)
	local last, hull = lagOf(self, ply)
	if not last then return self:LocalToWorld(lp) end
	return (LocalToWorld(hull:WorldToLocal(self:LocalToWorld(lp)), angle_zero, last.pos, last.ang))
end

-- the players it carries (who stands on it) and whether somebody stands in its way below
-- (who stands still on it keeps their spot on it until the ride is over: on a server with lag a passenger slid off it in a
-- turning ship and it went up without them - deckflight)
local KEYS = bit.bor(IN_FORWARD, IN_BACK, IN_MOVELEFT, IN_MOVERIGHT, IN_JUMP)
local function riders(self)
	local on, under = {}, false
	local spots, HALF = self.SGSpots or {}, self:SGHalf()
	self.SGSpots = spots
	for _, ply in ipairs(player.GetAll()) do
		if not (ply:Alive() and not ply:InVehicle() and ply:GetMoveType() == MOVETYPE_WALK and ply:KeyDown(KEYS) == false) then spots[ply] = nil end
		if ply:Alive() and not ply:InVehicle() then
			local lp = onIt(self, ply)
			local sp = spots[ply]
			if sp and (sp.t < CurTime() - 0.3 or lp:DistToSqr(sp.lp) > 40 * 40) then spots[ply] = nil sp = nil end
			if sp then
				sp.t = CurTime()
				on[#on + 1] = ply
			elseif math.abs(lp.x) < HALF + 6 and math.abs(lp.y) < HALF + 6 then
				if lp.z > -3 and lp.z < 26 then
					on[#on + 1] = ply
					if lp.z < 6 and ply:GetMoveType() == MOVETYPE_WALK and not ply:KeyDown(KEYS) then spots[ply] = { lp = lp, t = CurTime() } end
				elseif lp.z <= -3 and lp.z > -THICK - 90 then under = true end
			end
		end
	end
	return on, under
end

-- (who stood on it a moment ago and is under it now fell through it: on a server with lag a step of the ship is missed now and
-- then, the platform is 6 thick)
local function noFall(self)
	local HALF = self:SGHalf()
	local last = self.SGLast or {}
	self.SGLast = last
	for _, ply in ipairs(player.GetAll()) do
		local lp = ply:Alive() and not ply:InVehicle() and ply:GetMoveType() == MOVETYPE_WALK and onIt(self, ply)
		if lp and math.abs(lp.x) < HALF + 6 and math.abs(lp.y) < HALF + 6 and lp.z > -THICK - 72 and lp.z < 12 then
			if lp.z > -3 then last[ply] = CurTime()
			elseif last[ply] and CurTime() - last[ply] < 0.25 then
				local at = offIt(self, ply, Vector(lp.x, lp.y, 0.2))
				ply:SetLocalPos(at)
				ply.SGLifted = engine.TickCount()   -- (StarCore's walking leaves this step in: sh_walk.lua)
				local shadow = ply:GetPhysicsObject()
				if IsValid(shadow) then shadow:SetPos(at, true) end
				local v = ply:GetVelocity()
				ply:SetLocalVelocity(Vector(v.x, v.y, 0))
				last[ply] = CurTime()
				self.SGCaught = (self.SGCaught or 0) + 1   -- (tests read it)
			end
		else
			last[ply] = nil
		end
	end
end

-- the loose things on a freight lift's platform (whole piles: what stands on a crate goes along)
local function freight(self, hull)
	local half, list = self:SGHalf(), {}
	local at = self:GetPos() + self:GetUp() * 60
	for _, e in ipairs(ents.FindInSphere(at, half * 1.5)) do
		local p = not e:IsPlayer() and not IsValid(e:GetParent()) and not e.SpaceGridKeel and not e.SpaceGridHull and e:GetMoveType() == MOVETYPE_VPHYSICS and e:GetPhysicsObject()
		if IsValid(p) and p:IsMotionEnabled() then
			local lp = self:WorldToLocal(e:WorldSpaceCenter())
			if math.abs(lp.x) < half and math.abs(lp.y) < half and lp.z > -2 and lp.z < 125 then list[#list + 1] = e end
		end
	end
	return list
end

function ENT:Think()
	local hull = self:GetParent()
	if IsValid(hull) and self:SGHalf() > 60 and not IsValid(self.SGBody) and SpaceGrid.BodyFor then
		local h = self:SGHalf()
		self.SGBody = SpaceGrid.BodyFor(self, hull, Vector(-h, -h, -THICK), Vector(h, h, 0))
	end
	if IsValid(hull) and IsValid(hull.SGKeel) and hull.SGKeel:GetVelocity():LengthSqr() > 100 * 100 then noFall(self) end
	local want = (self.SGGoal or 0) * DECK
	local at = self.SGAt or 0
	if IsValid(hull) and self.SGHome and math.abs(want - at) > 0.01 then
		local step = SPEED * FrameTime()
		local d = math.Clamp(want - at, -step, step)
		local on, under = riders(self)
		if d < 0 and under then d = 0 end      -- it does not come down on somebody
		if d ~= 0 then
			at = at + d
			self.SGAt = at
			self:SetLocalPos(self.SGHome + self.SGUp * at)
			local move = hull:LocalToWorld(self.SGUp * d) - hull:GetPos()
			local body = self.SGBody
			local load = IsValid(body) and freight(self, hull) or {}
			if IsValid(body) and IsValid(body:GetPhysicsObject()) then body:SGPlace(self, body:GetPhysicsObject()) end
			-- (each load keeps its place on the platform until the ride is over: moved up step by step only, crates crept 50 units
			-- outward on two decks and hung over the edge; one that is pulled away by hand goes free)
			local keep = {}
			for _, e in ipairs(load) do
				local one = e:GetPhysicsObjectCount() == 1 and e:GetPhysicsObject()
				local was = one and self.SGLoad and self.SGLoad[e]
				if IsValid(one) and not e:IsPlayerHolding() then
					local lp, la = self:WorldToLocal(one:GetPos()), self:WorldToLocalAngles(one:GetAngles())
					-- (the platform is one step ahead of its load here)
					if not was or (lp + self:WorldToLocal(self:GetPos() + move) - was.lp):LengthSqr() > 10 * 10 then was = { lp = lp + self:WorldToLocal(self:GetPos() + move), la = la } end
					keep[e] = was
					one:Wake()
					one:SetPos(self:LocalToWorld(was.lp))
					one:SetAngles(self:LocalToWorldAngles(was.la))
					one:SetVelocityInstantaneous(vector_origin)
					one:SetAngleVelocityInstantaneous(vector_origin)
				else
					for i = 0, e:GetPhysicsObjectCount() - 1 do
						local p = e:GetPhysicsObjectNum(i)
						if IsValid(p) then p:Wake() p:SetPos(p:GetPos() + move) end
					end
				end
			end
			self.SGLoad = keep
			for _, ply in ipairs(on) do
				-- (SetPos put him there in jumps, the passenger's view shook while the ship flew -; measured 3 units a frame, test
				-- deckflight. SetLocalPos leaves the game's smoothing on.)
				local sp = self.SGSpots[ply]
				local at = sp and offIt(self, ply, sp.lp) or ply:GetPos() + move
				ply:SetLocalPos(at)
				ply.SGLifted = engine.TickCount()   -- (StarCore's walking leaves this step in: sh_walk.lua)
				local shadow = ply:GetPhysicsObject()
				if IsValid(shadow) then shadow:SetPos(at, true) end
				local v = ply:GetVelocity()
				ply:SetLocalVelocity(Vector(v.x, v.y, 0))   -- (no falling speed builds up while he is carried)
			end
		end
		-- (its running sound: quiet while it waits for somebody below)
		SpaceGrid.Loop(self, "SGRun", SpaceGrid.Sounds.lift.move, d ~= 0, 65, 0.5)
		if not self.SGMoving then
			self.SGMoving = true
			if WireLib and self.Outputs then WireLib.TriggerOutput(self, "Moving", 1) end
		end
	elseif self.SGMoving then
		self.SGMoving, self.SGLoad = false, nil
		SpaceGrid.Loop(self, "SGRun")
		SpaceGrid.Play(self, SpaceGrid.Sounds.lift.stop, 65, 0.6)
		if WireLib and self.Outputs then
			WireLib.TriggerOutput(self, "Moving", 0)
			WireLib.TriggerOutput(self, "Deck", (self.SGGoal or 0) + 1)
		end
	end
	self:NextThink(CurTime())
	return true
end

function ENT:OnRemove()
	SpaceGrid.Loop(self, "SGRun")
	if WireLib and WireLib.Remove then WireLib.Remove(self) end
end
