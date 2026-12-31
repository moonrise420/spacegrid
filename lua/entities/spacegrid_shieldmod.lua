-- SpaceGrid: the shield module (part o_shield) - a foot, a dome with a lens, four claws carrying a ring; roof, wall
-- or underside. It belongs to a part of a hull (lua/spacegrid/sv_devices.lua makes and removes it with the part).
-- All the modules of one ship together raise ONE shield bubble round the whole ship. The bubble is
-- Ascension Gates' own: the modules drive one hidden AGP shield generator (shield_generator) at the middle of the
-- ship, sized to the ship's bounds. So every AGP and SpaceGrid weapon stops on it and drains it, its own ship's
-- guns fire out through it, AGP's shield balance counts, StarCore's shield button and HUD switch and show it, and it
-- runs on the ship's energy (AGP's ship power: StarGate.ShipPowered; a parked ship without a core runs it on its own
-- power by the same rule). More modules: a stronger shield that recharges faster (SM.Strength, SM.Recharge) and
-- draws more power. Without Ascension Gates the modules do nothing and stay dark. Looks: while the shield stands
-- the ring's light bands are lit (skin 0) and it turns
-- slowly, the lens and the claws' strips glow (w_shield_glow), a soft beam goes from the lens out to the bubble and
-- the bubble shows faintly from outside; down or off: all dark (skin 1). A hit on the bubble flashes every
-- module's lens. Wiremod: input On (1 = up, 0 = off); outputs Up (1 while the bubble
-- stands), Strength (0..100). E on a module (the ship's owner or his friends) switches the ship's
-- shield on or off.
AddCSLuaFile()

ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "SpaceGrid Shield Module"
ENT.Author = "SpaceGrid"
ENT.Spawnable = false
ENT.DoNotDuplicate = true      -- a pasted hull makes its devices itself
ENT.PhysgunDisabled = true
ENT.SpaceGridDoor = true       -- for the build tool and the Remover it stands for its ship, as a door does
ENT.RenderGroup = RENDERGROUP_BOTH

local CLASS = "spacegrid_shieldmod"
-- (the Use key and the Wire tool find it here: the part's collision box (0,-42,-42)..(57,42,42), 2 bigger all round, so
-- the eye's ray meets the module before the hull's own box of the part)
local BOX = { Vector(0, -44, -44), Vector(59, 44, 44) }
local BOUNDS = { Vector(-2, -52, -52), Vector(59, 52, 52) }
local LENS = Vector(45.2, 0, 0)                               -- the lens' top: the beam starts here, along +x
local RING_AT = Vector(50, 0, 0)                              -- the ring's middle (it turns round its x)

SpaceGrid.ShieldMods = SpaceGrid.ShieldMods or {}
local SM = SpaceGrid.ShieldMods
SM.Margin = 48                 -- the bubble's room round the ship's bounds
SM.Color = { 0.35, 0.8, 1 }    -- the kit's cyan (StarCore's shield colour setting may change it)
-- n modules: the shield holds n^0.7 times as much (4: 2.6x) and recharges n^0.35 times as fast (4: 1.6x)
function SM.Strength(n) return math.max(1, n) ^ 0.7 end
function SM.Recharge(n) return math.max(1, n) ^ 0.35 end

function ENT:SetupDataTables()
	self:NetworkVar("Bool", 0, "Lit")         -- the shield stands: lit, turning, beam
	self:NetworkVar("Bool", 1, "Lead")        -- the first module of its ship: it draws the faint bubble
	self:NetworkVar("Float", 0, "HitAt")      -- the last hit on the bubble (the lens flashes)
	self:NetworkVar("Float", 1, "Radius")     -- the bubble's radius (0: no bubble)
	self:NetworkVar("Vector", 0, "Center")    -- the bubble's middle in the hull's space
	self:NetworkVar("Entity", 0, "Gen")       -- the hidden AGP shield generator (its shield colour)
end

function ENT:Initialize()
	self:EnableCustomCollisions(true)
	if SERVER then
		self:SetModel("models/spacegrid/w_shield_glow.mdl")   -- (drawn only while the shield stands)
		self:SetMoveType(MOVETYPE_NONE)
		self:SetSolid(SOLID_OBB)
		self:SetUseType(SIMPLE_USE)
		self:DrawShadow(false)
		self:SetCollisionBounds(BOX[1], BOX[2])
		if WireLib then
			self.Inputs = WireLib.CreateInputs(self, { "On" })
			self.Outputs = WireLib.CreateOutputs(self, { "Up", "Strength" })
		end
	else
		self:SetRenderBounds(BOUNDS[1], BOUNDS[2])
	end
end

-- (rays - the Use key's aim, the Wire tool's - do not see the plain box of an entity that rides on a ship: see
-- spacegrid_field.lua)
function ENT:TestCollision(start, delta, isbox, extents)
	if isbox then return end   -- (no player or prop bumps into it: the part's own box is the solid one)
	return SpaceGrid.BoxHit(self, start, delta, isbox, extents, BOX[1], BOX[2])
end

if SERVER then
	-- AGP's shield generator is there (it is only complete when AGP's base module runs)
	function SM.Available()
		if not StarGate then return false end
		local st = scripted_ents.GetStored("shield_generator")
		return st ~= nil and istable(st.t) and isfunction(st.t.Status) and isfunction(st.t.Hit)
	end

	-- the modules of a hull (first = the lowest entity index: the lead)
	local function modsOf(hull)
		local list = {}
		for _, g in pairs(hull.SGDevices or {}) do
			for _, e in ipairs(g) do
				if IsValid(e) and e:GetClass() == CLASS and not e.SGGone then list[#list + 1] = e end
			end
		end
		table.sort(list, function(a, b) return a:EntIndex() < b:EntIndex() end)
		return list
	end

	-- the bubble round the hull: the middle of its bounds (hull space) and the radius that holds every corner
	function SM.Bubble(hull)
		local mn, mx = hull.SGMins, hull.SGMaxs
		if not mn then mn, mx = hull:OBBMins(), hull:OBBMaxs() end
		return (mn + mx) * 0.5, (mx - mn):Length() * 0.5 + SM.Margin
	end

	-- AGP's rule for a shield on a ship without stores of its own ("the ship is its cable", stargate/server/
	-- ship_weapons.lua shipOwn): the ship's own power. AGP gives it through the ship's StarCore core; a SpaceGrid ship
	-- has its core only while it is flown, so a parked one gives it here by the same rule.
	local OWN = 5000
	function SM.HullPower(gen)
		if StarGate.ShieldShip and StarGate.ShieldShip(gen) then return false end   -- (on a core: AGP's own rule pays)
		if StarGate.WireRD and StarGate.WireRD.Connected and StarGate.WireRD.Connected(gen) then return false end
		local on, cv = GetConVar("agp_ship_power"), GetConVar("agp_weapon_energy")
		return on ~= nil and on:GetBool() and (not cv or cv:GetInt() ~= 2)
	end

	-- the strength and recharge: StarCore's strength setting (AGP's multiplier, -5..5) times what the modules give
	function SM.ApplyMult(gen)
		local n = gen.SGMods or 1
		local p = math.Clamp(math.floor(tonumber(gen.SGPreset) or 0), -5, 5)
		local raw, m1, m2
		if p > 0 then
			raw = 1 + p
			m1, m2 = raw, raw ^ 1.5
		else
			raw = 1 / (1 - p)
			m1, m2 = raw ^ 1.5, raw
		end
		gen.StrengthMultiplier = { m1 * SM.Strength(n), m2 / SM.Recharge(n), raw }
	end

	local function sounds() return SpaceGrid.Sounds and SpaceGrid.Sounds.shieldmod end

	-- a hit on the bubble: every module's lens flashes (at most 10 times a second); pos: where it hit (its sound there)
	function SM.Flash(hull, pos)
		local st = IsValid(hull) and hull.SGShield
		if not st then return end
		local t = CurTime()
		if (st.flashAt or 0) + 0.1 > t then return end
		st.flashAt = t
		for _, m in ipairs(st.mods or {}) do if IsValid(m) then m:SetHitAt(t) end end
		local snd = sounds()
		if snd and isvector(pos) and (st.hitSndAt or 0) + 0.15 <= t then
			st.hitSndAt = t
			SpaceGrid.Play(pos, snd.hit, 85, 0.7)
		end
	end

	-- (AGP's generator would play its own engage / disengage / fail sounds: silenced, the module plays the ones a player
	-- picked - SpaceGrid.Sounds.shieldmod)
	local NULL_SND = "common/null.wav"
	local SILENT = { Engage = NULL_SND, Disengage = NULL_SND, Fail = { NULL_SND, NULL_SND } }

	local function makeGen(hull, st)
		local gen = ents.Create("shield_generator")
		if not IsValid(gen) then return nil end
		gen:SetModel("models/props_junk/popcan01a.mdl")   -- (never drawn, never solid)
		gen:SetPos(hull:LocalToWorld(st.c))
		gen:SetAngles(hull:GetAngles())
		gen.SGShieldOf = hull
		gen.DoNotDuplicate, gen.PhysgunDisabled, gen.CAP_NotSave = true, true, true
		gen:Spawn()
		gen:Activate()
		local phys = gen:GetPhysicsObject()
		if IsValid(phys) then
			phys:EnableMotion(false)
			phys:EnableCollisions(false)
		end
		gen:SetParent(hull)
		gen:SetMoveType(MOVETYPE_NONE)
		gen:SetSolid(SOLID_NONE)
		gen:SetNotSolid(true)
		gen:SetNoDraw(true)
		gen:DrawShadow(false)
		gen:AddFlags(FL_DONTTOUCH)
		hull:DeleteOnRemove(gen)
		local own = hull.SGOwner
		if IsValid(own) then
			gen.Owner = own
			if gen.CPPISetOwner then gen:CPPISetOwner(own) end
		end
		gen.DrawBubble = true        -- (AGP's flash of the bubble when it goes up, is hit, goes down)
		gen.ImmuneOwner = false
		gen.SndDisable = 1
		gen.Sounds = SILENT
		gen:SetShieldColor(SM.Color[1], SM.Color[2], SM.Color[3])
		-- the size is always the ship's (StarCore's size setting does not change it)
		gen.SetSize = function(self)
			self.Size = math.Clamp(st.r or 100, 100, self.MaxSize or 2048)
			if self.SetWire then self:SetWire("Size", self.Size) end
		end
		gen.SetMultiplier = function(self, v)
			self.SGPreset = tonumber(v) or 0
			SM.ApplyMult(self)
		end
		local hit = gen.Hit
		gen.Hit = function(self, strength, normal, pos, ...)
			hit(self, strength, normal, pos, ...)
			SM.Flash(hull, pos)
		end
		local status = gen.Status
		gen.Status = function(self, on, nosound)
			status(self, on, nosound)
			local b = self.Shield
			if on and IsValid(b) and not b.SGMarked then
				b.SGMarked = true
				b.NextSound = math.huge                                  -- (the bubble's hit sound: see SILENT)
				self.ExtraConsume = (self.ExtraConsume or 1) * SM.Strength(self.SGMods or 1)   -- more modules draw more
			end
		end
		-- a parked ship (no core) runs it on its own power (SM.HullPower); on a core AGP's ShipPowered pays
		local get, use = gen.GetResource, gen.ConsumeResource
		if get and use then
			gen.GetResource = function(self, res, default)
				local v = get(self, res, default)
				if res == "energy" and SM.HullPower(self) then
					local hull = self.SGShieldOf
					-- (a ship with energy parts pays from its own store, sv_power.lua; otherwise the free power as before)
					if IsValid(hull) and SpaceGrid.FreePower and not SpaceGrid.FreePower(hull) then
						return (SpaceGrid.Energy(hull))
					end
					return math.max(tonumber(v) or 0, OWN)
				end
				return v
			end
			gen.ConsumeResource = function(self, res, amount)
				if res == "energy" and SM.HullPower(self) then
					local hull = self.SGShieldOf
					if IsValid(hull) and SpaceGrid.FreePower and not SpaceGrid.FreePower(hull) then
						SpaceGrid.UsePower(hull, tonumber(amount) or 0)
						return
					end
					local have = tonumber(get(self, "energy")) or 0
					if have > 0 then use(self, res, math.min(tonumber(amount) or 0, have)) end
					return
				end
				return use(self, res, amount)
			end
		end
		gen:SetSize(st.r)
		return gen
	end

	-- make the ship's shield match its modules (called by every module's Think; once in 0.2 s a hull, or now)
	function SM.Sync(hull, now)
		if not IsValid(hull) then return end
		local t = CurTime()
		local st = hull.SGShield
		if st and not now and t < st.next then return end
		local mods = modsOf(hull)
		if #mods == 0 then
			if st and IsValid(st.gen) then st.gen:Remove() end
			hull.SGShield = nil
			return
		end
		if not st then
			st = { next = 0 }
			hull.SGShield = st
		end
		st.next = t + 0.2
		st.mods = mods
		local gen = st.gen
		if SM.Available() then
			local c, r = SM.Bubble(hull)
			local moved = not st.c or st.c:DistToSqr(c) > 16 or math.abs(st.r - r) > 4
			st.c, st.r = c, r
			if not IsValid(gen) then
				gen = makeGen(hull, st)
				st.gen = gen
				moved = false
			end
			if IsValid(gen) then
				if moved then
					-- the ship was built on: the bubble goes to its new middle and size (up again at once when it was)
					gen:SetLocalPos(c)
					gen:SetSize(r)
					if gen:Enabled() then
						gen:Status(false, true)
						gen:Status(true, true)
					end
				end
				if gen.SGMods ~= #mods then
					gen.SGMods = #mods
					SM.ApplyMult(gen)
				end
				if hull.SGWreck and gen:Enabled() then gen:Status(false, true) end   -- (a destroyed ship has no shield)
				-- StarCore: the generator is one of the ship's parts (its shield button, HUD, the ship's energy; the
				-- ship's guns know the bubble as their own)
				local core = SpaceGrid.CoreOf and SpaceGrid.CoreOf(hull)
				if IsValid(core) and StarCore and StarCore.PartCore and StarCore.PartCore[gen] ~= core then
					core.ExtraParts = core.ExtraParts or {}
					if not core.ExtraParts[gen] then
						core.ExtraParts[gen] = true
						core.NextScan = 0
					end
				end
			end
		end
		local ok = IsValid(gen)
		local lit = ok and gen:Enabled() and not gen.Depleted and (tonumber(gen.Strength) or 0) > 0 or false
		-- up / switched off / drained: once, from the first module
		if lit ~= (st.wasLit or false) then
			local snd, m1 = sounds(), mods[1]
			if snd and IsValid(m1) then
				local drained = not lit and ok and gen:Enabled() and not hull.SGWreck
				SpaceGrid.Play(m1, lit and snd.up or (drained and snd.collapse or snd.off), 75, 0.7)
			end
			st.wasLit = lit
		end
		local strength = ok and math.floor(tonumber(gen.Strength) or 0) or 0
		local center, radius = st.c or vector_origin, ok and (gen.Size or 0) or 0
		for i, m in ipairs(mods) do
			if m:GetLit() ~= lit then m:SetLit(lit) end
			if m:GetLead() ~= (i == 1) then m:SetLead(i == 1) end
			if m:GetRadius() ~= radius then m:SetRadius(radius) end
			if m:GetCenter() ~= center then m:SetCenter(center) end
			if m:GetGen() ~= (ok and gen or NULL) then m:SetGen(ok and gen or NULL) end
			if WireLib and m.Outputs then
				local up = lit and 1 or 0
				if m.SGOutUp ~= up then m.SGOutUp = up WireLib.TriggerOutput(m, "Up", up) end
				if m.SGOutStr ~= strength then m.SGOutStr = strength WireLib.TriggerOutput(m, "Strength", strength) end
			end
		end
	end

	-- the ship's shield on or off (through StarCore when the ship has a core: its settings, its messages, and any
	-- other AGP shield on the ship goes with it). ply: who asked (told when it cannot go up). Returns: it is on.
	function SM.Set(hull, on, ply)
		if not IsValid(hull) then return false end
		SM.Sync(hull, true)
		local st = hull.SGShield
		local gen = st and st.gen
		if not IsValid(gen) then
			if IsValid(ply) and not SM.Available() then SpaceGrid.Say(ply, "say.shieldmod_no_agp") end
			return false
		end
		if on and hull.SGWreck then return false end
		local core = SpaceGrid.CoreOf and SpaceGrid.CoreOf(hull)
		if IsValid(core) and StarCore and StarCore.ShieldSet and StarCore.PartCore and StarCore.PartCore[gen] == core then
			StarCore.ShieldSet(core, on)   -- (it says itself when the shield fails)
		else
			gen:Status(on)
			if on and not gen:Enabled() and IsValid(ply) then SpaceGrid.Say(ply, "say.shieldmod_no_power") end
		end
		SM.Sync(hull, true)
		return gen:Enabled()
	end

	function ENT:Think()
		local hull = self:GetParent()
		if IsValid(hull) then SM.Sync(hull) end
		self:NextThink(CurTime() + 0.1)
		return true
	end

	function ENT:Use(ply)
		if not (IsValid(ply) and ply:IsPlayer()) then return end
		if SpaceGrid.ToolHasUse(ply) then return end   -- a held Use is the tool's; a tap is a Use (sv_use.lua)
		local now = CurTime()
		if now < (self.SGUseNext or 0) then return end
		self.SGUseNext = now + 0.4
		local hull = self:GetParent()
		if not IsValid(hull) then return end
		if hull.CPPICanTool and hull:CPPICanTool(ply, "spacegrid_build") == false then return end   -- (not a stranger's)
		local st = hull.SGShield
		local gen = st and st.gen
		self:SGSwitch(hull, not (IsValid(gen) and gen:Enabled()), ply)
	end

	-- on or off from this module; a shield that cannot go up says so with a sound here
	function ENT:SGSwitch(hull, on, ply)
		if SM.Set(hull, on, ply) or not on then return end
		local snd = sounds()
		if snd then SpaceGrid.Play(self, snd.no_power, 65, 0.6) end
	end

	function ENT:TriggerInput(name, value)
		if name ~= "On" then return end
		local hull = self:GetParent()
		if IsValid(hull) then self:SGSwitch(hull, (tonumber(value) or 0) ~= 0) end
	end

	function ENT:OnRemove()
		self.SGGone = true
		local hull = self:GetParent()
		-- (the last module gone: the shield goes with it)
		timer.Simple(0, function() if IsValid(hull) then SM.Sync(hull, true) end end)
		if WireLib and WireLib.Remove then WireLib.Remove(self) end
	end
else
	local RING = "models/spacegrid/w_shield_ring.mdl"
	local SPHERE = "models/Madman07/shields/sphere.mdl"      -- (AGP's bubble model and material, as its own bubble effect)
	local SPRITE = Material("sprites/light_glow02_add")
	local BEAM = Material("effects/blueblacklargebeam")
	local BUBBLE = Material("effects/shielda_v2")
	local SPIN = 40          -- degrees a second, the ring while the shield stands
	local FLASH = 0.35       -- seconds: a hit's flash on the lens
	local BUBBLE_ALPHA = 45  -- the faint bubble (AGP's own flashes it brighter when it goes up or is hit)
	local flashCol = Color(160, 230, 255, 255)
	local ringAng = Angle()
	local bubbleMat, bubbleScale = Matrix(), Vector(1, 1, 1)
	local sphere, sphereR

	local function drawAt(ent, pos, ang)
		ent:SetRenderOrigin(pos); ent:SetRenderAngles(ang)
		ent:InvalidateBoneCache(); ent:SetupBones(); ent:DrawModel()
	end

	-- the shield's colour (StarCore's colour setting reaches AGP's generator), read now and then; the colours are kept
	-- on the module and changed in place (nothing made anew while it draws)
	local function colours(self)
		local c = self.SGCols
		if not c then
			c = { beam = Color(90, 205, 255, 70), fade = Color(90, 205, 255, 8), bubble = Color(90, 205, 255, BUBBLE_ALPHA) }
			self.SGCols = c
		end
		return c
	end
	local function colourOf(self)
		local gen = self:GetGen()
		if not IsValid(gen) then return end
		local v = gen:GetNWVector("shield_color", Vector(SM.Color[1], SM.Color[2], SM.Color[3]))
		local r, g, b = math.Clamp(v.x, 0, 1) * 255, math.Clamp(v.y, 0, 1) * 255, math.Clamp(v.z, 0, 1) * 255
		for _, c in pairs(colours(self)) do c.r, c.g, c.b = r, g, b end
	end

	-- the beam's length from the lens out along the module's axis to the bubble (both fixed on the hull: found when the
	-- bubble changes, not every frame), and the render bounds that hold it (and the lead's whole bubble)
	function ENT:Think()
		local r, c = self:GetRadius(), self:GetCenter()
		local hull = self:GetParent()
		if IsValid(hull) and (r ~= self.SGR or c ~= self.SGC or self:GetLead() ~= self.SGL) then
			self.SGR, self.SGC, self.SGL = r, c, self:GetLead()
			local len = 0
			local mn, mx = Vector(BOUNDS[1]), Vector(BOUNDS[2])
			if r > 0 then
				local lc = self:WorldToLocal(hull:LocalToWorld(c))
				local d = LENS - lc
				local b = d.x
				local q = b * b - (d:LengthSqr() - r * r)
				if q > 0 then len = math.max(0, -b + math.sqrt(q)) end
				local w = math.min(len * 0.35, 90)
				mx.x = math.max(mx.x, LENS.x + len)
				mn.y, mn.z, mx.y, mx.z = math.min(mn.y, -w), math.min(mn.z, -w), math.max(mx.y, w), math.max(mx.z, w)
				if self:GetLead() then
					for i = 1, 3 do
						mn[i] = math.min(mn[i], lc[i] - r)
						mx[i] = math.max(mx[i], lc[i] + r)
					end
				end
			end
			self.SGBeam = len
			self:SetRenderBounds(mn, mx)
		end
		if (self.SGColAt or 0) < CurTime() then
			self.SGColAt = CurTime() + 1
			colourOf(self)
		end
		-- the ring's quiet hum while it turns, near the eye (picked: SpaceGrid.Sounds.shieldmod.ring_loop)
		local snd = SpaceGrid.Sounds and SpaceGrid.Sounds.shieldmod
		local d2 = self:GetPos():DistToSqr(EyePos())
		SpaceGrid.Loop(self, "SGRingSnd", snd and snd.ring_loop, self:GetLit() and not self:IsDormant() and d2 < (self.SGRingSnd and 760 or 700) ^ 2, 55, 0.3)
		self:SetNextClientThink(CurTime() + 0.25)
		return true
	end

	function ENT:Draw()
		local lit = self:GetLit()
		local ring = self.SGRing
		if not IsValid(ring) then
			ring = ClientsideModel(RING, RENDERGROUP_OPAQUE)
			if not IsValid(ring) then return end
			ring:SetNoDraw(true)
			self.SGRing = ring
		end
		local now = RealTime()
		local dt = math.min(now - (self.SGLast or now), 0.1)
		self.SGLast = now
		if lit then self.SGSpin = ((self.SGSpin or 0) + SPIN * dt) % 360 end
		local skin = lit and 0 or 1
		if ring:GetSkin() ~= skin then ring:SetSkin(skin) end
		local ang = self:GetAngles()
		ringAng:Set(ang)
		ringAng:RotateAroundAxis(ang:Forward(), self.SGSpin or 0)
		drawAt(ring, self:LocalToWorld(RING_AT), ringAng)
		if lit then self:DrawModel() end
		local seen = self.SGSeen   -- (what was drawn: for the test)
		if not seen then seen = {} self.SGSeen = seen end
		seen.lit, seen.skin, seen.spin, seen.beam, seen.at = lit, skin, self.SGSpin or 0, lit and (self.SGBeam or 0) or 0, now
	end

	-- the faint bubble round the ship (drawn by the ship's first module; not from inside it - there only the beams)
	local function drawBubble(self)
		if StarGate and StarGate.VisualsMisc and not StarGate.VisualsMisc("cl_shield_bubble") then self.SGBubbleWhy = "off" return end
		local hull, r = self:GetParent(), self:GetRadius()
		if not IsValid(hull) or r <= 0 then return end
		local c = hull:LocalToWorld(self:GetCenter())
		if EyePos():DistToSqr(c) < r * r then self.SGBubbleWhy = "inside" return end
		if not IsValid(sphere) then
			if sphere == false then self.SGBubbleWhy = "no model" return end
			util.PrecacheModel(SPHERE)   -- (util.IsValidModel says no to a model the client has not loaded yet)
			sphere = ClientsideModel(SPHERE, RENDERGROUP_TRANSLUCENT)
			if not IsValid(sphere) or string.find(string.lower(sphere:GetModel() or ""), "error", 1, true) then
				if IsValid(sphere) then sphere:Remove() end
				sphere = false   -- (AGP's content missing: no faint bubble, the rest as before)
				return
			end
			sphere:SetNoDraw(true)
			sphere:SetRenderMode(RENDERMODE_TRANSALPHA)
			sphereR = math.max(sphere:OBBMaxs().z, 1)
		end
		local s = r / sphereR
		bubbleScale.x, bubbleScale.y, bubbleScale.z = s, s, s
		bubbleMat:Identity()
		bubbleMat:Scale(bubbleScale)
		sphere:EnableMatrix("RenderMultiply", bubbleMat)
		-- (AGP's shield material does not take the model's colour: tinted and faded by the render state)
		local bc = colours(self).bubble
		render.SetColorModulation(bc.r / 255, bc.g / 255, bc.b / 255)
		render.SetBlend(BUBBLE_ALPHA / 255)
		render.MaterialOverride(BUBBLE)
		sphere:SetRenderOrigin(c)
		sphere:DrawModel()
		render.MaterialOverride(nil)
		render.SetBlend(1)
		render.SetColorModulation(1, 1, 1)
		self.SGBubbleDrawn = RealTime()
	end

	function ENT:DrawTranslucent()
		local lit = self:GetLit()
		local since = CurTime() - self:GetHitAt()
		local flash = since >= 0 and since < FLASH and self:GetHitAt() > 0
		if not lit and not flash then return end
		local fwd = self:GetForward()
		local lens = self:LocalToWorld(LENS)
		if lit then
			if self:GetLead() then drawBubble(self) end
			local len = self.SGBeam or 0
			local cs = colours(self)
			local beamCol = cs.beam
			if len > 8 then
				-- a soft cone: narrow in the ring, wide where it meets the bubble
				local w = math.min(len * 0.35, 90)
				render.SetMaterial(BEAM)
				render.StartBeam(3)
				render.AddBeam(lens, 16, 0, beamCol)
				render.AddBeam(lens + fwd * (len * 0.5), (16 + w) * 0.5, 0.5, beamCol)
				render.AddBeam(lens + fwd * len, w, 1, cs.fade)
				render.EndBeam()
			end
			render.SetMaterial(SPRITE)
			render.DrawSprite(lens, 30, 30, beamCol)
		end
		if flash then
			local k = 1 - since / FLASH
			flashCol.a = 255 * k
			render.SetMaterial(SPRITE)
			render.DrawSprite(lens, 40 + 70 * k, 40 + 70 * k, flashCol)
			render.DrawSprite(self:LocalToWorld(RING_AT), 90 * k, 90 * k, flashCol)
			self.SGFlashSeen = CurTime()   -- (for the test)
		end
	end

	function ENT:OnRemove()
		SpaceGrid.Loop(self, "SGRingSnd")
		if IsValid(self.SGRing) then self.SGRing:Remove() end
		self.SGRing = nil   -- (made anew if it is drawn again: a full update calls this too)
	end
end
