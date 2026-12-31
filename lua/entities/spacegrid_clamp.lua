-- SpaceGrid: the docking arm (part o_arm). It holds another ship by its hull: a ship core's own docking (StarCore, the
-- dock key) takes only a ship that is inside the bigger one's box; with this arm a ship docks outside, at the arm's head.
-- In reach of the head (REACH in front of it, slow enough) the pilot's dock key docks it there, or Use on the head; the
-- arm then draws the ship in until it touches and holds it. The same key, or Use on the head, lets it go. Both ships
-- need a ship core. The entity belongs to a part of a hull (lua/spacegrid/sv_devices.lua makes and removes it with the
-- part). Wiremod: input Dock (1 docks what is in reach, 0 lets go), outputs Ready (a ship in reach), Docked.
AddCSLuaFile()

ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "SpaceGrid Docking Arm"
ENT.Author = "SpaceGrid"
ENT.Spawnable = false
ENT.DoNotDuplicate = true      -- a pasted hull makes its devices itself
ENT.PhysgunDisabled = true
ENT.SpaceGridDoor = true       -- for the build tool and the Remover it stands for its ship, as a door does

local REACH = 160              -- a ship's hull this near in front of the head can be docked
local PULL = 20                -- units per second the arm draws it in
local HEAD = 7                 -- the head's clamps stand out this far

function ENT:SetupDataTables()
	self:NetworkVar("Int", 0, "Wide")
	self:NetworkVar("Int", 1, "Tall")
	self:NetworkVar("Int", 2, "State")   -- 0 nothing in reach, 1 a ship in reach, 2 holding one
end

function ENT:Initialize()
	self:EnableCustomCollisions(true)
	if SERVER then
		self:SetModel("models/spacegrid/door_leaf_s.mdl")   -- (never drawn: the head is part of the arm)
		self:SetMoveType(MOVETYPE_NONE)
		self:SetSolid(SOLID_OBB)
		self:SetUseType(SIMPLE_USE)
		self:DrawShadow(false)
		self:SetCollisionBounds(Vector(-22, -35, -35), Vector(HEAD, 35, 35))
		if WireLib then
			self.Inputs = WireLib.CreateInputs(self, { "Dock" })
			self.Outputs = WireLib.CreateOutputs(self, { "Ready", "Docked" })
		end
	end
end

function ENT:TestCollision(start, delta, isbox, extents)
	local mn, mx = self:GetCollisionBounds()
	return SpaceGrid.BoxHit(self, start, delta, isbox, extents, mn, mx)   -- (a touching player goes free: sh_core.lua)
end

if SERVER then
	local BOX = Vector(16, 16, 16)

	local function ownCore(self)
		local hull = self:GetParent()
		return IsValid(hull) and SpaceGrid.CoreOf and SpaceGrid.CoreOf(hull) or nil
	end
	local function coreOf(e)
		if not IsValid(e) then return nil end
		if e.SpaceGridHull then return SpaceGrid.CoreOf(e) end
		if IsValid(e:GetParent()) and e:GetParent().SpaceGridHull then return SpaceGrid.CoreOf(e:GetParent()) end
		return StarCore and StarCore.PartCore and StarCore.PartCore[e]
	end

	-- the ship in front of the head: its core, how far its hull is from the head's clamps
	function ENT:SGInReach()
		local hull = self:GetParent()
		if not (StarCore and StarCore.Dock) or not IsValid(hull) then return nil end
		local mine = ownCore(self)
		if not IsValid(mine) then return nil end
		local f = self:GetForward()
		local tr = util.TraceHull({ start = self:GetPos() - f * 4, endpos = self:GetPos() + f * (REACH + HEAD), mins = -BOX, maxs = BOX, mask = MASK_SOLID,
			filter = function(e)
				if e == hull or e == self or e:IsPlayer() or e:GetParent() == hull then return false end
				return coreOf(e) ~= mine
			end })
		local c = tr.Hit and coreOf(tr.Entity)
		if not IsValid(c) or c == mine then return nil end
		return c, math.max(0, (REACH + HEAD + 4) * tr.Fraction + BOX.x - 4 - HEAD)
	end

	local function powered(self)
		local hull = self:GetParent()
		return IsValid(hull) and not (SpaceGrid.Powered and not SpaceGrid.Powered(hull))
	end

	-- the ship core's docking asks for the bigger ship a ship is in: standing at an arm's head counts as well
	local function wrap()
		if not (StarCore and StarCore.FindCarrier) or StarCore.SGFindCarrier then return end
		local find = StarCore.FindCarrier
		StarCore.SGFindCarrier = find
		function StarCore.FindCarrier(core)
			local c = find(core)
			if c then return c end
			for _, e in ipairs(ents.FindByClass("spacegrid_clamp")) do
				if not IsValid(e.SGHeld) and powered(e) and e:SGInReach() == core then
					local o = ownCore(e)
					if IsValid(o) and not o.DockedTo and not o.Sleeping and not o.TooBig and not o.Destroyed then return o end
				end
			end
		end
	end
	hook.Add("InitPostEntity", "SpaceGrid.Clamp", wrap)

	local function out(self, name, v)
		self.SGOut = self.SGOut or {}
		if self.SGOut[name] ~= v then
			self.SGOut[name] = v
			if WireLib and self.Outputs then WireLib.TriggerOutput(self, name, v) end
		end
	end

	-- take a ship that has just docked in this one and stands at the head
	local function S(k) return SpaceGrid.Sounds and SpaceGrid.Sounds.clamp and SpaceGrid.Sounds.clamp[k] end
	local function pulling(self, on)
		if on then
			-- (the file may have no loop of its own: at its end it is started again)
			if self.SGPullSnd and CurTime() < (self.SGPullEnd or 0) then return end
			local f = S("pull_loop")
			if istable(f) then f = f[math.random(#f)] end
			if not f then return end
			if self.SGPullSnd then self.SGPullSnd:Stop() end
			local len = SoundDuration(f)
			self.SGPullSnd, self.SGPullEnd = CreateSound(self, f), CurTime() + (len > 0.3 and len or 2)
			self.SGPullSnd:SetSoundLevel(75)
			self.SGPullSnd:PlayEx(0.5, 100)
		elseif self.SGPullSnd then
			self.SGPullSnd:Stop()
			self.SGPullSnd = nil
		end
	end
	local function take(self, core, gap)
		self.SGHeld, self.SGGap, self.SGFirm = core, gap, nil
		SpaceGrid.Play(self, S("grab"), 75)
		self:SetState(2)
	end

	local function freed(self)
		pulling(self, false)
		SpaceGrid.Play(self, S("free"), 75)
	end

	-- dock what is in reach; returns true or false, why (a text key; sc = one of StarCore's)
	function ENT:SGDockNow(ply)
		wrap()
		local mine = ownCore(self)
		if not IsValid(mine) or not (StarCore and StarCore.Dock) then return false, "say.clamp_core" end
		if not powered(self) then return false, "say.crew_nopower" end
		local c, gap = self:SGInReach()
		if not c then return false, "say.clamp_none" end
		if IsValid(ply) and not StarCore.CanControl(c, ply) then return false, "dock_not_allowed", true end
		local ok, why = StarCore.Dock(c, ply)
		if not ok then return false, why, true end
		if why ~= mine then StarCore.Undock(c) return false, "say.clamp_none" end
		take(self, c, gap)
		return true
	end

	function ENT:SGLetGo()
		local c = self.SGHeld
		self.SGHeld = nil
		if c ~= nil then freed(self) end
		if IsValid(c) and c.DockedTo then StarCore.Undock(c) return true end
		return false
	end

	function ENT:Use(ply)
		if not IsValid(ply) or not ply:IsPlayer() then return end
		if SpaceGrid.ToolHasUse(ply) then return end   -- a held Use is the tool's; a tap is a Use (sv_use.lua)
		local c = self.SGHeld
		if IsValid(c) then
			local mine = ownCore(self)
			if not (StarCore.CanControl(c, ply) or (IsValid(mine) and StarCore.CanControl(mine, ply))) then
				StarCore.Notify(ply, "dock_not_allowed", NOTIFY_ERROR)
				return
			end
			if self:SGLetGo() then StarCore.Notify(ply, "dock_undocked", NOTIFY_GENERIC) end
			return
		end
		local ok, why, sc = self:SGDockNow(ply)
		if ok then
			local mine = ownCore(self)
			StarCore.Notify(ply, "dock_docked", NOTIFY_GENERIC, StarCore.ShipLabel(mine))
		elseif sc then StarCore.Notify(ply, why, NOTIFY_ERROR)
		else SpaceGrid.Say(ply, why) end
	end

	function ENT:TriggerInput(name, value)
		if name ~= "Dock" then return end
		if value ~= 0 then
			if not IsValid(self.SGHeld) then self:SGDockNow(IsValid(self:GetParent()) and self:GetParent().SGOwner or nil) end
		else self:SGLetGo() end
	end

	function ENT:Think()
		local now = CurTime()
		local c = self.SGHeld
		if c ~= nil and not (IsValid(c) and c.DockedTo and c.DockedTo == ownCore(self)) then
			c, self.SGHeld = nil, nil
			self.SGSeek = 0
			freed(self)
		end
		if c then
			-- draw it in: its place on the big ship moves toward the head (StarCore keeps it at that place every tick)
			if (self.SGGap or 0) > 0.05 and c.DockRel and IsValid(c.DockRoot) then
				local step = math.min(self.SGGap, PULL * math.min(now - (self.SGLast or now), 0.1))
				self.SGGap = self.SGGap - step
				pulling(self, true)
				local root = c.DockRoot
				local d = WorldToLocal(root:GetPos() - self:GetForward() * step, angle_zero, root:GetPos(), root:GetAngles())
				local rp = root:GetPhysicsObject()
				local still = not (IsValid(rp) and rp:IsMotionEnabled())
				for e, r in pairs(c.DockRel) do
					r.pos = r.pos + d
					-- (a frozen big ship has frozen the docked one: nothing moves it but this)
					if still and IsValid(e) then
						local p, a = LocalToWorld(r.pos, r.ang, root:GetPos(), root:GetAngles())
						e:SetPos(p) e:SetAngles(a)
					end
				end
			end
			if (self.SGGap or 0) <= 0.05 and not self.SGFirm then
				self.SGFirm = true
				pulling(self, false)
				SpaceGrid.Play(self, S("hold"), 80)
			end
			if SpaceGrid.HoldDocked then SpaceGrid.HoldDocked(c) end
			self.SGLast = now
			self:SetState(2)
			out(self, "Docked", 1) out(self, "Ready", 0)
			self:NextThink(now)
			return true
		end
		self.SGLast = nil
		if now >= (self.SGSeek or 0) then
			self.SGSeek = now + 0.25
			wrap()
			local o, gap = self:SGInReach()
			local mine = ownCore(self)
			if o and o.DockedTo and o.DockedTo == mine then
				-- (docked with the dock key while at this head: this arm takes hold, unless another one has it)
				local other
				for _, e in ipairs(ents.FindByClass("spacegrid_clamp")) do if e ~= self and e.SGHeld == o then other = true end end
				if not other then take(self, o, gap) end
			else
				local ready = o ~= nil and not o.DockedTo and powered(self)
				-- (its pilot is told once, when he comes into reach)
				if ready and self.SGTold ~= o then
					self.SGTold = o
					for _, s in ipairs(o.Seats or {}) do
						local d = IsValid(s) and s.GetDriver and s:GetDriver()
						if IsValid(d) and StarCore.CanControl(o, d) then SpaceGrid.Say(d, "say.clamp_ready") end
					end
				elseif not o then self.SGTold = nil end
				self:SetState(ready and 1 or 0)
				out(self, "Ready", ready and 1 or 0) out(self, "Docked", 0)
			end
		end
		self:NextThink(now + 0.05)
		return true
	end

	function ENT:OnRemove()
		pulling(self, false)
		self:SGLetGo()
		if WireLib and WireLib.Remove then WireLib.Remove(self) end
	end
else
	-- the head's four lamps: blue at rest, blinking amber with a ship in reach, green while it holds one
	local GLOW = Material("sprites/light_glow02_add")
	local AT = { Vector(0, -30, -30), Vector(0, 30, -30), Vector(0, -30, 30), Vector(0, 30, 30) }
	local COL = { [0] = Color(90, 190, 255, 150), [1] = Color(255, 170, 40, 255), [2] = Color(80, 255, 120, 255) }
	ENT.RenderGroup = RENDERGROUP_TRANSLUCENT
	function ENT:Draw() end
	function ENT:DrawTranslucent()
		local s = self:GetState()
		if s == 1 and CurTime() % 0.8 > 0.45 then return end
		if EyePos():DistToSqr(self:GetPos()) > 6000 * 6000 then return end
		render.SetMaterial(GLOW)
		for _, v in ipairs(AT) do render.DrawSprite(self:LocalToWorld(v + Vector(2, 0, 0)), 26, 26, COL[s] or COL[0]) end
	end
	-- (cut off at the horizon of a gate the ship flies through, cl_gate.lua)
	ENT.DrawTranslucent = SpaceGrid.CutAtGate(ENT.DrawTranslucent)
end
