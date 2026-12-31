-- SpaceGrid: the transport pad - the round platform of the room kit (part r_pad). It belongs to a part of a hull
-- (lua/spacegrid/sv_devices.lua makes and removes it with the part). Standing on it, Use sends the player to the next
-- pad of the same ship (in the order they were built, round and round); a pad with someone standing on it is passed
-- over. With the ship's energy on (sv_power.lua) a ship without energy does not send. Wiremod: input Send (sends
-- whoever stands on it), output Ready.
AddCSLuaFile()

ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "SpaceGrid Transport Pad"
ENT.Author = "SpaceGrid"
ENT.Spawnable = false
ENT.DoNotDuplicate = true      -- a pasted hull makes its devices itself
ENT.PhysgunDisabled = true
ENT.SpaceGridDoor = true       -- for the build tool and the Remover it stands for its ship, as a door does

local R, H = 44, 80            -- who stands on it: within R of its middle, up to H above it

function ENT:SetupDataTables()
	self:NetworkVar("Int", 0, "Wide")
	self:NetworkVar("Int", 1, "Tall")
end

function ENT:Initialize()
	self:EnableCustomCollisions(true)
	if SERVER then
		self:SetModel("models/spacegrid/door_leaf_s.mdl")   -- (never drawn: the platform is part of the room piece)
		self:SetMoveType(MOVETYPE_NONE)
		self:SetSolid(SOLID_OBB)
		self:SetUseType(SIMPLE_USE)
		self:DrawShadow(false)
		-- (a flat box on the platform's top: Use looking down at it, and from standing on it, finds it)
		self:SetCollisionBounds(Vector(-R, -R, 0), Vector(R, R, 2))
		if WireLib then
			self.Inputs = WireLib.CreateInputs(self, { "Send" })
			self.Outputs = WireLib.CreateOutputs(self, { "Ready" })
		end
	end
end

-- (rays do not see the plain box of an entity that rides on a ship: see spacegrid_field.lua)
function ENT:TestCollision(start, delta, isbox, extents)
	local mn, mx = self:GetCollisionBounds()
	return SpaceGrid.BoxHit(self, start, delta, isbox, extents, mn, mx)   -- (a touching player goes free: sh_core.lua)
end

if SERVER then
	util.AddNetworkString("SpaceGrid.PadFx")
	local function S(k) return SpaceGrid.Sounds and SpaceGrid.Sounds.pad and SpaceGrid.Sounds.pad[k] end

	local function onPad(pad, ply)
		local l = pad:WorldToLocal(ply:GetPos())
		return l.x * l.x + l.y * l.y <= R * R and l.z > -8 and l.z < H
	end

	-- the pads of a ship, in the order of their parts
	local function padsOf(hull)
		local list = {}
		for pid, g in pairs(hull.SGDevices or {}) do
			for _, e in ipairs(g) do
				if IsValid(e) and e:GetClass() == "spacegrid_pad" then list[#list + 1] = { pid = pid, e = e } end
			end
		end
		table.sort(list, function(a, b) return a.pid < b.pid end)
		return list
	end

	local function busy(pad, except)
		for _, p in ipairs(player.GetAll()) do
			if p ~= except and p:Alive() and onPad(pad, p) then return true end
		end
		return false
	end

	-- send ply from this pad to the next free one; returns true when sent
	function ENT:SendPlayer(ply)
		local hull = self:GetParent()
		if not IsValid(hull) or not IsValid(ply) or not ply:Alive() then return false end
		if (ply.SGPadNext or 0) > CurTime() then return false end
		if SpaceGrid.Powered and not SpaceGrid.Powered(hull) then SpaceGrid.Say(ply, "say.pad_power") SpaceGrid.Play(self, S("deny")) return false end
		local list = padsOf(hull)
		if #list < 2 then SpaceGrid.Say(ply, "say.pad_alone") SpaceGrid.Play(self, S("deny")) return false end
		local me
		for i, q in ipairs(list) do if q.e == self then me = i end end
		if not me then return false end
		local dest
		for k = 1, #list - 1 do
			local q = list[(me - 1 + k) % #list + 1].e
			if not busy(q, ply) then dest = q break end
		end
		if not dest then SpaceGrid.Say(ply, "say.pad_busy") SpaceGrid.Play(self, S("deny")) return false end
		if ply:InVehicle() then ply:ExitVehicle() end
		local from = ply:GetPos()
		-- where on the pad it stood, and the way it looked, carried over (turned as the second pad is turned)
		local l = self:WorldToLocal(from)
		local la = self:WorldToLocalAngles(ply:EyeAngles())
		SpaceGrid.PutAboard(ply, hull, dest:LocalToWorld(Vector(l.x, l.y, 2)))
		ply:SetEyeAngles(Angle(ply:EyeAngles().p, dest:LocalToWorldAngles(Angle(0, la.y, 0)).y, 0))
		ply:SetLocalVelocity(hull:GetVelocity())
		ply.SGPadNext = CurTime() + 1.5
		SpaceGrid.Play(self, S("send"), 75)
		SpaceGrid.Play(dest, S("arrive"), 75)
		net.Start("SpaceGrid.PadFx")
		net.WriteEntity(self)
		net.WriteEntity(dest)
		net.SendPVS(from)
		net.Start("SpaceGrid.PadFx")
		net.WriteEntity(self)
		net.WriteEntity(dest)
		net.SendPVS(dest:GetPos())
		return true
	end

	-- Use anywhere on the ship (the hull's Use) while standing on one of its pads: that pad sends
	function SpaceGrid.UsePad(hull, ply)
		for _, q in ipairs(padsOf(hull)) do
			if onPad(q.e, ply) then q.e:SendPlayer(ply) return true end
		end
		return false
	end

	function ENT:Use(ply)
		if not IsValid(ply) or not ply:IsPlayer() then return end
		if SpaceGrid.ToolHasUse(ply) then return end   -- a held Use is the tool's; a tap is a Use (sv_use.lua)
		if not onPad(self, ply) then SpaceGrid.Say(ply, "say.pad_stand") return end
		self:SendPlayer(ply)
	end

	function ENT:TriggerInput(name, value)
		if name ~= "Send" or value == 0 then return end
		for _, p in ipairs(player.GetAll()) do
			if p:Alive() and onPad(self, p) then self:SendPlayer(p) end
		end
	end

	function ENT:Think()
		if WireLib and self.Outputs then
			local hull = self:GetParent()
			local ok = IsValid(hull) and #padsOf(hull) >= 2 and not (SpaceGrid.Powered and not SpaceGrid.Powered(hull))
			if ok ~= self.SGReady then self.SGReady = ok WireLib.TriggerOutput(self, "Ready", ok and 1 or 0) end
		end
		self:NextThink(CurTime() + 1)
		return true
	end

	function ENT:OnRemove()
		if WireLib and WireLib.Remove then WireLib.Remove(self) end
	end
else
	function ENT:Draw() end

	-- the light of a sending: a column of light rising from both pads, fading in one and a half seconds
	local GLOW = Material("sprites/light_glow02_add")
	local BEAM = Material("sprites/physbeama")
	local fx = {}
	net.Receive("SpaceGrid.PadFx", function()
		local a, b = net.ReadEntity(), net.ReadEntity()
		local t = CurTime()
		SpaceGrid.PadFxSeen = (SpaceGrid.PadFxSeen or 0) + 1
		for _, e in ipairs({ a, b }) do
			if IsValid(e) and not (fx[e] and fx[e] > t - 0.2) then fx[e] = t end
		end
	end)
	hook.Add("PostDrawTranslucentRenderables", "SpaceGrid.PadFx", function(depth, sky)
		if depth or sky or next(fx) == nil then return end
		local t = CurTime()
		for e, t0 in pairs(fx) do
			local f = (t - t0) / 1.5
			if f >= 1 or not IsValid(e) then
				fx[e] = nil
			else
				local a = (1 - f) * 255
				local base, up = e:GetPos(), e:GetUp()
				local top = base + up * (90 + 40 * f)
				render.SetMaterial(BEAM)
				for k = 0, 5 do
					local ang = k * math.pi / 3 + f * 3
					local o = (e:GetForward() * math.cos(ang) + e:GetRight() * math.sin(ang)) * 30
					render.DrawBeam(base + o, top + o * 0.6, 6, 0, 1, Color(120, 220, 255, a))
				end
				render.SetMaterial(GLOW)
				render.DrawSprite(base + up * 40, 150 * (1 - f * 0.5), 220, Color(120, 220, 255, a))
			end
		end
	end)
end
